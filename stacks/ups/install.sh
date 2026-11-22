#!/usr/bin/env bash
# Runs ON the host (apply.sh): Network UPS Tools for the host's own USB UPS, in standalone mode, the same setup as
# australia's (hand-made 2026-10-16; this stack is its repo form). Files: <host>/ups.conf (the UPS) and
# <host>/ups-metrics.env; the rest is shared. Policy: on battery for 10 minutes, or NUT's low battery (charge < 40 %,
# runtime < 5 min) first -> clean shutdown; the board's power-restore policy boots the server when power returns.
# The upsmon password is made once on the host (/etc/nut/upsmon.pass, root:nut 640), filled into upsd.users and
# upsmon.conf there, and never printed or kept in the repo.
set -euo pipefail
cd "$(dirname "$0")"
h=${HOMELAB_HOST:?}
[ -f "$h/ups.conf" ] || { echo "ups: no UPS defined for $h"; exit 1; }
ups=$(sed -n 's/^\[\(.*\)\]$/\1/p' "$h/ups.conf" | head -1)

if ! dpkg -s nut-server nut-client >/dev/null 2>&1; then
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q nut-server nut-client >/dev/null
fi
# The package's udev rule gives the nut group the UPS device; apply it to a UPS that was plugged in before.
sudo udevadm control --reload
sudo udevadm trigger --action=change --subsystem-match=usb --attr-match=idVendor="$(sed -n 's/^ *vendorid = //p' "$h/ups.conf")"

# Keep the package's original files once, for reference.
for f in nut.conf ups.conf upsd.conf upsd.users upsmon.conf upssched.conf; do
  [ -e /etc/nut/$f ] && [ ! -e /etc/nut/$f.orig ] && sudo cp -p /etc/nut/$f /etc/nut/$f.orig
done
if ! sudo test -s /etc/nut/upsmon.pass; then
  sudo sh -c 'umask 027; openssl rand -hex 16 > /etc/nut/upsmon.pass'
fi
sudo chown root:nut /etc/nut/upsmon.pass; sudo chmod 640 /etc/nut/upsmon.pass

for f in nut.conf upsd.conf upssched.conf; do sudo install -m 640 -o root -g nut $f /etc/nut/$f; done
sudo install -m 640 -o root -g nut "$h/ups.conf" /etc/nut/ups.conf
sudo install -m 750 -o root -g nut upssched-cmd /etc/nut/upssched-cmd
# Fill the templates on the host; the password goes from file to file, never onto a command line.
for f in upsd.users upsmon.conf; do
  sudo UPS="$ups" python3 -I -c '
import os, sys
p = open("/etc/nut/upsmon.pass").read().strip()
t = open(sys.argv[1]).read().replace("@PASS@", p).replace("@UPS@", os.environ["UPS"])
fd = os.open(sys.argv[2] + ".new", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o640)
os.write(fd, t.encode()); os.close(fd)
os.chown(sys.argv[2] + ".new", 0, __import__("grp").getgrnam("nut").gr_gid); os.replace(sys.argv[2] + ".new", sys.argv[2])
' "$PWD/$f.in" /etc/nut/$f
done

sudo systemctl enable nut-driver-enumerator.path nut-driver.target nut-server.service nut-monitor.service >/dev/null 2>&1
# The package starts the services with its unconfigured defaults on install, which fail until systemd stops
# retrying ("Start request repeated too quickly"): clear that before restarting.
sudo systemctl reset-failed nut-server.service nut-monitor.service 2>/dev/null || true
sudo systemctl restart nut-driver-enumerator.service
sudo systemctl restart "nut-driver@$ups.service" nut-server.service nut-monitor.service

# ups-metrics.sh runs as nut and writes into node-exporter's textfile folder (root writes bmc/inventory there too).
sudo install -d -m 775 -g nut /var/lib/node_exporter/textfile
sudo install -m 755 ups-metrics.sh /usr/local/bin/ups-metrics.sh
sudo install -m 644 "$h/ups-metrics.env" /etc/default/ups-metrics
sudo install -m 644 ups-metrics.service /etc/systemd/system/ups-metrics.service
sudo systemctl daemon-reload
sudo systemctl enable ups-metrics.service >/dev/null
sudo systemctl restart ups-metrics.service

for i in $(seq 1 15); do upsc "$ups@localhost" ups.status >/dev/null 2>&1 && break; sleep 1; done
echo "ups: driver $(systemctl is-active "nut-driver@$ups"), server $(systemctl is-active nut-server), monitor $(systemctl is-active nut-monitor), metrics $(systemctl is-active ups-metrics)"
upsc "$ups@localhost" 2>/dev/null | grep -E '^(device.model|ups.status|ups.load|ups.realpower.nominal|battery.charge|battery.runtime|input.voltage):' || echo "ups: upsc cannot read $ups yet"
