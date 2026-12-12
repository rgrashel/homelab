"""Expand the CSF-compressed expert scales of Inkling-2-Small-NVFP4-CSF into plain ModelOpt `weight_scale` tensors.

Why: Flare's `inkling2` TP4 recipe (hyperflare-recipes d14ddc9) loads only plain `<proj>.weight_scale` (E4M3) and rejects
any quant entry carrying `weight_scale_encoding`; only the single-GPU GB300 `inkling2_parallax` recipe reads the
`csf32_*` planes. Export attempts 2026-12-12 03:5xZ failed with KeyError ...experts.0.up_proj.weight_scale.

What it writes (DST, same filesystem as SRC): every SRC file hard-linked (no extra space), plus one
`model-scales-NNNNN-of-00048.safetensors` per source shard holding the decoded scales (~36.7 GB total), a rewritten
`model.safetensors.index.json` (weight_scale entries added; csf32 entries kept, ignition indexes every header tensor) and `config.json` /
`hf_quant_config.json` with every `weight_scale_encoding` key removed. SRC is never modified.

Decoder: hyperflare_recipes.components.sm103_nvfp4_csf_moe.decode_csf32_numpy (the one inkling2_parallax uses);
--check N re-decodes N matrices per shard with the independent reference decoder in
hyperflare_recipes.reference.qwen38_quant.decode_csf_scales and fails on any mismatch.

Run inside the flare-prep image:  python3 expand-csf-scales.py SRC DST [--shards 1,2] [--jobs 16] [--check 2]
"""
import argparse, json, os, sys, time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

PLANES = ("bases", "codes", "page_bases", "offsets", "exceptions")
REWRITTEN = ("model.safetensors.index.json", "config.json", "hf_quant_config.json")


def strip_encoding(node):
    if isinstance(node, dict):
        return {k: strip_encoding(v) for k, v in node.items() if k != "weight_scale_encoding"}
    if isinstance(node, list):
        return [strip_encoding(v) for v in node]
    return node


def expand_shard(src: str, dst: str, shard: str, prefixes: list[str], check: int) -> tuple[str, str, dict, int, float]:
    import numpy as np
    import torch
    from safetensors import safe_open
    from safetensors.torch import save_file
    from hyperflare_recipes.components.sm103_nvfp4_csf_moe import decode_csf32_numpy
    from hyperflare_recipes.reference.qwen38_quant import decode_csf_scales

    t0 = time.time()
    out_name = shard.replace("model-", "model-scales-", 1)
    tensors, nbytes = {}, 0
    with safe_open(os.path.join(src, shard), framework="numpy") as f:
        for n, p in enumerate(prefixes):
            rows, packed = f.get_slice(f"{p}.weight").get_shape()
            cols = packed * 2 // 16
            parts = {c: f.get_tensor(f"{p}.weight_scale.csf32_{c}") for c in PLANES}
            scale = decode_csf32_numpy(parts, rows, cols)
            if n < check:
                ref = decode_csf_scales(*(torch.from_numpy(parts[c]) for c in PLANES), rows=rows, columns=cols)
                if not np.array_equal(np.asarray(ref, dtype=np.uint8).reshape(rows, cols), scale):
                    raise RuntimeError(f"{p}: fast and reference CSF decoders disagree")
            if bool(((scale & 0x7F) == 0x7F).any()):
                raise RuntimeError(f"{p}: decoded scale contains E4M3 NaN")
            tensors[f"{p}.weight_scale"] = torch.from_numpy(np.ascontiguousarray(scale)).view(torch.float8_e4m3fn)
            nbytes += scale.nbytes
    save_file(tensors, os.path.join(dst, out_name), metadata={"format": "pt"})
    return shard, out_name, {k: out_name for k in tensors}, nbytes, time.time() - t0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src"); ap.add_argument("dst")
    ap.add_argument("--shards", default="", help="comma list of shard numbers to do (prototype); default all")
    ap.add_argument("--jobs", type=int, default=16)
    ap.add_argument("--check", type=int, default=2, help="matrices per shard re-decoded with the reference decoder")
    a = ap.parse_args()
    src, dst = Path(a.src), Path(a.dst)
    index = json.loads((src / "model.safetensors.index.json").read_text())
    wmap = index["weight_map"]
    by_shard: dict[str, list[str]] = {}
    for name, shard in wmap.items():
        if name.endswith(".weight_scale.csf32_bases"):
            by_shard.setdefault(shard, []).append(name[: -len(".weight_scale.csf32_bases")])
    wanted = {f"model-{int(s):05d}-of-00048.safetensors" for s in a.shards.split(",") if s}
    todo = sorted(s for s in by_shard if not wanted or s in wanted)
    print(f"{sum(len(by_shard[s]) for s in todo)} matrices in {len(todo)} shards, jobs {a.jobs}", flush=True)

    dst.mkdir(parents=True, exist_ok=True)
    for f in src.iterdir():
        if f.is_file() and f.name not in REWRITTEN and not (dst / f.name).exists():
            os.link(f, dst / f.name)
    for name in ("config.json", "hf_quant_config.json"):
        (dst / name).write_text(json.dumps(strip_encoding(json.loads((src / name).read_text())), indent=2) + "\n")

    new_entries, total = {}, 0
    with ProcessPoolExecutor(a.jobs) as pool:
        futures = [pool.submit(expand_shard, str(src), str(dst), s, by_shard[s], a.check) for s in todo]
        for fut in futures:
            shard, out, entries, nbytes, secs = fut.result()
            new_entries.update(entries); total += nbytes
            print(f"{time.strftime('%H:%M:%SZ', time.gmtime())} {shard} -> {out}: {len(entries)} scales, "
                  f"{nbytes / 1e9:.2f} GB, {secs:.0f} s", flush=True)

    if wanted:
        print("prototype run (--shards): index not rewritten"); return
    # The csf32 planes stay indexed: ignition requires every tensor in a shard header to be in the index (else
    # "index/shard mismatch", 04:0xZ); the inkling2 recipe reads only the weight_scale names. total_size must cover all.
    wmap.update(new_entries)
    index["weight_map"] = dict(sorted(wmap.items()))
    index.setdefault("metadata", {})["total_size"] = int(index.get("metadata", {}).get("total_size", 0)) + total
    (dst / "model.safetensors.index.json").write_text(json.dumps(index, indent=2) + "\n")
    print(f"done: {len(new_entries)} scales, {total / 1e9:.2f} GB, index rewritten")


if __name__ == "__main__":
    main()
