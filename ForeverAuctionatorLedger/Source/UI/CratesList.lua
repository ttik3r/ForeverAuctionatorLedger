-- Goblinomics Crates tool (AHL-219, WoW: Forever): two views (settings.cratesView), Ledger/Favor.lua has the rules.
--   * Crates: every Waylaid Crate with its cheapest fill at Auctionator prices, the crate's own price, the Favor a
--     sealed crate gives (learned, else estimated, else a dim dash, UI.UNKNOWN) and the gold per Favor; cheapest per Favor first.
--   * Writs: every Craftsman's Writ with the item it asks for, its price to buy or craft, the reputation (estimated) and
--     the gold per reputation point.
-- A click on a row peeks at the item (UI.PeekItem); Shift-click puts that crate's cheapest bundle (or that writ's items) on the Auctionator list "(FAL) Crates"
-- ("(FAL) Writs"); the page's To Auctionator List button puts the fills of every crate (writ) you hold.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, Q = A.Util, A.Query

local CRATE_EMPTY = L["No crate prices yet: Auctionator needs prices for the bundle items (scan or search them)"]
local WRIT_EMPTY = L["No writs known"]

-- parent: the page frame; anchor: the frame the list sits under. Returns { list, writList, frame, rows, writRows,
-- Writs() (is the Writs view up), Refresh() -> help spec, bar line, Export() -> csv, Specs() and ListName() }.
function UI.CreateCratesList(parent, anchor)
  local F = A.Favor
  local obj = { rows = {}, writRows = {} }
  local box = CreateFrame("Frame", nil, parent)
  box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -S.Compact("gap"))
  box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  box:Hide()
  local function writsOn() return UI.Settings().cratesView == "writs" end
  function obj:Writs() return writsOn() end
  local function money(v) return v and v > 0 and U.CoinsShort(math.floor(v + 0.5)) or S.Color("-", "dim") end
  local function nameOf(id) return A.Market.NameOf(id) end
  local function favorText(r)
    if not r.favor then return S.Color(UI.UNKNOWN, "dim") end
    return r.favorSource == "estimate" and S.Color("~" .. r.favor, "muted") or tostring(r.favor)
  end
  local cols = {
    -- the crate names ("Journeyman Curiosities") need less than their share; the longest fill ("16 Handful of Copper
    -- Bolts") needs the rest at the largest text and the smallest window
    { key = "itemName", title = L["Crate"], weight = 28, firstAsc = true, kind = "item",
      text = function(r) return S.ItemName(r.shortName, r.itemID) end }, -- the column says Crate: names drop "Waylaid Crate:"
    { key = "fillName", title = L["Cheapest fill"], weight = 24, firstAsc = true, text = function(r) return r.fillName or S.Color(L["no price"], "dim") end },
    { key = "fill", title = L["Fill cost"], width = 76, align = "RIGHT", text = function(r) return money(r.fill) end },
    { key = "cratePrice", drop = 2, title = L["Crate"], width = 66, align = "RIGHT", text = function(r) return money(r.cratePrice) end },
    { key = "favor", title = L["Favor"], width = 48, align = "RIGHT", text = favorText },
    { key = "perFavor", title = L["Per Favor"], width = 70, align = "RIGHT", text = function(r) return r.perFavor and money(r.perFavor) or S.Color(UI.UNKNOWN, "dim") end },
    { key = "owned", drop = 1, title = L["Have"], width = 44, align = "RIGHT", text = function(r) return r.owned > 0 and tostring(r.owned) or S.Color("-", "dim") end },
  }
  local list = UI.CreateList(box, cols, { id = "crates.crates", rowH = S.Compact("rowH"), sortKey = "perFavor", sortAsc = true,
    onSort = function() obj:Sort() end,
    onClick = UI.ActionRowClick(function(r) obj:Click(r) end),
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Line(" ")
      tip:Line(L["Fill it with any one bundle:"], "gold")
      for _, b in ipairs(r.bundles) do
        local name = (b.itemID and nameOf(b.itemID)) or b.name
        tip:Data(string.format("%d %s", b.qty, name), b.cost and U.Coins(b.cost, true) or L["no price"])
      end
      if r.favor then
        tip:Line(r.favorSource == "learned" and L["A sealed crate gave you %d Favor"]:format(r.favor)
          or L["About %d Favor (from guides; turn one in to learn the real amount)"]:format(r.favor), nil, true)
      else
        tip:Line(L["Favor not known yet: turn one in and it is learned"], nil, true)
      end
      tip:Hint("shift", UI.ShiftHint(L["put the crate and its cheapest bundle on the Auctionator List \"%s\""]:format(F.CRATE_LIST)))
    end,
    emptyText = CRATE_EMPTY })
  obj.list, obj.frame = list, box

  local function qtyText(r) return r.qtyKnown and tostring(r.qty) or S.Color("1?", "dim") end
  local wcols = {
    { key = "itemName", title = L["Deliver"], weight = 28, firstAsc = true, kind = "item" },
    { key = "prof", drop = 3, title = L["Profession"], width = 96, firstAsc = true, text = function(r) return r.prof end },
    { key = "qty", title = L["Qty"], width = 36, align = "RIGHT", text = qtyText },
    { key = "buy", drop = 2, title = L["Buy"], width = 66, align = "RIGHT", text = function(r) return money(r.buy) end },
    { key = "craft", drop = 2, title = L["Craft"], width = 66, align = "RIGHT", text = function(r) return money(r.craft) end },
    { key = "cost", title = L["Cost"], width = 70, align = "RIGHT", text = function(r) return money(r.cost) end },
    { key = "rep", title = L["Rep"], width = 44, align = "RIGHT", text = function(r) return r.rep and S.Color("~" .. r.rep, "muted") or S.Color(UI.UNKNOWN, "dim") end },
    { key = "perRep", title = L["Per rep"], width = 64, align = "RIGHT", text = function(r) return r.perRep and money(r.perRep) or S.Color(UI.UNKNOWN, "dim") end },
    { key = "owned", drop = 1, title = L["Writs"], width = 44, align = "RIGHT", text = function(r) return r.owned > 0 and tostring(r.owned) or S.Color("-", "dim") end },
  }
  local wlist = UI.CreateList(box, wcols, { id = "crates.writs", rowH = S.Compact("rowH"), sortKey = "perRep", sortAsc = true,
    onSort = function() obj:SortWrits() end,
    onClick = UI.ActionRowClick(function(r) obj:Click(r) end),
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Line(" ")
      tip:Line(L["%s writ: deliver %s %s"]:format(r.prof, r.qtyKnown and tostring(r.qty) or L["usually 1"], r.itemName), "gold", true)
      if r.how then
        tip:Line(L["Cheapest way: %s, %s each"]:format(r.how == "craft" and L["craft it"] or L["buy it"], U.Coins(r.unit, true)), nil, true)
      end
      if r.rep then tip:Line(L["About %d reputation (from Blizzard's hotfix notes)"]:format(r.rep), nil, true) end
      if not r.qtyKnown then tip:Line(L["The quantity is read from your quest log once you take the writ"], "dim", true) end
      tip:Hint("shift", UI.ShiftHint(L["put it on the Auctionator List \"%s\""]:format(F.WRIT_LIST)))
    end,
    emptyText = WRIT_EMPTY })
  obj.writList = wlist

  local chips = {}
  local function layout()
    local h = chips.crates:GetHeight()
    for _, l in ipairs({ list, wlist }) do
      l.frame:ClearAllPoints()
      l.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -(h + 6))
      l.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    end
  end
  local function showSection()
    local w = writsOn()
    chips.crates:SetSelected(not w)
    chips.writs:SetSelected(w)
    list.frame:SetShown(not w)
    wlist.frame:SetShown(w)
    layout()
  end
  chips.crates = S.FitWidth(S.Button(box, L["Crates"], 80, "compact", function() obj:SetSection("crates") end), 80)
  chips.writs = S.FitWidth(S.Button(box, L["Writs"], 80, "compact", function() obj:SetSection("writs") end), 80)
  chips.crates:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
  chips.writs:SetPoint("LEFT", chips.crates, "RIGHT", 6, 0)
  obj.chips = chips
  box:SetScript("OnShow", showSection)

  function obj:SetSection(which)
    UI.Settings().cratesView = which == "writs" and "writs" or nil
    showSection()
    if self.onSection then self.onSection() end
  end

  function obj:Sort()
    Q.Sort(self.rows, list.sortKey, list.sortAsc)
    list:SetRows(self.rows)
  end
  function obj:SortWrits()
    Q.Sort(self.writRows, wlist.sortKey, wlist.sortAsc)
    wlist:SetRows(self.writRows)
  end

  function obj:ListName() return writsOn() and F.WRIT_LIST or F.CRATE_LIST end
  function obj:Specs()
    if writsOn() then return F.WritSpecs(self.writRows, nameOf) end
    return F.CrateSpecs(self.rows, nameOf)
  end

  -- One row onto its shopping list: a crate's cheapest bundle, a writ's items.
  function obj:Click(r)
    local writ = r.writID ~= nil
    local specs = writ and F.WritSpecs({ r }, nameOf, true) or F.CrateSpecs({ r }, nameOf, true, true)
    local listName = writ and F.WRIT_LIST or F.CRATE_LIST
    if #specs == 0 then
      A.Print(L["Not added: no bundle of this crate has an Auctionator price yet."])
    else
      local names, err = {}, nil
      for _, spec in ipairs(writ and { specs[1] } or specs) do -- a crate: itself, then its cheapest bundle
        local n, why = A.History.AddToShoppingList(listName, spec)
        if n then names[#names + 1] = spec.searchString else err = why end
      end
      if #names > 0 then
        A.Print(L["Added %s to \"%s\""]:format(table.concat(names, ", "), listName))
      else
        A.Print(L["Not added: %s"]:format(tostring(err)))
      end
    end
  end

  function obj:Refresh()
    if writsOn() then return self:RefreshWrits() end
    local db, now = A.DB.Get(), time()
    local rows = F.Crates(db, now)
    local ranked, held = 0, 0
    for _, r in ipairs(rows) do
      local c = A.CrateData.CRATES[r.crateID]
      r.itemName = nameOf(r.crateID) or (c and ("Waylaid Crate: " .. A.CrateData.TIERS[c.tier] .. " " .. c.kind)) or L["Item %s"]:format(r.crateID)
      r.shortName = r.itemName:gsub("^Waylaid Crate:%s*", "")
      r.fillName = r.best and string.format("%d %s", r.best.qty, (r.best.itemID and nameOf(r.best.itemID)) or r.best.name) or nil
      if r.perFavor then ranked = ranked + 1 end
      held = held + (r.owned or 0)
    end
    self.rows = rows
    self:Sort()
    local status, tips = {}, {}
    if held > 0 then tips[1] = L["You hold %d; To Auctionator List puts their fills."]:format(held) end
    local spec = {
      title = L["Crates"],
      status = status,
      intro = L["Cheapest fill per crate, by gold per Favor. %d of %d priced."]:format(ranked, #rows),
      sections = {
        { heading = L["How it is ranked"], rows = {
          { formula = L["Per Favor = (fill + crate price) / Favor"] },
          { term = "~", text = L["guide estimate until you turn one in."] },
          { term = "?", text = L["unknown."] },
          L["Sale values are net of the AH cut; costs are what you pay."],
        } },
        { heading = L["Clicks"], rows = {
          { key = "shift", text = L["put the crate and its fill on the Auctionator List"] },
          { key = "right", text = L["open the item menu"] },
        } },
        { heading = L["Tips"], rows = tips },
      },
    }
    return spec
  end

  function obj:RefreshWrits()
    local db, now = A.DB.Get(), time()
    local rows = F.Writs(db, now)
    local priced, held = 0, 0
    for _, r in ipairs(rows) do
      r.itemName = nameOf(r.itemID) or r.name
      if r.perRep then priced = priced + 1 end
      held = held + (r.owned or 0)
    end
    self.writRows = rows
    self:SortWrits()
    local status, tips = {}, {}
    if held > 0 then tips[1] = L["You hold %d; To Auctionator List puts their items."]:format(held) end
    local spec = {
      title = L["Crates"],
      status = status,
      intro = L["Each writ at the cheaper of AH price and craft cost. %d of %d priced."]:format(priced, #rows),
      sections = {
        { heading = L["How it is ranked"], rows = {
          { formula = L["Per rep = cost / reputation (~ from Blizzard's hotfix notes)"] },
          L["Quantity comes from your quest log once you take it (1? until then)."],
        } },
        { heading = L["Clicks"], rows = {
          { key = "shift", text = L["put its items on the Auctionator List"] },
          { key = "right", text = L["open the item menu"] },
        } },
        { heading = L["Tips"], rows = tips },
      },
    }
    return spec
  end

  function obj:Export()
    if writsOn() then
      local out = {}
      for _, r in ipairs(self.writRows) do
        out[#out + 1] = { r.itemName, r.prof, r.qty, r.qtyKnown and "quest log" or "usually", r.buy or "", r.craft or "", r.cost or "",
          r.rep or "", r.perRep and math.floor(r.perRep + 0.5) or "", r.owned }
      end
      return Q.CSV({ "Deliver", "Profession", "Qty", "Qty from", "Buy", "Craft", "Cost", "Rep (est.)", "Per rep", "Writs held" }, out)
    end
    local out = {}
    for _, r in ipairs(self.rows) do
      out[#out + 1] = { r.itemName, r.fillName or "", r.fill or "", r.cratePrice or "", r.favor or "", r.favorSource or "",
        r.perFavor and math.floor(r.perFavor + 0.5) or "", r.owned }
    end
    return Q.CSV({ "Crate", "Cheapest fill", "Fill cost", "Crate price", "Favor", "Favor from", "Per Favor", "Held" }, out)
  end

  return obj
end
