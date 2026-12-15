# psu-log (parked 2026-12-15)

Logged australia's Corsair HX1500i once a second through the corsair-psu hwmon driver. On 2026-12-14 australia got
greenland's be quiet! Dark Power Pro 13 1600W (Rick 2026-12-15), and the Corsair (USB 1b1c:1c1f) is gone, so the
service failed every 5 s. HOSTS is empty and psu-log.service is disabled on australia; /var/lib/psu-log keeps the
old CSVs. No digital monitoring for the be quiet! supply was found on australia's USB bus (lsusb, 2026-12-15).
To revive: put the host back in HOSTS when a supported supply is fitted, then ./apply.sh psu-log <host>.
