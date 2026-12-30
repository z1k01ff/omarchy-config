import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// CPU and RAM load plus the number of running Claude Code sessions.
// Left click opens a detail panel (history graphs, per-core load, memory
// breakdown, top processes); right click opens btop.
Panel {
  id: root
  moduleName: "z1k01ff.sysmon"
  ipcTarget: "z1k01ff.sysmon"

  readonly property int historySize: 90          // samples kept for the graphs
  readonly property int sampleMs: 2000

  property int cpu: 0
  property var cores: []                         // per-core load, %
  property var cpuHistory: []
  property var ramHistory: []
  property string load: ""
  property int temp: 0
  property real freqGhz: 0
  property int claude: 0

  property int ram: 0
  property real memTotal: 0                      // all memory values in kB
  property real memUsed: 0
  property real memCache: 0
  property real memFree: 0
  property real swapTotal: 0
  property real swapUsed: 0
  property real zramUsed: 0

  property var topCpu: []                        // [{ name, count, value }]
  property var topMem: []

  // /proc/stat counters from the previous sample; load % is the delta between two.
  property var prevStat: ({})

  readonly property bool hot: cpu >= 85 || ram >= 90
  readonly property color fg: bar ? bar.foreground : Color.foreground
  readonly property color dim: Qt.rgba(fg.r, fg.g, fg.b, 0.55)
  readonly property color track: Qt.rgba(fg.r, fg.g, fg.b, 0.12)
  // The theme's bar.active colour is grey on monochrome themes, so overload
  // warnings use an explicit red that stays readable on the dark bar.
  readonly property color urgentColor: "#de6145"
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  function levelColor(pct) {
    return pct >= 85 ? urgentColor : (pct >= 60 ? Color.accent : fg)
  }

  function gb(kb) { return (kb / 1048576).toFixed(1) }

  function push(list, value) {
    const next = list.concat([value])
    return next.length > historySize ? next.slice(next.length - historySize) : next
  }

  function parse(text) {
    const mem = {}
    const stat = {}
    const nextCores = []

    for (const line of text.split("\n")) {
      if (line.startsWith("cpu")) {
        const parts = line.trim().split(/\s+/)
        const v = parts.slice(1).map(Number)
        const idle = v[3] + v[4]
        const total = v.reduce((a, b) => a + b, 0)
        const prev = root.prevStat[parts[0]]
        stat[parts[0]] = { idle: idle, total: total }
        const pct = prev && total > prev.total
          ? Math.round(100 * (1 - (idle - prev.idle) / (total - prev.total))) : 0
        if (parts[0] === "cpu") root.cpu = pct
        else nextCores.push(pct)
      } else if (line.startsWith("load ")) {
        root.load = line.slice(5).split(" ").slice(0, 3).join("  ")
      } else if (line.startsWith("temp ")) {
        root.temp = Math.round(Number(line.slice(5)) / 1000)
      } else if (line.startsWith("freq ")) {
        root.freqGhz = Number(line.slice(5)) / 1e6 || 0
      } else if (line.startsWith("zram ")) {
        root.zramUsed = Number(line.slice(5)) || 0
      } else if (line.startsWith("claude ")) {
        root.claude = Number(line.slice(7)) || 0
      } else {
        const m = line.match(/^(\w+):\s+(\d+)/)
        if (m) mem[m[1]] = Number(m[2])
      }
    }

    const firstSample = Object.keys(root.prevStat).length === 0
    root.prevStat = stat
    root.cores = nextCores

    if (mem.MemTotal) {
      root.memTotal = mem.MemTotal
      root.memUsed = mem.MemTotal - (mem.MemAvailable || 0)
      root.memFree = mem.MemFree || 0
      root.memCache = Math.max(0, (mem.Cached || 0) + (mem.Buffers || 0) + (mem.SReclaimable || 0) - (mem.Shmem || 0))
      root.swapTotal = mem.SwapTotal || 0
      root.swapUsed = (mem.SwapTotal || 0) - (mem.SwapFree || 0)
      root.ram = Math.round(100 * root.memUsed / mem.MemTotal)
    }

    if (!firstSample) {
      root.cpuHistory = push(root.cpuHistory, root.cpu)
      root.ramHistory = push(root.ramHistory, root.ram)
    }
  }

  function parseTop(text) {
    const cpu = []
    const mem = []
    const ncores = Math.max(1, root.cores.length)
    for (const line of text.split("\n")) {
      const m = line.match(/^(pc|pm) (\S+) (\d+) (.+)$/)
      if (!m) continue
      if (m[1] === "pc") cpu.push({ name: m[4], count: Number(m[3]), value: Number(m[2]) / ncores })
      else mem.push({ name: m[4], count: Number(m[3]), value: Number(m[2]) })
    }
    root.topCpu = cpu
    root.topMem = mem
  }

  Process {
    id: sampleProc
    command: ["sh", "-c",
      "grep '^cpu' /proc/stat;" +
      " grep -E '^(MemTotal|MemAvailable|MemFree|Buffers|Cached|SReclaimable|Shmem|SwapTotal|SwapFree):' /proc/meminfo;" +
      " echo \"load $(cat /proc/loadavg)\";" +
      " for z in /sys/class/thermal/thermal_zone*; do [ \"$(cat $z/type)\" = x86_pkg_temp ] && echo \"temp $(cat $z/temp)\"; done;" +
      " echo \"freq $(cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq 2>/dev/null | awk '{s+=$1;n++} END{if(n) printf \"%d\", s/n}')\";" +
      " echo \"zram $(awk '/zram/{s+=$4} END{print s+0}' /proc/swaps)\";" +
      " echo \"claude $(pgrep -c -x claude)\""]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parse(text)
    }
  }

  // Top consumers grouped by process name. CPU comes from top's second
  // iteration (an instant reading, not ps's lifetime average); memory is
  // summed RSS, so shared pages are counted once per process.
  Process {
    id: topProc
    command: ["sh", "-c",
      "LC_ALL=C top -b -n 2 -d 1 -w 512 | awk '/^top -/{n++} n==2 && $1 ~ /^[0-9]+$/ && $9+0>0 {" +
      " name=$12; for(i=13;i<=NF;i++) name=name\" \"$i; c[name]+=$9; k[name]++ }" +
      " END{for(x in c) printf \"pc %.1f %d %s\\n\", c[x], k[x], x}' | sort -k2 -rn | head -6;" +
      " ps -eo rss=,comm= | awk '{r=$1; $1=\"\"; sub(/^ /,\"\"); a[$0]+=r; c[$0]++}" +
      " END{for(x in a) printf \"pm %d %d %s\\n\", a[x], c[x], x}' | sort -k2 -rn | head -6"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseTop(text)
    }
  }

  Timer {
    interval: root.sampleMs
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!sampleProc.running) sampleProc.running = true
  }

  Timer {
    interval: 2500
    running: root.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: if (!topProc.running) topProc.running = true
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property color barFg: bar ? bar.barForeground : Color.foreground

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: " "                                    // keeps the button visible; barRow paints the content
    labelVisible: false
    fixedWidth: barRow.implicitWidth + scaledHorizontalMargin * 2
    horizontalMargin: 6
    tooltipText: root.opened ? "" : "CPU " + root.cpu + "% · load " + root.load +
      (root.temp > 0 ? " · " + root.temp + "°C" : "") +
      "\nRAM " + root.gb(root.memUsed) + " / " + root.gb(root.memTotal) + " GB" +
      "\nClaude sessions: " + root.claude +
      "\n\nClick: details · Right click: btop"
    onPressed: function(b) {
      if (b === Qt.RightButton) {
        if (root.bar) root.bar.run("omarchy-launch-or-focus-tui btop")
      } else {
        root.toggle()
      }
    }
  }

  component BarText: Text {
    color: root.barFg
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    renderType: Text.NativeRendering
    textFormat: Text.PlainText
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
  }

  // Mini bar chart of the most recent samples, drawn inline in the bar.
  component MiniGraph: Canvas {
    property var values: []
    property int samples: 16
    width: Style.space(26)
    height: Style.space(12)
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    onValuesChanged: requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      const c = root.barFg
      ctx.fillStyle = Qt.rgba(c.r, c.g, c.b, 0.15)
      ctx.fillRect(0, height - 1, width, 1)
      const vals = values.slice(-samples)
      const w = width / samples
      for (let i = 0; i < vals.length; i++) {
        const v = Math.min(100, Math.max(0, vals[i]))
        const h = Math.max(1, Math.round(height * v / 100))
        ctx.fillStyle = v >= 85 ? root.urgentColor : Qt.rgba(c.r, c.g, c.b, 0.45 + 0.55 * v / 100)
        ctx.fillRect((samples - vals.length + i) * w, height - h, Math.max(1, w - 1), h)
      }
    }
  }

  Row {
    id: barRow
    anchors.centerIn: button
    height: button.height
    spacing: Style.space(4)
    BarText { text: "\uf4bc " + root.cpu + "%"; color: root.cpu >= 85 ? root.urgentColor : root.barFg }
    MiniGraph { values: root.cpuHistory }
    Item { width: Style.space(4); height: 1 }
    BarText { text: "\uefc5 " + root.ram + "%"; color: root.ram >= 90 ? root.urgentColor : root.barFg }
    MiniGraph { values: root.ramHistory }
    Item { width: Style.space(4); height: 1 }
    BarText { text: "✳ " + root.claude }
  }

  // ---------- Reusable pieces ----------

  component Caption: Text {
    color: root.dim
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    font.bold: true
    font.letterSpacing: 1.2
    textFormat: Text.PlainText
  }

  component Value: Text {
    color: root.fg
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    textFormat: Text.PlainText
  }

  // Filled line graph of the last `historySize` samples, 0–100 %.
  component Graph: Canvas {
    id: graph
    property var values: []
    property color lineColor: root.fg
    height: Style.space(56)
    onValuesChanged: requestPaint()
    onLineColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onPaint: {
      const ctx = getContext("2d")
      ctx.reset()
      ctx.fillStyle = root.track
      ctx.fillRect(0, 0, width, height)
      ctx.strokeStyle = Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.10)
      ctx.lineWidth = 1
      for (const g of [0.25, 0.5, 0.75]) {
        ctx.beginPath()
        ctx.moveTo(0, Math.round(height * g) + 0.5)
        ctx.lineTo(width, Math.round(height * g) + 0.5)
        ctx.stroke()
      }
      if (values.length < 2) return
      const step = width / (root.historySize - 1)
      const x0 = width - (values.length - 1) * step
      const y = v => height - (Math.min(100, Math.max(0, v)) / 100) * (height - 2) - 1
      ctx.beginPath()
      ctx.moveTo(x0, height)
      for (let i = 0; i < values.length; i++) ctx.lineTo(x0 + i * step, y(values[i]))
      ctx.lineTo(width, height)
      ctx.closePath()
      ctx.fillStyle = Qt.rgba(lineColor.r, lineColor.g, lineColor.b, 0.22)
      ctx.fill()
      ctx.beginPath()
      for (let i = 0; i < values.length; i++) {
        if (i === 0) ctx.moveTo(x0, y(values[0]))
        else ctx.lineTo(x0 + i * step, y(values[i]))
      }
      ctx.strokeStyle = lineColor
      ctx.lineWidth = 1.5
      ctx.stroke()
    }
  }

  component ProcList: Column {
    property var rows: []
    property bool memory: false
    spacing: Style.space(3)
    Repeater {
      model: parent.rows
      delegate: Item {
        required property var modelData
        width: parent ? parent.width : 0
        implicitHeight: procName.implicitHeight
        Value {
          id: procName
          anchors.left: parent.left
          anchors.right: procValue.left
          anchors.rightMargin: Style.space(6)
          elide: Text.ElideRight
          text: modelData.name + (modelData.count > 1 ? "  ×" + modelData.count : "")
        }
        Value {
          id: procValue
          anchors.right: parent.right
          color: root.dim
          text: memory ? root.gb(modelData.value) + " GB" : modelData.value.toFixed(1) + "%"
        }
      }
    }
    Value {
      visible: parent.rows.length === 0
      color: root.dim
      text: "…"
    }
  }

  // ---------- Detail panel ----------

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(420))
    contentHeight: panel.fittedContentHeight(column.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Style.space(10)

        // ----- CPU -----
        Item {
          width: parent.width
          implicitHeight: cpuBig.implicitHeight
          Column {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)
            Caption { text: "CPU · " + root.cores.length + " THREADS" }
            Value {
              color: root.dim
              text: "load " + root.load +
                (root.freqGhz > 0 ? "  ·  " + root.freqGhz.toFixed(2) + " GHz" : "") +
                (root.temp > 0 ? "  ·  " + root.temp + "°C" : "")
            }
          }
          Text {
            id: cpuBig
            anchors.right: parent.right
            text: root.cpu + "%"
            color: root.levelColor(root.cpu)
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
            font.bold: true
          }
        }

        Graph {
          width: parent.width
          values: root.cpuHistory
          lineColor: root.levelColor(root.cpu)
        }

        // Per-core load
        Row {
          id: coreRow
          width: parent.width
          height: Style.space(30)
          spacing: Style.space(3)
          readonly property real barWidth: root.cores.length > 0
            ? (width - spacing * (root.cores.length - 1)) / root.cores.length : 0
          Repeater {
            model: root.cores
            delegate: Rectangle {
              required property var modelData
              width: coreRow.barWidth
              height: coreRow.height
              radius: Style.space(2)
              color: root.track
              Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                radius: parent.radius
                height: Math.max(Style.space(2), parent.height * modelData / 100)
                color: root.levelColor(modelData)
                Behavior on height { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
              }
            }
          }
        }

        PanelSeparator { width: parent.width }

        // ----- Memory -----
        Item {
          width: parent.width
          implicitHeight: ramBig.implicitHeight
          Column {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)
            Caption { text: "MEMORY" }
            Value {
              color: root.dim
              text: root.gb(root.memUsed) + " / " + root.gb(root.memTotal) + " GB used"
            }
          }
          Text {
            id: ramBig
            anchors.right: parent.right
            text: root.ram + "%"
            color: root.levelColor(root.ram)
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
            font.bold: true
          }
        }

        Graph {
          width: parent.width
          values: root.ramHistory
          lineColor: root.levelColor(root.ram)
        }

        // Used / cache / free stacked bar
        Rectangle {
          width: parent.width
          height: Style.space(10)
          radius: height / 2
          color: root.track
          clip: true
          Row {
            anchors.fill: parent
            Rectangle {
              height: parent.height
              width: root.memTotal > 0 ? parent.width * root.memUsed / root.memTotal : 0
              color: root.levelColor(root.ram)
              Behavior on width { NumberAnimation { duration: 300 } }
            }
            Rectangle {
              height: parent.height
              width: root.memTotal > 0 ? parent.width * Math.min(root.memCache, root.memTotal - root.memUsed) / root.memTotal : 0
              color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.35)
              Behavior on width { NumberAnimation { duration: 300 } }
            }
          }
        }

        Grid {
          width: parent.width
          columns: 2
          columnSpacing: Style.space(16)
          rowSpacing: Style.space(3)
          Value { text: "■ used " + root.gb(root.memUsed) + " GB"; color: root.levelColor(root.ram) }
          Value { text: "■ cache " + root.gb(root.memCache) + " GB"; color: root.dim }
          Value { text: "  free " + root.gb(root.memFree) + " GB"; color: root.dim }
          Value {
            text: "  swap " + root.gb(root.swapUsed) + " / " + root.gb(root.swapTotal) + " GB" +
              (root.zramUsed > 0 ? " (zram " + root.gb(root.zramUsed) + ")" : "")
            color: root.swapTotal > 0 && root.swapUsed / root.swapTotal > 0.5 ? root.urgentColor : root.dim
          }
        }

        PanelSeparator { width: parent.width }

        // ----- Top processes -----
        Row {
          width: parent.width
          spacing: Style.space(16)
          readonly property real colWidth: (width - spacing) / 2
          Column {
            width: parent.colWidth
            spacing: Style.space(4)
            Caption { text: "TOP CPU" }
            ProcList { width: parent.width; rows: root.topCpu }
          }
          Column {
            width: parent.colWidth
            spacing: Style.space(4)
            Caption { text: "TOP RAM" }
            ProcList { width: parent.width; rows: root.topMem; memory: true }
          }
        }

        Caption {
          width: parent.width
          horizontalAlignment: Text.AlignRight
          text: "✳ " + root.claude + " CLAUDE  ·  RIGHT CLICK: BTOP"
        }
      }
    }
  }
}
