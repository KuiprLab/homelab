{inputs}: {config, ...}: let
  # Anything a pod writes through a hostPath, or a service keeps on disk, has to
  # appear here or it is gone after the reboot that makes the root ephemeral.
  # checks.persistence compares this list with the hostPaths in the manifests.
  sshKeys = map (k: k.path) config.services.openssh.hostKeys;
in {
  imports = [inputs.impermanence.nixosModules.impermanence];

  environment.persistence."/persist" = {
    hideMounts = true;
    # The mount script takes four arguments and systemd drops a trailing empty
    # one, so every `files` entry fails unless debugging is on.
    enableDebugging = true;

    # /media/data is a separate btrfs disk in hardware-configuration.nix, not a /persist entry.
    directories = [
      # Cluster: API server, kubelet, network and the kubeconfig.
      "/etc/rancher"
      "/var/lib/cni"
      "/var/lib/kubelet"
      "/var/lib/rancher"

      # Deployment and host services.
      "/var/lib/comin"
      "/var/lib/rex"
      "/var/lib/technitium-converge"
      "/var/lib/technitium-dns-server"

      # Container state of the workloads that use hostPaths.
      "/var/lib/koito"
      "/var/lib/multi-scrobbler"
      "/var/lib/paperless"
      "/var/lib/slskd"
      "/var/lib/subtidal"

      # Private service state and the journal.
      "/var/lib/private"
      "/var/log/journal"

      # UID and GID assignments. Without it the users above can come back with
      # different ids and no longer own their own files.
      "/var/lib/nixos"

      # Tokens minted for the Gotify applications; comin on the node reads one.
      "/var/lib/gotify-provision"
      # The Beszel agent keeps its fingerprint here.
      "/var/lib/beszel-agent"
    ];

    files =
      [
        "/etc/machine-id"
        "/var/lib/sops/age-key.txt"
      ]
      ++ sshKeys
      ++ map (k: "${k}.pub") sshKeys;

    users.daniel = {
      directories = ["music-inbox" "slskd-downloads"];
    };
  };
}
