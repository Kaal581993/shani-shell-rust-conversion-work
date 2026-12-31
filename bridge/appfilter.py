#!/usr/bin/env python3
"""appfilter — the apps parental controls block for this person (malcontent).

malcontent keeps each account's app filter in AccountsService. Settings > Users
sets it through this tool (GNOME's Parental Controls edits the same one), and the desktop is the one to honour
it for apps that are not Flatpaks - GNOME Shell hides them, and so does this
shell's launcher and dock. Prints one JSON line:

  {"available": true, "blocked": ["foot", "org.mozilla.firefox"]}

(desktop ids, without ".desktop"), and with --watch another each time the
filter changes, waiting on the system bus in between. Without malcontent:
{"available": false, "blocked": []}.

    appfilter.py get USER   {"ok", "apps": [{"id", "name", "icon", "blocked", "with"}],
                             "installs", "error"}
    appfilter.py set USER   {"blocked": [id...], "installs": bool} on stdin
                            {"ok", "error"}   error: denied | list | (a message)

"with" names the other apps that start the same program, blocked together. What
the list does not name - an app since removed, the age rating - is kept.
"""

from __future__ import annotations

import json
import os
import platform
import pwd
import shlex
import sys


def blocked_ids(app_filter, apps) -> list[str]:
    out = []
    for a in apps:
        if not app_filter.is_appinfo_allowed(a):
            i = a.get_id() or ""
            out.append(i[:-len(".desktop")] if i.endswith(".desktop") else i)
    return sorted(set(out))


# programs that start many different things: blocking one would block them all
SHARED = {"env", "sh", "bash", "python3", "python", "perl", "shani", "qs", "quickshell",
          "flatpak", "snap", "xdg-open", "gio", "gtk-launch", "pkexec"}


def key_of(app, which) -> str:
    """What the filter stores for an app: a Flatpak ref, a program's path, or ""."""
    try:
        words = shlex.split(app.get_commandline() or "")
    except ValueError:
        words = []
    flatpak = app.get_string("X-Flatpak")
    if flatpak:
        opt = dict(w[2:].split("=", 1) for w in words if w.startswith("--") and "=" in w)
        return f"app/{flatpak}/{opt.get('arch') or platform.machine()}/{opt.get('branch') or 'stable'}"
    program = app.get_executable() or ""
    if not program or os.path.basename(program) in SHARED:
        return ""
    return which(program) or ""


def listed(apps, which) -> list[dict]:
    """The apps that can be blocked one by one, each with its key."""
    rows, by_key = [], {}
    for a in apps:
        key = key_of(a, which) if a.should_show() else ""
        if not key:
            continue
        i = a.get_id() or ""
        icon = a.get_icon()
        row = {"id": i.removesuffix(".desktop"), "name": a.get_display_name() or i,
               "icon": icon.to_string() if icon else "", "key": key}
        rows.append(row)
        by_key.setdefault(key, []).append(row)
    for r in rows:
        r["with"] = [o["name"] for o in by_key[r["key"]] if o is not r]
    return sorted(rows, key=lambda r: r["name"].lower())


def new_blocklist(old: list[str], rows: list[dict], blocked: set[str]) -> list[str]:
    """The stored list with this answer in it; entries for no listed app stay."""
    known = {r["key"] for r in rows}
    return sorted({k for k in old if k not in known} | {r["key"] for r in rows if r["id"] in blocked})


def edit(verb: str, user: str, manager, Malcontent, Gio, GLib) -> dict:
    uid = pwd.getpwnam(user).pw_uid
    ask = Malcontent.ManagerGetValueFlags.INTERACTIVE
    f = manager.get_app_filter(uid, ask, None)
    # a{sv} with AppFilter (b as): whether it is a list of what is allowed, and the list
    allowlist, old = f.serialize().unpack().get("AppFilter", (False, []))
    rows = listed(Gio.AppInfo.get_all(), GLib.find_program_in_path)
    if verb == "get":
        return {"ok": not allowlist, "error": "list" if allowlist else "", "installs": f.is_user_installation_allowed(),
                "apps": [{k: r[k] for k in ("id", "name", "icon", "with")} | {"blocked": (r["key"] in old) != allowlist}
                         for r in rows]}
    if allowlist:
        return {"ok": False, "error": "list"}
    want = json.load(sys.stdin)
    b = Malcontent.AppFilterBuilder.new()
    for k in new_blocklist(old, rows, set(want["blocked"])):
        if k.startswith("/"):
            b.blocklist_path(k)
        elif "/" in k and not k.startswith("x-scheme-handler/"):
            b.blocklist_flatpak_ref(k)
        else:
            b.blocklist_content_type(k)
    b.set_allow_user_installation(bool(want["installs"]))
    b.set_allow_system_installation(bool(want["installs"]) and f.is_system_installation_allowed())
    for section in f.get_oars_sections():
        b.set_oars_value(section, f.get_oars_value(section))
    manager.set_app_filter(uid, b.end(), Malcontent.ManagerSetValueFlags.INTERACTIVE, None)
    return {"ok": True, "error": ""}


def main(argv: list[str]) -> int:
    editing = len(argv) == 3 and argv[1] in ("get", "set")
    try:
        import gi
        gi.require_version("Malcontent", "0")
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib, Malcontent
    except (ImportError, ValueError):
        if editing:
            print(json.dumps({"ok": False, "error": "missing"}))
            return 1
        print(json.dumps({"available": False, "blocked": []}), flush=True)
        return 0
    try:
        manager = Malcontent.Manager.new(Gio.bus_get_sync(Gio.BusType.SYSTEM))
    except GLib.Error as e:
        print(json.dumps({"available": False, "blocked": [], "error": e.message}), flush=True)
        return 0
    if editing:
        try:
            out = edit(argv[1], argv[2], manager, Malcontent, Gio, GLib)
        except KeyError:
            out = {"ok": False, "error": "no such account"}
        except GLib.Error as e:
            denied = e.matches(Malcontent.ManagerError.quark(), Malcontent.ManagerError.PERMISSION_DENIED)
            out = {"ok": False, "error": "denied" if denied else e.message}
        print(json.dumps(out), flush=True)
        return 0 if out["ok"] else 1
    uid = os.getuid()
    last = [None]

    def report(*_args) -> None:
        try:
            f = manager.get_app_filter(uid, Malcontent.ManagerGetValueFlags.NONE, None)
            out = {"available": True, "blocked": blocked_ids(f, Gio.AppInfo.get_all())}
        except GLib.Error as e:
            # no filter stored, or AccountsService away: nothing is blocked
            out = {"available": True, "blocked": [], "error": e.message}
        # AccountsService tells of one change several times: say it once
        if out != last[0]:
            last[0] = out
            print(json.dumps(out), flush=True)

    report()
    if "--watch" not in argv:
        return 0
    manager.connect("app-filter-changed", lambda _m, changed_uid: changed_uid == uid and report())
    GLib.MainLoop().run()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
