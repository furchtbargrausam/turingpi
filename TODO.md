# TODO

Status as of 2026-12-25. Work from WSL Debian in `~/git/turingpi/ansible` (see [ansible/README.md](ansible/README.md)).

## Current state

- **Cluster is fully healthy and operational**:
  - k3s v1.37.4+k3s1 (single server on `tpi-node2` with embedded etcd, 3 agents on `tpi-node1`, `tpi-node3`, `tpi-node4`).
  - MetalLB Layer 2 load balancer installed (`192.168.1.50-62` pool).
  - Longhorn 1.13.1 active across both RK1 NVMe disks (`/var/lib/longhorn`, 2 replicas).
  - Longhorn recurring daily backups to Synology NAS NFS share (`192.168.9.22:/volume1/k3s-backup`) verified.
  - etcd snapshots copied to the NAS share (`etcd-snapshots` folder) via `playbooks/etcd-backup.yml` (not yet run against the NAS, see Next Steps).
  - Node classes configured: `node-class=heavy` (RK1) and `node-class=light` (CM4).
  - Read-only diagnostic access for Bob active and verified.
- Full setup instructions and operational runbooks are documented in [README.md](README.md) and [ansible/README.md](ansible/README.md).

## Completed Milestones

- [x] Fix k3s server crashlooping on RK1 (remove `systemd.unified_cgroup_hierarchy=0` in `/boot/firmware/ubuntuEnv.txt`).
- [x] Enhance playbook robustness (poll `/readyz`, verify CM4 cgroup parameters, enforce UTC timezone, ensure idempotency).
- [x] Configure read-only diagnostic `bob` account and sudo whitelist (`playbooks/bob-readonly.yml`).
- [x] Pin k3s version (`v1.37.4+k3s1`) in `group_vars/all.yml`.
- [x] Deploy & test MetalLB L2 load balancer (`playbooks/metallb.yml`).
- [x] Format RK1 NVMe SSDs and deploy Longhorn distributed storage (`playbooks/longhorn.yml`).
- [x] Configure & test Longhorn NFS backup target on Synology NAS (`192.168.9.22:/volume1/k3s-backup`).
- [x] Migrate k3s SQLite datastore to embedded etcd (`cluster-init: true`).
- [x] Implement off-node etcd snapshot backup automation (`playbooks/etcd-backup.yml`).
- [x] Label nodes by capability (`node-class=heavy` / `light`).
- [x] Configure WSL `kubectl` admin access from control node.

## Future / Next Steps

- [ ] Run `playbooks/etcd-backup.yml` once and check that snapshots appear in `etcd-snapshots` on the NAS share; consider pruning old snapshots there.
- [ ] Deploy Ingress Controller / TLS Certificate Management (e.g. cert-manager).
- [ ] Deploy cluster monitoring / observability stack (e.g. Prometheus / Grafana).
- [ ] Deploy initial homelab workloads and services.
