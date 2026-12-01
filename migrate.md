# Migrate from the podman repository

Move the state of `KuiprLab/homelab` into this repository without losing data. Only sorbet migrates. Eclair keeps
Pangolin. Read `TODO.md` first: it holds the cutover order and the `/persist` copy, and this file does not repeat them.

Sorbet runs podman today. It runs no k3s, no Flux and no claim. Every step below happens on that one machine, in one
pass: back up, cut over, restore into the cluster that the cutover itself creates.

The rule: old podman named volumes become Kubernetes claims. Old host directories keep their path, but they must move
under `/persist` so the reboot that makes `/` ephemeral does not remove them.

## Restore policy

Content survives. Sessions, local logins and derived state do not.

Start fresh, do not copy:

- Pocket ID: the operator creates users, groups and OIDC clients.
- Gotify and iGotify: the provisioner creates applications and tokens.
- Beszel: agents register again.
- Traefik: certificates reissue.

Restore:

- Home Assistant: configuration, database, automations and `.storage`. Re-login is acceptable.
- Paperless: data directory, media and consume directory.
- UniFi: the controller backup file.
- Music: library, Aurral, Koito, Multi-scrobbler, Slskd, Subtidal and Tidarr.

## 1. Inventory

### 1.1 Podman volume becomes a claim

| app | old source | new target | mount | size |
| --- | --- | --- | --- | --- |
| Pocket ID | volume `pocketid_data` | PVC `pocket-id-data` in `auth` | `/app/data` | 1Gi |
| Gotify | `/var/lib/gotify` | PVC `gotify-data` in `monitoring` | `/app/data` | 1Gi |
| iGotify | `/var/lib/igotify` | PVC `igotify-data` in `monitoring` | `/app/data` | 1Gi |
| Beszel hub | `/var/lib/beszel` | PVC `beszel-hub-data` in `monitoring` | `/beszel_data` | 2Gi |
| Home Assistant | volume `home-assistant` | PVC `homeassistant-config` in `homeassistant` | `/config` | 5Gi |
| Traefik | volume `sorbet-traefik-acme` | PVC `traefik-acme` in `traefik` | `/data` | 1Gi |
| UniFi OS | volumes `unifi-os-server--*` | claims below | see 4.5 | 18Gi |

The Pocket ID, Gotify, iGotify and Beszel rows stay empty. The restore policy starts them fresh.

UniFi also carries `data-unifi-rabbitmq-0` (1Gi) and `unifi-postgres-data` (2Gi). Neither needs a file copy: the
controller fills them from its own backup file.

Skip `sorbet-traefik-acme` unless you want the old certificates. Traefik re-issues through Bunny DNS-01 on the first
request.

### 1.2 Host path keeps its path

The path is identical in both setups. Copy the directory into `/persist`, then verify.

| app | path |
| --- | --- |
| koito | `/var/lib/koito` |
| multi-scrobbler | `/var/lib/multi-scrobbler` |
| slskd | `/var/lib/slskd`, `/home/daniel/slskd-downloads` |
| subtidal | `/var/lib/subtidal` |
| paperless | `/var/lib/paperless` |
| aurral | `/media/data/aurral/config` |
| tidarr | `/media/data/tidarr` |
| beszel agent | `/var/lib/beszel-agent` |
| gotify provisioner | `/var/lib/gotify-provision` |

`/media/data` is its own disk. It survives the cutover untouched. Only the root filesystem goes away.

### 1.3 On the node, not in the cluster

| owner | path |
| --- | --- |
| Technitium | `/var/lib/technitium-dns-server`, `/var/lib/technitium-converge` |
| comin | `/var/lib/comin` |
| rex | `/var/lib/rex` |
| sops | `/var/lib/sops/age-key.txt` |
| system | `/etc/machine-id`, `/etc/ssh/ssh_host_*` |
| system | `/var/lib/nixos`, `/var/lib/private`, `/var/log/journal` |

These all reach `/persist` through `hosts/sorbet/_impermanence.nix`. The copy commands are in `TODO.md`.

Nothing here needs a backup today: the same disk keeps the copy. Read it as a list to verify after the cutover.

k3s has no state to migrate. It writes `/etc/rancher` and `/var/lib/{cni,kubelet,rancher}` at the first boot of the
new configuration. From then on that directory holds the cluster, and k8up does not cover it.

### 1.4 Do not copy

| app | why |
| --- | --- |
| navidrome | dropped. Aurral serves the Subsonic API |
| lldap | replaced by Pocket ID |
| upsnap | Home Assistant sends the magic packets |
| `/media/data/ollama` | models pull again |
| `/media/data/music` | own disk, no need to move |
| podman images and containers | rebuilt from this repository |

## 2. Back up before the cutover

### 2.1 Stop every writer

```sh
sudo systemctl stop 'podman-*' comin
```

A plain copy is safe after this. Do not copy a running SQLite database without the next step.

### 2.2 Copy the small state

