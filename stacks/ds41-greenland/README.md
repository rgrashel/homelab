# ds41-greenland

greenland's DeepSeek engine since 2026-12-15: diffbot's DeepSeek-V4.1-Flash-1214 EXL3 3bpw pack @f39eeeb (downloaded straight
from the Hub by stacks/model-dl, job ds41-flash-1214-exl3, to /data/model-dl), vLLM TP2 on the 2 RTX PRO 6000 Workstation cards,
the pack's own recipe. Replaces stack ds41-engine on greenland (greenland left its HOSTS; install.sh disables ds41-engine-boot).

    ./apply.sh ds41-greenland greenland     # recipe copy, serve-greenland.sh, kernel + CPU runtime builds, boot unit
    ~/.homelab/stacks/ds41-greenland/start.sh   # on greenland as lab-lead; ready in about 7-10 min
    ~/.homelab/stacks/ds41-greenland/stop.sh

API 127.0.0.1:30000 (bearer local, model deepseek-v4.1-flash), on the tailnet through stack engine-proxy; LiteLLM names
deepseek-v4.1-flash-greenland and deepseek-v4.1-flash-messages.
