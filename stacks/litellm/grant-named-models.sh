#!/usr/bin/env bash
# Give every LiteLLM key that holds a wildcard grant (e.g. "gpt-*") the named models in config.yaml that the wildcard
# covers (e.g. gpt-6.3-astra). LiteLLM does not expand a key's wildcard into named model_names, so without this the
# named entry is refused for that key and missing from its /v1/models (Codex's model picker). Rick 2026-12-20, DM:
# GPT-6.3-Astra "isn't selectable as a model". It only adds names a key's own wildcard already allows: no key gains
# access it did not have. Run after adding a named model to config/config.yaml and applying litellm.
# Runs inside the litellm container; the master key never leaves it.
set -euo pipefail
docker exec -i litellm python3 - <<'PY'
import os, json, fnmatch, urllib.request as u
mk = os.environ['LITELLM_MASTER_KEY']; base = 'http://127.0.0.1:4000'
def call(path, body=None):
    h = {'Authorization': 'Bearer ' + mk}
    if body is not None: h['content-type'] = 'application/json'
    r = u.Request(base + path, data=None if body is None else json.dumps(body).encode(), headers=h)
    try: return json.load(u.urlopen(r, timeout=20))
    except u.HTTPError as e: raise SystemExit(f"{path.split('?')[0]} -> {e.code} {e.read()[:300]!r}")
# Named models from config.yaml itself: /model/info also lists every name a wildcard route expands to (anthropic/*,
# openai-api/*), and those must not be copied into keys (2026-12-20 first run did; reverted the same minute).
import yaml
names = sorted({m['model_name'] for m in yaml.safe_load(open('/app/config/config.yaml'))['model_list'] if '*' not in m['model_name']})
for k in call('/key/list?return_full_object=true&size=100').get('keys', []):
    have = k.get('models') or []
    wild = [w for w in have if '*' in w and w not in ('*', 'all-proxy-models')]
    add = [n for n in names if n not in have and any(fnmatch.fnmatchcase(n, w) for w in wild)]
    if not add: continue
    call('/key/update', {'key': k['token'], 'models': have + add})
    print('key', k.get('key_alias') or '(no alias)', 'gets', add, 'via', wild)
PY
