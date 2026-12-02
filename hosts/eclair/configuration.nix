let
  user = "daniel";
in {
  flake.eclairNixosModules.eclairConfiguration = {lib, ...}: {
    system.stateVersion = "25.05";

    homelab = {
      nix.maxJobs = 1;
      nix.cores = 1;
    };

    networking = {
      firewall.allowedTCPPorts = [22 80 443];
      firewall.allowedUDPPorts = [51820 21820];
      hostName = "eclair";
    };

    services.openssh.settings.PermitRootLogin = lib.mkForce "no";

    # Key-only ssh leaves no password for the sudo prompt.
    security.sudo.wheelNeedsPassword = false;

    # A rootless container binds 80 as the login user, below the reserved range.
    boot.kernel.sysctl."net.ipv4.ip_unprivileged_port_start" = 80;

    users.users = {
      root.openssh.authorizedKeys.keys = lib.mkForce [];

      ${user} = {
        isNormalUser = true;
        description = user;
        extraGroups = ["wheel"];
        linger = true;
        openssh.authorizedKeys.keys = [
          "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAACAQDCpYD5c/fhtozkcqkmTkBpLU+MV+abkfJTNurMLX0PcgWN8jJV/+5ITjkWo2hXQPloTTywZRgATRL0vXkZ5PsMSmOlvd6s/09hInCdb9WDkYtQvOiB6EBr9SvhldLtoM+BapMQx87QI1VT5EAnWIxgyYFEE8IB2VWPUqX7RjOj8+1dO8CYNhxya36SpXFFu9HLLdw+RtNQM8N/j52gzKzgI8JYejP7su9dFARtRSzYvyV4IZmVdyFr9XS8dVao9MDuiOx6PY5OZchnqYGxz9qnTdappvpIJAc0BZ90GehUU5X6ah/mFU9N8NWOXyXav0+LY0bMmdDU50PT/PUh+eQ2/HABn2N2aRoxxEhsSdNTB+VgZS0nXu3+CANiBIw8ntlq68IxjaPk9bAm8wDgRvQTN4BphAearFKFqD+xFpNR2uoYl9jL/pLTLbJxCSyGLItkPVPn2E046Xt4qf9lAJ/8ft8QphqaaS1/9LmUOW2infQdxZWeVTzhYEv7QmQiP4E0gOwGKI/damvbFsHuHr3hGWEvtZMHh0D1b4kn+v6oQVN3DNI+eSIxM4QNvZ0nw8mOSGVsIunPymgKn6/Zph04YKpfzrslwCSp7lrXytHYOz/XrcFhlq6nuAGEbeff9deNLQCsVsgTP5XD6K7EF5RogMORRvecgTAcVYqLhoj98w=="
        ];
      };
    };

    # One vCPU: builds, GC and hub updates yield to the edge and to sshd.
    systemd.services = {
      comin.serviceConfig = {
        CPUWeight = 20;
        IOWeight = 20;
        Nice = 10;
      };
      nix-gc.serviceConfig = {
        CPUWeight = 20;
        IOWeight = 20;
      };
      nix-optimise.serviceConfig = {
        CPUWeight = 20;
        IOWeight = 20;
      };
      crowdsec-update-hub.serviceConfig = {
        CPUWeight = 20;
        IOWeight = 20;
      };
    };

    # lz4 compresses several times faster than zstd; on one vCPU the fault
    # latency matters more than the ratio.
    zramSwap = {
      enable = true;
      algorithm = "lz4";
    };
  };
}
