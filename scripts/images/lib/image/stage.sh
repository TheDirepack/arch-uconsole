# shellcheck shell=bash
# Host downloads, payload preparation, and profile staging disk assembly for
# scripts/build-desktop-images.sh.

download() {
    local url=$1 destination=$2
    if [[ ! -s $destination ]]; then
        curl -fsSL --retry 3 --retry-delay 2 "$url" -o "$destination.part.$$"
        mv "$destination.part.$$" "$destination"
    fi
}

download_verified() {
    local url=$1 destination=$2 algo=$3 expected=$4
    download "$url" "$destination"
    printf '%s  %s\n' "$expected" "$destination" | "${algo}sum" -c -
}

prepare_payload_template() {
    rm -rf -- "$payload_template"
    mkdir -p "$payload_template/payload"
    cp "$repo/scripts/images/guest-init" "$payload_template/build-init"
    cp "$repo/scripts/images/configure-aio-boot" "$payload_template/payload/"
    printf '%s\n' "$module" > "$payload_template/payload/module"
    cp "$repo/scripts/images/"{provision,configure-graphical-login,install-apps,install-dux-companions,install-mepo,install-sdr,install-satdump,build-sdr-packages,niri-mimeapps.list,common-packages.txt,sdr-packages.txt,plasma-packages.txt,niri-packages.txt,niri.kdl,rotate-panel,rotate-panel.desktop} \
        "$payload_template/payload/"
    cp -a "$repo/scripts/sdr" "$repo/config/aio-v2" "$payload_template/payload/"
    cp "$repo/config/keyd-default.conf" "$repo/config/keyring/org.freedesktop.secrets.service" \
        "$payload_template/payload/"
    local steamos="$payload_template/payload/steamos"
    mkdir -p "$steamos/scripts" "$steamos/config/steamos"
    cp "$repo/scripts/"{install,refresh}-steamos-repos.sh "$steamos/scripts/"
    cp "$repo/config/steamos-aarch64-pacman.conf" "$steamos/config/"
    cp "$repo/config/steamos/"{steamos-repos.service,steamos-repos.timer} "$steamos/config/steamos/"
}

run_host_prefetch() {
    local profile=$1 stage_dir=$2
    if [[ -n ${UCONSOLE_SKIP_HOST_PREFETCH:-} ]]; then
        return 0
    fi
    if [[ ! -x $repo/scripts/images/host-prefetch-packages ]]; then
        printf 'Missing executable %s (set UCONSOLE_SKIP_HOST_PREFETCH=1 to bypass)\n' \
            "$repo/scripts/images/host-prefetch-packages" >&2
        return 1
    fi
    flock "$build/.prefetch.lock" \
        "$repo/scripts/images/host-prefetch-packages" "$repo" "$build" "$profile" "$stage_dir"
}

