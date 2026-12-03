This is the monorepo of a nix based homelab. 

# Layout

```
hosts/<host>/         per-machine configuration (sorbet, eclair, crossaint)
cluster/              everything rendered to Kubernetes YAML
  infrastructure/     cluster-wide: traefik, onepassword, forward auth, flux
  apps/               one directory per namespace: auth, music, monitoring
modules/
  flake/              flake-parts plumbing: systems, checks, formatting
  nixos/common/       NixOS modules for every host
  nixos/eclair/       NixOS modules only eclair runs
  nixos/pangolin/     the tunnel: newt on every host, the node on eclair
  host.nix            shared host baseline and the homelab options
pkgs/                 third-party software you package
apps/                 source for services and tools, colocated with their _package.nix and _module.nix
secrets/              sops-encrypted, kept central on purpose
docs/                 (planned) runbooks and decision records
```

The split answers one question: does the thing become a Kubernetes object or a NixOS unit? `cluster/` never feeds a
NixOS option, `modules/nixos/` never feeds kubenix.

All .nix files under apps/, hosts/, cluster/ and modules/ are auto-imported by import-tree as flake-parts modules
(following the dendritic pattern). Any path containing /_ is skipped — that is how a directory keeps helper files next
to its module without them being evaluated as flake-parts modules.

Service modules contribute to the flake via:

    flake.hostModules.* — applied to every host
    flake.nixosModules.* — applied to sorbet
    flake.eclairNixosModules.* — applied to eclair
    flake.crossaintNixosModules.* — applied to crossaint

Sorbet does not collect `flake.nixosModules` any more. Its node config is listed by hand in `hosts/sorbet/default.nix`,
and workloads belong in the Kubernetes cluster.

# Adding a host

A host is a pangolin site by default. `modules/host.nix` supplies the shared baseline and the `homelab` options.

1. `hosts/<host>/default.nix` — collect `self.hostModules` and the host namespace, like the existing hosts.
2. `hosts/<host>/configuration.nix` — set `stateVersion`, firewall ports, network and users. Set `homelab.rex.user`.
3. `hosts/<host>/hardware-configuration.nix` — from `nixos-generate-config`.
4. `secrets/<host>/newt.env` — newt credentials from the Pangolin Cloud dashboard (NEWT_ID, NEWT_SECRET).
5. `secrets/<host>/healthchecks` — dead-man's switch URL.

`newt` joins the host to the tunnel network. It reads its credentials from `newt.env` and connects to
`flake.constants.nodeControlPlane`. Set `homelab.pangolinSite.enable = false` for a host that must not join the tunnel
network.

# Architecture

Eclair is a VPS running a Pangolin Cloud remote node (Pangolin Node, Gerbil, Traefik) with its main purpose being a
proxy for external domains (`*.ext.kuipr.de`). It runs that node and the Beszel agent only: 1 vCPU, 1 GB RAM. Routes,
certificates and WireGuard config come from the cloud control plane, not from this repository. Sorbet is the main
homelab server. It runs NixOS and a single-node k3s cluster. Workloads run as Kubernetes objects, not as NixOS
services. Stuff that should only be accessible from inside the LAN (or through VPN) lives on the (`*.int.kuipr.de`)
subdomain.

# Kubernetes

`hosts/sorbet/_k3s.nix` enables k3s as a server. NixOS owns the node: users, network, secrets and the k3s bootstrap.
Everything else belongs in the cluster.

- Keep it simple. One manifest, one concern. Do not write an operator to avoid a YAML file.
- The server is small. Set `resources.requests` and a modest `resources.limits` on every workload.
- Reuse what k3s ships: Traefik ingress and the servicelb. Do not add a second ingress controller or CNI.
- Prefer the upstream Helm chart when the project ships one. The authors know their wiring better than we do.
- Add a chart through `kubernetes.helm.releases`, which runs `helm template` at build time. No HelmRelease, no helm-controller.
- Write plain YAML when no chart exists, or when the chart hides more than it provides.
- `checks.assertions` enforces the cluster invariants; it fails the build, not the cluster.
- Do not mirror a NixOS concern into the cluster, or run the same service in both places.
- Develop on the OrbStack machine, never on sorbet. `sorbet-dev` is the same node config with container hardware.
- `just deploy-dev` activates `sorbet-dev`. `just kubeconfig` writes `~/.kube/sorbet-dev.yaml`.
- `nix develop` provides kubectl, helm, flux, kustomize and k9s, with `KUBECONFIG` set to the dev cluster.

Workloads are Nix. A service contributes a kubenix module to `flake.k8sModules`. `nix build .#manifests-dev` (or
`.#manifests-prod`) renders that option into YAML, `just render` pushes it to the `rendered` branch, and Flux
reconciles `./<env>` from there. CI renders on every push to `main`, into `rendered`.

Each env evaluates the same modules. `cluster/env/_<env>.nix` is imported last and overrides what the apps set, the
same way the module system merges any two definitions. A plain value that collides fails the build; `lib.mkForce`
wins. `kubernetes.api.defaults` applies one rule to every object of a kind, so a dev cap is three lines.

`hosts/sorbet/_flux.nix` runs `flux-bootstrap.service` on the node. It installs Flux from the pinned nixpkgs version
and creates the `GitRepository` and root `Kustomization` once. After that Flux owns those objects, and the unit only
logs that Flux is already bootstrapped. Sorbet reads `./prod` and sorbet-dev reads `./dev`. The seed does not touch an
existing object, so moving a live cluster to another env needs one manual `kubectl patch` of the root Kustomization.

