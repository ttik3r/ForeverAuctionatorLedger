-- Bags page: what the bag sell advisor (Ledger/SellAdvisor.lua) found, one column per way to sell it (Post on the
-- AH, Sell to a vendor, Disenchant, always in that order, side by side whatever the window's width: a narrow window
-- shrinks the columns and truncates names, nothing moves). Above the columns the grand total, below them what was
-- skipped. Each column has a header (way, units, the column total and its share of the grand total) and the way's
-- items; a way with more than SellAdvisor.TYPE_MIN items and two or more types is split into collapsible type
-- groups (chevron, type, units, subtotal; biggest subtotal first). A way with no items keeps its column and shows
-- one dim line, so the layout never shifts. Each column scrolls on its own with the mouse wheel.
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
--   bc:Entries(a)   the entries column a ("ah", "vendor", "de") draws, in order, collapsed groups left out
-- While visible the widget asks SellAdvisor for a new pass after a burst of bag events or records, and redraws
-- when a pass finishes. UI.CreateBagsPage wraps it as the Ledger view's Bags page (Ledger and Goblinomics).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ARROW = "Interface\\Buttons\\UI-SortArrow" -- the list headers' sort arrow, turned into a chevron
local WEIGHTS = { 1.35, 1, 1 } -- AH is the long column
local EMPTY = { ah = L["Nothing to post"], vendor = L["Nothing to sell to a vendor"], de = L["Nothing to disenchant"] }
local WAY_MODULE = { vendor = "vendor", de = "disenchant" } -- the ways that are a module's work (A.Modules)
local PAD, INSET, MAX_ROWS = 4, 2, 60 -- gap around and between the columns, the panel border, most rows a column draws
local GUTTER = 8 -- the right edge of a row's amount, clear of the scroll marker
local GREY = "|cff9d9d9d"

local function fs(parent, color)
  return S.Text(parent, S.FONT_SMALL, "LEFT", color)
end

