#!/usr/bin/env python3
"""Log the power supply's own readings once a second, so a power cut leaves a record of the wall voltage and
the load in its last seconds. Since 2026-10-16 the supply is a Corsair HX1500i (USB 1b1c:1c1f), read through
the kernel's corsair-psu hwmon driver (read-only). Writes $PSU_LOG_DIR/YYYY-MM-DD.csv (default /var/lib/psu-log; ~/llm/psu-log links there) (UTC), flushed and
synced each line, same columns as the MSI-era files; efficiency_pct is empty because the Corsair does not
report input power through hwmon. The MSI-era version is kept as psu-log.py.bak-msi-20261016."""
import glob, os, sys, time
OUT = os.environ.get("PSU_LOG_DIR", "/var/lib/psu-log")
COLS = ["in0", "in1", "curr2", "in2", "curr3", "in3", "curr4", "power1", None, "temp1", "fan1"]

def find():
    for d in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        if open(d + "/name").read().strip() == "corsairpsu":
            return d
    raise SystemExit("Corsair supply (corsairpsu hwmon) not found")

def read(d, k):
    if k is None:
        return ""
    v = int(open("%s/%s_input" % (d, k)).read())
    scale = 1e6 if k.startswith("power") else (1 if k.startswith("fan") else 1000)
    return "%g" % round(v / scale, 3)

def main():
    os.makedirs(OUT, exist_ok=True)
    d = find()
    f, day = None, None
    while True:
        t = time.time()
        try:
            row = [read(d, k) for k in COLS]
        except Exception as e:
            print("read failed:", e, file=sys.stderr, flush=True); time.sleep(1); d = find(); continue
        today = time.strftime("%Y-%m-%d", time.gmtime(t))
        if today != day:
            if f: f.close()
            path = "%s/%s.csv" % (OUT, today); new = not os.path.exists(path)
            f = open(path, "a"); day = today
            if new: f.write("utc,ac_in_v,v12_v,v12_a,v5_v,v5_a,v3_v,v3_a,watts_out,efficiency_pct,temp_c,fan_rpm\n")
        f.write(time.strftime("%H:%M:%S", time.gmtime(t)) + "," + ",".join(row) + "\n")
        f.flush(); os.fsync(f.fileno())
        time.sleep(max(0, 1 - (time.time() - t)))

if __name__ == "__main__":
    main()
