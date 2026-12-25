# Turing RK1: Node Setup & Hardware Reference

Documentation for the two Turing RK1 compute nodes (`tpi-node2`, `tpi-node4`) installed in Slots 2 and 4 of the Turing Pi 2.4 cluster.

## Hardware Specifications

- **SoC**: Rockchip RK3588 (8-core 64-bit: 4x Cortex-A76 @ up to 2.4 GHz + 4x Cortex-A55 @ up to 1.8 GHz)
- **NPU**: 6 TOPS Neural Processing Unit
- **RAM**: 16 GB LPDDR4x
- **Onboard Storage**: 32 GB eMMC 5.1 (OS root `/`)
- **Expansion Storage**: 256 GB M.2 NVMe SSD (mounted on bottom slot, dedicated to Longhorn at `/var/lib/longhorn`)
- **OS**: Ubuntu 22.04 LTS (kernel `5.10.110-rockchip-rk3588`)
- **SSH User**: `ubuntu` (passwordless sudo configured)

| Node | Slot | Hostname | IP | Cluster Role | Node Class |
|---|---|---|---|---|---|
| 2 | Slot 2 | `tpi-node2` | `192.168.1.32` | k3s server (embedded etcd), Longhorn storage node | `heavy` |
| 4 | Slot 4 | `tpi-node4` | `192.168.1.34` | k3s agent, Longhorn storage node | `heavy` |

## Flashing & Initial Setup

The Turing Pi BMC CLI (`tpi`) is used to flash the eMMC storage of the RK1 modules.

[`ansible/playbooks/flash-nodes.yml`](../ansible/playbooks/flash-nodes.yml) does the flashing and the first-boot setup below for you (see [Rebuild from scratch](../ansible/README.md#rebuild-from-scratch)). It writes cloud-init `user-data` (hostname and your SSH key) into the `system-boot` partition of the image, so `ssh-copy-id` and the sudo file are not needed. The manual steps stay here as a reference.

```bash
# Flash Node 2 and Node 4 with the Turing RK1 Ubuntu image
tpi flash -n 2 -i /mnt/sdcard/images/turing-rk1-ubuntu-22.04.img
tpi flash -n 4 -i /mnt/sdcard/images/turing-rk1-ubuntu-22.04.img

# Power cycle nodes after flashing
tpi power -n 2 off && tpi power -n 2 on
tpi power -n 4 off && tpi power -n 4 on
```

On first boot:
1. Connect via SSH using default user `ubuntu` (password `ubuntu`).
2. Install your authorized SSH public key:
   ```bash
   ssh-copy-id ubuntu@tpi-node2
   ssh-copy-id ubuntu@tpi-node4
   ```
3. Enable passwordless sudo for `ubuntu` on both nodes:
   ```bash
   echo "ubuntu ALL=(ALL) NOPASSWD:ALL" | sudo tee /etc/sudoers.d/ubuntu-nopasswd
   ```

## Boot Environment & Cgroup Configuration

The RK1 bootloader reads `/boot/firmware/ubuntuEnv.txt` on the FAT32 boot partition:

- **cgroup v2 Requirement**: The stock Turing RK1 Ubuntu image includes `systemd.unified_cgroup_hierarchy=0` in `extraargs`, which forces cgroup v1. Because k3s kubelet requires cgroup v2, this parameter must be removed.
- **Ansible Automation**: [`ansible/playbooks/k3s.yml`](../ansible/playbooks/k3s.yml) strips `systemd.unified_cgroup_hierarchy=0` automatically and reboots the RK1 nodes.
- **FAT Partition Note**: Ansible file tasks modifying `/boot/firmware` must not use `backup: true` because FAT filesystems reject timestamped backup file extensions.

## NVMe Storage (Longhorn)

Each RK1 node hosts a 256 GB NVMe SSD on its bottom M.2 slot (`/dev/nvme0n1`):

- Provisioned via [`ansible/playbooks/longhorn.yml`](../ansible/playbooks/longhorn.yml).
- Formatted as `ext4` with filesystem label `longhorn` and mounted at `/var/lib/longhorn`.
- Used by Longhorn for distributed 2-replica persistent block storage.
- Workloads targeting Longhorn persistent volumes must schedule on the RK1 nodes using `nodeSelector: {node-class: heavy}` or `nodeSelector: {node.longhorn.io/create-default-disk: "true"}`.

## Ansible Management

Run plays from the WSL control node inside `~/git/turingpi/ansible`:

```bash
# Check connectivity
ansible rk1 -m ping

# Run k3s setup (configures cgroup v2, UTC, server/agent, and heavy node-class label)
ansible-playbook playbooks/k3s.yml

# Provision NVMe disks and deploy Longhorn
ansible-playbook playbooks/longhorn.yml
```
