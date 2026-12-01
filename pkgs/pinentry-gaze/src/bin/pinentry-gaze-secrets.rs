//! Root's own org.freedesktop.secrets. A private session bus at
//! /run/pinentry-gaze/root.bus (mode 0600) and a login keyring under /root.
//! The keyring master password is empty so this service can open it without a
//! GUI prompter; the GPG passphrases inside are root's, and the socket mode is
//! what keeps other users out. This process does not change uid.

use std::env;
use std::ffi::{CStr, CString};
use std::fs;
use std::io;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixDatagram;
use std::path::Path;
use std::process::{Child, Command};
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;
use std::time::{Duration, Instant};

const COLLECTION: &str = "/org/freedesktop/secrets/collection/login";
const SERVICE: &str = "org.freedesktop.secrets";

static STOP: AtomicBool = AtomicBool::new(false);

extern "C" {
    fn geteuid() -> u32;
    fn getpwuid(uid: u32) -> *mut Passwd;
    fn umask(mask: u32) -> u32;
    fn signal(sig: i32, handler: unsafe extern "C" fn(i32)) -> usize;
}

#[repr(C)]
struct Passwd {
    pw_name: *mut i8,
    pw_passwd: *mut i8,
    pw_uid: u32,
    pw_gid: u32,
    pw_gecos: *mut i8,
    pw_dir: *mut i8,
    pw_shell: *mut i8,
}

unsafe extern "C" fn on_signal(_: i32) {
    STOP.store(true, Ordering::Relaxed);
}

fn dbus_daemon() -> String {
    env::var("PINENTRY_GAZE_DBUS_DAEMON").unwrap_or_else(|_| {
        option_env!("PINENTRY_GAZE_DBUS_DAEMON")
            .unwrap_or("dbus-daemon")
            .to_string()
    })
}

fn gnome_keyring() -> String {
    env::var("PINENTRY_GAZE_GNOME_KEYRING").unwrap_or_else(|_| {
        option_env!("PINENTRY_GAZE_GNOME_KEYRING")
            .unwrap_or("gnome-keyring-daemon")
            .to_string()
    })
}

fn account_name() -> String {
    let pw = unsafe { getpwuid(geteuid()) };
    if pw.is_null() {
        return env::var("USER").unwrap_or_else(|_| "root".to_string());
    }
    let name = unsafe { std::ffi::CStr::from_ptr((*pw).pw_name) };
    name.to_string_lossy().into_owned()
}

fn write_config(path: &Path, bus: &str) -> io::Result<()> {
    let text = format!(
        r#"<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:path={bus}</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
"#
    );
    fs::write(path, text)?;
    fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
    Ok(())
}

fn notify_ready() {
    let Ok(addr) = env::var("NOTIFY_SOCKET") else {
        return;
    };
    let Ok(sock) = UnixDatagram::unbound() else {
        return;
    };
    if let Some(name) = addr.strip_prefix('@') {
        let mut path = vec![0u8];
        path.extend(name.as_bytes());
        let _ = abstract_send(&sock, &path);
        return;
    }
    let _ = sock.send_to(b"READY=1\n", addr.as_str());
}

fn abstract_send(sock: &UnixDatagram, path: &[u8]) -> io::Result<()> {
    // sockaddr_un with a leading NUL. Avoid a crate for this one datagram.
    #[repr(C)]
    struct SockAddrUn {
        sun_family: u16,
        sun_path: [u8; 108],
    }
    extern "C" {
        fn sendto(
            fd: i32,
            buf: *const u8,
            len: usize,
            flags: i32,
            addr: *const SockAddrUn,
            addrlen: u32,
        ) -> isize;
    }
    if path.len() + 1 > 108 {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "notify address too long",
        ));
    }
    let mut addr = SockAddrUn {
        sun_family: 1, // AF_UNIX
        sun_path: [0; 108],
    };
    addr.sun_path[..path.len()].copy_from_slice(path);
    let fd = std::os::unix::io::AsRawFd::as_raw_fd(sock);
    let rc = unsafe {
        sendto(
            fd,
            b"READY=1\n".as_ptr(),
            8,
            0,
            &addr,
            (2 + path.len()) as u32,
        )
    };
    if rc < 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}

