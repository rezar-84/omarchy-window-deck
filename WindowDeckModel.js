.pragma library

var MIN_VISIBLE_W = 120
var MIN_VISIBLE_H = 60
var TITLEBAR_VISIBLE_H = 32
var HYPRBARS_HEIGHT = 30
var EDGE_MARGIN = 12
var MAX_TITLE_LEN = 180
var MAX_CLASS_LEN = 120
var MAX_MON_LEN = 64
var MAX_MONITORS = 16
var MAX_WORKSPACES = 64
var MAX_CLIENTS = 256
var MAX_COORD = 100000
var MAX_DIM = 32768

function finiteNum(val, fallback) {
  var n = Number(val)
  return typeof n === "number" && isFinite(n) ? n : fallback
}

function validIconName(raw) {
  var s = String(raw === undefined || raw === null ? "" : raw).trim()
  if (!s || s.length > MAX_CLASS_LEN) return ""
  if (s.indexOf("..") >= 0) return ""
  return /^[a-zA-Z0-9._+-]+$/.test(s) ? s : ""
}

function safeLocalImageUrl(raw) {
  var s = String(raw === undefined || raw === null ? "" : raw).trim()
  if (!s || s.length > 512) return ""
  var lower = s.toLowerCase()
  if (lower.indexOf("http://") === 0 || lower.indexOf("https://") === 0
    || lower.indexOf("ftp://") === 0 || lower.indexOf("data:") === 0) {
    return ""
  }
  return s
}

// Strip control characters, zero-width overrides, and neutralize angle brackets
// so untrusted window titles/classes are safe even in shared tooltip/sink APIs.
function sanitizeText(raw, maxLen) {
  var limit = maxLen > 0 ? maxLen : MAX_TITLE_LEN
  var str = String(raw === undefined || raw === null ? "" : raw)
  str = str.replace(/[\u0000-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]/g, " ")
  str = str.replace(/\s+/g, " ").trim()
  if (str.length > limit) str = str.slice(0, limit)
  return str
}

function neutralizeMarkup(raw, maxLen) {
  return sanitizeText(raw, maxLen).replace(/[<>]/g, "")
}

function validAddress(addr) {
  var clean = String(addr === undefined || addr === null ? "" : addr).trim()
  if (clean && clean.indexOf("0x") !== 0) clean = "0x" + clean
  return /^0x[0-9a-f]{1,32}$/i.test(clean) ? clean : ""
}

function validWorkspaceTarget(name) {
  var clean = String(name === undefined || name === null ? "" : name).trim()
  return /^(?:[1-9][0-9]{0,3}|special:[a-zA-Z0-9_-]{1,32})$/.test(clean) ? clean : ""
}

function monitorUsableRect(mon) {
  if (!mon || mon.disabled) return null
  var rawW = finiteNum(mon.width, 0)
  var rawH = finiteNum(mon.height, 0)
  if (!(rawW > 0 && rawW <= MAX_DIM) || !(rawH > 0 && rawH <= MAX_DIM)) return null

  var scale = finiteNum(mon.scale, 1)
  if (!(scale > 0 && scale <= 16)) scale = 1

  var transform = Math.floor(finiteNum(mon.transform, 0))
  if (Math.abs(transform) % 2 === 1) {
    var tmp = rawW
    rawW = rawH
    rawH = tmp
  }

  var lw = rawW / scale
  var lh = rawH / scale
  var x = Math.max(-MAX_COORD, Math.min(MAX_COORD, finiteNum(mon.x, 0)))
  var y = Math.max(-MAX_COORD, Math.min(MAX_COORD, finiteNum(mon.y, 0)))

  var res = Array.isArray(mon.reserved) ? mon.reserved : [0, 0, 0, 0]
  var rl = Math.max(0, Math.min(lw * 0.5, finiteNum(res[0], 0)))
  var rt = Math.max(0, Math.min(lh * 0.5, finiteNum(res[1], 0)))
  var rr = Math.max(0, Math.min(lw * 0.5, finiteNum(res[2], 0)))
  var rb = Math.max(0, Math.min(lh * 0.5, finiteNum(res[3], 0)))

  var ux1 = x + rl
  var uy1 = y + rt
  var ux2 = Math.max(ux1 + 100, x + lw - rr)
  var uy2 = Math.max(uy1 + 100, y + lh - rb)

  var activeWs = mon.activeWorkspace || {}
  var specialWs = mon.specialWorkspace || {}
  return {
    id: mon.id,
    name: sanitizeText(mon.name || "", MAX_MON_LEN),
    focused: Boolean(mon.focused),
    activeWorkspaceId: Number(activeWs.id || 1),
    activeWorkspaceName: sanitizeText(activeWs.name || "1", 40),
    activeSpecialWorkspace: sanitizeText(specialWs.name || "", 48),
    x1: x,
    y1: y,
    x2: x + lw,
    y2: y + lh,
    ux1: ux1,
    uy1: uy1,
    ux2: ux2,
    uy2: uy2,
    uw: ux2 - ux1,
    uh: uy2 - uy1
  }
}

