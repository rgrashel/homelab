// Build dsh's "litellm" provider from what LiteLLM offers this key (GET /v1/models), with per-model settings from
// /opt/dsh/config/litellm-models.json. Writes a patch overlay (JSON is valid YAML) for `dsh web --patch`.
// If LiteLLM cannot be reached, the models named in the settings file are offered, so dsh still starts.
import fs from "node:fs";
const cfg = JSON.parse(fs.readFileSync("/opt/dsh/config/litellm-models.json", "utf8"));
const out = process.argv[2] || "/tmp/litellm-provider.yml";
let ids;
try {
  const r = await fetch(`${cfg.provider.baseURL}/models`, { headers: { authorization: `Bearer ${process.env.LITELLM_KEY}` },
                                                         signal: AbortSignal.timeout(10000) });
  if (!r.ok) throw new Error(`HTTP ${r.status}`);
  ids = (await r.json()).data.map((m) => m.id).filter((id) => !id.includes("*"));
  console.error(`models-sync: LiteLLM offers ${ids.length} model(s): ${ids.join(", ")}`);
} catch (e) {
  ids = Object.keys(cfg.models);
  console.error(`models-sync: LiteLLM not reachable (${e.message}); using the configured models: ${ids.join(", ")}`);
}
const models = ids.map((id) => ({ id, name: id, ...cfg.default, ...(cfg.models[id] || {}) }));
const patch = [{ id: "llm-pi-ai", name: "@deepseek-ai/dsh-llm-pi-ai", config: { providers: { litellm: {
  displayName: cfg.provider.displayName, api: "openai-completions", baseURL: cfg.provider.baseURL, apiKeyEnv: "LITELLM_KEY",
  compat: { supportsDeveloperRole: false, maxTokensField: "max_tokens" }, reasoning: cfg.provider.reasoning, models } } } }];
fs.writeFileSync(out, JSON.stringify(patch, null, 1));
