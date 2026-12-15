#!/usr/bin/env bash
# Runs ON the host (apply.sh): the server's local monitor shows its Grafana kiosk dashboard, like australia's
# (hand-made 2026-10-16..28, see memory australia_server.md). Needs Ubuntu Desktop (gdm3) first.
#  - account kiosk (locked password, no sudo), GDM autologin into the gnome-kiosk-script session; the script runs Chrome
#    --kiosk --disable-gpu on KIOSK_URL (Chrome stays off the RTX cards' engine work)
#  - console-on-gpu: text consoles on the monitor card (MONITOR_GPU_UUID); the BMC VGA, if the host has one, keeps 2, 5, 6
#  - kiosk-console-keeper: Ctrl+Alt+F1 asks GDM for a login screen; back to the dashboard when idle
#  - vt-hotkeys: Ctrl+Alt+F1..F6 also inside the kiosk session (GNOME Kiosk ignores them)
#  - no idle blanking, dimming or suspend (sleep targets masked: an idle desktop would suspend and stop the engine)
#  - monitors.xml for the monitor in MONITOR_* (when set)
# Host values: env/<host>.env.
set -euo pipefail
cd "$(dirname "$0")"
H=${HOMELAB_HOST:-$(hostname -s)}
. "env/$H.env"
# Layout-only hosts (australia: kiosk hand-made 2026-10, lab-lead has no general sudo): only monitors.xml is managed from
# here, through a homelab-* unit, then GDM restarts so the kiosk session reads it (the engine is not touched).
if [ "${KIOSK_LAYOUT_ONLY:-}" = 1 ]; then
  sudo -n /usr/local/sbin/homelab-install-units "$PWD/systemd"
  sudo -n systemctl start homelab-kiosk-monitors.service
  sudo -n systemctl restart gdm3
  echo "kiosk ($H): screen layout written, GDM restarted"; exit 0
fi
dpkg -s gdm3 >/dev/null 2>&1 || { echo "kiosk: Ubuntu Desktop (gdm3) is not installed on $H; run: sudo apt install ubuntu-desktop"; exit 1; }

put() {   # put <owner> <mode> <dest>: install standard input as a file (via a temp file; install from /dev/stdin fails under sudo)
  local t; t=$(mktemp); cat > "$t"; sudo install -o "$1" -g "$1" -m "$2" "$t" "$3"; rm -f "$t"
}

# Packages: Google's Chrome apt source, gnome-kiosk, con2fbmap (fbset), python3-evdev-free hotkeys (stdlib only).
if [ ! -f /etc/apt/sources.list.d/google-chrome.sources ] && [ ! -f /etc/apt/sources.list.d/google-chrome.list ]; then
  sudo install -d -m 755 /etc/apt/keyrings
  curl -fsSL https://dl.google.com/linux/linux_signing_key.pub | sudo gpg --dearmor --yes -o /etc/apt/keyrings/google-chrome.gpg
  printf 'Types: deb\nURIs: https://dl.google.com/linux/chrome/deb/\nSuites: stable\nComponents: main\nArchitectures: amd64\nSigned-By: /etc/apt/keyrings/google-chrome.gpg\n' \
    | sudo tee /etc/apt/sources.list.d/google-chrome.sources >/dev/null
  sudo apt-get update -qq
fi
need=""
for p in google-chrome-stable gnome-kiosk gnome-kiosk-script-session fbset; do dpkg -s "$p" >/dev/null 2>&1 || need="$need $p"; done
[ -z "$need" ] || sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $need

# No suspend, no idle blanking or dimming (system-wide dconf defaults).
sudo systemctl mask -q sleep.target suspend.target hibernate.target hybrid-sleep.target
sudo install -d /etc/dconf/profile /etc/dconf/db/local.d
printf 'user-db:user\nsystem-db:local\n' | sudo tee /etc/dconf/profile/user >/dev/null
printf "[org/gnome/desktop/session]\nidle-delay=uint32 0\n\n[org/gnome/settings-daemon/plugins/power]\nidle-dim=false\nsleep-inactive-ac-type='nothing'\n\n[org/gnome/desktop/screensaver]\nlock-enabled=false\n" \
  | sudo tee /etc/dconf/db/local.d/00-kiosk >/dev/null
