# greenland: slow Flare prompt processing and the PCIe peer-to-peer settings (2026-12-12)

Labels: **measured** (by us, raw log in `evidence-20261212/`), **source** (quoted from the document linked),
**inferred** (our reasoning from the two), **unknown**. All times UTC.

## 1. What we measured

| What | Result | Evidence |
|---|---|---|
| Inkling 2 Small on Flare, TP4, started with `--bypass-performance-check` (06:02Z) | serves; coding answer correct, tool call round trip correct, decode 138–152 tok/s | session log 06:03–06:08Z |
| Prompt processing, one request at a time, 437 → 16,289 tokens (06:09–06:11Z) | 137–192 tok/s at every size, so time grows linearly with length | `flare-prefill-sweep-0609.log` |
| GPUs during that sweep (116 one-second samples per GPU) | SM busy 100%, power 91–99 W of 300 W, memory activity 1% | `flare-prefill-sweep-0609.dmon.txt` |
| Same 4 cards, DeepSeek V4.1 Flash on vLLM-Moet r39 | ~17,000 tok/s prompt processing | earlier engine runs (memory: greenland server) |
| `nvidia-smi topo -p2p r` | OK for every GPU pair | 06:0xZ, terminal |
| greenland kernel | `iommu: Default domain type: Translated` (dmesg), no `iommu=` on `/proc/cmdline`, no vfio module, no VM devices | 06:1xZ, terminal |
| `flare doctor --gpus 0,1,2,3` | 8 FAIL: 2 NVIDIA driver options, 4 driver RegistryDwords, IOMMU translating (DMA-FQ) on all 4 GPUs, ACS P2P redirection on the 4 root ports 00:01.1, 20:01.1, c0:01.1, f0:01.1 | `flare-doctor-0613.txt` |

## 2. What the sources say

1. **Flare's TP collectives are GPU spin-loops over PCIe peer writes.** "The b12x PCIe spin-barriers issue
   system-scope stores to peer signal slots, loads from local slots, and local-memory atomics" —
   hyperflare-inference `docs/same-process-tp.md` lines 18–20 at commit 1204b6d (the commit in our image).
2. **Flare requires these host settings for PCIe TP > 1** and aborts without them unless bypassed — `docs/cli-design.md`
   lines 463–467 (`flare run`) and 492–499 (`flare doctor`: driver params, IOMMU `off` or `identity`, ACS disabled on
   the bridges between the GPUs), same commit. The doctor's remediation text is in `flare-doctor-0613.txt`.
3. **NVIDIA: translated IOMMU is unsupported for PCIe P2P on bare-metal Linux.** CUDA Programming Guide §3.4.2.5:
   "On Linux specifically, CUDA and the display driver do not support IOMMU-enabled bare-metal PCIe peer-to-peer memory
   transfer ... The IOMMU must be disabled when running Linux on a bare metal system to prevent silent device memory
   corruption." https://docs.nvidia.com/cuda/cuda-programming-guide/03-advanced/multi-gpu-systems.html#host-iommu-hardware-pci-access-control-services-and-vms
4. **NVIDIA: ACS redirection costs P2P performance.** Same section: ACS "redirects all PCI point-to-point traffic through
   the CPU root complex, which can cause significant performance loss". NCCL troubleshooting adds "or even a hang", and
   for translated IOMMU: "avoid translated IOMMU mode for GPU PCIe P2P. Disable IOMMU translation for the GPU path."
   https://docs.nvidia.com/deeplearning/nccl/user-guide/docs/troubleshooting/gpu_troubleshooting.html
5. **The IOMMU mode can change per group at run time, without a reboot**, but only while no driver is bound to any device
   in the group (kernel ABI doc, since v5.11): `/sys/kernel/iommu_groups/<grp>/type` accepts `identity`.
   https://github.com/torvalds/linux/blob/master/Documentation/ABI/testing/sysfs-kernel-iommu_groups
   Each GPU's group on greenland holds only the GPU and its own audio function (measured).