stage_satdump_host() (
    local rootfs=$1
    local prefix=/opt/uconsole-satdump
    local debian=https://deb.debian.org/debian/pool/main
    local tmp=""
    trap '[[ -n ${tmp:-} ]] && rm -rf -- "$tmp"' EXIT
    tmp=$(mktemp -d "$work_root/satdump.XXXXXX")
    mkdir -p "$tmp/satdump" "$tmp/debian" \
        "$rootfs$prefix/lib" "$rootfs/usr/lib/satdump/plugins" \
        "$rootfs/usr/share" "$rootfs/usr/local/bin" "$rootfs/usr/local/share/applications"

    unpack_host_deb() {
        local url=$1 file=$2 checksum=$3 destination=$4
        download_verified "$url" "$dl/$file" sha256 "$checksum"
        bsdtar -xOf "$dl/$file" 'data.tar.*' | bsdtar -xf - -C "$destination"
    }

    unpack_host_deb https://github.com/SatDump/SatDump/releases/download/1.2.2/satdump_1.2.2_arm64.deb \
        satdump_1.2.2_arm64.deb 2630490f0673c189383829e5c4c17c44e2f3c2bedb8ee8747af12586ebf6dbb9 "$tmp/satdump"
    unpack_host_deb "$debian/v/volk/libvolk2.5_2.5.2-3_arm64.deb" \
        libvolk2.5_2.5.2-3_arm64.deb abced25af817307578dc6bdde50a689292d3ce78f9976fe8c87a2c15fab614c8 "$tmp/debian"
    unpack_host_deb "$debian/h/hdf5/libhdf5-103-1_1.10.8+repack1-1_arm64.deb" \
        libhdf5-103-1_1.10.8+repack1-1_arm64.deb 7db9bcfeaeeb2a7ce5e98c55b6ff34d6efc0e3e6bffe61ad37a4eaea9d59c1b2 "$tmp/debian"
    unpack_host_deb "$debian/h/hdf5/libhdf5-hl-100_1.10.8+repack1-1_arm64.deb" \
        libhdf5-hl-100_1.10.8+repack1-1_arm64.deb 6bfe7689d619d6d8ed2c806bcf63aff463cfa2f69a82863f5ed759e6eddedd34 "$tmp/debian"
    unpack_host_deb "$debian/a/airspyhf/libairspyhf1_1.6.8-5+b1_arm64.deb" \
        libairspyhf1_1.6.8-5+b1_arm64.deb 4310feefe6fbfcb944657da551a106c5bb63286e0546deab4c4167303a28bf03 "$tmp/debian"

    cp -a "$tmp/debian/usr/lib/aarch64-linux-gnu/"*.so* "$tmp/satdump/usr/lib/"*.so "$rootfs$prefix/lib/"
    cp -a "$tmp/satdump/usr/bin" "$rootfs$prefix/"
    cp -a "$tmp/satdump/usr/share/satdump" "$rootfs/usr/share/"
    local plugin
    for plugin in "$tmp/satdump/usr/lib/satdump/plugins/"*.so; do
        case ${plugin##*/} in
            liblimesdr_sdr_support.so|libusrp_sdr_support.so) continue ;;
        esac
        install -m755 "$plugin" "$rootfs/usr/lib/satdump/plugins/"
    done
    local app
    for app in satdump satdump-ui satdump_sdr_server; do
        cat > "$rootfs/usr/local/bin/$app" <<SCRIPT
#!/bin/sh
export LD_LIBRARY_PATH=$prefix/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}
exec $prefix/bin/$app "\$@"
SCRIPT
        chmod 0755 "$rootfs/usr/local/bin/$app"
    done
    sed 's|^Exec=/usr/bin/satdump-ui|Exec=/usr/local/bin/satdump-ui|' \
        "$tmp/satdump/usr/share/applications/satdump.desktop" > "$rootfs/usr/local/share/applications/satdump.desktop"
)

stage_dux_host() (
    local rootfs=$1
    local releases=https://github.com/duxlabs-dev
    local tmp=""
    trap '[[ -n ${tmp:-} ]] && rm -rf -- "$tmp"' EXIT
    tmp=$(mktemp -d "$work_root/dux.XXXXXX")

    stage_companion() {
        local dux_repo=$1 version=$2 binary=$3 checksum=$4
        local archive="$binary-linux-arm64.tar.gz"
        local destination="$tmp/$dux_repo"
        mkdir -p "$destination"
        download_verified "$releases/$dux_repo/releases/download/v$version/$archive" \
            "$dl/$archive" sha256 "$checksum"
        tar -xzf "$dl/$archive" -C "$destination"
        install -Dm755 "$destination/$binary-linux-arm64" "$rootfs/usr/local/bin/$binary"
    }

    stage_companion dux-search 2.1.1 dsearch 00c9ed0f521c34f22a7a71faae404ccdb89b10ce45f745332127963565798879
    stage_companion dux-calendar 2.1.2 dcal 944bdcfe0908a16cf630d0ded199fe5640bf52497250531d9dd8f9a69f1f0abe
    stage_companion dux-files 2.1.2 dfiles bed5f7e1854770f69463979825f2fde45e6fd746896978db52099e421e059b5f
    stage_companion dux-gop 2.1.1 dgop b63d112508d642bf7fbd55a99704d310a177fe529de39c06894b941ba53aa84f

    local calendar="$tmp/dux-calendar/assets/dev.duxlabs.calendar"
    install -Dm644 "$calendar.desktop" "$rootfs/usr/local/share/applications/dev.duxlabs.calendar.desktop"
    install -Dm644 "$calendar.svg" "$rootfs/usr/local/share/icons/hicolor/scalable/apps/dev.duxlabs.calendar.svg"
    install -Dm644 "$calendar.metainfo.xml" "$rootfs/usr/local/share/metainfo/dev.duxlabs.calendar.metainfo.xml"

    download_verified \
        https://github.com/duxlabs-dev/dux-greeter/releases/download/v2.1.2/dms-greeter-linux-arm64.tar.gz \
        "$dl/dms-greeter-linux-arm64.tar.gz" sha256 \
        621262a97d7065f5451ae175f3d6682e9783b40d94022bab0eda05e41217009f
    tar -xzf "$dl/dms-greeter-linux-arm64.tar.gz" -C "$tmp" dms-greeter-linux-arm64
    install -Dm755 "$tmp/dms-greeter-linux-arm64" "$rootfs/usr/local/bin/dms-greeter"
)

