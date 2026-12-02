#!/usr/bin/env bash

set -e

host="${1:?usage: upload-secrets.sh <host>}"
user=$(./scripts/login-user.sh "$host")

write="install -D -m 0400 /dev/stdin /var/lib/sops/age-key.txt"
if [[ $user != root ]]; then
  write="sudo $write"
fi

# stdin, never argv (/proc and remote shell history); do not add StrictHostKeyChecking=no.
op read "$(nix run nixpkgs#yq -- -r '.onepassworditem' .sops.yaml)" |
  ssh "$user@$host" "$write"
