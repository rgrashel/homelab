#!/usr/bin/env bash
# Render this stack's secrets from secrets.sops.yaml into secrets/ (git-ignored, mode 600). Called by apply.sh.
#   tailscale_authkey   reusable tagged join key for local's https address env-router-local (#669)
#   oidc_client_id/_secret   dev's Google sign-in client, copied from AWS Secrets Manager (Rick 2026-11-11), so
#                            local signs in with Google at https://env-router-local.tail6fa71e.ts.net
#   s3_admin_secret_key/s3_app_secret_key   random 48-char [A-Za-z0-9] keys for local's SeaweedFS S3 store (shirelto #677)
#   s3_test_inbox_writer/_reader_secret_key   same kind, for the test-inbox bucket (Haraka writes, tests read; shirelto #743)
#   s3_email_reader_secret_key   same kind, read-only reader of the email bucket (shirelto #757)
#   database_readonly_password   same kind, local MySQL login shirelto-readonly (read-only troubleshooting; shirelto-lead 2026-11-16);
#                                also rendered by stacks/dev-tools into a client option file on australia-dev
#   agent_runner_model_key   LiteLLM key shirelto-local-runner (deepseek-v4.1-flash only, 120 rpm, 4 parallel) for local's agent
#                            runner, which calls https://llm.lab.shirelto.com/v1 (shirelto-lead 2026-11-26)
#   secrets_wrapping_key     32 random bytes, base64: the app's wrapping key for stored model endpoint keys (shirelto-lead
#                            2026-11-27, Models feature slice 1; local's deploy refuses to start without it)
set -euo pipefail
cd "$(dirname "$0")"
rm -rf secrets; install -d -m 700 secrets
umask 077
for k in tailscale_authkey oidc_client_id oidc_client_secret s3_admin_secret_key s3_app_secret_key s3_test_inbox_writer_secret_key s3_test_inbox_reader_secret_key s3_email_reader_secret_key database_readonly_password agent_runner_model_key secrets_wrapping_key; do
  sops decrypt --extract "[\"$k\"]" secrets.sops.yaml > "secrets/$k" 2>/dev/null || rm -f "secrets/$k"
done
