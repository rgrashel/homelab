# Stack directory

[Home](../README.md) · [Operations](operations.md) · [Condition report](review-2026-12-22.md)

Each stack name opens its Compose definition, installer or setup helper. **Targets** are the machines listed in `HOSTS`. A target can be a fallback, a retirement step or a machine with no active role. Check [the dated review](review-2026-12-22.md) for runtime observations before changing anything.

An empty `HOSTS` file means **Parked**. A folder without a manifest is **Support**. Some services with targets are also paused by design. In particular, applying Unsloth Studio starts it.

## Hosts and access

| Stack | Targets | Purpose and cautions |
|---|---|---|
| [lab-user](../stacks/lab-user/install.sh) · [notes](../stacks/lab-user/README.md) | tasmania, australia, greenland, australia-dev, rick-dev | Provision the lab administrator, SSH access and package helper. Check the current sudo rules on the target. |
| [lab-lead-sudo](../stacks/lab-lead-sudo/install.sh) · [notes](../stacks/lab-lead-sudo/README.md) | tasmania, australia, greenland | Transition the physical hosts to full admin sudo. This changes privileges. |
| [host-hardening](../stacks/host-hardening/install.sh) · [notes](../stacks/host-hardening/README.md) | tasmania, australia, greenland, australia-dev, rick-dev | Apply host security settings. Read the host-specific exceptions first. |
| [host-packages](../stacks/host-packages/install.sh) | tasmania, australia, greenland, australia-dev, rick-dev | Maintain package lists per host. A minus prefix requests removal. |
| [host-tuning](../stacks/host-tuning/install.sh) | australia | Kernel settings for shared compute, virtual machines and CI. |
| [kernel-pin](../stacks/kernel-pin/install.sh) | greenland, australia | Select a specific boot kernel. Compare the live kernel before changes. |
| [network-wait](../stacks/network-wait/install.sh) | greenland | Allow network startup to proceed once a link is available. |
| [docker-guard](../stacks/docker-guard/install.sh) | greenland | Check container networking across restarts. |
| [tailscale-operator](../stacks/tailscale-operator/install.sh) | rick-dev | Assign the local Tailscale operator on Rick’s VM. |
| [tailnet-cert](../stacks/tailnet-cert/install.sh) | australia | Renew Australia’s tailnet TLS certificate. |
| [shutdown-capture](../stacks/shutdown-capture/install.sh) | tasmania, australia | Capture shutdown diagnostics from Australia on Tasmania using netconsole. |
| [homelab-mirror](../stacks/homelab-mirror/install.sh) | tasmania | Mirror the canonical bare Git repo to private GitHub after a push. |

## Network and observability

