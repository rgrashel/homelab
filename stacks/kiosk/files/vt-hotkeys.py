#!/usr/bin/env python3
"""Ctrl+Alt+F1..F6 switches consoles even inside the GNOME Kiosk session (2026-10-16).

GNOME Kiosk (the dashboard session on console 2) does not act on the console-switch shortcuts, so this service
watches every keyboard and runs chvt itself. It only listens (no grab): keys still reach the session, nothing
is recorded or logged except the switches. Rescans for keyboards every 10 s, so a replugged keyboard works."""
import glob, os, select, struct, subprocess, syslog, time

EV_KEY = 1
KEY_LEFTCTRL, KEY_RIGHTCTRL, KEY_LEFTALT, KEY_RIGHTALT = 29, 97, 56, 100
FKEYS = {59: 1, 60: 2, 61: 3, 62: 4, 63: 5, 64: 6}       # KEY_F1..KEY_F6 -> console number
EVENT = struct.Struct("llHHi")                           # struct input_event on 64-bit


def keyboards():
    """Event device paths whose handlers include kbd and that report the F1 key."""
    found, block = [], []
    with open("/proc/bus/input/devices") as f:
        text = f.read()
    for block in text.split("\n\n"):
        handlers = next((l for l in block.splitlines() if l.startswith("H: Handlers=")), "")
        keys = next((l for l in block.splitlines() if l.startswith("B: KEY=")), "")
        if "kbd" not in handlers or not keys:
            continue
        bits = int("".join(w.rjust(16, "0") for w in keys.split("=", 1)[1].split()), 16)
        if not bits >> 59 & 1:                           # no F1 key: not a real keyboard
            continue
        for word in handlers.split("=", 1)[1].split():
            if word.startswith("event"):
                found.append("/dev/input/" + word)
    return found


def main():
    syslog.openlog("vt-hotkeys")
    fds, held, last_scan = {}, set(), 0
    while True:
        if time.time() - last_scan > 10:
            wanted = set(keyboards())
            for path in list(fds):
                if path not in wanted:
                    os.close(fds.pop(path))
            for path in wanted - set(fds):
                try:
                    fds[path] = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
                except OSError:
                    pass
            last_scan = time.time()
        ready, _, _ = select.select(list(fds.values()), [], [], 10)
        for fd in ready:
            try:
                data = os.read(fd, EVENT.size * 64)
            except OSError:
                for p, f in list(fds.items()):
                    if f == fd:
                        os.close(fds.pop(p))
                continue
            for i in range(0, len(data) - EVENT.size + 1, EVENT.size):
                _, _, etype, code, value = EVENT.unpack_from(data, i)
                if etype != EV_KEY:
                    continue
                if value == 0:
                    held.discard(code)
                    continue
                if value == 1:
                    held.add(code)
                    ctrl = held & {KEY_LEFTCTRL, KEY_RIGHTCTRL}
                    alt = held & {KEY_LEFTALT, KEY_RIGHTALT}
                    if code in FKEYS and ctrl and alt:
                        vt = FKEYS[code]
                        subprocess.run(["chvt", str(vt)], check=False)
                        syslog.syslog("Ctrl+Alt+F%d: switched to console %d" % (vt, vt))


if __name__ == "__main__":
    main()
