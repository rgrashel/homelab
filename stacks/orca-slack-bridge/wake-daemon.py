#!/usr/bin/env python3
"""Host-side wake listener for orca-slack-bridge.

Receives newline-delimited JSON wake requests on ~/.local/state/orca-slack-bridge/wake.sock
and dispatches them to Orca via `orca-ide orchestration send --from slack-bridge`.
Supports chat_mode="home" | "new" | "dedicated" (one persistent dedicated Slack chat per bot,
keeping Home Chat completely clean of bridge payloads).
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
DEDICATED_FILE = os.path.join(STATE_DIR, "dedicated-chats.json")
ORCA_BIN = os.path.expanduser("~/.local/bin/orca-ide")
DEDICATED_LOCK = threading.Lock()


def _load_dedicated_map() -> dict:
    try:
        with open(DEDICATED_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
            return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def _save_dedicated_map(mapping: dict) -> None:
    tmp = DEDICATED_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(mapping, f, indent=2)
    os.chmod(tmp, 0o600)
    os.replace(tmp, DEDICATED_FILE)


def _list_open_bot_chats(orca_bot: str, server: str | None) -> list[dict]:
    cmd = [ORCA_BIN, "bot", "chats", "--bot", orca_bot, "--json"]
    if server:
        cmd.extend(["--environment", server])
    try:
        proc = subprocess.run(cmd, text=True, capture_output=True, timeout=15)
        parsed = json.loads((proc.stdout or "").strip())
        chats = ((parsed.get("result") or {}).get("chats")) or []
        return [c for c in chats if isinstance(c, dict) and not c.get("home") and not c.get("closed")]
    except Exception:
        return []


def _resolve_dedicated_chat(orca_bot: str, server: str | None, title: str, mapping: dict, key: str) -> str | None:
    saved_id = mapping.get(key)
    open_chats = _list_open_bot_chats(orca_bot, server)
    if saved_id and any(c.get("id") == saved_id for c in open_chats):
        return saved_id
    expected_titles = {title, f"slack-bridge: {title}"}
    matching = [c for c in open_chats if c.get("title") in expected_titles and c.get("id")]
    if matching:
        matching.sort(key=lambda c: c.get("lastActivityAt") or 0, reverse=True)
        chosen = matching[0]["id"]
        mapping[key] = chosen
        _save_dedicated_map(mapping)
        return chosen
    return None


def _run_send(orca_bot: str, subject: str, body: str, chat_arg: str | None, server: str | None) -> dict:
    cmd = [
        ORCA_BIN, "orchestration", "send",
        "--from", "slack-bridge",
        "--to", f"bot:{orca_bot}",
        "--type", "handoff",
        "--subject", subject,
        "--body-file", "-",
        "--json",
    ]
    if chat_arg:
        cmd.extend(["--chat", chat_arg])
    if server:
        cmd.extend(["--on", server])

    proc = subprocess.run(cmd, input=body, text=True, capture_output=True, timeout=25)
    out = (proc.stdout or "").strip()
    try:
        return json.loads(out)
    except Exception:
        return {"ok": proc.returncode == 0, "stderr": (proc.stderr or "").strip()[:300]}


def _dispatch_wake(orca_bot: str, subject: str, body: str, chat_mode: str, title: str, server: str | None) -> tuple[dict, str]:
    if chat_mode == "new":
        return _run_send(orca_bot, subject, body, "new", server), "new"
    if chat_mode != "dedicated":
        return _run_send(orca_bot, subject, body, None, server), "home"

    key = f"{server or 'local'}:{orca_bot}"
    with DEDICATED_LOCK:
        mapping = _load_dedicated_map()
        chat_id = _resolve_dedicated_chat(orca_bot, server, title, mapping, key)
        if chat_id:
            parsed = _run_send(orca_bot, subject, body, chat_id, server)
            if parsed.get("ok"):
                return parsed, f"dedicated:{chat_id}"
            # Saved chat may have been closed or deleted; drop and recreate below.
            mapping.pop(key, None)
            _save_dedicated_map(mapping)

        # Create the single dedicated Slack Bridge chat titled `title`; preserve event subject inside body.
        init_body = f"[{subject}]\n{body}" if subject and subject != title else body
        parsed = _run_send(orca_bot, title, init_body, "new", server)
        if parsed.get("ok"):
            new_id = _resolve_dedicated_chat(orca_bot, server, title, mapping, key)
            return parsed, f"dedicated:{new_id or 'created'}"
        return parsed, "dedicated:error"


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
        title = req.get("dedicated_chat_title", "Slack Bridge")
        server = req.get("server")

        parsed, target = _dispatch_wake(orca_bot, subject, body, chat_mode, title, server)
        msg_id = (parsed.get("result") or {}).get("messageId")
        ok = bool(parsed.get("ok"))
        print(f"wake bot={orca_bot} mode={target} ok={ok} id={msg_id or '-'}", flush=True)
        conn.sendall((json.dumps({"ok": ok, "messageId": msg_id, "chat": target, "error": parsed.get("error")}) + "\n").encode("utf-8"))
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
