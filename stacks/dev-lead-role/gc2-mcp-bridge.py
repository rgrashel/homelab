#!/usr/bin/env python3
"""Stdio-to-Streamable-HTTP MCP bridge for Ground Control v2 lead-tools.

Reads the Bearer token directly from GC2_TOKEN_FILE on each request so the secret
is never copied into mcp_config.json and picks up token rotations automatically.

Managed by homelab stack dev-lead-role since 2026-12-18 (was a hand-made file in rick's config). 2026-12-18: timeout
30 s -> 360 s (v2's check_brief runs Codex + Sol, 60-90 s at high; LiteLLM's MCP timeout is also 360 s), and a timeout
or connection error comes back as a JSON-RPC error for that request instead of killing the stdio process (shirelto-lead).
"""
import json
import os
import sys
import urllib.error
import urllib.request

MCP_URL = os.environ.get("GC2_MCP_URL", "https://gc2.lab.shirelto.com/mcp")
TOKEN_FILE = os.environ.get("GC2_TOKEN_FILE", "/home/lab-lead/handoff/gc2-lead-tools.token")


def read_token() -> str:
    with open(TOKEN_FILE, "r", encoding="utf-8") as f:
        return f.read().strip()


def forward(payload: bytes) -> bytes | None:
    req = urllib.request.Request(
        MCP_URL,
        data=payload,
        headers={
            "Content-Type": "application/json",
            "Accept": "application/json",
            "Authorization": "Bearer " + read_token(),
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=360) as resp:
            body = resp.read()
            return body if body.strip() else None
    except urllib.error.HTTPError as e:
        err_body = e.read().decode("utf-8", errors="replace")
        try:
            parsed = json.loads(payload.decode("utf-8"))
            req_id = parsed.get("id")
        except Exception:
            req_id = None
        if req_id is None:
            return None
        return json.dumps(
            {
                "jsonrpc": "2.0",
                "id": req_id,
                "error": {"code": -32000, "message": f"HTTP {e.code}: {err_body[:300]}"},
            }
        ).encode("utf-8")
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        try:
            req_id = json.loads(payload.decode("utf-8")).get("id")
        except Exception:
            req_id = None
        if req_id is None:
            return None
        return json.dumps(
            {"jsonrpc": "2.0", "id": req_id, "error": {"code": -32000, "message": f"bridge: {type(e).__name__}: {e}"[:300]}}
        ).encode("utf-8")


def main() -> None:
    for raw_line in sys.stdin:
        line = raw_line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            continue
        # MCP notifications (no id) expect no stdout response
        if "id" not in msg:
            try:
                forward(line.encode("utf-8"))
            except Exception:
                pass
            continue
        reply = forward(line.encode("utf-8"))
        if reply is not None:
            sys.stdout.write(reply.decode("utf-8").strip() + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
