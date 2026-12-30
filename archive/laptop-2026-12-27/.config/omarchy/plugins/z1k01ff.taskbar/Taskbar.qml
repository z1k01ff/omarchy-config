import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Ui

// Windows-style taskbar: one icon per open window on the current workspace
// (set "allWorkspaces": true to list every window). Left click brings the
// window to the front, middle click closes it. The focused window is underlined.
BarWidget {
  id: root
  moduleName: "z1k01ff.taskbar"

  readonly property bool allWorkspaces: setting("allWorkspaces", false) === true
  readonly property int iconSize: Number(setting("iconSize", 18))
  readonly property var windows: {
    const focused = Hyprland.focusedWorkspace
    return Hyprland.toplevels.values.filter(function(t) {
      if (!t.workspace || t.workspace.id < 1) return false
      return root.allWorkspaces || (focused && t.workspace.id === focused.id)
    })
  }

  function appId(t) {
    return (t.wayland && t.wayland.appId) || (t.lastIpcObject && t.lastIpcObject.class) || ""
  }

  function iconFor(t) {
    const id = appId(t)
    const entry = id ? DesktopEntries.heuristicLookup(id) : null
    const name = (entry && entry.icon) || id.toLowerCase()
    return Quickshell.iconPath(name, true) || Quickshell.iconPath("application-x-executable", true)
  }

  visible: windows.length > 0 && !vertical
  implicitWidth: visible ? row.implicitWidth + Style.space(8) : 0
  implicitHeight: barSize

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.space(2)

    Repeater {
      model: root.windows

      // WidgetButton registers itself with the bar as a click target; the bar
      // only passes clicks through to registered items.
      WidgetButton {
        id: button
        required property var modelData
        readonly property bool active: modelData.activated
        bar: root.bar
        hasVisualContent: true
        fixedWidth: root.iconSize + Style.space(10)
        tooltipText: modelData.title || root.appId(modelData)

        onPressed: function(mouseButton) {
          const a = String(button.modelData.address)
          const sel = "address:" + (a.indexOf("0x") === 0 ? a : "0x" + a)
          const lua = mouseButton === Qt.MiddleButton
            ? "hl.dispatch(hl.dsp.window.close({ window = '" + sel + "' }))"
            : "hl.dispatch(hl.dsp.window.alter_zorder({ mode = 'top', window = '" + sel + "' })); hl.dispatch(hl.dsp.focus({ window = '" + sel + "' }))"
          Quickshell.execDetached(["hyprctl", "eval", lua])
        }

        Rectangle {
          anchors.fill: parent
          anchors.topMargin: 2
          anchors.bottomMargin: 2
          radius: 4
          color: root.bar ? root.bar.barForeground : Color.foreground
          opacity: button.tooltipHovered ? 0.15 : (button.active ? 0.08 : 0)
        }

        Image {
          anchors.centerIn: parent
          width: root.iconSize
          height: root.iconSize
          sourceSize.width: root.iconSize * 2
          sourceSize.height: root.iconSize * 2
          source: root.iconFor(button.modelData)
          smooth: true
          opacity: button.active ? 1 : 0.7
        }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: 2
          width: button.active ? root.iconSize : 4
          height: 2
          radius: 1
          color: root.bar ? root.bar.barForeground : Color.foreground
          opacity: button.active ? 1 : 0.5
          Behavior on width { NumberAnimation { duration: 150 } }
        }
      }
    }
  }
}
