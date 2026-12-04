#!/usr/bin/env bash
# Exercise unsplit, split, checksum failure and missing-image cases.
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/images"
for profile in core plasma-bigscreen niri-dux; do
    name="uconsole-cm4-$profile.img.zst"
    # Random bytes keep compressed size above the small split test limit.
    head -c 4096 /dev/urandom | zstd -q -o "$work/images/$name"
    (cd "$work/images" && sha256sum "$name" > "$name.sha256")
done
bash "$repo/scripts/prepare-release-assets.sh" "$work/images" "$work/full"
(cd "$work/full" && sha256sum -c ./*.img.zst.sha256)
RELEASE_PART_BYTES=1024 bash "$repo/scripts/prepare-release-assets.sh" "$work/images" "$work/split"
for profile in core plasma-bigscreen niri-dux; do
    name="uconsole-cm4-$profile.img.zst"
    (
        cd "$work/split"
        sha256sum -c "$name.parts.sha256"
        cat "$name".part-* > "$name"
        sha256sum -c "$name.sha256"
        zstd -t "$name"
    )
done
printf 'corrupt' >> "$work/images/uconsole-cm4-core.img.zst"
if bash "$repo/scripts/prepare-release-assets.sh" "$work/images" "$work/bad"; then
    echo "Corrupt image accepted" >&2; exit 1
fi
rm "$work/images/uconsole-cm4-core.img.zst"
if bash "$repo/scripts/prepare-release-assets.sh" "$work/images" "$work/missing"; then
    echo "Missing image accepted" >&2; exit 1
fi
echo "Release asset tests passed."
