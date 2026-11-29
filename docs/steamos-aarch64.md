# SteamOS aarch64 package repositories

Valve publishes a [Holo Core aarch64 preview](https://holo-packages.steamos.cloud/holo-core-aarch64-preview/)
with `core` and `extra` package databases. This profile pins the
`mash-20251118.3` snapshot and lets you browse those repositories with pacman.

From the root of this checkout:

```bash
sudo install -d -m 0755 /var/lib/pacman-steamos-aarch64
sudo pacman --config config/steamos-aarch64-pacman.conf -Sy
pacman --config config/steamos-aarch64-pacman.conf -Ss gamescope
```

If the uConsole kernel reports a Landlock error during the sync, add
`DisableSandbox` under `[options]` in this profile.

The profile uses a separate database because Valve and Arch Linux ARM both use
the repository names `core` and `extra`. It enables syncing and searching only.
Continue to use the system pacman configuration for uConsole kernel, firmware,
and package updates. Hyprland is available in [Arch Linux ARM’s aarch64 `extra`](https://archlinuxarm.org/packages/aarch64/hyprland).
If your system already uses Omarchy’s `[omarchy]` aarch64 repository for Hyprland,
keep using that source through your system pacman configuration.

The preview provides open-source packages. The Steam client and Steam Frame
interface are distributed separately.
