# Scripts

## check-images.sh

Checks for newer OS images for the CM4 and RK1 nodes and downloads them. Images land in `cm4/` and `rk1/` (git-ignored).

- CM4: DietPi images listed in `DIETPI_RELEASES` (default `Bookworm` and `Trixie`). A download happens when the upstream `Last-Modified` is newer than the local file.
- RK1: the latest version directory on `firmware.turingpi.com` (Ubuntu 22.04 `server` image). A download happens when its version is newer than the newest local file.
- Every download goes to a `.part` file, is checked against the upstream `.sha256`, and only then moved into place.

Run it from WSL (it also works from `/mnt/c`), no Ansible needed:

```bash
cd /mnt/c/Users/PierceShah/ibmdev/github/repos/turingpi
bash scripts/check-images.sh --check   # report only
bash scripts/check-images.sh           # check and download
```

`firmware.turingpi.com` currently serves an expired TLS certificate, so the RK1 check fails. If you accept the risk, add `--insecure`. The `.sha256` comes from the same server, so it does not protect against a tampered download in that case.

## tpi-tmux.sh

Opens synchronized SSH panes to all four nodes. Run it from inside tmux.
