#!/usr/bin/env bash
# Store the Route 53 credentials for the lab certificate, encrypted, in stacks/lab/secrets.sops.yaml.
# Run by Rick on tasmania: ~/homelab/stacks/lab/set-aws-key.sh   (asks three questions; the secret is not echoed)
set -euo pipefail
cd "$(dirname "$0")"
read -r -p "Hosted zone ID of shirelto.com (starts with Z): " zone
read -r -p "Access key ID (starts with AKIA): " akid
read -r -s -p "Secret access key (hidden while you paste): " secret; echo
case $zone in Z*) ;; *) echo "That zone ID does not start with Z; nothing saved."; exit 1;; esac
case $akid in AKIA*) ;; *) echo "That access key ID does not start with AKIA; nothing saved."; exit 1;; esac
[ ${#secret} -ge 30 ] || { echo "That secret looks too short; nothing saved."; exit 1; }
Z="$zone" A="$akid" S="$secret" python3 -c "import json,os; print(\"hosted_zone_id: \"+json.dumps(os.environ[\"Z\"])); print(\"aws_access_key_id: \"+json.dumps(os.environ[\"A\"])); print(\"aws_secret_access_key: \"+json.dumps(os.environ[\"S\"]))" \
  | sops encrypt --filename-override stacks/lab/secrets.sops.yaml --input-type yaml --output-type yaml /dev/stdin > secrets.sops.yaml.new
mv secrets.sops.yaml.new secrets.sops.yaml
cd ../..; git add stacks/lab/secrets.sops.yaml; git commit -q -m "lab: Route 53 credentials for the lab certificate (encrypted)"
echo "Saved, encrypted, and committed. Tell australia-lead it is done."