// A Secret Service session lives only as long as the D-Bus connection that
// opened it. busctl exits after one call, so OpenSession and
// Unlock/CreateWithMasterPassword have to share one libdbus connection.

const TYPE_BOOLEAN: i32 = b'b' as i32;
const TYPE_STRING: i32 = b's' as i32;
const TYPE_OBJECT_PATH: i32 = b'o' as i32;
const TYPE_VARIANT: i32 = b'v' as i32;
const TYPE_ARRAY: i32 = b'a' as i32;
const TYPE_STRUCT: i32 = b'r' as i32;
const TYPE_DICT_ENTRY: i32 = b'e' as i32;

#[repr(C)]
struct DBusError {
    name: *const i8,
    message: *const i8,
    _rest: [u64; 4],
}

#[repr(C, align(8))]
struct Iter {
    _pad: [u64; 16],
}

#[link(name = "dbus-1")]
extern "C" {
    fn dbus_error_init(error: *mut DBusError);
    fn dbus_error_free(error: *mut DBusError);
    fn dbus_error_is_set(error: *const DBusError) -> u32;
    fn dbus_connection_open_private(address: *const i8, error: *mut DBusError) -> *mut u8;
    fn dbus_bus_register(connection: *mut u8, error: *mut DBusError) -> u32;
    fn dbus_connection_close(connection: *mut u8);
    fn dbus_connection_unref(connection: *mut u8);
    fn dbus_message_new_method_call(
        destination: *const i8,
        path: *const i8,
        iface: *const i8,
        method: *const i8,
    ) -> *mut u8;
    fn dbus_message_unref(message: *mut u8);
    fn dbus_message_iter_init_append(message: *mut u8, iter: *mut Iter);
    fn dbus_message_iter_append_basic(iter: *mut Iter, kind: i32, value: *const u8) -> u32;
    fn dbus_message_iter_open_container(
        iter: *mut Iter,
        kind: i32,
        signature: *const i8,
        sub: *mut Iter,
    ) -> u32;
    fn dbus_message_iter_close_container(iter: *mut Iter, sub: *mut Iter) -> u32;
    fn dbus_connection_send_with_reply_and_block(
        connection: *mut u8,
        message: *mut u8,
        timeout_ms: i32,
        error: *mut DBusError,
    ) -> *mut u8;
    fn dbus_message_iter_init(message: *mut u8, iter: *mut Iter) -> u32;
    fn dbus_message_iter_get_arg_type(iter: *const Iter) -> i32;
    fn dbus_message_iter_recurse(iter: *mut Iter, sub: *mut Iter);
    fn dbus_message_iter_get_basic(iter: *mut Iter, value: *mut u8);
    fn dbus_message_iter_next(iter: *mut Iter) -> u32;
}

struct Error {
    raw: DBusError,
}

impl Error {
    fn new() -> Self {
        let mut raw = DBusError {
            name: std::ptr::null(),
            message: std::ptr::null(),
            _rest: [0; 4],
        };
        unsafe { dbus_error_init(&mut raw) };
        Self { raw }
    }

    fn is_set(&self) -> bool {
        unsafe { dbus_error_is_set(&self.raw) != 0 }
    }

    fn text(&self) -> String {
        if self.raw.message.is_null() {
            return "dbus call failed".to_string();
        }
        unsafe { CStr::from_ptr(self.raw.message) }
            .to_string_lossy()
            .into_owned()
    }
}

impl Drop for Error {
    fn drop(&mut self) {
        unsafe { dbus_error_free(&mut self.raw) };
    }
}

struct Conn(*mut u8);

impl Drop for Conn {
    fn drop(&mut self) {
        if !self.0.is_null() {
            // Private connections abort if the last reference is dropped
            // without an explicit close.
            unsafe {
                dbus_connection_close(self.0);
                dbus_connection_unref(self.0);
            }
        }
    }
}

struct Msg(*mut u8);

impl Drop for Msg {
    fn drop(&mut self) {
        if !self.0.is_null() {
            unsafe { dbus_message_unref(self.0) };
        }
    }
}

