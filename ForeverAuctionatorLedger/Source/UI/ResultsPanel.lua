-- Stats > Results (AHL-78): what to change this week, the items to stop posting with a suggested action,
-- the best earners (net per item and class, net per AH hour) and the drains (deposits lost, cancel fees,
-- aging stock). Numbers come from Ledger/Results.lua for the page's range, character and filters.
-- UI.BuildResults(page, ctx, section, H) is called by StatsPage (H = its small helpers).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util

local WHITE = "Interface\\Buttons\\WHITE8X8"
local CHANGE_ROWS, CHANGE_H = 3, 20
local STOP_ROWS, STOP_ROW_H = 4, 24

local function pctText(v) return v and string.format("%.0f%%", v * 100) or "-" end
local function rgb(c) return c[1], c[2], c[3] end

-- One "1. Vendor it  Item  reason" line with the impact on the right. Click: item drawer.
local function changeRow(parent, onClick)
  local r = CreateFrame("Button", nil, parent)
  r:SetHighlightTexture(WHITE, "ADD")
  S.SetColor(r:GetHighlightTexture(), C.hi)
  r.impact = S.Text(r, S.FONT_SMALL, "RIGHT")
  r.impact:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r.impact:SetWidth(110)
  r.text = S.Text(r, S.FONT_SMALL, "LEFT")
  r.text:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -2)
  r.text:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -122, 2)
  r.text:SetJustifyV("MIDDLE")
  r.text:SetWordWrap(true) -- a long line wraps and its row grows (place())
  r:SetScript("OnClick", function(self) if self.d then onClick(self.d) end end)
  r:SetScript("OnEnter", function(self)
    local d = self.d
    if not d then return end
    local tip = S.Tip(self, "ANCHOR_RIGHT")
    if not tip then return end
    tip:Title(d.label .. ": " .. (d.itemName or "?"), "gold")
    tip:Line(d.reason, "white", true)
    tip:Line(d.perWeek and L["Impact: gold lost per week (last 30 days)"]
      or L["Impact: aging stock value"], "dim", true)
    tip:Show()
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  return r
end

-- The change line text: coloured action, item name, reason.
function UI.ResultsChangeText(c)
  local act = A.Results.ACTIONS[c.kind]
  return S.Color(c.label, act and act.color or "text") .. "  " .. S.ItemName(c.itemName or "?", c.itemID, c.link)
end

function UI.BuildResults(page, ctx, section, H)
  local cache = {}
  local function data()
    if cache.v == nil then
      cache.v = A.Results.Cached(A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra())
    end
    return cache.v
  end
  local rs = section("results")
  rs.Data = data

  -- ## What to change (gold lost per week, last 30 days) and the aged stock to sell (a value, held now): two lists,
  -- so a stack's value never ranks against a weekly leak (placed by place())
  H.subheading(rs, L["What to change, last 30 days"], 0, 0)
  rs.changes = {}
  for i = 1, CHANGE_ROWS do rs.changes[i] = changeRow(rs, H.openMarket) end
  local noChange = S.Text(rs, S.FONT_SMALL, "LEFT", C.dim)
  noChange:SetText(L["Nothing to change"])
  local agedHead = H.subheading(rs, L["Aged stock to sell, held now"], 0, 0)
  rs.aged = {}
  for i = 1, CHANGE_ROWS do rs.aged[i] = changeRow(rs, H.openMarket) end
  local noAged = S.Text(rs, S.FONT_SMALL, "LEFT", C.dim)
  noAged:SetText(L["No stock held over %d days"]:format(A.Results.AGE_DAYS))

  -- ## Stop posting (placed with the rows below by place(): row heights follow the theme, Skin.RowH)
  local stopHead = H.subheading(rs, L["Stop posting, last 30 days"], 0, 0)
  local stopSum = S.Text(rs, S.FONT_SMALL, "RIGHT", C.muted)
  local function actionText(r)
    local act = A.Results.ACTIONS[r.action]
    return S.Color(r.label, act and act.color or "text")
  end
  local stopList = UI.CreateList(rs, {
    { key = "itemName", title = L["Item"], weight = 1, kind = "item", nosort = true },
    { key = "lost", title = L["Lost"], width = 76, align = "RIGHT", nosort = true, text = function(r) return S.Color(U.CoinsShort(r.lost), "red") end },
    { key = "st", title = L["Sale rate"], width = 64, align = "RIGHT", nosort = true, text = function(r) return pctText(r.sellThrough) end },
    { key = "ldr", title = L["Deposits lost %"], tip = L["Share of the deposits back or lost that were lost."], width = 64, align = "RIGHT", nosort = true,
      text = function(r) return pctText(r.lostDepositRate) end },
    { key = "action", title = L["Action"], width = 96, nosort = true, text = actionText },
  }, { id = "results.stops", sortKey = "none", rowH = STOP_ROW_H, onClick = function(d) H.openMarket(d) end,
    emptyText = L["No item to stop posting in the last 30 days"], emptyHint = function() return UI.FilterHint() end, emptyAction = UI.ShowAllAction(),
    onTooltip = function(r, t)
      t = S.TipOn(t)
      t:Line(" ")
      t:Line(r.label, "gold")
      t:Line(r.reason, "white", true)
      t:Data(L["Deposits lost"], U.CoinsShort(r.depositLost))
      if r.fees > 0 then t:Data(L["Cancel fees"], U.CoinsShort(r.fees)) end
      t:Data(L["Sold / expired / cancelled"], string.format("%d / %d / %d", r.soldQty or 0, r.expiredQty or 0, r.cancelledQty or 0))
      if r.verdict and r.verdict.noData then
        t:Data(L["Sell chance"], A.SellChance.NO_DATA, "muted")
      elseif r.verdict then
        t:Data(L["Sell chance"], L["%d%% in %dh"]:format(math.floor(r.verdict.chance * 100 + 0.5), r.verdict.hours))
      end
      local function sideLine(label, s)
        if s.resolved > 0 then t:Data(label, L["%s of %d"]:format(pctText(s.sellThrough), s.resolved)) end
      end
      sideLine(L["Sale rate at 24h"], r.long); sideLine(L["Sale rate at 2h / 8h"], r.short)
      sideLine(L["Sale rate at or under market value"], r.under); sideLine(L["Sale rate above market value"], r.above)
    end })
  rs.stopList = stopList

  -- ## Best earners (left) and drains (right)
  local earn = CreateFrame("Frame", nil, rs)
  local drain = CreateFrame("Frame", nil, rs)

  H.subheading(earn, L["Best earners"], 0, 0)
  local earnSum = S.Text(earn, S.FONT_SMALL, "LEFT")
  earnSum:SetPoint("TOPLEFT", earn, "TOPLEFT", 2, -22)
  earnSum:SetPoint("RIGHT", earn, "RIGHT", -2, 0)
  earnSum:SetJustifyV("TOP")
  earnSum:SetWordWrap(true)
  local classLine = S.Text(earn, S.FONT_SMALL, "LEFT", C.muted)
  classLine:SetPoint("BOTTOMLEFT", earn, "BOTTOMLEFT", 2, 0)
  classLine:SetPoint("RIGHT", earn, "RIGHT", -2, 0)
  classLine:SetWordWrap(true)
  local earnList = UI.CreateList(earn, {
    { key = "itemName", title = L["Item"], weight = 1, kind = "item", nosort = true },
    { key = "net", title = L["Sales net"], tip = L["Gross sales minus the AH cut, deposits lost and cancel fees. Purchases are not taken off."],
      width = 72, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.net) end },
    { key = "sold", title = L["Sold"], width = 44, align = "RIGHT", nosort = true, text = function(r) return tostring(r.soldQty) end },
  }, { id = "results.earnings", sortKey = "none", rowH = 20, onClick = function(d) H.openMarket(d) end,
    emptyText = L["No item earned in this range"], emptyHint = function() return UI.FilterHint({ range = true }) end, emptyAction = UI.ShowAllAction({ range = true }) })
  earnList.frame:SetPoint("TOPLEFT", earnSum, "BOTTOMLEFT", -2, -6)
  earnList.frame:SetPoint("BOTTOMRIGHT", classLine, "TOPRIGHT", 2, 4)
  rs.earnList = earnList
  H.fillList(rs, earnList)

  H.subheading(drain, L["Drains"], 0, 0)
  local kv, _, kvFit = H.kvRows(drain, {
    { key = "expired", label = L["Deposits lost on expiry"] },
    { key = "cancelled", label = L["Deposits lost on cancel"] },
    { key = "fees", label = L["Cancel fees"] },
    { key = "total", label = L["Total"] },
    { key = "agedCost", label = L["Aging stock held now (%s+d), at cost"]:format(A.Results.AGE_DAYS) },
    { key = "agedValue", label = L["Aging stock, at market value"], indent = 10 },
  }, 22)
  local buckets = S.Text(drain, S.FONT_SMALL, "LEFT", C.muted)
  buckets:SetPoint("RIGHT", drain, "RIGHT", -2, 0)
  buckets:SetWordWrap(true)

  -- Rows at the theme's heights (Skin.RowH). The stop list shows up to STOP_ROWS rows (it scrolls), fewer
  -- when the section is too short for it and the drains below, but never fewer than it has up to STOP_ROWS.
  local function place()
    local ch = S.RowH(CHANGE_H, S.Fonts.small)
    -- a list's shown rows, one row's room for its empty line when it has none
    local function rows(list, none, y)
      local shown = false
      for _, r in ipairs(list) do
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", rs, "TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", rs, "TOPRIGHT", 0, -y)
        if r:IsShown() then
          local h = math.max(ch, math.ceil(r.text:GetStringHeight() or 0) + 4)
          r:SetHeight(h)
          y, shown = y + h, true
        end
      end
      none:ClearAllPoints()
      none:SetPoint("TOPLEFT", rs, "TOPLEFT", 4, -(y + 4))
      return shown and y or y + ch
    end
    local y = rows(rs.changes, noChange, 22) + 10
    agedHead:ClearAllPoints()
    agedHead:SetPoint("TOPLEFT", rs, "TOPLEFT", 0, -y)
    y = rows(rs.aged, noAged, y + 22)
    local stopY = y + 10
    stopHead:ClearAllPoints()
    stopHead:SetPoint("TOPLEFT", rs, "TOPLEFT", 0, -stopY)
    stopSum:ClearAllPoints()
    stopSum:SetPoint("TOPRIGHT", rs, "TOPRIGHT", -2, -(stopY + 2))
    local drainEnd = kvFit(22)
    buckets:ClearAllPoints()
    buckets:SetPoint("TOPLEFT", drain, "TOPLEFT", 2, -(drainEnd + 4))
    buckets:SetPoint("RIGHT", drain, "RIGHT", -2, 0)
    -- the room is the scroll frame's height, not the section's: the section grows to what it holds (Stats
    -- fitSection), and sizing the list from that would feed the growth back
    local H0, drainNeed = rs.scroll and rs.scroll:GetHeight() or 0, drainEnd + 4 + math.ceil(buckets:GetStringHeight() or 0) + 4
    local rows = STOP_ROWS
    if H0 > 0 then
      local room = H0 - (stopY + 22 + stopList.headerH + 6 + 10) - drainNeed
      rows = math.max(math.min(STOP_ROWS, #(stopList.rows or {})), math.min(STOP_ROWS, math.floor(room / stopList.rowH)))
    end
    local stopH = math.max(stopList.headerH + rows * stopList.rowH + 6, stopList:Need(0)) -- the content sits 3 px inside top and bottom; an empty list keeps room for its empty state
    stopList.frame:ClearAllPoints()
    stopList.frame:SetPoint("TOPLEFT", rs, "TOPLEFT", 0, -(stopY + 22))
    stopList.frame:SetPoint("TOPRIGHT", rs, "TOPRIGHT", 0, -(stopY + 22))
    stopList.frame:SetHeight(stopH)
    local lowY = stopY + 22 + stopH + 10
    earn:ClearAllPoints()
    earn:SetPoint("TOPLEFT", rs, "TOPLEFT", 0, -lowY)
    earn:SetPoint("BOTTOMRIGHT", rs, "BOTTOM", -8, 0)
    drain:ClearAllPoints()
    drain:SetPoint("TOPLEFT", rs, "TOP", 8, -lowY)
    drain:SetPoint("BOTTOMRIGHT", rs, "BOTTOMRIGHT", 0, 0)
  end
  place()
  S.OnRelayout(place)
  rs:HookScript("OnSizeChanged", place)
  -- Hover the aging rows for the oldest stock.
  for _, k in ipairs({ "agedCost", "agedValue" }) do
    local r = kv[k]
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
      local ag = data().drains.aging
      local tip = S.Tip(self, "ANCHOR_RIGHT")
      if not tip then return end
      tip:Title(L["Aging stock"], "gold")
      tip:Line(L["Flips and held stock older than %sd.\nHeld units age from your last craft or loot."]:format(A.Results.AGE_DAYS), "white", true)
      for i = 1, math.min(6, #ag.rows) do
        local r2 = ag.rows[i]
        tip:Data(L["%s x%d (%dd)"]:format(r2.itemName or L["item %s"]:format(tostring(r2.itemID)), r2.qty,
          math.floor(r2.age / 86400)), U.CoinsShort(r2.value or r2.cost))
      end
      if ag.unknownQty > 0 then tip:Line(L["%s held units have no recorded date"]:format(ag.unknownQty), "dim") end
      tip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  rs.drainRows = kv

  function rs.Refresh()
    cache = {}
    local R = data()
    -- Changes and aged stock
    local function fill(list, rowsOf, none)
      for i, row in ipairs(list) do
        local c = rowsOf[i]
        row.d = c
        row:SetShown(c ~= nil)
        if c then
          row.text:SetText(S.Color(i .. ".", "muted") .. "  " .. UI.ResultsChangeText(c) .. "  " .. S.Color(c.reason, "dim"))
          row.impact:SetText(S.Color(A.Results.ImpactText(c), c.perWeek and "green" or "gold"))
        end
      end
      none:SetShown(#rowsOf == 0)
    end
    fill(rs.changes, R.changes, noChange)
    fill(rs.aged, R.aged, noAged)
    -- Stop posting
    stopList:SetRows(R.stop.rows)
    stopSum:SetText(#R.stop.rows > 0 and L["%s, %s lost"]:format(H.plural(#R.stop.rows, L["item"], L["items"]), U.CoinsShort(R.stop.lost)) or "")
    -- Earners
    local E = R.earners
    local lines = { L["Sales net %s    Per AH hour %s"]:format(S.Signed(E.net), E.perHour and S.Signed(E.perHour) or S.Color("-", "dim")) }
    if E.ah.first then
      local since = E.since and (" " .. L["since %s"]:format(date("%d %b %Y", E.since))) or ""
      lines[2] = S.Color(L["%.1f h at the AH over %s%s"]:format(E.ah.hours, H.plural(E.ah.visits, L["visit"], L["visits"]), since), "dim")
    else
      lines[2] = S.Color(L["Recorded from your next AH visit"], "dim")
    end
    earnSum:SetText(table.concat(lines, "\n"))
    earnList:SetRows(E.items)
    local parts = {}
    for i = 1, math.min(3, #E.classes) do parts[i] = E.classes[i].name .. " " .. S.Signed(E.classes[i].net) end
    classLine:SetText(#parts > 0 and L["By class: %s"]:format(table.concat(parts, "  ")) or "")
    -- Drains
    local D = R.drains
    local function lost(v) return v > 0 and S.Color(U.CoinsShort(v), "red") or S.Color("0", "dim") end
    kv.expired.value:SetText(lost(D.expired))
    kv.cancelled.value:SetText(lost(D.cancelled))
    kv.fees.value:SetText(lost(D.fees))
    kv.total.value:SetText(lost(D.total))
    local ag = D.aging
    kv.agedCost.value:SetText(ag.qty > 0 and (H.plural(ag.qty, L["unit"], L["units"]) .. "  " .. U.CoinsShort(ag.cost)) or S.Color(L["none"], "dim"))
    kv.agedValue.value:SetText(ag.qty > 0 and (U.CoinsShort(ag.value) .. (ag.unpriced > 0 and S.Color(" " .. L["(%s unpriced)"]:format(ag.unpriced), "dim") or "")) or S.Color("-", "dim"))
    local bt = {}
    for _, b in ipairs(ag.buckets) do bt[#bt + 1] = b.label .. ": " .. b.qty end
    buckets:SetText(table.concat(bt, "    "))
    place()
  end

  -- ## Section list text
  local prevHead, prevDetail = page.ExtraHead, page.ExtraDetail
  function page:ExtraHead(key)
    if key == "results" then
      cache = {}
      local c = A.Results.Top(data())
      if not c then return "-", "dim" end
      return A.Results.ImpactText(c, A.Util.CoinsUnit), c.perWeek and "green" or "gold" -- the narrow headline: no copper
    end
    if prevHead then return prevHead(self, key) end -- every value: the colour and the tip too
  end
  function page:ExtraDetail(key, st)
    if key == "results" then
      return L["%s to stop posting"]:format(H.plural(#data().stop.rows, L["item"], L["items"]))
    end
    return prevDetail and prevDetail(self, key, st)
  end
end