function UI.CreateBagsColumns(parent)
  local SA = A.SellAdvisor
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
  bc.de = S.Button(bar, L["Disenchant (%d)"]:format(0), 110, 20, function() UI.OpenDisenchant() end)
  S.FitWidth(bc.de, 110)
  bc.de:SetPoint("RIGHT", bar, "RIGHT", -6, 0)
  bc.total = fs(bar)
  bc.total:SetPoint("LEFT", bar, "LEFT", 8, 0)
  bc.total:SetPoint("RIGHT", bc.de, "LEFT", -8, 0)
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
    r.amount = fs(r, C.num)
    r.amount:SetJustifyH("RIGHT")
    r.amount:SetPoint("RIGHT", r, "RIGHT", -GUTTER, 0)
    r.name = fs(r)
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
      elseif e and e.it and e.it.itemID then
        UI.ShowItem(e.it.itemID)
      end
    end)
    r:SetScript("OnEnter", function(self)
      local it = self.e and self.e.it
      if it then UI.ShowBagsTooltip(self, col.index == 3 and "ANCHOR_LEFT" or "ANCHOR_RIGHT", it, self.e.name) end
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
    r.name:SetPoint("RIGHT", r.amount, "LEFT", -6, 0)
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
      head:SetScript("OnMouseUp", function(_, button) if button == "LeftButton" then UI.OpenDisenchant() end end)
      head:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Disenchant helper"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Click: open the Disenchant helper"], 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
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
      col.settings = UI.SettingsLink(body, L["Settings > Modules"], "modules")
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

  -- ## Data
  local function groupOf(action)
    local R = SA.state.result
    for _, g in ipairs(R and R.groups or {}) do
      if g.action == action then return g end
    end
  end

  -- The entries of a way's column with the collapsed type groups left out (each sub-header says whether it is open).
  function bc:Entries(action)
    local g = groupOf(action)
    local out, hidden = {}, false
    if not g then return out end
    for _, e in ipairs(UI.BagsGroupEntries(g)) do
      if e.sub then
        hidden = self.collapsed[action .. ":" .. e.sub.key] == true
        e.open = not hidden
        out[#out + 1] = e
      elseif not hidden then
        out[#out + 1] = e
      end
    end
    return out
  end

  -- Scroll the focused item to the top of its column, opening its type group.
  local function applyFocus(id)
    for _, col in ipairs(bc.cols) do
      local g = groupOf(col.action)
      local key
      for _, e in ipairs(g and UI.BagsGroupEntries(g) or {}) do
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

  local function fillRow(col, r, e)
    r.e = e
    r:Show()
    if e.sub then
      local t = e.sub
      r.key = col.action .. ":" .. t.key
      place(r, "sub", 6)
      r.icon:Hide()
      r.chev:Show()
      r.chev:SetTexCoord(0, 0.5625, 1, 0) -- the arrow that points down, turned to the right while the group is closed
      r.chev:SetRotation(e.open and 0 or math.pi / 2)
      r.bg:Show()
      r.name:SetText(string.format("%s %s· %d|r", S.Color(t.label, "muted"), GREY, t.count))
      r.amount:SetText(S.Color(U.CoinsShort(t.total), "muted"))
    else
      local it = e.it
      e.name = UI.RecordItemName(it)
      if it.itemID and not e.name and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, it.itemID)
      end
      place(r, "item", e.indent > 0 and 20 or 6)
      r.chev:Hide()
      r.bg:Hide()
      r.icon:Show()
      r.icon:Set(it.itemID or it.link, e.name)
      r.name:SetText(S.ItemName(e.name, it.itemID, it.link) .. (it.count > 1 and (GREY .. " " .. L["x%s"]:format(it.count) .. "|r") or ""))
      r.amount:SetText(S.InexactText(U.CoinsShort(it.total), it.verdict and it.verdict.inexact))
    end
  end

  function bc:Render()
    local R = SA.state.result
    local rh, hh = rowH(), headH()
    bc.rowH = rh
    local barH, footH = S.Compact("barH"), rh + 6
    bar:SetHeight(barH)
    foot:SetHeight(footH)
    local fh = f:GetHeight() or 0
    local bodyH = fh - barH - footH - 2 * PAD - hh - 2 * INSET
    local n = fh > 0 and math.floor(bodyH / rh) or 10
    n = math.max(0, math.min(MAX_ROWS, n))
    if self.focusID and R then applyFocus(self.focusID); self.focusID = nil end

    for _, col in ipairs(self.cols) do
      local g = groupOf(col.action)
      col.group = g
      col.head:SetHeight(hh)
      local entries = self:Entries(col.action)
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
          if e then fillRow(col, r, e) else r.e = nil; r:Hide() end
        end
      end
      col.head.name:SetText(string.format("%s%s|r %s· %d|r", SA.COLOR[col.action], SA.GROUP_LABEL[col.action], GREY, g and g.count or 0))
      col.head.amount:SetText(R and string.format("%s  %s", S.Color(U.CoinsShort(g and g.total or 0), "num"), share(g and g.total or 0, R.total))
        or S.Color("-", "dim"))
      local way = WAY_MODULE[col.action]
      local off = way and not A.Modules.On(way)
      col.empty:SetText(off and L["%s is off"]:format(A.Modules.Label(way)) or (not g and EMPTY[col.action] or ""))
      col.empty:SetShown(off or not g)
      if col.settings then col.settings:SetShown(off) end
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

    self.de:SetLabel(L["Disenchant (%d)"]:format(UI.DisenchantCount()))
    if SA.state.running and not R then
      self.total:SetText(S.Color(L["Reading bags..."], "dim"))
    elseif not R then
      self.total:SetText(S.Color(L["Bags not read yet"], "dim"))
    else
      self.total:SetText(string.format("%s  %s  %s", S.Color(L["Bags"], "gold"), S.Color(U.CoinsShort(R.total), "num"),
        S.Color(R.ah == "blackwater" and L["at the best way each, Blackwater cut"] or L["at the best way each"], "dim")))
    end
    local parts = {}
    if R then
      parts[1] = UI.BagsSkipped(R)
      if R.unpriced > 0 then parts[#parts + 1] = L["%s without a price"]:format(R.unpriced) end
      local kept = SA.KeepGroup(R)
      if kept then parts[#parts + 1] = L["%d kept, not for sale (/fal kept lists them)"]:format(#kept.items) end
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

  -- CSV of every item by way (collapsed type groups included).
  function page:Export()
    local lines = {}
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
