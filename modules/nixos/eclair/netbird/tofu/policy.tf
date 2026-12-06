# The account starts with one accept rule for All to All. This rule is the replacement
# for the int names; disable the default rule once the phone reaches them.
resource "netbird_policy" "vpn-internal" {
  name = "vpn to internal"

  rule {
    name          = "https"
    action        = "accept"
    bidirectional = false
    protocol      = "tcp"
    ports         = ["443"]
    sources       = [netbird_group.vpn.id]
    destinations  = [netbird_group.internal.id]
  }
}
