import QtQuick
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "WindowDeckModel.js" as Model

// Auto-hiding bar badge for Window Deck.
// Completely hidden (0 width) when no windows are parked in scratchpad,
// minimized, or stranded off-screen. Lights up in urgent color if any
// floating window is currently outside monitor bounds.
BarWidget {
  id: root
  moduleName: "com.codazzel.window-deck"

  property var shell: null
  property var service: null
  property int previewHiddenCount: 0

  readonly property var shellApi: root.shell || (root.bar ? root.bar.shell : null)
  readonly property var resolvedService: root.service
    || (shellApi && typeof shellApi.serviceFor === "function" ? shellApi.serviceFor("com.codazzel.window-deck") : null)
  readonly property var snap: resolvedService && resolvedService.snapshot ? resolvedService.snapshot : ({})
  readonly property int scratchpadCount: Number(snap.scratchpadCount || 0)
  readonly property int minimizedCount: Number(snap.minimizedCount || 0)
  readonly property int offscreenCount: Number(snap.offscreenCount || 0)
  readonly property int hiddenCount: Math.max(root.previewHiddenCount, Number(snap.hiddenCount || 0))
  readonly property bool hasBadge: hiddenCount > 0

  visible: hasBadge
  implicitWidth: hasBadge ? button.implicitWidth : 0
  implicitHeight: hasBadge ? button.implicitHeight : 0

  Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    visible: root.hasBadge
    bar: root.bar
    active: root.offscreenCount > 0
    text: (root.offscreenCount > 0 ? "󰀦 " : "󰖲 ") + Commons.I18n.formatNumber(root.hiddenCount)
    tooltipText: Model.neutralizeMarkup(
      strings.t("bar.tooltip")
        .arg(Commons.I18n.formatNumber(root.hiddenCount))
        .arg(Commons.I18n.formatNumber(root.scratchpadCount))
        .arg(Commons.I18n.formatNumber(root.minimizedCount))
        .arg(Commons.I18n.formatNumber(root.offscreenCount)),
      220
    )
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        Hyprland.dispatch("hl.dsp.workspace.toggle_special(\"scratchpad\")")
      } else if (root.shellApi && typeof root.shellApi.toggle === "function") {
        root.shellApi.toggle("com.codazzel.window-deck", "{}")
      }
    }
  }
}
