#!/usr/bin/env bash
# Runs inside rick-dev as root (stack rick-dev's install.sh, every apply): Node.js, AWS CLI and Tailscale. Idempotent.
set -euo pipefail
# Node.js 24, the official tarball pinned by version and sha256 (nodejs.org SHASUMS256.txt); same major as dsh's image.
NODE=24.22.1; NODE_SHA=6c172a9ab6718f7b801fb5a7bd486af2ee5e32758086a04b84fcce2aa77095e6
if [ "$(/opt/node/bin/node --version 2>/dev/null)" != "v$NODE" ]; then
  t=$(mktemp -d); curl -fsSL -o "$t/node.tar.xz" "https://nodejs.org/dist/v$NODE/node-v$NODE-linux-x64.tar.xz"
  echo "$NODE_SHA  $t/node.tar.xz" | sha256sum -c --quiet
  rm -rf "/opt/node-v$NODE" && tar -xJf "$t/node.tar.xz" -C /opt && mv "/opt/node-v$NODE-linux-x64" "/opt/node-v$NODE"
  ln -sfn "/opt/node-v$NODE" /opt/node; rm -rf "$t"
  for b in node npm npx corepack; do ln -sf "/opt/node/bin/$b" "/usr/local/bin/$b"; done
fi
# npm global installs go to ~/.npm-global for rick (no sudo), on PATH via /etc/profile.d.
printf 'case ":$PATH:" in *":$HOME/.npm-global/bin:"*) ;; *) PATH="$HOME/.npm-global/bin:$PATH" ;; esac\n' > /etc/profile.d/npm-global.sh
(cd / && sudo -u rick -H npm config set --location=user prefix /home/rick/.npm-global)
# AWS CLI v2 (Rick 2026-11-22), AWS's official bundle pinned by version and sha256, the same as stacks/ci-runner's image.
# No AWS credentials are put here: Rick configures his own (`aws configure sso` or `aws configure`).
AWSCLI=2.38.1; AWSCLI_SHA=b11ed416d91f4251da363a17706938eeaf0e520745754c104c0c1890dd8363c7
if [ "$(/usr/local/bin/aws --version 2>/dev/null | cut -d' ' -f1)" != "aws-cli/$AWSCLI" ]; then
  command -v unzip >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get install -y -q unzip >/dev/null
  t=$(mktemp -d); curl -fsSL -o "$t/awscli.zip" "https://awscli.amazonaws.com/awscli-exe-linux-x86_64-$AWSCLI.zip"
  echo "$AWSCLI_SHA  $t/awscli.zip" | sha256sum -c --quiet
  (cd "$t" && unzip -q awscli.zip && ./aws/install --update >/dev/null); rm -rf "$t"
fi
# Reading AWS dev's database read-only (Rick 2026-11-22; shirelto infra/environments/README.md "Reading dev's database"):
# the MySQL 8.4 client (same as australia-dev) and the RDS CA bundle for --ssl-mode=VERIFY_IDENTITY, pinned by sha256
# (truststore.pki.rds.amazonaws.com, fetched 2026-11-22; a new AWS bundle fails this check, then re-pin).
dpkg -s mysql-client >/dev/null 2>&1 || DEBIAN_FRONTEND=noninteractive apt-get install -y -q mysql-client >/dev/null
RDS_CA=/usr/local/share/rds/global-bundle.pem; RDS_CA_SHA=90a6f1a7978a1b1b096dca6c57511ca48d3b8cf052f8e704baf358f34ea2f21b
if ! echo "$RDS_CA_SHA  $RDS_CA" | sha256sum -c --quiet 2>/dev/null; then
  install -d -m 755 "$(dirname "$RDS_CA")"; t=$(mktemp)
  curl -fsSL -o "$t" https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
  echo "$RDS_CA_SHA  $t" | sha256sum -c --quiet || { rm -f "$t"; echo "rick-dev: RDS CA bundle changed upstream: re-pin RDS_CA_SHA"; exit 1; }
  install -m 644 "$t" "$RDS_CA"; rm -f "$t"
fi
# Tailscale from its own apt repo (Tailscale's install script); Rick signs in once with the link `tailscale up` prints.
command -v tailscale >/dev/null || (curl -fsSL https://tailscale.com/install.sh | sh >/dev/null 2>&1)
systemctl enable --now tailscaled >/dev/null 2>&1
# Use routes other nodes advertise: dev's VPC (10.1.0.0/16) through env-router-dev, for the database above.
[ "$(tailscale status --json 2>/dev/null | jq -r .BackendState)" = Running ] && tailscale set --accept-routes=true
{
  echo "provisioned $(date -u +%Y-%m-%dT%H:%M:%SZ) on $(. /etc/os-release; echo "$PRETTY_NAME"), kernel $(uname -r)"
  echo "java $(java -version 2>&1 | head -1)"
  echo "maven $(mvn -v 2>/dev/null | head -1 | cut -d' ' -f3)"
  echo "node $(node --version), npm $(npm --version)"
  echo "docker $(docker --version | cut -d' ' -f3 | tr -d ,), compose $(docker compose version --short)"
  echo "git $(git --version | cut -d' ' -f3), gh $(gh --version | head -1 | cut -d' ' -f3)"
  echo "tailscale $(tailscale version | head -1)"
  echo "aws $(aws --version | cut -d' ' -f1 | cut -d/ -f2)"
  echo "mysql $(mysql --version | awk '{print $3}')"
} > /etc/dev-vm-versions
cat /etc/dev-vm-versions
