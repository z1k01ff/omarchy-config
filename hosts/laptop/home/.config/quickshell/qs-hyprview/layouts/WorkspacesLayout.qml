pragma Singleton
import Quickshell
import "."

// Groups windows by workspace: every workspace gets its own framed panel
// (labelled with its number), and the windows inside a panel are arranged
// with SmartGridLayout. Minimized windows (special:minimized) get a panel of
// their own at the end.
Singleton {
    id: root

    readonly property int headerH: 30
    readonly property int pad: 12

    function groupKey(item) {
        return String(item.win.workspaceName) === "special:minimized" ? "min" : String(item.workspaceId)
    }

    function doLayout(windowList, outerWidth, outerHeight) {
        if (windowList.length === 0 || outerWidth <= 0 || outerHeight <= 0) return []

        // Collect groups in workspace order, minimized last.
        var groups = []
        var byKey = {}
        for (var item of windowList) {
            var key = groupKey(item)
            if (!byKey[key]) {
                byKey[key] = {
                    key: key,
                    label: key === "min" ? "Згорнуті" : key,
                    workspaceId: key === "min" ? null : item.workspaceId,
                    order: key === "min" ? 1e9 : item.workspaceId,
                    items: []
                }
                groups.push(byKey[key])
            }
            byKey[key].items.push(item)
        }
        groups.sort(function(a, b) { return a.order - b.order })

        // Pick the panel grid that gives the largest screen-shaped panels.
        var G = groups.length
        var gap = 24
        var aspect = outerWidth / outerHeight
        var bestCols = 1, bestScore = -1
        for (var cols = 1; cols <= G; cols++) {
            var rows = Math.ceil(G / cols)
            var pw = (outerWidth - gap * (cols - 1)) / cols
            var ph = (outerHeight - gap * (rows - 1)) / rows
            var score = Math.min(pw, ph * aspect)
            if (score > bestScore) { bestScore = score; bestCols = cols }
        }
        var bestRows = Math.ceil(G / bestCols)
        var panelW = (outerWidth - gap * (bestCols - 1)) / bestCols
        var panelH = (outerHeight - gap * (bestRows - 1)) / bestRows

        var result = []
        for (var g = 0; g < G; g++) {
            var r = Math.floor(g / bestCols)
            var c = g % bestCols
            // Centre an incomplete last row.
            var inRow = (r === bestRows - 1) ? (G - r * bestCols) : bestCols
            var rowW = inRow * panelW + (inRow - 1) * gap
            var px = (outerWidth - rowW) / 2 + c * (panelW + gap)
            var py = r * (panelH + gap)

            var panel = {
                key: groups[g].key,
                label: groups[g].label,
                workspaceId: groups[g].workspaceId,
                x: px, y: py, width: panelW, height: panelH
            }

            var innerW = panelW - 2 * pad
            var innerH = panelH - headerH - pad
            var placed = SmartGridLayout.doLayout(groups[g].items, innerW, innerH)
            for (var p of placed) {
                p.x += px + pad
                p.y += py + headerH
                p.panel = panel
                result.push(p)
            }
        }
        return result
    }
}
