-- Tests for AHL-70: the "!pc" chat price check (Ledger/PriceCheck.lua). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local PC = A.PriceCheck
  local ITEM = "|cff1eff00|Hitem:2770:0:0:0:0:0:0:0|h[Copper Ore]|h|r"

  -- Stubs: history answers for item 2770 (AuctionAge in days), name lookup, chat send captured
  local price, age, neutral = nil, nil, false
  local saveHist = { HomePrice = A.History.HomePrice, AuctionAge = A.History.AuctionAge, Neutral = A.History.Neutral }
  local saveIDForName = A.Purchase.IDForName
  A.History.HomePrice = function(id) if id == 2770 then return price end end
  A.History.AuctionAge = function(id) if id == 2770 then return age end end
  A.History.Neutral = function() return neutral end
  A.Purchase.IDForName = function(n) if n and n:lower() == "copper ore" then return 2770 end end
  local sent = {}
  local saveSend, saveC, saveItem, saveTime = SendChatMessage, C_ChatInfo, C_Item, time
  SendChatMessage = function(msg, kind, lang, target) sent[#sent + 1] = { msg = msg, kind = kind, target = target } end
  C_ChatInfo = nil
  C_Item = { GetItemNameByID = function(id) return id == 2770 and "Copper Ore" or nil end }
  -- a clock the test moves: the hook reads the global time()
  local clock = NOW
  time = function() return clock end
  local function reset()
    fresh(); sent = {}; PC.ResetLimits()
    A.DB.Get().settings.priceCheck = true
    price, age, neutral = nil, nil, false
  end
  local function chat(event, text, sender) A.Events.Dispatch(event, text, sender) end

  -- off by default
  fresh(); PC.ResetLimits()
  eq(A.DB.Get().settings.priceCheck, nil, "price check off by default")
  price, age = 12345, 3
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Buyer-Realm")
  eq(#sent, 0, "off by default sends nothing")

  -- parse: link and plain name
  eq(PC.Parse("!pc " .. ITEM).itemID, 2770, "link parses to item id")
  eq(PC.Parse("  !PC   Copper Ore  ").name, "Copper Ore", "plain name, case and spacing")
  eq(PC.Parse("!pc"), nil, "no argument is not a request")
  eq(PC.Parse("hello !pc Copper Ore"), nil, "only a leading !pc counts")
  eq(PC.Parse("!pcx Copper"), nil, "!pc must be a whole word")

  -- format and plain money
  eq(PC.Format("Copper Ore", 12345, 3 * 86400), "[Copper Ore]: AH min 1g 23s 45c (Auctionator, 3d ago)", "format with age")
  eq(PC.Format("Copper Ore", nil), "[Copper Ore]: no price data", "format without price")
  eq(PC.Plain(5), "5c", "plain copper only")
  eq(PC.Plain(10001), "1g 0s 1c", "plain gold keeps zero seconds")

  -- a whisper gets a reply to the sender, with the scan age
  reset(); price, age = 12345, 3
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Buyer-Realm")
  eq(#sent, 1, "whisper answered")
  eq(sent[1] and sent[1].msg, "[Copper Ore]: AH min 1g 23s 45c (Auctionator, 3d ago)", "reply text")
  eq(sent[1] and sent[1].kind, "WHISPER", "reply is a whisper")
  eq(sent[1] and sent[1].target, "Buyer-Realm", "whisper goes to the sender")

  -- plain name lookup through the client cache, no scan age known
  reset(); price = 500
  chat("CHAT_MSG_PARTY", "!pc copper ore", "Mate-Realm")
  eq(sent[1] and sent[1].msg, "[Copper Ore]: AH min 5s 0c (Auctionator)", "name lookup, no scan age")
  eq(sent[1] and sent[1].kind, "PARTY", "party reply goes to party")

  -- no price data, by link and by name
  reset()
  chat("CHAT_MSG_RAID", "!pc " .. ITEM, "Mate-Realm")
  eq(sent[1] and sent[1].msg, "[Copper Ore]: no price data", "no price data reply")
  reset()
  chat("CHAT_MSG_PARTY", "!pc Nothing Like This", "Mate-Realm")
  eq(sent[1] and sent[1].msg, "[Item]: no price data", "unknown name: no price data reply, without the asker's text")
  -- the reply goes out under the player's name: text that names no item is never repeated, in any channel
  reset()
  A.DB.Get().settings.priceCheckChannels = { guild = true }
  chat("CHAT_MSG_GUILD", "!pc buy cheap gold at example dot com", "Mate-Realm")
  eq(sent[1] and sent[1].msg, "[Item]: no price data", "free text is not echoed into guild chat")
  reset()
  chat("CHAT_MSG_RAID", "!pc |cff1eff00|Hitem:99999::::::::|h[say this in raid]|h|r", "Mate-Realm")
  eq(sent[1] and sent[1].msg, "[Item]: no price data", "a forged link's text is not echoed")

  -- blackwater open: the price is neutral, so the age line is left out
  reset(); price, age, neutral = 800, 3, true
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Buyer-Realm")
  eq(sent[1] and sent[1].msg, "[Copper Ore]: AH min 8s 0c (Auctionator)", "neutral price drops the age")

  -- per-sender limit: 10 s
  reset(); price = 500
  local t0 = NOW
  clock = t0
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Spam-Realm")
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Spam-Realm")
  eq(#sent, 1, "same sender twice in 10 s: second dropped")
  clock = t0 + 9
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Spam-Realm")
  eq(#sent, 1, "same sender at 9 s still dropped")
  clock = t0 + 10
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Spam-Realm")
  eq(#sent, 2, "same sender at 10 s answered")

  -- global limit: 6 per 60 s across senders, then silence until the window passes
  reset(); price = 500
  clock = t0
  for i = 1, 6 do chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "P" .. i .. "-Realm") end
  eq(#sent, 6, "six replies in a minute")
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "P7-Realm")
  eq(#sent, 6, "seventh in the minute dropped")
  clock = t0 + 59
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "P7-Realm")
  eq(#sent, 6, "still dropped at 59 s")
  clock = t0 + 60
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "P7-Realm")
  eq(#sent, 7, "answered once the minute has passed")

  -- one sender can't keep the replies going: after five in 5 minutes, asking again holds them until they stop
  -- asking for 5 minutes; everyone else is still answered
  reset(); price = 500
  clock = t0
  for i = 0, 4 do clock = t0 + i * 15; chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Flood-Realm") end
  eq(#sent, 5, "five replies to one sender, 15 s apart")
  clock = t0 + 75
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Flood-Realm")
  eq(#sent, 5, "the sixth request in 5 minutes holds the sender")
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Other-Realm")
  eq(#sent, 6, "another sender is still answered")
  clock = t0 + 75 + 299
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Flood-Realm")
  eq(#sent, 6, "still held just before 5 minutes; asking again starts the hold again")
  clock = t0 + 75 + 299 + 299
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Flood-Realm")
  eq(#sent, 6, "held while they keep asking")
  clock = t0 + 75 + 299 + 299 + 300
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Flood-Realm")
  eq(#sent, 7, "answered again after 5 minutes without a request")
  for i = 1, 4 do clock = clock + 10; chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Steady-Realm") end
  clock = clock + 300
  for i = 1, 5 do clock = clock + 10; chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "Steady-Realm") end
  eq(#sent, 16, "a sender who keeps under five replies in 5 minutes is never held")

  -- own messages are ignored (full name and bare name)
  reset(); price = 500
  local me = A.Util.Char()
  chat("CHAT_MSG_GUILD", "!pc " .. ITEM, me)
  eq(#sent, 0, "own message ignored")
  chat("CHAT_MSG_GUILD", "!pc " .. ITEM, me:match("^(.+)%-"))
  eq(#sent, 0, "own message from a bare name ignored")

  -- secret text or sender is ignored
  local saveSecret = issecretvalue
  issecretvalue = function(v) return v == "SECRET" end
  reset(); price = 500
  chat("CHAT_MSG_WHISPER", "SECRET", "Buyer-Realm")
  chat("CHAT_MSG_WHISPER", "!pc " .. ITEM, "SECRET")
  eq(#sent, 0, "secret text or sender ignored")
  issecretvalue = saveSecret

  -- guild is off by default and can be turned on per channel
  reset(); price = 500
  chat("CHAT_MSG_GUILD", "!pc " .. ITEM, "Mate-Realm")
  eq(#sent, 0, "guild off by default")
  A.DB.Get().settings.priceCheckChannels = { guild = true }
  chat("CHAT_MSG_GUILD", "!pc " .. ITEM, "Mate-Realm")
  eq(#sent, 1, "guild answered when enabled")
  eq(sent[1] and sent[1].kind, "GUILD", "guild reply goes to guild")

  -- the whole feature is off when the setting is off
  reset(); price = 500
  A.DB.Get().settings.priceCheck = nil
  chat("CHAT_MSG_PARTY", "!pc " .. ITEM, "Mate-Realm")
  eq(#sent, 0, "setting off sends nothing")

  -- restore stubs
  SendChatMessage, C_ChatInfo, C_Item, time = saveSend, saveC, saveItem, saveTime
  A.History.HomePrice, A.History.AuctionAge, A.History.Neutral = saveHist.HomePrice, saveHist.AuctionAge, saveHist.Neutral
  A.Purchase.IDForName = saveIDForName
  PC.ResetLimits()
end
