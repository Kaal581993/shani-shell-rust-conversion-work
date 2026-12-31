pragma Singleton
// Mail: bridge/mail.py owns the account, the folders and the messages, over
// IMAP for a real account or MailHog's API for a developer server. The window
// is only a view.
import Quickshell
import Quickshell.Io
import QtQuick
import qs.Common
import "../Common/ToolPath.js" as ToolPath

Singleton {
    id: root
    readonly property string tool: ToolPath.of(Quickshell.env("SHANI_MAIL_TOOL"), "mail.py")

    property string kind: ""          // "imap" | "mailhog", from the bridge
    property var account: ({})        // { name, email }
    property var accounts: []         // [{ id, name, email }]
    property string current: ""       // the account shown
    property bool known: false        // the bridge has said which accounts there are
    readonly property bool hasAccount: kind === "mailhog" || accounts.length > 0

    // ---- accounts (Modules/Mail/MailAccounts) ----
    function use(id) {
        if (id === root.current) return;
        root.current = id;
        root.folders = []; root.messages = []; root.folder = "INBOX"; root.query = "";
        root.shut();
        run("use", [id]);
        state();
    }
    function forget(id) { run("remove", [id]); if (id === root.current) { root.current = ""; root.folders = []; root.messages = []; root.shut(); } state(); }
    function shut() { openUid = ""; subject = ""; from = ""; date = ""; body = ""; html = ""; source = ""; attachments = []; }
    property bool adding: false
    property string addError: ""      // the bridge's word for what went wrong; "" = nothing
    property var addNeeds: null       // the answer it came with: servers tried, the provider's note
    signal added()
    // { name, email, password, imap?, smtp?, user? }: the password goes in on stdin
    function add(form) {
        root.adding = true;
        root.addError = "";
        addProc.payload = JSON.stringify(form);
        addProc.stdinEnabled = true;
        addProc.running = true;
    }
    Process {
        id: addProc
        property string payload: ""
        stdinEnabled: true
        command: ["python3", root.tool, "add"]
        onStarted: { write(payload); payload = ""; stdinEnabled = false; }
        stdout: StdioCollector { id: addOut }
        onExited: {
            root.adding = false;
            let r = {};
            try { r = JSON.parse(addOut.text); } catch (e) { r = { error: "server" }; }
            root.addNeeds = r;
            root.addError = r.ok ? "" : r.error || "server";
            if (!r.ok) return;
            root.folders = []; root.messages = []; root.folder = "INBOX"; root.query = ""; root.shut();
            root.current = r.id;
            root.state();
            root.added();
        }
    }
    property var folders: []          // [{ name, unread, total }]
    property string folder: "INBOX"
    property var messages: []         // [{ uid, from, subject, date, snippet, unread }]
    property string openUid: ""       // the message being read
    property string subject: ""
    property string from: ""
    property string date: ""
    property string body: ""
    property string html: ""          // the same message as it was sent, made safe (bridge)
    property var attachments: []      // [{ name, type, size }] - named, not fetched
    property bool showHtml: false     // render the original formatting instead of the text
    property bool remoteImages: false // opted in to images that reach outside the message
    property string source: ""        // the raw message, for "View source"
    property string query: ""         // what the search box is looking for
    property bool busy: false
    property string note: ""
    property bool error: false         // a server failure: drives the offline/error banner
    property var draft: null           // { to, cc, bcc, subject, body } kept across window closes
    // Delete moves to the Trash (bridge/mail.py); what the last deletes moved, so
    // Undo can bring them back: [{ trash, folder, uid, messageId }]
    property var undoable: []
    // the folder open is the server's Trash: deleting there is for good
    readonly property bool inTrash: root.folders.some(f => f.name === root.folder && f.trash)

    // an IMAP date string -> "10:00" today, "21 Nov" otherwise
    function when(value) {
        if (!value) return "";
        const d = new Date(value);
        if (isNaN(d.getTime())) return String(value).slice(0, 16);
        if (d.toDateString() === new Date().toDateString()) return Qt.formatTime(d, "HH:mm");
        return Tr.date(d, "d MMM");
    }

    function state() { run("state", []) }
    function refresh() { if (hasAccount || !known) run("folders", []) }
    function open(name) { folder = name; run("list", [name]) }
    function read(uid) { if (uid) { openUid = uid; run("read", [uid, root.folder]) } }
    // Marking read changes both the row and the folder badge. Do it locally so
    // the badge refreshes without re-listing the folder (which would lose the
    // message being read); the bridge call still carries the change to the server.
    function markRead(uid) {
        if (!uid) return;
        const row = root.messages.find(m => m.uid === uid);
        if (row && row.unread) {
            root.messages = root.messages.map(m => m.uid === uid ? Object.assign({}, m, { unread: false }) : m);
            root.folders = root.folders.map(f => f.name === root.folder
                ? Object.assign({}, f, { unread: Math.max(0, (f.unread || 0) - 1) }) : f);
        }
        run("markread", [uid, root.folder], false);
    }
    function remove(uid) { if (uid) run("delete", [uid, root.folder]) }
    function restoreDeleted() {
        const l = root.undoable;
        root.undoable = [];
        l.forEach(d => run("restore", [d.trash, d.folder, d.uid || "", d.messageId || ""], true, d.account));
    }
    function markUnread(uid) { if (uid) run("markunread", [uid, root.folder]) }
    function flag(uid, name, on) { if (uid) run("flag", [uid, name, on ? "1" : "0", root.folder]) }
    function archive(uid) { if (uid) run("move", [uid, "Archive", root.folder]) }
    function viewSource(uid) { if (uid) run("source", [uid, root.folder]) }
    function saveAttachment(uid, index, path) { if (uid && path) run("saveattachment", [uid, String(index), path, root.folder]) }
    function setRemoteImages(on) { run("setremote", [on ? "1" : "0"]) }
    // cc and bcc are optional argv slots, never part of a shell string
    // account: the one to send from, when not the one shown
    function send(to, subject, body, cc, bcc, account) {
        let args = [to, subject, body];
        if (cc || bcc) args.push(cc || "");
        if (bcc) args.push(bcc);
        run("send", args, true, account);
    }
    // a word in the sender, the subject or the body: the server looks (IMAP
    // SEARCH), or the reader does when the server cannot. An empty query must
    // still be sent as an empty argument, otherwise the folder name becomes the
    // search term and the list empties out when the user clears the box.
    function search(q) { root.query = q; run("search", [q || "", root.folder]) }

    // compose drafts live in the singleton so closing and reopening the window
    // does not throw away a half-written message
    function saveDraft(d) { root.draft = d || null; root.note = Tr.t("Draft saved") }
    function clearDraft() { root.draft = null }

    // 412 -> "412 B", ivar 12345 -> "12.3 kB": the same units the archive and
    // disk usage views use, so an attachment reads like a file
    function size(bytes) {
        const units = ["B", "kB", "MB", "GB"];
        let v = bytes, i = 0;
        while (v >= 1000 && i < units.length - 1) { v /= 1000; i++; }
        return (i === 0 ? v : v.toFixed(v < 10 ? 1 : 0)) + " " + units[i];
    }

    // one Process, reused: `what` says which answer this is, and is the
    // subcommand the bridge takes
    // account: whose mail it is about; an answer for one no longer shown is dropped
    function run(what, args, redraw, account) {
        const whose = account || root.current;
        if (job.running) {
            root.pending = root.pending.concat([{ what: what, args: args, redraw: redraw !== false, account: whose }]);
            return;
        }
        start(what, args, redraw, whose);
    }

    function start(what, args, redraw, account) {
        root.busy = true;
        job.what = what;
        job.redraw = redraw !== false;
        job.account = account || "";
        job.command = ["python3", root.tool].concat(job.account && what !== "use" && what !== "remove" ? ["--account", job.account] : [], [what], args);
        job.running = false;
        job.running = true;
    }

    property var pending: []          // what to run next: a queue, not one slot

    function finished(what, text, code) {
        busy = false;
        if (job.account && job.account !== root.current && ["folders", "list", "read", "search", "source"].indexOf(what) >= 0) return;
        if (code !== 0) { root.error = true; root.note = Tr.t("The mail server could not answer"); return; }
        let data = null;
        try { data = JSON.parse(text); } catch (e) { root.error = true; root.note = Tr.t("The mail server sent something unreadable"); return; }
        root.error = false;
        if (what === "state") {
            root.kind = (data && data.kind) || "";
            root.account = (data && data.account) || ({});
            root.remoteImages = !!(data && data.remoteImages);
            root.accounts = Array.isArray(data && data.accounts) ? data.accounts : [];
            root.current = (data && data.current) || "";
            root.known = true;
            root.refresh();
        } else if (what === "folders") {
            root.folders = Array.isArray(data) ? data : [];
            if (root.folders.length && !root.folders.some(f => f.name === root.folder))
                root.folder = root.folders[0].name;
            root.open(root.folder);
        } else if (what === "list") {
            root.messages = Array.isArray(data) ? data : [];
            if (root.messages.length) root.read(root.messages[0].uid);
            else { root.openUid = ""; root.subject = ""; root.from = ""; }
        } else if (what === "read") {
            if (data && data.error) { root.error = true; root.note = data.error; return; }
            root.source = "";
            root.from = (data && data.from) || "";
            root.subject = (data && data.subject) || "";
            root.date = (data && data.date) || "";
            root.body = (data && data.text) || "";
            root.html = (data && data.html) || "";
            root.attachments = Array.isArray(data && data.attachments) ? data.attachments : [];
            root.showHtml = root.html !== "";
            root.markRead(root.openUid);
        } else if (what === "search") {
            root.messages = Array.isArray(data) ? data : [];
            if (root.messages.length) root.read(root.messages[0].uid);
            else { root.openUid = ""; root.subject = ""; root.from = ""; root.body = ""; }
        } else if (what === "delete") {
            if (data && data.error) { root.error = true; root.note = data.error; return; }
            if (data && data.trash) {
                root.undoable = root.undoable.concat([Object.assign({ account: job.account }, data)]);
                root.note = root.undoable.length > 1 ? Tr.t("%1 messages moved to Trash", root.undoable.length)
                                                    : Tr.t("Moved to Trash");
            } else {
                root.note = data && data.permanent ? Tr.t("Deleted for good") : Tr.t("Message deleted");
            }
            root.refresh();
        } else if (what === "restore") {
            if (data && data.error) { root.error = true; root.note = data.error; return; }
            root.note = Tr.t("Message restored");
            root.refresh();
        } else if (what === "markunread" || what === "flag" || what === "move") {
            root.note = what === "move" ? Tr.t("Message moved to Archive") : Tr.t("Message updated");
            root.refresh();
        } else if (what === "source") {
            root.source = (data && data.source) || (data && data.error) || "";
        } else if (what === "saveattachment") {
            root.note = data && data.error ? data.error : Tr.t("Attachment saved");
        } else if (what === "setremote") {
            root.remoteImages = !!(data && data.remote);
            if (root.openUid) root.read(root.openUid);
        } else if (what === "send") {
            if (data && data.error) { root.error = true; root.note = data.error; }
            else root.note = Tr.t("Message sent");
        }
    }

    Process {
        id: job
        property string what: ""
        property string account: ""
        property bool redraw: true
        stdout: StdioCollector { id: out }
        onExited: code => {
            root.finished(job.what, out.text, code);
            if (root.pending.length) {
                const next = root.pending[0];
                root.pending = root.pending.slice(1);
                root.start(next.what, next.args, next.redraw, next.account);
            }
        }
    }

    Component.onCompleted: state()          // then the folders, once it says whose
}
