# First-boot setup

All three prebuilt CM4 images share a local, keyboard-driven setup. This is
post-image configuration, not OS installation. It runs before the normal login
on VT1, with no root autologin and no graphical dependency.

## Flow

1. Choose a username and password using native `useradd` and `passwd`.
   No username is preselected and no default password is shipped. The
   pristine stock account is removed during image provisioning. The new
   account inherits its shell and supplementary groups, plus wheel, GPIO,
   serial and RTL-SDR access. Profile-specific desktop defaults are installed
   in `/etc/skel` and copied into the new home by useradd. Root remains locked.
2. Optionally select timezone using the standard `tzselect` and apply it with
   `timedatectl`.
3. Optionally connect to Wi-Fi using NetworkManager's existing `nmtui connect`.
   Skip if already connected. No internet is required to complete the wizard.
4. Continue to normal login. Repository configuration is inherited from the
   image; no additional repository opt-in or unattended system upgrade.

Press Enter/Y to configure a step, s to skip an optional step, q to quit.
An interrupted step is retried on the next boot, but completed or explicitly
skipped steps are preserved under /var/lib/uconsole/. After successful
completion, first-boot-setup.done prevents the wizard from running again.

The setup service is enabled only during fresh image provisioning and waits
for user input without a timeout. A local account is required before normal
login: failed mandatory account steps retry on the same console. Rebooting
also resumes pending setup. The selected username is saved in root-owned state
before creation; the matching account is reused only if its home ownership,
shell and group membership match the image defaults. Username collisions and
unexpected partial account state fail closed. Once the account is configured,
optional steps can be skipped or quit; a failed optional step does not prevent
normal login. After authenticated
login, run `sudo /usr/local/libexec/uconsole-first-boot` to resume pending setup.
Do not restart the systemd service from a graphical session because it owns VT1.

Security-tool installation and AIO service reconfiguration remain separate,
explicit post-login tasks. The wizard does not alter GPIO rail ownership or
install a bulk toolkit. See [security tools](security-tools.md) and
[AIO V2](aio-v2.md). The first-online repository refresh in PR #23 is independent
of this wizard and starts when NetworkManager connects.

## Reuse review

- [openSUSE jeos-firstboot](https://github.com/openSUSE/jeos-firstboot): MIT,
  modular Bash/dialog OEM wizard with reusable hooks and a NetworkManager
  module delegating to nmtui. Source inspection confirmed the main flow still
  assumes SUSE locale/license configuration and root password setup, and its
  user module treats creating a non-root user as optional and handles plaintext
  password values itself. Adapting the whole wizard would require replacing
  its core account and completion semantics. Reuse the same native utilities
  and service model instead; retain passwd for credential input and the required
  account step. No upstream code imported.
- [Manjaro ARM OEM setup](https://wiki.manjaro.org/index.php?title=Manjaro-ARM):
  closest flow; its image-specific user and autologin handling is unsuitable as
  a drop-in for this image's account and service defaults. Current OEM script source could not
  be retrieved during review, so reuse of individual functions is unverified.
- [systemd-firstboot](https://man.archlinux.org/man/systemd-firstboot.1.en):
  reusable early-boot configuration for unset locale/timezone/root settings,
  but does not set an existing non-root account password or configure Wi-Fi.
  Keep systemd as the service lifecycle manager and reuse live-system utilities.
- [EndeavourOS Welcome](https://github.com/endeavouros-team/welcome):
  source depends on distribution-specific scripts and YAD; post-login GUI is
  not appropriate for the common Core image.
- [CachyOS Welcome](https://github.com/CachyOS/CachyOS-Welcome):
  desktop welcome and maintenance application with distro-specific tooling;
  not a standalone console OEM setup.
- [archinstall](https://github.com/archlinux/archinstall): modular installation
  library and TUI but not a focused post-image setup tool. No disk/bootloader
  configuration should be repeated on these prebuilt images.
- [Arch Linux ARM community installer](https://github.com/kwankiu/archlinux-installer):
  its initial setup modifies boot/fstab, and the Arch Rock configuration tool
  is tightly coupled to Rockchip. Do not import those device-specific actions.

Reuse upstream utilities instead of embedding another installer or creating
new account, time and Wi-Fi configuration implementations.

## Validation

Run `sudo bash scripts/test-first-boot.sh` in a disposable CI runner or
development VM. It substitutes mock account/network/time commands and checks
offline setup, successful completion, password failure, resume, cancellation, username validation, collisions and existing configuration. It does not touch actual credentials.
Full ARM64 image CI checks native command availability, the default groups,
absence of the original account, and systemd service validation and enablement. Actual VT1/display-manager handoff, password entry, Wi-Fi
association and handheld readability still require boot testing.
