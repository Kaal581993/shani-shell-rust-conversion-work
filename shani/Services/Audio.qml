pragma Singleton
// PipeWire through Quickshell's built-in client: default sink/source, volume,
// mute, output switching, and the privacy signal "something is recording".
import Quickshell
import Quickshell.Services.Pipewire
import Quickshell.Io
import QtQuick
import qs.Common

Singleton {
    id: root

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource
    // `sink` is undefined, not null, when Pipewire has no default sink - and
    // `undefined !== null` is true, so the check has to be truthiness
    readonly property bool ready: Pipewire.ready && !!sink && !!sink.audio
    // each read guards the node itself: when the sink goes, these can be
    // evaluated before `ready` has caught up
    readonly property real volume: ready && sink && sink.audio ? sink.audio.volume : 0
    // the true level (up to maxVolume); the slider's fill is volume/maxVolume,
    // so its own value*100 readout understates over-amplified levels
    readonly property int realPercent: Math.round(volume * 100)
    readonly property bool muted: ready && sink && sink.audio ? sink.audio.muted : true
    readonly property bool micMuted: source && source.audio ? source.audio.muted : true
    readonly property real micVolume: micNode && micNode.audio ? micNode.audio.volume : 0

    // Classified by the node's type flags: a node's `properties` (media.class,
    // application.name …) stay empty until it is tracked — measured: every
    // filter on media.class matched nothing. Playback stream = Audio|Stream|Sink.
    function has(n, f) { return (n.type & f) === f; }
    // the sound-effects output (SoundFx) is not a device: picking a device while it is on retargets it
    readonly property var sinks: Pipewire.nodes.values.filter(n => has(n, PwNodeType.AudioSink) && !has(n, PwNodeType.Stream) && n.name !== "effect_input.shani" && n.name !== togetherName)
    readonly property var sources: Pipewire.nodes.values.filter(n => has(n, PwNodeType.AudioSource) && !has(n, PwNodeType.Stream))
    // apps capturing from a microphone, and apps playing sound (the mixer)
    readonly property var recorders: Pipewire.nodes.values.filter(n => has(n, PwNodeType.AudioInStream))
    readonly property var players: Pipewire.nodes.values.filter(n => has(n, PwNodeType.AudioOutStream) && n.name.indexOf(togetherName) < 0)
    readonly property bool micInUse: recorders.length > 0
    // a screen being shared: a video source with no device behind it (the
    // portal's screencast stream); cameras carry device.api. Video sources are
    // tracked below, so their properties are there to read.
    readonly property var videoSources: Pipewire.nodes.values.filter(n => has(n, PwNodeType.VideoSource))
    readonly property bool screenShared: videoSources.some(n => n.ready && !n.properties["device.api"])

    readonly property string icon: {
        if (!ready || muted || volume <= 0.001)
            return "audio-volume-muted";
        if (volume < 0.34)
            return "audio-volume-low";
        if (volume < 0.67)
            return "audio-volume-medium";
        return "audio-volume-high";
    }

    // up to 150 % with over-amplification (Settings > Sound), 100 % otherwise
    readonly property real maxVolume: Settings.data.overAmplify ? 1.5 : 1.0
    function setVolume(v) {
        if (!ready)
            return;
        sink.audio.muted = false;
        sink.audio.volume = Math.max(0, Math.min(maxVolume, v));
    }
    function step(delta) {
        setVolume(volume + delta);
    }
    // a volume key: the step chosen in Settings
    function stepKey(up) { step((up ? 1 : -1) * Settings.data.volumeStep / 100); }
    function toggleMute() {
        if (ready)
            sink.audio.muted = !sink.audio.muted;
    }
    // the microphone the slider and mute act on: the real one, also while noise
    // suppression (SoundFx) stands in front of it as the default source — the
    // level belongs on the microphone itself, before the noise is taken out
    readonly property var micNode: source && source.name === "effect_output.shani_mic"
        ? (Pipewire.nodes.values.find(n => n.name === SoundFx.micTarget) || source) : source
    function toggleMic() {
        if (micNode && micNode.audio)
            micNode.audio.muted = !micNode.audio.muted;
    }
    function setMicVolume(v) {
        if (micNode && micNode.audio)
            micNode.audio.volume = Math.max(0, Math.min(1.0, v));
    }
    function useSink(node) {
        setTogether([], node);               // one output picked: the others stop
    }

    // ---- several outputs at once ----------------------------------------------
    // PipeWire's combine-stream module in a `pipewire -c` of the shell's own, as
    // the sound effects are (SoundFx): one output that plays into every chosen
    // one, their delays evened out. It takes a chosen device in again when it
    // comes back (a Bluetooth speaker), and goes when the shell stops.
    readonly property string togetherName: "shani_together"
    readonly property var together: Array.from(Settings.data.togetherSinks || [])
    readonly property bool togetherOn: together.length > 1
    readonly property bool togetherRunning: togetherProc.running
    readonly property var togetherNode: Pipewire.nodes.values.find(n => n.name === togetherName) || null
    property string togetherError: ""
    function playsOn(node) {
        return togetherOn ? together.indexOf(node.name) >= 0 : node === sink || (SoundFx.on && node.name === SoundFx.target);
    }
    // names of the outputs to play on; fewer than two is one output again (`only`, or the one left)
    function setTogether(names, only) {
        const was = together;
        const list = names.length > 1 ? names.slice() : [];
        if (JSON.stringify(list) !== JSON.stringify(was))
            Settings.data.togetherSinks = list;
        if (list.length)
            return;
        const one = only || (was.length ? sinks.find(n => n.name === names[0]) || sinks.find(n => was.indexOf(n.name) >= 0) : null);
        if (one)
            Pipewire.preferredDefaultAudioSink = one;
    }
    readonly property string togetherConf: togetherOn ? `context.properties = { log.level = 0 }
context.spa-libs = { audio.convert.* = audioconvert/libspa-audioconvert support.* = support/libspa-support }
context.modules = [
  { name = libpipewire-module-rt args = { } flags = [ ifexists nofail ] }
  { name = libpipewire-module-protocol-native }
  { name = libpipewire-module-client-node }
  { name = libpipewire-module-adapter }
  { name = libpipewire-module-combine-stream
    args = {
      combine.mode = sink
      node.name = "${togetherName}"
      node.description = "${Tr.t("Several outputs").replace(/["\\]/g, "")}"
      combine.latency-compensate = true
      combine.props = { audio.position = [ FL FR ] }
      stream.props = { stream.dont-remix = true }
      stream.rules = [ {
        matches = [ ${together.map(n => `{ media.class = "Audio/Sink" node.name = "${String(n).replace(/["\\]/g, "")}" }`).join(" ")} ]
        actions = { create-stream = { } }
      } ]
    }
  }
]
` : ""
    onTogetherConfChanged: togetherSoon.restart()
    // settled for a moment: ticking three outputs is one start, not two
    Timer {
        id: togetherSoon
        interval: 300
        onTriggered: {
            togetherProc.running = false;
            root.togetherError = "";
            if (!root.togetherOn)
                return;
            togetherSave.command = ["sh", "-c", 'printf "%s" "$2" > "$1.tmp" && mv "$1.tmp" "$1"', "sh", root.togetherPath, root.togetherConf];
            togetherSave.running = true;
        }
    }
    readonly property string togetherPath: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/shani-together.conf"
    Process { id: togetherSave; onExited: code => { if (code === 0 && root.togetherOn) togetherProc.running = true; } }
    Process {
        id: togetherProc
        command: ["pipewire", "-c", root.togetherPath]
        stderr: StdioCollector { id: togetherErr }
        onExited: code => { if (root.togetherOn && code !== 0) root.togetherError = togetherErr.text.trim().split("\n").pop() || Tr.t("It stopped"); }
    }
    onTogetherNodeChanged: if (togetherOn && togetherNode) Pipewire.preferredDefaultAudioSink = togetherNode

    // ---- an app muted for a while ---------------------------------------------
    // By the app's name, not its stream: a player opens a new one for each song.
    // Kept in the settings, so a restart of the shell does not leave it silent
    // (WirePlumber remembers the mute). An app that is not playing when the time
    // is up gets its sound back as soon as it plays.
    readonly property var mutedApps: Settings.data.mutedApps || ({})
    property real now: Date.now()
    function mutedLeft(n) {                  // minutes left, rounded up; 0: not timed
        const until = mutedApps[streamName(n)] || 0;
        return until > now ? Math.ceil((until - now) / 60000) : 0;
    }
    function muteFor(n, minutes) {
        const name = streamName(n), m = Object.assign({}, mutedApps);
        if (minutes > 0) m[name] = Date.now() + minutes * 60000; else delete m[name];
        Settings.data.mutedApps = m;
        for (const p of players)
            if (p.audio && streamName(p) === name) p.audio.muted = minutes > 0;
        now = Date.now();
    }
    // the mute button: by hand it is on or off, and any time limit ends
    function toggleAppMute(n) {
        if (!n.audio) return;
        const on = !n.audio.muted;
        if (mutedApps[streamName(n)]) muteFor(n, 0);
        n.audio.muted = on;
    }
    function checkMuted() {
        now = Date.now();
        const m = Object.assign({}, mutedApps);
        let done = false;
        for (const p of players) {
            if (!p.audio || !p.ready) continue;
            const name = streamName(p), until = m[name];
            if (!until) continue;
            if (until > now) { if (!p.audio.muted) p.audio.muted = true; }      // its next song
            else { p.audio.muted = false; done = true; }
        }
        if (!done) return;
        for (const name of Object.keys(m))
            if (m[name] <= now && players.some(p => streamName(p) === name)) delete m[name];
        Settings.data.mutedApps = m;
    }
    Timer {
        // to the end of the nearest one, and once a minute for what the rows say
        readonly property var ends: Object.values(root.mutedApps).filter(t => t > root.now)
        running: ends.length > 0
        interval: Math.max(200, Math.min(60000, Math.min(...ends) - root.now + 50))
        repeat: true
        onTriggered: root.checkMuted()
    }
    // a new stream's name comes a moment after it
    onPlayersChanged: if (Object.keys(mutedApps).length) mutedSoon.restart()
    Timer { id: mutedSoon; interval: 300; onTriggered: root.checkMuted() }
    function useSource(node) {
        Pipewire.preferredDefaultAudioSource = node;
    }

    // ---- where an app plays: a moved stream keeps its own target, not the
    // default's — the graph is the truth (an Active link from the stream)
    // (Quickshell's nodes carry no links: the graph's are Pipewire.linkGroups,
    // one per pair of linked nodes)
    function streamSink(n) {
        if (!n)
            return null;
        const g = Pipewire.linkGroups.values.find(x => x.source === n && x.target && x.target !== n);
        return g ? g.target : null;
    }
    // hand an app to another device: PipeWire's own way - the stream's
    // target.object in the default metadata, which WirePlumber follows (and
    // keeps for that app); by node id, so nothing has to map it to PulseAudio's
    // sink-input numbers (Quickshell's Pipewire is read-only here)
    function moveStream(n, sinkNode) {
        if (!n || !sinkNode)
            return;
        Quickshell.execDetached(["pw-metadata", "-n", "default", String(n.id), "target.object", String(sinkNode.name)]);
    }

    // ---- left/right balance on whatever the default device is. The channel
    // volumes carry it, and the loudness never jumps: the louder side stays at
    // the volume it had, the quieter one loses a share. Centred again, both go
    // back to that volume (once - a device that was never off-centre is left
    // alone); re-applied when the default device changes.
    readonly property int balance: Settings.data.audioBalance
    property int balanceApplied: 0
    // pactl itself changes the volume; ignore that echo, or re-applying loops
    property bool balanceWriting: false
    Timer {
        id: balanceApply
        interval: 120
        onTriggered: {
            const b = root.balance || 0;
            if (!root.sink || !root.ready || b < -100 || b > 100 || (b === 0 && root.balanceApplied === 0))
                return;
            // the louder channel is the volume (an average would sink a little each time)
            const vols = Array.from(root.sink.audio.volumes || []);
            const v = Math.round((vols.length ? Math.max(...vols) : root.volume) * 100);
            const other = Math.round(v * (100 - Math.abs(b)) / 100) + "%";
            pactl.command = ["pactl", "set-sink-volume", "@DEFAULT_SINK@",
                             b > 0 ? other : v + "%",
                             b > 0 ? v + "%" : other];
            pactl.running = true;
            root.balanceWriting = true;
            root.balanceApplied = b;
        }
    }
    Process { id: pactl; onExited: root.balanceWriting = false }
    function setBalance(b) {
        const t = Math.max(-100, Math.min(100, Math.round(b)));
        if (t !== Settings.data.audioBalance)
            Settings.data.audioBalance = t;
    }
    onBalanceChanged: balanceApply.restart()
    // a scalar volume write flattens the channel volumes that carry the balance
    onVolumeChanged: { if (!root.balanceWriting) balanceApply.restart(); }
    // the sound moving to a device that just arrived (headphones plugged in, a
    // Bluetooth headset connected): WirePlumber switches by itself, and the OSD
    // says where it went. A switch made by hand to a device already there is not news.
    signal switchedToNew(string name)
    property var sinkIds: null            // the sinks there were, by id (null until first seen)
    property var arrivedAt: ({})          // sink id -> when it appeared (ms)
    // what PipeWire lists in the shell's first seconds was there before it: not arrivals
    readonly property real startedAt: Date.now()
    Component.onCompleted: sinkIds = sinks.map(n => n.id)
    onSinksChanged: {
        const ids = sinks.map(n => n.id);
        if (sinkIds !== null && Date.now() - startedAt > 5000) {
            const a = Object.assign({}, arrivedAt);
            for (const id of ids)
                if (sinkIds.indexOf(id) < 0)
                    a[id] = Date.now();
            arrivedAt = a;
        }
        sinkIds = ids;
    }
    onSinkChanged: {
        balanceApply.restart();
        if (sink && arrivedAt[sink.id] && Date.now() - arrivedAt[sink.id] < 5000)
            switchedToNew(nodeName(sink));
    }
    function nodeName(n) {
        return n ? (n.description || n.nickname || n.name) : "";
    }
    function streamName(n) {
        const p = n.properties;
        return p["application.name"] || p["media.name"] || n.name;
    }

    // ---- "Fix sound": the sound services started again --------------------------
    // For sound that stopped (a headset gone silent, no output at all): restart
    // WirePlumber and PipeWire. One that does not stop in 25 s is ended and
    // started again. Nothing here needs root; the person's own services only.
    property string repairState: ""       // "" | "working" | "done" | "failed"
    function repair() {
        if (repairState === "working")
            return;
        repairState = "working";
        repairProc.running = true;
    }
    Process {
        id: repairProc
        command: ["sh", "-c", 's="wireplumber.service pipewire.service pipewire-pulse.service"
            timeout 25 systemctl --user restart $s && exit 0
            systemctl --user kill --kill-whom=all --signal=KILL $s 2>/dev/null
            systemctl --user reset-failed $s 2>/dev/null
            timeout 25 systemctl --user start pipewire.service pipewire-pulse.service wireplumber.service']
        onExited: code => {
            root.repairState = code === 0 ? "done" : "failed";
            Quickshell.execDetached(["notify-send", "-a", Tr.t("Sound"), "-i", "audio-speakers",
                code === 0 ? Tr.t("Sound started again") : Tr.t("Sound could not be started again"),
                code === 0 ? "" : Tr.t("Restarting the computer usually brings it back.")]);
        }
    }

    // Binding a node's audio properties requires tracking it.
    PwObjectTracker {
        objects: [root.sink, root.source, root.micNode].filter(x => x).concat(root.players, root.videoSources)
    }
}