# Secrets

Secrets are encrypted with sops-nix using age keys. Files live under secrets/<host>/<service>.
Instead of normal sops this homelab relies on `opsops`, a 1Password sops wrapper. Opsops allows for the following:

```
A wrapper that integrates sops with 1Password

Usage: opsops [OPTIONS] <COMMAND>

Commands:
  list-config       Parse and display the .sops.yaml for this project
  generate-age-key  Generate an age key pair
  edit              Edit a file using sops with a key from 1password
  encrypt           Encrypt a file using sops
  decrypt           Decrypt a file using sops
  doctor            Troubleshoot your current config
  init              Initialize opsops
  read              Read an encrypted file and print its decrypted content to stdout
  target-keys       Set up encryption patterns for a file
  help              Print this message or the help of the given subcommand(s)

Options:
      --sops-file <SOPS_FILE>  Path to the .sops.yaml file
      --op-item <OP_ITEM>      1Password item reference (e.g. op://MyVault/MyItem/MyField)
  -h, --help                   Print help
  -V, --version                Print version
```


You should basically only ever use encypt/decrypt and read, for all other actions **delegate to the user**. Never read
the sops private keys directly from 1Password!

# Deployment

Every production host runs comin as a pull-based GitOps agent. comin polls `main` every 300 s, builds the new commit on
the host, and runs `switch-to-configuration switch`. There is no inbound deploy path, deploy key, or self-hosted
runner.

`sorbet-dev` is not a comin host. It lives on the OrbStack machine at 192.168.139.139 and is deployed by hand with
`just deploy-dev`, which runs `nixos-rebuild` inside the machine through `orb -m nixos`. The repo is mounted at the
same path in the machine, so no copy step is needed. `just kubeconfig` refreshes the cluster credentials afterwards.

A push to `main` is the deploy trigger for production. Before you push, run `nix fmt` and `nix flake check`.

To test one host before `main`: rebase the branch on `main` with `git rebase --gpg-sign main`, then push it to
`testing-<host>` (a force-push is fine, the branch is a pointer). comin on `<host>` then runs
`switch-to-configuration test`; the bootloader does not change. Only one testing branch per host is active. The last
push wins.

The ref is `testing-<host>`, not `testing/<host>`: git cannot hold `testing/sorbet` and `testing/sorbet/<feature>` at
the same time, and the collision is fatal rather than cosmetic. A fetch that meets both writes a directory where the
branch ref belongs, and every later fetch of that remote fails, including `main`.

Check status with `ssh <host> comin status`. Logs are in `journalctl -u comin`. State lives in `/var/lib/comin`.

# Dependencies

Renovate targets `main` directly. There is no staging branch. Container image and Helm chart bumps automerge once
`validate.yml` passes on the pull request.

The flake inputs are one group with `automerge: false` and an `automergeSchedule` of `* 4 * * *`. That PR merges at
most once a day, because every flake.lock merge rebuilds both hosts. A red flake PR stays open and retries on the
next day.

Chart bumps inside `kubernetes.helm.releases` are automatic. `cluster/**` is scanned by two regex managers in
`renovate.json`, one for an HTTP chart repo and one for an OCI chart. A version bump also needs a new `sha256`,
because kubenix hashes the unpacked chart directory. Renovate cannot derive that hash. The `chart hashes` workflow
runs `scripts/chart-hashes.sh` on the pull request, pushes the corrected hash and dispatches `validate.yml` for the
new commit. Run the same script by hand with `just chart-hashes`.

# Debugging

In case its useful for debugging you can use rex to connect to  the server after asking. 
Simply use your **rex** skill to connect to either remote host, drive panes, split etc.
Rex listens on `/run/rex/server.sock` only. Connect with `rex -S ssh://<host>/run/rex/server.sock`.
**WARNING**: All servers run the **fish** shell so be mindful!
 
# Committing

Create a branch before you work (`feat/<name>` or `fix/<name>`). For a change that must be tested on a host, rebase it
on `main` with `git rebase --gpg-sign main` and push it to `testing-<host>`, where `<host>` is `sorbet` or `eclair`.
comin rejects a testing commit that is not on top of `main` or is not signed.

Once the testing branch carries commits, open a draft pull request for the feature branch with the GitHub CLI
(`gh pr create --draft`). Keep it a draft until the host test passes, then mark it ready.

For a change that does not need a host test, use `feat/<name>` or `fix/<name>`. Use conventional commit messages. A
push to `main` deploys to both hosts. Merge with a merge commit or a squash merge. Do not use "Rebase and merge" unless
every commit is signed.


# Comments

Do not add comments by default. A comment is allowed only for a workaround, a non-obvious constraint (ordering, activation, external magic value), or a decision that looks like a mistake. One line, 100 characters maximum. Write why, never what.

Do not write file headers, section dividers, JSDoc blocks, history, or examples. The code and the commit message carry the rest.

# Documentation

Documentation lives in Obsidian. You can access it using the obsidian cli `obsidian` and all of the Docs live in `2 Resources/Homelab`.
Do not write outside of that directory, but you can and should link inline to related items. After adding major
feartures or rewrites, update the Documentation. The documentation should be as stable as possible i.e. not contain
information that changes frequently or is "brittle". Especially document quirks and steps that have to be done
imperatively. Writing style should be terse and technical. Do not use filler words, and such. Keep to the  ASD-STE100
Simplified Technical English standard!
