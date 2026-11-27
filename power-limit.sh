#!/usr/bin/env bash
# ThinkPad P1 Gen 3 power/throttle management on AC in the performance profile.
#
# 1. Sustained power limit (PL1): without Lenovo's Windows DPTF driver the
#    firmware cycles PL1 between 35 W and 15 W around a ~75/63 C CPU hysteresis.
#    We hold PL1 at 45 W (the i9-10885H rated TDP) via the kernel powercap
#    interface. The CPU's own thermal protection (TCC, 100 C - 5 C) still applies.
#
# 2. Short-term limit (PL2): capped to PL2_UW (default = PL1) so that, with the
#    external throttle disabled below, the CPU can never pull a boost the
#    charger cannot supply.
#
# 3. BD_PROCHOT (POWER_CTL MSR 0x1FC bit 0): the CPU's response to the EC's
#    external "throttle now" pin. This machine's non-OEM battery intermittently
#    makes the firmware assert that pin continuously - even cool and near idle -
#    pinning every core to 800 MHz. Clearing the bit makes the CPU ignore the
#    external pin. INTERNAL thermal protection is unaffected. WORKAROUND for a
#    faulty battery; remove once a genuine battery is fitted.
#
# All three are only applied on AC power in the performance profile, and are
# reverted on battery, in other profiles, and when the service stops - so the
# external protection is live whenever we are not sure the charger can cover
# the load.
set -u
PL1_UW=${PL1_UW:-45000000}
PL2_UW=${PL2_UW:-$PL1_UW}
INTERVAL=${INTERVAL:-3}
DISABLE_BDPROCHOT=${DISABLE_BDPROCHOT:-1}
# Fallbacks if the firmware's own values are unknown (service restarted while
# ours were already applied). These are the firmware's performance defaults.
FALLBACK1_UW=${FALLBACK1_UW:-35000000}
FALLBACK2_UW=${FALLBACK2_UW:-135000000}
PL1_ZONE=${PL1_ZONE:-/sys/class/powercap/intel-rapl-mmio:0/constraint_0_power_limit_uw}
PL2_ZONE=${PL2_ZONE:-/sys/class/powercap/intel-rapl-mmio:0/constraint_1_power_limit_uw}
PROFILE=${PROFILE:-/sys/firmware/acpi/platform_profile}
AC_GLOB=${AC_GLOB:-/sys/class/power_supply/AC*/online}
POWER_CTL=0x1FC
RDMSR=${RDMSR:-rdmsr}
WRMSR=${WRMSR:-wrmsr}

[ -w "$PL1_ZONE" ] || { echo "cannot write $PL1_ZONE" >&2; exit 1; }

w() { echo "$(($1 / 1000000)) W"; }

# Firmware's own limits, remembered so we can hand them back. Blank if ours
# are already applied (unknown true firmware value).
fw1=$(cat "$PL1_ZONE"); [ "$fw1" = "$PL1_UW" ] && fw1=""
fw2=$(cat "$PL2_ZONE" 2>/dev/null); [ "$fw2" = "$PL2_UW" ] && fw2=""

# BD_PROCHOT response: $1 = 0 disable (ignore pin), 1 enable (honour pin).
bdprochot() {
  [ "$DISABLE_BDPROCHOT" = 1 ] || return 0
  local cur new
  cur=$("$RDMSR" -p 0 "$POWER_CTL" 2>/dev/null) || return 0
  cur=$((16#$cur))
  if [ "$1" = 0 ]; then new=$((cur & ~1)); else new=$((cur | 1)); fi
  [ "$new" = "$cur" ] && return 0
  "$WRMSR" -a "$POWER_CTL" "$new" && \
    echo "BD_PROCHOT $([ "$1" = 0 ] && echo disabled || echo enabled) (POWER_CTL $(printf 0x%x "$cur") -> $(printf 0x%x "$new"))"
}

restore() {
  if [ "$(cat "$PL1_ZONE")" = "$PL1_UW" ]; then
    local to=${fw1:-$FALLBACK1_UW}
    echo "$to" > "$PL1_ZONE" && echo "PL1 $(w "$PL1_UW") -> $(w "$to") (restored)"
  fi
  if [ "$(cat "$PL2_ZONE" 2>/dev/null)" = "$PL2_UW" ]; then
    local to=${fw2:-$FALLBACK2_UW}
    echo "$to" > "$PL2_ZONE" 2>/dev/null && echo "PL2 $(w "$PL2_UW") -> $(w "$to") (restored)"
  fi
  bdprochot 1
}

trap 'restore; exit 0' TERM INT

last=""
while :; do
  ac=0
  for f in $AC_GLOB; do [ "$(cat "$f" 2>/dev/null)" = 1 ] && ac=1; done
  prof=$(cat "$PROFILE" 2>/dev/null)
  if [ "$ac" = 1 ] && [ "$prof" = performance ]; then
    state=enforce
    cur1=$(cat "$PL1_ZONE")
    if [ "$cur1" != "$PL1_UW" ]; then
      fw1=$cur1; echo "$PL1_UW" > "$PL1_ZONE" && echo "PL1 $(w "$cur1") -> $(w "$PL1_UW")"
    fi
    cur2=$(cat "$PL2_ZONE" 2>/dev/null)
    if [ -n "$cur2" ] && [ "$cur2" != "$PL2_UW" ]; then
      fw2=$cur2; echo "$PL2_UW" > "$PL2_ZONE" 2>/dev/null && echo "PL2 $(w "$cur2") -> $(w "$PL2_UW")"
    fi
    bdprochot 0
  else
    state="idle (ac=$ac profile=$prof)"
    [ "$last" = enforce ] && restore
  fi
  [ "$state" != "$last" ] && { echo "state: $state"; last=$state; }
  sleep "$INTERVAL" & wait $!
done
