# shellcheck shell=bash
# Package build recipes, input-key caching, and parallel scheduler for
# scripts/images/host-build-packages.

prepare_sdrpp_source() {
    sdrpp_commit=ea6f755ac9f746cb05e34238ec5d69e5c5d17da8
    sdrpp_cache="$dl/sdrpp.git"
    if [[ ! -d $sdrpp_cache ]]; then
        local sdrpp_tmp="$sdrpp_cache.part.$$.${BASHPID:-$$}"
        rm -rf -- "$sdrpp_tmp"
        git clone https://github.com/AlexandreRouma/SDRPlusPlus.git "$sdrpp_tmp"
        if [[ ! -d $sdrpp_cache ]]; then
            if ! mv -T "$sdrpp_tmp" "$sdrpp_cache" 2>/dev/null; then
                [[ -d $sdrpp_cache ]] || { rm -rf -- "$sdrpp_tmp"; exit 1; }
            fi
        fi
        rm -rf -- "$sdrpp_tmp"
    fi
    git -C "$sdrpp_cache" cat-file -e "$sdrpp_commit^{commit}" 2>/dev/null || git -C "$sdrpp_cache" fetch origin
    sdrpp_ver=$(git -C "$sdrpp_cache" describe --long --tags --exclude nightly "$sdrpp_commit" | sed 's/\([^-]*-\)g/r\1/;s/-/./g')
    sdrpp_pkg="$out/sdrpp-git-${sdrpp_ver}-1-aarch64.pkg.tar.zst"
}

# 1. yaml-cpp08-compat from Debian 13 arm64 .deb (zero compile)
build_yaml_cpp08_compat() {
    local twork="$work/yaml-cpp08-compat"
    local yaml_deb="$dl/libyaml-cpp0.8_0.8.0+dfsg-7_arm64.deb"
    download_verified \
        "https://deb.debian.org/debian/pool/main/y/yaml-cpp/libyaml-cpp0.8_0.8.0+dfsg-7_arm64.deb" \
        "$yaml_deb" sha256 a20127bae21c819ad03ac364740b6354992143702dc4735cf77910b9df847348
    mkdir -p "$twork/deb" "$twork/pkg/usr/lib"
    bsdtar -xOf "$yaml_deb" 'data.tar.*' | bsdtar -xf - -C "$twork/deb"
    cp -P "$twork/deb/usr/lib/aarch64-linux-gnu/libyaml-cpp.so.0.8"* "$twork/pkg/usr/lib/"
    install -Dm644 "$twork/deb/usr/share/doc/libyaml-cpp0.8/copyright" \
        "$twork/pkg/usr/share/licenses/yaml-cpp08-compat/LICENSE"
    pack_arch_pkg "$twork/pkg" "$yaml_pkg" \
        yaml-cpp08-compat 0.8.0-2 \
        "yaml-cpp 0.8 runtime library (compat for prebuilt meshtasticd)" \
        "https://github.com/jbeder/yaml-cpp" MIT \
        depend=gcc-libs depend=glibc
}

