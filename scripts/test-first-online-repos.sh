#!/usr/bin/env bash
# Test the installed first-online script with mocked network/pacman commands.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
script="$PWD/config/image/core/usr/local/libexec/uconsole-first-online-repos"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/bin" "$work/state"
export STATE_DIRECTORY="$work/state" TEST_LOG="$work/log"
export PATH="$work/bin:$PATH"
export TEST_NETWORK=0 TEST_REFRESH=0 TEST_PACMAN=0
export TEST_REPOS=$'core\nextra\nalarm\naur\nuconsole-arch\nsteam-core\nsteam-extra\narchlinuxcn\narch4edu\nblackarch'
cat > "$work/bin/nm-online" <<'MOCK'
#!/bin/sh
exit "$TEST_NETWORK"
MOCK
cat > "$work/bin/pacman-conf" <<'MOCK'
#!/bin/sh
printf '%s\n' "$TEST_REPOS"
MOCK
cat > "$work/bin/systemctl" <<'MOCK'
#!/bin/sh
printf 'systemctl %s\n' "$*" >> "$TEST_LOG"
if [ "$1" = start ]; then exit "$TEST_REFRESH"; fi
MOCK
cat > "$work/bin/pacman" <<'MOCK'
#!/bin/sh
printf 'pacman %s\n' "$*" >> "$TEST_LOG"
exit "$TEST_PACMAN"
MOCK
chmod +x "$work/bin/"*
marker="$STATE_DIRECTORY/first-online-repos.done"

# Offline boot is harmless, with no pacman activity.
: > "$TEST_LOG"
TEST_NETWORK=1 bash "$script"
[[ ! -e "$marker" && ! -s "$TEST_LOG" ]]

# A failed local SteamOS refresh must not advance to pacman or mark success.
: > "$TEST_LOG"
if TEST_REFRESH=1 bash "$script"; then exit 1; fi
[[ ! -e "$marker" ]]
grep -Fxq 'systemctl start steamos-repos.service' "$TEST_LOG"
if grep -q '^pacman ' "$TEST_LOG"; then exit 1; fi

# A failed pacman transaction (e.g. locked database) remains retryable.
: > "$TEST_LOG"
if TEST_PACMAN=1 bash "$script"; then exit 1; fi
[[ ! -e "$marker" ]]
grep -Fxq 'pacman -Syy --needed --noconfirm archlinuxarm-keyring archlinuxcn/archlinuxcn-keyring arch4edu/arch4edu-keyring blackarch/blackarch-keyring' "$TEST_LOG"

# A successful refresh uses normal signatures/locks and is one-time.
: > "$TEST_LOG"
bash "$script"
[[ -s "$marker" ]]
[[ $(head -n1 "$TEST_LOG") == 'systemctl start steamos-repos.service' ]]
grep -Fxq 'pacman -Syy --needed --noconfirm archlinuxarm-keyring archlinuxcn/archlinuxcn-keyring arch4edu/arch4edu-keyring blackarch/blackarch-keyring' "$TEST_LOG"
: > "$TEST_LOG"
bash "$script"
[[ ! -s "$TEST_LOG" ]]

# Disabled repositories are respected rather than being silently re-enabled.
rm -f "$marker"
: > "$TEST_LOG"
TEST_REPOS=$'core\nextra\nalarm\naur\narch4edu' bash "$script"
[[ -s "$marker" ]]
grep -Fxq 'pacman -Syy --needed --noconfirm archlinuxarm-keyring arch4edu/arch4edu-keyring' "$TEST_LOG"
if grep -q '^systemctl start' "$TEST_LOG"; then exit 1; fi
echo 'First-online repository refresh tests passed.'
