{lib, ...}: let
  indent = text: lib.concatMapStringsSep "\n" (l: "    " + l) (lib.splitString "\n" (lib.removeSuffix "\n" text));
  constants = import ../../modules/flake/_constants.nix;
in {
  flake.k8sModules.oidc-forward-auth = {config, ...}: let
    zone = config.homelab.zone.int;
    idp = "https://id.${config.homelab.zone.ext}";
    intServices = import ../../modules/_intServices.nix;

    # One Pocket ID client and one middleware per protected app. Traefik's plugin
    # reads both secrets from files, so nothing secret is in this file.
    apps = lib.genAttrs intServices.forwardAuth (app: "${app}.${zone}");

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

    # The CrowdSec web UI runs next to the LAPI on eclair. The cluster is the int
    # edge, so this route forwards to eclair with the name kept for SNI.
    crowdsec = ''
      http:
        routers:
          crowdsec:
            rule: Host(`crowdsec.${zone}`)
            entryPoints: [websecure]
            service: crowdsec
            tls: {}
        services:
          crowdsec:
            loadBalancer:
              servers:
                - url: https://${constants.eclairAddress}
              serversTransport: crowdsec-eclair
        serversTransports:
          crowdsec-eclair:
            serverName: crowdsec.${zone}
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
          "crowdsec.yml" = crowdsec;
        };
      };

      pocketIDOIDCClients =
        lib.mapAttrs' (app: host:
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
