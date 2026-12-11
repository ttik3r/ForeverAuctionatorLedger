-- Stats > Capital (AHL-80): the stock you hold on every character (bags, bank, mail, open auctions) at cost, at
-- market value (the latest price, before the cut) and after the AH cut (the 14-day median less the cut: what
-- the Ledger's net worth and stock line use), the unrealised P/L, the days your own sale rate needs to turn it,
-- a split per character and an item list sortable by value, days to sell and gold at risk under break-even.
-- Totals count items with both a value and a cost only (Ledger/Capital.lua, for the page's character and
-- filters: held stock, not the range).
-- UI.BuildCapital(page, ctx, section, H) is called by StatsPage (H = its small helpers).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util

local function rgb(c) return c[1], c[2], c[3] end
local function dim(t) return S.Color(t, "dim") end

local function daysText(r)
  if not r.days then return dim("-") end
  local t = A.Capital.DaysText(r.days, true)
  return r.inferred and dim(t .. "?") or t
end

function UI.BuildCapital(page, ctx, section, H)
  local cache = {}
  local function data()
    if cache.v == nil then cache.v = A.Capital.Cached(A.DB.Get(), UI.state.char, time(), ctx.Extra()) end
    return cache.v
  end
  local function emptyHint() return UI.FilterHint({ noAH = true }) end
  local cs = section("capital")
  cs.Data = data

  -- ## Totals (left) and per character (right). The character list takes the room its columns need, at least half
  -- and at most 60% of the section (place): 4-digit gold and 3-digit days need more than half at the smallest window,
  -- and the totals' labels wrap.
  local tot = CreateFrame("Frame", nil, cs)
  tot:SetPoint("TOPLEFT", cs, "TOPLEFT", 0, 0)
  H.subheading(tot, L["Stock held"], 0, 0)
  local kv, _, kvFit = H.kvRows(tot, {
    { key = "held", label = L["Held (bags, bank, mail, auctions)"] },
    { key = "counted", label = L["Counted (price and cost known)"] },
    { key = "cost", label = L["At cost"] },
    { key = "market", label = L["Market value (latest price)"] },
    { key = "value", label = L["After AH cut (14-day median)"] },
    { key = "pl", label = L["Unrealised P/L"] },
    { key = "turn", label = L["Days to turn (gold-weighted)"] },
    { key = "under", label = L["Underwater (market under break-even)"] },
  }, 22)
  local buckets = S.Text(tot, S.FONT_SMALL, "LEFT", C.muted)
  buckets:SetWordWrap(true)

  local byChar = CreateFrame("Frame", nil, cs)
  byChar:SetPoint("TOPLEFT", tot, "TOPRIGHT", 16, 0)
  byChar:SetPoint("TOPRIGHT", cs, "TOPRIGHT", 0, 0)
  H.subheading(byChar, L["By character"], 0, 0)
  local charList = UI.CreateList(byChar, {
    { key = "char", title = L["Character"], weight = 1, nosort = true, text = function(r) return r.char:match("^[^%-]+") or r.char end },
    { key = "value", title = L["After cut"], width = 70, align = "RIGHT", nosort = true, text = function(r) return U.CoinsUnit(r.value) end },
    { key = "cost", drop = 2, title = L["Cost"], width = 64, align = "RIGHT", nosort = true, text = function(r) return U.CoinsUnit(r.cost) end },
    { key = "unrealised", title = L["P/L"], width = 64, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.unrealised, U.CoinsUnit) end },
    { key = "turnDays", drop = 1, title = L["Turn"], width = 52, align = "RIGHT", nosort = true,
      text = function(r) return r.turnDays and A.Capital.DaysText(r.turnDays, true) or dim("-") end },
  }, { id = "capital.chars", minFlex = 70, sortKey = "none", rowH = 20, emptyText = L["No stock recorded"], emptyHint = emptyHint,
    onClick = function(d) UI.state.char = d.char; UI.ChangedNow() end,
    isSelected = function(r) return UI.state.char == r.char end,
    onTooltip = function(r, t)
      t:AddLine(" ")
      t:AddDoubleLine(L["Units held"], tostring(r.qty), rgb(C.muted))
      t:AddDoubleLine(L["Items"], tostring(r.items), rgb(C.muted))
      if r.costUnknownQty > 0 then t:AddDoubleLine(L["Units with no known cost"], tostring(r.costUnknownQty), rgb(C.muted)) end
      if r.unpricedQty > 0 then t:AddDoubleLine(L["Units with no market price"], tostring(r.unpricedQty), rgb(C.muted)) end
      t:AddLine(L["Click to show only this character."], rgb(C.muted))
    end })
  charList.frame:SetPoint("TOPLEFT", byChar, "TOPLEFT", 0, -22)
  charList.frame:SetPoint("TOPRIGHT", byChar, "TOPRIGHT", 0, -22)
  cs.charList = charList

  -- ## Items, sortable by value, days to sell and gold at risk
  local itemHead = H.subheading(cs, L["Items"], 0, 0)
  local itemSum = S.Text(cs, S.FONT_SMALL, "LEFT", C.muted)
  itemSum:SetWordWrap(true)
  local unit = U.CoinsUnit -- the narrow money cells; the tooltip has the exact amounts
  local function money(v) return v and unit(v) or dim("-") end
  local itemList
  itemList = UI.CreateList(cs, {
    { key = "itemName", title = L["Item"], weight = 1, firstAsc = true, kind = "item" },
    { key = "held", drop = 4, title = L["Held"], width = 44, align = "RIGHT", text = function(r) return tostring(r.held) end },
    { key = "unitCost", title = L["Cost"], width = 60, align = "RIGHT", text = function(r) return money(r.unitCost) end },
    { key = "latest", drop = 3, title = L["Market"], width = 60, align = "RIGHT", text = function(r) return money(r.latest) end },
    { key = "marketNet", drop = 2, title = L["After cut"], width = 60, align = "RIGHT", text = function(r) return money(r.marketNet) end },
    { key = "value", title = L["Value"], width = 66, align = "RIGHT",
      text = function(r) return r.value and (r.counted and unit(r.value) or dim(unit(r.value))) or dim("-") end },
    { key = "unrealised", title = L["P/L"], width = 62, align = "RIGHT",
      text = function(r) return r.unrealised and S.Signed(r.unrealised, unit) or dim("-") end },
    { key = "days", title = L["Days"], width = 52, align = "RIGHT", firstAsc = true, text = daysText },
    { key = "breakEven", drop = 1, title = L["Break-even"], width = 64, align = "RIGHT", text = function(r) return money(r.breakEven) end },
    { key = "atRisk", title = L["At risk"], width = 62, align = "RIGHT",
      text = function(r) return r.atRisk and S.Color(unit(r.atRisk), "red") or dim("-") end },
  }, { id = "capital.items", minFlex = 150, sortKey = "value", sortAsc = false, rowH = 24,
    onSort = function(k, asc) if cs.rows then A.Capital.Sort(cs.rows, k, asc); itemList:SetRows(cs.rows) end end,
    onItemOpen = H.openMarket, onClick = function(d) H.openMarket(d) end,
    emptyText = L["No stock recorded: open your bags, bank and mailbox"], emptyHint = emptyHint,
    onTooltip = function(r, t)
      t:AddLine(" ")
      local where = {}
      for _, loc in ipairs({ "bags", "bank", "mail", "ah" }) do
        if r[loc] > 0 then where[#where + 1] = r[loc] .. " " .. A.Inventory.LOC_LABEL[loc] end
      end
      t:AddDoubleLine(L["Held"], table.concat(where, ", "), rgb(C.muted))
      for i = 1, math.min(4, #r.chars) do t:AddDoubleLine("  " .. r.chars[i].char, tostring(r.chars[i].qty), rgb(C.muted)) end
      t:AddDoubleLine(L["Cost per unit"], r.unitCost and L["%s (%s)"]:format(U.CoinsShort(r.unitCost), A.Cost.SOURCE_LABEL[r.costSource] or "?")
        or L["unknown"], rgb(C.muted))
      if r.market then
        t:AddDoubleLine(L["Market value (latest)"], U.CoinsShort(r.latest), rgb(C.muted))
        t:AddDoubleLine(L["14-day median, after the cut"], U.CoinsShort(r.marketNet), rgb(C.muted))
      end
      if not r.counted then t:AddLine(L["Not counted in the totals: %s"]:format(r.market and L["no known cost."] or L["no price."]), rgb(C.orange)) end
      if r.days then
        t:AddDoubleLine(L["Days to sell"], A.Capital.DaysText(r.days) .. " " .. L["(%.2f a day)"]:format(r.rate), rgb(C.muted))
        if r.inferred then t:AddLine(L["Inferred: you never posted it, so the rate is the class prior."], rgb(C.orange)) end
      end
      if r.breakEven then
        t:AddDoubleLine(L["Break-even"], U.CoinsShort(r.breakEven), rgb(C.muted))
        t:AddLine(L["Recovers the cost after the %d%% cut and %s expected deposit loss (%d%% sell chance)."]:format(
          math.floor(data().cut * 100 + 0.5), U.CoinsShort(r.depositLoss), math.floor(r.chance * 100 + 0.5)), 1, 1, 1, true)
      end
      if r.underwater then t:AddLine(L["Underwater: %s lost if sold at market now."]:format(U.CoinsShort(r.atRisk)), rgb(C.red)) end
      if r.bucket then t:AddDoubleLine(L["Aging"], r.bucket, rgb(C.muted)) end
    end })
  cs.itemList = itemList

  -- Both lists show whole rows at the theme's heights (Skin.RowH) and scroll the rest. The totals, the character
  -- list and the item summary take the room their text needs.
  local function fit(list, room)
    local n = math.max(1, math.floor((room - list.headerH - 6) / list.rowH))
    list.frame:SetHeight(list.headerH + n * list.rowH + 6) -- the list's content sits 3 px inside top and bottom
  end
  local function place()
    local w = cs:GetWidth() or 0
    local charW = math.min(math.floor(w * 0.6) - 8, math.max(math.floor(w / 2) - 8, charList:NeedWidth()))
    tot:SetWidth(math.max(1, w - charW - 16))
    local kvEnd = kvFit(22)
    buckets:ClearAllPoints()
    buckets:SetPoint("TOPLEFT", tot, "TOPLEFT", 2, -(kvEnd + 4))
    buckets:SetPoint("RIGHT", tot, "RIGHT", -2, 0)
    local topH = kvEnd + 4 + math.ceil(buckets:GetStringHeight() or 0) + 8
    tot:SetHeight(topH)
    byChar:SetHeight(topH)
    fit(charList, topH - 22)
    itemHead:ClearAllPoints()
    itemHead:SetPoint("TOPLEFT", cs, "TOPLEFT", 0, -(topH + 8))
    itemSum:ClearAllPoints()
    itemSum:SetPoint("TOPLEFT", cs, "TOPLEFT", 2, -(topH + 30))
    itemSum:SetPoint("TOPRIGHT", cs, "TOPRIGHT", -2, -(topH + 30))
    local listY = topH + 30 + math.ceil(itemSum:GetStringHeight() or 0) + 6
    itemList.frame:ClearAllPoints()
    itemList.frame:SetPoint("TOPLEFT", cs, "TOPLEFT", 0, -listY)
    itemList.frame:SetPoint("TOPRIGHT", cs, "TOPRIGHT", 0, -listY)
    -- the room is the scroll frame's height, not the section's: the section grows to what it holds (Stats
    -- fitSection), and sizing the list from that would feed the growth back
    local h = cs.scroll and cs.scroll:GetHeight() or 0
    fit(itemList, h > 0 and h - listY or 200)
  end
  place()
  S.OnRelayout(place)
  cs:HookScript("OnSizeChanged", place)

  function cs.Refresh()
    cache = {}
    local R = data()
    kv.held.value:SetText(H.plural(R.qty, L["unit"], L["units"]) .. ", " .. H.plural(R.items, L["item"], L["items"]))
    kv.counted.value:SetText(R.uncounted > 0 and L["%s of %s"]:format(R.counted, H.plural(R.items, L["item"], L["items"]))
      or (R.items > 0 and L["all %s"]:format(H.plural(R.items, L["item"], L["items"])) or dim("-")))
    kv.cost.value:SetText(U.CoinsShort(R.cost))
    kv.market.value:SetText(U.CoinsShort(R.market))
    kv.value.value:SetText(S.Color(U.CoinsShort(R.value), "gold"))
    kv.pl.value:SetText(S.Signed(R.unrealised))
    kv.turn.value:SetText(R.turnDays and (A.Capital.DaysText(R.turnDays) .. (R.inferredShare > 0
      and dim(" " .. L["(%d%% inferred)"]:format(math.floor(R.inferredShare * 100 + 0.5))) or "")) or dim("-"))
    kv.under.value:SetText(R.underwater > 0 and S.Color(L["%s, %s at risk"]:format(H.plural(R.underwater, L["item"], L["items"]), U.CoinsShort(R.atRisk)), "red")
      or dim(L["none"]))
    local bt = {}
    for _, b in ipairs(R.aging.buckets) do bt[#bt + 1] = b.label .. ": " .. b.qty end
    buckets:SetText(L["Aging %s"]:format(table.concat(bt, "   ")))
    charList:SetRows(R.chars)
    local rows = {}
    for i, r in ipairs(R.rows) do rows[i] = r end
    A.Capital.Sort(rows, itemList.sortKey, itemList.sortAsc)
    cs.rows = rows
    itemList:SetRows(rows)
    itemSum:SetText(H.plural(#rows, L["item"], L["items"]) .. (R.underwater > 0 and (", " .. L["%s underwater"]:format(R.underwater)) or "")
      .. (R.uncounted > 0 and (", " .. L["%s not counted: no price or no known cost"]:format(H.plural(R.uncounted, L["item"], L["items"]))) or "")
      .. "   " .. dim(L["click a header to sort"]))
    place()
  end

  -- ## Section list text
  local prevHead, prevDetail = page.ExtraHead, page.ExtraDetail
  function page:ExtraHead(key)
    if key == "capital" then
      cache = {}
      local R = data()
      if R.qty == 0 then return "-", "dim" end
      return U.CoinsShort(R.value), "gold"
    end
    return prevHead and prevHead(self, key)
  end
  function page:ExtraDetail(key, st)
    if key == "capital" then
      local R = data()
      return L["%s held"]:format(H.plural(R.items, L["item"], L["items"])) .. (R.turnDays and (", " .. L["%s to turn"]:format(A.Capital.DaysText(R.turnDays))) or "")
    end
    return prevDetail and prevDetail(self, key, st)
  end
end
