#!/usr/bin/env bash
# Grant each lead's LiteLLM MCP key (alias <lead>-mcp) the github and lead_tools MCP servers.
# lead_tools is granted BY NAME: LiteLLM derives a config server's id from its settings, so the id
# changed when the route moved to ground-control v2 (2026-12-14) and the old id-based grants refused
# every lead with 403. Runs inside the litellm container; the master key never leaves it.
set -euo pipefail
docker exec -i litellm python3 - <<'PY'
import os, json, urllib.request as u
mk = os.environ['LITELLM_MASTER_KEY']; base = 'http://127.0.0.1:4000'
def call(path, body=None):
    r = u.Request(base + path, data=None if body is None else json.dumps(body).encode(),
                  headers={'Authorization': 'Bearer ' + mk, 'content-type': 'application/json'})
    return json.load(u.urlopen(r, timeout=20))
servers = call('/v1/mcp/server'); servers = servers if isinstance(servers, list) else servers.get('data', [])
github = [s['server_id'] for s in servers if (s.get('server_name') or s.get('alias')) == 'github']
leads = {'lab-lead-mcp', 'ground-control-lead-mcp', 'shirelto-lead-mcp', 'ui-design-lead-mcp'}
for k in call('/key/list?return_full_object=true&size=200').get('keys', []):
    if k.get('key_alias') not in leads: continue
    want = github + ['lead_tools']
    call('/key/update', {'key': k['token'], 'object_permission': {'mcp_servers': want}})
    print('granted', k['key_alias'], want)
PY
