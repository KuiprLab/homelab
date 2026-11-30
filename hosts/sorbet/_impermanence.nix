{inputs, ...}: {
  # Everything mutable lives under /persist, which is bind-mounted back into
  # place. The next step is mounting / on tmpfs and /persist on the disk; until
  # then this only concentrates state in one directory.
  imports = [inputs.impermanence.nixosModules.impermanence];

  environment.persistence."/persist" = {
    hideMounts = true;

    directories = [
      "/etc/rancher"
      "/var/lib/cni"
      "/var/lib/comin"
      "/var/lib/kubelet"
      "/var/lib/koito"
      "/var/lib/multi-scrobbler"
      "/var/lib/private"
      "/var/lib/rancher"
      "/var/lib/slskd"
      "/var/lib/subtidal"
      "/var/lib/technitium-converge"
      "/var/lib/technitium-dns-server"
    ];

    files = [
      "/var/lib/sops/age-key.txt"
    ];

    users.daniel = {
      directories = ["slskd-downloads"];
    };
  };
}
