//! pinentry for gpg-agent, shaped like Windows Hello pinentry:
//! on GETPIN, if this keygrip has an org.freedesktop.secrets item and the
//! collection is already unlocked, run Gaze in parallel with the normal
//! pinentry prompt — first success wins. Agent cache TTL is left untouched,
//! so a hit never reaches this program.
//!
//! The greeting goes out before pinentry-qt is ready. The dialog starts in
//! the background, and a face scan starts at GETPIN without waiting for it.
//! Commands received early are acknowledged and replayed once the dialog
//! prints its own OK, so the password box is still up during the scan.
//!
//! Separate from pinentry-howdy: own schema, socket, and root bus. An item
//! enrolled for Howdy is not visible here.

use std::collections::HashMap;
use std::env;
use std::io::{self, Read, Write};
use std::os::unix::io::AsRawFd;
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::process::{Child, ChildStdout, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
use std::thread;
use std::time::Duration;

const ERR_CANCELED: &[u8] = b"ERR 83886179 Operation cancelled\n";
const POLLIN: i16 = 0x001;

#[repr(C)]
struct PollFd {
    fd: i32,
    events: i16,
    revents: i16,
}

extern "C" {
    fn getuid() -> u32;
    fn geteuid() -> u32;
    fn poll(fds: *mut PollFd, nfds: usize, timeout: i32) -> i32;
}

struct Fallback {
    child: Child,
    stdout: ChildStdout,
}

fn tool(var: &str, compiled: Option<&str>, fallback: &str) -> String {
    env::var(var).unwrap_or_else(|_| compiled.unwrap_or(fallback).to_string())
}

fn schema() -> String {
    env::var("PINENTRY_GAZE_SCHEMA").unwrap_or_else(|_| "org.nixos-home.pinentry-gaze".to_string())
}

fn sock_path() -> String {
    env::var("PINENTRY_GAZE_SOCK").unwrap_or_else(|_| "/run/pinentry-gaze/compare.sock".to_string())
}

fn root_bus() -> String {
    env::var("PINENTRY_GAZE_ROOT_BUS").unwrap_or_else(|_| "/run/pinentry-gaze/root.bus".to_string())
}

fn face_timeout() -> Duration {
    let secs: f64 = env::var("PINENTRY_GAZE_FACE_TIMEOUT")
        .ok()
        .and_then(|value| value.parse().ok())
        .unwrap_or(12.0);
    Duration::from_secs_f64(secs.max(0.1))
}

fn session_env() -> Option<HashMap<String, String>> {
    let mut env: HashMap<String, String> = env::vars().collect();
    if unsafe { geteuid() } == 0 {
        let bus = root_bus();
        if Path::new(&bus).exists() {
            env.insert(
                "DBUS_SESSION_BUS_ADDRESS".to_string(),
                format!("unix:path={bus}"),
            );
            env.insert("HOME".to_string(), "/root".to_string());
            return Some(env);
        }
        return None;
    }
    if env
        .get("DBUS_SESSION_BUS_ADDRESS")
        .is_some_and(|value| !value.is_empty())
    {
        return Some(env);
    }
    let bus = format!("/run/user/{}/bus", unsafe { getuid() });
    if Path::new(&bus).exists() {
        env.insert(
            "DBUS_SESSION_BUS_ADDRESS".to_string(),
            format!("unix:path={bus}"),
        );
        return Some(env);
    }
    None
}

fn assuan_escape(data: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(data.len());
    for byte in data {
        if *byte < 0x20 || *byte == 0x7f || *byte == b'%' {
            out.extend(format!("%{byte:02X}").into_bytes());
        } else {
            out.push(*byte);
        }
    }
    out
}

fn choose_fallback() -> String {
    if let Ok(override_path) = env::var("PINENTRY_GAZE_FALLBACK") {
        if !override_path.is_empty() {
            return override_path;
        }
    }
    if env::var("PINENTRY_GAZE_CURSES").ok().as_deref() == Some("1") {
        return tool(
            "PINENTRY_GAZE_CURSES_BIN",
            option_env!("PINENTRY_GAZE_CURSES"),
            "pinentry-curses",
        );
    }
    let graphical = env::var_os("WAYLAND_DISPLAY").is_some()
        || env::var_os("DISPLAY").is_some()
        || Path::new(&format!("/run/user/{}", unsafe { getuid() })).is_dir();
    if graphical {
        tool(
            "PINENTRY_GAZE_QT_BIN",
            option_env!("PINENTRY_GAZE_QT"),
            "pinentry-qt",
        )
    } else {
        tool(
            "PINENTRY_GAZE_CURSES_BIN",
            option_env!("PINENTRY_GAZE_CURSES"),
            "pinentry-curses",
        )
    }
}

fn read_line(stdout: &mut ChildStdout) -> io::Result<Vec<u8>> {
    let mut line = Vec::new();
    let mut byte = [0u8; 1];
    loop {
        let n = stdout.read(&mut byte)?;
        if n == 0 {
            break;
        }
        line.push(byte[0]);
        if byte[0] == b'\n' {
            break;
        }
    }
    Ok(line)
}

fn read_reply(stdout: &mut ChildStdout) -> io::Result<Vec<u8>> {
    let mut lines = Vec::new();
    loop {
        let line = read_line(stdout)?;
        if line.is_empty() {
            break;
        }
        let done =
            line.starts_with(b"OK") || line.starts_with(b"ERR") || line.starts_with(b"INQUIRE");
        lines.extend(line);
        if done {
            break;
        }
    }
    Ok(lines)
}

struct Boot {
    child: Child,
    stdout: ChildStdout,
}

fn spawn_boot(cancel: Arc<AtomicBool>) -> mpsc::Receiver<Boot> {
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || {
        let mut child = match Command::new(choose_fallback())
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            Ok(child) => child,
            Err(_) => return,
        };
        if cancel.load(Ordering::Relaxed) {
            let _ = child.kill();
            let _ = child.wait();
            return;
        }
        let mut stdout = match child.stdout.take() {
            Some(stdout) => stdout,
            None => {
                let _ = child.kill();
                let _ = child.wait();
                return;
            }
        };
        let greet = read_line(&mut stdout).unwrap_or_default();
        if cancel.load(Ordering::Relaxed) || !greet.starts_with(b"OK") {
            let _ = child.kill();
            let _ = child.wait();
            return;
        }
        if let Err(err) = tx.send(Boot { child, stdout }) {
            let mut boot = err.0;
            let _ = boot.child.kill();
            let _ = boot.child.wait();
        }
    });
    rx
}

