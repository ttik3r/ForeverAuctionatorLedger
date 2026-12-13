-- Stats > Durations (sell-through by posting duration, overall and per item) and Stats > Buyers and
-- sellers (who bought from you and whom you bought from most). Numbers come from StatsMore.ByDuration,
-- Buyers and Sellers; every call uses the page's range, character and filters.
-- UI.BuildCounterparties(page, ctx, section, H) is called by StatsPage (H = its small helpers).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U = A.Util

local function pctText(v) return v and string.format("%.0f%%", v * 100) or "-" end

function UI.BuildCounterparties(page, ctx, section, H)
  -- Kept in the page's per-view table (Stats.Scratch), as StatsExtra does: the section list's headlines follow a new
  -- range, character, filter or record without the section being opened.
  local function data(name)
    local c = page.cache
    if c[name] == nil then
      local db, range, char, now, extra = A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra()
      c[name] = A.StatsMore[name](db, range, char, now, extra) or false
    end
    return c[name]
  end

  local function bestDuration()
    local best
    for _, r in ipairs(data("ByDuration").durations) do
      if r.sellThrough and (not best or r.sellThrough > best.sellThrough) then best = r end
    end
    return best
  end

  -- ## Durations
  local du = section("durations")
  H.subheading(du, L["Sell-through by posting duration"], 0, 0)
  local function rate(r)
    if not r.sellThrough then return S.Color("-", "dim") end
    return S.Color(pctText(r.sellThrough), r.sellThrough >= 0.5 and "green" or r.sellThrough >= 0.25 and "orange" or "red")
  end
  local dlist = UI.CreateList(du, {
    { key = "label", title = L["Duration"], weight = 1, nosort = true, text = function(r) return r.label end },
    { key = "sold", title = L["Sold"], width = 62, align = "RIGHT", nosort = true, text = function(r) return tostring(r.sold) end },
    { key = "expired", title = L["Expired"], width = 62, align = "RIGHT", nosort = true, text = function(r) return tostring(r.expired) end },
    { key = "cancelled", title = L["Cancelled"], width = 70, align = "RIGHT", nosort = true, text = function(r) return tostring(r.cancelled) end },
    { key = "lost", title = L["Lost"], width = 50, align = "RIGHT", nosort = true, text = function(r) return tostring(r.lost) end },
    { key = "st", title = L["Sell-through"], width = 90, align = "RIGHT", nosort = true, text = rate },
  }, { id = "counterparties.deals", sortKey = "none", rowH = 24, emptyText = L["No postings in this range"], emptyHint = function() return UI.FilterHint({ range = true }) end,
    emptyAction = UI.ShowAllAction({ range = true }) })
  dlist.frame:SetPoint("TOPLEFT", du, "TOPLEFT", 0, -24)
  dlist.frame:SetPoint("TOPRIGHT", du, "TOPRIGHT", 0, -24)
  local function duPlace() dlist.frame:SetHeight(dlist.headerH + 4 * dlist.rowH + 6) end
  duPlace()
  S.OnRelayout(duPlace)
  local duNote = H.textBlock(du, nil, "foot", 6)
  local ibox = CreateFrame("Frame", nil, du)
  ibox:SetPoint("TOPLEFT", dlist.frame, "BOTTOMLEFT", 0, -14)
  ibox:SetPoint("BOTTOMRIGHT", duNote, "TOPRIGHT", 0, 4)
  H.subheading(ibox, L["Top items by units"], 0, 0)
  local function itemCol(code, title)
    return { key = "d" .. code, title = title, width = 70, align = "RIGHT", nosort = true,
      text = function(r)
        local d = r.byDuration[code]
        return d.resolved + d.cancelled > 0 and rate(d) or S.Color("-", "dim")
      end }
  end
  local ilist = UI.CreateList(ibox, {
    { key = "itemName", title = L["Item"], weight = 1, kind = "item", nosort = true },
    { key = "total", title = L["Units"], width = 52, align = "RIGHT", nosort = true, text = function(r) return tostring(r.total) end },
    itemCol(1, L["2 h"]), itemCol(2, L["8 h"]), itemCol(3, L["24 h"]),
  }, { id = "counterparties.items", sortKey = "none", rowH = 26, onItemOpen = H.openMarket, onClick = function(d) H.openMarket(d) end,
    emptyText = L["No items in this range"], emptyHint = function() return UI.FilterHint({ range = true }) end, emptyAction = UI.ShowAllAction({ range = true }),
    onTooltip = function(r, t)
      t = S.TipOn(t)
      t:Line(" ")
      for i, d in ipairs(A.StatsMore.DURATIONS) do
        local x = r.byDuration[i]
        t:Line(L["%s: %d sold, %d expired, %d cancelled, %d lost"]:format( d.label, x.sold, x.expired, x.cancelled, x.lost), "white")
      end
    end })
  ilist.frame:SetPoint("TOPLEFT", ibox, "TOPLEFT", 0, -24)
  ilist.frame:SetPoint("BOTTOMRIGHT", ibox, "BOTTOMRIGHT", 0, 0)
  function du.Refresh()
    local d = data("ByDuration")
    local note = L["Units by posting duration.\nSell-through: the share that sold. Cancels don't count.\nLost: never resolved.\nSales with no matching posting are left out."]
    if A.Mode.Pro() then note = note .. "\n" .. L["Sell-through = sold / (sold + expired + lost)"] end
    duNote:SetText(note)
    local rows = {}
    for i, r in ipairs(d.durations) do rows[i] = r end
    local u = d.unknown
    if u.sold + u.expired + u.cancelled + u.lost > 0 then
      rows[#rows + 1] = { label = L["Unknown"], sold = u.sold, expired = u.expired, cancelled = u.cancelled, lost = u.lost,
        sellThrough = u.sellThrough }
    end
    dlist:SetRows(rows)
    local items = {}
    for i, r in ipairs(d.items) do
      items[i] = { itemName = r.name, itemID = r.itemID, link = r.link, total = r.total, byDuration = r.byDuration }
    end
    ilist:SetRows(items)
  end

  -- ## Buyers and sellers
  local by = section("buyers")
  local byNote = H.textBlock(by, nil, "foot", 6)
  local function partyList(titleText, rightSide, goldTitle, idKey)
    local box = CreateFrame("Frame", nil, by)
    if rightSide then
      box:SetPoint("TOPLEFT", by, "TOP", 6, 0)
      box:SetPoint("BOTTOMRIGHT", byNote, "TOPRIGHT", 0, 4)
    else
      box:SetPoint("TOPLEFT", by, "TOPLEFT", 0, 0)
      box:SetPoint("BOTTOMRIGHT", byNote, "TOP", -6, 4)
    end
    H.subheading(box, titleText, 0, 0)
    local list = UI.CreateList(box, {
      { key = "name", title = L["Name"], weight = 1, nosort = true, text = function(r) return r.name end },
      { key = "count", title = L["Count"], width = 44, align = "RIGHT", nosort = true, text = function(r) return tostring(r.count) end },
      { key = "units", drop = 1, title = L["Units"], width = 48, align = "RIGHT", nosort = true, text = function(r) return tostring(r.units) end },
      { key = "gold", title = goldTitle, width = 80, align = "RIGHT", nosort = true, text = function(r) return U.CoinsUnit(r.gold) end },
      { key = "share", drop = 2, title = L["Share"], width = 46, align = "RIGHT", nosort = true, text = function(r) return pctText(r.share) end },
    }, { id = "counterparties." .. idKey, sortKey = "none", rowH = 26, emptyText = L["No named counterparties in this range"], emptyHint = function() return UI.FilterHint({ range = true }) end,
      emptyAction = UI.ShowAllAction({ range = true }) })
    list.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -24)
    list.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    return list
  end
  local bl, sl = partyList(L["Top buyers"], false, L["Gross"], "buyers"), partyList(L["Top sellers"], true, L["Spent"], "sellers")
  byNote:SetText(L["Buyers from your sales, sellers from your purchases.\nShare: of the gold with named players. Your own characters are left out."])
  function by.Refresh()
    bl:SetRows(data("Buyers").rows)
    sl:SetRows(data("Sellers").rows)
  end

  -- ## Section list text
  local prevHead, prevDetail = page.ExtraHead, page.ExtraDetail
  function page:ExtraHead(key)
    if key == "durations" then
      local best = bestDuration()
      return best and L["%s h"]:format(best.hours) or "-", best and "text" or "dim"
    elseif key == "buyers" then
      local r = data("Buyers")
      return tostring(r.distinct), r.distinct > 0 and "text" or "dim"
    end
    return prevHead and prevHead(self, key)
  end
  function page:ExtraDetail(key, st)
    if key == "durations" then
      local best = bestDuration()
      return best and L["best sell-through %s at %s h"]:format(pctText(best.sellThrough), best.hours) or ""
    elseif key == "buyers" then
      return H.plural(data("Buyers").distinct, L["buyer"], L["buyers"]) .. ", " .. H.plural(data("Sellers").distinct, L["seller"], L["sellers"])
    end
    return prevDetail and prevDetail(self, key, st)
  end
end
