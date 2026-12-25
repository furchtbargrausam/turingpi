# TODO

Status as of 2026-12-25. Work from WSL Debian in `~/git/turingpi/ansible` (see [ansible/README.md](ansible/README.md)).

## Current state

- All 4 nodes reachable with Ansible (`ping` ok, passwordless sudo ok).
- CM4 nodes (tpi-node1, tpi-node3): kernel parameters verified via `/proc/cmdline` (cgroup v2, each parameter once).
- k3s server on tpi-node2 is **crash-looping** (restart counter 772). Root cause: the RK1 Ubuntu image forces cgroup v1 (`systemd.unified_cgroup_hierarchy=0` in `/boot/firmware/ubuntuEnv.txt`), and the kubelet of k3s v1.37.4 refuses to run on cgroup v1. The agents' `503`/`EOF` errors are a consequence.
- `playbooks/k3s.yml` now removes that parameter on the RK1 nodes and reboots them (new "Prepare Turing RK1 nodes" play), and waits for `/readyz` instead of a port. **Not yet run**: pull the changes in WSL, then run the playbook.
- No stuck playbook is running in WSL.
- `K3S_TOKEN` is saved in `~/.k3s-token` in WSL. Reuse it, do not generate a new one.
- Commit `6a8e32d` (Bob read-only account) and later commits may not be pushed yet. Run `git status` / `git push` on the Windows side.

## Next steps

### 1. Fix the k3s server on tpi-node2 (blocking)

- [x] Stop the stuck playbook (Ctrl-C).
- [x] Collect diagnostics on tpi-node2 (via the read-only `bob` account).
- [x] Find the cause: cgroup v1 forced on the RK1 image (see Current state). Clock, disk and memory are fine.
- [ ] Run `ansible-playbook playbooks/k3s.yml` (fixes the cgroup parameter, reboots tpi-node2 and tpi-node4), then check `ssh ubuntu@tpi-node2 sudo k3s kubectl get nodes`.
- [ ] Restart the agents if needed: `sudo systemctl restart k3s-agent` on tpi-node1, 3 and 4.

### 2. Make the playbook more robust

- [x] Replace the "Wait for the API server" port check in `playbooks/k3s.yml` with a real readiness check (polls `/readyz`).
- [x] Verify the CM4 kernel parameters (each cgroup parameter once, no `group_enable=cpuset`).
- [ ] Re-run `ansible-playbook playbooks/k3s.yml` and confirm all 4 nodes are `Ready`.

### 3. Optional: read-only diagnostic access for Bob

- [ ] `ssh-keygen -t ed25519 -f ~/.ssh/bob_tpi -C "bob-tpi-readonly"`
- [ ] `ansible-playbook playbooks/bob-readonly.yml` (optionally with `-e bob_allowed_from=<IP>`)
- [ ] Start a separate agent: `eval "$(ssh-agent -a ~/.ssh/bob-agent.sock)" && ssh-add -t 2h ~/.ssh/bob_tpi`
- [ ] Remove it when done: `ansible-playbook playbooks/bob-readonly.yml -e bob_state=absent`

### 4. After the cluster is healthy

- [ ] Pin `k3s_version` in `ansible/inventory/group_vars/all.yml` for reproducible re-runs.
- [ ] Load balancer: add MetalLB or kube-vip (`servicelb` is disabled).
- [ ] Storage: add Longhorn or OpenEBS on the two RK1 nodes (`local-storage` is disabled).
- [ ] Taints or `nodeSelector` so heavy workloads (databases, storage replicas) run on the 16 GB RK1s.
- [ ] Back up the k3s server state (`/var/lib/rancher/k3s/server`) or enable etcd snapshots.
- [ ] Decide whether to go HA with 3 servers (node2, node4 and one CM4, embedded etcd), or stay with a single server.
- [ ] Copy the kubeconfig (`/etc/rancher/k3s/k3s.yaml` on tpi-node2) to WSL for `kubectl` from the control node.

## Known notes

- DietPi (CM4) has no D-Bus, so the reboot task uses `systemctl reboot --force`.
- `group_vars/` must stay next to the inventory (`ansible/inventory/group_vars/`), or variables are not loaded.
- Ansible ignores `ansible.cfg` on `/mnt/c`. Always work from the clone in the WSL home directory.
- OS images, firmware and `.exe` files are git-ignored (see `.gitignore`).
