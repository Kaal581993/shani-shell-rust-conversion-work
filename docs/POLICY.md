# Desktop policy for administrators

An administrator can set starting values for the desktop's settings, or lock
them. Everything else stays the person's to change.

## Files

- `/etc/shani-shell/policy.json`
- `/etc/shani-shell/policy.d/*.json` (read after it, in name order; later files
  win key by key)

A file counts only if **root owns it and nobody else can write it**. A file that
fails either check is ignored, and the shell's log names it. The keys are the
setting names in `~/.config/shani-shell/settings.json` (all of them are listed
in `shani/Common/Settings.qml`).

```json
{
  "defaults": { "weekNumbers": true, "dock": false },
  "locked":   { "reduceMotion": true, "screenSaverEnabled": true },
  "reasons":  { "reduceMotion": "Required on shared screens." },
  "reason":   "Managed by the IT team. Ask them to change it."
}
```

- **defaults**: the starting value. Anyone who has not changed the setting
  follows it, including when you change it later. Anyone who has changed it
  keeps their own choice.
- **locked**: the value in force. Settings shows the switch or choice with a
  lock and the reason, and does not respond. The value is put back whatever
  writes it: Settings, Quick Settings, a shortcut, an automation or an edit of
  `settings.json`.
- **reasons** and **reason**: plain words shown under a locked setting (and read
  by screen readers). A key's own reason comes first, then the general one,
  then "Set by your administrator".

A policy can only take a choice away. Every key is a setting the person could
already set to that value themselves. Removing a lock makes the setting theirs
again.

## Applying a change

The shell watches `policy.json` and the `policy.d` folder, and applies a change
within a second: a file added, replaced or removed. Write a file aside and
rename it into place, so the shell never reads half of one.

## From a fleet

On a machine enrolled with Shani Fleet, the platform's **Desktop policy**
command writes `policy.d/50-fleet.json` (signed by the fleet key, checked by the
agent, then renamed into place) and a later command with an empty policy removes
it. Files you write yourself keep working beside it: name them after `50-` to
win over the fleet, before it to give way.

Checked by `sh dev/check.sh shell=policy`.

## Screen sharing

Settings > Sharing > Share this screen lets another computer see and control
the session over VNC (wayvnc). Three keys govern it:

- `screenShareAllowed: false` forbids it. Locked, it also stops a share that
  is running.
- `screenShareScope`: `"local"` (the default) listens on this computer only,
  so it is reached through an SSH tunnel. `"lan"` listens on the network and
  opens the firewall port for that session only.
- `screenShareViewOnly: true`: the person on the other end can watch but not
  use the mouse or keyboard.

Sharing is always off at sign-in and always asks for a password, which travels
encrypted (RSA-AES).

Checked by `sh dev/check.sh shell=screen-share`.

## The login screen

Two plain files set up the login screen. Neither one needs a restart: they
take effect the next time the login screen starts.

- `/etc/shani/login-banner` holds a notice shown under the clock, for example
  "Authorised use only."
- `/etc/shani/login-hide-users` hides the list of accounts. Its contents don't
  matter; the file only has to exist. The login screen then shows neither the
  list nor the last name used, and everyone types their own account name.

Checked by `sh dev/check.sh greeter`.
