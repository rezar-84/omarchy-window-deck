const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

const modelPath = path.resolve(__dirname, "../WindowDeckModel.js")
const modelSrc = fs.readFileSync(modelPath, "utf8").replace(/^\.pragma\s+library\s*\r?\n/, "")
const sandbox = { module: { exports: {} }, exports: {} }
vm.runInNewContext(modelSrc, sandbox, { filename: modelPath })
const Model = sandbox.module.exports

// 1. Address & workspace target validation (injection defense)
assert.strictEqual(Model.validAddress("0x563756799df0"), "0x563756799df0")
assert.strictEqual(Model.validAddress("563756799df0"), "0x563756799df0")
assert.strictEqual(Model.validAddress("0x123; exec rm -rf /"), "")
assert.strictEqual(Model.validAddress("0x123\n0x456"), "")
assert.strictEqual(Model.validAddress(""), "")

assert.strictEqual(Model.validWorkspaceTarget("1"), "1")
assert.strictEqual(Model.validWorkspaceTarget("10"), "10")
assert.strictEqual(Model.validWorkspaceTarget("special:scratchpad"), "special:scratchpad")
assert.strictEqual(Model.validWorkspaceTarget("special:qconsole"), "special:qconsole")
assert.strictEqual(Model.validWorkspaceTarget("1; exec pwn"), "")
assert.strictEqual(Model.validWorkspaceTarget("../etc"), "")

// 2. Untrusted markup-shaped title & control-char sanitization
const evilTitle = "<img src=\"https://evil.invalid/tracker\">\u0007\u202EChrome\t\nTab"
const sanitized = Model.sanitizeText(evilTitle, 180)
assert.ok(!sanitized.includes("\u0007"))
assert.ok(!sanitized.includes("\u202E"))
assert.ok(!sanitized.includes("\n"))
const neutralized = Model.neutralizeMarkup(evilTitle, 180)
assert.ok(!neutralized.includes("<"))
assert.ok(!neutralized.includes(">"))
assert.strictEqual(Model.sanitizeText("a".repeat(500), 180).length, 180)

// 3. Single-monitor HiDPI off-screen recall (laptop eDP-1 3200x1800 @ scale 2 = 1600x900)
const monLaptop = [
  { id: 0, name: "eDP-1", disabled: false, focused: true, width: 3200, height: 1800, scale: 2, x: 0, y: 0, reserved: [0, 26, 0, 0], transform: 0, activeWorkspace: { id: 1, name: "1" } }
]
const monDual = monLaptop.concat([
  { id: 1, name: "DP-1", disabled: false, focused: false, width: 1920, height: 1080, scale: 1, x: 1600, y: 45, reserved: [0, 26, 0, 0], transform: 0, activeWorkspace: { id: 5, name: "5" } }
])
const monRotated = [
  { id: 0, name: "DP-1", disabled: false, focused: true, width: 2560, height: 1440, scale: 1, x: 0, y: 0, reserved: [0, 26, 0, 0], transform: 1, activeWorkspace: { id: 1, name: "1" } }
]

const chromeClient = {
  address: "0x563756799df0",
  mapped: true,
  floating: true,
  fullscreen: 0,
  monitor: 0,
  at: [1990, 332],
  size: [981, 531],
  class: "google-chrome",
  title: "Chrome",
  workspace: { id: 5, name: "5", type: "normal" }
}

// On single monitor: completely outside -> centered on eDP-1
const clampSingle = Model.planClamps(monLaptop, [chromeClient])
assert.strictEqual(clampSingle.length, 1)
assert.strictEqual(clampSingle[0].completelyOutside, true)
assert.ok(clampSingle[0].newAt[0] >= 12 && clampSingle[0].newAt[0] + 981 <= 1588)
assert.ok(clampSingle[0].newAt[1] >= 38 && clampSingle[0].newAt[1] + 531 <= 888)

// On dual monitor (DP-1 at 1600..3520): untouched!
assert.strictEqual(Model.planClamps(monDual, [chromeClient]).length, 0)