## 3. What we infer, and what is unknown

- **Inferred:** the slow prompts come from Flare's peer spin-barriers waiting on peer writes that ACS sends through the
  CPU root complex and the IOMMU translates. Fits: 100% SM busy at a third of power with ~1% memory activity (spinning,
  not computing), and DeepSeek's vLLM path is not built on these spin-barriers.
- **Unknown:** how much each setting contributes, and whether fixing them reaches the recipe's qualified speed (Flare's
  docs give no prompt-processing number for Inkling 2 Small on 4x RTX PRO 6000). Also unknown why the cost is flat per
  token rather than per chunk.
- **Inferred risk, not only speed:** per source 3, the DeepSeek engine has also been running P2P in an NVIDIA-unsupported
  configuration (translated IOMMU). No corruption has been observed; none was looked for.
- **Trade-off (source 5 and 4):** identity IOMMU and ACS off remove DMA isolation between devices. greenland runs no VMs
  and no device passthrough (measured), which is the case NVIDIA's guidance is written for.

## 4. Ways to apply (none done yet)

| Change | Takes effect | Survives reboot | Disruption |
|---|---|---|---|
| ACS off on the 4 root ports (`setpci ... ECAP_ACS+0x6.w=0000`) | at once | no (needs a boot-time unit or `pci=disable_acs_redir=`) | stop Flare first |
| IOMMU identity for the 4 GPU groups (sysfs, source 5) | at once | no (needs `iommu=pt` on the kernel line) | GPU and audio drivers unbound: NVIDIA driver unloaded, desktop session stopped |
| NVIDIA driver options (`/etc/modprobe.d`, text in the doctor report) | next driver load | yes | NVIDIA driver reload, same as above |

Measuring step by step (ACS first, then the rest) shows what each change is worth before anything is made permanent.

## 5. ACS attempt, 06:15Z: blocked by Secure Boot lockdown (nothing changed)

- **Measured:** `acs-off.sh` ran with Flare stopped. Each `setpci` write failed "Operation not permitted"; dmesg:
  "Lockdown: setpci: direct PCI access is restricted". ACSCtl stayed `001d` on all 4 ports. greenland has
  `SecureBoot enabled` (mokutil) and `/sys/kernel/security/lockdown` = `[integrity]`. Flare restarted unchanged, serving 06:17Z.
- **Source:** the kernel refuses PCI config-space writes from user space under lockdown:
  `drivers/pci/pci-sysfs.c` `security_locked_down(LOCKDOWN_PCI_ACCESS)` in the config write path,
  https://github.com/torvalds/linux/blob/master/drivers/pci/pci-sysfs.c ; `man 7 kernel_lockdown`.
