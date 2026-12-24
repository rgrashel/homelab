#!/usr/bin/env python3
# power-lights.py (homelab stack openlinkhub; Rick 2026-11-21: "Power draw is good"): the front fans' lighting follows the
# GPUs' power draw, i.e. how hard the box is working, instead of a temperature. Every second: the cards' total draw as a share
# of their total power limit (nvidia-smi), averaged over ~20 s (power swings by 100+ W from second to second under load),
# mapped blue (<= 15 %, idle) -> purple (50 %) -> red (>= 85 %, full load). The lighting fades to that colour (Rick
# 2026-12-14: "can our code fade it to the new color?").
# How the colour reaches the fans: the fan channels of the iCUE LINK hub get OpenLinkHub's per-LED "led" profile once, and
# then 20 times a second the shown colour moves one small step toward the target and is written to every LED of every fan
# channel through the hub API (127.0.0.1:27003, POST /color/setLedData with save false: memory only, OpenLinkHub's own
# render loop shows it). Not the "static" profile: setting a static colour makes OpenLinkHub write black to every LED,
# wait 40 ms, then the colour (setDeviceColor in src/devices/lsh/lsh.go, 0.9.2 and 0.9.4), so a fade through it flashed at
# every step (Rick 2026-12-14: "quick flashing to the next gradient color"; the "led" path tested smooth: "THAT WORKS").
# A colour is written when it changes and again every 5 s; after any error the hub is looked up again (OpenLinkHub
# restarts) and the "led" profile set again.
import json, math, subprocess, sys, time, urllib.request

API = "http://127.0.0.1:27003/api"
BLUE, PURPLE, RED = (0, 80, 255), (160, 0, 255), (255, 0, 0)
LIGHTING_MODE = "tree"   # "christmas" for rotating rings, "power" for the GPU fade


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


def setup(hub, chans):  # the "led" profile on the fan channels; returns each channel's LED count
    leds = {ch: len(call("POST", "/color/getLedData", {"deviceId": hub, "channelId": ch, "subDeviceId": 0})["data"]) for ch in chans}
    call("POST", "/color", {"deviceId": hub, "channelIds": chans, "profile": "led"})
    return leds


def apply(hub, leds, rgb):
    c = {"red": rgb[0], "green": rgb[1], "blue": rgb[2], "brightness": 1}
    for ch, n in leds.items():
        call("POST", "/color/setLedData", {"deviceId": hub, "channelId": ch, "subDeviceId": 0,
                                           "colorZones": {str(i): c for i in range(n)}, "save": False})


SAMPLE = 1.0      # s between power readings
AVERAGE = 20.0    # s, time constant of the power average
LEVELS = 40       # target colour in 2.5 % steps of the averaged share
FADE_TIME = 8.0   # s for a full blue -> red change
REFRESH = 5.0     # s: the colour is written again this often even when unchanged


TICK = 0.05       # s between fade steps

# Native QX layout from OpenLinkHub's overview.js, 34 LEDs, subDevice=false.
# Both outer rings carry the ribbon. The two smaller rings turn back slowly.
RINGS = ((0, 12), (12, 12), (24, 6), (30, 4))
SCARLET, HOLLY = (255, 0, 3), (0, 248, 8)
IVORY, CANDLE = (255, 216, 164), (255, 177, 85)
RIBBON = ((0, SCARLET), (.18, SCARLET), (.25, IVORY), (.32, HOLLY),
          (.68, HOLLY), (.75, CANDLE), (.82, SCARLET), (1, SCARLET))
CHRISTMAS_TICK = .04   # 25 frames per second


def ribbon(position, light):
    x = position % 1
    for (lo, a), (hi, b) in zip(RIBBON, RIBBON[1:]):
        if x <= hi:
            t = (x - lo) / (hi - lo)
            t = t * t * (3 - 2 * t)
            return tuple(round(light * (v + (w - v) * t)) for v, w in zip(a, b))


def christmas_frame(seconds, fan):
    # Offset the three fans by a third of a turn. The middle one runs in reverse.
    direction = -1 if fan % 2 else 1
    phase = seconds / 9 + .04 * math.sin(math.tau * seconds / 18)
    glow = .95 + .05 * math.cos(math.tau * (seconds / 7 - fan / 3))
    pixels = {}
    for start, n in RINGS:
        inner = n < 12
        rotation = fan / 3 + direction * phase * (-.5 if inner else 1)
        for i in range(n):
            r, g, b = ribbon(i / n - rotation, glow * (.94 if inner else 1))
            pixels[str(start + i)] = dict(red=r, green=g, blue=b, brightness=1)
    return pixels


