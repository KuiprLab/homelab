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

      shellHook =
        /*
        bash
        */
        ''
          # Prod is the active context; the dev contexts stay reachable with kubectx.
          if [ -z "''${KUBECONFIG:-}" ]; then
            kubeconfigs=""
            for candidate in "$HOME/.kube/sorbet.yaml" "$HOME/.kube/config" "$HOME/.kube/sorbet-dev.yaml"; do
              if [ -f "$candidate" ]; then
                kubeconfigs="''${kubeconfigs:+$kubeconfigs:}$candidate"
              fi
            done
            export KUBECONFIG="''${kubeconfigs:-$HOME/.kube/config}"
          fi
        '';
    };
  };
}