function activeMonitorRects(monitors) {
  var list = Array.isArray(monitors) ? monitors : []
  var limit = Math.min(list.length, MAX_MONITORS)
  var out = []
  for (var i = 0; i < limit; i++) {
    var rect = monitorUsableRect(list[i])
    if (rect) out.push(rect)
  }
  return out
}

function overlapDims(ax1, ay1, ax2, ay2, bx1, by1, bx2, by2) {
  var ow = Math.max(0, Math.min(ax2, bx2) - Math.max(ax1, bx1))
  var oh = Math.max(0, Math.min(ay2, by2) - Math.max(ay1, by1))
  return { w: ow, h: oh, area: ow * oh }
}

function hasExternalTitlebar(client) {
  if (!client || !client.floating) return false
  var tags = Array.isArray(client.tags) ? client.tags : []
  var hasBarTag = false
  for (var i = 0; i < tags.length; i++) {
    var t = String(tags[i] || "")
    if (t === "pip" || t === "pip*" || t === "chromium-based-browser" || t === "chromium-based-browser*")
      return false
    if (t === "omarchy-titlebar" || t === "omarchy-titlebar*")
      hasBarTag = true
  }
  return hasBarTag
}

function titlebarHeightFor(client) {
  return hasExternalTitlebar(client) ? HYPRBARS_HEIGHT : 0
}

function isWindowVisibleOnMonitors(wx, wy, ww, wh, rects, titlebarH) {
  if (!rects || rects.length === 0 || !(ww > 0) || !(wh > 0)) return true

  var tbH = finiteNum(titlebarH, 0)
  if (tbH < 0) tbH = 0

  var frameTop = wy - tbH
  var wx2 = wx + ww
  var wy2 = wy + wh
  var reqW = Math.min(MIN_VISIBLE_W, ww * 0.5)
  var reqH = Math.min(MIN_VISIBLE_H, wh * 0.5)
  var grabTop = frameTop
  var grabBottom = tbH > 0 ? wy : (wy + Math.min(TITLEBAR_VISIBLE_H, wh))

  var totalArea = 0
  var titlebarClear = false

  for (var i = 0; i < rects.length; i++) {
    var m = rects[i]
    totalArea += overlapDims(wx, wy, wx2, wy2, m.ux1, m.uy1, m.ux2, m.uy2).area
    // The window's top bar / titlebar must sit strictly below the monitor's reserved
    // top bar (never bleeding through the top bar) and remain horizontally grabbable.
    var horizOv = Math.max(0, Math.min(wx2, m.ux2) - Math.max(wx, m.ux1))
    if (horizOv >= Math.min(80, ww * 0.4)
      && grabTop >= m.uy1
      && grabBottom <= m.uy2) {
      titlebarClear = true
    }
  }

  return titlebarClear && totalArea >= (reqW * reqH)
}