/// OPTION and SET* are always OK from a real pinentry. GETINFO pid and flavor
/// are answered here so gpg-agent can send GETPIN before the dialog is up.
fn immediate_reply(cmd: &[u8]) -> Option<Vec<u8>> {
    if cmd.starts_with(b"OPTION") || cmd.starts_with(b"SET") || cmd.starts_with(b"MESSAGE") {
        return Some(b"OK\n".to_vec());
    }
    if cmd == b"GETINFO pid" {
        return Some(format!("D {}\nOK\n", std::process::id()).into_bytes());
    }
    if cmd == b"GETINFO flavor" {
        let flavor = if choose_fallback().contains("curses") {
            "curses"
        } else {
            "qt"
        };
        return Some(format!("D {flavor}\nOK\n").into_bytes());
    }
    None
}

fn write_out(chunks: &[&[u8]]) {
    let mut out = io::stdout().lock();
    for chunk in chunks {
        if out.write_all(chunk).is_err() {
            std::process::exit(0);
        }
    }
    if out.flush().is_err() {
        std::process::exit(0);
    }
}

fn keygrip_of(line: &[u8]) -> String {
    let mut parts = line.splitn(2, |b| *b == b' ');
    let _ = parts.next();
    let arg = parts.next().unwrap_or_default();
    let arg = String::from_utf8_lossy(arg).trim().to_string();
    let grip = if arg.len() >= 3 && arg.as_bytes().get(1) == Some(&b'/') {
        arg[2..].to_string()
    } else {
        arg
    };
    grip.to_ascii_uppercase()
}