# 2. meshtasticd-bin from OpenSUSE Debian 13 arm64 .deb (zero compile)
build_meshtasticd_bin() {
    local twork="$work/meshtasticd-bin"
    local mesh_deb="$dl/meshtasticd_2.7.26.61~obs54e0d8d~beta_arm64.deb"
    download_verified \
        "https://download.opensuse.org/repositories/network:/Meshtastic:/beta/Debian_13/arm64/meshtasticd_2.7.26.61~obs54e0d8d~beta_arm64.deb" \
        "$mesh_deb" sha512 8c4198364d51f809f5fcda93fac2d9800c4a1ef2e0f0e8e3e42d41b1323b6e065a6d35d6fca7a69e58ac6f096035d521aad0081524e4f205d8213e44a8a5aa50
    mkdir -p "$twork/deb" "$twork/pkg"
    bsdtar -xOf "$mesh_deb" 'data.tar.*' | bsdtar -xf - -C "$twork/deb"
    install -Dm755 "$twork/deb/usr/bin/meshtasticd" "$twork/pkg/usr/bin/meshtasticd"
    install -Dm755 "$twork/deb/usr/bin/meshtasticd-start.sh" "$twork/pkg/usr/bin/meshtasticd-start.sh"
    install -Dm644 "$twork/deb/lib/systemd/system/meshtasticd.service" \
        "$twork/pkg/usr/lib/systemd/system/meshtasticd.service"
    install -Dm644 "$twork/deb/usr/lib/udev/rules.d/60-meshtasticd.rules" \
        "$twork/pkg/usr/lib/udev/rules.d/60-meshtasticd.rules"
    install -d "$twork/pkg/usr/share/meshtasticd"
    cp -a "$twork/deb/usr/share/meshtasticd/web" "$twork/pkg/usr/share/meshtasticd/"
    install -d "$twork/pkg/etc/meshtasticd/config.d" "$twork/pkg/etc/meshtasticd/ssl"
    cp -a "$twork/deb/etc/meshtasticd/." "$twork/pkg/etc/meshtasticd/"
    install -Dm644 /dev/stdin "$twork/pkg/usr/lib/sysusers.d/meshtasticd.conf" <<'EOF'
g spi - -
g gpio - -
u meshtasticd - "Meshtastic daemon" /var/lib/meshtasticd
m meshtasticd spi
m meshtasticd gpio
m meshtasticd uucp
EOF
    install -Dm644 /dev/stdin "$twork/pkg/usr/lib/tmpfiles.d/meshtasticd.conf" <<'EOF'
d /var/lib/meshtasticd 0750 meshtasticd meshtasticd -
Z /etc/meshtasticd - meshtasticd meshtasticd -
EOF
    pack_arch_pkg "$twork/pkg" "$mesh_pkg" \
        meshtasticd-bin 2.7.26.61-4 \
        "Meshtastic daemon for Linux systems (with web client)." \
        "https://download.opensuse.org/repositories/network:/Meshtastic:/beta/Debian_13" GPL-3.0-only \
        conflict=meshtasticd conflict=meshtasticd-git provides=meshtasticd \
        backup=etc/meshtasticd/config.yaml \
        depend=i2c-tools depend=libgpiod depend=libinput depend=libuv \
        depend=openssl-3 depend=sdl2-compat depend=ulfius depend=yaml-cpp08-compat
}

# 3. libglycin-warmup.so (host cross-compile)
build_libglycin_warmup() {
    local twork="$work/libglycin-warmup"
    mkdir -p "$twork"
    local gtk_cflags gtk_libs
    read -ra gtk_cflags <<< "$(pkg-config --cflags gtk+-3.0)"
    read -ra gtk_libs <<< "$(pkg-config --libs gtk+-3.0)"
    local part="$glycin_so.part.$$.${BASHPID:-$$}"
    # shellcheck disable=SC2086
    if ! "$cc" $common_c_flags $common_ld_flags -shared -fPIC \
        -o "$part" "$repo/scripts/sdr/glycin-warmup.c" \
        "${gtk_cflags[@]}" "${gtk_libs[@]}" -ldl; then
        rm -f -- "$part"
        return 1
    fi
    mv -f "$part" "$glycin_so"
}

# 4. direwolf (host cross-compile)
build_direwolf() {
    local target_jobs=$1
    local twork="$work/direwolf"
    local dw_tar="$dl/direwolf-1.8.1.tar.gz"
    download_verified \
        "https://github.com/wb2osz/direwolf/archive/refs/tags/1.8.1.tar.gz" \
        "$dw_tar" sha256 89d5f7992ae1e74d8cf26ec6479dde74d1f480bde950043756e875a689d065d7
    mkdir -p "$twork/src" "$twork/pkg"
    bsdtar -xf "$dw_tar" -C "$twork/src"
    patch --directory="$twork/src/direwolf-1.8.1" --forward --strip=1 \
        --input="$repo/scripts/sdr/pkgs/direwolf/icon-fix.patch"
    cmake -S "$twork/src/direwolf-1.8.1" -B "$twork/build" \
        "${cmake_extra_args[@]}" \
        -DCMAKE_TOOLCHAIN_FILE="$work/toolchain.cmake" \
        -DCMAKE_INSTALL_PREFIX=/usr \
        -DCMAKE_BUILD_TYPE=Release
    cmake --build "$twork/build" -j"$target_jobs"
    DESTDIR="$twork/pkg" cmake --install "$twork/build"
    install -Dm644 "$twork/build/direwolf.conf" "$twork/pkg/etc/direwolf/direwolf.conf"
    install -Dm644 "$repo/scripts/sdr/pkgs/direwolf/direwolf.service" \
        "$twork/pkg/usr/lib/systemd/system/direwolf.service"
    install -Dm644 "$repo/scripts/sdr/pkgs/direwolf/direwolf-kiss.service" \
        "$twork/pkg/usr/lib/systemd/system/direwolf-kiss.service"
    pack_arch_pkg "$twork/pkg" "$direwolf_pkg" \
        direwolf 1.8.1-2 \
        "Software modem/TNC and APRS encoder/decoder" \
        "https://github.com/wb2osz/direwolf" GPL-2.0-only \
        backup=etc/direwolf/direwolf.conf depend=alsa-lib depend=gpsd depend=hamlib
}

