-- Bags page: what the bag sell advisor (Ledger/SellAdvisor.lua) found, one column per way to sell it (Post on the
-- AH, Sell to a vendor, Disenchant, always in that order, side by side whatever the window's width: a narrow window
-- shrinks the columns and truncates names, nothing moves). Above the columns the grand total, below them what was
-- skipped. Each column has a header (way, units, the column total and its share of the grand total) and the way's
-- items; a way with more than SellAdvisor.TYPE_MIN items and two or more types is split into collapsible type
-- groups (chevron, type, units, subtotal; biggest subtotal first). A way with no items keeps its column and shows
-- one dim line, so the layout never shifts. Each column scrolls on its own with the mouse wheel.
-- The type sub-headers are always there (a column with one type or five items too); each shows the type's units, the
-- % change of its held units and its subtotal. A switch at the left of the top bar picks the view, Sell action (the
-- three ways, the default) or Stash (what is held, in the Bags, Bank and Mail columns: Inventory.Storage, with a
-- character dropdown); a second switch picks the change window (24h, 72h, 7d) in both. The % is today's price against
-- the price N days ago after the AH cut, over the units held (Market.HeldPrices). A "%" chip left of the window switch
-- hides the % on the rows, the type and column headers, the headline and the Stash hover (the gold change stays) and
-- gives its width to the names. In Stash a person chip left of the % chip hides the holder part of the "xN · holder"
-- tags the same way, and counts the characters not read yet instead of naming them. settings.bagsView, bagsWindow,
-- bagsNoPct and bagsNoNames keep the choices; the picked character lasts until logout or /reload (each login opens on
-- the character you play).
-- The entries come from UI.BagsGroupEntries and the item hover is UI.ShowBagsTooltip (UI/BagsList.lua, the narrow
-- list of the Auction House panel's Bags tab); only SellAdvisor decides anything. A right-click keeps an item
-- (Ledger/Kept.lua): it leaves the columns, and the footer counts the kept items (the AH panel's list shows them).
--   bc = UI.CreateBagsColumns(parent)
--   bc.frame        the widget's frame: the host anchors, shows and hides it
--   bc.bar          the bar over the columns: the grand total (bc.total) and the "Disenchant (N)" button (bc.de, opens
--                   the Disenchant helper, UI/DEHelper.lua; the Disenchant column's header opens it too)
--   bc.cols         the three columns { action, frame, head, body, rows, empty, group, offset }
--   bc:Render()     redraw from SellAdvisor's last pass
--   bc:Open(arg)   show only a sale way, scroll to an item ID, or show all ways (nil)
--   bc:Entries(a)   the entries column a ("ah", "vendor", "de"; in Stash "bags", "bank", "mail") draws, in order,
--                   collapsed groups left out; a second value is the column's empty or not-read-yet line
--   bc:View() bc:Window() bc:Char() bc:Pct() bc:Names()   the view ("sell" | "stash"), the window in days (1, 3, 7),
--                   the picked character, whether the % change shows and whether Stash names the holders
--   bc:SetView(v) bc:SetWindow(d) bc:SetChar(c) bc:SetPct(on) bc:SetNames(on)   what the switches and the dropdown
--                   call (they save the choice, except SetChar: the picked character lasts until logout or /reload)
-- While visible the widget asks SellAdvisor for a new pass after a burst of bag events or records, and redraws
-- when a pass finishes. UI.CreateBagsPage wraps it as the Ledger view's Bags page (Ledger and Goblinomics).
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util
local pickedChar -- the Stash character picked this session ("" = All characters); nil = the character you play

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ARROW = "Interface\\Buttons\\UI-SortArrow" -- the list headers' sort arrow, turned into a chevron
-- the repo's characters icon (Settings, Stats), on the names chip
local PERSON = "Interface\\Icons\\INV_Misc_GroupNeedMore"
local WEIGHTS = { 1.35, 1, 1 } -- AH is the long column
local EMPTY = { ah = L["Nothing to post"], vendor = L["Nothing to sell"], de = L["Nothing to disenchant"] }
local WAY_MODULE = { vendor = "vendor", de = "disenchant" } -- the ways that are a module's work (A.Modules)
local PAD, INSET, MAX_ROWS = 4, 2, 60 -- gap around and between the columns, the panel border, most rows a column draws
local GUTTER = 8 -- the right edge of a row's amount, clear of the scroll marker
local NAME_MIN = 40 -- the least a Stash item name keeps beside its "xN · holder" tag
local GREY = "|cff9d9d9d"
local INDENT = 10 -- the items under a type sub-header sit this far in (as in UI.BagsGroupEntries)
local WINDOWS = { 1, 3, 7 } -- days; the change window switch
local WINDOW_LABEL = { [1] = L["24h"], [3] = L["72h"], [7] = L["7d"] }
local LOC_LABEL = { bags = L["Bags"], bank = L["Bank"], mail = L["Mail"] }
local LOC_EMPTY = { bags = L["Nothing in the bags"], bank = L["Nothing in the bank"], mail = L["No items in the mail"] }
local LOC_UNREAD = { bank = L["Open %s's bank once"],
  mail = L["Open %s's mailbox once"] }
local CTRL_H = 26 -- the bar's row of switches

-- The % change of { now, before } (the held units priced both times), nil when unknown.
local function pctOf(w)
  if not (w and w.before and w.before > 0) then return nil end
  return (w.now - w.before) / w.before * 100
end
local function pctText(pct)
  if not pct then return "" end
  return S.Color(A.Market.PctText(pct), pct > 0.05 and "green" or pct < -0.05 and "red" or "dim")
end
local function winSum(into, w)
  if w then into.now, into.before = into.now + w.now, into.before + w.before end
end

local function fs(parent, color)
  return S.Text(parent, S.FONT_SMALL, "LEFT", color)
end

-- Hover of a Stash item: the item, where it is held, its price now, the price and the held units' gain or loss at
-- each window (the % too unless the Bags % chip hides it), and each character's units when several hold it. it = a
-- Stash row item (units, value, win by window, chars); prices = { priceOf, thenOf } (Market.HeldPrices), all = the
-- characters (for short names), picked = the character the Stash dropdown shows (nil = all).
function UI.ShowStashTooltip(owner, anchor, it, name, prices, all, picked)
  local tip = S.Tip(owner, anchor)
  if not tip then return end
  local shown = GameTooltip.SetItemByID and A.Tooltip.OwnRow(GameTooltip.SetItemByID, GameTooltip, it.itemID)
  if not shown then shown = A.Tooltip.OwnRow(GameTooltip.SetHyperlink, GameTooltip, "item:" .. it.itemID) end
  if not shown then tip:Title(name or "?") end
  tip:Line(L["%s x%d: %s"]:format(LOC_LABEL[it.loc], it.count, it.total > 0 and U.CoinsShort(it.total) or "-"), "gold")
  if it.bound then tip:Line(L["Soulbound"], "dim") end
  -- bound units: their vendor price, now and at every window (Inventory.Storage); none without one, never the AH's
  local unit = it.bound and it.total > 0 and it.total / it.count or nil
  local now, showPct = unit or not it.bound and prices.priceOf(it.itemID) or nil, not UI.Settings().bagsNoPct
  tip:Data(L["Price now"], now and U.CoinsShort(now) .. (it.vendor and GREY .. " " .. L["vendor"] .. "|r" or "") or "-")
  for _, d in ipairs(WINDOWS) do
    local was, w = unit or not it.bound and prices.thenOf(it.itemID, d) or nil, it.wins and it.wins[d]
    local right = was and U.CoinsShort(was) or it.bound and "-" or S.Color(L["no old price"], "dim")
    if w and w.before > 0 then
      local diff = w.now - w.before
      right = right .. "  " .. S.Color((diff > 0 and "+" or "") .. U.CoinsShort(diff) .. (showPct and " " .. A.Market.PctText(pctOf(w)) or ""),
        diff > 0 and "green" or diff < 0 and "red" or "dim")
    end
    tip:Data(L["%s ago"]:format(WINDOW_LABEL[d]), right)
  end
  local n = 0
  for _ in pairs(it.chars or {}) do n = n + 1 end
  -- the holders stay in the hover when the rows hide them (not for a picked character: the rows show only theirs)
  if n > 1 or (n == 1 and UI.Settings().bagsNoNames and not picked) then
    local list = {}
    for c in pairs(it.chars) do list[#list + 1] = c end
    table.sort(list)
    for _, c in ipairs(list) do tip:Data(A.Inventory.ShortName(c, all), it.chars[c]) end
  end
  tip:Hint("right", L["Ledger Shopping List, Watchlist, keep or ignore"])
  tip:Show()
end

function UI.CreateBagsColumns(parent)
  local SA = A.SellAdvisor
  local I, M = A.Inventory, A.Market
  local bc = { cols = {}, collapsed = {} }
  local f = CreateFrame("Frame", nil, parent)
  bc.frame = f
  local function rowH() return S.RowH(20, S.Fonts.small) end
  local function headH() return S.RowH(24, S.Fonts.small) end

  -- Grand total on top, the skipped note below.
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bc.bar = bar
  -- Two rows: the switches (view at the left, change window at the right), then the headline with the Disenchant
  -- button (Sell action) or the character dropdown (Stash) at its right.
  local row1 = CreateFrame("Frame", nil, bar)
  row1:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
  row1:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
  local row2 = CreateFrame("Frame", nil, bar)
  row2:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
  row2:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
  bc.viewButtons, bc.windowButtons = {}, {}
  local prev
  for _, v in ipairs({ { "sell", L["Sell action"] }, { "stash", L["Stash"] } }) do
    local b = S.FitWidth(S.Button(row1, v[2], 84, nil, function() bc:SetView(v[1]) end), 84)
    b:SetPoint("LEFT", prev or row1, prev and "RIGHT" or "LEFT", prev and 4 or 6, 0)
    bc.viewButtons[v[1]], prev = b, b
  end
  prev = nil
  for i = #WINDOWS, 1, -1 do
    local d = WINDOWS[i]
    local b = S.FitWidth(S.Button(row1, WINDOW_LABEL[d], 40, nil, function() bc:SetWindow(d) end), 40)
    b:SetPoint("RIGHT", prev or row1, prev and "LEFT" or "RIGHT", prev and -4 or -6, 0)
    bc.windowButtons[d], prev = b, b
  end
  -- the % chip: shows (selected) or hides the % change
  bc.pctButton = S.FitWidth(S.Button(row1, "%", 30, nil, function() bc:SetPct(not bc:Pct()) end), 30)
  bc.pctButton:SetPoint("RIGHT", prev, "LEFT", -12, 0)
  bc.pctButton:SetScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if not tip then return end
    tip:Title(L["Change in percent"], "gold")
    tip:Line(L["The gold change in the headline stays."], nil, true)
    tip:Hint("click", L["show or hide it beside the amounts"]):Show()
  end)
  bc.pctButton:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  -- the person chip (Stash only, where the rows carry a holder): shows (selected) or hides the holder part of the tags
  bc.namesButton = S.FitWidth(S.Button(row1, "", 30, nil, function() bc:SetNames(not bc:Names()) end), 30)
  bc.namesButton:SetPoint("RIGHT", bc.pctButton, "LEFT", -4, 0)
  bc.namesButton.icon = bc.namesButton:CreateTexture(nil, "OVERLAY")
  bc.namesButton.icon:SetTexture(PERSON)
  bc.namesButton.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  bc.namesButton.icon:SetSize(16, 16)
  bc.namesButton.icon:SetPoint("CENTER", bc.namesButton, "CENTER", 0, 0)
  bc.namesButton:SetScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if tip then tip:Title(L["Character names"], "gold"):Hint("click", L["show or hide who holds each item"]):Show() end
  end)
  bc.namesButton:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  bc.de = S.Button(row2, L["Disenchant (%d)"]:format(0), 110, nil, function() UI.OpenDisenchant() end)
  S.FitWidth(bc.de, 110)
  bc.de:SetPoint("RIGHT", row2, "RIGHT", -6, 0)
  bc.total = fs(row2)
  bc.total:SetPoint("LEFT", row2, "LEFT", 8, 0)
  bc.total:SetWordWrap(false)
  bc.meas = fs(bar) -- measures the widest % for the rows
  bc.meas:Hide()
  local foot = CreateFrame("Frame", nil, f)
  foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  bc.foot = foot
  local footLine = S.Divider(foot, C.border, 0.9)
  footLine:SetPoint("TOPLEFT", foot, "TOPLEFT", 0, 0)
  footLine:SetPoint("TOPRIGHT", foot, "TOPRIGHT", 0, 0)
  bc.note = fs(foot, C.muted)
  bc.note:SetPoint("LEFT", foot, "LEFT", 8, 0)
  bc.note:SetPoint("RIGHT", foot, "RIGHT", -8, 0)
  local barLine = S.Divider(bar, C.border, 0.9)
  barLine:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
  barLine:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)

  local cols = CreateFrame("Frame", nil, f)
  cols:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", PAD, -PAD)
  cols:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", -PAD, PAD)
  bc.colsFrame = cols

  -- ## One row: a type sub-header (chevron, type, subtotal) or an item (icon, name, value)
  local function newRow(col, i)
    local r = CreateFrame("Button", nil, col.body)
    r:SetPoint("TOPLEFT", col.body, "TOPLEFT", 0, 0)
    r:SetPoint("TOPRIGHT", col.body, "TOPRIGHT", 0, 0)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    S.SetColor(r.bg, C.hi)
    r:SetHighlightTexture(WHITE, "ADD")
    local hl = r:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    r.chev = r:CreateTexture(nil, "OVERLAY")
    r.chev:SetTexture(ARROW)
    r.chev:SetSize(8, 7)
    r.chev:SetPoint("LEFT", r, "LEFT", 6, 0)
    S.Track(r.chev, function(t) t:SetVertexColor(C.muted[1], C.muted[2], C.muted[3]) end)
    r.icon = S.Icon(r, 16)
    r.pct = fs(r, C.num)
    r.pct:SetJustifyH("RIGHT")
    r.pct:SetPoint("RIGHT", r, "RIGHT", -GUTTER, 0)
    r.amount = fs(r, C.num)
    r.amount:SetJustifyH("RIGHT")
    r.amount:SetPoint("RIGHT", r.pct, "LEFT", 0, 0)
    r.tag = fs(r, C.dim)
    r.tag:SetJustifyH("LEFT")
    r.tag:SetWordWrap(false)
    r.tag:SetPoint("RIGHT", r.amount, "LEFT", 0, 0)
    r.name = fs(r)
    r.name:SetWordWrap(false)
    r.kind, r.x = false, false
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button)
      local e = self.e
      if e and e.sub then
        bc.collapsed[self.key] = not bc.collapsed[self.key] or nil
        bc:Render()
      elseif e and e.it and e.it.itemID and button == "RightButton" then
        if GameTooltip then GameTooltip:Hide() end
        UI.OpenItemMenu(self, e.it.itemID)
      elseif e and e.it and e.it.itemID and not UI.SearchItemClick(e.it.link or e.it.itemID, e.name) then -- Shift with the AH open: the Shopping tab searches it
        UI.PeekItem(e.it.itemID)
      end
    end)
    r:SetScript("OnEnter", function(self)
      local it = self.e and self.e.it
      local anchor = col.index == 3 and "ANCHOR_LEFT" or "ANCHOR_RIGHT"
      if it and it.stash then UI.ShowStashTooltip(self, anchor, it, self.e.name, bc.stash.prices, bc.stash.chars, bc.stash.char)
      elseif it then UI.ShowBagsTooltip(self, anchor, it, self.e.name) end
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    col.rows[i] = r
    return r
  end

  -- The name starts after the chevron (sub-header) or the icon (item), x in from the row's left edge.
  local function place(r, kind, x)
    if r.kind == kind and r.x == x then return end
    r.kind, r.x = kind, x
    r.icon:ClearAllPoints()
    r.name:ClearAllPoints()
    if kind == "sub" then
      r.chev:ClearAllPoints()
      r.chev:SetPoint("LEFT", r, "LEFT", x, 0)
      r.name:SetPoint("LEFT", r.chev, "RIGHT", 6, 0)
    else
      r.icon:SetPoint("LEFT", r, "LEFT", x, 0)
      r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    end
    r.name:SetPoint("RIGHT", r.tag, "LEFT", -6, 0)
  end

  -- ## Columns
  local frames = {}
  for i, action in ipairs(SA.ACTIONS) do
    local col = { action = action, index = i, rows = {}, offset = 0 }
    local p = S.Panel(cols)
    col.frame = p
    frames[i] = p
    p:EnableMouseWheel(true)
    p:SetScript("OnMouseWheel", function(_, delta)
      col.offset = math.max(0, col.offset - delta * 3)
      bc:Render()
    end)
    local head = CreateFrame("Frame", nil, p)
    head:SetPoint("TOPLEFT", p, "TOPLEFT", INSET, -INSET)
    head:SetPoint("TOPRIGHT", p, "TOPRIGHT", -INSET, -INSET)
    head.bg = head:CreateTexture(nil, "BACKGROUND")
    head.bg:SetAllPoints()
    S.SetColor(head.bg, C.navBg)
    local line = S.Divider(head, C.border, 0.9)
    line:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 0, 0)
    line:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", 0, 0)
    head.amount = fs(head)
    head.amount:SetJustifyH("RIGHT")
    head.amount:SetPoint("RIGHT", head, "RIGHT", -GUTTER, 0)
    head.name = fs(head)
    head.name:SetPoint("LEFT", head, "LEFT", 8, 0)
    head.name:SetPoint("RIGHT", head.amount, "LEFT", -6, 0)
    col.head = head
    if action == "de" then -- the Disenchant header opens the helper
      head:EnableMouse(true)
      head:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" and bc:View() == "sell" then UI.OpenDisenchant() end end)
      head:SetScript("OnEnter", function(self)
        if bc:View() ~= "sell" then return end
        local tip = S.Tip(self, "ANCHOR_BOTTOM")
        if tip then tip:Title(L["Disenchant helper"], "gold"):Hint("click", L["open the Disenchant helper"]):Show() end
      end)
      head:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    local body = CreateFrame("Frame", nil, p)
    body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, 0)
    body:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -INSET, INSET)
    col.body = body
    col.empty = fs(body, C.dim)
    col.empty:SetWordWrap(true)
    col.empty:SetPoint("TOPLEFT", body, "TOPLEFT", 8, -8)
    col.empty:SetPoint("TOPRIGHT", body, "TOPRIGHT", -8, -8)
    if WAY_MODULE[action] then
      local section, card = A.Settings.ModuleCard(WAY_MODULE[action])
      col.settings = UI.SettingsLink(body, L["Settings > %s"]:format(A.Settings.Place(section, card)), section, card)
      col.settings:SetPoint("TOPLEFT", col.empty, "BOTTOMLEFT", 0, -6)
      col.settings:SetFrameLevel(body:GetFrameLevel() + 30) -- over the rows the way's items still list
      col.settings:Hide()
    end
    col.thumb = body:CreateTexture(nil, "OVERLAY")
    col.thumb:SetWidth(3)
    S.SetColor(col.thumb, C.gold, 0.45)
    col.thumb:Hide()
    bc.cols[i] = col
  end
  S.SplitH(cols, frames, WEIGHTS, PAD)

  local selected
  local function fillWidth()
    if not selected then return end
    selected:ClearAllPoints()
    selected:SetAllPoints(cols)
  end
  cols:HookScript("OnSizeChanged", fillWidth) -- SplitH reapplies the default anchors on resize

  function bc:Open(arg)
    if arg ~= nil then UI.Settings().bagsView = nil end -- a way or an item is a Sell action thing
    local way = WAY_MODULE[arg] and arg
    self.focusID = not way and arg or nil
    selected = nil
    for _, col in ipairs(self.cols) do
      col.frame:SetShown(not way or col.action == way)
      if col.action == way then
        selected = col.frame
        col.offset = 0
      end
    end
    if selected then fillWidth() else cols.Relayout() end
  end

  -- ## Settings: the view, the window and the character
  function bc:View() return UI.Settings().bagsView == "stash" and "stash" or "sell" end
  function bc:Window()
    local d = UI.Settings().bagsWindow
    return (d == 1 or d == 3) and d or 7
  end
  function bc:Pct() return not UI.Settings().bagsNoPct end
  function bc:Names() return not UI.Settings().bagsNoNames end
  -- The characters Stash can show: every one with a snapshot that is not ignored.
  local function knownChars()
    local out = {}
    for c, inv in pairs(A.DB.Get().inv or {}) do
      if type(inv) == "table" and not A.Query.IsIgnored(c) then out[#out + 1] = c end
    end
    table.sort(out)
    return out
  end
  -- The picked character, nil = all. Not saved: until a pick this session it is the character you play (when it has
  -- an inventory snapshot and is not ignored); a character that is gone or ignored counts as all.
  function bc:Char()
    local c = pickedChar
    if c == nil then c = U.Char() end
    if type(c) ~= "string" or c == "" then return nil end
    local inv = A.DB.Get().inv
    return inv and type(inv[c]) == "table" and not A.Query.IsIgnored(c) and c or nil
  end
  local function resetScroll() for _, col in ipairs(bc.cols) do col.offset = 0 end end
  function bc:SetView(v)
    UI.Settings().bagsView = v == "stash" and v or nil
    selected = nil
    for _, col in ipairs(self.cols) do col.frame:Show() end
    cols.Relayout()
    resetScroll()
    self:Render()
  end
  function bc:SetWindow(d)
    UI.Settings().bagsWindow = d ~= 7 and d or nil
    self:Render()
  end
  function bc:SetPct(on)
    UI.Settings().bagsNoPct = not on or nil
    self:Render()
  end
  function bc:SetNames(on)
    UI.Settings().bagsNoNames = not on or nil
    self:Render()
  end
  function bc:SetChar(c)
    pickedChar = c
    resetScroll()
    self:Render()
  end

  bc.dropdown = S.Dropdown(row2, { width = 130, fit = true,
    items = function()
      local list, me = knownChars(), U.Char()
      local out = { { value = "", text = L["All characters"] } }
      for _, c in ipairs(list) do if c == me then out[#out + 1] = { value = c, text = I.ShortName(c, list) } end end
      for _, c in ipairs(list) do if c ~= me then out[#out + 1] = { value = c, text = I.ShortName(c, list) } end end
      return out
    end,
    get = function() return bc:Char() or "" end,
    set = function(v) bc:SetChar(v) end })
  bc.dropdown.frame:SetPoint("RIGHT", row2, "RIGHT", -6, 0)

  -- ## Prices for the change: Sell action's items, per pass of prices and window
  local function sellPrices(win)
    local H = A.History
    local stamp = (H and H.Stamp() or 0) .. "|" .. I.Stamp()
    local R = SA.state.result
    local c = bc.sellChg
    if not c or c.R ~= R or c.stamp ~= stamp then
      c = { R = R, stamp = stamp, by = {} }
      c.nowOf, c.thenOf = M.HeldPrices()
      bc.sellChg = c
    end
    c.by[win] = c.by[win] or {}
    return c, c.by[win]
  end
  -- { now, before } of a Sell action item's units that have a price now and `win` days ago, nil without.
  local function sellWin(it, win)
    local c, by = sellPrices(win)
    local w = by[it]
    if w == nil then
      w = false
      local id = it.itemID
      if id then
        local key = M.LinkPriceKey(id, it.link)
        -- both prices from one key, never another's: a version without a price of its own has no change
        local now = c.nowOf(key)
        local before = now and c.thenOf(key, win)
        if now and before then w = { now = now * (it.count or 1), before = before * (it.count or 1) } end
        if now and not before then by.missing = (by.missing or 0) + 1 end
      end
      by[it] = w
    end
    return w or nil
  end
  local function sellSum(items, win)
    local sum = { now = 0, before = 0 }
    for _, it in ipairs(items) do winSum(sum, sellWin(it, win)) end
    return sum
  end

  -- ## Stash data: Inventory.Storage for the picked character (or all), cached until the view, character, window,
  -- data version, bag stamp or price stamp changes
  -- vendorOnly(itemID): the vendor price of an item never priced (Market.HeldPrices); its row and a bound row say "vendor"
  local function typeCol(rows, loc, win, vendorOnly)
    local by, types = {}, {}
    for _, row in ipairs(rows.items) do
      local class, sub = A.StatsMore.ClassOf(row.itemID)
      local key, label = SA.TypeOf(class, sub)
      local t = by[key]
      if not t then
        t = { key = key, label = label, items = {}, total = 0, count = 0, win = { now = 0, before = 0 } }
        by[key] = t
        types[#types + 1] = t
      end
      t.items[#t.items + 1] = { itemID = row.itemID, count = row.count, total = row.value, win = row.win[win], wins = row.win,
        chars = row.chars, stash = true, loc = loc, bound = row.bound,
        vendor = row.bound or vendorOnly(row.itemID) ~= nil }
      t.total, t.count = t.total + row.value, t.count + row.count
      winSum(t.win, row.win[win])
    end
    table.sort(types, function(x, y)
      if x.total ~= y.total then return x.total > y.total end
      return x.label < y.label
    end)
    return { count = rows.count, total = rows.value, win = rows.win[win], types = types }
  end
  local function stashData()
    local char, win, H = bc:Char(), bc:Window(), A.History
    local key = table.concat({ char or "", win, A.Data.version, I.Stamp(), H and H.Stamp() or 0 }, "|")
    local c = bc.stash
    if c and c.key == key then return c end
    local all = knownChars()
    local priceOf, thenOf, vendorOnly = M.HeldPrices()
    local R = I.Storage(A.DB.Get(), char and { char } or all, priceOf, thenOf, WINDOWS)
    c = { key = key, R = R, char = char, chars = all, cols = {}, prices = { priceOf = priceOf, thenOf = thenOf } }
    for _, loc in ipairs(I.LOCS) do c.cols[loc] = typeCol(R.locs[loc], loc, win, vendorOnly) end
    bc.stash = c
    return c
  end
  function bc:StashData() return stashData() end
  local function names(list, all)
    local out = {}
    for i, c in ipairs(list) do out[i] = I.ShortName(c, all) end
    return table.concat(out, ", ")
  end

  -- ## Data
  local function groupOf(action)
    local R = SA.state.result
    for _, g in ipairs(R and R.groups or {}) do
      if g.action == action then return g end
    end
  end

  -- The entries of a way's column with the collapsed type groups left out (each sub-header says whether it is open).
  function bc:Entries(action)
    local out, hidden = {}, false
    local function add(entries)
      for _, e in ipairs(entries) do
        if e.sub then
          hidden = self.collapsed[e.key] == true
          e.open = not hidden
          out[#out + 1] = e
        elseif not hidden then
          out[#out + 1] = e
        end
      end
    end
    if self:View() == "stash" then
      local c = stashData()
      local cd = c.cols[action]
      if not cd then return out end
      local unread = {}
      for _, ch in ipairs(c.char and { c.char } or c.chars) do
        if c.R.unread[ch] and c.R.unread[ch][action] then unread[#unread + 1] = ch end
      end
      if cd.count == 0 and c.char and unread[1] then
        local who = I.ShortName(c.char, c.chars)
        return out, LOC_UNREAD[action]:format(who)
      end
      if not c.char and unread[1] then
        -- the person chip off hides the names here too: a count instead
        local note = self:Names() and L["Not read yet: %s"]:format(names(unread, c.chars))
          or #unread == 1 and L["Not read yet: 1 character"] or L["Not read yet: %d characters"]:format(#unread)
        out[1] = { note = note }
      end
      if cd.count == 0 then
        if not out[1] then return out, LOC_EMPTY[action] end
        out[2] = { note = LOC_EMPTY[action] }
      end
      for _, t in ipairs(cd.types) do
        local list = { { sub = t, indent = INDENT, key = "stash:" .. action .. ":" .. t.key } }
        for _, it in ipairs(t.items) do list[#list + 1] = { it = it, indent = INDENT } end
        add(list)
      end
      return out
    end
    local g = groupOf(action)
    if not g then return out end
    local list = UI.BagsGroupEntries(g, nil, true)
    for _, e in ipairs(list) do if e.sub then e.key = action .. ":" .. e.sub.key end end
    add(list)
    return out
  end

  -- Scroll the focused item to the top of its column, opening its type group.
  local function applyFocus(id)
    for _, col in ipairs(bc.cols) do
      local g = groupOf(col.action)
      local key
      for _, e in ipairs(g and UI.BagsGroupEntries(g, nil, true) or {}) do
        if e.sub then key = col.action .. ":" .. e.sub.key
        elseif e.it.itemID == id then
          bc.collapsed[key or false] = nil
          for i, v in ipairs(bc:Entries(col.action)) do
            if v.it and v.it.itemID == id then col.offset = i - 1 end
          end
          return
        end
      end
    end
  end

  local function share(total, of)
    if of <= 0 then return "" end
    return S.Color(string.format("%d%%", math.floor(total / of * 100 + 0.5)), "dim")
  end

  -- The holder of a Stash row with every character shown: the one that holds it, or "N characters".
  local function holderTag(it)
    local n, only = 0, nil
    for c in pairs(it.chars or {}) do n, only = n + 1, c end
    if n > 1 then return L["%d characters"]:format(n) end
    return only and I.ShortName(only, bc.stash.chars) or nil
  end

  local function fillRow(col, r, e, win, stash)
    r.e = e
    r:Show()
    r.pct:SetWidth(col.noPct and 0 or bc.pctW)
    r.tag:SetText("")
    r.tag:SetWidth(0)
    r.pct:SetText("")
    if r.pctTiny then r.pct:SetFontObject(S.Fonts.small); r.pctTiny = nil end
    if e.note then
      place(r, "item", 8)
      r.chev:Hide()
      r.icon:Hide()
      r.bg:Hide()
      r.name:SetText(S.Color(e.note, "dim"))
      r.amount:SetText("")
    elseif e.sub then
      local t = e.sub
      r.key = e.key
      place(r, "sub", 6)
      r.icon:Hide()
      r.chev:Show()
      r.chev:SetTexCoord(0, 0.5625, 0, 1) -- the arrow points down as it is, turned to the right while the group is closed
      r.chev:SetRotation(e.open and 0 or math.pi / 2)
      r.bg:Show()
      r.name:SetText(string.format("%s %s· %d|r", S.Color(t.label, "muted"), GREY, t.count))
      r.amount:SetText(S.Color(U.CoinsShort(t.total), "muted"))
      if not col.noPct then r.pct:SetText(pctText(pctOf(stash and t.win or sellSum(t.items, win)))) end
    else
      local it = e.it
      e.name = UI.RecordItemName(it)
      if it.itemID and not e.name and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, it.itemID)
      end
      place(r, "item", e.indent > 0 and 14 or 6)
      r.chev:Hide()
      r.bg:Hide()
      r.icon:Show()
      r.icon:Set(it.itemID or it.link, e.name)
      if stash then
        r.name:SetText(S.ItemName(e.name, it.itemID, it.link))
        r.amount:SetText(it.total > 0 and U.CoinsShort(it.total) or S.Color("-", "dim"))
        -- the tag gets what is left after the icon, the amount, the % and a name of at least NAME_MIN; the holder part
        -- goes first when it does not fit (the tooltip keeps it), then "xN" truncates rather than run over the name
        local rw = r:GetWidth() or 0
        local room = rw > 0 and (rw - (r.x or 0) - 20 - (r.amount:GetStringWidth() or 0)
          - (col.noPct and 0 or bc.pctW) - GUTTER - 6 - NAME_MIN) or math.huge -- not laid out yet: no cap
        local count = L["x%s"]:format(it.count)
        local who = not col.narrow and bc.showNames and not bc.stash.char and holderTag(it)
        local tw = 0
        for _, text in ipairs(who and { count .. " · " .. who, count } or { count }) do
          r.tag:SetText(GREY .. text .. "|r")
          tw = math.ceil(r.tag:GetStringWidth() or 0) + 8 -- with the gap to the amount
          if tw <= room then break end
        end
        r.tag:SetWidth(math.max(0, math.min(tw, room)))
        if not col.noPct and it.total > 0 then
          if it.vendor then
            -- a vendor price does not move: a word for the change, a size down so it fits the column sized for "-100.0%"
            r.pct:SetFontObject(S.Fonts.tiny)
            r.pctTiny = true
            r.pct:SetText(S.Color(L["vendor"], "dim"))
          else
            r.pct:SetText(pctOf(it.win) and pctText(pctOf(it.win)) or S.Color("-", "dim"))
          end
        end
      else
        r.name:SetText(S.ItemName(e.name, it.itemID, it.link) .. (it.count > 1 and (GREY .. " " .. L["x%s"]:format(it.count) .. "|r") or "") .. UI.WaitTag(it))
        r.amount:SetText(U.CoinsShort(it.total))
        if not col.noPct then
          local w = sellWin(it, win)
          r.pct:SetText(w and pctText(pctOf(w)) or (it.itemID and it.total > 0 and S.Color("-", "dim")) or "")
        end
      end
    end
  end

  -- The first text that fits fs's width (the last one when none does).
  local function fitText(fs, texts)
    local w = fs:GetWidth() or 0
    for i, t in ipairs(texts) do
      fs:SetText(t)
      if i == #texts or w <= 0 or (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0) <= w then return end
    end
  end

  -- "-9.7g -8.3% 7d": what the units held lost or gained over the window ("-9.7g 7d" with the % hidden), "" when no
  -- unit has both prices. Signs, not arrows: the client fonts may lack the triangle glyphs.
  local function headChange(w, win)
    if not (w and w.before > 0) then return "" end
    local diff = w.now - w.before
    return S.Color((diff > 0 and "+" or diff < 0 and "-" or "") .. U.CoinsShort(math.abs(diff)) .. (bc.showPct and " " .. M.PctText(diff / w.before * 100) or ""),
      diff > 0 and "green" or diff < 0 and "red" or "dim") .. GREY .. " " .. WINDOW_LABEL[win] .. "|r"
  end

  -- Controls and anchors for the view: the switch states, the character dropdown or the Disenchant button.
  local function syncBar(stash, win)
    for v, b in pairs(bc.viewButtons) do b:SetSelected((v == "stash") == stash) end
    for d, b in pairs(bc.windowButtons) do b:SetSelected(d == win) end
    bc.pctButton:SetSelected(bc.showPct)
    bc.namesButton:SetSelected(bc.showNames)
    bc.namesButton.icon:SetAlpha(bc.showNames and 1 or 0.5) -- off reads dim, like the chips' grey label
    bc.namesButton:SetShown(stash)
    bc.de:SetShown(not stash)
    bc.dropdown.frame:SetShown(stash)
    if stash then bc.dropdown.Update() end
    bc.total:ClearAllPoints()
    bc.total:SetPoint("LEFT", row2, "LEFT", 8, 0)
    bc.total:SetPoint("RIGHT", stash and bc.dropdown.frame or bc.de, "LEFT", -8, 0)
  end

  function bc:Render()
    local stash = self:View() == "stash"
    local win = self:Window()
    self.showPct = self:Pct()
    self.showNames = self:Names()
    local R = SA.state.result
    local rh, hh = rowH(), headH()
    bc.rowH = rh
    local barH, footH = S.Compact("barH"), rh + 6
    bar:SetHeight(barH + CTRL_H)
    row1:SetHeight(CTRL_H)
    row2:SetHeight(barH)
    foot:SetHeight(footH)
    syncBar(stash, win)
    bc.meas:SetText("-100.0%")
    bc.pctW = math.ceil(bc.meas:GetStringWidth() or 0) + 6
    local fh = f:GetHeight() or 0
    local bodyH = fh - barH - CTRL_H - footH - 2 * PAD - hh - 2 * INSET
    local n = fh > 0 and math.floor(bodyH / rh) or 10
    n = math.max(0, math.min(MAX_ROWS, n))
    if self.focusID and R and not stash then applyFocus(self.focusID); self.focusID = nil end
    local S2 = stash and stashData() or nil

    for _, col in ipairs(self.cols) do
      local g = not stash and groupOf(col.action) or nil
      local loc = I.LOCS[col.index]
      col.group = g
      -- a column too narrow for a % beside its value drops the % and the holder's name (with the % hidden it needs one %
      -- width less); its width comes from the weights, not the frame, which follows the window a relayout later
      local total = (cols:GetWidth() or 0) - PAD * 2 - INSET * 2 * 3
      col.narrow = total > 0 and (selected and total or total * WEIGHTS[col.index] / 3.35) < (bc.showPct and 4 or 3) * bc.pctW + 60
      col.noPct = col.narrow or not bc.showPct
      col.head:SetHeight(hh)
      local entries, msg = self:Entries(stash and loc or col.action)
      col.offset = math.max(0, math.min(col.offset, #entries - n))
      for i = 1, math.max(n, #col.rows) do
        local e = i <= n and entries[i + col.offset] or nil
        local r = col.rows[i] or (e and newRow(col, i))
        if r then
          if r.rh ~= rh then
            r.rh = rh
            r:SetHeight(rh)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", col.body, "TOPLEFT", 0, -(i - 1) * rh)
            r:SetPoint("TOPRIGHT", col.body, "TOPRIGHT", 0, -(i - 1) * rh)
          end
          if e then fillRow(col, r, e, win, stash) else r.e = nil; r:Hide() end
        end
      end
      if stash then
        local cd = S2.cols[loc]
        col.head.name:SetText(string.format("%s|r %s· %d|r", S.Color(LOC_LABEL[loc], "text"), GREY, cd.count))
        col.head.amount:SetText(S.Color(U.CoinsShort(cd.total), "num") .. (bc.showPct and "  " .. pctText(pctOf(cd.win)) or ""))
        col.empty:SetText(msg or "")
        col.empty:SetShown(msg ~= nil)
        if col.settings then col.settings:Hide() end
      else
        local sum = g and sellSum(g.items, win) or { now = 0, before = 0 }
        col.head.name:SetText(string.format("%s%s|r %s· %d|r", SA.COLOR[col.action], SA.GROUP_LABEL[col.action], GREY, g and g.count or 0))
        col.head.amount:SetText(R and (S.Color(U.CoinsShort(g and g.total or 0), "num") .. "  " .. share(g and g.total or 0, R.total)
          .. (col.noPct and "" or "  " .. pctText(pctOf(sum)))) or S.Color("-", "dim"))
        local way = WAY_MODULE[col.action]
        local off = way and not A.Modules.On(way)
        col.empty:SetText(off and L["%s is off"]:format(A.Modules.Label(way)) or (not g and EMPTY[col.action] or ""))
        col.empty:SetShown(off or not g)
        if col.settings then col.settings:SetShown(off) end
      end
      -- a marker on the column's right edge says there is more above or below
      local more = #entries - n
      if more > 0 and n > 0 then
        local trackH = n * rh
        local th = math.max(10, math.floor(trackH * n / #entries))
        col.thumb:ClearAllPoints()
        col.thumb:SetPoint("TOPRIGHT", col.body, "TOPRIGHT", -1, -math.floor((trackH - th) * col.offset / more))
        col.thumb:SetHeight(th)
        col.thumb:Show()
      else
        col.thumb:Hide()
      end
    end

    local parts = {}
    if stash then
      local c = S2
      local head = S.Color(L["Stash"], "gold") .. " " .. S.Color(U.CoinsShort(c.R.value), "num")
      local change = headChange(c.R.win[win], win)
      fitText(self.total, { head .. (change ~= "" and " " .. change or ""), head })
      if c.char then
        local inv = A.DB.Get().inv[c.char]
        local t = inv and inv.t or {}
        for _, loc in ipairs(I.LOCS) do
          parts[#parts + 1] = t[loc] and L["%s read %s"]:format(LOC_LABEL[loc], U.Ago(time() - t[loc])) or L["%s never read"]:format(LOC_LABEL[loc])
        end
      else
        parts[1] = L["%d characters"]:format(#c.chars)
      end
      if c.R.unpriced > 0 then parts[#parts + 1] = L["%s without a price"]:format(c.R.unpriced) end
      local missing = c.R.win[win].missing
      if missing > 0 then parts[#parts + 1] = L["%s without a price %s ago"]:format(missing, WINDOW_LABEL[win]) end
    else
      self.de:SetLabel(L["Disenchant (%d)"]:format(UI.DisenchantCount()))
      if SA.state.running and not R then
        self.total:SetText(S.Color(L["Reading bags..."], "dim"))
      elseif not R then
        self.total:SetText(S.Color(L["Bags not read yet"], "dim"))
      else
        local sum = { now = 0, before = 0 }
        for _, g in ipairs(R.groups) do
          if g.action ~= SA.KEEP then winSum(sum, sellSum(g.items, win)) end
        end
        local head = string.format("%s  %s", S.Color(L["Bags"], "gold"), S.Color(U.CoinsShort(R.total), "num"))
        local note = S.Color(R.ah == "blackwater" and L["best way per item, Blackwater"] or L["best way per item"], "dim")
        local change = headChange(sum, win)
        fitText(self.total, { head .. "  " .. note .. (change ~= "" and "  " .. change or ""), head .. (change ~= "" and "  " .. change or ""), head })
      end
      if R then
        parts[1] = UI.BagsSkipped(R)
        if R.unpriced > 0 then parts[#parts + 1] = L["%s without a price"]:format(R.unpriced) end
        local _, by = sellPrices(win)
        if (by.missing or 0) > 0 then parts[#parts + 1] = L["%s without a price %s ago"]:format(by.missing, WINDOW_LABEL[win]) end
        local kept = SA.KeepGroup(R)
        if kept then parts[#parts + 1] = L["%d kept"]:format(#kept.items) end
      end
    end
    self.note:SetText(table.concat(parts, GREY .. " · |r"))
  end

  f:SetScript("OnSizeChanged", function() if f:IsVisible() then bc:Render() end end)
  S.OnRelayout(function() if f:IsVisible() then bc:Render() end end)

  -- Rebuild once a burst of bag events or records settles; redraw when a pass finishes (only while visible).
  local function changed() if f:IsVisible() then SA.Request() end end
  A.Events.Register("BAG_UPDATE", changed)
  A.Events.Register("BAG_UPDATE_DELAYED", changed)
  A.Data.Subscribe(changed)
  SA.Subscribe(function() if f:IsVisible() then bc:Render() end end)
  return bc
end

-- The Ledger view's Bags page, the same in Ledger and Goblinomics mode (page.columns is the widget). The page
-- reads the bags again whenever it is shown.
function UI.CreateBagsPage(parent)
  local page = {}
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f
  local bc = UI.CreateBagsColumns(f)
  bc.frame:SetAllPoints(f)
  page.columns = bc

  function page:Open(arg) bc:Open(arg) end

  function page:Refresh()
    if not A.SellAdvisor.state.result then A.SellAdvisor.Request() end
    bc:Render()
  end

  f:SetScript("OnShow", function()
    A.SellAdvisor.Scan()
    bc:Render()
  end)

  -- CSV of every item by way (collapsed type groups included); Stash shows: every item by place.
  function page:Export()
    local lines = {}
    if bc:View() == "stash" then
      local c = bc:StashData()
      for _, loc in ipairs(A.Inventory.LOCS) do
        for _, t in ipairs(c.cols[loc].types) do
          for _, it in ipairs(t.items) do lines[#lines + 1] = { LOC_LABEL[loc], UI.RecordItemName(it) or "", it.count, it.total } end
        end
      end
      return A.Query.CSV({ "Place", "Item", "Qty", "Value" }, lines)
    end
    local R = A.SellAdvisor.state.result
    for _, g in ipairs(R and R.groups or {}) do
      for _, e in ipairs(UI.BagsGroupEntries(g)) do
        if e.it then lines[#lines + 1] = { A.SellAdvisor.GROUP_NAME[g.action], UI.RecordItemName(e.it) or "", e.it.count, e.it.total } end
      end
    end
    return A.Query.CSV({ "Best way", "Item", "Qty", "Total" }, lines)
  end
  return page
end