fn cstr(text: &str) -> CString {
    CString::new(text).unwrap_or_else(|_| CString::new("").unwrap())
}

fn append_basic(iter: &mut Iter, kind: i32, value: &CStr) -> bool {
    let ptr = value.as_ptr();
    unsafe {
        dbus_message_iter_append_basic(iter, kind, &ptr as *const *const i8 as *const u8) != 0
    }
}

fn open_bus(address: &str) -> Result<Conn, String> {
    let mut err = Error::new();
    let addr = cstr(address);
    let conn = unsafe { dbus_connection_open_private(addr.as_ptr(), &mut err.raw) };
    if conn.is_null() {
        return Err(err.text());
    }
    if unsafe { dbus_bus_register(conn, &mut err.raw) } == 0 {
        unsafe {
            dbus_connection_close(conn);
            dbus_connection_unref(conn);
        }
        return Err(err.text());
    }
    Ok(Conn(conn))
}

fn call(
    conn: &Conn,
    path: &str,
    iface: &str,
    method: &str,
    fill: impl FnOnce(&mut Iter) -> bool,
) -> Result<Msg, String> {
    let dest = cstr(SERVICE);
    let path = cstr(path);
    let iface = cstr(iface);
    let method = cstr(method);
    let message = unsafe {
        dbus_message_new_method_call(
            dest.as_ptr(),
            path.as_ptr(),
            iface.as_ptr(),
            method.as_ptr(),
        )
    };
    if message.is_null() {
        return Err("out of memory".to_string());
    }
    let message = Msg(message);
    let mut iter = Iter { _pad: [0; 16] };
    unsafe { dbus_message_iter_init_append(message.0, &mut iter) };
    if !fill(&mut iter) {
        return Err(format!("{method:?} arguments rejected"));
    }
    let mut err = Error::new();
    let reply = unsafe {
        dbus_connection_send_with_reply_and_block(conn.0, message.0, 5_000, &mut err.raw)
    };
    if reply.is_null() {
        Err(err.text())
    } else {
        Ok(Msg(reply))
    }
}

fn object_path(reply: &Msg) -> Result<String, String> {
    let mut iter = Iter { _pad: [0; 16] };
    if unsafe { dbus_message_iter_init(reply.0, &mut iter) } == 0 {
        return Err("empty reply".to_string());
    }
    loop {
        let kind = unsafe { dbus_message_iter_get_arg_type(&iter) };
        if kind == TYPE_OBJECT_PATH {
            let mut ptr: *const i8 = std::ptr::null();
            unsafe {
                dbus_message_iter_get_basic(&mut iter, &mut ptr as *mut *const i8 as *mut u8)
            };
            if ptr.is_null() {
                return Err("null object path".to_string());
            }
            return Ok(unsafe { CStr::from_ptr(ptr) }
                .to_string_lossy()
                .into_owned());
        }
        if unsafe { dbus_message_iter_next(&mut iter) } == 0 {
            break;
        }
    }
    Err("reply had no object path".to_string())
}

fn variant_bool(reply: &Msg) -> Result<bool, String> {
    let mut iter = Iter { _pad: [0; 16] };
    if unsafe { dbus_message_iter_init(reply.0, &mut iter) } == 0 {
        return Err("empty reply".to_string());
    }
    if unsafe { dbus_message_iter_get_arg_type(&iter) } != TYPE_VARIANT {
        return Err("Locked reply was not a variant".to_string());
    }
    let mut inner = Iter { _pad: [0; 16] };
    unsafe { dbus_message_iter_recurse(&mut iter, &mut inner) };
    if unsafe { dbus_message_iter_get_arg_type(&inner) } != TYPE_BOOLEAN {
        return Err("Locked variant was not a boolean".to_string());
    }
    let mut value: u32 = 0;
    unsafe { dbus_message_iter_get_basic(&mut inner, &mut value as *mut u32 as *mut u8) };
    Ok(value != 0)
}

