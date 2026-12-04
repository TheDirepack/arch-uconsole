#!/usr/bin/env bash
# Mock native utilities; never change the real system account or network.
set -euo pipefail
cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
wizard="$PWD/config/image/core/usr/local/libexec/uconsole-first-boot"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/bin" "$work/state"
export STATE_DIRECTORY="$work/state" TEST_LOG="$work/log"
export TEST_LAST_CHANGE="$work/last-change" TEST_ONLINE="$work/online"
export TEST_PASSWD=0 TEST_NMTUI=0 TEST_TZ=0
export PATH="$work/bin:$PATH"

cat > "$work/bin/getent" <<'MOCK'
#!/bin/sh
[ "$*" = 'shadow alarm' ] || exit 2
printf 'alarm:mock-password-hash:%s:0:99999:7:::\n' "$(cat "$TEST_LAST_CHANGE")"
MOCK
cat > "$work/bin/passwd" <<'MOCK'
#!/bin/sh
printf 'passwd %s\n' "$*" >> "$TEST_LOG"
[ "$TEST_PASSWD" = 0 ] || exit 1
printf '12345\n' > "$TEST_LAST_CHANGE"
MOCK
cat > "$work/bin/tzselect" <<'MOCK'
#!/bin/sh
printf 'tzselect\n' >> "$TEST_LOG"
printf 'America/Chicago\n'
MOCK
cat > "$work/bin/timedatectl" <<'MOCK'
#!/bin/sh
printf 'timedatectl %s\n' "$*" >> "$TEST_LOG"
exit "$TEST_TZ"
MOCK
cat > "$work/bin/nm-online" <<'MOCK'
#!/bin/sh
test -e "$TEST_ONLINE"
MOCK
cat > "$work/bin/nmtui" <<'MOCK'
#!/bin/sh
printf 'nmtui %s\n' "$*" >> "$TEST_LOG"
[ "$TEST_NMTUI" = 0 ] || exit 1
touch "$TEST_ONLINE"
MOCK
chmod +x "$work/bin/"*

reset() {
    rm -f "$STATE_DIRECTORY"/first-boot-setup.* "$TEST_ONLINE"
    printf '0\n' > "$TEST_LAST_CHANGE"
    : > "$TEST_LOG"
}
marker="$STATE_DIRECTORY/first-boot-setup.done"
reset

# Offline setup: password required; timezone and network explicitly skipped.
printf 's\ns\n' | bash "$wizard"
[[ -e "$marker" ]]
[[ $(cat "$TEST_LOG") == 'passwd alarm' ]]
: > "$TEST_LOG"
bash "$wizard" </dev/null
[[ ! -s "$TEST_LOG" ]]

# Mandatory password failure never completes or advances.
reset
if TEST_PASSWD=1 bash "$wizard" </dev/null; then exit 1; fi
[[ ! -e "$marker" ]]
[[ ! -e "$STATE_DIRECTORY/first-boot-setup.timezone" ]]

# Interrupted setup resumes without changing the password/timezone again.
reset
printf 'y\nq\n' | bash "$wizard"
[[ ! -e "$marker" ]]
[[ -e "$STATE_DIRECTORY/first-boot-setup.timezone" ]]
[[ ! -e "$STATE_DIRECTORY/first-boot-setup.network" ]]
printf 'y\n' | bash "$wizard"
[[ -e "$marker" ]]
[[ $(grep -c '^passwd alarm$' "$TEST_LOG") == 1 ]]
[[ $(grep -c '^timedatectl set-timezone America/Chicago$' "$TEST_LOG") == 1 ]]
[[ $(grep -c '^nmtui connect$' "$TEST_LOG") == 1 ]]

# Failed timezone command stays pending and can be retried or skipped.
reset
if printf 'y\n' | TEST_TZ=1 bash "$wizard"; then exit 1; fi
[[ ! -e "$marker" && ! -e "$STATE_DIRECTORY/first-boot-setup.timezone" ]]
printf 's\ns\n' | bash "$wizard"
[[ -e "$marker" ]]
[[ $(grep -c '^passwd alarm$' "$TEST_LOG") == 1 ]]

# Failed network connection stays pending.
reset
if printf 's\ny\n' | TEST_NMTUI=1 bash "$wizard"; then exit 1; fi
[[ ! -e "$marker" && ! -e "$STATE_DIRECTORY/first-boot-setup.network" ]]
printf 's\n' | bash "$wizard"
[[ -e "$marker" ]]

# Existing configured password and active network need no reconfiguration.
reset
printf '12345\n' > "$TEST_LAST_CHANGE"
touch "$TEST_ONLINE"
printf 's\n' | bash "$wizard"
[[ -e "$marker" && ! -s "$TEST_LOG" ]]
echo 'First-boot setup tests passed.'
