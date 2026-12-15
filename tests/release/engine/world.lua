-- Server replies for the simulated player. Install the client APIs before the add-on attaches its
-- secure hooks; defer changes until after those hooks have read the old inbox, bags and balance.
local World = {}
local DELAY, CAP = 0.05, 99999999999

local function button(parent, text, x, y, width, click)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  b:SetText(text)
  b:SetScript("OnClick", click)
  return b
end

local function window(name, title)
  local f = CreateFrame("Frame", name, UIParent, "BasicFrameTemplate")
  f:SetSize(320, 346)
  f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 22, -94)
  f:SetFrameStrata("HIGH")
  f:EnableMouse(true)
  f:SetTitle(title)
  f:Hide()
  UISpecialFrames[#UISpecialFrames + 1] = name
  return f
end

-- Overlay only changed slots. The mock's original bag data lives in a private table.
local function bags(PG)
  local C, itemCount = C_Container, C_Item.GetItemCount
  local oldInfo, oldFree = C.GetContainerItemInfo, C.GetContainerNumFreeSlots
  local changes, counts, free, locks = {}, {}, {}, {}
  function C.GetContainerItemInfo(bag, slot)
    local e = changes[bag] and changes[bag][slot]
    if e == nil then e = oldInfo(bag, slot) end
    if not e then return nil end
    if locks[bag] and locks[bag][slot] then e = CopyTable(e); e.isLocked = true end
    return e
  end
  function C.GetContainerNumFreeSlots(bag)
    local n, family = oldFree(bag)
    return n + (free[bag] or 0), family
  end
  function C_Item.GetItemCount(id, ...)
    local n = itemCount(id, ...)
    return n and n + (counts[id] or 0)
  end
  local function change(bag, slot, item)
    local prev = C.GetContainerItemInfo(bag, slot)
    free[bag] = (free[bag] or 0) + (prev and 1 or 0) - (item and 1 or 0)
    if prev then counts[prev.itemID] = (counts[prev.itemID] or 0) - prev.stackCount end
    if item then counts[item.itemID] = (counts[item.itemID] or 0) + item.stackCount end
    changes[bag] = changes[bag] or {}
    changes[bag][slot] = item or false
    PG.fireEvent("BAG_UPDATE", bag)
    PG.fireEvent("BAG_UPDATE_DELAYED")
  end
  -- withLink (optional): the slot's hyperlink instead of the item's base link (a random-suffix version of it); bound:
  -- the slot's item is soulbound (worn gear)
  local function insert(id, n, withLink, bound)
    local name, link, quality = C_Item.GetItemInfo(id)
    if not name then return false end
    link = withLink or link
    for bag = 0, NUM_BAG_SLOTS or 4 do
      for slot = 1, C.GetContainerNumSlots(bag) do
        if not C.GetContainerItemInfo(bag, slot) then
          change(bag, slot, { itemID = id, stackCount = n, hyperlink = link, quality = quality, isBound = bound or nil })
          return true
        end
      end
    end
    return false
  end
  local function lock(bag, slot, on)
    locks[bag] = locks[bag] or {}
    locks[bag][slot] = on or nil
    PG.fireEvent("ITEM_LOCK_CHANGED", bag, slot)
  end
  return change, insert, lock
end

function World.preload(PG)
  local function fire(event, ...) PG.fireEvent(event, ...) end
  local function later(fn) C_Timer.After(DELAY, fn) end
  local balance = GetMoney()
  function GetMoney() return balance end
  local function money(delta)
    if delta ~= 0 then balance = balance + delta; fire("PLAYER_MONEY") end
  end
  GetItemInfo = GetItemInfo or C_Item.GetItemInfo
  local changeBag, insertBag, lockBag = bags(PG)
  local inbox, sent, pendingSale = {}, {}, {}
  local mailRows, currentPage = {}, 1
  local PAGE = 8
  local function selectTab(n)
    MailFrame.selectedTab = n
    InboxFrame:SetShown(n == 1)
    SendMailFrame:SetShown(n == 2)
  end
  local function inboxVisible() return MailFrame:IsShown() end
  local function at(i) return inboxVisible() and inbox[i] or nil end
  local function itemCount(m)
    local n = 0
    for _ in pairs(m.items) do n = n + 1 end
    return n > 0 and n or nil
  end
  local function refresh()
    currentPage = math.min(currentPage, math.max(1, math.ceil(#inbox / PAGE)))
    for n, row in ipairs(mailRows) do
      local i = (currentPage - 1) * PAGE + n
      local m = inbox[i]
      row.index = i
      row.open:SetShown(m ~= nil)
      row.take:SetShown(m ~= nil and ((m.money > 0) or itemCount(m) ~= nil))
      if m then row.open:SetText(m.subject) end
    end
  end
  local function updateInbox()
    if inboxVisible() then refresh(); fire("MAIL_INBOX_UPDATE") end
  end
  local function addMail(spec)
    local m = CopyTable(spec)
    m.sender, m.subject = m.sender or "Courier", m.subject or "Mail"
    m.money, m.cod, m.items = m.money or 0, m.cod or 0, m.items or {}
    m.daysLeft = m.daysLeft or 30
    m.wasRead = m.wasRead == true
    inbox[#inbox + 1] = m
    later(updateInbox)
  end
  local function removeMail(m)
    for i, e in ipairs(inbox) do if e == m then table.remove(inbox, i); return end end
  end
  local function clearDraft()
    for i, e in pairs(sent) do sent[i] = nil; lockBag(e.bag, e.slot, false) end
    SendMailNameEditBox:SetText("")
  end

  MailFrame = window("MailFrame", "Mailbox")
  InboxFrame = CreateFrame("Frame", "InboxFrame", MailFrame)
  InboxFrame:SetAllPoints(MailFrame)
  SendMailFrame = CreateFrame("Frame", "SendMailFrame", MailFrame)
  SendMailFrame:SetAllPoints(MailFrame)
  SendMailNameEditBox = CreateFrame("EditBox", "SendMailNameEditBox", SendMailFrame, "InputBoxTemplate")
  SendMailNameEditBox:SetPoint("TOPLEFT", SendMailFrame, "TOPLEFT", 62, -65)
  SendMailNameEditBox:SetSize(188, 22)
  SendMailNameEditBox:SetAutoFocus(false)
  local to = SendMailFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  to:SetPoint("RIGHT", SendMailNameEditBox, "LEFT", -6, 0); to:SetText("To:")
  button(MailFrame, "Inbox", 12, -30, 100, function() selectTab(1) end)
  button(MailFrame, "Send Mail", 116, -30, 104, function() selectTab(2) end)
  button(InboxFrame, "Previous", 12, -308, 100, function() currentPage = math.max(1, currentPage - 1); refresh() end)
  button(InboxFrame, "Next", 116, -308, 104, function() currentPage = currentPage + 1; refresh() end)
  MailFrame:SetScript("OnHide", function() clearDraft(); fire("MAIL_CLOSED") end)
  for i = 1, PAGE do
    local row = {}
    row.open = button(InboxFrame, "", 12, -60 - (i - 1) * 30, 222, function() GetInboxText(row.index) end)
    row.take = button(InboxFrame, "Take", 240, -60 - (i - 1) * 30, 64, function() AutoLootMailItem(row.index) end)
    mailRows[i] = row
  end

  ATTACHMENTS_MAX_SEND = 12
  function GetSendMailItem(i)
    local e = sent[i]
    if e then return C_Item.GetItemNameByID(e.itemID), e.itemID, C_Item.GetItemIconByID(e.itemID), e.stackCount, e.quality end
  end
  function GetSendMailItemLink(i) return sent[i] and sent[i].hyperlink end
  function ClickSendMailItemButton(i)
    local e = sent[i]
    if not e then return end
    sent[i] = nil
    lockBag(e.bag, e.slot, false)
    later(function() fire("MAIL_SEND_INFO_UPDATE") end)
  end

  function GetInboxNumItems() return inboxVisible() and math.min(#inbox, 50) or 0, #inbox end
  -- canReply: a player's mail can be answered, the Auction House's never (with or without an invoice)
  function GetInboxHeaderInfo(i)
    local m = at(i)
    if not m then return end
    return m.packageIcon, m.stationeryIcon, m.sender, m.subject, m.money, m.cod, m.daysLeft,
      itemCount(m), m.wasRead, m.wasReturned == true, m.body ~= nil,
      m.canReply ~= false and m.invoice == nil and m.sender ~= "Auction House", m.isGM == true
  end
  function GetInboxItem(i, j)
    local m = at(i)
    local e = m and m.items[j]
    if e then return C_Item.GetItemNameByID(e[1]), e[1], C_Item.GetItemIconByID(e[1]), e[2] or 1, C_Item.GetItemQualityByID(e[1]), false end
  end
  function GetInboxItemLink(i, j)
    local m = at(i)
    local e = m and m.items[j]
    if e then return (select(2, C_Item.GetItemInfo(e[1]))) end
  end
  -- invoice uses GetInboxInvoiceInfo's order, including quantity at index 11.
  function GetInboxInvoiceInfo(i)
    local m = at(i)
    if m and m.wasRead and m.invoice then return unpack(m.invoice, 1, 11) end
  end
  function GetInboxText(i)
    local m = at(i)
    if not m then return end
    if not m.wasRead then later(function() m.wasRead = true; updateInbox() end) end
    return m.body or ""
  end
  function CheckInbox() later(updateInbox) end
  function InboxItemCanDelete(i)
    local m = at(i)
    return m and m.money == 0 and not itemCount(m) or false
  end
  local function take(i, takeMoney, attachment)
    local m = at(i)
    if not m or m.taking or (takeMoney and m.cod > 0 and not attachment) then return end
    if takeMoney and balance + m.money > CAP then return end
    if attachment and m.cod > balance then return end
    m.taking = true
    later(function()
      local delta = 0
      if takeMoney then delta, m.money = m.money, 0 end
      if attachment then
        local first, last = attachment == true and 1 or attachment, attachment == true and 16 or attachment
        for j = first, last do
          local e = m.items[j]
          if e and insertBag(e[1], e[2] or 1) then
            m.items[j], delta, m.cod = nil, delta - m.cod, 0
          end
        end
      end
      m.taking = nil
      if m.money == 0 and not itemCount(m) and not m.body then removeMail(m) end
      money(delta)
      updateInbox()
      fire("MAIL_SUCCESS")
    end)
  end
  function TakeInboxMoney(i) take(i, true) end
  function TakeInboxItem(i, j) take(i, false, j) end
  function AutoLootMailItem(i) take(i, true, true) end
  function DeleteInboxItem(i)
    local m = at(i)
    if m and InboxItemCanDelete(i) then later(function() removeMail(m); updateInbox(); fire("MAIL_SUCCESS") end) end
  end

  MerchantFrame = window("MerchantFrame", "Merchant")
  local repairCost, batch, batchGain, stock = 0, false, 0, {}
  local function merchantOpen() return MerchantFrame:IsShown() end
  MerchantFrame:SetScript("OnHide", function() fire("MERCHANT_CLOSED") end)
  function GetRepairAllCost() return merchantOpen() and repairCost or 0, merchantOpen() and repairCost > 0 end
  function CanMerchantRepair() return merchantOpen() and MerchantFrame.canRepair end
  local function repair(amount, guildBank)
    if not CanMerchantRepair() or amount <= 0 or amount > repairCost or (not guildBank and balance < amount) then return end
    later(function()
      repairCost = repairCost - amount
      if not guildBank then money(-amount) end
      fire("MERCHANT_UPDATE")
    end)
  end
  function RepairAllItems(guildBank) repair(repairCost, guildBank) end
  local repairBtn = button(MerchantFrame, "Repair All", 12, -290, 120, function() RepairAllItems() end)
  local function stockItem(i) return merchantOpen() and stock[i] or nil end
  function GetMerchantNumItems() return merchantOpen() and #stock or 0 end
  function GetMerchantItemInfo(i)
    local e = stockItem(i)
    if e then return C_Item.GetItemNameByID(e.id), C_Item.GetItemIconByID(e.id), e.price, e.count or 1, -1, true, false end
  end
  function GetMerchantItemLink(i)
    local e = stockItem(i)
    if e then return (select(2, C_Item.GetItemInfo(e.id))) end
  end
  function GetMerchantItemID(i) local e = stockItem(i); return e and e.id end
  function BuyMerchantItem(i, quantity)
    local e = stockItem(i)
    if not e then return end
    quantity = quantity or e.count or 1
    local cost = math.ceil(e.price * quantity / (e.count or 1))
    if balance >= cost then later(function() if insertBag(e.id, quantity) then money(-cost); fire("MERCHANT_UPDATE") end end) end
  end
  local function use(bag, slot)
    local e = C_Container.GetContainerItemInfo(bag, slot)
    if not e or e.isLocked then return end
    if merchantOpen() then
      local price = select(11, C_Item.GetItemInfo(e.itemID)) or 0
      local key = bag .. ":" .. slot
      if price <= 0 or pendingSale[key] then return end
      pendingSale[key] = true
      later(function()
        pendingSale[key] = nil
        changeBag(bag, slot, nil)
        local amount = price * e.stackCount
        if batch then batchGain = batchGain + amount else money(amount) end
        fire("MERCHANT_UPDATE")
      end)
    elseif SendMailFrame:IsVisible() then
      for i = 1, ATTACHMENTS_MAX_SEND do
        if not sent[i] then
          e.bag, e.slot = bag, slot
          sent[i] = e
          lockBag(bag, slot, true)
          later(function() fire("MAIL_SEND_INFO_UPDATE") end)
          return
        end
      end
    end
  end
  UseContainerItem, C_Container.UseContainerItem = use, use

  local loot, titles, reward = {}, {}, {}
  GameTooltipTextLeft1 = GameTooltipTextLeft1 or { GetText = function()
    local first = GameTooltip._lines[1]
    return first and first.text
  end }
  function GameTooltip:GetTooltipData()
    if self:GetOwner() == WorldFrame and loot.kind == "GameObject" then return { guid = loot.guid } end
  end
  local oldUnitName, oldUnitGUID, oldUnitExists = UnitName, UnitGUID, UnitExists
  function UnitName(unit)
    if unit == "target" and loot.kind == "Creature" then return loot.name end
    return oldUnitName(unit)
  end
  function UnitGUID(unit)
    if unit == "target" and loot.kind == "Creature" then return loot.guid end
    if oldUnitGUID then return oldUnitGUID(unit) end
  end
  function UnitExists(unit) return (unit == "target" and loot.kind == "Creature") or (oldUnitExists and oldUnitExists(unit)) or false end
  function UnitIsDead(unit) return unit == "target" and loot.kind == "Creature" end
  function GetNumLootItems() return loot.amount and 1 or 0 end
  function GetLootSlotType(i) return i == 1 and loot.amount and 2 or nil end
  function GetLootSourceInfo(i) if i == 1 and loot.guid then return loot.guid, 1 end end
  local function coins(n)
    return table.concat({ (GOLD_AMOUNT or "%d Gold"):format(math.floor(n / 10000)),
      (SILVER_AMOUNT or "%d Silver"):format(math.floor(n / 100) % 100), (COPPER_AMOUNT or "%d Copper"):format(n % 100) }, ", ")
  end
  function GetLootSlotInfo(i) if i == 1 and loot.amount then return nil, coins(loot.amount), 1 end end
  local function receiveLoot(amount)
    money(amount)
    fire("CHAT_MSG_MONEY", (YOU_LOOT_MONEY or "You loot %s"):format(coins(amount)))
  end
  C_QuestLog = C_QuestLog or {}
  function C_QuestLog.GetTitleForQuestID(id) return titles[id] end
  function GetQuestID() return reward.id end
  function GetTitle() return reward.title end
  function GetRewardMoney() return reward.amount end

  PG.releaseWorld = function(P)
    P.mail = {
      open = function() P.game("open the mailbox", function()
        if inboxVisible() then return end
        currentPage = 1
        selectTab(1); refresh(); MailFrame:Show(); fire("MAIL_SHOW"); CheckInbox()
      end) end,
      close = function() P.game("leave the mailbox", MailFrame.Hide, MailFrame) end,
      add = function(spec) P.game("receive mail: " .. (spec.subject or "Mail"), addMail, spec) end,
      list = function() return CopyTable(inbox) end,
      clickTake = function(i)
        local page = math.ceil(i / PAGE)
        if not P.expect(InboxFrame:IsVisible() and inbox[i] and i <= 50, "mail " .. i .. " is on the Inbox tab") then return end
        while currentPage ~= page do
          if not P.click({ text = currentPage < page and "Next" or "Previous", within = InboxFrame }) then return end
        end
        P.click(mailRows[(i - 1) % PAGE + 1].take)
      end,
    }
    P.vendor = {
      open = function(opts) P.game("visit the merchant", function()
        opts = opts or {}
        repairCost, batch, batchGain, stock = opts.repair or 0, opts.batch, 0, opts.stock or {}
        MerchantFrame.canRepair = opts.repair ~= nil
        repairBtn:SetShown(MerchantFrame.canRepair)
        MerchantFrame:Show(); fire("MERCHANT_SHOW")
      end) end,
      close = function() P.game("leave the merchant", MerchantFrame.Hide, MerchantFrame) end,
      sell = function(bag, slot) P.press(("sell bag %d slot %d"):format(bag, slot), C_Container.UseContainerItem, bag, slot) end,
      flush = function(extra) P.game("receive the batched vendor payout", function()
        local gain = batchGain + (extra or 0)
        batchGain = 0
        money(gain)
      end) end,
      buy = function(i, n) P.press("buy vendor item " .. i, BuyMerchantItem, i, n) end,
      repair = function(amount)
        if amount then P.press("repair one equipment slot", repair, amount) else P.click(repairBtn) end
      end,
    }
    P.money = function(delta) P.game("server changes wallet by " .. delta .. " copper", money, delta) end
    -- Put n of an item in the first free bag slot (looted, bought), with link as its hyperlink when given; bound: soulbound.
    P.bagAdd = function(id, n, link, bound) return P.game("an item lands in the bags", insertBag, id, n or 1, link, bound) end
    -- link: the sold copy's own link (a random-suffix version: the letters name the version), else the item's.
    P.ahSell = function(id, count, price, deposit, link)
      local name, itemLink = C_Item.GetItemInfo(id)
      if link then name, itemLink = link:match("|h%[(.-)%]|h") or name, link end
      link = itemLink
      local fullName = name .. (count > 1 and (" (%d)"):format(count) or "")
      deposit = deposit or 0
      local cut = math.floor(price * 0.05)
      P.game("a buyer wins " .. fullName, function()
        local msg = ERR_AUCTION_SOLD_S:format(link)
        PG.addChat(msg)
        fire("CHAT_MSG_SYSTEM", msg)
        addMail { sender = "Auction House", subject = AUCTION_SOLD_MAIL_SUBJECT:format(fullName), money = price - cut + deposit,
          invoice = { "seller", name, "Mirelle", price, price, deposit, cut, 0, 0, 0, count } }
      end)
    end
    -- Post at the open Auction House as a player does: pick the bag item, type quantity and unit price, press Post.
    -- The server answers with the new auction id and takes the deposit. Returns the auction id, or nil when the post
    -- did not go out. opts.deposit: what the auctioneer quotes (and charges) for the post; opts.link: post the bag copy
    -- with that link (a random-suffix version), not the first of the item.
    local auctions, nextAuction = {}, 700001
    P.ahPost = function(id, count, unit, opts)
      opts = opts or {}
      local ah, name = AuctionHouseFrame, C_Item.GetItemNameByID(id)
      if not P.expect(ah and ah:IsShown(), "the Auction House is open to post " .. name) then return end
      local class = select(12, C_Item.GetItemInfo(id))
      local gear = class == 2 or class == 4
      local C_AH = C_AuctionHouse
      if opts.deposit then
        P.game("the auctioneer quotes a deposit of " .. opts.deposit .. " copper", function()
          C_AH.CalculateCommodityDeposit, C_AH.CalculateItemDeposit = function() return opts.deposit end, function() return opts.deposit end
        end)
      end
      local pick = { itemID = id }
      if opts.link then
        local found
        for bag = 0, NUM_BAG_SLOTS or 4 do
          for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if not found and info and info.hyperlink == opts.link then
              found = true
              pick.GetBagAndSlot = function() return bag, slot end -- the game's ItemLocation: the add-on reads the slot's link
            end
          end
        end
        name = opts.link:match("|h%[(.-)%]|h")
        if not P.expect(found, "the bags hold " .. name) then return end
      end
      P.press("pick " .. name .. " from the bags", ah.SetPostItem, ah, pick)
      local sell = gear and ah.ItemSellFrame or ah.CommoditiesSellFrame
      local qtyBox, priceBox = sell.QuantityInput.InputBox
      for _, hit in ipairs(P.all({ kind = "EditBox", within = sell })) do
        if hit.f ~= qtyBox then priceBox = hit.f end
      end
      if not P.expect(priceBox, "the sell form has a price box") then return end
      P.type(qtyBox, tostring(count))
      P.type(priceBox, tostring(unit))
      P.wait(0.3) -- the add-on's sell protection re-reads the form five times a second
      local mark = P.mark()
      P.click(sell.PostButton)
      if not P.expect(P.calls(gear and "PostItem" or "PostCommodity", mark + 1) == 1, "Post sends " .. name .. " to the auctioneer") then return end
      local auctionID = nextAuction
      nextAuction = nextAuction + 1
      auctions[auctionID] = { id = id, count = count }
      local ok, deposit = pcall(gear and C_AH.CalculateItemDeposit or C_AH.CalculateCommodityDeposit, gear and { itemID = id } or id, 2, count)
      P.game("the auctioneer lists " .. name, function()
        fire("AUCTION_HOUSE_AUCTION_CREATED", auctionID)
        if ok and type(deposit) == "number" and deposit > 0 then money(-deposit) end
      end)
      return auctionID
    end
    -- Cancel one of the player's auctions with a press. The server drops the fee (opts.fee, copper, usually none)
    -- and, unless opts.mail is false (the letter is still in transit), sends the item back by mail.
    P.ahCancel = function(auctionID, opts)
      opts = opts or {}
      local a = auctions[auctionID]
      if not P.expect(a, "auction " .. tostring(auctionID) .. " is one the player posted") then return end
      local name = C_Item.GetItemNameByID(a.id)
      P.press("cancel the auction for " .. name, C_AuctionHouse.CancelAuction, auctionID)
      auctions[auctionID] = nil
      P.game("the auctioneer cancels " .. name, function()
        fire("AUCTION_CANCELED", auctionID)
        if (opts.fee or 0) > 0 then money(-opts.fee) end
        if opts.mail ~= false then
          addMail { sender = "Auction House", subject = AUCTION_REMOVED_MAIL_SUBJECT:format(name), items = { { a.id, a.count } } }
        end
      end)
    end
    -- The invoice mail of an Auction House purchase (the goods come attached). link: the bought copy's own link (a
    -- random-suffix version: the letter names the version and carries that copy), else the item's.
    P.ahBought = function(id, count, price, seller, link)
      local name = link and link:match("|h%[(.-)%]|h") or C_Item.GetItemNameByID(id)
      if link then
        local real = GetInboxItemLink
        GetInboxItemLink = function(i, j)
          local m = P.mail.list()[i]
          if m and m.subject == AUCTION_WON_MAIL_SUBJECT:format(name) and m.items[j] and m.items[j][1] == id then return link end
          return real(i, j)
        end
      end
      P.mail.add { sender = "Auction House", subject = AUCTION_WON_MAIL_SUBJECT:format(name), items = { { id, count } },
        invoice = { "buyer", name, seller or "Rowan", price, price, 0, 0, 0, 0, 0, count } }
    end
    P.loot = {
      open = function(amount, name, kind) P.press("open loot on " .. (name or "an unknown source"), function()
        loot = { amount = amount, name = name, kind = kind, guid = kind and (kind .. "-0-0-0-0-101-00000001") }
        if kind == "GameObject" then
          GameTooltip:SetOwner(WorldFrame, "ANCHOR_CURSOR"); GameTooltip:SetText(name); GameTooltip:Show()
        end
        fire("LOOT_OPENED")
      end) end,
      take = function() P.press("take the loot gold", function()
        fire("LOOT_SLOT_CLEARED", 1); receiveLoot(loot.amount); loot.amount = nil
      end) end,
      close = function() P.game("close the loot window", function() loot = {}; GameTooltip:Hide(); fire("LOOT_CLOSED") end) end,
      receive = function(amount) P.game("receive loot gold without an open loot window", receiveLoot, amount) end,
    }
    P.quest = {
      accept = function(id, title) P.press("accept " .. title, function() titles[id] = title; fire("QUEST_ACCEPTED", id) end) end,
      reward = function(id, title, amount) P.press("open reward dialog: " .. title, function()
        reward = { id = id, title = title, amount = amount }; fire("QUEST_COMPLETE")
      end) end,
      turnIn = function(id, amount) P.press("turn in quest " .. id, function()
        local dialog = reward.id == id
        titles[id], reward = nil, {}
        if dialog then fire("QUEST_REMOVED", id) end
        fire("QUEST_TURNED_IN", id, 0, amount)
        if not dialog then fire("QUEST_REMOVED", id) end
        money(amount)
      end) end,
    }
  end
end

function World.install(P) P.PG.releaseWorld(P) end

return World