fn command_ok(output: &std::process::Output) -> Option<Vec<u8>> {
    if output.status.success() {
        Some(output.stdout.clone())
    } else {
        None
    }
}

fn item_unlocked(env: Option<&HashMap<String, String>>, keygrip: &str) -> bool {
    let Some(env) = env else {
        return false;
    };
    if keygrip.is_empty() {
        return false;
    }
    let output = Command::new(tool(
        "PINENTRY_GAZE_BUSCTL",
        option_env!("PINENTRY_GAZE_BUSCTL"),
        "busctl",
    ))
    .args([
        "--user",
        "call",
        "org.freedesktop.secrets",
        "/org/freedesktop/secrets",
        "org.freedesktop.Secret.Service",
        "SearchItems",
        "a{ss}",
        "2",
        "xdg:schema",
        &schema(),
        "keygrip",
        keygrip,
    ])
    .envs(env.iter().map(|(k, v)| (k.clone(), v.clone())))
    .output();
    let Some(stdout) = output.ok().and_then(|out| command_ok(&out)) else {
        return false;
    };
    let text = String::from_utf8_lossy(&stdout);
    let mut parts = text.split_whitespace();
    let kind = parts.next().unwrap_or("");
    let count = parts.next().unwrap_or("0");
    (kind == "ao" || kind == "aoao") && count.parse::<i64>().unwrap_or(0) > 0
}

fn face_ok() -> bool {
    let mut stream = match UnixStream::connect(sock_path()) {
        Ok(stream) => stream,
        Err(_) => return false,
    };
    let _ = stream.set_read_timeout(Some(face_timeout()));
    let mut data = Vec::new();
    let mut byte = [0u8; 1];
    loop {
        match stream.read(&mut byte) {
            Ok(0) => break,
            Ok(_) => {
                data.push(byte[0]);
                if byte[0] == b'\n' {
                    break;
                }
            }
            Err(_) => return false,
        }
    }
    data.starts_with(b"OK")
}

fn lookup_secret(env: &HashMap<String, String>, keygrip: &str) -> Option<Vec<u8>> {
    let output = Command::new(tool(
        "PINENTRY_GAZE_SECRET_TOOL",
        option_env!("PINENTRY_GAZE_SECRET_TOOL"),
        "secret-tool",
    ))
    .args(["lookup", "xdg:schema", &schema(), "keygrip", keygrip])
    .envs(env.iter().map(|(k, v)| (k.clone(), v.clone())))
    .stdin(Stdio::null())
    .stderr(Stdio::null())
    .output()
    .ok()?;
    if !output.status.success() {
        return None;
    }
    let mut out = output.stdout;
    if out.ends_with(b"\n") {
        out.pop();
    }
    if out.is_empty() {
        None
    } else {
        Some(out)
    }
}

fn drop_fallback(mut fallback: Fallback) {
    let _ = fallback.child.kill();
    thread::spawn(move || {
        let _ = fallback.child.wait();
    });
}

fn stdout_ready(stdout: &ChildStdout) -> bool {
    let mut fd = PollFd {
        fd: stdout.as_raw_fd(),
        events: POLLIN,
        revents: 0,
    };
    let rc = unsafe { poll(&mut fd, 1, 50) };
    rc > 0 && (fd.revents & (POLLIN | 0x010)) != 0
}

enum Pin {
    Face(Vec<u8>),
    Typed(Vec<u8>),
}

fn forward(fallback: &mut Fallback, line: &[u8]) -> Vec<u8> {
    if let Some(stdin) = fallback.child.stdin.as_mut() {
        if stdin.write_all(line).is_err() || stdin.flush().is_err() {
            return Vec::new();
        }
    }
    read_reply(&mut fallback.stdout).unwrap_or_default()
}

