_: {
  perSystem = {
    pkgs,
    inputs',
    ...
  }: {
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
      ];

      shellHook = ''
        export KUBECONFIG="''${KUBECONFIG:-$HOME/.kube/sorbet-dev.yaml}"
      '';
    };
  };
}
