-- Deals page: flip candidates from your own history (items that sell, where Auctionator's
-- price is below your average sell after the AH cut) and a button that turns them into an
-- Auctionator shopping list with the target buy price as the max price. The Restock mode keeps
-- the profitable ones that are short of the stock level and asks for the missing quantity.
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
  for i, m in ipairs({ { "flips", "Flips" }, { "restock", "Restock" } }) do
    local b = S.Button(bar, m[2], 70, 24, function() page:SetMode(m[1]) end)
    if i == 1 then b:SetPoint("LEFT", bar, "LEFT", 0, 0) else b:SetPoint("LEFT", modes.flips, "RIGHT", 4, 0) end
    modes[m[1]] = b
  end
  page.modes = modes
  local info = S.Text(bar, S.FONT_SMALL, "LEFT", C.muted)
  info:SetWordWrap(true)
  info:SetPoint("LEFT", modes.restock, "RIGHT", 12, 0)
  info:SetPoint("RIGHT", create, "LEFT", -12, 0)
  info:SetHeight(30)
  page.info = info

  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local cols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "current", title = "Current price", width = 100, align = "RIGHT", text = function(r) return money(r.current) end },
    { key = "avgSell", title = "Your avg sell", width = 100, align = "RIGHT", text = function(r) return money(r.avgSell) end },
    { key = "target", title = "Target buy", width = 100, align = "RIGHT",
      text = function(r) return S.Color(U.CoinsShort(r.target), "gold") end },
    { key = "profit", title = "Profit / unit", width = 100, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "held", title = "Held", width = 56, align = "RIGHT",
      text = function(r) return r.held and tostring(r.held) or S.Color("-", "dim") end },
    { key = "need", title = "Need", width = 56, align = "RIGHT",
      text = function(r) return r.need and S.Color(tostring(r.need), "gold") or S.Color("-", "dim") end },
    { key = "saleRate", title = "Sale rate", width = 110, kind = "bar", value = function(r) return r.saleRate end },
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

  local function mode() return UI.Settings().dealsMode == "restock" and "restock" or "flips" end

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
    if mode() == "restock" then
      cands = D.Restock(cands, held, D.RestockLevel(UI.Settings()))
    else
      for _, c in ipairs(cands) do c.held = held(c) end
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

  function page:Refresh()
    if not A.DB.ready then return end
    self.rows = self:Candidates()
    list:SetRows(self.rows)
    local margin = D.Margin(UI.Settings())
    modes.flips:SetSelected(mode() == "flips"); modes.restock:SetSelected(mode() == "restock")
    local what = mode() == "restock"
      and string.format("Profitable items with fewer than %d on hand (bags and bank); the list asks for the missing amount.",
        D.RestockLevel(UI.Settings()))
      or "Items you sell well that Auctionator prices below your average sell after the AH cut."
    info:SetText(string.format("%s Target buy leaves a %.0f%% margin. Stock on hand: %s.", what, margin * 100, self:StockText()))
    create:SetEnabled(#self.rows > 0 and H.CanCreateShoppingList())
    self.status = nil
  end

  function page:CreateList()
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
    for _, c in ipairs(self:Candidates()) do
      lines[#lines + 1] = { c.itemName, c.current, c.avgSell, c.target, c.profit, c.held, c.need,
        string.format("%.1f", c.saleRate * 100), c.soldQty }
    end
    return Q.CSV({ "Item", "Current price", "Avg sell", "Target buy", "Profit per unit", "Held", "Need", "Sale rate %", "Sold" }, lines)
  end

  return page
end
