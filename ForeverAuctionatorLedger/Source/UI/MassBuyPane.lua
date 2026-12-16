-- Mass buy pane (FAL-489, FAL-534): the AH panel's Mass buy tab (Goblinomics, Sniper module on). Top to bottom: the Item
-- box (name suggestions, the last Auctionator search; a picked item shows its icon and its name in its quality colour in
-- the box, with the lowest price under it), the order in one row (Quantity, Max each, Min each: optional), then the run
-- of Ledger/MassBuy.lua: a progress bar, what was spent and the average each, the next step or how the run ended, and the
-- listings in range as a Price / Available table that takes the height that is left. The panel's bottom bar follows the
-- run: Start; Pause, Stop and Buy next; Resume and Stop; New run. Buy next, its key (AHLEDGER_MASS_BUY) and the wheel
-- over the pane (with the Sniper's wheel buying on) each do one step, and none of them while the run is paused. A confirm
-- the Sniper's ask setting holds opens the Sniper's confirmation window (UI.SniperAsk); only its Buy button pays.
local A = AHLedger
local UI = A.UI
local L = A.L
local U = A.Util
local MB = A.MassBuy
local IP = A.ItemPick

local PAD, GAP, FIELD_H, ROW_H, LABEL_H, ICON = 8, 6, 20, 14, 12, 16
local MAX_ROWS = 40 -- listing rows made; the pane shows as many as fit
local BAR_H = 16

local function trim(t) return ((t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function fs(parent, font, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", font)
  t:SetJustifyH(justify or "LEFT")
  return t
end

-- What Buy next does now.
local function buyLabel(st)
  if st.step == "search" then return L["Search"] end
  if st.step == "buy" then return L["Buy next %d"]:format(st.next.qty) end
  if st.step == "confirm" then return L["Confirm %d"]:format(st.quote.qty) end
  if st.step == "waiting" then return L["Waiting..."] end
  if st.step == "sent" then return L["Sent..."] end
  return L["Buy next"]
end

local BAR_COLOR = { running = { 0.2, 0.5, 0.9 }, paused = { 0.8, 0.65, 0.1 }, done = { 0.2, 0.7, 0.3 }, ended = { 0.85, 0.45, 0.15 } }

-- parent: the AH panel; bar: its bottom button bar; desc: the section line under the panel's heading (the run's state).
function UI.CreateMassBuyPane(parent, bar, btnH, desc)
  local pane = {}
  local f = CreateFrame("Frame", nil, parent)
  f:Hide()
  pane.frame = f
  local pickedID, pickedLink, settingText -- the picked item, valid while the box shows its name
  local dismissed -- New run: the finished run is out of sight until the next Start
  local boxes = {}

  local function field(numeric)
    local e = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    e:SetAutoFocus(false)
    e:SetHeight(FIELD_H)
    e:SetFontObject("GameFontHighlightSmall")
    if numeric then e:SetNumeric(true) end
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTabPressed", function(self)
      for k, b in ipairs(boxes) do if b == self then boxes[k % #boxes + 1]:SetFocus(); return end end
    end)
    boxes[#boxes + 1] = e
    return e
  end
  -- A muted hint inside an empty box. On the box itself: its frame would cover one on the pane. It steps aside while the
  -- box has the focus: it starts where the caret stands (and the Item box's "I" reads as one).
  local function hintIn(box, text)
    local h = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h:SetPoint("LEFT", box, "LEFT", 0, 0)
    h:SetPoint("RIGHT", box, "RIGHT", 0, 0)
    h:SetJustifyH("LEFT")
    h:SetWordWrap(false)
    h:SetText(text)
    local function sync() h:SetShown((box:GetText() or "") == "" and not box:HasFocus()) end
    box:HookScript("OnTextChanged", sync)
    box:HookScript("OnEditFocusGained", sync)
    box:HookScript("OnEditFocusLost", sync)
    return h
  end
  -- Only when it changes: a state, inset or colour set on the box being typed in can reset the client's blinking caret.
  local function enable(box, on)
    if box.enabledNow == on then return end
    box.enabledNow = on
    if box.SetEnabled then box:SetEnabled(on) elseif on then box:Enable() else box:Disable() end
  end
  local function label(text)
    local t = fs(f, "GameFontNormalSmall")
    t:SetWordWrap(false)
    t:SetText(text)
    return t
  end

  -- ## The item box: the picked item's icon and quality colour sit in it
  local itemBox = field()
  itemBox:SetMaxLetters(200)
  local placeholder = hintIn(itemBox, L["Item"])
  local icon = itemBox:CreateTexture(nil, "ARTWORK")
  icon:SetSize(ICON, ICON)
  icon:SetPoint("LEFT", itemBox, "LEFT", 0, 0)
  icon:Hide()
  local lowest = fs(f, "GameFontDisableSmall")
  lowest:SetWordWrap(false)
  local lastBtn
  local lookInset, lookRGB -- what the box wears now
  local function look(st) -- the box and the line under it for what is picked now (or typed)
    local info = pickedID and trim(itemBox:GetText()) ~= "" and IP.Info(pickedID, pickedLink) or nil
    local inset, r, g, b = 0, 1, 1, 1
    if info then
      icon:SetTexture(info.icon)
      icon:SetShown(info.icon ~= nil)
      inset = info.icon and ICON + 4 or 0
      r, g, b = IP.QualityRGB(info.quality)
    else
      icon:Hide()
    end
    if inset ~= lookInset then lookInset = inset; itemBox:SetTextInsets(inset, 0, 0, 0) end
    local rgb = r .. "," .. g .. "," .. b
    if rgb ~= lookRGB then lookRGB = rgb; itemBox:SetTextColor(r, g, b) end
    local price = (st and st.cheapest) or (info and info.price)
    lowest:SetText(price and (L["Lowest"] .. " " .. U.CoinsShort(price)) or "")
  end
  itemBox:SetScript("OnTextChanged", function(self)
    if not settingText then pickedID, pickedLink = nil, nil end
    pane:Render() -- the icon, the colour and the price line follow what the box holds
  end)
  itemBox:SetScript("OnEnter", function(self) -- the picked item's tooltip
    if not pickedID then return end
    local tip = UI.Skin.Tip(self, "ANCHOR_RIGHT")
    if not tip then return end
    local shown = GameTooltip.SetItemByID and A.Tooltip.OwnRow(GameTooltip.SetItemByID, GameTooltip, pickedID)
    if not shown then shown = A.Tooltip.OwnRow(GameTooltip.SetHyperlink, GameTooltip, pickedLink or ("item:" .. pickedID)) end
    if not shown then tip:Title(itemBox:GetText()) end
    tip:Show()
  end)
  itemBox:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

  local qtyLabel, maxLabel, minLabel = label(L["Quantity"]), label(L["Max each"]), label(L["Min each"])
  local qtyBox = field(true)
  qtyBox:SetMaxLetters(4)
  local maxBox = field()
  local minBox = field()
  local minHint = hintIn(minBox, L["optional"]) -- empty = no floor: the cheapest units first, up to Max
  pane.itemBox, pane.qtyBox, pane.maxBox, pane.minBox, pane.placeholder, pane.minHint = itemBox, qtyBox, maxBox, minBox, placeholder, minHint
  pane.icon, pane.lowest = icon, lowest

  -- Max each starts at the picked item's lowest price, in the text the box reads back. It never replaces what the player
  -- typed: only an empty box, or one still holding the text filled here (which another pick or a missing price updates).
  local filledMax
  local function fillMax(id, link)
    local text = trim(maxBox:GetText())
    if text ~= "" and text ~= filledMax then return end
    local info = IP.Info(id, link)
    local price = info and info.price
    local want = price and U.PlainMoney(price) or ""
    if A.Cost.ParseMoney(want) ~= price then want = "" end
    maxBox:SetText(want)
    filledMax = want ~= "" and want or nil
  end
  local function locked() -- a run that can still buy holds the order it started with
    local st = MB.Status()
    return st.itemID ~= nil and not dismissed and (st.active or st.ended == "none")
  end
  local function setItem(id, link)
    settingText = true
    itemBox:SetText((link and U.NameFromLink(link)) or A.Market.NameOf(id) or tostring(id))
    settingText = false
    pickedID, pickedLink = id, link
    if not locked() then fillMax(id, link) end
    pane:Render()
  end
  UI.ItemBox(itemBox, setItem) -- a shift-click on an item while the box has focus fills it
  UI.ItemSuggest(itemBox, setItem) -- and so does a pick from the names under it
  lastBtn = UI.LastSearchButton(f, setItem, FIELD_H + 2) -- the item of Auctionator's last search
  pane.lastBtn = lastBtn
  itemBox:SetScript("OnReceiveDrag", function() -- an item dropped on the box
    local kind, id, link = GetCursorInfo()
    if kind == "item" and type(id) == "number" then
      setItem(id, link)
      if ClearCursor then ClearCursor() end
    end
  end)

  -- ## The run: progress bar, figures, the next step, the listings table
  local pbar = CreateFrame("Frame", nil, f)
  pbar:SetHeight(BAR_H)
  local pback = pbar:CreateTexture(nil, "BACKGROUND")
  pback:SetAllPoints()
  pback:SetColorTexture(0.1, 0.1, 0.1, 0.9)
  local pfill = pbar:CreateTexture(nil, "ARTWORK")
  pfill:SetPoint("TOPLEFT", pbar, "TOPLEFT", 0, 0)
  pfill:SetPoint("BOTTOMLEFT", pbar, "BOTTOMLEFT", 0, 0)
  pfill:SetWidth(1)
  local prog = fs(pbar, "GameFontHighlightSmall", "CENTER")
  prog:SetAllPoints()
  local stats = fs(f, "GameFontHighlightSmall")
  stats:SetWordWrap(true)
  local nextLine = fs(f, "GameFontHighlightSmall")
  nextLine:SetWordWrap(true)
  local range = fs(f, "GameFontDisableSmall") -- the table's heading: units in range and the cheapest price
  range:SetWordWrap(false)
  local priceHead = fs(f, "GameFontNormalSmall")
  priceHead:SetWordWrap(false)
  priceHead:SetText(L["Price"])
  local availHead = fs(f, "GameFontNormalSmall", "RIGHT")
  availHead:SetWordWrap(false)
  availHead:SetText(L["Available"])
  local tback = f:CreateTexture(nil, "BACKGROUND")
  tback:SetColorTexture(0, 0, 0, 0.3)
  local lines = {}
  for i = 1, MAX_ROWS do
    local r = CreateFrame("Frame", nil, f)
    r:SetHeight(ROW_H)
    r.hl = r:CreateTexture(nil, "BACKGROUND") -- the rows the next purchase takes
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(0.2, 0.5, 0.9, 0.3)
    r.price = fs(r, "GameFontHighlightSmall")
    r.price:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.price:SetWordWrap(false)
    r.qty = fs(r, "GameFontHighlightSmall", "RIGHT")
    r.qty:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.qty:SetWordWrap(false)
    r:Hide()
    lines[i] = r
  end
  pane.prog, pane.stats, pane.state, pane.range, pane.lines = prog, stats, nextLine, range, lines

  -- ## The buttons on the panel's bar
  local function button(text)
    local b = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    b:SetHeight(btnH)
    b:SetText(text)
    b:Hide()
    return b
  end
  local startBtn, pauseBtn, stopBtn, buyBtn = button(L["Start"]), button(L["Pause"]), button(L["Stop"]), button(L["Buy next"])
  local resumeBtn, newBtn = button(L["Resume"]), button(L["New run"])
  pane.startBtn, pane.pauseBtn, pane.stopBtn, pane.buyBtn, pane.resumeBtn, pane.newBtn = startBtn, pauseBtn, stopBtn, buyBtn, resumeBtn, newBtn
  local barButtons = { startBtn, pauseBtn, stopBtn, buyBtn, resumeBtn, newBtn }

  -- Puts the buttons of `set` side by side over the bar, each as wide as its weight; the rest are hidden.
  local function arrange(set)
    local total, w = 0, bar:GetWidth() or 0
    if w < 60 then w = 230 end
    for _, e in ipairs(set) do total = total + e[2] end
    local gaps = (#set - 1) * 4
    local x = 0
    for _, b in ipairs(barButtons) do b:Hide() end
    for _, e in ipairs(set) do
      local b = e[1]
      local bw = math.max(20, math.floor((w - gaps) * e[2] / total + 0.5))
      b:ClearAllPoints()
      b:SetPoint("LEFT", bar, "LEFT", x, 0)
      b:SetWidth(bw)
      b:Show()
      x = x + bw + 4
    end
  end

  local msg -- the last click's refusal that is not the run's own note (a bad form, no run, paused)
  local function say(ok, why)
    local st = MB.Status()
    msg = (not ok and type(why) == "string" and why ~= st.note) and why or nil
  end

  -- The order the boxes hold, or nil, why.
  local function order()
    local id, why = pickedID, nil
    if not (id and trim(itemBox:GetText()) ~= "") then id, why = UI.ItemIDFromText(itemBox:GetText()) end
    if not id then return nil, why end
    local minText = trim(minBox:GetText())
    local min = minText ~= "" and A.Cost.ParseMoney(minText) or nil
    if minText ~= "" and not min then return nil, L["Min must be a price, or empty for none."] end
    return { itemID = id, link = pickedLink, qty = tonumber(qtyBox:GetText()), max = A.Cost.ParseMoney(maxBox:GetText()), min = min }
  end

  startBtn:SetScript("OnClick", function()
    for _, b in ipairs(boxes) do b:ClearFocus() end
    local o, why = order()
    if o then
      local ok, w = MB.Start(o)
      say(ok, w)
      if ok then dismissed = nil end
      if ok and not pickedID then setItem(o.itemID) end -- the typed name, as the item it found
    else
      msg = why
    end
    pane:Render()
  end)
  stopBtn:SetScript("OnClick", function() MB.Stop(); msg = nil; pane:Render() end)
  pauseBtn:SetScript("OnClick", function() MB.Pause(); msg = nil; pane:Render() end)
  resumeBtn:SetScript("OnClick", function() local ok, why = MB.Resume(); say(ok, why); pane:Render() end)
  -- New run puts a finished run away; one that found no more listings is still live (a press searches again), so it ends
  newBtn:SetScript("OnClick", function() MB.Stop(); dismissed, msg = true, nil; pane:Render() end)

  -- One step: the button, the key, the wheel. "ask": the Sniper's confirmation window.
  function pane:Press(fn)
    local ok, why, info = (fn or MB.Press)()
    if why == "ask" then
      msg = nil
      if UI.SniperAsk then UI.SniperAsk(info) end
    else
      say(ok, why)
    end
    self:Render()
    return ok, why, info
  end
  buyBtn:SetScript("OnClick", function() pane:Press() end)
  buyBtn:SetMotionScriptsWhileDisabled(true)
  buyBtn:SetScript("OnEnter", function(self) -- only the key, when one is bound
    local key = GetBindingKey and GetBindingKey("AHLEDGER_MASS_BUY")
    if not key then return end
    local tip = UI.Skin.Tip(self, "ANCHOR_TOP")
    if not tip then return end
    tip:Title(L["Buy next"]):Line(L["Key: %s"]:format(key)):Show()
  end)
  buyBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    if UI.Settings().sniperWheel then pane:Press(function() return MB.WheelPress(delta) end) end
  end)

  -- The item (and the quantity, when given) for a new run; the menu's Mass buy.
  function pane:Prefill(itemID, qty)
    if type(itemID) ~= "number" then return end
    if locked() then return end -- a run that can still buy keeps the order it started with
    if MB.Status().itemID then dismissed = true end -- a finished run gives way to the new order
    setItem(itemID)
    if type(qty) == "number" and qty >= 1 then qtyBox:SetText(tostring(math.min(qty, MB.MAX_QTY))) end
    msg = nil
  end

  -- ## Layout: every block is placed from the top by the height of the one above; the table takes what is left.
  local function place(el, y, h, x1, x2)
    el:ClearAllPoints()
    el:SetPoint("TOPLEFT", f, "TOPLEFT", x1 or PAD, -y)
    el:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(x2 or PAD), -y)
    if h then el:SetHeight(h) end
  end
  local function textH(t) return math.max(ROW_H, math.ceil(t:GetStringHeight() or ROW_H)) end

  local running, shownRows = false, 0 -- a run is on show; listing rows showing
  local function layout()
    local width = f:GetWidth() or 0
    if width < 100 then return end
    local y = PAD
    local boxH = FIELD_H
    place(itemBox, y, boxH, PAD + 4, PAD + FIELD_H + 4 + GAP) -- the box's own frame art starts a few px left of it
    lastBtn:ClearAllPoints()
    lastBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(y - 1))
    y = y + boxH + 2
    if (lowest:GetText() or "") ~= "" then
      place(lowest, y, ROW_H, PAD + 4)
      lowest:Show()
      y = y + ROW_H + 2
    else
      lowest:Hide()
    end
    y = y + 4
    -- the order: Quantity narrow, Max each and Min each wider (a price)
    local inner = width - 2 * PAD - 8
    local qw = math.floor((inner - 2 * GAP) * 0.28)
    -- a longer word for Quantity (some languages) takes the room it needs, at the cost of the two price boxes
    qw = math.min(math.floor((inner - 2 * GAP) * 0.4), math.max(qw, math.ceil(qtyLabel:GetStringWidth() or 0) + 2))
    local mw = math.floor((inner - 2 * GAP - qw) / 2)
    local cols = { { qtyLabel, qtyBox, qw }, { maxLabel, maxBox, mw }, { minLabel, minBox, mw } }
    local x = PAD + 4
    for _, c in ipairs(cols) do
      c[1]:ClearAllPoints()
      c[1]:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
      c[1]:SetWidth(c[3])
      c[2]:ClearAllPoints()
      c[2]:SetPoint("TOPLEFT", f, "TOPLEFT", x, -(y + LABEL_H + 2))
      c[2]:SetWidth(c[3])
      x = x + c[3] + GAP
    end
    y = y + LABEL_H + 2 + FIELD_H + 8
    local show = running
    pbar:SetShown(show); stats:SetShown(show); range:SetShown(show)
    priceHead:SetShown(show); availHead:SetShown(show); tback:SetShown(show)
    if show then
      place(pbar, y, BAR_H)
      y = y + BAR_H + 4
      place(stats, y)
      y = y + textH(stats) + 2
    end
    if (nextLine:GetText() or "") ~= "" then
      place(nextLine, y)
      nextLine:Show()
      y = y + textH(nextLine) + 6
    else
      nextLine:Hide()
    end
    if show then
      place(range, y, ROW_H)
      y = y + ROW_H
      place(priceHead, y, ROW_H, PAD + 4)
      availHead:ClearAllPoints()
      availHead:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(PAD + 4), -y)
      y = y + ROW_H
      local room = math.floor(((f:GetHeight() or 0) - y - 4) / ROW_H)
      tback:ClearAllPoints()
      tback:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(y - ROW_H * 2))
      tback:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 4)
      for i, r in ipairs(lines) do
        if i <= shownRows and i <= room then
          place(r, y + (i - 1) * ROW_H, ROW_H, PAD + 2, PAD + 2)
          r:Show()
        else
          r:Hide()
        end
      end
    else
      for _, r in ipairs(lines) do r:Hide() end
    end
  end
  f:SetScript("OnSizeChanged", layout)

  function pane:SetShown(on)
    f:SetShown(on)
    if on then
      lastBtn:Update()
      self:Render()
    else
      for _, b in ipairs(barButtons) do b:Hide() end
    end
  end
  bar:HookScript("OnSizeChanged", function() pane:Render() end)

  function pane:Render()
    if not f:IsShown() then return end
    local st = MB.Status()
    local ready = A.Sniper.Ready()
    local run = st.itemID ~= nil and not dismissed
    running = run
    -- the order stays put while a run can still buy with it: Buy next uses it, also after "no more listings"
    local hold = run and (st.active or st.ended == "none")
    for _, b in ipairs({ itemBox, qtyBox, maxBox, minBox }) do enable(b, not hold) end
    lastBtn:SetLocked(hold)
    look(run and st or nil)

    -- the bar
    if run and st.active and st.paused then
      arrange({ { resumeBtn, 1 }, { stopBtn, 1 } })
    elseif run and st.active then
      arrange({ { pauseBtn, 1 }, { stopBtn, 1 }, { buyBtn, 2 } })
    elseif run and st.ended == "none" then
      arrange({ { newBtn, 1 }, { buyBtn, 2 } }) -- more listings may come: a press searches again
    elseif run then
      arrange({ { newBtn, 1 } })
    else
      arrange({ { startBtn, 1 } })
    end
    startBtn:SetEnabled(ready)
    resumeBtn:SetEnabled(ready)
    buyBtn:SetText(buyLabel(st))
    -- held stays pressable: its hold ends on time, with no event to redraw the button
    buyBtn:SetEnabled(ready and st.step ~= nil and st.step ~= "waiting" and st.step ~= "sent")

    -- the section line under the panel's heading
    if desc then
      desc:SetText(not run and "" or st.paused and L["Paused"] or st.active and L["Running"]
        or st.ended == "target" and L["Done"] or L["Stopped"])
    end

    -- the run
    local text, color = msg, "|cffff6060"
    if run then
      local frac = st.target > 0 and math.min(1, st.bought / st.target) or 0
      local kind = st.paused and "paused" or st.ended == "target" and "done" or st.ended and "ended" or "running"
      local c = BAR_COLOR[kind]
      pfill:SetColorTexture(c[1], c[2], c[3], 0.85)
      local bw = math.max(1, math.floor((f:GetWidth() - 2 * PAD) * frac + 0.5))
      pfill:SetWidth(frac > 0 and bw or 1)
      prog:SetText(L["%d / %d bought"]:format(st.bought, st.target))
      stats:SetText(L["Spent"] .. " " .. U.CoinsShort(st.spent) .. "   " .. L["Avg each"] .. " "
        .. (st.bought > 0 and U.CoinsShort(math.ceil(st.spent / st.bought)) or "-"))
      if not text then
        if st.ended then
          text, color = MB.EndText(st), st.ended == "target" and "|cff40ff40" or "|cffff8040"
        elseif st.paused then
          text, color = L["Paused"], "|cffffd100"
        elseif st.note then
          text, color = st.note, st.bad and "|cffff6060" or "|cffffffff"
        elseif st.step == "buy" then
          text, color = L["Next: buy %d at about %s each."]:format(st.next.qty, U.CoinsShort(st.next.unit)), "|cffffffff"
        elseif st.step == "held" then
          text, color = L["Waiting for the answer to an earlier purchase."], "|cffffffff"
        end
      end
      -- over about 3 days of the item's sales: a warning beside the step's own text; the quantity stays as ordered
      local days = not (msg or st.ended or st.paused) and ((st.step == "buy" and st.next and st.next.days)
        or (st.step == "confirm" and st.quote and st.quote.days)) or nil
      if days then
        local warn = UI.BuyDaysText(days)
        if text then text = text .. " |cffff8040" .. warn .. "|r" else text, color = warn, "|cffff8040" end
      end
    end
    nextLine:SetText(text and (color .. text .. "|r") or "")
    local ls = run and st.listings
    range:SetText(run and st.cheapest and L["%d in range from %s"]:format(st.inRange, U.CoinsShort(st.cheapest)) or "")
    local take, takeIndex = st.next and st.next.qty or 0, st.next and not st.commodity and st.next.index
    shownRows = 0
    for i, r in ipairs(lines) do
      local l = ls and ls[i]
      if l then
        shownRows = i
        r.price:SetText(U.CoinsShort(l.unit))
        r.qty:SetText(tostring(l.qty))
        local hit = false
        if (st.step == "buy" or st.step == "confirm") and not st.paused then
          if takeIndex then hit = i == takeIndex else hit = take > 0; take = take - l.qty end
        end
        r.hl:SetShown(hit)
      end
    end
    layout()
  end

  MB.OnUpdate(function(kind)
    if kind == "start" then dismissed = nil end
    msg = nil
    pane:Render()
  end)
  return pane
end

-- Key binding target (Bindings.xml): one Mass buy step. Silent outside Goblinomics or with the Sniper off; chat gets the
-- outcome while the panel's Mass buy tab is not on screen.
function AHLedger_MassBuy()
  if not (A.Mode.Pro() and A.Modules.On("sniper")) then return end
  local pane = UI.AHPanelMassBuyPane and UI.AHPanelMassBuyPane()
  if pane and pane.frame:IsVisible() then pane:Press(); return end
  local ok, why, info = MB.Press()
  if why == "ask" then
    if UI.SniperAsk then UI.SniperAsk(info) end
  elseif type(why) == "string" then
    if ok then A.Debug(why) else A.Print(why) end
  end
end
