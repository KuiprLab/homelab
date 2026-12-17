let
  # On: both pods run behind the tunnel. A placeholder key still takes over the
  # route table, so the pods stay unready until the real keys land.
  enable = true;
  # Both pods share the pod network namespace, so gluetun sits next to the app and
  # its iptables rules drop anything that does not leave through the tunnel.
  image = "ghcr.io/qdm12/gluetun@sha256:588669f087afa1c57199bd82dcb9160a141cf1285a3eb8a0baa0d513feca98fa";

  provider = [
    {
      name = "VPN_SERVICE_PROVIDER";
      value = "mullvad";
    }
    {
      name = "VPN_TYPE";
      value = "wireguard";
    }
    {
      name = "SERVER_CITIES";
      value = "Stockholm";
    }
  ];

  firewall = {
    port,
    vpnPort,
    state,
  }:
    [
      {
        name = "FIREWALL";
        value = state;
      }
      {
        # Cluster DNS, the API server and Traefik all sit in these ranges.
        name = "FIREWALL_OUTBOUND_SUBNETS";
        value = "10.42.0.0/16,10.43.0.0/16";
      }
      {
        # The app port and the health server, or Traefik and the kubelet cannot reach the pod.
        name = "FIREWALL_INPUT_PORTS";
        value = "9999,${toString port}";
      }
      {
        name = "HEALTH_SERVER_ADDRESS";
        value = ":9999";
      }
    ]
    ++ (
      if vpnPort == null
      then []
      else [
        {
          # Mullvad forwards this port to the tunnel; peers reach it without NAT.
          name = "FIREWALL_VPN_INPUT_PORTS";
          value = toString vpnPort;
        }
      ]
    );
in {
  inherit enable image;

  container = {
    port,
    vpnPort ? null,
    firewallState ? "on",
  }: {
    name = "gluetun";
    inherit image;
    env =
      provider
      ++ firewall {
        inherit port vpnPort;
        state = firewallState;
      };
    envFrom = [{secretRef.name = "gluetun";}];
    securityContext.capabilities.add = ["NET_ADMIN"];
    ports.health.containerPort = 9999;
    volumeMounts = [
      {
        name = "tun";
        mountPath = "/dev/net/tun";
      }
    ];
    readinessProbe = {
      tcpSocket.port = 9999;
      initialDelaySeconds = 5;
      periodSeconds = 10;
      failureThreshold = 30;
    };
    livenessProbe = {
      tcpSocket.port = 9999;
      initialDelaySeconds = 10;
      periodSeconds = 10;
      failureThreshold = 6;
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

  volume = {
    name = "tun";
    hostPath = {
      path = "/dev/net/tun";
      type = "CharDevice";
    };
  };
}
