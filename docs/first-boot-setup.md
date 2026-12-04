# First-boot setup

Core, Plasma Bigscreen and Niri + Dux use the same native, keyboard-driven
first-boot flow, before the normal login screen:

1. Language and regional formats (system locale and message locale).
2. Timezone.
3. Hostname.
4. Create a user account and password.
5. Connect to Wi-Fi (optional).

The first three prompts use the installed systemd-firstboot service, with
keyboard and root-password prompts omitted. The image generates supported
UTF-8 locales during Core provisioning so the native locale selector works
offline. Stock regional settings are cleared for the prompts; skipping a
setting leaves the system's native fallback. There is no keyboard-layout step.

The short account/network service runs next, using useradd, passwd and nmtui.
No default username or password is shipped. The account receives the original
stock shell, supplementary groups, wheel/sudo and AIO access; desktop defaults
come from /etc/skel. Root remains locked. If setup is interrupted, reboot to
resume; the chosen account name is saved after creation so password setup
can be resumed without replacing an existing password. Wi-Fi is optional
and can be configured later.

The separate first-online service refreshes repository databases
and keyrings automatically when NetworkManager connects. This PR is based
on the extended repositories PR #23, so both features are tested together. The wizard does
not install packages, change repositories, or upgrade the system.

## Reuse decision

- [systemd-firstboot](https://man.archlinux.org/man/systemd-firstboot.1):
  selected; native early-boot prompts for locale, timezone and hostname.
  No plugin interface for non-root users or Wi-Fi; use a short subsequent
  systemd service rather than modifying systemd itself.
- [openSUSE jeos-firstboot](https://github.com/openSUSE/jeos-firstboot):
  existing user and NetworkManager modules, MIT license. The user module
  treats account creation as optional; the main flow assumes SUSE locale,
  license and root setup. Reusing the complete wizard is less portable.
- [Manjaro ARM OEM](https://wiki.manjaro.org/index.php?title=Manjaro-ARM):
  native Arch ARM TUI, but performs distro-specific resizing and autologin
  cleanup. Current package source could not be retrieved. Manjaro's image
  builder uses the TUI instead of Calamares on low-height displays.
- [Plasma Setup](https://github.com/KDE/plasma-setup): modular graphical
  wizard, but requires KDE/Qt and a graphical session, unsuitable as the
  common Core, Niri and Plasma solution.
- Calamares OEM, Armbian, GNOME Initial Setup and Raspberry Pi piwiz add
  installer or distribution/desktop-specific dependencies not needed here.

## Validation

The regression test mocks account and network commands and exercises the
real systemd-firstboot binary in a disposable root. The ARM64 image build
checks service wiring and generates selectable locales. Actual
on-device boot, console display, Wi-Fi and login handoff require hardware tests.
