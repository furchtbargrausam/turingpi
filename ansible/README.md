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

## Playbooks & Setup Order

To provision or update the complete cluster stack, run the playbooks in this order:

| Step | Playbook | Purpose | Notes |
|---|---|---|---|
| 1 | `playbooks/k3s.yml` | Base OS setup (cgroups, UTC), k3s server (embedded etcd), agents, node classes | Reboots nodes if kernel parameters change |
| 2 | `playbooks/metallb.yml` | MetalLB L2 load balancer (`192.168.1.50-62`) | Installs controller & speakers DaemonSet |
| 3 | `playbooks/longhorn.yml` | NVMe setup, Longhorn storage class & Synology NAS backups | Mounts `/var/lib/longhorn` on RK1 nodes |
| 4 | `playbooks/etcd-backup.yml` | On-demand etcd snapshot & copy to the NAS | Writes to `etcd-snapshots` on the `k3s-backup` NFS share |
| 5 | `playbooks/bob-readonly.yml` | Optional restricted read-only diagnostic account | Sudo whitelist for troubleshooting |

Steps 1 to 4 and the kubeconfig for WSL run together as `playbooks/site.yml`. To also reflash the nodes first, see [Rebuild from scratch](#rebuild-from-scratch).

## Initial Run

```bash
# Generate and save the cluster token for reproducibility
export K3S_TOKEN="$(openssl rand -hex 32)"
echo "$K3S_TOKEN" > ~/.k3s-token && chmod 600 ~/.k3s-token

# For subsequent runs, load the existing token:
# export K3S_TOKEN="$(cat ~/.k3s-token)"

ansible-playbook playbooks/k3s.yml
```

The CM4 and RK1 nodes reboot automatically if their kernel command line was modified.

## Post-install verification

```bash
ssh ubuntu@tpi-node2 kubectl get nodes -o wide      # expect 4 nodes in Ready
ssh ubuntu@tpi-node2 kubectl get pods -A            # kube-system pods Running (no servicelb, no local-path-provisioner)
```

On the CM4 nodes, `cat /proc/cmdline` should include `cgroup_enable=cpuset cgroup_enable=memory cgroup_memory=1`.

## Rebuild from scratch

Besides seating the modules in the slots, a rebuild is automated. `playbooks/flash-nodes.yml` writes a fresh OS image to the nodes and `playbooks/site.yml` installs the stack on top.

| Playbook | What it does |
|---|---|
| `playbooks/flash-nodes.yml` | Reflashes the selected nodes. **Erases them.** Asks you to type `flash` first. |
| `playbooks/site.yml` | k3s, MetalLB, Longhorn with NAS backups, etcd snapshot, kubeconfig in `~/.kube/config`. Safe to run again. |
| `playbooks/rebuild.yml` | Both, in this order. |

How `flash-nodes.yml` works, one node after the other (the BMC SD card is too small for two images):

1. It unpacks the image from `cm4/` or `rk1/`, without root, and writes the identity into the FAT boot partition of a copy. DietPi gets `dietpi.txt` (hostname, SSH key, software IDs, see `dietpi_settings` in `group_vars/cm4.yml`). The RK1 gets cloud-init `user-data` with hostname and SSH key. The `ubuntu` user and its passwordless sudo come from the image itself.
2. It copies the image to the BMC SD card and runs `tpi flash -l`, then power cycles the node. The BMC cannot take large images over the network, so the SD card is used, as in the manual steps.
3. It forgets the old SSH host keys and waits until the node answers with your key. On DietPi it also waits for the first-boot installation to finish.
4. For a single agent, it removes the old node from the cluster first (the old node and its password secret would make k3s reject the new one).

### Before the first rebuild

Once, in WSL:

```bash
sudo apt install mtools xz-utils fdisk openssh-client
ssh-copy-id root@turingpi                      # the BMC must accept your key without a password
ssh root@turingpi 'mountpoint /mnt/sdcard'     # the SD card must be mounted (else: mount /dev/mmcblk0p1 /mnt/sdcard)
```

Copy the images into the clone you run Ansible from. They are git-ignored. The CM4 image is downloaded and checked against its SHA256 if it is missing. The RK1 image is not downloaded, because `firmware.turingpi.com` has an expired certificate. Download it in a browser.

```bash
cp /mnt/c/Users/PierceShah/ibmdev/github/repos/turingpi/cm4/DietPi_RPi234-ARMv8-Bookworm.img.xz ~/git/turingpi/cm4/
cp /mnt/c/Users/PierceShah/ibmdev/github/repos/turingpi/rk1/ubuntu-22.04.3-preinstalled-server-arm64-turing-rk1_v1.33.img.xz ~/git/turingpi/rk1/
```

The image names and the public key (`~/.ssh/id_ed25519.pub`) are set in `group_vars/all.yml`, `cm4.yml` and `rk1.yml`.

### Run it

```bash
export K3S_TOKEN="$(cat ~/.k3s-token)"
eval $(ssh-agent) && ssh-add

# One CM4 agent first (tpi-node1 or 3), as it holds no Longhorn data. The nodes keep their IP and name.
ansible-playbook playbooks/flash-nodes.yml --limit tpi-node3
ansible-playbook playbooks/site.yml

# Everything: all four nodes, a few hours (RK1 images take about an hour each to write)
ansible-playbook playbooks/rebuild.yml
ansible-playbook playbooks/rebuild.yml -e wipe_nvme=true    # also erase the NVMe disks, all Longhorn data is lost
```

`tpi-node2` is the k3s server. It can only be reflashed together with all other nodes (no `--limit`), because the agents would keep its old certificates. The play refuses otherwise.

### What a rebuild does not bring back

- **Workloads and volumes.** A new cluster is empty. Restore the etcd snapshot from the NAS (`etcd-snapshots` on the `k3s-backup` share) and the Longhorn volumes from their NAS backups. This is not automated yet.
- **NVMe data.** A reflash leaves the NVMe disks as they are, and `longhorn.yml` refuses to use a disk that holds anything. Use `-e wipe_nvme=true` to start with empty disks.
- **The `bob` account** (needs your key passphrase) and **`cm4-baseline.yml`** (not run against the nodes yet). Run them by hand afterwards.

### Status

The image editing, the upload and the play logic were tested against the real DietPi and RK1 images, with a local directory standing in for the BMC. The first real reflash has not been done. Items to watch on it:

- **RK1 first boot.** The image is set up to read cloud-init data from its `system-boot` partition, and the play writes `user-data` there. If the node does not come up with your key, connect a serial console (`tpi uart get -n 2`) and check `cloud-init status`.
- **DietPi first boot.** The play waits for `/boot/dietpi/.install_stage` to read `2`. If your DietPi version uses another file, it warns after 30 minutes and continues. Adjust `dietpi_stage_file`.
- **Host names.** The nodes must get their names (and IPs `192.168.1.31` to `.34`) from your router's DHCP and DNS, as today.

## kubectl from WSL

The kubeconfig holds cluster admin credentials. Keep it in `~/.kube/config` in WSL and never commit it. The server writes it with mode `0644` (`write-kubeconfig-mode` in `group_vars/all.yml`), so no sudo is needed.

```bash
mkdir -p ~/.kube && chmod 700 ~/.kube
ssh ubuntu@tpi-node2 cat /etc/rancher/k3s/k3s.yaml \
  | sed 's/127\.0\.0\.1/tpi-node2/' > ~/.kube/config
chmod 600 ~/.kube/config

kubectl get nodes -o wide      # expect 4 nodes in Ready
```

If `kubectl` is missing, install it without sudo (use the server version, within one minor is fine):

```bash
mkdir -p ~/.local/bin
curl -fL -o ~/.local/bin/kubectl "https://dl.k8s.io/release/v1.37.4/bin/linux/amd64/kubectl"
chmod +x ~/.local/bin/kubectl
export PATH="$HOME/.local/bin:$PATH"   # add to ~/.bashrc if not already on the PATH
```

## Node classes

`playbooks/k3s.yml` labels the RK1 nodes `node-class=heavy` (16 GB, NVMe) and the CM4 nodes `node-class=light`. Heavy workloads (databases, anything that needs RAM or fast disk) opt in with a `nodeSelector`. There are no taints on purpose, because they would block DaemonSets (for example the MetalLB speaker) and need a toleration in every pod.

```yaml
spec:
  nodeSelector:
    node-class: heavy
```

```bash
kubectl get nodes -L node-class
```

## Storage (Longhorn)

`local-storage` is disabled in k3s, so `playbooks/longhorn.yml` installs Longhorn on the two RK1 nodes only. It does this in two plays:

1. On the RK1 nodes: loads `iscsi_tcp`, installs `open-iscsi` and `nfs-common`, disables `multipathd` (it grabs Longhorn's block devices), and starts `iscsid`. It formats the empty NVMe disk (`longhorn_disk`) as ext4 with the label `longhorn` and mounts it at `/var/lib/longhorn`. **This erases the disk if it is empty and refuses to touch it if it holds anything else.** The eMMC root disk is not used for volumes.
2. On the server: labels the RK1 nodes with `node.longhorn.io/create-default-disk=true` and writes a `HelmChart` into `/var/lib/rancher/k3s/server/manifests/`. The built-in k3s helm controller installs it, so no `helm` binary is needed.

Longhorn components and disks exist only on the labeled nodes. The default storage class `longhorn` keeps 2 replicas (one per RK1). A pod that uses a Longhorn volume must therefore run on tpi-node2 or tpi-node4 (set `nodeSelector` on the pod).

```bash
ansible-playbook playbooks/longhorn.yml --syntax-check
ansible-playbook playbooks/longhorn.yml     # the first run pulls images, allow 5-10 minutes

kubectl -n longhorn-system get pods -o wide
kubectl get storageclass                    # longhorn (default)
ssh ubuntu@tpi-node2 df -h /var/lib/longhorn
```

Test with a throwaway volume, then remove it:

```bash
kubectl apply -f - <<'EOF'
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: lh-test
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: longhorn
  resources:
    requests:
      storage: 1Gi
---
apiVersion: v1
kind: Pod
metadata:
  name: lh-test
spec:
  nodeSelector:
    node.longhorn.io/create-default-disk: "true"
  containers:
    - name: busybox
      image: busybox
      command: ["sh", "-c", "echo ok > /data/test && cat /data/test && sleep 3600"]
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: lh-test
EOF
kubectl wait --for=condition=Ready pod/lh-test --timeout=180s
kubectl logs lh-test                        # expect: ok
kubectl delete pod,pvc lh-test
```

### Backups to the Synology NAS

Longhorn replicas are not backups. `playbooks/longhorn.yml` also sets the backup target (`longhorn_backup_target`) to an NFS share on the NAS and creates a recurring job `daily-backup` (`longhorn_backup_cron`, keeps `longhorn_backup_retain` backups). The job is in the `default` group, so it covers every volume that has no recurring jobs of its own.

Prepare the NAS once, in DSM:

1. Control Panel > File Services > NFS: enable NFS, and set the maximum NFS protocol to **NFSv4.1**. Longhorn needs NFSv4.
2. Control Panel > Shared Folder: create a folder named `k3s-backup` (the path becomes `/volume1/k3s-backup`). Turn off the recycle bin for it.
3. Edit the folder > NFS Permissions > Create: server IP `192.168.1.0/26` (the network address, not a node address; or one rule per node, `.31` to `.34`), privilege Read/Write, Squash **Map all users to admin**, Security `sys`, and allow connections from non-privileged ports.

Check from a node that the share is visible, then run the playbook:

```bash
ssh ubuntu@tpi-node2 showmount -e diskstation.home.shah.ch
ansible-playbook playbooks/longhorn.yml --syntax-check
ansible-playbook playbooks/longhorn.yml
kubectl -n longhorn-system get backuptargets      # AVAILABLE should be true
kubectl -n longhorn-system get recurringjobs
```

`longhorn_backup_target` uses the NAS IP, not its host name: the Longhorn manager pods mount the share from inside the cluster, and they could not resolve `diskstation.home.shah.ch` (the nodes could). Give the NAS a fixed address (DHCP reservation) so the IP does not change. Do not set a retention policy on the share itself, Longhorn manages the backup files.

Test a backup and a restore with a throwaway volume (create it as in the test above, write data, then):

```bash
kubectl -n longhorn-system get volumes             # note the volume name (pvc-...)
```

In the Longhorn UI (or with a `Backup` resource) create a backup of that volume, then restore it into a new volume and read the data back. The UI is not exposed yet, so use `kubectl -n longhorn-system port-forward svc/longhorn-frontend 8080:80` and open `http://localhost:8080` from a machine that can run `kubectl`.

## etcd and snapshots

The server uses embedded etcd (`cluster-init: true` in `group_vars/all.yml`). The first run after this change migrates the SQLite data and restarts k3s once, so the API is unavailable for a short time. Workloads keep running on the agents. Run the playbook from WSL:

```bash
export K3S_TOKEN="$(cat ~/.k3s-token)"
ansible-playbook playbooks/k3s.yml
```

Verify:

```bash
kubectl get nodes                                    # all 4 Ready
ssh ubuntu@tpi-node2 sudo k3s etcd-snapshot save     # one snapshot now
ssh ubuntu@tpi-node2 sudo k3s etcd-snapshot ls       # snapshots (also every 12 h, 5 kept)
```

Snapshots are in `/var/lib/rancher/k3s/server/db/snapshots` on tpi-node2. They do not survive the loss of that node's disk, so copy them elsewhere now and then. `playbooks/etcd-backup.yml` takes a snapshot and copies all snapshots to the `etcd-snapshots` folder on the `k3s-backup` NFS share on the NAS, the same share Longhorn backs up to (see [Backups to the Synology NAS](#backups-to-the-synology-nas) for the NAS setup). The play mounts the share on tpi-node2 only while it copies. Snapshots already on the share are skipped, and none are deleted from the share, so prune old ones by hand. The play does not restart k3s:

```bash
ansible-playbook playbooks/etcd-backup.yml
ssh ubuntu@tpi-node2 'sudo mount -t nfs4 192.168.9.22:/volume1/k3s-backup /mnt && ls -l /mnt/etcd-snapshots; sudo umount /mnt'
```

## Load balancer (MetalLB)

`servicelb` is disabled in k3s, so `playbooks/metallb.yml` installs MetalLB in layer 2 mode. Services of type `LoadBalancer` get an IP from `metallb_address_pool` in `group_vars/all.yml` (default `192.168.1.50-192.168.1.62`). The pool must be outside the router's DHCP range and not used by any device.

```bash
ansible-playbook playbooks/metallb.yml --syntax-check
ansible-playbook playbooks/metallb.yml

kubectl -n metallb-system get pods                  # controller and 4 speakers Running
kubectl -n metallb-system get ipaddresspools,l2advertisements
```

Test with a throwaway service, then remove it:

```bash
kubectl create deployment lb-test --image=nginx
kubectl expose deployment lb-test --port=80 --type=LoadBalancer
kubectl get svc lb-test                             # EXTERNAL-IP from the pool
curl http://<EXTERNAL-IP>
kubectl delete svc,deployment lb-test
```

## Read-only diagnostic access for Bob

A separate account `bob` on every node, so diagnostics don't need your own key. It has no password and no group memberships. Its key is restricted (`restrict,pty`, optional `from=`), and its sudo rights are the fixed whitelist in [`playbooks/files/bob-readonly.sudoers`](playbooks/files/bob-readonly.sudoers): `journalctl` for k3s/k3s-agent/kernel, `systemctl status|is-active k3s*`, `ss -ltnp`, `ufw status`. There is deliberately no `kubectl`, because `get secrets` would expose cluster secrets.

```bash
# 1. Dedicated key (not your personal one)
ssh-keygen -t ed25519 -f ~/.ssh/bob_tpi -C "bob-tpi-readonly"

# 2. Create the account (optionally restrict the source address of the key)
ansible-playbook playbooks/bob-readonly.yml
ansible-playbook playbooks/bob-readonly.yml -e bob_allowed_from=<WSL-or-PC-IP>

# 3. Separate agent with a time-limited key (type the passphrase yourself)
eval "$(ssh-agent -a ~/.ssh/bob-agent.sock)"
ssh-add -t 2h ~/.ssh/bob_tpi

# 4. Check the access
SSH_AUTH_SOCK=~/.ssh/bob-agent.sock ssh bob@tpi-node2 'sudo journalctl --no-pager -n 100 -u k3s'
```

The key is forgotten after 2 hours (`-t 2h`). Remove the account when finished:

```bash
ansible-playbook playbooks/bob-readonly.yml -e bob_state=absent
```

Sudo only matches the exact command lines in the whitelist, so always use the same arguments (`--no-pager -n 100 -u k3s`).

### Using your personal key next to the Bob agent

Each `ssh-agent` is its own process with its own socket, and a shell uses the one that `SSH_AUTH_SOCK` points to. You can therefore run a personal agent in the same WSL session without touching the Bob agent:

```bash
eval "$(ssh-agent -a ~/.ssh/personal-agent.sock)"
ssh-add ~/.ssh/id_ed25519          # your personal key
```

- Always use a different socket path. Running `ssh-agent -a` on `~/.ssh/bob-agent.sock` replaces the Bob agent.
- Check which agent a shell uses: `echo $SSH_AUTH_SOCK; ssh-add -l`. Switch back to Bob with `export SSH_AUTH_SOCK=~/.ssh/bob-agent.sock`.
- Run `ansible-playbook` with `SSH_AUTH_SOCK` pointing at your personal agent. The Bob key is only authorized for the `bob` user, not for `ubuntu` or `dietpi`.
- Bob always sets `SSH_AUTH_SOCK=~/.ssh/bob-agent.sock` explicitly, so it never uses your personal agent.
- Stop an agent with `SSH_AGENT_PID=<pid> ssh-agent -k` (without `SSH_AGENT_PID`, `ssh-agent -k` stops the agent of the current shell).

## Known notes and gotchas

- **RK1 cgroup v1**: The stock Ubuntu 22.04 RK1 image forces cgroup v1 (`systemd.unified_cgroup_hierarchy=0` in `/boot/firmware/ubuntuEnv.txt`), causing the k3s kubelet to crashloop. `playbooks/k3s.yml` strips this parameter and reboots RK1 nodes automatically.
- **FAT filesystem in `/boot/firmware`**: The RK1 boot partition is FAT32 and rejects timestamped backup filenames. Ansible tasks editing files here must not use `backup: true`.
- **DietPi D-Bus**: DietPi on CM4 does not run D-Bus; reboots use `systemctl reboot --force`.
- **Timezone**: All nodes are configured to UTC via `node_timezone` in `group_vars/all.yml`.
- **Group Variables**: `group_vars/` must reside directly next to the inventory (`ansible/inventory/group_vars/`) to be loaded by Ansible.
- **Longhorn NAS resolution**: Longhorn manager pods running inside the cluster cannot resolve local LAN DNS names (`diskstation.home.shah.ch`). `longhorn_backup_target` uses the static IP (`192.168.9.22`) and NFSv4.0.

