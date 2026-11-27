{ pkgs, ... }:

# ThinkPad P1 Gen 3 power/throttle management on AC in the performance profile.
#
# 1. PL1 (sustained): without Lenovo's Windows DPTF driver the firmware cycles
#    PL1 between 35 W and 15 W around a ~75/63 C CPU hysteresis, cutting
#    sustained clocks ~40%. Held at 45 W (i9-10885H rated TDP) via the kernel
#    powercap interface. Measured: avg 2.7 GHz vs 1.8 GHz over 5 min all-core,
#    CPU ~86 C, below the 95 C TCC throttle. The CPU's own thermal protection
#    still applies. (no /dev/mem, unlike `throttled`, which
#    CONFIG_IO_STRICT_DEVMEM blocks.)
#
# 2. PL2 (short-term) capped to PL1 so, with the external throttle disabled
#    below, a boost can never exceed what the USB-C charger supplies.
#
# 3. BD_PROCHOT disabled (WORKAROUND for a non-OEM battery): the battery
#    intermittently makes the firmware assert the EC's external throttle pin
#    continuously, even cool and idle, pinning all cores to 800 MHz. We make
#    the CPU ignore that pin. Internal thermal protection is unaffected.
#    Remove once a genuine Lenovo battery is fitted (set DISABLE_BDPROCHOT=0).
#
# All three apply only on AC + performance, and are reverted on battery, other
# profiles, and service stop - so the external protection is live whenever the
# charger may not cover the load (e.g. running from the battery).
{
  # BD_PROCHOT lives in POWER_CTL (MSR 0x1FC); writing MSRs needs the msr module
  # with writes allowed.
  hardware.cpu.x86.msr.enable = true;
  hardware.cpu.x86.msr.settings.allow-writes = "on";

  systemd.services.cpu-power-limit = {
    description = "Hold CPU PL1/PL2 at 45 W and ignore BD_PROCHOT on AC (P1 Gen 3)";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-modules-load.service" "power-profiles-daemon.service" ];
    path = [ pkgs.coreutils pkgs.msr-tools ];
    environment = {
      PL1_UW = "45000000";
      # PL2_UW defaults to PL1_UW (no boost beyond the charger). Raise it only
      # on the 135 W slim-tip adapter if you want the short-term boost back.
      INTERVAL = "3";
      DISABLE_BDPROCHOT = "1";
    };
    serviceConfig = {
      ExecStart = "${pkgs.bash}/bin/bash ${./power-limit.sh}";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };
}
