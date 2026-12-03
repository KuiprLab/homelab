# Imported into every render: the env, the zones, and the types whose CRDs the cluster already ships.
{lib, ...}: {
  options.homelab = {
    env = lib.mkOption {
      type = lib.types.enum ["dev" "prod"];
      description = "Cluster this render targets. Set by the render, never by an app.";
    };

    healthChecks = lib.mkOption {
      type = lib.types.listOf lib.types.raw;
      default = [];
      description = "Workloads the root Kustomization waits for. Filled by the render.";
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
    {
      group = "netbird.io";
      version = "v1alpha1";
      kind = "NetworkRouter";
      attrName = "networkRouters";
    }
    {
      group = "netbird.io";
      version = "v1alpha1";
      kind = "NetworkResource";
      attrName = "networkResources";
    }
    {
      group = "netbird.io";
      version = "v1alpha1";
      kind = "NBGroup";
      attrName = "nbGroups";
    }
    {
      group = "netbird.io";
      version = "v1alpha1";
      kind = "NBPolicy";
      attrName = "nbPolicies";
    }
    {
      group = "netbird.io";
      version = "v1alpha1";
      kind = "SetupKey";
      attrName = "setupKeys";
    }
  ];
}
