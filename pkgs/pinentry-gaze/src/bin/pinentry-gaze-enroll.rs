//! Store one GPG passphrase in the calling user's Secret Service, once per
//! keygrip. Root keeps its own item on the root-only bus; this program does
//! not change uid. The collection must already be unlocked. The passphrase
//! is not written into the Nix store.
//!
//! Schema is org.nixos-home.pinentry-gaze. Items stored by pinentry-howdy-enroll
//! are not reused.

use std::env;
use std::fs::File;
use std::io::{self, BufRead, BufReader, IsTerminal, Read, Write};
use std::os::unix::io::AsRawFd;
use std::process::{Command, Stdio};

const SCHEMA: &str = "org.nixos-home.pinentry-gaze";
const TCSANOW: i32 = 0;
const ECHO: u32 = 0o000_010;

extern "C" {
    fn getuid() -> u32;
    fn geteuid() -> u32;
    fn tcgetattr(fd: i32, termios: *mut Termios) -> i32;
    fn tcsetattr(fd: i32, actions: i32, termios: *const Termios) -> i32;
}

#[derive(Clone, Copy)]
#[repr(C)]
struct Termios {
    c_iflag: u32,
    c_oflag: u32,
    c_cflag: u32,
    c_lflag: u32,
    c_line: u8,
    c_cc: [u8; 32],
    c_ispeed: u32,
    c_ospeed: u32,
}

impl Default for Termios {
    fn default() -> Self {
        Self {
            c_iflag: 0,
            c_oflag: 0,
            c_cflag: 0,
            c_lflag: 0,
            c_line: 0,
            c_cc: [0; 32],
            c_ispeed: 0,
            c_ospeed: 0,
        }
    }
}

fn secret_tool() -> String {
    env::var("PINENTRY_GAZE_SECRET_TOOL").unwrap_or_else(|_| {
        option_env!("PINENTRY_GAZE_SECRET_TOOL")
            .unwrap_or("secret-tool")
            .to_string()
    })
}

fn usage() -> ! {
    eprintln!(
        "usage: pinentry-gaze-enroll KEYGRIP...\n\
         Reads one passphrase and stores it for each 40-hex keygrip.\n\
         Root uses its own Secret Service. Other users use their session bus.\n\
         The collection must already be unlocked."
    );
    std::process::exit(2);
}

fn grips(args: &[String]) -> Vec<String> {
    if args.is_empty() {
        usage();
    }
    let mut out = Vec::new();
    for raw in args {
        let grip = raw.trim().to_ascii_uppercase();
        if grip.len() != 40 || !grip.chars().all(|c| c.is_ascii_hexdigit()) {
            eprintln!("not a keygrip: {raw}");
            std::process::exit(2);
        }
        out.push(grip);
    }
    out
}

fn read_tty_line(prompt: &str) -> io::Result<String> {
    eprint!("{prompt}");
    io::stderr().flush()?;
    let tty = File::open("/dev/tty")?;
    let fd = tty.as_raw_fd();
    let mut saved = Termios::default();
    let have_termios = unsafe { tcgetattr(fd, &mut saved) == 0 };
    if have_termios {
        let mut quiet = saved;
        quiet.c_lflag &= !ECHO;
        unsafe {
            tcsetattr(fd, TCSANOW, &quiet);
        }
    }
    let mut line = String::new();
    let result = BufReader::new(&tty).read_line(&mut line);
    if have_termios {
        unsafe {
            tcsetattr(fd, TCSANOW, &saved);
        }
    }
    eprintln!();
    result?;
    if line.ends_with('\n') {
        line.pop();
        if line.ends_with('\r') {
            line.pop();
        }
    }
    Ok(line)
}

fn read_secret() -> Vec<u8> {
    if io::stdin().is_terminal() {
        let first = read_tty_line("GPG passphrase: ").unwrap_or_else(|err| {
            eprintln!("{err}");
            std::process::exit(1);
        });
        let again = read_tty_line("Repeat: ").unwrap_or_else(|err| {
            eprintln!("{err}");
            std::process::exit(1);
        });
        if first != again {
            eprintln!("passphrases do not match");
            std::process::exit(1);
        }
        if first.is_empty() {
            eprintln!("empty passphrase");
            std::process::exit(1);
        }
        return first.into_bytes();
    }
    let mut data = Vec::new();
    let _ = io::stdin().read_to_end(&mut data);
    if data.ends_with(b"\n") {
        data.pop();
    }
    if data.is_empty() {
        eprintln!("empty passphrase");
        std::process::exit(1);
    }
    data
}

fn session_env() -> Vec<(String, String)> {
    let mut env: Vec<(String, String)> = env::vars().collect();
    let root_bus = env::var("PINENTRY_GAZE_ROOT_BUS")
        .unwrap_or_else(|_| "/run/pinentry-gaze/root.bus".to_string());
    if unsafe { geteuid() } == 0 {
        if !std::path::Path::new(&root_bus).exists() {
            eprintln!("root Secret Service is not running ({root_bus}).");
            std::process::exit(1);
        }
        set_env(
            &mut env,
            "DBUS_SESSION_BUS_ADDRESS",
            &format!("unix:path={root_bus}"),
        );
        set_env(&mut env, "HOME", "/root");
        env.retain(|(key, _)| key != "XDG_RUNTIME_DIR");
        return env;
    }
    let bus = format!("/run/user/{}/bus", unsafe { getuid() });
    if std::path::Path::new(&bus).exists() {
        set_env(
            &mut env,
            "DBUS_SESSION_BUS_ADDRESS",
            &format!("unix:path={bus}"),
        );
        return env;
    }
    if env
        .iter()
        .any(|(key, value)| key == "DBUS_SESSION_BUS_ADDRESS" && !value.is_empty())
    {
        return env;
    }
    eprintln!("no session bus at {bus}.\nOpen the graphical session and unlock the wallet first.");
    std::process::exit(1);
}

fn set_env(env: &mut Vec<(String, String)>, key: &str, value: &str) {
    if let Some((_, slot)) = env.iter_mut().find(|(k, _)| k == key) {
        *slot = value.to_string();
    } else {
        env.push((key.to_string(), value.to_string()));
    }
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let chosen = grips(&args);
    let env = session_env();
    let mut secret = read_secret();
    secret.push(b'\n');
    for grip in &chosen {
        let mut child = Command::new(secret_tool())
            .args([
                "store",
                "--label",
                &format!("GPG {grip}"),
                "xdg:schema",
                SCHEMA,
                "keygrip",
                grip,
            ])
            .env_clear()
            .envs(env.iter().cloned())
            .stdin(Stdio::piped())
            .spawn()
            .unwrap_or_else(|err| {
                eprintln!("{err}");
                std::process::exit(1);
            });
        if let Some(stdin) = child.stdin.as_mut() {
            if stdin.write_all(&secret).is_err() {
                eprintln!("failed to pass passphrase to secret-tool");
                std::process::exit(1);
            }
        }
        let status = child.wait().unwrap_or_else(|err| {
            eprintln!("{err}");
            std::process::exit(1);
        });
        if !status.success() {
            std::process::exit(status.code().unwrap_or(1));
        }
        eprintln!("stored {grip}");
    }
}
