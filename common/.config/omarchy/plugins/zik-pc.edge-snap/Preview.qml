import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Where a window dragged to a screen edge will land: an outline of the spot,
// for as long as letting go would put the window there. Hyprland's
// hypr/edge-snap.lua works the spot out and sends it as an event,
// "edge-snap-preview,<monitor>,<x>,<y>,<width>,<height>" from the monitor's own
// corner, and "edge-snap-preview" alone to take the outline away.
Item {
  id: root

  property string monitorName: ""
  property rect spot

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "custom") return
      var parts = String(event.data).split(",")
      if (parts[0] !== "edge-snap-preview") return

      var numbers = parts.slice(2, 6).map(Number)
      if (numbers.length === 4 && numbers.every(isFinite)) {
        root.spot = Qt.rect(numbers[0], numbers[1], numbers[2], numbers[3])
        root.monitorName = parts[1]
      } else {
        root.monitorName = ""
      }
    }
  }

  Variants {
    model: Quickshell.screens

    // Mapped only while it shows, letting every click through.
    PanelWindow {
      id: preview

      required property var modelData
      readonly property bool shown: root.monitorName === modelData.name

      screen: modelData
      visible: shown
      color: "transparent"
      WlrLayershell.namespace: "omarchy-edge-snap"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      exclusionMode: ExclusionMode.Ignore
      mask: Region {}

      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }

      Rectangle {
        x: root.spot.x
        y: root.spot.y
        width: root.spot.width
        height: root.spot.height
        radius: Style.cornerRadius
        color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.18)
        border.color: Commons.Color.accent
        border.width: Math.max(3, Style.normalBorderWidth)

        opacity: preview.shown ? 1 : 0
        scale: preview.shown ? 1 : 0.97
        Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
      }
    }
  }
}
