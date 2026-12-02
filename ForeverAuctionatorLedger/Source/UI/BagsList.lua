-- Bags list: what the bag sell advisor (Ledger/SellAdvisor.lua) found, each bag item grouped by its best way to
-- sell (AH, vendor or disenchant) with the group totals, the grand total on top and what was skipped below.
-- One widget with two hosts: the Auction House panel's Bags tab (Blizzard fonts) and Goldmaking > Bags (the
-- addon's fonts). The verdicts come from SellAdvisor (Verdict underneath); nothing is decided here.
--   bl = UI.CreateBagsList(parent, { font, dimFont, rowH })
--   bl.frame        the widget's frame: the host anchors, shows and hides it
--   bl:Render()     redraw from SellAdvisor's last pass (rows that fit, the mouse wheel scrolls)
--   bl:Focus(id)    scroll that item to the top at the next Render
--   bl:Entries()    the list as drawn: { g = group } and { it = item } entries, in order
-- While visible the widget asks SellAdvisor for a new pass after a burst of bag events or records, and
-- redraws when a pass finishes.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local U = A.Util

local ROW_H, TOP, BOTTOM, MAX_ROWS = 20, 20, 30, 40
local GREEN, RED, GREY = "|cff40ff40", "|cffff4040", "|cff9d9d9d"
local SKIP_LABEL = { soulbound = "soulbound", quest = "quest", openable = "openable" }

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
  bl.total = fs(f, font, "LEFT")
  bl.total:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -4)
  bl.total:SetPoint("RIGHT", f, "RIGHT", -6, 0)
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
    r.amount = fs(r, font, "RIGHT")
    r.amount:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.name = fs(r, font, "LEFT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.name:SetPoint("RIGHT", r.amount, "LEFT", -4, 0)
    r.name:SetWordWrap(false)
    r:SetScript("OnClick", function(self)
      local it = self.e and self.e.it
      if it and it.itemID then UI.OpenItem(it.itemID) end
    end)
    r:SetScript("OnEnter", function(self)
      local it = self.e and self.e.it
      if not (it and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      local shown = it.bag and GameTooltip.SetBagItem and pcall(GameTooltip.SetBagItem, GameTooltip, it.bag, it.slot)
      if not shown then shown = it.link and pcall(GameTooltip.SetHyperlink, GameTooltip, it.link) end
      if not shown then GameTooltip:SetText(self.e.name or "?") end
      local v = it.verdict
      GameTooltip:AddLine(string.format("%s x%d: %s", A.SellAdvisor.LABEL[v.best], it.count, U.CoinsShort(it.total)), 1, 0.82, 0)
      if v.runner then
        GameTooltip:AddLine(string.format("+%s over %s", U.CoinsShort(v.margin * it.count), A.SellAdvisor.SHORT[v.runner]), 0.7, 0.7, 0.7)
      end
      if v.inexact then GameTooltip:AddLine(S.Color(S.INEXACT_REASON, "orange"), 1, 1, 1, true) end
      local cv = A.Convert and A.Convert.ForItem(it.itemID, time())
      if cv and v.best == "ah" then
        local units = math.floor(it.count / cv.qty) * cv.qty
        if units > 0 then
          local out = (A.Market.NameOf(cv.outputID)) or cv.name or ("item " .. cv.outputID)
          GameTooltip:AddLine(string.format("Worth more as %s: +%s for %d of them after the cut", out, U.CoinsShort(cv.gain * units), units), 0.4, 1, 0.4, true)
        end
      end
      GameTooltip:AddLine("Click to open in the Ledger", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    bl.rows[i] = r
    return r
  end

  function bl:Focus(itemID) self.focusID = itemID end

  function bl:Entries()
    local entries = {}
    local R = A.SellAdvisor.state.result
    for _, g in ipairs(R and R.groups or {}) do
      entries[#entries + 1] = { g = g }
      for _, it in ipairs(g.items) do
        entries[#entries + 1] = { it = it }
        if self.focusID and it.itemID == self.focusID then self.offset, self.focusID = #entries - 1, nil end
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
        if e and e.g then
          r.icon:Hide()
          r.name:SetText(string.format("%s%s|r %s· %d|r", SA.COLOR[e.g.action], e.g.label, GREY, e.g.count))
          r.amount:SetText("|cffffd100" .. U.CoinsShort(e.g.total) .. "|r")
          r:EnableMouse(false)
        elseif e then
          local it = e.it
          e.name = nameOf(it)
          if it.itemID and not e.name and C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, it.itemID)
          end
          r.icon:Show()
          r.icon:Set(it.itemID or it.link, e.name)
          r.name:SetText(S.ItemName(e.name, it.itemID, it.link) .. (it.count > 1 and (GREY .. " x" .. it.count .. "|r") or ""))
          r.amount:SetText(S.InexactText(U.CoinsShort(it.total), it.verdict and it.verdict.inexact))
          r:EnableMouse(true)
        end
      end
    end
    if SA.state.running and not R then
      self.total:SetText(GREY .. "Reading bags...|r")
    elseif not R then
      self.total:SetText(GREY .. "Bags not read yet|r")
    else
      self.total:SetText(string.format("|cffffd100Bags|r  %s  %sat the best way each%s|r", U.CoinsShort(R.total), GREY,
        R.ah == "blackwater" and ", Blackwater cut" or ""))
    end
    local parts = {}
    if R then
      for _, k in ipairs({ "soulbound", "quest", "openable" }) do
        if (R.skipped[k] or 0) > 0 then parts[#parts + 1] = R.skipped[k] .. " " .. SKIP_LABEL[k] end
      end
      if #parts > 0 then parts = { "Skipped " .. table.concat(parts, ", ") } end
      if R.unpriced > 0 then parts[#parts + 1] = R.unpriced .. " without a price" end
      if #entries == 0 then table.insert(parts, 1, "Nothing to sell") end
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
