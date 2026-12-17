#!/bin/bash
# In: /in/repo.bundle, IT_REF; Docker at DOCKER_HOST (the run's Docker-in-Docker sidecar, whose network this container
# shares, so dev-up's 127.0.0.1 ports are reachable here). Runs plain dev-up with SHIRELTO_DEV_TAILSCALE=off (shirelto#1952:
# no Tailscale, local address only), which returns once the app's /health and the SPA answer, then screenshots
# SHIRELTO_PUBLIC_URL. Out: /out/devup.log, /out/login.png, /out/shot.json, /out/result.json.
set -u
ts() { date +%s.%N; }
t0=$(ts); rc=0; shot_rc=1
git clone -q --branch "$IT_REF" /in/repo.bundle /work/src > /out/devup.log 2>&1 || rc=$?
t1=$(ts); t2=$t1; t3=$t1
if [ $rc -eq 0 ]; then
  cd /work/src
  timeout 900 ./mvnw -gs "$MAVEN_GLOBAL_SETTINGS" -B --no-transfer-progress exec:exec@dev-up >> /out/devup.log 2>&1; rc=$?
  t2=$(ts)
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