```sh
stage=/media/data/migrate/$(date +%Y-%m-%d)
sudo mkdir -p "$stage"

for d in var/lib/gotify var/lib/igotify var/lib/beszel var/lib/beszel-agent var/lib/koito \
         var/lib/multi-scrobbler var/lib/slskd var/lib/subtidal var/lib/paperless \
         var/lib/gotify-provision media/data/aurral media/data/tidarr; do
  sudo mkdir -p "$stage/$(dirname "$d")"
  sudo rsync -aHAX "/$d/" "$stage/$d/"
done

sudo rsync -aHAX /home/daniel/slskd-downloads/ "$stage/home/daniel/slskd-downloads/"
```

### 2.3 Copy the podman volumes

Podman keeps a named volume at `/var/lib/containers/storage/volumes/<name>/_data`.

```sh
for v in pocketid_data home-assistant sorbet-traefik-acme; do
  sudo tar -C "/var/lib/containers/storage/volumes/$v/_data" -czf "$stage/$v.tar.gz" .
done
```

### 2.4 UniFi OS

The old image (`ghcr.io/lemker/unifi-os-server`) and the new chart (UniFi OS 5.1.42 with PostgreSQL) are different
packagings. Do not copy MongoDB files across them.

Export a controller backup from the old UI: Settings, System, Backups, Download. Store it with the rest:

```sh
sudo cp /media/data/migrate/*.unf "$stage/" 2>/dev/null || true
sudo tar -C /var/lib/containers/storage/volumes/unifi-os-server--var-lib-unifi/_data -czf "$stage/unifi-raw.tar.gz" .
```

Keep the raw volume as a fallback. The `.unf` file is the supported path.

### 2.5 Offsite copy

The Backblaze bucket holds 10 GB. Take only the databases and the configuration:

```sh
sudo restic -r b2:kuipr-restic backup --tag migrate "$stage"
```

The music library, the models and the document store stay on the HDD.

## 3. Cut over

Follow `TODO.md`: copy `/persist`, delete the originals the mount script refuses to replace, switch to the new
configuration, reboot.

The first boot is the first k3s start on sorbet. k3s comes up, the Flux bootstrap unit creates its own objects, and
Flux applies `./prod` from the `rendered` branch. The pods start with empty storage. That is expected. Section 4 puts
the data in.

## 4. Restore

### 4.1 Stop the first wave

Flux applied everything on the first boot and the apps started on empty volumes. Halt the reconciler, then take the
workloads down, so nothing writes a fresh database on top of the restore.

```sh
flux suspend kustomization flux-system

for ns in auth monitoring homeassistant unifi; do
  kubectl -n "$ns" scale deploy,statefulset --all --replicas=0
done
```

Leave the CronJobs alone. `flux resume` in 4.6 puts every replica count back.

### 4.2 Check the claims

Flux applied the render before you suspended it, so the claims exist.

```sh
kubectl get pvc -A
```

Expect the 15 claims from section 1. Only when you suspended Flux before its first apply do you need to create them
from the render:

```sh
src=$(nix build .#manifests-prod --no-link --print-out-paths)
for f in "$src"/*/app.yaml; do
  yq 'select(.kind == "PersistentVolumeClaim")' "$f"
done | kubectl apply -f -
```

### 4.3 Restore one claim

The helper pod mounts the claim and unpacks a tarball from stdin. One claim at a time. Staged directories need a
tarball first:

```sh
tar -C /media/data/migrate/<date>/var/lib/gotify -czf /tmp/gotify.tgz .
```

```sh
ns=monitoring claim=gotify-data
kubectl -n "$ns" run restore --rm -i --restart=Never --image=docker.io/library/busybox:1.37 \
  --overrides="{\"spec\":{\"containers\":[{\"name\":\"restore\",\"image\":\"docker.io/library/busybox:1.37\",\"stdin\":true,\"command\":[\"tar\",\"xzf\",\"-\",\"-C\",\"/data\"],\"volumeMounts\":[{\"name\":\"data\",\"mountPath\":\"/data\"}]}],\"volumes\":[{\"name\":\"data\",\"persistentVolumeClaim\":{\"claimName\":\"$claim\"}}]}}" \
  < /tmp/gotify.tgz
```

| tarball | claim | namespace |
| --- | --- | --- |
| `pocketid_data.tar.gz` | `pocket-id-data` | `auth` |
| `gotify.tgz` from staged `var/lib/gotify` | `gotify-data` | `monitoring` |
| `igotify.tgz` from staged `var/lib/igotify` | `igotify-data` | `monitoring` |
| `beszel.tgz` from staged `var/lib/beszel` | `beszel-hub-data` | `monitoring` |
| `home-assistant.tar.gz` | `homeassistant-config` | `homeassistant` |
| `sorbet-traefik-acme.tar.gz` | `traefik-acme` | `traefik` |

### 4.4 Ownership

The apps run as fixed users. A claim restored as root makes the app fail on its first write.

