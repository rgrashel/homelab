#!/usr/bin/env python3
# power-lights.py (homelab stack openlinkhub; Rick 2026-11-21: "Power draw is good"): the front fans' lighting follows the
# GPUs' power draw, i.e. how hard the box is working, instead of a temperature. Every 2 s: the 4 cards' total draw as a share
# of their total power limit (nvidia-smi), mapped blue (<= 15 %, idle) -> purple (50 %) -> red (>= 85 %, full load), set as
# the colour of OpenLinkHub's "static" lighting on every fan channel of the iCUE LINK hub (API on 127.0.0.1:27003). The
# colour changes in 5 % steps and is written only when the step changes; the hub and its channels are looked up again
# after any API error (OpenLinkHub restarts), and the lighting is re-applied every 5 min in case the web UI changed it.
import json, subprocess, sys, time, urllib.request

API = "http://127.0.0.1:27003/api"
BLUE, PURPLE, RED = (0, 80, 255), (160, 0, 255), (255, 0, 0)


def call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body is not None else None)
    with urllib.request.urlopen(req, timeout=5) as r:
        d = json.load(r)
    if body is not None and d.get("status") != 1:
        raise RuntimeError("%s %s: %s" % (method, path, d))
    return d


def hub_and_channels():
    devs = call("GET", "/devices/")["devices"]
    hub = next(s for s, d in devs.items() if d.get("Product") == "iCUE LINK System Hub")
    chans = [int(c) for c, f in devs[hub]["GetDevice"]["devices"].items() if f.get("HasSpeed")]
    return hub, chans


def load_share():
    out = subprocess.run(["nvidia-smi", "--query-gpu=power.draw,power.limit", "--format=csv,noheader,nounits"],
                         capture_output=True, text=True, timeout=10).stdout
    rows = [[float(x) for x in line.split(",")] for line in out.strip().splitlines()]
    return sum(r[0] for r in rows) / sum(r[1] for r in rows)


def colour(share):
    mix = lambda a, b, t: tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))
    if share <= 0.15:
        return BLUE
    if share <= 0.50:
        return mix(BLUE, PURPLE, (share - 0.15) / 0.35)
    if share < 0.85:
        return mix(PURPLE, RED, (share - 0.50) / 0.35)
    return RED


def apply(hub, chans, rgb):
    c = {"red": rgb[0], "green": rgb[1], "blue": rgb[2], "brightness": 1}
    call("PUT", "/color/change", {"deviceId": hub, "profile": "static", "speed": 4, "startColor": c, "endColor": c})
    call("POST", "/color", {"deviceId": hub, "channelIds": chans, "profile": "static"})


def main():
    hub = chans = None
    last_step = None
    last_full = 0.0
    while True:
        try:
            if hub is None:
                hub, chans = hub_and_channels()
                last_step = None
                print("power-lights: hub %s, channels %s" % (hub, chans), flush=True)
            share = load_share()
            step = min(20, int(share * 20 + 0.5))  # 5 % steps
            if step != last_step or time.time() - last_full > 300:
                apply(hub, chans, colour(step / 20))
                last_step, last_full = step, time.time()
        except Exception as e:  # OpenLinkHub restarting, nvidia-smi busy: look the hub up again next round
            print("power-lights: %s: %s" % (type(e).__name__, e), file=sys.stderr, flush=True)
            hub = None
            time.sleep(10)
        time.sleep(2)


if __name__ == "__main__":
    main()
