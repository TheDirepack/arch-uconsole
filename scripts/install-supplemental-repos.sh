#!/usr/bin/env bash
# Configure ordinary signed supplemental pacman repositories.
# --stage runs on either build host; activation runs only on target ARM64.
set -euo pipefail
repos=(archlinuxcn arch4edu blackarch)
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)

stage() (
    local dest=$1 work name upstream revision expected filename suffix actual
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    mkdir -p "$dest/etc/pacman.d/uconsole-repos" "$dest/usr/share/uconsole-repos/keyrings"
    for name in "${repos[@]}"; do
        install -m644 "$script_dir/../config/image/core/etc/pacman.d/uconsole-repos/$name.conf" \
            "$dest/etc/pacman.d/uconsole-repos/$name.conf"
    done
    # Pin the upstream commit AND the exact Git blob IDs, including empty
    # revocation files. No unsigned package or trust-all bootstrap.
    while read -r name upstream revision suffix expected; do
        filename="$name$suffix"
        curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
            "https://raw.githubusercontent.com/$upstream/$revision/$filename" -o "$work/$filename"
        actual=$({ printf 'blob %s\0' "$(stat -c %s "$work/$filename")"; cat "$work/$filename"; } | sha1sum)
        [[ ${actual%% *} == "$expected" ]] || {
            printf 'Keyring content mismatch: %s\n' "$filename" >&2; exit 1;
        }
        install -m644 "$work/$filename" "$dest/usr/share/uconsole-repos/keyrings/$filename"
    done <<'KEYRINGS'
archlinuxcn archlinuxcn/archlinuxcn-keyring 0d182e4ebada5532649c16e264394ec345411c5f .gpg 386c4360c62403161868f42eb5f9ba1eed26b1dd
archlinuxcn archlinuxcn/archlinuxcn-keyring 0d182e4ebada5532649c16e264394ec345411c5f -trusted d8748ee1828a7006eb0f4edac7721cdd0c6b21f4
archlinuxcn archlinuxcn/archlinuxcn-keyring 0d182e4ebada5532649c16e264394ec345411c5f -revoked 44a71b39d55ad7b0a15542a4096d47def44f814c
arch4edu arch4edu/keyring 4900f8cd6549d5eab545f05501942cc43718cca1 .gpg 8c33ad6c5886554315a2e60f1859a948443b18d0
arch4edu arch4edu/keyring 4900f8cd6549d5eab545f05501942cc43718cca1 -trusted 603e506b71a143f90602cc851fb3c45a3a162652
arch4edu arch4edu/keyring 4900f8cd6549d5eab545f05501942cc43718cca1 -revoked e69de29bb2d1d6434b8b29ae775ad8c2e48c5391
blackarch BlackArch/blackarch-keyring e5bb520ae0b43e2df2ce8cfba3d34750d5e15b22 .gpg c9eede6ec342b02d4875bd4a5fc0e1d050ecc558
blackarch BlackArch/blackarch-keyring e5bb520ae0b43e2df2ce8cfba3d34750d5e15b22 -trusted 2cbaaa934044e01fdb9a8c4d9a0adae30d1e38e7
blackarch BlackArch/blackarch-keyring e5bb520ae0b43e2df2ce8cfba3d34750d5e15b22 -revoked a968bf72250e0960df896253a257eca0ba199e94
KEYRINGS
)

populate() (
    local name=$1 src=$2 dir=/usr/share/pacman/keyrings suffix
    local -a created=()
    trap 'if (( ${#created[@]} )); then rm -f -- "${created[@]}"; fi' EXIT
    # Installed native keyring packages remain authoritative after bootstrap.
    if pacman -Q "$name-keyring" >/dev/null 2>&1; then
        pacman-key --populate "$name"
        return
    fi
    mkdir -p "$dir"
    for suffix in .gpg -trusted -revoked; do
        [[ -f "$src/$name$suffix" ]]
        if [[ -e "$dir/$name$suffix" ]]; then
            printf 'Existing unowned keyring file: %s\n' "$dir/$name$suffix" >&2
            exit 1
        fi
    done
    for suffix in .gpg -trusted -revoked; do
        created+=("$dir/$name$suffix")
        install -m644 "$src/$name$suffix" "$dir/$name$suffix"
    done
    pacman-key --populate "$name"
    # Remove only temporary, unowned files. The actual trust database persists;
    # pacman can install its normal keyring packages without file conflicts.
)

enable() (
    local src=$1 name include config=/etc/pacman.conf configured
    [[ $EUID == 0 && $(uname -m) == aarch64 ]] || {
        echo 'Run repository activation as root on an aarch64 Arch Linux ARM system.' >&2; exit 1;
    }
    configured=$(pacman-conf --config "$config" --repo-list)
    for name in "${repos[@]}"; do
        if grep -Fxq "$name" <<<"$configured"; then
            printf 'Repository already configured: %s\n' "$name"
            continue
        fi
        populate "$name" "$src/usr/share/uconsole-repos/keyrings"
        if [[ $src != / ]]; then
            install -Dm644 "$src/etc/pacman.d/uconsole-repos/$name.conf" \
                "/etc/pacman.d/uconsole-repos/$name.conf"
        fi
        include="Include = /etc/pacman.d/uconsole-repos/$name.conf"
        printf '\n%s\n' "$include" >> "$config"
    done
    pacman-conf --config "$config" --repo-list
)

case "${1:-}" in
    --stage)
        [[ $# == 2 ]]; stage "$2" ;;
    --enable-staged)
        [[ $# == 1 ]]; enable / ;;
    '')
        [[ $# == 0 && $EUID == 0 && $(uname -m) == aarch64 ]] || {
            echo 'Run as root on an aarch64 Arch Linux ARM system.' >&2; exit 1;
        }
        work=$(mktemp -d)
        trap 'rm -rf -- "$work"' EXIT
        stage "$work"
        enable "$work"
        echo 'Run: pacman -Syu --needed archlinuxcn-keyring arch4edu-keyring blackarch-keyring'
        ;;
    *) echo "Usage: $0 [--stage DEST|--enable-staged]" >&2; exit 2 ;;
esac
