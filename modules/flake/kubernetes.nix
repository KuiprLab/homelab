{
  inputs,
  lib,
  config,
  ...
}: let
  k8sModules = config.flake.k8sModules;
  k8sFiles = config.flake.k8sFiles;
  k8sDocs = config.flake.k8sDocs;

  render = system: name: contrib:
    (inputs.kubenix.evalModules.${system} {
      module = {kubenix, ...}: {
        imports = [
          kubenix.modules.k8s
          kubenix.modules.helm
          ./_prelude.nix
          contrib
        ];
        kubenix.project = name;
        # One sha1 over the whole list would relabel every object on any change.
        kubernetes.addHashLabel = false;
        # Pinned to the k3s version, so a nixpkgs bump does not rewrite every manifest.
        kubernetes.version = "1.36";
      };
    }).config.kubernetes.resultYAML;
in {
  options.flake = {
    k8sModules = lib.mkOption {
      type = lib.types.attrsOf lib.types.raw;
      default = {};
      description = "kubenix modules contributed by services and apps.";
    };

    k8sFiles = lib.mkOption {
      type = lib.types.attrsOf lib.types.lines;
      default = {};
      description = ''
        Rendered YAML per app, for objects kubenix has no schema for. The
        attribute name keys the same directory as flake.k8sModules.
      '';
    };

    k8sDocs = lib.mkOption {
      type = lib.types.attrsOf lib.types.raw;
      default = {};
      description = ''
        One Kubernetes document per app as a Nix value. yj turns it into YAML at
        build time, so no YAML is written by hand. Same attribute names as
        flake.k8sModules, and never the same name as flake.k8sFiles.
      '';
    };
  };

  config.perSystem = {
    system,
    pkgs,
    self',
    ...
  }: let
    # One evaluation of every module, so invariants are checked across the whole
    # cluster and not per app.
    cluster = inputs.kubenix.evalModules.${system} {
      module = {kubenix, ...}: {
        imports =
          [
            kubenix.modules.k8s
            kubenix.modules.helm
            ./_prelude.nix
            "${inputs.kubenix}/modules/testing/test-options.nix"
          ]
          ++ builtins.attrValues k8sModules
          ++ [../../cluster/_assertions.nix];
        kubenix.project = "assertions";
        kubernetes.addHashLabel = false;
        kubernetes.version = "1.36";
      };
    };

    # Every hostPath a pod mounts. checks.persistence compares them with what the
    # node keeps across the reboot that makes its root ephemeral.
    hostPaths =
      builtins.concatMap (
        o: let
          candidates = [
            (o.spec.template.spec or null)
            (o.spec.jobTemplate.spec.template.spec or null)
            (o.spec or null)
          ];
          pod = lib.findFirst (c: c != null && (c ? volumes)) {volumes = [];} candidates;
        in
          map (v: v.hostPath.path)
          (builtins.filter (v: (v.hostPath or null) != null) pod.volumes)
      )
      cluster.config.kubernetes.objects;

    sorbet = config.flake.nixosConfigurations.sorbet.config.environment.persistence."/persist";
    persisted =
      map (d:
        if builtins.isString d
        then d
        else d.file or d.directory) (sorbet.files ++ sorbet.directories)
      ++ map (
        d: "/home/daniel/${builtins.toString (
          if builtins.isString d
          then d
          else d.directory or d.file
        )}"
      )
      (sorbet.users.daniel.directories or []);
  in {
    checks = {
      manifests = self'.packages.manifests;

      # Fails the build on the first broken rule.
      assertions = let
        failed = builtins.filter (a: !a.assertion) cluster.config.test.assertions;
      in
        if failed == []
        then pkgs.emptyFile
        else throw (lib.concatMapStringsSep "\n" (a: "assertion failed: ${a.message}") failed);

      # A hostPath that is not persisted is data a reboot removes without a word.
      persistence = let
        # /dev, /run and /sys come from the kernel and the boot, not from a disk.
        volatile = ["/dev" "/run" "/sys" "/proc"];
        uncovered =
          builtins.filter (
            p:
              !(builtins.any (v: lib.hasPrefix v p) volatile)
              && !(lib.hasPrefix "/media/data" p)
              && !(builtins.any (c: lib.hasPrefix c p) persisted)
          )
          hostPaths;
      in
        if uncovered == []
        then pkgs.emptyFile
        else throw (lib.concatMapStringsSep "\n" (p: "hostPath not persisted: ${p}") uncovered);
    };

    packages =
      lib.mapAttrs' (
        name: module: lib.nameValuePair "manifests-${name}" (render system name module)
      )
      k8sModules
      // {
        # Every chart the cluster renders, with the version it pins.
        charts = pkgs.writeText "charts.json" (builtins.toJSON (
          lib.mapAttrsToList (name: r: {
            inherit (r) namespace;
            release = r.name;
            chart = r.chart.name;
          })
          cluster.config.kubernetes.helm.releases
        ));

        manifests = pkgs.linkFarm "manifests" (
          lib.mapAttrsToList (name: module: {
            name = "${name}/app.yaml";
            path = render system name module;
          })
          k8sModules
          ++ lib.mapAttrsToList (name: text: {
            name = "${name}/app.yaml";
            path = pkgs.writeText "${name}.yaml" text;
          })
          k8sFiles
          ++ lib.mapAttrsToList (name: doc: {
            name = "${name}/app.yaml";
            path =
              pkgs.runCommand "${name}.yaml" {
                buildInputs = [pkgs.jq pkgs.yj];
                json = builtins.toJSON (lib.toList doc);
                passAsFile = ["json"];
              } ''
                : > $out
                jq -c '.[]' "$jsonPath" | while IFS= read -r document; do
                  printf '%s' "$document" | yj -jy >> $out
                  printf -- '---\n' >> $out
                done
              '';
          })
          k8sDocs
        );
      };
  };
}
