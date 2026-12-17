#!/bin/bash
# In: /in/repo.bundle (git bundle), IT_REF (branch), IT_BUILD (ci|devup). Out: /out/build.log, /out/result.json.
# ci    = shirelto CI's package step (.github/workflows/ci.yml, "-DskipTests package"): app jar + built UI.
# devup = the build part of dev-up (src/build/dev.sh): npm ci in src/smoke and src/main/webui, then the Maven compile
#         that quarkus:dev does before booting. Not timed: Lambda images (jib:dockerBuild needs Docker), the boot itself.
set -u
ts() { date +%s.%N; }
t0=$(ts)
git clone -q --branch "$IT_REF" /in/repo.bundle /work/src > /out/build.log 2>&1; rc=$?
t1=$(ts); t2=$t1
if [ $rc -eq 0 ]; then
  cd /work/src
  if [ "${IT_BUILD:-ci}" = devup ]; then
    { (cd src/smoke && npm ci --no-audit --no-fund) && (cd src/main/webui && npm ci --no-audit --no-fund) &&
      ./mvnw -gs "$MAVEN_GLOBAL_SETTINGS" -B --no-transfer-progress -DskipTests compile; } >> /out/build.log 2>&1; rc=$?
  else
    ./mvnw -gs "$MAVEN_GLOBAL_SETTINGS" -B --no-transfer-progress -DskipTests package -Dquarkus.quinoa.run-tests=false \
      -Dquarkus.quinoa.package-manager-install=false >> /out/build.log 2>&1; rc=$?
  fi
  t2=$(ts)
fi
jar=no; ui=no
[ -f /work/src/target/quarkus-app/quarkus-run.jar ] && jar=yes
[ -f /work/src/target/quinoa/build/index.html ] && ui=yes
node -e '
const [rc, t0, t1, t2, kind, ref, commit, jar, ui, started] = process.argv.slice(1);
require("fs").writeFileSync("/out/result.json", JSON.stringify({ exit_code: +rc, build: kind, ref, commit, app_jar: jar, ui_built: ui,
  checkout_seconds: +(t1 - t0).toFixed(2), build_seconds: +(t2 - t1).toFixed(2), container_started: started }, null, 2) + "\n");
' "$rc" "$t0" "$t1" "$t2" "${IT_BUILD:-ci}" "$IT_REF" "$(git -C /work/src rev-parse --short HEAD 2>/dev/null)" "$jar" "$ui" "${IT_HOST_START:-}"
exit $rc
