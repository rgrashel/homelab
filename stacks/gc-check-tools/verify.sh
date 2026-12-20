#!/usr/bin/env bash
# Runs as ground-control (homelab-gc-check-tools-verify.service). Prints one PASS/FAIL line per check; exits 1 on a FAIL.
set -uo pipefail
fail=0
check() { local name=$1; shift; local out; if out=$("$@" 2>&1); then echo "PASS $name: $out"; else echo "FAIL $name: $out"; fail=1; fi; }
check actionlint "$HOME/.local/bin/actionlint" -version
check actionlint-on-path env PATH=/home/ground-control/.local/bin:/usr/bin:/bin sh -c 'command -v actionlint'
check shellcheck "$HOME/.local/bin/shellcheck" --version
check mysqld /opt/mysql-8.0.42/bin/mysqld --version
check mysql-client /opt/mysql-8.0.42/bin/mysql --version
check with-mysql-on-path env PATH=/home/ground-control/.local/bin:/usr/bin:/bin sh -c 'command -v with-mysql'
check with-mysql-run env PATH=/home/ground-control/.local/bin:/usr/bin:/bin with-mysql sh -c 'mysql --no-defaults -h"$MYSQL_HOST" -P"$MYSQL_PORT" -uroot -p"$MYSQL_ROOT_PASSWORD" -N -e "SELECT VERSION()" 2>/dev/null'
check terraform "$HOME/.local/opt/terraform/terraform" version
check terraform-off-path test ! -e "$HOME/.local/bin/terraform"
check tf-plugin-cache test -d "$HOME/.terraform.d/plugin-cache" -a -w "$HOME/.terraform.d/plugin-cache"
check docker-removed test ! -e "$HOME/.local/share/docker" -a ! -e /run/user/2001/docker.sock
check playwright-removed test ! -e "$HOME/.cache/ms-playwright"
echo "verify: $([ $fail = 0 ] && echo ALL PASS || echo FAILED)"
exit $fail
