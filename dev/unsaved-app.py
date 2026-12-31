#!/usr/bin/env python3
"""unsaved-app.py LOG — a stand-in for an app with unsaved work.

A window that does not close when asked: it writes "asked" to LOG and shows its
question, as an editor does, until /tmp/unsaved-answer exists ("saved": it
closes). dev/shell-parts/leaving.sh signs out around it.
"""
import os
import sys

import gi
gi.require_version("Gtk", "4.0")
from gi.repository import GLib, Gtk  # noqa: E402

ANSWER = "/tmp/unsaved-answer"


def say(word):
    with open(sys.argv[1], "a") as f:
        f.write(word + "\n")


def activate(app):
    win = Gtk.ApplicationWindow(application=app, title="Letter — unsaved", default_width=500, default_height=300)
    label = Gtk.Label(label="Dear …")
    win.set_child(label)

    def asked(_w):
        say("asked")
        label.set_text("Save changes?")
        return True          # not closed

    def look():
        if os.path.exists(ANSWER):
            say("saved")
            win.destroy()
            return False
        return True
    win.connect("close-request", asked)
    GLib.timeout_add(200, look)
    win.present()


app = Gtk.Application(application_id="dev.shani.UnsavedTest")
app.connect("activate", activate)
app.run([])
