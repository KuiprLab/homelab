let
  constants = import ./flake/_constants.nix;
in {
  # The cluster hub and every agent read this. The token stays in sops on a host
  # and in a OnePasswordItem in the cluster; both come from the same item.
  host = "beszel.${constants.extDomain}";
  key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAmVXQmel5Vh+6I5+KLM5fSdqzQeIdOfDaz7QjbNY5iu";
  agentTokenItem = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/qjl4acr7caz2ogtvghqdwudanm";
}
