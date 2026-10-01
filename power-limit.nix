{ pkgs, ... }:

# ThinkPad P1 Gen 3: hold sustained CPU power (PL1) at 45 W (the i9-10885H's
# rated TDP) on AC in the performance profile.
#
# Without Lenovo's Windows DPTF driver, the firmware falls back to a crude
# hysteresis: PL1 35 W -> 15 W when the CPU reaches ~75 C, back to 35 W at
# ~63 C, cutting sustained clocks by ~40%. Measured with this service:
# PL1 held at 45 W for 5 min of all-core load, avg 2.7 GHz (vs 1.8 GHz),
# CPU avg 86 C / max 89 C, below the 95 C TCC throttle point (measured with
# intel_pstate=no_hwp; HWP has since been re-enabled).
#
# Uses the kernel powercap interface (no /dev/mem, unlike `throttled`, which
# CONFIG_IO_STRICT_DEVMEM blocks). Backs off on battery or non-performance
# profiles, letting the firmware's own limits apply.
{
  systemd.services.cpu-power-limit = {
    description = "Hold CPU sustained power limit (PL1) at 45 W on AC";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-modules-load.service" "power-profiles-daemon.service" ];
    path = [ pkgs.coreutils ];
    environment = {
      PL1_UW = "45000000";
      INTERVAL = "3";
    };
    serviceConfig = {
      ExecStart = "${pkgs.bash}/bin/bash ${./power-limit.sh}";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };
}
