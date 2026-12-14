-- Sold, won, undercut and valuable drop cards (FAL-297, FAL-377), shown by UI/AlertCard.lua. The sale chat line is a
-- secret value on Forever, but the AH's own notification (AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION: kind, item name,
-- auctionID) reads, at the AH or anywhere else. Sold and won come from it. Undercut comes only from searches the player
-- starts at the AH: an Undercut scan press (UndercutScan) or a finished Auctionator scan. A drop comes from the loot
-- Capture saves. Nothing here searches, posts, bids or cancels.
--
-- API
--   Enabled(s, kind)       kind "sold" | "won" | "undercut" | "drop": its card is on (settings.alertSold / alertWon /
--                          alertUndercut / alertDrop; default on). s = db.settings.
--   SoundOn(s)             settings.alertSound: a sound with each card (default on)
--   DropMin(s)             settings.alertDropMin: the least a drop is worth for its card (copper), one of DROP_MINS,
--                          else DROP_MIN
--   DropCard(rec, value)   -> card: the looted item and its count, "Worth 12g" (and the mob it came from)
--   OnLoot(rec)            a loot record as Capture saves it: its card when the drop is worth DropMin or more (the
--                          record's quantity at Farming.Pricer's unit value: the AH value after the cut, else vendor)
--   OnNotification(_, kind, name, auctionID)  the event handler; a link name reads as its plain name. A sale also
--                          keeps its notice (System.Note), so the sale record gets the real sale time
--   OnCommodityWon(_, name, qty) AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION: a won card for a commodity buy
--   SoldCard(db, char, name, auctionID)  -> card: the auction's quantity and money after the cut from the own-auction
--                          snapshot (db.owned) and its posting (the AH it went up at); a card without them has no money
--   WonCard(name, auctionID, count?) -> card, with what the bid or buyout cost when this session sent it (OnBid)
--   OnBid(auctionID, amount) the PlaceBid hook
--   UndercutCards(db, char, verdictFn) -> cards of the own auctions undercut at a price not alerted yet, at most
--                          MAX_UNDERCUT, the rest folded into one card, "N more auctions".
--                          verdictFn as PanelHints.Undercuts.
--   CheckUndercuts(verdictFn) show the cards UndercutCards finds (the UndercutScan.OnUpdate handler, no verdictFn)
--   ScanVerdict(scan, db, char) -> verdictFn from an Auctionator scan's rows (History.ScanRow): undercut when the
--                          item's lowest price is under your own lowest for it (the rows hold yours too); items with an
--                          item level or a suffix are left to the Undercut scan.
--   OnScanComplete(scan)   History.RegisterForScanComplete handler: CheckUndercuts(ScanVerdict(scan, ...))
--   Show(card)             set by UI/AlertCard.lua
--   Reset()                forget the alerted prices and bids (tests)
-- card = { kind, name, itemID?, link?, count?, detail, icon? (a texture instead of the item's) }
local A = AHLedger
local L = A.L
local U = A.Util
local AL = {}
A.Alerts = AL

AL.SOLD, AL.WON = 4, 2 -- Enum.AuctionHouseNotification.AuctionSold / AuctionWon, when the client has no Enum
AL.MAX_UNDERCUT = 3
AL.GAP = 2              -- seconds between two sounds
AL.MORE_ICON = "Interface\\Icons\\INV_Misc_Note_01" -- the card that folds the undercuts past MAX_UNDERCUT
AL.SOUNDS = { sold = { "LOOT_WINDOW_COIN_SOUND", 891 }, won = { "LOOT_WINDOW_COIN_SOUND", 891 },
  undercut = { "TELL_MESSAGE", 3081 }, drop = { "LOOT_WINDOW_COIN_SOUND", 891 } }
AL.DROP_MINS = { 10000, 50000, 100000, 250000, 500000, 1000000 } -- 1g to 100g
AL.DROP_MIN = 100000
local SOLD_STATUS = 1   -- Enum.AuctionStatus.Sold

local bids = {}         -- [auctionID] = copper sent with PlaceBid this session
local alerted = {}      -- [auctionID or itemID:unit] = the cheapest price an undercut card named
local lastSound

function AL.Enabled(s, kind)
  if s == nil then return false end
  if kind == "sold" then return s.alertSold ~= false end
  if kind == "won" then return s.alertWon ~= false end
  if kind == "undercut" then return s.alertUndercut ~= false end
  if kind == "drop" then return s.alertDrop ~= false end
  return false
end
function AL.DropMin(s)
  local v = s and s.alertDropMin
  for _, m in ipairs(AL.DROP_MINS) do if m == v then return v end end
  return AL.DROP_MIN
end
function AL.SoundOn(s) return s ~= nil and s.alertSound ~= false end

function AL.Reset() bids, alerted, lastSound = {}, {}, nil end

local function settings() return A.DB and A.DB.ready and A.DB.Get().settings or nil end

local function enumOf(name, fallback)
  local e = type(Enum) == "table" and Enum.AuctionHouseNotification
  local v = type(e) == "table" and e[name]
  return type(v) == "number" and v or fallback
end

local function ownedRow(db, char, id)
  local snap = db.owned and db.owned[char]
  for _, o in ipairs(type(snap) == "table" and type(snap.list) == "table" and snap.list or {}) do
    if o.auctionID == id then return o end
  end
end

local function postingOf(db, id)
  for _, p in pairs(db.postings or {}) do
    if p.auctionID == id then return p end
  end
end

function AL.SoldCard(db, char, name, auctionID)
  local o = auctionID and ownedRow(db, char, auctionID)
  local p = auctionID and postingOf(db, auctionID)
  local count = (o and o.qty) or (p and p.qty)
  local gross = o and o.buyout and o.buyout > 0 and o.buyout or (p and p.unit and count and p.unit * count) or nil
  local net = gross and A.Market.AfterCut(gross, p and p.ah)
  return { kind = "sold", name = name, itemID = (o and o.itemID) or (p and p.itemID), link = (o and o.link) or (p and p.link),
    count = count, detail = net and L["%s · mail in ~1h"]:format(U.Coins(net))
      or L["In your mailbox in about an hour"] }
end

function AL.WonCard(name, auctionID, count)
  local paid = auctionID and bids[auctionID]
  return { kind = "won", name = name, count = count,
    detail = paid and L["%s paid"]:format(U.Coins(paid)) or L["In your mailbox"] }
end

function AL.OnBid(auctionID, amount)
  if not (U.Readable(auctionID) and U.Readable(amount)) then return end
  if type(auctionID) == "number" and type(amount) == "number" and amount > 0 then bids[auctionID] = amount end
end

local function play(kind)
  if not AL.SoundOn(settings()) or type(PlaySound) ~= "function" then return end
  local t = (GetTime or time)()
  if lastSound and t - lastSound < AL.GAP then return end
  lastSound = t
  local snd = AL.SOUNDS[kind]
  local id = type(SOUNDKIT) == "table" and SOUNDKIT[snd[1]]
  if type(id) ~= "number" or id <= 0 then id = snd[2] end
  pcall(PlaySound, id, "Master")
end

local function show(card)
  if AL.Show then AL.Show(card) end
  play(card.kind)
end

-- The event's item name, plain: a link gives its name, as the sale chat line and the mail subject read.
local function plainName(name)
  name = U.ReadableString(name, "AH notification")
  if not name or name == "" then return nil end
  return U.NameFromLink(name) or name
end

function AL.OnNotification(_, kind, name, auctionID)
  if not (A.DB.ready and U.Readable(kind) and type(kind) == "number") then return end
  name = plainName(name)
  if not name then return end
  if not U.Readable(auctionID) or type(auctionID) ~= "number" then auctionID = nil end
  local s = settings()
  if kind == enumOf("AuctionSold", AL.SOLD) then
    if A.System then A.System.Note(name, "ah") end
    if AL.Enabled(s, "sold") then show(AL.SoldCard(A.DB.Get(), U.Char(), name, auctionID)) end
  elseif kind == enumOf("AuctionWon", AL.WON) then
    if AL.Enabled(s, "won") then show(AL.WonCard(name, auctionID)) end
  end
end

-- A commodity bought from the AH (AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION: name, quantity).
function AL.OnCommodityWon(_, name, qty)
  if not A.DB.ready then return end
  name = plainName(name)
  if not (name and AL.Enabled(settings(), "won")) then return end
  if not U.Readable(qty) or type(qty) ~= "number" then qty = nil end
  show(AL.WonCard(name, nil, qty))
end

-- The row's item name: from its link, else the client's cache, else "item:<id>".
local function itemName(r)
  local n = r.link and U.NameFromLink(r.link)
  if not n and type(GetItemInfo) == "function" and r.itemID then
    local ok, v = pcall(GetItemInfo, r.itemID)
    n = ok and U.ReadableString(v, "item name") or nil
  end
  return n or ("item:" .. tostring(r.itemID))
end

function AL.DropCard(rec, value)
  local mob = rec.source == "mob" and type(rec.sourceName) == "string" and rec.sourceName or nil
  return { kind = "drop", name = itemName(rec), itemID = rec.itemID,
    count = type(rec.qty) == "number" and rec.qty or nil,
    detail = mob and L["Worth %s · from %s"]:format(U.Coins(value), mob) or L["Worth %s"]:format(U.Coins(value)) }
end

-- A loot record the player got (Recorder/Capture.lua: a chat line confirms it): a card when it is worth DropMin or more.
-- Loot from an item (disenchant, prospect, mill, an opened box) is no drop.
function AL.OnLoot(rec)
  if not (A.DB.ready and type(rec) == "table" and type(rec.itemID) == "number") or rec.source == "item" then return end
  local s = settings()
  if not AL.Enabled(s, "drop") then return end
  local value = A.Farming.Pricer(A.DB.Get(), time())(rec.itemID, rec.vk) * (type(rec.qty) == "number" and rec.qty or 1)
  if value >= AL.DropMin(s) then show(AL.DropCard(rec, value)) end
end

function AL.UndercutCards(db, char, verdictFn)
  local cards, more = {}, 0
  local PH = A.PanelHints
  for _, r in ipairs(PH.Undercuts(db, char, time(), verdictFn)) do
    if r.status ~= "undercut" then break end -- undercut rows come first
    local cheapest = r.unit - r.under
    local key = r.auctionID or (tostring(r.itemID) .. ":" .. tostring(r.unit))
    if not alerted[key] or cheapest < alerted[key] then
      alerted[key] = cheapest
      if #cards < AL.MAX_UNDERCUT then
        cards[#cards + 1] = { kind = "undercut", name = itemName(r), itemID = r.itemID, link = r.link,
          detail = L["Someone lists it at %s, %s under yours"]:format(U.Coins(cheapest), U.Coins(r.under)) }
      else
        more = more + 1
      end
    end
  end
  if more > 0 then
    cards[#cards + 1] = { kind = "undercut", name = L["%s more postings"]:format(more), icon = AL.MORE_ICON }
  end
  return cards
end

function AL.CheckUndercuts(verdictFn)
  if not (A.DB.ready and AL.Enabled(settings(), "undercut")) then return end
  local cards = AL.UndercutCards(A.DB.Get(), U.Char(), verdictFn)
  for i, c in ipairs(cards) do
    if AL.Show then AL.Show(c) end
    if i == 1 then play("undercut") end
  end
end

function AL.ScanVerdict(scan, db, char)
  local H = A.History
  local snap = db.owned and db.owned[char]
  -- [itemID] = the lowest unit price of your own plain auctions of it. A scan row is the item's lowest price over
  -- every listing, yours too, and lumps item levels under one itemID: only items without levels or suffixes count.
  local mine = {}
  for _, o in ipairs(type(snap) == "table" and type(snap.list) == "table" and snap.list or {}) do
    if o.status ~= SOLD_STATUS and o.itemID and (o.ilvl or 0) == 0 and (o.suffix or 0) == 0 then
      local p = o.auctionID and postingOf(db, o.auctionID)
      local unit = p and p.unit or (o.buyout and o.buyout > 0 and math.floor(o.buyout / math.max(1, o.qty or 1))) or nil
      if unit and (not mine[o.itemID] or unit < mine[o.itemID]) then mine[o.itemID] = unit end
    end
  end
  local low = {}
  if next(mine) and H and H.ScanRow and type(scan) == "table" then
    for i = 1, scan.n or 0 do
      local id, _, p = H.ScanRow(scan, i)
      if id and p and mine[id] and (not low[id] or p < low[id]) then low[id] = p end
    end
  end
  local t = time()
  return function(r)
    if (r.ilvl or 0) ~= 0 or (r.suffix or 0) ~= 0 then return nil end
    local p, m = low[r.itemID], mine[r.itemID]
    if not (p and m and r.unit) or p >= m then return nil end -- the lowest is one of yours
    return { status = "undercut", under = r.unit - p, cheapest = p, t = t }
  end
end

function AL.OnScanComplete(scan)
  if A.DB.ready then AL.CheckUndercuts(AL.ScanVerdict(scan, A.DB.Get(), U.Char())) end
end

A.Events.Register("AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION", AL.OnNotification)
A.Events.Register("AUCTION_HOUSE_SHOW_COMMODITY_WON_NOTIFICATION", AL.OnCommodityWon)
A.UndercutScan.OnUpdate(function(kind)
  if kind == "progress" or kind == "stopped" then AL.CheckUndercuts() end
end)

A.OnReady(function()
  if C_AuctionHouse and hooksecurefunc then
    pcall(hooksecurefunc, C_AuctionHouse, "PlaceBid", function(id, amount) AL.OnBid(id, amount) end)
  end
  local H = A.History
  if H and H.RegisterForScanComplete then H.RegisterForScanComplete(AL.OnScanComplete) end
end)
