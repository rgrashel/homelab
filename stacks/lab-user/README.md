# lab-user

Declaratively provisions the dedicated `lab-lead` Linux user (UID/GID `2000:2000`) across the home lab hosts so `lab-lead` no longer masquerades as `rick`.

- **Trust boundary:** `lab-lead` SSHs only from `tasmania` (`from="100.111.97.35"`) into `lab-lead@<host>`, never `rick@<host>`.
- **Audit trail:** separate git identity (`lab-lead <lab-lead@lab.shirelto.com>`) and `sudo-rs` invocations logged natively to `journald`/`auth.log` under `lab-lead`.
- **`rick-dev` isolation:** no `docker` group and no `sudo` on `rick-dev` (protects `/home/rick/.config/gh`).
- **Honest `docker` caveat:** `lab-lead` gets the `docker` group on `tasmania`, `australia`, `greenland`, and `australia-dev` to run Compose stacks; `docker` group is root-equivalent on those 4 hosts. Rare host-level OS stacks (`apt-get`, `grub`, `modprobe`, `/etc/systemd/system/` installs) remain human (`rick`) operations.
- **Public key:** `lab-lead.pub` holds ONLY the public key for `/home/lab-lead/.ssh/id_ed25519_lab_lead` on `tasmania` (generated during Phase 1 apply; private key never enters git).
