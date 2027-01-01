import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import QtTest
import "usage" as Usage
ShellRoot {
  Timer {
    interval: 6500; running: Quickshell.env("TEST_CLICK") === "1"
    onTriggered: {
      var areas = []
      function walk(o) { if (!o) return; if (String(o).indexOf("QQuickMouseArea") === 0 && o.enabled) areas.push(o); for (var i = 0; o.children && i < o.children.length; i++) walk(o.children[i]) }
      for (var i = 0; i < usagePanel.data.length; i++) if (usagePanel.data[i].loadedContent) walk(usagePanel.data[i].loadedContent)
      console.log("CLICKTEST areas", areas.length)
      for (var pass = 0; pass < 2; pass++) { tester.mouseClick(areas[0]); console.log("CLICKTEST open", JSON.stringify(usagePanel.openIds)) }
      tester.mouseClick(areas[areas.length - 1]); console.log("CLICKTEST panel still open", usagePanel.opened)
    }
  }
  // TEST_DRAG="claude-work|five_hour:20:60": presses that bar at 20%, drags to 60% and lets go.
  // Several are separated by commas; with "hold" at its end the last one isn't let go.
  Timer {
    property var drags: (Quickshell.env("TEST_DRAG") || "").split(",").filter(function(d) { return d !== "" })
    interval: 1500; repeat: true; running: drags.length > 0
    onTriggered: {
      var parts = drags[0].split(":"), bar = null
      function walk(o) { if (!o) return; if (o.stop === parts[0] && o.held !== undefined && o.visible) bar = o; for (var i = 0; o.children && i < o.children.length; i++) walk(o.children[i]) }
      for (var i = 0; i < usagePanel.data.length; i++) if (usagePanel.data[i].loadedContent) walk(usagePanel.data[i].loadedContent)
      if (!bar) return console.log("DRAGTEST waiting for bar", parts[0])  // the panel is still opening
      drags = drags.slice(1)
      var y = bar.height / 2, from = bar.width * parts[1] / 100, to = bar.width * parts[2] / 100
      tester.mousePress(bar, from, y)
      for (var step = 1; step <= 5; step++) tester.mouseMove(bar, from + (to - from) * step / 5, y)
      console.log("DRAGTEST moving", usagePanel.moving, "limit", bar.limit, "held", bar.held)
      if (parts[3] !== "hold") tester.mouseRelease(bar, to, y)
      console.log("DRAGTEST after", JSON.stringify(usagePanel.edits), "undos", usagePanel.undos.length)
    }
  }
  TestCase { id: tester; when: false }
  PanelWindow {
    id: win
    anchors { top: true; left: true; right: true }
    implicitHeight: 28
    color: Commons.Color.bar.background
    PluginBarApi {
      id: api
      pluginId: "io.github.fionn77.usage-routing"; moduleName: "io.github.fionn77.usage-routing"
      foreground: Commons.Color.foreground; barForeground: Commons.Color.bar.text
      background: Commons.Color.bar.background; urgent: Commons.Color.urgent
      fontFamily: "JetBrainsMono Nerd Font"; barSize: 28
    }
    Usage.Panel {
      id: usagePanel
      anchors.right: parent.right; anchors.rightMargin: 40
      height: 28; bar: api; settings: ({ url: Quickshell.env("TEST_URL"), open: (Quickshell.env("TEST_OPEN") || "").split(",") })
    }
  }
}
