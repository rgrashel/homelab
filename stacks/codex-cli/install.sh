#!/usr/bin/env bash
# Runs ON the host (apply.sh): OpenAI's Codex CLI for Rick's own development on tasmania and his dev VM rick-dev (Rick 2026-11-20, Slack DM:
# "I want to do some development on shirelto on tasmania. But I want to use codex."). Signs in with Rick's ChatGPT
# account (he logs in himself: `codex login --device-auth`), so it gets the models his plan has.
# Source: OpenAI's official release package from github.com/openai/codex (codex-package-<target>.tar.gz: the CLI plus
# its exec server, rg and its own sandbox helper), pinned by version and sha256 (the release asset digest). The bare
# `codex-<target>` binary is not enough (0.171.0, tested 2026-11-20): it refuses to start ("this CLI has no complete local package").
# Laid out exactly as OpenAI's standalone installer (chatgpt.com/codex/install.sh) does: the package in
# ~/.codex/packages/standalone/releases/<ver>-<target>, `current` -> it, ~/.local/bin/codex -> current/bin/codex.
# NOT the snap "codex": that one is published by a third party (jcat), not OpenAI.
# The package's bundled bwrap is Codex's own sandbox helper for Rick's sessions on this host; nothing is installed system
# wide and the CI runners are untouched (Rick's "Bwrap should not be added", 2026-11-18, was about the runners).
# Bump: set VERSION and SHA256 from `gh api repos/openai/codex/releases/tags/rust-v<ver>` (asset
# codex-package-x86_64-unknown-linux-musl.tar.gz, field digest), commit, apply.
set -euo pipefail
VERSION=0.179.0   # 2026-12-22: the version rick-dev's leads run (was 0.173.0 since 2026-12-02)
TARGET=x86_64-unknown-linux-musl
SHA256=415bdd1152999b6d54c36986fb8f0b6fcf0ed6dfd1fdeab6f3137273cf1eb3cf
root="$HOME/.codex/packages/standalone"
rel="$root/releases/$VERSION-$TARGET"
bin="$HOME/.local/bin/codex"
# Never downgrade (2026-12-20: rick-dev had updated itself to 0.179.0, and an apply would have pointed `current` back to
# 0.173.0): when `current` is a newer release Codex installed itself, keep it; VERSION is the minimum.
cur=$(readlink "$root/current" 2>/dev/null || true); curver=$(basename "${cur:-x}" | sed "s/-$TARGET\$//")
if [ -x "$cur/bin/codex" ] && [ "$(printf '%s\n%s\n' "$VERSION" "$curver" | sort -V | tail -1)" = "$curver" ] && [ "$curver" != "$VERSION" ]; then
  VERSION=$curver; rel=$cur; echo "codex-cli: keeping self-updated $VERSION (pin is a minimum)"
fi
if [ ! -x "$rel/bin/codex" ] || [ "$("$rel/bin/codex" --version 2>/dev/null | awk '{print $2}')" != "$VERSION" ]; then
  d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
  curl -fsSL -o "$d/pkg.tar.gz" "https://github.com/openai/codex/releases/download/rust-v$VERSION/codex-package-$TARGET.tar.gz"
  echo "$SHA256  $d/pkg.tar.gz" | sha256sum -c --quiet
  mkdir -p "$d/pkg" && tar -xzf "$d/pkg.tar.gz" -C "$d/pkg"
  ln -sf bin/codex "$d/pkg/codex"
  mkdir -p "$root/releases" && rm -rf "$rel" && mv "$d/pkg" "$rel"
  echo "codex-cli: installed package $VERSION"
fi
[ "$(readlink "$root/current" 2>/dev/null)" = "$rel" ] || { ln -sfn "$rel" "$root/current.tmp" && mv -T "$root/current.tmp" "$root/current"; }
mkdir -p "$HOME/.local/bin"
[ "$(readlink "$bin" 2>/dev/null)" = "$root/current/bin/codex" ] || { rm -f "$bin"; ln -s "$root/current/bin/codex" "$bin"; }
# AppArmor: let Codex's bundled bwrap create user namespaces, or its sandbox cannot start on Ubuntu (see apparmor/codex-bwrap).
prof=/etc/apparmor.d/codex-bwrap
if ! sudo cmp -s apparmor/codex-bwrap "$prof"; then
  sudo install -m 644 apparmor/codex-bwrap "$prof" && sudo apparmor_parser -r "$prof" && echo "codex-cli: AppArmor profile codex-bwrap loaded"
