#!/usr/bin/env python3
"""fake-search-provider - one GNOME SearchProvider2 on the session bus that
answers after a delay, for timing the launcher's provider query.

    fake-search-provider.py BUS_NAME DELAY_MS RESULT_NAME
"""
import sys
import time

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

XML = """
<node><interface name="org.gnome.Shell.SearchProvider2">
  <method name="GetInitialResultSet"><arg type="as" direction="in"/><arg type="as" direction="out"/></method>
  <method name="GetSubsearchResultSet"><arg type="as" direction="in"/><arg type="as" direction="in"/><arg type="as" direction="out"/></method>
  <method name="GetResultMetas"><arg type="as" direction="in"/><arg type="aa{sv}" direction="out"/></method>
  <method name="ActivateResult"><arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="u" direction="in"/></method>
  <method name="LaunchSearch"><arg type="as" direction="in"/><arg type="u" direction="in"/></method>
</interface></node>"""
bus_name, delay, result = sys.argv[1], int(sys.argv[2]) / 1000, sys.argv[3]


def call(_c, _s, _p, _i, method, _params, inv):
    if method == "GetInitialResultSet":
        def answer():
            inv.return_value(GLib.Variant("(as)", (["r1"],)))
            return False
        GLib.timeout_add(int(delay * 1000), answer)     # slow, but not blocking the others
        return
    if method == "GetResultMetas":
        inv.return_value(GLib.Variant("(aa{sv})", ([{"id": GLib.Variant("s", "r1"), "name": GLib.Variant("s", result)}],)))
        return
    inv.return_value(None)


conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
conn.register_object("/fake/Search", Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], call, None, None)
Gio.bus_own_name_on_connection(conn, bus_name, Gio.BusNameOwnerFlags.NONE, None, None)
GLib.MainLoop().run()
