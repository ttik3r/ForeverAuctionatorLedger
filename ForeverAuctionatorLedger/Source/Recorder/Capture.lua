-- Extra capture (unverified on Forever, so every call is guarded): loot items, play sessions, crafts, AH visits and the
-- own-auction snapshot. Pure logic lives in Ledger/Capture.lua. Nothing here may raise: A.Events pcalls handlers
-- and every Blizzard function goes through safe().
local A = AHLedger
local U = A.Util
local R = {}
A.CaptureRec = R

local function now() return GetTime and GetTime() or time() end

-- Drops pcall's status. Results pass straight through: a table of them would lose trailing values after a leading nil.
local function pass(ok, ...)
  if ok then return ... end
end

local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  return pass(pcall(fn, ...))
end

local function after(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end
end

local function db() return A.DB.ready and A.DB.Get() or nil end

-- ## Sessions -----------------------------------------------------------------------------------

local session, playedAsked, playedFrames, playedSince
local PLAYED_WINDOW = 15 -- seconds a reply to our request is accepted

local function zoneName() return safe(GetRealZoneText) end

local function touch() if session then A.Sessions.Touch(session, time()) end end

-- The chat frames print /played on TIME_PLAYED_MSG; our own request takes them off the event until it answers.
local function mute(on)
  if type(NUM_CHAT_WINDOWS) ~= "number" then return end
  for i = 1, NUM_CHAT_WINDOWS do
    local f = rawget(_G, "ChatFrame" .. i)
    if type(f) == "table" and f.RegisterEvent and f.UnregisterEvent then
      if on then
        if pcall(f.UnregisterEvent, f, "TIME_PLAYED_MSG") then playedFrames = playedFrames or {}; playedFrames[#playedFrames + 1] = f end
      end
    end
  end
  if not on and playedFrames then
    for _, f in ipairs(playedFrames) do pcall(f.RegisterEvent, f, "TIME_PLAYED_MSG") end
    playedFrames = nil
  end
end

-- One silent /played request per session, a few seconds after login.
local function requestPlayed()
  if playedAsked or not session or session.played or type(RequestTimePlayed) ~= "function" then return end
  playedAsked = true
  mute(true)
  after(15, function() mute(false) end) -- the answer never came
  playedSince = time()
  pcall(RequestTimePlayed)
end

local function onEnterWorld()
  local d = db()
  if not d then return end
  local zone = zoneName()
  if session and not session.stop then
    A.Sessions.AddZone(session, zone)
    touch()
    return
  end
  session = A.Sessions.Start(d, U.Char(), time(), zone)
  A.Data.Changed()
  after(8, requestPlayed)
end

local function onZone()
  if not (db() and session) then return end
  A.Sessions.AddZone(session, zoneName())
  touch()
end

local visit -- the open AH visit (Ledger/Capture.lua AHVisits)

local function onLogout()
  if db() and session then A.Sessions.Stop(session, time()) end
  if visit then A.AHVisits.Close(visit, time()); visit = nil end
end

-- Only the first reply after our own request counts; the player's own /played and other addons' requests say nothing about this session.
local function onTimePlayed(_, total, level)
  local since = playedSince
  playedSince = nil
  if since and session and not session.played and time() - since <= PLAYED_WINDOW then A.Sessions.SetPlayed(session, total, level) end
  if playedFrames then after(0.5, function() mute(false) end) end
end

-- ## Loot ---------------------------------------------------------------------------------------

local tracker = A.Loot.NewTracker()
R.tracker = tracker
local slots = {} -- [slot] = { itemID, qty, source, name }
local lastSource, lastName, lastSourceT, lastFishing
local lastCast -- { kind, t, name? }: the player's last gather cast (Loot.GatherCast), cleared by the loot window that uses it
local lastWinCast, windowOpen, lastCloseT -- the cast of the last scanned window, whether it is open, when it closed
local lastWinName -- the node the last scanned window's cast was aimed at (a herb or ore gather), for a rescan of that window
local sentNode -- { name, spell, t }: the target of the player's last cast (UNIT_SPELLCAST_SENT)

local NODE_CAST = 30 -- seconds a sent cast's target counts for the cast that succeeds (a gather takes a few seconds)

-- The target of a Herb Gathering or Mining cast is the node's name: the loot window of that gather has no other way to
-- name it (a node has no unit). Kept for every cast, with no spell lookups; onGatherCast takes it when the cast that
-- succeeds is a gather. Unverified on Forever.
local function onGatherSent(_, unit, target, _, spellID)
  if unit ~= "player" or type(spellID) ~= "number" or not U.Readable(spellID) then return end
  local name = U.ReadableString(target, "cast target")
  sentNode = name and name ~= "" and { name = name, spell = spellID, t = now() } or nil
end

-- Remembers a Herb Gathering, Mining, Skinning or Fishing cast of any rank; the next loot window within
-- Loot.GATHER_WINDOW seconds is that gather's. Runs apart from the crafting handlers below, whatever UI is open.
local function onGatherCast(_, unit, _, spellID)
  if unit ~= "player" or type(spellID) ~= "number" or not U.Readable(spellID) then return end
  local kind = A.Loot.GatherCast(spellID, U.SpellName)
  if not kind then return end
  local sent = sentNode
  sentNode = nil
  lastCast = { kind = kind, t = now(),
    name = (kind == "herb" or kind == "ore") and sent and sent.spell == spellID and now() - sent.t <= NODE_CAST and sent.name or nil }
end

-- A valuable drop's card (Alerts.OnLoot), for loot a chat line confirms the player got. An error there is logged and
-- never stops the recording: flushLoot records the rest of its batch.
local function cardLoot(rec)
  local ok, err = pcall(A.Alerts.OnLoot, rec)
  if not ok then A.LogError("OnLoot", err) end
end

-- confirmed: the player's chat line came with the loot (Loot.NewTracker), so it is a card's.
local function addLoot(rec, confirmed)
  local d = db()
  if not (d and rec) then return end
  rec.t, rec.char = time(), U.Char()
  d.loot = d.loot or {}
  table.insert(d.loot, rec)
  touch()
  A.Data.OtherChanged()
  if confirmed then cardLoot(rec) end
end

-- Readable, non-empty text from a client function (zone names), or nil.
local function textOf(fn, what)
  local v = U.ReadableString(safe(fn), what)
  if v and v ~= "" then return v end
end

-- Class and subclass ID of an item, nil when the client cannot say.
local function itemClass(id)
  local _, _, _, _, _, classID, subclassID = safe((C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant, id)
  if type(classID) == "number" and U.Readable(classID) and type(subclassID) == "number" and U.Readable(subclassID) then
    return classID, subclassID
  end
end

-- Gather kind of an item looted from a source of this kind (Loot.GatherKind).
local function gatherOf(id, kind, fishing, cast)
  local classID, subclassID = itemClass(id)
  return A.Loot.GatherKind({ fishing = fishing, cast = cast, source = kind, classID = classID, subclassID = subclassID })
end

-- The loot's version (History.VersionKey of its link): random-suffix gear's own key, nil for the rest.
local function versionOf(link)
  local H = A.History
  return H and H.VersionKey and H.VersionKey(link) or nil
end

-- Where the player stands: uiMapID and 0-1 map coordinates; nil when the client cannot say (an instance, a map with no
-- position) or answers with secret values.
local function playerPoint()
  local C = C_Map
  if not (C and C.GetBestMapForUnit and C.GetPlayerMapPosition) then return end
  local map = safe(C.GetBestMapForUnit, "player")
  if type(map) ~= "number" or not U.Readable(map) then return end
  local pos = safe(C.GetPlayerMapPosition, map, "player")
  if type(pos) ~= "table" or type(pos.GetXY) ~= "function" then return end
  local x, y = safe(pos.GetXY, pos)
  if type(x) == "number" and type(y) == "number" and U.Readable(x) and U.Readable(y) then return map, x, y end
end

-- A loot window of a gather or a kill remembers the spot for its place (Ledger/PlacePoints), out of instances.
local function notePlace(zone, subzone, inst)
  local d = db()
  if not (d and zone and not inst) then return end
  local map, x, y = playerPoint()
  if map then A.PlacePoints.Record(d, zone, subzone or "", map, x, y, time()) end
end

-- Item slots of the open loot window: id, quantity, the source GUID kind, and what the record carries besides
-- (zone and subzone read now, source GUID, gather kind, the link's version, the mob's level when it is the dead
-- target, whether the loot is in an instance).
local lootScanned -- item count of the window LOOT_READY scanned; LOOT_OPENED of the same window skips a repeat
local function scanLoot()
  local n = safe(GetNumLootItems)
  if type(n) ~= "number" then return end
  lootScanned = n
  slots = {}
  local itemType = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or 1
  local zone, subzone, fishing = textOf(GetRealZoneText, "loot zone"), textOf(GetSubZoneText, "loot subzone"), safe(IsFishingLoot) == true
  local inst = safe(IsInInstance) == true or nil
  -- The gather cast belongs to the first window that sees it (a rescan of the same window keeps it).
  local cast = A.Loot.RecentCast(lastCast, now())
  local castName = cast and lastCast.name or nil
  if cast then lastCast = nil elseif windowOpen then cast, castName = lastWinCast, lastWinName end
  windowOpen, lastWinCast, lastWinName = true, cast, castName
  local spot = false -- a slot of a gather or a kill: the window's place gets this spot
  for i = 1, n do
    local slotType = safe(GetLootSlotType, i)
    if slotType == nil or slotType == itemType then
      local link = U.ReadableString(safe(GetLootSlotLink, i), "loot link")
      local _, _, qty = safe(GetLootSlotInfo, i)
      local id = link and U.ItemIDFromLink(link)
      if id and U.Readable(qty) and type(qty) == "number" then
        local guid = U.ReadableString(safe(GetLootSourceInfo, i), "loot source")
        local name, level
        if safe(UnitExists, "target") and safe(UnitIsDead, "target") then
          name = U.ReadableString(safe(UnitName, "target"), "loot source name")
          if guid and U.ReadableString(safe(UnitGUID, "target"), "loot target") == guid then
            local lv = safe(UnitLevel, "target")
            if U.Readable(lv) and type(lv) == "number" and lv > 0 then level = lv end
          end
        end
        local kind = A.Loot.SourceKind(guid, name)
        local mob = kind == "mob"
        slots[i] = { itemID = id, qty = qty, source = kind, name = (mob and name) or (kind == "node" and castName) or nil,
          extra = { zone = zone, subzone = subzone, guid = guid, gather = gatherOf(id, kind, fishing, cast), vk = versionOf(link),
            level = mob and level or nil, inst = inst } }
        lastSource, lastName, lastSourceT, lastFishing, lastWinCast = kind, slots[i].name, now(), fishing, cast
        if mob or slots[i].extra.gather then spot = true end
      end
    end
  end
  if spot then notePlace(zone, subzone, inst) end
end

-- LOOT_READY and LOOT_OPENED both announce one window: the second one only scans when the window changed
-- (or the first never fired).
local function scanLootOpened()
  if lootScanned and safe(GetNumLootItems) == lootScanned then return end
  scanLoot()
end

-- Whether loot may go to another player: the player is in a party or a raid (home, or the instance group of a queue).
-- Unknown (no such function) counts as alone, as before.
local function inGroup()
  if safe(IsInGroup) == true then return true end
  local inst = rawget(_G, "LE_PARTY_CATEGORY_INSTANCE")
  return inst ~= nil and safe(IsInGroup, inst) == true
end

-- Alone, a cleared slot is the player's: recorded at once. In a group the window also clears slots another player won,
-- so the slot waits for the player's own "You receive loot" line (the tracker records it then, onChatLoot) and is
-- dropped when another player's line or the end of the window comes first.
local function onSlotCleared(_, slot)
  local s = slots[slot]
  if not s then return end
  slots[slot] = nil
  if not inGroup() then
    addLoot(tracker:Slot(s.itemID, s.qty, s.source, s.name, now(), s.extra))
    return
  end
  local rec = tracker:Hold(s.itemID, s.qty, s.source, s.name, now(), s.extra)
  if rec then addLoot(rec, true) end -- the player's line came first
end

local function flushLoot()
  for _, rec in ipairs(tracker:Flush(now())) do addLoot(rec, true) end
end

local function onChatLoot(_, msg)
  local id, qty, link = A.Loot.ParseChat(msg)
  if not id then
    local oid, oqty = A.Loot.ParseOther(msg)
    if oid then tracker:Other(oid, oqty, now()) end -- another player got it: a held slot of it is not the player's
    return
  end
  local fresh = lastSourceT and now() - lastSourceT < 30
  local src = fresh and lastSource or nil
  -- The gather kind only comes from the window this line belongs to: open now, or closed within Loot.WINDOW.
  local tied = fresh and (windowOpen or (lastCloseT and now() - lastCloseT <= A.Loot.WINDOW))
  -- no slot to read: the zone is the one at record time
  local rec, held = tracker:Chat(id, qty, src, fresh and lastName or nil, now(),
    { zone = textOf(GetRealZoneText, "loot zone"), subzone = textOf(GetSubZoneText, "loot subzone"),
      gather = gatherOf(id, tied and src or nil, tied and lastFishing or false, tied and lastWinCast or nil), vk = versionOf(link) })
  if held then addLoot(rec, true) elseif rec then cardLoot(rec) end -- else the slot this line confirms was recorded first
  after(A.Loot.WINDOW + 0.2, flushLoot)
end

-- ## Crafts -------------------------------------------------------------------------------------

local tradeSkillOpen = false
local before, pendingDiff
local castSpell, castRecipe -- the spell START looked up, and its recipe, for the SENT of the same cast

local function uiOpen()
  if tradeSkillOpen then return true end
  for _, name in ipairs({ "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }) do
    local f = rawget(_G, name)
    if type(f) == "table" and f.IsShown and safe(f.IsShown, f) then return true end
  end
  return false
end

-- { [itemID] = count } over the bags.
local function bagCounts()
  local out = {}
  local C = C_Container
  local last = (NUM_BAG_SLOTS or 4)
  for bag = 0, last do
    local n = safe(C and C.GetContainerNumSlots or GetContainerNumSlots, bag) or 0
    for slot = 1, n do
      local info = safe(C and C.GetContainerItemInfo, bag, slot)
      if type(info) == "table" and type(info.itemID) == "number" and type(info.stackCount) == "number" then
        out[info.itemID] = (out[info.itemID] or 0) + info.stackCount
      end
    end
  end
  return out
end

-- The recipe the spell casts: { o, q, r } from the cache or the profession API, nil when it is not a known recipe.
local function recipeOf(spellID)
  local d = db()
  local cached = d and d.recipes and d.recipes[spellID]
  if cached then return cached end
  local TS = C_TradeSkillUI
  if not (TS and TS.GetRecipeSchematic) then return nil end
  local schematic = safe(TS.GetRecipeSchematic, spellID, false)
  if type(schematic) ~= "table" then return nil end
  local basic = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1
  return A.Crafting.FromSchematic(schematic, nil, nil, basic)
end

local function isRecipe(spellID)
  local d = db()
  if d and d.recipes and d.recipes[spellID] then return true end
  local TS = C_TradeSkillUI
  return TS and TS.GetRecipeInfo and type(safe(TS.GetRecipeInfo, spellID)) == "table" or false
end

-- The craft record carries what its reagents cost at that moment (Crafts.CostAtCraft), so its profit never moves
-- with later prices.
local function addCraft(spellID, out, reagents)
  local d = db()
  local rec = A.Crafts.Record(U.Char(), spellID, out, reagents, time())
  if d and rec then
    rec.cost = A.Crafts.CostAtCraft(rec.reagents, d)
    A.Crafts.Add(d, rec); A.Data.Changed()
  end
  return rec
end

-- START carries (unit, guid, spellID), SENT (unit, target, guid, spellID). The bags are only read for a cast
-- whose recipe is not known: a known one is recorded from its reagents, so a snapshot would be thrown away.
local function snapshotFor(unit, spellID)
  if unit ~= "player" or not U.Readable(spellID) or type(spellID) ~= "number" or not uiOpen() then return end
  if not isRecipe(spellID) then before = nil; return end
  local r = spellID == castSpell and castRecipe or recipeOf(spellID)
  castSpell, castRecipe = spellID, r
  if r and type(r.o) == "number" and type(r.r) == "table" then before = nil else before = bagCounts() end
end

local function onCastStart(_, unit, _, spellID) snapshotFor(unit, spellID) end
local function onCastSent(_, unit, _, _, spellID) snapshotFor(unit, spellID) end

local function onCastSucceeded(_, unit, _, spellID)
  if unit ~= "player" or not db() or not U.Readable(spellID) or type(spellID) ~= "number" or not uiOpen() then return end
  if not isRecipe(spellID) then return end
  local r = recipeOf(spellID) -- fresh: a rescan may have replaced the recipe since START / SENT
  castSpell, castRecipe = nil, nil
  if r and type(r.o) == "number" and type(r.r) == "table" then
    addCraft(spellID, { r.o, r.q }, r.r)
    pendingDiff = nil
  elseif before then
    pendingDiff = { spellID = spellID, before = before, t = now() }
  end
  before = nil
end

local function onCastEnded(_, unit)
  if unit == "player" then castSpell, castRecipe = nil, nil end
end

local function onBagsSettled()
  local p = pendingDiff
  if not p then return end
  pendingDiff = nil
  if now() - p.t > 3 then return end
  local gained, spent = A.Crafts.DiffBags(p.before, bagCounts())
  if gained[1] and #spent > 0 then addCraft(p.spellID, gained[1], spent) end
end

-- ## Own auctions -------------------------------------------------------------------------------

local function onOwnedUpdated()
  local d = db()
  if not (d and C_AuctionHouse and C_AuctionHouse.GetOwnedAuctions) then return end
  local owned = safe(C_AuctionHouse.GetOwnedAuctions)
  if type(owned) == "table" then A.Owned.Store(d, U.Char(), owned, time()) end
end

-- ## AH visits ----------------------------------------------------------------------------------

local function onAHShow()
  local d = db()
  if not d or (visit and not visit.stop) then return end
  visit = A.AHVisits.Open(d, U.Char(), time(), U.House(), U.AH())
end

local function onAHClosed()
  if visit then A.AHVisits.Close(visit, time()); visit = nil end
end

-- ## Events -------------------------------------------------------------------------------------

A.Events.Register("PLAYER_ENTERING_WORLD", onEnterWorld)
A.Events.Register("ZONE_CHANGED_NEW_AREA", onZone)
A.Events.Register("PLAYER_LOGOUT", onLogout)
A.Events.Register("TIME_PLAYED_MSG", onTimePlayed)
A.Events.Register("LOOT_READY", scanLoot)
A.Events.Register("LOOT_OPENED", scanLootOpened)
A.Events.Register("LOOT_SLOT_CLEARED", onSlotCleared)
A.Events.Register("LOOT_CLOSED", function() slots, lootScanned, windowOpen, lastCloseT = {}, nil, false, now() end)
A.Events.Register("CHAT_MSG_LOOT", onChatLoot)
A.Events.Register("TRADE_SKILL_SHOW", function() tradeSkillOpen = true end)
A.Events.Register("TRADE_SKILL_CLOSE", function() tradeSkillOpen = false end)
A.Events.RegisterUnit("UNIT_SPELLCAST_START", "player", onCastStart)
A.Events.RegisterUnit("UNIT_SPELLCAST_SENT", "player", onCastSent)
A.Events.RegisterUnit("UNIT_SPELLCAST_SENT", "player", onGatherSent)
A.Events.RegisterUnit("UNIT_SPELLCAST_SUCCEEDED", "player", onCastSucceeded)
A.Events.RegisterUnit("UNIT_SPELLCAST_SUCCEEDED", "player", onGatherCast)
A.Events.RegisterUnit("UNIT_SPELLCAST_FAILED", "player", onCastEnded)
A.Events.RegisterUnit("UNIT_SPELLCAST_INTERRUPTED", "player", onCastEnded)
A.Events.Register("BAG_UPDATE_DELAYED", onBagsSettled)
A.Events.Register("OWNED_AUCTIONS_UPDATED", onOwnedUpdated)
A.Events.Register("AUCTION_HOUSE_SHOW", onAHShow)
A.Events.Register("AUCTION_HOUSE_CLOSED", onAHClosed)

A.OnReady(function()
  local d = db()
  if d then A.Loot.Prune(d, time()); A.AHVisits.CloseStale(d) end
end)

-- test hooks
function R.Reset() session, playedAsked, playedFrames, playedSince, slots, before, pendingDiff, tradeSkillOpen, visit, lootScanned, castSpell, castRecipe, lastCast, lastFishing, lastWinCast, windowOpen, lastCloseT, lastWinName, sentNode = nil, nil, nil, nil, {}, nil, nil, false, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, nil end
function R.Session() return session end
function R.Visit() return visit end