fn append_plain_secret(iter: &mut Iter, session: &CStr) -> bool {
    let mut secret = Iter { _pad: [0; 16] };
    if unsafe { dbus_message_iter_open_container(iter, TYPE_STRUCT, std::ptr::null(), &mut secret) }
        == 0
    {
        return false;
    }
    if !append_basic(&mut secret, TYPE_OBJECT_PATH, session) {
        return false;
    }
    for _ in 0..2 {
        let mut bytes = Iter { _pad: [0; 16] };
        if unsafe {
            dbus_message_iter_open_container(&mut secret, TYPE_ARRAY, c"y".as_ptr(), &mut bytes)
        } == 0
            || unsafe { dbus_message_iter_close_container(&mut secret, &mut bytes) } == 0
        {
            return false;
        }
    }
    if !append_basic(&mut secret, TYPE_STRING, c"text/plain") {
        return false;
    }
    unsafe { dbus_message_iter_close_container(iter, &mut secret) != 0 }
}

fn open_session(conn: &Conn) -> Result<String, String> {
    let reply = call(
        conn,
        "/org/freedesktop/secrets",
        "org.freedesktop.Secret.Service",
        "OpenSession",
        |iter| {
            if !append_basic(iter, TYPE_STRING, c"plain") {
                return false;
            }
            let mut variant = Iter { _pad: [0; 16] };
            unsafe {
                dbus_message_iter_open_container(iter, TYPE_VARIANT, c"s".as_ptr(), &mut variant)
                    != 0
                    && append_basic(&mut variant, TYPE_STRING, c"")
                    && dbus_message_iter_close_container(iter, &mut variant) != 0
            }
        },
    )?;
    object_path(&reply)
}

fn collection_locked(conn: &Conn) -> Result<bool, String> {
    let reply = call(
        conn,
        COLLECTION,
        "org.freedesktop.DBus.Properties",
        "Get",
        |iter| {
            append_basic(iter, TYPE_STRING, c"org.freedesktop.Secret.Collection")
                && append_basic(iter, TYPE_STRING, c"Locked")
        },
    )?;
    variant_bool(&reply)
}

fn with_session(
    conn: &Conn,
    method: &str,
    extra: impl FnOnce(&mut Iter, &CStr) -> bool,
) -> Result<(), String> {
    let session = cstr(&open_session(conn)?);
    call(
        conn,
        "/org/freedesktop/secrets",
        "org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface",
        method,
        |iter| extra(iter, &session),
    )?;
    Ok(())
}

fn unlock(conn: &Conn) -> Result<(), String> {
    with_session(conn, "UnlockWithMasterPassword", |iter, session| {
        append_basic(iter, TYPE_OBJECT_PATH, cstr(COLLECTION).as_c_str())
            && append_plain_secret(iter, session)
    })
}

fn create(conn: &Conn) -> Result<(), String> {
    with_session(conn, "CreateWithMasterPassword", |iter, session| {
        let mut entries = Iter { _pad: [0; 16] };
        let mut entry = Iter { _pad: [0; 16] };
        let mut variant = Iter { _pad: [0; 16] };
        unsafe {
            dbus_message_iter_open_container(iter, TYPE_ARRAY, c"{sv}".as_ptr(), &mut entries) != 0
                && dbus_message_iter_open_container(
                    &mut entries,
                    TYPE_DICT_ENTRY,
                    std::ptr::null(),
                    &mut entry,
                ) != 0
                && append_basic(
                    &mut entry,
                    TYPE_STRING,
                    c"org.freedesktop.Secret.Collection.Label",
                )
                && dbus_message_iter_open_container(
                    &mut entry,
                    TYPE_VARIANT,
                    c"s".as_ptr(),
                    &mut variant,
                ) != 0
                && append_basic(&mut variant, TYPE_STRING, c"login")
                && dbus_message_iter_close_container(&mut entry, &mut variant) != 0
                && dbus_message_iter_close_container(&mut entries, &mut entry) != 0
                && dbus_message_iter_close_container(iter, &mut entries) != 0
                && append_plain_secret(iter, session)
        }
    })
}

