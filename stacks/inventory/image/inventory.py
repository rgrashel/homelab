"""Write hardware facts as Prometheus text for node-exporter's textfile collector (/textfile/inventory.prom).
CPU from lscpu; memory modules from the kernel's EDAC driver.
  homelab_cpu_info{model,vendor,sockets,cores_per_socket,threads_per_core,threads,max_mhz} 1
  homelab_memory_array_info{max_capacity,slots,ecc} 1           (dmidecode type 16)
  homelab_memory_module_info{locator,bank,size,type,speed,configured_speed,manufacturer,part,rank,form_factor} 1
  homelab_memory_module_size_bytes{locator} <bytes>              (type 17, populated slots only)
  homelab_memory_slots_populated <n>, homelab_inventory_last_run_timestamp_seconds <unix>"""
import json, re, subprocess, sys, time, os

def esc(v): return str(v).replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").strip()
def line(name, labels, value=1):
    lab = ",".join(f'{k}="{esc(v)}"' for k, v in labels.items())
    return f"{name}{{{lab}}} {value}" if labels else f"{name} {value}"

def dmi(types):
    out = subprocess.run(["dmidecode", "-t", types], capture_output=True, text=True, check=True).stdout
    blocks = []
    for blk in out.split("\n\n"):
        if "Handle " not in blk: continue
        d = {}
        for l in blk.splitlines():
            m = re.match(r"^\t([^\t:][^:]*):\s*(.*)$", l)
            if m: d[m.group(1).strip()] = m.group(2).strip()
        d["_kind"] = "array" if "Physical Memory Array" in blk else "device" if "Memory Device" in blk else ""
        blocks.append(d)
    return blocks

def size_bytes(s):
    m = re.match(r"(\d+)\s*(KB|MB|GB|TB)", s or "")
    return int(m.group(1)) * {"KB": 1 << 10, "MB": 1 << 20, "GB": 1 << 30, "TB": 1 << 40}[m.group(2)] if m else 0

def run():
    lines = []
    cpu = {e["field"].rstrip(":"): e["data"] for e in json.loads(subprocess.run(["lscpu", "-J"], capture_output=True, text=True).stdout)["lscpu"]}
    lines.append(line("homelab_cpu_info", {"model": cpu.get("Model name", ""), "vendor": cpu.get("Vendor ID", ""),
        "sockets": cpu.get("Socket(s)", ""), "cores_per_socket": cpu.get("Core(s) per socket", ""),
        "threads_per_core": cpu.get("Thread(s) per core", ""), "threads": cpu.get("CPU(s)", ""), "max_mhz": cpu.get("CPU max MHz", "").split(".")[0]}))
    # Memory modules from the kernel's EDAC driver (no special access; ECC platforms only): slot, size, type, ECC mode.
    # Speed, maker and part number would need the firmware's DMI tables (dmidecode), which this container cannot read.
    import glob
    # EDAC lists ranks (chip-select rows), not modules: a dual-rank module appears once per row on the same channel.
    # Group by (controller, channel) and add the sizes. Type and ECC mode are only trusted from AMD's driver (mc_name
    # like "F1Ah_M08h"); Intel client drivers (tasmania) misreport them, so those report sizes only.
    mods = {}
    for d in sorted(glob.glob("/sys/devices/system/edac/mc/mc*/rank*") + glob.glob("/sys/devices/system/edac/mc/mc*/dimm*")):
        rd = lambda f, d=d: (open(os.path.join(d, f)).read().strip() if os.path.exists(os.path.join(d, f)) else "")
        mb = int(rd("size") or 0)
        if not mb: continue
        mc = os.path.dirname(d); mc_name = open(os.path.join(mc, "mc_name")).read().strip() if os.path.exists(os.path.join(mc, "mc_name")) else ""
        trusted = bool(re.match(r"F[0-9A-F]+h_M", mc_name))
        ch = re.search(r"channel\s*(\d+)", rd("dimm_location"))
        key = (os.path.basename(mc), ch.group(1) if ch else rd("dimm_location"))
        m = mods.setdefault(key, {"mb": 0, "ranks": 0, "type": rd("dimm_mem_type") if trusted else "",
                                   "ecc": rd("dimm_edac_mode") if trusted else ""})
        m["mb"] += mb; m["ranks"] += 1
    populated = len(mods)
    for (mc, ch), m in sorted(mods.items(), key=lambda kv: (kv[0][0], int(kv[0][1]) if kv[0][1].isdigit() else 0)):
        loc = f"channel {ch}"
        lines.append(line("homelab_memory_module_info", {"locator": loc, "size": f"{m['mb'] // 1024} GB", "type": m["type"],
            "ecc": m["ecc"], "ranks": m["ranks"], "controller": mc}))
        lines.append(line("homelab_memory_module_size_bytes", {"locator": loc, "controller": mc}, m["mb"] << 20))
    lines.append(line("homelab_memory_slots_populated", {}, populated))
    lines.append(line("homelab_inventory_last_run_timestamp_seconds", {}, int(time.time())))
    tmp = "/textfile/.inventory.prom.tmp"
    with open(tmp, "w") as f: f.write("\n".join(lines) + "\n")
    os.chmod(tmp, 0o644); os.replace(tmp, "/textfile/inventory.prom")
    print(f"inventory: cpu {cpu.get('Model name')!r}, {populated} memory modules", flush=True)

every = int(sys.argv[sys.argv.index("--every") + 1]) if "--every" in sys.argv else 0
while True:
    try: run()
    except Exception as e: print(f"inventory: failed: {e}", flush=True)
    if not every: break
    time.sleep(every)
