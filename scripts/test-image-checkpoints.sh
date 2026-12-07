#!/usr/bin/env bash
# Test the actual planner without downloads, QEMU or large disk images.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp -a "$repo/scripts" "$repo/config" "$work/"
export UCONSOLE_BUILD_DIR="$work/build" UCONSOLE_IMAGE_DIR="$work/output"
unset UCONSOLE_FORCE_SYNC UCONSOLE_FROZEN_SYNC UCONSOLE_SKIP_HOST_PREFETCH UCONSOLE_SKIP_HOST_WHEELS UCONSOLE_SKIP_HOST_CROSS UCONSOLE_DISPOSABLE_BUILD
export UCONSOLE_IMAGE_SIZE=28G
build="$UCONSOLE_BUILD_DIR"
mkdir -p "$build/downloads/pacman-sync"
for name in core extra alarm aur uconsole-arch steam-core steam-extra archlinuxcn arch4edu blackarch; do
    printf '%s\n' "$name" > "$build/downloads/pacman-sync/$name.db"
done
builder="$work/scripts/build-desktop-images.sh"
key="$work/scripts/images/checkpoint-key"
plan() { bash "$builder" --dry-run "$@"; }
stamp() {
    "$key" "$work" "$build" base 28G v2026.07.04 > "$build/cm4-common.key"
    "$key" "$work" "$build" core 28G v2026.07.04 > "$build/cm4-core.key"
}
printf 'base fixture\n' > "$build/cm4-common.img"
printf 'core fixture\n' > "$build/cm4-core.img"
plan niri-dux | grep -F 'MISS or STALE (build)'
if plan --reuse-core niri-dux; then exit 1; fi
stamp
plan niri-dux | grep -F 'HIT (reuse)'
plan --reuse-core core | grep -F 'HIT (reuse)'
printf '\n// test desktop change\n' >> "$work/scripts/images/niri.kdl"
plan --reuse-core niri-dux | grep -F 'HIT (reuse)'
printf '\n# test core change\n' >> "$work/scripts/images/common-packages.txt"
if plan --reuse-core niri-dux; then exit 1; fi
plan niri-dux | grep -F 'MISS or STALE (build)'
stamp
printf 'new snapshot\n' >> "$build/downloads/pacman-sync/extra.db"
if plan --reuse-core niri-dux; then exit 1; fi
stamp
if UCONSOLE_IMAGE_SIZE=32G plan --reuse-core niri-dux; then exit 1; fi
if plan --reuse-core --rebuild-base niri-dux; then exit 1; fi
if plan --no-raw --no-compress core; then exit 1; fi
plan --rebuild-base niri-dux | grep -F 'HIT (rebuild: --rebuild-base)'
stamp
printf '\n# test package lib change\n' >> "$work/scripts/images/lib/packages/recipes.sh"
if plan --reuse-core niri-dux; then exit 1; fi
pkg_plan=$(plan niri-dux)
grep -F 'cm4-common.img:   HIT (reuse)' <<< "$pkg_plan"
grep -F 'cm4-core.img:     MISS or STALE (build)' <<< "$pkg_plan"
stamp
printf '\n# test image lib change\n' >> "$work/scripts/images/lib/image/plan.sh"
if plan --reuse-core niri-dux; then exit 1; fi
img_plan=$(plan niri-dux)
grep -F 'cm4-common.img:   MISS or STALE (build)' <<< "$img_plan"
grep -F 'cm4-core.img:     MISS or STALE (build)' <<< "$img_plan"
stamp
rm "$build/downloads/pacman-sync/extra.db"
if plan --reuse-core niri-dux; then exit 1; fi
[[ ! -e $UCONSOLE_IMAGE_DIR ]]
echo 'Checkpoint planning tests passed.'
