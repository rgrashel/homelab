#!/usr/bin/env python3
"""Zero-dep stdio MCP proxy for Orca bots -> orca-slack-bridge Unix socket."""
import argparse
import json
import os
import socket
import sys


def call_bridge(sock_path: str, payload: dict) -> dict:
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(60.0)
        s.connect(sock_path)
        s.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        buf = b""
        while b"\n" not in buf:
            chunk = s.recv(65536)
            if not chunk:
                raise RuntimeError("bridge socket closed unexpectedly")
            buf += chunk
        return json.loads(buf.split(b"\n", 1)[0].decode("utf-8"))


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("--bot", required=True)
    p.add_argument("--sock", default=os.path.expanduser("~/.local/state/orca-slack-bridge/mcp.sock"))
    args = p.parse_args()

    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except Exception:
            continue
        rid = req.get("id")
        method = req.get("method")
        params = req.get("params") or {}

        if method == "initialize":
            resp = {
                "jsonrpc": "2.0",
                "id": rid,
                "result": {
                    "protocolVersion": params.get("protocolVersion", "2024-11-05"),
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": f"orca-slack-bridge:{args.bot}", "version": "1.0.0"},
                },
            }
        elif method == "notifications/initialized":
            continue
        elif method in ("ping", "tools/list", "tools/call"):
            try:
                br = call_bridge(args.sock, {"bot": args.bot, "id": rid, "method": method, "params": params})
                if "error" in br:
                    resp = {"jsonrpc": "2.0", "id": rid, "error": br["error"]}
                else:
                    resp = {"jsonrpc": "2.0", "id": rid, "result": br.get("result", {})}
            except Exception as e:
                resp = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32603, "message": str(e)}}
        elif rid is not None:
            resp = {"jsonrpc": "2.0", "id": rid, "error": {"code": -32601, "message": f"Unknown method {method}"}}
        else:
            continue

        if rid is not None:
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
