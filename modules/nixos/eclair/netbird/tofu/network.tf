data "netbird_network" "sorbet" {
  name = "sorbet"
}

# The phone and the laptop hold the tunnel. Add a peer here to grant it.
data "netbird_peer" "iphone" {
  name = "iPhone"
}

data "netbird_peer" "macbook" {
  name = "macbook-m4-pro"
}

resource "netbird_group" "vpn" {
  name  = "vpn-users"
  peers = [data.netbird_peer.iphone.id, data.netbird_peer.macbook.id]
}
# Resources only. The policy below decides who may reach them.
resource "netbird_group" "internal" {
  name = "internal"
}

# Public services. No peer needs them: the proxy reaches them on its own.
resource "netbird_group" "external" {
  name = "external"
}

# One resource per public service. The map comes from _tofu.nix.
resource "netbird_network_resource" "service" {
  for_each = var.proxy_services

  network_id = data.netbird_network.sorbet.id
  name       = each.value.resource
  address    = each.value.host
  groups     = [netbird_group.external.id]
  enabled    = true
}

moved {
  from = netbird_network_resource.beszel
  to   = netbird_network_resource.service["beszel"]
}

moved {
  from = netbird_network_resource.gotify
  to   = netbird_network_resource.service["gotify"]
}

moved {
  from = netbird_network_resource.igotify
  to   = netbird_network_resource.service["igotify"]
}

moved {
  from = netbird_network_resource.pocket-id
  to   = netbird_network_resource.service["id"]
}

# The int names resolve to the node address inside the cluster, so the routing peer
# reaches the ingress without a second DNS zone.
resource "netbird_network_resource" "int" {
  for_each = var.int_hosts

  network_id = data.netbird_network.sorbet.id
  name       = split(".", each.value)[0]
  address    = each.value
  groups     = [netbird_group.internal.id]
  enabled    = true
}
