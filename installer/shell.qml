import QtQuick
import Quickshell
import Quickshell.Io

// The installer, dressed as a keygen from the early 2000s. Every button runs
// ./sync through installer/run; the window only shows what it says.
ShellRoot {
  id: root

  readonly property string here: Qt.resolvedUrl(".").toString().replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property bool uk: /^uk/.test(Quickshell.env("LANG") || "")
  function say(english, ukrainian) { return uk ? ukrainian : english }

  readonly property color phosphor: "#3dff6e"
  readonly property color amber: "#ffd23f"
  readonly property color magenta: "#ff3df0"
  readonly property color cyan: "#35e6ff"
  readonly property color bad: "#ff4d4d"
  readonly property string mono: "monospace"

  property var info: ({ host: "", installed: "0", backups: "0", commit: "", missing: "" })
  property bool known: false
  property bool busy: false
  property string asking: ""
  property int lastCode: -1
  property bool music: false
  property real clock: 0
  readonly property bool installed: info.installed === "1"
  readonly property bool source: info.host === "pc"
  // The "serial": the commit this copy is at.
  readonly property string serial: info.commit === "" ? "----" : (info.commit.slice(0, 20).toUpperCase().match(/.{4}/g) || []).join("-")

  readonly property string status: busy ? say("WORKING...", "ПРАЦЮЮ...")
    : lastCode === 0 ? say("DONE", "ГОТОВО")
    : lastCode > 0 ? say("STOPPED, SEE THE LOG", "ЗУПИНЕНО, ДИВИСЬ ЖУРНАЛ")
    : installed ? say("INSTALLED", "ВСТАНОВЛЕНО") : say("NOT INSTALLED", "НЕ ВСТАНОВЛЕНО")

  function start(action) {
    if (busy) return
    // Anything that takes settings away asks a second click first.
    if ((action === "uninstall" || action === "rollback") && asking !== action) { asking = action; askTimer.restart(); return }
    asking = ""
    var name = nameInput.text.trim()
    if (action === "install" && !/^[a-z0-9][a-z0-9-]*$/.test(name)) {
      log.clear(); tell(say("Name this computer first: a-z, 0-9 and a dash.", "Спершу назви комп'ютер: a-z, 0-9 і дефіс."))
      nameInput.forceActiveFocus()
      return
    }
    log.clear(); lastCode = -1; busy = true
    worker.command = action === "install" ? [here + "/run", action, name] : [here + "/run", action]
    worker.running = true
  }

  function tell(line) {
    log.append({ line: String(line).slice(0, 300) })
    if (log.count > 500) log.remove(0)
    Qt.callLater(function() { logView.positionViewAtEnd() })
  }

  ListModel { id: log }
  Timer { id: askTimer; interval: 4000; onTriggered: root.asking = "" }

  Process {
    id: statusProc
    command: [root.here + "/../sync", "status"]
    running: true
    stdout: StdioCollector {
      onStreamFinished: {
        var next = { host: "", installed: "0", backups: "0", commit: "", missing: "" }
        String(text).split("\n").forEach(function(line) {
          var at = line.indexOf("=")
          if (at > 0) next[line.slice(0, at)] = line.slice(at + 1)
        })
        root.info = next
        if (!root.known && next.host !== "") nameInput.text = next.host
        root.known = true
      }
    }
  }

  Process {
    id: worker
    stdout: SplitParser {
      onRead: function(line) {
        if (line.indexOf("::exit ") === 0) root.lastCode = parseInt(line.slice(7), 10) || 0
        else root.tell(line)
      }
    }
    onExited: { root.busy = false; if (root.lastCode < 0) root.lastCode = 1; statusProc.running = true }
  }

  // The tune plays only when asked for.
  Process {
    id: player
    command: ["pw-play", "--volume", "0.4", root.here + "/tune.ogg"]
    running: root.music
    onExited: if (root.music) Qt.callLater(function() { player.running = Qt.binding(function() { return root.music }) })
  }

  Component.onCompleted: {
    tell(say("Welcome. Every file is backed up before it is replaced.", "Вітаю. Кожен файл копіюється, перш ніж його замінити."))
    tell(say("ROLL BACK undoes the last change, UNINSTALL returns everything as it was.", "ВІДКОТИТИ скасовує останню зміну, ВИДАЛИТИ повертає все як було."))
  }

  component Txt: Text {
    textFormat: Text.PlainText
    color: root.phosphor
    font.family: root.mono
    font.pixelSize: 13
  }

  component Sunken: Rectangle {
    color: "#04070d"
    border.width: 1
    border.color: "#1f5a3a"
  }

  component Key: Rectangle {
    id: key
    property string label: ""
    property color tint: root.phosphor
    property bool live: true
    signal pressed()
    readonly property bool down: mouse.pressed && live
    width: 126; height: 34
    color: down ? "#0b1420" : mouse.containsMouse && live ? "#1c2c44" : "#131f33"
    opacity: live ? 1 : 0.35
    activeFocusOnTab: live
    Keys.onReturnPressed: if (live) pressed()
    Keys.onSpacePressed: if (live) pressed()
    // The two-tone edge of an old button, flipped while it is held.
    Rectangle { width: parent.width; height: 2; color: key.down ? "#05080e" : "#4a6a9a" }
    Rectangle { width: 2; height: parent.height; color: key.down ? "#05080e" : "#4a6a9a" }
    Rectangle { width: parent.width; height: 2; anchors.bottom: parent.bottom; color: key.down ? "#4a6a9a" : "#05080e" }
    Rectangle { width: 2; height: parent.height; anchors.right: parent.right; color: key.down ? "#4a6a9a" : "#05080e" }
    Rectangle { anchors.fill: parent; anchors.margins: 4; color: "transparent"; border.width: key.activeFocus ? 1 : 0; border.color: key.tint }
    Txt { anchors.centerIn: parent; anchors.verticalCenterOffset: key.down ? 1 : 0; text: key.label; color: key.tint; font.bold: true }
    MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true; cursorShape: key.live ? Qt.PointingHandCursor : Qt.ArrowCursor; onClicked: if (key.live) key.pressed() }
  }

  FloatingWindow {
    id: window
    title: "omarchy-config keygen"
    implicitWidth: 700
    implicitHeight: 532
    // One fixed size, so Hyprland floats the window instead of tiling it.
    minimumSize: Qt.size(700, 532)
    maximumSize: Qt.size(700, 532)
    color: "#070b14"
    onClosed: Qt.quit()

    Item {
      id: face
      objectName: "face"
      anchors.fill: parent
      focus: true
      Keys.onEscapePressed: Qt.quit()

      Rectangle { anchors.fill: parent; color: "#070b14" }

      // Stars flying past.
      Canvas {
        id: stars
        anchors.fill: parent
        property var field: Array.from({ length: 110 }, function() { return [Math.random() * 700, Math.random() * 532, 0.3 + Math.random() * 1.9] })
        onPaint: {
          var c = getContext("2d")
          c.clearRect(0, 0, width, height)
          for (var i = 0; i < field.length; i++) {
            var s = field[i]
            s[0] -= s[2]
            if (s[0] < 0) { s[0] = width; s[1] = Math.random() * height }
            c.fillStyle = Qt.rgba(0.55, 0.75, 1, s[2] / 3)
            c.fillRect(s[0], s[1], s[2] > 1.5 ? 2 : 1, s[2] > 1.5 ? 2 : 1)
          }
        }
      }

      Timer {
        interval: 33; repeat: true; running: window.visible
        onTriggered: { root.clock += 0.033; stars.requestPaint(); scroller.requestPaint() }
      }

      Column {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 12

        // The logo, a color wave running through its lines.
        Column {
          anchors.horizontalCenter: parent.horizontalCenter
          Repeater {
            model: [
              " ██████  ███    ███  █████  ██████   ██████ ██   ██ ██    ██",
              "██    ██ ████  ████ ██   ██ ██   ██ ██      ██   ██  ██  ██ ",
              "██    ██ ██ ████ ██ ███████ ██████  ██      ███████   ████  ",
              "██    ██ ██  ██  ██ ██   ██ ██   ██ ██      ██   ██    ██   ",
              " ██████  ██      ██ ██   ██ ██   ██  ██████ ██   ██    ██   "]
            Txt {
              required property string modelData
              required property int index
              text: modelData
              lineHeight: 0.86
              color: Qt.hsva((root.clock * 0.09 + index * 0.05) % 1, 0.65, 1, 1)
            }
          }
          Txt {
            anchors.horizontalCenter: parent.horizontalCenter
            topPadding: 6
            text: "c o n f i g   k e y g e n   *   z 1 k 0 1 f f   *   2 0 2 6"
            color: root.magenta
            font.pixelSize: 11
          }
        }

        Grid {
          anchors.horizontalCenter: parent.horizontalCenter
          columns: 2
          columnSpacing: 12
          rowSpacing: 8
          verticalItemAlignment: Grid.AlignVCenter

          Txt { text: root.say("COMPUTER", "КОМП'ЮТЕР"); color: root.cyan }
          Sunken {
            width: 470; height: 28
            border.color: nameInput.activeFocus ? root.phosphor : "#1f5a3a"
            TextInput {
              id: nameInput
              anchors.fill: parent; anchors.leftMargin: 9; anchors.rightMargin: 9
              verticalAlignment: TextInput.AlignVCenter
              color: root.phosphor; selectionColor: root.magenta
              font.family: root.mono; font.pixelSize: 14
              maximumLength: 30
              // A computer the repository knows keeps its name.
              readOnly: root.busy || root.info.host !== ""
              activeFocusOnTab: true
              Txt { visible: nameInput.text === "" && !nameInput.activeFocus; anchors.verticalCenter: parent.verticalCenter; text: root.say("name it: office, thinkpad...", "назви його: office, thinkpad..."); opacity: 0.45 }
            }
          }
          Txt { text: root.say("SERIAL", "СЕРІЙНИЙ №"); color: root.cyan }
          Sunken {
            width: 470; height: 28
            Txt { anchors.verticalCenter: parent.verticalCenter; x: 9; text: root.serial; color: root.amber; font.pixelSize: 14 }
          }
          Txt { text: root.say("STATUS", "СТАН"); color: root.cyan }
          Txt {
            text: root.status + (root.busy && Math.floor(root.clock * 3) % 2 ? " █" : "")
            color: root.lastCode > 0 && !root.busy ? root.bad : root.phosphor
            font.bold: true
          }
        }

        Sunken {
          width: parent.width; height: 164
          ListView {
            id: logView
            anchors.fill: parent; anchors.margins: 9
            clip: true
            model: log
            delegate: Txt {
              required property string line
              width: logView.width
              wrapMode: Text.Wrap
              text: "> " + line
              font.pixelSize: 12
            }
          }
        }

        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 8
          Key { label: root.say("INSTALL", "ВСТАНОВИТИ"); live: root.known && !root.busy && !root.source; onPressed: root.start("install") }
          Key { label: root.say("UPDATE", "ОНОВИТИ"); tint: root.cyan; live: root.installed && !root.busy && !root.source; onPressed: root.start("update") }
          Key {
            label: root.asking === "rollback" ? root.say("SURE?", "ТОЧНО?") : root.say("ROLL BACK", "ВІДКОТИТИ")
            tint: root.amber; live: Number(root.info.backups) > 0 && !root.busy; onPressed: root.start("rollback")
          }
          Key {
            label: root.asking === "uninstall" ? root.say("SURE?", "ТОЧНО?") : root.say("UNINSTALL", "ВИДАЛИТИ")
            tint: root.bad; live: Number(root.info.backups) > 0 && !root.busy; onPressed: root.start("uninstall")
          }
          Key { width: 34; label: "♪"; tint: root.music ? root.phosphor : "#7f8fa9"; onPressed: root.music = !root.music }
          Key { width: 76; label: root.say("EXIT", "ВИХІД"); tint: "#c9d4e8"; onPressed: Qt.quit() }
        }

        // The greetings, riding a sine wave.
        Canvas {
          id: scroller
          width: parent.width; height: 44
          readonly property string words: root.say(
            "*** MY OMARCHY DESKTOP *** NO CRACKS, NO SERIALS: EVERYTHING HERE IS FREE AND OPEN *** EVERY FILE IS BACKED UP FIRST *** WEATHER AND FISHING, SYSTEM LOAD, DOCK, EDGE SNAP *** GREETINGS TO OMARCHY, HYPRLAND, QUICKSHELL AND EVERYONE WHO STILL REMEMBERS THE TUNE ***",
            "*** МІЙ РОБОЧИЙ СТІЛ OMARCHY *** БЕЗ КРЕКІВ І СЕРІЙНИКІВ: ТУТ УСЕ ВІЛЬНЕ Й ВІДКРИТЕ *** КОЖЕН ФАЙЛ СПЕРШУ КОПІЮЄТЬСЯ *** ПОГОДА Й КЛЬОВ, МОНІТОР, ДОК, ПРИЛИПАННЯ ВІКОН *** ПРИВІТ OMARCHY, HYPRLAND, QUICKSHELL І ВСІМ, ХТО ПАМ'ЯТАЄ ЦЮ МУЗИКУ ***")
          onPaint: {
            var c = getContext("2d"), step = 11, start = width - (root.clock * 75) % (width + words.length * step)
            c.clearRect(0, 0, width, height)
            c.font = "bold 16px monospace"
            for (var i = 0; i < words.length; i++) {
              var x = start + i * step
              if (x < -step || x > width) continue
              c.fillStyle = Qt.hsva((x / width * 0.5 + root.clock * 0.05) % 1, 0.6, 1, 1)
              c.fillText(words[i], x, 26 + Math.sin(x / 42 + root.clock * 3) * 9)
            }
          }
        }
      }

      // Scan lines of an old monitor.
      Column {
        anchors.fill: parent
        opacity: 0.16
        spacing: 2
        Repeater { model: 177; Rectangle { width: 700; height: 1; color: "black" } }
      }
      Rectangle { anchors.fill: parent; color: "transparent"; border.width: 2; border.color: "#2a4a7a" }
    }
  }
}
