#!/usr/bin/env bash
# Mock native utilities; never touch real account, home, clock or network.
set -euo pipefail
cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Rewrite only the mock's home prefix; production always uses /home.
sed "s|/home/|$work/home/|g" config/image/core/usr/local/libexec/uconsole-first-boot > "$work/wizard"
wizard="$work/wizard"
chmod +x "$wizard"
mkdir -p "$work/bin" "$work/state" "$work/defaults" "$work/home"
export STATE_DIRECTORY="$work/state" UCONSOLE_ACCOUNT_DEFAULTS="$work/defaults"
export TEST_LOG="$work/log" TEST_ACCOUNT="$work/account" TEST_HOME="$work/home"
export TEST_LAST_CHANGE="$work/last-change" TEST_ONLINE="$work/online"
export TEST_PASSWD=0 TEST_NMTUI=0 TEST_TZ=0
export PATH="$work/bin:$PATH"
printf '/bin/bash\n' > "$work/defaults/shell"
printf '%s\n' audio video wheel gpio uucp rtlsdr > "$work/defaults/groups"

cat > "$work/bin/getent" <<'MOCK'
#!/bin/sh
case "$1:$2" in
    passwd:root|passwd:daemon) exit 0 ;;
    group:audio|group:video|group:wheel|group:gpio|group:uucp|group:rtlsdr) exit 0 ;;
    group:reserved) exit 0 ;;
esac
[ -f "$TEST_ACCOUNT" ] && [ "$2" = "$(cat "$TEST_ACCOUNT")" ] || exit 2
case "$1" in
    passwd) printf '%s:x:1000:1000::%s/%s:/bin/bash\n' "$2" "$TEST_HOME" "$2" ;;
    shadow) printf '%s:mock-hash:%s:0:99999:7:::\n' "$2" "$(cat "$TEST_LAST_CHANGE")" ;;
    group) exit 0 ;;
    *) exit 2 ;;
esac
MOCK
cat > "$work/bin/id" <<'MOCK'
#!/bin/sh
[ "$2" = "$(cat "$TEST_ACCOUNT")" ] || exit 1
case "$1" in
    -gn) printf '%s\n' "$2" ;;
    -Gn) printf '%s audio video wheel gpio uucp rtlsdr\n' "$2" ;;
    *) exit 1 ;;
esac
MOCK
cat > "$work/bin/stat" <<'MOCK'
#!/bin/sh
if [ "$1" = -c ] && [ "$2" = %u ]; then
    printf '1000\n'
else
    exit 1
fi
MOCK
cat > "$work/bin/useradd" <<'MOCK'
#!/bin/sh
printf 'useradd %s\n' "$*" >> "$TEST_LOG"
[ "$#" = 7 ] && [ "$1" = -m ] && [ "$2" = -U ] && [ "$3" = -s ] &&
[ "$4" = /bin/bash ] && [ "$5" = -G ] && [ "$6" = audio,video,wheel,gpio,uucp,rtlsdr ] || exit 1
[ ! -e "$TEST_ACCOUNT" ] || exit 1
printf '%s\n' "$7" > "$TEST_ACCOUNT"
mkdir "$TEST_HOME/$7"
printf '0\n' > "$TEST_LAST_CHANGE"
MOCK
cat > "$work/bin/passwd" <<'MOCK'
#!/bin/sh
printf 'passwd %s\n' "$*" >> "$TEST_LOG"
[ "$1" = "$(cat "$TEST_ACCOUNT")" ] || exit 1
if [ "$TEST_PASSWD" = once ]; then
    if [ ! -e "$TEST_ACCOUNT.fail-once" ]; then
        touch "$TEST_ACCOUNT.fail-once"
        exit 1
    fi
else
    [ "$TEST_PASSWD" = 0 ] || exit 1
fi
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
    rm -f "$STATE_DIRECTORY"/first-boot-setup.* "$TEST_ONLINE" "$TEST_ACCOUNT" "$TEST_ACCOUNT.fail-once"
    rm -rf -- "$TEST_HOME"
    mkdir "$TEST_HOME"
    printf '0\n' > "$TEST_LAST_CHANGE"
    : > "$TEST_LOG"
}
marker="$STATE_DIRECTORY/first-boot-setup.done"
reset
# No default username; reject invalid names, system accounts, group and home collisions.
mkdir "$TEST_HOME/taken"
printf '\nroot\nBad User\n-daemon\ndaemon\nreserved\ntaken\nradio_user\ns\ns\n' | bash "$wizard"
[[ -e "$marker" && $(cat "$TEST_ACCOUNT") == radio_user ]]
grep -Fxq 'useradd -m -U -s /bin/bash -G audio,video,wheel,gpio,uucp,rtlsdr radio_user' "$TEST_LOG"
grep -Fxq 'passwd radio_user' "$TEST_LOG"
[[ $(wc -l < "$TEST_LOG") == 2 ]]
: > "$TEST_LOG"
bash "$wizard" </dev/null
[[ ! -s "$TEST_LOG" ]]

