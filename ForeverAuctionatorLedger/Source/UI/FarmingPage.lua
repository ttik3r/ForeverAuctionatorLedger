-- Farming page (FAL-285, FAL-71), a Ledger-mode tab: what your own loot says about farming, in two views.
--   Gathering: four tiles (gathers, value got, gold per hour, best place), the places (zones, the arrow opens their
--     subzones) by gold per hour, and the selected place's detail: gold per hour per trip, six figures and the tabs
--     Items got, Trips and What to gather. Chips pick one gather kind.
--   Mobs & Drops: mobs by gold per kill (Near my level, Open world), the Drop finder (which mobs dropped an item, how
--     often) and the recipe drops of the mobs you killed, by price x drop rate.
-- The numbers come from Ledger/Farming.lua over the loot in the window's range and character filter, valued at today's
-- prices after the AH cut (the vendor price when the item has none). The view is remembered in settings.farmingView.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U, Q, F = A.Util, A.Query, A.Farming

local BAR_H = 24
local GAP = 4
local NEAR = 5 -- Near my level: mobs within this many levels of yours
local REBUILD = 5 -- seconds: new records rebuild the shown page at most this often (a pick rebuilds it at once)

local KIND_LABEL = { herb = L["Herbs"], ore = L["Mining"], skin = L["Skinning"], cloth = L["Cloth"], fish = L["Fishing"],
  chest = L["Chests"] }
UI.FARMING_KIND_LABEL = KIND_LABEL

local nameOf = function(id) return UI.RecordItemName({ itemID = id }) end
local function money(c) return (c and c > 0) and U.CoinsShort(math.floor(c + 0.5)) or S.Color("-", "dim") end
local function zoneName(z) return (z and z ~= "") and z or L["Unknown zone"] end
local function subName(s) return (s and s ~= "") and s or L["No subzone"] end
local function minutes(secs)
  if secs >= 3600 then return L["%s h"]:format(string.format("%.1f", secs / 3600)) end
  return L["%d min"]:format(math.floor(secs / 60 + 0.5))
