import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// What is left of every Claude and Codex account in the pool: one total per
// provider, which opens into the accounts it is made of. usage.py reads the
// numbers; this only draws them.
Panel {
  id: root
  moduleName: "io.github.fionn77.usage-routing"
  ipcTarget: "io.github.fionn77.usage-routing"

  // ---------------------------------------------------------------- data

  property var providers: []
  property string checked: ""
  property string problem: ""
  property bool stale: false
  property bool checking: false
  property string address: ""
  property string page: ""
  property double nowMs: Date.now()
  // The bar hands over only what shell.json sets, so the default is repeated here.
  readonly property string url: String(setting("url", "http://127.0.0.1:8317"))

  property bool again: false
  property string answer: ""
  readonly property int answerLimit: 1048576

  function refresh() {
    if (reader.running) return
    answer = ""
    checking = true
    reader.running = true
  }

  Process {
    id: reader
    command: ["/usr/bin/python3", "-I", Qt.resolvedUrl("usage.py").toString().replace("file://", ""), root.url]
    // usage.py caps what it prints; this only guards the shell against it.
    stdout: SplitParser {
      splitMarker: ""
      onRead: function(chunk) {
        if (root.answer.length + chunk.length > root.answerLimit) reader.signal(9)
        else root.answer += chunk
      }
    }
    onExited: {
      var text = root.answer
      root.answer = ""
      root.checking = false
      // The address changed meanwhile: this answer is for the old one.
      if (root.again) { root.again = false; root.refresh() }
      else root.apply(text)
    }
  }
  // usage.py gives up by itself after 50 seconds.
  Timer { interval: 60000; running: reader.running; onTriggered: reader.signal(9) }
  Component.onDestruction: if (reader.running) reader.signal(15)

  // A failed check keeps the last numbers on show and says so.
  function apply(text) {
    var data = null
    try { data = JSON.parse(text) } catch (e) { data = { problem: "unreachable" } }
    nowMs = Date.now()
    address = data.address || ""
    page = data.page || ""
    if (data.problem) {
      problem = data.problem
      return
    }
    problem = ""
    editing = false
    stale = data.stale === true
    checked = data.checked
    // The same numbers again leave every row, and what is hovered, alone.
    if (JSON.stringify(data.providers) !== JSON.stringify(providers)) providers = data.providers
  }

  Timer {
    interval: 60000
    running: root.url !== ""
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Timer {
    interval: 15000
    running: root.opened
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  // Written straight back to this widget's own entry in shell.json.
  function save(name, value) {
    var entry = { id: root.moduleName }
    for (var key in settings) if (key !== "id") entry[key] = settings[key]
    entry[name] = value
    settings = entry
    if (bar && bar.shell && typeof bar.shell.updateEntryInline === "function") bar.shell.updateEntryInline(moduleName, entry)
  }

  // Which providers are open, kept for the next time and the next start.
  property var openIds: {
    var saved = setting("open", [])
    return Array.isArray(saved) ? saved.slice(0, 8).map(String) : []
  }

  function isOpen(provider) { return provider.count > 1 && openIds.indexOf(provider.id) >= 0 }

  function toggleProvider(provider) {
    if (provider.count < 2) return
    save("open", isOpen(provider) ? openIds.filter(function(id) { return id !== provider.id }) : openIds.concat([provider.id]))
  }

  // ------------------------------------------------------------- address
  //
  // Asked for as long as the proxy hasn't been found, and by Change address.

  property bool editing: false
  property bool typing: false
  readonly property bool asking: editing || (checked === "" && ["address", "plugin", "unreachable"].indexOf(problem) >= 0)
  signal typeAddress()

  function connectTo(text) {
    var next = String(text).trim()
    if (next === "") { problem = "address"; return }
    if (next !== url) {
      // The old proxy's numbers say nothing about the new one.
      providers = []
      checked = ""
      save("url", next)
    }
    problem = ""
    editing = true
    if (reader.running) again = true
    else refresh()
  }

  readonly property string host: address.replace(/^https?:\/\//, "").replace(/\/.*$/, "").slice(0, 80) || "the proxy"
  function problemText() {
    if (problem === "") return stale ? "Usage routing's controller has stopped. These numbers are from " + checkedAt() + "." : ""
    var why = problem === "address" ? "That isn't a web address."
      : problem === "plugin" ? "The proxy answers, but it needs the Usage routing plugin 1.28 or newer."
      : problem === "controller" ? "The proxy answers, but Usage routing's controller hasn't run yet."
      : problem === "accounts" ? "No Claude or Codex account is switched on in Usage routing."
      : "No answer from " + host + "."
    return checked === "" ? why : why + " These numbers are from " + checkedAt() + "."
  }
  function checkedAt() { return Qt.formatDateTime(new Date(checked), "ddd HH:mm") }

  // -------------------------------------------------------------- colours

  readonly property color foreground: Commons.Color.popups.text
  readonly property color surface: Commons.Color.popups.background
  readonly property color dim: Util.mix(foreground, surface, 0.3)
  readonly property color track: Util.mix(surface, foreground, 0.16)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  property var palette: ({})

  // The shell shares a theme's main colours only; its named hues are in here.
  FileView {
    id: themeFile
    path: Commons.Color.currentThemePath + "/colors.toml"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var found = {}
      var lines = text().split("\n")
      for (var i = 0; i < lines.length; i++) {
        var match = lines[i].match(/^(\w+)\s*=\s*"(#[0-9a-fA-F]{6})"/)
        if (match) found[match[1]] = match[2]
      }
      root.palette = found
    }
  }
  Connections {
    target: Commons.Color
    function onBackgroundChanged() { themeReload.restart() }
  }
  Timer { id: themeReload; interval: 300; onTriggered: themeFile.reload() }

  function hue(name, fallback) { return palette[name] ? Qt.color(palette[name]) : fallback }

  // Each provider its own colour, from the theme.
  function providerColor(id) {
    if (id === "claude") return hue("orange", Commons.Color.warning)
    if (id === "codex") return hue("blue", Commons.Color.accent)
    return hue("magenta", Commons.Color.accent)
  }

  // ---------------------------------------------------------------- words

  // The same words and the same 5 points as the Usage routing page.
  function paceWord(w) {
    if (w.pace === null) return ""
    var ahead = w.left - w.pace
    return Math.abs(ahead) <= 5 ? "On pace" : ahead > 0 ? "Under pace" : "Over pace"
  }
  function paceColor(word) {
    if (word === "Under pace") return Util.mix(hue("green", foreground), foreground, 0.25)
    if (word === "Over pace") return Util.mix(Commons.Color.urgent, foreground, 0.15)
    return foreground
  }

  function until(iso) {
    var ms = iso ? new Date(iso).getTime() - nowMs : 0
    if (!(ms > 0)) return ""
    var minutes = Math.max(1, Math.floor(ms / 60000)), hours = Math.floor(minutes / 60), days = Math.floor(hours / 24)
    return days > 0 ? days + "d " + hours % 24 + "h" : hours > 0 ? hours + "h " + minutes % 60 + "m" : minutes + "m"
  }
  function gainText(w) {
    var wait = until(w.gainAt)
    return wait === "" ? "" : "+" + Math.round(w.gain) + "% in " + wait
  }
  function percent(value) { return Math.round(value) + "%" }

  readonly property bool anyLimitShown: providers.some(function(p) {
    return (p.count === 1 || isOpen(p)) && p.windows.some(function(w) {
      return w.accounts.some(function(a) { return a.limit !== null })
    })
  })

  // ------------------------------------------------------------- keyboard
  //
  // Up and down go over the providers that open and the button below them.

  property bool cursorActive: false
  property int cursor: 0
  readonly property var stops: asking ? ["address", "connect"]
    : providers.filter(function(p) { return p.count > 1 }).map(function(p) { return p.id })
      .concat(problem !== "" ? ["change"] : []).concat(page !== "" ? ["routing"] : [])
  // The answer that brings the address field, or takes it away, comes while the
  // panel is open: the keyboard goes with it.
  onAskingChanged: {
    cursorActive = false
    if (opened) Qt.callLater(root.focusPanel)
  }
  function focusPanel() {
    if (opened && panel.focusTarget) panel.focusTarget.forceActiveFocus()
  }
  function hasCursor(id) { return cursorActive && stops[cursor] === id }
  function pointAt(id) { cursor = Math.max(0, stops.indexOf(id)); cursorActive = true }

  function moveCursor(dy) {
    if (dy === 0) return
    cursor = cursorActive ? Math.max(0, Math.min(stops.length - 1, cursor + dy)) : 0
    cursorActive = true
    cursorMoved()
  }
  // The keyboard moved the cursor: whatever it landed on scrolls into view.
  signal cursorMoved()
  function activate() {
    if (!cursorActive) return
    if (stops[cursor] === "routing") return openRouting()
    if (stops[cursor] === "change") return changeAddress()
    if (stops[cursor] === "address") return typeAddress()
    if (stops[cursor] === "connect") return connectPressed()
    var chosen = providers.find(function(p) { return p.id === stops[cursor] })
    if (chosen) toggleProvider(chosen)
  }

  signal connectPressed()

  function changeAddress() {
    editing = true
  }

  function openRouting() {
    if (page === "") return
    root.close()
    Util.execArgv(["omarchy-launch-browser", root.page])
  }

  onOpenedChanged: {
    cursorActive = false
    if (!opened) { editing = false; return }
    nowMs = Date.now()
    refresh()
  }

  // ------------------------------------------------------------------ bar

  // The bar's two meters are the first provider's first two windows: Claude's
  // session and week.
  readonly property var barWindows: providers.length > 0 ? providers[0].windows.slice(0, 2) : []

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    dimmed: root.problem !== "" || root.providers.length === 0
    // The bar draws this one, so nothing in it may look like markup.
    tooltipText: (root.providers.map(function(p) {
      return p.name + ": " + p.windows.map(function(w) { return w.title.toLowerCase() + " " + root.percent(w.left) }).join(", ") + " left"
    }).join("\n") || "Usage").replace(/[<>&]/g, "")
    iconComponent: Component {
      Item {
        width: 16
        height: 12
        Repeater {
          model: 2
          Rectangle {
            required property int index
            readonly property var win: root.barWindows[index] || null
            y: index * 7
            width: 16
            height: 5
            color: Util.alpha(root.barForeground, 0.3)
            Rectangle {
              width: parent.win ? Math.round(parent.width * Math.max(0, Math.min(100, parent.win.left)) / 100) : 0
              height: parent.height
              color: parent.win && parent.win.left < 10 ? Commons.Color.urgent : root.barForeground
            }
          }
        }
      }
    }
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.MiddleButton) root.refresh()
      else root.toggle()
    }
  }

  // ---------------------------------------------------------------- panel

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    // The panel focuses this by itself when it opens, after anything done here.
    focusTarget: root.asking && panel.loadedContent ? panel.loadedContent.addressField : panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(860))

    content: PanelKeyCatcher {
      readonly property Item addressField: field
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      blocked: root.typing
      onMoveRequested: function(dx, dy) { root.moveCursor(dy) }
      onActivateRequested: root.activate()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) { if (t === "r" || t === "R") root.refresh() }

      Flickable {
        id: flick
        // Reaches into the panel's padding so a lit row isn't cut off at its sides.
        readonly property real overhang: Style.space(8)
        anchors.fill: parent
        anchors.leftMargin: -overhang
        anchors.rightMargin: -overhang
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        function reveal(item) {
          var top = item.mapToItem(column, 0, 0).y, margin = Style.space(12)
          if (top - margin < contentY) contentY = Math.max(0, top - margin)
          else if (top + item.height + margin > contentY + height)
            contentY = Math.max(0, Math.min(contentHeight - height, top + item.height + margin - height))
        }

        Column {
          id: column
          x: flick.overhang
          width: flick.width - flick.overhang * 2
          spacing: Style.space(12)

          Label {
            visible: root.asking
            text: "Usage"
            font.pixelSize: Style.font.title
            font.bold: true
          }

          Column {
            visible: root.asking
            width: parent.width
            spacing: Style.space(6)
            Label { text: "Address of your CLIProxyAPI" }
            TextField {
              id: field
              width: parent.width
              foreground: root.foreground
              font.family: root.fontFamily
              maximumLength: 300
              text: root.url
              hasCursor: root.hasCursor("address")
              Accessible.name: "Address of your CLIProxyAPI"
              onActiveFocusChanged: {
                root.typing = activeFocus
                if (activeFocus) selectAll()
              }
              onAccepted: root.connectTo(text)
              Keys.onEscapePressed: {
                if (!root.editing || root.checked === "") return root.close()
                root.editing = false
                text = root.url
                leave()
              }
              Keys.onDownPressed: { leave(); root.pointAt("connect") }
              function leave() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() }
              Connections {
                target: root
                function onTypeAddress() { field.forceActiveFocus() }
                function onConnectPressed() { root.connectTo(field.text) }
              }
            }
          }

          Label {
            visible: text !== ""
            width: parent.width
            wrapMode: Text.Wrap
            readonly property bool waiting: root.checking && (root.asking || root.checked === "")
            color: waiting ? root.dim : root.paceColor("Over pace")
            text: waiting ? "Checking…" : root.problemText()
          }

          ActionRow {
            visible: root.asking
            width: parent.width
            stop: "connect"
            text: "Connect"
            onActivated: root.connectPressed()
            onReached: function(item) { flick.reveal(item) }
          }

          Repeater {
            model: root.asking ? [] : root.providers
            ProviderBlock { width: column.width; onReached: function(item) { flick.reveal(item) } }
          }

          Row {
            spacing: Style.space(16)
            visible: root.providers.length > 0 && !root.asking
            Key { text: "Even pace"; mark: root.foreground }
            Key { visible: root.anyLimitShown; text: "Your limit"; mark: Commons.Color.urgent }
          }

          ActionRow {
            visible: !root.asking && root.problem !== ""
            width: parent.width
            stop: "change"
            text: "Change address"
            onActivated: root.changeAddress()
            onReached: function(item) { flick.reveal(item) }
          }

          ActionRow {
            visible: !root.asking && root.page !== ""
            width: parent.width
            stop: "routing"
            text: "Open Usage routing"
            onActivated: root.openRouting()
            onReached: function(item) { flick.reveal(item) }
          }
        }
      }
    }
  }

  // A full-width button the keyboard cursor stops at.
  component ActionRow: CursorSurface {
    id: action
    property string stop
    property alias text: actionLabel.text
    signal activated()
    signal reached(var item)
    Connections {
      target: root
      function onCursorMoved() { if (action.hasCursor) action.reached(action) }
    }
    height: actionLabel.implicitHeight + Style.space(16)
    bordered: true
    foreground: root.foreground
    hasCursor: root.hasCursor(stop)
    Label { id: actionLabel; anchors.centerIn: parent }
    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.pointAt(action.stop)
      onExited: root.cursorActive = false
      onClicked: action.activated()
    }
    Accessible.role: Accessible.Button
    Accessible.name: text
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
  }

  component Key: Row {
    property alias text: keyLabel.text
    property color mark
    spacing: Style.space(6)
    Rectangle { width: 2; height: Style.space(12); color: parent.mark; anchors.verticalCenter: parent.verticalCenter }
    Label { id: keyLabel; color: root.dim; font.pixelSize: Style.font.bodySmall }
  }

  // Filled as far as there is left, with a line where an even pace would be
  // and one at the limit set in Usage routing.
  component Meter: Item {
    id: meter
    property real amount: 0
    property var pace: null
    property var limit: null
    property color fill: root.foreground

    function at(value) { return Math.round(Math.max(0, Math.min(100, value)) / 100 * (width - 2)) }

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius > 0 ? height / 2 : 0
      color: root.track
      Rectangle {
        height: parent.height
        width: parent.width * Math.max(0, Math.min(100, meter.amount)) / 100
        radius: parent.radius
        color: meter.fill
        Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      }
    }
    Tick { visible: meter.pace !== null; x: meter.at(meter.pace || 0); color: root.foreground }
    Tick { visible: meter.limit !== null; x: meter.at(meter.limit || 0); color: Commons.Color.urgent }
  }

  // Edged in the panel's own colour, so it stands out on the fill as well.
  component Tick: Rectangle {
    y: -Style.space(3)
    width: 2
    height: parent.height + Style.space(6)
    Rectangle { z: -1; anchors.fill: parent; anchors.leftMargin: -1; anchors.rightMargin: -1; color: root.surface }
  }

  component ProviderBlock: Column {
    id: block
    required property var modelData
    readonly property bool opens: modelData.count > 1
    readonly property bool opened: root.isOpen(modelData)
    readonly property color tint: root.providerColor(modelData.id)
    signal reached(var item)
    spacing: Style.space(12)

    CursorSurface {
      id: head
      Connections {
        target: root
        function onCursorMoved() { if (head.hasCursor) block.reached(head) }
      }
      x: -Style.space(8)
      width: parent.width + Style.space(16)
      height: Math.max(heading.implicitHeight + Style.space(12), Style.space(30))
      foreground: root.foreground
      hasCursor: root.hasCursor(block.modelData.id)

      Label {
        id: heading
        x: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        text: block.modelData.name
        color: block.tint
        font.pixelSize: Style.font.title
        font.bold: true
      }
      Label {
        visible: block.opens
        anchors.left: heading.right
        anchors.leftMargin: Style.space(8)
        anchors.baseline: heading.baseline
        text: block.modelData.count + " accounts"
        color: root.dim
        font.pixelSize: Style.font.bodySmall
      }
      Label {
        visible: block.opens
        anchors.right: parent.right
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        text: "󰅀"
        font.pixelSize: Style.font.icon
        rotation: block.opened ? 180 : 0
        Behavior on rotation { NumberAnimation { duration: Style.duration(140) } }
      }
      MouseArea {
        anchors.fill: parent
        enabled: block.opens
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: root.pointAt(block.modelData.id)
        onExited: root.cursorActive = false
        onClicked: root.toggleProvider(block.modelData)
      }
      Accessible.role: block.opens ? Accessible.Button : Accessible.Heading
      Accessible.name: block.modelData.name + (block.opens ? ", " + block.modelData.count + " accounts, " + (block.opened ? "open" : "closed") : "")
    }

    Repeater {
      model: block.modelData.windows

      Column {
        id: windowBlock
        required property var modelData
        readonly property string word: root.paceWord(modelData)
        readonly property var only: modelData.accounts.length === 1 && !block.opens ? modelData.accounts[0] : null
        width: block.width
        spacing: Style.space(6)

        Item {
          width: parent.width
          height: title.implicitHeight + figure.implicitHeight
          Label { id: title; text: windowBlock.modelData.title }
          Label { anchors.right: parent.right; text: windowBlock.word; color: root.paceColor(windowBlock.word) }
          Label {
            id: figure
            anchors.top: title.bottom
            text: root.percent(windowBlock.modelData.left)
            font.pixelSize: Style.font.display
            font.bold: true
          }
          Label { anchors.left: figure.right; anchors.leftMargin: Style.space(8); anchors.baseline: figure.baseline; text: "left" }
          Label {
            anchors.right: parent.right
            anchors.baseline: figure.baseline
            text: root.gainText(windowBlock.modelData)
            color: root.dim
            font.pixelSize: Style.font.bodySmall
          }
        }

        Meter {
          width: parent.width
          height: Style.space(12)
          amount: windowBlock.modelData.left
          pace: windowBlock.modelData.pace
          limit: windowBlock.only ? windowBlock.only.limit : null
          fill: block.tint
        }

        Label {
          visible: !!windowBlock.only && windowBlock.only.note !== ""
          text: visible ? windowBlock.only.note : ""
          color: root.dim
          font.pixelSize: Style.font.bodySmall
        }

        // What the total is made of.
        Item {
          visible: block.opened
          width: parent.width
          height: visible ? parts.implicitHeight + Style.space(4) : 0
          Rectangle { y: Style.space(4); width: 1; height: parts.implicitHeight; color: root.track }
          Column {
            id: parts
            x: Style.space(10)
            y: Style.space(4)
            width: parent.width - x
            spacing: Style.space(6)
            Repeater {
              model: block.opened ? windowBlock.modelData.accounts : []
              AccountRow { width: parts.width; tint: block.tint }
            }
          }
        }
      }
    }

    PanelSeparator { foreground: root.foreground }
  }

  component AccountRow: Column {
    id: line
    required property var modelData
    property color tint
    readonly property real nameWidth: Style.space(60)
    spacing: Style.space(2)

    Item {
      width: parent.width
      height: name.implicitHeight
      Label { id: name; width: line.nameWidth - Style.space(6); elide: Text.ElideRight; text: line.modelData.name; font.pixelSize: Style.font.bodySmall }
      Meter {
        anchors.verticalCenter: parent.verticalCenter
        x: line.nameWidth
        width: value.x - x - Style.space(8)
        height: Style.space(6)
        amount: line.modelData.left
        pace: line.modelData.pace
        limit: line.modelData.limit
        fill: Util.mix(line.tint, root.surface, 0.25)
      }
      Label { id: value; width: Style.space(34); anchors.right: wait.left; horizontalAlignment: Text.AlignRight; text: root.percent(line.modelData.left); font.pixelSize: Style.font.bodySmall }
      Label { id: wait; width: Style.space(58); anchors.right: parent.right; horizontalAlignment: Text.AlignRight; text: root.until(line.modelData.reset); color: root.dim; font.pixelSize: Style.font.bodySmall }
    }
    Label {
      visible: line.modelData.note !== ""
      x: line.nameWidth
      width: parent.width - x
      wrapMode: Text.Wrap
      text: line.modelData.note
      color: root.dim
      font.pixelSize: Style.font.bodySmall
    }
  }
}
