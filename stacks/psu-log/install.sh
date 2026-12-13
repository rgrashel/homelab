#!/usr/bin/env bash
# Runs ON australia via apply.sh. Security initiative (Rick 2026-12-13): psu-log.service ran as root executing
# /home/rick/llm/psu-log.py, a file rick can write, so anything running as rick could become root.
# Now: a root-owned copy of the script runs as the system user psulog and writes /var/lib/psu-log.
# One-time move: the old CSVs are copied to /var/lib/psu-log, the old folder is kept as
# /home/rick/llm/psu-log.pre-20261213 (deleting it waits for Rick's yes), and /home/rick/llm/psu-log becomes a link,
# so heattable.py, minute-status.py, card-tests.sh and loadtest-sample.sh read the same path as before.
set -euo pipefail
cd "$(dirname "$0")"
getent passwd psulog >/dev/null || sudo useradd --system --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin psulog
sudo install -d -o root -g root -m 755 /usr/local/lib/psu-log
sudo install -o root -g root -m 755 psu-log.py /usr/local/lib/psu-log/psu-log.py
sudo install -d -o psulog -g psulog -m 755 /var/lib/psu-log
old=/home/rick/llm/psu-log
if [ -d "$old" ] && [ ! -L "$old" ]; then
  sudo systemctl stop psu-log.service || true
  sudo cp -a "$old"/. /var/lib/psu-log/
  sudo chown -R psulog:psulog /var/lib/psu-log
  sudo mv "$old" "$old.pre-20261213"
  ln -s /var/lib/psu-log "$old"
fi
sudo install -o root -g root -m 644 psu-log.service /etc/systemd/system/psu-log.service
sudo systemctl daemon-reload
sudo systemctl enable --now psu-log.service
sudo systemctl restart psu-log.service
sleep 3
f=/var/lib/psu-log/$(date -u +%F).csv
echo "psu-log: $(systemctl is-active psu-log.service) as $(ps -o user= -p "$(systemctl show -p MainPID --value psu-log.service)") last=$(tail -1 "$f" | cut -d, -f1)"
