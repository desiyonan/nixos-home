#!/usr/bin/env python3
# Drives pinentry-gaze without a camera or a real Secret Service.

import os
import signal
import socket
import subprocess
import sys
import tempfile
import textwrap
import time
from pathlib import Path


def write_exec(path: Path, body: str):
    path.write_text(body)
    path.chmod(0o755)


def wait_for_log(path: Path, line: str):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if path.exists() and line in path.read_text().splitlines():
            return
        time.sleep(0.01)
    raise SystemExit(f"timed out waiting for {line!r} in {path.name}")


def run(pinentry: str, env: dict, script: bytes) -> bytes:
    proc = subprocess.run(
        [pinentry],
        input=script,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env=env,
        timeout=10,
    )
    if proc.returncode != 0:
        raise SystemExit(f"pinentry exited {proc.returncode}: {proc.stderr!r}")
    return proc.stdout


def main():
    pinentry = sys.argv[1]
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        fallback_log = root / "fallback-getpin"
        write_exec(
            root / "fallback",
            textwrap.dedent(
                f"""\
                #!/bin/sh
                printf 'OK mock\\n'
                while IFS= read -r line; do
                  case "$line" in
                    GETPIN)
                      echo GETPIN >> {fallback_log}
                      printf 'D typed\\nOK\\n'
                      ;;
                    BYE)
                      printf 'OK\\n'
                      exit 0
                      ;;
                    *)
                      printf 'OK\\n'
                      ;;
                  esac
                done
                """
            ),
        )
        write_exec(
            root / "busctl",
            textwrap.dedent(
                """\
                #!/bin/sh
                printf 'aoao 1 "/item" 0\\n'
                """
            ),
        )
        write_exec(
            root / "secret-tool",
            textwrap.dedent(
                """\
                #!/bin/sh
                if [ "$1" = lookup ]; then
                  printf 's3cret%%\\n'
                  exit 0
                fi
                exit 1
                """
            ),
        )

        base = os.environ.copy()
        base.update(
            {
                "PINENTRY_GAZE_FALLBACK": str(root / "fallback"),
                "PINENTRY_GAZE_BUSCTL": str(root / "busctl"),
                "PINENTRY_GAZE_SECRET_TOOL": str(root / "secret-tool"),
                "DBUS_SESSION_BUS_ADDRESS": "unix:path=/absent",
                "DISPLAY": "",
                "WAYLAND_DISPLAY": "",
            }
        )

        write_exec(
            root / "fallback-late",
            textwrap.dedent(
                """\
                #!/bin/sh
                sleep 1
                printf 'OK mock\\n'
                while IFS= read -r line; do
                  case "$line" in
                    BYE)
                      printf 'OK\\n'
                      exit 0
                      ;;
                    *)
                      printf 'OK\\n'
                      ;;
                  esac
                done
                """
            ),
        )
        env = dict(base)
        env["PINENTRY_GAZE_FALLBACK"] = str(root / "fallback-late")
        proc = subprocess.Popen(
            [pinentry],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            env=env,
        )
        started = time.monotonic()
        greet = proc.stdout.readline()
        greet_dt = time.monotonic() - started
        if greet != b"OK Pleased to meet you\n" or greet_dt >= 0.4:
            proc.kill()
            raise SystemExit(
                f"greeting waited for the dialog: {greet_dt:.3f}s {greet!r}"
            )
        proc.stdin.write(b"SETKEYINFO s/00112233445566778899AABBCCDDEEFF00112233\n")
        proc.stdin.flush()
        started = time.monotonic()
        set_ok = proc.stdout.readline()
        set_dt = time.monotonic() - started
        proc.kill()
        proc.wait(timeout=2)
        if set_ok != b"OK\n" or set_dt >= 0.4:
            raise SystemExit(
                f"SETKEYINFO waited for the dialog: {set_dt:.3f}s {set_ok!r}"
            )

        write_exec(
            root / "busctl-empty",
            "#!/bin/sh\nprintf 'aoao 0 0\\n'\n",
        )
        env = dict(base)
        env["PINENTRY_GAZE_BUSCTL"] = str(root / "busctl-empty")
        env["PINENTRY_GAZE_SOCK"] = str(root / "missing.sock")
        out = run(
            pinentry,
            env,
            b"SETKEYINFO s/00112233445566778899AABBCCDDEEFF00112233\nGETPIN\nBYE\n",
        )
        if b"D typed\n" not in out:
            raise SystemExit(f"expected typed fallback, got {out!r}")
        if fallback_log.read_text().count("GETPIN") != 1:
            raise SystemExit("fallback GETPIN count mismatch for empty search")

        slow_fallback = root / "fallback-slow"
        release = root / "release-typed"
        write_exec(
            slow_fallback,
            textwrap.dedent(
                f"""\
                #!/bin/sh
                printf 'OK mock\\n'
                while IFS= read -r line; do
                  case "$line" in
                    GETPIN)
                      echo GETPIN >> {fallback_log}
                      while [ ! -f {release} ]; do sleep 0.05; done
                      printf 'D typed\\nOK\\n'
                      ;;
                    BYE)
                      printf 'OK\\n'
                      exit 0
                      ;;
                    *)
                      printf 'OK\\n'
                      ;;
                  esac
                done
                """
            ),
        )
        sock_path = root / "compare.sock"
        server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        server.bind(str(sock_path))
        server.listen(1)
        server.settimeout(5)
        env = dict(base)
        env["PINENTRY_GAZE_SOCK"] = str(sock_path)
        env["PINENTRY_GAZE_FALLBACK"] = str(slow_fallback)
        fallback_log.write_text("")
        proc = subprocess.Popen(
            [pinentry],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            env=env,
        )
        greet = proc.stdout.readline()
        if greet != b"OK Pleased to meet you\n":
            proc.kill()
            raise SystemExit(f"bad greeting {greet!r}")
        proc.stdin.write(b"SETKEYINFO s/00112233445566778899AABBCCDDEEFF00112233\n")
        proc.stdin.flush()
        if proc.stdout.readline() != b"OK\n":
            proc.kill()
            raise SystemExit("SETKEYINFO was not forwarded")
        proc.stdin.write(b"GETPIN\n")
        proc.stdin.flush()
        conn, _ = server.accept()
        # Hold the face result until the ready dialog has received GETPIN.
        # Otherwise face may win before the dialog starts, which is also valid.
        wait_for_log(fallback_log, "GETPIN")
        conn.sendall(b"OK\n")
        conn.close()
        reply = proc.stdout.readline() + proc.stdout.readline()
        proc.stdin.write(b"BYE\n")
        proc.stdin.flush()
        proc.wait(timeout=5)
        if reply != b"D s3cret%25\nOK\n":
            raise SystemExit(
                f"expected escaped secret, got {reply!r} stderr={proc.stderr.read()!r}"
            )
        if fallback_log.read_text().count("GETPIN") != 1:
            raise SystemExit("parallel face path should still open fallback GETPIN")
        server.close()

        # Face must also win while the dialog is still blocked before greeting.
        # Requiring GETPIN here would force authentication to wait for the UI.
        early_fallback = root / "fallback-before-greeting"
        early_started = root / "early-started"
        release_dialog = root / "release-dialog"
        write_exec(
            early_fallback,
            textwrap.dedent(
                f"""\
                #!/bin/sh
                echo STARTED > {early_started}
                while [ ! -f {release_dialog} ]; do sleep 0.01; done
                printf 'OK mock\\n'
                while IFS= read -r line; do
                  case "$line" in
                    GETPIN) printf 'D typed\\nOK\\n' ;;
                    BYE) printf 'OK\\n'; exit 0 ;;
                    *) printf 'OK\\n' ;;
                  esac
                done
                """
            ),
        )
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as early_server:
            early_sock = root / "early.sock"
            early_server.bind(str(early_sock))
            early_server.listen(1)
            early_server.settimeout(5)
            env = dict(base)
            env["PINENTRY_GAZE_SOCK"] = str(early_sock)
            env["PINENTRY_GAZE_FALLBACK"] = str(early_fallback)
            proc = subprocess.Popen(
                [pinentry],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                env=env,
                start_new_session=True,
            )
            try:
                if proc.stdout.readline() != b"OK Pleased to meet you\n":
                    raise SystemExit("early face greeting failed")
                proc.stdin.write(
                    b"SETKEYINFO s/00112233445566778899AABBCCDDEEFF00112233\n"
                )
                proc.stdin.flush()
                if proc.stdout.readline() != b"OK\n":
                    raise SystemExit("early face SETKEYINFO was not acknowledged")
                proc.stdin.write(b"GETPIN\nBYE\n")
                proc.stdin.flush()
                with early_server.accept()[0] as conn:
                    wait_for_log(early_started, "STARTED")
                    conn.sendall(b"OK\n")
                try:
                    reply, errors = proc.communicate(timeout=2)
                except subprocess.TimeoutExpired:
                    raise SystemExit("face reply waited for the dialog greeting")
                if proc.returncode != 0 or reply != b"D s3cret%25\nOK\nOK\n":
                    raise SystemExit(
                        f"expected face before dialog greeting, got {reply!r} {errors!r}"
                    )
            finally:
                release_dialog.touch()
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                proc.wait(timeout=2)

        hang_sock = root / "hang.sock"
        hang_server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        hang_server.bind(str(hang_sock))
        hang_server.listen(1)
        hang_server.settimeout(5)
        env = dict(base)
        env["PINENTRY_GAZE_SOCK"] = str(hang_sock)
        env["PINENTRY_GAZE_FALLBACK"] = str(root / "fallback")
        fallback_log.write_text("")
        out = run(
            pinentry,
            env,
            b"SETKEYINFO s/00112233445566778899AABBCCDDEEFF00112233\nGETPIN\nBYE\n",
        )
        if b"D typed\n" not in out:
            raise SystemExit(f"expected typed win while face hangs, got {out!r}")
        hang_server.close()

        # A dialog that ignores SIGTERM must not delay the passphrase.
        sticky = root / "fallback-sticky"
        write_exec(
            sticky,
            textwrap.dedent(
                f"""\
                #!/bin/sh
                trap '' TERM
                printf 'OK mock\\n'
                while IFS= read -r line; do
                  case "$line" in
                    GETPIN)
                      echo GETPIN >> {fallback_log}
                      exec sleep 30
                      ;;
                    BYE)
                      printf 'OK\\n'
                      exit 0
                      ;;
                    *)
                      printf 'OK\\n'
                      ;;
                  esac
                done
                """
            ),
        )
        quick_sock = root / "quick.sock"
        quick_server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        quick_server.bind(str(quick_sock))
        quick_server.listen(1)
        quick_server.settimeout(5)
        env = dict(base)
        env["PINENTRY_GAZE_SOCK"] = str(quick_sock)
        env["PINENTRY_GAZE_FALLBACK"] = str(sticky)
        fallback_log.write_text("")
        proc = subprocess.Popen(
            [pinentry],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            env=env,
        )
        if proc.stdout.readline() != b"OK Pleased to meet you\n":
            proc.kill()
            raise SystemExit("sticky fallback greeting failed")
        proc.stdin.write(b"SETKEYINFO s/00112233445566778899AABBCCDDEEFF00112233\n")
        proc.stdin.flush()
        if proc.stdout.readline() != b"OK\n":
            proc.kill()
            raise SystemExit("sticky SETKEYINFO was not forwarded")
        proc.stdin.write(b"GETPIN\n")
        proc.stdin.flush()
        conn, _ = quick_server.accept()
        wait_for_log(fallback_log, "GETPIN")
        conn.sendall(b"OK\n")
        conn.close()
        started = time.monotonic()
        reply = proc.stdout.readline() + proc.stdout.readline()
        elapsed = time.monotonic() - started
        proc.stdin.write(b"BYE\n")
        proc.stdin.flush()
        proc.wait(timeout=5)
        quick_server.close()
        if reply != b"D s3cret%25\nOK\n":
            raise SystemExit(f"expected fast face reply, got {reply!r}")
        if elapsed >= 1:
            raise SystemExit(f"face reply waited on the dialog: {elapsed:.3f}s")
        if fallback_log.read_text().count("GETPIN") != 1:
            raise SystemExit("sticky dialog should still receive GETPIN")

    print("ok")


if __name__ == "__main__":
    main()
