"""Load app credentials that are created outside the cluster from pass into OpenBao.

Each pass entry homelab/<env>/openbao/<path>/<key> becomes the field <key> of
the OpenBao KV secret <path> (for example, homelab/production/openbao/website/git/ssh
becomes secret/website/git#ssh). Fields already in OpenBao but not in pass are kept.

Usage (from infra/<env>): python3 ../src/scripts/pass_to_openbao.py .
Prints paths and key names only.
"""
import os
import subprocess
import sys
from pathlib import Path

import hvac

from openbao import openbao

env_dir = Path(sys.argv[1]).resolve()
prefix = f"homelab/{env_dir.name}/openbao/"
store = Path(os.environ.get("PASSWORD_STORE_DIR", Path.home() / ".password-store"))

entries = sorted(
    str(path.relative_to(store).with_suffix(""))
    for path in (store / prefix).rglob("*.gpg")
) if (store / prefix).is_dir() else []

if not entries:
    print(f"No pass entries under {prefix}, nothing to load")
    sys.exit(0)

wanted = {}
for entry in entries:
    path, key = entry.removeprefix(prefix).rsplit("/", 1)
    value = subprocess.run(["pass", "show", entry], capture_output=True, text=True, check=True).stdout
    # pass appends a newline to single-line entries; keep multi-line values (keys) as stored
    wanted.setdefault(path, {})[key] = value if value.count("\n") > 1 else value.rstrip("\n")

with openbao(str(env_dir / "kubeconfig.yaml")) as bao:
    for path, fields in sorted(wanted.items()):
        try:
            current = bao.secrets.kv.v2.read_secret_version(path, raise_on_deleted_version=True)["data"]["data"]
        except hvac.exceptions.InvalidPath:
            current = {}
        changed = sorted(k for k, v in fields.items() if current.get(k) != v)
        if changed:
            bao.secrets.kv.v2.create_or_update_secret(path, current | fields)
        print(f"{path}: {', '.join(changed) + ' updated' if changed else 'up to date'}")