stage_steamos_host() {
    local rootfs=$1
    local upstream=https://holo-packages.steamos.cloud/holo-core-aarch64-preview/mash-20251118.3
    local cache_dir="$dl/steamos"
    local repo_name suffix archive
    mkdir -p "$cache_dir/core" "$cache_dir/extra"
    for repo_name in core extra; do
        for suffix in db files; do
            archive="$cache_dir/$repo_name/steam-$repo_name.$suffix"
            # Use exactly the prefetcher's frozen DB when available.
            if [[ $suffix == db && -z ${UCONSOLE_SKIP_HOST_PREFETCH:-} ]]; then
                install -m644 "$dl/pacman-sync/steam-$repo_name.db" "$archive"
            elif [[ ! -s $archive ]]; then
                curl --fail --silent --show-error --location --retry 2 --max-time 120 \
                    "$upstream/$repo_name/os/aarch64/$repo_name.$suffix" --output "$archive.part.$$"
                tar -tf "$archive.part.$$" >/dev/null
                chmod 0644 "$archive.part.$$"
                mv "$archive.part.$$" "$archive"
            fi
        done
    done
    install -d -m 0755 "$rootfs/var/lib/steamos-repos/core" "$rootfs/var/lib/steamos-repos/extra"
    cp -a "$cache_dir/core/." "$rootfs/var/lib/steamos-repos/core/"
    cp -a "$cache_dir/extra/." "$rootfs/var/lib/steamos-repos/extra/"
    install -d -m 0755 "$rootfs/var/lib/pacman/sync"
    install -m 0644 "$cache_dir/core/steam-core.db" "$cache_dir/extra/steam-extra.db" "$rootfs/var/lib/pacman/sync/"
    install -Dm644 "$repo/config/steamos-aarch64-pacman.conf" "$rootfs/etc/pacman.d/steamos-aarch64.conf"
    install -Dm755 "$repo/scripts/refresh-steamos-repos.sh" "$rootfs/usr/local/libexec/refresh-steamos-repos"
    install -Dm644 "$repo/config/steamos/steamos-repos.service" "$rootfs/etc/systemd/system/steamos-repos.service"
    install -Dm644 "$repo/config/steamos/steamos-repos.timer" "$rootfs/etc/systemd/system/steamos-repos.timer"
}

