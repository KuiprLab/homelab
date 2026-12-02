{constants}: {
  flake.eclairNixosModules.pangolinNode = {
    config,
    pkgs,
    ...
  }: let
    # One vCPU: a comin build must not starve the public edge.
    edgePriority = {
      CPUWeight = 800;
      IOWeight = 800;
    };

    stateDir = "/var/lib/pangolin-node";
    configFile = config.sops.templates."pangolin-node-config.yml".path;

    # The control plane writes routers and certificates into the mounted directories.
    traefikStatic = (pkgs.formats.yaml {}).generate "traefik_config.yml" {
      providers.file = {
        directory = "/var/dynamic";
        watch = true;
      };
      experimental.plugins.badger = {
        moduleName = "github.com/fosrl/badger";
        version = "v1.8.0";
      };
      entryPoints = {
        web.address = ":80";
        websecure = {
          address = ":443";
          transport.respondingTimeouts.readTimeout = "30m";
        };
      };
      serversTransport.insecureSkipVerify = true;
    };
  in {
    sops = {
      secrets = {
        "pangolin-node-id" = {
          sopsFile = ../../../secrets/eclair/pangolin.env;
          format = "dotenv";
          key = "MANAGED_ID";
          owner = "root";
        };
        "pangolin-node-secret" = {
          sopsFile = ../../../secrets/eclair/pangolin.env;
          format = "dotenv";
          key = "MANAGED_SECRET";
          owner = "root";
        };
      };

      templates."pangolin-node-config.yml".content = ''
        gerbil:
          start_port: 51820
          base_endpoint: "${constants.eclairAddress}"

        managed:
          id: "${config.sops.placeholder."pangolin-node-id"}"
          secret: "${config.sops.placeholder."pangolin-node-secret"}"
      '';
    };

    boot.kernelModules = ["wireguard"];

    networking.firewall.allowedUDPPorts = [51820];

    systemd = {
      services = {
        "podman-pangolin-node".serviceConfig = {
          inherit (edgePriority) CPUWeight IOWeight;
        };
        "podman-gerbil".serviceConfig = {
          inherit (edgePriority) CPUWeight IOWeight;
        };
        "podman-traefik".serviceConfig = {
          inherit (edgePriority) CPUWeight IOWeight;
        };
      };

      tmpfiles.settings."10-pangolin-node" = {
        "${stateDir}".d = {
          user = "root";
          group = "root";
          mode = "0750";
        };
        "${stateDir}/gerbil".d = {
          user = "root";
          group = "root";
          mode = "0750";
        };
        "${stateDir}/dynamic".d = {
          user = "root";
          group = "root";
          mode = "0750";
        };
        "${stateDir}/certificates".d = {
          user = "root";
          group = "root";
          mode = "0750";
        };
      };
    };

    virtualisation.oci-containers = {
      backend = "podman";
      containers = {
        pangolin-node = {
          image = "docker.io/fosrl/pangolin-node:1.7.0@sha256:5b67afa16c7ef8c415cbb889392be5c39ae56400322c947958868158e3801c9c";
          volumes = [
            "${configFile}:/app/config/config.yml:ro"
            "${stateDir}/dynamic:/var/dynamic"
            "${stateDir}/certificates:/var/certificates"
          ];
          log-driver = "journald";
        };
        gerbil = {
          image = "docker.io/fosrl/gerbil:1.6.0@sha256:420f5210b6d1a6d3035f15c3938b5289fee5aeff51ffdcb9b217838338908885";
          volumes = ["${stateDir}/gerbil:/var/config"];
          ports = [
            "80:80"
            "443:443"
            "51820:51820/udp"
            "21820:21820/udp"
          ];
          cmd = [
            "--reachableAt=http://gerbil:3003"
            "--generateAndSaveKeyTo=/var/config/key"
            "--remoteConfig=http://pangolin-node:3001/api/v1/"
          ];
          extraOptions = ["--cap-add=NET_ADMIN" "--cap-add=SYS_MODULE"];
          dependsOn = ["pangolin-node"];
          log-driver = "journald";
        };
        traefik = {
          image = "docker.io/library/traefik:v3.8.0@sha256:00c9734983e74ae35a1fc18eaee9e9da13f3dde95c4e45b3b8c3b60e0dbd2d17";
          volumes = [
            "${traefikStatic}:/etc/traefik/traefik_config.yml:ro"
            "${stateDir}/dynamic:/var/dynamic:ro"
            "${stateDir}/certificates:/var/certificates:ro"
          ];
          cmd = ["--configFile=/etc/traefik/traefik_config.yml"];
          extraOptions = ["--network=container:gerbil"];
          dependsOn = ["pangolin-node" "gerbil"];
          log-driver = "journald";
        };
      };
    };
  };
}
