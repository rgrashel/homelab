#!/usr/bin/env python3
"""Zero-token 3-second Slack poller for shirelto-lead (dev-lead-slack MCP; advances the read marker on delivery).
Written by dev-lead 2026-12-14; installed by stack dev-lead-role to ~/.config/shirelto-lead/slack-watch.py."""
import json
import sys
import threading
import urllib.request

MCP_URL = "http://100.111.97.35:8791/mcp"
INTERVAL_SEC = 3.0
PAYLOAD = json.dumps(
    {
        "jsonrpc": "2.0",
        "id": 1,
        "method": "tools/call",
        "params": {"name": "slack_read", "arguments": {}},
    }
).encode("utf-8")


def peek_once() -> str:
    req = urllib.request.Request(
        MCP_URL,
        data=PAYLOAD,
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=8) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    content = data.get("result", {}).get("content", [])
    return content[0].get("text", "") if content else ""


def main() -> int:
    stop = threading.Event()
    while not stop.is_set():
        try:
            text = peek_once().strip()
            if text and not text.lower().startswith("no new messages"):
                print("NEW_SLACK_MESSAGE_DETECTED")
                print(text)
                sys.stdout.flush()
                return 0
        except Exception:
            # Transient tailnet/server hiccup; keep polling quietly.
            pass
        stop.wait(INTERVAL_SEC)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
