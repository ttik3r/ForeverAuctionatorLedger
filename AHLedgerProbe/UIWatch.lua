-- UI watch (AHL-124, AHL-198): in game the Activity list sometimes goes blank (the footer counts events, no list, no
-- headers; /reload fixes it) and the mock never shows it. Every second, while the Activity page is open, the watchdog
-- checks the list the page's state calls for: when it has rows but is not drawn on two checks in a row, it logs one
-- "ui_blank" entry (page state, every list's frame, rect, anchors, header and drawn rows, the window and scale) with the
-- breadcrumbs that led there (page, mode, view, group and skin changes, list shows, hides and sizes, AH, combat, scale,
-- Lua errors, addon messages), and prints one chat line. /ahlprobe ui logs the same snapshot as "ui".
local _, ns = ...
local A = AHLedger
if not (A and A.UI) then return end -- the ledger is not loaded

-- ## Breadcrumbs: the newest CRUMBS UI happenings, in memory; a snapshot copies them. A crumb like the last one (same
-- kind and detail, or same kind when merge) bumps its count instead.
local CRUMBS = 60
local crumbs = {}
local function crumb(kind, detail, merge)
  local ok, s = pcall(tostring, detail == nil and "" or detail)
  detail = ok and s:sub(1, 200) or "?"
  local last = crumbs[#crumbs]
  if last and last.kind == kind and (merge or last.detail == detail) then
    last.n, last.detail = last.n + 1, detail
    return
  end
  crumbs[#crumbs + 1] = { clock = date("%H:%M:%S"), kind = kind, detail = detail, n = 1 }
  if #crumbs > CRUMBS then table.remove(crumbs, 1) end
end
local function crumbLines()
  local out = {}
  for i, c in ipairs(crumbs) do
    out[i] = c.clock .. " " .. c.kind .. (c.detail ~= "" and (" " .. c.detail) or "") .. (c.n > 1 and (" x" .. c.n) or "")
  end
  return out
end

-- ## Frame state
local function try(obj, m, ...)
  local fn = obj and obj[m]
  if type(fn) ~= "function" then return nil end
  local ok, r = pcall(fn, obj, ...)
  if ok then return r end
end
local function num(v) return type(v) == "number" and math.floor(v * 10 + 0.5) / 10 or v end
local function rectOf(r)
  if not (r and r.GetRect) then return "none" end
  local ok, l, b, w, h = pcall(r.GetRect, r)
  if not ok or not l then return "invalid" end
  return string.format("%.1f,%.1f %.1fx%.1f", l, b, w, h)
end
local function points(r, names)
  local out = {}
  for i = 1, try(r, "GetNumPoints") or 0 do
    local ok, pt, rel, relPt, x, y = pcall(r.GetPoint, r, i)
    if ok then
      local relName = rel and (names[rel] or try(rel, "GetObjectType") or "?") or "parent"
      out[#out + 1] = string.format("%s>%s:%s %s,%s (%s)", tostring(pt), relName, tostring(relPt), tostring(num(x)),
        tostring(num(y)), rel and rectOf(rel) or "-")
    end
  end
  return table.concat(out, " | ")
end

local function listsOf(p)
  return { feed = p.feed, groups = p.groups, other = p.other and p.other.list, sessions = p.other and p.other.sessions }
end
-- The list the page's state calls for (ActivityPage SyncLists).
local function wanted(p)
  if p.view == "other" and p.other and p.other.sessionsOn then return "sessions" end
  if p.group ~= "none" then return "groups" end
  return p.view == "other" and "other" or "feed"
end
local function drawnRows(l)
  local frames, drawn = 0, 0
  local sb = l.scrollBox
  if sb and sb.ForEachFrame then
    pcall(sb.ForEachFrame, sb, function(row)
      frames = frames + 1
      if row:IsVisible() and row.data ~= nil then drawn = drawn + 1 end
    end)
  end
  return frames, drawn
end

-- Why the wanted list is not drawn, or nil (drawn, or nothing to draw: the empty text is the right look then).
local function problem(p)
  local want = wanted(p)
  local l = listsOf(p)[want]
  if not (l and l.frame) or #(l.rows or {}) == 0 then return nil end
  if not try(l.frame, "IsVisible") then return want .. " not visible" end
  local ok, _, _, w, h = pcall(l.frame.GetRect, l.frame)
  if not ok or not w or w < 50 or h < 40 then return want .. " rect " .. rectOf(l.frame) end
  local h1 = l.headers and l.headers[1]
  if h1 and (try(h1, "GetNumPoints") or 0) == 0 then return want .. " headers unplaced" end
  if (try(l.content, "GetWidth") or 0) <= 0 then return want .. " content width 0" end
  local _, drawn = drawnRows(l)
  if drawn == 0 then return want .. " no rows drawn" end
end

local function listState(l, names)
  local fr = l.frame
  local frames, drawn = drawnRows(l)
  local h1 = l.headers and l.headers[1]
  local sb = l.scrollBox
  return {
    shown = try(fr, "IsShown"), visible = try(fr, "IsVisible"), rectValid = try(fr, "IsRectValid"),
    alpha = num(try(fr, "GetEffectiveAlpha") or try(fr, "GetAlpha")), level = try(fr, "GetFrameLevel"),
    strata = try(fr, "GetFrameStrata"), rect = rectOf(fr), points = points(fr, names),
    content = rectOf(l.content), scrollBox = rectOf(sb),
    header1 = h1 and string.format("%s pts=%d shown=%s", rectOf(h1), try(h1, "GetNumPoints") or 0, tostring(try(h1, "IsShown"))) or "none",
    rows = #(l.rows or {}), frames = frames, drawn = drawn, empty = l.empty and try(l.empty, "IsShown"),
    scroll = num(try(sb, "GetScrollPercentage")), extent = num(try(sb, "GetExtent")),
  }
end

local function snapshot(reason)
  local w = _G.AHLedgerWindow
  local S = A.UI.Skin
  local okRange, range = pcall(A.UI.Range)
  local d = {
    reason = reason, crumbs = table.concat(crumbLines(), "\n"), -- one string: the log's clean() turns array keys into strings
    window = w and string.format("shown=%s visible=%s rect=%s", tostring(try(w, "IsShown")), tostring(try(w, "IsVisible")), rectOf(w)) or "not built",
    effScale = num(try(w, "GetEffectiveScale")), uiScale = num(try(UIParent, "GetScale")),
    screen = GetPhysicalScreenSize and string.format("%dx%d", GetPhysicalScreenSize()) or nil,
    combat = InCombatLockdown and InCombatLockdown() or false,
    ahOpen = AuctionHouseFrame and try(AuctionHouseFrame, "IsShown") or false,
    skin = S and S.theme and S.theme.name, textOffset = S and S.textOffset,
    pro = A.Mode and A.Mode.Pro and A.Mode.Pro(), range = okRange and range or nil,
  }
  local view = w and w.view
  d.page = view and view.page
  local p = view and view.pages and view.pages.activity
  if p then
    d.view, d.group, d.flipsOnly = p.view, p.group, p.flipsOnly
    d.sessions = p.other and p.other.sessionsOn
    d.searching = (p.search or "") ~= ""
    d.footRows = p.footRows and #p.footRows
    d.want = wanted(p)
    d.pageFrame = string.format("%s shown=%s visible=%s", rectOf(p.frame), tostring(try(p.frame, "IsShown")), tostring(try(p.frame, "IsVisible")))
    d.bar = rectOf(p.bar) .. " | " .. points(p.bar, {})
    local names = { [w] = "window", [p.frame] = "page", [p.bar] = "bar" }
    local ls = listsOf(p)
    for k, l in pairs(ls) do names[l.frame] = k; names[l.content] = k .. ".content" end
    for k, l in pairs(ls) do d[k] = listState(l, names) end
  end
  return d
end

-- Hooks: post(tbl, name, fn) runs fn after the call (what it did: rows, syncs, refreshes); pre runs it before, so an
-- action's crumb comes ahead of the crumbs its effects leave (a page, mode, view, group or skin change).
local function post(tbl, name, fn)
  if tbl and type(tbl[name]) == "function" then hooksecurefunc(tbl, name, fn) end
end
local function pre(tbl, name, fn)
  local orig = tbl and tbl[name]
  if type(orig) ~= "function" then return end
  tbl[name] = function(...)
    pcall(fn, ...)
    return orig(...)
  end
end

-- ## Hooks on the window, once it is built (the watchdog finds it)
local function hookList(name, l)
  if not (l and l.frame) then return end
  l.frame:HookScript("OnShow", function() crumb("list", name .. " shown") end)
  l.frame:HookScript("OnHide", function() crumb("list", name .. " hidden") end)
  l.frame:HookScript("OnSizeChanged", function(_, x, y) crumb("size " .. name, string.format("%.0fx%.0f", x or 0, y or 0), true) end)
  post(l, "SetRows", function(_, rows) crumb("rows " .. name, #(rows or {}), true) end)
end

local hooked = false
local function hookWindow(w)
  if hooked or not (w.view and w.view.pages and w.view.pages.activity) then return end
  hooked = true
  w:HookScript("OnShow", function() crumb("window", "shown") end)
  w:HookScript("OnHide", function() crumb("window", "hidden") end)
  w:HookScript("OnSizeChanged", function(_, x, y) crumb("size window", string.format("%.0fx%.0f", x or 0, y or 0), true) end)
  local view, p = w.view, w.view.pages.activity
  pre(view, "SetPage", function(_, key) crumb("page", key) end)
  pre(view, "SetTrade", function(_, key) crumb("trade", key) end)
  p.frame:HookScript("OnShow", function() crumb("activity", "shown") end)
  p.frame:HookScript("OnHide", function() crumb("activity", "hidden") end)
  p.bar:HookScript("OnSizeChanged", function(_, x, y) crumb("size bar", string.format("%.0fx%.0f", x or 0, y or 0), true) end)
  pre(p, "SetView", function(_, v) crumb("view", v) end)
  pre(p, "SetGroup", function(_, g) crumb("group", g) end)
  post(p, "Refresh", function() crumb("refresh", "", true) end)
  post(p, "SyncLists", function()
    local on = {}
    for k, l in pairs(listsOf(p)) do if l.frame:IsShown() then on[#on + 1] = k end end
    table.sort(on)
    crumb("sync", (p.view or "?") .. "/" .. tostring(p.group) .. " -> " .. (#on > 0 and table.concat(on, "+") or "none"))
  end)
  pre(p.other, "SetSessions", function(_, on) crumb("sessions", on and "on" or "off") end)
  for k, l in pairs(listsOf(p)) do hookList(k, l) end
end

-- ## Hooks on the ledger and the client, from load
pre(A.Mode, "Notify", function() crumb("mode", A.Mode.Pro() and "goblinomics" or "ledger") end) -- Set notifies too
pre(A.UI.Skin, "SetTheme", function(name) crumb("skin", name) end)
pre(A.UI.Skin, "ApplyTextSize", function(offset) crumb("text size", offset) end)
pre(A.UI, "OpenPage", function(key) crumb("open page", key) end)
pre(A.Data, "Changed", function() crumb("data changed", "", true) end)
post(A, "Print", function(...)
  local parts = {}
  for i = 1, select("#", ...) do
    local ok, s = pcall(tostring, (select(i, ...)))
    parts[#parts + 1] = ok and s or "?"
  end
  crumb("print", table.concat(parts, " "))
end)
if geterrorhandler and seterrorhandler then
  local prev = geterrorhandler()
  seterrorhandler(function(msg, ...)
    crumb("lua error", msg)
    if prev then return prev(msg, ...) end
  end)
end

local ev = CreateFrame("Frame")
local EVENTS = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "PLAYER_ENTERING_WORLD", "LOADING_SCREEN_ENABLED", "LOADING_SCREEN_DISABLED",
  "MAIL_SHOW", "MAIL_CLOSED", "GET_ITEM_INFO_RECEIVED" }
for _, e in ipairs(EVENTS) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e) crumb(e, "", e == "GET_ITEM_INFO_RECEIVED") end)

-- ## Watchdog
local bad, reported = 0, false
local function check()
  local w = _G.AHLedgerWindow
  if not w then return end
  hookWindow(w)
  local view = w.view
  local p = view and view.pages and view.pages.activity
  if not (p and view.page == "activity" and w:IsVisible()) then bad = 0; return end
  local why = problem(p)
  if not why then bad, reported = 0, false; return end
  bad = bad + 1
  if bad >= 2 and not reported then
    reported = true
    ns.log("ui_blank", snapshot(why), true)
    print("|cff66ccffAHLP|r Activity list blank (" .. why .. "): snapshot logged, /reload to save it.")
  end
end
C_Timer.NewTicker(1, function()
  local ok, err = pcall(check)
  if not ok then crumb("watch error", err) end
end)

ns.topics.ui = function()
  local w = _G.AHLedgerWindow
  local p = w and w.view and w.view.pages and w.view.pages.activity
  local why = p and w.view.page == "activity" and problem(p) or nil
  ns.log("ui", snapshot(why or "manual"), true)
  print("AHLP: UI snapshot logged" .. (why and (" (" .. why .. ")") or ""))
end