# 5. gpredict (host cross-compile)
build_gpredict() {
    local target_jobs=$1
    local twork="$work/gpredict"
    local gp_tar="$dl/gpredict-2.6.tar.bz2"
    download_verified \
        "https://github.com/csete/gpredict/releases/download/v2.6/gpredict-2.6.tar.bz2" \
        "$gp_tar" sha256 f4e6967cb2eeb6d74b8e8208c90dc8f4b1c00955ae1049753ad8352c927e54a3
    mkdir -p "$twork/src" "$twork/pkg"
    bsdtar -xf "$gp_tar" -C "$twork/src"
    local configure_build
    configure_build=$(gcc -dumpmachine)
    # Force cross/sysroot configure checks even on an ARM64 host: never use Ubuntu target libraries.
    if [[ $host_arch == aarch64 ]]; then configure_build=aarch64-pc-linux-gnu; fi
    (
        cd "$twork/src/gpredict-2.6"
        CC="$gpredict_cc" \
        CFLAGS="$common_c_flags" \
        LDFLAGS="$common_ld_flags" \
        ./configure --host=aarch64-linux-gnu --build="$configure_build" --prefix=/usr
        make -j"$target_jobs"
        make DESTDIR="$twork/pkg" install
    )
    rm -rf -- "$twork/pkg/usr/share/gpredict/COPYING"
    sed -i '$ a\X-DCOP-ServiceType=none' "$twork/pkg/usr/share/applications/gpredict.desktop"
    sed -i '$ a\X-KDE-SubstituteUID=false' "$twork/pkg/usr/share/applications/gpredict.desktop"
    pack_arch_pkg "$twork/pkg" "$gpredict_pkg" \
        gpredict 2.6-2 \
        "Real-time satellite tracking and orbit prediction application" \
        "http://gpredict.oz9aec.net/" GPL-2.0-only \
        provides=gpredict conflict=gpredict \
        depend='curl>=7.19' depend=gtk3
}

# 6. sdrpp-git (host cross-compile)
build_sdrpp_git() {
    local target_jobs=$1
    local twork="$work/sdrpp-git"
    mkdir -p "$twork"
    git clone "$sdrpp_cache" "$twork/src"
    git -C "$twork/src" checkout --detach "$sdrpp_commit"
    sed -i 's/\(\["Audio Sink"\] = \)"audio_sink"/\1"new_portaudio_sink"/; s/\(\["fftSize"\] = \)65536/\18192/' \
        "$twork/src/core/src/core.cpp"
    cmake -S "$twork/src" -B "$twork/build" \
        "${cmake_extra_args[@]}" \
        -DCMAKE_TOOLCHAIN_FILE="$work/toolchain.cmake" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr \
        -DOPT_BUILD_AIRSPYHF_SOURCE=OFF \
        -DOPT_BUILD_SDRPLAY_SOURCE=OFF \
        -DOPT_BUILD_BLADERF_SOURCE=ON \
        -DOPT_BUILD_LIMESDR_SOURCE=ON \
        -DOPT_BUILD_SOAPY_SOURCE=ON \
        -DOPT_BUILD_AUDIO_SINK=OFF \
        -DOPT_BUILD_NEW_PORTAUDIO_SINK=ON \
        -DOPT_BUILD_M17_DECODER=ON \
        -DOPT_BUILD_DISCORD_PRESENCE=OFF \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5
    cmake --build "$twork/build" -j"$target_jobs"
    mkdir -p "$twork/pkg"
    DESTDIR="$twork/pkg" cmake --install "$twork/build"
    pack_arch_pkg "$twork/pkg" "$sdrpp_pkg" \
        sdrpp-git "${sdrpp_ver}-1" \
        "The bloat-free SDR receiver (aarch64 build)" \
        "https://www.sdrpp.org/" GPL-3.0-only \
        provides=sdrpp conflict=sdrpp \
        depend=fftw depend=glew depend=glfw depend=libvolk depend=zstd \
        depend=rtl-sdr depend=hackrf depend=airspy depend=bladerf depend=limesuite \
        depend=libiio depend=libad9361 depend=soapysdr depend=rtaudio depend=portaudio depend=codec2
}

