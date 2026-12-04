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
  eq(#A.DB.Get().other, 0, "nothing recorded while restricted")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  eq(R.restricted, false, "restricted off")
  local list = A.DB.Get().other
  eq(#list, 1, "one reconcile line"); eq(list[1] and list[1].kind, "other", "reconcile kind")
  eq(list[1] and list[1].amount, 3800, "reconcile amount")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  eq(#A.DB.Get().other, 1, "leaving twice adds nothing")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  eq(#A.DB.Get().other, 1, "no difference, no line")
  money = money + 100
  A.Events.Dispatch("PLAYER_MONEY") -- tracked normally again (no quest: no record)
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
  money = money + 7
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  eq(#A.DB.Get().other, 2, "second reconcile line"); eq(A.DB.Get().other[2].amount, 7, "second reconcile amount")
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
