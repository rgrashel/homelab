# host-hardening

Baseline host settings for the security initiative (Rick 2026-12-13). On tasmania, australia, greenland and australia-dev:

- SSH takes keys only (`/etc/ssh/sshd_config.d/10-keys-only.conf`), checked with `sshd -t` before a reload.
- `/home/rick` is 0750, so no other local user (the leads' future users included) can read Rick's files.
- Every `/etc/sudoers.d` file is root-owned and 0440.

rick-dev is Rick's own VM and is left alone. This stack never removes a sudoers file: removals need Rick's yes.
