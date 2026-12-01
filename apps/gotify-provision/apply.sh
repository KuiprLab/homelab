#!/bin/sh
# Reconciles Gotify users, applications, icons and descriptions.
# A missing Gotify must not fail a deployment: the run exits 0 and the next one retries.

set -eu

base=$GOTIFY_BASE_URL
apps_json_desired=$GOTIFY_APPS_JSON
user_name=${GOTIFY_USER_NAME:-daniel}
token_dir=${TOKEN_DIR:-/tokens}
secret_name=${TOKEN_SECRET:-}

admin_pass=${GOTIFY_DEFAULTUSER_PASS:-}
if [ -z "$admin_pass" ]; then
  echo "no admin password in the environment" >&2
  exit 1
fi

# Apps are owned by a user, so create them as that user when its password is
# known and fall back to admin otherwise.
if [ -n "${GOTIFY_PROVISION_USER_PASS:-}" ]; then
  owner=$user_name
  owner_pass=$GOTIFY_PROVISION_USER_PASS
else
  owner=admin
  owner_pass=$admin_pass
fi

ready=false
i=0
while [ "$i" -lt 30 ]; do
  if curl -fsS --max-time 5 "$base/health" >/dev/null 2>&1; then
    ready=true
    break
  fi
  i=$((i + 1))
  sleep 2
done
if [ "$ready" != true ]; then
  echo "gotify not reachable at $base; retrying on the next run" >&2
  exit 0
fi

admin_api() {
  curl -fsS --max-time 15 -u "admin:$admin_pass" -H 'Content-Type: application/json' "$@"
}

owner_api() {
  curl -fsS --max-time 15 -u "$owner:$owner_pass" -H 'Content-Type: application/json' "$@"
}

# The owner row can appear through the OIDC login first, so an existing user is
# updated rather than skipped: the password has to match the one in the Secret.
if [ "$owner" = "$user_name" ]; then
  users=$(admin_api "$base/user" 2>/dev/null || true)
  if [ -z "$users" ]; then
    echo "could not list gotify users; retrying on the next run" >&2
    exit 0
  fi
  user_id=$(printf '%s' "$users" | jq -r --arg n "$user_name" '.[] | select(.name == $n) | .id' | head -n1)
  body=$(jq -n --arg n "$user_name" --arg p "$owner_pass" '{name: $n, pass: $p, admin: true}')
  if [ -z "$user_id" ]; then
    admin_api -X POST "$base/user" -d "$body" >/dev/null 2>&1 || true
  else
    admin_api -X POST "$base/user/$user_id" -d "$body" >/dev/null 2>&1 || true
  fi
fi

apps_json=$(owner_api "$base/application" 2>/dev/null || true)
if [ -z "$apps_json" ]; then
  echo "could not list gotify applications as $owner; retrying on the next run" >&2
  exit 0
fi

for app in $(printf '%s' "$apps_json_desired" | jq -r 'keys[]'); do
  token_file="$token_dir/$app.token"
  icon_ref=$(printf '%s' "$apps_json_desired" | jq -r --arg n "$app" '.[$n].icon // empty')
  description=$(printf '%s' "$apps_json_desired" | jq -r --arg n "$app" '.[$n].description // empty')
  id=$(printf '%s' "$apps_json" | jq -r --arg n "$app" '.[] | select(.name == $n) | .id' | head -n1)

  if [ -n "$id" ]; then
    # Keep name and description in step with the flake; the token stays untouched.
    owner_api -X PUT "$base/application/$id" \
      -d "$(jq -n --arg n "$app" --arg d "$description" '{name: $n, description: $d}')" >/dev/null 2>&1 || true
  fi

  if [ -n "$id" ] && [ -s "$token_file" ]; then
    echo "gotify app $app already provisioned"
  else
    token=""
    if [ -n "$id" ]; then
      token=$(owner_api -X PUT "$base/application/$id/security" \
        -d '{"regenerateToken":true}' 2>/dev/null |
        jq -r '.regenerateToken.token // empty' 2>/dev/null || true)
    else
      response=$(owner_api -X POST "$base/application" \
        -d "$(jq -n --arg n "$app" --arg d "$description" '{name: $n, description: $d}')" 2>/dev/null || true)
      token=$(printf '%s' "$response" | jq -r '.token // empty' 2>/dev/null || true)
      id=$(printf '%s' "$response" | jq -r '.id // empty' 2>/dev/null || true)
    fi

    if [ -z "$token" ]; then
      echo "could not provision gotify app $app" >&2
      continue
    fi

    (umask 077 && printf '%s' "$token" >"$token_file")
    echo "provisioned gotify app $app"

    if [ -n "$secret_name" ] && command -v kubectl >/dev/null 2>&1; then
      kubectl -n "${POD_NAMESPACE:-monitoring}" create secret generic "$secret_name" \
        --from-file="$app=$token_file" --dry-run=client -o yaml |
        kubectl -n "${POD_NAMESPACE:-monitoring}" apply -f - >/dev/null ||
        echo "could not write $app into Secret $secret_name" >&2
    fi
  fi

  if [ -n "$icon_ref" ] && [ -n "$id" ]; then
    case "$icon_ref" in
    http://* | https://*) icon_url=$icon_ref ;;
    *) icon_url="https://cdn.jsdelivr.net/gh/selfhst/icons@main/png/$icon_ref.png" ;;
    esac
    icon_file="$token_dir/$app.icon"
    hash_file="$token_dir/$app.icon.sha256"
    ref_file="$token_dir/$app.icon.ref"
    current_image=$(printf '%s' "$apps_json" | jq -r --arg n "$app" '.[] | select(.name == $n) | .image' | head -n1)

    # Compare what we would upload with what was uploaded last time, and treat an
    # empty image as no icon: a fresh app may report neither the default nor a path.
    if curl -fsSL --max-time 20 "$icon_url" -o "$icon_file"; then
      hash=$(sha256sum "$icon_file" | cut -d' ' -f1)
      if [ "$hash" = "$(cat "$hash_file" 2>/dev/null || true)" ] \
        && [ -n "$current_image" ] \
        && [ "$current_image" != "static/defaultapp.png" ]; then
        :
      elif curl -fsS --max-time 20 -u "$owner:$owner_pass" \
        -X POST "$base/application/$id/image" -F "file=@$icon_file;filename=icon.png" >/dev/null 2>&1; then
        printf '%s' "$hash" >"$hash_file"
        printf '%s' "$icon_ref" >"$ref_file"
        echo "uploaded icon for $app"
      else
        echo "could not upload icon for $app" >&2
      fi
    else
      echo "could not download icon $icon_ref for $app" >&2
    fi
  fi
done

# One Secret for every token. Applying per app would replace the whole data map
# each time and leave only the last key.
if [ -n "$secret_name" ] && command -v kubectl >/dev/null 2>&1; then
  tmp=$(mktemp -d)
  for f in "$token_dir"/*.token; do
    [ -e "$f" ] || continue
    cp "$f" "$tmp/$(basename "$f" .token)"
  done
  kubectl -n "${POD_NAMESPACE:-monitoring}" create secret generic "$secret_name" \
    --from-file="$tmp" --dry-run=client -o yaml |
    kubectl -n "${POD_NAMESPACE:-monitoring}" apply -f - >/dev/null ||
    echo "could not write the tokens into Secret $secret_name" >&2
  rm -rf "$tmp"
fi

echo "reconcile finished"