fi
# lab-lead on tasmania (Rick 2026-12-22: "Install it for lab-lead"): the program only. The LiteLLM key and config.toml
# settings below are Rick's (key alias rick-dev), so they go to rick alone; lab-lead's Codex sign-in is set up separately.
if [ "$(id -un)" != rick ]; then echo "codex-cli: $("$bin" --version) -> $(readlink -f "$bin") (program only for $(id -un))"; exit 0; fi
# rick-dev and tasmania: the LiteLLM key for Codex's `litellm` provider (Rick's own ~/.codex/config.toml, [model_providers.litellm],
# auth = cat ~/.config/litellm/litellm.key). Until 2026-12-01 it lived in dsh's folder (~/.config/dsh-lab): repoint once.
if [ -f secrets/litellm.key ]; then
  install -d -m 700 "$HOME/.config/litellm"
  install -m 600 secrets/litellm.key "$HOME/.config/litellm/litellm.key"
  if [ -f "$HOME/.codex/config.toml" ]; then sed -i "s|$HOME/.config/dsh-lab/litellm.key|$HOME/.config/litellm/litellm.key|" "$HOME/.codex/config.toml"; fi
fi
# tasmania and rick-dev (Rick 2026-12-02: "codex installed on tasmania also pointing to DeepSeek v4.1 Flash 1017 by default and with
# no tooltips"): in ~/.codex/config.toml, which Codex and Orca also write, set only these keys and leave the rest alone:
# top-level model + model_provider (the LiteLLM pool name; both engines serve DeepSeek-V4.1-Flash-1017), [tui] show_tooltips,
# (the [model_providers.litellm] block is written below, with the key). `codex -m <model>` or a profile still overrides per run.
# rick-dev too since 2026-12-03 (Rick: rick-dev should default to DeepSeek as well, for Orca's bots and sessions there).
if [ "${HOMELAB_HOST:-}" = tasmania ] || [ "${HOMELAB_HOST:-}" = rick-dev ]; then
  install -d -m 700 "$HOME/.codex"
  python3 - "$HOME/.codex/config.toml" <<'PY'
import os, re, sys
p = sys.argv[1]
s = open(p).read() if os.path.exists(p) else ""
m = re.search(r"(?m)^\[", s); top, rest = (s[:m.start()], s[m.start():]) if m else (s, "")
for k, v in (("model_provider", '"litellm"'), ("model", '"deepseek-v4.1-flash"')):
    if re.search(rf"(?m)^{k}\s*=", top): top = re.sub(rf"(?m)^{k}\s*=.*$", f"{k} = {v}", top)
    else: top = f"{k} = {v}\n" + top
if not top.startswith("# Managed in part"):
    top = "# Managed in part by homelab stacks/codex-cli: model, model_provider, [tui] show_tooltips, [model_providers.litellm].\n" + top
if not top.endswith("\n\n") and rest: top = top.rstrip("\n") + "\n\n"
t = re.search(r"(?ms)^\[tui\][^\n]*\n(.*?)(?=^\[|\Z)", rest)
if t is None: rest = "[tui]\nshow_tooltips = false\n\n" + rest
elif re.search(r"(?m)^show_tooltips\s*=", t.group(1)):
    body = re.sub(r"(?m)^show_tooltips\s*=.*$", "show_tooltips = false", t.group(1)); rest = rest[:t.start(1)] + body + rest[t.end(1):]
else: rest = rest[:t.start(1)] + "show_tooltips = false\n" + rest[t.start(1):]
new = top + rest
if new != s:
    tmp = p + ".tmp"; open(tmp, "w").write(new); os.chmod(tmp, 0o600); os.replace(tmp, p); print("codex-cli: config.toml updated")
