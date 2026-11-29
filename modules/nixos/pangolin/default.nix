{
  lib,
  config,
  ...
}: let
  constants = config.flake.constants;
  resources = import ./_resources.nix {
    inherit lib;
    vhosts = config.flake.pangolinVirtualHosts;
    hostRoutes = config.flake.pangolinHostResources;
    exitNodes = config.flake.pangolinExitNodes;
    geoAllow = config.flake.pangolinGeoAllow;
    asnDeny = config.flake.pangolinAsnDeny;
    inherit (constants) sites tolerance;
  };
in {
  imports = [
    ./_options.nix
    (import ./_server.nix {inherit constants;})
    (import ./_newt.nix {inherit constants resources;})
  ];

  config.flake = {
    pangolinRuleLabels = resources.ruleLabels;
    pangolinHealthcheckLabels = resources.healthcheckLabels;
    pangolinPublicLabels = resources.publicLabels;

    pangolinServer = {
      inherit
        (constants)
        apiUrl
        orgId
        orgName
        orgSubnet
        orgUtilitySubnet
        dashboardDomain
        oidcIssuer
        sites
        ;
      inherit (resources) standaloneHealthChecks;
    };
  };
}
