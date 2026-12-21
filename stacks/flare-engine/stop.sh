#!/bin/bash
# Stop Flare on australia (engine drains on SIGTERM), then the port sidecar. ds41-engine/start.sh brings vLLM back.
docker stop -t 60 flare-ds41; docker stop -t 5 flare-ds41-port
