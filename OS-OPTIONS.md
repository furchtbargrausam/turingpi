Unifying the TuringPi Lab OS
============================

Current state: the two RaspberryPi CM4 nodes run DietPi and the two Turing RK1 nodes run the Turing/Rockchip image (see [README.md](README.md)). k3s works on this mix, but each OS needs its own handling in Ansible (for example, where the cgroup kernel parameters live).

This document compares the two paths to one common OS on all four nodes (tpi-node1..4).

## Why a common OS

The benefit is operational, not functional. k3s runs on mixed OSes as long as each node meets its requirements (cgroups, kernel modules, iptables).

A common OS gives you:

- One Ansible code path, with no per-OS `when:` branches.
- One set of paths, logging and known quirks to debug.
- One release lifecycle and patch cadence.
- One reproducible rebuild procedure per node.

It does not change performance or k3s features, and the CM4 (Broadcom, eMMC) and RK1 (RK3588, NVMe) still need different images and flashing steps. The CM4 and RK1 also keep different kernels, so kernel-level differences are narrowed, not removed.

If the current mixed setup passes the playbook, the migration can be deferred. If nodes are being reflashed anyway (for example the RK1s), choosing the common OS then costs almost nothing extra.

## Option comparison

| Option | CM4 | RK1 | Verdict |
|---|---|---|---|
| Ubuntu Server 24.04 LTS arm64 | Official Raspberry Pi image | Turing's Ubuntu 24.04 Rockchip image (kernel 6.1) | Path A |
| Talos Linux | Supported (Raspberry Pi series; verify on the Turing Pi 2 carrier) | Supported (Image Factory, "Turing RK1") | Path B |
| Armbian (Debian 13 / Ubuntu 24.04) | Not a target | RK1 builds available | Not a common OS |
| DietPi | Works | Not an official RK1 target | Current state, not common |
| Raspberry Pi OS Lite | Works | No RK1 image | Not a common OS |

## Path A: Ubuntu Server 24.04 + k3s

Keep the current k3s design and Ansible playbook, and standardise the OS underneath.

### Benefits

- Keeps k3s and the existing work in [ansible/](ansible/) (topology: server on tpi-node2, agents on tpi-node1/3/4).
- Familiar OS: SSH, `apt`, systemd. Debugging is the usual Linux workflow.
- Lightweight control plane, which suits the 8 GB CM4 nodes.
- Ubuntu 24.04 is supported until 2029.
- Ubuntu has the widest support for Longhorn and OpenEBS prerequisites.

### Drawbacks

- The OS is mutable, so configuration drift is possible.
- Kernel differences between the Raspberry Pi and Rockchip builds remain.

### Required changes

- **cgroups on the CM4:** on Ubuntu the file is `/boot/firmware/cmdline.txt`, not `/boot/cmdline.txt` as in the DietPi notes. Check what the kernel already enables before relying on the playbook's reboot step. The Rockchip image has cgroups enabled by default.
- **Flashing:** the `tpi flash` and `tpi advanced msd` workflow still applies. Ubuntu uses cloud-init (`user-data` on the boot partition) for hostname, user and SSH key, which replaces the `dietpi.txt` edits. RK1: `tpi flash -n <node> -i <image>`.
- **Flannel:** the CM4 image may need `linux-modules-extra-raspi` for VXLAN. Install it if flannel fails to start.
- **Playbook:** update the cgroup task for the new file path and add cloud-init handling to the README.

## Path B: Talos Linux (upstream Kubernetes, no k3s)

Replace both the OS and k3s with Talos Linux, an immutable, API-managed OS that runs upstream Kubernetes.

### Benefits

- Truly identical nodes: no shell, no SSH, no package manager, nothing to drift. Only the hardware overlay differs between CM4 and RK1.
- No per-OS Ansible. The OS is configured declaratively through `talosctl`.
- Image-based upgrades with rollback, and quick wipe and reinstall.
- Small attack surface and low OS overhead.
- Built-in cluster bootstrap (etcd, certificates, control-plane HA).

### Drawbacks

- **It is not k3s.** The existing `k3s.yml` playbook, the k3s topology and the servicelb/local-storage settings no longer apply. This is a rebuild, not a swap.
- Upstream Kubernetes with etcd uses more RAM and I/O than k3s. The 16 GB RK1s are fine. The 8 GB CM4 nodes with eMMC are tighter, so use them as workers.
- No SSH. Debugging uses `talosctl logs`, `dmesg` and `read`, which has a learning curve.
- The CM4 install on the Turing Pi 2 carrier needs more manual work and is unverified for this setup.
- Storage needs system extensions in the Talos image (Longhorn needs `iscsi-tools`; OpenEBS and Rook have their own prerequisites).

### Required changes

- Build images in the Talos Image Factory: "Turing RK1" for the RK1s, the Raspberry Pi image for the CM4s.
- RK1: flash to eMMC, or boot from USB/NVMe (needs the `sbc-rockchip` SPI image on the eMMC).
- Replace the k3s playbook with Talos machine configs and `talosctl` bootstrap. Suggested roles: control plane on an RK1 (tpi-node2), the other RK1 as worker, CM4s as workers.
- Keep MetalLB/kube-vip and choose a storage layer that works with Talos extensions.

## Decision guide

| If you want | Choose |
|---|---|
| To keep k3s and the existing Ansible work | Path A: Ubuntu 24.04 + k3s |
| A familiar Linux workflow with SSH | Path A |
| To learn Kubernetes operations and immutable infrastructure | Path B: Talos |
| Minimal per-node drift and API-driven OS management | Path B |
| The lightest control plane on the CM4s | Path A |

The first step for either path is to run the existing playbook against the current mixed setup. If it passes, there is no urgency to migrate.

## Sources

- [Turing Pi 2.5 supported compute modules](https://turingpi.com/product/turing-pi-2-5)
- [Armbian Turing RK1 builds](https://www.armbian.com/boards/turing-rk1)
- [Sidero: Talos on Turing RK1](https://docs.siderolabs.com/talos/v1.13/platform-specific-installations/single-board-computers/turing_rk1)
- [k3s requirements (Raspberry Pi)](https://docs.k3s.io/installation/requirements?os=pi)
