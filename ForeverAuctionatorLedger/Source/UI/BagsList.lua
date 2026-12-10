-- Bags list: what the bag sell advisor (Ledger/SellAdvisor.lua) found, each bag item grouped by its best way to
-- sell (AH, vendor or disenchant) with the group totals; the grand total goes to opts.total (the panel header's
-- right-hand text) and what was skipped below.
-- A group with more than SellAdvisor.TYPE_MIN items and two or more item types is split by type (Cloth, Herb,
-- Potion, Weapon ...), each with a sub-header holding its unit count and subtotal, biggest subtotal first.
-- This is the narrow single list of the Auction House panel's Bags tab (Blizzard fonts). The standalone window's
-- Bags page draws the same data as one column per way (UI/BagsColumns.lua); both build their entries with
-- UI.BagsGroupEntries and show an item's hover with UI.ShowBagsTooltip. The verdicts come from SellAdvisor
-- (Verdict underneath); nothing is decided here.
-- A click puts the item up for sale on Auctionator's Selling tab while the Auction House is open (History.SellItem;
-- the player presses Post); Ctrl-click, or the AH closed, opens the item in the Ledger. A right-click keeps the item
-- or lets it go (Ledger/Kept.lua): kept items sit in a Keep group after the ways, outside the total.
--   bl = UI.CreateBagsList(parent, { font, dimFont, rowH })
--   bl.frame        the widget's frame: the host anchors, shows and hides it
--   bl:Render()     redraw from SellAdvisor's last pass (rows that fit, the mouse wheel scrolls)
--   bl:Focus(id)    scroll that item to the top at the next Render
--   bl:Entries()    the list as drawn: { g = group }, { sub = type } (type sub-header) and { it = item } entries, in order
-- While visible the widget asks SellAdvisor for a new pass after a burst of bag events or records, and
-- redraws when a pass finishes.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local U = A.Util

local ROW_H, TOP, BOTTOM, MAX_ROWS = 22, 2, 30, 40
local INDENT = 10 -- sub-headers and the items under them sit this far in from the group header
local GREEN, RED, GREY = "|cff40ff40", "|cffff4040", "|cff9d9d9d"
local SKIP_LABEL = { soulbound = L["soulbound"], quest = L["quest"], openable = L["openable"] }

-- Name from the client cache when the record has none (uncached items fill in on GET_ITEM_INFO_RECEIVED).
function UI.RecordItemName(e)
  if e.itemName then return e.itemName end
  if e.link then local n = U.NameFromLink and U.NameFromLink(e.link); if n then return n end end
  if e.itemID and C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, e.itemID)
    if ok and n then return n end
  end
end
local nameOf = UI.RecordItemName

