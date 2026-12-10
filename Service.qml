import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "WindowDeckModel.js" as Model

// Background service for Window Deck (com.codazzel.window-deck).
// 1. Automatically recalls any floating window stranded outside the active
//    single- or multi-monitor canvas on monitor hotplug, disconnect, scale,
//    rotation, wake-from-sleep, or special-workspace reveal.
// 2. Maintains a reactive Hyprland snapshot shared by Overview.qml and BarWidget.qml.
// 3. Zero polling timers while idle; strictly event-driven via Hyprland IPC.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property var snapshot: ({
    activeWorkspaceId: 1,
    activeWorkspaceName: "1",
    activeSpecialWorkspace: "",
    activeAddress: "",
    nextWorkspaceId: 2,
    totalWindows: 0,
    offscreenCount: 0,
    scratchpadCount: 0,
    minimizedCount: 0,
    qconsoleCount: 0,
    hiddenCount: 0,
    monitors: [],
    workspaces: []
  })
  property int snapshotGeneration: 0
  property int lastMovedCount: 0

  // Pending raw JSON buffers for a single atomic refresh pass.
  property var _rawMonitors: []
  property var _rawWorkspaces: []
  property var _rawClients: []
  property var _rawActive: ({})
  property int _pendingReads: 0
  property int _readToken: 0
  property var _slotDone: ({})
  property bool _clampAfterRefresh: false
  property bool _refreshQueued: false
  property bool _clampQueued: false
  property string _onlyClampAddress: ""
  property string _pendingClampBatch: ""

  function refreshSnapshot(alsoClamp, onlyAddress) {
    if (alsoClamp) {
      root._clampAfterRefresh = true
      if (onlyAddress) root._onlyClampAddress = Model.validAddress(onlyAddress)
    }
    if (root._pendingReads > 0) {
      root._refreshQueued = true
      if (alsoClamp) root._clampQueued = true
      return
    }
    root._readToken++
    var tok = root._readToken
    root._slotDone = ({})
    monProc.token = tok
    wsProc.token = tok
    clientsProc.token = tok
    activeProc.token = tok
    root._pendingReads = 4
    readWatchdogTimer.restart()
    monProc.running = true
    wsProc.running = true
    clientsProc.running = true
    activeProc.running = true
  }

  function completeSlot(slot, token) {
    if (token !== root._readToken || root._pendingReads <= 0) return
    if (root._slotDone[slot]) return
    root._slotDone[slot] = true
    root.finishRead(token)
  }

  function dispatchClampBatch(batch) {
    if (!batch || batch.length === 0) return
    if (clampDispatchProc.running) {
      root._pendingClampBatch = batch
      return
    }
    clampDispatchProc.command = ["hyprctl", "--batch", batch]
    clampDispatchProc.running = true
  }

  function finishRead(token) {
    if (token !== root._readToken || root._pendingReads <= 0) return
    root._pendingReads--
    if (root._pendingReads > 0) return
    readWatchdogTimer.stop()

    var doClamp = root._clampAfterRefresh
    var onlyAddr = root._onlyClampAddress
    root._clampAfterRefresh = false
    root._onlyClampAddress = ""

    var built = Model.buildSnapshot(
      root._rawMonitors,
      root._rawWorkspaces,
      root._rawClients,
      root._rawActive
    )
    root.snapshot = built
    root.snapshotGeneration++

    if (doClamp) {
      var actions = Model.planClamps(root._rawMonitors, root._rawClients, onlyAddr)
      root.lastMovedCount = actions.length
      if (actions.length > 0) {
        root.dispatchClampBatch(Model.buildClampBatch(actions))
      }
    }

    if (root._refreshQueued) {
      var nextClamp = root._clampQueued
      root._refreshQueued = false
      root._clampQueued = false
      Qt.callLater(function() { root.refreshSnapshot(nextClamp, "") })
    }
  }

  function requestClamp(withSettle) {
    quickClampTimer.restart()
    if (withSettle) {
      settleClampTimer.restart()
      wakeClampTimer.restart()
    }
  }

  function clampNow(onlyAddress) {
    root.refreshSnapshot(true, onlyAddress || "")
  }

  function requestRefresh() {
    refreshDebounceTimer.restart()
  }

  Component.onCompleted: requestClamp(false)

  Timer {
    id: refreshDebounceTimer
    interval: 100
    repeat: false
    onTriggered: root.refreshSnapshot(false, "")
  }

  Timer {
    id: quickClampTimer
    interval: 300
    repeat: false
    onTriggered: root.clampNow("")
  }

  // Secondary settle passes after monitor hotplug, scale change, or wake-from-sleep.
  Timer {
    id: settleClampTimer
    interval: 1200
    repeat: false
    onTriggered: root.clampNow("")
  }

  Timer {
    id: wakeClampTimer
    interval: 3500
    repeat: false
    onTriggered: root.clampNow("")
  }

  // Safety watchdog so a failed/killed hyprctl child can never deadlock refreshes.
  Timer {
    id: readWatchdogTimer
    interval: 4000
    repeat: false
    onTriggered: {
      if (root._pendingReads > 0) {
        root._readToken++
        root._pendingReads = 0
        root._clampAfterRefresh = false
        root._onlyClampAddress = ""
        if (root._refreshQueued) {
          var nextClamp = root._clampQueued
          root._refreshQueued = false
          root._clampQueued = false
          Qt.callLater(function() { root.refreshSnapshot(nextClamp, "") })
        }
      }
    }
  }

  Process {
    id: monProc
    property int token: 0
    command: ["hyprctl", "monitors", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (monProc.token !== root._readToken) return
        try { root._rawMonitors = JSON.parse(text || "[]") } catch (e) { root._rawMonitors = [] }
        root.completeSlot("mon", monProc.token)
      }
    }
    onExited: function(code) {
      if (code !== 0) {
        var tok = monProc.token
        Qt.callLater(function() { root.completeSlot("mon", tok) })
      }
    }
  }

  Process {
    id: wsProc
    property int token: 0
    command: ["hyprctl", "workspaces", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (wsProc.token !== root._readToken) return
        try { root._rawWorkspaces = JSON.parse(text || "[]") } catch (e) { root._rawWorkspaces = [] }
        root.completeSlot("ws", wsProc.token)
      }
    }
    onExited: function(code) {
      if (code !== 0) {
        var tok = wsProc.token
        Qt.callLater(function() { root.completeSlot("ws", tok) })
      }
    }
  }

  Process {
    id: clientsProc
    property int token: 0
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (clientsProc.token !== root._readToken) return
        try { root._rawClients = JSON.parse(text || "[]") } catch (e) { root._rawClients = [] }
        root.completeSlot("clients", clientsProc.token)
      }
    }
    onExited: function(code) {
      if (code !== 0) {
        var tok = clientsProc.token
        Qt.callLater(function() { root.completeSlot("clients", tok) })
      }
    }
  }

  Process {
    id: activeProc
    property int token: 0
    command: ["hyprctl", "activewindow", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (activeProc.token !== root._readToken) return
        try { root._rawActive = JSON.parse(text || "{}") } catch (e) { root._rawActive = ({}) }
        root.completeSlot("active", activeProc.token)
      }
    }
    onExited: function(code) {
      if (code !== 0) {
        var tok = activeProc.token
        Qt.callLater(function() { root.completeSlot("active", tok) })
      }
    }
  }

  Process {
    id: clampDispatchProc
    onExited: {
      if (root._pendingClampBatch.length > 0) {
        var queued = root._pendingClampBatch
        root._pendingClampBatch = ""
        Qt.callLater(function() { root.dispatchClampBatch(queued) })
      } else {
        refreshDebounceTimer.restart()
      }
    }
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      root.requestClamp(true)
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "monitoradded" || name === "monitoraddedv2"
        || name === "monitorremoved" || name === "monitorremovedv2"
        || name === "configreloaded") {
        root.requestClamp(true)
      } else if (name === "movewindow" || name === "movewindowv2"
        || name === "changefloatingmode" || name === "openwindow"
        || name === "activespecial" || name === "activespecialv2") {
        root.requestClamp(false)
      } else if (name === "closewindow" || name === "workspace" || name === "workspacev2"
        || name === "windowtitle" || name === "windowtitlev2"
        || name === "activewindow" || name === "activewindowv2") {
        root.requestRefresh()
      }
    }
  }

  ShellIpc {
    target: "com.codazzel.window-deck"

    function toggle(): void {
      if (root.shell && typeof root.shell.toggle === "function")
        root.shell.toggle("com.codazzel.window-deck", "{}")
    }

    function clamp(): string {
      root.clampNow("")
      return "ok"
    }

    function refresh(): string {
      root.refreshSnapshot(false, "")
      return "ok"
    }

    function state(): string {
      return JSON.stringify({
        totalWindows: root.snapshot.totalWindows || 0,
        scratchpadCount: root.snapshot.scratchpadCount || 0,
        minimizedCount: root.snapshot.minimizedCount || 0,
        qconsoleCount: root.snapshot.qconsoleCount || 0,
        offscreenCount: root.snapshot.offscreenCount || 0,
        hiddenCount: root.snapshot.hiddenCount || 0,
        lastMovedCount: root.lastMovedCount,
        monitors: (root.snapshot.monitors || []).length,
        workspaces: (root.snapshot.workspaces || []).length
      })
    }
  }
}
