# shellcheck shell=bash
# QEMU guest orchestration, boot partition patching, checkpoint publishing, and
# image packaging for scripts/build-desktop-images.sh.

publish_checkpoint() {
    local work_card=$1 name=$2 key=$3
    printf '%s\n' "$key" > "$work_root/$name.key"
    rm -f -- "$build/$name.key"
    mv -f "$work_card" "$build/$name.img"
    mv -f "$work_root/$name.key" "$build/$name.key"
}

log_phase() {
    local name=$1 start=$2
    local elapsed=$(( SECONDS - start ))
    local mins=$(( elapsed / 60 ))
    local secs=$(( elapsed % 60 ))
    if (( mins > 0 )); then
        printf '[timing] %s: %dm%02ds (%ds)\n' "$name" "$mins" "$secs" "$elapsed"
    else
        printf '[timing] %s: %ds\n' "$name" "$secs"
    fi
}

patch_boot_config() (
    local card=$1 tmp_dir=""
    trap '[[ -n ${tmp_dir:-} ]] && rm -rf -- "$tmp_dir"' EXIT
    tmp_dir=$(mktemp -d "$work_root/config.XXXXXX")
    mcopy -o -i "$card@@1048576" ::config.txt ::cmdline.txt "$tmp_dir/" < /dev/null
    python3 "$repo/scripts/images/configure-aio-boot" "$module" "$tmp_dir"
    mcopy -o -i "$card@@1048576" "$tmp_dir/config.txt" "$tmp_dir/cmdline.txt" :: < /dev/null
)

run_guest() (
    local profile=$1 card=$2
    local run_dir=""
    trap '[[ -n ${run_dir:-} ]] && rm -rf -- "$run_dir"' EXIT
    run_dir=$(mktemp -d "$work_root/run-$profile.XXXXXX")
    cp -a "$payload_template/." "$run_dir/"

    local stage_img="$run_dir/stage-$profile.img"
    local stage_start=$SECONDS
    prepare_host_stage "$profile" "$stage_img"
    log_phase "host-stage:$profile" "$stage_start"
    if [[ $disposable == 1 ]]; then
        # Stage disk already contains these archives. Keep the frozen DBs.
        rm -rf -- "$dl/pacman-pkg" "$dl/sysroot-pkgs"
        df -h "$build"
    fi

    touch "$run_dir/payload/has-stage"
    printf '%s\n' "$profile" > "$run_dir/payload/profile"

    local -a qemu_drives=(
        -drive "file=$stage_img,if=none,id=stage,format=raw"
        -device virtio-blk-device,drive=stage
    )
    if [[ -n ${UCONSOLE_SKIP_HOST_PREFETCH:-} ]]; then
        local cache="$build/cache.img"
        if [[ ! -s $cache ]]; then
            truncate -s 8G "$cache"
            mkfs.ext4 -q -F "$cache"
        fi
        touch "$run_dir/payload/external-cache"
        qemu_drives+=(
            -drive "file=$cache,if=none,id=cache,format=raw"
            -device virtio-blk-device,drive=cache
        )
    fi
    qemu_drives+=(
        -drive "file=$build/modloop-virt,if=none,id=modules,format=raw,readonly=on"
        -device virtio-blk-device,drive=modules
        -drive "file=$card,if=none,id=card,format=raw,cache=unsafe,discard=unmap"
        -device virtio-blk-device,drive=card
    )

    cp "$build/initramfs-virt" "$run_dir/initramfs"
    (
        cd "$run_dir"
        find build-init payload -print0 | cpio --null -o -H newc
    ) >> "$run_dir/initramfs"

    local vm_start=$SECONDS
    local -a accel=(-cpu cortex-a72 -accel tcg,thread=multi,tb-size=512)
    case ${UCONSOLE_VM_ACCEL:-auto} in
        auto|kvm)
            if [[ $(uname -m) == aarch64 && -r /dev/kvm && -w /dev/kvm ]]; then
                accel=(-cpu host -accel kvm)
            elif [[ ${UCONSOLE_VM_ACCEL:-auto} == kvm ]]; then
                echo 'KVM requires accessible /dev/kvm on ARM64.' >&2; return 1
            fi ;;
        tcg) ;;
        *) echo 'Invalid UCONSOLE_VM_ACCEL' >&2; return 2 ;;
    esac
    local -a qemu_cmd=(
        timeout "${UCONSOLE_VM_TIMEOUT:-240m}" qemu-system-aarch64
        -M virt "${accel[@]}"
        -smp "$vm_cpus" -m "$vm_mem_mb"
        -display none -serial stdio -monitor none -no-reboot
        -kernel "$build/vmlinuz-virt" -initrd "$run_dir/initramfs"
        -append 'console=ttyAMA0 rdinit=/build-init loglevel=3'
        "${qemu_drives[@]}"
        -netdev user,id=net -device virtio-net-device,netdev=net
        -device virtio-rng-device
    )
    if (( effective_parallel )) && [[ $profile != base && $profile != core ]]; then
        "${qemu_cmd[@]}" < /dev/null 2>&1 \
            | tee "$build/$profile.log" \
            | sed -u "s/^/[$profile] /"
    else
        "${qemu_cmd[@]}" < /dev/null 2>&1 | tee "$build/$profile.log"
    fi
    log_phase "vm:$profile" "$vm_start"
    # A serial marker can be lost during guest shutdown. Require a durable
    # success record and a clean staging filesystem instead.
    bash "$repo/scripts/images/verify-guest-result" "$stage_img" "$profile"
)

