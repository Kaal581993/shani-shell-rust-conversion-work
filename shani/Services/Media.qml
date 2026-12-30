pragma Singleton
// The media player the bar, sidebar, lock screen, Ring and desktop widget all
// follow: the one picked by hand on the media card (remembered by name, after
// noctalia's preferred player), else the one playing, else the first.
import Quickshell
import Quickshell.Services.Mpris
import QtQuick
import qs.Common

Singleton {
    id: root
    readonly property var players: Mpris.players.values
    readonly property var preferred: Settings.loaded && Settings.data.preferredPlayer
        ? players.find(p => p.identity === Settings.data.preferredPlayer) || null : null
    readonly property var current: preferred || players.find(p => p.isPlaying) || players[0] || null
    // one player at a time: a player that starts playing pauses the others,
    // as a phone does (a video starting stops the music under it)
    property int pausedForOthers: 0        // how many it paused (the tests read it)
    Instantiator {
        model: Mpris.players
        delegate: Connections {
            required property var modelData
            target: modelData
            function onIsPlayingChanged() {
                if (!modelData.isPlaying || !Settings.loaded || Settings.data.onePlayer === false)
                    return;
                for (const p of root.players)
                    if (p !== modelData && p.isPlaying && p.canPause) {
                        p.pause();
                        root.pausedForOthers++;
                    }
            }
        }
    }
    // the next one along, chosen as the one to follow
    function cycle() {
        if (players.length < 2)
            return;
        const next = players[(players.indexOf(current) + 1) % players.length];
        Settings.data.preferredPlayer = next.identity;
    }
}
