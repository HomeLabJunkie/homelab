"""Print a kubeconfig that signs in with Kanidm instead of the admin certificate.

It holds no credentials: only the API server address, the cluster's CA
certificate (public) and the kubelogin command. kubectl opens a browser to
Kanidm on first use and caches the token in ~/.kube/cache/oidc-login. Only
members of the Kanidm admins group get a token, and they get cluster-admin.

Usage (from infra/<env>, where the admin kubeconfig.yaml lives):
    python3 ../src/scripts/oidc_kubeconfig.py . > ~/.kube/config

Needs kubelogin (kubectl oidc-login) wherever the kubeconfig is used.
"""

import json
import sys
from pathlib import Path

import yaml


def main(target):
    issuer = json.loads((target / "cluster" / "config.json").read_text()).get(
        "oidc_issuer"
    )
    if not issuer:
        sys.exit("cluster/config.json has no oidc_issuer")

    admin = yaml.safe_load((target / "kubeconfig.yaml").read_text())
    # Only the server and the CA; the admin key and certificate stay behind
    cluster = admin["clusters"][0]["cluster"]
    name = target.name

    config = {
        "apiVersion": "v1",
        "kind": "Config",
        "clusters": [
            {
                "name": name,
                "cluster": {
                    "server": cluster["server"],
                    "certificate-authority-data": cluster["certificate-authority-data"],
                },
            }
        ],
        "users": [
            {
                "name": f"{name}-oidc",
                "user": {
                    "exec": {
                        "apiVersion": "client.authentication.k8s.io/v1",
                        "command": "kubectl",
                        "args": [
                            "oidc-login",
                            "get-token",
                            f"--oidc-issuer-url={issuer}",
                            "--oidc-client-id=kubernetes",
                            "--oidc-pkce-method=S256",
                            "--oidc-extra-scope=profile",
                            "--oidc-extra-scope=groups",
                        ],
                        "interactiveMode": "IfAvailable",
                        "provideClusterInfo": False,
                    }
                },
            }
        ],
        "contexts": [
            {
                "name": name,
                "context": {"cluster": name, "user": f"{name}-oidc"},
            }
        ],
        "current-context": name,
    }
    yaml.safe_dump(config, sys.stdout, sort_keys=False)


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve())
