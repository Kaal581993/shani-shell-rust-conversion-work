// A header's buttons: one row, or as many rows as it takes when `room` (the
// width there is) is too narrow for them. A RowLayout ran past its card's edge
// on a phone. The columns come from the buttons' own widths, never from this
// grid's, so the layout cannot feed back into itself.
//
//   ActionGrid { room: card.compact ? card.width : 0; Button … Button … }
import QtQuick
import QtQuick.Layouts
import qs.Common

GridLayout {
    id: grid
    property real room: 0                  // 0: always one row
    columnSpacing: Theme.space(2)
    rowSpacing: Theme.space(1)
    columns: {
        const all = Math.max(1, grid.children.length);
        if (grid.room <= 0) return all;
        const widths = Array.from(grid.children).filter(c => c.visible && c.implicitWidth > 0).map(c => c.implicitWidth);
        for (let n = widths.length; n > 1; n--) {
            const cols = Array(n).fill(0);
            widths.forEach((w, i) => { cols[i % n] = Math.max(cols[i % n], w); });
            if (cols.reduce((a, b) => a + b, 0) + (n - 1) * grid.columnSpacing <= grid.room) return n === widths.length ? all : n;
        }
        return widths.length > 1 ? 1 : all;
    }
}
