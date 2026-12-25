#!/bin/bash
# check-images.sh - check for newer CM4 (DietPi) and RK1 (Ubuntu) OS images and download them.
#
# usage: scripts/check-images.sh [-c|--check] [-k|--insecure] [-h|--help]
#   -c, --check     only report what is newer, download nothing
#   -k, --insecure  skip TLS certificate verification (firmware.turingpi.com has had an expired certificate)
#
# Images go to cm4/ and rk1/ in this repository (both are git-ignored).
# Needs: bash, curl, sha256sum, date, stat. Works from WSL, also on /mnt/c.

set -euo pipefail

# DietPi releases to track. File name is DietPi_RPi234-ARMv8-<release>.img.xz
DIETPI_RELEASES=(Bookworm Trixie)
DIETPI_URL=https://dietpi.com/downloads/images
# RK1 Ubuntu flavor to track: server or desktop
RK1_FLAVOR=server
RK1_URL=https://firmware.turingpi.com/turing-rk1/ubuntu_22.04_rockchip_linux

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CHECK_ONLY=0
CURL=(curl --fail --silent --show-error --location --retry 3 --connect-timeout 15)

error() {
  echo "ERROR: $*" >&2
  exit 1
}

usage() {
  sed -n '2,9p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

# Print the Last-Modified header of a URL as epoch seconds.
remote_mtime() {
  local lm
  lm=$("${CURL[@]}" --head "$1" | tr -d '\r' | grep -i '^last-modified:' | tail -n1 | cut -d' ' -f2-) || true
  [ -n "$lm" ] || error "no Last-Modified header from $1"
  date -d "$lm" +%s
}

# Print the sha256 for an image, read from "<url>.sha256".
remote_sha256() {
  "${CURL[@]}" "$1.sha256" | awk 'NR==1 {print $1}'
}

# Print the file names linked from an Apache directory listing.
list_dir() {
  "${CURL[@]}" "$1/" | sed -n 's/.*<a href="\([^"?]*\)".*/\1/p'
}

# download <url> <dest>: download to <dest>.part, verify sha256, then move into place.
download() {
  local url=$1 dest=$2 expected actual
  expected=$(remote_sha256 "$url")
  [ -n "$expected" ] || error "no sha256 for $url"
  # -R sets the file time to the remote Last-Modified, used by the next check
  "${CURL[@]}" --progress-bar --remote-time --output "$dest.part" "$url"
  actual=$(sha256sum "$dest.part" | awk '{print $1}')
  if [ "$actual" != "$expected" ]; then
    rm -f "$dest.part"
    error "sha256 mismatch for $url (expected $expected, got $actual)"
  fi
  mv "$dest.part" "$dest"
  echo "  downloaded and verified: $dest"
}

check_dietpi() {
  local release file url dest remote local_mtime
  for release in "${DIETPI_RELEASES[@]}"; do
    file=DietPi_RPi234-ARMv8-$release.img.xz
    url=$DIETPI_URL/$file
    dest=$ROOT/cm4/$file
    echo "CM4: $file"
    remote=$(remote_mtime "$url")
    if [ -f "$dest" ]; then
      local_mtime=$(stat -c %Y "$dest")
      if [ "$remote" -le "$local_mtime" ]; then
        echo "  up to date"
        continue
      fi
      echo "  newer upstream: $(date -d "@$remote" '+%F %T') > local $(date -d "@$local_mtime" '+%F %T')"
    else
      echo "  not downloaded yet"
    fi
    [ "$CHECK_ONLY" -eq 1 ] || download "$url" "$dest"
  done
}

check_rk1() {
  local latest file local_latest newest
  echo "RK1: Ubuntu $RK1_FLAVOR"
  latest=$(list_dir "$RK1_URL" | grep -E '^v[0-9]+(\.[0-9]+)*/$' | sort -V | tail -n1 | tr -d '/') || true
  [ -n "$latest" ] || error "no version directory found at $RK1_URL (TLS certificate error? see --insecure)"
  file=$(list_dir "$RK1_URL/$latest" | grep -E "^ubuntu-.*-preinstalled-$RK1_FLAVOR-arm64-turing-rk1_$latest\\.img\\.xz\$" | head -n1) || true
  [ -n "$file" ] || error "no $RK1_FLAVOR image in $RK1_URL/$latest"

  # Newest local image of this flavor, by the version in the file name
  local_latest=$(find "$ROOT/rk1" -maxdepth 1 -name "ubuntu-*-preinstalled-$RK1_FLAVOR-arm64-turing-rk1_v*.img.xz" -printf '%f\n' | sort -V | tail -n1)
  if [ -z "$local_latest" ]; then
    echo "  not downloaded yet, latest upstream is $latest"
  elif [ "$local_latest" = "$file" ]; then
    echo "  up to date ($latest)"
    return
  else
    newest=$(printf '%s\n%s\n' "$local_latest" "$file" | sort -V | tail -n1)
    if [ "$newest" != "$file" ]; then
      echo "  local $local_latest is newer than upstream $file, nothing to do"
      return
    fi
    echo "  newer upstream: $file (local: $local_latest)"
  fi
  [ "$CHECK_ONLY" -eq 1 ] && return
  download "$RK1_URL/$latest/$file" "$ROOT/rk1/$file"
  "${CURL[@]}" --output "$ROOT/rk1/$file.sha256" "$RK1_URL/$latest/$file.sha256"
}

while [ $# -gt 0 ]; do
  case $1 in
    -c|--check) CHECK_ONLY=1 ;;
    -k|--insecure) CURL+=(--insecure) ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; error "unknown option: $1" ;;
  esac
  shift
done

mkdir -p "$ROOT/cm4" "$ROOT/rk1"
check_dietpi
check_rk1