| app | uid:gid |
| --- | --- |
| gotify | `65532:65532` |
| igotify | `65532:65532` |
| pocket-id | `65532:65532` |
| beszel hub | `65532:65532` |
| homeassistant | runs as root, nothing to fix |
| paperless | `315:315` (hostPath, copy in 2.2) |

Run the helper pod again with the right owner when the app logs a permission error:

```sh
kubectl -n monitoring run chown --rm -i --restart=Never --image=docker.io/library/busybox:1.37 \
  --overrides='{"spec":{"securityContext":{"runAsUser":0},"containers":[{"name":"chown","image":"docker.io/library/busybox:1.37","command":["chown","-R","65532:65532","/data"],"volumeMounts":[{"name":"data","mountPath":"/data"}]}],"volumes":[{"name":"data","persistentVolumeClaim":{"claimName":"gotify-data"}}]}}'
```

### 4.5 UniFi claims

UniFi needs no file restore. The chart's `volumeClaimTemplates` produced the claims at the first boot, and the `.unf`
file from 2.4 rebuilds the controller.

Only when you suspended Flux before its first apply does no render produce these claims. Then create them by hand: the
StatefulSet adopts a claim that already exists under the expected name.

| claim | size |
| --- | --- |
| `persistent-monolith-0` | 1Gi |
| `data-monolith-0` | 5Gi |
| `srv-monolith-0` | 1Gi |
| `unifi-monolith-0` | 5Gi |
| `log-monolith-0` | 1Gi |
| `mongodb-monolith-0` | 5Gi |

The rabbitmq StatefulSet creates `data-unifi-rabbitmq-0` on its own. A fresh queue is correct there.

`unifi-postgres-data` is a plain PVC from the render, so Flux made it too. The controller fills it during the backup
restore in 4.6.

```sh
for pair in persistent:1Gi data:5Gi srv:1Gi unifi:5Gi log:1Gi mongodb:5Gi; do
  name=${pair%%:*} size=${pair##*:}
  kubectl -n unifi apply -f - <<EOF
  apiVersion: v1
  kind: PersistentVolumeClaim
  metadata:
    name: $name-monolith-0
    namespace: unifi
    labels:
      app.kubernetes.io/name: unifi-os
  spec:
    accessModes: [ReadWriteOnce]
    storageClassName: local-path
    resources:
      requests:
        storage: $size
  EOF
done
```

### 4.6 Resume and restore UniFi last

```sh
flux resume kustomization flux-system
flux reconcile kustomization flux-system --with-source
kubectl -n unifi rollout status statefulset/monolith --timeout=15m
```

Then open the controller and restore the `.unf` file from 2.4. Devices point at `192.168.0.85` and port 8080, which the
chart keeps through `uosSystemIP` and the inform service, so they re-adopt without a factory reset.

### 4.7 Gotify tokens

If the Gotify database was restored, the app tokens stay valid and every consumer keeps working. If you skip the
restore, Gotify starts empty, the provisioner mints fresh tokens, and kwatch, comin and tidarr need one restart to read
the new Secret. Check Secret `gotify-app-tokens` for the key set before you assume either case.

### 4.8 Verify

```sh
kubectl get pods -A | grep -v -E 'Running|Completed'
flux get kustomization flux-system
```

| app | check |
| --- | --- |
| pocket-id | sign in at `id.<zone>` |
| gotify | the old messages and applications are listed |
| iGotify | a test notification arrives |
| beszel hub | the agents keep their history |
| homeassistant | the recorder history and the automations survive |
| koito, multi-scrobbler, slskd, subtidal | the app keeps its login and its history |
| paperless | the document count and the tags match |
| unifi | the devices and the old settings appear |

## 5. After the restore

1. Annotate the claims that no backup covers yet: `kwatch-data` and the seven UniFi claims (`*-monolith-0` plus
   `data-unifi-rabbitmq-0`). k8up only takes a claim with `k8up.io/backup=true`, and the UniFi chart value does not set
   it.
2. Run one backup by hand. k8up has no trigger annotation, so apply a one-off `Backup` object that reuses the Schedule
   backend:

   ```sh
   kubectl -n monitoring apply -f - <<EOF
   apiVersion: k8up.io/v1
   kind: Backup
   metadata:
     name: manual
     namespace: monitoring
   spec:
     backend:
       repoPasswordSecretRef:
         name: k8up-monitoring
         key: repo-password
       s3:
         endpoint: s3.eu-central-003.backblazeb2.com
         bucket: kuipr-restic
         accessKeyIDSecretRef:
           name: k8up-monitoring
           key: access-key-id
         secretAccessKeySecretRef:
           name: k8up-monitoring
           key: secret-access-key
   EOF
   kubectl -n monitoring get backups.k8up.io manual -w
   ```

3. Confirm the paperless rclone remote from item `uvikhvjthciutt26qgnusc2nau` still points at a live target.
4. Delete `/media/data/migrate/<date>` only after section 4.8 passes.
