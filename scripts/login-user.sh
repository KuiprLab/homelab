#!/usr/bin/env bash
# Print the ssh login user for a host. Root ssh stays open on sorbet only.

set -euo pipefail

host="${1:?usage: login-user.sh <host>}"

case "$host" in
eclair*) echo daniel ;;
*) echo root ;;
esac
