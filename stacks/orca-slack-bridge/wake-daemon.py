#!/usr/bin/env python3
"""Host-side wake listener for orca-slack-bridge.

Receives newline-delimited JSON wake requests on ~/.local/state/orca-slack-bridge/wake.sock
and dispatches them to Orca via `orca-ide orchestration send --from slack-bridge`.
Keeps the Docker bridge container completely isolated from the host.
"""
import json
import os
import signal
import socket
import subprocess
import sys
import threading

STATE_DIR = os.path.expanduser("~/.local/state/orca-slack-bridge")
WAKE_SOCK = os.path.join(STATE_DIR, "wake.sock")
ORCA_BIN = os.path.expanduser("~/.local/bin/orca-ide")


def handle_conn(conn: socket.socket) -> None:
    try:
        conn.settimeout(30.0)
        buf = b""
        while b"\n" not in buf:
            chunk = conn.recv(65536)
            if not chunk:
                return
            buf += chunk
        req = json.loads(buf.split(b"\n", 1)[0].decode("utf-8"))
        orca_bot = req["orca_bot"]
        subject = req.get("subject", "slack message")
        body = req.get("body", "")
        chat_mode = req.get("chat_mode", "home")
        server = req.get("server")

        cmd = [
            ORCA_BIN, "orchestration", "send",
            "--from", "slack-bridge",
            "--to", f"bot:{orca_bot}",
            "--type", "handoff",
            "--subject", subject,
            "--body-file", "-",
            "--json",
        ]
        if chat_mode == "new":
            cmd.extend(["--chat", "new"])
        if server:
            cmd.extend(["--on", server])

        proc = subprocess.run(cmd, input=body, text=True, capture_output=True, timeout=25)
        out = (proc.stdout or "").strip()
        try:
            parsed = json.loads(out)
        except Exception:
            parsed = {"ok": proc.returncode == 0, "stderr": (proc.stderr or "").strip()[:300]}

        msg_id = (parsed.get("result") or {}).get("messageId")
        ok = bool(parsed.get("ok"))
        print(f"wake bot={orca_bot} mode={chat_mode} ok={ok} id={msg_id or '-'}", flush=True)
        conn.sendall((json.dumps({"ok": ok, "messageId": msg_id, "error": parsed.get("error")}) + "\n").encode("utf-8"))
    except Exception as e:
        print(f"wake error: {e}", file=sys.stderr, flush=True)
        try:
            conn.sendall((json.dumps({"ok": False, "error": str(e)}) + "\n").encode("utf-8"))
        except Exception:
            pass
    finally:
        try:
            conn.close()
        except Exception:
            pass


def main() -> None:
    os.makedirs(STATE_DIR, mode=0o700, exist_ok=True)
    if os.path.exists(WAKE_SOCK):
        os.unlink(WAKE_SOCK)
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(WAKE_SOCK)
    os.chmod(WAKE_SOCK, 0o600)
    srv.listen(32)
    print(f"orca-slack-wake listening on {WAKE_SOCK}", flush=True)

    stop = False

    def _stop(_sig, _frame):
        nonlocal stop
        stop = True
        try:
            srv.close()
        except Exception:
            pass

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)

    while not stop:
        try:
            conn, _ = srv.accept()
        except OSError:
            break
        threading.Thread(target=handle_conn, args=(conn,), daemon=True).start()

    if os.path.exists(WAKE_SOCK):
        try:
            os.unlink(WAKE_SOCK)
        except OSError:
            pass


if __name__ == "__main__":
    main()
