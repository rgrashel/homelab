#!/bin/bash
# In: /in/repo.bundle, IT_REF; Docker at DOCKER_HOST (the run's Docker-in-Docker sidecar, whose network this container
# shares, so dev-up's 127.0.0.1 ports are reachable here). Runs plain dev-up with SHIRELTO_DEV_TAILSCALE=off (shirelto#1952:
# no Tailscale, local address only), which returns once the app's /health and the SPA answer, then screenshots
# SHIRELTO_PUBLIC_URL. Out: /out/devup.log, /out/login.png, /out/shot.json, /out/result.json.
set -u
ts() { date +%s.%N; }
mark() { printf '%s\tctr\t%s\n' "$(ts)" "$1" >> /out/marks.tsv; }
mark "entrypoint started"
# Every dev-up output line gets its arrival time; with IT_PROFILE=1 every bash line dev-up runs is traced with a timestamp
# (SHELLOPTS reaches dev.sh through Maven's exec plugin). The trace can hold the run's own throwaway dev passwords, so it
# stays in /out on greenland and is only summarised.
stamp() { while IFS= read -r l; do printf '%s %s\n' "$EPOCHREALTIME" "$l"; done; }
t0=$(ts); rc=0; shot_rc=1
git clone -q --branch "$IT_REF" /in/repo.bundle /work/src > /out/devup.log 2>&1 || rc=$?
t1=$(ts); t2=$t1; t3=$t1; mark "clone done"
if [ $rc -eq 0 ]; then
  cd /work/src
  if [ "${IT_PROFILE:-0}" = 1 ]; then
    { env PS4='+ ${EPOCHREALTIME} ${BASH_SOURCE:+${BASH_SOURCE##*/}}:${LINENO} ${FUNCNAME:+${FUNCNAME[0]}}: ' SHELLOPTS=xtrace \
        timeout 900 ./mvnw -gs "$MAVEN_GLOBAL_SETTINGS" -B --no-transfer-progress exec:exec@dev-up 2>&1; } | stamp >> /out/devup.log
    rc=${PIPESTATUS[0]}
  else
    timeout 900 ./mvnw -gs "$MAVEN_GLOBAL_SETTINGS" -B --no-transfer-progress exec:exec@dev-up 2>&1 | stamp >> /out/devup.log
    rc=${PIPESTATUS[0]}
  fi
  t2=$(ts); mark "dev-up returned ($rc)"
  if [ "${IT_MODE:-shot}" = serve ]; then
    # Serve mode (it-proto-up): no screenshot and no dsh. dev-up's services listen on 127.0.0.1 only (compose.yaml), so
    # socat terminates TLS on this network's eth0 (where greenland's published ports land) and forwards the app, Mailpit
    # and the documents gate to 127.0.0.1, as Tailscale Serve does on rick-dev: the session cookie is Secure, so a remote
    # browser needs https (measured 2026-12-17). The certificate is self-signed, made per run, and dies with the container.
    # The container then stays up until IT_TTL_SECONDS pass or it-proto-down removes it.
    if [ $rc -eq 0 ]; then
      ip=$(ip -4 -o addr show eth0 | awk '{print $4}' | cut -d/ -f1)
      openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=$IT_PUBLIC_HOST" -addext "subjectAltName=DNS:$IT_PUBLIC_HOST" \
        -keyout /tmp/it-tls.key -out /tmp/it-tls.crt 2>/dev/null
      for p in "$SHIRELTO_DEV_UI_PORT" "$SHIRELTO_DEV_MAIL_UI_PORT" "$SHIRELTO_DEV_S3_PORT"; do
        socat "OPENSSL-LISTEN:$p,bind=$ip,cert=/tmp/it-tls.crt,key=/tmp/it-tls.key,verify=0,fork,reuseaddr" "TCP:127.0.0.1:$p" &
      done
    fi
    mark "tls forwarders started"
    node -e '
const [rc, t0, t1, t2, ref, commit, app, mail] = process.argv.slice(1);
require("fs").writeFileSync("/out/ready.json", JSON.stringify({ devup_exit: +rc, ref, commit,
  checkout_seconds: +(t1 - t0).toFixed(2), devup_seconds: +(t2 - t1).toFixed(2), app, mail }, null, 2) + "\n");
' "$rc" "$t0" "$t1" "$t2" "$IT_REF" "$(git -C /work/src rev-parse --short HEAD 2>/dev/null)" "$SHIRELTO_PUBLIC_URL" "${IT_MAIL_URL:-}"
    mark "ready.json written"
    [ $rc -eq 0 ] || exit $rc
    trap 'exit 0' TERM
    sleep "${IT_TTL_SECONDS:-3600}" & wait $!
    exit 0
  fi
  node /opt/it/shot.cjs "$SHIRELTO_PUBLIC_URL" /out/login.png > /out/shot.json 2>> /out/devup.log; shot_rc=$?
  t3=$(ts)
fi
node -e '
const [rc, src, t0, t1, t2, t3, ref, commit, started] = process.argv.slice(1);
require("fs").writeFileSync("/out/result.json", JSON.stringify({ devup_exit: +rc, screenshot_exit: +src, ref, commit,
  checkout_seconds: +(t1 - t0).toFixed(2), devup_seconds: +(t2 - t1).toFixed(2), screenshot_seconds: +(t3 - t2).toFixed(2),
  container_started: started }, null, 2) + "\n");
' "$rc" "$shot_rc" "$t0" "$t1" "$t2" "$t3" "$IT_REF" "$(git -C /work/src rev-parse --short HEAD 2>/dev/null)" "${IT_HOST_START:-}"
[ $rc -eq 0 ] && exit $shot_rc; exit $rc
