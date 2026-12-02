# uConsole CM4 core and desktop images

All three images target the ClockworkPi uConsole with a Raspberry Pi Compute
Module 4. The Core image includes the Arch Linux ARM base, uConsole kernel,
shared applications, Mepo and the SDR toolkit. It boots to a console login.
The Bigscreen and Niri images are built from copies of that same core.

| Image | Session |
| --- | --- |
| `uconsole-cm4-core.img.zst` | Console login for a custom desktop or command-line setup |
| `uconsole-cm4-plasma-bigscreen.img.zst` | KDE Plasma Bigscreen with `plasma-meta` and `kde-applications-meta`, including Dolphin, Konsole, Kate, Okular, Ark and Spectacle |
| `uconsole-cm4-niri-dux.img.zst` | Niri with Dux, Firefox, Thunar, Foot, Fuzzel, File Roller, Mousepad, Zathura, mpv and desktop networking and audio tools |

The Core image uses the base and shared desktop package lists from the
[CachyOS installer profiles](https://github.com/CachyOS/New-Cli-Installer/blob/master/net-profiles.toml)
for their default software. This includes Firefox, Alacritty, Meld, Fastfetch,
the Fish and Zsh shells, development tools, media codecs, fonts and networking
utilities. GNU coreutils provides `ls` on all three images. The Bigscreen image also includes
the CachyOS KDE application selections available on ARM64, including Haruna.
Niri includes the portable theme and desktop dependencies of the
[CachyOS Niri profile](https://github.com/CachyOS/Cachyos-pkgbuilds/blob/master/cachyos-niri-noctalia/PKGBUILD)
and starts Dux after graphical login.

Arch Linux ARM provides the packages. Its `bind` package supplies `dig` and
`nslookup`, and `iptables` supplies the nftables backend. All three images use
pacman and include `rate-mirrors`. They use the Raspberry Pi build of
`wpa_supplicant` for Wi-Fi. The uConsole kernel, firmware and boot configuration
take the place of CachyOS's PC hardware tooling. CachyOS branding, settings,
repositories and installer utilities are excluded. The ARM package lists also
omit Paru, Octopi, Hwinfo and the KDE cursor theme `char-white`. The Niri image
uses Dux Shell and Dux Greeter.
The installed inventory is in `/etc/uconsole-image-packages.txt` on each image.

The Niri image includes XWayland, the GTK desktop portal
(`xdg-desktop-portal-gtk`), and `gnome-keyring` (wired through systemd so D-Bus
does not spawn a duplicate daemon), along with Niri's Wayland utilities (without
GNOME Shell, GNOME Control Center, or the GNOME portal). Dux handles the active
bar, notifications, wallpapers, lock screen and authorization prompts. The image
also includes Dux's audio visualizer and sound backend, Matugen theming, CUPS
printing (`cups` + `cups-browsed`), and DDC tools for supported external
monitors. Dux Calendar, Files, Search and GOP come from checksum-pinned upstream
ARM64 releases. Search starts with the graphical session and indexes the user's
home directory. Calendar sync needs an account configured in Dux Calendar.

The shared application set includes Mepo, an OpenStreetMap viewer with a local
tile cache. The image builds Mepo from its upstream ARM64-compatible source.
Mepo downloads uncached tiles over the network and obtains a position from
`gpsd` first (waiting for a 2D/3D `TPV` fix) with GeoClue as fallback. It also
ships a **Mepo (AIO V2 GPS)** launcher that powers the AIO V2 GPS rail via
`aio-run` while Mepo runs. Mepo and the graphical SDR applications use the
active graphical session.

The [SDR toolkit](sdr-toolkit.md) includes Gqrx, SDR++, GNU Radio Companion, SigDigger, URH,
inspectrum, RTL-SDR tools, SoapySDR and its installed backends (RTL-SDR, Airspy,
HackRF, LimeSDR, PlutoSDR, BladeRF, UHD, and SoapyRemote), Direwolf, Gpredict,
CHIRP, SatDump, Meshtastic and PyGPSClient. The AIO V2 versions of the Gqrx and
SDR++ launchers power the board’s SDR rail while the app runs. SatDump uses the
upstream ARM64 release with compatible libraries for RTL-SDR and other supported
receivers. Its legacy LimeSDR and USRP plugins are excluded from this build.
LimeSDR remains available through SoapySDR, and GNU Radio includes UHD.

## First boot

These images already include the Raspberry Pi VideoCore firmware from Step 2
of the README. The root filesystem fills the 28 GiB image, and all three images
include the CM4 kernel, its initramfs and the renamed uConsole display overlay.

Verify the image with `sha256sum -c uconsole-cm4-<profile>.img.zst.sha256`.
Decompress it using `zstd -d uconsole-cm4-<profile>.img.zst` and write the
resulting disk image to a spare microSD card of at least 32 GB. Flashing
overwrites the selected card.

If you flash to a 64 GB or larger card and want the extra space for large
offline map caches or upgrades,
[expand the root partition and filesystem](../README.md#step-4-expand-the-filesystem)
after flashing.

On first boot, change the starter password in the console. On the desktop
images, press Ctrl+Right Alt+F2 at the graphical login to open it. Sign in as
`alarm` with the initial password `alarm` and follow the password-change
prompts. Run `sudo chvt 1` to return to graphical login.

Bigscreen uses Plasma Login Manager and Plasma Screen Locker. Niri uses
Dux Greeter and the Dux lock screen. Enter your new password and press Enter
to sign in or unlock. Core uses the console for every login. The `alarm`
user can use `sudo` on all three images. SSH is disabled by default.

In Niri, Left Alt acts as Super and Right Alt stays Alt. Use Super+Enter
for the terminal, Super+D for the launcher, Super+E for Thunar, or Super+B
for Firefox. Use Super+Space for Dux's launcher and file search, Super+V
for clipboard history, or Super+Alt+L to lock the session.

All three images enable `steam-core` and `steam-extra` in pacman. See the
[SteamOS package guide](steamos-aarch64.md) for repository-qualified installs.
Desktop packages and system upgrades use the regular Arch Linux ARM sources.

Connect to Wi-Fi from the desktop or with `nmcli`. NetworkManager manages the
connection. `chrony` (`chronyd`) handles time synchronization both online via
NTP and offline from `gpsd` via shared memory (`SHM 0`), replacing
`systemd-timesyncd`. `gpsd.socket`, `gpsd.service`, `aio-rtc-fix.service`,
`bt-set-address.service`, `bluetooth.service`, and
`power-profiles-daemon.service` are enabled by default (plus `cups.socket` on
both desktop profiles).

## Build locally

Run the build on a Linux host with QEMU's AArch64 system emulator, `curl`,
`cpio`, `dosfstools`, `e2fsprogs`, `mtools`, `zstd`, `util-linux`, and
`libarchive` (`bsdtar`) installed. When `aarch64-linux-gnu-gcc`,
`aarch64-linux-gnu-g++`, `cmake`, `pkg-config`, `fakeroot`, `python3`, and
`qemu-aarch64` are also present on the host, the custom ARM64 packages (`mepo`,
`sdrpp-git`, `direwolf`, `gpredict`, `meshtasticd-bin`, `yaml-cpp08-compat`,
and `libglycin-warmup.so`) are cross-compiled or repackaged natively on the host
instead of inside the QEMU VM.

```bash
./scripts/build-desktop-images.sh
```

Pass `core`, `plasma-bigscreen`, or `niri-dux` to emit just that image. If
`.image-build/cm4-core.img` already exists, requesting `plasma-bigscreen` or
`niri-dux` alone reuses that Core image without rebuilding Core. The script
stages downloads, archive extraction, boot firmware/`config.txt` updates, and
static configuration overlays on the host into a read-only staging disk for the
VM. It writes raw images, compressed archives and checksums to `images/`. Build
logs and intermediate files are in `.image-build/`. Allow at least 60 GB of free
space for all three profiles.
