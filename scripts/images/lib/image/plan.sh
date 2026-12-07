# shellcheck shell=bash
# CLI parsing, checkpoint planning, VM sizing, and dry-run reporting for
# scripts/build-desktop-images.sh.

usage() {
    cat <<'EOF'
Usage: build-desktop-images.sh [OPTIONS] [PROFILE...]

Build flashable uConsole CM4 or CM5 images (`core`, `plasma-bigscreen`, `niri-dux`).
When no PROFILE is given, builds all three profiles.

Options:
  --host-only, --stage-only
                    Run host staging (prepare_host_stage + e2fsck -fn) only;
                    do not boot QEMU or write to images/.
  --dry-run         Resolve profiles, checkpoint plan, VM sizing, parallel mode,
                    and compression mode, then print the plan and exit.
  --parallel        Build desktop profiles (plasma-bigscreen, niri-dux)
                    concurrently after the selected module's Core checkpoint is ready.
  --reuse-core      Reuse matching <module>-core.img; reject an existing stale checkpoint.
  --rebuild-base    Force rebuilding the <module>-common.img base checkpoint.
  --rebuild-core    Force rebuilding the <module>-core.img core checkpoint.
  --fast-compress   Use xz preset 1 instead of preset 6 (with ARM64 BCJ).
  --no-compress     Write only raw .img files in images/ (skip .img.xz/.sha256).
  --no-raw          Write only .img.xz and .sha256 in images/ (skip raw .img).
  -h, --help        Show this help message and exit.

Environment overrides:
  UCONSOLE_BUILD_DIR         Intermediate/checkpoint dir (default: .image-build)
  UCONSOLE_IMAGE_DIR         Output image dir (default: images)
  UCONSOLE_IMAGE_SIZE        Target disk image size (default: 28G)
  UCONSOLE_MODULE            cm4 (default) or experimental cm5
  UCONSOLE_VM_CPUS           Override adaptive QEMU vCPU count
  UCONSOLE_VM_MEMORY         Override adaptive QEMU RAM in MiB
  UCONSOLE_VM_TIMEOUT        QEMU guest timeout (default: 240m)
  UCONSOLE_XZ_THREADS        xz compression threads (default: 4)
  UCONSOLE_SKIP_HOST_PREFETCH  Set non-empty to skip host pacman prefetch & attach cache.img
  UCONSOLE_SKIP_HOST_WHEELS    Set non-empty to skip host wheelhouse & stage raw chirp-src
  UCONSOLE_SKIP_HOST_CROSS     Set non-empty to skip host ARM64 compilation
  UCONSOLE_PREBUILT_DIR        Verified package/wheel bundle for Core staging
  UCONSOLE_DISPOSABLE_BUILD    Set to 1 to consume checkpoints and prune package caches
  UCONSOLE_FROZEN_SYNC         Set to 1 to require preloaded repository databases
  UCONSOLE_VM_ACCEL            auto (default), tcg, or kvm on ARM64
EOF
}