function pickTargetMonitor(client, rects) {
  var monId = client ? client.monitor : null
  for (var i = 0; i < rects.length; i++) {
    if (rects[i].id === monId) return rects[i]
  }
  for (var j = 0; j < rects.length; j++) {
    if (rects[j].focused) return rects[j]
  }
  return rects[0]
}

function computeClampForClient(client, rects) {
  if (!client || !client.mapped || !client.floating) return null
  if (Number(client.fullscreen || 0) !== 0) return null
  var addr = validAddress(client.address)
  if (!addr) return null

  var at = Array.isArray(client.at) ? client.at : [0, 0]
  var size = Array.isArray(client.size) ? client.size : [0, 0]
  var wx = finiteNum(at[0], NaN)
  var wy = finiteNum(at[1], NaN)
  var ww = finiteNum(size[0], 0)
  var wh = finiteNum(size[1], 0)
  if (!isFinite(wx) || !isFinite(wy) || !(ww > 0 && ww <= MAX_DIM) || !(wh > 0 && wh <= MAX_DIM)) return null

  var tbH = titlebarHeightFor(client)
  var target = pickTargetMonitor(client, rects)
  if (!target) return null

  var maxW = Math.max(200, target.uw - EDGE_MARGIN * 2)
  var maxH = Math.max(150, target.uh - tbH - EDGE_MARGIN * 2)
  var oversized = ww > target.uw || (wh + tbH) > target.uh

  if (!oversized && isWindowVisibleOnMonitors(wx, wy, ww, wh, rects, tbH)) return null

  var newW = Math.min(ww, maxW)
  var newH = Math.min(wh, maxH)
  var resized = Math.abs(newW - ww) >= 2 || Math.abs(newH - wh) >= 2

  var completelyOutside = true
  for (var i = 0; i < rects.length; i++) {
    var m = rects[i]
    if (overlapDims(wx, wy - tbH, wx + ww, wy + wh, m.x1, m.y1, m.x2, m.y2).area > 0) {
      completelyOutside = false
      break
    }
  }

  var minX = target.ux1 + EDGE_MARGIN
  var minY = target.uy1 + tbH + EDGE_MARGIN
  var maxX = Math.max(minX, target.ux2 - newW - EDGE_MARGIN)
  var maxY = Math.max(minY, target.uy2 - newH - EDGE_MARGIN)

  var newX = completelyOutside
    ? target.ux1 + Math.max(EDGE_MARGIN, (target.uw - newW) * 0.5)
    : Math.min(Math.max(wx, minX), maxX)
  var newY = completelyOutside
    ? target.uy1 + tbH + Math.max(EDGE_MARGIN, (target.uh - tbH - newH) * 0.5)
    : Math.min(Math.max(wy, minY), maxY)

  return {
    address: addr,
    title: sanitizeText(client.title || "", MAX_TITLE_LEN),
    appClass: sanitizeText(client["class"] || client.initialClass || "", MAX_CLASS_LEN),
    workspace: sanitizeText((client.workspace && client.workspace.name) || "", 40),
    targetMonitor: target.name,
    oldAt: [Math.round(wx), Math.round(wy)],
    oldSize: [Math.round(ww), Math.round(wh)],
    newAt: [Math.floor(newX), Math.floor(newY)],
    newSize: [Math.floor(newW), Math.floor(newH)],
    resized: resized,
    completelyOutside: completelyOutside
  }
}

function planClamps(monitors, clients, onlyAddress) {
  var rects = activeMonitorRects(monitors)
  if (rects.length === 0) return []
  var list = Array.isArray(clients) ? clients : []
  var limit = Math.min(list.length, MAX_CLIENTS)
  var filterAddr = onlyAddress ? validAddress(onlyAddress).toLowerCase() : ""
  var actions = []
  for (var i = 0; i < limit; i++) {
    var c = list[i]
    if (filterAddr && validAddress(c && c.address).toLowerCase() !== filterAddr) continue
    var fix = computeClampForClient(c, rects)
    if (fix) actions.push(fix)
  }
  return actions
}

