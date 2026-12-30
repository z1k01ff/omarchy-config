import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Forecast.js" as Forecast
import "Fishing.js" as Fishing
import "Model.js" as Model

// Up to ten days side by side: the weather on top, a line for each fish below.
Row {
  id: strip

  property var days: []
  property var calendar: ({})
  property bool imperial: false
  property var catalog: null
  property color foreground: Commons.Color.popups.text
  property string fontFamily: Style.font.family
  property string today: ""

  // What the pointer is on: a day, and a fish of it or "" for its weather.
  signal pointed(var day, string fish)
  signal unpointed()

  readonly property color muted: Qt.darker(foreground, 1.5)
  readonly property int fishLine: Style.space(19)

  function temperature(celsius) {
    var value = Forecast.shown(celsius, strip.imperial)
    return value === null ? "—" : Commons.I18n.formatNumber(value) + "°"
  }

  function weekday(date) {
    return Qt.locale(Commons.I18n.formatLocale).standaloneDayName(new Date(date + "T12:00:00").getDay(), Locale.ShortFormat).toUpperCase()
  }

  function rainText(day) {
    if (day.rough) return day.chance === null ? "" : Commons.I18n.formatNumber(Math.round(day.chance)) + "%"
    if (day.rain === null) return ""
    if (day.rain < 0.3) return "—"
    return strip.catalog.t("mm").arg(Commons.I18n.formatNumber(day.rain, day.rain < 1 ? 1 : 0))
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: strip.foreground
    font.family: strip.fontFamily
    font.pixelSize: Style.font.body
  }

  Column {
    id: names
    anchors.bottom: parent.bottom
    rightPadding: Style.space(10)

    Repeater {
      model: Fishing.FISH

      Label {
        required property string modelData
        height: strip.fishLine
        verticalAlignment: Text.AlignVCenter
        text: strip.catalog ? strip.catalog.t("fish." + modelData) : ""
        color: strip.muted
        font.pixelSize: Style.font.bodySmall
      }
    }
  }

  Repeater {
    model: strip.days

    Column {
      id: column
      required property var modelData
      readonly property var bites: strip.calendar[modelData.date] || null
      readonly property bool isToday: modelData.date === strip.today
      width: Style.space(66)

      Item {
        width: parent.width
        height: weather.height + Style.space(6)

        HoverHandler {
          onHoveredChanged: hovered ? strip.pointed(column.modelData, "") : strip.unpointed()
        }

        Column {
          id: weather
          width: parent.width
          spacing: Style.space(3)

          Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: strip.weekday(column.modelData.date) + " " + Commons.I18n.formatNumber(parseInt(column.modelData.date.slice(8), 10))
            color: column.isToday ? Commons.Color.accent : strip.muted
            font.pixelSize: Style.font.caption
            font.bold: column.isToday
          }
          Label {
            visible: text !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            text: column.modelData.code !== null ? Model.iconForOpenMeteoCode(column.modelData.code)
              : column.modelData.wttr ? Model.dayIcon(column.modelData.wttr) : ""
            font.pixelSize: Style.font.display
          }
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Style.space(5)
            Label { text: (column.modelData.rough ? "≈" : "") + strip.temperature(column.modelData.maxC) }
            Label { text: strip.temperature(column.modelData.minC); color: strip.muted }
          }
          Label {
            visible: column.modelData.rough
            anchors.horizontalCenter: parent.horizontalCenter
            text: column.modelData.rough ? strip.temperature(column.modelData.lowC) + "…" + strip.temperature(column.modelData.highC) : ""
            color: strip.muted
            font.pixelSize: Style.font.caption
          }
          Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: strip.catalog ? strip.rainText(column.modelData) : ""
            color: strip.muted
            font.pixelSize: Style.font.caption
          }
        }
      }

      Repeater {
        model: Fishing.FISH

        Item {
          id: cell
          required property string modelData
          readonly property var bite: column.bites ? column.bites.fish[modelData] : null
          width: column.width
          height: strip.fishLine

          HoverHandler {
            onHoveredChanged: hovered ? strip.pointed(column.modelData, cell.modelData) : strip.unpointed()
          }

          Label {
            visible: !!cell.bite && cell.bite.banned
            anchors.centerIn: parent
            text: "✕"
            color: Commons.Color.urgent
          }
          BiteBars {
            visible: !!cell.bite && !cell.bite.banned
            anchors.centerIn: parent
            level: cell.bite ? cell.bite.level : 0
            foreground: strip.foreground
            // A guess made from the season alone looks like one.
            opacity: column.modelData.rough ? 0.55 : 1
          }
        }
      }
    }
  }
}
