import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// SysMem popup: RAM and VRAM gauges (used/free/total + %), swap/zram, top
// processes by RSS and a 60-second RAM% sparkline. The bar widget owns
// sampling and history; this panel only renders that state.
Panel {
  id: root
  moduleName: "vm.sysmem"
  ipcTarget: "vm.sysmem"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property bool hasHost: hostWidget !== null && hostWidget !== undefined
  readonly property bool loaded: hasHost ? hostWidget.loaded === true : false
  readonly property real ramUsedMb: hasHost ? Number(hostWidget.ramUsedMb) || 0 : 0
  readonly property real ramTotalMb: hasHost ? Number(hostWidget.ramTotalMb) || 1 : 1
  readonly property real vramUsedMb: hasHost ? Number(hostWidget.vramUsedMb) || 0 : 0
  readonly property real vramTotalMb: hasHost ? Number(hostWidget.vramTotalMb) || 1 : 1
  readonly property bool vramAvailable: hasHost ? hostWidget.vramAvailable === true : false
  readonly property real ramPct: hasHost ? Number(hostWidget.ramPct) || 0 : 0
  readonly property real vramPct: hasHost ? Number(hostWidget.vramPct) || 0 : 0
  readonly property bool activeIsVram: hasHost ? hostWidget.activeIsVram === true : false
  readonly property real activePct: hasHost ? Number(hostWidget.activePct) || 0 : 0
  readonly property bool critical: hasHost ? hostWidget.critical === true : false
  readonly property real pulse: hasHost ? Number(hostWidget.pulse) || 0 : 0
  readonly property string activeIcon: hasHost ? String(hostWidget.activeIcon || "") : ""
  readonly property string ramIcon: hasHost ? String(hostWidget.ramIcon || "") : ""
  readonly property string vramIcon: hasHost ? String(hostWidget.vramIcon || "") : ""
  readonly property var swaps: hasHost && Array.isArray(hostWidget.swaps) ? hostWidget.swaps : []
  readonly property var topProcs: hasHost && Array.isArray(hostWidget.topProcs) ? hostWidget.topProcs : []
  readonly property var ramHistory: hasHost && Array.isArray(hostWidget.ramHistory) ? hostWidget.ramHistory : []
  readonly property string lastError: hasHost ? String(hostWidget.lastError || "") : ""

  readonly property color foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color accentColor: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color faint: Qt.darker(foreground, 1.8)
  readonly property color green: "#3fb950"
  readonly property color yellow: "#e5c07b"
  readonly property color red: "#f7768e"

  readonly property real historyMin: {
    var h = root.ramHistory
    if (!h || h.length === 0) return 0
    var m = 100
    for (var i = 0; i < h.length; i++) {
      var v = Number(h[i].v) || 0
      if (v < m) m = v
    }
    return m
  }
  readonly property real historyMax: {
    var h = root.ramHistory
    if (!h || h.length === 0) return 0
    var m = 0
    for (var i = 0; i < h.length; i++) {
      var v = Number(h[i].v) || 0
      if (v > m) m = v
    }
    return m
  }
  readonly property real maxProcRss: {
    var p = root.topProcs
    var m = 1
    for (var i = 0; i < (p ? p.length : 0); i++) {
      var v = Number(p[i].rss_mb) || 0
      if (v > m) m = v
    }
    return m
  }

  readonly property string heroMeta: {
    if (!root.loaded) return "READING…"
    var parts = ["RAM " + Math.round(root.ramPct) + "%"]
    if (root.vramAvailable) parts.push("VRAM " + Math.round(root.vramPct) + "%")
    return (root.critical ? "HIGH PRESSURE · " : "") + parts.join(" · ")
  }

  readonly property real pulseOpacity: root.critical && !Style.reduceMotion ? (0.55 + 0.45 * root.pulse) : 1.0

  function levelColor(pct) {
    if (pct >= 90) return root.red
    if (pct >= 70) return root.yellow
    return root.green
  }

  function fmtGb(mb) {
    return (Number(mb) / 1024).toFixed(1) + "G"
  }

  function fmtSize(mb) {
    var n = Math.max(0, Number(mb) || 0)
    if (n >= 1024) return (n / 1024).toFixed(1) + "G"
    if (n >= 10) return Math.round(n) + "M"
    return n.toFixed(1) + "M"
  }

  function rgba(c, a) {
    var col = Qt.color(c)
    return "rgba(" + Math.round(col.r * 255) + "," + Math.round(col.g * 255) + "," + Math.round(col.b * 255) + "," + a + ")"
  }

  function open() {
    if (root.hostWidget && typeof root.hostWidget.refresh === "function") root.hostWidget.refresh()
    root.controller.show()
    Qt.callLater(function() { if (spark) spark.requestPaint() })
  }

  function close() {
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  onOpenedChanged: {
    if (root.opened) Qt.callLater(function() { if (spark) spark.requestPaint() })
  }

  function paintSpark(canvas) {
    var ctx = canvas.getContext("2d")
    ctx.reset()
    var w = canvas.width
    var h = canvas.height
    if (w <= 0 || h <= 0) return
    var padX = 2
    var padTop = 4
    var padBottom = 4
    var plotW = w - padX * 2
    var plotH = h - padTop - padBottom
    var baseY = padTop + plotH

    ctx.lineWidth = 1
    ctx.strokeStyle = rgba(root.foreground, 0.12)
    ctx.beginPath()
    ctx.moveTo(padX, baseY + 0.5)
    ctx.lineTo(padX + plotW, baseY + 0.5)
    ctx.stroke()

    ctx.strokeStyle = rgba(root.foreground, 0.05)
    ctx.beginPath()
    ctx.moveTo(padX, padTop + plotH / 2 + 0.5)
    ctx.lineTo(padX + plotW, padTop + plotH / 2 + 0.5)
    ctx.stroke()

    var hist = root.ramHistory
    if (!Array.isArray(hist) || hist.length === 0) return
    var now = Date.now()
    var startT = now - 60000
    var pts = []
    var lo = 100
    var hi = 0
    for (var i = 0; i < hist.length; i++) {
      var s = hist[i]
      if (s.t < startT) continue
      var v = Math.max(0, Math.min(100, Number(s.v) || 0))
      pts.push({ t: s.t, v: v })
      if (v < lo) lo = v
      if (v > hi) hi = v
    }
    if (pts.length === 0) return

    var span = Math.max(hi - lo, 6)
    var yLo = Math.max(0, lo - span * 0.25)
    var yHi = Math.min(100, hi + span * 0.25)
    if (yHi - yLo < 1) yHi = yLo + 1

    function px(t) { return padX + Math.max(0, Math.min(1, (t - startT) / 60000)) * plotW }
    function py(val) { return padTop + plotH - Math.max(0, Math.min(1, (val - yLo) / (yHi - yLo))) * plotH }

    var stroke = root.levelColor(root.ramPct)
    ctx.strokeStyle = rgba(root.foreground, 0.10)
    var marks = [70, 90]
    for (var m = 0; m < marks.length; m++) {
      if (marks[m] >= yLo && marks[m] <= yHi) {
        ctx.beginPath()
        ctx.moveTo(padX, py(marks[m]))
        ctx.lineTo(padX + plotW, py(marks[m]))
        ctx.stroke()
      }
    }

    ctx.beginPath()
    ctx.moveTo(px(pts[0].t), py(pts[0].v))
    for (var j = 1; j < pts.length; j++) ctx.lineTo(px(pts[j].t), py(pts[j].v))
    ctx.strokeStyle = stroke
    ctx.lineWidth = 1.6
    ctx.lineJoin = "round"
    ctx.lineCap = "round"
    ctx.stroke()

    if (pts.length > 1) {
      ctx.lineTo(px(pts[pts.length - 1].t), baseY)
      ctx.lineTo(px(pts[0].t), baseY)
      ctx.closePath()
      var grad = ctx.createLinearGradient(0, padTop, 0, baseY)
      grad.addColorStop(0, rgba(stroke, 0.30))
      grad.addColorStop(1, rgba(stroke, 0.02))
      ctx.fillStyle = grad
      ctx.fill()
    }

    var last = pts[pts.length - 1]
    ctx.beginPath()
    ctx.arc(px(last.t), py(last.v), 2.2, 0, Math.PI * 2)
    ctx.fillStyle = stroke
    ctx.fill()
  }

  Connections {
    target: root.hostWidget
    function onRamHistoryChanged() { if (spark) spark.requestPaint() }
  }

  Connections {
    target: root
    function onForegroundChanged() { if (spark) spark.requestPaint() }
  }

  // ---- reusable cards ------------------------------------------------------
  component UsageCard: Rectangle {
    id: card
    property string title: ""
    property string icon: ""
    property real usedMb: 0
    property real totalMb: 1
    property real pct: 0
    readonly property real freeMb: Math.max(0, card.totalMb - card.usedMb)
    readonly property color tone: root.levelColor(card.pct)
    readonly property bool critical: card.pct >= 90
    readonly property real fillOpacity: card.critical && !Style.reduceMotion ? (0.55 + 0.45 * root.pulse) : 1.0

    width: parent ? parent.width : 0
    implicitHeight: cardBody.implicitHeight + Style.space(24)
    height: implicitHeight
    radius: Style.cornerRadius
    color: Style.hoverFillFor(root.foreground, Commons.Color.accent)
    border.width: 1
    border.color: Util.alpha(root.foreground, 0.08)

    Column {
      id: cardBody
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: Style.space(12)
      spacing: Style.space(8)

      Item {
        width: parent.width
        implicitHeight: Math.max(cardTitle.implicitHeight, cardPct.implicitHeight)

        Row {
          id: cardTitle
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: card.icon
            color: card.tone
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            textFormat: Text.PlainText
            text: card.title
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.title
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Text {
          id: cardPct
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: Math.round(card.pct) + "%"
          color: card.tone
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
          font.features: ({ "tnum": 1 })
          opacity: card.fillOpacity
        }
      }

      Rectangle {
        width: parent.width
        height: Style.space(8)
        radius: height / 2
        color: Util.alpha(root.foreground, 0.12)

        Rectangle {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(0, Math.min(parent.width, parent.width * Math.max(0, Math.min(100, card.pct)) / 100))
          height: parent.height
          radius: height / 2
          color: card.tone
          opacity: card.fillOpacity

          Behavior on width {
            enabled: !Style.reduceMotion
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
          }
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(8)

        Repeater {
          model: [
            { label: "USED", value: root.fmtGb(card.usedMb) },
            { label: "FREE", value: root.fmtGb(card.freeMb) },
            { label: "TOTAL", value: root.fmtGb(card.totalMb) }
          ]

          Column {
            required property var modelData
            width: (parent.width - 2 * parent.spacing) / 3
            spacing: Style.space(1)

            Text {
              textFormat: Text.PlainText
              text: modelData.label
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              font.letterSpacing: 0.8
            }

            Text {
              textFormat: Text.PlainText
              text: modelData.value
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
              font.features: ({ "tnum": 1 })
            }
          }
        }
      }
    }
  }

  component SwapRow: Column {
    id: swapItem
    property var swap: null
    readonly property real sizeMb: Number(swap && swap.size_mb) || 0
    readonly property real usedMb: Number(swap && swap.used_mb) || 0
    readonly property real pct: sizeMb > 0 ? Math.max(0, Math.min(100, (usedMb / sizeMb) * 100)) : 0
    readonly property string label: String(swap && swap.name ? swap.name : "").replace(/^\/dev\//, "")
    readonly property bool isZram: String(swap && swap.type ? swap.type : "") === "zram" || label.indexOf("zram") === 0
    readonly property color tone: root.levelColor(pct)

    width: parent ? parent.width : 0
    spacing: Style.space(4)

    Item {
      width: parent.width
      implicitHeight: Math.max(swapName.implicitHeight, swapPct.implicitHeight)

      Row {
        id: swapName
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: swapItem.label
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }

        Rectangle {
          visible: swapItem.isZram
          width: swapTypeText.implicitWidth + Style.space(10)
          height: swapTypeText.implicitHeight + Style.space(4)
          radius: height / 2
          color: Util.alpha(root.accentColor, 0.16)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            id: swapTypeText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "ZRAM"
            color: root.accentColor
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            font.bold: true
          }
        }
      }

      Text {
        id: swapPct
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: swapItem.pct > 0 && swapItem.pct < 1 ? "<1%" : Math.round(swapItem.pct) + "%"
        color: swapItem.pct >= 70 ? swapItem.tone : root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.bold: true
        font.features: ({ "tnum": 1 })
      }
    }

    Rectangle {
      width: parent.width
      height: Style.space(5)
      radius: height / 2
      color: Util.alpha(root.foreground, 0.12)

      Rectangle {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * Math.max(0, Math.min(100, swapItem.pct)) / 100
        height: parent.height
        radius: height / 2
        color: swapItem.tone
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: root.fmtSize(swapItem.usedMb) + " used  ·  " + root.fmtSize(Math.max(0, swapItem.sizeMb - swapItem.usedMb)) + " free  ·  " + root.fmtSize(swapItem.sizeMb) + " total"
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
    }
  }

  component ProcRow: Item {
    id: procItem
    property var proc: null
    property int rank: 0
    property real maxRss: 1
    readonly property string comm: String(proc && proc.comm ? proc.comm : "?")
    readonly property int pid: Number(proc && proc.pid) || 0
    readonly property real rssMb: Number(proc && proc.rss_mb) || 0

    width: parent ? parent.width : 0
    implicitHeight: Style.space(26)

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: Util.alpha(root.foreground, 0.035)
    }

    Rectangle {
      anchors.left: parent.left
      anchors.bottom: parent.bottom
      anchors.leftMargin: Style.space(8)
      anchors.bottomMargin: Style.space(2)
      height: 2
      radius: 1
      width: Math.max(0, (parent.width - Style.space(16)) * (procItem.maxRss > 0 ? procItem.rssMb / procItem.maxRss : 0))
      color: Util.alpha(root.accentColor, 0.55)
    }

    Text {
      id: procRank
      anchors.left: parent.left
      anchors.leftMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(14)
      textFormat: Text.PlainText
      text: String(procItem.rank)
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.features: ({ "tnum": 1 })
    }

    Text {
      id: procRss
      anchors.right: parent.right
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      width: Style.space(64)
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: root.fmtSize(procItem.rssMb)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      font.features: ({ "tnum": 1 })
    }

    Text {
      id: procPid
      anchors.right: procRss.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "#" + procItem.pid
      color: root.dim
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.features: ({ "tnum": 1 })
    }

    Text {
      anchors.left: procRank.right
      anchors.leftMargin: Style.space(4)
      anchors.right: procPid.left
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: procItem.comm
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
  }

  // ---- popup panel ---------------------------------------------------------
  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(keyCatcher.implicitHeight, Style.space(680))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      implicitHeight: flick.contentHeight
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t, modifiers) {
        if (t === "r" || t === "R") root.open()
      }

      Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: flick.width
          spacing: Style.space(12)

          // ---- hero -------------------------------------------------------
          Item {
            width: parent.width
            implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, heroButtons.implicitHeight)

            Text {
              id: heroIcon
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.activeIcon
              color: root.loaded ? root.levelColor(root.activePct) : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.display
              opacity: root.pulseOpacity
            }

            Column {
              id: heroLabels
              anchors.left: heroIcon.right
              anchors.leftMargin: Style.heroTitleInset(heroIcon.width)
              anchors.right: heroButtons.left
              anchors.rightMargin: Style.space(8)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(2)

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "System Memory"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.title
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.heroMeta
                color: root.critical ? root.red : root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1.1
                elide: Text.ElideRight
              }
            }

            Row {
              id: heroButtons
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)

              PanelActionButton {
                iconText: "󰑐"
                tooltipText: "Refresh"
                foreground: root.foreground
                onClicked: root.open()
              }

              PanelActionButton {
                iconText: "󰅖"
                tooltipText: "Close"
                foreground: root.foreground
                onClicked: root.close()
              }
            }
          }

          // ---- probe error -------------------------------------------------
          Text {
            visible: root.lastError !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: "Probe error: " + root.lastError
            color: root.red
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            wrapMode: Text.WordWrap
          }

          // ---- gauges ------------------------------------------------------
          UsageCard {
            title: "RAM"
            icon: root.ramIcon
            usedMb: root.ramUsedMb
            totalMb: root.ramTotalMb
            pct: root.ramPct
          }

          UsageCard {
            visible: root.vramAvailable
            title: "VRAM"
            icon: root.vramIcon
            usedMb: root.vramUsedMb
            totalMb: root.vramTotalMb
            pct: root.vramPct
          }

          // ---- RAM% sparkline ----------------------------------------------
          Column {
            visible: root.loaded
            width: parent.width
            spacing: Style.space(6)

            Item {
              width: parent.width
              height: Math.max(sparkHeader.implicitHeight, sparkRange.implicitHeight)

              PanelSectionHeader {
                id: sparkHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "RAM % · LAST 60s"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Text {
                id: sparkRange
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.ramHistory.length > 0
                  ? "min " + Math.round(root.historyMin) + "% · max " + Math.round(root.historyMax) + "%"
                  : ""
                color: root.faint
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.features: ({ "tnum": 1 })
              }
            }

            Rectangle {
              width: parent.width
              height: Style.space(68)
              radius: Style.cornerRadius
              color: Util.alpha(root.foreground, 0.035)
              border.width: 1
              border.color: Util.alpha(root.foreground, 0.06)

              Canvas {
                id: spark
                anchors.fill: parent
                anchors.margins: Style.space(8)
                renderStrategy: Canvas.Cooperative
                onPaint: root.paintSpark(spark)
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                Component.onCompleted: requestPaint()
              }

              Text {
                visible: root.ramHistory.length < 2
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.loaded ? "Collecting samples…" : "Waiting for first sample…"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }

            Item {
              width: parent.width
              height: timeLeft.implicitHeight

              Text {
                id: timeLeft
                anchors.left: parent.left
                textFormat: Text.PlainText
                text: "60s ago"
                color: root.faint
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }

              Text {
                anchors.right: parent.right
                textFormat: Text.PlainText
                text: "now"
                color: root.faint
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }

          // ---- swap / zram -------------------------------------------------
          Column {
            visible: root.swaps.length > 0
            width: parent.width
            spacing: Style.space(6)

            PanelSectionHeader {
              text: "SWAP"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.swaps
              SwapRow {
                required property var modelData
                swap: modelData
              }
            }
          }

          // ---- top processes by RSS ----------------------------------------
          Column {
            visible: root.topProcs.length > 0
            width: parent.width
            spacing: Style.space(6)

            Item {
              width: parent.width
              height: Math.max(procHeader.implicitHeight, procHint.implicitHeight)

              PanelSectionHeader {
                id: procHeader
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "TOP PROCESSES"
                foreground: root.foreground
                fontFamily: root.fontFamily
              }

              Text {
                id: procHint
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: "BY RSS"
                color: root.faint
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }

            Repeater {
              model: root.topProcs
              ProcRow {
                required property var modelData
                required property int index
                proc: modelData
                rank: index + 1
                maxRss: root.maxProcRss
              }
            }
          }

          PanelSeparator { foreground: root.foreground }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: "r refresh  ·  Esc close  ·  updates every " + (root.hasHost ? root.hostWidget.refreshSeconds : 2) + "s"
            color: root.faint
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }
        }
      }
    }
  }
}