fn kill_boot(mut boot: Boot) {
    let _ = boot.child.kill();
    thread::spawn(move || {
        let _ = boot.child.wait();
    });
}

fn install_boot(boot: Boot, queue: &mut Vec<Vec<u8>>) -> Option<Fallback> {
    let mut fallback = Fallback {
        child: boot.child,
        stdout: boot.stdout,
    };
    for line in queue.drain(..) {
        if forward(&mut fallback, &line).is_empty() {
            drop_fallback(fallback);
            return None;
        }
    }
    Some(fallback)
}

fn poll_boot(
    rx: &mpsc::Receiver<Boot>,
    child: &mut Option<Fallback>,
    queue: &mut Vec<Vec<u8>>,
    cancel: &AtomicBool,
) {
    if child.is_some() || cancel.load(Ordering::Relaxed) {
        return;
    }
    let Ok(boot) = rx.try_recv() else {
        return;
    };
    if cancel.load(Ordering::Relaxed) {
        kill_boot(boot);
        return;
    }
    *child = install_boot(boot, queue);
}

fn wait_boot(
    rx: &mpsc::Receiver<Boot>,
    child: &mut Option<Fallback>,
    queue: &mut Vec<Vec<u8>>,
    cancel: &AtomicBool,
) -> bool {
    if cancel.load(Ordering::Relaxed) {
        return false;
    }
    if child.is_some() {
        return true;
    }
    let Ok(boot) = rx.recv() else {
        return false;
    };
    if cancel.load(Ordering::Relaxed) {
        kill_boot(boot);
        return false;
    }
    *child = install_boot(boot, queue);
    child.is_some()
}

fn abandon(child: &mut Option<Fallback>, rx: &mpsc::Receiver<Boot>, cancel: &AtomicBool) {
    cancel.store(true, Ordering::Relaxed);
    if let Some(fallback) = child.take() {
        drop_fallback(fallback);
    }
    while let Ok(boot) = rx.try_recv() {
        kill_boot(boot);
    }
}

fn getpin_enrolled(
    rx: &mpsc::Receiver<Boot>,
    child: &mut Option<Fallback>,
    queue: &mut Vec<Vec<u8>>,
    cancel: &AtomicBool,
    env: &HashMap<String, String>,
    keygrip: String,
) -> Pin {
    let (tx, face_rx) = mpsc::channel();
    let face_env = env.clone();
    thread::spawn(move || {
        if !face_ok() {
            return;
        }
        if let Some(secret) = lookup_secret(&face_env, &keygrip) {
            let _ = tx.send(secret);
        }
    });
    let mut sent = false;
    loop {
        poll_boot(rx, child, queue, cancel);
        if let Some(fallback) = child.as_mut() {
            if !sent {
                if let Some(stdin) = fallback.child.stdin.as_mut() {
                    let _ = stdin.write_all(b"GETPIN\n");
                    let _ = stdin.flush();
                }
                sent = true;
            }
        }
        match face_rx.try_recv() {
            Ok(secret) => {
                abandon(child, rx, cancel);
                return Pin::Face(secret);
            }
            Err(mpsc::TryRecvError::Disconnected) => {
                if !wait_boot(rx, child, queue, cancel) {
                    return Pin::Typed(Vec::new());
                }
                let fallback = child.as_mut().unwrap();
                if !sent {
                    if let Some(stdin) = fallback.child.stdin.as_mut() {
                        let _ = stdin.write_all(b"GETPIN\n");
                        let _ = stdin.flush();
                    }
                }
                return Pin::Typed(read_reply(&mut fallback.stdout).unwrap_or_default());
            }
            Err(mpsc::TryRecvError::Empty) => {
                let ready = child
                    .as_ref()
                    .is_some_and(|fallback| sent && stdout_ready(&fallback.stdout));
                if ready {
                    let fallback = child.as_mut().unwrap();
                    let reply = read_reply(&mut fallback.stdout).unwrap_or_default();
                    if let Ok(secret) = face_rx.try_recv() {
                        abandon(child, rx, cancel);
                        return Pin::Face(secret);
                    }
                    return Pin::Typed(reply);
                }
                if child.is_none() {
                    thread::sleep(Duration::from_millis(20));
                }
            }
        }
    }
}