PY
fi
# rick-dev and tasmania (Rick 2026-12-02: "Okay, let's do Option 1", "I want tasmania orca to have access too"): web search
# for Codex, and so for Orca's Codex chats, terminals and bots, goes through the lab SearXNG via LiteLLM's MCP gateway
# (stacks/litellm mcp_servers.searxng, tool searxng-web_search, this LiteLLM key granted it). The [mcp_servers.searxng]
# block is rewritten each apply (a key change follows); its tool is pre-approved; Codex's own web search is turned off
# (top-level web_search = "disabled") so searches go to SearXNG, not OpenAI. Undo: delete this block and those two entries.
# The same block also sets the top-level model_context_window (see below).
if [ -f "$HOME/.config/litellm/litellm.key" ]; then
  install -d -m 700 "$HOME/.codex"
  python3 - "$HOME/.codex/config.toml" "$HOME/.config/litellm/litellm.key" <<'PY'
import os, re, sys
p, kf = sys.argv[1], sys.argv[2]
s = open(p).read() if os.path.exists(p) else ""
key = open(kf).read().strip()
m = re.search(r"(?m)^\[", s); top, rest = (s[:m.start()], s[m.start():]) if m else (s, "")
if re.search(r"(?m)^web_search\s*=", top): top = re.sub(r"(?m)^web_search\s*=.*$", 'web_search = "disabled"', top)
elif top.strip(): top = top.rstrip("\n") + '\nweb_search = "disabled"\n\n'
else: top = 'web_search = "disabled"\n\n'
# Context window 262,144 tokens for every model (Rick 2026-12-02: "Definitely don't want this. Want it to be 262144", about
# the ~1M window Codex took from LiteLLM's max_input_tokens). Codex keeps 5% back, so sessions record 249,036.
if re.search(r"(?m)^model_context_window\s*=", top): top = re.sub(r"(?m)^model_context_window\s*=.*$", "model_context_window = 262144", top)
else: top = top.rstrip("\n") + "\nmodel_context_window = 262144\n\n"
rest = re.sub(r"(?ms)^\[mcp_servers\.searxng(?:\.[^\]]*)?\][^\n]*\n.*?(?=^\[|\Z)", "", rest)
# [model_providers.litellm], rewritten each apply (Rick 2026-12-03: Orca's Codex with GPT 6.2 Sol got LiteLLM 403 once
# litellm became the default provider). Codex sends its ChatGPT login (requires_openai_auth) and the LiteLLM key in
# x-litellm-api-key, so one provider serves DeepSeek and the gpt-*/codex-* routes (LiteLLM forwards the ChatGPT login,
# as ground-control's code reviewer does: decision 1918). Key alias rick-dev allows deepseek-v4.1-flash, gpt-*, codex-*.
rest = re.sub(r"(?ms)^\[model_providers\.litellm\][^\n]*\n.*?(?=^\[|\Z)", "", rest)
rest = rest.rstrip("\n") + ('\n\n[model_providers.litellm]\n'
    '# Managed by homelab stacks/codex-cli.\n'
    'name = "LiteLLM (lab)"\nbase_url = "http://100.101.97.33:4000/v1"\nwire_api = "responses"\n'
    'requires_openai_auth = true\nsupports_websockets = false\n'
    'http_headers = { "x-litellm-api-key" = "Bearer ' + key + '" }\n')
rest = rest.rstrip("\n") + ('\n\n[mcp_servers.searxng]\n'
    '# Managed by homelab stacks/codex-cli: lab web search (SearXNG) through LiteLLM\'s MCP gateway.\n'
    'url = "https://llm.lab.shirelto.com/searxng/mcp"\n'
    'http_headers = { "x-litellm-api-key" = "Bearer ' + key + '" }\ndefault_tools_approval_mode = "approve"\n')
new = top + rest
if new != s:
    tmp = p + ".tmp"; open(tmp, "w").write(new); os.chmod(tmp, 0o600); os.replace(tmp, p); print("codex-cli: config.toml searxng MCP set")
PY
fi
echo "codex-cli: $("$bin" --version) -> $(readlink -f "$bin")"
