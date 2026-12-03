_: {
  flake.k8sModules.netbird = {config, ...}: let
    host = "netbird.${config.homelab.zone.ext}";
  in {
    kubernetes.resources.pocketIDOIDCClients.netbird = {
      metadata.namespace = "auth";
      spec = {
        # Pinned so the NetBird dashboard can be filled in before the operator runs.
        clientID = "netbird";
        name = "NetBird";
        description = "NetBird management";
        launchUrl = "https://${host}";
        callbackUrls = ["https://${host}/oauth2/callback"];
        logoutCallbackUrls = ["https://${host}/oauth2/logout/callback"];
        # Pocket ID denies every user until a group is selected.
        allowedUserGroups = [
          {name = "admin";}
          {name = "users";}
        ];
      };
    };
  };
}
