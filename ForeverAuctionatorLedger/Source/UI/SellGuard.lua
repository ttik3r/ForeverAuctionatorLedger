-- Sell protection (AHL-214, module `sellguard`): while a post on the AH sell frame (Blizzard's ItemSellFrame or
-- CommoditiesSellFrame) or on Auctionator's Selling tab would pay less than a vendor after the AH cut and the
-- deposit, or (FAL-660, settings.sellGuardPaid) less than what you paid (Ledger/SellGuard.lua), an overlay of our own
-- sits on that Post button: it dims the button, eats the click and says on one line above it the lowest price that
-- clears. Alt-click on it unlocks Post until the item, price, quantity or duration changes; the player then presses
-- Post. Nothing here posts, and no Blizzard or
-- Auctionator table is written: the overlay is a UIParent frame anchored to the button, the forms are only read
-- (Auctionator's through History.SaleForm). A key binding or a macro that clicks Post, and Enter in Auctionator's
-- Price or Quantity box (it posts on its own), are not stopped.
-- The forms are re-read 5 times a second while the AH is open (our own frame's OnUpdate), and at once after the
-- Blizzard sell frames' UpdatePostButtonState and on their quantity box's text changes.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local SG, U = A.SellGuard, A.Util

local PERIOD = 0.2
local KEYS = { "item", "commodity", "auctionator" }
local overlays, unlocked = {}, {} -- by form key (KEYS); unlocked = the signature of the form Alt-click let through
local paidMemo -- the last SellGuard.Paid read: { sig, unit, source }
local driver, hooked, hookedAH
local run -- below: starts or stops the guard with the AH window and the module

local function ahFrame() return type(AuctionHouseFrame) == "table" and AuctionHouseFrame or nil end
local function ahOpen()
  local ah = ahFrame()
  return ah ~= nil and ah:IsShown()
end

local function num(v) return type(v) == "number" and v == v and U.Readable(v) and v or nil end

-- obj:method() guarded: its first result, or nil when obj or the method is missing or it fails.
local function call(obj, method)
  if type(obj) ~= "table" or type(obj[method]) ~= "function" then return nil end
  local ok, v = pcall(obj[method], obj)
  if ok then return v end
  return nil
end

local function itemOf(loc)
  local id, link
  if C_Item then
    if type(C_Item.GetItemID) == "function" then local ok, v = pcall(C_Item.GetItemID, loc); if ok then id = num(v) end end
    if type(C_Item.GetItemLink) == "function" then
      local ok, v = pcall(C_Item.GetItemLink, loc)
      if ok and type(v) == "string" and U.Readable(v) then link = v end
    end
  end
  return id, link
end

-- A Blizzard sell frame while it shows its Post button and an item: { button, location, itemID, link, commodity,
-- price (PriceInput: per unit for both frames), qty, duration }.
local function blizzardForm(sf, commodity)
  if not (call(sf, "IsVisible") and type(sf.PostButton) == "table" and call(sf.PostButton, "IsVisible")) then return nil end
  local loc = call(sf, "GetItem")
  if not loc then return nil end
  local id, link = itemOf(loc)
  local q = sf.QuantityInput
  local qty = num(call(sf, "GetQuantity")) or num(call(q, "GetQuantity"))
    or num(call(type(q) == "table" and q.InputBox or nil, "GetNumber"))
  return { button = sf.PostButton, location = loc, itemID = id, link = link, commodity = commodity,
           price = num(call(sf.PriceInput, "GetAmount")), qty = qty, duration = num(call(sf, "GetDuration")) }
end

local function forms()
  local ah, out = ahFrame(), {}
  if ah then
    out.item = blizzardForm(ah.ItemSellFrame, false)
    out.commodity = blizzardForm(ah.CommoditiesSellFrame, true)
  end
  out.auctionator = A.History.SaleForm()
  return out
end

-- Deposit for the whole post: the client's own figure, else the formula from the vendor price.
local function deposit(f, vendor, ah)
  local AH, d = C_AuctionHouse, nil
  if f.duration and type(AH) == "table" then
    local ok, v
    if f.commodity and f.itemID and type(AH.CalculateCommodityDeposit) == "function" then
      ok, v = pcall(AH.CalculateCommodityDeposit, f.itemID, f.duration, f.qty)
    elseif not f.commodity and f.location and type(AH.CalculateItemDeposit) == "function" then
      ok, v = pcall(AH.CalculateItemDeposit, f.location, f.duration, f.qty)
    end
    d = ok and num(v) or nil
  end
  if d and d > 0 then return d end
  return SG.FormulaDeposit(vendor, f.duration or A.SellChance.HORIZON_DURATION, ah, f.qty) or 0
end

-- What you paid per unit for the form's item and its source (SellGuard.Paid), with settings.sellGuardPaid on; nil
-- when off or unknown. Random-suffix gear is its version (the link's "gr:" key). The held units come from the
-- inventory the addon recorded (at least the units posted); the read is kept while the data, the inventory, the item
-- and the quantity stay and for 10 s at most (a crafted cost follows the market).
local function paidFor(f)
  local db = A.DB.Get()
  if not (db and (db.settings or {}).sellGuardPaid == true) then return nil end
  local vk = f.link and A.Versions.Key(A.History.VersionKey(f.link)) or nil
  local sig = table.concat({ tostring(db), A.Data.version, A.Inventory.Stamp(), f.itemID, vk or "", f.qty,
    math.floor(time() / 10) }, ":")
  if not (paidMemo and paidMemo.sig == sig) then
    local held
    if db.inv and next(db.inv) ~= nil then held = math.max(A.SniperPicks.Held(f.itemID, db), f.qty) end
    local unit, source = SG.Paid(db, { itemID = f.itemID, vk = vk }, A.Flips.Matched(db).lots, held)
    paidMemo = { sig = sig, unit = unit, source = source }
  end
  return paidMemo.unit, paidMemo.source
end

-- SellGuard.Check for a form, or nil (no item, no price, no vendor price and no paid price). An unknown vendor price
-- (the client has not loaded the item: GetItemInfo asks the server) blocks nothing; a read after it arrives has it.
local function evaluate(f)
  if not (f.itemID and num(f.price) and f.price > 0) then return nil end
  f.qty = (num(f.qty) and f.qty >= 1) and math.floor(f.qty) or 1
  local vendor = A.History.VendorPrice(f.itemID, f.link)
  local paid, source = paidFor(f)
  if not (vendor or paid) then return nil end
  if not (f.duration and A.Verdict.DURATION_HOURS[f.duration]) then f.duration = nil end
  local ah = U.AH()
  local res = SG.Check({ vendor = vendor, paid = paid, price = f.price, qty = f.qty, cut = U.Cut(ah),
    deposit = deposit(f, vendor, ah) })
  if res then res.paidUnit, res.source = paid, source end
  return res
end

local function showTip(o)
  local r = o.res
  if not r then return end
  local tip = S.Tip(o, "ANCHOR_TOP")
  if not tip then return end
  if r.kind == "paid" then
    tip:Title(L["Below what you paid"], "red")
    tip:Gap()
    tip:Money(L["AH cut"], r.cut)
    tip:Money(L["Deposit"], r.deposit)
    tip:Money(L["Net"], r.net, true)
    tip:Gap()
    tip:Money(L["You paid each"], r.paidUnit)
    tip:Money(L["You paid in all"], r.paidTotal)
    if A.Cost.SOURCE_LABEL[r.source] then tip:Data(L["Source"], A.Cost.SOURCE_LABEL[r.source]) end
    tip:Gap()
    tip:Money(L["Break-even each"], r.breakEven)
    tip:Foot(L["Post at the break-even price or more to cover what you paid"])
  else
    tip:Title(L["Below what a vendor pays"], "red")
    tip:Gap()
    tip:Money(L["AH cut"], r.cut)
    tip:Money(L["Deposit"], r.deposit)
    tip:Money(L["Net"], r.net, true)
    tip:Gap()
    tip:Money(L["A vendor pays"], r.vendorTotal)
    tip:Money(L["Break-even each"], r.breakEven)
    tip:Foot(L["Post at the break-even price or more to beat the vendor"])
  end
  tip:Foot(L["Changing the item, price, quantity or duration locks Post again."])
  tip:Foot(L["Keys, macros and Enter in Auctionator still post."])
  tip:Hint("alt", L["post anyway"]):Show()
end

local function build(key)
  local o = CreateFrame("Button", nil, UIParent)
  o:Hide()
  o:EnableMouse(true)
  o:RegisterForClicks("AnyUp")
  local dim = o:CreateTexture(nil, "OVERLAY")
  dim:SetAllPoints(o)
  dim:SetColorTexture(0, 0, 0, 0.6)
  local msg = CreateFrame("Frame", nil, o)
  msg:SetPoint("BOTTOMLEFT", o, "TOPLEFT", 0, 3)
  local bg = msg:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(msg)
  bg:SetColorTexture(0, 0, 0, 0.85)
  local text = msg:CreateFontString(nil, "OVERLAY", S.FONT_NORMAL)
  text:SetPoint("CENTER", msg, "CENTER")
  text:SetWordWrap(false)
  text:SetTextColor(1, 0.35, 0.3)
  o.msg, o.text = msg, text
  -- a plain click is eaten (that is the guard); Alt-click unlocks Post for this price
  o:SetScript("OnClick", function(self)
    if not (IsAltKeyDown and IsAltKeyDown()) then return end
    unlocked[key] = self.sig
    self:Hide()
    if GameTooltip then GameTooltip:Hide() end
  end)
  o:SetScript("OnEnter", showTip)
  o:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  return o
end

local function place(o, f, res)
  local b = f.button
  o.res = res
  local scale, strata, level = b:GetEffectiveScale() / UIParent:GetEffectiveScale(), b:GetFrameStrata(), b:GetFrameLevel() + 10
  local msg = res.kind == "paid" and L["Below what you paid: post at %s or more"]:format(U.Coins(res.breakEven, true))
    or L["Below what a vendor pays: post at %s or more"]:format(U.Coins(res.breakEven, true))
  -- the 5 Hz refresh finds it all unchanged almost always: the anchors follow the button by themselves
  if o.placed and o.placed.b == b and o.placed.scale == scale and o.placed.strata == strata and o.placed.level == level
      and o.placed.msg == msg and o.placed.w == o.text:GetStringWidth() and o:IsShown() then
    return
  end
  o.placed = { b = b, scale = scale, strata = strata, level = level, msg = msg }
  o:SetScale(scale)
  o:SetFrameStrata(strata)
  o:SetFrameLevel(level)
  o:ClearAllPoints()
  o:SetPoint("TOPLEFT", b, "TOPLEFT")
  o:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT")
  o.text:SetText(msg)
  o.msg:SetSize(o.text:GetStringWidth() + 12, o.text:GetStringHeight() + 6)
  o.placed.w = o.text:GetStringWidth() -- a text size change moves the width: the next refresh places again
  o:Show()
end

local function hideAll()
  for _, o in pairs(overlays) do o:Hide() end
end

local function refresh()
  if not (A.Modules.On("sellguard") and ahOpen()) then
    hideAll()
    return
  end
  local all = forms()
  for _, key in ipairs(KEYS) do
    local f = all[key]
    local res = f and evaluate(f)
    local sig = res and res.below and table.concat({ f.itemID, f.price, f.qty, f.duration or 0 }, ":") or nil
    if unlocked[key] ~= sig then unlocked[key] = nil end -- a change of item, price, quantity or duration locks again
    if sig and not unlocked[key] then
      overlays[key] = overlays[key] or build(key)
      overlays[key].sig = sig
      place(overlays[key], f, res)
    elseif overlays[key] then
      overlays[key]:Hide()
    end
  end
end

-- Re-reads the forms now (a test hook; the guard also runs on its own while the AH is open).
function UI.SellGuardRefresh()
  local ok, err = pcall(refresh)
  if not ok then
    hideAll()
    UI.LogOnce("sellguard", "sell protection failed: " .. tostring(err))
  end
end

function UI.SellGuardOverlay(key) return overlays[key] end

-- The Blizzard sell frames: re-read right after their own Post button update and on a quantity typed. The AH
-- frame's own show and hide start and stop the guard too (with or without the AH events).
local function hookForms()
  local ah = ahFrame()
  if not ah then return end
  if not hookedAH and type(ah.HookScript) == "function" then
    hookedAH = true
    ah:HookScript("OnShow", function() run() end)
    ah:HookScript("OnHide", function() run() end)
  end
  if hooked then return end
  hooked = true
  for _, k in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
    local sf = ah[k]
    if type(sf) == "table" then
      if type(sf.UpdatePostButtonState) == "function" and hooksecurefunc then
        pcall(hooksecurefunc, sf, "UpdatePostButtonState", UI.SellGuardRefresh)
      end
      local box = type(sf.QuantityInput) == "table" and sf.QuantityInput.InputBox
      if type(box) == "table" and type(box.HookScript) == "function" then
        pcall(box.HookScript, box, "OnTextChanged", UI.SellGuardRefresh)
      end
    end
  end
end

run = function()
  if A.Modules.On("sellguard") and ahOpen() then
    hookForms()
    driver:Show()
  else
    driver:Hide()
    unlocked = {}
  end
  UI.SellGuardRefresh()
end

A.OnReady(function()
  driver = CreateFrame("Frame", nil, UIParent)
  driver:Hide()
  local wait = 0
  driver:SetScript("OnUpdate", function(_, elapsed)
    wait = wait - (elapsed or 0)
    if wait > 0 then return end
    wait = PERIOD
    if not ahOpen() then run() return end
    UI.SellGuardRefresh()
  end)
  A.Events.Register("AUCTION_HOUSE_SHOW", run)
  A.Events.Register("AUCTION_HOUSE_CLOSED", run)
  A.Modules.Subscribe(run)
  run()
end)
