# Staging environment

Staging is a second copy of the cluster, used to try infrastructure and NixOS changes before production. It runs as three VMs on the DL360 (Proxmox host `pve`, 192.168.1.250) and is not on all the time.

| | |
|---|---|
| Nodes | staging-1..3 = Proxmox VMs 101-103, 192.168.0.121-123 |
| VIP / load balancer pool | 192.168.0.120 / 192.168.0.160/27 (Istio gateway .160) |
| Domain | `*.staging.jeffriffle.com` (Cloudflare A records point at the private IPs) |
| Config | `infra/staging` |
| State / backups | bucket `homelab-staging-tfstate`; R2 `homelab-staging-backup` (daily, 48h TTL) |
| Left out | fb-search, immich, omahasolutions, overnights, vaultwarden, website |

Staging Argo CD follows `master`, like production. Merging an app change shows up on both, so staging previews infrastructure and NixOS changes (deploy a branch from `infra/staging`), not app merges.

## Power on

From a laptop, run the power-on script (kept with the private homelab notes, linked at `~/Work/staging-poweron.sh`):

```sh
~/Work/staging-poweron.sh
```

It powers the DL360 on through iLO if `pve` is down, starts VMs 101-103, waits for the nodes, Ceph OSDs and apps, uncordons the nodes, clears Ceph `noout`, and ends with `READY TO USE`.

Doing it by hand: the VMs don't wake by Wake-on-LAN. Run `qm start 101`, `102`, `103` on `pve` once the PXE server (Nixie) is listening on ports 69 and 4011. A VM that misses PXE boot needs `qm reset <id>`.

## Deploy

On the controller nix-ctl, inside tmux:

```sh
cd ~/homelab/infra/staging
nix develop ~/homelab --command just deploy
```

Test it with `just test e2e staging` (see [Testing](../reference/testing.md)).

## Power off

```sh
~/Work/staging-poweroff.sh
```

It checks for running deploys, Velero backups, cordons and Ceph health, then asks `READY TO SHUTDOWN Y/N`. With `--yes` it asks nothing: it shuts down only if every check passes, then powers off the DL360 (add `--keep-host` to leave it on). On yes it sets `noout`, shuts the VMs down (forcing a stop if they hang) and offers to power the DL360 off. It waits only for RBD attachments: the three CephFS attachments belong to the `test-rwx` DaemonSet, which ignores cordons and doesn't block shutdown.

## Outside access

By Tailscale only, through the subnet route 192.168.0.160/27.

## Gotchas from the first deploy

- `sync_secrets` can run before OpenBao is ready, leaving external-dns without its Secret. Rerun `sync_secrets.py`; Argo recovers.
- A DNS lookup made before the records exist gets cached as empty, in Unbound and in systemd-resolved on nix-ctl and the laptops (`resolvectl flush-caches`). Until then `sso.py` waits out its 15-minute timeout.
- `upgrade_nodes.py` needs Ceph `HEALTH_OK`: mute the three `AUTH_INSECURE_*` checks with `--sticky`, as on production.
- forgejo-runners waits until `forgejo.py` has written its OpenBao credentials.