-- The entries of one sell-way group below its header, in drawn order: { sub = type, indent } for each type
-- sub-header (types by subtotal, only when SellAdvisor.Types splits the group) and { it = item, indent } for
-- the items, indented under a sub-header.
function UI.BagsGroupEntries(g, out)
  out = out or {}
  local types = A.SellAdvisor.Types(g)
  for _, t in ipairs(types or { g }) do
    if types then out[#out + 1] = { sub = t, indent = INDENT } end
    for _, it in ipairs(t.items) do out[#out + 1] = { it = it, indent = types and INDENT or 0 } end
  end
  return out
end

-- "Skipped 11 soulbound, 15 quest" for a SellAdvisor result, nil when nothing was skipped.
function UI.BagsSkipped(R)
  local parts = {}
  for _, k in ipairs({ "soulbound", "quest", "openable" }) do
    if (R.skipped[k] or 0) > 0 then parts[#parts + 1] = R.skipped[k] .. " " .. SKIP_LABEL[k] end
  end
  if #parts > 0 then return L["Skipped %s"]:format(table.concat(parts, ", ")) end
end

-- Is the Auction House open? The AH panel's Bags rows then put an item up for sale instead of opening the Ledger.
local function ahOpen()
  return type(AuctionHouseFrame) == "table" and AuctionHouseFrame:IsShown() == true
end

-- Hover of a bag item row: the item, its best way with the stack value and margin, the exact-price flag and the
-- convert hint (a kept item, a profession tool you use among them: what it is worth at its best way). sell: a click
-- puts the item up for sale (the AH panel's list), else it opens the Ledger. Right-click opens the Keep / Ignore menu.
function UI.ShowBagsTooltip(owner, anchor, it, name, sell)
  if not GameTooltip then return end
  GameTooltip:SetOwner(owner, anchor)
  local shown = it.bag and GameTooltip.SetBagItem and pcall(GameTooltip.SetBagItem, GameTooltip, it.bag, it.slot)
  if not shown then shown = it.link and pcall(GameTooltip.SetHyperlink, GameTooltip, it.link) end
  if not shown then GameTooltip:SetText(name or "?") end
  local v = it.verdict
  if it.kept or it.held then
    GameTooltip:AddLine((it.tool and L["Profession tool x%d%s"] or it.kept and L["Kept x%d%s"] or L["Held for Targets x%d%s"]):format(it.count,
      v and (": " .. L["worth %s at %s"]:format(U.CoinsShort(it.total), A.SellAdvisor.SHORT[v.best])) or ""), 0.5, 0.75, 1)
  else
    GameTooltip:AddLine(L["%s x%d: %s"]:format(A.SellAdvisor.LABEL[v.best], it.count, U.CoinsShort(it.total)), 1, 0.82, 0)
    if v.runner then
      GameTooltip:AddLine(L["+%s over %s"]:format(U.CoinsShort(v.margin * it.count), A.SellAdvisor.SHORT[v.runner]), 0.7, 0.7, 0.7)
    end
  end
  if v and v.inexact then GameTooltip:AddLine(S.Color(S.INEXACT_REASON, "orange"), 1, 1, 1, true) end
  local cv = not (it.kept or it.held) and A.Convert and A.Convert.ForItem(it.itemID, time())
  if cv and v.best == "ah" then
    local units = math.floor(it.count / cv.qty) * cv.qty
    if units > 0 then
      local out = (A.Market.NameOf(cv.outputID)) or cv.name or L["item %s"]:format(cv.outputID)
      GameTooltip:AddLine(L["Worth more as %s: +%s for %d of them after the cut"]:format(out, U.CoinsShort(cv.gain * units), units), 0.4, 1, 0.4, true)
    end
  end
  if sell then
    GameTooltip:AddLine(L["Click: put it up for sale in Auctionator"], 0.7, 0.7, 0.7)
    GameTooltip:AddLine(L["Ctrl-click: open it in the Ledger"], 0.7, 0.7, 0.7)
  else
    GameTooltip:AddLine(L["Click to open in the Ledger"], 0.7, 0.7, 0.7)
  end
  GameTooltip:AddLine(L["Right-click: keep it (never suggested for sale) or ignore it (in no list)"], 0.7, 0.7, 0.7)
  GameTooltip:Show()
end

-- Right-click on a bag item row: a menu to keep the item (the sell advice never suggests selling it) or ignore it (it
-- leaves every list). The lists regroup at once (Kept.Set, IgnoredItems.Set -> SellAdvisor.Regroup).
function UI.OpenMarkMenu(owner, it)
  if not (it and it.itemID) then return end
  UI.OpenMenu(owner, function(_, root)
    root:CreateTitle(A.Market.NameOf(it.itemID) or L["item %s"]:format(it.itemID))
    UI.AddMarkEntries(root, it.itemID)
  end)
end

function UI.CreateBagsList(parent, opts)
  opts = opts or {}
  local font, dimFont = opts.font or S.FONT_SMALL, opts.dimFont or S.FONT_SMALL
  local bl = { rows = {}, offset = 0 }
  local f = CreateFrame("Frame", nil, parent)
  bl.frame = f
  local function fs(p, fontName, justify)
    local t = p:CreateFontString(nil, "OVERLAY", fontName)
    t:SetJustifyH(justify)
    return t
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    bl.offset = math.max(0, bl.offset - delta * 3)
    bl:Render()
  end)
  bl.total = opts.total
  bl.note = fs(f, dimFont, "LEFT")
  bl.note:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 2)
  bl.note:SetPoint("RIGHT", f, "RIGHT", -6, 0)
  bl.note:SetWordWrap(true)

  local function newRow(i)
    local rh = bl.rowH
    local r = CreateFrame("Button", nil, f)
    r:SetHeight(rh)
    r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -TOP - (i - 1) * rh)
    r:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -TOP - (i - 1) * rh)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.icon = S.Icon(r, 16)
    r.icon:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.indent, r.nameX = 0, false
    r.amount = fs(r, font, "RIGHT")
    r.amount:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.name = fs(r, font, "LEFT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.name:SetPoint("RIGHT", r.amount, "LEFT", -4, 0)
    r.name:SetWordWrap(false)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button)
      if self.e and self.e.g and self.e.g.action == "de" then return UI.OpenDisenchant() end -- the Disenchant header opens the helper
      local it = self.e and self.e.it
      if not (it and it.itemID) then return end
      if button == "RightButton" then
        if GameTooltip then GameTooltip:Hide() end
        return UI.OpenMarkMenu(self, it)
      end
      -- AH open: the item goes to Auctionator's Selling tab (the player presses Post); Ctrl-click, or the AH closed: the Ledger
      if ahOpen() and not (IsControlKeyDown and IsControlKeyDown()) then
        local ok, why = A.History.SellItem(it.itemID, it.bag, it.slot)
        if not ok then A.Print(L["can't put it up for sale: %s"]:format(tostring(why))) end
      else
        UI.OpenItem(it.itemID)
      end
    end)
    r:SetScript("OnEnter", function(self)
      local it = self.e and self.e.it
      if self.e and self.e.g and self.e.g.action == "de" and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(L["Disenchant helper"], 1, 0.82, 0)
        GameTooltip:AddLine(L["Click: open the Disenchant helper"], 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
      elseif it then UI.ShowBagsTooltip(self, "ANCHOR_LEFT", it, self.e.name, ahOpen()) end
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    bl.rows[i] = r
    return r
  end

  -- The name starts at x from the row's left edge, or (x nil) after the icon.
  local function nameAt(r, x)
    if r.nameX == (x or false) then return end
    r.nameX = x or false
    r.name:ClearAllPoints()
    if x then r.name:SetPoint("LEFT", r, "LEFT", x, 0) else r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0) end
    r.name:SetPoint("RIGHT", r.amount, "LEFT", -4, 0)
  end

  function bl:Focus(itemID) self.focusID = itemID end

  function bl:Entries()
    local entries = {}
    local R = A.SellAdvisor.state.result
    for _, g in ipairs(R and R.groups or {}) do
      entries[#entries + 1] = { g = g }
      for _, e in ipairs(UI.BagsGroupEntries(g)) do
        entries[#entries + 1] = e
        if e.it and self.focusID and e.it.itemID == self.focusID then self.offset, self.focusID = #entries - 1, nil end
      end
    end
    return entries
  end

  function bl:Render()
    local SA = A.SellAdvisor
    local R = SA.state.result
    bl.rowH = opts.rowH and opts.rowH() or ROW_H
    local entries = self:Entries()
    local h = f:GetHeight() or 0
    local n = h > 0 and math.floor((h - TOP - BOTTOM) / bl.rowH) or 10
    n = math.max(0, math.min(MAX_ROWS, n))
    self.offset = math.max(0, math.min(self.offset, #entries - n))
    for i = 1, math.max(n, #self.rows) do
      local e = i <= n and entries[i + self.offset] or nil
      local r = self.rows[i] or (e and newRow(i))
      if r then
        if r:GetHeight() ~= bl.rowH then
          r:SetHeight(bl.rowH)
          r:ClearAllPoints()
          r:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -TOP - (i - 1) * bl.rowH)
          r:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -TOP - (i - 1) * bl.rowH)
        end
        r.e = e
        r:SetShown(e ~= nil)
        local indent = e and e.indent or 0
        if r.indent ~= indent then -- the icon carries the name with it
          r.indent = indent
          r.icon:ClearAllPoints()
          r.icon:SetPoint("LEFT", r, "LEFT", 6 + indent, 0)
        end
        if e and e.sub then
          r.icon:Hide()
          nameAt(r, 6 + indent)
          r.name:SetText(string.format("%s %s· %d|r", S.Color(e.sub.label, "muted"), GREY, e.sub.count))
          r.amount:SetText(S.Color(U.CoinsShort(e.sub.total), "muted"))
          r:EnableMouse(false)
        elseif e and e.g then
          r.icon:Hide()
          nameAt(r, 6)
          r.name:SetText(string.format("%s%s|r %s· %d|r", SA.COLOR[e.g.action], e.g.label, GREY, e.g.count))
          local gt = U.CoinsShort(e.g.total)
          r.amount:SetText(e.g.action == SA.KEEP and S.Color(gt, "muted") or ("|cffffd100" .. gt .. "|r")) -- kept: outside the total
          r:EnableMouse(e.g.action == "de") -- the Disenchant header opens the helper
        elseif e then
          local it = e.it
          e.name = nameOf(it)
          if it.itemID and not e.name and C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, it.itemID)
          end
          r.icon:Show()
          nameAt(r, nil)
          r.icon:Set(it.itemID or it.link, e.name)
          r.name:SetText(S.ItemName(e.name, it.itemID, it.link) .. (it.count > 1 and (GREY .. " " .. L["x%s"]:format(it.count) .. "|r") or ""))
          r.amount:SetText(it.verdict and S.InexactText(U.CoinsShort(it.total), it.verdict.inexact) or (GREY .. "-|r"))
          r:EnableMouse(true)
        end
      end
    end
    if SA.state.running and not R then
      self.total:SetText(GREY .. L["Reading bags..."] .. "|r")
    elseif not R then
      self.total:SetText(GREY .. L["Bags not read yet"] .. "|r")
    else
      self.total:SetText(L["%s %sin all%s|r"]:format(U.CoinsShort(R.total), GREY, R.ah == "blackwater" and (", " .. L["Blackwater cut"]) or ""))
    end
    local parts = {}
    if R then
      parts[1] = UI.BagsSkipped(R)
      if R.unpriced > 0 then parts[#parts + 1] = L["%s without a price"]:format(R.unpriced) end
      if #entries == 0 then table.insert(parts, 1, L["Nothing to sell"]) end
    end
    self.note:SetText(table.concat(parts, GREY .. " · |r"))
  end

  f:SetScript("OnSizeChanged", function() if f:IsVisible() then bl:Render() end end)

  -- Rebuild once a burst of bag events or records settles; redraw when a pass finishes (only while visible).
  local function changed() if f:IsVisible() then A.SellAdvisor.Request() end end
  A.Events.Register("BAG_UPDATE", changed)
  A.Events.Register("BAG_UPDATE_DELAYED", changed)
  A.Data.Subscribe(changed)
  A.SellAdvisor.Subscribe(function() if f:IsVisible() then bl:Render() end end)
  return bl
end
