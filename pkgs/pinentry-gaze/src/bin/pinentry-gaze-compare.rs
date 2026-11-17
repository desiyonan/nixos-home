//! One-shot Gaze auth for the peer uid. Started by systemd socket activation
//! as root, so it does not go through sudo/polkit PAM (those stacks already
//! contain pam_gaze and would scan twice). gazed owns the camera.

use std::env;
use std::io::{self, Write};
use std::os::unix::io::AsRawFd;
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

const SOL_SOCKET: i32 = 1;
const SO_PEERCRED: i32 = 17;

#[repr(C)]
struct Ucred {
    pid: i32,
    uid: u32,
    gid: u32,
}

extern "C" {
    fn getsockopt(
        sockfd: i32,
        level: i32,
        optname: i32,
        optval: *mut Ucred,
        optlen: *mut u32,
    ) -> i32;
    fn getpwuid(uid: u32) -> *mut Passwd;
}

#[repr(C)]
struct Passwd {
    pw_name: *mut libc_char,
    pw_passwd: *mut libc_char,
    pw_uid: u32,
    pw_gid: u32,
    pw_gecos: *mut libc_char,
    pw_dir: *mut libc_char,
    pw_shell: *mut libc_char,
}

// char is i8 on x86_64 Linux.
#[allow(non_camel_case_types)]
type libc_char = i8;

fn peer_user() -> Option<String> {
    let fd = io::stdin().as_raw_fd();
    let mut cred = Ucred {
        pid: 0,
        uid: 0,
        gid: 0,
    };
    let mut len = std::mem::size_of::<Ucred>() as u32;
    let rc = unsafe { getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &mut cred, &mut len) };
    if rc != 0 {
        return None;
    }
    // uid 0 is root's own pinentry. Other system accounts are rejected.
    if cred.uid != 0 && cred.uid < 1000 {
        return None;
    }
    let pw = unsafe { getpwuid(cred.uid) };
    if pw.is_null() {
        return None;
    }
    let name = unsafe { std::ffi::CStr::from_ptr((*pw).pw_name) };
    Some(name.to_string_lossy().into_owned())
}

fn gaze_bin() -> String {
    env::var("PINENTRY_GAZE_BIN").unwrap_or_else(|_| {
        option_env!("PINENTRY_GAZE_BIN")
            .unwrap_or("gaze")
            .to_string()
    })
}

fn face_timeout() -> Duration {
    let secs: f64 = env::var("PINENTRY_GAZE_FACE_TIMEOUT")
        .ok()
        .and_then(|s| s.parse().ok())
        .unwrap_or(12.0);
    Duration::from_secs_f64(secs.max(0.1))
}

fn auth(user: &str) -> bool {
    let mut child = match Command::new(gaze_bin())
        .args(["auth", "-u", user, "--silent"])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
    {
        Ok(child) => child,
        Err(_) => return false,
    };
    let deadline = Instant::now() + face_timeout();
    loop {
        match child.try_wait() {
            Ok(Some(status)) => return status.success(),
            Ok(None) if Instant::now() >= deadline => {
                let _ = child.kill();
                let _ = child.wait();
                return false;
            }
            Ok(None) => thread::sleep(Duration::from_millis(50)),
            Err(_) => return false,
        }
    }
}

fn main() {
    let ok = peer_user().is_some_and(|user| auth(&user));
    let line = if ok { "OK\n" } else { "FAIL\n" };
    let _ = io::stdout().write_all(line.as_bytes());
    let _ = io::stdout().flush();
}
