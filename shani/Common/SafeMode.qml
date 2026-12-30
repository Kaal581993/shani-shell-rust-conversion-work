pragma Singleton
// Safe Mode: the shell kept crashing (three times in five minutes), so this
// start leaves out what a broken driver or a bad widget takes down - effects
// (Rendering.lite), the desktop widgets, the GPU (Qt's software renderer).
// bridge/shell-run.py decides it when shani-shell.service starts the shell,
// and keeps it until "Restart normally" or an update.
import Quickshell
import QtQuick
import "ToolPath.js" as ToolPath

Singleton {
    readonly property bool on: Quickshell.env("SHANI_SAFE_MODE") === "1"
    function restartNormally() {
        Quickshell.execDetached(["sh", "-c", "python3 \"$1\" normal && systemctl --user restart shani-shell.service",
                                 "sh", ToolPath.of(Quickshell.env("SHANI_SHELL_RUN_TOOL"), "shell-run.py")]);
    }
}
