#!/usr/bin/env bash
# Assemble flashable CM4/CM5 core and desktop images.
# Downloads, package prefetch, Python wheelhouse builds, extraction, boot
# firmware/config patching, static config overlays, and (when
# aarch64-linux-gnu-g++ is available) ARM64 package cross-compilation run
# natively on the host; the ARM64 QEMU VM runs only offline/cached pacman,
# Python venv setup, mkinitcpio, and systemd/session wiring.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
build=${UCONSOLE_BUILD_DIR:-"$repo/.image-build"}
output=${UCONSOLE_IMAGE_DIR:-"$repo/images"}
image_size=${UCONSOLE_IMAGE_SIZE:-28G}
base_tag=v2026.07.04
module=${UCONSOLE_MODULE:-cm4}
case $module in cm4|cm5) ;; *) echo 'UCONSOLE_MODULE must be cm4 or cm5' >&2; exit 2 ;; esac
export UCONSOLE_MODULE="$module"
base_url="https://github.com/wdkdot/uconsole-arch/releases/download/$base_tag/uconsole-arch-$module.img.zst"
virt_url=https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/aarch64/netboot

host_only=0
dry_run=0
no_compress=0
no_raw=0
fast_compress=0
parallel_desktops=0
reuse_core=0
rebuild_base=0
rebuild_core=0
disposable=0
want_core=0
profiles=()
desktop_profiles=()

base_key=
core_key=
base_exists=0
core_exists=0
need_core_build=0
need_base_build=0
host_cpus=0
default_vm_cpus=0
vm_cpus=0
host_mem_mb=0
default_vm_mem_mb=0
vm_mem_mb=0
zstd_threads=4
effective_parallel=0

# shellcheck source=images/lib/image/plan.sh
source "$repo/scripts/images/lib/image/plan.sh"
# shellcheck source=images/lib/image/stage.sh
source "$repo/scripts/images/lib/image/stage.sh"
# shellcheck source=images/lib/image/vm.sh
source "$repo/scripts/images/lib/image/vm.sh"

parse_build_args "$@"
plan_checkpoints
compute_vm_resources

if (( dry_run )); then
    print_dry_run_plan
    exit 0
fi

build_start=$SECONDS

mkdir -p "$build"
if (( ! host_only )); then
    mkdir -p "$output"
fi
dl="$build/downloads"
mkdir -p "$dl"
exec 9>"$build/.lock"
flock -n 9
plan_checkpoints

work_root=$(mktemp -d "$build/work.XXXXXX")
trap 'rm -rf -- "$work_root"' EXIT
payload_template="$work_root/payload-template"

# Freeze one database snapshot per build; preserve the matching snapshot
# when reusing an existing Core.
if [[ -z ${UCONSOLE_SKIP_HOST_PREFETCH:-} ]]; then
    if (( need_core_build )); then
        "$repo/scripts/images/host-prefetch-packages" "$repo" "$build" sync-only "$work_root/sync"
    fi
    export UCONSOLE_FROZEN_SYNC=1
    core_key=$("$repo/scripts/images/checkpoint-key" "$repo" "$build" core "$image_size" "$base_tag")
fi

if (( host_only )); then
    run_host_only_stages
    exit 0
fi

prepare_host_artifacts

if (( need_base_build )); then
    build_base_checkpoint
fi

if (( need_core_build )); then
    build_core_checkpoint
fi

if (( want_core )); then
    package_image_output core "$build/$module-core.img"
    if [[ $disposable == 1 ]]; then rm -f -- "$build/$module-core.img"; fi
fi

if (( ${#desktop_profiles[@]} > 0 )); then
    build_desktop_profiles
fi

log_phase "total" "$build_start"
