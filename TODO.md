# TODO

Status as of 2026-12-25. Work from WSL Debian in `~/git/turingpi/ansible` (see [ansible/README.md](ansible/README.md)).

## Current state

- All 4 nodes reachable with Ansible (`ping` ok, passwordless sudo ok).
- CM4 nodes (tpi-node1, tpi-node3): kernel parameters verified via `/proc/cmdline` (cgroup v2, each parameter once).
- **The cluster is healthy**: all 4 nodes are `Ready` (k3s v1.37.4+k3s1, single server on tpi-node2), and the kube-system pods (coredns, metrics-server, traefik) are Running.
- The server had been crash-looping because the RK1 Ubuntu image forces cgroup v1 (`systemd.unified_cgroup_hierarchy=0` in `/boot/firmware/ubuntuEnv.txt`), which the k3s kubelet refuses. `playbooks/k3s.yml` now removes that parameter and reboots the RK1 nodes (play "Prepare Turing RK1 nodes"), and waits for `/readyz` instead of a port.
- The read-only `bob` account is active on all nodes (step 3) and stays on purpose.
- `K3S_TOKEN` is saved in `~/.k3s-token` in WSL. Reuse it, do not generate a new one.
- Installed on top: embedded etcd with snapshots, MetalLB (`192.168.1.50-62`), Longhorn on the two RK1 NVMe disks, and `node-class` labels (see step 4).
- Unpushed commits may be waiting. Run `git status` / `git push` on the Windows side.

## Next steps

### 1. Fix the k3s server on tpi-node2 (blocking)

- [x] Stop the stuck playbook (Ctrl-C).
- [x] Collect diagnostics on tpi-node2 (via the read-only `bob` account).
- [x] Find the cause: cgroup v1 forced on the RK1 image (see Current state). Clock, disk and memory are fine.
- [x] Run `ansible-playbook playbooks/k3s.yml` (fixes the cgroup parameter, reboots tpi-node2 and tpi-node4), then check `ssh ubuntu@tpi-node2 sudo k3s kubectl get nodes`.
- [x] Restart the agents if needed (not needed, they joined on their own).

### 2. Make the playbook more robust

- [x] Replace the "Wait for the API server" port check in `playbooks/k3s.yml` with a real readiness check (polls `/readyz`).
- [x] Verify the CM4 kernel parameters (each cgroup parameter once, no `group_enable=cpuset`).
- [x] Re-run `ansible-playbook playbooks/k3s.yml` and confirm all 4 nodes are `Ready`.
- [x] Re-run the playbook (now also sets UTC on all nodes) and confirm it is idempotent on a second run (no reboots, `changed=0` on all nodes). All 4 nodes show UTC.

### 3. Optional: read-only diagnostic access for Bob

- [x] `ssh-keygen -t ed25519 -f ~/.ssh/bob_tpi -C "bob-tpi-readonly"`
- [x] `ansible-playbook playbooks/bob-readonly.yml` (optionally with `-e bob_allowed_from=<IP>`)
- [x] Start a separate agent: `eval "$(ssh-agent -a ~/.ssh/bob-agent.sock)" && ssh-add -t 2h ~/.ssh/bob_tpi`
- [x] Decided to keep the account. To remove it later: `ansible-playbook playbooks/bob-readonly.yml -e bob_state=absent`

### 4. After the cluster is healthy

- [x] Pin `k3s_version` in `ansible/inventory/group_vars/all.yml` for reproducible re-runs (`v1.37.4+k3s1`).
- [x] Load balancer: MetalLB (`playbooks/metallb.yml`, pool `192.168.1.50-62`) is installed. A test `LoadBalancer` service got `192.168.1.51` and answered `HTTP/1.1 200 OK` (see [ansible/README.md](ansible/README.md#load-balancer-metallb)).
- [x] Check that the MetalLB pool does not overlap the router's DHCP range (DHCP is now `192.168.1.20-49`, the pool is `.50-62`).
- [x] Storage: `playbooks/longhorn.yml` installed Longhorn 1.13.1 on the two RK1 nodes (NVMe formatted and mounted at `/var/lib/longhorn`, 2 replicas). A test PVC and pod on the `longhorn` storage class wrote and read back data (see [ansible/README.md](ansible/README.md#storage-longhorn)).
- [x] Re-run `playbooks/longhorn.yml` and confirm `changed=0` on all nodes.
- [x] Heavy workloads on the 16 GB RK1s: `playbooks/k3s.yml` labels the nodes `node-class=heavy` (RK1) and `node-class=light` (CM4), verified and idempotent. Put `nodeSelector: {node-class: heavy}` on databases and other big pods (see [ansible/README.md](ansible/README.md#node-classes)). No taints on purpose, they would block DaemonSets like the MetalLB speaker.
- [x] Decide: single server (tpi-node2) on embedded etcd (`cluster-init: true`), more servers can join later.
- [x] Run `playbooks/k3s.yml` to migrate SQLite to etcd. tpi-node2 has the `etcd` role, all 4 nodes are `Ready`, and `k3s etcd-snapshot save` / `ls` work (see [ansible/README.md](ansible/README.md#etcd-and-snapshots)). The "Unknown flag ... in config.yaml" warnings from `etcd-snapshot` are harmless.
- [x] Run `playbooks/k3s.yml` once more and confirm `changed=0` (the new restart step must not fire when nothing changed).
- [x] Copy the etcd snapshots off tpi-node2: `ansible-playbook playbooks/etcd-backup.yml` takes a snapshot and copies all of them to `~/k3s-snapshots` in WSL (verified, 2 files). Run it now and then (see [ansible/README.md](ansible/README.md#etcd-and-snapshots)).
- [x] Longhorn backup target on the Synology NAS (`diskstation.home.shah.ch` = `192.168.9.22`, share `/volume1/k3s-backup`, NFS 4.0 because the NAS has no 4.1; the pods cannot resolve the name, so the target uses the IP). `backuptargets` shows `AVAILABLE true`, the `daily-backup` job (03:00, keeps 7) exists, and a second run of `playbooks/longhorn.yml` gives `changed=0` (see [ansible/README.md](ansible/README.md#backups-to-the-synology-nas)).
- [x] Tested a Longhorn backup and restore with a throwaway volume: the backup went to the NAS, the restored volume returned the file written before the backup (`backup-ok`).
- [x] Copy the kubeconfig (`/etc/rancher/k3s/k3s.yaml` on tpi-node2) to WSL for `kubectl` from the control node (see [ansible/README.md](ansible/README.md#kubectl-from-wsl)). `kubectl` v1.37.4 is in `~/.local/bin`.

## Known notes

- DietPi (CM4) has no D-Bus, so the reboot task uses `systemctl reboot --force`.
- `/boot/firmware` on the RK1 nodes is FAT: no `backup: true` on tasks that edit files there (the timestamped name is invalid).
- All nodes use UTC (`node_timezone` in `group_vars/all.yml`, set by `playbooks/k3s.yml`).
- `group_vars/` must stay next to the inventory (`ansible/inventory/group_vars/`), or variables are not loaded.
- Ansible ignores `ansible.cfg` on `/mnt/c`. Always work from the clone in the WSL home directory.
- OS images, firmware and `.exe` files are git-ignored (see `.gitignore`).
