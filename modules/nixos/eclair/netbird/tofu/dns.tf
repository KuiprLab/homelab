# The operator creates the records, but the zone must exist before its router reconciles.
data "netbird_group" "all" {
  name = "All"
}

resource "netbird_dns_zone" "cluster" {
  name                 = "k8s"
  domain               = var.zone
  enabled              = true
  enable_search_domain = false
  distribution_groups  = [data.netbird_group.all.id]
}
