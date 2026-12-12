"""Long prompts and concurrent requests against an OpenAI-compatible server.
Usage: python3 -I long_conc.py URL long N1 N2 ...      one request at a time, prompt of ~N tokens, max_tokens 1
       python3 -I long_conc.py URL prefill C TOKENS     C parallel requests of ~TOKENS each, max_tokens 1 (aggregate prefill)
       python3 -I long_conc.py URL decode C OUT         C parallel short prompts, OUT output tokens each, ignore_eos-free (aggregate decode)"""
import glob, json, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor

base, mode, args = sys.argv[1].rstrip("/"), sys.argv[2], [int(x) for x in sys.argv[3:]]
with urllib.request.urlopen(base + "/v1/models", timeout=30) as r:
    model = json.load(r)["data"][0]["id"]
corpus = ""
for f in sorted(glob.glob("/usr/lib/python3*/**/*.py", recursive=True)):
    try:
        corpus += f"\n# FILE {f}\n" + open(f).read()
    except Exception:
        pass
    if len(corpus) > 3_000_000:
        break
now = lambda: time.strftime('%H:%M:%SZ', time.gmtime())

def call(text, max_tokens):
    body = {"model": model, "messages": [{"role": "user", "content": text}], "max_tokens": max_tokens}
    req = urllib.request.Request(base + "/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
    t0 = time.time()
    with urllib.request.urlopen(req, timeout=3600) as r:
        u = json.load(r)["usage"]
    return u, time.time() - t0

if mode == "long":
    for i, n in enumerate(args):
        text = f"Run L{i} at {time.time()}.\n" + corpus[: n * 3] + "\nReply OK."
        u, dt = call(text, 1)
        pt = u["prompt_tokens"]
        print(f"{now()} long: prompt {pt:7d} tokens  {dt:7.2f} s  {pt/dt:7.0f} tok/s", flush=True)
elif mode == "prefill":
    c, n = args
    texts = [f"Run P{c}-{k} at {time.time()}.\n" + corpus[k * 1000:][: n * 3] + "\nReply OK." for k in range(c)]
    t0 = time.time()
    with ThreadPoolExecutor(c) as ex:
        res = list(ex.map(lambda t: call(t, 1), texts))
    wall = time.time() - t0
    tot = sum(u["prompt_tokens"] for u, _ in res)
    print(f"{now()} prefill x{c}: {tot} prompt tokens in {wall:.2f} s = {tot/wall:.0f} tok/s aggregate; per request {min(d for _, d in res):.2f}-{max(d for _, d in res):.2f} s", flush=True)
elif mode == "decode":
    c, out = args
    q = "Write a detailed explanation, with Python examples, of how a hash map handles collisions. Request {k}."
    t0 = time.time()
    with ThreadPoolExecutor(c) as ex:
        res = list(ex.map(lambda k: call(q.format(k=k), out), range(c)))
    wall = time.time() - t0
    tot = sum(u["completion_tokens"] for u, _ in res)
    print(f"{now()} decode x{c}: {tot} output tokens in {wall:.2f} s = {tot/wall:.0f} tok/s aggregate, {tot/wall/c:.0f} per request", flush=True)
