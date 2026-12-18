#!/usr/bin/env python3
"""brief-check-watch: posts to Slack #loop-alerts when a v2 brief standards check (Sol call on the LiteLLM key
ground-control-v2-brief-check) takes longer than LIMIT_S. Asked by ground-control-lead in #leads 2026-12-18 after Rick set
the limit ("I just don't want the check to go over 2 mins"); only LiteLLM's spend log shows check times.

Runs every 5 minutes as a lab-lead user timer on tasmania. Reads LiteLLM_SpendLogs in the litellm-postgres container
(read-only query; no key values selected). Each slow call is posted once (state in ~/.local/state/brief-check-watch).
Usage: brief-check-watch.py [--dry-run]   (--dry-run prints what it would post, posts nothing, records nothing)
"""
import json, os, subprocess, sys, time, urllib.request

LIMIT_S = 120
HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.expanduser("~/.local/state/brief-check-watch/seen.json")
DRY = "--dry-run" in sys.argv
SQL = ("select s.request_id, to_char(s.\"startTime\" at time zone 'UTC','YYYY-MM-DD HH24:MI:SS'), "
       "round(extract(epoch from s.\"endTime\"-s.\"startTime\")::numeric,1), s.prompt_tokens, s.completion_tokens "
       "from \"LiteLLM_SpendLogs\" s join \"LiteLLM_VerificationToken\" v on v.token=s.api_key "
       "where v.key_alias='ground-control-v2-brief-check' and s.\"startTime\" > now()-interval '1 day' "
       f"and s.\"endTime\"-s.\"startTime\" > interval '{LIMIT_S} seconds' order by 2")

def post(text):
    if DRY:
        print("WOULD POST:", text); return
    url = open(os.path.join(HERE, "secrets/loop_alerts_webhook")).read().strip()
    req = urllib.request.Request(url, data=json.dumps({"text": text}).encode(), headers={"Content-Type": "application/json"})
    urllib.request.urlopen(req, timeout=20).read()

out = subprocess.run(["docker", "exec", "litellm-postgres", "psql", "-U", "litellm", "-d", "litellm", "-AtF", "|", "-c", SQL],
                     capture_output=True, text=True, check=True).stdout
try:
    seen = json.load(open(STATE))
except (OSError, ValueError):
    seen = {}
now = time.time()
seen = {k: v for k, v in seen.items() if now - v < 2 * 86400}
for line in filter(None, out.splitlines()):
    rid, start, secs, tin, tout = line.split("|")
    if rid in seen:
        continue
    post(f"[brief-check slow] A v2 brief standards check (Sol) took {secs} s at {start}Z, over the {LIMIT_S} s limit "
         f"({tin} tokens in, {tout} out). Source: LiteLLM spend log, key ground-control-v2-brief-check. Owner: @lab-lead reports, "
         f"@ground-control-lead owns the gate.")
    seen[rid] = now
if not DRY:
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    json.dump(seen, open(STATE, "w"))
print(f"brief-check-watch: {len(out.splitlines())} slow call(s) in the last day")
