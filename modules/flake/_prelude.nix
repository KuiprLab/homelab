# Imported into every render: the env, the zones, and the types whose CRDs the cluster already ships.
{lib, ...}: {
  options.homelab = {
    env = lib.mkOption {
      type = lib.types.enum ["dev" "prod"];
      description = "Cluster this render targets. Set by the render, never by an app.";
    };

    zone = lib.mkOption {
      type = lib.types.submodule {
        options = {
          int = lib.mkOption {
            type = lib.types.str;
            description = "Zone for what only the LAN or the VPN reaches.";
          };
          ext = lib.mkOption {
            type = lib.types.str;
            description = "Zone for what eclair publishes.";
          };
        };
      };
      description = "DNS zone per exposure. Dev points both at one wildcard.";
    };
  };

  config.kubernetes.customTypes = [
    {
      group = "onepassword.com";
      version = "v1";
      kind = "OnePasswordItem";
      attrName = "onePasswordItems";
    }
    {
      group = "pocketid.internal";
      version = "v1alpha1";
      kind = "PocketIDOIDCClient";
      attrName = "pocketIDOIDCClients";
    }
  ];
}
