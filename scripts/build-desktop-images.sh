#!/usr/bin/env bash
# Assemble the flashable CM4 core and desktop images in an ARM64 provisioning VM.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
build=${UCONSOLE_BUILD_DIR:-"$repo/.image-build"}
output=${UCONSOLE_IMAGE_DIR:-"$repo/images"}
image_size=${UCONSOLE_IMAGE_SIZE:-28G}
base_tag=v2026.07.04
base_url="https://github.com/wdkdot/uconsole-arch/releases/download/$base_tag/uconsole-arch-cm4.img.zst"
virt_url=https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/aarch64/netboot

profiles=("$@")
if (( ${#profiles[@]} == 0 )); then
    profiles=(core plasma-bigscreen niri-dux)
fi
for profile in "${profiles[@]}"; do
    case $profile in
        core|plasma-bigscreen|niri-dux) ;;
        *) printf 'Unknown image profile: %s\n' "$profile" >&2; exit 2 ;;
    esac
done

mkdir -p "$build" "$output"
build=$(realpath "$build")
output=$(realpath "$output")
exec 9>"$build/.lock"
flock -n 9

download() {
    local url=$1 destination=$2
    if [[ ! -s $destination ]]; then
        curl -fsSL --retry 3 --retry-delay 2 "$url" -o "$destination.part"
        mv "$destination.part" "$destination"
    fi
}

download "$base_url" "$build/cm4-base.img.zst"
download "$base_url.sha256" "$build/cm4-base.img.zst.sha256"
(cd "$build" && sha256sum -c <(awk '{print $1 "  cm4-base.img.zst"}' cm4-base.img.zst.sha256))
download "$virt_url/vmlinuz-virt" "$build/vmlinuz-virt"
download "$virt_url/initramfs-virt" "$build/initramfs-virt"
download "$virt_url/modloop-virt" "$build/modloop-virt"

if [[ ! -s $build/cm4-base.img ]]; then
    zstd -d "$build/cm4-base.img.zst" -o "$build/cm4-base.img.part"
    mv "$build/cm4-base.img.part" "$build/cm4-base.img"
fi

payload=$(mktemp -d "$build/payload.XXXXXX")
trap 'rm -rf -- "$payload"' EXIT
mkdir "$payload/payload"
cp "$repo/scripts/images/guest-init" "$payload/build-init"
cp "$repo/scripts/images/"{provision,configure-graphical-login,install-apps,install-dux-companions,install-mepo,install-sdr,install-satdump,build-sdr-packages,niri-mimeapps.list,common-packages.txt,sdr-packages.txt,plasma-packages.txt,niri-packages.txt,niri.kdl,rotate-panel,rotate-panel.desktop} "$payload/payload/"
cp -a "$repo/scripts/sdr" "$repo/config/aio-v2" "$payload/payload/"
cp "$repo/config/keyd-default.conf" "$repo/config/keyring/org.freedesktop.secrets.service" "$payload/payload/"
steamos="$payload/payload/steamos"
mkdir -p "$steamos/scripts" "$steamos/config/steamos"
cp "$repo/scripts/"{install,refresh}-steamos-repos.sh "$steamos/scripts/"
cp "$repo/config/steamos-aarch64-pacman.conf" "$steamos/config/"
cp "$repo/config/steamos/"{steamos-repos.service,steamos-repos.timer} "$steamos/config/steamos/"

run_guest() {
    local profile=$1 card=$2
    local cache="$build/cache.img"
    if [[ ! -s $cache ]]; then
        truncate -s 8G "$cache"
        mkfs.ext4 -q -F "$cache"
    fi
    touch "$payload/payload/external-cache"
    printf '%s\n' "$profile" > "$payload/payload/profile"
    cp "$build/initramfs-virt" "$payload/initramfs"
    (
        cd "$payload"
        find build-init payload -print0 | cpio --null -o -H newc
    ) >> "$payload/initramfs"

    timeout "${UCONSOLE_VM_TIMEOUT:-240m}" qemu-system-aarch64 -M virt -cpu cortex-a72 -smp "${UCONSOLE_VM_CPUS:-2}" -m "${UCONSOLE_VM_MEMORY:-1536}" \
        -display none -serial stdio -monitor none -no-reboot -kernel "$build/vmlinuz-virt" -initrd "$payload/initramfs" \
        -append 'console=ttyAMA0 rdinit=/build-init loglevel=3' \
        -drive "file=$cache,if=none,id=cache,format=raw" -device virtio-blk-device,drive=cache \
        -drive "file=$build/modloop-virt,if=none,id=modules,format=raw,readonly=on" \
        -device virtio-blk-device,drive=modules \
        -drive "file=$card,if=none,id=card,format=raw" -device virtio-blk-device,drive=card \
        -netdev user,id=net -device virtio-net-device,netdev=net \
        -device virtio-rng-device < /dev/null 2>&1 | tee "$build/$profile.log"
    tr -d "\r" < "$build/$profile.log" | grep -x "UCONSOLE_IMAGE_BUILD_OK"
}

# The upstream FAT32 partition starts at 1 MiB and spans 512 MiB.
# Clear any dirty flag inherited from the base before publishing an image.
check_boot_partition() {
    local card=$1 boot="$payload/boot.img"
    dd if="$card" of="$boot" bs=1M skip=1 count=512 conv=sparse status=none
    if ! fsck.fat -n "$boot"; then
        fsck.fat -a "$boot" || [[ $? == 1 ]]
        fsck.fat -n "$boot"
        dd if="$boot" of="$card" bs=1M seek=1 conv=notrunc status=none
    fi
    rm -f -- "$boot"
}

if [[ ! -s $build/cm4-common.img ]]; then
    mkdir -p "$build/firmware"
    # The pinned upstream image starts its FAT partition at sector 2048.
    rm -f "$build/firmware/config.txt"
    mcopy -o -i "$build/cm4-base.img@@1048576" ::config.txt "$build/firmware/"
    if [[ ! -s $build/firmware/bootcode.bin ]]; then
        "$repo/scripts/fix-boot-firmware.sh" "$build/firmware"
    fi
    cp -a "$build/firmware" "$payload/payload/"
    cp --reflink=auto --sparse=always "$build/cm4-base.img" "$build/cm4-common.work.img"
    truncate -s "$image_size" "$build/cm4-common.work.img"
    printf ', +\n' | sfdisk -N 2 --no-reread "$build/cm4-common.work.img"
    run_guest base "$build/cm4-common.work.img"
    mv "$build/cm4-common.work.img" "$build/cm4-common.img"
    rm -rf -- "$payload/payload/firmware"
fi

core_card="$build/cm4-core.work.img"
cp --reflink=auto --sparse=always "$build/cm4-common.img" "$core_card"
truncate -s "$image_size" "$core_card"
printf ', +\n' | sfdisk -N 2 --no-reread "$core_card"
run_guest core "$core_card"
check_boot_partition "$core_card"
mv "$core_card" "$build/cm4-core.img"

for profile in "${profiles[@]}"; do
    card="$build/cm4-$profile.img"
    if [[ $profile != core ]]; then
        work_card="$build/cm4-$profile.work.img"
        cp --reflink=auto --sparse=always "$build/cm4-core.img" "$work_card"
        run_guest "$profile" "$work_card"
        check_boot_partition "$work_card"
        mv "$work_card" "$card"
    fi
    sfdisk --verify "$card"
    image="uconsole-cm4-$profile.img"
    cp --reflink=auto --sparse=always "$card" "$output/$image.part"
    zstd -q -T2 -f "$card" -o "$output/$image.zst.part"
    mv "$output/$image.part" "$output/$image"
    mv "$output/$image.zst.part" "$output/$image.zst"
    (
        cd "$output"
        sha256sum "$image.zst" > "$image.zst.sha256.part"
        mv "$image.zst.sha256.part" "$image.zst.sha256"
    )
done
