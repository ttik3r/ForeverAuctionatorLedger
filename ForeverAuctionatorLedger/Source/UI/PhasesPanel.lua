-- Stats > Phases: the markers (built-in and yours), the before/after price compare around the chosen
-- marker for the watched items, and the raid-prep list (owned across alts, target, gap, cost) with a
-- button that pushes the gaps to an Auctionator shopping list. Numbers come from Ledger/Phases.lua.
-- UI.BuildPhases(page, ctx, section, H) is called by StatsPage (H = its small helpers).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local U = A.Util

local MAX_WATCHED = 15

if StaticPopupDialogs then
  local function value(self)
    local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
    return box and box:GetText() or ""
  end
  local function done(ok, why)
    if ok then A.Data.Changed() else A.Print(why) end
  end
  StaticPopupDialogs.AHLEDGER_ADD_MARKER = {
    text = "Enter the date and name, for example: 2026-12-05 Raid release",
    button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel", hasEditBox = true,
    OnAccept = function(self)
      local day, name = value(self):match("^%s*(%S+)%s+(.-)%s*$")
      done(A.Phases.Add(A.DB.Get().settings, day, name))
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs.AHLEDGER_REMOVE_MARKER = {
    text = "Remove the phase marker %s?",
    button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
    OnAccept = function(_, id) done(A.Phases.Remove(A.DB.Get().settings, id)) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs.AHLEDGER_RAID_TARGET = {
    text = "Target quantity for %s. Leave empty to use the default.",
    button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel", hasEditBox = true,
    OnAccept = function(self, id)
      local text = value(self)
      local qty = tonumber(text)
      if text:match("%S") and not qty then return A.Print("quantity must be a whole number") end
      done(A.Phases.SetTarget(A.DB.Get().settings, id, qty))
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end

function UI.BuildPhases(page, ctx, section, H)
  local P, M = A.Phases, A.Market
  local ph = section("phases")
  local idx -- chosen marker index (page-local, defaults to the latest marker that has started)

  local function settings() return A.DB.Get().settings end

  -- ## Markers and the chosen one
  H.subheading(ph, "Markers", 0, 0)
  local removeMarker = S.FitWidth(S.Button(ph, "Remove marker...", 130, 22, function(self)
    UI.OpenMenu(self, function(_, root)
      for _, marker in ipairs(P.Markers(settings())) do
        if not marker.builtin then
          root:CreateButton(marker.label, function() StaticPopup_Show("AHLEDGER_REMOVE_MARKER", marker.label, nil, marker.id) end)
        end
      end
    end)
  end), 130)
  removeMarker:SetPoint("TOPRIGHT", ph, "TOPRIGHT", 0, 0)
  local addMarker = S.FitWidth(S.Button(ph, "Add marker...", 110, 22, function()
    StaticPopup_Show("AHLEDGER_ADD_MARKER")
  end), 110)
  addMarker:SetPoint("RIGHT", removeMarker, "LEFT", -6, 0)
  local markerFS = H.textBlock(ph, S.FONT, nil, 8)
  markerFS:SetPoint("TOPLEFT", ph, "TOPLEFT", 0, -26)
  markerFS:SetPoint("TOPRIGHT", ph, "TOPRIGHT", 0, -26)
  local cycle = S.Button(ph, "Marker", 270, 22, function()
    local ms = P.Markers(settings())
    idx = ((idx or 1) % math.max(1, #ms)) + 1
    page.sections.phases.Refresh()
  end)
  cycle:SetPoint("TOPLEFT", markerFS, "BOTTOMLEFT", 0, 0)
  local cmpNote = S.Text(ph, S.FONT_DISABLE_SMALL, "LEFT")
  cmpNote:SetPoint("LEFT", cycle, "RIGHT", 8, 0)
  cmpNote:SetPoint("RIGHT", ph, "RIGHT", 0, 0)
  -- Bottom up: the buttons, the status line over the whole width, the raid prep total under the right box.
  local statusFS = H.textBlock(ph, nil, "foot", 4)
  statusFS:SetPoint("BOTTOMLEFT", ph, "BOTTOMLEFT", 0, 26)
  statusFS:SetPoint("BOTTOMRIGHT", ph, "BOTTOMRIGHT", 0, 26)
  local totalFS = H.textBlock(ph, S.FONT, "foot", 6)
  local mid = CreateFrame("Frame", nil, ph) -- the width of the section, under the marker button
  mid:SetPoint("TOPLEFT", cycle, "BOTTOMLEFT", 0, -10)
  mid:SetPoint("RIGHT", ph, "RIGHT", 0, 0)
  mid:SetHeight(1)

  -- The right table (item, owned, target, gap, cost) has more to show than the left one: it gets the larger half.
  local boxes = {}
  local function placeBoxes()
    local split = math.floor((ph:GetWidth() or 0) * 0.46)
    totalFS:ClearAllPoints()
    totalFS:SetPoint("BOTTOMLEFT", statusFS, "TOPLEFT", split + 6, 0)
    totalFS:SetPoint("BOTTOMRIGHT", statusFS, "TOPRIGHT", 0, 0)
    for rightSide, b in pairs(boxes) do
      b:ClearAllPoints()
      if rightSide then
        b:SetPoint("TOPLEFT", mid, "TOPLEFT", split + 6, 0)
        b:SetPoint("BOTTOMRIGHT", totalFS, "TOPRIGHT", 0, 0)
      else
        b:SetPoint("TOPLEFT", mid, "TOPLEFT", 0, 0)
        b:SetPoint("BOTTOMRIGHT", totalFS, "TOPLEFT", -12, 0)
      end
    end
  end
  ph:HookScript("OnSizeChanged", placeBoxes)
  local function box(rightSide, titleText)
    local b = CreateFrame("Frame", nil, ph)
    boxes[rightSide] = b
    placeBoxes()
    H.subheading(b, titleText, 0, 0)
    return b
  end

  -- ## Before / after for the watched items
  local cbox = box(false, "Before and after (7 days each side)")
  local function pctCell(v) return v and string.format("%+.0f%%", v) or "" end
  local clist = UI.CreateList(cbox, {
    { key = "itemName", title = "Item", weight = 1, kind = "item", nosort = true },
    { key = "price", title = "Price", width = 100, align = "RIGHT", nosort = true,
      text = function(r) return r.R.ok and pctCell(r.R.closePct) or S.Color("too few days", "dim") end },
    { key = "vol", drop = 1, title = "Volume", width = 58, align = "RIGHT", nosort = true,
      text = function(r) return r.R.ok and pctCell(r.R.volumePct) or "" end },
  }, { minFlex = 180, sortKey = "none", rowH = 26, onItemOpen = H.openMarket, onClick = function(d) H.openMarket(d) end,
    emptyText = "No watched items. Pin items on the Market page, or use Watch raid items.",
    onTooltip = function(r, tip)
      if r.R.ok then
        tip:AddLine("Median close: " .. U.Coins(r.R.before.close, true) .. " before, " .. U.Coins(r.R.after.close, true) .. " after", 1, 1, 1)
        if r.R.before.volume and r.R.after.volume then
          tip:AddLine(string.format("Median volume: %.0f before, %.0f after", r.R.before.volume, r.R.after.volume), 1, 1, 1)
        end
      else
        tip:AddLine(string.format("%d days before, %d days after; each side needs %d days with a recorded close.",
          r.R.before.days, r.R.after.days, P.MIN_DAYS), 0.8, 0.8, 0.8, true)
      end
    end })
  clist.frame:SetPoint("TOPLEFT", cbox, "TOPLEFT", 0, -24)
  clist.frame:SetPoint("BOTTOMRIGHT", cbox, "BOTTOMRIGHT", 0, 0)

  -- ## Raid prep
  local rbox = box(true, "Raid prep: fire resistance")
  local rlist = UI.CreateList(rbox, {
    { key = "itemName", title = "Item", weight = 1, kind = "item", nosort = true },
    { key = "owned", drop = 2, title = "Owned", width = 46, align = "RIGHT", nosort = true, text = function(r) return tostring(r.owned) end },
    { key = "target", title = "Target", width = 46, align = "RIGHT", nosort = true, text = function(r) return tostring(r.target) end },
    { key = "gap", drop = 1, title = "Gap", width = 38, align = "RIGHT", nosort = true,
      text = function(r) return r.gap > 0 and S.Color(tostring(r.gap), "orange") or S.Color("0", "dim") end },
    { key = "cost", drop = 3, title = "Cost", width = 70, align = "RIGHT", nosort = true,
      text = function(r)
        if r.gap == 0 then return "" end
        return r.price and U.CoinsShort(r.cost) or S.Color("no price", "dim")
      end },
  }, { minFlex = 180, sortKey = "none", rowH = 22, onItemOpen = H.openMarket, onClick = function(d) H.openMarket(d) end,
    emptyText = "No items",
    onTooltip = function(r, tip)
      tip:AddLine(string.format("Owned %d across your characters, target %d", r.owned, r.target), 1, 1, 1)
    end })
  rlist.frame:SetPoint("TOPLEFT", rbox, "TOPLEFT", 0, -24)
  rlist.frame:SetPoint("BOTTOMRIGHT", rbox, "BOTTOMRIGHT", 0, 0)

  local target = S.FitWidth(S.Button(ph, "Set target...", 110, 22, function(self)
    UI.OpenMenu(self, function(_, root)
      for _, r in ipairs(ph.raidRows or {}) do
        root:CreateButton(r.name, function() StaticPopup_Show("AHLEDGER_RAID_TARGET", r.name, nil, r.id) end)
      end
    end)
  end), 110)
  target:SetPoint("BOTTOMLEFT", ph, "BOTTOMLEFT", 0, 0)
  local watchBtn = S.FitWidth(S.Button(ph, "Watch raid items", 130, 22, function()
    if not A.DB.ready then return end
    local n = P.Watch(settings(), A.DB.Get(), time())
    A.Data.Changed()
    statusFS:SetText(S.Color(n > 0 and ("Pinned " .. n .. " raid items to the Market watchlist.") or "Raid items are already on the watchlist.", "green"))
  end), 130)
  watchBtn:SetPoint("BOTTOMRIGHT", ph, "BOTTOMRIGHT", 0, 0)
  local listBtn = S.FitWidth(S.Button(ph, "Create shopping list", 150, 22, function()
    local specs = P.ShoppingSpecs(ph.raidRows or {})
    if #specs == 0 then statusFS:SetText(S.Color("Nothing to buy: every target is met.", "orange")); return end
    local n, err = A.History.CreateShoppingList(P.LIST_NAME, specs)
    if n then
      A.Print(string.format("shopping list \"%s\" created in Auctionator with %d items", P.LIST_NAME, n))
      statusFS:SetText(S.Color(string.format("Created the Auctionator shopping list \"%s\" with %d items.", P.LIST_NAME, n), "green"))
    else
      A.Print("could not create the shopping list: " .. tostring(err))
      statusFS:SetText(S.Color("Could not create the shopping list: " .. tostring(err), "red"))
    end
  end), 150)
  listBtn:SetPoint("RIGHT", watchBtn, "LEFT", -6, 0)

  function ph.Refresh()
    local db, now = A.DB.Get(), time()
    local st = db.settings
    local ms = P.Markers(st)
    removeMarker:SetEnabled(st.phaseMarkers and next(st.phaseMarkers) ~= nil)
    -- markers
    local lines = {}
    for _, m in ipairs(ms) do
      lines[#lines + 1] = string.format("%s  %s  %s", date("%Y-%m-%d", m.t), S.Color(m.label, "text"),
        S.Color(m.builtin and "(built in)" or ("(" .. m.id .. ")"), "dim"))
    end
    markerFS:SetText(table.concat(lines, "\n"))
    if not idx or idx > #ms then
      idx = 1
      for i, m in ipairs(ms) do if m.t <= now then idx = i end end
    end
    local marker = ms[idx]
    cycle:SetText("Compare around: " .. P.Short(marker))
    cmpNote:SetText(marker.t > now and "Not started yet: the after side fills from that day." or "")
    if cmpNote:GetUnboundedStringWidth() > (cmpNote:GetWidth() or 0) then cmpNote:SetText("Not started yet") end
    -- compare rows for the watched items
    local list = M.Watchlist(st, db, now)
    local rows = {}
    for _, key in ipairs(list) do
      local d = M.ParseKey(key)
      if d.kind == "item" and #rows < MAX_WATCHED then
        rows[#rows + 1] = { itemName = M.NameOf(d.itemID) or ("Item " .. d.itemID), itemID = d.itemID,
          R = P.Compare(key, marker, P.DAYS, db) }
      end
    end
    clist:SetRows(rows)
    -- raid prep
    local R, T = P.RaidPrep(db, st, now, function(id) return M.CurrentPrice(tostring(id)) end, M.NameOf)
    ph.raidRows = R
    local prows = {}
    for i, r in ipairs(R) do prows[i] = { itemName = r.name, itemID = r.id, owned = r.owned, target = r.target,
      gap = r.gap, price = r.price, cost = r.cost } end
    rlist:SetRows(prows)
    if T.gapUnits == 0 then
      totalFS:SetText(S.Color("Every target is met.", "green"))
    else
      totalFS:SetText(string.format("Gap %s, cost to fill %s%s", H.plural(T.gapUnits, "unit", "units"), U.CoinsShort(T.cost),
        T.unpriced > 0 and ("  (" .. T.unpriced .. " without a price)") or ""))
    end
    listBtn:SetEnabled(T.gapUnits > 0 and A.History.CanCreateShoppingList())
  end
end
