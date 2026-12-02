-- Side panel docked to the right edge of the Auction House window: today's net, open postings and
-- the latest activity. Its own frame on UIParent, anchored to the AH frame (the AH frame is only
-- read and hooked, never written to). Built from Blizzard's ButtonFrameTemplate like the AH window (flat skin panel when the template is missing).
-- Closed with its X until the next AH visit; switched off with
-- settings.ahPanel. Two extras: a post price hint under the headline while an item is selected on
-- the Auctionator Selling tab or in the AH sell frame, and an Undercut tab (read-only list of your
-- auctions against the current lowest price, with time left); data in Ledger/PanelHints.lua. Under the
-- hint, price points from your own outcomes (Ledger/PriceCurve.lua; settings.priceAdvice): market, one
-- undercut step and your best band, each with its sell chance and expected net per posting. A Bags
-- tab lists the bag sell advisor (Ledger/SellAdvisor.lua: each bag item grouped by its best way to sell,
-- AH, vendor or disenchant, with totals; built in batches, rebuilt debounced on bag changes while shown).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U = A.Query, A.Util

local PANEL_W, GAP = 250, 0
local MAX_ROWS, ROW_H = 30, 30
local BTN_H = 22
local BAG_ROW_H, BAG_TOP, BAG_BOTTOM, MAX_BAG_ROWS = 20, 20, 30, 40

-- Blizzard-style colours, fixed so the panel reads like the Auction House whatever the addon skin.
local KIND = {
  sold = { "Sold", "|cff40ff40" }, bought = { "Bought", "|cff69ccf0" }, posted = { "Posted", "|cffffd100" },
  expired = { "Expired", "|cff9d9d9d" }, cancelled = { "Cancelled", "|cffff6060" },
}
local GREEN, RED, GREY, WHITE = "|cff40ff40", "|cffff4040", "|cff9d9d9d", "|cffffffff"

local panel, failed
local dismissed, hooked = false, false
local selected -- { itemID, link } of the item being posted
local tab = "recent" -- "recent" | "undercut" | "bags"
local renderBags

local function ahFrame() return type(AuctionHouseFrame) == "table" and AuctionHouseFrame or nil end

local function fs(parent, font, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", font)
  if justify then t:SetJustifyH(justify) end
  return t
end

-- Frame in the AH's own template (gold-trimmed, parchment inset, title bar, close button); the
-- addon's flat panel when the client has no such template. Returns frame, content inset.
local function newFrame()
  local ok, f = pcall(CreateFrame, "Frame", nil, UIParent, "ButtonFrameTemplate")
  if ok and f then
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, f) end
    if f.SetTitle then f:SetTitle("Ledger") end
    local inset = f.Inset
    if inset then
      inset:ClearAllPoints()
      inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -26)
      inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 28)
    else
      inset = f
    end
    if f.CloseButton then
      f.CloseButton:SetScript("OnClick", function() dismissed = true; f:Hide() end)
    end
    return f, inset
  end
  f = S.Panel(UIParent, { title = "Ledger", tex = true })
  local inset = CreateFrame("Frame", nil, f)
  inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -26)
  inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 30)
  local okc, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
  if not okc then close = S.Button(f, "x", 22, 20) end
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
  close:SetScript("OnClick", function() dismissed = true; f:Hide() end)
  f.CloseButton = close
  return f, inset
end

