# Post-installation

## Access the cluster

Export the environment's kubeconfig, e.g., production:

```sh
export KUBECONFIG="$PWD/infra/production/kubeconfig.yaml"
```

That file holds the cluster's admin certificate, so keep it on the controller.
Other machines sign in with Kanidm instead (members of the `admins` group get
cluster-admin). Generate a kubeconfig with no credentials in it on the
controller:

```sh
cd infra/production && just infra kubeconfig > oidc-kubeconfig.yaml
```

Copy it to `~/.kube/config` on the other machine, which needs `kubectl` and
[kubelogin](https://github.com/int128/kubelogin) (`kubectl oidc-login`; it is in
the development shell). The first `kubectl` command opens a browser to sign in;
the token is cached in `~/.kube/cache/oidc-login`. To sign out, delete that
directory.

## Create users

Follow the [user onboarding guide](user-onboarding.md) to create accounts and assign access.
Use SSO to sign in to applications.

## Verify backups

Follow the [backup and restore guide](../how-to-guides/backup-and-restore.md) to check backups and restore data.

## Run tests

Run offline checks:

```sh
just test
```

Run live tests against staging:

```sh
just test e2e staging
```

See the [testing reference](../reference/testing.md) for individual checks.