- **So ACS can only change at boot:** kernel parameter `pci=disable_acs_redir=<dev>;...` ("allow P2P traffic between devices
  through bridges without forcing it upstream. Note: this removes isolation between devices",
  https://github.com/torvalds/linux/blob/master/Documentation/admin-guide/kernel-parameters.txt), a BIOS setting, or
  Secure Boot off. Every one of these needs a reboot.
- **Still possible without a reboot (source, not tried):** the IOMMU identity switch is not lockdown-gated; it needs only
  CAP_SYS_ADMIN and CAP_SYS_RAWIO (`drivers/iommu/iommu.c` `iommu_group_store_type`). The NVIDIA driver options need a
  driver reload. Both stop the desktop session on greenland.

## 6. IOMMU passthrough + NVIDIA driver options, 06:22–06:28Z (Rick's yes ~06:20Z): prompt processing ~27x faster

- **Applied without a reboot** with stack `gpu-p2p` (b660dac, fdd4c28): `/etc/modprobe.d/homelab-nvidia-p2p.conf` and
  `reload.sh identity` (driver unloaded ~15 s; desktop, fan curve, lights, DCGM, power limits restarted). The first try
  (06:22Z) got EPERM on the IOMMU type write; the second (06:23Z) succeeded with every group member unbound (cause of the
  first refusal unknown; the kernel returns EPERM while a group still has an owner).
- **Measured:** `flare doctor` 7 of 8 PASS; only "PCIe ACS" still FAIL (`flare-doctor-0624.txt`). Flare still started with
  `--bypass-performance-check` for that one.
- **Measured, same sweep script, same core:** (`flare-prefill-sweep-0625.log`, before: `flare-prefill-sweep-0609.log`)

| Prompt tokens | Before (06:09Z) | After (06:25Z) |
|---|---|---|
| ~400 | 170 tok/s | 2,033 tok/s |
| ~2,000 | 137 | 4,899 |
| ~4,000 | 192 | 5,264 |
| ~8,000 | 187 | 5,156 |
| ~16,000 | 191 | 5,114 |

- **Measured, end-to-end** (`flare-e2e-0627.log`): coding answer correct (asserts pass), tool call round trip correct,
  36,837-token prompt TTFT 7.32 s = 5,031 tok/s (was 182.87 s = 201 tok/s), decode 302–308 tok/s (was 138–152).
- **Not persistent:** the IOMMU type returns to translated (DMA-FQ) at the next boot; the driver options stay. Keeping
  passthrough across boots needs `iommu=pt` on the kernel command line (Flare doctor remediation text; kernel-parameters.txt).
- **Unknown:** whether turning ACS off (boot-time only, section 5) would add anything on top.

## 7. Why prompt processing stops at ~5,000 tok/s (06:37–06:45Z)

- **Measured** (`flare-prefill-100k-0637.{log,dmon.txt}`): one 97,786-token prompt took 20.45 s = 4,781 tok/s. Over its
  17–18 one-second samples per GPU: power 175–182 W (cap 275/300 W), SM busy 94–100%, memory activity 16–18%,
  SM clock ~2,170 MHz, **PCIe receive 27–37 GB/s and send 28–37 GB/s per GPU on average, peaks 44 GB/s**.
- **Source (recipe code, hyperflare-recipes d14ddc9 in our image):**
  - `recipes/inkling2/decoder.py` lines 5–7: "Ranks on one host reduce FP32 partial sums" (BF16 only across RoCE hosts).
  - Same file lines 160 and 217: two full-row reductions per layer (attention and MLP); `config.json`: 48 layers,
    hidden 4,608.
  - `components/collectives.py` `PreparedChunkedAllReduce` (line 1732): prefill rows are reduced in chunks through the
    b12x PCIe all-reduce (one-shot or DMA).
  - `recipes/inkling2/bootstrap.py` line 210ff: `--row-shard-prefill` (reduce-scatter to row shards instead of full-row
    all-reduce) "requires multi-host RoCE tensor parallelism"; refused on a single host. Flare's DeepSeek V4.1 recipe has a
    row-sharded **PCIe** DMA prefill for TP4 SM120 (`docs/TODO.txt` line 217), Inkling 2 does not.
- **Inferred:** 48 × 2 × 4,608 × 4 bytes = 1.77 MB of FP32 partial sums per token per GPU. In a one-shot all-reduce each GPU
  reads the other three: ~5.3 MB per token, so 4,781 tok/s ≈ 25 GB/s each way, which matches the measured 27–37 GB/s
  (the rest: other collectives). PCIe Gen5 x16 tops out near 64 GB/s per direction in theory (less in practice, and
  ACS still routes peer traffic through the CPU root complex). GPUs at ~60% of their power cap = waiting, not computing.
  So prompt processing here is limited by PCIe traffic from FP32 full-row reductions, not by GPU compute.
- **Levers, none tried:** (a) ACS off at boot: may raise the PCIe ceiling, gain unknown. (b) BF16 reductions on one host:
  halves the traffic, needs a recipe change (numerics differ from what was qualified). (c) a single-host row-sharded
  prefill like DeepSeek's: a code change upstream. Chunk size does not change bytes per token.

## 8. Single-host row-sharded BF16 prefill (patch `patches/inkling2-row-shard-pcie.patch`, Rick's yes): prompt processing ~2x

- **What changed:** lever (c) of section 7. Prefill layers of >= 2048 rows reduce-scatter BF16 partial sums to row shards
  over the b12x PCIe DMA runtime and all-gather them back, instead of the FP32 full-row one-shot all-reduce. Image
  `flare-prep:hfi-1204b6d-hfr-d14ddc9-fi-123e5bd-rsp2` (91fb7da), core `gb202-tp4-202612120731`, served since 07:33:56Z.
- **Measured:** the first export (image -rsp1) failed at "Construct graph catalog", 07:02Z: the DMA all-gather needs a
  `[world, *source]` output, the edge exchange used the RoCE `[edges, world*columns]` layout. Fixed in -rsp2; export
  07:04–07:31Z (`flare-export-rsp2-0704.log`). Old core 0552 served 07:03–07:04Z only; Inkling down 06:58–07:03Z and 07:04–07:34Z.
- **Measured, same scripts** (`flare-rsp2-measure-0734.{log,dmon.txt}`; before: section 6 and 7):

| Prompt tokens | Core 0552 | Core 0731 (row-sharded) |
|---|---|---|
| ~400 | 2,033 tok/s | 1,806 |
| ~2,000 | 4,899 | 9,944 |
| ~4,000 | 5,264 | 11,824 |
| ~8,000 | 5,156 | 11,567 |
| ~16,000 | 5,114 | 11,382 |
| 97,786 | 4,781 (20.45 s) | 9,745 (10.03 s) |
| e2e 36,837, TTFT | 5,031 (7.32 s) | 10,878 (3.39 s) |

- **Measured, e2e:** coding answer correct (asserts pass), tool call round trip correct, decode 336 / 315 tok/s (was 302–308).
- **Measured, dmon over the sweep** (samples > 150 W): power 253–263 W average per GPU (was 175–182 W), PCIe receive
  16–19 GB/s and send 16–19 GB/s per GPU (was 27–37 GB/s). So less PCIe traffic per token and the GPUs closer to their cap.
- **Numerics (inferred):** BF16 partial sums in prefill layers, as upstream does across RoCE hosts; not qualified by
  Flare for a single host. The two e2e answers were correct; no wider quality check was run.
- **Not persistent:** the serve script is started by hand (`TAG=...-rsp2 CORE_ENTRY=gb202-tp4-202612120731
  ./inkling2-small-serve.sh --bypass-performance-check`); engine-boot does not start it.

### 8.1 Long prompts and concurrent requests on core 0731 (07:37–07:43Z, Rick's yes)

Script `evidence-20261212/long_conc.py`, log `flare-rsp2-long-conc-0738.{log,dmon.txt}`. Core limits: max context
1,048,576 tokens, concurrency 8, KV 2,179,072 tokens. All **measured**:

| One prompt | Time | Prefill |
|---|---|---|
| 192,585 tokens | 23.4 s | 8,238 tok/s |
| 399,660 | 65.7 s | 6,088 |
| 757,073 | 182.8 s | 4,142 |

| Parallel requests | 16K prompts, aggregate prefill | 512 output tokens each, aggregate / per request (whole request time) |
|---|---|---|
| 1 | 11,091 tok/s | 215 / 215 tok/s |
| 4 | 11,177 | 371 / 93 |
| 8 | 11,196 | 512 / 64 |

- Prefill throughput is flat across concurrency (~11.2K tok/s shared); it falls with prompt length (inferred: attention
  over the longer context).
- GPU 0 (slot 3) at 88–89 °C, fan 100 % through the long prompts; others 67–79 °C; 253–298 W.
