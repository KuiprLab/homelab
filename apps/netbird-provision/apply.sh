#!/bin/sh
# Reconciles the two NetBird objects the operator has no CRD for: the custom DNS
# zone and the Pocket ID identity provider. Every run ends with the same remote
# state, so the CronJob can repeat it.

set -eu

api=${NETBIRD_API_URL:?}
zone=${NETBIRD_ZONE:?}
issuer=${NETBIRD_IDP_ISSUER:?}
idp_name=${NETBIRD_IDP_NAME:-Pocket ID}
pat_file=${NETBIRD_PAT_FILE:-/secrets/pat/NB_API_KEY}
secret_namespace=${POCKETID_SECRET_NAMESPACE:-auth}
secret_name=${POCKETID_SECRET_NAME:-netbird-oidc-credentials}
lan=${NETBIRD_LAN_ADDRESS:-192.168.0.85/32}
router_namespace=${NETBIRD_ROUTER_NAMESPACE:-netbird}
router_name=${NETBIRD_ROUTER_NAME:-sorbet}

pat=$(cat "$pat_file")

# The API explains a rejection in the body, so surface it instead of curl's code.
call() { # method path [body]
  method=$1
  path=$2
  body=${3:-}
  out=$(mktemp)
  if [ -n "$body" ]; then
    code=$(curl -sS -o "$out" -w '%{http_code}' -X "$method" -H "Authorization: Bearer $pat" \
      -H 'Content-Type: application/json' -d "$body" "$api$path")
  else
    code=$(curl -sS -o "$out" -w '%{http_code}' -X "$method" -H "Authorization: Bearer $pat" "$api$path")
  fi
  code=${code:-000}
  if [ "$code" -ge 400 ]; then
    echo "$method $path -> $code: $(cat "$out")" >&2
    rm -f "$out"
    exit 1
  fi
  cat "$out"
  rm -f "$out"
}

# The pocket-id operator writes the client secret after it reconciles the CR.
i=0
while ! kubectl -n "$secret_namespace" get secret "$secret_name" >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -gt 30 ]; then
    echo "Secret $secret_namespace/$secret_name never appeared" >&2
    exit 1
  fi
  sleep 5
done

read_secret() {
  kubectl -n "$secret_namespace" get secret "$secret_name" -o "jsonpath={.data.$1}" | base64 -d
}

client_id=$(read_secret client_id)
client_secret=$(read_secret client_secret)

all_group=$(call GET /api/groups | jq -r '.[] | select(.name == "All") | .id')
if [ -z "$all_group" ]; then
  echo "no NetBird group named All" >&2
  exit 1
fi

# ZoneRequest requires a distribution group, so it comes after the lookup.
zone_body=$(jq -nc --arg d "$zone" --arg g "$all_group" \
  '{name: $d, domain: $d, enabled: true, enable_search_domain: false, distribution_groups: [$g]}')
zone_id=$(call GET /api/dns/zones | jq -r --arg d "$zone" '.[] | select(.domain == $d) | .id')
if [ -z "$zone_id" ]; then
  echo "creating zone $zone"
  call POST /api/dns/zones "$zone_body" >/dev/null
else
  echo "updating zone $zone"
  call PUT "/api/dns/zones/$zone_id" "$zone_body" >/dev/null
fi

# The management server fetches the issuer's discovery document itself, so the
# issuer must be reachable from eclair. Skip until it is, or the route below
# would never run.
if curl -sS -f -o /dev/null --max-time 10 "$issuer/.well-known/openid-configuration"; then
  idp_body=$(jq -nc --arg i "$issuer" --arg n "$idp_name" --arg c "$client_id" --arg s "$client_secret" \
    '{type: "pocketid", name: $n, issuer: $i, client_id: $c, client_secret: $s}')
  idp_id=$(call GET /api/identity-providers | jq -r --arg i "$issuer" '.[] | select(.issuer == $i) | .id')
  if [ -z "$idp_id" ]; then
    echo "creating identity provider $idp_name"
    call POST /api/identity-providers "$idp_body" >/dev/null
  else
    echo "updating identity provider $idp_name"
    call PUT "/api/identity-providers/$idp_id" "$idp_body" >/dev/null
  fi
else
  echo "issuer $issuer is not reachable from here, leaving the identity provider alone" >&2
fi

# The routing peer only forwards addresses that exist as resources in its network.
i=0
network_id=""
while [ -z "$network_id" ]; do
  network_id=$(kubectl -n "$router_namespace" get networkrouters.netbird.io "$router_name" \
    -o jsonpath='{.status.networkID}' 2>/dev/null || true)
  [ -n "$network_id" ] && break
  i=$((i + 1))
  if [ "$i" -gt 30 ]; then
    echo "NetworkRouter $router_namespace/$router_name never got a network ID" >&2
    exit 1
  fi
  sleep 10
done

lan_body=$(jq -nc --arg a "$lan" --arg g "$all_group" \
  '{name: "lan", description: "Homelab LAN", address: $a, enabled: true, groups: [$g]}')
lan_id=$(call GET "/api/networks/$network_id/resources" |
  jq -r --arg a "$lan" '.[] | select((.address | sub("/32$"; "")) == ($a | sub("/32$"; ""))) | .id')
if [ -z "$lan_id" ]; then
  echo "creating network resource $lan"
  call POST "/api/networks/$network_id/resources" "$lan_body" >/dev/null
else
  echo "updating network resource $lan"
  call PUT "/api/networks/$network_id/resources/$lan_id" "$lan_body" >/dev/null
fi

echo "reconcile finished"
