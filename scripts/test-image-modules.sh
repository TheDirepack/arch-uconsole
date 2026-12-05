#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
select_modules() { bash select-image-modules.sh "$@"; }
[[ $(select_modules pull_request cm4) == '["cm4"]' ]]
[[ $(select_modules pull_request cm5) == '["cm4"]' ]]
[[ $(select_modules pull_request both) == '["cm4"]' ]]
[[ $(select_modules push cm4) == '["cm4","cm5"]' ]]
[[ $(select_modules workflow_dispatch cm4) == '["cm4"]' ]]
[[ $(select_modules workflow_dispatch cm5) == '["cm5"]' ]]
[[ $(select_modules workflow_dispatch both) == '["cm4","cm5"]' ]]
if select_modules workflow_dispatch invalid; then exit 1; fi
if select_modules unknown cm4; then exit 1; fi
echo "Image module selection tests passed."
