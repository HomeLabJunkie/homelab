# Homelab

<div align="center">

[![NixOS](https://kromgo.jeffriffle.com/badges/nixos_version)](https://nixos.org)&nbsp;&nbsp;[![Kubernetes](https://kromgo.jeffriffle.com/badges/kubernetes_version)](https://k3s.io)&nbsp;&nbsp;[![Argo CD](https://kromgo.jeffriffle.com/badges/argocd_version)](https://argo-cd.readthedocs.io)&nbsp;&nbsp;[![Ceph](https://kromgo.jeffriffle.com/badges/ceph_health)](https://rook.io)

[![Age](https://kromgo.jeffriffle.com/badges/cluster_birth_age)](https://github.com/home-operations/kromgo)&nbsp;&nbsp;[![Uptime](https://kromgo.jeffriffle.com/badges/cluster_uptime_age)](https://github.com/home-operations/kromgo)&nbsp;&nbsp;[![Nodes](https://kromgo.jeffriffle.com/badges/cluster_node_count)](https://github.com/home-operations/kromgo)&nbsp;&nbsp;[![Pods](https://kromgo.jeffriffle.com/badges/cluster_pod_count)](https://github.com/home-operations/kromgo)&nbsp;&nbsp;[![CPU](https://kromgo.jeffriffle.com/badges/cluster_cpu_usage)](https://github.com/home-operations/kromgo)&nbsp;&nbsp;[![Memory](https://kromgo.jeffriffle.com/badges/cluster_memory_usage)](https://github.com/home-operations/kromgo)&nbsp;&nbsp;[![Alerts](https://kromgo.jeffriffle.com/badges/cluster_alert_count)](https://github.com/home-operations/kromgo)

</div>

My homelab: six mini PCs running bare-metal NixOS, k3s and GitOps, all managed from this
repository. It's built on [Khue Doan's homelab](https://github.com/khuedoan/homelab); the
upstream documentation in [docs/](docs/README.md) applies here unless noted below.

## Overview

### Hardware

<p align="center">
  <img src="docs/images/mini-rack.jpg" alt="Six HP ProDesk Minis in a 10-inch rack under the switch and patch panel" width="420">
</p>

- 6 × HP ProDesk 405 G4 Desktop Mini in a 10-inch rack:
    - CPU: `AMD Ryzen 5 PRO 2400GE` (4 cores, 8 threads)
    - RAM: `32GB` each, 192GB in total
    - OS disk: `256GB` NVMe
    - Storage disk: `1TB` SATA SSD, pooled by Rook Ceph with 3 replicas
    - Network: `1Gbps`, Wake-on-LAN enabled
- Gigabit switch and patch panel
- Controller: a small NixOS VM on my NAS ([`controller/`](controller/)) that PXE boots the
  nodes and runs deploys

### Features

- [x] Self-hosted apps: photos, passwords, notes, files, chat, budgeting and more (see [Apps](#apps))
- [x] Automated bare metal provisioning: PXE boot and Wake-on-LAN, NixOS installed from this repo
- [x] Automated Kubernetes installation and management
- [x] Installing and managing applications using GitOps
- [x] Automated version updates (Renovate PRs): app minor and patch updates merge themselves once CI
  passes, major updates wait for review
- [x] Automated certificate management
- [x] Automatically update DNS records for exposed services
- [x] Remote access over a VPN (WireGuard on the OPNsense router, or Tailscale), nothing exposed by default
- [x] [Cloudflare Tunnel](https://www.cloudflare.com/products/tunnel/) for anything that has to be public
- [x] Single sign-on with passkeys
- [x] Secrets management (OpenBao, with external credentials in `pass`)
- [x] Private container registry
- [x] Distributed storage
- [x] Monitoring and alerting (Prometheus, with alerts pushed to my phone through ntfy)
- [x] Twice-daily health report page, plus a phone push when anything isn't healthy
- [x] Automated backup and restore
- [x] CI: secret scanning and static checks on every PR, required before anything merges
- [x] Rolling OS upgrades with approval: Renovate updates NixOS, `just deploy` switches nodes one at a time behind health checks, Kured reboots in a maintenance window
- [x] Infrastructure tests run against production (smoke test after every deploy, full suite on demand)
- [x] Staging environment: three VMs built from the same code ([`infra/staging`](infra/staging/)), for trying changes before production

### Apps

| App | What it's for | Reachable from |
| --- | --- | --- |
| [Actual Budget](https://actualbudget.org) | Budgeting | LAN / VPN |
| [Atuin](https://atuin.sh) | Shell history sync | LAN / VPN |
| [Excalidraw](https://excalidraw.com) | Whiteboard | LAN / VPN |
| fb-search | My Facebook Marketplace search | Internet |
| [Glance](https://github.com/glanceapp/glance) | Home dashboard | LAN / VPN |
| [Nogon](https://nogon.eu) (formerly Hister) | Browsing history search | LAN / VPN |
| [Immich](https://immich.app) | Photo library (runs on unraid; the cluster routes `photos` to it) | LAN / VPN |
| [Linkwarden](https://linkwarden.app) | Bookmarks | LAN / VPN |
| [Matrix](https://matrix.org) | Chat (Tuwunel and FluffyChat) | LAN / VPN |
| [OpenCloud](https://opencloud.eu) | Files | LAN / VPN |
| Overnights | My custody calendar | Internet (Kanidm SSO) |
| [PairDrop](https://pairdrop.net) | Local file sharing | LAN / VPN |
| [Paperless-ngx](https://docs.paperless-ngx.com) | Scanned documents with OCR and full-text search | LAN / VPN |
| [OpenSpeedTest](https://openspeedtest.com) | Network speed test | LAN / VPN |
| [Trilium](https://github.com/TriliumNext/Trilium) | Notes | LAN / VPN |
| [Vaultwarden](https://github.com/dani-garcia/vaultwarden) | Passwords | LAN / VPN |
| [Wallos](https://github.com/ellite/Wallos) | Subscription tracking | LAN / VPN |
| Website | My personal website | Internet |
| Omaha Solutions | omahasolutions.net, with a contact form | Internet |
| [Kromgo](https://github.com/home-operations/kromgo) | The status badges above | Internet (badges only) |
| Status page | Health report twice a day: cluster, unraid, pi5 and every endpoint | LAN / VPN |
| [Gatus](https://gatus.io) | Uptime checks every 2 minutes (cluster, unraid, network), alerts through ntfy | LAN / VPN |

Plus the platform's own tools: Argo CD, Forgejo, Grafana, Headlamp, Kiali, Kanidm, ntfy, OpenBao and Zot.

### Tech stack

<table>
    <tr>
        <th>Logo</th>
        <th>Name</th>
        <th>Description</th>
    </tr>
    <tr>
        <td><img width="32" src="https://avatars.githubusercontent.com/u/30269780"></td>
        <td><a href="https://argo-cd.readthedocs.io">Argo CD</a></td>
        <td>GitOps: deploys the platform and apps from this repo</td>
    </tr>
    <tr>
        <td><img width="32" src="https://github.com/jetstack/cert-manager/raw/master/logo/logo.png"></td>
        <td><a href="https://cert-manager.io">cert-manager</a></td>
        <td>Let's Encrypt certificates</td>
    </tr>
    <tr>
        <td><img width="32" src="https://avatars.githubusercontent.com/u/314135?s=200&v=4"></td>
        <td><a href="https://www.cloudflare.com">Cloudflare</a></td>
        <td>DNS, Tunnel, and R2 for OpenTofu state and daily off-site backups</td>
    </tr>
    <tr>
        <td><img width="32" src="https://github.com/kubernetes-sigs/external-dns/raw/master/docs/img/external-dns.png"></td>
        <td><a href="https://github.com/kubernetes-sigs/external-dns">ExternalDNS</a></td>
        <td>Keeps DNS records in step with the HTTPRoutes</td>
    </tr>
    <tr>
        <td><img width="32" src="https://forgejo.org/favicon.svg"></td>
        <td><a href="https://forgejo.org">Forgejo</a></td>
        <td>In-cluster mirror of this repo (synced every 3 minutes) that Argo CD reads from</td>
    </tr>
    <tr>
        <td><img width="32" src="https://github.githubassets.com/favicons/favicon.svg"></td>
        <td><a href="https://github.com/features/actions">GitHub Actions</a></td>
        <td>CI: gitleaks and the static checks</td>
    </tr>
    <tr>
        <td><img width="32" src="https://go.dev/images/go-logo-blue.svg"></td>
        <td><a href="https://go.dev">Go</a></td>
        <td>Infrastructure tests</td>
    </tr>
    <tr>
        <td><img width="32" src="https://grafana.com/static/img/menu/grafana2.svg"></td>
        <td><a href="https://grafana.com">Grafana</a></td>
        <td>Dashboards</td>
    </tr>
    <tr>
        <td><img width="32" src="https://helm.sh/img/helm.svg"></td>
        <td><a href="https://helm.sh">Helm</a></td>
        <td>Charts, including bjw-s app-template for every app</td>
    </tr>
    <tr>
        <td><img width="32" src="https://istio.io/latest/favicons/android-192x192.png"></td>
        <td><a href="https://istio.io">Istio</a></td>
        <td>Ambient service mesh and Gateway API</td>
    </tr>
    <tr>
        <td><img width="32" src="https://avatars.githubusercontent.com/u/49319725"></td>
        <td><a href="https://k3s.io">K3s</a></td>
        <td>Lightweight Kubernetes, all six nodes as servers</td>
    </tr>
    <tr>
        <td><img width="32" src="https://kanidm.com/images/logo.svg"></td>
        <td><a href="https://kanidm.com">Kanidm</a></td>
        <td>Single sign-on with passkeys</td>
    </tr>
    <tr>
        <td><img width="32" src="https://github.com/kiali.png"></td>
        <td><a href="https://kiali.io">Kiali</a></td>
        <td>Service mesh console: live traffic graph for Istio</td>
    </tr>
    <tr>
        <td><img width="32" src="https://github.com/home-operations.png"></td>
        <td><a href="https://github.com/home-operations/kromgo">Kromgo</a></td>
        <td>Live status badges from Prometheus for this README</td>
    </tr>
    <tr>
        <td><img width="32" src="https://kube-vip.io/images/kube-vip.png"></td>
        <td><a href="https://kube-vip.io">kube-vip</a></td>
        <td>Virtual IPs for the Kubernetes API and Services</td>
    </tr>
    <tr>
        <td><img width="32" src="https://avatars.githubusercontent.com/u/13629408"></td>
        <td><a href="https://kubernetes.io">Kubernetes</a></td>
        <td>Container orchestration, the backbone of this project</td>
    </tr>
    <tr>
        <td><img width="32" src="https://github.com/grafana/loki/blob/main/docs/sources/logo.png?raw=true"></td>
        <td><a href="https://grafana.com/oss/loki">Loki</a></td>
        <td>Log aggregation</td>
    </tr>
    <tr>
        <td><img width="32" src="https://raw.githubusercontent.com/NixOS/nixos-artwork/refs/heads/master/logo/nix-snowflake-colours.svg"></td>
        <td><a href="https://nixos.org">NixOS / Nix</a></td>
        <td>Node and controller OS, and the development shell</td>
    </tr>
    <tr>
        <td><img width="32" src="https://github.com/user-attachments/assets/41cabf10-213b-4099-aa0c-d711cdab2ed6"></td>
        <td><a href="https://github.com/khuedoan/nixie">Nixie</a></td>
        <td>PXE provisioning of NixOS on bare metal</td>
    </tr>
    <tr>
        <td><img width="32" src="https://openbao.org/img/favicon.svg"></td>
        <td><a href="https://openbao.org">OpenBao</a></td>
        <td>Secrets for the apps</td>
    </tr>
    <tr>
        <td><img width="32" src="https://raw.githubusercontent.com/opentofu/brand-artifacts/main/favicon/android-chrome-192x192.png"></td>
        <td><a href="https://opentofu.org">OpenTofu</a></td>
        <td>Infrastructure as Code</td>
    </tr>
    <tr>
        <td><img width="32" src="https://gnupg.org/share/logo-gnupg-light-purple-bg.png"></td>
        <td><a href="https://www.passwordstore.org">pass</a> + <a href="https://gnupg.org">GnuPG</a></td>
        <td>Credentials the cluster can't generate, encrypted with GPG</td>
    </tr>
    <tr>
        <td><img width="32" src="https://avatars.githubusercontent.com/u/3380462"></td>
        <td><a href="https://prometheus.io">Prometheus</a></td>
        <td>Metrics and alerting</td>
    </tr>
    <tr>
        <td><img width="32" src="https://docs.renovatebot.com/assets/images/logo.png"></td>
        <td><a href="https://docs.renovatebot.com">Renovate</a></td>
        <td>Dependency update PRs</td>
    </tr>
    <tr>
        <td><img width="32" src="https://raw.githubusercontent.com/rook/artwork/master/logo/blue.svg"></td>
        <td><a href="https://rook.io">Rook Ceph</a></td>
        <td>Distributed storage across the six SATA SSDs</td>
    </tr>
    <tr>
        <td><img width="32" src="https://avatars.githubusercontent.com/u/48932923"></td>
        <td><a href="https://tailscale.com">Tailscale</a></td>
        <td>Remote access to the LAN-only apps</td>
    </tr>
    <tr>
        <td><img width="32" src="https://docs.terragrunt.com/favicon.svg"></td>
        <td><a href="https://terragrunt.gruntwork.io">Terragrunt</a></td>
        <td>Coordinates the OpenTofu units</td>
    </tr>
    <tr>
        <td><img width="32" src="https://github.com/velero-io.png"></td>
        <td><a href="https://velero.io">Velero</a></td>
        <td>Backup and restore, volumes included: hourly to Garage on unraid (kept 48 hours) and daily to R2 off site (kept 10 days)</td>
    </tr>
    <tr>
        <td><img width="32" src="https://zotregistry.dev/v2.0.2/assets/images/logo.svg"></td>
        <td><a href="https://zotregistry.dev">Zot Registry</a></td>
        <td>Private container registry</td>
    </tr>
</table>

## How it works

1. **Metal**: the controller runs [Nixie](https://github.com/khuedoan/nixie), an ephemeral
   PXE server. Each node in [`hosts.json`](infra/production/metal/hosts.json) network-boots,
   installs NixOS from this flake, and joins k3s.
2. **Infrastructure**: OpenTofu + Terragrunt units (`metal`, `cluster`, `dns`, `tunnel`,
   `backup`, `argocd`, `platform`), state in Cloudflare R2.
3. **Platform**: Argo CD deploys everything else from the in-cluster Forgejo mirror of this repo.
4. **Apps**: one file per app in [`apps/`](apps/), rendered with the bjw-s `app-template` chart.

```sh
cd infra/production
just deploy          # provision everything; safe to re-run
```

Changes are made on GitHub. Forgejo pulls this repo every 3 minutes, so a merged change under
`apps/` goes live within about 5 minutes, with no deploy.
`just deploy` is only needed for changes under `infra/` (OpenTofu) and for node OS updates.

The controller's own system is in this flake too, so lock file updates cover it. After merging one,
run `just controller` on the controller, and reboot it if the kernel changed.

## Exposure

Everything is LAN-only by default: routes attach to the `gateway` Gateway on a LAN IP, reachable
from home or over Tailscale. Making something public is an explicit opt-in: its route must also
attach to the `public` Gateway, which nothing but the Cloudflare Tunnel can reach, and the tunnel
must list its host.

- ExternalDNS points an opted-in host's record at the tunnel;
  `external-dns.kubernetes.io/cloudflare-proxied: 'true'` turns on Cloudflare's proxy.
- `public` has a second listener, `https-apex`, with its own certificate, because the wildcard
  certificate doesn't cover the bare domain.
- Other domains (`extra_domains` in `infra/<env>/{dns,platform}/terragrunt.hcl`) get listeners, a
  certificate, tunnel hosts and DNS records for their apex and `www`. ExternalDNS doesn't manage
  them, and existing apex/`www` records must be deleted before the first deploy.
- `public` denies any request carrying a `Remote-User` header, so a forged identity header can't
  reach an app.
- Kanidm (single sign-on) is public so that apps used away from home can sign in (today only the
  custody app). Its LDAPS port stays inside the cluster, and a public app must still require a
  Kanidm sign-in itself.

## Credentials

Everything the cluster can't generate itself lives in [`pass`](https://www.passwordstore.org)
on the controller, encrypted with a passphrase-protected GPG key:

- `homelab/production/cloudflare/{account-id,token-id,token}`: read by `infra/production/.envrc`
- `homelab/production/openbao/<path>/<key>`: copied to OpenBao `secret/<path>#<key>` by
  `just deploy` ([`pass_to_openbao.py`](infra/src/scripts/pass_to_openbao.py)), for credentials
  created elsewhere (registry tokens, deploy keys, SMTP)

The GPG agent caches the passphrase for 12 hours. Unlock it once before working on the cluster,
from an interactive SSH session so the passphrase prompt can appear:

```sh
ssh -t controller 'pass show homelab/production/cloudflare/account-id >/dev/null'
```

To add or change an app credential: `pass insert -m homelab/production/openbao/<path>/<key>`,
then `just deploy`.

### Browsing OpenBao

Sign in to OpenBao with the **OIDC** method (Kanidm). Only the `admins` group can sign in, and it
gets the read-only `admin-read` policy: list and read everything under `secret/`, change
nothing. Secrets are written only by the generators in
[`openbao.tf`](infra/src/modules/platform/openbao.tf), `sso.py` (client secrets) and
`pass_to_openbao.py`, so a change made by hand would drift or be overwritten.

## Differences from upstream

| | Upstream | Here |
| --- | --- | --- |
| Nodes | 4 mini PCs | 6 HP ProDesk 405 G4 Minis: OS on NVMe, Ceph on SATA, 3 replicas |
| Controller | a laptop | NixOS VM on my NAS ([`controller/`](controller/)) |
| Credentials | `pass` | `pass` on the controller, plus app credentials made outside the cluster (loaded into OpenBao on deploy) |
| Backups | Backblaze B2 | Hourly to [Garage](https://garagehq.deuxfleurs.fr) on the NAS (on site), daily to Cloudflare R2 (off site); bucket-scoped keys ([`backup` module](infra/src/modules/backup/)) |
| Environments | production and staging | production, plus staging on three VMs (personal apps left out, short backup retention) |
| CI / updates | Forgejo Actions, Renovate in-cluster | GitHub Actions (required checks), Renovate GitHub app with minor updates automerged; merges reach Forgejo through a pull mirror |
| Apps | upstream set | upstream set without the blog, plus Trilium and my own apps |
| VPN | Tailscale or WireGuard Portal in the cluster | Tailscale, plus WireGuard on the OPNsense router (works when the cluster is down) |
| Exposure | a few apps through the tunnel | LAN-only by default; opt-in per app through a separate `public` Gateway |

## License and credits

All the hard work is [Khue Doan's](https://github.com/khuedoan/homelab); this repo keeps its full
history. Licensed under [GPL-3.0](LICENSE.md), same as upstream.
