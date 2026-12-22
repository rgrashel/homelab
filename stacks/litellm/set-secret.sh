#!/usr/bin/env bash
# Rick types a provider API key into secrets.sops.yaml himself; it never passes through a lead (no echo, not in argv or
# shell history, never printed). On tasmania, as rick:  sudo -u lab-lead /home/lab-lead/homelab/stacks/litellm/set-secret.sh openrouter_api_key
# Then lab-lead commits the (encrypted) file and applies the stack. Only the names below are accepted.
set -euo pipefail
cd "$(dirname "$0")"
name=${1:?usage: set-secret.sh openrouter_api_key}
case $name in
  openrouter_api_key) pat='^sk-or-[A-Za-z0-9_-]{20,}$' ;;   # OpenRouter keys look like sk-or-v1-<hex>
  *) echo "set-secret: unknown name $name"; exit 2 ;;
esac
[ "$(id -un)" = lab-lead ] || { echo "set-secret: run with sudo -u lab-lead"; exit 1; }
export SOPS_AGE_KEY_FILE=/home/lab-lead/.config/sops/age/keys.txt
read -rsp "Paste the key for $name (it will not show), then press Enter: " v; echo
[[ $v =~ $pat ]] || { echo "set-secret: that does not look like a $name, nothing changed"; exit 1; }
printf '"%s"' "$v" | sops set --value-stdin secrets.sops.yaml "[\"$name\"]"
unset v
echo "set-secret: $name saved (encrypted) in secrets.sops.yaml. Tell lab-lead it is done."
