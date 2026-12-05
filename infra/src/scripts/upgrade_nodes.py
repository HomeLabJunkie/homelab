"""Roll the NixOS configuration out to the nodes, one node at a time.

For each node in metal/hosts.json: build its system on the controller, compare it
with what the node runs, and if it differs copy it over and switch to it. After
each switch, wait until the node is Ready, every Ceph OSD is up and in, and Ceph
reports HEALTH_OK before moving on. Stops at the first failed check.

Switching doesn't reboot. When the kernel or initrd changed, Kured reboots the
node in its maintenance window (drained, one node at a time).

Usage (from infra/<env>, after `just deploy` generated the flake inputs):
    python3 ../src/scripts/upgrade_nodes.py .            # roll out changes
    python3 ../src/scripts/upgrade_nodes.py . --dry-run  # only report what would change
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

SSH_OPTS = [
    "-o",
    "BatchMode=yes",
    "-o",
    "ConnectTimeout=10",
    # Trust a node's key on first contact, refuse if it later changes
    "-o",
    "StrictHostKeyChecking=accept-new",
]
CEPH = [
    "kubectl",
    "-n",
    "rook-ceph",
    "exec",
    "deploy/rook-ceph-operator",
    "--",
    "ceph",
    "--conf=/var/lib/rook/rook-ceph/rook-ceph.config",
    "--keyring=/var/lib/rook/rook-ceph/client.admin.keyring",
    "--format=json",
]
HEALTH_TIMEOUT = 20 * 60


def run(cmd, **kwargs):
    return subprocess.run(cmd, check=True, text=True, **kwargs)


def output(cmd):
    return run(cmd, capture_output=True).stdout.strip()


def ssh(ip, command):
    return output(["ssh", *SSH_OPTS, f"root@{ip}", command])


def flake_inputs(env_dir):
    """The flake directory deploy generated, with hosts.json and cluster.json."""
    cache = env_dir / "metal" / ".terragrunt-cache"
    found = sorted(
        (p.parent for p in cache.glob("**/modules/metal/flake/cluster.json")),
        key=lambda p: (p / "cluster.json").stat().st_mtime,
    )
    if not found or not (found[-1] / "hosts.json").exists():
        sys.exit("No generated flake inputs; run `just deploy` first")
    return found[-1]


def ceph_ready():
    """True when every OSD is up and in and Ceph is HEALTH_OK (muted checks are OK)."""
    try:
        stat = json.loads(output(CEPH + ["osd", "stat"]))
        health = json.loads(output(CEPH + ["health"]))["status"]
    except (subprocess.CalledProcessError, json.JSONDecodeError, KeyError):
        return False
    osds = stat.get("num_osds", 0)
    return (
        osds > 0
        and stat.get("num_up_osds") == osds
        and stat.get("num_in_osds") == osds
        and health == "HEALTH_OK"
    )


def node_ready(name):
    try:
        conditions = json.loads(output(["kubectl", "get", "node", name, "-o", "json"]))[
            "status"
        ]["conditions"]
    except (subprocess.CalledProcessError, json.JSONDecodeError, KeyError):
        return False
    return any(c["type"] == "Ready" and c["status"] == "True" for c in conditions)


def wait_healthy(name):
    deadline = time.monotonic() + HEALTH_TIMEOUT
    while time.monotonic() < deadline:
        if node_ready(name) and ceph_ready():
            return True
        time.sleep(15)
    return False


def main():
    env_dir = Path(sys.argv[1]).resolve()
    dry_run = "--dry-run" in sys.argv
    hosts = json.loads((env_dir / "metal" / "hosts.json").read_text())

    if not dry_run and not ceph_ready():
        sys.exit(
            "Ceph isn't healthy (all OSDs up and in, HEALTH_OK); not starting the rollout"
        )

    with tempfile.TemporaryDirectory() as tmp:
        # A path: flake, because the generated JSON files aren't tracked by git
        flake = Path(tmp) / "flake"
        shutil.copytree(flake_inputs(env_dir), flake)

        changed = 0
        for name, host in sorted(hosts.items()):
            ip = host["ip"]
            system = output(
                [
                    "nix",
                    "build",
                    "--no-link",
                    "--print-out-paths",
                    f"path:{flake}#nixosConfigurations.{name}.config.system.build.toplevel",
                ]
            )
            try:
                current = ssh(ip, "readlink -f /run/current-system")
            except subprocess.CalledProcessError:
                sys.exit(
                    f"{name}: can't SSH to root@{ip}. If the node was reinstalled, "
                    f"remove its old host key with `ssh-keygen -R {ip}` and retry"
                )
            if current == system:
                print(f"{name}: up to date")
                continue

            changed += 1
            if dry_run:
                print(f"{name}: would switch to {Path(system).name}")
                continue

            print(f"{name}: switching to {Path(system).name}")
            run(
                # Built here, copied as root: the node can't verify a signature we don't make
                ["nix", "copy", "--no-check-sigs", "--to", f"ssh-ng://root@{ip}", system],
                env={**os.environ, "NIX_SSHOPTS": " ".join(SSH_OPTS)},
            )
            ssh(
                ip,
                f"nix-env --profile /nix/var/nix/profiles/system --set {system}"
                f" && {system}/bin/switch-to-configuration switch",
            )
            if not wait_healthy(name):
                sys.exit(
                    f"{name}: not healthy {HEALTH_TIMEOUT // 60} min after the switch; stopping"
                )
            print(f"{name}: healthy")

        if changed and not dry_run:
            print(
                f"Switched {changed} node(s); Kured reboots any whose kernel changed in its window"
            )
        elif not changed:
            print("All nodes up to date")


if __name__ == "__main__":
    main()