sudo dconf update

# The kiosk account and its session.
id kiosk >/dev/null 2>&1 || { sudo useradd -m -s /bin/bash -c "Local monitor dashboard" kiosk; sudo passwd -l kiosk >/dev/null; echo "kiosk: account created"; }
K=$(getent passwd kiosk | cut -d: -f6)
sudo install -d -o kiosk -g kiosk "$K/.local" "$K/.local/bin" "$K/.config"
sudo install -o kiosk -g kiosk -m 755 files/gnome-kiosk-script "$K/.local/bin/gnome-kiosk-script"
[ -z "$KIOSK_URL" ] || printf '%s\n' "$KIOSK_URL" | put kiosk 644 "$K/.local/bin/kiosk-url"
echo yes | put kiosk 664 "$K/.config/gnome-initial-setup-done"
sudo install -d /var/lib/AccountsService/users
printf '[User]\nSession=gnome-kiosk-script-wayland\nSystemAccount=false\n' | put root 600 /var/lib/AccountsService/users/kiosk
if [ -n "$MONITOR_VENDOR" ] && [ -n "$MONITOR_MODE" ]; then
  tmp=$(mktemp); python3 files/make-monitors.py "$tmp" "$MONITOR_VENDOR" "$MONITOR_PRODUCT" "$MONITOR_SERIAL" "$MONITOR_MODE" >/dev/null
  sudo install -o kiosk -g kiosk -m 664 "$tmp" "$K/.config/monitors.xml"; rm -f "$tmp"
fi

# GDM autologin (only the two keys in [daemon]; the rest of custom.conf is left as it is).
C=/etc/gdm3/custom.conf
sudo python3 - "$C" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
want = {"AutomaticLoginEnable": "true", "AutomaticLogin": "kiosk"}
head, sep, rest = s.partition("[daemon]\n")
if not sep: s = "[daemon]\n" + "".join("%s=%s\n" % kv for kv in want.items()) + s
else:
    parts = re.split(r"(?m)^(?=\[)", rest, maxsplit=1); block = parts[0]; tail = parts[1] if len(parts) > 1 else ""
    lines = [l for l in block.splitlines(True) if not re.match(r"\s*#?\s*(%s)\s*=" % "|".join(want), l)]
    s = head + sep + "".join("%s=%s\n" % kv for kv in want.items()) + "".join(lines) + tail
open(p, "w").write(s)
PY

# Consoles, keeper, hotkeys.
printf 'MONITOR_GPU_UUID=%s\n' "$MONITOR_GPU_UUID" | put root 644 /etc/default/kiosk-console
for f in console-on-gpu.sh kiosk-console-keeper.sh vt-hotkeys.py desktop-login; do sudo install -m 755 "files/$f" "/usr/local/bin/$f"; done
for u in console-on-gpu kiosk-console-keeper vt-hotkeys; do sudo install -m 644 "files/$u.service" "/etc/systemd/system/$u.service"; done
sudo install -d /etc/systemd/system/nvidia-persistenced.service.d
sudo install -m 644 files/nvidia-persistenced-retry.conf /etc/systemd/system/nvidia-persistenced.service.d/retry.conf
sudo systemctl daemon-reload
sudo systemctl enable -q console-on-gpu.service kiosk-console-keeper.service vt-hotkeys.service
sudo systemctl restart console-on-gpu.service vt-hotkeys.service
echo "kiosk ($H): installed. Autologin takes effect at the next GDM start (reboot, or: sudo systemctl restart gdm3)."
[ -n "$KIOSK_URL" ] || echo "kiosk ($H): KIOSK_URL empty in env/$H.env: Chrome shows Grafana's login page until it is set"
[ -n "$MONITOR_GPU_UUID" ] || echo "kiosk ($H): MONITOR_GPU_UUID empty: text consoles stay where they are"
