# AGENTS.md

Guidance for Bob and other agents working in this repository.

## Project

Ansible automation and notes for a Turing Pi 2.4 homelab running k3s. See [README.md](README.md) for hardware and OS setup, [ansible/README.md](ansible/README.md) for runbooks, and [TODO.md](TODO.md) for current state and next steps (read it first, it records the open problem).

| Node | Hostname | Hardware | OS | SSH user | Inventory group |
|---|---|---|---|---|---|
| 1 | `tpi-node1` | RPi CM4, 8 GB | DietPi | `dietpi` | `cm4`, `k3s_agents` |
| 2 | `tpi-node2` | Turing RK1, 16 GB, NVMe | Ubuntu 22.04 | `ubuntu` | `rk1`, `k3s_server` |
| 3 | `tpi-node3` | RPi CM4, 8 GB | DietPi | `dietpi` | `cm4`, `k3s_agents` |
| 4 | `tpi-node4` | Turing RK1, 16 GB, NVMe | Ubuntu 22.04 | `ubuntu` | `rk1`, `k3s_agents` |

## Layout

- `ansible/` - `ansible.cfg`, `inventory/hosts.yml`, `inventory/group_vars/{all,cm4}.yml`, `playbooks/` (`k3s.yml`, `cm4-baseline.yml`, `bob-readonly.yml`, `files/bob-readonly.sudoers`).
- `scripts/` - helper scripts (`tpi-tmux.sh` opens synchronized SSH panes to all nodes).
- `cm4/`, `rk1/`, `firmware/`, `tpi/` - OS images, firmware and the `tpi` CLI. Large binaries, git-ignored (only `cm4/README.md` and `rk1/README.md` are tracked). Do not read, edit or commit them.
- `OS-OPTIONS.md` - comparison of OS options for a common image on all nodes.

## Where things run

- Ansible runs from the WSL2 Debian control node in `~/git/turingpi/ansible`, never from `/mnt/c` (Ansible ignores `ansible.cfg` in world-writable directories). The Windows checkout is for editing and git only.
- The shell on the Windows side is PowerShell. Do not try to run `ansible` or `ansible-playbook` there.
- Commands for the user to run in WSL should be given as copy-paste blocks.

## Conventions

- Playbooks and inventory are YAML with 2-space indentation. Keep `group_vars/` next to the inventory (`ansible/inventory/group_vars/`), or variables are not loaded.
- Line endings are LF (`.gitattributes`: `text=auto eol=lf`). Keep shell scripts and sudoers files LF.
- Commit messages use Conventional Commits with a scope (`feat(ansible): ...`, `fix(ansible): ...`, `docs(cm4): ...`).
- Bob may commit changes locally. Pushing (and fetching or pulling) is the user's job: do not run remote git operations, and tell the user when commits are waiting to be pushed.
- Update [TODO.md](TODO.md) when the state of the cluster or the playbooks changes.
- Documentation is plain English, short sentences, commands in fenced code blocks.
- Write temporary files (scratch scripts, commit messages, test output) to `.bob/tmp/` in this project, never to the OS or user temp directory. `.bob/` is git-ignored.

## Things to watch

- DietPi (CM4) has no D-Bus, so reboots use `systemctl reboot --force`.
- CM4 nodes need cgroup parameters in `/boot/cmdline.txt` (path is `cmdline_path` in the inventory). RK1 Ubuntu forces cgroup v1 via `/boot/firmware/ubuntuEnv.txt`, which the `k3s.yml` play removes.
- `servicelb` and `local-storage` are disabled in k3s. Load balancer and storage are still open items.
- `K3S_TOKEN` lives in `~/.k3s-token` in WSL. Reuse it, never generate a new one for a re-run.
- Never write secrets, tokens or private keys into the repository. The DietPi `AUTO_SETUP_SSH_PUBKEY` in the README is a public key only.

## Read-only diagnostic access for Bob

Bob has no access to the cluster by default. When the user has set up the `bob` account (see [ansible/README.md](ansible/README.md#read-only-diagnostic-access-for-bob)):

- Always run `SSH_AUTH_SOCK=~/.ssh/bob-agent.sock ssh bob@<node> '<command>'`, from WSL. Never use the user's personal agent or key.
- Only the whitelisted commands in `ansible/playbooks/files/bob-readonly.sudoers` work, and with exactly these arguments: `sudo journalctl --no-pager -n 100 -u k3s` (or `k3s-agent`, `-k`), `sudo systemctl status|is-active k3s*`, `sudo ss -ltnp`, `sudo ufw status`.
- There is deliberately no `kubectl` for `bob`. Do not try to work around the whitelist.
- Do not run `ansible-playbook` against the nodes without the user's explicit request. Running a playbook can reboot nodes.
