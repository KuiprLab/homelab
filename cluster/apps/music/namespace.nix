_: {
  flake.k8sModules.music = _: {
    kubernetes.resources = {
      namespaces.music = {};

      secrets.gluetun = {
        metadata.namespace = "music";
        # Placeholder: gluetun cannot bring the tunnel up with these, so slskd and
        # tidarr stay unready. Replace with a OnePasswordItem once the Mullvad keys
        # are in the vault.
        stringData = {
          WIREGUARD_PRIVATE_KEY = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
          WIREGUARD_ADDRESSES = "10.64.0.1/32";
        };
      };
    };
  };
}
