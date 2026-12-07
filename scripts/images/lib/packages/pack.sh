# shellcheck shell=bash
# Arch package packing, CMake toolchain generation, pruning, and host-side
# ARM64 binary/linkage verification for scripts/images/host-build-packages.

pack_arch_pkg() {
    local stage_root=$1 pkg_file=$2 pkgname=$3 pkgver=$4 pkgdesc=$5 url=$6 license=$7
    shift 7
    # Remaining args are key=value lines: depend=..., provides=..., conflict=..., backup=...
    local size builddate
    size=$(python3 - "$stage_root" <<'PY'
import os, sys
total = 0
for dp, _, fns in os.walk(sys.argv[1]):
    for fn in fns:
        p = os.path.join(dp, fn)
        if not os.path.islink(p):
            total += os.path.getsize(p)
print(total)
PY
)
    builddate=$(date +%s)
    {
        printf 'pkgname = %s\n' "$pkgname"
        printf 'pkgbase = %s\n' "$pkgname"
        printf 'xdata = pkgtype=pkg\n'
        printf 'pkgver = %s\n' "$pkgver"
        printf 'pkgdesc = %s\n' "$pkgdesc"
        printf 'url = %s\n' "$url"
        printf 'builddate = %s\n' "$builddate"
        printf 'packager = uConsole Host Cross-Builder\n'
        printf 'size = %s\n' "$size"
        printf 'arch = aarch64\n'
        printf 'license = %s\n' "$license"
        local kv
        for kv in "$@"; do
            printf '%s = %s\n' "${kv%%=*}" "${kv#*=}"
        done
    } > "$stage_root/.PKGINFO"

    local part="$pkg_file.part.$$.${BASHPID:-$$}"
    (
        cd "$stage_root"
        local entries=()
        mapfile -d '' -t entries < <(find . -mindepth 1 -maxdepth 1 ! -name '.PKGINFO' -printf '%P\0' | LC_ALL=C sort -z)
        fakeroot env LC_ALL=C bsdtar --zstd --options zstd:threads=0 -cf "$part" .PKGINFO "${entries[@]}"
    )
    mv -f "$part" "$pkg_file"
    printf 'Packed %s\n' "$pkg_file"
}

write_cmake_toolchain() {
    cat > "$work/toolchain.cmake" <<CMAKE
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_SYSROOT "$sysroot")
set(CMAKE_FIND_ROOT_PATH "$sysroot")
set(CMAKE_C_COMPILER "$cc")
set(CMAKE_CXX_COMPILER "$cxx")
set(CMAKE_AR "$ar")
set(CMAKE_RANLIB "$ranlib")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
set(CMAKE_C_FLAGS_INIT "$common_c_flags")
set(CMAKE_CXX_FLAGS_INIT "$common_cxx_flags")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "$common_ld_flags")
set(CMAKE_MODULE_LINKER_FLAGS_INIT "$common_ld_flags")
set(CMAKE_EXE_LINKER_FLAGS_INIT "$common_ld_flags")
CMAKE
}

prune_obsolete_packages() {
    # Do not stage obsolete versions alongside the current custom packages.
    local archive
    for archive in "$out/"*.pkg.tar.zst; do
        case "$archive" in
            "$yaml_pkg"|"$mesh_pkg"|"$direwolf_pkg"|"$gpredict_pkg"|"$sdrpp_pkg") ;;
            "$out"/yaml-cpp08-compat-*|"$out"/meshtasticd-bin-*|"$out"/direwolf-*|"$out"/gpredict-*|"$out"/sdrpp-git-*) rm -f -- "$archive" ;;
        esac
    done
}

# Host-side ARM64 binary & linkage verification (no VM boot required)
verify_host_packages() {
    local verify_stamp="$out/.verified.sha256"
    local verify_digest
    verify_digest=$(
        {
            sha256sum \
                "$yaml_pkg" \
                "$mesh_pkg" \
                "$direwolf_pkg" \
                "$gpredict_pkg" \
                "$sdrpp_pkg" \
                "$glycin_so" \
                "$mepo_root/usr/local/bin/mepo" \
                "$sysroot/.manifest.tsv" \
                "$repo/scripts/images/host-build-packages"
            find "$repo/scripts/images/lib/packages" -type f \
                ! -path '*/__pycache__/*' ! -name '*.pyc' -print0 \
                | LC_ALL=C sort -z | xargs -0 -r sha256sum
        } | awk '{print $1}' | sha256sum | awk '{print $1}'
    )

    if [[ -z ${UCONSOLE_FORCE_HOST_VERIFY:-} && -s $verify_stamp ]]; then
        if [[ $(<"$verify_stamp") == "$verify_digest" ]]; then
            printf 'HOST_CROSS_BUILD_OK\n'
            return 0
        fi
    fi

    mkdir -p "$work/verify"
    bsdtar -xf "$yaml_pkg" -C "$work/verify"
    bsdtar -xf "$mesh_pkg" -C "$work/verify"
    bsdtar -xf "$direwolf_pkg" -C "$work/verify"
    bsdtar -xf "$gpredict_pkg" -C "$work/verify"
    bsdtar -xf "$sdrpp_pkg" -C "$work/verify"

    local verify_lib_path="$work/verify/usr/lib:$sysroot/usr/lib"
    local bin ld_out
    for bin in \
        "$mepo_root/usr/local/bin/mepo" \
        "$work/verify/usr/bin/direwolf" \
        "$work/verify/usr/bin/gpredict" \
        "$work/verify/usr/bin/sdrpp" \
        "$work/verify/usr/bin/meshtasticd" \
        "$glycin_so"; do
        file -b "$bin" | grep -q 'ARM aarch64'
        if ! ld_out=$( "${target_exec[@]}" "$sysroot/usr/lib/ld-linux-aarch64.so.1" \
            --library-path "$verify_lib_path" --list "$bin" 2>&1) || grep -Fq 'not found' <<< "$ld_out"; then
            printf 'Unresolved ARM64 dependency in %s\n%s\n' "$bin" "$ld_out" >&2
            exit 1
        fi
    done

    if [[ $host_arch == x86_64 ]]; then
        qemu-aarch64 -L "$sysroot" "$mepo_root/usr/local/bin/mepo" -docmd >/dev/null
    else
        "$sysroot/usr/lib/ld-linux-aarch64.so.1" --library-path "$verify_lib_path" \
            "$mepo_root/usr/local/bin/mepo" -docmd >/dev/null
    fi

    local verify_tmp="$verify_stamp.part.$$.${BASHPID:-$$}"
    printf '%s\n' "$verify_digest" > "$verify_tmp"
    mv -f "$verify_tmp" "$verify_stamp"
    printf 'HOST_CROSS_BUILD_OK\n'
}
