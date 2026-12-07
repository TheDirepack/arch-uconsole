#!/usr/bin/env bash
# Install only the host tools needed for the current CI phase.
set -euo pipefail
case "${1:-}" in
    packages)
        packages=(curl libarchive-tools python3 python3-pip python3-wheel python3-setuptools
            python3-packaging cmake make pkg-config fakeroot git patch ninja-build xz-utils
            zstd file systemd gcc g++ binutils gettext libxml-parser-perl ccache)
        case $(uname -m) in
            aarch64) ;;
            x86_64) packages+=(gcc-aarch64-linux-gnu g++-aarch64-linux-gnu binutils-aarch64-linux-gnu qemu-user) ;;
            *) exit 1 ;;
        esac
        ;;
    image)
        packages=(qemu-system-arm curl cpio dosfstools e2fsprogs mtools zstd xz-utils util-linux fdisk
            libarchive-tools python3 systemd desktop-file-utils)
        ;;
    *) echo "Usage: $0 packages|image" >&2; exit 2 ;;
esac
sudo apt-get update
sudo apt-get install -y --no-install-recommends "${packages[@]}"
sudo apt-get clean
df -h "$GITHUB_WORKSPACE"
