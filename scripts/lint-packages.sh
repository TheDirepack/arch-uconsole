#!/usr/bin/env bash
# Gate portable package rules; dependencies are checked against ARM64
# sysroot/guest, not an unrelated x86 Arch installation.
set -euo pipefail
export LC_ALL=C
[[ $# -gt 0 ]] || exit 2
status=0
for file in "$@"; do
    test -f "$file"
    if [[ ${file##*/} == PKGBUILD ]]; then
        rules=arrays,badbackups,capsnames,checksums,invalidstartdir,url
    else
        rules=capsnamespkg,fileownership,permissions
    fi
    output=$(namcap -r "$rules" "$file" 2>&1) || status=1
    printf '%s\n' "$output"
    if grep -Eq '(^|[[:space:]])E:' <<< "$output"; then status=1; fi
done
exit "$status"