// Oversized window from 4K screen onto 1600x900 laptop: resized & centered
const oversized = { ...chromeClient, address: "0x2", monitor: 99, at: [2400, 100], size: [2200, 1300] }
const clampOversized = Model.planClamps(monLaptop, [oversized])
assert.strictEqual(clampOversized.length, 1)
assert.strictEqual(clampOversized[0].resized, true)
assert.ok(clampOversized[0].newSize[0] <= 1576)
assert.ok(clampOversized[0].newSize[1] <= 850)

// Tiled window off-viewport on scrolling workspace: never touched
const tiledScrolling = { ...chromeClient, address: "0x3", floating: false, at: [2400, 26], size: [800, 874] }
assert.strictEqual(Model.planClamps(monLaptop, [tiledScrolling]).length, 0)

// Rotated monitor (1440x2560 logical): x=1500 is off-screen
const rotClient = { ...chromeClient, address: "0x4", at: [1500, 100], size: [600, 400] }
const clampRot = Model.planClamps(monRotated, [rotClient])
assert.strictEqual(clampRot.length, 1)
assert.strictEqual(clampRot[0].completelyOutside, true)
assert.ok(clampRot[0].newAt[0] + 600 <= 1440)

// Titlebar above top bar (y = -40): pulled below top bar
const topOff = { ...chromeClient, address: "0x5", at: [200, -40], size: [600, 400] }
const clampTop = Model.planClamps(monLaptop, [topOff])
assert.strictEqual(clampTop.length, 1)
assert.ok(clampTop[0].newAt[1] >= 38)

// Floating window with 30px hyprbars titlebar (omarchy-titlebar*) bleeding into 26px top bar:
// e.g., at [-400, 13] size [1600, 900] or at [-400, 26] size [1600, 874]
const hyprbarBleed = {
  ...chromeClient,
  address: "0x6",
  class: "org.omarchy.agent",
  tags: ["omarchy-titlebar*", "terminal*"],
  at: [-400, 13],
  size: [1600, 900]
}
const clampBar = Model.planClamps(monLaptop, [hyprbarBleed])
assert.strictEqual(clampBar.length, 1)
assert.strictEqual(clampBar[0].resized, true)
assert.ok(clampBar[0].newAt[0] >= 12)
assert.ok(clampBar[0].newAt[1] >= 68) // 26 top bar + 30 hyprbars + 12 margin
assert.ok(clampBar[0].newSize[1] <= 820) // fits below top bar + 30px hyprbars

const hyprbarEdge = { ...hyprbarBleed, address: "0x7", at: [100, 26], size: [800, 500] }
const clampBarEdge = Model.planClamps(monLaptop, [hyprbarEdge])
assert.strictEqual(clampBarEdge.length, 1)
assert.ok(clampBarEdge[0].newAt[1] >= 68)

// Batch builder produces valid hl.dsp commands with explicit absolute positioning
const batch = Model.buildClampBatch(clampOversized)
assert.ok(batch.includes("hl.dsp.window.resize"))
assert.ok(batch.includes("hl.dsp.window.move"))
assert.ok(batch.includes("relative = false"))

// 4. Snapshot building, special workspace counts, search & whitespace handling
const workspaces = [
  { id: 1, name: "1", type: "normal", monitor: "eDP-1", tiledLayout: "dwindle" },
  { id: 2, name: "2", type: "normal", monitor: "eDP-1", tiledLayout: "scrolling" },
  { name: "special:scratchpad", type: "special", monitor: "eDP-1" },
  { name: "special:minimized", type: "special", monitor: "eDP-1" }
]
const clients = [
  { address: "0x10", mapped: true, floating: false, fullscreen: 0, monitor: 0, at: [0, 26], size: [800, 874], class: "foot", title: "Terminal", workspace: { id: 1, name: "1", type: "normal" }, focusHistoryID: 0 },
  { address: "0x11", mapped: true, floating: true, fullscreen: 0, monitor: 0, at: [100, 100], size: [600, 400], class: "org.omarchy.terminal", title: "Notes", workspace: { name: "special:scratchpad", type: "special" }, focusHistoryID: 2 },
  { address: "0x12", mapped: true, floating: true, fullscreen: 0, monitor: 0, at: [100, 100], size: [600, 400], class: "chrome-whatsapp", title: "WhatsApp", workspace: { name: "special:minimized", type: "special" }, focusHistoryID: 3 },
  chromeClient
]
const snap = Model.buildSnapshot(monLaptop, workspaces, clients, { address: "0x10" })
assert.strictEqual(snap.totalWindows, 4)
assert.strictEqual(snap.scratchpadCount, 1)
assert.strictEqual(snap.minimizedCount, 1)
assert.strictEqual(snap.offscreenCount, 1)
assert.strictEqual(snap.hiddenCount, 3)
assert.strictEqual(snap.nextWorkspaceId, 3)
assert.strictEqual(snap.activeSpecialWorkspace, "")

