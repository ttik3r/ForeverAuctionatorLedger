-- "!pc <item>" in chat answers with the AH price from Auctionator's history (AHL-70).
-- Off unless settings.priceCheck is on. Pure parts: Parse, Allow, Plain, Format, IsSelf.
-- The hook (OnChat) reads the chat event args, rate-limits, looks the price up and sends the reply.
local A = AHLedger
local L = A.L
local PC = {}
A.PriceCheck = PC

PC.LIMIT_SENDER = 10 -- seconds between replies to one sender
PC.SENDER_MAX = 5    -- replies to one sender per PC.HOLD seconds; one more request holds that sender
PC.HOLD = 300        -- seconds a held sender gets no reply; each request while held starts it again
PC.LIMIT_ALL = 6     -- replies per window, all senders together
PC.WINDOW_ALL = 60   -- seconds
PC.DEFAULT_CHANNELS = { whisper = true, party = true, raid = true, guild = false }
PC.EVENT_CHANNEL = {
  CHAT_MSG_WHISPER = "whisper",
  CHAT_MSG_PARTY = "party", CHAT_MSG_PARTY_LEADER = "party",
  CHAT_MSG_RAID = "raid", CHAT_MSG_RAID_LEADER = "raid",
  CHAT_MSG_GUILD = "guild",
}
PC.SEND_TYPE = { whisper = "WHISPER", party = "PARTY", raid = "RAID", guild = "GUILD" }

function PC.Enabled(s) return s ~= nil and s.priceCheck == true end

function PC.ChannelOn(s, channel)
  local v = s and s.priceCheckChannels and s.priceCheckChannels[channel]
  if v == nil then return PC.DEFAULT_CHANNELS[channel] == true end
  return v == true
end

-- Turn one channel on or off. Only a choice that differs from PC.DEFAULT_CHANNELS is stored.
function PC.SetChannel(s, channel, on)
  on = on and true or false
  if on == (PC.DEFAULT_CHANNELS[channel] == true) then
    if s.priceCheckChannels then
      s.priceCheckChannels[channel] = nil
      if next(s.priceCheckChannels) == nil then s.priceCheckChannels = nil end
    end
    return
  end
  s.priceCheckChannels = s.priceCheckChannels or {}
  s.priceCheckChannels[channel] = on
end

-- "!pc [Item Link]" or "!pc Name" -> { itemID = n, link } | { name = text } | nil
function PC.Parse(text)
  if type(text) ~= "string" then return nil end
  local cmd, rest = text:match("^%s*(%S+)%s+(.-)%s*$")
  if not cmd or cmd:lower() ~= "!pc" or rest == "" then return nil end
  local id = rest:match("item:(%d+)")
  if id then return { itemID = tonumber(id), link = rest:match("|Hitem:.-|h.-|h") } end
  return { name = rest }
end

-- Rate limits. state = { last = { [sender] = t }, times = { t, ... } (times ascending),
-- sent = { [sender] = { t, ... } } (replies within PC.HOLD, ascending), held = { [sender] = t } }.
function PC.NewLimits() return { last = {}, times = {}, sent = {}, held = {} } end

-- Takes one reply slot for sender at now; false (drop) when a limit is hit. A sender who asks again after
-- PC.SENDER_MAX replies in PC.HOLD seconds is held: no reply until PC.HOLD seconds pass without a request from them.
function PC.Allow(state, sender, now)
  local held, sent = state.held, state.sent
  for name, t in pairs(held) do
    if now - t >= PC.HOLD then held[name] = nil end
  end
  if held[sender] then held[sender] = now; return false end
  local times = state.times
  while times[1] and now - times[1] >= PC.WINDOW_ALL do table.remove(times, 1) end
  if #times >= PC.LIMIT_ALL then return false end
  local last = state.last
  if last[sender] and now - last[sender] < PC.LIMIT_SENDER then return false end
  for name, t in pairs(last) do -- a sender whose window has passed is forgotten
    if now - t >= PC.LIMIT_SENDER then last[name] = nil end
  end
  for name, list in pairs(sent) do
    while list[1] and now - list[1] >= PC.HOLD do table.remove(list, 1) end
    if not list[1] then sent[name] = nil end
  end
  local mine = sent[sender]
  if mine and #mine >= PC.SENDER_MAX then held[sender], sent[sender] = now, nil; return false end
  if not mine then mine = {}; sent[sender] = mine end
  mine[#mine + 1] = now
  last[sender] = now
  times[#times + 1] = now
  return true
end

-- Plain text money: "1g 23s 45c", without the zero leading parts.
function PC.Plain(copper)
  copper = math.floor(tonumber(copper) or 0)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  if g > 0 then return string.format("%dg %ds %dc", g, s, c) end
  if s > 0 then return string.format("%ds %dc", s, c) end
  return string.format("%dc", c)
end

-- "[Item]: AH min 1g 23s 45c (Auctionator, 2h ago)" or "[Item]: no price data".
-- ageSec nil = scan age unknown.
function PC.Format(name, price, ageSec)
  local head = "[" .. (name or L["Item"]) .. "]: "
  if not price then return head .. L["no price data"] end
  local tail = ageSec and L["Auctionator, %s"]:format(A.Util.Ago(ageSec)) or "Auctionator"
  return head .. L["AH min %s (%s)"]:format(PC.Plain(price), tail)
end

-- me = "Name-Realm" (A.Util.Char()); a same-realm sender arrives as "Name" alone.
function PC.IsSelf(sender, me)
  if not (sender and me) then return false end
  if sender == me then return true end
  return sender == me:match("^(.+)%-[^-]*$")
end

-- Chat text or sender as a readable string, nil when secret or not a string.
local function readable(v)
  if type(v) ~= "string" then return nil end
  local ok, secret = pcall(function() return issecretvalue and issecretvalue(v) end)
  if not ok or secret then return nil end
  return v
end

local limits = PC.NewLimits()
function PC.ResetLimits() limits = PC.NewLimits() end

-- The price line for a parsed request: the item (by link id or by name in the client cache) and its
-- home price from Auctionator's history, with the scan age in seconds when it is known. The name is the
-- client's item name, never the requester's text (the reply is sent under the player's name).
local function lookup(req)
  local id = req.itemID or (A.Purchase and A.Purchase.IDForName and A.Purchase.IDForName(req.name))
  if not id then return nil, nil end
  local name = A.Market and A.Market.NameOf(id)
  -- a link prices its own version (a random-suffix version's price); a name, the item id's
  local price = A.History.HomePriceOf(id, req.link)
  local ageSec
  if price and not A.History.Neutral() then
    local days = A.History.AuctionAge(id)
    ageSec = days and days * 86400
  end
  return name, price, ageSec
end

-- Hook: one chat event. Everything the event carries is checked before use.
function PC.OnChat(event, text, sender)
  local channel = PC.EVENT_CHANNEL[event]
  if not channel or not (A.DB and A.DB.ready) then return end
  local s = A.DB.Get().settings
  if not PC.Enabled(s) or not PC.ChannelOn(s, channel) then return end
  text, sender = readable(text), readable(sender)
  if not text or not sender or PC.IsSelf(sender, A.Util.Char()) then return end
  local req = PC.Parse(text)
  if not req or not PC.Allow(limits, sender, time()) then return end
  local msg = PC.Format(lookup(req))
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if send then
    pcall(send, msg, PC.SEND_TYPE[channel], nil, channel == "whisper" and sender or nil)
  end
end

for event in pairs(PC.EVENT_CHANNEL) do
  A.Events.Register(event, PC.OnChat)
end
