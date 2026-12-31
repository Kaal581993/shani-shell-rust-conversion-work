#!/usr/bin/env python3
"""An app asking for global shortcuts, called as xdg-desktop-portal calls the
backend (dev/shell-parts/app-shortcuts.sh): APP SECONDS ID=TRIGGER... Prints what
was bound, then each press and release as it arrives, one line each."""

import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

app, seconds = sys.argv[1], float(sys.argv[2])
wanted = [a.split("=", 1) for a in sys.argv[3:]]
NAME = "org.freedesktop.impl.portal.desktop.shani"
PATH = "/org/freedesktop/portal/desktop"
IFACE = "org.freedesktop.impl.portal.GlobalShortcuts"
session = PATH + "/session/1_1/s" + str(GLib.random_int())
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
loop = GLib.MainLoop()


def say(*words):
    print(*words, flush=True)


def call(method, args, reply="(ua{sv})"):
    return bus.call_sync(
        NAME, PATH, IFACE, method, args, GLib.VariantType(reply), 0, 120000, None
    ).unpack()


def signal(conn, sender, path, iface, name, params):
    got = params.unpack()
    if got[0] != session:
        return
    if name == "ShortcutsChanged":
        say("changed", len(got[1]))
    else:
        say(name.lower(), got[1], "token" if got[3].get("activation_token") else "bare")


bus.signal_subscribe(None, IFACE, None, PATH, None, 0, signal)
call("CreateSession", GLib.Variant("(oosa{sv})", (PATH + "/request/1_1/c", session, app, {})))
code, results = call(
    "BindShortcuts",
    GLib.Variant(
        "(ooa(sa{sv})sa{sv})",
        (
            PATH + "/request/1_1/b",
            session,
            [
                (
                    sid,
                    {
                        "description": GLib.Variant("s", sid.replace("-", " ").capitalize()),
                        "preferred_trigger": GLib.Variant("s", trigger),
                    },
                )
                for sid, trigger in wanted
            ],
            "",
            {},
        ),
    ),
)
bound = [f"{sid}={about['trigger_description']}" for sid, about in results.get("shortcuts", [])]
say("bound", code, "; ".join(bound))
GLib.timeout_add(int(seconds * 1000), loop.quit)
loop.run()
bus.call_sync(NAME, session, "org.freedesktop.impl.portal.Session", "Close", None, None, 0, 5000, None)
say("closed")
