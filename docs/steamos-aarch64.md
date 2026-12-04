# SteamOS aarch64 package repositories

[`scripts/install-steamos-repos.sh`](../scripts/install-steamos-repos.sh) enables
Valve's Holo Core aarch64 preview in `/etc/pacman.conf` as `steam-core` and
`steam-extra`, pinned to Valve's
[`mash-20251118.3` snapshot](https://holo-packages.steamos.cloud/holo-core-aarch64-preview/mash-20251118.3/).

> [!NOTE]
> All three CM4 images built by this repository (`core`, `plasma-bigscreen`,
> and `niri-dux`) already preinstall and enable `steam-core`, `steam-extra`,
> and `steamos-repos.timer`.

## Manual installation

On an existing Arch Linux ARM installation, run from a checkout of this
repository:

```bash
sudo ./scripts/install-steamos-repos.sh
sudo pacman -Syu
```

This installs:

- `/etc/pacman.d/steamos-aarch64.conf` (included at the bottom of
  `/etc/pacman.conf`)
- `/usr/local/libexec/refresh-steamos-repos`
- `steamos-repos.service` and `steamos-repos.timer` (daily refresh)

## Usage

[`config/steamos-aarch64-pacman.conf`](../config/steamos-aarch64-pacman.conf)
configures both repositories with `Usage = Sync Search Install`. New images
and manual installations can install SteamOS packages by name using normal
`pacman -S` commands. The include remains after the standard Arch Linux ARM
repositories, so Arch packages take priority when names overlap. SteamOS
repositories are excluded from automatic `pacman -Syu` upgrade selection;
explicitly qualify a repository when you want its version of a package:

```bash
pacman -Sl steam-core
pacman -Sl steam-extra
sudo pacman -S gamescope
sudo pacman -S steam-extra/gamescope
```

The image builder also includes both SteamOS databases in its frozen repository
snapshot, so prefetch and target pacman can resolve packages from them.
Valve's builds may target library versions different from Arch Linux ARM, so
review the proposed transaction before confirming.

## Database refresh & signing

Valve publishes databases under `core` and `extra`. `refresh-steamos-repos`
fetches them over HTTPS into `/var/lib/steamos-repos/{core,extra}` as
`steam-core.*` and `steam-extra.*`, while pacman downloads packages directly from
Valve's `CacheServer`. To force a refresh manually:

```bash
sudo systemctl start steamos-repos.service
sudo pacman -Syu
```

Valve's preview includes unsigned packages (`SigLevel = Optional TrustedOnly`),
and pacman verifies package hashes against the databases fetched over HTTPS. The
Steam client and Steam Frame interface are distributed separately.

For additional native sources, see [Supplemental pacman repositories](supplemental-repositories.md).
