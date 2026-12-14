#!/usr/bin/env python3
# power-lights.py (homelab stack openlinkhub; Rick 2026-11-21: "Power draw is good"): the front fans' lighting follows the
# GPUs' power draw, i.e. how hard the box is working, instead of a temperature. Every second: the cards' total draw as a share
# of their total power limit (nvidia-smi), averaged over ~20 s (power swings by 100+ W from second to second under load),
# mapped blue (<= 15 %, idle) -> purple (50 %) -> red (>= 85 %, full load). The lighting fades to that colour (Rick
# 2026-12-14: "can our code fade it to the new color?"): 5 times a second the shown colour moves a few steps toward it and
# is set as the colour of OpenLinkHub's "static" lighting on every fan channel of the iCUE LINK hub (API on
# 127.0.0.1:27003; a write takes ~0.09 s, measured on greenland); OpenLinkHub itself has no fade for a static colour. A
# colour is written only when it changes; the hub and its channels are looked up again after any API error (OpenLinkHub
# restarts), and the lighting is re-applied every 5 min in case the web UI changed it.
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


TICK = 0.2        # s between fade steps
SAMPLE = 1.0      # s between power readings
AVERAGE = 20.0    # s, time constant of the power average
LEVELS = 40       # target colour in 2.5 % steps of the averaged share
FADE_STEP = 6     # max change per colour channel per tick: a full blue->red change takes ~8 s


def main():
    hub = chans = None
    shown = None          # colour the fans show now (floats), None = unknown
    sent = None           # last colour written (ints)
    share = None
    last_sample = last_full = 0.0
    while True:
        try:
            if hub is None:
                hub, chans = hub_and_channels()
                sent = None
                print("power-lights: hub %s, channels %s" % (hub, chans), flush=True)
            now = time.time()
            if share is None or now - last_sample >= SAMPLE:
                s = load_share()
                share = s if share is None else share + (s - share) * min(1.0, (now - last_sample) / AVERAGE)
                last_sample = now
            target = colour(round(share * LEVELS) / LEVELS)  # whole levels, so a steady load means no writes
            if shown is None:
                shown = list(target)
            d = max(abs(t - c) for c, t in zip(shown, target))  # straight line toward the target, at most FADE_STEP a tick
            shown = list(target) if d <= FADE_STEP else [c + (t - c) * FADE_STEP / d for c, t in zip(shown, target)]
            rgb = tuple(round(c) for c in shown)
            if rgb != sent or now - last_full > 300:
                apply(hub, chans, rgb)
                sent = rgb
                if now - last_full > 300:
                    last_full = now
        except Exception as e:  # OpenLinkHub restarting, nvidia-smi busy: look the hub up again next round
            print("power-lights: %s: %s" % (type(e).__name__, e), file=sys.stderr, flush=True)
            hub = None
            time.sleep(10)
        time.sleep(TICK)


if __name__ == "__main__":
    main()
