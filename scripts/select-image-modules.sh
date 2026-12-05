#!/usr/bin/env bash
# Choose image build coverage, independently of the fast configuration tests.
set -euo pipefail
[[ $# == 2 ]] || exit 2
case "$1" in
    pull_request) echo '["cm4"]' ;;
    push) echo '["cm4","cm5"]' ;; # This workflow's only push trigger is v* tags.
    workflow_dispatch)
        case "$2" in
            cm4) echo '["cm4"]' ;;
            cm5) echo '["cm5"]' ;;
            both) echo '["cm4","cm5"]' ;;
            *) echo "Invalid compute module: $2" >&2; exit 2 ;;
        esac ;;
    *) echo "Unsupported image workflow event: $1" >&2; exit 2 ;;
esac
