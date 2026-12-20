#!/usr/bin/env bash
# Grant each lead's LiteLLM MCP key (alias <lead>-mcp) the github, lead_tools and grafana MCP servers (grafana: Rick
# 2026-12-20, read-only logs and metrics for every lead; granted by name like lead_tools).
# lead_tools is granted BY NAME: LiteLLM derives a config server's id from its settings, so the id
# changed when the route moved to ground-control v2 (2026-12-14) and the old id-based grants refused
# every lead with 403. pause_loop / resume_loop are ground-control-lead's alone (agreed in #leads 2026-12-14):
# every other lead key gets an explicit lead_tools allow-list without them (mcp_tool_permissions, keyed by
# server name, bare tool names). A tool v2 adds later is refused to those leads until it is added to LEAD_TOOLS.
# Runs inside the litellm container; the master key never leaves it.
set -euo pipefail
docker exec -i litellm python3 - <<'PY'
import os, json, urllib.request as u
mk = os.environ['LITELLM_MASTER_KEY']; base = 'http://127.0.0.1:4000'
def call(path, body=None):
    h = {'Authorization': 'Bearer ' + mk}
    if body is not None: h['content-type'] = 'application/json'
    r = u.Request(base + path, data=None if body is None else json.dumps(body).encode(), headers=h)
    try: return json.load(u.urlopen(r, timeout=20))
    except u.HTTPError as e: raise SystemExit(f"{path.split('?')[0]} -> {e.code} {e.read()[:300]!r}")
servers = call('/v1/mcp/server'); servers = servers if isinstance(servers, list) else servers.get('data', [])
github = [s['server_id'] for s in servers if (s.get('server_name') or s.get('alias')) == 'github']
# Every lead key (alias <lead>-mcp, <lead> ending in -lead), so a new lead gets github, lead_tools and grafana by
# itself (Rick 2026-12-20: Grafana known and available to existing and new leads). Retired leads are listed to skip.
RETIRED = {'ui-design-lead-mcp'}   # retired 2026-12-16
LEAD_TOOLS = ['check_brief', 'close_issue', 'edit_brief', 'hold_issue', 'lead_answer', 'lead_promote', 'open_brief',
              'release_issue', 'rerun_main', 'stop_run']   # v2's tools minus pause_loop, resume_loop
for k in call('/key/list?return_full_object=true&size=100').get('keys', []):
    a = k.get('key_alias') or ''
    if not a.endswith('-lead-mcp') or a in RETIRED: continue
    want = github + ['lead_tools', 'grafana']
    perm = {'mcp_servers': want}
    perm['mcp_tool_permissions'] = {} if k['key_alias'] == 'ground-control-lead-mcp' else {'lead_tools': LEAD_TOOLS}
    call('/key/update', {'key': k['token'], 'object_permission': perm})
    print('granted', k['key_alias'], want, 'lead_tools:', 'all' if not perm['mcp_tool_permissions'] else 'no pause/resume')
PY
