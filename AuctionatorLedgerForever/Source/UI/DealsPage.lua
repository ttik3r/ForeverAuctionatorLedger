-- Deals page: flip candidates from your own history (items that sell, where Auctionator's
-- price is below your average sell after the AH cut) and a button that turns them into an
-- Auctionator shopping list with the target buy price as the max price.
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
  local create = S.Button(bar, "Create shopping list", 150, 24, function() page:CreateList() end)
  create:SetAccent("gold")
  create:SetSelected(true) -- primary action
  create:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  local info = S.Text(bar, S.FONT_SMALL, "LEFT", C.muted)
  info:SetWordWrap(true)
  info:SetPoint("LEFT", bar, "LEFT", 2, 0)
  info:SetPoint("RIGHT", create, "LEFT", -12, 0)
  info:SetHeight(30)
  page.info = info

  local function money(v) return v and v > 0 and U.CoinsShort(v) or S.Color("-", "dim") end
  local cols = {
    { key = "itemName", title = "Item", weight = 30, firstAsc = true, kind = "item" },
    { key = "current", title = "Current price", width = 116, align = "RIGHT", text = function(r) return money(r.current) end },
    { key = "avgSell", title = "Your avg sell", width = 116, align = "RIGHT", text = function(r) return money(r.avgSell) end },
    { key = "target", title = "Target buy", width = 116, align = "RIGHT",
      text = function(r) return S.Color(U.CoinsShort(r.target), "gold") end },
    { key = "profit", title = "Profit / unit", width = 116, align = "RIGHT", text = function(r) return S.Signed(r.profit) end },
    { key = "saleRate", title = "Sale rate", width = 124, kind = "bar", value = function(r) return r.saleRate end },
    { key = "soldQty", title = "Sold", width = 52, align = "RIGHT", text = function(r) return tostring(r.soldQty) end },
  }
  local list = UI.CreateList(f, cols, { sortKey = "profit", sortAsc = false, onSort = function() page:Refresh() end,
    onClick = function(d) ctx.Go("market", d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)) end,
    onTooltip = function(d, tip)
      tip:AddLine(string.format("After the AH cut you get %s per unit; target buy leaves a %.0f%% margin.",
        U.Coins(d.afterCut, true), d.margin * 100), 0.8, 0.8, 0.8, true)
    end,
    emptyText = "No flip candidates yet: items need a 50% sale rate and 3 or more sold in this range" })
  list.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.list = list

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
    return Q.Sort(cands, list.sortKey, list.sortAsc)
  end

  function page:Refresh()
    if not A.DB.ready then return end
    self.rows = self:Candidates()
    list:SetRows(self.rows)
    local margin = D.Margin(UI.Settings())
    info:SetText(string.format("Items you sell well (50%%+ sale rate, 3+ sold) that Auctionator prices below your average sell after the AH cut. "
      .. "Target buy leaves a %.0f%% margin (change it in Settings).", margin * 100))
    create:SetEnabled(#self.rows > 0 and H.CanCreateShoppingList())
    self.status = nil
  end

  function page:CreateList()
    if #self.rows == 0 then return end
    local specs = {}
    for _, c in ipairs(self.rows) do specs[#specs + 1] = D.SearchSpec(c) end
    local n, err = H.CreateShoppingList(D.LIST_NAME, specs)
    if n then
      A.Print(string.format("shopping list \"%s\" created in Auctionator with %d items", D.LIST_NAME, n))
      info:SetText(S.Color(string.format("Created the Auctionator shopping list \"%s\" with %d items.", D.LIST_NAME, n), "green"))
    else
      A.Print("could not create the shopping list: " .. tostring(err))
      info:SetText(S.Color("Could not create the shopping list: " .. tostring(err), "red"))
    end
  end

  function page:Export()
    if not A.DB.ready then return end
    local lines = {}
    for _, c in ipairs(self:Candidates()) do
      lines[#lines + 1] = { c.itemName, c.current, c.avgSell, c.target, c.profit,
        string.format("%.1f", c.saleRate * 100), c.soldQty }
    end
    return Q.CSV({ "Item", "Current price", "Avg sell", "Target buy", "Profit per unit", "Sale rate %", "Sold" }, lines)
  end

  return page
end