function buildClampBatch(actions) {
  if (!Array.isArray(actions) || actions.length === 0) return ""
  var cmds = []
  var limit = Math.min(actions.length, MAX_CLIENTS)
  for (var i = 0; i < limit; i++) {
    var a = actions[i]
    var addr = validAddress(a && a.address)
    if (!addr) continue
    var nx = Math.floor(finiteNum(a.newAt && a.newAt[0], NaN))
    var ny = Math.floor(finiteNum(a.newAt && a.newAt[1], NaN))
    if (!isFinite(nx) || !isFinite(ny)) continue
    nx = Math.max(-MAX_COORD, Math.min(MAX_COORD, nx))
    ny = Math.max(-MAX_COORD, Math.min(MAX_COORD, ny))
    var win = "address:" + addr
    if (a.resized) {
      var nw = Math.floor(finiteNum(a.newSize && a.newSize[0], 0))
      var nh = Math.floor(finiteNum(a.newSize && a.newSize[1], 0))
      if (nw > 0 && nw <= MAX_DIM && nh > 0 && nh <= MAX_DIM) {
        cmds.push("dispatch hl.dsp.window.resize({ window = \"" + win + "\", x = " + nw + ", y = " + nh + ", relative = false })")
      }
    }
    cmds.push("dispatch hl.dsp.window.move({ window = \"" + win + "\", x = " + nx + ", y = " + ny + ", relative = false })")
  }
  return cmds.join(" ; ")
}

