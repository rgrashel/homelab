#!/bin/bash
# Writes the UPS readings from Network UPS Tools (upsc) as Prometheus metrics every 5 s for node-exporter's textfile
# collector (homelab stack ups; same metric names as australia's 2026-10-16 script, which the Grafana dashboards use).
# Atomic write: temp file then rename. ups_up is 0 when upsc cannot read. Watts = load % x the UPS's rated watts
# (ups.realpower.nominal when the UPS reports it, else NOMINAL_W).
UPS=${UPS:?} OUT=/var/lib/node_exporter/textfile/ups.prom
while true; do
  d=$(upsc "$UPS@localhost" 2>/dev/null)
  v() { printf '%s\n' "$d" | awk -F': ' -v k="$1" '$1==k{print $2}'; }
  st=$(v ups.status)
  {
    if [ -n "$st" ]; then
      echo "ups_up 1"
      for pair in input.voltage:ups_input_volts output.voltage:ups_output_volts ups.load:ups_load_percent \
                  battery.charge:ups_battery_charge_percent battery.runtime:ups_battery_runtime_seconds \
                  battery.voltage:ups_battery_volts; do
        x=$(v "${pair%%:*}"); [ -n "$x" ] && echo "${pair#*:} $x"
      done
      n=$(v ups.realpower.nominal); n=${n:-${NOMINAL_W:?}}
      l=$(v ups.load); [ -n "$l" ] && echo "ups_load_watts $(awk -v l="$l" -v n="$n" 'BEGIN{print l*n/100}')"
      for s in OL OB LB CHRG RB; do case " $st " in *" $s "*) echo "ups_status{flag=\"$s\"} 1";; *) echo "ups_status{flag=\"$s\"} 0";; esac; done
    else
      echo "ups_up 0"
    fi
  } > "$OUT.tmp" && mv "$OUT.tmp" "$OUT"
  sleep 5
done