parse_build_args() {
    local -a raw_profiles=()
    local -A seen_profiles=()
    local profile

    while (( $# > 0 )); do
        case $1 in
            --host-only|--stage-only)
                host_only=1
                ;;
            --dry-run)
                dry_run=1
                ;;
            --no-compress)
                no_compress=1
                ;;
            --no-raw)
                no_raw=1
                ;;
            --fast-compress)
                fast_compress=1
                ;;
            --parallel)
                parallel_desktops=1
                ;;
            --reuse-core)
                reuse_core=1
                ;;
            --rebuild-base)
                rebuild_base=1
                ;;
            --rebuild-core)
                rebuild_core=1
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            --)
                shift
                raw_profiles+=("$@")
                break
                ;;
            -*)
                printf 'Unknown option: %s\n' "$1" >&2
                exit 2
                ;;
            *)
                raw_profiles+=("$1")
                ;;
        esac
        shift
    done

    if (( reuse_core && (rebuild_core || rebuild_base) )); then
        printf 'Cannot combine --reuse-core with a forced base/Core rebuild\n' >&2
        exit 2
    fi
    if (( no_raw && no_compress )); then
        printf 'Cannot disable both output formats\n' >&2
        exit 2
    fi

    if (( ${#raw_profiles[@]} == 0 )); then
        raw_profiles=(core plasma-bigscreen niri-dux)
    fi

    profiles=()
    desktop_profiles=()
    want_core=0
    for profile in "${raw_profiles[@]}"; do
        case $profile in
            core|plasma-bigscreen|niri-dux) ;;
            *)
                printf 'Unknown image profile: %s\n' "$profile" >&2
                exit 2
                ;;
        esac
        if [[ -n ${seen_profiles[$profile]:-} ]]; then
            continue
        fi
        seen_profiles[$profile]=1
        profiles+=("$profile")
        if [[ $profile == core ]]; then
            want_core=1
        else
            desktop_profiles+=("$profile")
        fi
    done

    build=$(realpath -m "$build")
    output=$(realpath -m "$output")
    disposable=${UCONSOLE_DISPOSABLE_BUILD:-0}
    if [[ $disposable == 1 ]] && (( host_only || parallel_desktops || ${#profiles[@]} != 1 )); then
        echo "Disposable builds require exactly one profile and no --host-only/--parallel." >&2
        exit 2
    fi
}

# Dry runs and actual builds use identical checkpoint planning.
plan_checkpoints() {
    base_key=$("$repo/scripts/images/checkpoint-key" "$repo" "$build" base "$image_size" "$base_tag")
    core_key=$("$repo/scripts/images/checkpoint-key" "$repo" "$build" core "$image_size" "$base_tag") || core_key=
    base_exists=0
    core_exists=0
    if [[ -s "$build/$module-common.img" && -s "$build/$module-common.key" &&
          $(cat "$build/$module-common.key") == "$base_key" ]]; then
        base_exists=1
    fi
    if [[ -n $core_key && -s "$build/$module-core.img" && -s "$build/$module-core.key" &&
          $(cat "$build/$module-core.key") == "$core_key" ]]; then
        core_exists=1
    fi
    if [[ ${UCONSOLE_FORCE_SYNC:-0} == 1 && ${UCONSOLE_FROZEN_SYNC:-0} != 1 &&
          -z ${UCONSOLE_SKIP_HOST_PREFETCH:-} ]]; then
        core_exists=0
    fi
    if (( reuse_core && ! core_exists )) && [[ -s "$build/$module-core.img" ]]; then
        echo 'Core checkpoint inputs or repository snapshot changed; use --rebuild-core.' >&2
        return 1
    fi
    need_core_build=0
    if (( rebuild_core || rebuild_base || ! core_exists || (want_core && ! reuse_core) )); then
        need_core_build=1
    fi
    need_base_build=0
    if (( rebuild_base || (need_core_build && ! base_exists) )); then
        need_base_build=1
    fi
}

compute_vm_resources() {
    host_cpus=$(nproc 2>/dev/null || echo 4)
    default_vm_cpus=$(( host_cpus < 4 ? host_cpus : 4 ))
    if (( default_vm_cpus < 1 )); then
        default_vm_cpus=1
    fi
    vm_cpus=${UCONSOLE_VM_CPUS:-$default_vm_cpus}

    host_mem_mb=$(awk '/^MemTotal:/ {printf "%d\n", $2 / 1024}' /proc/meminfo 2>/dev/null || echo 8192)
    default_vm_mem_mb=$(( host_mem_mb / 4 ))
    if (( default_vm_mem_mb < 2048 )); then
        default_vm_mem_mb=2048
    elif (( default_vm_mem_mb > 4096 )); then
        default_vm_mem_mb=4096
    fi
    vm_mem_mb=${UCONSOLE_VM_MEMORY:-$default_vm_mem_mb}

    xz_threads=${UCONSOLE_XZ_THREADS:-4}

    effective_parallel=0
    if (( parallel_desktops && ${#desktop_profiles[@]} > 1 )) && [[ -z ${UCONSOLE_SKIP_HOST_PREFETCH:-} ]]; then
        effective_parallel=1
    fi
}

print_dry_run_plan() {
    local base_status core_status prefetch_desc wheels_desc cross_desc parallel_desc compress_desc xz_level
    local -a dry_stage_profiles=()

    if (( need_base_build )); then
        if (( base_exists )); then
            base_status="HIT (rebuild: --rebuild-base)"
        else
            base_status="MISS or STALE (build)"
        fi
    elif (( base_exists )); then
        if (( need_core_build )); then
            base_status="HIT (reuse)"
        else
            base_status="HIT (unused; core reused)"
        fi
    else
        base_status="MISS (unused; core reused)"
    fi

    if (( need_core_build )); then
        if (( core_exists )); then
            if (( rebuild_core )); then
                core_status="HIT (rebuild: --rebuild-core)"
            elif (( rebuild_base )); then
                core_status="HIT (rebuild: --rebuild-base)"
            elif (( want_core )); then
                core_status="HIT (rebuild: core requested)"
            else
                core_status="HIT (rebuild)"
            fi
        else
            core_status="MISS or STALE (build)"
        fi
    else
        core_status="HIT (reuse)"
    fi

    if [[ -n ${UCONSOLE_SKIP_HOST_PREFETCH:-} ]]; then
        prefetch_desc="disabled (UCONSOLE_SKIP_HOST_PREFETCH set; attach cache.img)"
    else
        prefetch_desc="enabled (host-prefetch-packages; omit cache.img)"
    fi

    if [[ -n ${UCONSOLE_SKIP_HOST_WHEELS:-} ]]; then
        wheels_desc="disabled (UCONSOLE_SKIP_HOST_WHEELS set; raw chirp-src fallback)"
    else
        wheels_desc="enabled (host-build-wheels)"
    fi

    if [[ -n ${UCONSOLE_SKIP_HOST_CROSS:-} ]]; then
        cross_desc="disabled (UCONSOLE_SKIP_HOST_CROSS set)"
    elif { { [[ $(uname -m) == aarch64 ]] && command -v g++ >/dev/null 2>&1; } || { [[ $(uname -m) == x86_64 ]] && command -v aarch64-linux-gnu-g++ >/dev/null 2>&1; }; }; then
        cross_desc="enabled (aarch64-linux-gnu-g++ detected)"
    else
        cross_desc="disabled (aarch64-linux-gnu-g++ not found)"
    fi

    if (( host_only )); then
        parallel_desc="n/a (--host-only)"
    elif (( effective_parallel )); then
        parallel_desc="enabled (concurrent desktops: ${desktop_profiles[*]})"
    elif (( parallel_desktops )) && [[ -n ${UCONSOLE_SKIP_HOST_PREFETCH:-} ]] && (( ${#desktop_profiles[@]} > 1 )); then
        parallel_desc="sequential (forced by UCONSOLE_SKIP_HOST_PREFETCH shared cache.img)"
    elif (( parallel_desktops )); then
        parallel_desc="sequential (only ${#desktop_profiles[@]} desktop profile requested)"
    else
        parallel_desc="sequential"
    fi

    if (( host_only )); then
        compress_desc="none (--host-only)"
    else
        xz_level="preset=6 + ARM64 BCJ"
        if (( fast_compress )); then
            xz_level="preset=1 + ARM64 BCJ"
        fi
        if (( no_raw && no_compress )); then
            compress_desc="none (--no-raw and --no-compress)"
        elif (( no_compress )); then
            compress_desc="raw .img only (--no-compress)"
        elif (( no_raw )); then
            compress_desc="xz ($xz_level, -T$xz_threads) + sha256 only (--no-raw)"
        else
            compress_desc="raw .img + xz ($xz_level, -T$xz_threads) + sha256"
        fi
    fi

    if (( host_only )); then
        if (( need_base_build )); then
            dry_stage_profiles+=(base)
        fi
        if (( need_core_build && ! want_core )); then
            dry_stage_profiles+=(core)
        fi
        dry_stage_profiles+=("${profiles[@]}")
    fi

    printf 'Dry-run plan:\n'
    printf '  Profiles:         %s\n' "${profiles[*]}"
    if (( host_only )); then
        printf '  Mode:             host-only (prepare_host_stage + e2fsck -fn; no QEMU, no images/)\n'
        printf '  Stage targets:    %s\n' "${dry_stage_profiles[*]}"
    else
        printf '  Mode:             full build\n'
    fi
    printf '  Build dir:        %s\n' "$build"
    printf '  Output dir:       %s\n' "$output"
    printf '  Image size:       %s\n' "$image_size"
    printf '  Module:           %s\n' "$module"
    printf '  %s-common.img:   %s\n' "$module" "$base_status"
    printf '  %s-core.img:     %s\n' "$module" "$core_status"
    printf '  Host prefetch:    %s\n' "$prefetch_desc"
    printf '  Host wheelhouse:  %s\n' "$wheels_desc"
    printf '  Host cross-build: %s\n' "$cross_desc"
    printf '  VM resources:     %s vCPUs (host %s), %s MiB RAM (host %s MiB), tcg=multi,tb-size=512, timeout=%s\n' \
        "$vm_cpus" "$host_cpus" "$vm_mem_mb" "$host_mem_mb" "${UCONSOLE_VM_TIMEOUT:-240m}"
    printf '  Parallel mode:    %s\n' "$parallel_desc"
    printf '  Compression:      %s\n' "$compress_desc"
}
