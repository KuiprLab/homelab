_: {
  flake.k8sModules.traefik = {
    kubenix,
    lib,
    config,
    ...
  }: let
    # One wildcard certificate per zone: int for the LAN and VPN, ext for the tunnel.
    zones = lib.unique (lib.attrValues config.homelab.zone);
    tlsDomains = lib.concatLists (lib.imap0 (i: z: [
        "--entrypoints.websecure.http.tls.domains[${toString i}].main=${z}"
        "--entrypoints.websecure.http.tls.domains[${toString i}].sans=*.${z}"
      ])
      zones);
  in {
    kubernetes.resources = {
      namespaces.traefik = {};

      persistentVolumeClaims.traefik-acme = {
        metadata.namespace = "traefik";
        metadata.annotations."k8up.io/backup" = "true";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "1Gi";
        };
      };

      onePasswordItems.traefik-acme = {
        metadata.namespace = "traefik";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/q34earjholgto7umyqvwmxh3ze";
      };
    };

    # The chart owns the Deployment, Service, IngressClass and RBAC. Values carry
    # only what makes this cluster different, so nothing is spelled out by hand.
    kubernetes.helm.releases.traefik = {
      namespace = "traefik"; # Smoke-test pods are Helm hooks; they must not land in the manifests.
      noHooks = true;
      chart = kubenix.lib.helm.fetch {
        repo = "https://traefik.github.io/charts";
        chart = "traefik";
        version = "43.0.1";
        sha256 = "Bdg3zm+lZaA5xk7IVEQ2Uxy0gmkKfryo8sF4/+rTo0I=";
      };
      values = {
        deployment.replicas = 1;
        image.tag = "v3.8.0";
        ingressClass = {
          enabled = true;
          isDefaultClass = false;
          name = "traefik";
        };
        api.dashboard = false;
        # The chart emits --metrics.prometheus unless the key is null.
        metrics.prometheus = null;
        global = {
          checkNewVersion = false;
          sendAnonymousUsage = false;
        };
        providers = {
          kubernetesCRD.enabled = false;
          kubernetesIngress = {
            enabled = true;
            ingressClass = "traefik";
          };
        };
        experimental.plugins."traefik-oidc-auth" = {
          moduleName = "github.com/sevensolutions/traefik-oidc-auth";
          version = "v0.23.0";
        };
        additionalArguments =
          [
            # Default readTimeout is 60s and covers the request body; Home Assistant
            # backup uploads are larger than that.
            "--entrypoints.websecure.transport.respondingTimeouts.readTimeout=0"
            "--entrypoints.websecure.transport.respondingTimeouts.idleTimeout=600s"
            "--entrypoints.web.transport.respondingTimeouts.readTimeout=0"
            # Redirect by port: websecure listens on 8443 inside the pod.
            "--entrypoints.web.http.redirections.entrypoint.to=:443"
            "--entrypoints.web.http.redirections.entrypoint.scheme=https"
            "--entrypoints.web.http.redirections.entrypoint.permanent=true"
            "--entrypoints.websecure.http.tls.certresolver=letsencrypt"
          ]
          ++ tlsDomains
          ++ [
            "--certificatesresolvers.letsencrypt.acme.email=62436912+frostplexx@users.noreply.github.com"
            "--certificatesresolvers.letsencrypt.acme.storage=/data/acme.json"
            "--certificatesresolvers.letsencrypt.acme.dnsChallenge.provider=bunny"
            "--certificatesresolvers.letsencrypt.acme.dnsChallenge.resolvers=1.1.1.1:53,9.9.9.9:53"
            "--providers.file.directory=/etc/traefik/dynamic"
            "--providers.file.watch=true"
          ];
        env = [
          {
            # DNS-01 through the Bunny API; the wildcard needs no inbound port.
            name = "BUNNY_API_KEY";
            valueFrom.secretKeyRef = {
              name = "traefik-acme";
              key = "BUNNY_API_KEY";
            };
          }
        ];
        persistence = {
          enabled = true;
          existingClaim = "traefik-acme";
          path = "/data";
        };
        # The plugin unpacks into an emptyDir because the root filesystem is read-only.
        deployment.additionalVolumes = [
          {
            name = "plugins";
            emptyDir = {};
          }
        ];
        additionalVolumeMounts = [
          {
            name = "plugins";
            mountPath = "/plugins-storage";
          }
        ];
        volumes = [
          {
            name = "traefik-dynamic";
            mountPath = "/etc/traefik/dynamic";
            type = "configMap";
          }
          {
            name = "slskd-oidc-credentials";
            mountPath = "/secrets/slskd";
            type = "secret";
          }
          {
            name = "scrobble-oidc-credentials";
            mountPath = "/secrets/scrobble";
            type = "secret";
          }
          {
            name = "koito-oidc-credentials";
            mountPath = "/secrets/koito";
            type = "secret";
          }
        ];
        service.spec = {
          type = "LoadBalancer";
          # Keeps the client IP visible to Traefik and to the logs.
          externalTrafficPolicy = "Local";
        };
        resources = {
          requests = {
            cpu = "50m";
            memory = "128Mi";
          };
          limits = {
            cpu = "500m";
            memory = "256Mi";
          };
        };
      };
    };
  };
}