function buildSnapshot(monitors, workspaces, clients, activeWindow) {
  var rects = activeMonitorRects(monitors)
  var monById = {}
  var focusedMon = null
  for (var i = 0; i < rects.length; i++) {
    monById[rects[i].id] = rects[i].name
    if (rects[i].focused) focusedMon = rects[i]
  }
  if (!focusedMon && rects.length > 0) focusedMon = rects[0]

  var activeWsId = focusedMon ? focusedMon.activeWorkspaceId : 1
  var activeWsName = focusedMon ? focusedMon.activeWorkspaceName : "1"
  var activeSpecialWs = focusedMon ? (focusedMon.activeSpecialWorkspace || "") : ""
  var activeAddr = validAddress(activeWindow && activeWindow.address)

  var wsMap = {}
  var wsList = Array.isArray(workspaces) ? workspaces : []
  var wsLimit = Math.min(wsList.length, MAX_WORKSPACES)
  for (var j = 0; j < wsLimit; j++) {
    var ws = wsList[j]
    var name = sanitizeText(ws && ws.name, 48)
    if (!name) continue
    var isSpecial = ws.type === "special" || name.indexOf("special:") === 0
    var wsId = isSpecial ? -1 : Number(ws.id || 0)
    wsMap[name] = {
      key: name,
      id: wsId,
      name: name,
      special: isSpecial,
      monitor: sanitizeText(ws.monitor || "", MAX_MON_LEN),
      layout: sanitizeText(ws.tiledLayout || "", 24),
      active: name === activeWsName,
      windows: []
    }
  }

  if (activeWsName && !wsMap[activeWsName]) {
    wsMap[activeWsName] = {
      key: activeWsName,
      id: activeWsId,
      name: activeWsName,
      special: activeWsName.indexOf("special:") === 0,
      monitor: focusedMon ? focusedMon.name : "",
      layout: "",
      active: true,
      windows: []
    }
  }

  var totalWindows = 0
  var offscreenCount = 0
  var scratchpadCount = 0
  var minimizedCount = 0
  var qconsoleCount = 0
  var hiddenCount = 0

  var clientList = Array.isArray(clients) ? clients : []
  var clientLimit = Math.min(clientList.length, MAX_CLIENTS)
  for (var k = 0; k < clientLimit; k++) {
    var c = clientList[k]
    if (!c || !c.mapped) continue
    var addr = validAddress(c.address)
    if (!addr) continue
    var wsObj = c.workspace || {}
    var wsName = sanitizeText(wsObj.name || "", 48)
    if (!wsName) continue
    var special = wsName.indexOf("special:") === 0 || wsObj.type === "special"
    var cWsId = special ? -1 : Number(wsObj.id || 0)

    if (!wsMap[wsName]) {
      wsMap[wsName] = {
        key: wsName,
        id: cWsId,
        name: wsName,
        special: special,
        monitor: monById[c.monitor] || "",
        layout: "",
        active: wsName === activeWsName,
        windows: []
      }
    }

    var offscreen = computeClampForClient(c, rects) !== null
    if (offscreen) offscreenCount++
    if (wsName === "special:scratchpad") scratchpadCount++
    else if (wsName === "special:minimized") minimizedCount++
    else if (wsName === "special:qconsole") qconsoleCount++
    if (wsName === "special:scratchpad" || wsName === "special:minimized" || offscreen) hiddenCount++
    totalWindows++

    var cls = sanitizeText(c["class"] || c.initialClass || "", MAX_CLASS_LEN)
    var title = sanitizeText(c.title || "", MAX_TITLE_LEN) || cls || addr

    wsMap[wsName].windows.push({
      address: addr,
      title: title,
      appClass: cls,
      initialClass: sanitizeText(c.initialClass || "", MAX_CLASS_LEN),
      workspace: wsName,
      workspaceId: cWsId,
      special: special,
      minimized: wsName === "special:minimized",
      floating: Boolean(c.floating),
      pinned: Boolean(c.pinned),
      fullscreen: Number(c.fullscreen || 0),
      focused: addr === activeAddr,
      offscreen: offscreen,
      monitorName: monById[c.monitor] || "",
      focusHistoryID: c.focusHistoryID !== undefined && c.focusHistoryID !== null ? Number(c.focusHistoryID) : 9999
    })
  }

  var normalWs = []
  var specialWs = []
  var usedIds = {}
  var keys = Object.keys(wsMap)
  for (var m = 0; m < keys.length; m++) {
    var entry = wsMap[keys[m]]
    entry.windows.sort(function(a, b) {
      if (a.focused !== b.focused) return a.focused ? -1 : 1
      if (a.focusHistoryID !== b.focusHistoryID) return a.focusHistoryID - b.focusHistoryID
      return a.title.toLowerCase().localeCompare(b.title.toLowerCase())
    })
    if (entry.special) {
      if (entry.windows.length > 0) specialWs.push(entry)
    } else {
      if (entry.id > 0) usedIds[entry.id] = true
      normalWs.push(entry)
    }
  }

  normalWs.sort(function(a, b) {
    var ai = a.id > 0 ? a.id : 9999
    var bi = b.id > 0 ? b.id : 9999
    return ai !== bi ? ai - bi : a.name.localeCompare(b.name)
  })

  var specialOrder = { "special:scratchpad": 0, "special:minimized": 1, "special:qconsole": 2 }
  specialWs.sort(function(a, b) {
    var ao = specialOrder[a.name] !== undefined ? specialOrder[a.name] : 50
    var bo = specialOrder[b.name] !== undefined ? specialOrder[b.name] : 50
    return ao !== bo ? ao - bo : a.name.localeCompare(b.name)
  })

  var nextWsId = 1
  while (usedIds[nextWsId]) nextWsId++

  return {
    activeWorkspaceId: activeWsId,
    activeWorkspaceName: activeWsName,
    activeSpecialWorkspace: activeSpecialWs,
    activeAddress: activeAddr,
    nextWorkspaceId: nextWsId,
    totalWindows: totalWindows,
    offscreenCount: offscreenCount,
    scratchpadCount: scratchpadCount,
    minimizedCount: minimizedCount,
    qconsoleCount: qconsoleCount,
    hiddenCount: hiddenCount,
    monitors: rects,
    workspaces: normalWs.concat(specialWs)
  }
}

