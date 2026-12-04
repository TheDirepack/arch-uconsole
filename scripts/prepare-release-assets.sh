#!/usr/bin/env bash
# Stage verified release assets; GitHub requires each asset to be < 2 GiB.
set -euo pipefail
[[ $# == 2 ]] || { echo "Usage: $0 IMAGE_DIR ASSET_DIR" >&2; exit 2; }
src=$(realpath "$1")
dest=$(realpath -m "$2")
limit=${RELEASE_PART_BYTES:-1992294400}
[[ $limit =~ ^[1-9][0-9]{0,9}$ ]] && (( limit < 2147483648 )) || {
    echo "Invalid RELEASE_PART_BYTES" >&2; exit 2;
}
mkdir "$dest"
for profile in core plasma-bigscreen niri-dux; do
    name="uconsole-cm4-$profile.img.zst"
    image="$src/$name"
    [[ -s $image && -s $image.sha256 ]]
    (cd "$src" && sha256sum --strict -c "$name.sha256")
    expected=$(sha256sum "$image" | cut -d ' ' -f1)
    # Emit normalized checksum for the exact original filename.
    printf '%s  %s\n' "$expected" "$name" > "$dest/$name.sha256"
    zstd -t "$image"
    if (( $(stat -c %s "$image") <= limit )); then
        ln "$image" "$dest/$name" || cp "$image" "$dest/$name"
    else
        split -b "$limit" -d -a 4 "$image" "$dest/$name.part-"
        (
            cd "$dest"
            sha256sum "$name".part-* > "$name.parts.sha256"
            sha256sum -c "$name.parts.sha256"
            actual=$(cat "$name".part-* | sha256sum | cut -d ' ' -f1)
            [[ $actual == "$expected" ]]
        )
    fi
done
