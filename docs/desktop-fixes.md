# Desktop fixes

## Two gnome-keyring daemons at login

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
