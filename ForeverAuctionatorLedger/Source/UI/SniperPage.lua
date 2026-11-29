-- Sniper page: what is worth buying right now. Hosts, for now:
--   * a placeholder panel (page.scan) where the listings scan will live: it searches the watchlist and
--     shows listings below market value (not built yet);
--   * Restock mode: items you sell well that are short of the stock level and priced at or below a
--     share of their market value (Ledger/Restock.lua), as an Auctionator shopping list;
--   * Crafts mode: cached recipes by profit (Ledger/Crafting.lua) and a shopping list of the missing
--     materials. Temporary here: it moves to the profession window later.
-- Prices are compared with the market value (Market.ComputeValue), never with your own averages.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U, R, M = A.Query, A.Util, A.Restock, A.Market
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local SCAN_H = 58

function UI.CreateSniperPage(parent, ctx)
  local page = { rows = {} }
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Scan placeholder: the seam for the listings scan. page.scan is the panel to fill.
  local scan = S.Panel(f)
  scan:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  scan:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  scan:SetHeight(SCAN_H)
  page.scan = scan
  local scanBtn = S.ActionButton(scan, "Scan", 90, 24, function() end)
  scanBtn:SetPoint("RIGHT", scan, "RIGHT", -12, 0)
  scanBtn:SetEnabled(false)
  page.scanButton = scanBtn
  local scanTitle = S.Text(scan, S.FONT_NORMAL, "LEFT", C.accent)
  scanTitle:SetPoint("TOPLEFT", scan, "TOPLEFT", 12, -10)
  scanTitle:SetText("Scan for deals")
  local scanText = S.Text(scan, S.FONT_SMALL, "LEFT", C.muted)
  scanText:SetPoint("TOPLEFT", scanTitle, "BOTTOMLEFT", 0, -4)
  scanText:SetPoint("RIGHT", scanBtn, "LEFT", -12, 0)
  scanText:SetWordWrap(true)
  scanText:SetText("Coming soon: one click searches your watchlist at the Auction House and lists what is for sale below market value, with the profit after the AH cut.")

  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", scan, "BOTTOMLEFT", 0, -8)
  bar:SetPoint("TOPRIGHT", scan, "BOTTOMRIGHT", 0, -8)
  bar:SetHeight(30)
  local create = S.ActionButton(bar, "Create shopping list", 150, 24, function() page:CreateList() end) -- primary action
  create:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  local modes = {}
  for i, m in ipairs({ { "restock", "Restock" }, { "crafts", "Crafts" } }) do
    local b = S.Button(bar, m[2], 70, 24, function() page:SetMode(m[1]) end)
    if i == 1 then b:SetPoint("LEFT", bar, "LEFT", 0, 0) else b:SetPoint("LEFT", modes.restock, "RIGHT", 4, 0) end
    modes[m[1]] = b
  end
  page.modes = modes
  local info = S.Text(bar, S.FONT_SMALL, "LEFT", C.muted)
  info:SetWordWrap(true)
  info:SetPoint("LEFT", modes.crafts, "RIGHT", 12, 0)
  info:SetPoint("RIGHT", create, "LEFT", -12, 0)
  info:SetHeight(30)
  page.info = info

  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local function perDay(r)
    return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or S.Color("-", "dim")
  end
  local function dim(v) return v and v > 0 and tostring(v) or S.Color("-", "dim") end
  local function openMarket(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end

  local cols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "value", title = "Market value", width = 84, align = "RIGHT", text = function(r) return money(r.value) end },
    { key = "current", title = "Current price", width = 84, align = "RIGHT", text = function(r) return money(r.current) end },
    { key = "vsValue", title = "vs value", width = 60, align = "RIGHT",
      text = function(r) return S.Color(string.format("%+.0f%%", (r.current / r.value - 1) * 100), "green") end },
    { key = "target", title = "Target buy", width = 84, align = "RIGHT",
      text = function(r) return S.Color(U.CoinsShort(r.target), "gold") end },
    { key = "profit", title = "Profit / unit", width = 84, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "held", title = "Held", width = 50, align = "RIGHT", text = function(r) return r.held and tostring(r.held) or S.Color("-", "dim") end },
    { key = "listed", title = "Listed", width = 50, align = "RIGHT", text = function(r) return dim(r.listed) end },
    { key = "need", title = "Need", width = 50, align = "RIGHT",
      text = function(r) return r.need and S.Color(tostring(r.need), "gold") or S.Color("-", "dim") end },
    { key = "saleRate", title = "Sale rate", width = 100, kind = "bar", value = function(r) return r.saleRate end },
    { key = "perDay", title = "/day", width = 46, align = "RIGHT", text = perDay },
  }
  local list = UI.CreateList(f, cols, { sortKey = "profit", sortAsc = false, onSort = function() page:Refresh() end,
    onClick = openMarket, onItemOpen = openMarket,
    onTooltip = function(d, tip)
      tip:AddLine(" ")
      tip:AddLine(string.format("Market value %s. After the AH cut you get %s per unit; the list buys at up to %s (%.0f%% of value).",
        U.Coins(d.value, true), U.Coins(d.afterCut, true), U.Coins(d.target, true), d.below * 100), 0.8, 0.8, 0.8, true)
    end,
    emptyText = "Nothing below market value right now: items need a 50% sale rate, 3 or more sold in this range and a price history" })
  list.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.list = list

  -- Crafts: one row per cached recipe with a known price for its materials and product.
  local function pct(v) return v and string.format("%+.0f%%", v * 100) or S.Color("-", "dim") end
  local ccols = {
    { key = "itemName", title = "Product", weight = 30, firstAsc = true, kind = "item" },
    { key = "cost", title = "Materials", width = 88, align = "RIGHT", text = function(r) return money(r.cost) end },
    { key = "sell", title = "Sells for", width = 88, align = "RIGHT", text = function(r) return money(r.sell) end },
    { key = "profit", title = "Profit", width = 88, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "margin", title = "Margin", width = 60, align = "RIGHT",
      text = function(r) return r.margin and S.Color(pct(r.margin), r.profit >= 0 and "green" or "red") or pct(nil) end },
    { key = "canCraft", title = "Make", width = 56, align = "RIGHT",
      text = function(r) return r.canCraft > 0 and S.Color(tostring(r.canCraft), "gold") or S.Color("0", "dim") end },
    { key = "saleRate", title = "Sale rate", width = 100, kind = "bar", value = function(r) return r.saleRate end },
    { key = "perDay", title = "/day", width = 50, align = "RIGHT", text = perDay },
  }
  local clist = UI.CreateList(f, ccols, { sortKey = "profit", sortAsc = false, onSort = function() page:Refresh() end,
    onClick = function(d) ctx.Go("market", tostring(d.itemID)) end,
    onItemOpen = function(d) ctx.Go("market", tostring(d.itemID)) end,
    onTooltip = function(d, tip)
      local names = {}
      for _, src in ipairs(d.sources or {}) do names[#names + 1] = A.Crafting.SOURCE_LABEL[src] or src end
      tip:AddLine(" ")
      tip:AddLine((d.recipe.p and (d.recipe.p .. ": ") or "") .. #d.recipe.r .. " materials, " .. d.recipe.q .. " per craft", 0.8, 0.8, 0.8)
      if #names > 0 then tip:AddLine("Prices from " .. table.concat(names, ", "), 0.6, 0.6, 0.6) end
    end,
    emptyText = "No recipes cached yet: open each profession window once" })
  clist.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  clist.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  clist.frame:Hide()
  page.clist = clist

  local function mode() return UI.Settings().sniperMode == "crafts" and "crafts" or "restock" end

  function page:SetMode(m)
    UI.Settings().sniperMode = m
    self:Refresh()
  end

  local function held(r)
    if not (r.itemID and C_Item and C_Item.GetItemCount) then return nil end
    local ok, n = pcall(C_Item.GetItemCount, r.itemID, true) -- bags and bank
    return ok and n or nil
  end

  local function currentOf(id) return id and (H.Current(id) or H.PriceByKey(tostring(id))) or nil end

  function page:Candidates()
    local db, now = A.DB.Get(), time()
    local rows = Q.Items(db, UI.Range(), UI.state.char, now, ctx.Extra(), "net", false)
    local nameToID = {}
    for _, it in ipairs(select(2, M.OurItems(db, now))) do
      if it.itemID and it.name then nameToID[it.name] = it.itemID end
    end
    for _, r in ipairs(rows) do r.itemID = r.itemID or nameToID[r.itemName] end
    local cands = R.Candidates(rows, function(r) return M.FairPrice(r.itemID, now) end,
      function(r) return currentOf(r.itemID) end, { below = R.Below(UI.Settings()) })
    -- Units still listed on the AH count as stock: an item you just posted is not "out".
    local listed = Q.ListedQty(db, now, UI.state.char, ctx.Extra())
    local function listedOf(r) return (r.itemID and listed.byID[r.itemID]) or listed.byName[r.itemName] or 0 end
    cands = R.Short(cands, function(c) return (held(c) or 0) + listedOf(c) end, R.Level(UI.Settings()))
    for _, c in ipairs(cands) do c.listed = listedOf(c); c.held = math.max(0, c.held - c.listed) end
    return Q.Sort(cands, list.sortKey, list.sortAsc)
  end

  -- "worth 12g in 8 items" for everything we trade that is in bags or bank, at market value.
  function page:StockText()
    local db, now = A.DB.Get(), time()
    local items = select(2, M.OurItems(db, now))
    local S2 = R.StockValue(items, held, function(it) return M.FairPrice(it.itemID, now) end)
    if S2.items == 0 then return "none" end
    return string.format("worth %s in %d %s", U.CoinsShort(S2.value), S2.items, S2.items == 1 and "item" or "items")
  end

  local function heldOfID(id)
    if not (C_Item and C_Item.GetItemCount) then return 0 end
    local ok, n = pcall(C_Item.GetItemCount, id, true)
    return ok and n or 0
  end

  function page:CraftRows()
    local db, now = A.DB.Get(), time()
    local items = Q.Items(db, "all", UI.state.char, now, ctx.Extra(), "net", false)
    local src = A.Crafting.DefaultSources(db)
    local rows = A.Crafting.Rows(db, A.Crafting.PriceChain(src), items, heldOfID, function(id) return M.NameOf(id) end,
      A.Crafting.PriceChain(src, A.Crafting.SELL_ORDER))
    return Q.Sort(rows, clist.sortKey, clist.sortAsc)
  end

  function page:CraftInfo()
    local n = A.Crafting.Count(A.DB.Get())
    local loaded = A.Mastercraft.Loaded()
    local where = loaded and "known recipes from Mastercraft plus any profession window you open"
      or "open each profession window to add more"
    return string.format("%d recipes (%s). Materials at the current price, the product at market value. The list asks for %d crafts of the top profitable recipes.",
      n, where, A.Crafting.Batch(UI.Settings()))
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local crafts = mode() == "crafts"
    list.frame:SetShown(not crafts)
    clist.frame:SetShown(crafts)
    modes.restock:SetSelected(not crafts)
    modes.crafts:SetSelected(crafts)
    if crafts then
      self.rows = self:CraftRows()
      clist:SetRows(self.rows)
      info:SetText(self:CraftInfo())
      local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
      create:SetEnabled(#missing > 0 and H.CanCreateShoppingList())
      return
    end
    self.rows = self:Candidates()
    list:SetRows(self.rows)
    info:SetText(string.format("Items you sell well, priced at or below %.0f%% of market value (14-day median), with fewer than %d on hand (bags, bank, listed). The list asks for the missing amount. Stock on hand: %s.",
      R.Below(UI.Settings()) * 100, R.Level(UI.Settings()), self:StockText()))
    create:SetEnabled(#self.rows > 0 and H.CanCreateShoppingList())
  end

  function page:CreateCraftList()
    local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
    local specs, skipped = A.Crafting.ShoppingSpecs(missing, function(id) return M.NameOf(id) end)
    if #specs == 0 then
      info:SetText(S.Color(skipped > 0 and "Material names are not loaded yet, try again in a moment." or "Nothing to buy.", "orange"))
      return
    end
    local n, err = H.CreateShoppingList(A.Crafting.LIST_NAME, specs)
    if n then
      A.Print(string.format("shopping list \"%s\" created in Auctionator with %d materials", A.Crafting.LIST_NAME, n))
      info:SetText(S.Color(string.format("Created the Auctionator shopping list \"%s\" with %d materials%s.", A.Crafting.LIST_NAME, n,
        skipped > 0 and (", " .. skipped .. " skipped (name not loaded)") or ""), "green"))
    else
      A.Print("could not create the shopping list: " .. tostring(err))
      info:SetText(S.Color("Could not create the shopping list: " .. tostring(err), "red"))
    end
  end

  function page:CreateList()
    if mode() == "crafts" then return self:CreateCraftList() end
    if #self.rows == 0 then return end
    local specs = {}
    for _, c in ipairs(self.rows) do specs[#specs + 1] = R.Spec(c) end
    local n, err = H.CreateShoppingList(R.LIST_NAME, specs)
    if n then
      A.Print(string.format("shopping list \"%s\" created in Auctionator with %d items", R.LIST_NAME, n))
      info:SetText(S.Color(string.format("Created the Auctionator shopping list \"%s\" with %d items.", R.LIST_NAME, n), "green"))
    else
      A.Print("could not create the shopping list: " .. tostring(err))
      info:SetText(S.Color("Could not create the shopping list: " .. tostring(err), "red"))
    end
  end

  function page:Export()
    if not A.DB.ready then return end
    local lines = {}
    if mode() == "crafts" then
      for _, c in ipairs(self:CraftRows()) do
        lines[#lines + 1] = { c.itemName, c.cost, c.sell, c.profit, c.margin and string.format("%.1f", c.margin * 100) or "",
          c.canCraft, c.saleRate and string.format("%.1f", c.saleRate * 100) or "", c.perDay and string.format("%.2f", c.perDay) or "" }
      end
      return Q.CSV({ "Product", "Materials", "Sells for", "Profit", "Margin %", "Can make", "Sale rate %", "Per day" }, lines)
    end
    for _, c in ipairs(self:Candidates()) do
      lines[#lines + 1] = { c.itemName, c.value, c.current, c.target, c.profit, c.held, c.listed, c.need,
        string.format("%.1f", c.saleRate * 100), c.perDay and string.format("%.2f", c.perDay) or "", c.soldQty }
    end
    return Q.CSV({ "Item", "Market value", "Current price", "Target buy", "Profit per unit", "Held", "Listed", "Need", "Sale rate %", "Per day", "Sold" }, lines)
  end

  return page
end
