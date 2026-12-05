_: {
  # nct6775 drives the NCT6793D. udev does not autoload it: the chip has no modalias.
  boot.kernelModules = ["nct6775"];

  # The BIOS curve held the fans at 980 and 1450 rpm at idle on a 36 °C package.
  # These points shift the same closed loop down: 600 and 900 rpm at idle, 63 °C
  # under an all-core load. The chip keeps the loop, so a dead service cannot stall a fan.
  # A duty below 70 stalls the fan on header 1; header 2 never drops below 820 rpm.
  systemd.services.fan-curve = {
    description = "Set the fan curve on the NCT6793D";
    wantedBy = ["multi-user.target"];
    after = ["systemd-modules-load.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -eu
      for h in /sys/class/hwmon/hwmon*; do
        [ "$(cat "$h/name")" = nct6793 ] && chip="$h"
      done
      : "''${chip:?nct6793 hwmon device not found}"

      set_curve() {
        local i="$1" n=0 point
        shift
        for point in "$@"; do
          n=$((n + 1))
          echo "''${point%%:*}" > "$chip/pwm''${i}_auto_point''${n}_pwm"
          echo "''${point##*:}" > "$chip/pwm''${i}_auto_point''${n}_temp"
        done
        echo 5 > "$chip/pwm''${i}_enable"
      }

      set_curve 1 90:30000 110:45000 160:55000 220:65000 255:75000
      set_curve 2 55:30000 75:45000 130:55000 190:65000 255:75000
    '';
  };
}
