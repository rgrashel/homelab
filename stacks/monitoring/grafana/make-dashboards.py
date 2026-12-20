#!/usr/bin/env python3
"""Generate the home lab Grafana dashboards. Edit this file, not the JSON. Usage: make-dashboards.py OUTDIR

  Home lab/overview.json  every server side by side (one repeated row per server)
  Servers/server.json     one server in detail, picked with the "server" drop-down
  Servers/kiosk.json      the big-panel screen for a monitor next to a server (?var-host=australia)
  Details/engine.json     vLLM engine detail for one server

Every query is filtered by instance="$host", so australia and greenland get the same panels by construction.
Sections a server has no data for (no GPUs, no engine, no UPS) are hidden by repeating their row over a variable
that is empty for that server. Per-server numbers (RAM size, disk size, GPU cap) come from metrics, not titles.
Derived from australia's tools/make-home.py (2026-10-16 .. 11-01)."""
import copy, json, os, re, sys

DS = {"type": "prometheus", "uid": "ddyfngn31dg5cf"}
H = 5
NEUTRAL = {"mode": "absolute", "steps": [{"color": "text", "value": None}]}
CORSAIR = 'chip=~".*1b1c:1c1f.*"'   # australia's Corsair supply; its USB address changes between boots: wrap in max()
I = 'instance="$host"'


def thr(*steps):
    return {"mode": "absolute", "steps": [{"color": c, "value": v} for c, v in steps]}


def targets(*pairs):
    out = []
    for i, p in enumerate(pairs):
        expr, legend = (p, None) if isinstance(p, str) else p
        t = {"refId": chr(65 + i), "expr": expr, "datasource": DS}
        if legend:
            t["legendFormat"] = legend
        out.append(t)
    return out


def soft(lo, hi=None):
    c = {"axisSoftMin": lo}
    if hi is not None:
        c["axisSoftMax"] = hi
    return {"custom": c}


def capline(v):
    return {"thresholds": thr(("transparent", None), ("red", v)), "custom": {"thresholdsStyle": {"mode": "line"}}}


def byname(name, **props):
    m = {"unit": "unit", "decimals": "decimals", "thresholds": "thresholds", "mappings": "mappings",
         "axis": "custom.axisPlacement", "line": "custom.lineStyle", "color": "color", "noValue": "noValue"}
    return {"matcher": {"id": "byName", "options": name}, "properties": [{"id": m[k], "value": v} for k, v in props.items()]}


