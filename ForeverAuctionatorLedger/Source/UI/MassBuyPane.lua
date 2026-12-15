-- Mass buy pane (FAL-489): the AH panel's Mass buy tab (Goblinomics, Sniper module on). The order (Item, Quantity, Max
-- each, Min each), then the run of Ledger/MassBuy.lua: bought and spent so far, the next step or how the run ended, the
-- listings in range. Start and Buy next sit on the panel's bottom bar; Buy next, its key (AHLEDGER_MASS_BUY) and the
-- wheel over the pane (with the Sniper's wheel buying on) each do one step. A confirm the Sniper's ask setting holds
-- opens the Sniper's confirmation window (UI.SniperAsk); only its Buy button pays.
local A = AHLedger
local UI = A.UI
local L = A.L
local U = A.Util
local MB = A.MassBuy

local LABEL_W, ROW_H, LINES = 80, 24, 8

local function trim(t) return ((t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function fs(parent, font, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", font)
  t:SetJustifyH(justify or "LEFT")
  return t
end

-- What Buy next does now.
local function buyLabel(st)
  if st.step == "search" then return L["Search"] end
  if st.step == "buy" then return L["Buy %d"]:format(st.next.qty) end
  if st.step == "confirm" then return L["Confirm %d"]:format(st.quote.qty) end
  if st.step == "waiting" then return L["Waiting..."] end
  if st.step == "sent" then return L["Sent..."] end
  return L["Buy next"]
end

-- parent: the AH panel; bar: its bottom button bar (Start left, Buy next right).
function UI.CreateMassBuyPane(parent, bar, btnH)
  local pane = {}
  local f = CreateFrame("Frame", nil, parent)
  f:Hide()
  pane.frame = f
  local pickedID, pickedLink, settingText -- the dropped or shift-clicked item, valid while the box shows its name
  local boxes = {}

  local function row(text, i)
    local lab = fs(f, "GameFontNormalSmall")
    lab:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -8 - (i - 1) * ROW_H - 4)
    lab:SetWidth(LABEL_W)
    lab:SetWordWrap(false)
    lab:SetText(text)
    local e = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    e:SetAutoFocus(false)
    e:SetHeight(20)
    e:SetFontObject("GameFontHighlightSmall")
    e:SetPoint("TOPLEFT", f, "TOPLEFT", LABEL_W + 14, -8 - (i - 1) * ROW_H)
    e:SetPoint("RIGHT", f, "RIGHT", -8, 0)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTabPressed", function(self)
      for k, b in ipairs(boxes) do if b == self then boxes[k % #boxes + 1]:SetFocus(); return end end
    end)
    boxes[#boxes + 1] = e
    return e
  end
  local itemBox = row(L["Item"], 1)
  itemBox:SetMaxLetters(200)
  -- A muted hint inside an empty box. On the box itself: its frame would cover one on the pane.
  local function hintIn(box, text)
    local h = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h:SetPoint("LEFT", box, "LEFT", 0, 0)
    h:SetPoint("RIGHT", box, "RIGHT", 0, 0)
    h:SetJustifyH("LEFT")
    h:SetWordWrap(false)
    h:SetText(text)
    return h
  end
  local placeholder = hintIn(itemBox, L["Shift-click or type a name"]) -- the item is rarely in the player's bags, so no drop
  itemBox:SetScript("OnTextChanged", function(self)
    if not settingText then pickedID, pickedLink = nil, nil end
    placeholder:SetShown((self:GetText() or "") == "")
  end)
  local qtyBox = row(L["Quantity"], 2)
  qtyBox:SetNumeric(true)
  qtyBox:SetMaxLetters(4)
  local maxBox = row(L["Max each"], 3)
  local minBox = row(L["Min each"], 4)
  local minHint = hintIn(minBox, L["optional"]) -- empty = no floor: the cheapest units first, up to Max
  minBox:SetScript("OnTextChanged", function(self) minHint:SetShown((self:GetText() or "") == "") end)
  pane.itemBox, pane.qtyBox, pane.maxBox, pane.minBox, pane.placeholder, pane.minHint = itemBox, qtyBox, maxBox, minBox, placeholder, minHint

  local function setItem(id, link)
    settingText = true
    itemBox:SetText((link and U.NameFromLink(link)) or A.Market.NameOf(id) or tostring(id))
    settingText = false
    pickedID, pickedLink = id, link
  end
  UI.ItemBox(itemBox, setItem) -- a shift-click on an item while the box has focus fills it
  itemBox:SetScript("OnReceiveDrag", function() -- an item dropped on the box
    local kind, id, link = GetCursorInfo()
    if kind == "item" and type(id) == "number" then
      setItem(id, link)
      if ClearCursor then ClearCursor() end
    end
  end)

  local hint = fs(f, "GameFontDisableSmall")
  hint:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -8 - 4 * ROW_H - 2)
  hint:SetPoint("RIGHT", f, "RIGHT", -8, 0)
  hint:SetWordWrap(true)
  hint:SetText(L["Commodities buy cheapest first; Min is for single auctions."])
  local prog = fs(f, "GameFontNormalSmall")
  prog:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -10)
  prog:SetPoint("RIGHT", f, "RIGHT", -8, 0)
  prog:SetWordWrap(true)
  local state = fs(f, "GameFontHighlightSmall")
  state:SetPoint("TOPLEFT", prog, "BOTTOMLEFT", 0, -4)
  state:SetPoint("RIGHT", f, "RIGHT", -8, 0)
  state:SetWordWrap(true)
  local range = fs(f, "GameFontDisableSmall")
  range:SetPoint("TOPLEFT", state, "BOTTOMLEFT", 0, -8)
  range:SetPoint("RIGHT", f, "RIGHT", -8, 0)
  range:SetWordWrap(true)
  local lines = {}
  for i = 1, LINES do
    local t = fs(f, "GameFontHighlightSmall")
    t:SetPoint("TOPLEFT", i == 1 and range or lines[i - 1], "BOTTOMLEFT", i == 1 and 6 or 0, -3)
    t:SetWordWrap(false)
    lines[i] = t
  end
  pane.prog, pane.state, pane.range = prog, state, range

  local startBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  startBtn:SetHeight(btnH)
  startBtn:SetPoint("LEFT", bar, "LEFT", 0, 0)
  startBtn:SetPoint("RIGHT", bar, "CENTER", -2, 0)
  startBtn:Hide()
  local buyBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  buyBtn:SetHeight(btnH)
  buyBtn:SetPoint("LEFT", bar, "CENTER", 2, 0)
  buyBtn:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  buyBtn:Hide()
  pane.startBtn, pane.buyBtn = startBtn, buyBtn

  local msg -- the last click's refusal that is not the run's own note (a bad form, no run)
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
    if MB.Status().active then MB.Stop(); msg = nil; return pane:Render() end
    for _, b in ipairs(boxes) do b:ClearFocus() end
    local o, why = order()
    if o then
      local ok, w = MB.Start(o)
      say(ok, w)
      if ok and not pickedID then setItem(o.itemID) end -- the typed name, as the item it found
    else
      msg = why
    end
    pane:Render()
  end)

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
  buyBtn:SetScript("OnEnter", function(self)
    local tip = UI.Skin.Tip(self, "ANCHOR_TOP")
    if not tip then return end
    tip:Title(L["One step per press: search, buy, then confirm."])
    local key = GetBindingKey and GetBindingKey("AHLEDGER_MASS_BUY")
    if key then tip:Line(L["Key: %s"]:format(key)) end
    tip:Show()
  end)
  buyBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    if UI.Settings().sniperWheel then pane:Press(function() return MB.WheelPress(delta) end) end
  end)

  -- The item (and the quantity, when given) for a new run; the menu's Mass buy.
  function pane:Prefill(itemID, qty)
    if type(itemID) ~= "number" then return end
    setItem(itemID)
    if type(qty) == "number" and qty >= 1 then qtyBox:SetText(tostring(math.min(qty, MB.MAX_QTY))) end
    msg = nil
  end

  function pane:SetShown(on)
    f:SetShown(on)
    startBtn:SetShown(on)
    buyBtn:SetShown(on)
  end

  function pane:Render()
    if not f:IsShown() then return end
    local st = MB.Status()
    local ready = A.Sniper.Ready()
    startBtn:SetText(st.active and L["Stop"] or L["Start"])
    startBtn:SetEnabled(st.active or ready)
    buyBtn:SetText(buyLabel(st))
    -- held stays pressable: its hold ends on time, with no event to redraw the button
    buyBtn:SetEnabled(ready and st.step ~= nil and st.step ~= "waiting" and st.step ~= "sent")
    if st.itemID then -- the run's item, which the Item box may no longer show
      local name = (st.link and U.NameFromLink(st.link)) or A.Market.NameOf(st.itemID) or tostring(st.itemID)
      prog:SetText(L["%s: bought %d of %d for %s"]:format(name, st.bought, st.target, U.CoinsShort(st.spent)))
    else
      prog:SetText("")
    end
    local text, color = msg, "|cffff6060"
    if not text then
      if st.ended then
        text, color = MB.EndText(st), st.ended == "target" and "|cff40ff40" or "|cffff8040"
      elseif st.note then
        text, color = st.note, st.bad and "|cffff6060" or "|cffffffff"
      elseif st.step == "buy" then
        text, color = L["Next: buy %d at about %s each."]:format(st.next.qty, U.CoinsShort(st.next.unit)), "|cffffffff"
      elseif st.step == "held" then
        text, color = L["Waiting for the answer to an earlier purchase."], "|cffffffff"
      elseif not st.itemID then
        text, color = L["Set the item, quantity and price range, then press Start."], "|cffffffff"
      end
    end
    state:SetText(text and (color .. text .. "|r") or "")
    local ls = st.listings
    range:SetText(st.cheapest and L["%d in range from %s"]:format(st.inRange, U.CoinsShort(st.cheapest)) or "")
    for i, t in ipairs(lines) do
      local l = ls and ls[i]
      t:SetText(l and ("%s  ×%d"):format(U.CoinsShort(l.unit), l.qty) or "")
    end
  end

  MB.OnUpdate(function() msg = nil; pane:Render() end)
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