def tree_frame(seconds, fan):
    # Fixed bulbs on three blinking strings. Opposite bulbs blink half a
    # cycle apart so each fan stays bright, even when two strings coincide.
    outer = (SCARLET, HOLLY, (255, 125, 0), SCARLET, (0, 52, 255), HOLLY)
    inner = (IVORY, SCARLET, HOLLY, IVORY, SCARLET, HOLLY)
    pixels = {}
    for start, n in RINGS:
        for i in range(n):
            bulb = i // 2 if n == 12 else i
            strand = bulb % 3
            period = (2.8, 3.5, 4.0)[strand]
            offset = (0, .31, .13)[strand] + .23 * fan + (.25 if n < 12 else 0)
            phase = (seconds / period + offset + .5 * (bulb // 3)) % 1
            # A short dark blink with 120 ms edges like a filament bulb.
            distance = min(phase, 1 - phase) * period
            level = min(1, max(0, (distance - .28) / .12))
            colors = outer if n == 12 else inner
            r, g, b = (round(c * level) for c in colors[(bulb + 2 * fan) % 6])
            pixels[str(start + i)] = dict(red=r, green=g, blue=b, brightness=1)
    return pixels


def christmas(frame):
    while True:
        try:
            devices = call("GET", "/devices/")["devices"]
            hub = next(k for k, d in devices.items() if d["Product"] == "iCUE LINK System Hub")
            fans = sorted(int(c) for c, f in devices[hub]["GetDevice"]["devices"].items()
                          if f.get("name") == "iCUE LINK QX RGB" and f.get("rgb") == "led")
            if not fans:
                raise RuntimeError("No QX fans on the per-LED profile")
            channels = [dict(deviceId=hub, channelId=c, subDeviceId=0) for c in fans]
            if any(len(call("POST", "/color/getLedData", ch)["data"]) != 34 for ch in channels):
                raise RuntimeError("Unexpected QX layout")
            print("Christmas lighting", LIGHTING_MODE, "on QX channels", fans, flush=True)
            while True:
                start = time.monotonic()
                # All blink and rotation periods divide 252 s on both hosts.
                seconds = time.time() % 252
                for index, ch in enumerate(channels):
                    call("POST", "/color/setLedData",
                         dict(ch, colorZones=frame(seconds, index), save=False))
                time.sleep(max(0, CHRISTMAS_TICK - (time.monotonic() - start)))
        except Exception as e:
            print("Christmas lighting:", type(e).__name__, file=sys.stderr, flush=True)
            time.sleep(10)


def main():
    hub = leds = None
    shown = None          # colour the fans show now (floats), None = unknown
    sent = None           # last colour written (ints)
    share = None
    last_sample = last_write = 0.0
    while True:
        try:
            if hub is None:
                hub, chans = hub_and_channels()
                sent = None
                leds = setup(hub, chans)
                print("power-lights: hub %s, LEDs per channel %s" % (hub, leds), flush=True)
            now = time.time()
            if share is None or now - last_sample >= SAMPLE:
                s = load_share()
                share = s if share is None else share + (s - share) * min(1.0, (now - last_sample) / AVERAGE)
                last_sample = now
            target = colour(round(share * LEVELS) / LEVELS)  # whole levels, so a steady load means few writes
            if shown is None:
                shown = list(target)
            step = 255 * TICK / FADE_TIME
            d = max(abs(t - c) for c, t in zip(shown, target))  # straight line toward the target, at most step a tick
            shown = list(target) if d <= step else [c + (t - c) * step / d for c, t in zip(shown, target)]
            rgb = tuple(round(c) for c in shown)
            if rgb != sent or now - last_write > REFRESH:
                apply(hub, leds, rgb)
                sent, last_write = rgb, now
            time.sleep(TICK)
        except Exception as e:  # OpenLinkHub restarting, nvidia-smi busy: look the hub up again in 10 s
            print("power-lights: %s: %s" % (type(e).__name__, e), file=sys.stderr, flush=True)
            hub = None
            time.sleep(10)


if __name__ == "__main__":
    if LIGHTING_MODE == "tree":
        christmas(tree_frame)
    elif LIGHTING_MODE == "christmas":
        christmas(christmas_frame)
    elif LIGHTING_MODE == "power":
        main()
    else:
        raise ValueError("Unknown lighting mode")
