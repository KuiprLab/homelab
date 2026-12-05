_: {
  # nct6775 reads the fan tachometers and drives the fan headers; ACPI claims the same Super I/O window.
  boot.kernelParams = [
    "acpi_enforce_resources=lax"
  ];

  # No host or cluster workload uses the radio.
  hardware.bluetooth.enable = false;

  # An all-core load drove the package to 80 W and 75 °C, and the fans chased it.
  # 45 W holds 3.5 GHz, the base clock of the i5-8600K, at 58 °C.
  systemd.services.cpu-power-cap = {
    description = "Cap the CPU package power limit and prefer efficiency over boost";
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      rapl=/sys/class/powercap/intel-rapl/intel-rapl:0
      echo 999424 > "$rapl/constraint_0_time_window_us"
      echo 45000000 > "$rapl/constraint_0_power_limit_uw"
      echo 45000000 > "$rapl/constraint_1_power_limit_uw"
      for cpu in /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference; do
        echo balance_power > "$cpu"
      done
    '';
  };
}
