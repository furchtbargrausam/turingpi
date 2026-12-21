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



### [DietPi](https://dietpi.com/)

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


## Ansible

### Control node: WSL2 Debian

Cygwin only provides Ansible 2.8, which is too old. Use WSL2 Debian with a current ansible-core instead.

    $ sudo apt update && sudo apt install -y ansible-core python3-netaddr git
    $ mkdir -p ~/.ssh && chmod 700 ~/.ssh
    $ cp /mnt/c/Users/PierceShah/.ssh/id_ed25519{,.pub} ~/.ssh/ && chmod 600 ~/.ssh/id_ed25519
    $ git clone git@github.com:furchtbargrausam/turingpi.git ~/git/turingpi

Clone into the WSL filesystem, not /mnt/c: Ansible ignores `ansible.cfg` in world-writable directories.

Files are in [ansible/](ansible/): config (`ansible.cfg`), inventory (`inventory/hosts.yml`), variables (`inventory/group_vars/all.yml`) and the playbook (`playbooks/k3s.yml`).

### Kubernetes
[k3s](https://k3s.io/)

Topology: server on tpi-node2 (also runs workloads), agents on tpi-node1, tpi-node3 and tpi-node4.
servicelb and local-storage are disabled (use MetalLB/kube-vip and Longhorn/OpenEBS instead).

    $ cd ~/git/turingpi/ansible
    $ eval $(ssh-agent) && ssh-add                  # once per shell, if the key has a passphrase
    $ export K3S_TOKEN="$(openssl rand -hex 32)"   # keep it, needed for re-runs
    $ ansible all -m ping
    $ ansible-playbook playbooks/k3s.yml

The playbook sets cgroup kernel parameters on the CM4 nodes (reboots them if changed), then installs the k3s server and agents.
Pre-flight checks and post-install verification: [ansible/README.md](ansible/README.md).