fn main() {
    let cancel = Arc::new(AtomicBool::new(false));
    let rx = spawn_boot(Arc::clone(&cancel));
    write_out(&[b"OK Pleased to meet you\n"]);
    let env = session_env();
    let mut keygrip = String::new();
    let mut child: Option<Fallback> = None;
    let mut queue: Vec<Vec<u8>> = Vec::new();
    let stdin = io::stdin();
    loop {
        let mut line = Vec::new();
        {
            let mut locked = stdin.lock();
            let mut byte = [0u8; 1];
            loop {
                match locked.read(&mut byte) {
                    Ok(0) => break,
                    Ok(_) => {
                        line.push(byte[0]);
                        if byte[0] == b'\n' {
                            break;
                        }
                    }
                    Err(_) => return,
                }
            }
        }
        if line.is_empty() {
            break;
        }
        let cmd = trim_ascii(&line);
        if cmd.starts_with(b"SETKEYINFO ") && cmd.contains(&b' ') {
            keygrip = keygrip_of(cmd);
        }
        if cmd == b"BYE" {
            abandon(&mut child, &rx, &cancel);
            write_out(&[b"OK\n"]);
            break;
        }
        if cmd == b"GETPIN" && item_unlocked(env.as_ref(), &keygrip) {
            let pin = getpin_enrolled(
                &rx,
                &mut child,
                &mut queue,
                &cancel,
                env.as_ref().unwrap(),
                keygrip.clone(),
            );
            match pin {
                Pin::Face(secret) => {
                    let escaped = assuan_escape(&secret);
                    write_out(&[b"D ", &escaped, b"\nOK\n"]);
                }
                Pin::Typed(reply) if !reply.is_empty() => write_out(&[&reply]),
                Pin::Typed(_) => write_out(&[ERR_CANCELED]),
            }
            continue;
        }
        if let Some(reply) = immediate_reply(cmd) {
            poll_boot(&rx, &mut child, &mut queue, &cancel);
            if let Some(current) = child.as_mut() {
                let forwarded = forward(current, &line);
                if forwarded.is_empty() {
                    write_out(&[ERR_CANCELED]);
                    break;
                }
                write_out(&[&forwarded]);
            } else {
                queue.push(line);
                write_out(&[&reply]);
            }
            continue;
        }
        if !wait_boot(&rx, &mut child, &mut queue, &cancel) {
            write_out(&[ERR_CANCELED]);
            if cmd == b"BYE" {
                break;
            }
            continue;
        }
        let Some(current) = child.as_mut() else {
            write_out(&[ERR_CANCELED]);
            continue;
        };
        let reply = forward(current, &line);
        if reply.is_empty() {
            write_out(&[ERR_CANCELED]);
            break;
        }
        write_out(&[&reply]);
    }
}

fn trim_ascii(line: &[u8]) -> &[u8] {
    let mut bytes = line;
    while bytes
        .last()
        .is_some_and(|b| *b == b'\n' || *b == b'\r' || *b == b' ')
    {
        bytes = &bytes[..bytes.len() - 1];
    }
    let mut start = 0;
    while start < bytes.len() && bytes[start] == b' ' {
        start += 1;
    }
    &bytes[start..]
}

#[cfg(test)]
mod tests {
    use super::{assuan_escape, keygrip_of};

    #[test]
    fn escapes_percent_and_newline() {
        assert_eq!(assuan_escape(b"s3cret%"), b"s3cret%25");
        assert_eq!(assuan_escape(b"a\nb"), b"a%0Ab");
    }

    #[test]
    fn strips_keygrip_prefix() {
        assert_eq!(
            keygrip_of(b"SETKEYINFO s/00112233445566778899AABBCCDDEEFF00112233"),
            "00112233445566778899AABBCCDDEEFF00112233"
        );
    }
}
