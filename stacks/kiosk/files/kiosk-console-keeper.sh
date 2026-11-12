#!/bin/bash
# Keeps the server's local monitor tidy (2026-10-16). The kiosk account logs in automatically (GDM autologin) and
# shows the Grafana dashboard. GDM closes a login screen that is not on the active console after ~15 s, so the
# login screen is made on demand. Every 2 s this loop:
#  - leaves things alone while a person (any account but kiosk) is on the active console (desktop or text login);
#  - when someone switches to console 1 (Ctrl+Alt+F1) and there is no login screen, asks GDM for one (it opens on
#    console 1, already showing);
#  - returns to the dashboard if a login screen sits untouched for 5 minutes, or if the active console is empty
#    (for example after a logout).
# It never creates a login screen in the background, so the monitor never flips by itself.
KIOSK_USER=kiosk
LOGIN_VT=1
IDLE_GREETER_SECS=300
greeter_since=0
asked_at=0

sessions() {   # prints: user vt class   for every session with a VT (loginctl --value order: Name, VTNr, Class)
  loginctl list-sessions --no-legend | awk '{print $1}' | while read -r s; do
    loginctl show-session "$s" -p Name -p Class -p VTNr --value 2>/dev/null | paste -sd' '
  done | awk '$2 > 0'
}

while true; do
  sleep 2
  S=$(sessions)
  kiosk_vt=$(awk -v u="$KIOSK_USER" '$1==u && $3=="user"{print $2; exit}' <<<"$S")
  [ -n "$kiosk_vt" ] || continue                      # kiosk not up yet (boot) or restarting
  greeter_vt=$(awk '$3=="greeter"{print $2; exit}' <<<"$S")
  human_vts=" $(awk -v u="$KIOSK_USER" '$3=="user" && $1!=u {printf "%s ", $2}' <<<"$S")"
  active=$(sed 's/tty//' /sys/class/tty/tty0/active)
  now=$(date +%s)

  if [[ "$human_vts" == *" $active "* ]]; then greeter_since=0; continue; fi   # someone is working there
  if [ "$active" = "$kiosk_vt" ]; then greeter_since=0; continue; fi           # dashboard showing: all good

  if [ -n "$greeter_vt" ] && [ "$active" = "$greeter_vt" ]; then              # login screen showing
    [ "$greeter_since" -gt 0 ] || greeter_since=$now
    if [ $(( now - greeter_since )) -ge "$IDLE_GREETER_SECS" ]; then
      logger -t kiosk-console-keeper "login screen idle ${IDLE_GREETER_SECS}s: back to the dashboard"
      chvt "$kiosk_vt"; greeter_since=0
    fi
    continue
  fi

  if [ "$active" = "$LOGIN_VT" ]; then                 # Ctrl+Alt+F1 with no login screen: make one
    if [ $(( now - asked_at )) -ge 10 ]; then
      logger -t kiosk-console-keeper "console $LOGIN_VT selected: asking GDM for a login screen"
      gdbus call --system --dest org.gnome.DisplayManager --object-path /org/gnome/DisplayManager/LocalDisplayFactory \
        --method org.gnome.DisplayManager.LocalDisplayFactory.CreateTransientDisplay >/dev/null 2>&1
      asked_at=$now
    fi
    continue
  fi

  # Any other console with nobody on it. A text login prompt (getty) waiting there is left alone, so
  # Ctrl+Alt+F3 still works; an empty console (for example the one a desktop session just left) is not.
  if ! ps -t "tty$active" -o comm= 2>/dev/null | grep -q "getty"; then
    logger -t kiosk-console-keeper "console $active is empty: back to the dashboard"
    chvt "$kiosk_vt"
  fi
done
