#!/usr/bin/env bash
# Runs ON the host (apply.sh): OpenLinkHub (github.com/jurkovic-nikola/OpenLinkHub), the open source iCUE replacement,
# for the iCUE LINK System Hub and its fans (greenland: 3 x QX140 front, 2026-11-15). Installs the pinned release's files
# into /opt/OpenLinkHub without the package's maintainer scripts (they install a udev rule that grants every Corsair
# device, PSUs included); the udev rule, unit and config.json come from this folder. Web UI on 127.0.0.1:27003,
# published on the tailnet only: https://<host>.tail6fa71e.ts.net:27003. Fan/RGB profiles live in /opt/OpenLinkHub/database
# (the app's own data, kept across upgrades).
set -euo pipefail
cd "$(dirname "$0")"
if [ "${1:-}" = --lights-only ]; then
  # The enabled user unit reads power-lights.py directly from this stack.
  cmp -s power-lights.user.service "$HOME/.config/systemd/user/power-lights.service"
  systemctl --user is-enabled -q power-lights.service
  ! systemctl is-active -q power-lights.service || { echo "system lighting is also running"; exit 1; }
  systemctl --user restart power-lights.service
  systemctl --user is-active power-lights.service
  exit 0
fi
# Without root (lab-lead, the usual applier since 2026-12-13) only the parts that go through the hub's local API are
# applied: the fan curve and lighting (fans.sh) and power-lights.py as a lab-lead user unit (greenland and australia
# alike; Rick 2026-12-14 for australia: "set the way greenland is, exactly the same way"). The system power-lights unit of
# earlier root applies is turned off so two copies never fight over the colour. australia runs the older hand-installed
# OpenLinkHub 0.9.2 (the package's wide udev rule), whose curve takes sensor 1 (0.9.2 rejects 11); upgrading it to the
# pinned release, udev rule and config.json needs a root apply of this stack.
if ! sudo -n true 2>/dev/null; then
  [ "$(hostname -s)" = australia ] && export FANS_SENSOR=1 FANS_SHIFT=12  # 0.9.2 reads card 0 = bus 01 (since 2026-12-14), ~12-15 C below bus 21 under load; real fix = root: config.json defaultNvidiaGPU 1
  FANS_MARK=$HOME/.local/state/openlinkhub-fans ./fans.sh
  if systemctl is-enabled -q power-lights.service 2>/dev/null; then
    sudo -n systemctl disable --now power-lights.service; echo "power-lights: system unit turned off (lab-lead user unit instead)"
  fi
  install -d ~/.config/systemd/user; install -m 644 power-lights.user.service ~/.config/systemd/user/power-lights.service
  systemctl --user daemon-reload; systemctl --user enable -q power-lights.service; systemctl --user restart power-lights.service
  echo "power-lights (user unit): $(systemctl --user is-active power-lights.service)"; exit 0
fi
VERSION=0.9.4
SHA256=3a832dc9cf460d2cb7d638ee2c8ff3dccdc7a3f52b1f4e2ad0ede0218a2b9392   # = the release asset's GitHub digest
O=/opt/OpenLinkHub; changed=0
id openlinkhub >/dev/null 2>&1 || { sudo useradd -r -s /bin/false openlinkhub; echo "openlinkhub: user created"; }
if [ "$(cat $O/.homelab-version 2>/dev/null)" != "$VERSION" ]; then
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  curl -fsSL -o "$t/o.deb" "https://github.com/jurkovic-nikola/OpenLinkHub/releases/download/$VERSION/OpenLinkHub_${VERSION}_amd64.deb"
  echo "$SHA256  $t/o.deb" | sha256sum -c --quiet
  dpkg-deb -x "$t/o.deb" "$t/x"
  sudo systemctl stop OpenLinkHub 2>/dev/null || true
  sudo install -d $O
  # Program files replaced; database/ only adds files that are missing, so saved profiles survive an upgrade.
  sudo rsync -a --exclude database/ --exclude config.json "$t/x$O/" $O/
  sudo rsync -a --ignore-existing "$t/x$O/database/" $O/database/
  echo "$VERSION" | sudo tee $O/.homelab-version >/dev/null; changed=1; echo "openlinkhub: installed $VERSION"
fi
put() { if ! sudo cmp -s "$1" "$2"; then sudo install -m "$3" "$1" "$2"; changed=1; echo "openlinkhub: updated $2"; fi; }
put 99-openlinkhub.rules /etc/udev/rules.d/99-openlinkhub.rules 644
put OpenLinkHub.service /etc/systemd/system/OpenLinkHub.service 644
put config.json $O/config.json 644
sudo chown -R openlinkhub:openlinkhub $O
sudo udevadm control --reload-rules; sudo udevadm trigger --subsystem-match=hidraw --action=change; sudo udevadm settle
sudo systemctl daemon-reload; sudo systemctl enable -q OpenLinkHub
if [ $changed = 1 ]; then sudo systemctl restart OpenLinkHub; else sudo systemctl start OpenLinkHub; fi
sudo tailscale serve --bg --https=27003 http://127.0.0.1:27003 >/dev/null
for i in $(seq 1 30); do curl -fs -o /dev/null 127.0.0.1:27003/ && break; sleep 1; done
echo "openlinkhub: $(systemctl is-active OpenLinkHub), web UI $(curl -s -o /dev/null -w '%{http_code}' 127.0.0.1:27003/)"
./fans.sh
# The fans' lighting by GPU power draw (Rick 2026-11-21): power-lights.py as a system service, unless lab-lead's user unit
# (the no-root apply above) already runs it.
if [ -e /home/lab-lead/.config/systemd/user/default.target.wants/power-lights.service ]; then
  echo "power-lights: runs as lab-lead's user unit"; exit 0
fi
sudo install -d /usr/local/lib/homelab
lc=0; sudo cmp -s power-lights.py /usr/local/lib/homelab/power-lights.py || { sudo install -m 644 power-lights.py /usr/local/lib/homelab/power-lights.py; lc=1; }
sudo cmp -s power-lights.service /etc/systemd/system/power-lights.service || { sudo install -m 644 power-lights.service /etc/systemd/system/power-lights.service; sudo systemctl daemon-reload; lc=1; }
sudo systemctl enable -q power-lights.service
if [ $lc = 1 ] || [ $changed = 1 ]; then sudo systemctl restart power-lights.service; else sudo systemctl start power-lights.service; fi
echo "power-lights: $(systemctl is-active power-lights.service)"