prepare_host_stage() (
    local profile=$1 stage_img=$2
    local stage_dir=""
    trap '[[ -n ${stage_dir:-} ]] && rm -rf -- "$stage_dir"' EXIT
    stage_dir=$(mktemp -d "$work_root/stage-$profile.XXXXXX")
    local rootfs="$stage_dir/rootfs"
    rm -f -- "$stage_img"
    mkdir -p "$rootfs"

    case $profile in
        base)
            mkdir -p "$stage_dir/pre-rootfs/etc/pacman.d" "$rootfs/etc/keyd"
            cp -a "$repo/config/image/base/." "$rootfs/"
            mv "$rootfs/etc/pacman.d/mirrorlist" "$stage_dir/pre-rootfs/etc/pacman.d/mirrorlist"
            install -Dm644 "$repo/config/keyd-default.conf" "$rootfs/etc/keyd/default.conf"
            chmod 0440 "$rootfs/etc/sudoers.d/10-wheel"
            run_host_prefetch base "$stage_dir"
            ;;
        core)
            local package_dir=
            if [[ -n ${UCONSOLE_PREBUILT_DIR:-} ]]; then
                package_dir="$UCONSOLE_PREBUILT_DIR/host-packages"
                for pattern in yaml-cpp08-compat direwolf gpredict meshtasticd-bin sdrpp-git; do
                    compgen -G "$package_dir/$pattern-*.pkg.tar.zst" >/dev/null || {
                        echo "Missing prebuilt package: $pattern" >&2; return 1;
                    }
                done
                test -s "$package_dir/libglycin-warmup.so"
                test -s "$package_dir/mepo-rootfs/usr/local/bin/mepo"
            elif { { [[ $(uname -m) == aarch64 ]] && command -v g++ >/dev/null 2>&1; } || { [[ $(uname -m) == x86_64 ]] && command -v aarch64-linux-gnu-g++ >/dev/null 2>&1; }; } && [[ -z ${UCONSOLE_SKIP_HOST_CROSS:-} ]]; then
                package_dir="$build/host-packages"
                "$repo/scripts/images/host-build-packages" "$repo" "$build" "$package_dir"
            fi
            if [[ -n $package_dir ]]; then
                mkdir -p "$stage_dir/sdr-pkgs"
                cp "$package_dir/"*.pkg.tar.zst "$stage_dir/sdr-pkgs/"
                install -Dm755 "$package_dir/libglycin-warmup.so" "$rootfs/usr/local/lib/libglycin-warmup.so"
                cp -a "$package_dir/mepo-rootfs/." "$rootfs/"
            fi

            run_host_prefetch core "$stage_dir"

            local chirp_version=20261127
            if [[ -n ${UCONSOLE_PREBUILT_DIR:-} ]]; then
                for pattern in meshtastic pygpsclient yattag chirp; do
                    compgen -G "$UCONSOLE_PREBUILT_DIR/wheel-stage/pip-wheels/$pattern-*.whl" >/dev/null || {
                        echo "Missing prebuilt wheel: $pattern" >&2; return 1;
                    }
                done
                cp -a "$UCONSOLE_PREBUILT_DIR/wheel-stage/." "$stage_dir/"
            elif [[ -z ${UCONSOLE_SKIP_HOST_WHEELS:-} ]]; then
                if [[ ! -x $repo/scripts/images/host-build-wheels ]]; then
                    printf 'Missing executable %s (set UCONSOLE_SKIP_HOST_WHEELS=1 to bypass)\n' \
                        "$repo/scripts/images/host-build-wheels" >&2
                    exit 1
                fi
                "$repo/scripts/images/host-build-wheels" "$repo" "$build" "$stage_dir"
            else
                mkdir -p "$stage_dir/chirp-src"
                download_verified \
                    "https://github.com/GaryScottMartin/chirp-next-mirror/releases/download/$chirp_version/chirp-$chirp_version.tar.gz" \
                    "$dl/chirp-$chirp_version.tar.gz" sha256 8ffbb0c7ff335326ae79f075ddee803b6e9f79ad42c52411573bcef8f91d6ea3
                tar -xzf "$dl/chirp-$chirp_version.tar.gz" -C "$stage_dir/chirp-src"
                install -Dm644 "$stage_dir/chirp-src/chirp-$chirp_version/chirp/share/chirp.png" \
                    "$rootfs/usr/local/share/pixmaps/chirp.png"
                install -d "$rootfs/usr/local/share/applications"
                sed 's|^Exec=chirp|Exec=/usr/local/bin/chirp|' \
                    "$stage_dir/chirp-src/chirp-$chirp_version/chirp/share/chirp.desktop" \
                    > "$rootfs/usr/local/share/applications/chirp.desktop"
            fi

            download_verified \
                https://raw.githubusercontent.com/hackergadgets/aiov2_ctl/c21ca742775b32ecea30b334e15a2d7f003e511a/aiov2_ctl.py \
                "$dl/aiov2_ctl" sha256 b8d820b70237731940b372e7947bdc2ff877c4c16502d0df8e1a04a21eec7a73
            install -Dm755 "$dl/aiov2_ctl" "$rootfs/usr/local/bin/aiov2_ctl"

            stage_satdump_host "$rootfs"
            # Repositories and their keyrings must exist before core pacman
            # transactions, not only after the normal application overlay.
            local repo_rootfs="$stage_dir/repository-rootfs"
            stage_steamos_host "$repo_rootfs"
            "$repo/scripts/install-supplemental-repos.sh" --stage "$repo_rootfs"
            install -Dm755 "$repo/scripts/install-supplemental-repos.sh" \
                "$repo_rootfs/usr/local/libexec/install-supplemental-repos"

            cp -a "$repo/config/image/core/." "$rootfs/"
            install -Dm644 "$repo/config/aio-v2/chrony.conf" "$rootfs/etc/chrony.conf"
            install -Dm644 "$repo/config/aio-v2/gpsd" "$rootfs/etc/default/gpsd"
            install -Dm644 "$repo/config/aio-v2/60-gpio.rules" "$rootfs/etc/udev/rules.d/60-gpio.rules"
            install -d "$rootfs/etc/systemd/system" "$rootfs/etc/systemd/user" "$rootfs/usr/local/bin"
            install -m644 "$repo/config/aio-v2/"{aio-rtc-fix,bt-set-address}.service "$rootfs/etc/systemd/system/"
            install -m644 "$repo/config/aio-v2/"aio-reap.{service,timer} "$rootfs/etc/systemd/system/"
            install -Dm644 "$repo/config/aio-v2/aio-rails.conf" "$rootfs/usr/lib/tmpfiles.d/uconsole-aio.conf"
            install -m755 "$repo/scripts/sdr/"{aio-run,sdr-launch} \
                "$repo/config/aio-v2/"{aio-rtc-fix,bt-set-address,bt-sco-hci} "$rootfs/usr/local/bin/"
            cat > "$rootfs/usr/local/bin/viking" <<'SCRIPT'
