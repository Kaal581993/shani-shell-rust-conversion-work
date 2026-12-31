// A spring, said in two plain numbers instead of the engine's own: `settle`,
// the seconds it takes to get there, and `bounce`, 0 for none (the default) up
// to 1. Bounce is for something a finger threw or let go of; what a click opens
// just arrives. A spring starts from where the thing is, so it can be caught
// and turned round half way.
//   Behavior on x { enabled: !finger.pressed; Springy { bounce: 0.2 } }
// It follows Settings > Windows > Speed, and lands at once with reduce motion.
import QtQuick
import qs.Common

SpringAnimation {
    id: root
    property real settle: 0.35
    property real bounce: 0
    readonly property var numbers: Theme.spring(settle, bounce)
    spring: numbers.spring
    damping: numbers.damping
    epsilon: 0.25          // pixels; a scale or a fade needs a finer one
}