# 7. mepo (native Zig cross-compile on host + GPSD pin-updater patch)
build_mepo() {
    local target_jobs=$1
    local twork="$work/mepo"
    local mepo_tar="$dl/mepo-$mepo_ver.tar.gz"
    download_verified \
        "https://git.sr.ht/~mil/mepo/archive/$mepo_ver.tar.gz" \
        "$mepo_tar" sha512 ef45de275e46c25ba4aedf6a27298c6b0ce5c751bd0680d37dca81baf86f059be05574d0655013ba405d45d958b1fef3d795050efa2db4fad6ca7f47aa577cb7

    local zig_dir="$build/tools/zig-$host_arch-$zig_ver"
    local zig_bin="$zig_dir/zig"
    if [[ ! -x $zig_bin ]]; then
        local zig_tar="$dl/zig-$host_arch-linux-$zig_ver.tar.xz"
        download_verified \
            "https://ziglang.org/download/$zig_ver/zig-$host_arch-linux-$zig_ver.tar.xz" \
            "$zig_tar" sha256 "$zig_sha"
        mkdir -p "$build/tools"
        local zig_tmp
        zig_tmp=$(mktemp -d "$build/tools/zig-$zig_ver.part.$$.${BASHPID:-$$}.XXXXXX")
        bsdtar -xf "$zig_tar" -C "$zig_tmp"
        if [[ ! -x $zig_bin ]]; then
            if ! mv -T "$zig_tmp/zig-$host_arch-linux-$zig_ver" "$zig_dir" 2>/dev/null; then
                if [[ ! -x $zig_bin ]]; then
                    rm -rf -- "$zig_tmp"
                    printf 'Failed to install persistent zig at %s\n' "$zig_dir" >&2
                    return 1
                fi
            fi
        fi
        rm -rf -- "$zig_tmp"
    fi

    mkdir -p "$twork/src" "$twork/stage" "$build/zig-cache"
    bsdtar -xf "$mepo_tar" -C "$twork/src"
    (
        cd "$twork/src/mepo-$mepo_ver"
        export ZIG_GLOBAL_CACHE_DIR="$build/zig-cache"
        DESTDIR="$twork/stage" "$zig_bin" build -j"$target_jobs" \
            --prefix /usr/local --search-prefix "$sysroot/usr" \
            -Dtarget=aarch64-linux.6.15-gnu.2.41 -Dcpu=baseline -Doptimize=ReleaseSafe
    )
    local pin_updater="$twork/stage/usr/local/bin/mepo_ui_menu_user_pin_updater.sh"
    sed -i 's|/usr/libexec/geoclue-2.0|/usr/lib/geoclue-2.0|g' "$pin_updater"
    python3 - "$pin_updater" <<'PY'
import sys
from pathlib import Path

p = Path(sys.argv[1])
text = p.read_text()

replacements = [
    (
        'MEPO_GEOLOCATE_COORDSVIAMETHOD="coordsviageoclue"',
        'MEPO_GEOLOCATE_COORDSVIAMETHOD="coordsviagpsd"',
    ),
    (
        "coordsviagpsd() {\n  # On pmOS: sudo /etc/gpsd/device-hook \"\" ACTIVATE\n  gpspipe -w -n 10 2> /dev/null | grep -m 1 TPV | jq '.lat, .lon' | tr '\\n' ' '\n}",
        "coordsviagpsd() {\n  timeout \"${MEPO_TIMEOUT_GPSD:-5}\" gpspipe -w 2> /dev/null |\n    jq -r --unbuffered 'select(.class == \"TPV\" and ((.mode // 0) >= 2) and .lat != null and .lon != null) | \"\\(.lat) \\(.lon)\"' |\n    head -n 1\n}",
    ),
    (
        '  # Otherwise fallback to use geoclue otherwise\n  COORDS="$(coordsviageoclue)"\n  iscoords "$COORDS" && echo "coordsviageoclue $COORDS" && return 0\n\n  # If geoclue unavailable use gpsd\n  COORDS="$(coordsviagpsd)"\n  iscoords "$COORDS" && echo "coordsviagpsd $COORDS" && return 0',
        '  # Otherwise fallback to geoclue or gpsd without retrying the primary method\n  if [ "$MEPO_GEOLOCATE_COORDSVIAMETHOD" != "coordsviageoclue" ]; then\n    COORDS="$(coordsviageoclue)"\n    iscoords "$COORDS" && echo "coordsviageoclue $COORDS" && return 0\n  fi\n\n  if [ "$MEPO_GEOLOCATE_COORDSVIAMETHOD" != "coordsviagpsd" ]; then\n    COORDS="$(coordsviagpsd)"\n    iscoords "$COORDS" && echo "coordsviagpsd $COORDS" && return 0\n  fi',
    ),
]

for old, new in replacements:
    assert old in text, f"Expected snippet not found in {p}: {old!r}"
    text = text.replace(old, new, 1)

p.write_text(text)
PY
    sh -n "$pin_updater"
    grep -q 'MEPO_GEOLOCATE_COORDSVIAMETHOD="coordsviagpsd"' "$pin_updater"
    grep -q 'select(.class == "TPV"' "$pin_updater"
    install -Dm644 "$twork/src/mepo-$mepo_ver/LICENSE" \
        "$twork/stage/usr/local/share/licenses/mepo/LICENSE"
    test -s "$twork/stage/usr/local/share/applications/mepo.desktop"

    local mepo_stage_out="$mepo_root.part.$$.${BASHPID:-$$}"
    rm -rf -- "$mepo_stage_out"
    mv "$twork/stage" "$mepo_stage_out"
    rm -rf -- "$mepo_root"
    mv -T "$mepo_stage_out" "$mepo_root"
}

