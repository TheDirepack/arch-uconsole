# shellcheck shell=bash
# Download verification, Arch Linux ARM database sync, and sysroot setup for
# scripts/images/host-build-packages.

download_verified() {
    local url=$1 dest=$2 algo=$3 expected=$4
    if [[ ! -s $dest ]]; then
        local tmp="$dest.part.$$.${BASHPID:-$$}"
        if ! curl -fsSL --retry 3 --retry-delay 2 "$url" -o "$tmp"; then
            rm -f -- "$tmp"
            return 1
        fi
        if [[ $algo != none ]]; then
            if ! printf '%s  %s\n' "$expected" "$tmp" | "${algo}sum" -c -; then
                rm -f -- "$tmp"
                return 1
            fi
        fi
        mv -f "$tmp" "$dest"
    elif [[ $algo != none ]]; then
        printf '%s  %s\n' "$expected" "$dest" | "${algo}sum" -c -
    fi
}

sync_db() {
    local name=$1
    local dest="$db_dir/$name.db"
    local seed="$dl/db/$name.db"
    if [[ ${UCONSOLE_FROZEN_SYNC:-0} == 1 ]]; then
        [[ -s $dest ]] || { echo "Missing frozen database: $dest" >&2; return 1; }
        return 0
    fi
    if [[ -s $dest ]] && [[ -z $(find "$dest" -mmin +1440 2>/dev/null) ]]; then
        return 0
    fi
    local tmp="$dest.part.$$.${BASHPID:-$$}"
    if [[ -s $seed ]] && [[ -z $(find "$seed" -mmin +1440 2>/dev/null) ]]; then
        ln "$seed" "$tmp" 2>/dev/null || cp -p "$seed" "$tmp"
        mv -f "$tmp" "$dest"
        return 0
    fi
    local mirror
    for mirror in "${alarm_mirrors[@]}"; do
        if curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 \
            "$mirror/$name/$name.db" -o "$tmp"; then
            mv -f "$tmp" "$dest"
            return 0
        fi
        rm -f -- "$tmp"
    done
    printf 'Failed to sync ALARM database: %s\n' "$name" >&2
    return 1
}

sysroot_spec='{
  "preferred": {
    "jack": "pipewire-jack",
    "sdl2": "sdl2-compat",
    "ffmpeg": "ffmpeg",
    "iptables": "iptables",
    "awk": "gawk",
    "sh": "bash"
  },
  "roots": [
    "filesystem", "glibc", "linux-api-headers", "gcc", "gcc-libs", "libgcc", "libstdc++",
    "zlib", "zstd", "fftw", "glew", "glfw", "libvolk", "rtl-sdr", "hackrf", "airspy",
    "bladerf", "limesuite", "libiio", "libad9361", "soapysdr", "rtaudio", "portaudio",
    "codec2", "alsa-lib", "gpsd", "hamlib", "curl", "gtk3", "sdl2-compat", "sdl2_gfx",
    "sdl2_image", "sdl2_ttf", "libglvnd", "mesa", "wayland", "libx11", "pkgconf",
    "pipewire-jack", "intltool", "i2c-tools", "libgpiod", "libinput", "libuv",
    "openssl-3", "ulfius"
  ]
}'

compute_sysroot_key() {
    local manifest_hash="NO_MANIFEST"
    if [[ -s $sysroot_manifest ]]; then
        manifest_hash=$(sha256sum "$sysroot_manifest" | awk '{print $1}')
    fi
    {
        sha256sum "$db_dir/core.db" "$db_dir/extra.db" | awk '{print $1}'
        printf '%s\n%s\n%s\n%s\n' "$manifest_hash" "$host_cxx_ver" "$host_arch" "$sysroot_spec"
    } | sha256sum | awk '{print $1}'
}

