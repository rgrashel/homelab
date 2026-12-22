# ground-control-user

Creates the dedicated `ground-control` account (UID/GID 2001) on the [listed hosts](HOSTS) using sudo.
[Ground Control v2](../ground-control-v2/README.md) runs on Greenland. The account on Tasmania remains from the previous deployment.

- Locked password, no ssh keys, no supplementary groups (no `docker`, no `lab-lead`), home 0750.
- One sudo rule: `systemctl restart homelab-ground-control-v2.service`, for the self-updater's restart and rollback.
- Rick logs this user in to Claude and ChatGPT himself (`sudo -iu ground-control`), because LiteLLM's `anthropic/*`
  and `gpt-*` routes pass the client's own subscription login through.
