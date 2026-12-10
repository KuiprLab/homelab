{pkgs, ...}: {
  # 80/443: servicelb publishes Traefik; pods also reach it through the node IP.
  # 10250: kubelet; the API server and metrics-server scrape it.
  # 8123, 1900, 5353: Home Assistant runs on the host network, so Traefik and
  # discovery reach the node IP rather than a pod IP.
  networking.firewall.allowedTCPPorts = [80 443 6443 8123 10250];
  networking.firewall.allowedUDPPorts = [1900 5353];

  boot = {
    kernelModules = ["br_netfilter" "overlay"];
    kernel.sysctl = {
      "net.bridge.bridge-nf-call-iptables" = 1;
      "net.bridge.bridge-nf-call-ip6tables" = 1;
      "net.ipv4.ip_forward" = 1;
    };
  };

  services.k3s = {
    enable = true;
    package = pkgs.k3s_1_37;
    role = "server";
    # k3s bundles traefik, servicelb, coredns, local-path and metrics-server.
    extraFlags = [
      "--disable=traefik"
      # TODO: drop once https://github.com/NixOS/nixpkgs/pull/577556 lands; the chart is not embedded.
      "--disable=gateway-api-crd"
    ];
  };
}
