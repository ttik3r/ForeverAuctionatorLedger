-- Goblinomics Crates tool (AHL-219, WoW: Forever): two views (settings.cratesView), Ledger/Favor.lua has the rules.
--   * Crates: every Waylaid Crate with its cheapest fill at Auctionator prices, the crate's own price, the Favor a
--     sealed crate gives (learned, else estimated, else "?") and the gold per Favor; cheapest per Favor first.
--   * Writs: every Craftsman's Writ with the item it asks for, its price to buy or craft, the reputation (estimated) and
--     the gold per reputation point.
-- A row click puts that crate's cheapest bundle (or that writ's items) on the Auctionator shopping list "Ledger Crates"
-- ("Ledger Writs"); the page's Create shopping list button puts the fills of every crate (writ) you hold.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local U, Q = A.Util, A.Query

local CRATE_EMPTY = "No crate prices yet: Auctionator needs prices for the bundle items (scan or search them)"
local WRIT_EMPTY = "No writs known"

-- parent: the page frame; anchor: the frame the list sits under. Returns { list, writList, frame, rows, writRows,
-- Writs() (is the Writs view up), Refresh() -> info text, Export() -> csv, Specs() and ListName() }.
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
    if not r.favor then return S.Color("?", "dim") end
    return r.favorSource == "estimate" and S.Color("~" .. r.favor, "muted") or tostring(r.favor)
  end
  local cols = {
    { key = "itemName", title = "Crate", weight = 30, firstAsc = true, kind = "item",
      text = function(r) return S.ItemName(r.shortName, r.itemID) end }, -- the column says Crate: names drop "Waylaid Crate:"
    { key = "fillName", title = "Cheapest fill", weight = 22, firstAsc = true, text = function(r) return r.fillName or S.Color("no price", "dim") end },
    { key = "fill", title = "Fill cost", width = 76, align = "RIGHT", text = function(r) return money(r.fill) end },
    { key = "cratePrice", drop = 2, title = "Crate", width = 66, align = "RIGHT", text = function(r) return money(r.cratePrice) end },
    { key = "favor", title = "Favor", width = 48, align = "RIGHT", text = favorText },
    { key = "perFavor", title = "Per Favor", width = 70, align = "RIGHT", text = function(r) return r.perFavor and money(r.perFavor) or S.Color("?", "dim") end },
    { key = "owned", drop = 1, title = "Have", width = 44, align = "RIGHT", text = function(r) return r.owned > 0 and tostring(r.owned) or S.Color("-", "dim") end },
  }
  local msg -- result of the last click, shown in the info line until the next refresh
  local list = UI.CreateList(box, cols, { id = "crates.crates", rowH = S.Compact("rowH"), sortKey = "perFavor", sortAsc = true,
    onSort = function() obj:Sort() end,
    onClick = function(r) obj:Click(r) end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine("Fill it with any one bundle:", 1, 0.82, 0)
      for _, b in ipairs(r.bundles) do
        local name = (b.itemID and nameOf(b.itemID)) or b.name
        tip:AddDoubleLine(string.format("%d %s", b.qty, name), b.cost and U.Coins(b.cost, true) or "no price", 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
      end
      if r.favor then
        tip:AddLine(r.favorSource == "learned" and string.format("A sealed crate gave you %d Merchant's Favor", r.favor)
          or string.format("About %d Merchant's Favor (from guides; turn one in to learn the real amount)", r.favor), 0.8, 0.8, 0.8, true)
      else
        tip:AddLine("Favor not known yet: turn one in and it is learned", 0.8, 0.8, 0.8, true)
      end
      tip:AddLine("Click: put the cheapest bundle on the Auctionator shopping list \"" .. F.CRATE_LIST .. "\"", 0.5, 0.8, 1, true)
    end,
    emptyText = CRATE_EMPTY })
  obj.list, obj.frame = list, box

  local function qtyText(r) return r.qtyKnown and tostring(r.qty) or S.Color("1?", "dim") end
  local wcols = {
    { key = "itemName", title = "Deliver", weight = 28, firstAsc = true, kind = "item" },
    { key = "prof", drop = 3, title = "Profession", width = 96, firstAsc = true, text = function(r) return r.prof end },
    { key = "qty", title = "Qty", width = 36, align = "RIGHT", text = qtyText },
    { key = "buy", drop = 2, title = "Buy", width = 66, align = "RIGHT", text = function(r) return money(r.buy) end },
    { key = "craft", drop = 2, title = "Craft", width = 66, align = "RIGHT", text = function(r) return money(r.craft) end },
    { key = "cost", title = "Cost", width = 70, align = "RIGHT", text = function(r) return money(r.cost) end },
    { key = "rep", title = "Rep", width = 44, align = "RIGHT", text = function(r) return r.rep and S.Color("~" .. r.rep, "muted") or S.Color("?", "dim") end },
    { key = "perRep", title = "Per rep", width = 64, align = "RIGHT", text = function(r) return r.perRep and money(r.perRep) or S.Color("?", "dim") end },
    { key = "owned", drop = 1, title = "Writs", width = 44, align = "RIGHT", text = function(r) return r.owned > 0 and tostring(r.owned) or S.Color("-", "dim") end },
  }
  local wlist = UI.CreateList(box, wcols, { id = "crates.writs", rowH = S.Compact("rowH"), sortKey = "perRep", sortAsc = true,
    onSort = function() obj:SortWrits() end,
    onClick = function(r) obj:Click(r) end,
    onTooltip = function(r, tip)
      tip:AddLine(" ")
      tip:AddLine(string.format("%s writ: deliver %s %s", r.prof, r.qtyKnown and tostring(r.qty) or "usually 1", r.itemName), 1, 0.82, 0, true)
      if r.how then
        tip:AddLine(string.format("Cheapest way: %s, %s each", r.how == "craft" and "craft it" or "buy it", U.Coins(r.unit, true)), 0.8, 0.8, 0.8, true)
      end
      tip:AddLine(string.format("About %d reputation (from guides)", r.rep or 0), 0.8, 0.8, 0.8, true)
      if not r.qtyKnown then tip:AddLine("The quantity is read from your quest log once you take the writ", 0.6, 0.6, 0.6, true) end
      tip:AddLine("Click: put it on the Auctionator shopping list \"" .. F.WRIT_LIST .. "\"", 0.5, 0.8, 1, true)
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
  chips.crates = S.FitWidth(S.Button(box, "Crates", 80, 24, function() obj:SetSection("crates") end), 80)
  chips.writs = S.FitWidth(S.Button(box, "Writs", 80, 24, function() obj:SetSection("writs") end), 80)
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
    local specs = writ and F.WritSpecs({ r }, nameOf, true) or F.CrateSpecs({ r }, nameOf, true)
    local listName = writ and F.WRIT_LIST or F.CRATE_LIST
    if #specs == 0 then
      msg = S.Color("Not added: no bundle of this crate has an Auctionator price yet.", "orange")
    else
      local n, err = A.History.AddToShoppingList(listName, specs[1])
      if n then
        A.Print(string.format("%s added to the Auctionator shopping list \"%s\"", specs[1].searchString, listName))
        msg = S.Color(string.format("Added %s to the shopping list \"%s\".", specs[1].searchString, listName), "green")
      else
        msg = S.Color("Not added: " .. tostring(err), "orange")
      end
    end
    if self.onMessage then self.onMessage(msg) end
  end

  function obj:Refresh()
    if writsOn() then return self:RefreshWrits() end
    local db, now = A.DB.Get(), time()
    local rows = F.Crates(db, now)
    local ranked, held = 0, 0
    for _, r in ipairs(rows) do
      local c = A.CrateData.CRATES[r.crateID]
      r.itemName = nameOf(r.crateID) or (c and ("Waylaid Crate: " .. A.CrateData.TIERS[c.tier] .. " " .. c.kind)) or ("Item " .. r.crateID)
      r.shortName = r.itemName:gsub("^Waylaid Crate:%s*", "")
      r.fillName = r.best and string.format("%d %s", r.best.qty, (r.best.itemID and nameOf(r.best.itemID)) or r.best.name) or nil
      if r.perFavor then ranked = ranked + 1 end
      held = held + (r.owned or 0)
    end
    self.rows = rows
    self:Sort()
    local text = string.format("The cheapest bundle for each Waylaid Crate at Auctionator prices, and the gold each Merchant's Favor costs (fill + the crate's own price) / Favor. Favor is learned when you turn a crate in; until then it is a guide estimate (~), or ? when unknown. %d of %d crates priced. Click a row: its fill on a shopping list.",
      ranked, #rows)
    local short = string.format("%d of %d crates priced, cheapest gold per Favor first. Click: list its fill.", ranked, #rows)
    if held > 0 then text = text .. string.format(" You hold %d; Create shopping list puts their fills.", held) end
    if msg then text = text .. "\n" .. msg; short = msg; msg = nil end
    return text, short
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
    local text = string.format("Every Craftsman's Writ: the item it asks for at the cheaper of its Auctionator price and its craft cost (your cached recipes), and the gold per reputation point (reputation from guides, ~). The quantity is read from your quest log once you take the writ (1? until then). %d of %d priced. Click a row: its items on a shopping list.",
      priced, #rows)
    local short = string.format("%d of %d writs priced, cheapest gold per rep first. Click: list its items.", priced, #rows)
    if held > 0 then text = text .. string.format(" You hold %d; Create shopping list puts their items.", held) end
    if msg then text = text .. "\n" .. msg; short = msg; msg = nil end
    return text, short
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
