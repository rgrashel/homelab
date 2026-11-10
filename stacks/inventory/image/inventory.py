"""Write hardware facts as Prometheus text for node-exporter's textfile collector (/textfile/inventory.prom).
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
        "threads_per_core": cpu.get("Thread(s) per core", ""), "threads": cpu.get("CPU(s)", ""), "max_mhz": cpu.get("CPU max MHz", "")}))
    blocks = dmi("16,17")
    for a in [b for b in blocks if b["_kind"] == "array" and b.get("Use") == "System Memory"]:
        lines.append(line("homelab_memory_array_info", {"max_capacity": a.get("Maximum Capacity", ""),
            "slots": a.get("Number Of Devices", ""), "ecc": a.get("Error Correction Type", "")}))
    populated = 0
    for d in [b for b in blocks if b["_kind"] == "device"]:
        n = size_bytes(d.get("Size"))
        if not n: continue
        populated += 1
        loc = d.get("Locator", "")
        lines.append(line("homelab_memory_module_info", {"locator": loc, "bank": d.get("Bank Locator", ""), "size": d.get("Size", ""),
            "type": d.get("Type", ""), "speed": d.get("Speed", ""), "configured_speed": d.get("Configured Memory Speed", ""),
            "manufacturer": d.get("Manufacturer", ""), "part": d.get("Part Number", ""), "rank": d.get("Rank", ""),
            "form_factor": d.get("Form Factor", "")}))
        lines.append(line("homelab_memory_module_size_bytes", {"locator": loc}, n))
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