// Special workspace open state + unique hiddenCount deduplication (scratchpad + offscreen = 1, not 2)
const monWithScratch = [{ ...monLaptop[0], specialWorkspace: { name: "special:scratchpad" } }]
const offscreenScratch = { ...chromeClient, address: "0x13", workspace: { name: "special:scratchpad", type: "special" } }
const snapDedup = Model.buildSnapshot(monWithScratch, workspaces, [offscreenScratch], { address: "0x13" })
assert.strictEqual(snapDedup.activeSpecialWorkspace, "special:scratchpad")
assert.strictEqual(snapDedup.scratchpadCount, 1)
assert.strictEqual(snapDedup.offscreenCount, 1)
assert.strictEqual(snapDedup.hiddenCount, 1)

// Whitespace-only query does not enter filtered state
const wsBlank = Model.filterWorkspaces(snap, "   ")
assert.strictEqual(wsBlank.hasQuery, false)
assert.strictEqual(wsBlank.flatWindows.length, 4)

const wsSearch = Model.filterWorkspaces(snap, "whatsapp")
assert.strictEqual(wsSearch.hasQuery, true)
assert.strictEqual(wsSearch.flatWindows.length, 1)
assert.strictEqual(wsSearch.flatWindows[0].address, "0x12")

// Column stepping cycles across non-empty workspaces
const nextColAddr = Model.stepWorkspaceColumn(wsBlank.workspaces, "0x10", 1)
assert.notStrictEqual(nextColAddr, "0x10")

// 5. Icon name & local image URL hardening (block path traversal & remote tracker URLs)
assert.strictEqual(Model.validIconName("google-chrome"), "google-chrome")
assert.strictEqual(Model.validIconName("org.omarchy.agent"), "org.omarchy.agent")
assert.strictEqual(Model.validIconName("/etc/passwd"), "")
assert.strictEqual(Model.validIconName("../../secret.png"), "")
assert.strictEqual(Model.validIconName("https://evil.invalid/pixel.png"), "")
assert.strictEqual(Model.validIconName("file:///home/user/a.png"), "")

assert.strictEqual(Model.safeLocalImageUrl("file:///usr/share/icons/app.png"), "file:///usr/share/icons/app.png")
assert.strictEqual(Model.safeLocalImageUrl("image://icon/google-chrome"), "image://icon/google-chrome")
assert.strictEqual(Model.safeLocalImageUrl("https://evil.invalid/tracker.png"), "")
assert.strictEqual(Model.safeLocalImageUrl("http://evil.invalid/tracker.png"), "")
assert.strictEqual(Model.safeLocalImageUrl("data:image/svg+xml,<svg/>"), "")

// 6. Non-finite coordinates / dimensions cannot produce invalid Hyprland dispatchers
const badGeom = { ...chromeClient, address: "0x99", at: [Infinity, NaN], size: [800, 600] }
assert.strictEqual(Model.planClamps(monLaptop, [badGeom]).length, 0)
assert.strictEqual(Model.buildClampBatch([{ address: "0x99", newAt: [Infinity, 10], resized: false }]), "")

// 7. Verify all QML files use PlainText (no raw AutoText sinks)
const pluginDir = path.resolve(__dirname, "..")
for (const qmlFile of ["Overview.qml", "BarWidget.qml", "Service.qml"]) {
  const src = fs.readFileSync(path.join(pluginDir, qmlFile), "utf8")
  assert.ok(!/\bText\s*\{/.test(src), `${qmlFile} must use PlainText instead of raw Text`)
}

console.log("ALL WINDOW DECK REGRESSION TESTS PASSED!")
