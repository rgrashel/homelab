#!/usr/bin/env python3
"""Stdio-to-Streamable-HTTP MCP bridge with a LiteLLM key header (homelab stack dev-lead-role).
agy starts MCP servers as commands; this forwards each JSON-RPC line to MCP_URL with x-litellm-api-key from KEY_FILE.
Same shape as rick's gc2-mcp-bridge.py, which dev-lead already uses for v2's lead-tools."""
import json, os, sys, urllib.error, urllib.request

URL = os.environ["MCP_URL"]
KEY = open(os.environ["KEY_FILE"]).read().strip()
SID = None

def forward(line):
    global SID
    h = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream", "x-litellm-api-key": "Bearer " + KEY}
    if SID: h["mcp-session-id"] = SID
    try:
        with urllib.request.urlopen(urllib.request.Request(URL, data=line, headers=h, method="POST"), timeout=60) as r:
            SID = r.headers.get("mcp-session-id") or SID
            body = r.read().decode("utf-8", "replace")
            if "text/event-stream" in (r.headers.get("content-type") or ""):
                out = [l[5:].strip() for l in body.splitlines() if l.startswith("data:")]
                return [o for o in out if o]
            return [body] if body.strip() else []
    except urllib.error.HTTPError as e:
        msg = f"HTTP {e.code}: {e.read()[:300].decode('utf-8', 'replace')}"
    except Exception as e:
        msg = str(e)
    try: rid = json.loads(line).get("id")
    except Exception: rid = None
    return [] if rid is None else [json.dumps({"jsonrpc": "2.0", "id": rid, "error": {"code": -32000, "message": msg}})]

for raw in sys.stdin.buffer:
    if raw.strip():
        for o in forward(raw.strip()):
            sys.stdout.write(o + "\n"); sys.stdout.flush()
