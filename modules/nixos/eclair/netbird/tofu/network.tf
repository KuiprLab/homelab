# The cluster operator creates the network and one resource per service. Each resource
# is named after the CR's UID, so the lookup goes through the description instead.
data "netbird_network" "sorbet" {
  name = "sorbet"
}

data "netbird_network_resource" "all" {
  for_each = toset(data.netbird_network.sorbet.resources)

  network_id = data.netbird_network.sorbet.id
  id         = each.key
}

locals {
  resources = { for r in values(data.netbird_network_resource.all) : r.description => r }
}
