#!/usr/bin/env python3
"""search-providers — ask apps' search providers (GNOME's SearchProvider2 over
D-Bus) for results, so the launcher shows what Files, Settings, Characters,
Calculator … find, the way GNOME's overview does.

    search-providers.py query TERMS...     JSON: [{app, icon, bus, path, id, name, description}]
    search-providers.py activate BUS PATH ID TERMS...

Providers are the *.ini files in */gnome-shell/search-providers/ whose desktop
entry is installed. They are asked together, with one deadline for all; a
slow or absent one is left out, never waited on.
"""

from __future__ import annotations

import configparser
import glob
import json
import os
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

IFACE = "org.gnome.Shell.SearchProvider2"
DIRS = [
    os.path.join(d, "gnome-shell/search-providers")
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(
        ":"
    )
]


def providers():
    seen = set()
    for d in DIRS:
        for ini in sorted(glob.glob(os.path.join(d, "*.ini"))):
            c = configparser.ConfigParser()
            # a malformed .ini is one broken app, not a broken search: an
            # unreadable file must not take the rest of the list with it
            try:
                c.read(ini)
            except configparser.Error:
                continue
            s = (
                c["Shell Search Provider"]
                if c.has_section("Shell Search Provider")
                else None
            )
            if (
                not s
                or s.get("Version", "2") != "2"
                or s.get("DefaultDisabled", "false") == "true"
            ):
                continue
            # one incomplete .ini must not kill the whole search: skip it
            if not all(s.get(k) for k in ("DesktopId", "BusName", "ObjectPath")):
                continue
            app = Gio.DesktopAppInfo.new(s["DesktopId"])
            if app is None or s["BusName"] in seen:
                continue
            seen.add(s["BusName"])
            yield app, s["BusName"], s["ObjectPath"]


DEADLINE_MS = 1500     # the whole query: providers are asked together, not in turn


def query(terms, deadline_ms=DEADLINE_MS):
    """Ask every provider at once; take what has come back by the deadline.

    They were asked one after another, each with 1.5 s: one slow provider (an
    app starting for its search service) held every result behind it, and
    two slow ones made a keystroke wait 3 s. Results keep the providers' order.
    """
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    loop = GLib.MainLoop()
    found = {}                     # provider index -> [result dicts]
    pending = set()

    def done(i):
        pending.discard(i)
        if not pending:
            loop.quit()

    def call(i, name, path, method, arg, rtype, then):
        bus.call(name, path, IFACE, method, arg, GLib.VariantType(rtype),
                 Gio.DBusCallFlags.NONE, deadline_ms, None, then, i)

    plist = list(providers())
    for i, (app, name, path) in enumerate(plist):
        pending.add(i)

        def got_metas(source, res, i, app=app, name=name, path=path):
            try:
                metas = source.call_finish(res).unpack()[0]
            except GLib.Error:
                return done(i)
            icon = app.get_icon().to_string() if app.get_icon() else ""
            found[i] = [{"app": app.get_name(), "icon": icon, "bus": name, "path": path,
                         "id": m.get("id", ""), "name": m.get("name", ""),
                         "description": m.get("description", "")} for m in metas]
            done(i)

        def got_ids(source, res, i, name=name, path=path, got_metas=got_metas):
            try:
                ids = source.call_finish(res).unpack()[0][:5]
            except GLib.Error:
                return done(i)
            if not ids:
                return done(i)
            call(i, name, path, "GetResultMetas", GLib.Variant("(as)", (ids,)), "(aa{sv})", got_metas)

        call(i, name, path, "GetInitialResultSet", GLib.Variant("(as)", (terms,)), "(as)", got_ids)

    if pending:
        GLib.timeout_add(deadline_ms, loop.quit)
        loop.run()
    out = []
    for i in range(len(plist)):
        out.extend(found.get(i, []))
    return out


def main(argv):
    if len(argv) >= 3 and argv[1] == "query":
        json.dump(query(argv[2:]), sys.stdout, ensure_ascii=False)
        return 0
    if len(argv) >= 5 and argv[1] == "activate":
        bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        bus.call_sync(
            argv[2],
            argv[3],
            IFACE,
            "ActivateResult",
            GLib.Variant("(sasu)", (argv[4], argv[5:], 0)),
            None,
            Gio.DBusCallFlags.NONE,
            3000,
            None,
        )
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
