#!/usr/bin/env bash
# Replace an exposed LiteLLM key with a new one that has the same settings (Rick 2026-12-20: "Sure go ahead and replace
# those", the rick-dev and shirelto-lead-mcp keys exposed in the quiet-inbox test).
#   rotate-key.sh new <alias> > <file>   renames the old key's alias to <alias>-replaced-<date>, creates a new key named
#                                        <alias> with the same models, metadata and MCP permissions; the new key goes to
#                                        stdout only (redirect it to a mode-600 file, never to a terminal). The old key
#                                        keeps working until it is blocked.
#   rotate-key.sh block <alias>-replaced-<date>   blocks the old key (reversible: /key/unblock).
# Runs inside the litellm container; the master key never leaves it. Prints no key to stderr.
set -euo pipefail
op=${1:?new|block}; alias=${2:?alias}
[[ $alias =~ ^[a-z0-9-]+$ ]] || { echo "bad alias" >&2; exit 1; }
[ "$op" = new ] && [ -t 1 ] && { echo "refused: stdout is a terminal; redirect it to a file" >&2; exit 1; }
docker exec -i -e OP="$op" -e ALIAS="$alias" -e DAY="$(date -u +%Y%m%d)" litellm python3 - <<'PY'
import os, sys, json, hashlib, urllib.request as u
mk = os.environ['LITELLM_MASTER_KEY']; base = 'http://127.0.0.1:4000'; op, alias, day = os.environ['OP'], os.environ['ALIAS'], os.environ['DAY']
def call(path, body=None):
    h = {'Authorization': 'Bearer ' + mk}
    if body is not None: h['content-type'] = 'application/json'
    r = u.Request(base + path, data=None if body is None else json.dumps(body).encode(), headers=h)
    try: return json.load(u.urlopen(r, timeout=20))
    except u.HTTPError as e: sys.exit(f"{path.split('?')[0]} -> {e.code} {e.read()[:300]!r}")
keys = [k for k in call('/key/list?return_full_object=true&size=100').get('keys', []) if k.get('key_alias') == alias]
if len(keys) != 1: sys.exit(f"{len(keys)} keys have alias {alias}; expected exactly 1")
old = keys[0]
if op == 'block':
    call('/key/block', {'key': old['token']}); print(f"blocked {alias} ({old['token'][:12]})", file=sys.stderr); sys.exit()
retired = f"{alias}-replaced-{day}"
call('/key/update', {'key': old['token'], 'key_alias': retired})
op_ = old.get('object_permission') or {}
perm = {k: op_[k] for k in ('mcp_servers', 'mcp_access_groups', 'mcp_tool_permissions', 'vector_stores', 'agents') if op_.get(k)}
body = {'key_alias': alias, 'models': old.get('models') or [], 'metadata': {**(old.get('metadata') or {}), 'replaces': old['token'][:12], 'replaced_on': day}}
for f in ('max_budget', 'budget_duration', 'tpm_limit', 'rpm_limit', 'max_parallel_requests', 'team_id', 'user_id', 'allowed_routes', 'aliases', 'permissions'):
    if old.get(f) not in (None, [], {}, ''): body[f] = old[f]
if perm: body['object_permission'] = perm
new = call('/key/generate', body)
print(new['key'])
print(f"created {alias} ({hashlib.sha256(new['key'].encode()).hexdigest()[:12]}), old one now {retired} ({old['token'][:12]}), still active; mcp {sorted(perm)}", file=sys.stderr)
PY
