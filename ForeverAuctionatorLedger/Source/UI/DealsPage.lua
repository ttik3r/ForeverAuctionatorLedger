-- Deals page: flip candidates from your own history (items that sell, where Auctionator's
-- price is below your average sell after the AH cut) and a button that turns them into an
-- Auctionator shopping list with the target buy price as the max price. The Restock mode keeps
-- the profitable ones that are short of the stock level and asks for the missing quantity. The Crafts
-- mode lists cached recipes by profit (Ledger/Crafting.lua) and builds a shopping list of the
-- missing materials.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U, D = A.Query, A.Util, A.Deals
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

function UI.CreateDealsPage(parent, ctx)
  local page = { rows = {} }
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(30)
  local create = S.ActionButton(bar, "Create shopping list", 150, 24, function() page:CreateList() end) -- primary action
  create:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  local modes = {}
  for i, m in ipairs({ { "flips", "Flips" }, { "restock", "Restock" }, { "crafts", "Crafts" } }) do
    local b = S.Button(bar, m[2], 70, 24, function() page:SetMode(m[1]) end)
    if i == 1 then b:SetPoint("LEFT", bar, "LEFT", 0, 0)
    else b:SetPoint("LEFT", i == 2 and modes.flips or modes.restock, "RIGHT", 4, 0) end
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
  local cols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "current", title = "Current price", width = 88, align = "RIGHT", text = function(r) return money(r.current) end },
    { key = "avgSell", title = "Your avg sell", width = 88, align = "RIGHT", text = function(r) return money(r.avgSell) end },
    { key = "target", title = "Target buy", width = 88, align = "RIGHT",
      text = function(r) return S.Color(U.CoinsShort(r.target), "gold") end },
    { key = "profit", title = "Profit / unit", width = 88, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "held", title = "Held", width = 56, align = "RIGHT",
      text = function(r) return r.held and tostring(r.held) or S.Color("-", "dim") end },
    { key = "listed", title = "Listed", width = 56, align = "RIGHT",
      text = function(r) return (r.listed or 0) > 0 and tostring(r.listed) or S.Color("-", "dim") end },
    { key = "need", title = "Need", width = 56, align = "RIGHT",
      text = function(r) return r.need and S.Color(tostring(r.need), "gold") or S.Color("-", "dim") end },
    { key = "saleRate", title = "Sale rate", width = 100, kind = "bar", value = function(r) return r.saleRate end },
    { key = "perDay", title = "/day", width = 50, align = "RIGHT",
      text = function(r) return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or S.Color("-", "dim") end },
    { key = "soldQty", title = "Sold", width = 48, align = "RIGHT", text = function(r) return tostring(r.soldQty) end },
  }
  local list = UI.CreateList(f, cols, { sortKey = "profit", sortAsc = false, onSort = function() page:Refresh() end,
    onClick = function(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end,
    onItemOpen = function(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end,
    onTooltip = function(d, tip)
      tip:AddLine(string.format("After the AH cut you get %s per unit; target buy leaves a %.0f%% margin.",
        U.Coins(d.afterCut, true), d.margin * 100), 0.8, 0.8, 0.8, true)
    end,
    emptyText = "Nothing to show: items need a 50% sale rate and 3 or more sold in this range" })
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
    { key = "perDay", title = "/day", width = 50, align = "RIGHT",
      text = function(r) return r.perDay and string.format(r.perDay < 10 and "%.1f" or "%.0f", r.perDay) or S.Color("-", "dim") end },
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

  local function mode()
    local m = UI.Settings().dealsMode
    return (m == "restock" or m == "crafts") and m or "flips"
  end

  function page:SetMode(m)
    UI.Settings().dealsMode = m
    self:Refresh()
  end

  local function held(r)
    if not (r.itemID and C_Item and C_Item.GetItemCount) then return nil end
    local ok, n = pcall(C_Item.GetItemCount, r.itemID, true) -- bags and bank
    return ok and n or nil
  end

  function page:Candidates()
    local db, now = A.DB.Get(), time()
    local rows = Q.Items(db, UI.Range(), UI.state.char, now, ctx.Extra(), "net", false)
    local nameToID = {}
    for _, it in ipairs(select(2, A.Market.OurItems(db, now))) do
      if it.itemID and it.name then nameToID[it.name] = it.itemID end
    end
    for _, r in ipairs(rows) do r.itemID = r.itemID or nameToID[r.itemName] end
    local cands = D.Candidates(rows, function(r)
      return r.itemID and (H.Current(r.itemID) or H.PriceByKey(tostring(r.itemID))) or nil
    end, { margin = D.Margin(UI.Settings()) })
    -- Units still listed on the AH count as stock: an item you just posted is not "out".
    local listed = Q.ListedQty(db, now, UI.state.char, ctx.Extra())
    local function listedOf(r) return (r.itemID and listed.byID[r.itemID]) or listed.byName[r.itemName] or 0 end
    if mode() == "restock" then
      cands = D.Restock(cands, function(c) return (held(c) or 0) + listedOf(c) end, D.RestockLevel(UI.Settings()))
      for _, c in ipairs(cands) do c.listed = listedOf(c); c.held = math.max(0, c.held - c.listed) end
    else
      for _, c in ipairs(cands) do c.held = held(c); c.listed = listedOf(c) end
    end
    return Q.Sort(cands, list.sortKey, list.sortAsc)
  end

  -- "worth 12g in 8 items" for everything we trade that is in bags or bank, at current prices.
  function page:StockText()
    local db, now = A.DB.Get(), time()
    local items = select(2, A.Market.OurItems(db, now))
    local R = D.StockValue(items, held, function(it)
      return it.itemID and (H.Current(it.itemID) or H.PriceByKey(tostring(it.itemID))) or nil
    end)
    if R.items == 0 then return "none" end
    return string.format("worth %s in %d %s", U.CoinsShort(R.value), R.items, R.items == 1 and "item" or "items")
  end

  local function heldOfID(id)
    if not (C_Item and C_Item.GetItemCount) then return 0 end
    local ok, n = pcall(C_Item.GetItemCount, id, true)
    return ok and n or 0
  end

  function page:CraftRows()
    local db, now = A.DB.Get(), time()
    local items = Q.Items(db, "all", UI.state.char, now, ctx.Extra(), "net", false)
    local priceOf = A.Crafting.PriceChain(A.Crafting.DefaultSources(db))
    local rows = A.Crafting.Rows(db, priceOf, items, heldOfID, function(id) return A.Market.NameOf(id) end)
    return Q.Sort(rows, clist.sortKey, clist.sortAsc)
  end

  function page:CraftInfo()
    local n = A.Crafting.Count(A.DB.Get())
    local loaded = A.Mastercraft.Loaded()
    local where = loaded and "known recipes from Mastercraft plus any profession window you open"
      or "open each profession window to add more"
    return string.format("%d recipes (%s). Prices: %s > Auctionator > yours. The list asks for %d crafts of the top profitable recipes.",
      n, where, loaded and "Mastercraft" or "(no Mastercraft)", A.Crafting.Batch(UI.Settings()))
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local crafts = mode() == "crafts"
    list.frame:SetShown(not crafts)
    clist.frame:SetShown(crafts)
    modes.flips:SetSelected(mode() == "flips"); modes.restock:SetSelected(crafts == false and mode() == "restock")
    modes.crafts:SetSelected(crafts)
    if crafts then
      self.rows = self:CraftRows()
      clist:SetRows(self.rows)
      info:SetText(self:CraftInfo())
      local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
      create:SetEnabled(#missing > 0 and H.CanCreateShoppingList())
      self.status = nil
      return
    end
    self.rows = self:Candidates()
    list:SetRows(self.rows)
    local margin = D.Margin(UI.Settings())
    modes.flips:SetSelected(mode() == "flips"); modes.restock:SetSelected(mode() == "restock")
    local what = mode() == "restock"
      and string.format("Profitable items with fewer than %d on hand (bags, bank and listed on the AH); the list asks for the missing amount.",
        D.RestockLevel(UI.Settings()))
      or "Items you sell well that Auctionator prices below your average sell after the AH cut."
    info:SetText(string.format("%s Target buy leaves a %.0f%% margin. Stock on hand: %s.", what, margin * 100, self:StockText()))
    create:SetEnabled(#self.rows > 0 and H.CanCreateShoppingList())
    self.status = nil
  end

  function page:CreateCraftList()
    local missing = A.Crafting.Missing(self.rows, A.Crafting.Batch(UI.Settings()), heldOfID)
    local specs, skipped = A.Crafting.ShoppingSpecs(missing, function(id) return A.Market.NameOf(id) end)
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
    local restock = mode() == "restock"
    local name = restock and D.RESTOCK_LIST_NAME or D.LIST_NAME
    local specs = {}
    for _, c in ipairs(self.rows) do specs[#specs + 1] = restock and D.RestockSpec(c) or D.SearchSpec(c) end
    local n, err = H.CreateShoppingList(name, specs)
    if n then
      A.Print(string.format("shopping list \"%s\" created in Auctionator with %d items", name, n))
      info:SetText(S.Color(string.format("Created the Auctionator shopping list \"%s\" with %d items.", name, n), "green"))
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
      lines[#lines + 1] = { c.itemName, c.current, c.avgSell, c.target, c.profit, c.held, c.listed, c.need,
        string.format("%.1f", c.saleRate * 100), c.perDay and string.format("%.2f", c.perDay) or "", c.soldQty }
    end
    return Q.CSV({ "Item", "Current price", "Avg sell", "Target buy", "Profit per unit", "Held", "Listed", "Need", "Sale rate %", "Per day", "Sold" }, lines)
  end

  return page
end
