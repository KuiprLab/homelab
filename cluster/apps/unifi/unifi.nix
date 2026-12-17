{config, ...}: let
  constants = config.flake.constants;
in {
  flake.k8sModules.unifi-os = {kubenix, ...}: {
    kubernetes.resources = {
      # The chart reads its RabbitMQ credentials from these keys, and nothing
      # else. Create the item before the first apply.
      onePasswordItems.unifi-rabbitmq = {
        metadata.namespace = "unifi";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/wfgc27ppektcdfzljxgex4qxkm";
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

      # The router lives in the file provider, because only there can it name a
      # ServersTransport that skips verification of UniFi's self-signed cert.

      statefulSets.monolith = {
        metadata.namespace = "unifi";
        spec.template.spec = {
          automountServiceAccountToken = false;
          initContainers.init.securityContext = {
            allowPrivilegeEscalation = false;
            readOnlyRootFilesystem = true;
          };
          containers.journalctl = {
            securityContext = {
              allowPrivilegeEscalation = false;
              readOnlyRootFilesystem = true;
              capabilities.drop = ["ALL"];
            };
            readinessProbe.exec.command = [
              "/bin/bash"
              "-c"
              "compgen -G '/run/log/journal/*/*.journal' || compgen -G '/var/log/journal/*/*.journal'"
            ];
            livenessProbe.exec.command = ["/bin/bash" "-c" "kill -0 1"];
          };
          containers.discovery-shim = {
            securityContext = {
              runAsNonRoot = true;
              runAsUser = 1000;
              runAsGroup = 1000;
              allowPrivilegeEscalation = false;
              readOnlyRootFilesystem = true;
              capabilities.drop = ["ALL"];
            };
            readinessProbe.exec.command = ["/bin/sh" "-c" "kill -0 1"];
            livenessProbe.exec.command = ["/bin/sh" "-c" "kill -0 1"];
          };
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
        version = "0.11.0";
        sha256 = "cxK+29NECoia5oV+9lRZfFLBJj28UvsdDDrdIkohEFU=";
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
              cpu = "150m";
              memory = "1400Mi";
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
