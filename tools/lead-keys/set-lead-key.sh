#!/usr/bin/env bash
# set-lead-key.sh NAME SOURCE : store (or replace) a lead key, encrypted, in stacks/lead-keys/secrets.sops.yaml.
#   SOURCE  a file on tasmania, - for standard input, or HOST:PATH to read the file on that machine over ssh as rick
#           (e.g. rick-dev:/home/rick/keys/lead.key). The key goes straight into sops: it is never written to disk
#           in clear text here, and it is never printed (only its name, size and type).
#   NAME    must be listed in stacks/lead-keys/keys.yaml with kind: secret (owner, users, expires).
# Runs as lab-lead on tasmania in ~/homelab (Rick: sudo -u lab-lead /home/lab-lead/homelab/tools/lead-keys/set-lead-key.sh ...).
# Then: commit, push, and apply (the steps it prints). Certificates are not secrets: they go in stacks/lead-keys/files/.
set -euo pipefail
[ $# -eq 2 ] || { sed -n '2,8p' "$0" | cut -c3-; exit 2; }
name=$1 src=$2
[[ $name =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "bad name: $name" >&2; exit 1; }
repo=$(cd "$(dirname "$0")/../.." && pwd); cd "$repo/stacks/lead-keys"
python3 -I lead_keys.py check-name "$name"
read_src() {
  case "$src" in
    -) cat ;;
    *:*) ssh -F "$repo/hosts/tasmania/ssh_config.lab-lead" -l rick "${src%%:*}" cat -- "$(printf '%q' "${src#*:}")" ;;
    *) cat -- "$src" ;;
  esac
}
# JSON-encode for sops set; reject empty, huge or non-text input; describe it on stderr without showing it.
enc='import json,sys
d=sys.stdin.buffer.read()
if not d.strip(): sys.exit("the key is empty; nothing saved")
if len(d) > 65536: sys.exit("the key is over 64 KiB; nothing saved")
try: s=d.decode("utf-8")
except UnicodeDecodeError: sys.exit("the key is not text (store binary keys base64-encoded); nothing saved")
kind="PEM private key" if "PRIVATE KEY-----" in s else "PEM certificate (not a secret: put it in stacks/lead-keys/files/)" if "BEGIN CERTIFICATE" in s else "text"
if kind.startswith("PEM certificate"): sys.exit(kind + "; nothing saved")
print("%s: %d bytes, %s" % (sys.argv[1], len(d), kind), file=sys.stderr)
sys.stdout.write(json.dumps(s))'
if [ ! -f secrets.sops.yaml ]; then
  printf 'placeholder: x\n' > secrets.sops.yaml && sops encrypt -i secrets.sops.yaml
  new=1
fi
read_src | python3 -I -c "$enc" "$name" | sops set --value-stdin secrets.sops.yaml "[\"$name\"]"
[ -z "${new:-}" ] || sops unset secrets.sops.yaml '["placeholder"]'
echo "saved $name in stacks/lead-keys/secrets.sops.yaml. Next (lab-lead, in ~/homelab):"
echo "  python3 -I stacks/lead-keys/lead_keys.py rules stacks/monitoring/prometheus/lead-keys.rules.yml"
echo "  git add stacks/lead-keys stacks/monitoring/prometheus/lead-keys.rules.yml && git commit -m 'lead-keys: store $name' && git push -q origin main"
echo "  APPLY_USER=rick ./apply.sh lead-keys rick-dev && ./apply.sh lead-keys tasmania && ./apply.sh monitoring"
