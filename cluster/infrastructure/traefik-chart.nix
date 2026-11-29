_: {
  # Official chart. Everything the chart already knows stays out of the argument
  # list: entrypoints, the ingress provider, the log level and the published
  # service. What remains is what makes this cluster different.
  flake.k8sDocs.traefik-chart = [
    {
      apiVersion = "v1";
      kind = "Namespace";
      metadata.name = "traefik";
    }
    {
      apiVersion = "source.toolkit.fluxcd.io/v1";
      kind = "HelmRepository";
      metadata = {
        name = "traefik";
        namespace = "traefik";
      };
      spec = {
        interval = "24h";
        url = "https://traefik.github.io/charts";
      };
    }
    {
      apiVersion = "helm.toolkit.fluxcd.io/v2";
      kind = "HelmRelease";
      metadata = {
        name = "traefik";
        namespace = "traefik";
      };
      spec = {
        interval = "10m";
        chart.spec = {
          chart = "traefik";
          version = "43.0.0";
          sourceRef = {
            kind = "HelmRepository";
            name = "traefik";
            namespace = "traefik";
          };
        };
        install = {
          createNamespace = true;
          remediation.retries = 3;
        };
        upgrade.remediation.retries = 3;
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

          additionalArguments = [
            # Default readTimeout is 60s and covers the request body; Home
            # Assistant backup uploads are larger than that.
            "--entrypoints.websecure.transport.respondingTimeouts.readTimeout=0"
            "--entrypoints.websecure.transport.respondingTimeouts.idleTimeout=600s"
            "--entrypoints.web.transport.respondingTimeouts.readTimeout=0"
            # Redirect by port, not by entrypoint: websecure listens on 8443 in the pod.
            "--entrypoints.web.http.redirections.entrypoint.to=:443"
            "--entrypoints.web.http.redirections.entrypoint.scheme=https"
            "--entrypoints.web.http.redirections.entrypoint.permanent=true"
            "--entrypoints.websecure.http.tls.certresolver=letsencrypt"
            "--entrypoints.websecure.http.tls.domains[0].main=dev.kuipr.de"
            "--entrypoints.websecure.http.tls.domains[0].sans=*.dev.kuipr.de"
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

          # Forward auth for apps without OIDC. The plugin unpacks into an emptyDir
          # because the root filesystem is read-only.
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
    }
  ];
}
