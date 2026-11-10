#!/bin/sh
# Repairs a container that Docker started WITHOUT its network (greenland 2026-11-10: after a reboot fn-fp8 ran with
# no network attachment and no published port, so the engine was loaded but unreachable). `docker restart` does NOT
# fix that state (tested 22:38Z: still 0 networks), so the container is RECREATED: through compose when it is a compose
# service (same config, same image), otherwise reported only.
set -u
for c in $(docker ps -q); do
  want=$(docker inspect -f '{{len .HostConfig.PortBindings}}' "$c")
  [ "$want" -gt 0 ] || continue
  nets=$(docker inspect -f '{{len .NetworkSettings.Networks}}' "$c")
  have=$(docker inspect -f '{{len .NetworkSettings.Ports}}' "$c")
  [ "$nets" -eq 0 ] || [ "$have" -eq 0 ] || continue
  name=$(docker inspect -f '{{.Name}}' "$c" | sed 's#^/##')
  dir=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$c")
  files=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' "$c")
  proj=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' "$c")
  svc=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.service"}}' "$c")
  if [ -n "$dir" ] && [ -n "$svc" ]; then
    echo "docker-guard: $name has no network ($nets networks, $have ports, wants $want); recreating $proj/$svc"
    fargs=""; for f in $(echo "$files" | tr ',' ' '); do fargs="$fargs -f $f"; done
    # shellcheck disable=SC2086
    docker compose --project-directory "$dir" -p "$proj" $fargs up -d --force-recreate --no-deps "$svc"
  else
    echo "docker-guard: $name has no network ($nets networks, $have ports) and is not a compose service; NOT touched"
  fi
done
