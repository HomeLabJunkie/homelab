# Deployment

First set up the [development shell](../concepts/development-shell.md#load-the-environment) if you haven't already.

Deploy the lab:

```sh
cd infra/production
just deploy
```

Yes it's that simple!

The deploy ends with a smoke test (`just test smoke production`, the `apps`
label of the e2e suite). After bigger changes, such as node or Ceph updates, run
the full suite too (about 6 minutes; it backs up and restores the `test`
namespace with Velero):

```sh
just test e2e production
```

It will take a while to download everything,
you can read the [architecture document](../reference/architecture/overview.md) while waiting for the deployment to complete.
