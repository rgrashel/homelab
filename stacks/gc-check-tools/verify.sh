#!/usr/bin/env bash
# Runs as ground-control (homelab-gc-check-tools-verify.service). Prints one PASS/FAIL line per check; exits 1 on a FAIL.
set -uo pipefail
export DOCKER_HOST=unix:///run/user/2001/docker.sock
export PLAYWRIGHT_BROWSERS_PATH=$HOME/.cache/ms-playwright
BUSYBOX=busybox:1.37.0@sha256:a7dbc319b1438115a207e11930dc4bb3e643dcb3ec0bdd694bb36cd8fad289ec
RYUK=testcontainers/ryuk:0.12.0@sha256:dd3f023a6ed7015b3f95a49ccd65a2daf0c56e681422c12952b19a810dfa6298
fail=0
check() { local name=$1; shift; local out; if out=$("$@" 2>&1); then echo "PASS $name: $out"; else echo "FAIL $name: $out"; fail=1; fi; }

ok=no; for i in $(seq 1 60); do docker info >/dev/null 2>&1 && { ok=yes; break; }; sleep 1; done
dinfo() { local i; i=$(docker info --format 'server {{.ServerVersion}} {{.SecurityOptions}} cgroup={{.CgroupDriver}}/v{{.CgroupVersion}} storage={{.Driver}}') || return 1; echo "$i"; [[ $i == *rootless* ]]; }
check docker-info dinfo
check docker-run docker run --rm "$BUSYBOX" sh -c 'echo "uid in container $(id -u), $(uname -r)"'
# Ryuk the way Testcontainers starts it: the daemon's socket mounted in, a published port the client connects to.
ryuk() {
  local id port ack
  id=$(docker run -d --rm -p 127.0.0.1::8080 -v /run/user/2001/docker.sock:/var/run/docker.sock "$RYUK") || return 1
  for i in $(seq 1 20); do port=$(docker port "$id" 8080/tcp 2>/dev/null | head -1 | sed 's/.*://'); [ -n "$port" ] && break; sleep 0.5; done
  for i in $(seq 1 20); do
    ack=$(exec 3<>"/dev/tcp/127.0.0.1/$port" 2>/dev/null && printf 'label=gc-check-tools=verify\n' >&3 && timeout 5 head -1 <&3) && [ "$ack" = ACK ] && break; sleep 0.5
  done
  docker logs "$id" 2>&1 | grep -iE "error|denied" | head -3
  docker rm -f "$id" >/dev/null 2>&1
  [ "$ack" = ACK ] && echo "Ryuk with the mounted socket answered ACK on 127.0.0.1:$port"
}
check testcontainers-ryuk ryuk
check terraform "$HOME/.local/opt/terraform/terraform" version
check terraform-off-path test ! -e "$HOME/.local/bin/terraform"
check tf-plugin-cache test -d "$HOME/.terraform.d/plugin-cache" -a -w "$HOME/.terraform.d/plugin-cache"
chrome() {
  local c; c=$(ls -d "$PLAYWRIGHT_BROWSERS_PATH"/chromium_headless_shell-*/chrome-*/chrome-headless-shell | sort | tail -1)
  local missing; missing=$(ldd "$c" | awk '/not found/{printf "%s ", $1}'); [ -z "$missing" ] || { echo "missing libs: $missing"; return 1; }
  timeout 30 "$c" --headless --no-sandbox --dump-dom 'data:text/html,<p>gc-check-tools</p>' 2>/dev/null | grep -q '<p>gc-check-tools</p>' \
    && echo "$c renders a page"
}
check chromium chrome
echo "verify: $([ $fail = 0 ] && echo ALL PASS || echo FAILED)"
exit $fail
