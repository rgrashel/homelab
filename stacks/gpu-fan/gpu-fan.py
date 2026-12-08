#!/usr/bin/env python3
# GPU fan curve (homelab stack gpu-fan). Rick 2026-12-08: "Set the curve more aggressive."
# Why: under the BRRR bench the driver's own curve kept the Max-Q blowers at 35-53 % while GPU0 reached 82 C.
# Sets each card's fan from its temperature every 2 s through NVML (needs root). Up at once, down at most 2 %/tick.
# Any NVML error, a stop or a crash (ExecStopPost runs --restore) hands the fans back to the driver's automatic curve.
import ctypes as C, signal, sys, time

CURVE = [(45, 30), (55, 40), (65, 60), (72, 80), (78, 100)]  # (temp C, fan %), linear in between, clamped at the ends
TICK, STEP_DOWN = 2.0, 2

n = C.CDLL("libnvidia-ml.so.1")
def ok(rc, what):
    if rc != 0: raise RuntimeError(f"{what}: NVML error {rc}")

def handles():
    cnt = C.c_uint(); ok(n.nvmlDeviceGetCount_v2(C.byref(cnt)), "count"); hs = []
    for i in range(cnt.value):
        h = C.c_void_p(); ok(n.nvmlDeviceGetHandleByIndex_v2(i, C.byref(h)), "handle")
        f = C.c_uint(); ok(n.nvmlDeviceGetNumFans(h, C.byref(f)), "fans"); hs.append((i, h, f.value))
    return hs

def restore(hs):
    for i, h, fans in hs:
        for f in range(fans): n.nvmlDeviceSetDefaultFanSpeed_v2(h, f)

def target(t):
    if t <= CURVE[0][0]: return CURVE[0][1]
    for (t0, f0), (t1, f1) in zip(CURVE, CURVE[1:]):
        if t <= t1: return round(f0 + (f1 - f0) * (t - t0) / (t1 - t0))
    return CURVE[-1][1]

def main():
    ok(n.nvmlInit_v2(), "init"); hs = handles()
    if "--restore" in sys.argv: restore(hs); print("gpu-fan: fans back on the driver curve"); return
    def stop(*_): restore(hs); sys.exit(0)
    signal.signal(signal.SIGTERM, stop); signal.signal(signal.SIGINT, stop)
    cur = {}
    try:
        while True:
            for i, h, fans in hs:
                t = C.c_uint(); ok(n.nvmlDeviceGetTemperature(h, 0, C.byref(t)), "temp")
                want = target(t.value); have = cur.get(i, 100)
                new = want if want >= have else max(want, have - STEP_DOWN)
                if new != cur.get(i):
                    for f in range(fans): ok(n.nvmlDeviceSetFanSpeed_v2(h, f, new), "set fan")
                    cur[i] = new
            time.sleep(TICK)
    except Exception as e:
        print(f"gpu-fan: {e}; restoring the driver curve", flush=True); restore(hs); sys.exit(1)

main()