end
local function pct(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end

-- Today's after-cut value of a unit: the AH value (Market.HeldValue), else the vendor price.
local function pricer(db, now)
  local M, H = A.Market, A.History
  local cache = {}
  return function(itemID, vk)
    local key = vk and M.PriceKey(itemID, vk) or tostring(itemID)
    local v = cache[key]
    if v == nil then
      v = M.HeldValue(key, now, db) or (H and H.VendorPrice and H.VendorPrice(itemID)) or 0
      cache[key] = v
    end
    return v
  end
end

-- A heading over a list: the title (uppercase, gold) and a dim note on the right.
local function heading(parent, title, note)
  local h = CreateFrame("Frame", nil, parent)
  h.title = S.Label(h, title)
  h.title:SetPoint("LEFT", h, "LEFT", 4, 0)
  h.note = S.Text(h, S.FONT_LABEL, "RIGHT", C.muted)
  h.note:SetPoint("RIGHT", h, "RIGHT", -4, 0)
  h.note:SetPoint("LEFT", h.title, "RIGHT", 8, 0)
  h.note:SetText(note or "")
  function h:Fit() self:SetHeight(math.ceil(math.max(self.title:GetStringHeight() or 12, 12)) + 6) end
  h:Fit()
  return h
end

function UI.CreateFarmingPage(parent, ctx)
  local page = { kind = nil, open = {}, sel = nil, tab = "items", near = false, openWorld = false, query = "" }
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- ## Toolbar: the view switch, and the gather kind chips (Gathering) on the right --------------------------------
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(BAR_H)
  local viewG = S.FitWidth(S.Button(bar, L["Gathering"], 84, 22, function() page:SetView("gathering") end), 84)
  viewG:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -1)
  local viewM = S.FitWidth(S.Button(bar, L["Mobs & Drops"], 100, 22, function() page:SetView("mobs") end), 100)
  viewM:SetPoint("LEFT", viewG, "RIGHT", 4, 0)
  page.viewButtons = { gathering = viewG, mobs = viewM }

  local chipHost = CreateFrame("Frame", nil, bar)
  chipHost:SetAllPoints(bar)
  local flow = S.Flow(chipHost, { gap = 4, maxLines = 1, btnH = 22 })
  local chips, chipItems = {}, {}
  page.kindChips = chips
  local function pickKind(k)
    page.kind = k
    for key, b in pairs(chips) do b:SetSelected(key == (k or "all")) end
    page.sel = nil
    page:Layout()
    page:Refresh()
  end
  local chipKeys = { "all" }
  for _, k in ipairs(F.KINDS) do chipKeys[#chipKeys + 1] = k end
  for _, k in ipairs(chipKeys) do
    local label = k == "all" and L["All"] or KIND_LABEL[k]
    local b = S.FitWidth(S.Button(chipHost, label, 40, 22, function() pickKind(k ~= "all" and k or nil) end), 40)
    b:SetSelected(k == "all")
    chips[k] = b
    chipItems[#chipItems + 1] = { b = b, label = label, selected = function() return (page.kind or "all") == k end,
      pick = function() pickKind(k ~= "all" and k or nil) end }
  end
  flow:Set(chipItems)

  -- ## Gathering ---------------------------------------------------------------------------------------------------
  local gath = CreateFrame("Frame", nil, f)
  gath:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -GAP)
  gath:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.gathering = gath
  local kpiRow, tiles = UI.KpiRow(gath, { 1, 1, 1, 1.2 }, GAP)
  for _, t in ipairs(tiles) do t:SetStyle("dense") end
  page.tiles = tiles
  kpiRow:SetPoint("TOPLEFT", gath, "TOPLEFT", 0, 0)
  kpiRow:SetPoint("TOPRIGHT", gath, "TOPRIGHT", 0, 0)

  local body = CreateFrame("Frame", nil, gath)
  body:SetPoint("TOPLEFT", kpiRow, "BOTTOMLEFT", 0, -GAP)
  body:SetPoint("BOTTOMRIGHT", gath, "BOTTOMRIGHT", 0, 0)
  local left, right = CreateFrame("Frame", nil, body), S.Panel(body)
  S.SplitH(body, { left, right }, { 1.3, 1 }, GAP, function(i) return i == 1 and 300 or 250 end)
  page.detail = right

  local whereHead = heading(left, L["Where"], L["click a place, the arrow opens it"])
  whereHead:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  whereHead:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, 0)

  local function placeTip(d, tip)
    local p = d.place
    tip:AddLine(" ")
    tip:AddLine(zoneName(p.zone) .. (d.sub and (" \194\187 " .. subName(p.subzone)) or ""), C.gold[1], C.gold[2], C.gold[3], true)
    tip:AddDoubleLine(L["Gathers"], tostring(p.gathers), 0.8, 0.8, 0.8, 1, 1, 1)
    tip:AddDoubleLine(L["Time"], minutes(p.secs), 0.8, 0.8, 0.8, 1, 1, 1)
    tip:AddDoubleLine(L["Gold/hour"], money(p.gph), 0.8, 0.8, 0.8, 1, 1, 1)
    if p.few then tip:AddLine(L["Fewer than %d gathers: the rate may not hold."]:format(F.FEW_GATHERS), C.muted[1], C.muted[2], C.muted[3], true) end
  end
  -- The name alone (the tooltip names the zone and subzone whole); the "few" flag sits in the Gathers column.
  local function whereText(d)
    local name = d.sub and ("   " .. subName(d.place.subzone)) or zoneName(d.place.zone)
    return d.sub and S.Color(name, "muted") or name
  end
  -- Where is a fixed column, so it grows to the longest place name the rows show (UI/Lists.lua list.fit); What, the
  -- top item, takes the room left, down to an icon, and abbreviates its name (the row's tooltip is that item's).
  -- When the fixed columns don't fit, at any text size (dropAnySize), Each hides first, then From (it names the gather).
  local placeCols = {
    -- a 26 px button after the cell padding: minWidth scales with the text, and at the smaller sizes it keeps room for "+"
    { key = "arrow", title = "", width = 40, minWidth = 40, kind = "button", nosort = true,
      label = function(d) if not d.sub and #d.place.subs > 0 then return page.open[d.place.zone] and "-" or "+" end end,
      click = function(d) page:Toggle(d.place.zone) end },
    { key = "where", title = L["Where"], width = 110, firstAsc = true, text = whereText },
    { key = "from", title = L["From"], width = 64, firstAsc = true, drop = 1, text = function(d)
      if d.sub then return KIND_LABEL[d.place.kind] or "" end
      local n = #d.place.subs
      return n == 1 and L["1 source"] or L["%d sources"]:format(n)
    end },
    { key = "what", title = L["What"], weight = 40, kind = "item", firstAsc = true,
      text = function(d) return d.itemID and S.ItemName(d.itemName or "?", d.itemID) or S.Color("-", "dim") end },
    { key = "gathers", title = L["Gathers"], width = 56, align = "RIGHT", text = function(d)
      return (d.place.few and (S.Color(L["few"], "orange") .. " ") or "") .. tostring(d.place.gathers)
    end },
    { key = "each", title = L["Each"], width = 60, align = "RIGHT", drop = 2, text = function(d) return money(d.place.value / d.place.gathers) end },
    { key = "gph", title = L["Gold/hour"], width = 74, align = "RIGHT", text = function(d) return money(d.place.gph) end },
  }
  local places = UI.CreateList(left, placeCols, { id = "farming.places", sortKey = "gph", sortAsc = false, rowH = 22, minFlex = 40,
    dropAnySize = true, emptyText = L["Nothing gathered with this filter yet."],
    onSort = function() page:Refresh() end,
    onClick = function(d, button) if button ~= "RightButton" then page:Select(d.place.zone, d.sub and d.place.subzone or nil) end end,
    isSelected = function(d)
      local s = page.sel
      return s ~= nil and s.zone == d.place.zone and s.sub == (d.sub and d.place.subzone or nil)
    end,
    onItemOpen = function(d) UI.OpenItem(d.itemID) end, onTooltip = placeTip })
  places.frame:SetPoint("TOPLEFT", whereHead, "BOTTOMLEFT", 0, -2)
  places.frame:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)
  page.places = places

  -- Detail: title and sparkline, six figures, the tabs and their list.
  local dTitle = S.Text(right, S.FONT, "LEFT", C.gold)
  dTitle:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -7)
  dTitle:SetWordWrap(true)
  dTitle:SetMaxLines(2)
  local spark = S.Sparkline(right, 96, 22)
  spark:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -5)
  spark:EnableMouse(true)
  spark:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(L["Gold per hour on each trip"], 1, 1, 1)
    if self.caption then GameTooltip:AddLine(self.caption, C.muted[1], C.muted[2], C.muted[3], true) end
    GameTooltip:Show()
  end)
  spark:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  dTitle:SetPoint("RIGHT", spark, "LEFT", -8, 0)
  local sparkCap = S.Text(right, S.FONT_LABEL, "RIGHT", C.muted)
  sparkCap:SetPoint("TOPRIGHT", spark, "BOTTOMRIGHT", 0, -1)
  sparkCap:SetPoint("LEFT", right, "LEFT", 10, 0)
  page.detailTitle, page.spark, page.sparkCaption = dTitle, spark, sparkCap

  -- six figures (placed by page:Layout); a value such as a long subzone name takes a second line
  local stats = {}
  for i = 1, 6 do
    local lab = S.Label(right, "", C.muted)
    local val = S.Text(right, S.FONT_SMALL, "LEFT", C.text)
    val:SetWordWrap(true)
    val:SetMaxLines(2)
    val:SetPoint("TOPLEFT", lab, "BOTTOMLEFT", 0, -1)
    stats[i] = { label = lab, value = val }
  end
  page.stats = stats

  local tabDefs = { { "items", L["Items got"] }, { "trips", L["Trips"] }, { "what", L["What to gather"] } }
  local tabs = {}
  for i, td in ipairs(tabDefs) do
    local b = S.FitWidth(S.Button(right, td[2], 60, 20, function() page:SetTab(td[1]) end), 60)
    if i > 1 then b:SetPoint("LEFT", tabs[tabDefs[i - 1][1]], "RIGHT", 4, 0) end -- the first one: page:Layout
    tabs[td[1]] = b
  end
  page.detailTabs = tabs

  local function itemRow(id, extra)
    extra.itemID, extra.itemName = id, nameOf(id)
    return extra
  end
  local itemsList = UI.CreateList(right, {
    { key = "item", title = L["Item"], weight = 40, kind = "item", firstAsc = true },
    { key = "qty", title = L["Qty"], width = 44, align = "RIGHT", text = function(d) return tostring(d.qty) end },
    { key = "each", title = L["Each"], width = 60, align = "RIGHT", text = function(d) return money(d.each) end },
    { key = "value", title = L["Worth now"], width = 70, align = "RIGHT", text = function(d) return money(d.value) end },
    { key = "share", title = L["Share"], width = 46, align = "RIGHT", text = function(d) return pct(d.share) end },
  }, { id = "farming.items", sortKey = "value", sortAsc = false, rowH = 22, emptyText = L["Nothing gathered with this filter yet."],
    onSort = function() page:RefreshDetail() end, onItemOpen = function(d) UI.OpenItem(d.itemID) end })
  local tripsList = UI.CreateList(right, {
    { key = "start", title = L["Trip"], weight = 1, firstAsc = false, text = function(d) return date("%m/%d %H:%M", d.start) end },
    { key = "secs", title = L["Min"], width = 36, align = "RIGHT", drop = 2, text = function(d) return tostring(math.floor(d.secs / 60 + 0.5)) end },
    { key = "gathers", title = L["Gathers"], width = 50, align = "RIGHT", drop = 1, text = function(d) return tostring(d.gathers) end },
    { key = "value", title = L["Value"], width = 58, align = "RIGHT", text = function(d) return money(d.value) end },
    { key = "gph", title = L["Gold/hour"], width = 66, align = "RIGHT", text = function(d) return money(d.gph) end },
  }, { id = "farming.trips", sortKey = "start", sortAsc = false, rowH = 22, minFlex = 84, emptyText = L["Nothing gathered with this filter yet."],
    onSort = function() page:RefreshDetail() end })
  local whatList = UI.CreateList(right, {
    { key = "item", title = L["Item"], weight = 40, kind = "item", nosort = true,
      text = function(d) return d.span and S.Color(L["Worth gathering elsewhere"]:upper(), "label") or nil end },
    { key = "price", title = L["Price"], width = 62, align = "RIGHT", nosort = true, text = function(d) return not d.span and money(d.price) or "" end },
    { key = "perDay", title = L["Sold/day"], width = 58, align = "RIGHT", nosort = true,
      text = function(d) return d.span and "" or d.perDay and string.format("%.1f", d.perDay) or S.Color("-", "dim") end },
    { key = "gold", title = L["Per day"], width = 70, align = "RIGHT", nosort = true, text = function(d) return not d.span and money(d.gold) or "" end },
  }, { id = "farming.what", sortKey = "none", rowH = 22, emptyText = L["Nothing gathered with this filter yet."],
    isSelected = function(d) return d.here == true end, onItemOpen = function(d) if d.itemID then UI.OpenItem(d.itemID) end end,
    onTooltip = function(d, tip)
      if d.here then tip:AddLine(L["You gathered it here."], C.green[1], C.green[2], C.green[3]) end
    end })
  local detailLists = { items = itemsList, trips = tripsList, what = whatList }
  for _, l in pairs(detailLists) do
    l.frame:SetPoint("TOPLEFT", tabs.items, "BOTTOMLEFT", -6, -4)
    l.frame:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -2, 2)
  end
  page.detailLists = detailLists

  -- ## Mobs & Drops ------------------------------------------------------------------------------------------------
  local mobsView = CreateFrame("Frame", nil, f)
  mobsView:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -GAP)
  mobsView:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.mobsView = mobsView
  local mLeft, mRight = CreateFrame("Frame", nil, mobsView), CreateFrame("Frame", nil, mobsView)
  S.SplitH(mobsView, { mLeft, mRight }, { 1, 1 }, GAP, function() return 260 end)

  local mobHead = heading(mLeft, L["Mobs by gold per kill"], L["coin + drops at today's prices"])
  mobHead:SetPoint("TOPLEFT", mLeft, "TOPLEFT", 0, 0)
  mobHead:SetPoint("TOPRIGHT", mLeft, "TOPRIGHT", 0, 0)
  local nearChip = S.FitWidth(S.Button(mLeft, L["Near my level"], 90, 20, function()
    page.near = not page.near
    page:Refresh()
  end), 90)
  nearChip:SetPoint("TOPLEFT", mobHead, "BOTTOMLEFT", 0, -2)
  nearChip:HookScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(L["Mobs within %d levels of yours. Mobs looted before their level was recorded are hidden."]:format(NEAR), 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  nearChip:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  local worldChip = S.FitWidth(S.Button(mLeft, L["Open world"], 80, 20, function()
    page.openWorld = not page.openWorld
    page:Refresh()
  end), 80)
  worldChip:SetPoint("LEFT", nearChip, "RIGHT", 4, 0)
  page.nearChip, page.worldChip = nearChip, worldChip

  local function faded(d, text) return d.mob.few and S.Color(text, "dim") or text end
  local function mobTip(d, tip)
    local m = d.mob
    tip:SetText(m.name, 1, 1, 1)
    tip:AddDoubleLine(L["Kills"], tostring(m.kills), 0.8, 0.8, 0.8, 1, 1, 1)
    tip:AddDoubleLine(L["Coin"], money(m.coin), 0.8, 0.8, 0.8, 1, 1, 1)
    tip:AddDoubleLine(L["Drops"], money(m.value), 0.8, 0.8, 0.8, 1, 1, 1)
    local top = {}
    for id, e in pairs(m.drops) do top[#top + 1] = { id = id, kills = e.kills } end
    table.sort(top, function(a, b) if a.kills ~= b.kills then return a.kills > b.kills end return a.id < b.id end)
    if #top > 0 then tip:AddLine(L["Dropped most:"], C.gold[1], C.gold[2], C.gold[3]) end
    for i = 1, math.min(3, #top) do
      tip:AddDoubleLine(nameOf(top[i].id) or "?", pct(top[i].kills / math.max(1, m.kills)), 1, 1, 1, 0.8, 0.8, 0.8)
    end
    if m.inst then tip:AddLine(L["Killed in an instance"], C.muted[1], C.muted[2], C.muted[3]) end
    if m.few then tip:AddLine(L["Fewer than %d kills: the rate may not hold."]:format(F.FEW_KILLS), C.muted[1], C.muted[2], C.muted[3], true) end
  end
  local mobs = UI.CreateList(mLeft, {
    { key = "name", title = L["Mob"], weight = 40, firstAsc = true, text = function(d)
      return faded(d, d.mob.name) .. (d.mob.few and (" " .. S.Color(L["few kills"], "orange")) or "")
    end },
    { key = "level", title = L["Lvl"], width = 36, align = "RIGHT", text = function(d) return faded(d, d.mob.level and tostring(d.mob.level) or "-") end },
    { key = "zone", title = L["Zone"], weight = 26, firstAsc = true, text = function(d) return faded(d, d.mob.zone or "-") end },
    { key = "kills", title = L["Kills"], width = 46, align = "RIGHT", text = function(d) return faded(d, tostring(d.mob.kills)) end },
    { key = "perKill", title = L["Per kill"], width = 74, align = "RIGHT", text = function(d) return money(d.mob.perKill) end },
  }, { id = "farming.mobs", sortKey = "perKill", sortAsc = false, rowH = 22, emptyText = L["No mobs match these filters."],
    onSort = function() page:Refresh() end, ownMenu = true, onTooltip = mobTip })
  mobs.frame:SetPoint("TOPLEFT", nearChip, "BOTTOMLEFT", 0, -3)
  mobs.frame:SetPoint("BOTTOMRIGHT", mLeft, "BOTTOMRIGHT", 0, 0)
  page.mobs = mobs

  -- Right column: the Drop finder over the recipe drops, half each.
  local finder, recipes = CreateFrame("Frame", nil, mRight), CreateFrame("Frame", nil, mRight)
  finder:SetPoint("TOPLEFT", mRight, "TOPLEFT", 0, 0)
  finder:SetPoint("TOPRIGHT", mRight, "TOPRIGHT", 0, 0)
  recipes:SetPoint("TOPLEFT", finder, "BOTTOMLEFT", 0, -GAP)
  recipes:SetPoint("BOTTOMRIGHT", mRight, "BOTTOMRIGHT", 0, 0)
  mRight:SetScript("OnSizeChanged", function(self, _, h) finder:SetHeight(math.max(60, math.floor(((h or 0) - GAP) * 0.55))) end)

  local findHead = heading(finder, L["Drop finder"], L["which mobs drop it"])
  findHead:SetPoint("TOPLEFT", finder, "TOPLEFT", 0, 0)
  findHead:SetPoint("TOPRIGHT", finder, "TOPRIGHT", 0, 0)
  local search = S.SearchBox(finder, L["Search an item you farm..."], function(t)
    if t ~= page.query then page.query = t; page:RefreshFinder() end
  end)
  search:SetPoint("TOPLEFT", findHead, "BOTTOMLEFT", 0, -2)
  search:SetPoint("RIGHT", finder, "RIGHT", 0, 0)
  page.searchBox = search
  local suggest = {}
  for i = 1, 3 do
    local b = S.FitWidth(S.Button(finder, "", 40, 18, function(self) page:Find(self.query) end), 40)
    if i == 1 then b:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -3) else b:SetPoint("LEFT", suggest[i - 1], "RIGHT", 4, 0) end
    b:Hide()
    suggest[i] = b
  end
  page.suggest = suggest
  local finds = UI.CreateList(finder, {
    { key = "mob", title = L["Mob"], weight = 40, nosort = true, text = function(d) return d.mob.name end },
    { key = "on", title = L["Dropped on"], width = 96, nosort = true, text = function(d) return L["%d of %d kills"]:format(d.n, d.m) end },
    { key = "rate", title = L["Rate"], width = 46, align = "RIGHT", nosort = true, text = function(d) return pct(d.rate) end },
    { key = "perKill", title = L["Per kill"], width = 70, align = "RIGHT", nosort = true, text = function(d) return money(d.perKill) end },
  }, { id = "farming.finder", sortKey = "none", rowH = 22, emptyText = L["Type an item to see which mobs dropped it, and how often."],
    ownMenu = true, onTooltip = function(d, tip) tip:SetText(d.mob.name, 1, 1, 1); tip:AddLine(nameOf(d.itemID) or "?", 0.8, 0.8, 0.8) end })
  finds.frame:SetPoint("TOPLEFT", suggest[1], "BOTTOMLEFT", 0, -3)
  finds.frame:SetPoint("BOTTOMRIGHT", finder, "BOTTOMRIGHT", 0, 0)
  page.finds = finds

  local recHead = heading(recipes, L["Recipe drops"], L["price x drop rate, best first"])
  recHead:SetPoint("TOPLEFT", recipes, "TOPLEFT", 0, 0)
  recHead:SetPoint("TOPRIGHT", recipes, "TOPRIGHT", 0, 0)
  local recipeList = UI.CreateList(recipes, {
    { key = "item", title = L["Recipe"], weight = 40, kind = "item", nosort = true },
    { key = "by", title = L["Dropped by"], weight = 26, nosort = true, text = function(d) return d.mob.name end },
    { key = "pct", title = L["Drop %"], width = 52, align = "RIGHT", nosort = true, text = function(d) return string.format("%.1f%%", d.pct) end },
    { key = "price", title = L["Price"], width = 62, align = "RIGHT", nosort = true, text = function(d) return money(d.price) end },
    { key = "perKill", title = L["Per kill"], width = 64, align = "RIGHT", nosort = true, text = function(d) return money(d.perKill) end },
  }, { id = "farming.recipes", sortKey = "none", rowH = 22, emptyText = L["No recipe drops known for the mobs you killed."],
    onItemOpen = function(d) UI.OpenItem(d.itemID) end,
    onTooltip = function(d, tip)
      tip:AddLine(L["You looted it on %d of %d kills."]:format(d.n, d.m), 0.8, 0.8, 0.8)
      tip:AddLine(L["Drop % is original Classic's data."], C.muted[1], C.muted[2], C.muted[3], true)
    end })
  recipeList.frame:SetPoint("TOPLEFT", recHead, "BOTTOMLEFT", 0, -2)
  recipeList.frame:SetPoint("BOTTOMRIGHT", recipes, "BOTTOMRIGHT", 0, 0)
  page.recipes = recipeList

  -- ## Layout ------------------------------------------------------------------------------------------------------
  function page:Layout()
    local w = bar:GetWidth() or 0
    local left = viewG:GetWidth() + 4 + viewM:GetWidth() + 12
    chipHost:SetShown(self.view ~= "mobs")
    if self.view ~= "mobs" and w > 0 then flow:Fit(w - left, { x = left, y = 1, align = "right" }) end
    kpiRow:SetHeight(S.KpiHeight("dense"))
    for _, h in ipairs({ whereHead, mobHead, findHead, recHead }) do h:Fit() end
    -- the six figures: three columns across the detail pane, two rows under the title and the sparkline; each row as
    -- tall as its tallest value, then the tabs
    local W = right:GetWidth() or 0
    local colW = math.max(60, math.floor((W - 20) / 3))
    local y = -(7 + math.max(math.ceil(dTitle:GetStringHeight() or 14), 22 + math.ceil(sparkCap:GetStringHeight() or 10))) - 4
    for r = 0, 1 do
      local rowH = 0
      for c = 1, 3 do
        local s = stats[r * 3 + c]
        s.label:ClearAllPoints()
        s.label:SetPoint("TOPLEFT", right, "TOPLEFT", 10 + (c - 1) * colW, y)
        s.label:SetWidth(colW - 6)
        s.value:SetWidth(colW - 6)
        rowH = math.max(rowH, math.ceil(s.label:GetStringHeight() or 0) + 1 + math.ceil(s.value:GetStringHeight() or 0))
      end
      y = y - rowH - (r == 0 and 4 or 6)
    end
    local first = tabs[tabDefs[1][1]]
    first:ClearAllPoints()
    first:SetPoint("TOPLEFT", right, "TOPLEFT", 10, y)
  end
  bar:SetScript("OnSizeChanged", function() page:Layout() end)
  right:HookScript("OnSizeChanged", function() page:Layout() end)
  S.OnRelayout(function() page:Layout() end)

  -- "gathering" | "mobs"; remembered in settings.farmingView.
  function page:SetView(view, noSave)
    view = view == "mobs" and "mobs" or "gathering"
    self.view = view
    if not noSave then UI.Settings().farmingView = view == "mobs" and view or nil end
    gath:SetShown(view == "gathering")
    mobsView:SetShown(view == "mobs")
    viewG:SetSelected(view == "gathering")
    viewM:SetSelected(view == "mobs")
    self:Layout()
    self:Refresh()
  end

  function page:SetTab(key)
    self.tab = key
    for k, b in pairs(tabs) do b:SetSelected(k == key) end
    for k, l in pairs(detailLists) do l.frame:SetShown(k == key) end
    self:RefreshDetail()
  end

  function page:Toggle(zone)
    self.open[zone] = not self.open[zone] or nil
    self:RefreshPlaces()
  end

  function page:Select(zone, sub)
    self.sel = { zone = zone, sub = sub }
    places:RefreshSelection()
    self:RefreshDetail()
  end

  -- The data of the range, character filter and gather kind. A pick (those, or UI.ChangedNow) rebuilds it at once; new
  -- records only every REBUILD seconds while the page shows, since a loot pickup changes the data while farming and
  -- the walk covers the whole loot history. A hidden window does nothing (LedgerView marks it dirty).
  function page:Data()
    local db, now = A.DB.Get(), time()
    local range, char, extra = UI.Range(), UI.state.char, UI.Extra()
    local rk = type(range) == "table" and ((range.start or "") .. "-" .. (range.stop or "")) or tostring(range)
    local pick = table.concat({ rk, tostring(char), tostring(self.kind), tostring(extra and extra.ah), tostring(UI.nowStamp) }, "|")
    local v, c = A.Data and A.Data.version, self.cache
    if c and c.pick == pick then
      if c.v == v then return c end
      local wait = c.at + REBUILD - GetTime()
      if wait > 0 and C_Timer and C_Timer.After then
        if not self.rebuildPending then
          self.rebuildPending = true
          C_Timer.After(wait, function()
            self.rebuildPending = false
            if f:IsVisible() then self:Refresh() end
          end)
        end
        return c
      end
    end
    local scope = Q.RealmScope(extra)
    local loot = Q.Filter(A.Archive.LootList(db), range, char, now, scope)
    Q.SortByTime(loot) -- the archive's months come in any order
    local coins = {}
    for _, r in ipairs(Q.Filter(A.Archive.OtherList(db), range, char, now, scope)) do
      if r.kind == "loot" then coins[#coins + 1] = r end
    end
    local price = pricer(db, now)
    self.cache = { pick = pick, v = v, at = GetTime(), now = now, price = price, G = F.Gathering(loot, { price = price, kind = self.kind }),
      mobs = F.Mobs(loot, coins, { price = price }) }
    return self.cache
  end

  local function sortPlaces(list, key, asc)
    local function v(p)
      if key == "where" then return p.subzone and subName(p.subzone) or zoneName(p.zone) end
      if key == "from" then return p.subzone and (KIND_LABEL[p.kind] or "") or #p.subs end
      if key == "what" then return p.top and nameOf(p.top) or "" end
      if key == "gathers" then return p.gathers end
      if key == "each" then return p.value / p.gathers end
      return p.gph
    end
    local out = { unpack(list) }
    table.sort(out, function(a, b)
      local x, y = v(a), v(b)
      if x ~= y then if asc then return x < y end return x > y end
      return (a.subzone or a.zone) < (b.subzone or b.zone)
    end)
    return out
  end

  function page:RefreshPlaces()
    if not A.DB.ready then return end
    local G = self:Data().G
    local rows = {}
    for _, z in ipairs(sortPlaces(G.places, places.sortKey, places.sortAsc)) do
      rows[#rows + 1] = itemRow(z.top, { place = z })
      if self.open[z.zone] then
        for _, s in ipairs(sortPlaces(z.subs, places.sortKey, places.sortAsc)) do rows[#rows + 1] = itemRow(s.top, { place = s, sub = true }) end
      end
    end
    for i, r in ipairs(rows) do r._i = i end
    places:SetRows(rows)
  end

  -- The tiles, the places and the detail.
  function page:RefreshGathering()
    local G = self:Data().G
    tiles[1]:Set(L["Gathers"], tostring(G.gathers), L["%s gathering"]:format(minutes(G.secs)))
    tiles[2]:Set(L["Value got"], money(G.value), L["at today's prices"])
    tiles[3]:Set(L["Gold per hour"], money(G.gph), L["while gathering"])
    if G.best then
      tiles[4]:Set(L["Best place"], zoneName(G.best.zone), L["%s an hour, %d+ gathers"]:format(U.CoinsShort(math.floor(G.best.gph)), F.FEW_GATHERS), "green")
    else
      tiles[4]:Set(L["Best place"], "-", L["needs %d+ gathers"]:format(F.FEW_GATHERS))
    end
    -- the selection: kept while its place is still there, else the best place (or the first)
    local s = self.sel
    local found = s and F.Scope(G, s.zone, s.sub)
    if not found then
      local p = G.best or G.places[1]
      self.sel = p and { zone = p.zone } or nil
    end
    self:RefreshPlaces()
    self:RefreshDetail()
  end

  function page:RefreshDetail()
    if not A.DB.ready then return end
    local D = self:Data()
    local s = self.sel
    local sc = s and F.Scope(D.G, s.zone, s.sub)
    right:SetShown(true)
    if not sc then
      dTitle:SetText(S.Color(L["Nothing gathered with this filter yet."], "muted"))
      spark:SetData({})
      spark.caption = nil
      sparkCap:SetText("")
      for _, st in ipairs(stats) do st.label:SetText(""); st.value:SetText("") end
      for _, l in pairs(detailLists) do l:SetRows({}) end
      return
    end
    dTitle:SetText(zoneName(s.zone) .. (s.sub and S.Color(" \194\187 " .. subName(s.sub), "muted") or ""))
    local series = {}
    for i, tr in ipairs(sc.trips) do series[i] = tr.gph end
    spark:SetData(series)
    local cap
    if #series < 2 then cap = L["one trip so far"]
    elseif series[1] > 0 then
      local ch = series[#series] / series[1] - 1
      cap = (ch >= 0 and L["up %s over the trips"] or L["down %s over the trips"]):format(pct(math.abs(ch)))
    end
    spark.caption = cap
    sparkCap:SetText(cap or "")
    local figures = {
      { L["Gathers"], tostring(sc.gathers) }, { L["Time"], minutes(sc.secs) }, { L["Gold/hour"], money(sc.gph) },
      { L["Value got"], money(sc.value) },
      s.sub and { L["Item"], sc.top and (nameOf(sc.top) or "?") or "-" } or { L["Best source"], sc.best and subName(sc.best) or "-" },
      { L["Last visit"], sc.last and U.Ago(D.now - sc.last) or "-" },
    }
    for i, st in ipairs(stats) do
      st.label:SetText(figures[i][1]:upper())
      st.value:SetText(figures[i][2])
    end
    self:Layout() -- a zone and subzone can take the title's second line, a long value its figure's
    local list = detailLists[self.tab]
    if self.tab == "items" then
      local rows = {}
      for _, it in ipairs(sc.items) do rows[#rows + 1] = itemRow(it.itemID, { qty = it.qty, value = it.value, each = it.each, share = it.share }) end
      Q.Sort(rows, list.sortKey == "item" and "itemName" or list.sortKey, list.sortAsc)
      for i, r in ipairs(rows) do r._i = i end
      list:SetRows(rows)
    elseif self.tab == "trips" then
      local rows = {}
      for _, tr in ipairs(sc.trips) do rows[#rows + 1] = { start = tr.start, secs = tr.secs, gathers = tr.gathers, value = tr.value, gph = tr.gph } end
      Q.Sort(rows, list.sortKey, list.sortAsc)
      for i, r in ipairs(rows) do r._i = i end
      list:SetRows(rows)
    else
      local Mk = A.Market
      local W = F.WhatToGather(D.G, sc, {
        price = function(id) return Mk.HeldValue(tostring(id), D.now, A.DB.Get()) end,
        demand = function(id)
          local ok, q = pcall(A.DealMath.Quality, id, D.now)
          return ok and q and q.demand or nil
        end })
      local rows = {}
      for _, r in ipairs(W.here) do r.here = true; rows[#rows + 1] = itemRow(r.itemID, r) end
      if #W.elsewhere > 0 then rows[#rows + 1] = { span = "item", noIcon = true } end
      for _, r in ipairs(W.elsewhere) do rows[#rows + 1] = itemRow(r.itemID, r) end
      for i, r in ipairs(rows) do r._i = i end
      list:SetRows(rows)
    end
  end

  -- The mobs under the chips, and the Drop finder and recipe drops over them.
  function page:MobRows()
    local D = self:Data()
    local lvl = UnitLevel and UnitLevel("player") or nil
    nearChip:SetLabel(lvl and L["Near my level (%d-%d)"]:format(math.max(1, lvl - NEAR), lvl + NEAR) or L["Near my level"])
    nearChip:SetSelected(self.near)
    worldChip:SetSelected(self.openWorld)
    local out = {}
    for _, m in ipairs(D.mobs) do
      local near = not self.near or (lvl and m.level and math.abs(m.level - lvl) <= NEAR)
      if near and not (self.openWorld and m.inst) then out[#out + 1] = m end
    end
    return out, D
  end

  function page:RefreshMobs()
    local list, D = self:MobRows()
    local rows = {}
    for _, m in ipairs(list) do rows[#rows + 1] = { mob = m, name = m.name, level = m.level or -1, zone = m.zone or "", kills = m.kills, perKill = m.perKill } end
    Q.Sort(rows, mobs.sortKey, mobs.sortAsc)
    for i, r in ipairs(rows) do r._i = i end
    mobs:SetRows(rows)
    self.mobList = list
    local names = F.Suggest(list, nameOf, 3)
    for i, b in ipairs(suggest) do
      b.query = names[i]
      b:SetShown(names[i] ~= nil)
      if names[i] then b:SetLabel(names[i]) end
    end
    local rrows = F.RecipeDrops(list, function(id) return D.price(id) end)
    for i, r in ipairs(rrows) do itemRow(r.itemID, r); r._i = i end
    recipeList:SetRows(rrows)
    self:RefreshFinder()
  end

  function page:RefreshFinder()
    local q = self.query or ""
    local rows = F.DropFinder(self.mobList or {}, q, nameOf)
    for i, r in ipairs(rows) do r._i = i end
    finds:SetEmptyText(q:match("%S") and L["No kills recorded that dropped \"%s\"."]:format(q)
      or L["Type an item to see which mobs dropped it, and how often."])
    finds:SetRows(rows)
  end

  -- Fill the Drop finder's box (a suggestion chip).
  function page:Find(q)
    if q then search:SetText(q) end
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local want = UI.Settings().farmingView == "mobs" and "mobs" or "gathering"
    if want ~= self.view then return self:SetView(want, true) end
    if self.view == "mobs" then self:RefreshMobs() else self:RefreshGathering() end
    self:Layout()
  end

  page.view = "gathering"
  viewG:SetSelected(true)
  mobsView:Hide()
  page:SetTab("items")
  return page
end
