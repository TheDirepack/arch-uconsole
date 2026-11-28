# Desktop fixes

## 2. Two gnome-keyring daemons at login

`pgrep -a gnome-keyring` can show two daemons started in the same second:

```
gnome-keyring-daemon --start --foreground --components=secrets
gnome-keyring-daemon --foreground --components=pkcs11,secrets --control-directory=/run/user/1000/keyring
```

The second is `gnome-keyring-daemon.service` (socket-activated by systemd). The
first is D-Bus starting its own copy on the first request for
`org.freedesktop.secrets`, because the package's D-Bus service file has no
`SystemdService=` line. They race for the same bus name; one wins and the other
sits idle, and an early request can reach the wrong one. That shows up as
unlock prompts and secrets that seem to go missing.

Make D-Bus use the systemd unit instead:

```bash
install -Dm644 config/keyring/org.freedesktop.secrets.service \
  ~/.local/share/dbus-1/services/org.freedesktop.secrets.service
```

It takes effect at the next login. To clean up now without logging out:

```bash
busctl --user status org.freedesktop.secrets | grep -E '^(PID|Unit)'   # the one in use
systemctl --user list-units 'dbus-*org.freedesktop.secrets*'           # the extra one
systemctl --user stop 'dbus-:1.2-org.freedesktop.secrets@0.service'    # name from the line above
```

## 3. Running Omarchy commands over SSH

An SSH login does not have the desktop session's environment, so `omarchy`
commands fail with errors such as `OMARCHY_PATH: unbound variable`, and
`hyprctl` cannot find Hyprland. Set the variables first:

```bash
export OMARCHY_PATH=/usr/share/omarchy PATH=/usr/share/omarchy/bin:$PATH
export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-1
export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
export HYPRLAND_INSTANCE_SIGNATURE=$(ls $XDG_RUNTIME_DIR/hypr | head -1)

omarchy restart shell
grim /tmp/screen.png        # a screenshot of the uConsole's screen
```

`rsync` is not installed on the base image; use `scp` to copy files over, or
install it on both ends with `pacman -S rsync`.

## 4. Bar plugins: restart the shell after an update

The Omarchy shell reloads a plugin in `~/.config/omarchy/plugins/` when its files
change, but a JavaScript file imported with `.pragma library` (such as the AIO
radios widget's `Model.js`) can stay in memory in its old version. The widget then
runs new QML against old helpers, and new settings seem to do nothing. Run
`omarchy restart shell` after updating a plugin.
