-- Tests for Midnight secret values, addon restrictions and non-English clients (AHL-50).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local NB = "\194\160"
  local GLOBALS = { "GOLD_AMOUNT", "SILVER_AMOUNT", "COPPER_AMOUNT", "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT",
    "AUCTION_SOLD_MAIL_SUBJECT", "AUCTION_WON_MAIL_SUBJECT", "AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT",
    "ERR_AUCTION_SOLD_S", "ERR_TRADE_COMPLETE" }
  local saved = {}
  for _, g in ipairs(GLOBALS) do saved[g] = _G[g] end
  local function useGlobals(t)
    for _, g in ipairs(GLOBALS) do _G[g] = t[g] end
    A.Other.ResetPatterns(); A.Mail.ResetPatterns()
  end

  local locales = {
    deDE = { GOLD_AMOUNT = "%d Gold", SILVER_AMOUNT = "%d Silber", COPPER_AMOUNT = "%d Kupfer",
      YOU_LOOT_MONEY = "Ihr plündert %s.", LOOT_MONEY_SPLIT = "Euer Anteil an der Beute beträgt %s.",
      AUCTION_SOLD_MAIL_SUBJECT = "Auktion erfolgreich: %s", AUCTION_WON_MAIL_SUBJECT = "Auktion gewonnen: %s",
      AUCTION_EXPIRED_MAIL_SUBJECT = "Auktion abgelaufen: %s", AUCTION_REMOVED_MAIL_SUBJECT = "Auktion abgebrochen: %s",
      ERR_AUCTION_SOLD_S = "Ein Käufer wurde für Eure Auktion von %s gefunden.", ERR_TRADE_COMPLETE = "Handel abgeschlossen.",
      money = "1.234 Gold 5 Silber 3 Kupfer", want = 12340000 + 500 + 3 },
    frFR = { GOLD_AMOUNT = "%d po", SILVER_AMOUNT = "%d pa", COPPER_AMOUNT = "%d pc",
      YOU_LOOT_MONEY = "Vous récupérez %s.", LOOT_MONEY_SPLIT = "Votre part du butin est de %s.",
      AUCTION_SOLD_MAIL_SUBJECT = "Vente aux enchères réussie" .. NB .. ": %s", AUCTION_WON_MAIL_SUBJECT = "Enchère remportée" .. NB .. ": %s",
      AUCTION_EXPIRED_MAIL_SUBJECT = "Vente aux enchères expirée" .. NB .. ": %s", AUCTION_REMOVED_MAIL_SUBJECT = "Vente aux enchères annulée" .. NB .. ": %s",
      ERR_AUCTION_SOLD_S = "Un acheteur a été trouvé pour votre vente de %1$s.", ERR_TRADE_COMPLETE = "Échange terminé.",
      money = "1" .. NB .. "234 po 5 pa 3 pc", want = 12340000 + 500 + 3 },
    ruRU = { GOLD_AMOUNT = "%d з.", SILVER_AMOUNT = "%d с.", COPPER_AMOUNT = "%d м.",
      YOU_LOOT_MONEY = "Вы получаете %s.", LOOT_MONEY_SPLIT = "Ваша доля добычи: %s.",
      AUCTION_SOLD_MAIL_SUBJECT = "Аукцион завершён: %s", AUCTION_WON_MAIL_SUBJECT = "Вы выиграли аукцион: %s",
      AUCTION_EXPIRED_MAIL_SUBJECT = "Аукцион истёк: %s", AUCTION_REMOVED_MAIL_SUBJECT = "Аукцион отменён: %s",
      ERR_AUCTION_SOLD_S = "Для вашего лота %1$s найден покупатель.", ERR_TRADE_COMPLETE = "Обмен завершён.",
      money = "12 345 з. 6 с. 7 м.", want = 123450000 + 600 + 7 },
    koKR = { GOLD_AMOUNT = "%d 골드", SILVER_AMOUNT = "%d 실버", COPPER_AMOUNT = "%d 코퍼",
      YOU_LOOT_MONEY = "%s 획득", LOOT_MONEY_SPLIT = "전리품 분배금: %s",
      AUCTION_SOLD_MAIL_SUBJECT = "경매 성공: %s", AUCTION_WON_MAIL_SUBJECT = "경매 낙찰: %s",
      AUCTION_EXPIRED_MAIL_SUBJECT = "경매 만료: %s", AUCTION_REMOVED_MAIL_SUBJECT = "경매 취소: %s",
      ERR_AUCTION_SOLD_S = "%1$s 경매 물품의 구매자를 찾았습니다.", ERR_TRADE_COMPLETE = "거래 완료.",
      money = "1,234 골드 5 실버 3 코퍼", want = 12340000 + 500 + 3 },
  }

  for name, L in pairs(locales) do
    fresh()
    useGlobals(L)
    local O, M, S = A.Other, A.Mail, A.System
    eq(O.ParseMoney(L.money), L.want, name .. " ParseMoney")
    eq(O.ParseMoney(string.format(L.GOLD_AMOUNT, 7)), 70000, name .. " gold only")
    local c, split = O.ParseLoot((L.YOU_LOOT_MONEY:gsub("%%s", L.money)))
    eq(c, L.want, name .. " solo loot"); eq(split, false, name .. " solo flag")
    c, split = O.ParseLoot((L.LOOT_MONEY_SPLIT:gsub("%%s", L.money)))
    eq(c, L.want, name .. " split loot"); eq(split, true, name .. " split flag")
    for kind, g in pairs({ sold = "AUCTION_SOLD_MAIL_SUBJECT", won = "AUCTION_WON_MAIL_SUBJECT",
      expired = "AUCTION_EXPIRED_MAIL_SUBJECT", cancelled = "AUCTION_REMOVED_MAIL_SUBJECT" }) do
      local k, item, n = M.ParseSubject((L[g]:gsub("%%s", "Flask (3)")))
      eq(k, kind, name .. " subject " .. kind); eq(item, "Flask", name .. " subject item"); eq(n, 3, name .. " subject count")
    end
    local sold = L.ERR_AUCTION_SOLD_S:gsub("%%1%$s", "|cff1eff00|Hitem:2589::::::::|h[Linen Cloth]|h|r"):gsub("%%s", "[Linen Cloth]")
    eq(S.Parse(sold), "Linen Cloth", name .. " sold notice link")
    eq(S.Parse((L.ERR_AUCTION_SOLD_S:gsub("%%1%$s", "Flask"):gsub("%%s", "Flask"))), "Flask", name .. " sold notice name")
  end
  useGlobals(saved)
  eq(A.Other.ParseMoney("1" .. NB .. "234 Gold"), 1234 * 10000, "NBSP thousands, English text")
  eq(A.Other.ParseMoney("1\226\128\175234 Gold"), 1234 * 10000, "narrow NBSP thousands")
  eq(A.Other.ParseMoney("1 234 Gold 5 Silver"), 12340500, "space thousands")
  eq(A.Other.ParseMoney("no coin"), nil, "no coin")

  -- A missing global falls back to English and is logged once.
  fresh()
  A.Util.ResetDebugLog()
  useGlobals({})
  eq(A.Other.ParseMoney("2 Gold"), 20000, "missing globals: English fallback")
  local n = #A.debugLog
  eq(n > 0, true, "missing global logged")
  A.Other.ResetPatterns(); A.Other.ParseMoney("2 Gold")
  eq(#A.debugLog, n, "missing global logged once")
  useGlobals(saved)

  -- Secret values are skipped, never parsed, and counted.
  fresh()
  local secret = setmetatable({}, { __tostring = function() error("string conversion on a secret string value") end })
  local realSecret = issecretvalue
  issecretvalue = function(v) return v == secret end
  local before = A.skipped
  eq(A.Other.ParseMoney(secret), nil, "secret money text skipped")
  eq(A.Other.ParseLoot(secret), nil, "secret loot line skipped")
  eq(A.Mail.ParseSubject(secret), nil, "secret subject skipped")
  eq(A.System.Parse(secret), nil, "secret system message skipped")
  eq(A.skipped, before + 4, "secret skips counted")
  A.Events.Dispatch("CHAT_MSG_SYSTEM", secret)
  eq(#A.DB.Get().soldNotices, 0, "no notice from a secret message")
  A.Events.Dispatch("UI_INFO_MESSAGE", 0, secret)
  A.Events.Dispatch("CHAT_MSG_MONEY", secret)
  eq(#A.DB.Get().other, 0, "secret chat money records nothing")
  issecretvalue = realSecret

  -- Restriction: buffer, then one generic line for the unexplained difference.
  fresh()
  local R = A.OtherGold
  local money = 1000000
  local realGetMoney = GetMoney
  GetMoney = function() return money end
  A.Events.Dispatch("PLAYER_LOGIN")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
  eq(R.restricted, true, "restricted on")
  money = money + 5000
  A.Events.Dispatch("PLAYER_MONEY")
  A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 50 Silver")
  money = money - 1200
  A.Events.Dispatch("PLAYER_MONEY")
  eq(#A.DB.Get().other, 1, "the readable coin chat line is recorded as loot while restricted")
  eq(A.DB.Get().other[1].kind, "loot", "restricted chat coin: kind"); eq(A.DB.Get().other[1].amount, 5000, "restricted chat coin: amount")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  eq(R.restricted, false, "restricted off")
  local list = A.DB.Get().other
  eq(#list, 2, "the loot and one reconcile line"); eq(list[2] and list[2].kind, "other", "reconcile kind")
  eq(list[2] and list[2].amount, -1200, "reconcile amount: the change the loot does not hold")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  eq(#A.DB.Get().other, 2, "leaving twice adds nothing")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  eq(#A.DB.Get().other, 2, "no difference, no line")
  money = money + 100
  A.Events.Dispatch("PLAYER_MONEY") -- tracked normally again (no quest: no record)
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
  money = money + 7
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  eq(#A.DB.Get().other, 3, "second reconcile line"); eq(A.DB.Get().other[3].amount, 7, "second reconcile amount")

  -- FAL-288: with timers, the reconcile waits past the loot window and leaves out what other recorders added.
  do
    local queue, clock = {}, 5000
    local realTimer, realGetTime = C_Timer, GetTime
    C_Timer = { After = function(sec, fn) queue[#queue + 1] = { at = clock + sec, fn = fn } end }
    GetTime = function() return clock end
    local function advance(sec) -- run the timers due by then, in order
      clock = clock + sec
      local i = 1
      while i <= #queue do
        if queue[i].at <= clock then table.remove(queue, i).fn(); i = 1 else i = i + 1 end
      end
    end
    local function unexplained()
      local n, sum = 0, 0
      for _, r in ipairs(A.DB.Get().other) do
        if r.kind == "other" then n = n + 1; sum = sum + r.amount end
      end
      return n, sum
    end
    local slots = {}
    GetNumLootItems = function() return #slots end
    GetLootSlotType = function() return 2 end
    GetLootSlotInfo = function(i) return "icon", slots[i] end
    GetLootSlotLink = function() return nil end

    -- A coin from a loot slot during the restriction: recorded as loot once, not again as unexplained.
    R.loot.chat, R.loot.slots = {}, {} -- the tracker outlives fresh(): the chat lines of the earlier checks
    fresh(); money = 1000000
    A.Events.Dispatch("PLAYER_LOGIN")
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    slots = { "50 Silver" }
    A.Events.Dispatch("LOOT_OPENED")
    money = money + 5000
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    advance(1)
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(1) -- the slot flushes before the reconcile
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver") -- a coin after the end, before the reconcile
    money = money + 100
    advance(2)
    local loots = 0
    for _, r in ipairs(A.DB.Get().other) do if r.kind == "loot" then loots = loots + r.amount end end
    eq(loots, 5100, "restricted loot: slot and late chat line recorded as loot")
    eq((unexplained()), 0, "restricted loot: no unexplained line for coins already recorded")

    -- What nothing recorded is still one unexplained line.
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    money = money - 300
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(3)
    local n, sum = unexplained()
    eq(n, 1, "unrecorded change: one line"); eq(sum, -300, "unrecorded change: its amount")

    -- A readable coin chat line inside the restriction is the loot, booked once: the reconcile books only what is left.
    local function lootSum()
      local c, sum = 0, 0
      for _, r in ipairs(A.DB.Get().other) do if r.kind == "loot" then c = c + 1; sum = sum + r.amount end end
      return c, sum
    end
    local function restrictedFight(gains, chats)
      R.loot.chat, R.loot.slots = {}, {}
      fresh(); money = 1000000
      A.Events.Dispatch("PLAYER_LOGIN")
      A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
      for _, g in ipairs(gains) do money = money + g; A.Events.Dispatch("PLAYER_MONEY") end
      for _, c in ipairs(chats or {}) do A.Events.Dispatch("CHAT_MSG_MONEY", c) end
      A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    end
    restrictedFight({ 100 }, { "You loot 1 Silver" })
    advance(3)
    local lc, ls = lootSum()
    eq(lc, 1, "coin chat in the restriction: one loot record"); eq(ls, 100, "coin chat in the restriction: its amount")
    eq((unexplained()), 0, "coin chat in the restriction: the reconcile books nothing on top")
    -- a group share is the same
    restrictedFight({ 300 }, { "Your share of the loot is 3 Silver." })
    advance(3)
    lc, ls = lootSum()
    eq(lc, 1, "share in the restriction: one record"); eq(A.DB.Get().other[1].source, "group share", "share in the restriction: named")
    eq((unexplained()), 0, "share in the restriction: nothing unexplained")
    -- the coin and gold nothing explains: the loot and one line for the rest
    restrictedFight({ 3000, 100 }, { "You loot 1 Silver" })
    advance(3)
    lc, ls = lootSum()
    local n2, sum2 = unexplained()
    eq(ls, 100, "coin chat and other gold: the loot"); eq(n2, 1, "coin chat and other gold: one line"); eq(sum2, 3000, "coin chat and other gold: the rest")
    -- a secret chat line books nothing and is left to the reconcile
    do
      local realSecret = issecretvalue
      local hidden = {}
      issecretvalue = function(v) return v == hidden end
      restrictedFight({ 100 }, {})
      A.Events.Dispatch("CHAT_MSG_MONEY", hidden)
      advance(3)
      issecretvalue = realSecret
      lc = lootSum()
      n2, sum2 = unexplained()
      eq(lc, 0, "secret coin chat in the restriction: no loot"); eq(sum2, 100, "secret coin chat: the reconcile books the coin")
    end

    -- The coin chat line after the reconcile, the balance unchanged since: the line gives the coin up (loot booked once).
    restrictedFight({ 100 }, {})
    advance(2.1) -- the reconcile ran: one restricted line of 100
    eq(select(2, unexplained()), 100, "late chat: the reconcile booked the coin")
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver")
    eq(select(2, unexplained()), 100, "late chat: the line gives the coin up only once the balance stayed")
    advance(A.Other.UNATTRIBUTED_HOLD + 0.2)
    lc, ls = lootSum(); n2, sum2 = unexplained()
    eq(lc, 1, "late chat: one loot record"); eq(ls, 100, "late chat: the loot amount")
    eq(n2, 0, "late chat: the restricted line is gone"); eq(#A.DB.Get().other, 1, "late chat: nothing else left")
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver") -- a second coin the line no longer holds
    lc, ls = lootSum()
    eq(ls, 200, "late chat: a coin the line does not hold is booked as loot")
    -- a line bigger than the coin keeps the rest
    restrictedFight({ 3000, 100 }, {})
    advance(2.1)
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver")
    advance(A.Other.UNATTRIBUTED_HOLD + 0.2)
    lc, ls = lootSum(); n2, sum2 = unexplained()
    eq(ls, 100, "late chat: the loot"); eq(n2, 1, "late chat: the line stays"); eq(sum2, 3000, "late chat: the line holds the rest")
    -- two coins, two chat lines: the line shrinks by each
    restrictedFight({ 100, 100 }, {})
    advance(2.1)
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver"); A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver")
    advance(A.Other.UNATTRIBUTED_HOLD + 0.2)
    lc, ls = lootSum(); n2 = unexplained()
    eq(ls, 200, "two late coins: both loot"); eq(n2, 0, "two late coins: the line is gone")
    -- a new loot whose chat line comes before its PLAYER_MONEY (event order unverified): the line is kept
    restrictedFight({ 100 }, {})
    advance(2.1)
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver")
    money = money + 100
    A.Events.Dispatch("PLAYER_MONEY")
    advance(A.Other.UNATTRIBUTED_HOLD + 0.2)
    lc, ls = lootSum(); n2, sum2 = unexplained()
    eq(ls, 100, "chat before its gain: loot"); eq(sum2, 100, "chat before its gain: the line stays")
    eq(#A.DB.Get().other, 2, "chat before its gain: no Unattributed line")
    -- a coin bigger than the line is not in it
    restrictedFight({ 100 }, {})
    advance(2.1)
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 50 Silver")
    lc, ls = lootSum(); n2, sum2 = unexplained()
    eq(ls, 5000, "late big coin: booked as loot"); eq(sum2, 100, "late big coin: the line stays")
    -- the balance moved after the reconcile (a new coin): nothing is taken from the line
    restrictedFight({ 100 }, {})
    advance(2.1)
    money = money + 100
    A.Events.Dispatch("PLAYER_MONEY")
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver")
    lc, ls = lootSum(); n2, sum2 = unexplained()
    eq(ls, 100, "new coin after the reconcile: loot"); eq(sum2, 100, "new coin after the reconcile: the line stays")
    -- too late: the chat line comes after the window
    restrictedFight({ 100 }, {})
    advance(2.1)
    advance(A.Other.LOOT_WINDOW + 0.1)
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver")
    lc, ls = lootSum(); n2, sum2 = unexplained()
    eq(ls, 100, "chat after the window: loot"); eq(sum2, 100, "chat after the window: the line stays")
    -- a new restriction drops the claim on the old line
    restrictedFight({ 100 }, {})
    advance(2.1)
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 1 Silver")
    lc, ls = lootSum(); n2, sum2 = unexplained()
    eq(sum2, 100, "chat in a new restriction: the old line stays"); eq(ls, 100, "chat in a new restriction: its loot")
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(3)

    -- GetMoney reads 0 at a loading screen when the restriction ends: not booked; the real reading is.
    fresh()
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    local real = money - 2000
    money = 0
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(3)
    eq((unexplained()), 0, "0 reading: nothing booked yet")
    money = real
    advance(3)
    n, sum = unexplained()
    eq(n, 1, "0 reading: one line after the real reading"); eq(sum, -2000, "0 reading: the real change only")

    -- A 0 that never clears books nothing, and the next PLAYER_MONEY starts over.
    fresh()
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    real, money = money, 0
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(60)
    eq((unexplained()), 0, "lasting 0: nothing booked")
    money = real
    A.Events.Dispatch("PLAYER_MONEY")
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    money = money + 40
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(3)
    n, sum = unexplained()
    eq(n, 1, "after a lasting 0: tracked again"); eq(sum, 40, "after a lasting 0: from the new baseline")

    -- A 0 baseline (read at login) is read again when the restriction starts, never booked as income.
    fresh()
    real, money = money, 0
    A.Events.Dispatch("PLAYER_LOGIN")
    money = real
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    money = money + 25
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(3)
    n, sum = unexplained()
    eq(n, 1, "0 baseline: one line"); eq(sum, 25, "0 baseline: the change, not the balance")

    -- Two restriction types: the end of one while the other is on is no end.
    fresh()
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 4, 1)
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    eq(R.restricted, true, "another type still on: restricted")
    money = money + 9
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 4, 0)
    eq(R.restricted, false, "last type off: not restricted")
    advance(3)
    n, sum = unexplained()
    eq(n, 1, "two types: one line"); eq(sum, 9, "two types: the whole change")

    -- A restriction that starts again before the reconcile: one line once the last one ends.
    fresh()
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    money = money + 3
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(1)
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    money = money + 4
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    advance(1.5) -- the first end's timer is due here; a newer end cancelled it
    eq((unexplained()), 0, "restarted: the older timer books nothing")
    advance(1)
    n, sum = unexplained()
    eq(n, 1, "restarted: one line"); eq(sum, 7, "restarted: both changes")

    C_Timer, GetTime = realTimer, realGetTime
    GetNumLootItems, GetLootSlotType, GetLootSlotInfo, GetLootSlotLink = nil, nil, nil, nil
  end

  -- FAL-288 migration: the ± pairs a 0 reading left go; everything else stays.
  do
    local U = "Unexplained (restricted)"
    local list = {
      { kind = "other", source = U, char = "A", amount = -300000, t = 100 },
      { kind = "loot", source = "Loot", char = "A", amount = 300000, t = 101 },
      { kind = "other", source = U, char = "B", amount = 300000, t = 102 }, -- another character
      { kind = "other", source = U, char = "A", amount = 300000, t = 103 },
      { kind = "other", source = U, char = "A", amount = -700000, t = 200 }, -- no partner
      { kind = "other", source = U, char = "A", amount = 120, t = 300 },
      { kind = "other", source = U, char = "A", amount = -120, t = 301 }, -- gain then loss: real, kept
      { kind = "other", source = U, char = "A", amount = -50, t = 400 },
      { kind = "other", source = U, char = "A", amount = 50, t = 1100 }, -- more than 10 minutes later
      { kind = "other", source = "Manual", char = "A", amount = -7, t = 1200 },
      { kind = "other", source = "Manual", char = "A", amount = 7, t = 1201 }, -- manual entries stay
    }
    eq(A.DB.DropRestrictedPairs(list), 2, "one pair dropped")
    eq(#list, 9, "nine records left")
    eq(list[1].kind, "loot", "loot kept"); eq(list[2].char, "B", "other character's line kept")
    eq(list[3].amount, -700000, "unpaired line kept")
    eq(A.DB.DropRestrictedPairs(list), 0, "second run drops nothing")

    -- The second line came back with the change in between: both go, the change stays as one line.
    list = {
      { kind = "other", source = U, char = "C", amount = -200000, t = 2000 },
      { kind = "other", source = U, char = "C", amount = 200500, t = 2100 },
      { kind = "other", source = U, char = "D", amount = -200000, t = 2000 },
      { kind = "other", source = U, char = "D", amount = 260000, t = 2100 }, -- more than a tenth over: real
    }
    eq(A.DB.DropRestrictedPairs(list), 1, "near pair: one line goes")
    eq(#list, 3, "near pair: three left")
    eq(list[1].amount, 500, "near pair: the change stays"); eq(list[1].char, "C", "near pair: its character")
    eq(list[2].amount, -200000, "far pair kept (first)"); eq(list[3].amount, 260000, "far pair kept (second)")

    -- Through DB.Init: live and archived lines, a safety copy first, once per save (Remigrate does not rerun it).
    local function pair(t) return { { kind = "other", source = U, char = "A", amount = -100000, t = t },
      { kind = "other", source = U, char = "A", amount = 100000, t = t + 3 } } end
    fresh()
    local db = A.DB.Get()
    db.other = pair(1000)
    db.other[3] = { kind = "loot", source = "Loot", char = "A", amount = 40, t = 1010 }
    db.archive = { ["2026-01"] = { other = pair(900) } }
    db.restrictedFixed = nil
    A.DB.Init()
    db = A.DB.Get()
    eq(#db.other, 1, "Init: live pair gone"); eq(db.other[1] and db.other[1].kind, "loot", "Init: loot kept")
    eq(#db.archive["2026-01"].other, 0, "Init: archived pair gone")
    eq(db.restrictedFixed, true, "Init: marked as done")
    local safety = AHLEDGER_BAK and AHLEDGER_BAK.safety
    eq(safety and safety.reason, "before migration", "Init: safety copy first")
    eq(safety and safety.data and safety.data.other and #safety.data.other, 3, "Init: the copy holds the pair")
    local new = pair(5000)
    db.other[2], db.other[3] = new[1], new[2]
    A.DB.Remigrate(db)
    A.DB.Init()
    eq(#A.DB.Get().other, 3, "after Remigrate: lines the fixed recorder wrote stay")

    -- Restoring a backup from before the fix: its pairs go, and the copy taken before the restore stays the undo.
    AHLEDGER_BAK = AHLEDGER_BAK or {}
    AHLEDGER_BAK.prev = { t = 1, reason = "previous session", data = { version = 5, other = pair(7000) } }
    eq(A.DB.Restore("prev"), true, "restore: ran")
    eq(#A.DB.Get().other, 0, "restore: the backup's pair gone")
    eq(A.DB.Get().restrictedFixed, true, "restore: marked as done")
    eq(AHLEDGER_BAK.safety and AHLEDGER_BAK.safety.reason, "before restore", "restore: its copy kept")
    local undo = AHLEDGER_BAK.safety and AHLEDGER_BAK.safety.data
    eq(undo and undo.other and #undo.other, 3, "restore: the copy holds the data from before it")
    AHLEDGER_BAK.prev = { t = 1, reason = "previous session", data = { version = 5, restrictedFixed = true, other = pair(8000) } }
    A.DB.Restore("prev")
    eq(#A.DB.Get().other, 2, "restore of a backup from after the fix: its lines stay")
  end

  -- A secret restriction type is keyed as unknown, not used as a table key.
  do
    local secretType = setmetatable({}, { __tostring = function() error("secret") end })
    local realSecret = issecretvalue
    issecretvalue = function(v) return v == secretType end
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", secretType, 1)
    eq(A.OtherGold.restricted, true, "secret type: restricted")
    A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", secretType, 0)
    eq(A.OtherGold.restricted, false, "secret type: ends")
    issecretvalue = realSecret
  end
  GetMoney = realGetMoney

  -- ADDON_ACTION_FORBIDDEN and ADDON_ACTION_BLOCKED are logged for our addon only.
  A.Util.ResetDebugLog()
  A.Events.Dispatch("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "CastSpellByName()")
  A.Events.Dispatch("ADDON_ACTION_BLOCKED", "SomeOtherAddon", "CastSpellByName()")
  eq(#A.debugLog, 0, "other addon's refused action ignored")
  A.Events.Dispatch("ADDON_ACTION_FORBIDDEN", A.name, "UseContainerItem()")
  eq(#A.debugLog, 1, "own forbidden action logged")
  eq(A.debugLog[1]:find("UseContainerItem", 1, true) ~= nil, true, "log names the function")
  A.Events.Dispatch("ADDON_ACTION_BLOCKED", A.name, "UseContainerItem()")
  eq(#A.debugLog, 2, "own blocked action logged apart from the forbidden one")
  eq(A.debugLog[2]:find("ADDON_ACTION_BLOCKED: UseContainerItem", 1, true) ~= nil, true, "blocked log names event and function")
end