# EOF without a username never creates an account.
reset
if bash "$wizard" </dev/null; then exit 1; fi
[[ ! -e "$marker" && ! -e "$TEST_ACCOUNT" ]]

# Mandatory password failure resumes the same account rather than creating another.
reset
if printf 'alice\n' | TEST_PASSWD=1 bash "$wizard"; then exit 1; fi
[[ ! -e "$marker" && $(cat "$TEST_ACCOUNT") == alice ]]
[[ ! -e "$STATE_DIRECTORY/first-boot-setup.timezone" ]]
printf 's\ns\n' | bash "$wizard"
[[ -e "$marker" && $(grep -c '^useradd ' "$TEST_LOG") == 1 ]]
[[ $(grep -c '^passwd alice$' "$TEST_LOG") == 2 ]]

# Interrupted setup resumes without changing the password/timezone again.
reset
printf 'bob\ny\nq\n' | bash "$wizard"
[[ ! -e "$marker" && -e "$STATE_DIRECTORY/first-boot-setup.timezone" ]]
[[ ! -e "$STATE_DIRECTORY/first-boot-setup.network" ]]
printf 'y\n' | bash "$wizard"
[[ -e "$marker" ]]
[[ $(grep -c '^useradd ' "$TEST_LOG") == 1 ]]
[[ $(grep -c '^passwd bob$' "$TEST_LOG") == 1 ]]
[[ $(grep -c '^timedatectl set-timezone America/Chicago$' "$TEST_LOG") == 1 ]]
[[ $(grep -c '^nmtui connect$' "$TEST_LOG") == 1 ]]

# A failed timezone or network command remains retryable.
reset
if printf 'charlie\ny\n' | TEST_TZ=1 bash "$wizard"; then exit 1; fi
[[ ! -e "$marker" && ! -e "$STATE_DIRECTORY/first-boot-setup.timezone" ]]
if printf 's\ny\n' | TEST_NMTUI=1 bash "$wizard"; then exit 1; fi
[[ ! -e "$marker" && ! -e "$STATE_DIRECTORY/first-boot-setup.network" ]]
touch "$TEST_ONLINE"
bash "$wizard" </dev/null
[[ -e "$marker" && $(grep -c '^passwd charlie$' "$TEST_LOG") == 1 ]]

# A saved name must not adopt an unrelated existing account or invalid path.
reset
printf 'root\n' > "$STATE_DIRECTORY/first-boot-setup.account"
if bash "$wizard" </dev/null; then exit 1; fi
[[ ! -e "$marker" && ! -e "$TEST_ACCOUNT" ]]
reset
printf 'reserved\n' > "$STATE_DIRECTORY/first-boot-setup.account"
if bash "$wizard" </dev/null; then exit 1; fi
[[ ! -e "$marker" && ! -e "$TEST_ACCOUNT" ]]
# Boot-mode mandatory failure retries without releasing the login path.
reset
printf 'retryuser\n\ns\ns\n' | TEST_PASSWD=once bash "$wizard" --boot
[[ -e "$marker" && -e "$STATE_DIRECTORY/first-boot-setup.login-ready" ]]
[[ $(grep -c '^useradd ' "$TEST_LOG") == 1 ]]
[[ $(grep -c '^passwd retryuser$' "$TEST_LOG") == 2 ]]

# Boot-mode optional failure can release login after the account is ready.
reset
printf 'offlineuser\ns\ny\n' | TEST_NMTUI=1 bash "$wizard" --boot
[[ ! -e "$marker" && -e "$STATE_DIRECTORY/first-boot-setup.login-ready" ]]
# Stale readiness must not bypass a newly failed mandatory account step.
reset
touch "$STATE_DIRECTORY/first-boot-setup.login-ready"
printf 'staleuser\n\ns\ns\n' | TEST_PASSWD=once bash "$wizard" --boot
[[ -e "$marker" && $(grep -c '^passwd staleuser$' "$TEST_LOG") == 2 ]]
echo 'First-boot account and setup tests passed.'
