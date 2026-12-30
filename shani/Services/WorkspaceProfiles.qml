pragma Singleton
// Workspace profiles (after Outpost): what an app started on a workspace may
// touch. "normal" is the computer as always; "throwaway" sees your files but
// its changes to your home folder vanish when it closes (Downloads stays
// real); "sandboxed" gets a home folder of its own for that workspace, the
// system read-only, and the network only when allowed. bridge/sandbox.py builds
// the bubblewrap command; Launch passes the focused workspace's profile on.
// Kept like floating workspaces (WorkspaceLayout.keyOf): by name, else output
// and place. Flatpak apps keep their own sandbox and start as usual.
import Quickshell
import QtQuick
import qs.Common

Singleton {
    id: root
    readonly property var kinds: ["normal", "throwaway", "sandboxed"]
    function entry(ws) { return (Settings.data.workspaceProfiles || {})[WorkspaceLayout.keyOf(ws)] || null; }
    function profileOf(ws) { const e = root.entry(ws); return e && kinds.indexOf(e.profile) >= 0 ? e.profile : "normal"; }
    function netOf(ws) { const e = root.entry(ws); return !e || e.net !== false; }
    function set(ws, profile, net) {
        const key = WorkspaceLayout.keyOf(ws);
        if (!key) return;
        const all = Object.assign({}, Settings.data.workspaceProfiles || {});
        if (profile === "normal") delete all[key];
        else all[key] = { profile: profile, net: net !== false };
        Settings.data.workspaceProfiles = all;
    }
    // the folder name a sandboxed workspace keeps its home in
    function spaceOf(ws) { return WorkspaceLayout.keyOf(ws).replace(/[^A-Za-z0-9._-]/g, "_"); }
    readonly property var focused: WorkspaceLayout.focusedWs
    readonly property string focusedProfile: root.profileOf(root.focused)
    // the bar's mark after the workspace's label
    function mark(ws) { const p = root.profileOf(ws); return p === "throwaway" ? " ↺" : p === "sandboxed" ? " ⛨" : ""; }
}
