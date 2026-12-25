# CM4 baseline: first run

Keeps the two DietPi CM4 nodes (`tpi-node1`, `tpi-node3`) configured identically. The play is [`ansible/playbooks/cm4-baseline.yml`](../ansible/playbooks/cm4-baseline.yml) and its settings are in [`ansible/inventory/group_vars/cm4.yml`](../ansible/inventory/group_vars/cm4.yml).

Run everything from the WSL2 Debian control node (see the main [README](../README.md)).

## Before the first run

The play has not been run against the nodes yet. Some assumptions about DietPi could not be verified.

1. Sync the repo into the WSL clone, so that `playbooks/cm4-baseline.yml` and `inventory/group_vars/cm4.yml` exist:

   ```bash
   cd ~/git/turingpi && git pull
   cd ansible
   ```

2. Unlock the SSH key (once per shell, if it has a passphrase) and check the nodes are reachable:

   ```bash
   eval $(ssh-agent) && ssh-add
   ansible cm4 -m ping                  # expect pong from tpi-node1 and tpi-node3
   ansible cm4 -b -m command -a "id -u" # expect 0 on both
   ```

   If `tpi-node1` does not resolve, fix DNS or `/etc/hosts` first.

3. Verify the assumptions the play makes about DietPi:

   ```bash
   ansible cm4 -b -m shell -a 'grep -E "^Include" /etc/ssh/sshd_config; ls /boot/config.txt /etc/default/locale /etc/default/keyboard; systemctl is-active ssh systemd-timesyncd systemd-journald'
   ```

   | Check | Expected | If it fails |
   |---|---|---|
   | `Include /etc/ssh/sshd_config.d/*.conf` | Printed | The play stops at its guard task. Add the `Include` line to `sshd_config`, or skip the SSH hardening |
   | `/boot/config.txt` | File exists | Change the `path` in the play (DietPi may use `/boot/firmware/config.txt`) |
   | `ssh` | `active` | A different service name (for example Dropbear) means SSH hardening does not apply. Adjust the `Reload sshd` handler |
   | `systemd-timesyncd` | `active` (or `inactive` under `CONFIG_NTP_MODE=2`) | The play enforces `CONFIG_NTP_MODE=4` and starts `systemd-timesyncd`. If another NTP client is in use, adjust the NTP tasks and handler |
   | `systemd-journald` | `active` | Unexpected on DietPi. Check the logging mode (DietPi-RAMlog) |

4. Confirm your public key is in `~dietpi/.ssh/authorized_keys` on both nodes. The play disables password login for SSH.

## First run

Start with one node and a dry run. Only some changes are simulated faithfully in check mode (`--check` requires `python3-apt`, which a normal run installs automatically, or install it first with `ansible cm4 -b -m raw -a 'apt-get update && apt-get install -y python3-apt'`).

```bash
ansible-playbook playbooks/cm4-baseline.yml --check --diff --limit tpi-node3
ansible-playbook playbooks/cm4-baseline.yml --limit tpi-node3
```

Check the node, then run both:

```bash
ssh dietpi@tpi-node3 'cat /etc/timezone; sudo /sbin/sysctl vm.swappiness; sudo systemctl is-active ssh systemd-timesyncd'
ansible-playbook playbooks/cm4-baseline.yml
```

Open a second SSH session before the SSH change is applied, so a mistake cannot lock you out.

## Expect

- The nodes reboot if a `/boot/config.txt` line changed (Wi-Fi, Bluetooth and audio are disabled).
- `baseline_apt_upgrade: true` runs a `dist-upgrade` on every run. A new kernel only takes effect after a reboot, which the play does not force.
- The first run changes much. Later runs should report `changed=0`.

## Compare the nodes afterwards

```bash
ansible-playbook playbooks/cm4-baseline.yml --check --diff    # drift check, expect no changes
ansible-playbook playbooks/cm4-baseline.yml --tags report     # kernel and DietPi version per node
```

## Assumed values to review

- NTP servers: `0` to `3.ch.pool.ntp.org`
- journald limits: `50M` (system and runtime)
- sysctl: `vm.swappiness=10`, `fs.inotify.max_user_instances=512`
- Packages: `vim`, `less`, `htop`, `curl`, `iotop`, `nfs-common`