#!/bin/sh
export LD_PRELOAD=/usr/local/lib/libglycin-warmup.so
exec /usr/bin/viking "$@"
SCRIPT
            chmod 0755 "$rootfs/usr/local/bin/viking"
            install -d "$rootfs/etc"
            printf 'core\n' > "$rootfs/etc/uconsole-image-profile"
            if command -v update-desktop-database >/dev/null 2>&1 && [[ -d "$rootfs/usr/local/share/applications" ]]; then
                update-desktop-database "$rootfs/usr/local/share/applications"
            fi
            ;;
        niri-dux)
            run_host_prefetch niri-dux "$stage_dir"
            stage_dux_host "$rootfs"
            cp -a "$repo/config/image/niri/." "$rootfs/"
            install -Dm644 "$repo/scripts/images/niri.kdl" "$rootfs/etc/skel/.config/niri/config.kdl"
            install -Dm644 "$repo/scripts/images/niri-mimeapps.list" "$rootfs/etc/skel/.config/mimeapps.list"
            install -Dm644 "$repo/config/keyring/org.freedesktop.secrets.service" \
                "$rootfs/etc/skel/.local/share/dbus-1/services/org.freedesktop.secrets.service"
            install -d "$rootfs/etc"
            printf 'niri-dux\n' > "$rootfs/etc/uconsole-image-profile"
            ;;
        plasma-bigscreen)
            run_host_prefetch plasma-bigscreen "$stage_dir"
            cp -a "$repo/config/image/plasma/." "$rootfs/"
            install -Dm755 "$repo/scripts/images/rotate-panel" "$rootfs/usr/local/libexec/uconsole-rotate-panel"
            install -Dm644 "$repo/scripts/images/rotate-panel.desktop" \
                "$rootfs/etc/xdg/autostart/uconsole-rotate-panel.desktop"
            install -d "$rootfs/etc"
            printf 'plasma-bigscreen\n' > "$rootfs/etc/uconsole-image-profile"
            ;;
    esac

    local stage_data_mb stage_mb
    stage_data_mb=$(du -sm "$stage_dir" | awk '{print $1}')
    stage_mb=$(( stage_data_mb + stage_data_mb / 10 + 96 ))
    truncate -s "${stage_mb}M" "$stage_img"
    mkfs.ext4 -q -F -L uconsole-stage -d "$stage_dir" "$stage_img"
)

run_host_only_stages() {
    local -a stage_profiles=()
    local stage_profile phase_start stage_img
    if (( need_base_build )); then
        stage_profiles+=(base)
    fi
    if (( need_core_build && ! want_core )); then
        stage_profiles+=(core)
    fi
    stage_profiles+=("${profiles[@]}")

    for stage_profile in "${stage_profiles[@]}"; do
        phase_start=$SECONDS
        stage_img="$work_root/stage-$stage_profile.img"
        prepare_host_stage "$stage_profile" "$stage_img"
        e2fsck -fn "$stage_img"
        rm -f -- "$stage_img"
        log_phase "host-only:$stage_profile" "$phase_start"
    done
    log_phase "total" "$build_start"
}
