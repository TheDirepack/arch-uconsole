# Desktop fixes

> [!NOTE]
> The `niri-dux` CM4 image already installs
> [`config/keyring/org.freedesktop.secrets.service`](../config/keyring/org.freedesktop.secrets.service)
> and [`config/image/niri/etc/xdg/xdg-desktop-portal/niri-portals.conf`](../config/image/niri/etc/xdg/xdg-desktop-portal/niri-portals.conf).
> Apply the steps below only on manual desktop installs.

---

## Two `gnome-keyring` daemons at login

`pgrep -a gnome-keyring` can show two daemons started in the same second:

```
gnome-keyring-daemon --start --foreground --components=secrets
gnome-keyring-daemon --foreground --components=pkcs11,secrets --control-directory=/run/user/1000/keyring
```

The second is `gnome-keyring-daemon.service` (socket-activated by systemd). The
first is D-Bus spawning its own instance on the first request for
`org.freedesktop.secrets`, because the upstream D-Bus service file lacks a
`SystemdService=` line. Both race for the bus name; early secret requests can
hit the wrong daemon and look like unlock prompts or lost secrets.

Route D-Bus activation to the systemd unit instead:

```bash
install -Dm644 config/keyring/org.freedesktop.secrets.service \
  ~/.local/share/dbus-1/services/org.freedesktop.secrets.service
```

This takes effect at the next login. To clean up an already-running session
without logging out:

```bash
busctl --user status org.freedesktop.secrets | grep -E '^(PID|Unit)'   # inspect the active owner
systemctl --user list-units 'dbus-*org.freedesktop.secrets*'           # find the extra unit
systemctl --user stop 'dbus-:1.2-org.freedesktop.secrets@0.service'    # replace with the extra unit name above
```
