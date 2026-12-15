#!/usr/bin/env python3
"""Kiosk screen setup (2026-10-18): write /home/kiosk/.config/monitors.xml so the local monitor runs at 1920x1080,
scale 1, with the motherboard VGA off, whatever DisplayPort name the monitor gets. GNOME only applies a saved setup
when the connector name matches, and the name moves between boots (DP-1 on 2026-10-16, DP-5 after the BIOS update),
so one configuration is written per name DP-1..DP-16, each with and without VGA-1 present (DP-1..DP-8 until 2026-12-15:
after australia's card swap the monitor came up on DP-9, GNOME found no match and (inferred) scaled the screen, so the kiosk page
scrolled; four cards with four DisplayPorts each give names up to DP-16)."""
import sys

MON = ("<monitorspec><connector>{c}</connector><vendor>JMI</vendor><product>FlipAction14</product>"
       "<serial>P0514202312</serial></monitorspec>")
VGA = ("<monitorspec><connector>VGA-1</connector><vendor>unknown</vendor><product>unknown</product>"
       "<serial>unknown</serial></monitorspec>")


def config(conn, with_vga):
    disabled = "<disabled>%s</disabled>" % VGA if with_vga else ""
    return ("<configuration><layoutmode>logical</layoutmode><logicalmonitor><x>0</x><y>0</y><scale>1</scale>"
            "<primary>yes</primary><monitor>%s<mode><width>1920</width><height>1080</height><rate>60.000</rate>"
            "</mode></monitor></logicalmonitor>%s</configuration>" % (MON.format(c=conn), disabled))


out = ['<monitors version="2">']
for n in range(1, 17):
    for with_vga in (True, False):
        out.append("  " + config("DP-%d" % n, with_vga))
out.append("</monitors>")
open(sys.argv[1], "w").write("\n".join(out) + "\n")
print("wrote %d configurations to %s" % (len(out) - 2, sys.argv[1]))
