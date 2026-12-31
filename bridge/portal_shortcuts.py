"""Shortcuts for apps (org.freedesktop.impl.portal.GlobalShortcuts), a part of
bridge/portal.py: a sandboxed app asks for keys that reach it while another
window is in front (push to talk, start a recording). The person is asked in the
shell (`qs ipc call shani portalShortcuts ID OPTIONS`, Modules/Portal), and niri
26.12 watches the keys: GrabAccelerators on org.gnome.Shell, which it answers.

What was allowed is kept in app-shortcuts.json beside the shell's settings
({app: {shortcut id: {description, key}}}, "" as key: refused), so an app is not
asked about again when it starts; Settings > Keyboard shortcuts takes an app out
of that file, and the keys are given back at once (the file is watched).
"""

from __future__ import annotations

import json
import os
import re
import tempfile
from pathlib import Path

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

IFACE = "org.freedesktop.impl.portal.GlobalShortcuts"
SESSION = "org.freedesktop.impl.portal.Session"
XML = """<node>
<interface name='org.freedesktop.impl.portal.GlobalShortcuts'>
 <method name='CreateSession'><arg type='o' direction='in'/><arg type='o' direction='in'/><arg type='s' direction='in'/>
  <arg type='a{sv}' direction='in'/><arg type='u' direction='out'/><arg type='a{sv}' direction='out'/></method>
 <method name='BindShortcuts'><arg type='o' direction='in'/><arg type='o' direction='in'/><arg type='a(sa{sv})' direction='in'/>
  <arg type='s' direction='in'/><arg type='a{sv}' direction='in'/><arg type='u' direction='out'/><arg type='a{sv}' direction='out'/></method>
 <method name='ListShortcuts'><arg type='o' direction='in'/><arg type='o' direction='in'/>
  <arg type='u' direction='out'/><arg type='a{sv}' direction='out'/></method>
 <method name='ConfigureShortcuts'><arg type='o' direction='in'/><arg type='s' direction='in'/><arg type='a{sv}' direction='in'/></method>
 <signal name='Activated'><arg type='o'/><arg type='s'/><arg type='t'/><arg type='a{sv}'/></signal>
 <signal name='Deactivated'><arg type='o'/><arg type='s'/><arg type='t'/><arg type='a{sv}'/></signal>
 <signal name='ShortcutsChanged'><arg type='o'/><arg type='a(sa{sv})'/></signal>
 <property name='version' type='u' access='read'/>
</interface>
<interface name='org.freedesktop.impl.portal.Session'><method name='Close'/><signal name='Closed'/>
 <property name='version' type='u' access='read'/></interface>
</node>"""
NODE = Gio.DBusNodeInfo.new_for_xml(XML)

SHELL = ("org.gnome.Shell", "/org/gnome/Shell", "org.gnome.Shell")
MODIFIERS = {
    "CTRL": "Ctrl",
    "CONTROL": "Ctrl",
    "ALT": "Alt",
    "SHIFT": "Shift",
    "LOGO": "Super",
    "SUPER": "Super",
    "MOD": "Super",
}
ORDER = ["Super", "Ctrl", "Alt", "Shift"]


def store_path() -> Path:
    if os.environ.get("SHANI_APP_SHORTCUTS"):
        return Path(os.environ["SHANI_APP_SHORTCUTS"])
    base = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return Path(base) / "shani-shell" / "app-shortcuts.json"


def key_for_niri(trigger: str) -> str:
    """The app's own wording (the shortcuts specification: CTRL+SHIFT+a) as niri
    writes keys (Ctrl+Shift+A). "" for what cannot be a shortcut for every app:
    a letter on its own would stop it being typed anywhere."""
    parts = [p for p in str(trigger or "").strip().split("+") if p]
    if not parts:
        return ""
    *mods, key = parts
    names = {MODIFIERS.get(m.upper()) for m in mods}
    if None in names or not re.fullmatch(r"[A-Za-z0-9_]+", key):
        return ""
    if key.upper() in MODIFIERS:
        return ""
    if not names - {"Shift"} and not re.fullmatch(
        r"F\d{1,2}|XF86\w+|Pause|Scroll_Lock|Print", key
    ):
        return ""
    return "+".join(
        [m for m in ORDER if m in names] + [key.upper() if len(key) == 1 else key]
    )


