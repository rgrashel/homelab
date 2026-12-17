# it-proto (greenland)

Step 1 of the per-branch integration-test container (Rick 2026-12-17: "prototype the container first. Step by step").
Only the lifecycle: a prompt goes in, dsh answers through LiteLLM, `result.json` comes out, the container is gone.
No code checkout, no Docker inside yet.

- Image `homelab/it-proto:step1`: Node 22 + dsh 0.2.2-rc.1 (v2's pin) + the builder's dsh overlay (`image/dsh-patch.yml`,
  verbatim from a v2 builder run except the model: `deepseek-v4.1-flash-greenland`, so it uses greenland's engine, never australia's).
- Key: LiteLLM `it-proto-greenland` (only deepseek-v4.1-flash-greenland, 120 rpm, 4 parallel), `secrets.sops.yaml`,
  installed at ~/.config/it-proto/litellm.key (600) and mounted read-only. Rick's yes 2026-12-17.
- Run: `it-proto-run "prompt"` -> ~/it-proto/runs/<time>/{out/result.json,out/dsh.ndjson,host.json}.
  Container: --rm, not privileged, cap-drop ALL, read-only root, 4 CPUs / 4 GB, no Docker socket, only its in/out folders.
- Undo: `docker rmi homelab/it-proto:step1`, remove ~/.config/it-proto, ~/it-proto, ~/.local/bin/it-proto-run, delete the key in LiteLLM.

## Step 2: check out a branch and build it (Rick 2026-12-17)

`it-proto-build BUNDLE BRANCH [ci|devup] [cold|warm]` on greenland: a throwaway container (image homelab/it-proto:step2, JDK 25 +
Node 22.23.4 + dsh) clones BRANCH from a git bundle and runs either shirelto CI's package command (ci) or the build part of dev-up (devup: npm ci twice + Maven compile). The result is in
`out/result.json` (checkout and build seconds, whether the app jar and the UI were built) and the log in `out/build.log`.
cold = empty Maven/npm caches; warm = caches kept in ~/it-proto/cache. Undo: delete ~/it-proto/cache too.
