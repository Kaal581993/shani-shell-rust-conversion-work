// A ListModel of keys kept in step with a list, in place: a key that went is
// removed, a new one is inserted where it belongs, one that moved is moved -
// and a key that stays keeps its row, so a Repeater or ListView keeps its
// delegate. A JS array as a model is replaced whole on every change: each
// delegate is made again (a popup replayed its slide-in whenever another
// arrived). Delegates take `required property string k` and look their data
// up by it.
import QtQuick

ListModel {
    id: root
    property var keys: []
    onKeysChanged: sync()
    Component.onCompleted: sync()
    function sync() {
        const want = [], seen = {};
        for (const k of (keys || [])) {
            const s = String(k);
            if (!seen[s]) { seen[s] = true; want.push(s); }
        }
        for (let i = count - 1; i >= 0; i--)
            if (!seen[get(i).k]) remove(i);
        for (let i = 0; i < want.length; i++) {
            if (i < count && get(i).k === want[i]) continue;
            let at = -1;
            for (let j = i + 1; j < count; j++)
                if (get(j).k === want[i]) { at = j; break; }
            if (at >= 0) move(at, i, 1);
            else insert(i, { k: want[i] });
        }
    }
}
