# uConsole CM4 core and desktop images

All three images target the ClockworkPi uConsole with a Raspberry Pi Compute
Module 4. **Core** builds an Arch Linux ARM system with the uConsole CM4 kernel,
boot firmware, shared applications, Mepo, the full SDR toolkit, AIO V2 support,
and SteamOS aarch64 preview repositories. **Plasma Bigscreen** and
**Niri + Dux** are built on top of snapshots of Core.

---

## Profiles

| Profile | Output archive | Session | Display manager & locker |
| --- | --- | --- | --- |
| `core` | `uconsole-cm4-core.img.zst` | Console (`multi-user.target`) | Console login |
| `plasma-bigscreen` | `uconsole-cm4-plasma-bigscreen.img.zst` | KDE Plasma Bigscreen (`plasma-meta`, `kde-applications-meta`, Haruna) | Plasma Login Manager (`plasmalogin`) & Plasma Screen Locker |
| `niri-dux` | `uconsole-cm4-niri-dux.img.zst` | Niri + Dux Shell, Firefox, Thunar, Foot, Fuzzel, File Roller, Mousepad, Zathura, mpv | `greetd` + Dux Greeter (`dms-greeter`) & Dux lock screen |

Each image records its profile in `/etc/uconsole-image-profile` and its full
installed package manifest in `/etc/uconsole-image-packages.txt`.

---

## What is included

### Base & Core

- **Base system & kernel:** `wdkdot/uconsole-arch` rootfs upgraded with
  `linux-uconsole-cm4-git`, VideoCore boot firmware, `clockworkpi-uconsole-cm4`
  overlay, `zram-generator` (`zstd`, `zram-size = ram`), `keyd` (`Left Alt`
  mapped to `Super`), `NetworkManager`, `bluez`, `wireplumber` + `pipewire`, and
  `power-profiles-daemon`.
