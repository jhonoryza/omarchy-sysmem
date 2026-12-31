import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Compact bar widget for live memory pressure, with a click popup showing
// RAM/VRAM gauges, swap/zram, top processes by RSS and a 60-second RAM%
// sparkline.
//
// The bar shows one fixed-width indicator for whichever metric is more
// pressured (RAM vs VRAM, higher %): a mini level bar, the RAM-chip or GPU
// glyph, and the percentage. Colours follow the usual thresholds: green
// under 70%, yellow 70-90%, red at 90% and above with a subtle pulse.
// VRAM is simply omitted when no readable amdgpu card exists.
//
// Samples come from sysmem.sh (/proc/meminfo + amdgpu sysfs + /proc/swaps +
// top processes), one JSON line per tick; all formatting, history and colour
// logic lives here. The popup (Panel.qml) only renders this widget's state.
BarWidget {
  id: root
  moduleName: "vm.sysmem"

  // ---- live state ---------------------------------------------------------
  property real ramUsedMb: 0
  property real ramTotalMb: 1
  property real vramUsedMb: -1
  property real vramTotalMb: 1
  property var swaps: []
  property var topProcs: []
  property var ramHistory: [] // [{ t: ms, v: pct }], last 60 s
  property bool loaded: false
  property string lastError: ""
  property real pulse: 0

  readonly property int refreshSeconds: Math.max(1, Math.min(10, Number(setting("refreshSeconds", 2)) || 2))

  readonly property bool vramAvailable: vramTotalMb > 0 && vramUsedMb >= 0
  readonly property real ramPct: ramTotalMb > 0 ? Math.max(0, Math.min(100, (ramUsedMb / ramTotalMb) * 100)) : 0
  readonly property real vramPct: vramAvailable ? Math.max(0, Math.min(100, (vramUsedMb / vramTotalMb) * 100)) : -1
  readonly property bool activeIsVram: vramAvailable && vramPct > ramPct
  readonly property real activePct: activeIsVram ? vramPct : ramPct
  readonly property bool critical: loaded && activePct >= 90

  readonly property string ramIcon: "󰍛" // md-memory
  readonly property string vramIcon: "󰢮" // md-expansion-card
  readonly property string activeIcon: activeIsVram ? vramIcon : ramIcon

  readonly property color barForeground: root.bar ? root.bar.barForeground : Color.foreground
  readonly property color accentColor: Color.accent
  readonly property color green: "#3fb950"
  readonly property color yellow: "#e5c07b"
  readonly property color red: "#f7768e"

  // Fixed width from the widest strings so the bar never shifts as numbers
  // change: one group = 5px level bar + 4 + icon + 4 + percentage.
  readonly property real iconWidth: Math.max(measureRamIcon.implicitWidth, measureVramIcon.implicitWidth)
  readonly property real valueWidth: measureValue.implicitWidth
  readonly property real groupWidth: 5 + 4 + iconWidth + 4 + valueWidth
  readonly property real horizontalWidth: groupWidth + 16

  readonly property string ramText: fmtGb(ramUsedMb) + "/" + fmtGb(ramTotalMb)
  readonly property string vramText: vramAvailable ? fmtGb(vramUsedMb) + "/" + fmtGb(vramTotalMb) : "--"
  readonly property string activeText: loaded ? Math.round(activePct) + "%" : "--"

  readonly property string tooltip: {
    if (!loaded) return "Reading memory…"
    var lines = ["RAM " + ramText + " (" + Math.round(ramPct) + "%)"]
    if (vramAvailable) lines.push("VRAM " + vramText + " (" + Math.round(vramPct) + "%)")
    lines.push("Click for details")
    return lines.join("\n")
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

  function levelColor(pct) {
    if (pct >= 90) return red
    if (pct >= 70) return yellow
    return green
  }

  function valueColor(pct) {
    if (pct >= 90) return red
    if (pct >= 70) return yellow
    return barForeground
  }

  function apply(line) {
    let data
    try {
      data = JSON.parse(String(line).trim())
    } catch (e) {
      root.lastError = "Could not parse sample"
      return
    }
    if (!data || typeof data !== "object") return
    var total = Math.max(1, Number(data.ram_total_mb) || 1)
    var used = Math.max(0, Math.min(total, Number(data.ram_used_mb) || 0))
    root.ramTotalMb = total
    root.ramUsedMb = used
    if ("vram_used_mb" in data && "vram_total_mb" in data) {
      var vt = Number(data.vram_total_mb) || 0
      var vu = Number(data.vram_used_mb)
      if (vt > 0 && isFinite(vu) && vu >= 0) {
        root.vramTotalMb = vt
        root.vramUsedMb = Math.max(0, Math.min(vt, vu))
      } else {
        root.vramUsedMb = -1
        root.vramTotalMb = 1
      }
    } else {
      root.vramUsedMb = -1
      root.vramTotalMb = 1
    }
    root.swaps = Array.isArray(data.swaps) ? data.swaps : []
    root.topProcs = Array.isArray(data.top_procs) ? data.top_procs : []
    root.lastError = ""
    root.loaded = true

    var now = Date.now()
    var pct = (used / total) * 100
    var next = []
    for (var i = 0; i < root.ramHistory.length; i++) {
      if (now - root.ramHistory[i].t <= 60000) next.push(root.ramHistory[i])
    }
    next.push({ t: now, v: pct })
    if (next.length > 120) next = next.slice(next.length - 120)
    root.ramHistory = next
  }

  function refresh() {
    if (!probe.running) probe.running = true
  }

  // ---- popup contract (Bar.findPanelWidget shape) -------------------------
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false

  function open() {
    if (panelLoader.item) panelLoader.item.open()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function togglePanel() {
    if (panelLoader.item) panelLoader.item.toggle()
  }

  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  function closeForPopoutSwitch() {
    if (panelLoader.item) panelLoader.item.closeForPopoutSwitch()
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = root
    if ("hostWidget" in target) target.hostWidget = root
  }

  // ---- bar click + tooltip wiring -----------------------------------------
  property bool interactive: true
  property bool pressable: true
  property bool concealed: false
  property int heldButtons: Qt.NoButton
  property var registeredBar: null
  readonly property bool tooltipHovered: barMouse.containsMouse && visible && interactive && !concealed && !opened

  function handleBarClick(button) {
    if (root.bar) root.bar.hideTooltip(root)
    if (button === Qt.LeftButton) root.togglePanel()
    else root.refresh()
  }

  function triggerPress(button) {
    root.handleBarClick(button)
  }

  function syncClickRegistration() {
    if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(root)
    registeredBar = root.bar
    if (registeredBar && registeredBar.registerClickTarget) registeredBar.registerClickTarget(root)
  }

  SequentialAnimation {
    running: root.critical && !Style.reduceMotion
    loops: Animation.Infinite
    onRunningChanged: if (!running) root.pulse = 0
    NumberAnimation { target: root; property: "pulse"; to: 1; duration: 650; easing.type: Easing.InOutSine }
    NumberAnimation { target: root; property: "pulse"; to: 0; duration: 650; easing.type: Easing.InOutSine }
  }

  onBarChanged: {
    syncClickRegistration()
    injectPanel()
  }
  onSettingsChanged: injectPanel()
  onOpenedChanged: if (opened && root.bar) root.bar.hideTooltip(root)

  visible: true
  implicitWidth: root.vertical ? Style.bar.statusSlot : root.horizontalWidth
  // Full bar height like the WidgetButton-based neighbors (clock, keyboard
  // layout, 9router): module slots stack widgets top-aligned in the bar row,
  // so a shorter box would float above the shared center line.
  implicitHeight: root.vertical ? (col.implicitHeight + 12) : root.barSize

  Component.onCompleted: {
    root.syncClickRegistration()
    root.refresh()
  }
  Component.onDestruction: {
    if (registeredBar && registeredBar.unregisterClickTarget) registeredBar.unregisterClickTarget(root)
  }

  IpcHandler {
    target: "vm.sysmem"

    function refresh(): void { root.refresh() }
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.togglePanel() }
    function status(): string {
      return JSON.stringify({
        loaded: root.loaded,
        ram_used_mb: root.ramUsedMb,
        ram_total_mb: root.ramTotalMb,
        ram_pct: Math.round(root.ramPct * 10) / 10,
        vram_available: root.vramAvailable,
        vram_used_mb: root.vramUsedMb,
        vram_total_mb: root.vramTotalMb,
        vram_pct: root.vramAvailable ? Math.round(root.vramPct * 10) / 10 : null,
        active_is_vram: root.activeIsVram,
        active_pct: Math.round(root.activePct * 10) / 10,
        swaps: root.swaps,
        top_procs: root.topProcs,
        opened: root.opened,
        registered: root.registeredBar !== null,
        bar_has_register: !!(root.bar && typeof root.bar.registerClickTarget === "function")
      })
    }
  }

  Process {
    id: probe
    command: ["/bin/bash", Qt.resolvedUrl("sysmem.sh").toString().replace("file://", "")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.apply(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var msg = String(text || "").trim()
        if (msg !== "") root.lastError = msg
      }
    }
  }

  Timer {
    interval: root.refreshSeconds * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Text {
    id: measureValue
    visible: false
    text: "100%"
    font.family: Style.font.family
    font.pixelSize: Style.font.caption
    font.features: ({ "tnum": 1 })
  }

  Text {
    id: measureRamIcon
    visible: false
    text: root.ramIcon
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  Text {
    id: measureVramIcon
    visible: false
    text: root.vramIcon
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  // ---- horizontal bar: mini level bar + metric icon + percentage ----------
  Row {
    id: row
    visible: !root.vertical
    anchors.centerIn: parent
    width: root.groupWidth
    spacing: 4
    scale: barMouse.pressed ? 0.94 : 1.0

    Behavior on scale {
      NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
    }

    Rectangle {
      width: 5
      height: 16
      radius: 2
      color: Util.alpha(root.barForeground, 0.22)
      anchors.verticalCenter: parent.verticalCenter

      Rectangle {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width
        height: parent.height * Math.max(0, Math.min(100, root.activePct)) / 100
        radius: 2
        color: root.levelColor(root.activePct)
        opacity: root.critical && !Style.reduceMotion ? (0.55 + 0.45 * root.pulse) : 1.0

        Behavior on height {
          enabled: !Style.reduceMotion
          NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }
      }
    }

    Text {
      width: root.iconWidth
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      anchors.verticalCenter: parent.verticalCenter
      text: root.activeIcon
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
      color: root.accentColor
    }

    Text {
      width: root.valueWidth
      horizontalAlignment: Text.AlignRight
      verticalAlignment: Text.AlignVCenter
      anchors.verticalCenter: parent.verticalCenter
      text: root.activeText
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.features: ({ "tnum": 1 })
      color: root.valueColor(root.activePct)
      opacity: root.critical && !Style.reduceMotion ? (0.65 + 0.35 * root.pulse) : 1.0
    }
  }

  // ---- vertical bar: stacked compact metric rows --------------------------
  Column {
    id: col
    visible: root.vertical
    anchors.centerIn: parent
    spacing: 2

    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: 3

      Text {
        text: root.ramIcon
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        color: root.accentColor
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: root.loaded ? Math.round(root.ramPct) + "%" : "--"
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.features: ({ "tnum": 1 })
        color: root.valueColor(root.ramPct)
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Row {
      visible: root.vramAvailable
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: 3

      Text {
        text: root.vramIcon
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        color: root.accentColor
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: root.loaded ? Math.round(root.vramPct) + "%" : "--"
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        font.features: ({ "tnum": 1 })
        color: root.valueColor(root.vramPct)
        anchors.verticalCenter: parent.verticalCenter
      }
    }
  }

  MouseArea {
    id: barMouse
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    cursorShape: Qt.PointingHandCursor
    onClicked: function(mouse) { root.handleBarClick(mouse.button) }
    onEntered: if (root.bar && !root.opened) root.bar.showTooltip(root, root.tooltip)
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }
}
