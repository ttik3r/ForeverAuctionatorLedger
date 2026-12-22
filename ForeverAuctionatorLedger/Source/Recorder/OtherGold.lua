-- Records non-AH gold into AHLEDGER_DB.other: quests, looting, mail (not AH mail), trades, vendors, taxis, trainers, and
-- the money none of them explains (Unattributed).
-- Pure logic lives in Ledger/Other.lua. Every Blizzard call is guarded; Blizzard functions are only
-- hooked (hooksecurefunc), never replaced. See docs/research.md "to confirm in game" for the open events.
local A = FAL
local O = A.Other
local R = {}
A.OtherGold = R

local quest = O.NewQuestTracker()
local loot = O.NewLootTracker()
local trade = O.NewTradeTracker()
local mailSeen = O.NewDedupe(5) -- a take can be called by several openers (and hooked twice) before the inbox updates
-- (MAIL_INBOX_UPDATE clears it: a mail then at a taken index is another one, even with the same sender and money)
local sendSeen = O.NewDedupe(1) -- the global and C_Mail hooks both fire for one SendMail
local vendor = O.NewVendorTracker()
local taxi = O.NewCostTracker("taxi", "Flight")
local trainer = O.NewCostTracker("trainer", "Training")
local respec = O.NewRespecTracker()
local gossip = O.NewGossipTracker(function() return R.OpenDetail() end)
local unattributed = O.NewUnattributedTracker()
local openNow = O.NewOpenTracker()
local hookSeen = O.NewDedupe(0.1) -- a global and its C_ twin both fire for one call
R.quest, R.loot, R.trade, R.vendor, R.taxi, R.trainer, R.respec, R.gossip = quest, loot, trade, vendor, taxi, trainer, respec, gossip

local function now() return GetTime and GetTime() or time() end

-- Calls a Blizzard function if it exists; returns its results or nothing.
-- Drops pcall's status. Results pass straight through: a table of them would lose trailing values after a leading nil.
local function pass(ok, ...)
  if ok then return ... end
end

local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  return pass(pcall(fn, ...))
end

-- Addon restrictions (Midnight) hide chat and tooltip payloads (secret values); see "Restrictions" below. From the
-- start of a restriction until its reconcile ran, the gold other recorders add (loot slots, mail, trades) is held,
-- so the reconcile leaves it out. This state lives for the session: a /reload in between drops the restriction's
-- change (the login reads a new balance), it never books it twice.
local restricted, pending, held = false, false, 0
local heldRecs = {} -- the records in held, so a record taken back (MAIL_FAILED) leaves it too

-- settled: the record stands for money the balance already shows (a PLAYER_MONEY change routed to it, or an
-- Unattributed change that waited out its hold). It claims nothing and joins no restriction's held gold: the
-- reconcile reads the balance, which has it already. Any other record claims the money it explains, so a change
-- waiting as Unattributed drops it.
function R.Add(rec, settled)
  if not (A.DB.ready and rec and rec.kind and (rec.amount or 0) ~= 0) then return end
  A.DB.Stamp(rec)
  table.insert(A.DB.Get().other, rec)
  A.Data.OtherChanged()
  if not settled then
    if restricted or pending then held = held + rec.amount; heldRecs[rec] = true
    else unattributed:Claim(rec.amount, now()) end
  end
  return rec
end

local function addAll(list)
  for _, rec in ipairs(list or {}) do R.Add(rec) end
end

-- ## Quests ---------------------------------------------------------------------------------

-- Titles read while the quest was still in the log or on its reward dialog, by questID: by QUEST_TURNED_IN the
-- quest has left the log and GetTitleForQuestID can answer nothing for it. A quest abandoned, or replaced, is
-- dropped at QUEST_REMOVED, unless its reward dialog was open a moment ago: QUEST_REMOVED can come before the
-- QUEST_TURNED_IN of that turn-in (questCompleted[questID] = when QUEST_COMPLETE was seen).
local questTitles, questCompleted = {}, {}

local function readableTitle(t)
  if A.Util.Readable(t) and type(t) == "string" and t ~= "" then return t end
end

local function apiTitle(questID)
  if C_QuestLog and C_QuestLog.GetTitleForQuestID and questID then
    return readableTitle(safe(C_QuestLog.GetTitleForQuestID, questID))
  end
end

local function rememberTitle(questID, title)
  if title and type(questID) == "number" and A.Util.Readable(questID) then questTitles[questID] = title end
end

-- QUEST_ACCEPTED(questLogIndex, questID) on classic clients, (questID) on newer ones.
local function onQuestAccepted(_, first, second)
  local questID, index = second, first
  if type(second) ~= "number" then questID, index = first, nil end
  local title = apiTitle(questID)
  if not title and index and GetQuestLogTitle then title = readableTitle(safe(GetQuestLogTitle, index)) end
  rememberTitle(questID, title)
end

local function onQuestComplete()
  local questID = safe(GetQuestID)
  local title = readableTitle(safe(GetTitle)) or apiTitle(questID)
  rememberTitle(questID, title)
  if type(questID) == "number" and A.Util.Readable(questID) then questCompleted[questID] = now() end
  local reward = safe(GetRewardMoney)
  if not (type(reward) == "number" and A.Util.Readable(reward)) then reward = 0 end
  quest:Complete(title, reward, now())
end

local function onQuestRemoved(_, questID)
  if type(questID) ~= "number" or not A.Util.Readable(questID) then return end
  local c = questCompleted[questID]
  if c and now() - c <= O.WINDOW then return end
  questTitles[questID], questCompleted[questID] = nil, nil
