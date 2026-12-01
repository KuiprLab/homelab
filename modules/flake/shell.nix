_: {
  perSystem = {
    pkgs,
    inputs',
    ...
  }: let
    # Upstream ships an interactive manager, not a package. Pin it like any other
    # artifact, so the shell works offline and an upstream change shows as a hash.
    kwatchScript = pkgs.fetchurl {
      url = "https://kwatch.dev/kwatch.sh";
      hash = "sha256-2InK6lbw6I0JnV3vT8VNVoBgoXLpKqoW0dMvXmkQvAM=";
    };

    # The manager shells out to these itself; the devshell does not carry them all.
    # The manager writes objects that Flux owns; here it is good for status and logs.
    kwatch = pkgs.writeShellScriptBin "kwatch" ''
      export PATH=${pkgs.lib.makeBinPath [
        pkgs.bash
        pkgs.coreutils
        pkgs.curl
        pkgs.jq
        pkgs.openssl
        pkgs.gnused
        pkgs.gawk
        pkgs.kubectl
      ]}:$PATH
      exec ${pkgs.bash}/bin/bash ${kwatchScript} "$@"
    '';
  in {
    devShells.default = pkgs.mkShell {
      packages = with pkgs; [
        kubectl
        fluxcd
        kubernetes-helm
        kustomize
        kubectx
        inputs'.sofka.packages.default
        stern
        yq-go
        kwatch
      ];

      shellHook = ''
        export KUBECONFIG="''${KUBECONFIG:-$HOME/.kube/sorbet-dev.yaml}"
        # The cluster runs kwatch in monitoring. The manager defaults to kwatch.
        export KWATCH_NAMESPACE="''${KWATCH_NAMESPACE:-monitoring}"
      '';
    };
  };
}
