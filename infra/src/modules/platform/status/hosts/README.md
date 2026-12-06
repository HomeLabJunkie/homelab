# Status report host scripts

The status report (`../../status.tf`) reads unraid and pi5 through one restricted
SSH key. On each host the key can only run that host's read-only report script;
it never gets a shell. These files are not deployed by the cluster: they are
installed by hand, and this directory is their source.

| Host                       | Script             | Installed at                            | Key in                                                              |
| -------------------------- | ------------------ | --------------------------------------- | ------------------------------------------------------------------- |
| unraid (192.168.1.9, root) | `unraid-report.sh` | `/boot/config/homelab-status/report.sh` | `/root/.ssh/authorized_keys` (persists via `/boot/config/ssh/root`) |
| pi5 (192.168.0.209, jeff)  | `pi5-report.sh`    | `/home/jeff/homelab-status/report.sh`   | `/home/jeff/.ssh/authorized_keys`                                   |

The authorized_keys line (the script path differs per host):

```
restrict,from="192.168.1.210,192.168.1.211,192.168.1.212,192.168.1.213,192.168.1.214,192.168.1.215",command="/bin/bash <script path>" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILN/xRQr1+6YYcWzb8zSoAcAgqJeFnNdFpKoz4dIAJrI homelab-status@homelab
```

- `from=` lists the node IPs: pod traffic leaving the cluster is masqueraded
  to the node's address. Update it if node IPs change.
- The private key is the pass entry `homelab/production/openbao/status/ssh/key`
  on the controller; `just deploy` copies it to OpenBao `secret/status/ssh#key`,
  and the Secret `status` gets it from there. To rotate: generate a new key,
  `pass insert -m` it, deploy, and swap the public key on both hosts.
- The report pins the hosts' ed25519 keys in `../known_hosts`.
- Output is `key<TAB>value` lines; `ctr` lines are `name<TAB>state<TAB>status`.
  After changing a script, copy it to the host and check it with
  `ssh <host> 'bash <script path>'`.
- To revoke: delete the line from both authorized_keys files.
