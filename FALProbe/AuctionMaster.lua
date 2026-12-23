-- AuctionMaster next to the ledger (FAL-325; docs/research-next.md "AuctionMaster (FAL-302)"). Reads and listens
-- only: it hooks nothing AuctionMaster or the ledger owns, sends no AH query and changes no setting. All results go to
-- FAL_PROBE.am:
--   login   AuctionMaster's globals and API when this file loads (after the ledger's) and at PLAYER_LOGIN, and 10 s later
--   prices  /ahlprobe am: what its read-only API answers for three common items
--   tabs    /ahlprobe am tabs: every tab button along the AH window's bottom edge (the game's, Auctionator's,
--           AuctionMaster's, the Ledger reopen tab), with each pair that overlaps
--   panels  /ahlprobe am panels: every frame lying on the ledger's AH side panel (outermost frame of each branch)
--   bags    /ahlprobe am bags: per item button with the ledger's bag badge, every frame on it that covers the badge,
--           with AuctionMaster's bag icon setting and the badge corner
--   posts   always: per C_AuctionHouse.PostItem / PostCommodity call, the addon that made it (from the call stack) and
--           how many ledger postings of that item appeared within POST_WINDOW seconds
--   watch   /ahlprobe am watch on: every AH query call with the addon that sent it, the throttle and results events
local _, ns = ...
local log, db = ns.log, ns.db

local POST_WINDOW = 5
local RUNS_CAP, POSTS_CAP, WATCH_CAP = 20, 60, 1500
local PRICE_ITEMS = { 2589, 2770, 4306 } -- Linen Cloth, Copper Ore, Silk Cloth

local function store()
  local p = db()
  p.am = p.am or {}
  local am = p.am
  am.tabs, am.panels, am.bags, am.posts = am.tabs or {}, am.panels or {}, am.bags or {}, am.posts or {}
  am.watch = am.watch or {}
  am.watch.log = am.watch.log or {}
  return am
end
local function push(list, entry, cap)
  list[#list + 1] = entry
  while #list > cap do table.remove(list, 1) end
end
local function call(obj, m, ...)
  local f = obj and obj[m]
  if type(f) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(f, obj, ...)
  if ok then return a, b, c, d end
end
local function r1(x) return x and math.floor(x * 10 + 0.5) / 10 end

-- ## Addons and the call stack
local function addonLoaded(name)
  local C = C_AddOns
  local f = (C and C.IsAddOnLoaded) or IsAddOnLoaded
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, name)
  return ok and v and true or false
end
local function addonMeta(name, key)
  local C = C_AddOns
  local f = (C and C.GetAddOnMetadata) or GetAddOnMetadata
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, name, key)
  return ok and v or nil