# Bind each successful target to the current sysroot, toolchain and recipes.
compute_package_inputs() {
    {
        sha256sum "$sysroot/.manifest.tsv" "$repo/scripts/images/host-build-packages"
        find "$repo/scripts/images/lib/packages" -type f \
            ! -path '*/__pycache__/*' ! -name '*.pyc' -print0 \
            | LC_ALL=C sort -z | xargs -0 -r sha256sum
        find "$repo/scripts/sdr/pkgs" -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
        "$cc" -dumpfullversion -dumpversion
        "$cxx" -dumpfullversion -dumpversion
        printf '%s\n' "$host_arch"
    } | sha256sum | cut -d ' ' -f1
}

run_build_target() {
    local target=$1 target_jobs=$2
    rm -f -- "$out/.$target.key"
    case "$target" in
        yaml-cpp08-compat) build_yaml_cpp08_compat ;;
        meshtasticd-bin)   build_meshtasticd_bin ;;
        libglycin-warmup)  build_libglycin_warmup ;;
        direwolf)          build_direwolf "$target_jobs" ;;
        gpredict)          build_gpredict "$target_jobs" ;;
        sdrpp-git)         build_sdrpp_git "$target_jobs" ;;
        mepo)              build_mepo "$target_jobs" ;;
        *)
            printf 'Unknown build target: %s\n' "$target" >&2
            return 1
            ;;
    esac
    printf '%s\n' "$package_inputs" > "$out/.$target.key.tmp"
    mv -f "$out/.$target.key.tmp" "$out/.$target.key"
}

target_cached() {
    local target=$1 artifact=$2
    [[ -z ${UCONSOLE_FORCE_HOST_BUILD:-} && -s "$artifact" &&
       -s "$out/.$target.key" && $(cat "$out/.$target.key") == "$package_inputs" ]]
}

spawn_target() {
    local target=$1 target_jobs=$2
    (
        trap - EXIT
        run_build_target "$target" "$target_jobs"
    ) &
    pid_name[$!]=$target
}

