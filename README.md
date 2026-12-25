Pierce's TuringPi Lab Environment
=================================

[TuringPi](https://turingpi.com/)

## BMC
Board model
    Turing Pi 2 (v2.4)
Hostname
    turingpi
Daemon version
    v2.3.4
Build time
    17.1.2025, 18:12:52 (3 months ago)
Build version
    v2024.05.1
Buildroot release
    Buildroot 2024.05.1
API version
    v1.1
BMC UI
    v3.3.3

## Hardware

### [TuringPi](https://turingpi.com/)

- TuringPi 2.4
- 8GB SD card on the backside (OS transfer/installation for the CM4 nodes)



### Nodes

1. RaspberryPi CM4 - 8GB RAM, 32GB eMMC
2. Turing RK1 - 16 GB RAM
	- 256GB NVMe M.2 SSD (on the backside)
3. RaspberryPi CM4 - 8GB RAM, 32GB eMMC
4. Turing RK1 - 16 GB RAM
	- 256GB NVMe M.2 SSD (on the backside)
	
#### Hostnames

1. tpi-node1
2. tpi-node2
3. tpi-node3
4. tpi-node4


### [Flashing CM4](https://docs.turingpi.com/docs/raspberry-pi-cm4-flashing-os#flashing-from-a-command-line)


## OS

### [Turing RK1](https://firmware.turingpi.com/turing-rk1/)

- OS: Ubuntu 22.04 LTS (Rockchip kernel 5.10.110).
- Storage: 256 GB NVMe SSD formatted as ext4 and mounted at `/var/lib/longhorn` by Ansible for Longhorn distributed block storage.
- Cgroups: The stock RK1 Ubuntu image enforces cgroup v1 via `systemd.unified_cgroup_hierarchy=0` in `/boot/firmware/ubuntuEnv.txt`. k3s requires cgroup v2, so `playbooks/k3s.yml` automatically removes this parameter and reboots the node.

### [DietPi](https://dietpi.com/)

`ansible/playbooks/flash-nodes.yml` automates the steps below (see [Rebuild from scratch](ansible/README.md#rebuild-from-scratch)). The manual steps stay here as a reference, and `dietpi_settings` in `ansible/inventory/group_vars/cm4.yml` holds the `dietpi.txt` values.

$ tpi flash -n 1 -l -i /mnt/sdcard/images/DietPi_RPi234-ARMv8-Bookworm.img
$ tpi advanced msd --node 1 
$ mount /dev/sda1 /mnt/bootfs (get more info with dmesg)
$ cp /mnt/sdcard/dietpi/dietpi.txt /mnt/bootfs/
$ vi /mnt/bootfs/dietpi.txt (change AUTO_SETUP_NET_HOSTNAME)
$ umount /mnt/bootfs/
$ tpi power -n 1 off
$ tpi power -n 1 on


#### /boot/cmdline.txt
Standard Raspberry Pi OS installations do not start with cgroups enabled. K3S needs cgroups to start the systemd service. 
cgroups can be enabled by appending cgroup_memory=1 cgroup_enable=memory to /boot/firmware/cmdline.txt.
[see also](https://docs.k3s.io/installation/requirements?os=pi)
root=PARTUUID=503f5518-02 rootfstype=ext4 rootwait net.ifnames=0 logo.nologo console=tty1 cgroup_enable=cpuset cgroup_enable=memory cgroup_memory=1

#### /boot/dietpi.txt
changes:
AUTO_SETUP_LOCALE=C.UTF-8
AUTO_SETUP_KEYBOARD_LAYOUT=gb
AUTO_SETUP_TIMEZONE=Europe/Zurich
AUTO_SETUP_NET_WIFI_COUNTRY_CODE=CH
AUTO_SETUP_NET_HOSTNAME=tpi-node3-DietPi
AUTO_SETUP_SSH_SERVER_INDEX=-2
AUTO_SETUP_SSH_PUBKEY=ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPLP8xw2XtNCLiBCJAkxreLE0X4V0Pq6jX+OH1GZa5vP psha@ch.ibm.com
AUTO_SETUP_AUTOMATED=1
[AUTO_SETUP_INSTALL_SOFTWARE_ID](https://github.com/MichaIng/DietPi/wiki/DietPi-Software-list)=0 1 20 69 105 130

#### finaly
sudo apt update
sudo apt upgrade
sudo apt install vim
sudo apt install less


## Network & IP Layout

| Purpose | Range / IP | Notes |
|---|---|---|
| Cluster nodes | `192.168.1.31` – `.34` | `tpi-node1` to `tpi-node4` |
| Router DHCP pool | `192.168.1.20` – `.49` | Managed by router |
| MetalLB address pool | `192.168.1.50` – `.62` | Layer 2 `LoadBalancer` service VIPs |
| Synology NAS backup target | `192.168.9.22` | NFSv4 share `/volume1/k3s-backup` |

## Ansible & Kubernetes

### Control node: WSL2 Debian

Cygwin only provides Ansible 2.8, which is too old. Use WSL2 Debian with a current ansible-core instead.

    $ sudo apt update && sudo apt install -y ansible-core python3-netaddr git
    $ mkdir -p ~/.ssh && chmod 700 ~/.ssh
    $ cp /mnt/c/Users/PierceShah/.ssh/id_ed25519{,.pub} ~/.ssh/ && chmod 600 ~/.ssh/id_ed25519
    $ git clone git@github.com:furchtbargrausam/turingpi.git ~/git/turingpi

Clone into the WSL filesystem, not `/mnt/c`: Ansible ignores `ansible.cfg` in world-writable directories.

### Kubernetes Stack

- **Distribution**: [k3s](https://k3s.io/) v1.37.4+k3s1.
- **Topology**: Single server on `tpi-node2` with embedded etcd (`cluster-init: true`), agents on `tpi-node1`, `tpi-node3`, and `tpi-node4`.
- **Load Balancer**: MetalLB in Layer 2 mode (pool `192.168.1.50-62`). Stock `servicelb` is disabled.
- **Storage**: Longhorn 1.13.1 on RK1 NVMe disks (`/var/lib/longhorn`, 2 replicas). Stock `local-storage` is disabled.
- **Backups**: Recurring daily Longhorn volume snapshots/backups to Synology NAS NFS share (`192.168.9.22:/volume1/k3s-backup`), plus etcd snapshots copied to the same share via Ansible.
- **Node Classes**: `node-class=heavy` (RK1: 16 GB, NVMe) and `node-class=light` (CM4: 8 GB, eMMC).

### Playbooks

Full runbooks, pre-flight checks, and operational verification are documented in [ansible/README.md](ansible/README.md).

| Playbook | Purpose |
|---|---|
| `playbooks/rebuild.yml` | Full rebuild: reflash the nodes, then `site.yml` |
| `playbooks/flash-nodes.yml` | Reflash the nodes (**erases them**) with identity baked into the image |
| `playbooks/site.yml` | The whole stack below on running nodes, plus the kubeconfig for WSL |
| `playbooks/k3s.yml` | Base setup (cgroups, UTC), k3s server (etcd) and agents, node labels |
| `playbooks/metallb.yml` | MetalLB L2 load balancer and IP address pool |
| `playbooks/longhorn.yml` | NVMe partitioning/mounts, Longhorn storage class, NAS backup target |
| `playbooks/etcd-backup.yml` | Trigger on-demand etcd snapshot and copy all snapshots to the NAS share |
| `playbooks/bob-readonly.yml` | Optional restricted read-only diagnostic account for troubleshooting |



