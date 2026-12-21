# Ansible: k3s on Turing Pi

Run everything from the WSL2 Debian control node, inside `~/git/turingpi/ansible` (see the main [README](../README.md) for setup).

## Pre-flight checks

Run these before the playbook.

```bash
git pull
eval $(ssh-agent) && ssh-add                 # once per shell, if the key has a passphrase

ansible all -m ping                          # SSH and Python work on all 4 nodes
ansible all -b -m command -a "id -u"         # sudo works without a password, expect 0 on every node
ansible cm4 -b -m command -a "cat /boot/cmdline.txt"   # confirm the path exists on the CM4s
```

| Check | Expected | If it fails |
|---|---|---|
| `ping` | `pong` from tpi-node1..4 | Check DNS (`ping tpi-node1`), SSH key and the user in `inventory/hosts.yml` |
| `id -u` with `-b` | `0` on every node | Add `--ask-become-pass` or configure passwordless sudo |
| `cmdline.txt` | File content is printed | DietPi may use `/boot/firmware/cmdline.txt`, so change `cmdline_path` in the inventory |

Optional dry run (only the cmdline change is simulated faithfully):

```bash
ansible-playbook playbooks/k3s.yml --check --diff
```

## Run

```bash
export K3S_TOKEN="$(openssl rand -hex 32)"
echo "$K3S_TOKEN" > ~/.k3s-token && chmod 600 ~/.k3s-token   # keep it, re-runs need the same token
ansible-playbook playbooks/k3s.yml
```

The CM4 nodes reboot if their kernel command line changed.

## Post-install verification

```bash
ssh ubuntu@tpi-node2 kubectl get nodes -o wide      # expect 4 nodes in Ready
ssh ubuntu@tpi-node2 kubectl get pods -A            # kube-system pods Running (no servicelb, no local-path-provisioner)
```

On the CM4 nodes, `cat /proc/cmdline` should include `cgroup_enable=cpuset cgroup_enable=memory cgroup_memory=1`.
