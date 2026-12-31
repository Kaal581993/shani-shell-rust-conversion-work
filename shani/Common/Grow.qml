// A menu or a popup grows out of what opened it: it starts a little small, held
// at that point, and springs to its size while it fades in. Put it on the card:
//   Glass { transform: Grow { id: grow; shown: menu.visible; origin.x: ...; origin.y: ... }
//           opacity: grow.shade }
// The origin is in the card's own coordinates: where the click or the button is.
// With reduce motion only the (short) fade is left. It closes at once.
import QtQuick
import qs.Common

Scale {
    id: root
    property bool shown: false
    property real from: 0.85
    property real size: 1
    property real shade: 1
    xScale: size
    yScale: size
    onShownChanged: if (shown) play(); else rest()
    Component.onCompleted: if (shown) play()
    function play() {
        Ui.grown++;
        size = Settings.lessMotion ? 1 : from;
        shade = 0;
        if (!Settings.lessMotion) opening.restart();
        fading.restart();
    }
    // closed half way: the next one must not find it small or faint
    function rest() { opening.stop(); fading.stop(); size = 1; shade = 1; }
    readonly property SpringAnimation opening: Springy { target: root; property: "size"; to: 1; settle: 0.3; epsilon: 0.0005; onRunningChanged: Ui.growing += running ? 1 : -1 }
    readonly property NumberAnimation fading: NumberAnimation { target: root; property: "shade"; to: 1; duration: Theme.fade(Theme.dur.small); easing.type: Easing.OutCubic }
    Component.onDestruction: if (opening.running) Ui.growing--
}
