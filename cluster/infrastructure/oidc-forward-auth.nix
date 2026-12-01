{lib, ...}: let
  indent = text: lib.concatMapStringsSep "\n" (l: "    " + l) (lib.splitString "\n" (lib.removeSuffix "\n" text));
in {
  flake.k8sModules.oidc-forward-auth = {config, ...}: let
    zone = config.homelab.zone.int;
    idp = "https://id.${config.homelab.zone.ext}";

    # One Pocket ID client and one middleware per protected app. Traefik's plugin
    # reads both secrets from files, so nothing secret is in this file.
    apps = {
      slskd = "slskd.${zone}";
      scrobble = "scrobble.${zone}";
      koito = "koito.${zone}";
    };

    middleware = app: ''
      ${app}-auth:
        plugin:
          traefik-oidc-auth:
            Secret: "''${file:/secrets/${app}/client_secret}"
            Provider:
              Url: "${idp}"
              ClientId: "${app}-forward-auth"
              ClientSecret: "''${file:/secrets/${app}/client_secret}"
              UsePkce: "true"
            Scopes: ["openid", "profile", "email", "groups"]
            SessionCookie:
              Domain: "${zone}"
    '';

    dynamic = ''
      http:
        middlewares:
      ${lib.concatStringsSep "\n" (lib.mapAttrsToList (app: _host: indent (middleware app)) apps)}
    '';

    # A router written here can name a ServersTransport, because both live in the
    # same provider. Through an Ingress annotation Traefik ignores the reference,
    # which is why this host is not an Ingress.
    unifi = ''
      http:
        routers:
          unifi:
            rule: Host(`unifi.${zone}`)
            entryPoints: [websecure]
            service: unifi
            tls: {}
        services:
          unifi:
            loadBalancer:
              servers:
                - url: https://unifi.unifi.svc.cluster.local:443
              serversTransport: unifi-insecure
        serversTransports:
          unifi-insecure:
            insecureSkipVerify: true
    '';
  in {
    kubernetes.resources = {
      configMaps.traefik-dynamic = {
        metadata.namespace = "traefik";
        data = {
          "oidc.yml" = dynamic;
          # UniFi serves a self-signed certificate on 443.
          "unifi.yml" = unifi;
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
