let
  constants = import ./flake/_constants.nix;
in {
  # The cluster hub and every agent read this. The token stays in sops on a host
  # and in a OnePasswordItem in the cluster; both come from the same item.
  host = "beszel.${constants.extDomain}";
  key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMN5wvtbJOlzShhRHgW/NFTrAJUfqH7QoqF3TvCj7P0o";
  agentTokenItem = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/qjl4acr7caz2ogtvghqdwudanm";
}