def words(key: str) -> str:
    return key.replace("+", " + ").replace("_", " ")


class Store:
    def __init__(self, path: Path):
        self.path = path

    def read(self) -> dict:
        try:
            got = json.loads(self.path.read_text())
        except (OSError, ValueError):
            return {}
        return got if isinstance(got, dict) else {}

    def app(self, app_id: str) -> dict:
        got = self.read().get(app_id) if app_id else None
        if not isinstance(got, dict):
            return {}
        return {k: v for k, v in got.items() if isinstance(v, dict)}

    def keep(self, app_id: str, shortcuts: dict) -> None:
        if not app_id:
            return  # an app without a name cannot be told from the next one
        every = self.read()
        every[app_id] = {**self.app(app_id), **shortcuts}
        self.path.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=self.path.parent, prefix=".app-shortcuts-")
        with os.fdopen(fd, "w") as f:
            json.dump(every, f, indent=1, ensure_ascii=False)
        os.replace(tmp, self.path)


class Session:
    def __init__(self, app_id: str):
        self.app_id = app_id
        self.registered = 0
        self.wanted: dict[str, dict] = {}  # id -> {description, key}
        self.grabs: dict[int, str] = {}  # niri's action -> id


class Shortcuts:
    """`ask(handle, want, done)`: portal.py's way to the shell; done(answer)."""

    def __init__(self, conn, ask, store: Store | None = None):
        self.conn = conn
        self.ask = ask
        self.store = store or Store(store_path())
        self.sessions: dict[str, Session] = {}
        conn.register_object(
            "/org/freedesktop/portal/desktop",
            NODE.interfaces[0],
            self.call,
            lambda *a: GLib.Variant("u", 2),
            None,
        )
        for name in ("AcceleratorActivated", "AcceleratorDeactivated"):
            conn.signal_subscribe(
                SHELL[0], SHELL[2], name, SHELL[1], None, 0, self.pressed
            )
        # niri started again: its grabs went with it
        Gio.bus_watch_name_on_connection(
            conn, SHELL[0], 0, lambda *a: self.grab_all(), None
        )
        self.store.path.parent.mkdir(parents=True, exist_ok=True)
        self.monitor = Gio.File.new_for_path(str(self.store.path)).monitor_file(
            Gio.FileMonitorFlags.WATCH_MOVES, None
        )
        self.monitor.connect("changed", lambda *a: self.store_changed())

    # ---- the portal's calls -----------------------------------------------------
    def call(self, conn, sender, path, iface, method, params, inv):
        got = params.unpack()
        if method == "CreateSession":
            _handle, session, app_id, _opts = got
            s = Session(app_id)
            s.registered = conn.register_object(
                session,
                NODE.interfaces[1],
                self.session_call,
                lambda *a: GLib.Variant("u", 2),
                None,
            )
            self.sessions[session] = s
            inv.return_value(GLib.Variant("(ua{sv})", (0, {})))
        elif method == "BindShortcuts":
            handle, session, shortcuts, _parent, _opts = got
            self.bind(handle, session, shortcuts, inv)
        elif method == "ListShortcuts":
            s = self.sessions.get(got[1])
            known = (s.wanted or self.store.app(s.app_id)) if s else {}
            inv.return_value(self.reply(0, known))
        elif method == "ConfigureShortcuts":
            s = self.sessions.get(got[0])
            inv.return_value(None)
            if s and s.wanted:
                self.show(got[0], got[0], s, s.wanted, None)
        else:
            inv.return_dbus_error(
                "org.freedesktop.DBus.Error.UnknownMethod", str(method)
            )

    def bind(self, handle, session, shortcuts, inv):
        s = self.sessions.get(session)
        if s is None:
            inv.return_value(self.reply(2, {}))
            return
        known = self.store.app(s.app_id)
        wanted, fresh = {}, False
        for sid, about in shortcuts:
            if sid in known:
                key = str(known[sid].get("key") or "")
            else:
                fresh = True
                key = key_for_niri(about.get("preferred_trigger", ""))
            wanted[sid] = {
                "description": str(about.get("description") or sid)[:200],
                "key": key,
            }
        if not fresh:
            s.wanted = wanted
            self.grab(s)
            inv.return_value(self.reply(0, wanted))
            return
        self.show(handle, session, s, wanted, inv)

    def show(self, handle, session, s, wanted, inv):
        """Ask the person; inv None: the app asked to change them (Configure)."""

        def done(answer):
            keys = answer.get("keys")
            if not isinstance(keys, dict) or session not in self.sessions:
                if inv:
                    inv.return_value(self.reply(2 if answer.get("failed") else 1, {}))
                return
            chosen = {
                sid: {**w, "key": key_for_niri(keys.get(sid, ""))}
                for sid, w in wanted.items()
            }
            s.wanted = chosen
            self.store.keep(s.app_id, chosen)
            self.grab(s)
            if inv:
                inv.return_value(self.reply(0, chosen))
            else:
                self.changed(session, s)

        self.ask(
            handle,
            {
                "app": s.app_id,
                "shortcuts": [{"id": sid, **w} for sid, w in wanted.items()],
            },
            done,
        )

    @staticmethod
    def described(wanted: dict) -> list:
        return [
            (
                sid,
                {
                    "description": GLib.Variant("s", str(w.get("description") or sid)),
                    "trigger_description": GLib.Variant("s", words(w["key"])),
                },
            )
            for sid, w in wanted.items()
            if w.get("key")
        ]

    def reply(self, code: int, wanted: dict):
        return GLib.Variant(
            "(ua{sv})",
            (
                code,
                {"shortcuts": GLib.Variant("a(sa{sv})", self.described(wanted))}
                if code == 0
                else {},
            ),
        )

    def changed(self, session, s):
        self.conn.emit_signal(
            None,
            "/org/freedesktop/portal/desktop",
            IFACE,
            "ShortcutsChanged",
            GLib.Variant("(oa(sa{sv}))", (session, self.described(s.wanted))),
        )

    def session_call(self, conn, sender, path, iface, method, params, inv):
        s = self.sessions.pop(path, None)
        if s:
            self.ungrab(s)
            conn.unregister_object(s.registered)
        inv.return_value(None)

    # ---- niri's side ------------------------------------------------------------
    def niri(self, method, args, reply):
        return self.conn.call_sync(
            *SHELL, method, args, GLib.VariantType(reply), 0, 5000, None
        ).unpack()[0]

    def grab(self, s):
        self.ungrab(s)
        ids = [sid for sid, w in s.wanted.items() if w.get("key")]
        if not ids:
            return
        try:
            actions = self.niri(
                "GrabAccelerators",
                GLib.Variant(
                    "(a(suu))", ([(s.wanted[sid]["key"], 0, 0) for sid in ids],)
                ),
                "(au)",
            )
        except GLib.Error as e:
            print(f"portal: niri did not take the shortcuts: {e.message}", flush=True)
            return
        s.grabs = {a: sid for a, sid in zip(actions, ids) if a}

    def ungrab(self, s):
        actions, s.grabs = list(s.grabs), {}
        if not actions:
            return
        try:
            self.niri("UngrabAccelerators", GLib.Variant("(au)", (actions,)), "(b)")
        except GLib.Error:
            pass  # niri is gone, and its grabs with it

    def grab_all(self):
        for s in self.sessions.values():
            s.grabs = {}
            self.grab(s)

    def pressed(self, conn, sender, path, iface, signal, params):
        action, about = params.unpack()
        for session, s in self.sessions.items():
            sid = s.grabs.get(action)
            if sid is None:
                continue
            opts = {}
            if about.get("activation-token"):
                opts["activation_token"] = GLib.Variant("s", about["activation-token"])
            self.conn.emit_signal(
                None,
                "/org/freedesktop/portal/desktop",
                IFACE,
                "Activated" if signal == "AcceleratorActivated" else "Deactivated",
                GLib.Variant(
                    "(osta{sv})", (session, sid, int(about.get("timestamp", 0)), opts)
                ),
            )
            return

    def store_changed(self):
        """Settings took an app out: its keys go back at once."""
        for session, s in self.sessions.items():
            if not s.app_id:
                continue
            known = self.store.app(s.app_id)
            now = {sid: known[sid] for sid in s.wanted if sid in known}
            if now != s.wanted:
                s.wanted = now
                self.grab(s)
                self.changed(session, s)
