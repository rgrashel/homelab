# lab-lead-sudo

Full sudo for the `lab-lead` user on tasmania, australia and greenland (Rick 2026-12-17: "YOU however are the lab-lead
and you need full admin on all machines to make adjustments and monitor as necessary. It is actually a security risk if
you DON'T have the ability to respond to things as an admin."). rick-dev has had the same rule since 2026-12-16
(stacks/lab-user, 5e8d9c3).

The limit that matters stays: the other leads and the loop do not run as rick and get no sudo. This only widens lab-lead.

Apply: `./apply.sh lab-lead-sudo` (bootstraps through the scoped rule: installs the oneshot unit, starts it).
Undo: re-apply stacks/lab-user on a host (it reinstalls its sudoers file), or `sudo rm /etc/sudoers.d/lab-lead`.
