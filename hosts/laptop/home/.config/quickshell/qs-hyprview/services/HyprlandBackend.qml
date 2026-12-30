import QtQuick
import Quickshell.Hyprland

// Hyprland backend for WindowSource.
//
// Window geometry, class and workspace all come from the Hyprland IPC client
// object (lastIpcObject), which is the only place that carries them.

QtObject {
    id: backend

    signal thumbsInvalidated()

    property bool active: false

    // Hyprland dims behind the overlay itself, through the dim_around
    // layerrule documented in the README.
    readonly property bool dimsOverlay: false

    // True while a special workspace is on screen. Focusing a window that is
    // not on it has to toggle it away first, or the window stays hidden.
    property bool specialActive: false

    readonly property var rawToplevels: Hyprland.toplevels.values

    readonly property string activeKey: {
        var address = Hyprland.activeToplevel?.lastIpcObject?.address
        return address ? String(address) : ""
    }

    // Bumped shortly after every refreshToplevels() (which is async), so the
    // window list re-reads lastIpcObject (workspace, position) instead of
    // showing stale data, e.g. a restored window still listed as minimized.
    property int rev: 0
    property Timer revTimer: Timer {
        interval: 120
        onTriggered: backend.rev++
    }

    readonly property var windows: {
        backend.rev
        var out = []

        for (var toplevel of (rawToplevels || [])) {
            var client = toplevel && toplevel.lastIpcObject ? toplevel.lastIpcObject : {}
            var workspace = client.workspace ?? null
            var workspaceId = (workspace && workspace.id !== undefined) ? workspace.id : undefined

            // A window without a workspace is not mapped anywhere yet
            if (workspaceId === undefined || workspaceId === null) continue

            var size = client.size ?? [0, 0]
            var at = client.at ?? [-1000, -1000]

            out.push({
                key: String(toplevel.address),
                title: toplevel.title || client.title || "",
                appId: toplevel.appId || client.initialClass || "",
                className: client["class"] || "",
                x: at[0],
                y: at[1],
                width: size[0],
                height: size[1],
                workspaceId: workspaceId,
                workspaceOrder: workspaceId,
                workspaceName: (workspace && workspace.name) ? workspace.name : String(workspaceId),
                handle: toplevel.wayland,
                // Windows parked above the viewport (hidden special workspaces)
                onscreen: (at[1] + size[1]) > 0,
                toplevel: toplevel
            })
        }

        return out
    }

    function refresh() {
        Hyprland.refreshToplevels()
        revTimer.restart()
    }

    function activateWindow(win) {
        // Minimized windows live on special:minimized; bring them back to the
        // workspace you are looking at.
        if (String(win.workspaceName) === "special:minimized") {
            Hyprland.dispatch("hl.dsp.window.move({ window = 'address:0x" + win.key + "', workspace = tostring(hl.get_active_workspace().id), follow = true })")
            Hyprland.dispatch("hl.dsp.focus({ window = 'address:0x" + win.key + "' })")
            Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = 'top' })")
            return
        }

        var targetIsSpecial = win.workspaceId < 0 || String(win.workspaceName).startsWith("special")
        if (backend.specialActive && !targetIsSpecial) {
            Hyprland.dispatch("hl.dsp.workspace.toggle_special((string.gsub((hl.get_active_special_workspace() or { name = \"special:\" }).name, \"^special:\", \"\")))")
        }

        Hyprland.dispatch("hl.dsp.focus({ window = 'address:0x" + win.key + "' })")
        Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = 'top' })")
    }

    function closeWindow(win) {
        Hyprland.dispatch("hl.dsp.window.close({ window = 'address:0x" + win.key + "' })")
    }

    function moveCursorTo(win) {
        var cx = win.x + (win.width / 2)
        var cy = win.y + (win.height / 2)
        Hyprland.dispatch("hl.dsp.cursor.move({ x = " + Math.round(cx) + ", y = " + Math.round(cy) + " })")
    }

    readonly property Connections events: Connections {
        target: Hyprland

        function onRawEvent(ev) {
            if (!backend.active && ev.name !== "activespecial") return

            switch (ev.name) {
                case "openwindow":
                case "closewindow":
                case "changefloatingmode":
                case "movewindow":
                Hyprland.refreshToplevels()
                revTimer.restart()
                backend.thumbsInvalidated()
                return

                case "activespecial":
                var namePart = String(ev.data).split(",")[0]
                backend.specialActive = (namePart.length > 0)
                return

                default:
                return
            }
        }
    }
}
