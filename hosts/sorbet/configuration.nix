_: let
  user = "daniel";
  sshKey = builtins.replaceStrings ["\n"] [""] (builtins.readFile ../../keys/daniel-ssh.pub);
in {
  flake.nixosModules.sorbetConfiguration = {lib, ...}: {
    system.stateVersion = "24.05";

    homelab = {
      nix.maxJobs = 4;
      nix.cores = 2;
      rex.user = user;
    };

    networking = {
      hostName = "sorbet";
      nftables.enable = true;
      networkmanager.enable = true;
    };

    services.openssh.settings.KbdInteractiveAuthentication = false;

    # dbus-broker never finishes a reload, and restarting it kills the switch's own bus.
    systemd.services.dbus-broker = {
      reloadIfChanged = lib.mkForce false;
      restartIfChanged = lib.mkForce false;
    };
    systemd.user.services.dbus-broker = {
      reloadIfChanged = lib.mkForce false;
      restartIfChanged = lib.mkForce false;
    };

    users = {
      users = {
        root = {
          openssh.authorizedKeys.keys = [
            sshKey
          ];
        };

        ${user} = {
          isNormalUser = true;
          description = user;
          openssh.authorizedKeys.keys = [
            sshKey
          ];
          extraGroups = [
            "networkmanager"
            "wheel"
          ];
        };
      };
    };
  };
}
