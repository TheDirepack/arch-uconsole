#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname -- "${BASH_SOURCE[0]}")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
sed "s|/home/|$work/home/|g" config/image/core/usr/local/libexec/uconsole-first-boot > "$work/wizard"
mkdir -p "$work/bin" "$work/defaults" "$work/home" "$work/state"
export STATE_DIRECTORY="$work/state" UCONSOLE_ACCOUNT_DEFAULTS="$work/defaults"
export TEST_LOG="$work/log" TEST_ACCOUNT="$work/account" TEST_PASSWORD="$work/password"
export TEST_ONLINE=0 TEST_WIFI_FAIL=0 TEST_PASSWD_FAIL=0
export PATH="$work/bin:$PATH"
printf '/bin/bash\n' > "$work/defaults/shell"
printf '%s\n' audio video wheel gpio uucp rtlsdr > "$work/defaults/groups"
cat > "$work/bin/getent" <<'MOCK'
#!/bin/sh
case "$1:$2" in
  passwd:root|passwd:daemon|group:reserved) exit 0 ;;
esac
[ -e "$TEST_ACCOUNT" ] && [ "$2" = "$(cat "$TEST_ACCOUNT")" ]
MOCK
cat > "$work/bin/useradd" <<'MOCK'
#!/bin/sh
printf 'useradd %s\n' "$*" >> "$TEST_LOG"
[ "$#" = 7 ] && [ "$1" = -m ] && [ "$2" = -U ] && [ "$3" = -s ] &&
[ "$4" = /bin/bash ] && [ "$5" = -G ] && [ "$6" = audio,video,wheel,gpio,uucp,rtlsdr ] || exit 1
printf '%s\n' "$7" > "$TEST_ACCOUNT"
MOCK
cat > "$work/bin/passwd" <<'MOCK'
#!/bin/sh
if [ "$1" = -S ]; then
    if [ -e "$TEST_PASSWORD" ]; then echo "$2 P"; else echo "$2 L"; fi
    exit 0
fi
printf 'passwd %s\n' "$*" >> "$TEST_LOG"
if [ "$TEST_PASSWD_FAIL" = 1 ] && [ ! -e "$TEST_PASSWORD.failed" ]; then
    touch "$TEST_PASSWORD.failed"
    exit 1
fi
touch "$TEST_PASSWORD"
MOCK
cat > "$work/bin/nm-online" <<'MOCK'
#!/bin/sh
[ "$TEST_ONLINE" = 1 ]
MOCK
cat > "$work/bin/nmtui" <<'MOCK'
#!/bin/sh
printf 'nmtui %s\n' "$*" >> "$TEST_LOG"
[ "$TEST_WIFI_FAIL" = 0 ]
MOCK
chmod +x "$work/bin/"*
reset() {
    rm -f "$STATE_DIRECTORY"/first-boot-setup.* "$TEST_ACCOUNT" "$TEST_PASSWORD" "$TEST_PASSWORD.failed"
    : > "$TEST_LOG"
}
marker="$STATE_DIRECTORY/first-boot-setup.done"
reset
printf '\nroot\nBad User\ndaemon\nreserved\nradio_user\nn\n' | bash "$work/wizard"
[[ -e "$marker" && $(cat "$TEST_ACCOUNT") == radio_user ]]
grep -Fxq 'useradd -m -U -s /bin/bash -G audio,video,wheel,gpio,uucp,rtlsdr radio_user' "$TEST_LOG"
grep -Fxq 'passwd radio_user' "$TEST_LOG"
[[ $(wc -l < "$TEST_LOG") == 2 ]]
: > "$TEST_LOG"
bash "$work/wizard" </dev/null
[[ ! -s "$TEST_LOG" ]]
reset
printf 'alice\ny\n' | TEST_PASSWD_FAIL=1 TEST_WIFI_FAIL=1 bash "$work/wizard"
[[ -e "$marker" ]]
[[ $(grep -c '^passwd alice$' "$TEST_LOG") == 2 ]]
grep -Fxq 'nmtui connect' "$TEST_LOG"
reset
printf 'wifiuser\n\n' | bash "$work/wizard"
[[ -e "$marker" && $(cat "$TEST_ACCOUNT") == wifiuser ]]
grep -Fxq 'nmtui connect' "$TEST_LOG"
reset
printf 'bob\n' > "$STATE_DIRECTORY/first-boot-setup.account"
printf 'bob\n' > "$TEST_ACCOUNT"
touch "$TEST_PASSWORD"
TEST_ONLINE=1 bash "$work/wizard" </dev/null
[[ -e "$marker" && ! -s "$TEST_LOG" ]]
echo 'First-boot account and network tests passed.'

# Exercise the real native utility in a disposable root. Only the desired
# settings may change; the root password and fixed keyboard stay untouched.
native="$work/native-root"
mkdir -p "$native/etc" "$native/usr/share/zoneinfo"
cp -L /usr/share/zoneinfo/UTC "$native/usr/share/zoneinfo/UTC"
printf 'root:x:0:0:root:/root:/bin/bash\n' > "$native/etc/passwd"
printf 'root:!:20000:0:99999:7:::\n' > "$native/etc/shadow"
printf 'KEYMAP=us\n' > "$native/etc/vconsole.conf"
sha256sum "$native/etc/"{passwd,shadow,vconsole.conf} > "$work/native-before"
systemd-firstboot --root="$native" --locale=C.UTF-8 --timezone=UTC --hostname=uconsole-test --welcome=no
grep -Fxq 'LANG=C.UTF-8' "$native/etc/locale.conf"
grep -Fxq 'uconsole-test' "$native/etc/hostname"
cmp "$native/etc/localtime" "$native/usr/share/zoneinfo/UTC"
sha256sum -c "$work/native-before"
# Existing selections are not overwritten on a subsequent invocation.
systemd-firstboot --root="$native" --locale=C --timezone=UTC --hostname=other --welcome=no
grep -Fxq 'LANG=C.UTF-8' "$native/etc/locale.conf"
grep -Fxq 'uconsole-test' "$native/etc/hostname"
echo 'Native systemd-firstboot configuration test passed.'