setup_sysroot() {
    sync_db core
    sync_db extra

    if [[ -z ${UCONSOLE_FORCE_HOST_SYSROOT:-} && -s $sysroot_manifest && -s $sysroot_key_file && -x "$host_tools/usr/bin/intltool-merge" ]]; then
        if [[ $(<"$sysroot_key_file") == "$(compute_sysroot_key)" ]]; then
            return 0
        fi
    fi

    local force_wipe=0
    if [[ -n ${UCONSOLE_FORCE_HOST_SYSROOT:-} ]]; then
        force_wipe=1
    fi
    local intltool_present=0
    if [[ -x "$host_tools/usr/bin/intltool-merge" ]]; then
        intltool_present=1
    fi

    local plan_file="$work/sysroot-plan.txt"
    local manifest_new="$work/sysroot-manifest.tsv"
    local wipe_flag_file="$work/sysroot-wipe.flag"

    python3 "$repo/scripts/images/lib/packages/resolve-sysroot.py" \
        "$db_dir" "$pkg_cache" "$legacy_pkg_dir" "$sysroot_manifest" \
        "$force_wipe" "$intltool_present" \
        "$plan_file" "$manifest_new" "$wipe_flag_file" \
        "$sysroot_spec" "${alarm_mirrors[@]}"

    local wipe_flag
    wipe_flag=$(<"$wipe_flag_file")
    if [[ $wipe_flag == 1 ]]; then
        chmod -R u+w "$sysroot" 2>/dev/null || true
        rm -rf -- "$sysroot" "$host_tools"
    fi
    mkdir -p "$sysroot" "$host_tools"

    local extracted=0
    local pkg filename pkg_file
    while IFS=$'\t' read -r pkg filename; do
        [[ -n $pkg ]] || continue
        pkg_file="$pkg_cache/$filename"
        if [[ $pkg == intltool ]]; then
            bsdtar --no-xattrs --no-same-owner --no-fflags -xf "$pkg_file" \
                --exclude='.PKGINFO' --exclude='.MTREE' --exclude='.BUILDINFO' --exclude='.INSTALL' \
                -C "$host_tools"
        else
            bsdtar --no-xattrs --no-same-owner --no-fflags -xf "$pkg_file" \
                --exclude='.PKGINFO' --exclude='.MTREE' --exclude='.BUILDINFO' --exclude='.INSTALL' \
                -C "$sysroot"
        fi
        extracted=$((extracted + 1))
    done < "$plan_file"

    # Arch's cross-gcc defaults to native-system-header-dir=/include under --sysroot.
    ln -sfn usr/include "$sysroot/include"

    if (( extracted > 0 )); then
        # Normalize absolute symlinks inside sysroot so ld/pkg-config/zig resolve within sysroot.
        python3 - "$sysroot" <<'PY'
import os, sys

sysroot = os.path.realpath(sys.argv[1])
count = 0
for dirpath, dirnames, filenames in os.walk(sysroot):
    for name in dirnames + filenames:
        full = os.path.join(dirpath, name)
        if not os.path.islink(full):
            continue
        target = os.readlink(full)
        if target.startswith('/'):
            abs_target = os.path.join(sysroot, target.lstrip('/'))
            rel = os.path.relpath(abs_target, dirpath)
            os.unlink(full)
            os.symlink(rel, full)
            count += 1
print(f"Normalized {count} absolute sysroot symlinks")
PY
    fi

    # Make host aarch64-linux-gnu-g++ version match ALARM C++ headers if patch level differs.
    local alarm_cxx_dir
    alarm_cxx_dir=$(find "$sysroot/usr/include/c++" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -n 1 || true)
    if [[ -n $alarm_cxx_dir && ( ! -e "$sysroot/usr/include/c++/$host_cxx_ver" || -L "$sysroot/usr/include/c++/$host_cxx_ver" ) ]]; then
        ln -sfn "$(basename "$alarm_cxx_dir")" "$sysroot/usr/include/c++/$host_cxx_ver"
    fi

    local manifest_tmp="$sysroot_manifest.part.$$.${BASHPID:-$$}"
    cp "$manifest_new" "$manifest_tmp"
    mv -f "$manifest_tmp" "$sysroot_manifest"

    local key_tmp="$sysroot_key_file.part.$$.${BASHPID:-$$}"
    compute_sysroot_key > "$key_tmp"
    mv -f "$key_tmp" "$sysroot_key_file"
}