schedule_package_builds() {
    local -a light_targets=()
    local need_direwolf=0
    local need_sdrpp=0

    if ! target_cached yaml-cpp08-compat "$yaml_pkg"; then
        light_targets+=(yaml-cpp08-compat)
    fi
    if ! target_cached meshtasticd-bin "$mesh_pkg"; then
        light_targets+=(meshtasticd-bin)
    fi
    if ! target_cached libglycin-warmup "$glycin_so"; then
        light_targets+=(libglycin-warmup)
    fi
    if ! target_cached direwolf "$direwolf_pkg"; then
        light_targets+=(direwolf)
        need_direwolf=1
    fi
    if ! target_cached gpredict "$gpredict_pkg"; then
        light_targets+=(gpredict)
    fi
    if ! target_cached mepo "$mepo_root/usr/local/bin/mepo"; then
        light_targets+=(mepo)
    fi
    if ! target_cached sdrpp-git "$sdrpp_pkg"; then
        need_sdrpp=1
    fi

    if (( need_direwolf || need_sdrpp )); then
        write_cmake_toolchain
    fi

    local n_light=${#light_targets[@]}
    local total_needed=$((n_light + need_sdrpp))

    if (( total_needed == 0 )); then
        return 0
    elif (( total_jobs <= 1 )); then
        local target
        for target in "${light_targets[@]}"; do
            run_build_target "$target" 1
        done
        if (( need_sdrpp )); then
            run_build_target sdrpp-git 1
        fi
    elif (( total_needed == 1 )); then
        if (( need_sdrpp )); then
            run_build_target sdrpp-git "$total_jobs"
        else
            run_build_target "${light_targets[0]}" "$total_jobs"
        fi
    else
        local light_budget sdrpp_jobs max_light_slots light_slots light_jobs
        if (( need_sdrpp )); then
            light_budget=$((total_jobs / 2))
            sdrpp_jobs=$((total_jobs - light_budget))
            max_light_slots=2
        else
            light_budget=$total_jobs
            sdrpp_jobs=0
            max_light_slots=3
        fi
        light_slots=$n_light
        if (( light_slots > max_light_slots )); then
            light_slots=$max_light_slots
        fi
        if (( light_slots > light_budget )); then
            light_slots=$light_budget
        fi
        if (( light_slots < 1 )); then
            light_slots=1
        fi
        light_jobs=$((light_budget / light_slots))
        if (( light_jobs < 1 )); then
            light_jobs=1
        fi

        local next_idx=0 active_light=0 rc done_pid done_name rem
        if (( need_sdrpp )); then
            spawn_target sdrpp-git "$sdrpp_jobs"
        fi
        while (( next_idx < n_light && active_light < light_slots )); do
            spawn_target "${light_targets[$next_idx]}" "$light_jobs"
            next_idx=$((next_idx + 1))
            active_light=$((active_light + 1))
        done

        while (( ${#pid_name[@]} > 0 )); do
            rc=0
            done_pid=""
            done_name=""
            wait -n -p done_pid "${!pid_name[@]}" || rc=$?
            if [[ -n $done_pid ]]; then
                done_name=${pid_name[$done_pid]:-unknown}
                unset "pid_name[$done_pid]"
            fi
            if (( rc != 0 )); then
                printf 'Package build failed: %s (exit %d)\n' "${done_name:-unknown}" "$rc" >&2
                # Stop scheduling new targets, but let active targets finish before
                # removing their work directories. Killing just their wrapper PIDs
                # can leave compiler grandchildren writing into deleted paths.
                for rem in "${!pid_name[@]}"; do
                    if wait "$rem"; then
                        printf 'Package build completed: %s\n' "${pid_name[$rem]}"
                    else
                        printf 'Package build also failed: %s\n' "${pid_name[$rem]}" >&2
                    fi
                done
                pid_name=()
                exit "$rc"
            fi
            if [[ $done_name != sdrpp-git ]]; then
                active_light=$((active_light - 1))
                if (( next_idx < n_light )); then
                    spawn_target "${light_targets[$next_idx]}" "$light_jobs"
                    next_idx=$((next_idx + 1))
                    active_light=$((active_light + 1))
                fi
            fi
        done
    fi
}
