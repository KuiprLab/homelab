{pkgs, ...}: {
  # OpenRGB reaches the two ENE SMBus RGB memory modules through the Intel SMBus.
  boot.kernelModules = ["i2c-dev" "i2c-i801"];

  environment.systemPackages = [pkgs.openrgb];

  # The memory modules return to a rainbow cycle after every cold boot: the SPD/BIOS default.
  # Only the memory carries LEDs. The Aura header controller reports 0 LEDs per zone.
  systemd.services.openrgb-leds-off = {
    description = "Turn off the RGB memory";
    wantedBy = ["multi-user.target"];
    after = ["systemd-modules-load.service"];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      ${pkgs.openrgb}/bin/openrgb --noautoconnect --mode Off
    '';
  };
}
