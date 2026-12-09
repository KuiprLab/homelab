_: {
  # Gatus runs on eclair, so only its client lives in the cluster. The operator
  # writes the secret to gatus-oidc-credentials in auth; eclair reads a sops copy.
  flake.k8sModules.gatus-oidc = {config, ...}: let
    host = "uptime.${config.homelab.zone.ext}";
  in {
    kubernetes.resources.pocketIDOIDCClients.gatus = {
      metadata.namespace = "auth";
      spec = {
        # Pinned so the eclair sops file can name the client before the first reconcile.
        clientID = "gatus";
        name = "Gatus";
        description = "Uptime monitoring";
        launchUrl = "https://${host}";
        # Gatus serves its callback at /authorization-code/callback.
        callbackUrls = ["https://${host}/authorization-code/callback"];
        # Pocket ID denies every user until a group is selected.
        allowedUserGroups = [
          {name = "admin";}
          {name = "users";}
        ];
      };
    };
  };
}