end
-- The first addon folder on the call stack other than this probe ("Blizzard_AuctionHouseUI" for the game's own UI).
local function caller()
  if type(debugstack) ~= "function" then return "?", nil end
  local ok, s = pcall(debugstack, 2, 12, 0)
  if not ok or type(s) ~= "string" then return "?", nil end
  for name in s:gmatch("AddOns[/\\]([^/\\]+)[/\\]") do
    if name ~= "FALProbe" then return name end
  end
  return "?"
end

-- ## AuctionMaster's globals and API
local function apiState()
  local am = _G.AuctionMaster
  local api = type(am) == "table" and am.API or nil
  local fns = {}
  if type(api) == "table" then
    for k, v in pairs(api) do fns[#fns + 1] = tostring(k) .. ":" .. type(v) end
    table.sort(fns)
  end
  return { global = type(am), api = type(api), fns = fns,
    usualPrice = type(api) == "table" and type(api.GetUsualPrice) == "function",
    marketPrice = type(api) == "table" and type(api.GetMarketPrice) == "function",
    data = type(_G.AuctionMasterData), db = type(_G.AuctionMasterDB) }
end
local atLoad = apiState()
atLoad.loaded = addonLoaded("AuctionMaster")

local WATCHED_ADDONS = { "AuctionMaster", "Auctionator", "ForeverAuctionatorLedger", "AuctionMasterData_US",
  "AuctionMasterData_EU", "AuctionMasterData_KR", "AuctionMasterData_TW", "Baganator", "BetterBags", "Bagnon" }
local function onLogin()
  local am = store()
  local loaded = {}
  for _, n in ipairs(WATCHED_ADDONS) do loaded[n] = addonLoaded(n) end
  am.login = { t = time(), atLoad = atLoad, atLogin = apiState(), loaded = loaded,
    version = addonMeta("AuctionMaster", "Version") }
  if C_Timer and C_Timer.After then
    C_Timer.After(10, function()
      local later = apiState()
      for _, n in ipairs(WATCHED_ADDONS) do
        if n:match("^AuctionMasterData") then later[n] = addonLoaded(n) end
      end
      store().login.later = later
    end)
  end
end

local function prices()
  local api = type(_G.AuctionMaster) == "table" and _G.AuctionMaster.API or nil
  local out = { t = time() }
  if type(api) ~= "table" then return out end
  for _, id in ipairs(PRICE_ITEMS) do
    local row = {}
    for _, fn in ipairs({ "GetUsualPrice", "GetMarketPrice", "GetLowestPrice", "GetDataAge", "GetAvailableQuantity" }) do
      if type(api[fn]) == "function" then
        local ok, v = pcall(api[fn], id)
        row[fn] = ok and (type(v) == "number" and v or tostring(v)) or ("error: " .. tostring(v))
      end
    end
    out[id] = row
  end
  return out
end

-- ## Rects, in screen pixels
local function rect(r, scaleFrom)
  local l, rr, t, b = call(r, "GetLeft"), call(r, "GetRight"), call(r, "GetTop"), call(r, "GetBottom")
  if not (l and rr and t and b) then return nil end
  local s = call(r, "GetEffectiveScale") or call(scaleFrom, "GetEffectiveScale") or 1
  return { l = r1(l * s), r = r1(rr * s), t = r1(t * s), b = r1(b * s) }
end
local function overlap(a, b)
  local w = math.min(a.r, b.r) - math.max(a.l, b.l)
  local h = math.min(a.t, b.t) - math.max(a.b, b.b)
  if w > 0.5 and h > 0.5 then return r1(w), r1(h) end
end
local function isAncestor(a, f) -- a is f or one of f's parents
  local n = 0
  while f and n < 50 do
    if f == a then return true end
    f = call(f, "GetParent"); n = n + 1
  end
  return false
end
local function nameOf(f)
  return call(f, "GetName") or call(f, "GetDebugName") or "<anon>"
end
local STRATA = { WORLD = 0, BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6,
  FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
local function drawsAbove(f, ref)
  local a, b = STRATA[call(f, "GetFrameStrata") or ""] or 0, STRATA[call(ref, "GetFrameStrata") or ""] or 0
  if a ~= b then return a > b end
  return (call(f, "GetFrameLevel") or 0) > (call(ref, "GetFrameLevel") or 0)
end
local function eachFrame(fn)
  if type(EnumerateFrames) ~= "function" then return end
  local f, n = EnumerateFrames(), 0
  while f and n < 50000 do
    fn(f)
    f = EnumerateFrames(f); n = n + 1
  end
end
local function ahFrame()
  local ah = _G.AuctionHouseFrame
  if ah and call(ah, "IsVisible") then return ah end
end

-- ## Tabs: every button hanging below the AH window's bottom edge
local BUTTONS = { Button = true, CheckButton = true }
local function tabsRun()
  local ah = ahFrame()
  if not ah then print("AHLP: open the auction house first"); return end
  local ahR = rect(ah)
  local s = call(ah, "GetEffectiveScale") or 1
  local A = FAL
  local ledgerText = A and A.L and A.L["Ledger"]
  local tabs, frames = {}, {}
  eachFrame(function(f)
    if not (BUTTONS[call(f, "GetObjectType") or ""] and call(f, "IsVisible")) then return end
    local r = rect(f)
    if not r or r.t - r.b > 60 * s then return end
    local cy, cx = (r.t + r.b) / 2, (r.l + r.r) / 2
    if cy >= ahR.b or r.t < ahR.b - 45 * s or cx < ahR.l - 20 * s or cx > ahR.r + 20 * s then return end
    local text = call(f, "GetText")
    tabs[#tabs + 1] = { name = nameOf(f), text = type(text) == "string" and text or nil, rect = r,
      level = call(f, "GetFrameLevel"), strata = call(f, "GetFrameStrata"),
      ours = ledgerText ~= nil and text == ledgerText and call(f, "GetParent") == UIParent }
    frames[#tabs] = f
  end)
  local overlaps = {}
  for i = 1, #tabs do
    for j = i + 1, #tabs do
      local w, h = overlap(tabs[i].rect, tabs[j].rect)
      if w and not isAncestor(frames[i], frames[j]) and not isAncestor(frames[j], frames[i]) then
        overlaps[#overlaps + 1] = { a = tabs[i].text or tabs[i].name, b = tabs[j].text or tabs[j].name, w = w, h = h,
          top = drawsAbove(frames[i], frames[j]) and (tabs[i].text or tabs[i].name) or (tabs[j].text or tabs[j].name) }
      end
    end
  end
  table.sort(tabs, function(a, b) return a.rect.l < b.rect.l end)
  local panel = A and A.UI and A.UI.AHPanelFrame and A.UI.AHPanelFrame()
  local run = { t = time(), ah = ahR, panelShown = panel and call(panel, "IsVisible") and true or false,
    tabs = tabs, overlaps = overlaps }
  push(store().tabs, run, RUNS_CAP)
  local names = {}
  for _, t in ipairs(tabs) do names[#names + 1] = t.text or t.name end
  print("AHLP am tabs: " .. #tabs .. " tabs (" .. table.concat(names, ", ") .. "), " .. #overlaps .. " overlapping pairs")
  for _, o in ipairs(overlaps) do print("  " .. o.a .. " / " .. o.b .. ": " .. o.w .. " x " .. o.h .. " px, " .. o.top .. " on top") end
end

-- ## Panels: frames lying on the ledger's AH side panel
local function panelsRun()
  local A = FAL
  local panel = A and A.UI and A.UI.AHPanelFrame and A.UI.AHPanelFrame()
  if not (panel and call(panel, "IsVisible")) then print("AHLP: open the AH with the ledger's side panel shown first"); return end
  local pr = rect(panel)
  local hits, list = {}, {}
  eachFrame(function(f)
    if not call(f, "IsVisible") or isAncestor(f, panel) or isAncestor(panel, f) then return end
    local r = rect(f)
    if not r then return end
    local w, h = overlap(pr, r)
    if not w then return end
    hits[f] = { name = nameOf(f), parent = nameOf(call(f, "GetParent")), rect = r, w = w, h = h,
      strata = call(f, "GetFrameStrata"), level = call(f, "GetFrameLevel"), above = drawsAbove(f, panel) }
  end)
  for f, info in pairs(hits) do
    if not hits[call(f, "GetParent") or false] then list[#list + 1] = info end
  end
  table.sort(list, function(a, b) return a.w * a.h > b.w * b.h end)
  while #list > 40 do table.remove(list) end
  push(store().panels, { t = time(), panel = pr, frames = list }, RUNS_CAP)
  print("AHLP am panels: " .. #list .. " frames on the ledger panel")
  for i = 1, math.min(#list, 8) do
    local x = list[i]
    print("  " .. x.name .. " (" .. x.w .. " x " .. x.h .. " px, " .. (x.above and "drawn over it" or "under it") .. ")")
  end
end

-- ## Bags: what covers the ledger's bag badge on each item button
local function amBagSetting()
  local found = {}
  local function walk(t, depth)
    if depth > 6 or type(t) ~= "table" then return end
    for k, v in pairs(t) do
      if (k == "bagIcons" or k == "bagIconSize") and found[k] == nil and (type(v) == "string" or type(v) == "number") then
        found[k] = v
      elseif type(v) == "table" then walk(v, depth + 1) end
    end
  end
  walk(_G.AuctionMasterDB, 0)
  return found
end
local function hostOf(btn)
  local host, f, n = "?", call(btn, "GetParent"), 0
  while f and f ~= UIParent and n < 20 do
    local name = call(f, "GetName")
    if name then host = name end
    f = call(f, "GetParent"); n = n + 1
  end
  return host
end
local function bagsRun()
  local A = FAL
  local buttons, order = {}, {}
  eachFrame(function(f)
    local fs = rawget(f, "falBadge")
    if fs and call(fs, "IsShown") and call(f, "IsVisible") then
      local br = rect(fs, f)
      if br then
        buttons[f] = { badge = br, over = {}, host = hostOf(f), text = call(fs, "GetText"), corner = rawget(fs, "falCorner") }
        order[#order + 1] = f
      end
    end
  end)
  eachFrame(function(f)
    if buttons[f] or not call(f, "IsVisible") then return end
    local parent = call(f, "GetParent")
    local _, rel = call(f, "GetPoint", 1)
    local btn = (buttons[parent] and parent) or (buttons[rel] and rel)
    if not btn then return end
    local r = rect(f)
    local w, h = r and overlap(buttons[btn].badge, r)
    if not w then return end
    local b = buttons[btn].over
    b[#b + 1] = { name = nameOf(f), level = call(f, "GetFrameLevel"),
      delta = (call(f, "GetFrameLevel") or 0) - (call(btn, "GetFrameLevel") or 0), strata = call(f, "GetFrameStrata"),
      rect = r, w = w, h = h }
  end)
  local hosts, samples, overlapping = {}, {}, 0
  for _, btn in ipairs(order) do
    local b = buttons[btn]
    local hs = hosts[b.host] or { buttons = 0, overlapping = 0 }
    hosts[b.host] = hs
    hs.buttons = hs.buttons + 1
    if #b.over > 0 then
      overlapping = overlapping + 1
      hs.overlapping = hs.overlapping + 1
      if #samples < 12 then
        samples[#samples + 1] = { host = b.host, text = b.text, corner = b.corner, badge = b.badge,
          button = rect(btn), over = b.over }
      end
    end
  end
  local corner
  if A and A.BagBadges and A.BagBadges.Corner and A.DB and A.DB.Get then
    local ok, c = pcall(function() return A.BagBadges.Corner(A.DB.Get().settings) end)
    corner = ok and c or nil
  end
  local run = { t = time(), corner = corner, am = amBagSetting(), buttons = #order, overlapping = overlapping,
    hosts = hosts, samples = samples }
  push(store().bags, run, 30)
  print("AHLP am bags: badge corner " .. tostring(corner) .. ", AuctionMaster icons " .. tostring(run.am.bagIcons)
    .. " size " .. tostring(run.am.bagIconSize) .. ": " .. #order .. " badges, " .. overlapping .. " covered")
  for host, hs in pairs(hosts) do print("  " .. host .. ": " .. hs.buttons .. " badges, " .. hs.overlapping .. " covered") end
end

-- ## Posts: which addon posted, and how many ledger postings it made
local postCalls = {} -- { t, itemID }, the last few minutes
local function ledgerPostings(itemID, from, to)
  local A = FAL
  if not (A and A.DB and A.DB.ready and A.DB.Get) then return nil end
  local ok, t = pcall(function() return A.DB.Get().postings end)
  if not ok or type(t) ~= "table" then return nil end
  local n = 0
  for _, p in pairs(t) do
    if type(p) == "table" and p.itemID == itemID and type(p.t) == "number" and p.t >= from and p.t <= to then n = n + 1 end
  end
  return n
end
local function onPost(fn, loc, duration, quantity)
  local by = caller()
  local itemID
  if C_Item and C_Item.GetItemID and type(loc) == "table" then
    local ok, id = pcall(C_Item.GetItemID, loc)
    itemID = ok and id or nil
  end
  local t0 = time()
  push(postCalls, { t = t0, itemID = itemID }, 50)
  local entry = { t = t0, fn = fn, by = by, itemID = itemID, qty = quantity, duration = duration }
  push(store().posts, entry, POSTS_CAP)
  if not (C_Timer and C_Timer.After) then return end
  C_Timer.After(POST_WINDOW, function()
    local from, to = t0 - 1, t0 + POST_WINDOW
    local calls = 0
    for _, c in ipairs(postCalls) do if c.itemID == itemID and c.t >= from and c.t <= to then calls = calls + 1 end end
    entry.calls, entry.recorded = calls, ledgerPostings(itemID, from, to)
    entry.once = entry.recorded ~= nil and entry.recorded == calls
    if db().chat then print("AHLP am post by " .. by .. ": item " .. tostring(itemID) .. ", ledger postings " .. tostring(entry.recorded) .. " for " .. calls .. " post call(s)") end
  end)
end
local function hookPosts()
  if not (C_AuctionHouse and hooksecurefunc) then return end
  for _, fn in ipairs({ "PostItem", "PostCommodity" }) do
    if type(C_AuctionHouse[fn]) == "function" then
      hooksecurefunc(C_AuctionHouse, fn, function(loc, duration, quantity) pcall(onPost, fn, loc, duration, quantity) end)
    end
  end
end

-- ## Watch: AH queries per addon, the throttle and the answers
local QUERIES = { SendSearchQuery = "item", SendSellSearchQuery = "item", RefreshItemSearchResults = "item",
  RequestMoreItemSearchResults = "item", RefreshCommoditySearchResults = "item", RequestMoreCommoditySearchResults = "item",
  SendBrowseQuery = "browse", RequestMoreBrowseResults = "browse", SearchForFavorites = "browse",
  SearchForItemKeys = "browse", ReplicateItems = "replicate", QueryOwnedAuctions = "owned", QueryBids = "bids" }
local WATCH_EVENTS = { "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT", "AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED",
  "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", "AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED",
  "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
  "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
  "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE", "REPLICATE_ITEM_LIST_UPDATE",
  "OWNED_AUCTIONS_UPDATED", "UI_ERROR_MESSAGE", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }
local ANSWERS = { AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = "browse", AUCTION_HOUSE_BROWSE_RESULTS_ADDED = "browse",
  AUCTION_HOUSE_BROWSE_FAILURE = "browse", REPLICATE_ITEM_LIST_UPDATE = "replicate", OWNED_AUCTIONS_UPDATED = "owned" }

local function now() return GetTime and r1(GetTime()) or time() end
local function itemOf(v)
  if type(v) == "number" then return v end
  if type(v) == "table" and type(v.itemID) == "number" then return v.itemID end
end
local function watchOn() return store().watch.on == true end
local function watchLog(entry)
  entry.gt = now()
  push(store().watch.log, entry, WATCH_CAP)
end
local queriesHooked = false
local function hookQueries()
  if queriesHooked or not (C_AuctionHouse and hooksecurefunc) then return end
  queriesHooked = true
  for fn, kind in pairs(QUERIES) do
    if type(C_AuctionHouse[fn]) == "function" then
      hooksecurefunc(C_AuctionHouse, fn, function(a1)
        if not watchOn() then return end
        pcall(function()
          local ready = C_AuctionHouse.IsThrottledMessageSystemReady
          local okr, r = pcall(ready or function() return nil end)
          watchLog({ kind = "call", fn = fn, by = caller(), key = kind == "item" and itemOf(a1) or kind,
            ready = okr and r or nil })
        end)
      end)
    end
  end
end
local function isSecret(v)
  if type(issecretvalue) ~= "function" then return false end
  local ok, r = pcall(issecretvalue, v)
  return ok and r and true or false
end
local function onWatchEvent(e, a1, a2)
  if not watchOn() then return end
  if e == "UI_ERROR_MESSAGE" then
    if not ahFrame() then return end
    watchLog({ kind = e, errType = not isSecret(a1) and a1 or "<secret>",
      msg = (type(a2) == "string" and not isSecret(a2)) and a2 or nil })
    return
  end
  local key = ANSWERS[e] or ((e:match("SEARCH_RESULTS")) and itemOf(a1)) or nil
  watchLog({ kind = e, key = key })
end

-- Counts over the watch log: calls per addon, events per name, overlaps (a call while another addon's query waits for
-- its answer, under 10 s), and queries still waiting at the end.
function ns.amWatchSummary()
  local w = store().watch
  local calls, events, waiting, overlaps = {}, {}, {}, 0
  for _, e in ipairs(w.log) do
    if e.kind == "call" then
      calls[e.by] = (calls[e.by] or 0) + 1
      for _, q in pairs(waiting) do
        if q.by ~= e.by and e.gt - q.gt < 10 then overlaps = overlaps + 1; break end
      end
      if e.key ~= nil then waiting[e.key] = { by = e.by, gt = e.gt } end
    else
      events[e.kind] = (events[e.kind] or 0) + 1
      if e.key ~= nil then waiting[e.key] = nil end
      if e.key == "browse" then waiting.browse = nil end
    end
  end
  local left = 0
  for _ in pairs(waiting) do left = left + 1 end
  return { calls = calls, events = events, overlaps = overlaps, waiting = left, entries = #w.log }
end

local function printWatch()
  local s = ns.amWatchSummary()
  local c = {}
  for by, n in pairs(s.calls) do c[#c + 1] = by .. " " .. n end
  table.sort(c)
  print("AHLP am watch " .. (watchOn() and "on" or "off") .. ": " .. s.entries .. " entries; calls " .. table.concat(c, ", ")
    .. "; overlaps " .. s.overlaps .. "; queued " .. (s.events.AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED or 0)
    .. ", dropped " .. (s.events.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED or 0) .. "; still waiting " .. s.waiting)
end

-- ## Command and events
local function status()
  local am = store()
  am.now, am.prices = apiState(), prices()
  local l = am.login or {}
  local at = l.atLogin or {}
  print("AHLP am: AuctionMaster " .. tostring(l.version) .. ", API at login " .. tostring(at.api) .. ", GetUsualPrice "
    .. tostring(at.usualPrice) .. "; now " .. tostring(am.now.api) .. "; data " .. tostring(am.now.data))
  print("  saved: " .. #am.tabs .. " tabs, " .. #am.panels .. " panels, " .. #am.bags .. " bags runs, " .. #am.posts
    .. " posts; watch " .. (watchOn() and "on" or "off"))
end
local function posts()
  local list = store().posts
  for i = math.max(1, #list - 4), #list do
    local p = list[i]
    print("AHLP am post " .. date("%H:%M:%S", p.t) .. " " .. p.fn .. " by " .. tostring(p.by) .. ": item " .. tostring(p.itemID)
      .. ", ledger postings " .. tostring(p.recorded) .. " for " .. tostring(p.calls) .. " call(s)")
  end
end

ns.commands.am = function(rest)
  local sub, arg = (rest or ""):lower():match("^(%S*)%s*(%S*)")
  if sub == "" then status()
  elseif sub == "tabs" then tabsRun()
  elseif sub == "panels" then panelsRun()
  elseif sub == "bags" then bagsRun()
  elseif sub == "posts" then posts()
  elseif sub == "watch" then
    if arg == "on" or arg == "off" then
      store().watch.on = arg == "on"
      if arg == "on" then hookQueries() end
    end
    printWatch()
  else
    print("/ahlprobe am | am tabs | am panels | am bags | am posts | am watch [on|off]")
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
for _, e in ipairs(WATCH_EVENTS) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, e, a1, a2)
  if e == "PLAYER_LOGIN" then
    local ok, err = pcall(onLogin)
    if not ok then log("probe_error", { topic = "am", err = tostring(err) }) end
    pcall(hookPosts)
    if watchOn() then hookQueries() end
    return
  end
  local ok, err = pcall(onWatchEvent, e, a1, a2)
  if not ok then log("probe_error", { topic = "am", event = e, err = tostring(err) }) end
end)
