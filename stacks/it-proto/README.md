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

## Step 3: dev-up and a login-page screenshot (Rick 2026-12-17)

`it-proto-devup BUNDLE BRANCH` on greenland runs `./mvnw -B exec:exec@dev-up` with SHIRELTO_DEV_TAILSCALE=off (shirelto#1952) for BRANCH in a throwaway container
(image homelab/it-proto:step3) and saves a Playwright screenshot of the app's address in `out/login.png`.
dev-up's Docker is a throwaway **privileged** docker:dind sidecar (Rick chose this, option 2, over Sysbox, which would
restart greenland's Docker and the engine, and over greenland's own Docker socket). The test container shares the
sidecar's network, so dev-up's 127.0.0.1 ports work unchanged; address http://127.0.0.1:21005, no Tailscale routes.
Runner and converter Lambdas are off for now. Everything but out/ and host.json is deleted after the run.

## Step 4: app and Mailpit only, for a builder elsewhere (2026-12-17)

`it-proto-up BUNDLE BRANCH [MINUTES]` runs plain dev-up (SHIRELTO_DEV_TAILSCALE=off) in the same throwaway sidecar setup and
exposes only the app, Mailpit and the documents gate on greenland's tailnet address over https with a per-run self-signed
certificate (`https://greenland.tail6fa71e.ts.net:<port>`; the session cookie is Secure, so plain http fails sign-in). No dsh:
the builder tests from its own host. It prints ready.json once dev-up answers; `it-proto-down RUN` removes the run, and a
reaper removes it after MINUTES (default 60) anyway.
