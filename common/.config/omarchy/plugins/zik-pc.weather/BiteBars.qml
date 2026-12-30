import QtQuick
import qs.Commons
import qs.Commons as Commons

// Three steps, filled up to `level`: poor, fair, good. None filled: no bite.
Row {
  id: bars
  property int level: 0
  property color foreground: Commons.Color.popups.text
  spacing: Style.space(3)

  Repeater {
    model: 3
    Rectangle {
      required property int index
      readonly property bool filled: index < bars.level
      width: Style.space(12)
      height: Style.space(7)
      radius: Math.min(Style.cornerRadius, height / 2)
      color: filled ? Commons.Color.accent : bars.foreground
      opacity: filled ? 1 : 0.13
    }
  }
}
