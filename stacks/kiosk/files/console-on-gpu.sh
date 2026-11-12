#!/bin/bash
# Console placement for the server's two screens (2026-10-16, card found by ID since 2026-10-17, BMC VGA by maker since 2026-10-21).
#  - Consoles 1, 3, 4 -> the local monitor: the RTX card MONITOR_GPU_UUID (/etc/default/kiosk-console; its DisplayPort 1 -> motherboard
#    mini-DP IN 1 -> USB4 port 1 -> USB-C to the monitor). Found by its permanent GPU ID, so it can move slots.
#  - Consoles 2, 5, 6 -> the motherboard VGA (ast, the BMC's remote screen; found by PCI vendor, see vga_pci), so the BMC gets a
#    login with Alt+F5. Console 2 is the kiosk dashboard (graphical) either way.
# Framebuffer numbers (fb0/fb1) and PCI addresses can change between boots or slot moves, so neither is assumed.
# Waits up to 120 s for the driver and both framebuffers.
. /etc/default/kiosk-console 2>/dev/null; GPU_UUID=${MONITOR_GPU_UUID:-}
[ -n "$GPU_UUID" ] || { echo "no MONITOR_GPU_UUID in /etc/default/kiosk-console; consoles left as they were"; exit 0; }
# BMC VGA found by maker (ASPEED, PCI vendor 1a03, VGA class 0300): its address moves when cards change slots
# (d4:00.0 until 2026-10-20, d5:00.0 after the lower GPU went into the x8 slot).
vga_pci() { lspci -D -n -d 1a03: | awk '$2 ~ /^0300/ {print $1; exit}'; }

gpu_pci() {   # "00000000:F1:00.0" from nvidia-smi -> "0000:f1:00.0" as in sysfs
  nvidia-smi --id="$GPU_UUID" --query-gpu=pci.bus_id --format=csv,noheader 2>/dev/null \
    | tr 'A-F' 'a-f' | sed -E 's/^0{4}([0-9a-f]{4}:)/\1/'
}

fb_of() {   # framebuffer number of a PCI device, or nothing
  for fb in /sys/class/graphics/fb[0-9]*; do
    [ -e "$fb/device" ] || continue
    [ "$(basename "$(readlink -f "$fb/device")")" = "$1" ] && { echo "${fb##*/fb}"; return; }
  done
}

for i in $(seq 1 120); do
  GPU_PCI=$(gpu_pci)
  gpu=""; [ -n "$GPU_PCI" ] && gpu=$(fb_of "$GPU_PCI")
  VGA_PCI=$(vga_pci); vga=""; [ -n "$VGA_PCI" ] && vga=$(fb_of "$VGA_PCI")
  if [ -n "$gpu" ] && [ -z "$VGA_PCI" ]; then          # no BMC VGA on this host (greenland): every console on the monitor
    for c in 1 2 3 4 5 6; do /usr/bin/con2fbmap "$c" "$gpu"; done
    echo "consoles 1-6 -> fb$gpu (monitor, $GPU_UUID at $GPU_PCI); no BMC VGA device"
    exit 0
  fi
  if [ -n "$gpu" ] && [ -n "$vga" ]; then
    for c in 1 3 4; do /usr/bin/con2fbmap "$c" "$gpu"; done
    for c in 2 5 6; do /usr/bin/con2fbmap "$c" "$vga"; done
    echo "consoles 1, 3, 4 -> fb$gpu (monitor, $GPU_UUID at $GPU_PCI); consoles 2, 5, 6 -> fb$vga (BMC VGA, $VGA_PCI)"
    exit 0
  fi
  sleep 1
done
echo "framebuffers not found after 120 s (monitor card ${GPU_PCI:-not found}: fb ${gpu:-none}, VGA: fb ${vga:-none}); consoles left as they were" >&2
exit 1