function filterWorkspaces(snapshot, rawQuery, labelFn) {
  var query = sanitizeText(rawQuery || "", 120).toLowerCase()
  var wsList = snapshot && Array.isArray(snapshot.workspaces) ? snapshot.workspaces : []
  var outWs = []
  var flat = []

  for (var i = 0; i < wsList.length; i++) {
    var ws = wsList[i]
    var label = (typeof labelFn === "function" ? String(labelFn(ws)) : String(ws.name || "")).toLowerCase()
    var mon = String(ws.monitor || "").toLowerCase()
    var wsMatches = query.length > 0 && (
      label.indexOf(query) >= 0
      || String(ws.name || "").toLowerCase().indexOf(query) >= 0
      || (mon && mon.indexOf(query) >= 0)
    )
    var kept = []
    var wins = Array.isArray(ws.windows) ? ws.windows : []
    for (var j = 0; j < wins.length; j++) {
      var w = wins[j]
      if (!query || wsMatches
        || String(w.title || "").toLowerCase().indexOf(query) >= 0
        || String(w.appClass || "").toLowerCase().indexOf(query) >= 0
        || String(w.monitorName || "").toLowerCase().indexOf(query) >= 0) {
        kept.push(w)
        flat.push(w)
      }
    }
    if (!query || kept.length > 0 || wsMatches) {
      outWs.push({
        key: ws.key,
        id: ws.id,
        name: ws.name,
        special: ws.special,
        monitor: ws.monitor,
        layout: ws.layout,
        active: ws.active,
        windows: kept
      })
    }
  }

  return { workspaces: outWs, flatWindows: flat, hasQuery: query.length > 0 }
}

function stepWorkspaceColumn(filteredWorkspaces, currentAddress, dir) {
  if (!Array.isArray(filteredWorkspaces) || filteredWorkspaces.length === 0) return ""
  var nonEmpty = []
  var curWsIdx = -1
  var curRowIdx = 0
  for (var i = 0; i < filteredWorkspaces.length; i++) {
    var wins = filteredWorkspaces[i].windows || []
    if (wins.length === 0) continue
    var pos = nonEmpty.length
    nonEmpty.push(wins)
    for (var j = 0; j < wins.length; j++) {
      if (wins[j].address === currentAddress) {
        curWsIdx = pos
        curRowIdx = j
      }
    }
  }
  if (nonEmpty.length === 0) return ""
  if (curWsIdx < 0) return nonEmpty[0][0].address
  var nextWs = (curWsIdx + dir + nonEmpty.length) % nonEmpty.length
  var targetWins = nonEmpty[nextWs]
  return targetWins[Math.min(curRowIdx, targetWins.length - 1)].address
}

// CommonJS export for Node.js regression tests (ignored by QML's JS engine).
if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    sanitizeText: sanitizeText,
    neutralizeMarkup: neutralizeMarkup,
    validAddress: validAddress,
    validWorkspaceTarget: validWorkspaceTarget,
    validIconName: validIconName,
    safeLocalImageUrl: safeLocalImageUrl,
    finiteNum: finiteNum,
    monitorUsableRect: monitorUsableRect,
    activeMonitorRects: activeMonitorRects,
    isWindowVisibleOnMonitors: isWindowVisibleOnMonitors,
    computeClampForClient: computeClampForClient,
    planClamps: planClamps,
    buildClampBatch: buildClampBatch,
    buildSnapshot: buildSnapshot,
    filterWorkspaces: filterWorkspaces,
    stepWorkspaceColumn: stepWorkspaceColumn
  }
}
