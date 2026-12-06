# The operator keeps the network, but it names the resources after the CR UID. OpenTofu
# owns the resources instead, and addresses each one by its cluster DNS name so no
# ClusterIP enters this tree.
data "netbird_network" "sorbet" {
  name = "sorbet"
}

data "netbird_group" "all" {
  name = "All"
}

resource "netbird_network_resource" "beszel" {
  network_id = data.netbird_network.sorbet.id
  name       = "beszel-hub"
  address    = "beszel-hub.monitoring.svc.cluster.local"
  groups     = [data.netbird_group.all.id]
  enabled    = true
}

resource "netbird_network_resource" "gotify" {
  network_id = data.netbird_network.sorbet.id
  name       = "gotify"
  address    = "gotify.monitoring.svc.cluster.local"
  groups     = [data.netbird_group.all.id]
  enabled    = true
}

resource "netbird_network_resource" "igotify" {
  network_id = data.netbird_network.sorbet.id
  name       = "igotify"
  address    = "igotify.monitoring.svc.cluster.local"
  groups     = [data.netbird_group.all.id]
  enabled    = true
}

resource "netbird_network_resource" "pocket-id" {
  network_id = data.netbird_network.sorbet.id
  name       = "pocket-id"
  address    = "pocket-id.auth.svc.cluster.local"
  groups     = [data.netbird_group.all.id]
  enabled    = true
}