# The upstream FAT32 partition starts at 1 MiB and spans 512 MiB.
# Clear any dirty flag inherited from the base before publishing an image.
check_boot_partition() (
    local card=$1 boot=""
    trap '[[ -n ${boot:-} ]] && rm -f -- "$boot"' EXIT
    boot=$(mktemp "$work_root/boot.XXXXXX.img")
    dd if="$card" of="$boot" bs=1M skip=1 count=512 conv=sparse status=none
    if ! fsck.fat -n "$boot"; then
        fsck.fat -a "$boot" || [[ $? == 1 ]]
        fsck.fat -n "$boot"
        dd if="$boot" of="$card" bs=1M seek=1 conv=notrunc status=none
    fi
)

package_image_output() (
    local profile=$1 card=$2
    local phase_start=$SECONDS
    local image="uconsole-$module-$profile.img"
    trap 'rm -f -- "$output/$image.part.$$" "$output/$image.xz.part.$$" "$output/$image.xz.sha256.part.$$"' EXIT

    sfdisk --verify "$card"

    if (( ! no_raw )); then
        cp --reflink=auto --sparse=always "$card" "$output/$image.part.$$"
    fi

    if (( ! no_compress )); then
        # The ARM64 BCJ filter turns branch targets into absolute offsets
        # before LZMA2 sees them, which is worth a few percent on a rootfs
        # full of AArch64 executables. It only affects compression; any xz
        # can decompress the stream.
        local -a xz_args=(--arm64 --lzma2="preset=6" -T"$xz_threads")
        if (( fast_compress )); then
            xz_args=(--arm64 --lzma2="preset=1" -T"$xz_threads")
        fi
        xz "${xz_args[@]}" -c "$card" \
            | tee "$output/$image.xz.part.$$" \
            | sha256sum \
            | awk -v f="$image.xz" '{print $1 "  " f}' > "$output/$image.xz.sha256.part.$$"
    fi

    if (( ! no_raw )); then
        mv "$output/$image.part.$$" "$output/$image"
    fi
    if (( ! no_compress )); then
        mv "$output/$image.xz.part.$$" "$output/$image.xz"
        mv "$output/$image.xz.sha256.part.$$" "$output/$image.xz.sha256"
    fi
    log_phase "package:$profile" "$phase_start"
)

build_desktop_profile() {
    local profile=$1
    local phase_start=$SECONDS
    local card="$build/$module-$profile.img"
    local work_card="$work_root/$module-$profile.work.img"
    if [[ $disposable == 1 ]]; then
        mv "$build/$module-core.img" "$work_card"
    else
        cp --reflink=auto --sparse=always "$build/$module-core.img" "$work_card"
    fi
    run_guest "$profile" "$work_card"
    check_boot_partition "$work_card"
    mv "$work_card" "$card"
    log_phase "desktop:$profile" "$phase_start"
    package_image_output "$profile" "$card"
    if [[ $disposable == 1 ]]; then rm -f -- "$card"; fi
}

