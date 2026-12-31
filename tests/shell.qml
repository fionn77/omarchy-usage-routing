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
