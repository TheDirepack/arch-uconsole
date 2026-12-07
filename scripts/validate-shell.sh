#!/usr/bin/env bash
# Validate tracked shell sources without executing provisioning code.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

status=0
while IFS= read -r -d '' path; do
    [[ -f $path ]] || continue
    IFS= read -r first < "$path" || true
    shell=
    case "$path" in
        */PKGBUILD) shell=bash ;;
        *)
            case "$first" in
                '#!'*bash*|'# shellcheck shell=bash'*) shell=bash ;;
                '#!'*'/sh'|'#!'*'/env sh'|'# shellcheck shell=sh'*) shell=sh ;;
            esac
            ;;
    esac
    [[ -n $shell ]] || continue
    printf 'Checking %s (%s)\n' "$path" "$shell"
    "$shell" -n "$path" || status=1
    # Start with error-level diagnostics; address existing warnings separately.
    shellcheck --shell="$shell" --severity=error "$path" || status=1
done < <(git ls-files -z -- scripts config)

exit "$status"
