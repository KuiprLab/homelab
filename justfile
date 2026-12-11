devHost := "192.168.139.139"
devMachine := "nixos"
envs := "dev prod"

[private]
default:
    just --list

[group('kubernetes')]
render targets=envs:
    #!/usr/bin/env bash
    set -euo pipefail
    for env in {{targets}}; do ./scripts/render.sh "$env"; done

[group('misc')]
random-string:
    @cat /dev/urandom | LC_ALL=C tr -dc 'a-zA-Z0-9' | fold -w 50 | head -n 1

# Install NixOS on a blank machine with nixos-anywhere. Wipes the target disk.
[group('system')]
install host:
    #!/usr/bin/env bash
    set -euxo pipefail
    ./scripts/guard.sh "{{host}}" "install NixOS on"
    read -s -p "Enter SSH password for {{host}}: " SSHPASS
    echo
    export SSHPASS
    caches=$(nix-instantiate --eval --strict --json modules/flake/_caches.nix)
    substituters=$(jq -r '.substituters | join(" ")' <<<"$caches")
    public_keys=$(jq -r '.trustedPublicKeys | join(" ")' <<<"$caches")
    nix run github:nix-community/nixos-anywhere -- --flake .#{{host}} \
      --env-password \
      --option substituters "$substituters" \
      --option extra-substituters 'https://install.determinate.systems' \
      --option trusted-substituters "$substituters" \
      --option trusted-public-keys "$public_keys" \
      --option extra-trusted-public-keys cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM= \
      --target-host root@{{host}}

# Activate the sorbet config on the OrbStack machine (nix runs inside the machine)
[group('dev')]
deploy-dev:
    #!/usr/bin/env bash
    set -eu
    ./scripts/guard.sh "{{devHost}}" "deploy to"
    exec orb -m {{devMachine}} sudo nixos-rebuild switch --flake "{{justfile_directory()}}#sorbet-dev"

# Write the dev cluster kubeconfig to ~/.kube/sorbet-dev.yaml and refresh its 1Password item
[group('kubernetes')]
kubeconfig:
    #!/usr/bin/env bash
    set -euo pipefail
    dest="$HOME/.kube/sorbet-dev.yaml"
    tmp=$(mktemp)
    trap 'rm -f "$tmp"' EXIT
    mkdir -p "$HOME/.kube"
    orb -m {{devMachine}} -u root cat /etc/rancher/k3s/k3s.yaml > "$tmp"

    view() { kubectl --kubeconfig "$tmp" config view --raw -o jsonpath="$1"; }
    ca=$(view '{.clusters[0].cluster.certificate-authority-data}')
    cert=$(view '{.users[0].user.client-certificate-data}' | base64 --decode)
    key=$(view '{.users[0].user.client-key-data}' | base64 --decode)

    # k3s mints a new admin certificate on every reinstall, so the vault copy follows the cluster.
    op item edit kube-sorbet-dev "certificate[text]=$cert" "key[text]=$key" >/dev/null

    cat > "$dest" <<EOF
    apiVersion: v1
    kind: Config
    clusters:
    - cluster:
        certificate-authority-data: $ca
        server: https://{{devHost}}:6443
      name: sorbet-dev
    contexts:
    - context:
        cluster: sorbet-dev
        user: sorbet-dev
      name: sorbet-dev
    current-context: sorbet-dev
    users:
    - name: sorbet-dev
      user:
        exec:
          apiVersion: client.authentication.k8s.io/v1
          interactiveMode: IfAvailable
          command: {{justfile_directory()}}/scripts/credential.sh
          env:
          - name: KUBE_CRED_ITEM
            value: op://Homelab/kube-sorbet-dev
    EOF
    chmod 600 "$dest"
    echo "$dest"


