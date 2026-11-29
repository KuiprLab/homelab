{lib, ...}: let
  # One Pocket ID client and one middleware per protected app. Traefik's plugin
  # reads both secrets from files, so nothing secret is in this file.
  apps = {
    slskd = "slskd.dev.kuipr.de";
    scrobble = "scrobble.dev.kuipr.de";
    koito = "koito.dev.kuipr.de";
  };

  middleware = app: ''
    ${app}-auth:
      plugin:
        traefik-oidc-auth:
          Secret: "''${file:/secrets/${app}/client_secret}"
          Provider:
            Url: "https://id.dev.kuipr.de"
            ClientId: "${app}-forward-auth"
            ClientSecret: "''${file:/secrets/${app}/client_secret}"
            UsePkce: "true"
          Scopes: ["openid", "profile", "email", "groups"]
          SessionCookie:
            Domain: "dev.kuipr.de"
  '';

  indent = text: lib.concatMapStringsSep "\n" (l: "    " + l) (lib.splitString "\n" (lib.removeSuffix "\n" text));

  dynamic = ''
    http:
      middlewares:
    ${lib.concatStringsSep "\n" (lib.mapAttrsToList (app: _host: indent (middleware app)) apps)}
  '';
in {
  flake.k8sModules.oidc-forward-auth = _: {
    kubernetes.resources = {
      configMaps.traefik-dynamic = {
        metadata.namespace = "traefik";
        data = {
          "oidc.yml" = dynamic;
          # UniFi serves a self-signed certificate on 443.
          "transports.yml" = ''
            http:
              serversTransports:
                unifi-insecure:
                  insecureSkipVerify: true
          '';
        };
      };

      pocketIDOIDCClients = lib.mapAttrs' (app: host:
        lib.nameValuePair app {
          metadata.namespace = "traefik";
          spec = {
            clientID = "${app}-forward-auth";
            name = "${app} forward auth";
            pkceEnabled = true;
            callbackUrls = ["https://${host}/oidc/callback"];
          };
        })
      apps;
    };
  };
}
