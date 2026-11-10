#!/bin/sh
# Repairs a container that Docker started at boot WITHOUT its network (greenland 2026-11-10: fn-fp8 came back after a
# reboot with no network attachment and no published port, so the engine was loaded but unreachable).
# A running container that asks for published ports but has no network attachment or no published ports is restarted.
set -u
for c in $(docker ps -q); do
  want=$(docker inspect -f '{{len .HostConfig.PortBindings}}' "$c")
  [ "$want" -gt 0 ] || continue
  nets=$(docker inspect -f '{{len .NetworkSettings.Networks}}' "$c")
  have=$(docker inspect -f '{{len .NetworkSettings.Ports}}' "$c")
  if [ "$nets" -eq 0 ] || [ "$have" -eq 0 ]; then
    name=$(docker inspect -f '{{.Name}}' "$c" | sed 's#^/##')
    echo "docker-guard: $name has no network ($nets networks, $have ports, wants $want); restarting"
    docker restart "$name"
  fi
done
