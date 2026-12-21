# TODO

Status as of 2026-12-21. Work from WSL Debian in `~/git/turingpi/ansible` (see [ansible/README.md](ansible/README.md)).

## Current state

- All 4 nodes reachable with Ansible (`ping` ok, passwordless sudo ok).
- CM4 nodes (tpi-node1, tpi-node3): `cmdline.txt` fixed and rebooted (not yet verified via `/proc/cmdline`).
- k3s server on tpi-node2 is installed but **unhealthy**: the agents log `503 Service Unavailable` / `EOF` / `connection reset` against `127.0.0.1:6444` and cannot join.
- The `k3s.yml` playbook run may still be stuck in WSL on the agent install step (press Ctrl-C).
- `K3S_TOKEN` is saved in `~/.k3s-token` in WSL. Reuse it, do not generate a new one.
- Commit `6a8e32d` (Bob read-only account) and later commits may not be pushed yet. Run `git status` / `git push` on the Windows side.

## Next steps

### 1. Fix the k3s server on tpi-node2 (blocking)

- [ ] Stop the stuck playbook (Ctrl-C).
- [ ] On tpi-node2 collect: `sudo systemctl status k3s --no-pager | head -15`, `sudo systemctl show k3s -p NRestarts,ActiveEnterTimestamp`, `sudo journalctl -u k3s -n 100 --no-pager`, `date; uptime; free -h; df -h /var/lib/rancher`.
- [ ] Find the first error after the latest `Starting k3s` line and fix the cause. Likely candidates:
  - crash loop or bad `/etc/rancher/k3s/config.yaml`
  - wrong clock (RK1 has no battery-backed RTC), so enable NTP
  - leftover or corrupted datastore (`/var/lib/rancher/k3s/server/db`), safe to reset on a fresh server
- [ ] Restart the server, then check `ssh ubuntu@tpi-node2 sudo k3s kubectl get nodes`.
- [ ] Restart the agents if needed: `sudo systemctl restart k3s-agent` on tpi-node1, 3 and 4.

### 2. Make the playbook more robust

- [ ] Replace the "Wait for the API server" port check in `playbooks/k3s.yml` with a real readiness check (`k3s kubectl get nodes`, or poll `/readyz`), so agents never start against a server that is not ready.
- [ ] Verify the CM4 kernel parameters: `ansible cm4 -a "cat /proc/cmdline"` (each cgroup parameter once, no `group_enable=cpuset`).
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
