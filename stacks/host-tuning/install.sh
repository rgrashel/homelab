#!/usr/bin/env bash
# Runs ON the host (apply.sh): kernel memory settings for australia, where the CI runners, the DeepSeek engine and local
# share 512 GB (2026-11-19, Rick's yes in #leads after CI timeouts on #1014 and main 17faadc).
# Measured: memory stalls on australia are normally zero (7-day p95 0.00) but reached 0.37-0.69 at 20:37-21:02Z and 0.55 at
# 02:46-03:31Z, exactly when front-end tests timed out, with ~70 GiB free: the runners' huge-page requests (madvise; 18,689
# in ci-2 alone) made the job wait while the kernel compacted memory (46,906 compaction stalls since boot), plus direct
# reclaim. Two settings, both reversible at once:
# - transparent_hugepage/defrag madvise -> defer: a huge-page request that cannot be met right away gets normal pages and
#   kcompactd defragments in the background; no job waits for compaction.
# - vm.watermark_scale_factor 10 -> 100 (1% of RAM, ~5 GB): kswapd frees memory earlier, so allocations rarely hit direct reclaim.
# Undo: delete the two files below and run `sudo sysctl -w vm.watermark_scale_factor=10` and
#       `echo madvise | sudo tee /sys/kernel/mm/transparent_hugepage/defrag`.
set -euo pipefail
cd "$(dirname "$0")"
t=$(mktemp)
printf '# Managed by the homelab repo (stack host-tuning); do not edit by hand.\nvm.watermark_scale_factor = 100\n' > "$t"
sudo install -m 644 "$t" /etc/sysctl.d/90-homelab-memory.conf
printf '# Managed by the homelab repo (stack host-tuning); do not edit by hand.\nw /sys/kernel/mm/transparent_hugepage/defrag - - - - defer\n' > "$t"
sudo install -m 644 "$t" /etc/tmpfiles.d/homelab-thp.conf
rm -f "$t"
sudo sysctl -q -p /etc/sysctl.d/90-homelab-memory.conf
sudo systemd-tmpfiles --create /etc/tmpfiles.d/homelab-thp.conf
echo "host-tuning: watermark_scale_factor=$(cat /proc/sys/vm/watermark_scale_factor) thp defrag: $(cat /sys/kernel/mm/transparent_hugepage/defrag)"
