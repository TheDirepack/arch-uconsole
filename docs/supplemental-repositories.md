# Supplemental native pacman repositories

Core, Plasma Bigscreen and Niri + Dux enable Arch Linux CN, Arch4edu and BlackArch alongside the existing Arch Linux ARM, uConsole and SteamOS repositories. They are ordinary native pacman sources, not another package manager. No bulk tool installation or package whitelist is introduced. Native repository ordering keeps the established sources first; pacman performs normal dependency/signature checks. Independent repositories can still have incompatible dependencies or replacement packages, so review transactions before confirming.

## Why these sources?

The [repository coverage run](https://github.com/TheDirepack/arch-uconsole/actions/runs/47382719366) compared distinct aarch64/any names against the 14,223-name union of ALARM, uConsole and SteamOS on 2026-12-04. It measures potential coverage rather than individual binary compatibility.

| Source | Total names | New vs existing | Decision |
|---|---:|---:|---|
| BlackArch | 4,731 | 4,671 | Enable; security software; do not install all tools |
| Arch Linux CN | 3,182 | 3,054 | Enable; broad AUR-derived software |
| Arch4edu | 1,037 | 1,027 | Enable; engineering/science/development |
| arch.bens.haus | 13,804 | 666 | Defer; 95.2% duplication and alternative base |
| 7Ji | 22 | 22 | Defer; small, specialized SBC/media collection |
| Martchus | 26 | 21 | Defer; limited coverage |
| nikarh | 3 | 3 | Defer; limited coverage |

Sl's repository DB was unavailable; its published unsigned configuration is not enabled. Arch Sink and 1usOS lack a verified maintained ARM64 DB endpoint in this review; Manjaro ARM is a separate distribution. The [coverage workflow](../.github/workflows/repository-coverage.yml) can repeat the comparison, reporting unavailable databases separately rather than counting them as empty.

## Manual installation

From this repository on an existing aarch64 Arch Linux ARM installation:

```bash
sudo ./scripts/install-supplemental-repos.sh
sudo pacman -Syu --needed archlinuxcn-keyring arch4edu-keyring blackarch-keyring
```

The first command stages and verifies the upstream public keyrings using pinned commits and Git blob IDs, imports them with pacman-key, and appends three repository includes to /etc/pacman.conf. It does not install any software or silently perform a system upgrade. The second command installs native keyring packages so later updates manage their trust data. Existing configured repositories are not duplicated. Standard signed packages are required; no TrustAll or SigLevel = Never bypass.

Upstream keyring sources: [Arch Linux CN](https://github.com/archlinuxcn/archlinuxcn-keyring), [Arch4edu](https://github.com/arch4edu/keyring), [BlackArch](https://github.com/BlackArch/blackarch-keyring). Their source pins and blob IDs are in the installer. Update these deliberately if upstream changes its keyring or a signing key expires.

The fragments are in /etc/pacman.d/uconsole-repos/. Remove the corresponding Include line to disable a repository. Existing installed packages remain installed; review their update/replacement path. See [SteamOS](steamos-aarch64.md) for its existing pinned mirror and signing policy.

## First network connection

Fresh images automatically refresh the enabled pacman database snapshot and update
the Arch Linux ARM, Arch Linux CN, Arch4edu and BlackArch keyring packages after
NetworkManager connects (Wi-Fi or wired). The existing SteamOS mirror refresh
runs first if either SteamOS repository is configured; it retains its pinned
snapshot URL. The first refresh uses current repository databases, not the frozen
build-time versions.

The NetworkManager dispatcher starts a systemd oneshot without blocking network
setup; a five-minute retry timer also handles offline boots, temporary mirror
errors, clock synchronization delays and a busy pacman database. The service
records completion in `/var/lib/uconsole/first-online-repos.done` only after
pacman succeeds. It respects disabled repositories and does not reset the marker
on ordinary reboots.

This is the normal keyring-only bootstrap, not an unattended system upgrade.
Run `sudo pacman -Syu` before installing other software: Arch does not support
general partial upgrades. The image's installed software versions remain
unchanged until a normal upgrade.

Inspect progress with `journalctl -u uconsole-first-online-repos.service`.
To retry manually, run `sudo systemctl start uconsole-first-online-repos.service`
before successful completion. No new package manager or persistent polling
daemon is required.

## Image build integration

The existing host prefetcher reads the same configuration fragments, includes all five supplemental DBs (two SteamOS, three new) in its frozen snapshot, and resolves missing packages using normal repository order. The base image retains its original repositories until the core stage has initialized the target keyrings. Core provisioning stages the verified keys and configuration before its pacman transactions, then installs the three upstream keyring packages. Both desktops inherit them. Native guest pacman remains the authoritative dependency/signature checker; the host prefetcher is only a cache/staging optimization. No change to the custom CM4 sysroot compiler package selection.

Coverage is not ABI certification. Full image-build CI and physical CM4 testing are separate checks.
