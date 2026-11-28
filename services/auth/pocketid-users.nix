{lib, ...}: let
  groups = [
    {
      name = "admin";
      friendlyName = "Administrators";
    }
    {
      name = "users";
      friendlyName = "Users";
    }
  ];

  users = [
    {
      username = "daniel";
      email = "daniel.inama02@gmail.com";
      firstName = "Daniel";
      lastName = "";
      groups = ["admin"];
    }
    {
      username = "alice";
      email = "alice@kuipr.de";
      firstName = "Alice";
      lastName = "";
      groups = ["users"];
    }
  ];

  spec = {
    inherit groups users;
  };
in {
  # Pocket ID owns identities, so it is the reconciler target: no LDAP in the middle.
  flake.k8sModules.pocketid-users = _: {
    kubernetes.resources = {
      onePasswordItems.pocket-id-provisioner = {
        metadata.namespace = "auth";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/ep5haampgonhewfl2rxszrukwi";
      };

      configMaps.pocket-id-users = {
        metadata.namespace = "auth";
        data."spec.json" = builtins.toJSON spec;
        data."reconcile.sh" =
          /*
          bash
          */
          ''
            set -eu
            api="/api"
            base="http://pocket-id.auth.svc.cluster.local:1411$api"

            call() {
              method="$1"
              path="$2"
              body="''${3:-}"
              if [ -n "$body" ]; then
                curl -fsS -X "$method" -H "X-API-KEY: $POCKETID_API_KEY" \
                  -H 'Content-Type: application/json' -d "$body" "$base$path"
              else
                curl -fsS -X "$method" -H "X-API-KEY: $POCKETID_API_KEY" "$base$path"
              fi
            }

            unwrap() {
              jq -c 'if type == "object" and has("data") then .data else . end'
            }

            groups_json=$(call GET /user-groups | unwrap)
            users_json=$(call GET /users | unwrap)

            jq -c '.groups[]' /config/spec.json | while read -r group; do
              name=$(printf '%s' "$group" | jq -r .name)
              friendly=$(printf '%s' "$group" | jq -r .friendlyName)
              id=$(printf '%s' "$groups_json" | jq -r --arg n "$name" '.[] | select(.name == $n) | .id' | head -1)
              if [ -z "$id" ]; then
                call POST /user-groups "{\"name\":\"$name\",\"friendlyName\":\"$friendly\"}" >/dev/null
                echo "group $name created"
              fi
            done

            groups_json=$(call GET /user-groups | unwrap)

            jq -c '.users[]' /config/spec.json | while read -r user; do
              username=$(printf '%s' "$user" | jq -r .username)
              id=$(printf '%s' "$users_json" | jq -r --arg u "$username" '.[] | select(.username == $u) | .id' | head -1)
              if [ -z "$id" ]; then
                created=$(call POST /users "$(printf '%s' "$user" | jq -c '{username, email, firstName, lastName}')")
                id=$(printf '%s' "$created" | jq -r .id)
                echo "user $username created"
              else
                call PUT "/users/$id" "$(printf '%s' "$user" | jq -c '{username, email, firstName, lastName}')" >/dev/null
                echo "user $username updated"
              fi

              ids=$(printf '%s' "$user" | jq -r '.groups[]' | while read -r g; do
                printf '%s' "$groups_json" | jq -r --arg n "$g" '.[] | select(.name == $n) | .id'
              done | jq -R . | jq -sc .)
              call PUT "/users/$id/user-groups" "$ids" >/dev/null
              echo "user $username groups set to $(printf '%s' "$user" | jq -c .groups)"
            done
          '';
      };

      cronJobs.pocket-id-users = {
        metadata.namespace = "auth";
        spec = {
          schedule = "23 * * * *";
          concurrencyPolicy = "Forbid";
          startingDeadlineSeconds = 300;
          successfulJobsHistoryLimit = 1;
          failedJobsHistoryLimit = 1;
          jobTemplate.spec = {
            backoffLimit = 2;
            template.spec = {
              restartPolicy = "Never";
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              containers.reconcile = {
                image = "docker.io/library/alpine:3.22";
                command = ["/bin/sh" "-c"];
                args = [
                  # alpine ships neither curl nor jq; the reconciler is a handful of HTTP calls.
                  "apk add --no-cache --quiet curl jq >/dev/null && exec sh /config/reconcile.sh"
                ];
                env = [
                  {
                    name = "POCKETID_API_KEY";
                    valueFrom.secretKeyRef = {
                      name = "pocket-id-provisioner";
                      key = "API_KEY";
                    };
                  }
                ];
                volumeMounts = [
                  {
                    name = "config";
                    mountPath = "/config";
                    readOnly = true;
                  }
                ];
                securityContext = {
                  allowPrivilegeEscalation = false;
                  capabilities.drop = ["ALL"];
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "32Mi";
                  };
                  limits = {
                    cpu = "200m";
                    memory = "128Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "config";
                  configMap.name = "pocket-id-users";
                }
              ];
            };
          };
        };
      };
    };
  };
}