prepare_host_artifacts() {
    local need_vm=0
    if (( need_base_build || need_core_build || ${#desktop_profiles[@]} > 0 )); then
        need_vm=1
    fi

    local host_prep_start=$SECONDS
    if (( need_vm )); then
        download "$virt_url/vmlinuz-virt" "$build/vmlinuz-virt"
        download "$virt_url/initramfs-virt" "$build/initramfs-virt"
        download "$virt_url/modloop-virt" "$build/modloop-virt"
        prepare_payload_template
    fi
    if (( need_base_build )); then
        download "$base_url" "$build/$module-base-$base_tag.img.zst"
        download "$base_url.sha256" "$build/$module-base-$base_tag.img.zst.sha256"
        (cd "$build" && sha256sum -c <(awk -v f="$module-base-$base_tag.img.zst" '{print $1 "  " f}' "$module-base-$base_tag.img.zst.sha256"))
        if [[ ! -s $build/$module-base-$base_tag.img ]]; then
            zstd -d --sparse "$build/$module-base-$base_tag.img.zst" -o "$work_root/base.img"
            mv "$work_root/base.img" "$build/$module-base-$base_tag.img"
        fi
    fi
    log_phase "host-prep" "$host_prep_start"
}

build_base_checkpoint() {
    local base_start=$SECONDS
    if [[ $module == cm4 ]]; then
        mkdir -p "$build/firmware"
        rm -f "$build/firmware/config.txt"
        mcopy -o -i "$build/$module-base-$base_tag.img@@1048576" ::config.txt "$build/firmware/"
        if [[ ! -s $build/firmware/bootcode.bin ]]; then
            "$repo/scripts/fix-boot-firmware.sh" --module cm4 "$build/firmware"
        fi
    fi
    if [[ $disposable == 1 ]]; then
        rm -f -- "$build/$module-base-$base_tag.img.zst"
        mv "$build/$module-base-$base_tag.img" "$work_root/$module-common.work.img"
    else
        cp --reflink=auto --sparse=always "$build/$module-base-$base_tag.img" "$work_root/$module-common.work.img"
    fi
    truncate -s "$image_size" "$work_root/$module-common.work.img"
    printf ', +\n' | sfdisk -N 2 --no-reread "$work_root/$module-common.work.img"
    if [[ $module == cm4 ]]; then
        mcopy -o -i "$work_root/$module-common.work.img@@1048576" \
            "$build/firmware/"*.elf "$build/firmware/"*.dat "$build/firmware/"*.bin ::
    fi
    run_guest base "$work_root/$module-common.work.img"
    publish_checkpoint "$work_root/$module-common.work.img" "$module-common" "$base_key"
    log_phase "base" "$base_start"
}

build_core_checkpoint() {
    local core_start=$SECONDS
    local core_card="$work_root/$module-core.work.img"
    if [[ $disposable == 1 ]]; then
        mv "$build/$module-common.img" "$core_card"
    else
        cp --reflink=auto --sparse=always "$build/$module-common.img" "$core_card"
    fi
    truncate -s "$image_size" "$core_card"
    printf ', +\n' | sfdisk -N 2 --no-reread "$core_card"
    patch_boot_config "$core_card"
    run_guest core "$core_card"
    check_boot_partition "$core_card"
    publish_checkpoint "$core_card" "$module-core" "$core_key"
    log_phase "core" "$core_start"
}

build_desktop_profiles() {
    local -a pids=() pid_profiles=()
    local parallel_failed=0
    local profile i

    if (( parallel_desktops && ! effective_parallel && ${#desktop_profiles[@]} > 1 )); then
        printf 'Note: --parallel disabled because UCONSOLE_SKIP_HOST_PREFETCH uses shared cache.img\n' >&2
    fi
    if (( effective_parallel )); then
        for profile in "${desktop_profiles[@]}"; do
            build_desktop_profile "$profile" &
            pids+=("$!")
            pid_profiles+=("$profile")
        done
        for i in "${!pids[@]}"; do
            if ! wait "${pids[$i]}"; then
                printf 'Desktop profile build failed: %s\n' "${pid_profiles[$i]}" >&2
                parallel_failed=1
            fi
        done
        if (( parallel_failed )); then
            exit 1
        fi
    else
        for profile in "${desktop_profiles[@]}"; do
            build_desktop_profile "$profile"
        done
    fi
}
