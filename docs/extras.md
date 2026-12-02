# Extras that work on ARM

Useful applications and utilities for aarch64, plus packages that are not in
official Arch Linux ARM repositories.

> [!NOTE]
> `bat` and `keyd` (using [`config/keyd-default.conf`](../config/keyd-default.conf))
> are already installed and enabled on the CM4 Core, Plasma Bigscreen, and
> Niri + Dux images.

---

## Obsidian

Obsidian publishes official ARM64 Linux builds on GitHub releases, even though
it is not in Arch repositories.

The *latest* GitHub release tag is often mobile/Android-only, so query recent
releases for the newest desktop ARM64 tarball:

```bash
curl -s "https://api.github.com/repos/obsidianmd/obsidian-releases/releases?per_page=8" \
  | grep -o '"name": "obsidian-[0-9.]*-arm64.tar.gz"'
```

Install the tarball (preferred over the AppImage, which requires FUSE):

```bash
curl -fsSLO https://github.com/obsidianmd/obsidian-releases/releases/download/v1.13.7/obsidian-1.13.7-arm64.tar.gz
sudo mkdir -p /opt/obsidian
sudo tar xzf obsidian-1.13.7-arm64.tar.gz -C /opt/obsidian --strip-components=1
sudo chmod 4755 /opt/obsidian/chrome-sandbox
sudo ln -sf /opt/obsidian/obsidian /usr/local/bin/obsidian
sudo install -Dm644 /opt/obsidian/resources/icon.png \
  /usr/share/icons/hicolor/512x512/apps/obsidian.png
```

Launch natively on Wayland for sharp text on the 5-inch DSI panel:

```ini
Exec=/opt/obsidian/obsidian --enable-features=UseOzonePlatform --ozone-platform=wayland %u
```

**Resource usage:** roughly 700 MB RAM resident and 337 MB on disk. It runs on
a 4 GB CM4, though running Obsidian alongside a browser and builds will use
zram/swap. If Electron refuses to launch after a kernel change, pass
`--no-sandbox`.

---

## `lla`

A Rust `ls` replacement. Not packaged in Arch ARM repos or AUR, so build with
Cargo (add `~/.cargo/bin` to your `PATH`):

```bash
cargo install lla
```

---

## `bat` *(preinstalled on CM4 images)*

Available as a prebuilt official aarch64 package (no Cargo build needed):

```bash
sudo pacman -S --needed bat
```

---

## `keyd` *(preinstalled on CM4 images)*

The uConsole keyboard has no Super key. [`config/keyd-default.conf`](../config/keyd-default.conf)
maps Left Alt to Super while keeping Right Alt available:

```bash
sudo pacman -S --needed keyd
sudo install -Dm644 config/keyd-default.conf /etc/keyd/default.conf
sudo systemctl enable --now keyd
```

---

## Not available as official aarch64 repo packages

No official Arch Linux ARM binary packages exist for:

- **Security:** `ffuf`, `dirb`, `john`, `seclists` (AUR recipes exist)
- **Radio:** `fldigi`, `wsjtx`, `js8call`, `welle.io`, `csdr`, `sdrangel`
  (`chirp` and `gpredict` also lack official ALARM binaries, though this
  repository builds and ships them in the CM4 images — see
  [SDR toolkit](sdr-toolkit.md))
- **Other:** `dotnet-runtime` (and anything depending on it), `obs-studio`