local function build()
  local f, inset = newFrame()
  f:SetWidth(PANEL_W)
  f:SetFrameStrata("HIGH")
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:Hide()
  f.rows, f.events = {}, {}

  f.today = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.today:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -8)
  f.today:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.onAH = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.onAH:SetPoint("TOPLEFT", f.today, "BOTTOMLEFT", 0, -4)
  f.onAH:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.hint = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.hint:SetPoint("TOPLEFT", f.onAH, "BOTTOMLEFT", 0, -6)
  f.hint:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.hint:SetWordWrap(true)
  f.hint:Hide()
  f.advice = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.advice:SetPoint("TOPLEFT", f.hint, "BOTTOMLEFT", 0, -4)
  f.advice:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.advice:SetWordWrap(false)
  f.advice:Hide()
  local rule = inset:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  rule:SetColorTexture(1, 0.82, 0, 0.35)
  rule:SetPoint("TOPLEFT", f.onAH, "BOTTOMLEFT", -4, -6)
  rule:SetPoint("RIGHT", inset, "RIGHT", -4, 0)
  f.rule = rule

  f.tabs = {}
  local tabBar = CreateFrame("Frame", nil, f)
  tabBar:SetHeight(20)
  tabBar:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -2)
  tabBar:SetPoint("RIGHT", inset, "RIGHT", -2, 0)
  f.tabBar = tabBar
  for i, d in ipairs({ { "recent", "Recent" }, { "undercut", "Undercut" }, { "bags", "Bags" } }) do
    local b = CreateFrame("Button", nil, tabBar)
    b:SetHeight(18)
    b:SetPoint("TOPLEFT", tabBar, "TOPLEFT", (i - 1) * 76, 0)
    b:SetWidth(74)
    b.label = fs(b, "GameFontNormalSmall", "CENTER")
    b.label:SetAllPoints(b)
    b.label:SetText(d[2])
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.key, b.text = d[1], d[2]
    b:SetScript("OnClick", function(self)
      tab = self.key
      if tab == "bags" then A.SellAdvisor.Scan() end
      UI.RefreshAHPanel()
    end)
    f.tabs[i] = b
  end

  -- Goblinomics switch in the header, left of the title; the nav, Settings and /ahl pro show the same state.
  f.gob = S.Check(f, "Goblinomics", function(self) A.Mode.Set(not self:GetChecked()) end, S.Fonts.small)
  f.gob:SetHeight(18)
  f.gob:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -4)
  f.gob:SetFrameLevel((f:GetFrameLevel() or 1) + 5)
  f.gob:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Goblinomics mode")
    GameTooltip:AddLine("On: adds the Bags tab and the price advice under the post hint.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  f.gob:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

  local open = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  open:SetHeight(BTN_H)
  open:SetText("Open Ledger")
  open:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 4)
  open:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 4)
  open:SetScript("OnClick", function() UI.Toggle() end)
  f.open = open

  f.list = CreateFrame("Frame", nil, f)
  f.list:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -2)
  f.list:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -2, 2)

  for i = 1, MAX_ROWS do
    local r = CreateFrame("Button", nil, f.list)
    r:SetHeight(ROW_H)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.icon = S.Icon(r, 24)
    r.icon:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.ago = fs(r, "GameFontDisableSmall", "RIGHT")
    r.ago:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -4)
    r.ago:SetWidth(44)
    r.name = fs(r, "GameFontHighlightSmall", "LEFT")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, -1)
    r.name:SetPoint("RIGHT", r.ago, "LEFT", -4, 0)
    r.name:SetWordWrap(false)
    r.kind = fs(r, "GameFontNormalSmall", "LEFT")
    r.kind:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, 0)
    r.amount = fs(r, "GameFontHighlightSmall", "RIGHT")
    r.amount:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 3)
    r:SetScript("OnClick", function(self)
      local e = self.e
      if not e then return end
      if e.itemID then UI.OpenItem(e.itemID) else UI.OpenPage("activity") end
    end)
    r:SetScript("OnEnter", function(self)
      local e = self.e
      if not (e and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      local shown = e.link and pcall(GameTooltip.SetHyperlink, GameTooltip, e.link)
      if not shown then GameTooltip:SetText(e.itemName or "?") end
      GameTooltip:AddLine("Click to open in the Ledger", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    r:Hide()
    f.rows[i] = r
  end
  f.empty = fs(f.list, "GameFontDisable", "CENTER")
  f.empty:SetPoint("TOP", f.list, "TOP", 0, -24)
  f.empty:SetWidth(PANEL_W - 40)
  f.empty:SetWordWrap(true)
  f.empty:SetText("No activity recorded yet")

  -- Bags tab: group headers and item rows from SellAdvisor's last pass, mouse wheel scrolls.
  local bags = CreateFrame("Frame", nil, f)
  bags:SetAllPoints(f.list)
  bags:Hide()
  bags.rows = {}
  bags:EnableMouseWheel(true)
  bags:SetScript("OnMouseWheel", function(_, delta)
    f.bagOffset = math.max(0, (f.bagOffset or 0) - delta * 3)
    renderBags(f)
  end)
  bags.total = fs(bags, "GameFontHighlightSmall", "LEFT")
  bags.total:SetPoint("TOPLEFT", bags, "TOPLEFT", 6, -4)
  bags.total:SetPoint("RIGHT", bags, "RIGHT", -6, 0)
  bags.note = fs(bags, "GameFontDisableSmall", "LEFT")
  bags.note:SetPoint("BOTTOMLEFT", bags, "BOTTOMLEFT", 6, 2)
  bags.note:SetPoint("RIGHT", bags, "RIGHT", -6, 0)
  bags.note:SetWordWrap(true)
  f.bags = bags
  return f
end

local function bagRow(bags, i)
  local r = CreateFrame("Button", nil, bags)
  r:SetHeight(BAG_ROW_H)
  r:SetPoint("TOPLEFT", bags, "TOPLEFT", 0, -BAG_TOP - (i - 1) * BAG_ROW_H)
  r:SetPoint("TOPRIGHT", bags, "TOPRIGHT", 0, -BAG_TOP - (i - 1) * BAG_ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.icon = S.Icon(r, 16)
  r.icon:SetPoint("LEFT", r, "LEFT", 6, 0)
  r.amount = fs(r, "GameFontHighlightSmall", "RIGHT")
  r.amount:SetPoint("RIGHT", r, "RIGHT", -6, 0)
  r.name = fs(r, "GameFontHighlightSmall", "LEFT")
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
    GameTooltip:AddLine("Click to open in the Ledger", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  bags.rows[i] = r
  return r
end

local function money(v)
  if not v or v == 0 then return GREY .. "0|r" end
  if v > 0 then return GREEN .. "+" .. U.CoinsShort(v) .. "|r" end
  return RED .. U.CoinsShort(v) .. "|r"
end

-- Name from the client cache when the record has none (uncached items fill in on GET_ITEM_INFO_RECEIVED).
local function nameOf(e)
  if e.itemName then return e.itemName end
  if e.link then local n = U.NameFromLink and U.NameFromLink(e.link); if n then return n end end
  if e.itemID and C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, e.itemID)
    if ok and n then return n end
  end
end

-- Ledger mode has no Bags tab and no price-advice bands; a selected Bags tab falls back to Recent.
local function applyMode(f)
  local pro = A.Mode.Pro()
  if tab == "bags" and not pro then tab = "recent" end
  f.tabs[3]:SetShown(pro)
  f.gob:SetChecked(pro)
end

local function render(f)
  f.list:SetShown(tab ~= "bags")
  f.bags:SetShown(tab == "bags")
  if tab == "bags" then return renderBags(f) end
  local now = time()
  -- two-line rows: the theme may compact them (Skin.RowH) but not below two lines of small text
  local h = math.max(S.RowH(ROW_H), 26)
  if h ~= f.rowH then
    f.rowH = h
    for i, r in ipairs(f.rows) do
      r:SetHeight(h)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(i - 1) * h)
      r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(i - 1) * h)
      r.icon:SetSize(math.min(24, h - 4), math.min(24, h - 4))
    end
  end
  local n = math.max(0, math.min(MAX_ROWS, math.floor(((f.list:GetHeight() or 0) + 0.5) / h)))
  if (f.list:GetHeight() or 0) <= 0 then n = 8 end
  for i, r in ipairs(f.rows) do
    local e = i <= n and f.events[i] or nil
    r.e = e
    r:SetShown(e ~= nil)
    if e then
      local k = KIND[e.kind]
      local name = nameOf(e)
      if e.itemID and C_Item and C_Item.RequestLoadItemDataByID and not name then
        pcall(C_Item.RequestLoadItemDataByID, e.itemID)
      end
      r.ago:SetText(e.agoText or U.Ago(now - (e.t or now)))
      r.icon:Set(e.itemID or e.link, name)
      r.name:SetText(S.ItemName(name, e.itemID, e.link))
      local qty = (e.qty or 1) > 1 and (GREY .. " x" .. e.qty .. "|r") or ""
      r.kind:SetText(e.kindText or ((k and (k[2] .. k[1] .. "|r") or tostring(e.kind or "")) .. qty))
      r.amount:SetText(e.amountText or (e.amount and money(e.amount) or (GREY .. "-|r")))
    end
  end
  f.empty:SetText(tab == "undercut" and "No open auctions recorded" or "No activity recorded yet")
  f.empty:SetShown(#f.events == 0)
end

local SKIP_LABEL = { soulbound = "soulbound", quest = "quest", openable = "openable" }

renderBags = function(f)
  local SA, b = A.SellAdvisor, f.bags
  local R = SA.state.result
  local entries = {}
  for _, g in ipairs(R and R.groups or {}) do
    entries[#entries + 1] = { g = g }
    for _, it in ipairs(g.items) do
      entries[#entries + 1] = { it = it }
      if f.bagFocus and it.itemID == f.bagFocus then f.bagOffset, f.bagFocus = #entries - 1, nil end
    end
  end
  local h = b:GetHeight() or 0
  local n = h > 0 and math.floor((h - BAG_TOP - BAG_BOTTOM) / BAG_ROW_H) or 10
  n = math.max(0, math.min(MAX_BAG_ROWS, n))
  f.bagOffset = math.max(0, math.min(f.bagOffset or 0, #entries - n))
  for i = 1, math.max(n, #b.rows) do
    local e = i <= n and entries[i + f.bagOffset] or nil
    local r = b.rows[i] or (e and bagRow(b, i))
    if r then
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
    b.total:SetText(GREY .. "Reading bags...|r")
  elseif not R then
    b.total:SetText(GREY .. "Bags not read yet|r")
  else
    b.total:SetText(string.format("|cffffd100Bags|r  %s  %sat the best way each%s|r", U.CoinsShort(R.total), GREY,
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
  b.note:SetText(table.concat(parts, GREY .. " · |r"))
end

local COLOR = { high = "|cff40ff40", medium = "|cffffd100", low = "|cffff8040", stale = "|cff9d9d9d" }

local function homePrice(itemID)
  local H = A.History
  if not (H and H.HomePrice) then return nil end
  local ok, p = pcall(H.HomePrice, itemID)
  return ok and type(p) == "number" and p > 0 and p or nil
end

local function hintText(h)
  local lines = {}
  local vs = ""
  if h.ratio then vs = string.format("  |cff9d9d9d·|r  %d%% of market", math.floor(h.ratio * 100 + 0.5)) end
  lines[1] = string.format("|cffffd100Post at|r %s%s", U.CoinsShort(h.price), vs)
  lines[2] = string.format("%d%% sells in %dh  |cff9d9d9d·|r  %.1f/day  %s[%s]|r  |cff9d9d9d%d sold, %dh listed|r",
    math.floor(h.chance * 100 + 0.5), h.targetH, h.rate, COLOR[h.conf] or GREY, h.conf, h.n, math.floor(h.days * 24 + 0.5))
  return table.concat(lines, "\n")
end

-- Duration index of the post: the AH sell frame's choice while it is shown, else the item's newest posting's
-- (learned with its deposit), else 24 h.
local function postDuration(learned)
  local ah = ahFrame()
  for _, k in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
    local sf = ah and ah[k]
    if type(sf) == "table" and type(sf.GetDuration) == "function" and sf.IsShown and sf:IsShown() then
      local ok, d = pcall(sf.GetDuration, sf)
      if ok and Q.DURATION_HOURS[d] then return d end
    end
  end
  return learned and learned.duration or A.Verdict.DEFAULT_DURATION
end

-- Price points (PriceCurve.Advise) as lines: price, sell chance (coloured by confidence), expected net per
-- posting; the best net in green. nil below the gate, without a market price or with the setting off. One
-- line per point, never wrapped (a line too long for the panel truncates).
local function adviceText(db, now, item, market)
  if UI.Settings().priceAdvice == false or not market then return nil end
  local V, H = A.Verdict, A.History
  local ctx = A.SellAdvisor.Context(db, now)
  local learned = ctx.deposits[item.itemID]
  local duration = postDuration(learned)
  local vendor = H and H.VendorPrice and H.VendorPrice(item.itemID, item.link) or nil
  local hours = V.DURATION_HOURS[duration]
  local adv = A.PriceCurve.Advise({ curve = A.PriceCurve.Curve(item.itemID, { db = db, now = now, hours = hours }),
    market = market, deposit = V.Deposit(learned, vendor, duration, ctx.ah), cut = ctx.cut })
  if not adv then return nil end
  local lines = { string.format("%sExpected per %dh post: sell chance, net|r", GREY, hours) }
  for _, p in ipairs(adv.points) do
    local c = p.best and GREEN or WHITE
    lines[#lines + 1] = string.format("%s%s %s|r  %s%d%%|r  %s%s%s|r", c, p.label, U.CoinsShort(p.price),
      COLOR[p.confidence] or GREY, math.floor(p.chance * 100 + 0.5), c, U.CoinsShort(math.floor(p.net + 0.5)),
      p.best and "  best" or "")
  end
  return table.concat(lines, "\n")
end

-- Hint block under the headline for the selected item, price points below it; the rule below moves with it.
local function updateHint(f, db, now, char, extra)
  local text, advice
  if selected and selected.itemID then
    local item = { itemID = selected.itemID, link = selected.link, name = nameOf(selected) }
    local market = homePrice(selected.itemID)
    local ok, h = pcall(A.PanelHints.Hint, db, item, now, market)
    if ok and h then text = hintText(h)
    elseif ok then text = "|cffffd100Post at|r " .. GREY .. "no sales recorded|r" end
    if A.Mode.Pro() then
      local okA, a = pcall(adviceText, db, now, item, market)
      if okA then advice = a end
    end
  end
  f.hint:SetText(text or "")
  f.hint:SetShown(text ~= nil)
  f.advice:ClearAllPoints()
  f.advice:SetPoint("TOPLEFT", text and f.hint or f.onAH, "BOTTOMLEFT", 0, text and -4 or -6)
  f.advice:SetPoint("RIGHT", f.rule:GetParent(), "RIGHT", -8, 0)
  f.advice:SetText(advice or "")
  f.advice:SetShown(advice ~= nil)
  f.rule:ClearAllPoints()
  f.rule:SetPoint("TOPLEFT", advice and f.advice or text and f.hint or f.onAH, "BOTTOMLEFT", -4, -6)
  f.rule:SetPoint("RIGHT", f.rule:GetParent(), "RIGHT", -4, 0)
end

local function undercutEvents(db, now, char)
  local out = {}
  for i, r in ipairs(A.PanelHints.Undercuts(db, char or U.Char(), now, homePrice)) do
    local e = { itemID = r.itemID, link = r.link, qty = r.qty }

    e.agoText = r.left and (r.left >= 3600 and (math.floor(r.left / 3600) .. "h") or (math.max(1, math.floor(r.left / 60)) .. "m")) or "?"
    if r.soon then e.agoText = "|cffff8040" .. e.agoText .. "|r" end
    if r.status == "undercut" then
      e.kindText = RED .. "Undercut|r" .. ((r.qty or 1) > 1 and (GREY .. " x" .. r.qty .. "|r") or "")
      e.amountText = RED .. "-" .. U.CoinsShort(r.under) .. "|r"
    elseif r.status == "lowest" then
      e.kindText = GREEN .. "Lowest|r" .. ((r.qty or 1) > 1 and (GREY .. " x" .. r.qty .. "|r") or "")
      e.amountText = GREY .. U.CoinsShort(r.unit) .. "|r"
    else
      e.kindText = GREY .. "No price|r"
      e.amountText = r.unit and (GREY .. U.CoinsShort(r.unit) .. "|r") or (GREY .. "-|r")
    end
    out[i] = e
  end
  return out
end

function UI.RefreshAHPanel()
  local f = panel
  if not (f and f:IsShown() and A.DB.ready) then return end
  applyMode(f)
  local db, now = A.DB.Get(), time()
  local char, extra = UI.state.char, { house = UI.state.house, ah = UI.state.ah, tagMatch = UI.TagMatcher() }
  local T = Q.Totals(db, "today", char, now, extra)
  local L = Q.OpenListings(db, now, char, extra)
  f.today:SetText(string.format("|cffffd100Today|r  %s  |cff9d9d9d·|r  %d %s", money(T.net), T.soldCount,
    T.soldCount == 1 and "sale" or "sales"))
  local soon = L.soon > 0 and string.format("|cffff8040%d expire within 2h|r", L.soon) or (GREY .. "none expire within 2h|r")
  f.onAH:SetText(string.format("|cffffd100%d|r on the AH  |cff9d9d9d·|r  %s", L.count, soon))
  updateHint(f, db, now, char, extra)
  for _, b in ipairs(f.tabs) do
    b.label:SetText((b.key == tab and "|cffffffff" or "|cffffd100") .. b.text .. "|r")
  end
  if tab == "undercut" then f.events = undercutEvents(db, now, char)
  elseif tab == "recent" then f.events = Q.Activity(db, "all", char, now, extra, MAX_ROWS) end
  render(f)
end

-- Show or hide to match the AH window, the setting and the X.
function UI.UpdateAHPanel()
  local ah = ahFrame()
  local want = ah ~= nil and ah:IsShown() and not dismissed and UI.Settings().ahPanel ~= false
  if not want then
    if panel then panel:Hide() end
    return
  end
  if not panel and not failed then
    local ok, res = pcall(build)
    if ok then
      panel = res
      panel:SetScript("OnSizeChanged", function(self) render(self) end)
      panel:SetScript("OnShow", function()
        applyMode(panel)
        if tab == "bags" then A.SellAdvisor.Scan() end
        UI.RefreshAHPanel()
      end)
    else
      failed = true
      UI.LogOnce("ahpanel", "could not build the Auction House panel: " .. tostring(res))
    end
  end
  if not panel then return end
  panel:SetScale(A.Settings.Scale(UI.Settings()))
  panel:SetFrameStrata(ah:GetFrameStrata())
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", ah, "TOPRIGHT", GAP, 0)
  panel:SetPoint("BOTTOMLEFT", ah, "BOTTOMRIGHT", GAP, 0)
  panel:Show()
  UI.RefreshAHPanel()
end

function UI.ApplyAHPanelScale()
  if panel then panel:SetScale(A.Settings.Scale(UI.Settings())) end
end

function UI.AHPanelFrame() return panel end

-- The item being posted (nil clears the hint).
function UI.AHPanelSelect(itemID, link)
  if type(itemID) ~= "number" then itemID = link and U.ItemIDFromLink(link) or nil end
  selected = itemID and { itemID = itemID, link = link } or nil
  if panel and panel:IsShown() then UI.RefreshAHPanel() end
end

-- Bags tab with itemID scrolled into view (Daily plan rows). False when the panel is not shown (AH closed).
function UI.AHPanelShowBags(itemID)
  if not (panel and panel:IsShown() and A.Mode.Pro()) then return false end
  tab = "bags"
  panel.bagFocus = itemID
  A.SellAdvisor.Scan()
  UI.RefreshAHPanel()
  return true
end

-- Selection sources, each feature-detected: Auctionator's Selling tab (event bus, BagItemClicked)
-- and the Blizzard sell frame (AuctionHouseFrame:SetPostItem(itemLocation)).
local hookedA, hookedB = false, false
local function hookSelection(ah)
  if not hookedA then hookedA = pcall(function()
    local bus, ev = Auctionator.EventBus, Auctionator.Selling.Events.BagItemClicked
    local listener = { ReceiveEvent = function(_, _, info)
      if type(info) == "table" then UI.AHPanelSelect(info.itemID, info.itemLink or info.link) end
    end }
    bus:Register(listener, { ev })
  end) end
  if not hookedB and ah and type(ah.SetPostItem) == "function" and hooksecurefunc then
    hookedB = pcall(hooksecurefunc, ah, "SetPostItem", function(_, loc)
      if not loc then UI.AHPanelSelect(nil); return end
      local id, link
      if C_Item then
        if C_Item.GetItemID then local ok, v = pcall(C_Item.GetItemID, loc); if ok then id = v end end
        if C_Item.GetItemLink then local ok, v = pcall(C_Item.GetItemLink, loc); if ok then link = v end end
      end
      UI.AHPanelSelect(id, link)
    end)
  end
end

local function hookFrame()
  local ah = ahFrame()
  if hooked or not ah then return end
  hooked = true
  ah:HookScript("OnShow", function() dismissed = false; UI.UpdateAHPanel() end)
  ah:HookScript("OnHide", function() selected = nil; UI.UpdateAHPanel() end)
  hookSelection(ah)
end

A.OnReady(function()
  A.Mode.Subscribe(function()
    if not panel then return end
    applyMode(panel)
    UI.RefreshAHPanel()
  end)
  A.Events.Register("AUCTION_HOUSE_SHOW", function() hookFrame(); dismissed = false; UI.UpdateAHPanel() end)
  A.Events.Register("AUCTION_HOUSE_CLOSED", function() UI.UpdateAHPanel() end)
  hookFrame()
  hookSelection(ahFrame())
  local pending = false
  local function throttled()
    if not (panel and panel:IsShown()) or pending then return end
    pending = true -- throttle bursts of records or item data to one refresh
    local function run() pending = false; UI.RefreshAHPanel() end
    if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
  end
  A.Events.Register("GET_ITEM_INFO_RECEIVED", throttled)
  A.Data.Subscribe(throttled)
  -- Bags tab: rebuild once a burst of bag events or records settles; redraw when a pass finishes.
  local function bagsChanged()
    if panel and panel:IsShown() and tab == "bags" then A.SellAdvisor.Request() end
  end
  A.Events.Register("BAG_UPDATE", bagsChanged)
  A.Events.Register("BAG_UPDATE_DELAYED", bagsChanged)
  A.Data.Subscribe(bagsChanged)
  A.SellAdvisor.Subscribe(function()
    if panel and panel:IsShown() and tab == "bags" then renderBags(panel) end
  end)
end)
