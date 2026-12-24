-- Tests for bag badges (Source/Ledger/BagBadges.lua, AGB-563): the code each way shows, the way the Bags page would
-- give an item, and the verdict cache (priced once per item, again after the bags, the AH, the records or the modules
-- change; the old way shows while it is priced again), and BetterBags' item buttons drawing them (AGB-585).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local BB, SA = A.BagBadges, A.SellAdvisor

  -- ## The codes
  eq(BB.Badge("ah").text, "AH", "the AH way")
  eq(BB.Badge("ah", "faction").text, "AH", "at a faction AH")
  eq(BB.Badge("ah", "blackwater").text, "BW", "a verdict priced at Blackwater reads BW")
  eq(BB.Badge("vendor").text, "V", "vendor")
  eq(BB.Badge("de").text, "DE", "disenchant")
  eq(BB.Badge("de", "blackwater").text, "DE", "only the AH way reads BW")
  eq(BB.Badge("keep").text, "K", "keep")
  eq(BB.Badge("destroy"), nil, "no badge for a way the Bags page does not list")
  eq(BB.Badge(nil), nil, "no way, no badge")

  -- ## The way, from what is known of an item
  local v = { best = "vendor" }
  eq(BB.ActionOf({ verdict = v }), "vendor", "the verdict's way")
  eq(BB.ActionOf({ ignored = true, kept = true, verdict = v }), nil, "an ignored item gets none, even kept")
  eq(BB.ActionOf({ skip = "openable", verdict = v }), nil, "a skipped item gets none")
  eq(BB.ActionOf({ kept = true }), "keep", "a kept item reads K without a price")
  eq(BB.ActionOf({ units = 3, held = 3, verdict = v }), "keep", "every unit held back reads K")
  eq(BB.ActionOf({ units = 3, held = 2, verdict = v }), "vendor", "part held back: the rest sells")
  eq(BB.ActionOf({}), nil, "no way pays: none")

  -- ## The settings
  eq(BB.Enabled(nil), false, "no settings: off"); eq(BB.Enabled({}), false, "off by default")
  eq(BB.Enabled({ bagBadges = true }), true, "on")
  eq(BB.Corner({}), "TOPLEFT", "top left by default")
  eq(BB.Corner({ bagBadgeCorner = "BOTTOMLEFT" }), "BOTTOMLEFT", "the chosen corner")
  eq(BB.Corner({ bagBadgeCorner = "MIDDLE" }), "TOPLEFT", "an unknown corner falls back")

  -- ## Compute: SellAdvisor's plan, kept and ignored marks and the hold-back, around the verdict
  fresh()
  local db = A.DB.Get()
  local realEval, realHeld = SA.Evaluate, SA.HeldUnits
  local seen
  SA.Evaluate = function(e) seen = e; return { best = "de" } end
  SA.HeldUnits = function() return 0 end
  local ctx = SA.Context(db, NOW)
  local function item(id, extra)
    local t = { itemID = id, link = "|cffffffff|Hitem:" .. id .. "::::::::60:::::|h[x]|h|r", count = 2 }
    for k, x in pairs(extra or {}) do t[k] = x end
    return t
  end
  eq(BB.Compute(item(500), ctx), "de", "the verdict's way")
  eq(BB.Compute(item(500, { bound = true }), ctx), "de", "a bound item is priced too")
  eq(seen.noAH, true, "a bound item is priced without the AH, as on the Bags page")
  A.Kept.Set(db, 500, true)
  eq(BB.Compute(item(500), ctx), "keep", "a kept item reads K")
  A.Kept.Set(db, 500, false)
  db.ignoredItems = { [501] = NOW }
  eq(BB.Compute(item(501), ctx), nil, "an ignored item gets none")
  eq(BB.Compute(item(502, { openable = true }), ctx), nil, "an openable item gets none")
  SA.HeldUnits = function(_, _, n) return n end
  eq(BB.Compute(item(503), ctx), "keep", "every unit held back reads K")
  SA.HeldUnits = function() return 1 end
  eq(BB.Compute(item(503), ctx), "de", "part held back: the rest sells")
  SA.Evaluate = function() return nil end
  eq(BB.Compute(item(504), ctx), nil, "no way pays: none")
  SA.Evaluate, SA.HeldUnits = realEval, realHeld

  -- ## The cache
  fresh()
  db = A.DB.Get()
  local BI = A.BagButtons
  local realCompute, realRefresh, realAfter = BB.Compute, BI.Refresh, BB.after
  local priced, redrawn, way = 0, 0, "ah"
  BB.Compute = function() priced = priced + 1; return way end
  BI.Refresh = function() redrawn = redrawn + 1 end
  local function link(id) return "|cffffffff|Hitem:" .. id .. "::::::::60:::::|h[Thing]|h|r" end
  eq(BB.Action(link(600)), nil, "off by default: no badge")
  eq(priced, 0, "nothing priced while off")
  db.settings.bagBadges = true
  BB.Apply()
  eq(BB.Action(link(600)), "ah", "priced on the first ask")
  eq(BB.Action(link(600)), "ah", "asked again"); eq(priced, 1, "the second ask is cached")
  eq(BB.Action(link(600), true), "ah", "a bound copy"); eq(priced, 2, "a bound copy has its own entry")
  way = "vendor"
  A.Events.Dispatch("BAG_UPDATE_DELAYED")
  eq(BB.Action(link(600)), "vendor", "priced again after the bags change")
  way = "de"
  A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  eq(BB.Action(link(600)), "de", "priced again when the AH opens")
  way = "keep"
  A.Data.Changed()
  eq(BB.Action(link(600)), "keep", "priced again after the records change (a kept mark)")

  -- a change prices again what the buttons showed, BB.BATCH a frame, with the old ways on them meanwhile, and redraws
  -- once when all are in; a new item is priced in the same pass
  local later = {}
  BB.after = function(_, fn) later[#later + 1] = fn end
  local function frame() table.remove(later, 1)() end
  way = "ah"
  local r0 = redrawn
  BB.Invalidate()
  eq(redrawn, r0, "a change does not redraw before the new ways are in")
  local p0 = priced
  eq(BB.Action(link(600)), "keep", "while it is priced again the old way shows")
  for id = 601, 600 + BB.BATCH do eq(BB.Action(link(id)), nil, "a new item has no badge until priced") end
  eq(priced, p0, "nothing priced in the ask")
  frame() -- the queue: 600 (asked before the change; its bound copy was not asked for BB.KEEP_GENS changes), then the new items
  eq(priced, p0 + BB.BATCH, "one batch a frame"); eq(redrawn, r0, "no redraw before the queue is done")
  frame()
  eq(priced, p0 + BB.BATCH + 1, "the rest the next frame"); eq(redrawn, r0 + 1, "one redraw when the queue is done")
  eq(#later, 0, "nothing left to do")
  eq(BB.Action(link(600)), "ah", "the new way"); eq(BB.Action(link(601)), "ah", "the new item's way")
  eq(priced, p0 + BB.BATCH + 1, "cached")

  -- a second change in the middle of a reprice (looting or selling several items): the items the first had not reached
  -- keep their old way, and the buttons redraw once, when both are priced
  way = "de"
  r0 = redrawn
  BB.Invalidate()
  frame()
  way = "vendor"
  BB.Invalidate()
  local old, none = 0, 0
  for id = 600, 600 + BB.BATCH do
    local v = BB.Action(link(id))
    if v == nil then none = none + 1 elseif v == "ah" then old = old + 1 end
  end
  if BB.Action(link(600), true) == nil then none = none + 1 end
  eq(none, 0, "no badge goes away while the second change is priced")
  eq(old >= 1, true, "an item the first reprice had not reached keeps its old way")
  while #later > 0 do frame() end
  eq(redrawn, r0 + 1, "one redraw for the two changes")
  eq(BB.Action(link(600 + BB.BATCH)), "vendor", "all priced at the newest")
  BB.after = realAfter

  -- an item no button asks for any more is priced again for BB.KEEP_GENS changes, then dropped
  p0 = priced
  for _ = 1, BB.KEEP_GENS + 2 do BB.Invalidate() end
  eq(priced - p0, (BB.BATCH + 2) * BB.KEEP_GENS, "what nobody asks for drops out")

  -- the Bags module or the setting off: no badge, and the buttons redraw to take them away
  r0 = redrawn
  A.Modules.Set("bags", false)
  eq(redrawn > r0, true, "a module change redraws")
  eq(BB.Action(link(600)), nil, "no badge with the Bags module off")
  A.Modules.Set("bags", true)
  db.settings.bagBadges = nil
  BB.Apply()
  eq(BB.Action(link(600)), nil, "no badge with the setting off")

  BB.Compute, BI.Refresh = realCompute, realRefresh
  fresh()

  -- ## BetterBags (AGB-585): its item buttons get the badge from the item data each draw gives them
  db = A.DB.Get()
  local realLibStub, realHook, realAH = LibStub, hooksecurefunc, A.Util.AH
  local ah
  A.Util.AH = function() return ah end
  BB.Compute = function() return way end
  local pending = {}
  BB.after = function(_, fn) pending[#pending + 1] = fn end
  local function settle() while #pending > 0 do table.remove(pending, 1)() end end
  function hooksecurefunc(owner, name, fn)
    local orig = owner[name]
    owner[name] = function(...) local r = orig(...); fn(...); return r end
  end
  local itemFrame = { itemProto = {}, activeItems = {} }
  local bbAddon = { GetModule = function(_, name) return name == "ItemFrame" and itemFrame or nil end }
  local ace = { GetAddon = function(_, name) return name == "BetterBags" and bbAddon or nil end }
  LibStub = function(name) return name == "AceAddon-3.0" and ace or nil end
  local function fontString()
    local fs = { shown = false }
    function fs:SetText(t) self.text = t end
    function fs:GetText() return self.text end
    function fs:SetTextColor() end
    function fs:ClearAllPoints() end
    function fs:SetPoint(p) self.point = p end
    function fs:Show() self.shown = true end
    function fs:Hide() self.shown = false end
    function fs:GetFont() return self.face or "Fonts\\ARIALN.TTF", self.size or 10, self.flags or "" end
    function fs:SetFont(face, size, flags) self.face, self.size, self.flags = face, size, flags end
    return fs
  end
  local function newItem()
    local it = setmetatable({ button = { CreateFontString = function() return fontString() end },
      frame = { IsShown = function() return true end } }, { __index = itemFrame.itemProto })
    itemFrame.activeItems[it] = true
    return it
  end
  local function data(id, bag, slot) return { bagid = bag, slotid = slot, itemInfo = { itemLink = link(id), isBound = false } } end
  local function badge(it) local fs = it.button.agbBadge; return fs and fs.shown and fs.text or nil end
  local drawn = newItem()
  drawn.currentData = data(700, 0, 1) -- drawn before the badges went on
  way = "ah"
  db.settings.bagBadges = true
  local ok = pcall(BB.Apply)
  eq(ok, true, "a BetterBags whose item buttons lack SetItemFromData: no error")
  settle()
  eq(badge(drawn), nil, "a BetterBags whose item buttons lack SetItemFromData: no badge")
  function itemFrame.itemProto:SetItemFromData(_, d) self.currentData = d end
  function itemFrame.itemProto:ResetVisuals() self.currentData = nil end
  BB.Apply(); settle()
  eq(badge(drawn), "AH", "a button BetterBags drew before the badges went on gets one")
  local it = newItem()
  it:SetItemFromData({}, data(701, 0, 2)); settle()
  eq(badge(it), "AH", "a BetterBags draw gets the badge")
  local _, size, flags = it.button.agbBadge:GetFont()
  eq(size, 8, "the badge is 20% smaller than its template")
  eq(flags, "THICKOUTLINE", "and thick-outlined, so it reads bold")
  it.button.agbBadge:Hide()
  it:SetItemFromData({}, data(701, 0, 2))
  eq(badge(it), "AH", "BetterBags drawing the button again keeps it")
  ah = "blackwater"
  way = "vendor"
  BB.Invalidate(); settle()
  eq(badge(it), "V", "a reprice redraws BetterBags' buttons")
  way = "ah"
  BB.Invalidate(); settle()
  eq(badge(it), "BW", "BW at the Blackwater AH")
  it:SetItemFromData({}, { bagid = 0, slotid = 2, isItemEmpty = true })
  eq(badge(it), nil, "an empty slot has none")
  it:SetItemFromData({}, data(701, 0, 2))
  it:ResetVisuals()
  eq(badge(it), nil, "BetterBags blanking the button takes it away")
  it:SetItemFromData({}, data(701, 0, 2))
  A.Modules.Set("bags", false)
  eq(badge(it) or badge(drawn), nil, "the Bags module off takes them away")
  A.Modules.Set("bags", true); settle()
  eq(badge(it), "BW", "back with the Bags module")
  db.settings.bagBadges = nil
  BB.Apply()
  eq(badge(it) or badge(drawn), nil, "off takes them away")
  it:SetItemFromData({}, data(701, 0, 2))
  eq(badge(it), nil, "no badge drawn while off")
  LibStub, hooksecurefunc, A.Util.AH = realLibStub, realHook, realAH
  BB.Compute, BB.after = realCompute, realAfter
  fresh()
end
