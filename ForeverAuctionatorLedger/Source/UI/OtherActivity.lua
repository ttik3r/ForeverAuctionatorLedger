-- "Other" view of the Activity page: gold that is not the auction house (questing, looting, mail, trades,
-- vendors, taxis, trainers).
-- A table (time, character, type, source, amount) with type chips and a totals line; the page range and the
-- character filter apply. Built by ActivityPage into its toolbar (`bar`), body (`f`) and footer line.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local U, O = A.Util, A.Other

-- The type badge and chips read S.KINDS (UI/Skin.lua); add the types without touching that file.
for _, k in ipairs(O.KINDS) do S.KINDS[k.key] = { label = k.label, color = k.color } end

local PARTS_SHOWN = 10 -- the rows of a folded row its tooltip lists; the rest is "+n more"

-- A folded Other row's tooltip lines (Other.Fold: parts, first, t), added to the S.Tip `tip`: its time span, then up to
-- PARTS_SHOWN parts "time  source  amount" and "+n more". Nothing for a plain row. Activity > Other and the Ledger page's
-- Recent activity.
function UI.AddFoldedParts(tip, d)
  if not d.parts then return end
  local day = date("%Y-%m-%d", d.first) == date("%Y-%m-%d", d.t) and "%H:%M:%S" or "%Y-%m-%d %H:%M:%S"
  tip:Line(date("%Y-%m-%d %H:%M:%S", d.first) .. " - " .. date(day, d.t))
  for i, p in ipairs(d.parts) do
    if i > PARTS_SHOWN then
      tip:Line(L["+%d more"]:format(#d.parts - PARTS_SHOWN))
      break
    end
    tip:Data(date("%H:%M:%S", p.t or 0) .. "  " .. O.SourceText(p.source, p.kind), S.Signed(p.amount))
  end
end

-- Returns { bar, list, kinds, Rows(), Refresh(), Export(), SetShown(on), Fit(width, y) }. The chips are a Skin.Flow
-- on the toolbar's second row (y px from its top): Fit lays them out from the left, folding what does not fit into More,
-- and keeps the Sessions button at the right end free.
-- One chip per kind without a `chip` (O.KINDS); Mail, Taxis and Respecs show under Other. kinds is keyed by chip.
function UI.CreateOtherView(page, f, bar, footer, ctx)
  local ov = { kinds = {} }
  local keys, under, order = {}, {}, {}
  for _, k in ipairs(O.KINDS) do
    order[#order + 1] = k.key -- the order the Type groups list in
    if k.chip then
      under[k.chip] = under[k.chip] or {}
      under[k.chip][#under[k.chip] + 1] = k.label
    else
      keys[#keys + 1] = k.key
      ov.kinds[k.key] = true
    end
  end

  ov.bar = CreateFrame("Frame", nil, bar) -- the whole toolbar: its children are placed by ov:Fit
  ov.bar:SetAllPoints(bar)
  ov.flow = S.Flow(ov.bar, { gap = 4, rowGap = 4, maxLines = 1 })
  ov.chips = {}
  local items = {}
  for _, k in ipairs(O.KINDS) do if not k.chip then
    local b = S.FitWidth(S.Button(ov.bar, k.label, 62, nil, function()
      S.ChipClick(keys, ov.kinds, ov.chips, k.key)
      page:Layout() -- More shows whether a folded chip is on
      page:Refresh()
    end), 62)
    S.ChipTip(b, under[k.key] and L["With %s"]:format(table.concat(under[k.key], ", ")) or nil)
    b:SetAccent(k.color)
    b:SetSelected(true)
    ov.chips[k.key] = b
    items[#items + 1] = { b = b, label = k.label, selected = function() return ov.kinds[k.key] end,
      pick = function()
        ov.kinds[k.key] = not ov.kinds[k.key]
        b:SetSelected(ov.kinds[k.key])
        page:Layout() -- More shows whether a folded chip is on
        page:Refresh()
      end }
  end end
  ov.flow:Set(items)
  ov.sessionsOn = false
  ov.toggle = S.FitWidth(S.Button(ov.bar, L["Sessions"], 72, nil, function() ov:SetSessions(not ov.sessionsOn); page:Refresh() end), 72)
  local hint = S.Text(ov.bar, S.FONT_SMALL, "RIGHT", S.C.dim)
  hint:SetPoint("RIGHT", ov.toggle, "LEFT", -8, 0)
  hint:SetText(L["Not part of AH profit."])

  -- Row 2 of the toolbar, y px from its top: the Sessions button at the right end, the chips from the left, folding
  -- into More when they do not fit one line.
  function ov:Fit(width, y)
    local toggleW = self.toggle:GetWidth()
    self.toggle:ClearAllPoints()
    self.toggle:SetPoint("TOPRIGHT", self.bar, "TOPRIGHT", 0, -y)
    local reserve = toggleW + 8
    local used = 0
    if self.sessionsOn then
      for _, b in pairs(self.chips) do b:Hide() end
      self.flow.more:Hide()
    else
      self.flow:Fit(width, { x = 0, y = y, reserve = reserve })
      for _, it in ipairs(self.flow.items) do if it.b:IsShown() then used = used + it.b:GetWidth() + 4 end end
      if self.flow.more:IsShown() then used = used + self.flow.more:GetWidth() + 4 end
    end
    -- the hint sits left of Sessions when the row has room for it
    hint:SetShown(width == 0 or (width - reserve - used - 12 >= hint:GetStringWidth()))
  end

  local function rowTip(d, tip)
    tip = S.TipOn(tip)
    tip:Title(O.KIND_LABEL[d.kind] or d.kind)
    if d.t and not d.parts then
      tip:Line(date("%Y-%m-%d %H:%M:%S", d.t))
    end
    if d.source and d.source ~= "" then tip:Line(O.SourceText(d.source, d.kind)) end
    tip:Line((d.amount >= 0 and L["Received %s"] or L["Paid %s"]):format(U.Coins(math.abs(d.amount), true)))
    if d.itemCount and d.itemCount > 0 then tip:Line((d.itemCount == 1 and L["%s item with it"] or L["%s items with it"]):format(d.itemCount)) end
    if d.char and d.char ~= "" then tip:Line(L["Character: %s"]:format(d.char)) end
    UI.AddFoldedParts(tip, d)
    if d.manual then tip:Line(L["Manual entry (right-click to edit or delete)"], "gold") end
    if d.edited then
      tip:Line(L["Edited by hand"], "gold")
      for _, line in ipairs(A.Manual.OrigLines(d.orig)) do tip:Line(line) end
    end
  end

  -- A vendor or mount line (Other.RowItem) reads as an auction row: the item's icon (the question mark while its id is
  -- unknown) and its name in the quality colour, the count in its own column. Any other line is its text, as before.
  local function sourceText(r)
    local name, _, prefix, id = O.RowItem(r, S.IDForName)
    return (name and S.VendorItemName(name, id, prefix) or O.SourceText(r.source, r.kind)) .. S.Color(A.Manual.Mark(r), "muted")
  end
  local function qtyText(r)
    local name, count = O.RowItem(r, S.IDForName)
    return name and tostring(count) or ""
  end
  local cols = {
    { key = "t", title = L["When"], width = 76, text = function(r) return S.Color(U.Ago(time() - (r.t or 0)), "muted") end },
    { key = "char", title = L["Character"], weight = 22, firstAsc = true, text = function(r) return S.Color(r.char or "", "muted") end },
    { key = "kind", title = L["Type"], width = 92, firstAsc = true, kind = "badge", badge = function(r) return r.kind end },
    { key = "source", title = L["Source"], weight = 40, firstAsc = true, kind = "item", flush = true, text = sourceText },
    { key = "qty", title = L["Qty"], width = 50, nosort = true, drop = 1, text = qtyText },
    { key = "amount", title = L["Amount"], width = 124, text = function(r) return S.Signed(r.amount) end },
  }
  ov.list = UI.CreateList(f, cols, { sortKey = "t", sortAsc = false, id = "activity.other", ownMenu = true, onSort = function() page:Refresh() end,
    onTooltip = rowTip, emptyText = L["No other activity for this filter"], emptyHint = function() return page:EmptyHint() end,
    emptyAction = page.showAll,
    onClick = function(d, button, row)
      if button == "RightButton" and row and not d.n then page.RowMenu(row, d) end
    end,
    onSelect = function(d, mode) page:Select(ov.list, d, mode) end,
    canRange = function() return page:CanRange() end,
    isSelected = function(d) return page:IsSelected(d) end })
  ov.list.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  ov.list.frame:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 2, 4)
  ov.list.frame:Hide()
  ov.bar:Hide()

  -- Sessions: the last 10 play sessions with what they earned (Sessions.Rows, pure).
  local function hours(h)
    local m = math.floor(h * 60 + 0.5)
    return m >= 60 and L["%dh %02dm"]:format(math.floor(m / 60), m % 60) or L["%sm"]:format(m)
  end
  local scols = {
    { key = "start", title = L["Started"], width = 76, nosort = true, text = function(r) return S.Color(U.Ago(time() - (r.start or 0)), "muted") end },
    { key = "zones", title = L["Zones"], weight = 40, nosort = true, text = function(r) return r.zones ~= "" and r.zones or "-" end },
    { key = "hours", title = L["Time"], width = 70, nosort = true, text = function(r) return hours(r.hours) .. (r.open and "*" or "") end },
    { key = "gold", title = L["Gold"], width = 84, nosort = true, text = function(r) return U.CoinsShort(r.gold) end },
    { key = "itemValue", title = L["Items"], width = 84, nosort = true, text = function(r) return U.CoinsShort(r.itemValue) end },
    { key = "repairs", title = L["Repairs"], width = 84, nosort = true, text = function(r) return r.repairs > 0 and S.Color(U.CoinsShort(r.repairs), "red") or "-" end },
    { key = "gph", title = L["g/h"], width = 90, nosort = true, text = function(r) return r.gph and S.Signed(math.floor(r.gph)) or "-" end },
  }
  ov.sessions = UI.CreateList(f, scols, { sortKey = "none", rowH = 26, id = "activity.sessions",
    onTooltip = function(r, tip)
      tip = S.TipOn(tip)
      tip:Title((r.char or "") .. "  " .. date("%Y-%m-%d %H:%M", r.start or 0))
      tip:Line(L["%s items looted, net %s"]:format(r.items, U.Coins(math.floor(r.net), true)))
      if r.played then tip:Line(L["Played %s on this character"]:format(hours(r.played / 3600))) end
    end, emptyText = L["No sessions recorded yet"] })
  ov.sessions.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  ov.sessions.frame:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 2, 4)
  ov.sessions.frame:Hide()

  function ov:SetSessions(on)
    self.sessionsOn = on and true or false
    self.toggle:SetSelected(self.sessionsOn)
    page:Layout()
  end

  -- The type labels the chips hide (the empty list names them), and every chip on again (the empty list's Show all).
  function ov:HiddenKinds()
    local hidden = {}
    for _, k in ipairs(keys) do if not self.kinds[k] then hidden[#hidden + 1] = S.KINDS[k].label end end
    return hidden
  end
  function ov:ShowAllKinds() S.ChipsAll(keys, self.kinds, self.chips) end

  -- The chip filter for every kind: a kind shown under another chip follows that chip.
  function ov:KindFilter()
    local on = {}
    for _, k in ipairs(O.KINDS) do on[k.key] = self.kinds[k.chip or k.key] end
    return on
  end

  -- The filtered rows, one per record, newest first (or by the list's sort): totals, export and the selection sum.
  -- fold: also return the rows the list shows (O.Fold), in the same sort.
  function ov:Rows(fold)
    local rows = O.Rows(A.DB.Get(), UI.Range(), UI.state.char, time(), self:KindFilter(), UI.Extra())
    local shown = fold and O.Fold(rows)
    local key, asc = self.list.sortKey, self.list.sortAsc
    if not (key == "t" and asc == false) then
      A.Query.Sort(rows, key, asc)
      if shown then A.Query.Sort(shown, key, asc) end
    end
    return rows, shown
  end

  -- The rows grouped by page.group (Type, Character, Day, Month): transfers stay out unless included, like Totals.
  function ov:GroupRows(rows)
    local counted = rows
    if not O.IncludeTransfers() then
      counted = {}
      for _, r in ipairs(rows) do if r.kind ~= "transfer" then counted[#counted + 1] = r end end
    end
    return page:GroupRows(counted, order)
  end

  function ov:Refresh()
    if self.sessionsOn then
      local rows = A.Sessions.Rows(A.DB.Get(), A.Sessions.SHOW)
      self.sessions:SetRows(rows)
      local net, hrs = 0, 0
      for _, r in ipairs(rows) do net, hrs = net + r.net, hrs + r.hours end
      local text = L["%d sessions    Net %s    %s"]:format(#rows, S.Signed(math.floor(net)), hours(hrs))
      if A.Mode.Pro() then text = text .. "    " .. L["Gold per hour = (looted gold + items at market - repairs) / hours"] end
      footer:SetText(text)
      return
    end
    local rows, shown = self:Rows(page.group == "none")
    if page.group == "none" then
      for _, r in ipairs(shown) do -- the item id (found by name for an older line) and whether the row has an item icon
        local name, _, _, id = O.RowItem(r, S.IDForName)
        r.itemID, r.noIcon = id, name == nil
      end
      self.list:SetRows(shown)
    else
      page.groups:SetRows(self:GroupRows(rows))
    end
    local t = O.Totals(rows)
    page:SetFooter(rows, L["%d events    In %s    Out %s    Net %s"]:format(t.count,
      S.Color(U.CoinsShort(t.inn), "green"), S.Color(U.CoinsShort(t.out), "red"), S.Signed(t.net)))
  end

  function ov:Export()
    local rows = self:Rows()
    if page.group == "none" then return O.CSV(rows) end
    return A.Query.GroupCSV(self:GroupRows(rows))
  end

  function ov:SetShown(on) self.bar:SetShown(on) end
  return ov
end
