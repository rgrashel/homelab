#!/bin/bash
# In: /in/repo.bundle, IT_REF; Docker at DOCKER_HOST (the run's Docker-in-Docker sidecar, whose network this container
# shares, so dev-up's 127.0.0.1 ports are reachable here). dev-up itself (`up`) requires Tailscale and Serve routes before
# anything else, with no switch (dev.sh up(): require_tailscale), so this runs its documented alternative, as a developer
# would: ./mvnw -B exec:exec@dev-setup, then dev.sh api and ui (the "dev-api and dev-ui in two terminals" path), waits for
# the same two URLs dev-up waits for, then screenshots SHIRELTO_PUBLIC_URL. Out: /out/devup.log, /out/login.png, /out/shot.json, /out/result.json.
set -u
ts() { date +%s.%N; }
t0=$(ts); rc=0; shot_rc=1; ts_setup=
git clone -q --branch "$IT_REF" /in/repo.bundle /work/src > /out/devup.log 2>&1 || rc=$?
t1=$(ts); t2=$t1; t3=$t1
if [ $rc -eq 0 ]; then
  cd /work/src
  timeout 900 ./mvnw -gs "$MAVEN_GLOBAL_SETTINGS" -B --no-transfer-progress exec:exec@dev-setup >> /out/devup.log 2>&1; rc=$?
  ts_setup=$(ts)
  if [ $rc -eq 0 ]; then
    setsid bash src/build/dev.sh api > /out/api.log 2>&1 < /dev/null &
    setsid bash src/build/dev.sh ui > /out/ui.log 2>&1 < /dev/null &
    rc=1
    for _ in $(seq 1 600); do
      if curl -fsS --max-time 2 -o /dev/null "http://127.0.0.1:$SHIRELTO_DEV_API_PORT/health" 2>/dev/null \
        && curl -fsS --max-time 2 -o /dev/null "http://127.0.0.1:$SHIRELTO_DEV_UI_PORT/" 2>/dev/null; then rc=0; break; fi
      sleep 0.5
    done
    [ $rc -eq 0 ] || echo "it-proto: app or SPA did not answer within 300 s" >> /out/devup.log
  fi
  t2=$(ts)
  node /opt/it/shot.cjs "$SHIRELTO_PUBLIC_URL" /out/login.png > /out/shot.json 2>> /out/devup.log; shot_rc=$?
  t3=$(ts)
fi
node -e '
const [rc, src, t0, t1, t2, t3, ref, commit, started, tsu] = process.argv.slice(1);
require("fs").writeFileSync("/out/result.json", JSON.stringify({ devup_exit: +rc, screenshot_exit: +src, ref, commit,
  checkout_seconds: +(t1 - t0).toFixed(2), setup_seconds: tsu ? +(tsu - t1).toFixed(2) : null, app_ready_seconds: tsu ? +(t2 - tsu).toFixed(2) : null,
  devup_total_seconds: +(t2 - t1).toFixed(2), screenshot_seconds: +(t3 - t2).toFixed(2),
  container_started: started }, null, 2) + "\n");
' "$rc" "$shot_rc" "$t0" "$t1" "$t2" "$t3" "$IT_REF" "$(git -C /work/src rev-parse --short HEAD 2>/dev/null)" "${IT_HOST_START:-}" "$ts_setup"
[ $rc -eq 0 ] && exit $shot_rc; exit $rc