| Stack | Targets | Purpose and cautions |
|---|---|---|
| [lab](../stacks/lab/compose.yaml) | tasmania | Serve the home page, split DNS and wildcard HTTPS routes through dnsmasq and Caddy. |
| [monitoring](../stacks/monitoring/compose.yaml) | tasmania | Run Prometheus, Grafana, Loki, the telemetry gateway, Grafana MCP and Tasmania’s node exporter. |
| [alloy](../stacks/alloy/compose.yaml) | australia, greenland, tasmania | Forward physical host logs to Loki. |
| [exporters](../stacks/exporters/compose.yaml) | australia, greenland, rick-dev | Expose node metrics and, on GPU hosts, DCGM metrics. |
| [inventory](../stacks/inventory/compose.yaml) | australia, greenland, tasmania | Publish hardware facts via node exporter’s textfile collector. |
| [searxng](../stacks/searxng/compose.yaml) | tasmania | Serve private search to browsers and agents. |
| [hermes](../stacks/hermes/compose.yaml) | tasmania | Host Rick’s personal assistant and chat dashboard. |
| [rick-dev-hermes](../stacks/rick-dev-hermes/install.sh) | rick-dev | Give the existing [Hermes Webapp](https://rick-dev.tail6fa71e.ts.net:9120/) private HTTPS through Tailscale Serve and require Hermes sign-in. |

## Data protection

| Stack | Targets | Purpose and cautions |
|---|---|---|
| [backup](../stacks/backup/compose.yaml) | tasmania | Host the Kopia repository, retention policy and B2 mirror timer. |
| [backup-agent](../stacks/backup-agent/install.sh) | tasmania, australia, greenland, australia-dev, rick-dev | Prepare and snapshot selected paths per host. Check the per-host source list. |
| [offsite](../stacks/offsite/set-b2-key.sh) | Support | B2 credential setup for the backup stack. No standalone apply target. |

## Compute and hardware

| Stack | Targets | Purpose and cautions |
|---|---|---|
| [gpu-power](../stacks/gpu-power/install.sh) | greenland, australia | Apply per-host card power limits. |
| [gpu-fan](../stacks/gpu-fan/install.sh) | greenland | Manage a custom GPU fan curve. Check actual fan ownership before applying. |
| [gpu-p2p](../stacks/gpu-p2p/install.sh) | greenland, australia | Configure NVIDIA peer access for multi-GPU workloads. Driver changes can interrupt inference. |
| [openlinkhub](../stacks/openlinkhub/install.sh) | greenland, australia | Control supported cooling hardware. Check attached devices first. |
| [kiosk](../stacks/kiosk/install.sh) | greenland, australia | Show Grafana on physical monitors. Australia manages layout only. Applying can restart the display session. |
| [ups](../stacks/ups/install.sh) | greenland | Configure Network UPS Tools for Greenland. Australia’s existing NUT setup is outside this target list. |
| [psu-log](../stacks/psu-log/install.sh) · [notes](../stacks/psu-log/README.md) | Parked | Parked after the power supply swap. Retain the historical readings. |

## Inference and model handling

| Stack | Targets | Purpose and cautions |
|---|---|---|
| [litellm](../stacks/litellm/compose.yaml) | tasmania | Route model traffic and MCP requests. A config restart can interrupt active builders. |
| [flare-engine](../stacks/flare-engine/install.sh) | australia | Australia’s selected Flare boot recipe for DeepSeek. |
| [ds41-greenland](../stacks/ds41-greenland/install.sh) · [notes](../stacks/ds41-greenland/README.md) | greenland | Greenland’s selected two-card EXL3 boot recipe for DeepSeek. |
| [engine-proxy](../stacks/engine-proxy/install.sh) | greenland, australia | Expose the local engine on port 30000 via a socket on Greenland and a service on Australia. |
| [ds41-engine](../stacks/ds41-engine/install.sh) | australia | Alternate vLLM r39 boot recipe. Check the Flare boot guard. |
| [ds41-australia](../stacks/ds41-australia/install.sh) | australia | Earlier EXL3 boot recipe. Can change which engine starts. |
| [engine-boot](../stacks/engine-boot/install.sh) | australia | Earlier user boot mechanism for DeepSeek. Check the owner before reuse. |
| [glm53-greenland](../stacks/glm53-greenland/install.sh) · [notes](../stacks/glm53-greenland/README.md) | greenland | Separate experimental GLM recipe. No active endpoint assumed. |
| [inkling-mini](../stacks/inkling-mini/compose.yaml) | Parked | Parked experiment with no install targets. |
| [unsloth-studio](../stacks/unsloth-studio/compose.yaml) | greenland | Parked at Rick’s request. A normal Compose apply starts Studio and can compete with inference. |
| [model-dl](../stacks/model-dl/install.sh) · [notes](../stacks/model-dl/README.md) | tasmania, greenland, australia | Install pinned download and verification jobs. Job execution is separate. |
| [model-import](../stacks/model-import/install.sh) · [notes](../stacks/model-import/README.md) | greenland, australia | Import verified model files from removable media. |
| [experiment-runner](../stacks/experiment-runner/install.sh) | greenland | Provide a separate environment for Ground Control experiments. |

## Virtual machines, builds and local delivery

| Stack | Targets | Purpose and cautions |
|---|---|---|
| [australia-dev-vm](../stacks/australia-dev-vm/install.sh) | australia | Size the development VM on Australia. |
| [rick-dev](../stacks/rick-dev/install.sh) | australia | Define Rick’s development VM on Australia. |
| [dev-tools](../stacks/dev-tools/install.sh) | australia-dev | Install development tools. Its cache settings also feed the managed Shirelto profile. |
| [package-proxy](../stacks/package-proxy/compose.yaml) | australia | Cache npm, Maven, apt, Docker Hub, MCR and pinned downloads. |
| [image-prewarm](../stacks/image-prewarm/install.sh) | rick-dev | Preload development container images on Rick’s VM. |
| [ci-runner](../stacks/ci-runner/compose.yaml) · [notes](../stacks/ci-runner/README.md) | australia | Run four CI and two deployment runners. Only the deploy pair mounts local Docker. |
| [local-docker](../stacks/local-docker/install.sh) | australia | Run rootless Docker as localdeploy for the Shirelto local environment. |
| [local-registry](../stacks/local-registry/compose.yaml) | australia | Store local build images with a separate read endpoint and cleanup timer. |

## Ground Control and automation

| Stack | Targets | Purpose and cautions |
|---|---|---|
| [ground-control-user](../stacks/ground-control-user/install.sh) · [notes](../stacks/ground-control-user/README.md) | tasmania, greenland | Provision the dedicated v2 service account. Check the current daemon host separately. |
| [ground-control-v2](../stacks/ground-control-v2/install.sh) · [notes](../stacks/ground-control-v2/README.md) | greenland, tasmania | Run the daemon and release updater on Greenland. The Tasmania installer disables the previous instance. |
| [gc-check-tools](../stacks/gc-check-tools/install.sh) · [notes](../stacks/gc-check-tools/README.md) | greenland | Provide builder verification tools for v2. |
| [brief-check-watch](../stacks/brief-check-watch/install.sh) | tasmania | Alert on slow v2 standards checks using LiteLLM records. |
| [runner-watch](../stacks/runner-watch/install.sh) | australia-dev | Watch GitHub job failures and queue delays. Verify the timer owner before relying on alerts. |
| [lead-tools](../stacks/lead-tools/install.sh) | australia-dev | Earlier v1 lead actions server. The current LiteLLM lead_tools route goes to v2. |
| [loop-command](../stacks/loop-command/install.sh) | australia-dev | Earlier loop command responder for the v1 board. |
| [loop-dsh](../stacks/loop-dsh/install.sh) | australia-dev | Earlier loop’s DeepSeek Harness tooling. |
| [loop-tools](../stacks/loop-tools/install.sh) | australia-dev | Install tools for the v1 loop account. |
| [watcher-webhook](../stacks/watcher-webhook/install.sh) | australia-dev | Install the previous watcher’s Slack notification configuration. |
| [designer-browser](../stacks/designer-browser/install.sh) | australia-dev | Provide a headless browser for design tasks on the development VM. |

## Lead sessions and credentials

| Stack | Targets | Purpose and cautions |
|---|---|---|
| [orca-server](../stacks/orca-server/install.sh) | rick-dev, tasmania | Serve Orca terminals for the lab and development workspaces. |
| [lead-channel](../stacks/lead-channel/install.sh) | tasmania, australia-dev, rick-dev | Launch lead sessions and Slack bridges. The Australia development VM has an empty lead list. |
| [lead-users](../stacks/lead-users/install.sh) | australia-dev, rick-dev | Provision separate lead accounts. Account presence alone does not identify a running session. |
| [lead-as-rick](../stacks/lead-as-rick/install.sh) | rick-dev | Migration of Ground Control’s lead into the shared Orca account. Can stop previous instances. |
| [lead-keys](../stacks/lead-keys/install.sh) | tasmania, rick-dev | Install approved shared keys on Rick’s VM and check expiry on Tasmania. |
| [lead-github](../stacks/lead-github/install.sh) | australia-dev | Configure GitHub App access for older development VM roles. |
| [lead-litellm-key](../stacks/lead-litellm-key/install.sh) | rick-dev | Provision a development model key in the selected account. Verify the current user first. |
| [gc2-lead-token](../stacks/gc2-lead-token/install.sh) | rick-dev | Manage the development bridge credential and install [gc2-upload](operations.md#attaching-files-to-a-ground-control-brief) for brief attachments. |
| [dev-lead-role](../stacks/dev-lead-role/install.sh) | rick-dev | Install Antigravity role instructions and the v2 bridge. Check for overlap with managed profiles. |
| [dev-lead-slack](../stacks/dev-lead-slack/compose.yaml) | tasmania | Parked Slack adapter behind a Compose profile. |
| [codex-cli](../stacks/codex-cli/install.sh) | tasmania, rick-dev | Install Codex and its base configuration for the selected account. |
| [codex-rick-key](../stacks/codex-rick-key/install.sh) | tasmania | Configure Rick’s separate Codex gateway key. Outside the lab-lead profile. |
| [claude-github-mcp](../stacks/claude-github-mcp/install.sh) | rick-dev | Configure the standalone Claude GitHub connector on Rick’s VM. |
| [antigravity-cli](../stacks/antigravity-cli/install.sh) | rick-dev, tasmania | Install the optional Antigravity CLI. |
| [rick-dev-agy](../stacks/rick-dev-agy/install.sh) | rick-dev | Provide browser support for Antigravity sessions. |
| [dsh-cli](../stacks/dsh-cli/install.sh) | rick-dev | Install the standalone DeepSeek Harness for Rick’s VM. |
