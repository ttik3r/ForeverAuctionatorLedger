-- Records non-AH gold into AHLEDGER_DB.other: quests, looting, mail (not AH mail) and trades.
-- Pure logic lives in Ledger/Other.lua. Every Blizzard call is guarded; Blizzard functions are only
-- hooked (hooksecurefunc), never replaced. See docs/research.md "to confirm in game" for the open events.
local A = AHLedger
local O = A.Other
local R = {}
A.OtherGold = R

local quest = O.NewQuestTracker()
local loot = O.NewLootTracker()
local trade = O.NewTradeTracker()
local mailSeen = O.NewDedupe(5) -- a take can be called by several openers (and hooked twice) before the inbox updates
local sendSeen = O.NewDedupe(1) -- the global and C_Mail hooks both fire for one SendMail
R.quest, R.loot, R.trade = quest, loot, trade

local function now() return GetTime and GetTime() or time() end

-- Calls a Blizzard function if it exists; returns its results or nothing.
local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  local r = { pcall(fn, ...) }
  if not r[1] then return end
  return unpack(r, 2)
end

function R.Add(rec)
  if not (A.DB.ready and rec and rec.kind and (rec.amount or 0) ~= 0) then return end
  A.DB.Stamp(rec)
  table.insert(A.DB.Get().other, rec)
  A.Data.Changed()
  return rec
end

local function addAll(list)
  for _, rec in ipairs(list or {}) do R.Add(rec) end
end

-- ## Quests ---------------------------------------------------------------------------------

local function questTitle(questID)
  if C_QuestLog and C_QuestLog.GetTitleForQuestID and questID then
    local t = safe(C_QuestLog.GetTitleForQuestID, questID)
    if type(t) == "string" and t ~= "" then return t end
  end
end

local function onQuestComplete()
  local title = safe(GetTitle)
  local reward = safe(GetRewardMoney) or 0
  quest:Complete(title, reward, now())
end

local function onQuestTurnedIn(_, questID, _, money)
  R.Add(quest:TurnedIn(questTitle(questID), tonumber(money), now()))
end

local lastMoney
local function onPlayerMoney()
  local m = safe(GetMoney)
  if type(m) ~= "number" then return end
  local gain = lastMoney and (m - lastMoney) or 0
  lastMoney = m
  if gain > 0 then R.Add(quest:Money(gain, now())) end
end

-- ## Looting --------------------------------------------------------------------------------

local lootSource, lootSourceT
local function rememberSource()
  local name
  if UnitExists and UnitName and safe(UnitExists, "target") and safe(UnitIsDead, "target") then
    name = safe(UnitName, "target")
  end
  lootSource, lootSourceT = name, now()
end

local function currentSource()
  if lootSource and lootSourceT and now() - lootSourceT < 30 then return lootSource end
end

local function onChatMoney(_, msg)
  local amount, split = O.ParseLoot(msg)
  if amount then R.Add(loot:Chat(amount, split, currentSource(), now())) end
end

-- Money slots of the open loot window (the fallback when no chat line arrives).
local slotMoney = {}
local function onLootOpened()
  rememberSource()
  slotMoney = {}
  local n = safe(GetNumLootItems) or 0
  for i = 1, n do
    local slotType = safe(GetLootSlotType, i)
    local isMoney = slotType ~= nil and slotType == (Enum and Enum.LootSlotType and Enum.LootSlotType.Money or 2)
    if isMoney then
      local _, name = safe(GetLootSlotInfo, i)
      local amount = O.ParseMoney(name)
      if amount then slotMoney[i] = amount end
    end
  end
end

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
  local _, _, sender, subject, money, cod = GetInboxHeaderInfo(i)
  if not subject then return nil end
  local inv = safe(GetInboxInvoiceInfo, i)
  return { sender = sender, subject = subject, money = money or 0, cod = cod or 0, invoiceType = inv,
    key = table.concat({ i, sender or "", subject, money or 0, cod or 0 }, "|") }
end

-- what: see Other.MailTake. Runs after the Blizzard call (hooksecurefunc); the mail is still listed until
-- the next MAIL_INBOX_UPDATE.
local function onTake(what, index)
  if not A.DB.ready or type(index) ~= "number" then return end
  local ok, m = pcall(readMail, index)
  if not (ok and m) then return end
  for _, rec in ipairs(O.MailTake(m, what)) do
    if not mailSeen:Seen(m.key .. "|" .. rec.amount, now()) then R.Add(rec) end
  end
end

local lastSend, lastSendT
local function onSendMail(recipient, subject)
  if not A.DB.ready then return end
  local money = safe(GetSendMailMoney) or 0
  local cod = safe(GetSendMailCOD) or 0
  local postage = safe(GetSendMailPrice) or 0
  local recs = O.MailSend(recipient, subject, money, cod, postage)
  if #recs == 0 then return end
  local key = table.concat({ recipient or "", subject or "", money, cod, postage }, "|")
  if sendSeen:Seen(key, now()) then return end
  lastSend, lastSendT = {}, now()
  for _, rec in ipairs(recs) do lastSend[#lastSend + 1] = R.Add(rec) end
end

-- MAIL_FAILED: the send did not go through; take its records back.
local function onMailFailed()
  if not (lastSend and lastSendT and now() - lastSendT < O.WINDOW) then return end
  local list = A.DB.Get().other
  for _, rec in ipairs(lastSend) do
    for i = #list, 1, -1 do
      if list[i] == rec then table.remove(list, i); break end
    end
  end
  lastSend = nil
  A.Data.Changed()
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
  R.hooked = hooked
end

-- ## Trades ---------------------------------------------------------------------------------

local function countItems(fn)
  local n = 0
  for i = 1, 6 do
    if safe(fn, i) then n = n + 1 end
  end
  return n
end

local function readTrade()
  if not trade.active or trade.active.done then return end
  trade:Money(safe(GetPlayerTradeMoney), safe(GetTargetTradeMoney))
  trade:Items(countItems(GetTradePlayerItemInfo), countItems(GetTradeTargetItemInfo))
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
  local complete = rawget(_G, "ERR_TRADE_COMPLETE") or "Trade complete."
  if msg == complete then
    -- no re-read here: the offers are already cleared, the cached ones are what was traded
    addAll(trade:Complete(now()))
  end
end

A.Events.Register("QUEST_COMPLETE", onQuestComplete)
A.Events.Register("QUEST_TURNED_IN", onQuestTurnedIn)
A.Events.Register("PLAYER_MONEY", onPlayerMoney)
A.Events.Register("PLAYER_LOGIN", function() lastMoney = safe(GetMoney) end)
A.Events.Register("CHAT_MSG_MONEY", onChatMoney)
A.Events.Register("LOOT_OPENED", onLootOpened)
A.Events.Register("LOOT_SLOT_CLEARED", onLootSlotCleared)
A.Events.Register("MAIL_FAILED", onMailFailed)
A.Events.Register("TRADE_SHOW", onTradeShow)
A.Events.Register("TRADE_MONEY_CHANGED", readTrade)
A.Events.Register("TRADE_ACCEPT_UPDATE", readTrade)
A.Events.Register("TRADE_UPDATE", readTrade)
A.Events.Register("TRADE_CLOSED", onTradeClosed)
A.Events.Register("UI_INFO_MESSAGE", onUIInfo)
A.OnReady(function()
  lastMoney = safe(GetMoney)
  R.InstallHooks()
end)
