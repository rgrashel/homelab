#!/usr/bin/env bash
# Runs as root (homelab-gc-mysql.service). Installs MySQL 8.0.42 into /opt/mysql-8.0.42 (root-owned, read-only to builders,
# whose sandbox sees everything outside $HOME read-only) and with-mysql next to it. 2026-12-20, ground-control-lead in #leads.
# The same two downloads and SHA-256 pins as the CI runners (stacks/ci-runner/Dockerfile MYSQL_SHA256, MYSQL_CLIENT_SHA256):
# Oracle's minimal server build, and Oracle's 8.0.42 Ubuntu 24.04 client package, whose mysql/mysqldump replace the
# tarball's (those need libncurses.so.5, gone from 26.04). libaio.so.1 is a link inside the tree's lib/private (mysqld's
# RPATH is $ORIGIN/../lib/private), so nothing in /usr/lib changes. No service, no PATH change. Idempotent.
set -euo pipefail
V=8.0.42
SERVER_SHA256=4d8511e3d834e38a627f5249341c97ba5f7a501f076e5078c19cdb2b803447b4
CLIENT_SHA256=22e08836510ae5c8647e2b458e5f6d96871ec590f14cdac8c6e43ac70cb10c95
DEST=/opt/mysql-$V
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
[ -e /usr/lib/x86_64-linux-gnu/libaio.so.1t64 ] || { echo "gc-mysql: libaio1t64 missing (stacks/host-packages)"; exit 1; }
[ -e /usr/lib/x86_64-linux-gnu/libnuma.so.1 ] || { echo "gc-mysql: libnuma1 missing (stacks/host-packages)"; exit 1; }
if [ ! -x "$DEST/bin/mysqld" ] || ! "$DEST/bin/mysqld" --version | grep -q "Ver $V "; then
  t=$(mktemp -d); trap 'rm -rf -- "$t"' EXIT
  curl -fsSL -o "$t/server.txz" "https://cdn.mysql.com/archives/mysql-8.0/mysql-$V-linux-glibc2.17-x86_64-minimal.tar.xz"
  echo "$SERVER_SHA256  $t/server.txz" | sha256sum -c --quiet
  curl -fsSL -o "$t/client.deb" "https://repo.mysql.com/apt/ubuntu/pool/mysql-8.0/m/mysql-community/mysql-community-client-core_$V-1ubuntu24.04_amd64.deb"
  echo "$CLIENT_SHA256  $t/client.deb" | sha256sum -c --quiet
  tar -xJf "$t/server.txz" -C "$t" --no-same-owner
  dpkg-deb -x "$t/client.deb" "$t/client"
  m=$t/mysql-$V-linux-glibc2.17-x86_64-minimal
  install -m 0755 "$t/client/usr/bin/mysql" "$t/client/usr/bin/mysqldump" "$m/bin/"
  ln -sf /usr/lib/x86_64-linux-gnu/libaio.so.1t64 "$m/lib/private/libaio.so.1"
  chown -R root:root "$m"; chmod -R go-w "$m"
  rm -rf -- "$DEST.new"; mv "$m" "$DEST.new"
  [ ! -e "$DEST" ] || mv "$DEST" "$DEST.old"
  mv "$DEST.new" "$DEST"; rm -rf -- "$DEST.old"
fi
install -m 0755 -o root -g root "$(dirname "$0")/with-mysql" "$DEST/bin/with-mysql"
echo "gc-mysql: $("$DEST/bin/mysqld" --version | grep -o "Ver [0-9.]*"), $("$DEST/bin/mysql" --version | grep -o "Ver [0-9.]*") in $DEST"
