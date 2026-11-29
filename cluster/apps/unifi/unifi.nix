{
  config,
  lib,
  ...
}: let
  constants = config.flake.constants;
in {
  flake.k8sModules.unifi-os = {kubenix, ...}: {
    kubernetes.resources = {
      # The chart reads its RabbitMQ credentials from these keys, and nothing
      # else. Create the item before the first apply.
      onePasswordItems.unifi-rabbitmq = {
        metadata.namespace = "unifi";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/unifi-rabbitmq";
      };

      # PostgreSQL trusts the pod, so this password never reaches authentication.
      # It exists because the chart insists on a Secret for the connection.
      secrets.unifi-postgres = {
        metadata.namespace = "unifi";
        stringData.password = "trust";
      };

      # Devices only need the inform port on the LAN address.
      services.unifi-inform = {
        metadata.namespace = "unifi";
        spec = {
          type = "LoadBalancer";
          selector = {
            "app.kubernetes.io/instance" = "unifi";
            "app.kubernetes.io/name" = "unifi-os";
          };
          ports.inform = {
            port = 8080;
            targetPort = 8080;
          };
        };
      };

      ingresses.unifi = {
        metadata = {
          namespace = "unifi";
          annotations = {
            # UniFi serves a self-signed certificate.
            "traefik.ingress.kubernetes.io/service.serversscheme" = "https";
          };
        };
        spec = {
          ingressClassName = "traefik";
          tls = [{hosts = ["unifi.dev.kuipr.de"];}];
          rules = [
            {
              host = "unifi.dev.kuipr.de";
              http.paths = [
                {
                  path = "/";
                  pathType = "Prefix";
                  backend.service = {
                    name = "unifi";
                    port.number = 443;
                  };
                }
              ];
            }
          ];
        };
      };
    };

    kubernetes.helm.releases.unifi = {
      namespace = "unifi";
      # Smoke-test pods are Helm hooks; they must not land in the manifests.
      noHooks = true;
      chart = kubenix.lib.helm.fetch {
        repo = "https://connorsapps.github.io/unifi-os-helm";
        chart = "unifi-os";
        version = "0.10.2";
        sha256 = "qNmYyWlvMStvCuWlcBARxeyoyhQUIMM2CFRuL1fX5+Y=";
      };
      values = {
        # PostgreSQL runs next door; the CloudNativePG subchart stays off.
        postgres.enabled = false;

        global = {
          postgres.connection = {
            host = "unifi-postgres.unifi.svc.cluster.local";
            port = 5432;
            database = "unifi-core";
            user = "unifi-core";
            existingSecret = {
              name = "unifi-postgres";
              passwordKey = "password";
            };
          };
          rabbitmq.connection = {
            username = "unifi";
            existingSecret = {
              name = "unifi-rabbitmq";
              passwordKey = "password";
              erlangCookieKey = "erlang-cookie";
            };
          };
        };

        rabbitmq = {
          enabled = true;
          auth = {
            username = "unifi";
            existingSecret = "unifi-rabbitmq";
            existingPasswordKey = "password";
            existingErlangCookieKey = "erlang-cookie";
          };
          persistence = {
            enabled = true;
            size = "1Gi";
            storageClass = "local-path";
          };
          resources = {
            requests = {
              cpu = "50m";
              memory = "128Mi";
            };
            limits = {
              cpu = "500m";
              memory = "512Mi";
            };
          };
        };

        unifi = {
          # Address the devices use to reach the controller. The Service is a
          # LoadBalancer, so k3s servicelb answers on the node address.
          uosSystemIP = constants.lanIp;
          # 443 stays inside: the node already publishes 443 for Traefik, and
          # servicelb binds hostPort equal to the service port.
          service.type = "ClusterIP";
          udpService.type = "LoadBalancer";
          storage.statefulset = {
            storageClassName = "local-path";
            sizes = {
              persistent = "1Gi";
              data = "5Gi";
              srv = "1Gi";
              unifi = "5Gi";
              log = "1Gi";
              mongodb = "5Gi";
            };
          };
          resources = {
            requests = {
              cpu = "500m";
              memory = "2Gi";
            };
            limits = {
              cpu = "2";
              memory = "6Gi";
            };
          };
        };
      };
    };
  };
}
