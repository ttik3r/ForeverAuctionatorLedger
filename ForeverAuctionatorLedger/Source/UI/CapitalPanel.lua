-- Stats > Capital (AHL-80): the stock you hold on every character (bags, bank, mail, open auctions) at cost, at
-- market value (the latest price, before the cut) and after the AH cut (the market value less the cut: what
-- the Ledger's net worth and stock line use), the unrealised P/L, the days your own sale rate needs to turn it,
-- a split per character and an item list sortable by value, days to sell and gold at risk under break-even.
-- Totals count items with both a value and a cost only (Ledger/Capital.lua, for the page's character and
-- filters: held stock, not the range).
-- UI.BuildCapital(page, ctx, section, H) is called by StatsPage (H = its small helpers).
local A = FAL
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
  local showAll = UI.ShowAllAction({ noAH = true })
  local cs = section("capital")
  cs.Data = data

  -- ## Totals (left) and per character (right). The character list takes the room its columns need, at least half
  -- and at most 60% of the section (place): 4-digit gold and 3-digit days need more than half at the smallest window,
  -- and the totals' labels wrap.
  local tot = CreateFrame("Frame", nil, cs)
  tot:SetPoint("TOPLEFT", cs, "TOPLEFT", 0, 0)
  H.subheading(tot, L["Stock held"], 0, 0)
  local kv, _, kvFit = H.kvRows(tot, {
    { key = "held", label = L["Held"] },
    { key = "counted", label = L["Counted"] },
    { key = "cost", label = L["At cost"] },
    { key = "market", label = L["Latest price"] },
    { key = "value", label = L["Value after AH cut"] },
    { key = "pl", label = L["Unrealised P/L"] },
    { key = "turn", label = L["Days to turn"] },
    { key = "under", label = L["Underwater"] },
  }, 22)
  -- What each label's qualifier says, as a tooltip on its row.
  local kvTitle = { held = L["Held"], counted = L["Counted"], market = L["Latest price"], value = L["Value after AH cut"],
    turn = L["Days to turn"], under = L["Underwater"] }
  for key, text in pairs({ held = L["Bags, bank, mail, postings"], counted = L["Price and cost known"], market = L["Held units at the latest price"], value = L["Held units at the market value, after the AH cut"],
    turn = L["Days your own sale rate needs to sell it all, weighted by gold"], under = L["Underwater: the value after the AH cut is under break-even, so selling now loses money"] }) do
    local row = kv[key]
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
      local tip = S.Tip(self, "ANCHOR_RIGHT")
      if tip then tip:Title(kvTitle[key]):Line(text, "white", true):Show() end
    end)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  local buckets = S.Text(tot, S.FONT_SMALL, "LEFT", C.muted)
  buckets:SetWordWrap(true)

  local byChar = CreateFrame("Frame", nil, cs)
  byChar:SetPoint("TOPLEFT", tot, "TOPRIGHT", 16, 0)
  byChar:SetPoint("TOPRIGHT", cs, "TOPRIGHT", 0, 0)
  H.subheading(byChar, L["By character"], 0, 0)
  local charList = UI.CreateList(byChar, {
    { key = "char", title = L["Character"], weight = 1, nosort = true, text = function(r) return r.char:match("^[^%-]+") or r.char end },
    { key = "value", title = L["Value"], tip = L["Held units at the market value, after the AH cut"], width = 70, align = "RIGHT", nosort = true,
      text = function(r) return U.CoinsUnit(r.value) end },
    { key = "cost", drop = 2, title = L["Cost"], width = 64, align = "RIGHT", nosort = true, text = function(r) return U.CoinsUnit(r.cost) end },
    { key = "unrealised", title = L["P/L"], width = 64, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.unrealised, U.CoinsUnit) end },
    { key = "turnDays", drop = 1, title = L["Turn"], width = 52, align = "RIGHT", nosort = true,
      text = function(r) return r.turnDays and A.Capital.DaysText(r.turnDays, true) or dim("-") end },
  }, { id = "capital.chars", minFlex = 70, sortKey = "none", rowH = 20, emptyText = L["No stock recorded"], emptyHint = emptyHint, emptyAction = showAll,
    onClick = function(d) UI.state.char = UI.state.char ~= d.char and d.char or nil; UI.ChangedNow() end, -- again: all characters
    isSelected = function(r) return UI.state.char == r.char end,
    onTooltip = function(r, t)
      t = S.TipOn(t)
      t:Title(r.char)
      t:Data(L["Units held"], tostring(r.qty))
      t:Data(L["Items"], tostring(r.items))
      if r.costUnknownQty > 0 then t:Data(L["Units with no known cost"], tostring(r.costUnknownQty)) end
      if r.unpricedQty > 0 then t:Data(L["Units with no market value"], tostring(r.unpricedQty)) end
      t:Hint("click", UI.state.char == r.char and L["show all characters"] or L["show only this character"])
    end })
  charList.frame:SetPoint("TOPLEFT", byChar, "TOPLEFT", 0, -22)
  charList.frame:SetPoint("TOPRIGHT", byChar, "TOPRIGHT", 0, -22)
  cs.charList = charList

  -- ## Items, sortable by value, days to sell and gold at risk
  local itemHead = H.subheading(cs, L["Items"], 0, 0)
  local itemSum = S.Text(cs, S.FONT_SMALL, "LEFT", C.muted)
  itemSum:SetWordWrap(true)
  local itemGloss = S.Text(cs, S.FONT_DISABLE_SMALL, "LEFT")
  itemGloss:SetWordWrap(true)
  itemGloss:SetText(L["Break-even: the price that recovers your cost after the AH cut and the expected deposit loss. At risk: what you lose by selling now at the value after the AH cut, for items under break-even. Days: how long your sale rate needs to sell it."])
  local unit = U.CoinsUnit -- the narrow money cells; the tooltip has the exact amounts
  local function money(v) return v and unit(v) or dim("-") end
  local itemList
  itemList = UI.CreateList(cs, {
    { key = "itemName", title = L["Item"], weight = 1, firstAsc = true, kind = "item" },
    { key = "held", drop = 4, title = L["Held"], width = 44, align = "RIGHT", text = function(r) return tostring(r.held) end },
    { key = "unitCost", title = L["Cost"], width = 60, align = "RIGHT", text = function(r) return money(r.unitCost) end },
    { key = "latest", drop = 3, title = L["Latest"], width = 60, align = "RIGHT", text = function(r) return money(r.latest) end },
    { key = "marketNet", drop = 2, title = L["After cut"], tip = L["One unit at the market value, after the AH cut"], width = 60, align = "RIGHT",
      text = function(r) return money(r.marketNet) end },
    { key = "value", title = L["Value"], tip = L["Held units at the market value, after the AH cut"], width = 66, align = "RIGHT",
      text = function(r) return r.value and (r.counted and unit(r.value) or dim(unit(r.value))) or dim("-") end },
    { key = "unrealised", title = L["P/L"], width = 62, align = "RIGHT",
      text = function(r) return r.unrealised and S.Signed(r.unrealised, unit) or dim("-") end },
    { key = "days", title = L["Days"], width = 52, align = "RIGHT", firstAsc = true, text = daysText },
    { key = "breakEven", drop = 1, title = L["Break-even"], width = 64, align = "RIGHT", text = function(r) return money(r.breakEven) end },
    { key = "atRisk", title = L["At risk"], width = 62, align = "RIGHT",
      text = function(r) return r.atRisk and S.Color(unit(r.atRisk), "red") or dim("-") end },
  }, { id = "capital.items", minFlex = 150, sortKey = "value", sortAsc = false, rowH = 24,
    onSort = function(k, asc) if cs.rows then A.Capital.Sort(cs.rows, k, asc); itemList:SetRows(cs.rows) end end,
    onClick = function(d) H.openMarket(d) end,
    emptyText = L["No stock recorded: open your bags, bank and mailbox"], emptyHint = emptyHint, emptyAction = showAll,
    onTooltip = function(r, t)
      t = S.TipOn(t)
      t:Gap()
      if r.bound then t:Line(L["Soulbound"], "dim") end
      local where = {}
      for _, loc in ipairs({ "bags", "bank", "mail", "ah" }) do
        if r[loc] > 0 then where[#where + 1] = r[loc] .. " " .. A.Inventory.LOC_LABEL[loc] end
      end
      t:Data(L["Held"], table.concat(where, ", "))
      for i = 1, math.min(4, #r.chars) do t:Data(r.chars[i].char, tostring(r.chars[i].qty)) end
      if #r.chars > 4 then -- the other holders in one line, their units summed (FAL-639)
        local rest = 0
        for i = 5, #r.chars do rest = rest + r.chars[i].qty end
        t:Data(L["+%s more"]:format(#r.chars - 4), tostring(rest))
      end
      t:Gap()
      t:Data(L["Cost per unit"], r.unitCost and L["%s (%s)"]:format(U.Coins(r.unitCost, true), A.Cost.SOURCE_LABEL[r.costSource] or "?")
        or L["unknown"])
      if r.bound then
        if r.market then t:Money(L["Vendor price"], r.market) end
      elseif r.market then
        t:Money(L["Latest price"], r.latest)
        t:Money(L["Market value, after AH cut"], r.marketNet)
      end
      if not r.counted then t:Warn(r.market and L["Not counted: no cost"] or L["Not counted: no price"]) end
      if r.days then
        t:Data(L["Days to sell"], A.Capital.DaysText(r.days) .. " " .. L["(%.2f a day)"]:format(r.rate))
        if r.inferred then t:Warn(L["Estimated rate: never posted"]) end
      end
      if r.breakEven then
        t:Money(L["Break-even"], r.breakEven)
        if r.noData then -- the loss is the prior's: no sell chance percent to print
          t:Line(L["Recovers the cost net of the %d%% AH cut and %s expected deposit loss."]:format(
            math.floor(data().cut * 100 + 0.5), U.CoinsShort(r.depositLoss)), "calc", true)
        else
          t:Line(L["Recovers the cost net of the %d%% AH cut and %s expected deposit loss (%d%% sell chance)."]:format(
            math.floor(data().cut * 100 + 0.5), U.CoinsShort(r.depositLoss), math.floor(r.chance * 100 + 0.5)), "calc", true)
        end
      end
      if r.underwater then t:Gap():Line(L["Underwater: %s lost if sold now at the market value, after the AH cut."]:format(U.CoinsShort(r.atRisk)), "red", true) end
      if r.bucket then t:Data(L["Aging"], r.bucket) end
    end })
  cs.itemList = itemList

  -- Both lists show whole rows at the theme's heights (Skin.RowH) and scroll the rest. The totals, the character
  -- list and the item summary take the room their text needs.
  local function fit(list, room, least)
    local n = math.max(1, least or 1, math.floor((room - list.headerH - 6) / list.rowH))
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
    local sumH = math.ceil(itemSum:GetStringHeight() or 0)
    itemGloss:ClearAllPoints()
    itemGloss:SetPoint("TOPLEFT", cs, "TOPLEFT", 2, -(topH + 30 + sumH + 2))
    itemGloss:SetPoint("TOPRIGHT", cs, "TOPRIGHT", -2, -(topH + 30 + sumH + 2))
    local listY = topH + 30 + sumH + 2 + math.ceil(itemGloss:GetStringHeight() or 0) + 6
    itemList.frame:ClearAllPoints()
    itemList.frame:SetPoint("TOPLEFT", cs, "TOPLEFT", 0, -listY)
    itemList.frame:SetPoint("TOPRIGHT", cs, "TOPRIGHT", 0, -listY)
    -- the room is the scroll frame's height, not the section's: the section grows to what it holds (Stats
    -- fitSection), and sizing the list from that would feed the growth back
    local h = cs.scroll and cs.scroll:GetHeight() or 0
    fit(itemList, h > 0 and h - listY or 200, math.min(H.minRows, #(itemList.rows or {}))) -- fewer room: the section scrolls
    itemList.frame:SetHeight(math.max(itemList.frame:GetHeight(), itemList:Need(0))) -- an empty list keeps room for its empty state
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
      .. (R.uncounted > 0 and (", " .. L["%s not counted: no price or no known cost"]:format(H.plural(R.uncounted, L["item"], L["items"]))) or ""))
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
    if prevHead then return prevHead(self, key) end -- every value: the colour and the tip too
  end
  function page:ExtraDetail(key, st)
    if key == "capital" then
      local R = data()
      return L["%s held"]:format(H.plural(R.items, L["item"], L["items"])) .. (R.turnDays and (", " .. L["%s to turn"]:format(A.Capital.DaysText(R.turnDays))) or "")
    end
    return prevDetail and prevDetail(self, key, st)
  end
end