# Every Helm chart the cluster renders, with the version it pins
[group('kubernetes')]
charts:
    #!/usr/bin/env bash
    set -euo pipefail
    file=$(nix build .#charts --no-link --print-out-paths)
    jq -r '["RELEASE","CHART","NAMESPACE"], (.[] | [.release, .chart, .namespace]) | @tsv' "$file" | column -t -s $'\t'

# Rewrite the pinned sha256 of every Helm chart in cluster/ (chart-hashes.yml runs this in CI)
[group('kubernetes')]
chart-hashes:
    ./scripts/chart-hashes.sh

# Diff the manifests this tree renders against what Flux last applied
[group('kubernetes')]
diff targets=envs:
    #!/usr/bin/env bash
    set -euo pipefail

    flatten() {
      local root=$1
      (cd "$root" && find . -name app.yaml | sort | while read -r f; do
        printf '==> %s <==\n' "$f"
        cat "$f"
      done)
    }

    git fetch --quiet origin rendered 2>/dev/null || true

    for env in {{targets}}; do
      src=$(nix build .#manifests-"$env" --no-link --print-out-paths)
      tmp=$(mktemp -d)

      if ! git cat-file -e "FETCH_HEAD:$env" 2>/dev/null; then
        echo "no $env tree on the rendered branch yet" >&2
        exit 1
      fi
      git archive FETCH_HEAD "$env" | tar -x -C "$tmp"

      flatten "$tmp/$env" > "$tmp/applied.txt"
      flatten "$src" > "$tmp/tree.txt"

      if diff -q "$tmp/applied.txt" "$tmp/tree.txt" >/dev/null; then
        echo "$env: working tree matches what Flux applied"
      else
        diff -u --label "applied/$env" --label "working-tree-$env" \
          "$tmp/applied.txt" "$tmp/tree.txt" || true
      fi

      rm -rf "$tmp"
    done



# Trigger a comin deployment on one host (sorbet, eclair or crossaint)
[group('comin')]
deploy host:
    #!/usr/bin/env bash
    set -eu
    user=$(./scripts/login-user.sh "{{host}}")
    if [[ $user == root ]]; then
      exec ssh "$user@{{host}}" comin fetch
    fi
    exec ssh "$user@{{host}}" sudo comin fetch

# Activate the local working tree on one host, bypassing comin (mode: test|switch)
[group('system')]
deploy-local host mode="test":
    #!/usr/bin/env bash
    set -eu
    if [[ "{{mode}}" != "test" ]]; then
      ./scripts/guard.sh "{{host}}" "switch"
    fi
    user=$(./scripts/login-user.sh "{{host}}")
    exec nix run nixpkgs#nixos-rebuild -- {{mode}} \
      --flake .#{{host}} \
      --build-host root@sorbet \
      --target-host "$user@{{host}}" \
      --elevate=sudo

[group('comin')]
deploy-status host="":
    #!/usr/bin/env bash
    set -eu
    show() {
        local user
        user=$(./scripts/login-user.sh "$1")
        if [[ $user == root ]]; then
            ssh "$user@$1" comin status
        else
            ssh "$user@$1" sudo comin status
        fi
    }
    if [[ -z "{{host}}" ]]; then
        show sorbet
        echo ------------------
        show eclair
    else
        show "{{host}}"
    fi


# Push config to the testing branch of one host
[group('comin')]
test host="sorbet":
    #!/usr/bin/env bash
    set -eu
    git fetch origin main
    git rebase --gpg-sign origin/main     # comin rejects unsigned commits
    git push origin HEAD:testing-{{host}} --force


[group('misc')]
get-one-time-token user:
    @kubectl -n auth exec deploy/pocket-id -- /app/pocket-id one-time-access-token {{user}}

[group('misc')]
get-gotify-token app:
    @kubectl -n monitoring get secret gotify-app-tokens -o jsonpath='{.data.{{app}}}' |base64 -d

# Format all Nix files
[group('misc')]
[private]
fmt:
    nix fmt .

# Run flake checks
[group('misc')]
check: fmt
    nix flake check --all-systems


# Write the sops age key to a host; overwrites it, so old secrets stop decrypting.
[group('system')]
upload-secrets host:
    #!/usr/bin/env bash
    set -eu
    ./scripts/guard.sh "{{host}}" "replace the sops age key on"
    exec ./scripts/upload-secrets.sh "{{host}}"


[group('misc')]
update-inputs:
    @NIX_CONFIG="access-tokens = github.com=$(gh auth token)" nix flake update

# Run OpenTofu against the NetBird account. The config and state live on eclair.
[group('netbird')]
tofu action="plan" host="eclair":
    ssh {{host}} sudo netbird-tofu {{action}}

# Forward the CrowdSec web UI. Visit http://127.0.0.1:3000.
[group('netbird')]
crowdsec host="eclair":
    ssh -N -L 3000:127.0.0.1:3000 {{host}}
