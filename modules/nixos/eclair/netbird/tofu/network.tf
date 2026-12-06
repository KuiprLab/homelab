# The cluster operator creates both objects: its router owns the network, and the
# edge resource carries the traefik ClusterIP that every service targets.
data "netbird_network" "sorbet" {
  name = "sorbet"
}

data "netbird_network_resource" "edge" {
  network_id = data.netbird_network.sorbet.id
  name       = "int-edge"
}
