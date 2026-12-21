_: let
  sshKey = builtins.replaceStrings ["\n"] [""] (builtins.readFile ../../keys/daniel-ssh.pub);
in {
  flake.crossaintNixosModules.crossaintConfiguration = _: {
    system.stateVersion = "26.11";

    networking.hostName = "crossaint";

    homelab.rex.user = "nixos";

    services.qemuGuest.enable = true;

    # The base image creates this account; declare it so sudo keeps working.
    users.users = {
      nixos = {
        isNormalUser = true;
        extraGroups = ["wheel"];
        openssh.authorizedKeys.keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFdCR6ug7iyoOzbG30Yn5kcgp6Tngd3NNi2+QSoIaUy/"
        ];
      };

      root.openssh.authorizedKeys.keys = [
        sshKey
      ];
    };

    security.sudo.wheelNeedsPassword = false;
  };
}
