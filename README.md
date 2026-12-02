# Arch Linux ARM on the ClockworkPi uConsole

Set up Arch Linux ARM on a ClockworkPi uConsole with a Raspberry Pi Compute
Module 4. This guide covers the uConsole kernel and boot firmware, the AIO V2
board, SDR tools, and Valve's optional aarch64 package repositories.

This repository builds on the original uConsole guide by
[DreadpiratePickles](https://github.com/DreadpiratePickles/omarchy-uconsole).

The hardware setup was tested on a uConsole with a CM4 Rev 1.1 (4 GB),
an AIO V2 expansion board, and kernel `7.1.4-uconsole-cm4+`.

---

## Before you start

You need a CM4 **Lite**, or any Compute Module without onboard eMMC. Modules with
eMMC boot only from internal storage and cannot see the microSD slot at all. If
yours has eMMC you must flash it over USB with `rpiboot` instead, and everything
below still applies afterward.

You also need a second machine to prepare the card, and a microSD of 16 GB or more.

If you’re flashing the prebuilt Core, Plasma Bigscreen, or Niri + Dux image,
follow the [CM4 image first-boot guide](docs/desktop-images.md#first-boot).
The steps below are for preparing the original `wdkdot/uconsole-arch` image.

---

## Step 1: Flash the base image

Use the prebuilt Arch Linux ARM image from
[wdkdot/uconsole-arch](https://github.com/wdkdot/uconsole-arch). It ships the
uConsole-patched kernel with working display, backlight and battery drivers.

```bash
curl -LO https://github.com/wdkdot/uconsole-arch/releases/download/v2026.07.04/uconsole-arch-cm4.img.zst
```

Write it to the card, replacing `diskN` with your actual device. Check twice.

```bash
zstd -dc uconsole-arch-cm4.img.zst | sudo dd of=/dev/rdiskN bs=4m status=progress
```

Default login is `alarm` / `alarm`, root password `root`.

---

## Step 2: Fix the missing boot firmware

**The original July 4 base image is missing boot firmware.** Its boot partition
contains the kernel, initramfs, device trees and overlays. The CM4 bootloader
loads the missing VideoCore firmware, `start4.elf`, from the FAT partition before
it can start the ARM cores. Without it you get a green power LED and a black
screen.

The kernel package declares only `coreutils`, `kmod` and `mkinitcpio` as
dependencies, so nothing pulls the firmware in, and the image build script never
installs it either.

With the card still in your other machine, mount the `BOOT` partition and add it:

```bash
./scripts/fix-boot-firmware.sh /Volumes/BOOT
```

Or by hand:

```bash
for f in start4.elf fixup4.dat start4x.elf fixup4x.dat start4cd.elf fixup4cd.dat bootcode.bin; do
  curl -fsSL -o "/path/to/BOOT/$f" "https://raw.githubusercontent.com/raspberrypi/firmware/stable/boot/$f"
done
```

Unmount the boot partition before moving the card to the uConsole.

---

## Step 3: First boot

Log in as `alarm`. The image installs `sudo` but never configures it, so `alarm`
cannot use it yet. Become root with `su -` (password `root`) and fix that:

```bash
usermod -aG wheel alarm && EDITOR=nano visudo   # uncomment the %wheel line
passwd && passwd alarm                           # change both passwords
```

Connect to Wi-Fi. NetworkManager is installed and enabled:

```bash
nmcli device wifi connect "YOUR_SSID" --ask
```

OpenSSH is enabled at boot, so grab the address and do everything else from a
real keyboard:

```bash
ip -4 addr show wlan0 | grep inet
```

---

## Step 4: Expand the filesystem

The image ships minimized with under 1 GB free, which is not enough for the
system upgrade, let alone a desktop.

```bash
sudo sfdisk -N 2 --force /dev/mmcblk0 <<< ", +"
sudo partx -u /dev/mmcblk0
sudo resize2fs /dev/mmcblk0p2
```

The warnings about the disk being in use and the kernel failing to re-read the
partition table are expected. `partx` handles it.

---

## Step 5: Work around the missing Landlock support

**Pacman will not run on this kernel.** Pacman 7 sandboxes downloads with
Landlock, and this kernel is not built with it:

```
error: restricting filesystem access failed because Landlock is not supported by the kernel!
```

Disable the sandbox:

```bash
grep -q '^DisableSandbox' /etc/pacman.conf || sudo sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
```

This puts pacman back to how it behaved before version 7. The cleaner long-term
fix is a kernel built with Landlock, such as
[OuinOuin74/linux-clockwork-arch](https://github.com/OuinOuin74/linux-clockwork-arch),
but that is a boot-critical swap.

---

## Step 6: Fix the clock, then the mirrors

The uConsole has no battery-backed clock by default, so it boots with a wrong
date and TLS fails against any mirror whose certificate is not yet valid.

```bash
sudo timedatectl set-ntp false
sudo timedatectl set-time "YYYY-MM-DD HH:MM:SS"
sudo timedatectl set-ntp true
sudo timedatectl set-timezone America/New_York   # your zone
```

If the clock stays wrong after Wi-Fi connects, see the
[NetworkManager and NTP fix](docs/aio-sdr-fixes.md#systemd-networkd-stops-ntp-from-ever-running).

The default `mirror.archlinuxarm.org` is a redirector that hands you a random
backend, and some of them truncate transfers repeatedly. Pin known-good ones:

```bash
sudo tee /etc/pacman.d/mirrorlist <<'EOF'
Server = http://fl.us.mirror.archlinuxarm.org/$arch/$repo
Server = http://nj.us.mirror.archlinuxarm.org/$arch/$repo
Server = http://ca.us.mirror.archlinuxarm.org/$arch/$repo
EOF
```

Do **not** set an `XferCommand` to work around flaky downloads. Pacman runs
external downloaders as the unprivileged `alpm` user, which cannot write to its
own sync directory, and you get permission errors instead.

From the uConsole project checkout, enable the SteamOS aarch64 package sources
before the first system upgrade.

```bash
sudo ./scripts/install-steamos-repos.sh
```

---

## Step 7: Remove the stock kernel, then upgrade

The base rootfs carries `linux-aarch64`, the generic Arch ARM kernel. It is inert
because `config.txt` names the uConsole kernel explicitly, but upgrading it writes
a second kernel, initramfs and full device tree set into a 512 MB boot partition.
Drop it first.

Use plain `-R`. The `-s` flag cascades into removing `linux-firmware`, and the
uConsole kernel does not depend on it, so you would silently lose your Broadcom
Wi-Fi firmware.

```bash
sudo pacman -R linux-aarch64
sudo pacman -Syu
```

Reboot afterward, since both the kernel and systemd change.

---

## Step 8: The overlay rename

**After that kernel upgrade the screen goes black again.** The new kernel renamed
its device tree overlay from `clockworkpi-uconsole` to `clockworkpi-uconsole-cm4`,
but the shipped `config.txt` still asks for the old name. The overlay silently
fails to load, the panel never initializes, and the system boots normally in every
other respect. SSH keeps working, which is how you diagnose it.

```bash
sudo sed -i 's/^dtoverlay=clockworkpi-uconsole$/dtoverlay=clockworkpi-uconsole-cm4/' /boot/config.txt
sudo reboot
```

---

## Step 9: Enable compressed swap

Compressed swap helps on 4 GB models when building packages.

```bash
sudo pacman -S --needed zram-generator
sudo tee /etc/systemd/zram-generator.conf <<'EOF'
[zram0]
zram-size = ram
compression-algorithm = zstd
EOF
sudo systemctl daemon-reload
sudo systemctl start systemd-zram-setup@zram0.service
sudo systemctl start dev-zram0.swap
```

Note the second `systemctl start`. The setup service only creates and formats the
device; a separate swap unit activates it.

---

## SteamOS aarch64 package repositories

See [SteamOS aarch64 repositories](docs/steamos-aarch64.md) to enable Valve’s Holo
Core preview as `steam-core` and `steam-extra` in pacman.

---

## Desktop images

See [CM4 desktop images](docs/desktop-images.md) for the Plasma Bigscreen and
Niri with Dux Modular Shell builds.

---

## Security tooling

Optional. See [docs/security-tools.md](docs/security-tools.md) for a lean set of
standard Arch packages that covers most of what people reach for Kali to get,
without the 2500-package metapackage.

---

## AIO V2 expansion board

See [docs/aio-v2.md](docs/aio-v2.md) for the full setup. Short version: everything
works except the RJ45 and USB 3.0, which need the separate CM5 upgrade kit.

The onboard real time clock is worth doing first — it permanently fixes the wrong
clock problem from Step 6.

---

## Known fixes

- [Desktop fixes](docs/desktop-fixes.md)
- [AIO V2 and ARM SDR fixes](docs/aio-sdr-fixes.md)

## Credits

- [wdkdot/uconsole-arch](https://github.com/wdkdot/uconsole-arch) — the base image and kernel packaging
- [ak-rex/ClockworkPi-linux](https://github.com/ak-rex/ClockworkPi-linux) — the uConsole kernel
- [OuinOuin74/linux-clockwork-arch](https://github.com/OuinOuin74/linux-clockwork-arch) — alternative kernel, has Landlock
- [hackergadgets/aiov2_ctl](https://github.com/hackergadgets/aiov2_ctl) — AIO V2 control tool
- [PotatoMania](https://github.com/PotatoMania/uconsole-cm3-arch-image-builder) and [PeterCxy](https://typeblog.net/61092/arch-linux-arm-on-clockworkpi-uconsole-w-rpi-cm5-and-swaywm) — earlier Arch-on-uConsole work

## License

MIT
