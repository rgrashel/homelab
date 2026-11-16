#!/usr/bin/env python3
"""runner-watch: posts CI runner trouble to Slack #loop-alerts (lab-lead's part of the agreed alert set, 2026-11-16).

Runs every 2 minutes (user timer on australia-dev, where gh-app-token gives the ground-control-app token).
Reads only GitHub's job data for the repos the app is installed on (the app cannot list org runners):
  * Runner lost:     a job that completed in the last 30 min whose annotations say the runner lost communication
                     with the server or received a shutdown signal. Names the runner, job and run.
  * CI queue stuck:  a job labelled "australia" still queued more than QUEUE_LIMIT_MIN minutes after it was created.
Each job is posted once (state in ~/.local/state/runner-watch/seen.json, pruned after 2 days).
Usage: runner-watch.py [--dry-run]   (--dry-run prints what it would post, posts nothing, records nothing)
"""
import datetime as dt, json, os, subprocess, sys, urllib.request

QUEUE_LIMIT_MIN = 15
LOST_MARKERS = ("lost communication with the server", "received a shutdown signal")
HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.expanduser("~/.local/state/runner-watch/seen.json")
GH = os.path.expanduser("~/.local/bin/gh")
DRY = "--dry-run" in sys.argv
now = dt.datetime.now(dt.timezone.utc)

def gh(path):
    return json.loads(subprocess.run([GH, "api", path], capture_output=True, text=True, check=True).stdout)

def ts(s):
    return dt.datetime.fromisoformat(s.replace("Z", "+00:00")) if s else None

def post(text):
    if DRY:
        print("WOULD POST:", text); return
    url = open(os.path.join(HERE, "secrets/loop_alerts_webhook")).read().strip()
    req = urllib.request.Request(url, data=json.dumps({"text": text}).encode(), headers={"Content-Type": "application/json"})
    urllib.request.urlopen(req, timeout=20).read()

try:
    seen = json.load(open(STATE))
except (OSError, ValueError):
    seen = {}
seen = {k: v for k, v in seen.items() if now.timestamp() - v < 2 * 86400}

repos = [r["full_name"] for r in gh("/installation/repositories?per_page=100")["repositories"]]
alerts = []
for repo in repos:
    # Queue stuck: jobs still waiting for a runner.
    for status in ("queued", "in_progress"):
        for run in gh(f"/repos/{repo}/actions/runs?status={status}&per_page=50")["workflow_runs"]:
            for job in gh(f"/repos/{repo}/actions/runs/{run['id']}/jobs?per_page=100")["jobs"]:
                if job["status"] != "queued" or "australia" not in job.get("labels", []):
                    continue
                waited = (now - ts(job["created_at"])).total_seconds() / 60
                key = f"queue:{job['id']}"
                if waited > QUEUE_LIMIT_MIN and key not in seen:
                    alerts.append((key, f"CI queue stuck: {repo} job \"{job['name']}\" has waited {waited:.0f} min for an australia runner "
                                        f"(workflow {run['name']}) {job['html_url']}"))
    # Runner lost: recently completed jobs whose annotations name a lost runner.
    since = (now - dt.timedelta(minutes=30)).strftime("%Y-%m-%dT%H:%M:%SZ")
    for run in gh(f"/repos/{repo}/actions/runs?status=completed&created=%3E%3D{since}&per_page=50")["workflow_runs"]:
        if run["conclusion"] not in ("failure", "cancelled"):
            continue
        for job in gh(f"/repos/{repo}/actions/runs/{run['id']}/jobs?per_page=100")["jobs"]:
            if job["conclusion"] not in ("failure", "cancelled") or f"lost:{job['id']}" in seen:
                continue
            notes = " ".join(a.get("message", "") for a in gh(f"/repos/{repo}/check-runs/{job['id']}/annotations"))
            if any(m in notes.lower() for m in LOST_MARKERS):
                alerts.append((f"lost:{job['id']}", f"Runner lost: {job.get('runner_name') or 'unknown runner'} dropped {repo} job "
                                                    f"\"{job['name']}\" (workflow {run['name']}) {job['html_url']}"))

for key, text in alerts:
    post(text)
    seen[key] = now.timestamp()
if not DRY:
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    json.dump(seen, open(STATE, "w"))
print(f"runner-watch: {len(repos)} repos, {len(alerts)} alert(s){' (dry run)' if DRY else ''}")