end

-- The title, from the quest log first, then what was cached while the quest was open.
local function onQuestTurnedIn(_, questID, _, money)
  local ok = type(questID) == "number" and A.Util.Readable(questID)
  local cached = ok and questTitles[questID] or nil
  if ok then questTitles[questID], questCompleted[questID] = nil, nil end
  R.Add(quest:TurnedIn(apiTitle(questID) or cached, tonumber(money), now()))
end

-- The balance, or nil while it is secret. Every lastMoney write goes through it (the reconcile does arithmetic on it).
local function readMoney()
  local m = safe(GetMoney)
  if type(m) == "number" and A.Util.Readable(m) then return m end
end

-- The baseline the next change is measured from: GetMoney can read 0 at PLAYER_LOGIN and OnReady, and a 0 there would
-- book the whole balance as the first change. 0 is unknown; the next PLAYER_MONEY starts over.
local function baseline()
  local m = readMoney()
  return m and m > 0 and m or nil
end

local lastMoney
local seen -- the balance at the restriction's last PLAYER_MONEY (its baseline before the first one)
R.restricted = false

-- Inside a restriction the reconcile books the whole change, but a spend a hook declared with its cost (a flight, a
-- trainer service such as Riding, a respec, a paid gossip such as a dual spec, a merchant buy such as a mount) is still
-- booked under its own name (FAL-416): the balance stays readable. Its record joins the held gold the reconcile
-- leaves out. Only exact declared costs take a change here: loot coins are the loot slot's to record.
local function routeRestricted()
  local m = readMoney()
  if not m or m == 0 then return end
  local gain = seen and (m - seen) or 0
  seen = m
  if gain == 0 then return end
  local t = now()
  for _, tr in ipairs({ taxi, trainer, respec, gossip }) do
    local recs = tr:Money(gain, t)
    if recs then return addAll(recs) end
  end
  addAll(vendor:Money(gain, t, true))
end

local function onPlayerMoney()
  if restricted or pending then return routeRestricted() end -- the rest is reconciled when the restriction ends
  local m = readMoney()
  if not m then return end
  local gain = lastMoney and (m - lastMoney) or 0
  lastMoney = m
  R.SettleUnattributed()
  local quested = gain > 0 and R.Add(quest:Money(gain, now()), true)
  if gain ~= 0 then R.RouteMoney(gain, quested and true or false) end
end

-- ## Looting --------------------------------------------------------------------------------

local lootSource = O.NewLootSource()

-- The name of the unit with this GUID among the ones the player points at (the looted corpse is the target or
-- under the mouse).
local function unitNameOf(guid)
  for _, unit in ipairs({ "target", "mouseover", "focus" }) do
    if safe(UnitExists, unit) then
      local g = safe(UnitGUID, unit)
      if A.Util.Readable(g) and g == guid then
        return A.Util.ReadableString(safe(UnitName, unit), "loot source name")
      end
    end
  end
end

-- The GUID the tooltip's own data carries, when the client puts one there.
local function tooltipGuid(tip)
  if not tip.GetTooltipData then return nil end
  local data = safe(tip.GetTooltipData, tip)
  if type(data) == "table" then return A.Util.ReadableString(data.guid, "tooltip guid") end
end

-- A node or a container has no unit: the title of the tooltip the player is pointing at in the world names it.
-- The tooltip counts only when it hangs on the world (its owner is UIParent or WorldFrame, not a bag slot or a
-- button) and, where its data carries a GUID, that GUID is the loot source's. The check cannot tell two world
-- objects apart when the data has no GUID: a cursor moved onto another object gives its name.
local function worldObjectName(guid)
  local tip, line = rawget(_G, "GameTooltip"), rawget(_G, "GameTooltipTextLeft1")
  if type(tip) ~= "table" or type(line) ~= "table" or not (tip.IsShown and line.GetText and tip.GetOwner) then return nil end
  if not safe(tip.IsShown, tip) then return nil end
  local owner = safe(tip.GetOwner, tip)
  local world = { rawget(_G, "UIParent"), rawget(_G, "WorldFrame") }
  if owner == nil or not (owner == world[1] or owner == world[2]) then return nil end
  local g = tooltipGuid(tip)
  if g and g ~= guid then return nil end
  local t = A.Util.ReadableString(safe(line.GetText, line), "loot source name")
  return t ~= "" and t or nil
end

