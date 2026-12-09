# A peer on eclair for gatus. It joins vpn-users, so the vpn-internal policy lets it
# reach the int resources. No other container on eclair can.
resource "netbird_setup_key" "monitor" {
  name           = "eclair-monitor"
  type           = "reusable"
  expiry_seconds = 0
  auto_groups    = [netbird_group.vpn.id]
  ephemeral      = false
  revoked        = false
  usage_limit    = 0
}

# Reusable, so a wiped peer state can register again. The key stays on the host and
# never enters git, the same way the management token does not.
resource "terraform_data" "monitor_env" {
  triggers_replace = [netbird_setup_key.monitor.key]

  provisioner "local-exec" {
    command = "umask 077 && printf 'NB_SETUP_KEY=%s\n' \"$KEY\" > /var/lib/netbird-monitor/env"
    environment = {
      KEY = netbird_setup_key.monitor.key
    }
  }
}
