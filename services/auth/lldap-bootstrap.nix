{lib, ...}: let
  #TODO: move to a central mangagement place
  users = [
    {
      id = "alice";
      itemId = "ycg6dcs4647q3dnfaogds7c4ke";
    }
    {
      id = "daniel";
      itemId = "m6jdk6wk3f56svzpdifbll5s7e";
    }
  ];

  groups = ["admin" "lldap_admin" "users"];

  envPrefix = id: "${builtins.replaceStrings ["-"] ["_"] (lib.toUpper id)}_";
in {
  # Each user is one 1Password item with ordinary custom fields: email, displayName,
  # firstName, lastName, groups, password. This module only holds the structure:
  # which users exist and which groups exist.
  flake.k8sModules.lldap-bootstrap = _: {
    kubernetes.resources = {
      configMaps.lldap-bootstrap-script = {
        metadata.namespace = "auth";
        data."build.sh" =
          /*
          bash
          */
          ''
            set -euo pipefail
            mkdir -p /bootstrap/user-configs /bootstrap/group-configs

            for group in $LLDAP_GROUPS; do
              jq -n --arg name "$group" '{name: $name}' > "/bootstrap/group-configs/$group.json"
            done

            field() {
              local name="''${1}_$2"
              printf '%s' "''${!name:-}"
            }

            for id in $LLDAP_USER_IDS; do
              upper=$(printf '%s' "$id" | tr '[:lower:]-' '[:upper:]_')

              jq -n \
                --arg id "$id" \
                --arg email "$(field "$upper" email)" \
                --arg displayName "$(field "$upper" displayName)" \
                --arg firstName "$(field "$upper" firstName)" \
                --arg lastName "$(field "$upper" lastName)" \
                --arg groups "$(field "$upper" groups)" \
                --arg password "$(field "$upper" password)" \
                '{
                  id: $id,
                  email: $email,
                  displayName: $displayName,
                  firstName: (if $firstName == "" then null else $firstName end),
                  lastName: (if $lastName == "" then null else $lastName end),
                  groups: ($groups | split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(. != ""))),
                  password: (if $password == "" then null else $password end)
                }' > "/bootstrap/user-configs/$id.json"
            done

            exec /app/bootstrap.sh
          '';
      };

      onePasswordItems = builtins.listToAttrs (map (u: {
          name = "lldap-${u.id}";
          value = {
            metadata.namespace = "auth";
            spec.itemPath = "vaults/Homelab/items/${u.itemId}";
          };
        })
        users);

      cronJobs.lldap-bootstrap = {
        metadata.namespace = "auth";
        spec = {
          schedule = "17 * * * *";
          concurrencyPolicy = "Forbid";
          startingDeadlineSeconds = 300;
          successfulJobsHistoryLimit = 1;
          failedJobsHistoryLimit = 1;
          jobTemplate.spec = {
            backoffLimit = 3;
            template.spec = {
              restartPolicy = "OnFailure";
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              containers.bootstrap = {
                image = "ghcr.io/lldap/lldap:v0.6.3";
                command = ["/bin/bash" "/scripts/build.sh"];
                env = [
                  {
                    name = "LLDAP_URL";
                    value = "http://lldap.auth.svc.cluster.local:17170";
                  }
                  {
                    name = "LLDAP_ADMIN_USERNAME";
                    value = "admin";
                  }
                  {
                    # bootstrap.sh reads this name; the Secret key comes from the lldap item.
                    name = "LLDAP_ADMIN_PASSWORD";
                    valueFrom.secretKeyRef = {
                      name = "lldap";
                      key = "LLDAP_LDAP_USER_PASS";
                    };
                  }
                  {
                    name = "LLDAP_USER_IDS";
                    value = builtins.concatStringsSep " " (map (u: u.id) users);
                  }
                  {
                    name = "LLDAP_GROUPS";
                    value = builtins.concatStringsSep " " groups;
                  }
                  {
                    name = "DO_CLEANUP";
                    value = "true";
                  }
                  {
                    # lldap owns the admin user and recreates it from the password secret.
                    name = "DO_CLEANUP_USERS";
                    value = "false";
                  }
                ];
                envFrom =
                  map (u: {
                    prefix = envPrefix u.id;
                    secretRef.name = "lldap-${u.id}";
                  })
                  users;
                volumeMounts = [
                  {
                    name = "script";
                    mountPath = "/scripts";
                    readOnly = true;
                  }
                  {
                    name = "bootstrap";
                    mountPath = "/bootstrap";
                  }
                ];
                securityContext = {
                  allowPrivilegeEscalation = false;
                  capabilities.drop = ["ALL"];
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "64Mi";
                  };
                  limits = {
                    cpu = "500m";
                    memory = "256Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "script";
                  configMap.name = "lldap-bootstrap-script";
                }
                {
                  name = "bootstrap";
                  emptyDir = {};
                }
              ];
            };
          };
        };
      };
    };
  };
}