fn ensure_collection(address: &str) -> Result<(), String> {
    let deadline = Instant::now() + Duration::from_secs(15);
    let mut last = String::from("secret service did not appear");
    while Instant::now() < deadline {
        if STOP.load(Ordering::Relaxed) {
            return Err("stopped".to_string());
        }
        let conn = match open_bus(address) {
            Ok(conn) => conn,
            Err(err) => {
                last = err;
                thread::sleep(Duration::from_millis(200));
                continue;
            }
        };
        match collection_locked(&conn) {
            Ok(false) => return Ok(()),
            Ok(true) => match unlock(&conn) {
                Ok(()) => return Ok(()),
                Err(err) => last = err,
            },
            Err(err) => match create(&conn) {
                Ok(()) => return Ok(()),
                Err(create_err) => last = format!("{err}; {create_err}"),
            },
        }
        thread::sleep(Duration::from_millis(200));
    }
    Err(last)
}

fn stop(children: &mut [Child]) {
    for child in children.iter_mut() {
        let _ = child.kill();
    }
    for child in children.iter_mut() {
        let _ = child.wait();
    }
}

fn main() {
    unsafe {
        signal(15, on_signal);
        signal(2, on_signal);
        umask(0o077);
    }
    let bus = env::var("PINENTRY_GAZE_ROOT_BUS")
        .unwrap_or_else(|_| "/run/pinentry-gaze/root.bus".to_string());
    let home = env::var("PINENTRY_GAZE_ROOT_HOME").unwrap_or_else(|_| "/root".to_string());
    let runtime = Path::new(&bus)
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| Path::new("/run/pinentry-gaze").to_path_buf());
    fs::create_dir_all(&runtime).ok();
    let _ = fs::set_permissions(&runtime, fs::Permissions::from_mode(0o750));
    fs::create_dir_all(&home).ok();
    let _ = fs::set_permissions(&home, fs::Permissions::from_mode(0o700));
    let _ = fs::remove_file(&bus);
    let config = runtime.join("session.conf");
    if let Err(err) = write_config(&config, &bus) {
        eprintln!("{err}");
        std::process::exit(1);
    }

    let name = account_name();
    let address = format!("unix:path={bus}");
    let mut children = Vec::new();
    let dbus_proc = Command::new(dbus_daemon())
        .args([
            "--config-file",
            config.to_str().unwrap_or("session.conf"),
            "--nofork",
            "--nopidfile",
        ])
        .env("HOME", &home)
        .env("USER", &name)
        .env("LOGNAME", &name)
        .env("XDG_RUNTIME_DIR", &runtime)
        .env("DBUS_SESSION_BUS_ADDRESS", &address)
        .spawn();
    let mut dbus_proc = match dbus_proc {
        Ok(child) => child,
        Err(err) => {
            eprintln!("{err}");
            std::process::exit(1);
        }
    };
    let deadline = Instant::now() + Duration::from_secs(5);
    while !Path::new(&bus).exists() {
        if dbus_proc.try_wait().ok().flatten().is_some() || Instant::now() > deadline {
            let _ = dbus_proc.kill();
            let _ = dbus_proc.wait();
            std::process::exit(1);
        }
        thread::sleep(Duration::from_millis(50));
    }
    let _ = fs::set_permissions(&bus, fs::Permissions::from_mode(0o600));

    let keyring = match Command::new(gnome_keyring())
        .args(["--foreground", "--components=secrets"])
        .env("HOME", &home)
        .env("USER", &name)
        .env("LOGNAME", &name)
        .env("XDG_RUNTIME_DIR", &runtime)
        .env("DBUS_SESSION_BUS_ADDRESS", &address)
        .spawn()
    {
        Ok(child) => child,
        Err(err) => {
            eprintln!("{err}");
            let _ = dbus_proc.kill();
            let _ = dbus_proc.wait();
            std::process::exit(1);
        }
    };
    children.push(dbus_proc);
    children.push(keyring);

    if let Err(err) = ensure_collection(&address) {
        eprintln!("root Secret Service did not become usable: {err}");
        stop(&mut children);
        std::process::exit(1);
    }
    notify_ready();
    while !STOP.load(Ordering::Relaxed) {
        let dead = children
            .iter_mut()
            .any(|child| child.try_wait().ok().flatten().is_some());
        if dead {
            stop(&mut children);
            std::process::exit(1);
        }
        thread::sleep(Duration::from_millis(500));
    }
    stop(&mut children);
}
