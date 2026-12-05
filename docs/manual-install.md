# Manual installation on `wdkdot/uconsole-arch`

> [!NOTE]
> The CM4 Core, Plasma Bigscreen, and Niri + Dux images built by this repository
> already apply all of the steps below. If you flashed one of those images, jump
> straight to the [CM4 image first-boot guide](desktop-images.md#first-boot).

This guide covers preparing the stock
[`wdkdot/uconsole-arch`](https://github.com/wdkdot/uconsole-arch) image by hand.
You need a CM4 **Lite** (or `rpiboot` over USB for eMMC modules), a second
computer to prepare the card, and a `>= 16 GB` microSD card.

---

## Step 1: Flash the base image

Download the prebuilt Arch Linux ARM image from
[wdkdot/uconsole-arch](https://github.com/wdkdot/uconsole-arch), which ships the
uConsole-patched kernel with working display, backlight, and battery drivers:

```bash
curl -LO https://github.com/wdkdot/uconsole-arch/releases/download/v2026.07.04/uconsole-arch-cm4.img.zst
```

Write it to the microSD card, replacing `/dev/sdX` with your actual device (on
macOS, use `/dev/rdiskN` and `bs=4m`). Check the target device twice:

```bash
zstd -dc uconsole-arch-cm4.img.zst | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
```

Default login is `alarm` / `alarm`, and the `root` password is `root`.

---

## Step 2: Fix the missing boot firmware

**The July 4 base image is missing VideoCore boot firmware.** Its boot partition
contains the kernel, initramfs, device trees, and overlays, but not `start4.elf`
or `bootcode.bin`. Without them, the CM4 cannot start its ARM cores and shows a
green power LED with a black screen.

With the card still mounted on your host machine (replace `/path/to/BOOT` with
your mounted boot partition, e.g., `/mnt/boot` or `/Volumes/BOOT`):

```bash
./scripts/fix-boot-firmware.sh --module cm4 /path/to/BOOT
```

Or fetch the files directly:

```bash
for f in start4.elf fixup4.dat start4x.elf fixup4x.dat start4cd.elf fixup4cd.dat bootcode.bin; do
  curl -fsSL -o "/path/to/BOOT/$f" "https://raw.githubusercontent.com/raspberrypi/firmware/stable/boot/$f"
done
```

Unmount the boot partition cleanly before inserting the card into the uConsole.

---

## Step 3: First boot

Log in as `alarm`. The stock image installs `sudo` without configuring `wheel`,
so `alarm` cannot run `sudo` yet. Become root with `su -` (password `root`) and
enable it:

```bash
usermod -aG wheel alarm && EDITOR=nano visudo   # uncomment the %wheel ALL=(ALL:ALL) ALL line
passwd && passwd alarm                           # change both passwords
```

Connect to Wi-Fi with NetworkManager:

```bash
nmcli device wifi connect "YOUR_SSID" --ask
```

OpenSSH is enabled on the stock image, so grab your IP address to continue over
SSH from a full keyboard:

```bash
ip -4 addr show wlan0 | grep inet
```

---

## Step 4: Expand the filesystem

The stock image ships minimized with under 1 GB free, which is not enough for
a system upgrade. Expand partition 2 and its ext4 filesystem:

```bash
sudo sfdisk -N 2 --force /dev/mmcblk0 <<< ", +"
sudo partx -u /dev/mmcblk0
sudo resize2fs /dev/mmcblk0p2
```

Warnings about the disk being in use and the kernel failing to re-read the
partition table are expected; `partx -u` updates the live kernel view.

---

## Step 5: Disable Pacman 7 Landlock sandbox

Pacman 7 sandboxes downloads with Landlock, which the shipped kernel does not
enable (`error: restricting filesystem access failed because Landlock is not supported by the kernel!`).
Disable the sandbox in `/etc/pacman.conf`:

```bash
grep -q '^DisableSandbox' /etc/pacman.conf || sudo sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
```

The cleaner long-term alternative is a Landlock-enabled kernel such as
[`OuinOuin74/linux-clockwork-arch`](https://github.com/OuinOuin74/linux-clockwork-arch).

---

## Step 6: Fix the clock and mirrors

Without an initialized RTC, the uConsole boots with an old clock and HTTPS/TLS
fails against package mirrors:

```bash
sudo timedatectl set-ntp false
sudo timedatectl set-time "YYYY-MM-DD HH:MM:SS"
sudo timedatectl set-ntp true
sudo timedatectl set-timezone America/New_York   # set your timezone
```

If NTP still reports zero packets after Wi-Fi connects, see
[systemd-networkd blocking NTP](aio-sdr-fixes.md#systemd-networkd-blocking-ntp).

Pin reliable Arch Linux ARM mirrors instead of the `mirror.archlinuxarm.org`
redirector (these match [`config/image/base/etc/pacman.d/mirrorlist`](../config/image/base/etc/pacman.d/mirrorlist)):

```bash
sudo tee /etc/pacman.d/mirrorlist <<'EOF'
Server = https://mirrors.dotsrc.org/archlinuxarm/$arch/$repo
Server = https://mirrors.nju.edu.cn/archlinuxarm/$arch/$repo
EOF
```

Do **not** set a custom `XferCommand` in `/etc/pacman.conf`: pacman runs external
downloaders as the unprivileged `alpm` user, which cannot write to pacman's
sync directory.

Optional: from a checkout of this repository, you can also enable Valve's
SteamOS aarch64 preview repositories before upgrading (see
[SteamOS aarch64 repositories](steamos-aarch64.md)):

```bash
sudo ./scripts/install-steamos-repos.sh
```

---

## Step 7: Remove the stock kernel and upgrade

The stock rootfs carries `linux-aarch64` even though `config.txt` boots the
uConsole kernel. Upgrading `linux-aarch64` writes a second unused kernel,
initramfs, and full device tree set into `/boot`. Remove it first using plain
`-R` (**do not** use `-Rs`, which cascades into removing `linux-firmware` and
Broadcom Wi-Fi firmware):

```bash
sudo pacman -R linux-aarch64
sudo pacman -Syu
```

Reboot afterward because both the kernel and systemd update.

---

## Step 8: Fix the display overlay rename

Upgrading the uConsole kernel renames its device tree overlay from
`clockworkpi-uconsole` to `clockworkpi-uconsole-cm4`. If `/boot/config.txt`
still references the old name, the panel stays black after reboot while SSH
continues to work:

```bash
sudo sed -i 's/^dtoverlay=clockworkpi-uconsole$/dtoverlay=clockworkpi-uconsole-cm4/' /boot/config.txt
sudo reboot
```

---

## Step 9: Enable compressed swap

Compressed zram swap helps significantly on 4 GB CM4 boards when compiling
packages:

```bash
sudo pacman -S --needed zram-generator
sudo install -Dm644 config/image/base/etc/systemd/zram-generator.conf /etc/systemd/zram-generator.conf
sudo systemctl daemon-reload
sudo systemctl start systemd-zram-setup@zram0.service
sudo systemctl start dev-zram0.swap
```

Both `systemctl start` calls are needed immediately: the setup unit formats
`/dev/zram0` and the `.swap` unit activates it.

---

## Next steps

- [AIO V2 expansion board](aio-v2.md) — overlays, `aiov2_ctl`, RTC, and `gpsd`/`chrony`
- [SDR toolkit](sdr-toolkit.md) & [AIO V2 and ARM SDR fixes](aio-sdr-fixes.md) — radio apps and ARM64/CM4 fixes
- [SteamOS aarch64 repositories](steamos-aarch64.md) — `steam-core` and `steam-extra`
- [Security tooling](security-tools.md), [Shell setup](shell-setup.md), [Desktop fixes](desktop-fixes.md), and [Extras on ARM](extras.md)

### CM5 / AIO V2 manual setup (experimental)

Use the matching upstream CM5 base image/kernel; the CM4 and CM5 kernels conflict and cannot coexist. Do not run the CM4 firmware repair. Back up `/boot/config.txt` and `/boot/cmdline.txt`, then use `sudo python3 scripts/images/configure-aio-boot cm5 /boot --verify-files`. Set `DEVICES="/dev/ttyAMA0"` in `/etc/default/gpsd`; check the external RTC and UART on real hardware before relying on either. See [AIO V2](aio-v2.md#cm5-experimental-profile).
