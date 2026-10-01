#!/usr/bin/env bash
# Hold the CPU's sustained power limit (PL1) at a fixed value on AC power in
# the performance platform profile. Without Lenovo's Windows DPTF driver, the
# P1 Gen 3 firmware toggles PL1 between 35 W and 15 W around a ~75 C / ~63 C
# CPU-temperature hysteresis. Re-asserting PL1 through the kernel's powercap
# interface overrides that fallback; the CPU's own thermal protection (TCC,
# 100 C minus a 5 C offset) and the fan controller still apply.
set -u
PL1_UW=${PL1_UW:-45000000}
INTERVAL=${INTERVAL:-3}
ZONE=/sys/class/powercap/intel-rapl-mmio:0/constraint_0_power_limit_uw
PROFILE=/sys/firmware/acpi/platform_profile

[ -w "$ZONE" ] || { echo "cannot write $ZONE" >&2; exit 1; }
last=""
while :; do
  ac=0
  for f in /sys/class/power_supply/AC*/online; do [ "$(cat "$f" 2>/dev/null)" = 1 ] && ac=1; done
  prof=$(cat "$PROFILE" 2>/dev/null)
  if [ "$ac" = 1 ] && [ "$prof" = performance ]; then
    state=enforce
    cur=$(cat "$ZONE")
    if [ "$cur" != "$PL1_UW" ]; then
      echo "$PL1_UW" > "$ZONE" && echo "PL1 $((cur / 1000000)) W -> $((PL1_UW / 1000000)) W"
    fi
  else
    state="idle (ac=$ac profile=$prof)"
  fi
  [ "$state" != "$last" ] && { echo "state: $state"; last=$state; }
  sleep "$INTERVAL"
done
