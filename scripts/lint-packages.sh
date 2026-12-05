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
        args=()
    else
        args=(-r fileownership,permissions)
    fi
    output=$(namcap "${args[@]}" "$file" 2>&1) || status=1
    printf '%s\n' "$output"
    if grep -Eq '(^|[[:space:]])E:' <<< "$output"; then status=1; fi
done
exit "$status"
