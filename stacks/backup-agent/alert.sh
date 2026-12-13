#!/bin/sh
# Posts a failed backup to Slack #loop-alerts (run by homelab-backup-alert@<unit>.service, OnFailure= of the backup).
# The webhook URL is read from a root-only file and passed to curl on stdin, never on the command line.
# A unit name starting with "test" posts a clearly marked test message.
unit="$1"; host="$(hostname)"; now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
case "$unit" in test*) pre="TEST, please ignore: ";; *) pre="";; esac
msg="${pre}Backup failed on ${host}: ${unit} at ${now}. Owner: lab-lead (homelab stacks/backup-agent). Details: journalctl -u ${unit}"
printf 'url = "%s"\n' "$(cat /etc/homelab-backup/alert_webhook)" |
  curl -fsS --max-time 20 -K - -H 'Content-Type: application/json' --data "{\"text\": \"${msg}\"}" >/dev/null
