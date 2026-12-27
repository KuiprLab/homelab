#!/usr/bin/env bash

set -euo pipefail

: "${NB_PAT:?}"
: "${NB_MANAGEMENT_URL:?}"

api="${NB_MANAGEMENT_URL}/api"
node_name="home"
node_description="Route all traffic through the home LAN"
policy_name="home exit"
group_name="vpn-users"
peer_prefix="networkrouter-sorbet-"

auth=(-H "Authorization: Token ${NB_PAT}")
json=(-H "Content-Type: application/json")

fail() {
  echo "netbird-reconcile: $*" >&2
  exit 1
}

accounts=$(curl -fsS --max-time 20 --retry 2 "${auth[@]}" "${api}/accounts")
if [[ "$(jq -r '
  .[0].settings |
  .peer_login_expiration_enabled == false
  and .peer_login_expiration == 15552000
  and .peer_inactivity_expiration_enabled == false
' <<<"${accounts}")" != "true" ]]; then
  # 180 days is the server maximum if login expiration is turned back on.
  body=$(
    jq '
      .[0] |
      {
        settings: (.settings |
          .peer_login_expiration_enabled = false |
          .peer_login_expiration = 15552000 |
          .peer_inactivity_expiration_enabled = false)
      }
    ' <<<"${accounts}"
  )
  account_id=$(jq -r '.[0].id' <<<"${accounts}")
  curl -fsS --max-time 20 "${auth[@]}" "${json[@]}" -X PUT -d "${body}" "${api}/accounts/${account_id}" >/dev/null
fi

vpn_id=$(
  curl -fsS --max-time 20 --retry 2 "${auth[@]}" "${api}/groups" |
    jq -r --arg name "${group_name}" 'map(select(.name == $name)) | .[0].id // empty'
)
[[ -n "${vpn_id}" ]] || fail "group ${group_name} not found"

peer_id=$(
  curl -fsS --max-time 20 --retry 2 "${auth[@]}" "${api}/peers" |
    jq -r --arg prefix "${peer_prefix}" '
      map(select(.name | startswith($prefix))) | sort_by(.connected | not) | .[0].id // empty
    '
)
[[ -n "${peer_id}" ]] || fail "no peer named ${peer_prefix}*"

node_body=$(
  jq -n \
    --arg name "${node_name}" \
    --arg description "${node_description}" \
    --arg peer_id "${peer_id}" '
      {
        name: $name,
        description: $description,
        enabled: true,
        auto_apply: true,
        peers: [{peer_id: $peer_id, metric: 100, enabled: true}]
      }
    '
)

nodes=$(curl -fsS --max-time 20 --retry 2 "${auth[@]}" "${api}/exit-nodes")
node_id=$(jq -r --arg name "${node_name}" 'map(select(.name == $name)) | .[0].id // empty' <<<"${nodes}")
if [[ -z "${node_id}" ]]; then
  node_id=$(curl -fsS --max-time 20 "${auth[@]}" "${json[@]}" -X POST -d "${node_body}" "${api}/exit-nodes" | jq -r '.id')
  [[ -n "${node_id}" ]] || fail "exit node ${node_name} was not created"
else
  desired=$(jq -c . <<<"${node_body}")
  current=$(
    jq -c --arg id "${node_id}" '
      map(select(.id == $id)) | .[0] |
      {
        name,
        description: (.description // ""),
        enabled,
        auto_apply,
        peers: [.peers[] | {peer_id, metric, enabled}]
      }
    ' <<<"${nodes}"
  )
  if [[ "${current}" != "${desired}" ]]; then
    curl -fsS --max-time 20 "${auth[@]}" "${json[@]}" -X PUT -d "${node_body}" "${api}/exit-nodes/${node_id}" >/dev/null
  fi
fi

policies=$(curl -fsS --max-time 20 --retry 2 "${auth[@]}" "${api}/policies")
policy_id=$(jq -r --arg name "${policy_name}" 'map(select(.name == $name)) | .[0].id // empty' <<<"${policies}")
rule_id=""
if [[ -n "${policy_id}" ]]; then
  rule_id=$(jq -r --arg id "${policy_id}" 'map(select(.id == $id)) | .[0].rules[0].id // empty' <<<"${policies}")
fi

policy_body=$(
  jq -n \
    --arg name "${policy_name}" \
    --arg source "${vpn_id}" \
    --arg destination "${node_id}" \
    --arg rule_id "${rule_id}" '
      {
        name: $name,
        description: "",
        enabled: true,
        rules: [
          {
            name: "all",
            description: "",
            enabled: true,
            action: "accept",
            bidirectional: false,
            protocol: "all",
            sources: [$source],
            destinationResource: {id: $destination, type: "exit_node"}
          }
          + (if $rule_id == "" then {} else {id: $rule_id} end)
        ]
      }
    '
)

if [[ -z "${policy_id}" ]]; then
  curl -fsS --max-time 20 "${auth[@]}" "${json[@]}" -X POST -d "${policy_body}" "${api}/policies" >/dev/null
else
  desired=$(
    jq -n -c \
      --arg name "${policy_name}" \
      --arg source "${vpn_id}" \
      --arg destination "${node_id}" '
        {
          name: $name,
          enabled: true,
          source: [$source],
          destination: {id: $destination, type: "exit_node"},
          action: "accept",
          protocol: "all",
          bidirectional: false
        }
      '
  )
  current=$(
    jq -c --arg id "${policy_id}" '
      map(select(.id == $id)) | .[0] |
      {
        name,
        enabled,
        source: (.rules[0].sources // [] | map(.id)),
        destination: (.rules[0].destinationResource | {id, type}),
        action: .rules[0].action,
        protocol: .rules[0].protocol,
        bidirectional: .rules[0].bidirectional
      }
    ' <<<"${policies}"
  )
  if [[ "${current}" != "${desired}" ]]; then
    curl -fsS --max-time 20 "${auth[@]}" "${json[@]}" -X PUT -d "${policy_body}" "${api}/policies/${policy_id}" >/dev/null
  fi
fi