-- An opened item is found in the bags by its GUID: its name is the item's, whatever the cursor points at.
local function bagItemName(guid)
  if not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
  local C = C_Container
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local n = safe(C and C.GetContainerNumSlots or GetContainerNumSlots, bag) or 0
    for slot = 1, n do
      local loc = safe(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
      local g = loc and safe(C_Item.GetItemGUID, loc)
      if A.Util.Readable(g) and g == guid then
        local info = C and C.GetContainerItemInfo and safe(C.GetContainerItemInfo, bag, slot)
        local link = type(info) == "table" and A.Util.ReadableString(info.hyperlink, "item link") or nil
        return link and link:match("%[(.-)%]") or nil
      end
    end
  end
end

-- What the loot slot comes from, by name: the corpse (a creature GUID), the opened item (found in the bags by its
-- GUID), or the node or container (the world tooltip, checked above).
-- nil when the client gives none, or the slot has several sources (area looting): the line stays generic. With no
-- source info at all, the name of a dead target is the best there is.
local function lootSourceName(slot)
  local guid, _, guid2 = safe(GetLootSourceInfo, slot)
  if guid == nil then
    if UnitExists and UnitName and safe(UnitExists, "target") and safe(UnitIsDead, "target") then
      return A.Util.ReadableString(safe(UnitName, "target"), "loot source name")
    end
    return nil
  end
  guid = A.Util.ReadableString(guid, "loot source")
  if not guid or guid2 ~= nil then return nil end
  local kind = guid:match("^(%a+)%-")
  if kind == "Creature" or kind == "Vehicle" or kind == "Pet" then return unitNameOf(guid) end
  if kind == "GameObject" then return worldObjectName(guid) end
  if kind == "Item" then return bagItemName(guid) end
end

local function currentSource() return lootSource:Get(now()) end

-- The restricted line the last reconcile booked and the balance it read, while a coin chat line can still follow it
-- (see takeFromLine).
local lastLine

-- A coin chat line that comes after the reconcile, with the balance unchanged since its reading, is either a coin the
-- reconcile's line already holds (its PLAYER_MONEY came inside the restriction) or a new loot whose chat line came
-- before its PLAYER_MONEY (the order of the two events is unverified in game). Told apart by waiting: the loot is booked
-- as a claim, and when no gain of the balance came by the end of the unattributed hold the coin was in the line, which
-- gives it up (shrunk once: `twinned`, so a repair rerun leaves it). A gain that comes settles the claim as any loot.
-- Only a line of at least the coin's size, within LOOT_WINDOW of the reconcile, takes it.
local function takeFromLine(rc, amount)
  if lastLine ~= rc or readMoney() ~= rc.m or rc.rec.amount < amount then return end
  rc.rec.amount = rc.rec.amount - amount
  rc.rec.twinned = true
  if rc.rec.amount == 0 then
    local list = A.DB.Get().other
    for i = #list, 1, -1 do
      if list[i] == rc.rec then table.remove(list, i); break end
    end
    lastLine = nil
  end
  A.Data.OtherChanged()
end

-- A readable coin chat line is the loot, in a restriction too (a combat lockdown, not a secret value): its record joins
-- the held gold, so the reconcile books only what is left. After the reconcile, a coin its line may already hold is
-- booked as a claim, and moves from that line to the loot record when the balance does not move (takeFromLine).
local function onChatMoney(_, msg)
  local amount, split = O.ParseLoot(msg)
  if not amount then return end
  local rc = lastLine
  local candidate = not (restricted or pending) and rc and now() - rc.t <= O.LOOT_WINDOW and readMoney() == rc.m
    and rc.rec.amount >= amount
  R.Add(loot:Chat(amount, split, currentSource(), now()))
  if candidate and C_Timer and C_Timer.After then
    C_Timer.After(O.UNATTRIBUTED_HOLD + 0.1, function() takeFromLine(rc, amount) end)
  end
end

-- Money slots of the open loot window (the fallback when no chat line arrives).
local slotMoney = {}
local function onLootOpened()
  slotMoney = {}
  local moneySlot
  local n = safe(GetNumLootItems) or 0
  for i = 1, n do
    local slotType = safe(GetLootSlotType, i)
    local isMoney = slotType ~= nil and slotType == (Enum and Enum.LootSlotType and Enum.LootSlotType.Money or 2)
    if isMoney then
      local _, name = safe(GetLootSlotInfo, i)
      local amount = O.ParseMoney(name)
      if amount then slotMoney[i] = amount; moneySlot = moneySlot or i end
    end
  end
  lootSource:Open(n > 0 and lootSourceName(moneySlot or 1) or nil)
end

local function onLootClosed() lootSource:Close(now()) end

function R.FlushLoot() addAll(loot:Flush(now())) end

local function onLootSlotCleared(_, slot)
  local amount = slotMoney[slot]
  if not amount then return end
  slotMoney[slot] = nil
  loot:Slot(amount, currentSource(), now())
  if C_Timer and C_Timer.After then C_Timer.After(O.LOOT_WINDOW + 0.2, R.FlushLoot) end
end

-- ## Mail -----------------------------------------------------------------------------------

local function readMail(i)
  local _, _, sender, subject, money, cod, _, _, _, _, _, canReply = GetInboxHeaderInfo(i)
  if not subject then return nil end
  if not (A.Util.Readable(sender) and A.Util.Readable(subject) and A.Util.Readable(money) and A.Util.Readable(cod)) then
    A.skipped = A.skipped + 1
    return nil
  end
  local inv = safe(GetInboxInvoiceInfo, i)
  return { sender = sender, subject = subject, money = money or 0, cod = cod or 0, invoiceType = inv, canReply = canReply,
    key = table.concat({ i, sender or "", subject, money or 0, cod or 0 }, "|") }
end

-- A take the server has to refuse moves no gold, so it books nothing (FAL-329): gold past the gold cap, or a C.O.D.
-- above the money on hand. have: the money before the take (the hook runs before the server's answer), nil when
-- unreadable (then it books as before).
local function refused(rec, have)
  if not have then return false end
  if rec.amount > 0 then return A.MailHelper.OverCap(rec.amount, have) end
  return have < -rec.amount
end

-- what: see Other.MailTake. Runs after the Blizzard call (hooksecurefunc); the mail is still listed until
-- the next MAIL_INBOX_UPDATE. A refused take is not marked seen, so the retry that gets through still books; nor
-- does it claim a balance change.
local ahClaimed = {} -- AH mails whose money claimed a change, until the inbox updates
local function onTake(what, index)
  if not A.DB.ready or type(index) ~= "number" then return end
  local ok, m = pcall(readMail, index)
  if not (ok and m) then return end
  local have = readMoney()
  for _, rec in ipairs(O.MailTake(m, what)) do
    if not refused(rec, have) and not mailSeen:Seen(m.key .. "|" .. rec.amount, now()) then R.Add(rec) end
  end
  -- AH mail is the AH recorder's; its money still explains the balance change. Once per mail: a second call before
  -- the inbox updates is the same take (another opener, a second hook); after an update an identical mail at that
  -- index is the next one (Postal's open-all).
  if (what == "money" or what == "all") and m.money > 0 and O.IsAHMail(m.subject, m.invoiceType, m.canReply)
      and not restricted and not pending and not ahClaimed[m.key] and not refused({ amount = m.money }, have) then
    ahClaimed[m.key] = true
    unattributed:Claim(m.money, now())
  end
end

-- lastSend: the records of the latest send, booked at SendMail. awaiting: a send to a stranger taken back until the
-- secure-transfer dialog's Accept sends it (FAL-577): its Cancel only hides the dialog, with no MAIL_FAILED.
local lastSend, lastSendT, awaiting
local function onSendMail(recipient, subject)
  awaiting = nil -- a send cancelled at the dialog is dropped by the next SendMail, even one that books nothing
  if not A.DB.ready then return end
  local money = safe(GetSendMailMoney) or 0
  local cod = safe(GetSendMailCOD) or 0
  local items -- nil: the client has no HasSendMailItem, so the count is unknown
  if type(HasSendMailItem) == "function" then
    items = 0
    for i = 1, O.MAIL_ATTACHMENTS do
      if safe(HasSendMailItem, i) then items = items + 1 end
    end
  end
  -- the client's price can count the gold attached in: Other.SendPostage keeps the postage alone
  local postage = O.SendPostage(safe(GetSendMailPrice) or 0, money, items)
  local recs = O.MailSend(recipient, subject, money, cod, postage)
  -- a send that books nothing (an item with no readable postage) must not leave the letter before it as lastSend, or a
  -- confirm would take that one back; the dedupe return below keeps it: it is this send's twin hook (global, C_Mail)
  if #recs == 0 then lastSend = nil; return end
  local key = table.concat({ recipient or "", subject or "", money, cod, postage }, "|")
  if sendSeen:Seen(key, now()) then return end
  lastSend, lastSendT = {}, now()
  for _, rec in ipairs(recs) do lastSend[#lastSend + 1] = R.Add(rec) end
end

-- Takes the latest send's records back, with their claims; returns them, or nil when there is no recent send.
local function takeBackSend()
  if not (lastSend and lastSendT and now() - lastSendT < O.WINDOW) then return end
  local list, recs = A.DB.Get().other, lastSend
  for _, rec in ipairs(recs) do
    for i = #list, 1, -1 do
      if list[i] == rec then table.remove(list, i); break end
    end
    if heldRecs[rec] then held = held - rec.amount; heldRecs[rec] = nil
    else unattributed:Unclaim(rec.amount, now()) end
  end
  lastSend = nil
  A.Data.OtherChanged()
  return recs
end

-- MAIL_FAILED: the send did not go through, before or after the secure-transfer dialog.
local function onMailFailed()
  takeBackSend()
  awaiting = nil
end

-- SECURE_TRANSFER_CONFIRM_SEND_MAIL: the client asks to confirm a send to a stranger; nothing has moved yet. The event
-- is synchronous and can come inside the SendMail call, before its hook books the send, so the take-back runs a tick
-- later, when lastSend is this send in either order.
-- The take-back also clears the send dedupe, so a resend within its second after a Cancel still books (the twin hook
-- calls of this send ran before the tick).
local function holdForConfirm()
  awaiting = takeBackSend()
  sendSeen:Clear()
end
local function onConfirmSend()
  if C_Timer and C_Timer.After then C_Timer.After(0, holdForConfirm) else holdForConfirm() end
end

-- MAIL_SEND_SUCCESS: the mail went out. A send that waited on the dialog books now; its money change, before or
-- after this event, meets its claims.
local function onSendSuccess()
  if not awaiting then return end
  local recs = awaiting
  awaiting = nil
  for _, rec in ipairs(recs) do R.Add(rec) end
end

-- ## Vendors, taxis, trainers --------------------------------------------------------------

-- A money change goes to the first tracker with a matching declared action; the vendor tracker also
-- takes unexplained changes while a merchant window is open, so it goes last. A change none takes waits as
-- Unattributed (see below), unless `explained` (a quest reward already took it).
function R.RouteMoney(gain, explained)
  local t = now()
  for _, tr in ipairs({ taxi, trainer, respec, gossip, vendor }) do
    local recs = tr:Money(gain, t)
    if recs then
      for _, rec in ipairs(recs) do R.Add(rec, true) end
      return
    end
  end
  if explained or R.AHBusy(t) then return end
  if unattributed:Money(gain, t, R.OpenDetail, time()) and C_Timer and C_Timer.After then
    C_Timer.After(O.UNATTRIBUTED_HOLD + 0.1, R.SettleUnattributed)
  end
end

-- ## Unattributed -------------------------------------------------------------------------

-- The auction house books its own money (deposits, fees, buyouts, bids), at times a little after the balance moved: no
-- change is Unattributed while it is open, or for the hold after it closed.
local ahOpen, ahClosedAt = false, nil
function R.AHBusy(t)
  return ahOpen or (ahClosedAt ~= nil and t - ahClosedAt <= O.UNATTRIBUTED_HOLD)
end

-- What was open when the money moved: the NPC's name from its gossip window, or the facility (Bank, Guild bank,
-- Barber, Stable master); nil with nothing open, or when the name is unreadable.
function R.OpenDetail()
  local e = openNow:Get(now())
  return e and e.name or nil
end

-- A change waits the hold for the records of mail, trades, loot, quests (and AH mail money) that explain it; what no
-- record claimed, at or above O.UNATTRIBUTED_MIN, is booked as "Unattributed".
function R.SettleUnattributed()
  if #unattributed.pending == 0 then return end
  for _, rec in ipairs(unattributed:Settle(now()) or {}) do R.Add(rec, true) end
end

local function onGossipShow()
  local name = A.Util.ReadableString((safe(UnitName, "npc")), "npc name")
  openNow:Open("gossip", name ~= "" and name or nil, now())
end

-- First value of fn(...); a table result (C_ variants) is read through `field`.
local function readFirst(fn, field, ...)
  local v = safe(fn, ...)
  if type(v) == "table" then return v[field] end
  return v
end

local function bagItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = safe(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) == "table" then return info.hyperlink, info.stackCount end
  end
  if GetContainerItemInfo then
    local _, count, _, _, _, _, link = safe(GetContainerItemInfo, bag, slot)
    return link, count
  end
end

local function linkName(link)
  if not A.Util.ReadableString(link, "item link") then return nil end
  local name = safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, link)
  if A.Util.Readable(name) and type(name) == "string" and name ~= "" then return name end
  return link:match("%[(.-)%]")
end

-- The item id of an item link (or of an id the client gave); nil when it is neither, or unreadable.
local function itemIDOf(x)
  if type(x) == "number" then return A.Util.Readable(x) and x or nil end
  return A.Util.ReadableString(x, "item link") and A.Util.ItemIDFromLink(x) or nil
end

local repairCost = 0
local function readRepairCost()
  local c = safe(GetRepairAllCost)
  if type(c) == "number" and A.Util.Readable(c) then repairCost = c; vendor:RepairCost(c) end
  return repairCost
end

local function repairMode() return safe(InRepairMode) and true or false end

-- UseContainerItem on a merchant sells the item (or, in repair mode, repairs it).
local function onUseBagItem(bag, slot)
  if not vendor.open or type(bag) ~= "number" or type(slot) ~= "number" then return end
  if hookSeen:Seen("use|" .. bag .. "|" .. slot, now()) then return end
  if repairMode() then return vendor:Declare("repair", "Repair", nil, now()) end
  local link, count = bagItem(bag, slot)
  local price
  if link then
    price = select(11, safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, link))
    if price == 0 then return end -- worthless: nothing to sell for
  end
  local expected = type(price) == "number" and price * (tonumber(count) or 1) or nil
  local src = O.ItemSource(linkName(link), count)
  vendor:Declare("sell", src, expected, now(), src and itemIDOf(link), tonumber(count) or 1)
end

local function onPickupInventory()
  if vendor.open and repairMode() and not hookSeen:Seen("fix", now()) then
    vendor:Declare("repair", "Repair", nil, now())
  end
end

-- The merchant item at index: its id, else its link.
local function merchantItem(index) return safe(GetMerchantItemID, index) or safe(GetMerchantItemLink, index) end

-- The merchant item is a mount (its item class), read from its ID or link.
local function isMount(item)
  if item == nil or not A.Util.Readable(item) then return false end
  local instant = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  local _, _, _, _, _, classID, subclassID = safe(instant, item)
  return O.IsMountItem(classID, subclassID)
end

local function onBuyMerchantItem(index, quantity)
  if not vendor.open or type(index) ~= "number" then return end
  if hookSeen:Seen("buy|" .. index .. "|" .. tostring(quantity), now()) then return end
  local name, price, stack
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local info = safe(C_MerchantFrame.GetItemInfo, index)
    if type(info) == "table" then name, price, stack = info.name, info.price, info.stackCount end
  end
  if not name and GetMerchantItemInfo then
    local n, _, p, s = safe(GetMerchantItemInfo, index)
    name, price, stack = n, p, s
  end
  quantity = tonumber(quantity) or tonumber(stack) or 1
  stack = tonumber(stack) or 1
  local expected = type(price) == "number" and price > 0 and math.ceil(price * quantity / math.max(stack, 1)) or nil
  if expected == nil and price ~= nil then return end -- paid in currency/honor, no gold
  local item = merchantItem(index)
  if isMount(item) then
    local src = O.MountSource(name)
    return vendor:Declare("mount", src, expected, now(), name and itemIDOf(item), 1)
  end
  local src = O.ItemSource(name, quantity)
  vendor:Declare("buy", src, expected, now(), src and itemIDOf(item), quantity)
end

local function onBuyback(index)
  if not vendor.open or type(index) ~= "number" then return end
  if hookSeen:Seen("bb|" .. index, now()) then return end
  local name, _, price, qty = safe(GetBuybackItemInfo, index)
  local expected = type(price) == "number" and price > 0 and price or nil
  if expected == nil and price ~= nil then return end
  local src = O.ItemSource(name, qty)
  vendor:Declare("buyback", src and ("Buyback: " .. src) or "Buyback", expected, now(),
    src and itemIDOf(safe(GetBuybackItemLink, index)), tonumber(qty) or 1)
end

local function onRepairAll(guildBank)
  if not vendor.open or guildBank then return end
  if hookSeen:Seen("repairall", now()) then return end
  local cost = readRepairCost()
  vendor:Declare("repair", "Repair", cost > 0 and cost or nil, now())
end

local function onTakeTaxi(index)
  if type(index) ~= "number" or hookSeen:Seen("taxi|" .. index, now()) then return end
  local cost = readFirst(TaxiNodeCost, "cost", index)
  local name = readFirst(TaxiNodeName, "name", index)
  taxi:Declare(type(name) == "string" and name ~= "" and name or nil, cost, now())
end

local function onBuyTrainer(index)
  if type(index) ~= "number" or hookSeen:Seen("train|" .. index, now()) then return end
  local cost, name
  for _, o in ipairs({ _G, C_Trainer }) do
    if type(o) == "table" then
      cost = cost or readFirst(o.GetTrainerServiceCost, "moneyCost", index)
      name = name or readFirst(o.GetTrainerServiceInfo, "name", index)
    end
  end
  trainer:Declare(O.TrainerSource(name), cost, now())
end

-- CONFIRM_TALENT_WIPE: the first payload value is the cost in classic clients; unreadable or missing = unknown.
local function onTalentWipe(_, cost)
  respec:Confirm(A.Util.Readable(cost) and cost or nil, now())
end

-- GOSSIP_CONFIRM(gossipID, text, cost): an option that costs gold, confirmed in a dialog (a dual spec at a class trainer).
local function onGossipConfirm(_, _, _, cost)
  if type(cost) == "number" and A.Util.Readable(cost) then gossip:Confirm(cost, now()) end
end
local function onGossipCancel() gossip:Cancel() end

-- The player's talent groups (GetNumTalentGroups on Classic clients): one more than before is a dual spec learned.
-- What the client reports up to DUAL_WINDOW after login or a reload is the baseline: the talents may load late.
local talentGroups, talentsFrom
local function readTalentGroups()
  local n = safe(rawget(_G, "GetNumTalentGroups"))
  if n == nil and C_SpecializationInfo then n = safe(C_SpecializationInfo.GetNumSpecGroups) end
  if type(n) == "number" and A.Util.Readable(n) and n > 0 then return n end
end

local function onTalentsChanged()
  local n = readTalentGroups()
  if not n then return end
  local t = now()
  local grew = talentGroups and n > talentGroups and t >= (talentsFrom or 0)
  talentGroups = n
  if not grew then return end
  if gossip:Grew(t) then A.Data.OtherChanged() else unattributed:Name("Dual spec", t) end
end

local function onMerchantShow()
  gossip:Cancel()
  vendor:Open(now())
  readRepairCost()
end

-- ## Trades ---------------------------------------------------------------------------------

local function countItems(fn)
  local n = 0
  for i = 1, 6 do
    if safe(fn, i) then n = n + 1 end
  end
  return n
end

-- Slot 7 of the trade window is the "will not be traded" slot; an enchantment there means an enchanting service.
-- Returns the enchantment's text, nil when there is none.
local function tradeEnchanted(fn)
  local _, _, _, _, _, ench = safe(fn, 7)
  ench = A.Util.ReadableString(ench, "trade enchantment")
  return ench ~= "" and ench or nil
end

local function itemID(fn, slot)
  local link = A.Util.ReadableString(safe(fn, slot), "trade item link")
  return link and tonumber(link:match("item:(%d+)"))
end

-- The conjured food and water (Other.CONJURED) on the player's side: { [itemID] = count }, nil for none.
local function offersConjured()
  if type(GetTradePlayerItemLink) ~= "function" then return nil end
  local out
  for i = 1, 6 do
    local id = itemID(GetTradePlayerItemLink, i)
    if id and O.CONJURED[id] then
      local _, _, n = safe(GetTradePlayerItemInfo, i)
      if not (A.Util.Readable(n) and type(n) == "number" and n > 0) then n = 1 end
      out = out or {}
      out[id] = (out[id] or 0) + n
    end
  end
  return out
end

local function readTrade()
  if not trade.active or trade.active.done then return end
  trade:Money(safe(GetPlayerTradeMoney), safe(GetTargetTradeMoney))
  trade:Items(countItems(GetTradePlayerItemInfo), countItems(GetTradeTargetItemInfo), offersConjured())
  local ench = tradeEnchanted(GetTradePlayerItemInfo) or tradeEnchanted(GetTradeTargetItemInfo)
  if ench then trade:Enchant(ench) end
  -- the partner's "will not be traded" slot: a lockbox for Pick Lock
  if type(GetTradeTargetItemLink) == "function" then trade:Lock(itemID(GetTradeTargetItemLink, 7)) end
end

-- A lockpick, portal or summon cast of the player tags the trade it belongs to (Other.NewTradeTracker Cast):
-- one from Show to O.SERVICE_WINDOW seconds after the trade completed. Records already written get the tag too.
local function onServiceCast(_, unit, _, spellID)
  if unit ~= "player" or type(spellID) ~= "number" or not A.Util.Readable(spellID) then return end
  -- a trade in play: open, closed and waiting for its completion, or completed within the service window
  local t = now()
  local snap, last = trade.snap, trade.last
  if snap and (snap.done or t - snap.closedAt > O.WINDOW) then trade.snap, snap = nil, nil end
  if last and t - last.t > O.SERVICE_WINDOW then trade.last, last = nil, nil end
  if not (trade.active or snap or last) then return end
  if trade.active and A.Services.IsEnchant(spellID) then trade:Spell(spellID); return end
  local kind = O.ServiceCast(spellID, A.Util.SpellName)
  if not kind then return end
  if trade:Cast(kind, now(), spellID) and A.DB.ready then A.Data.OtherChanged() end
end

local function onTradeShow()
  local name
  if TradeFrameRecipientNameText and TradeFrameRecipientNameText.GetText then
    name = safe(TradeFrameRecipientNameText.GetText, TradeFrameRecipientNameText)
  end
  if not name or name == "" then name = safe(UnitName, "NPC") end
  trade:Show(name)
  readTrade()
end

local function onTradeClosed() addAll(trade:Closed(now())) end

local function onUIInfo(_, _, msg)
  if not A.Util.ReadableString(msg, "UI_INFO_MESSAGE") then return end
  local complete = A.Util.Global("ERR_TRADE_COMPLETE", "Trade complete.")
  if msg == complete then
    -- no re-read here: the offers are already cleared, the cached ones are what was traded
    addAll(trade:Complete(now()))
  end
end

-- ## Restrictions and forbidden actions --------------------------------------------------------

local RECHECK, RECHECKS = 3, 10 -- seconds between readings of a 0 or secret balance, and how many
local rechecks, gen = 0, 0
-- gen: a newer restriction end cancels the reconcile an older one scheduled
local function reconcileLater(sec)
  if not (C_Timer and C_Timer.After) then return false end
  local g = gen
  C_Timer.After(sec, function() if g == gen then R.Reconcile() end end)
  return true
end

-- Restricted: Add the unexplained gold change as one generic "Other" line when the restriction ends. Gold another
-- recorder added meanwhile is left out. GetMoney() reads 0 (or a secret) for a while at a loading screen: such a
-- reading is tried again, and never booked (it would book the whole balance out, and back at the next reading).
function R.Reconcile()
  if restricted or not pending then return end
  local m = readMoney()
  if not m or (m == 0 and (lastMoney or 0) > 0) then
    if rechecks < RECHECKS and reconcileLater(RECHECK) then rechecks = rechecks + 1; return end
    pending, held, heldRecs, lastMoney = false, 0, {}, nil -- no trusted reading: the next PLAYER_MONEY starts over
    return
  end
  local diff = lastMoney and (m - lastMoney - held) or 0
  pending, held, heldRecs, lastMoney = false, 0, {}, m
  if diff ~= 0 then
    local rec = R.Add({ kind = "other", amount = diff, source = "Unexplained (restricted)" }, true)
    if rec and diff > 0 then lastLine = { rec = rec, m = m, t = now() } end
    return rec
  end
end

-- Restricted while any restriction type is on. Its end waits past the loot window, so a coin taken in the
-- restriction (a loot slot, or a chat line that comes after) is recorded before the reconcile leaves it out.
-- OnRestricted(fn): fn(on) each time the restriction starts (true) or ends (false), after the gold above; returns a
-- function that takes fn off again.
local restrictedFns = {}
function R.OnRestricted(fn)
  restrictedFns[#restrictedFns + 1] = fn
  return function()
    for i = #restrictedFns, 1, -1 do if restrictedFns[i] == fn then table.remove(restrictedFns, i) end end
  end
end
function R.SetRestricted(on)
  on = on and true or false
  if on == restricted then return end
  if on then
    lastLine = nil
    if not pending then
      held, heldRecs = 0, {}
      -- a 0 from the login or a loading screen is no baseline: read again (nil when 0 or secret)
      if (lastMoney or 0) == 0 then
        local m = readMoney()
        lastMoney = m and m > 0 and m or nil
      end
      seen = lastMoney
    end
  else
    pending, rechecks, gen = true, 0, gen + 1
  end
  restricted = on
  R.restricted = on
  if not on and not reconcileLater(O.LOOT_WINDOW + 0.5) then R.Reconcile() end
  for _, fn in ipairs(restrictedFns) do
    local ok, err = pcall(fn, on)
    if not ok then A.LogError("OnRestricted", err) end
  end
end

-- ADDON_RESTRICTION_STATE_CHANGED(type, state): state 0 (or false) is inactive. With no payload, ask
-- C_RestrictedActions when it exists. Types come and go on their own; the last one off ends the restriction.
local active = {}
local function onRestriction(_, restrictionType, state)
  local on
  if type(state) == "number" then on = state ~= 0
  elseif type(state) == "boolean" then on = state end
  if on == nil and C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState and restrictionType ~= nil then
    local s = safe(C_RestrictedActions.GetAddOnRestrictionState, restrictionType)
    if type(s) == "number" then on = s ~= 0 end
  end
  if on == nil then return end
  local key = restrictionType
  if key == nil or not A.Util.Readable(key) then key = "?" end
  active[key] = on or nil
  R.SetRestricted(next(active) ~= nil)
end

-- ADDON_ACTION_FORBIDDEN / ADDON_ACTION_BLOCKED(addon, func): a protected call refused for our addon. BLOCKED is the
-- one behind "Interface action failed because of an AddOn"; the log names the function.
local function onActionRefused(event, addon, func)
  if not A.Util.Readable(addon) or addon ~= A.name then return end
  A.Util.DebugLog(event .. "-" .. tostring(func), event .. ": " .. tostring(func) .. " was blocked for " .. tostring(addon))
end

function R.InstallHooks()
  local hooked = {}
  local function hook(owner, label, name, fn)
    if type(owner) ~= "table" or type(owner[name]) ~= "function" then return end
    if pcall(hooksecurefunc, owner, name, function(...) pcall(fn, ...) end) then hooked[#hooked + 1] = label .. name end
  end
  for _, o in ipairs({ { _G, "" }, { C_Mail, "C_Mail." } }) do
    hook(o[1], o[2], "TakeInboxMoney", function(i) onTake("money", i) end)
    hook(o[1], o[2], "TakeInboxItem", function(i) onTake("item", i) end)
    hook(o[1], o[2], "AutoLootMailItem", function(i) onTake("all", i) end)
    hook(o[1], o[2], "SendMail", onSendMail)
  end
  for _, o in ipairs({ { _G, "" }, { C_Container, "C_Container." } }) do
    hook(o[1], o[2], "UseContainerItem", onUseBagItem)
  end
  hook(_G, "", "PickupInventoryItem", onPickupInventory)
  hook(_G, "", "BuyMerchantItem", onBuyMerchantItem)
  hook(C_MerchantFrame, "C_MerchantFrame.", "BuyMerchantItem", onBuyMerchantItem)
  hook(_G, "", "BuybackItem", onBuyback)
  hook(_G, "", "RepairAllItems", onRepairAll)
  hook(_G, "", "TakeTaxiNode", onTakeTaxi)
  hook(_G, "", "BuyTrainerService", onBuyTrainer)
  hook(C_Trainer, "C_Trainer.", "BuyTrainerService", onBuyTrainer)
  R.hooked = hooked
end

A.Events.Register("QUEST_ACCEPTED", onQuestAccepted)
A.Events.Register("QUEST_COMPLETE", onQuestComplete)
A.Events.Register("QUEST_REMOVED", onQuestRemoved)
A.Events.Register("QUEST_TURNED_IN", onQuestTurnedIn)
A.Events.Register("PLAYER_MONEY", onPlayerMoney)
A.Events.Register("PLAYER_LOGIN", function()
  lastMoney = baseline()
  talentGroups, talentsFrom = readTalentGroups(), now() + O.DUAL_WINDOW
end)
A.Events.Register("MAIL_INBOX_UPDATE", function()
  mailSeen:Clear()
  if next(ahClaimed) then ahClaimed = {} end
end)
A.Events.Register("CHAT_MSG_MONEY", onChatMoney)
A.Events.Register("ADDON_RESTRICTION_STATE_CHANGED", onRestriction)
A.Events.Register("ADDON_ACTION_FORBIDDEN", onActionRefused)
A.Events.Register("ADDON_ACTION_BLOCKED", onActionRefused)
A.Events.Register("LOOT_OPENED", onLootOpened)
A.Events.Register("LOOT_CLOSED", onLootClosed)
A.Events.Register("LOOT_SLOT_CLEARED", onLootSlotCleared)
A.Events.Register("CONFIRM_TALENT_WIPE", onTalentWipe)
A.Events.Register("GOSSIP_CONFIRM", onGossipConfirm)
A.Events.Register("GOSSIP_CONFIRM_CANCEL", onGossipCancel)
for _, e in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE", "LEARNED_SPELL_IN_TAB" }) do
  A.Events.Register(e, onTalentsChanged)
end
A.Events.Register("MAIL_FAILED", onMailFailed)
A.Events.Register("SECURE_TRANSFER_CONFIRM_SEND_MAIL", onConfirmSend)
A.Events.Register("MAIL_SEND_SUCCESS", onSendSuccess)
A.Events.Register("MERCHANT_SHOW", onMerchantShow)
A.Events.Register("MERCHANT_UPDATE", readRepairCost)
A.Events.Register("MERCHANT_CLOSED", function() vendor:Close(now()) end)
A.Events.Register("TRADE_SHOW", onTradeShow)
A.Events.Register("TRADE_MONEY_CHANGED", readTrade)
A.Events.Register("TRADE_ACCEPT_UPDATE", readTrade)
A.Events.Register("TRADE_UPDATE", readTrade)
A.Events.Register("TRADE_CLOSED", onTradeClosed)
A.Events.Register("AUCTION_HOUSE_SHOW", function() ahOpen, ahClosedAt = true, nil end)
A.Events.Register("AUCTION_HOUSE_CLOSED", function() ahOpen, ahClosedAt = false, now() end)
A.Events.Register("GOSSIP_SHOW", onGossipShow)
A.Events.Register("GOSSIP_CLOSED", function() openNow:Close("gossip", now()) end)
A.Events.Register("BANKFRAME_OPENED", function() openNow:Open("bank", "Bank", now()) end)
A.Events.Register("BANKFRAME_CLOSED", function() openNow:Close("bank", now()) end)
A.Events.Register("GUILDBANKFRAME_OPENED", function() openNow:Open("guildbank", "Guild bank", now()) end)
A.Events.Register("GUILDBANKFRAME_CLOSED", function() openNow:Close("guildbank", now()) end)
A.Events.Register("BARBER_SHOP_OPEN", function() openNow:Open("barber", "Barber", now()) end)
A.Events.Register("BARBER_SHOP_CLOSE", function() openNow:Close("barber", now()) end)
A.Events.Register("PET_STABLE_SHOW", function() openNow:Open("stable", "Stable master", now()) end)
A.Events.Register("PET_STABLE_CLOSED", function() openNow:Close("stable", now()) end)
A.Events.RegisterUnit("UNIT_SPELLCAST_SUCCEEDED", "player", onServiceCast)
A.Events.Register("UI_INFO_MESSAGE", onUIInfo)
A.OnReady(function()
  lastMoney = baseline()
  talentGroups = talentGroups or readTalentGroups()
  R.InstallHooks()
end)
