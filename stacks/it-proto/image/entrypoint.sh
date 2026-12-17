#!/bin/sh
# In: /in/prompt.txt, key file /run/secrets/litellm_key. Out: /out/dsh.ndjson (dsh's raw --json stream), /out/dsh.stderr,
# /out/result.json. The dsh command line is the builder's (ground-control-v2 CliAgentRunner.buildDshCommand).
set -u
t0=$(date +%s.%N)
LITELLM_KEY=$(cat /run/secrets/litellm_key); export LITELLM_KEY
dsh --profile headless --patch /opt/it/dsh-patch.yml --json --permission-mode danger-full-access \
  --approval-policy never - < /in/prompt.txt > /out/dsh.ndjson 2> /out/dsh.stderr
rc=$?
t1=$(date +%s.%N)
node -e '
const fs = require("fs"); const [rc, t0, t1, started] = process.argv.slice(1);
let lines = 0, last = null;
for (const l of fs.readFileSync("/out/dsh.ndjson", "utf8").split("\n")) {
  if (!l.trim().startsWith("{")) continue; lines++;
  try { const e = JSON.parse(l); for (const k of ["result", "text", "content", "message"]) if (typeof e[k] === "string" && e[k].trim()) last = e[k]; } catch {}
}
fs.writeFileSync("/out/result.json", JSON.stringify({ exit_code: Number(rc), answer: last, events: lines,
  container_started: started, dsh_seconds: +(t1 - t0).toFixed(2) }, null, 2) + "\n");
' "$rc" "$t0" "$t1" "${IT_HOST_START:-}"
exit $rc