- **Shared apps:** Package selections follow the
  [CachyOS installer profiles](https://github.com/CachyOS/New-Cli-Installer/blob/master/net-profiles.toml)
  for ARM64-available defaults, including Firefox, Alacritty, Meld, Fastfetch,
  Fish, Zsh, development tools, media codecs, fonts, and networking utilities.
  GNU coreutils supplies `ls`, `bind` supplies `dig`/`nslookup`, `iptables`
  supplies the nftables backend, `rate-mirrors` is included, and the Raspberry
  Pi `wpa_supplicant` build handles Wi-Fi. CachyOS branding, repositories,
  settings, PC hardware tools, `paru`, `octopi`, `hwinfo`, and `char-white` are
  excluded.
- **Mepo:** Built from upstream ARM64-compatible source (`1.3.4`) with `gpsd`
  set as primary location source (waiting for a 2D/3D `TPV` fix, falling back
  to GeoClue), plus a **Mepo (AIO V2 GPS)** launcher that powers the GPS rail
  with `aio-run`.
- **SDR toolkit & AIO V2:** Complete [SDR toolkit](sdr-toolkit.md) (`gqrx`,
  `sdrpp`, `gnuradio-companion`, `sigdigger`, `urh`, `inspectrum`, `rtl_433`,
  `multimon-ng`, `dump1090_rs`, `direwolf`, `gpredict`, `chirp`, `satdump`,
  `meshtastic`/`meshtasticd`, `pygpsclient`, `viking`, `gpsd`/`gpsbabel`,
  SoapySDR backends), `aiov2_ctl`, `aio-run`/`sdr-launch`, AIO V2 desktop
  launchers, and `chrony` + `gpsd` time sync.
- **SteamOS aarch64 repos:** `steam-core` and `steam-extra` configured and
  refreshed daily via `steamos-repos.timer` (see
  [SteamOS aarch64 repositories](steamos-aarch64.md)).

### KDE Plasma Bigscreen (`plasma-bigscreen`)

- Installs `plasma-meta`, `kde-applications-meta` (Dolphin, Konsole, Kate,
  Okular, Ark, Spectacle, etc.), Haruna, `breeze-plymouth`, `plymouth-kcm`,
  `fwupd`, `cups` + `cups-browsed`, `kwayland-integration`, `phonon-qt6-vlc`,
  `tesseract-data-eng`, and `xsettingsd`.
- Configures `plasmalogin` with `alarm` and `plasma-bigscreen-wayland.desktop`
  preselected, plus `/etc/xdg/autostart/uconsole-rotate-panel.desktop` to rotate
  `DSI-1` right via `kscreen-doctor`.

### Niri + Dux (`niri-dux`)

- Follows portable theme and desktop dependencies from the
  [CachyOS Niri profile](https://github.com/CachyOS/Cachyos-pkgbuilds/blob/master/cachyos-niri-noctalia/PKGBUILD)
  using Niri + Dux Shell (`dux-shell`) and Dux Greeter (`dms-greeter`), without
  GNOME Shell, GNOME Control Center, or `xdg-desktop-portal-gnome`.
- Includes XWayland (`xorg-xwayland`, `xwayland-satellite`),
  `xdg-desktop-portal-gtk`, `gnome-keyring` (wired through systemd via
  [`config/keyring/org.freedesktop.secrets.service`](../config/keyring/org.freedesktop.secrets.service)
  so D-Bus does not spawn a duplicate daemon), Matugen theming, `cava`, `cups` +
  `cups-browsed`, and `ddcutil` for external monitors.
- Installs checksum-pinned ARM64 releases for Dux companions (`dsearch`,
  `dcal`, `dfiles`, `dgop`). `dsearch` starts with the graphical session to
  index `/home/alarm`; calendar sync requires configuring an account in Dux
  Calendar.
- Configures `greetd` + `dms-greeter` with `DSI-1` rotated `270` degrees.

### Preconfigured system services

- **Enabled across Core and Desktop images:** `NetworkManager.service`,
  `keyd.service`, `chronyd.service`, `gpsd.socket`, `gpsd.service`,
  `aio-rtc-fix.service`, `bt-set-address.service`, `bluetooth.service`,
  `power-profiles-daemon.service`, `steamos-repos.timer`, and global user
  `aio-reap.timer`.
- **Enabled on Desktop images:** `cups.socket` (both), `plasmalogin.service`
  (`plasma-bigscreen`), `greetd.service` + user `dsearch.service` +
  `niri.service.wants/dms.service` (`niri-dux`).
- **Disabled by default:** `sshd.service`, `systemd-networkd*` (avoiding the
  NTP offline-state bug), and `systemd-timesyncd.service` (replaced by
  `chronyd`).

---

## First boot

All three images already include the VideoCore boot firmware, the CM4 kernel
and `zstd` initramfs, the `clockworkpi-uconsole-cm4` display overlay, and the
AIO V2 overlays (`dtparam=i2c_arm=on`, `i2c-rtc,pcf85063a`, `spi1-1cs`, and
speaker amplifier `gpio=11=op,dh`). The root filesystem fills the 28 GiB image.

1. **Verify and flash** to a `>= 32 GB` microSD card (flashing overwrites the
   selected card; on macOS use `/dev/rdiskN` and `bs=4m`):

   ```bash
   sha256sum -c uconsole-cm4-<profile>.img.zst.sha256
   zstd -dc uconsole-cm4-<profile>.img.zst | sudo dd of=/dev/sdX bs=4M status=progress conv=fsync
   ```

2. *(Optional, 64 GB+ cards)* If you want the remaining card space for offline
   maps or package caches,
   [expand the root partition and filesystem](manual-install.md#step-4-expand-the-filesystem)
   after first boot.

3. **Set a new password on first boot:**
   - The `root` account is locked (`passwd -l root`), and the initial password
     for `alarm` (`alarm`) is expired so you are prompted to change it on first
     login. `alarm` is in `wheel` with `sudo` enabled.
   - On **Plasma Bigscreen** and **Niri + Dux**, press `Ctrl+Right Alt+F2` at
     the graphical login to switch to VT2, sign in as `alarm` with password
     `alarm`, complete the password change, and run `sudo chvt 1` to return to
     the graphical login.
   - On **Core**, sign in directly on the console.

4. **Network, SSH, and time:**
   - Connect to Wi-Fi from the desktop or with `nmcli device wifi connect "SSID" --ask`.
   - SSH is disabled by default; enable it after changing your password if
     needed with `sudo systemctl enable --now sshd`.
   - `chronyd` syncs time automatically over NTP when online and falls back to
     `gpsd` shared memory (`SHM 0`) when offline.
   - `steam-core` and `steam-extra` are pre-enabled for qualified installs such
     as `sudo pacman -S steam-extra/gamescope` (see
     [SteamOS aarch64 repositories](steamos-aarch64.md)).

---

## Niri + Dux keybindings

With `keyd` ([`config/keyd-default.conf`](../config/keyd-default.conf)), **Left
Alt acts as Super (`Mod`)** and **Right Alt stays Alt**. Bindings from
[`scripts/images/niri.kdl`](../scripts/images/niri.kdl):

| Binding | Action |
| --- | --- |
| `Super+Return` | Open Foot terminal |
| `Super+D` | Open Fuzzel application launcher |
| `Super+Space` | Toggle Dux launcher and file search |
| `Super+V` | Toggle clipboard history |
| `Super+B` | Open Firefox |
| `Super+E` | Open Thunar file manager |
| `Super+Alt+L` | Lock screen |
| `Super+H` | Show Niri's built-in shortcut help |
| `Super+Q` | Close focused window |
| `Super+Arrow keys` | Focus left/right column or up/down window |
| `Super+F` | Maximize column |
| `Super+Tab` | Toggle Niri overview |
| `Print` | Take screenshot |
| `Super+Shift+E` | Exit Niri session |
| Volume / Play / Prev / Next / Brightness keys | Adjust audio, MPRIS playback, and backlight (works on lock screen) |

---

## Build locally

Run [`scripts/build-desktop-images.sh`](../scripts/build-desktop-images.sh) on
a Linux host:

```bash
./scripts/build-desktop-images.sh [OPTIONS] [core|plasma-bigscreen|niri-dux ...]
```

When no profile is given, it builds all three (`core`, `plasma-bigscreen`,
`niri-dux`). Allow at least **60 GB** of free space for all three profiles.
Built images and `.sha256` files go to `images/`, while logs, downloads, and
reusable checkpoints (`cm4-common.img`, `cm4-core.img`) live in `.image-build/`.

### Host prerequisites

- **Required host tools:** `qemu-system-aarch64`, `curl`, `cpio`, `dosfstools`,
  `e2fsprogs`, `mtools`, `zstd`, `util-linux`, `libarchive` (`bsdtar`),
  `python3` (with `pip` for the host wheelhouse), and `systemctl` (for
  host-staged enablement symlinks).
- **Optional native ARM64 cross-compilation (auto-detected via
  `aarch64-linux-gnu-g++`):** when `aarch64-linux-gnu-gcc`,
  `aarch64-linux-gnu-g++`, `aarch64-linux-gnu-ar`, `aarch64-linux-gnu-ranlib`,
  `cmake`, `make`, `pkg-config`, `fakeroot`, `python3`, and `qemu-aarch64` are
  on `PATH` (unless `UCONSOLE_SKIP_HOST_CROSS` is set), `host-build-packages`
  cross-compiles or repackages `yaml-cpp08-compat`, `meshtasticd-bin`,
  `libglycin-warmup.so`, `direwolf`, `gpredict`, `sdrpp-git`, and `mepo`
  natively on the host instead of inside QEMU.

### How the host-first pipeline works

1. **Package prefetch (`host-prefetch-packages`):** syncs Arch Linux ARM
   databases and downloads profile `.pkg.tar.*` archives on the host into a
   read-only ext4 staging disk (`uconsole-stage`), avoiding VM downloads and
   `.image-build/cache.img`.
2. **Host cross-builds & wheelhouse (`host-build-packages`,
   `host-build-wheels`):** builds ARM64 SDR/Mepo binaries and Python wheels
   (`meshtastic`, `PyGPSClient`, `yattag`, `chirp`) on the host so the VM
   installs `/opt/uconsole-sdr/python` offline.
3. **Rootfs & boot staging:** downloads/verifies SatDump, Dux companions,
   SteamOS databases, and `aiov2_ctl`, patches boot firmware and `config.txt`,
   copies `config/image/` overlays, and creates systemd symlinks on the host.
4. **Minimal offline VM (`qemu-system-aarch64`):** boots Alpine's ARM64 virt
   kernel with multi-threaded TCG (`-accel tcg,thread=multi,tb-size=512`),
   adaptive vCPUs (`min(host_cpus, 4)`), and RAM (`clamp(host_mem / 4, 2048, 4096)` MiB)
   to run offline `pacman`, `mkinitcpio`, and final session configuration.
5. **Checkpoints & pipelined output:** reuses `.image-build/cm4-common.img` and
   `.image-build/cm4-core.img` when present, and writes `.img.zst` +
   `.img.zst.sha256` in a single `zstd | tee | sha256sum` pass.

### CLI options

| Option | Effect |
| --- | --- |
| `--host-only`, `--stage-only` | Run host staging (`prepare_host_stage` + `e2fsck -fn`) only; do not boot QEMU or write `images/` |
| `--dry-run` | Print resolved profiles, checkpoint hit/miss plan, adaptive VM sizing, parallel mode, and compression mode without locking or downloading |
| `--parallel` | Build `plasma-bigscreen` and `niri-dux` concurrently once `cm4-core.img` is ready (requires host prefetch active) |
| `--reuse-core` | Reuse existing `.image-build/cm4-core.img` if present instead of rebuilding Core |
| `--rebuild-base` | Force rebuilding `.image-build/cm4-common.img` |
| `--rebuild-core` | Force rebuilding `.image-build/cm4-core.img` |
| `--fast-compress` | Pass `-1` to `zstd` for faster compression |
| `--no-compress` | Write only raw `.img` files in `images/` (skip `.img.zst` and `.sha256`) |
| `--no-raw` | Write only `.img.zst` and `.sha256` in `images/` (skip raw `.img`) |
| `-h`, `--help` | Show CLI usage and environment overrides |

### Environment overrides

| Variable | Default / behavior |
| --- | --- |
| `UCONSOLE_BUILD_DIR` | Intermediate/checkpoint directory (default: `.image-build`) |
| `UCONSOLE_IMAGE_DIR` | Output image directory (default: `images`) |
| `UCONSOLE_IMAGE_SIZE` | Target disk image size (default: `28G`) |
| `UCONSOLE_VM_CPUS` | Override adaptive QEMU vCPU count (`min(host_cpus, 4)`) |
| `UCONSOLE_VM_MEMORY` | Override adaptive QEMU RAM in MiB (`clamp(host_mem / 4, 2048, 4096)`) |
| `UCONSOLE_VM_TIMEOUT` | QEMU guest timeout (default: `240m`) |
| `UCONSOLE_ZSTD_THREADS` | `zstd` compression threads (default: `4`) |
| `UCONSOLE_SKIP_HOST_PREFETCH` | Non-empty skips host pacman prefetch and falls back to VM downloads with `cache.img` |
| `UCONSOLE_SKIP_HOST_WHEELS` | Non-empty skips host wheelhouse and stages raw `chirp-src` for VM `pip` |
| `UCONSOLE_SKIP_HOST_CROSS` | Non-empty skips native host ARM64 cross-compilation |

## Shared desktop application shortcuts

Left Alt is mapped to Super/Meta by keyd; Right Alt remains available. Both desktop images provide these defaults (user-overridable):

| Shortcut | Niri + Dux | Plasma Bigscreen |
|---|---|---|
| Super+Return | Foot terminal | Konsole |
| Super+B | Firefox | Firefox |
| Super+E | Thunar | Dolphin |
| Super+Shift+R | SDR++ (AIO V2) | SDR++ (AIO V2) |
| Super+Shift+G | Gqrx (AIO V2) | Gqrx (AIO V2) |
| Super+Shift+M | Mepo (AIO V2 GPS) | Mepo (AIO V2 GPS) |
| Super+Shift+P | PyGPSClient | PyGPSClient |

Niri uses the existing desktop files with `gio launch`; Plasma registers the same radio/GPS launchers through their native `X-KDE-Shortcuts` defaults and seeds only missing terminal/browser/file-manager shortcuts. Existing AIO launch wrappers acquire the required rail and release it when the app exits. Close the focused app with Super+Q (Niri) or Right Alt+F4 (Plasma). PyGPSClient retains its normal external-device behavior; do not force a GPS rail for it. No raw GPIO off shortcut: it could cut power to another active app. See #6 for shared rail ownership and cleanup improvements. Niri's native Super+H overlay and Plasma's System Settings > Shortcuts provide customization/discovery.