class Dash:
    def __init__(self):
        self.panels, self.y, self.id, self.cur_row = [], 0, 0, None

    def nid(self):
        self.id += 1
        return self.id

    def row(self, title, repeat=None):
        r = {"id": self.nid(), "type": "row", "title": title, "collapsed": False,
             "gridPos": {"x": 0, "y": self.y, "w": 24, "h": 1}, "panels": []}
        if repeat:
            r["repeat"] = repeat
        self.panels.append(r)
        self.y += 1

    def panel(self, kind, title, x, w, h, tg, unit=None, desc=None, defaults=None, options=None, overrides=None,
              repeat=None):
        d = {"unit": unit} if unit else {}
        d["noValue"] = "not measured on this server"
        if defaults:
            d.update(copy.deepcopy(defaults))
        p = {"id": self.nid(), "type": kind, "title": title, "datasource": DS,
             "gridPos": {"x": x, "y": self.y, "w": w, "h": h},
             "targets": tg, "fieldConfig": {"defaults": d, "overrides": overrides or []}}
        if desc:
            p["description"] = desc
        if options:
            p["options"] = copy.deepcopy(options)
        self.panels.append(p)

    def charts(self, *specs, h=H):
        specs = copy.deepcopy(specs)
        n = len(specs)
        widths = [24 // n] * n
        for i in range(24 - sum(widths)):
            widths[i] += 1
        x = 0
        for (title, tg, kw), w in zip(specs, widths):
            self.panel(kw.pop("kind", "timeseries"), title, x, w, h, tg, **kw)
            x += w
        self.y += h

    def stats(self, specs, h, text):
        x = 0
        for (title, tg, kw), w in specs:
            kw = copy.deepcopy(kw)
            kw.pop("desc", None)
            kind = kw.pop("kind", "stat")
            kw.setdefault("options", {})["text"] = text
            self.panel(kind, title, x, w, h, tg, **kw)
            x += w
        assert x == 24, x
        self.y += h

    def write(self, path, uid, title, refresh, time_from, tags, variables, links=None):
        dash = {"uid": uid, "title": title, "tags": tags, "timezone": "browser", "refresh": refresh,
                "time": {"from": time_from, "to": "now"}, "schemaVersion": 39, "editable": False,
                "templating": {"list": variables}, "panels": self.panels, "links": links or []}
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            json.dump(dash, f, indent=1)
        print("%-28s %3d panels" % (path.split("/dashboards/")[-1], len([p for p in self.panels if p["type"] != "row"])))


# ---------- variables ----------
def qvar(name, query, label=None, hide=0, multi=False, include_all=False, regex="", current=None):
    v = {"name": name, "type": "query", "datasource": DS, "query": {"query": query, "refId": "v"},
         "definition": query, "refresh": 2, "hide": hide, "multi": multi, "includeAll": include_all,
         "regex": regex, "sort": 1, "options": []}
    if label:
        v["label"] = label
    if current:
        v["current"] = {"text": current, "value": current}
    return v


# Every server gets the same Server and Kiosk dashboards (Rick, 2026-11-09). Grafana 13 cannot hide a section that has
# no data in a file-provisioned (v1) dashboard, so panels a server cannot fill say "not measured on this server".
HOST = qvar("host", "label_values(node_boot_time_seconds, instance)", label="server", current="australia")
SIZE_VARS = [      # hidden: numbers for titles, read from the metrics
    qvar("gpu_cap", 'query_result(max(homelab:gpu_power_cap_watts{%s}))' % I, hide=2, regex="/.* ([0-9.]+) [0-9]+$/"),
]

# ---------- shared panel definitions ----------
UPDOWN = [{"type": "value", "options": {"0": {"text": "DOWN", "color": "red"}, "1": {"text": "Up", "color": "green"}}}]
VSTAT = {"colorMode": "value", "graphMode": "none", "textMode": "value", "orientation": "vertical"}

POWER_SOURCE = ("Power source", targets('max(ups_status{%s,flag="OB"})' % I),
                dict(defaults={"noValue": "no UPS data", "thresholds": thr(("#3d4148", None)),   # grey, not green, when unknown
                               "mappings": [{"type": "value", "options": {
                    "0": {"text": "Wall", "color": "green"}, "1": {"text": "BATTERY", "color": "red"}}}]},
                     options={"colorMode": "background", "graphMode": "none"}))
WALL = ("Wall Voltage / Draw", targets(("ups_input_volts{%s}" % I, "voltage"), ("ups_load_watts{%s}" % I, "draw")),
        dict(defaults={"noValue": "–"}, overrides=[
            byname("voltage", unit="volt", decimals=1, thresholds=thr(("red", None), ("green", 110), ("red", 130))),
            byname("draw", unit="watt", decimals=0, thresholds=thr(("green", None), ("orange", 1200), ("red", 1400)))],
            options=VSTAT))
ENGINE = ("Engine", targets(('max(up{job=~"engine|sglang",%s})' % I, "status"),
                            ('sum(rate(vllm:generation_tokens_total{%s}[20s]))' % I, "speed")),
          dict(defaults={"noValue": "no engine"}, overrides=[
              byname("status", mappings=UPDOWN),
              byname("speed", unit="suffix: tok/s", decimals=0, thresholds=NEUTRAL,
                     mappings=[{"type": "range", "options": {"from": 0, "to": 0.5, "result": {"text": "idle"}}}])],
              options=VSTAT))
HOTTEST = ("Hottest GPU", targets('max(DCGM_FI_DEV_GPU_TEMP{%s})' % I),
           dict(unit="celsius", defaults={"decimals": 0, "noValue": "no GPUs",
                                          "thresholds": thr(("green", None), ("orange", 80), ("red", 85))},
                options={"graphMode": "none"}))
CPU = ("CPU", targets('1 - avg(rate(node_cpu_seconds_total{%s,mode="idle"}[30s]))' % I),
       dict(unit="percentunit", defaults={"decimals": 1, "thresholds": thr(("green", None), ("orange", 0.8), ("red", 0.95))},
            options={"graphMode": "none"}))
def used_of_total(title, used_b, total_b, warn, crit):
    """Bar gauge: "used / total GiB" above a bar filled to the percent used (green, orange, red). The two sizes
    travel as labels (count_values), so the query is instant: one series, current values."""
    pct = "max((%s) / (%s))" % (used_b, total_b)
    expr = ('%s * on () group_left (used) count_values("used", round(max(%s) / 2^30))'
            ' * on () group_left (total) count_values("total", round(max(%s) / 2^30))' % (pct, used_b, total_b))
    tg = targets((expr, "${__field.labels.used} / ${__field.labels.total} GiB"))
    tg[0]["instant"] = True
    tg[0]["range"] = False
    return (title, tg, dict(kind="bargauge", unit="percentunit", defaults={
        "decimals": 0, "min": 0, "max": 1, "displayName": "${__field.labels.used} / ${__field.labels.total} GiB",
        "color": {"mode": "thresholds"}, "thresholds": thr(("green", None), ("orange", warn), ("red", crit))},
        options={"displayMode": "gradient", "orientation": "horizontal", "namePlacement": "top", "showUnfilled": True,
                 "valueMode": "color", "sizing": "auto", "minVizHeight": 10, "maxVizHeight": 40,
                 "reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}}))


RAM = used_of_total("RAM", "node_memory_MemTotal_bytes{%s} - node_memory_MemAvailable_bytes{%s}" % (I, I),
                    "node_memory_MemTotal_bytes{%s}" % I, 0.85, 0.95)
DISK = used_of_total("Disk", 'node_filesystem_size_bytes{%s,mountpoint="/"} - node_filesystem_avail_bytes{%s,mountpoint="/"}' % (I, I),
                     'node_filesystem_size_bytes{%s,mountpoint="/"}' % I, 0.8, 0.9)
UPTIME = ("Uptime", targets('max(time() - node_boot_time_seconds{%s})' % I),
          dict(unit="s", defaults={"thresholds": NEUTRAL}, options={"graphMode": "none"}))

TOKENS = ("Tokens per second", targets(
    ("sum(rate(vllm:generation_tokens_total{%s}[20s]))" % I, "whole engine"),
    ("1 / histogram_quantile(0.5, sum by (le) (rate(vllm:request_time_per_output_token_seconds_bucket{%s}[1m])))" % I,
     "one stream (typical)")), dict(unit="none", defaults=soft(0)))
TTFT = ("Time to first token", targets(
    ("histogram_quantile(0.5, sum by (le) (rate(vllm:time_to_first_token_seconds_bucket{%s}[1m])))" % I, "typical"),
    ("histogram_quantile(0.95, sum by (le) (rate(vllm:time_to_first_token_seconds_bucket{%s}[1m])))" % I, "slowest 5%")),
    dict(unit="s"))
REQUESTS = ("Requests running and waiting", targets(
    ("sum(vllm:num_requests_running{%s})" % I, "running"), ("sum(vllm:num_requests_waiting{%s})" % I, "waiting")),
    dict(unit="none"))
CACHE = ("Cache", targets(
    ("max(vllm:kv_cache_usage_perc{%s})" % I, "KV cache used"),
    ("sum(rate(vllm:prefix_cache_hits_total{%s}[1m])) / sum(rate(vllm:prefix_cache_queries_total{%s}[1m]))" % (I, I),
     "prompt reuse")), dict(unit="percentunit", defaults={"min": 0, "max": 1}))
GPU_POWER = ("GPU power (cap $gpu_cap W)", targets(
    ("max by (gpu) (DCGM_FI_DEV_POWER_USAGE{%s})" % I, "card {{gpu}}"), ("max(homelab:gpu_power_cap_watts{%s})" % I, "cap")),
    dict(unit="watt", defaults=soft(0), overrides=[byname("cap", color={"mode": "fixed", "fixedColor": "red"},
                                                           line={"fill": "dash", "dash": [10, 10]})]))
GPU_TEMP = ("GPU temperature", targets(("max by (gpu) (DCGM_FI_DEV_GPU_TEMP{%s})" % I, "card {{gpu}}")),
            dict(unit="celsius", defaults=capline(85)))
GPU_UTIL = ("GPU utilization", targets(("max by (gpu) (DCGM_FI_DEV_GPU_UTIL{%s})" % I, "card {{gpu}}")),
            dict(unit="percent", defaults={"min": 0, "max": 100}))
GPU_MEM = ("GPU memory used", targets(("max by (gpu) (DCGM_FI_DEV_FB_USED{%s}) * 2^20" % I, "card {{gpu}}")), dict(unit="bytes"))
CPU_MEM = ("CPU and memory busy", targets(
    ('1 - avg(rate(node_cpu_seconds_total{%s,mode="idle"}[30s]))' % I, "CPU"),
    ('max(1 - node_memory_MemAvailable_bytes{%s} / node_memory_MemTotal_bytes{%s})' % (I, I), "memory")),
    dict(unit="percentunit", defaults={"min": 0, "max": 1}))
CPU_TEMP = ("CPU temperature", targets((
    'max(node_hwmon_temp_celsius{%s,sensor="temp1"} * on (instance, chip) group_left '
    'max by (instance, chip) (node_hwmon_chip_names{%s,chip_name=~"k10temp|coretemp"}))' % (I, I), "CPU")),
    dict(unit="celsius", defaults=capline(95),
                 desc="AMD Tctl or Intel package temperature. Red line: 95 C, about where these processors throttle."))
MEM_TEMP = ("Memory temperature", targets((
    'max by (module) (label_replace(bmc_temperature_celsius{%s,sensor=~"DIMM.*"}, "module", "$1", "sensor", "DIMM(.*)_Temp"))' % I,
    "{{module}}")), dict(unit="celsius", defaults=capline(85),
                         desc="Each memory module, from the BMC. Red line: 85 C, where DDR5 starts slowing itself down."))
FANS = ("Fan speeds", targets(('max by (sensor) (bmc_fan_rpm{%s,sensor=~"CPU_FAN|CPU_OPT|CHA_FAN.*"}) > 0' % I, "{{sensor}}")),
        dict(unit="rpm", defaults=soft(0), desc="Fan headers with a fan on them, from the BMC."))
DRIVE_TEMP = ("Drive temperatures", targets((
    'max by (model) (label_replace(node_hwmon_temp_celsius{%s,chip=~"nvme_nvme[0-9]+",sensor="temp1"}, '
    '"device", "$1", "chip", "nvme_(nvme[0-9]+)") * on (instance, device) group_left (model) '
    '(topk by (instance, device) (1, timestamp(node_nvme_info{%s})) * 0 + 1))' % (I, I), "{{model}}")),
    dict(unit="celsius", desc="Named by model: nvme0/nvme1 numbering can swap between boots."))
NETWORK = ("Network (wired)", targets(
    ('sum(rate(node_network_receive_bytes_total{%s,device=~"enp.*"}[30s])) * 8' % I, "in"),
    ('sum(rate(node_network_transmit_bytes_total{%s,device=~"enp.*"}[30s])) * 8' % I, "out")), dict(unit="bps"))
WALL_V = ("Wall voltage", targets(("ups_input_volts{%s}" % I, "wall")),
          dict(unit="volt", defaults=dict(soft(105, 130), noValue="not measured on this server (no UPS link)")))
POWER_SPLIT = ("Wall, supply, GPUs", targets(
    ("ups_load_watts{%s}" % I, "wall"), ('max(node_hwmon_power_watt{%s,%s,sensor="power1"})' % (I, CORSAIR), "supply"),
    ("sum(DCGM_FI_DEV_POWER_USAGE{%s})" % I, "GPUs")), dict(unit="watt", defaults=soft(0),
    desc="Wall: the UPS's load reading. Supply: the Corsair supply's own output reading. Only the lines a server reports are drawn."))
RAIL_12V = ("12 V rail", targets(('max(node_hwmon_in_volts{%s,%s,sensor="in1"})' % (I, CORSAIR), "12 V")),
            dict(unit="volt", defaults=dict(soft(11.4, 12.6), decimals=2,
                                             noValue="not measured on this server (no Corsair supply link)")))
UPS_RT = ("UPS runtime", targets(("ups_battery_runtime_seconds{%s}" % I, "runtime")),
          dict(unit="s", defaults=dict(soft(0), noValue="not measured on this server (no UPS link)"),
               desc="How long the battery would last at the current load."))

LINKS = [{"title": "Servers", "type": "dashboards", "tags": ["homelab"], "asDropdown": True, "includeVars": True,
          "keepTime": True}]


def server(out):
    d = Dash()
    d.stats([(POWER_SOURCE, 3), (WALL, 3), (ENGINE, 3), (HOTTEST, 2), (CPU, 2), (RAM, 4), (DISK, 4), (UPTIME, 3)],
            3, {"titleSize": 12, "valueSize": 22})
    d.row("Engine"); d.charts(TOKENS, TTFT, REQUESTS, CACHE)
    d.row("GPUs"); d.charts(GPU_POWER, GPU_TEMP, GPU_UTIL, GPU_MEM)
    d.row("Host"); d.charts(CPU_MEM, CPU_TEMP, DRIVE_TEMP, NETWORK)
    d.row("Board (BMC)"); d.charts(MEM_TEMP, FANS)
    d.row("Power"); d.charts(WALL_V, POWER_SPLIT, RAIL_12V, UPS_RT)
    d.write(out + "/Servers/server.json", "server", "Server", "30s", "now-6h", ["homelab"],
            [HOST] + SIZE_VARS, LINKS)


KIOSK_HOSTS = {"australia": 350, "greenland": 300}   # server -> GPU power cap W (as homelab:gpu_power_cap_watts)


def kiosk(out):
    d = Dash()
    d.stats([(POWER_SOURCE, 3), (WALL, 4), (ENGINE, 4), (HOTTEST, 3), (CPU, 3), (RAM, 4), (UPTIME, 3)],
            4, {"titleSize": 16, "valueSize": 34})
    d.charts(TOKENS, REQUESTS, POWER_SPLIT, h=10)
    d.charts(GPU_POWER, GPU_TEMP, CPU_MEM, h=10)
    d.write(out + "/Servers/kiosk.json", "kiosk", "Kiosk", "5s", "now-1h", ["homelab", "kiosk"],
            [HOST] + SIZE_VARS, LINKS)
    # One fixed copy per server for the physical kiosk screens. Grafana shared (public) dashboards do not support
    # template variables, so $host/$gpu_cap would query nothing (2026-11-10: australia kiosk showed "not measured").
    for host, cap in KIOSK_HOSTS.items():
        fixed = Dash()
        fixed.panels = json.loads(json.dumps(d.panels).replace('instance=\\"$host\\"', 'instance=\\"%s\\"' % host)
                                  .replace("$gpu_cap", str(cap)))
        assert not re.search(r"\$(host|gpu_cap)\b", json.dumps(fixed.panels)), host   # every variable resolved
        fixed.write(out + "/Servers/kiosk-%s.json" % host, "kiosk-" + host, "Kiosk " + host, "5s", "now-1h",
                    ["homelab", "kiosk"], [])


POOL = ("DeepSeek pool: tokens per second, all engines", targets(
    ("sum(rate(vllm:generation_tokens_total[1m]))", "pool total (engines)"),
    ("sum by (instance) (rate(vllm:generation_tokens_total[1m]))", "{{instance}}"),
    ('sum(rate(litellm_output_tokens_metric_total{model="deepseek-v4.1-flash"}[5m]))', "LiteLLM endpoint (5 min avg)")),
    dict(unit="none", defaults=soft(0),
         desc="Not filtered by the host picker (an exception to this file's rule): the whole LiteLLM "
              "deepseek-v4.1-flash pool. Engine lines count tokens as they are generated; the LiteLLM line counts a "
              "request's tokens when it finishes, so it is averaged over 5 minutes."))


def engine(out):
    d = Dash()
    d.row("DeepSeek pool (all engines)")
    d.charts(POOL, h=8)
    d.row("One engine: $host")
    d.charts(TOKENS, TTFT, h=8)
    d.charts(REQUESTS, CACHE, h=8)
    d.charts(("Prompt tokens per second", targets(("sum(rate(vllm:prompt_tokens_total{%s}[1m]))" % I, "prompt")),
              dict(unit="none", defaults=soft(0))),
             ("Request time (end to end)", targets(
                 ("histogram_quantile(0.5, sum by (le) (rate(vllm:e2e_request_latency_seconds_bucket{%s}[5m])))" % I, "typical"),
                 ("histogram_quantile(0.95, sum by (le) (rate(vllm:e2e_request_latency_seconds_bucket{%s}[5m])))" % I, "slowest 5%")),
              dict(unit="s")),
             ("Requests finished", targets(("sum by (finished_reason) (increase(vllm:request_success_total{%s}[5m]))" % I,
                                            "{{finished_reason}}")), dict(unit="none", desc="Per 5 minutes, by how they ended.")),
             h=8)
    host = copy.deepcopy(HOST)
    host["query"] = {"query": "label_values(vllm:num_requests_running, instance)", "refId": "v"}
    host["definition"] = host["query"]["query"]
    d.write(out + "/Details/engine.json", "engine", "vLLM engine", "10s", "now-3h", ["homelab"], [host], LINKS)


def overview(out):
    d = Dash()
    H_ = 'instance="$h"'   # $h: the repeated row's server
    sub = lambda specs: [(t.replace("$host", "$h") if isinstance(t, str) else t,
                          json.loads(json.dumps(tg).replace("$host", "$h")), kw) for t, tg, kw in specs]
    d.row("$h", repeat="h")
    status = ("Status", targets('max(up{job=~"node.*",%s})' % H_),
              dict(defaults={"mappings": UPDOWN, "noValue": "DOWN"}, options={"colorMode": "background", "graphMode": "none"}))
    gpu_w = ("GPU power", targets('sum(DCGM_FI_DEV_POWER_USAGE{%s})' % H_),
             dict(unit="watt", defaults={"decimals": 0, "noValue": "–", "thresholds": NEUTRAL}, options={"graphMode": "none"}))
    specs = [(status, 3)] + [(s, w) for s, w in zip(sub([ENGINE, HOTTEST, CPU]), (3, 3, 2))] + \
            [(gpu_w, 3)] + [(s, w) for s, w in zip(sub([RAM, DISK, UPTIME]), (4, 3, 3))]
    fixed = []   # the per-server size variables are not available here: drop them from titles
    for (t, tg, kw), w in specs:
        fixed.append(((t, tg, kw), w))
    d.stats(fixed, 3, {"titleSize": 13, "valueSize": 24})
    hv = qvar("h", "label_values(node_boot_time_seconds, instance)", hide=2, multi=True, include_all=True)
    hv["current"] = {"text": ["All"], "value": ["$__all"]}
    d.write(out + "/Home lab/overview.json", "overview", "Home lab", "10s", "now-1h", ["homelab"], [hv], LINKS)



def systems(out):
    """Static facts about every server, one table per topic, rows = servers (Home lab/systems.json)."""
    d = Dash()
    def table(title, expr, cols, value=None, h=None, desc=None, widths=None, decimals=None):
        # cols: [(field, header)]; value: (header, unit) to keep the query's value as a column, else it is dropped.
        names = ["instance"] + [c for c, _ in cols] + (["Value"] if value else [])
        rename = {"instance": "server", **{c: hd for c, hd in cols}}
        if value: rename["Value"] = value[0]
        t = targets(expr); t[0].update(instant=True, range=False, format="table")
        ov = [byname(value[0], unit=value[1])] if value and value[1] else []
        hdr = {c: hd for c, hd in cols}
        for f, w in (widths or {}).items():
            ov.append({"matcher": {"id": "byName", "options": hdr.get(f, f)}, "properties": [{"id": "custom.width", "value": w}]})
        for f, n in (decimals or {}).items():
            ov.append({"matcher": {"id": "byName", "options": f}, "properties": [{"id": "decimals", "value": n}]})
        p = {"id": d.nid(), "type": "table", "title": title, "datasource": DS,
             "gridPos": {"x": 0, "y": d.y, "w": 24, "h": h or 5}, "targets": t,
             "fieldConfig": {"defaults": {"custom": {"align": "left"}, "noValue": "not reported"}, "overrides": ov},
             "options": {"showHeader": True, "cellHeight": "sm", "sortBy": [{"displayName": "server", "desc": False}]},
             "transformations": [{"id": "filterFieldsByName", "options": {"include": {"names": names}}},
                                 {"id": "organize", "options": {"indexByName": {n: i for i, n in enumerate(names)},
                                                                "renameByName": rename}}]}
        if desc: p["description"] = desc
        d.panels.append(p); d.y += p["gridPos"]["h"]
    d.row("Machine")
    table("Hardware", "node_dmi_info", [("system_vendor", "maker"), ("board_name", "board"),
                                        ("bios_version", "BIOS"), ("bios_date", "BIOS date")])
    table("CPU", "homelab_cpu_info", [("model", "model"), ("sockets", "sockets"), ("cores_per_socket", "cores"),
                                      ("threads", "threads"), ("max_mhz", "max MHz")],
          widths={"model": 420}, decimals={"max MHz": 0})
    d.row("Memory")
    table("Memory", "count by (instance, size, ranks, type, ecc) (homelab_memory_module_info)",
          [("size", "module size"), ("ranks", "ranks"), ("type", "type"), ("ecc", "ECC")], value=("modules", "none"),
          desc="From the kernel's EDAC driver. Speed, maker and part number are not read yet (they need the firmware tables).")
    table("Memory usable by the system", "node_memory_MemTotal_bytes", [], value=("usable", "bytes"),
          desc="What the kernel can use; the rest of the installed memory is reserved by firmware and devices.")
    table("Memory modules", "homelab_memory_module_info", [("controller", "controller"), ("locator", "slot"),
          ("size", "size"), ("ranks", "ranks"), ("type", "type"), ("ecc", "ECC")], h=16)
    d.row("GPUs")
    table("GPUs", "count by (instance, modelName, DCGM_FI_DRIVER_VERSION) (DCGM_FI_DEV_GPU_TEMP)",
          [("modelName", "model"), ("DCGM_FI_DRIVER_VERSION", "driver")], value=("cards", "none"), widths={"modelName": 480})
    table("GPU memory per card", "max by (instance, modelName) (DCGM_FI_DEV_FB_FREE + DCGM_FI_DEV_FB_USED + DCGM_FI_DEV_FB_RESERVED) * 2^20",
          [("modelName", "model")], value=("memory", "bytes"))
    d.row("Storage")
    table("Drives", 'max by (instance, device, model, firmware_revision) (node_nvme_info{state="live"})',
          [("device", "device"), ("model", "model"), ("firmware_revision", "firmware")], h=7)
    table("System drive", 'max by (instance) (node_filesystem_size_bytes{mountpoint="/"})', [], value=("size", "bytes"))
    d.row("Software")
    table("Operating system", "node_os_info", [("pretty_name", "OS")])
    table("Kernel", "node_uname_info", [("release", "kernel"), ("machine", "arch")])
    table("Up since boot", "max by (instance) (time() - node_boot_time_seconds)", [], value=("uptime", "s"))
    d.row("Network")
    table("Wired ports", 'max by (instance, device) (node_network_speed_bytes{device=~"enp.*"} * 8) > 0',
          [("device", "port")], value=("link speed", "bps"))
    d.write(out + "/Home lab/systems.json", "systems", "Systems", "5m", "now-1h", ["homelab"], [], LINKS)


def lead_keys(out):
    """The leads' keys and when each expires (Home lab/lead-keys.json; stack lead-keys, Rick 2026-12-20)."""
    d = Dash()
    def tbl(title, expr, names, rename, h, overrides=(), desc=None, sort="key"):
        t = targets(expr); t[0].update(instant=True, range=False, format="table")
        p = {"id": d.nid(), "type": "table", "title": title, "datasource": DS, "description": desc or "",
             "gridPos": {"x": 0, "y": d.y, "w": 24, "h": h}, "targets": t,
             "fieldConfig": {"defaults": {"custom": {"align": "left"}, "noValue": "none stored yet"}, "overrides": list(overrides)},
             "options": {"showHeader": True, "cellHeight": "sm", "sortBy": [{"displayName": sort, "desc": False}]},
             "transformations": [{"id": "filterFieldsByName", "options": {"include": {"names": names}}},
                                 {"id": "organize", "options": {"indexByName": {n: i for i, n in enumerate(names)},
                                                                "renameByName": rename}}]}
        d.panels.append(p); d.y += h
    tbl("Days left", "ceil((homelab:lead_key_expiry_timestamp_seconds - time()) / 86400)", ["key", "owner", "Value"],
        {"Value": "days left"}, 6, sort="days left",
        overrides=[{"matcher": {"id": "byName", "options": "days left"},
                    "properties": [{"id": "decimals", "value": 0},
                                   {"id": "thresholds", "value": thr(("red", None), ("orange", 3), ("green", 14))},
                                   {"id": "custom.cellOptions", "value": {"type": "color-background"}}]}],
        desc="Days until each key or certificate expires, rounded up. The owner lead is told in #leads at 14, 3, 2 and 1 days left and after expiry.")
    tbl("Lead keys", "homelab:lead_key_info", ["key", "kind", "owner", "users", "stored", "expires"], {}, 8,
        desc="Every key in stacks/lead-keys/keys.yaml. Leads read them on rick-dev in ~/.config/lead-keys/<key>, no sign-in. "
             "Secrets are stored encrypted in the homelab repo (backed up with it); certificates as plain files.")
    d.write(out + "/Home lab/lead-keys.json", "lead-keys", "Lead keys", "5m", "now-1h", ["homelab"], [], LINKS)

if __name__ == "__main__":
    out = sys.argv[1]
    overview(out); server(out); kiosk(out); engine(out); systems(out); lead_keys(out)
