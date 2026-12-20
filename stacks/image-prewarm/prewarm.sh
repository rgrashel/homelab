#!/usr/bin/env bash
# Managed by homelab stacks/image-prewarm (Rick 2026-12-17 via shirelto-lead: pre-pull new shirelto images on rick-dev
# so dev-up finds them local). Pulls new tags from australia's read-only registry with skopeo (plain HTTP, as dev.sh's
# pull_registry_image does), prunes only images this script pulled, keeping the newest KEEP per repo.
set -euo pipefail
REG=australia.tail6fa71e.ts.net:5012
REPOS=(shirelto-agent-runner shirelto-converter shirelto-mysql-warm)
KEEP=3
S=${STATE_DIRECTORY:-/var/lib/image-prewarm}
exec 9>"$S/lock"; flock -n 9 || exit 0

tags() { curl -fsS --max-time 10 "http://$REG/v2/$1/tags/list" | python3 -c 'import json,sys; print("\n".join(sorted(json.load(sys.stdin).get("tags") or [])))'; }
# digest REPO TAG: the registry's digest for a tag (empty if unknown).
digest() { curl -fsS -I --max-time 10 -H 'Accept: application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json, application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json' \
  "http://$REG/v2/$1/manifests/$2" | tr -d '\r' | awk 'tolower($1)=="docker-content-digest:"{print $2}'; }
# pull REPO TAG [DIGEST]: with DIGEST, copy even if the tag is already local (the tag was republished) and record it.
pull() {
  local ref=$REG/$1:$2 want=${3:-}
  [ -z "$want" ] && docker image inspect "$ref" >/dev/null 2>&1 && { echo "$ref" >>"$S/pulled.$1"; return 0; }
  if skopeo copy -q --src-tls-verify=false "docker://$ref" "docker-daemon:$ref" >/dev/null; then
    echo "pulled $ref${want:+ ($want)}"; echo "$ref" >>"$S/pulled.$1"
    [ -z "$want" ] || echo "$2 $want" >"$S/digest.$1"
  else echo "pull failed: $ref"; fi
}

for r in "${REPOS[@]}"; do
  now=$(tags "$r") || { echo "registry unreachable ($r)"; continue; }
  seen=$S/seen.$r
  if [ "$r" = shirelto-mysql-warm ]; then
    top=$(grep -E '^mysql-8\.0\.42-v[0-9]+$' <<<"$now" | sort -t v -k2 -n | tail -1 || true)
    # Re-pull when the newest tag is republished with new content (2026-12-20: v254 replaced after a V253 fix).
    if [ -n "$top" ]; then
      d=$(digest "$r" "$top" || true)
      [ -n "$d" ] && [ "$top $d" != "$(cat "$S/digest.$r" 2>/dev/null || true)" ] && pull "$r" "$top" "$d"
    fi
  elif [ -f "$seen" ]; then
    comm -13 "$seen" <(printf '%s\n' "$now") | while read -r t; do [ -n "$t" ] && pull "$r" "$t"; done
  fi
  printf '%s\n' "$now" >"$seen"
  # prune: this script's own pulls only, oldest first, keep the newest KEEP; never -f.
  f=$S/pulled.$r; [ -f "$f" ] || continue
  awk '!s[$0]++' "$f" >"$f.u"; mv "$f.u" "$f"
  n=$(wc -l <"$f"); [ "$n" -le "$KEEP" ] && continue
  head -n $((n - KEEP)) "$f" | while read -r ref; do
    if docker rmi "$ref" >/dev/null 2>&1 || ! docker image inspect "$ref" >/dev/null 2>&1; then
      echo "pruned $ref"; grep -vxF "$ref" "$f" >"$f.u" || true; mv "$f.u" "$f"
    fi
  done
done
