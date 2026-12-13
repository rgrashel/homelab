# lab-user

Declaratively provisions the dedicated `lab-lead` Linux user (UID/GID `2000:2000`) across the home lab hosts so `lab-lead` no longer masquerades as `rick`.

- **Trust boundary:** `lab-lead` SSHs only from `tasmania` (`from="100.111.97.35"`) into `lab-lead@<host>`, never `rick@<host>`.
- **Audit trail:** separate git identity (`lab-lead <lab-lead@lab.shirelto.com>`) and `sudo-rs` invocations logged natively to `journald`/`auth.log` under `lab-lead`.
- **`rick-dev` isolation:** no `docker` group and none of the lab sudo rules on `rick-dev`. Exception since 2026-12-13 (Rick's yes): `homelab-packages` below, which runs apt as root, so on `rick-dev` too lab-lead can no longer be said to be kept away from root.
- **Honest `docker` caveat:** `lab-lead` gets the `docker` group on `tasmania`, `australia`, `greenland`, and `australia-dev` to run Compose stacks; `docker` group is root-equivalent on those 4 hosts. `grub`, `modprobe` and reboots remain human (`rick`) operations.
- **Public key:** `lab-lead.pub` holds ONLY the public key for `/home/lab-lead/.ssh/id_ed25519_lab_lead` on `tasmania` (generated during Phase 1 apply; private key never enters git).
- **Packages (2026-12-13, Rick: "Yes. And that just go everywhere that we have machines/servers/VMs."):** `homelab-packages` (root-owned in /usr/local/sbin, sudo rule `/etc/sudoers.d/lab-lead-packages`) on all five machines: `status`, `plan`, `upgrade` (never removes; holds docker, containerd, the NVIDIA container toolkit and tailscale for the run), `upgrade-only NAME...`, `apply <stack>/packages/<host>.list` (installs; `-name` removes, refused if it drags other packages). Names only, the machine's existing sources only; needrestart suspended (restart services by hand, warn #leads). Held NVIDIA driver packages stay held. Lists live in stacks/host-packages.
