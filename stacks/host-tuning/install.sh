#!/usr/bin/env bash
# Runs ON the host (apply.sh): kernel settings for australia, where the CI runners, the DeepSeek engine, the australia-dev
# VM and local share one 512 GB machine. Rick's yes 2026-11-19 (terminal: "Try A and re-test"), after research he asked for.
#
# transparent_hugepage/defrag: madvise -> defer.
# Why (measured 2026-11-19): front-end tests in CI timed out (#1014, main 17faadc). bpftrace showed the stalls are order-9
# (2 MB huge page) direct compaction in the jobs themselves, 320 of 343 by `rolldown-worker` (Vite's Rust bundler):
# rolldown's allocator, mimalloc v3, madvise(MADV_HUGEPAGE)s its memory by default (MI_DEFAULT_ALLOW_THP 2, options.c;
# prim.c), and under defrag=madvise such a fault compacts/reclaims synchronously. Runner cgroups lost 8-12 s of CPU
# (throttled at cpus: 24, compaction is charged to the job) and 10-16 s to memory stalls in single 20 s windows.
# Why defer fixes it: vma_thp_gfp_mask() returns GFP_TRANSHUGE_LIGHT | __GFP_KSWAPD_RECLAIM under defer (no
# __GFP_DIRECT_RECLAIM), so __alloc_pages_slowpath neither compacts nor reclaims in the faulting task; a huge page that
# is not free at once falls back to normal pages and kcompactd/khugepaged work in the background
# (linux v7.0 mm/huge_memory.c, mm/page_alloc.c; Documentation/admin-guide/mm/transhuge.rst). Same fix: golang/go#61718.
# Known case with rolldown: davidvornholt/wordhold#206 (Vite pre-bundling 0.25 s -> 30-140 s under defrag=madvise).
# Cost: fewer huge pages at fault time; background kcompactd/kswapd CPU.
# Not changed: vm.watermark_scale_factor stays 10 (the research found no support for raising it here). An earlier version
# of this script that also set it to 100 was applied by mistake at 22:02:54Z and reverted by hand at once (Rick told).
# Undo: delete /etc/tmpfiles.d/homelab-thp.conf and run `echo madvise | sudo tee /sys/kernel/mm/transparent_hugepage/defrag`.
set -euo pipefail
cd "$(dirname "$0")"
t=$(mktemp)
printf '# Managed by the homelab repo (stack host-tuning); do not edit by hand.\nw /sys/kernel/mm/transparent_hugepage/defrag - - - - defer\n' > "$t"
sudo install -m 644 "$t" /etc/tmpfiles.d/homelab-thp.conf
rm -f "$t"
sudo systemd-tmpfiles --create /etc/tmpfiles.d/homelab-thp.conf
echo "host-tuning: watermark_scale_factor=$(cat /proc/sys/vm/watermark_scale_factor) (unchanged) thp defrag: $(cat /sys/kernel/mm/transparent_hugepage/defrag)"
