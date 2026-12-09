-- Bag price per slot (AHL-217): what a bag costs a slot, and the cheapest bag a slot on the AH right now, for the
-- item tooltip. Pure Lua; Auctionator is read through A.History and A.Market.
--
-- Slot counts come from the tooltip text ("16 Slot Bag": the client's CONTAINER_SLOTS, else a "<n> Slot" match;
-- secret lines are skipped), the bags you wear (C_Container) and, for a bag you never hovered,
-- C_TooltipInfo.GetItemByID when the client has it. They are saved account-wide in AHLEDGER_DB.bagSlots[itemID] = n
-- (a bag never changes its size). Only container items (item class 1) have slots.
--
-- API
--   ParseSlots(data)         slots read from tooltip data ({ lines = { { leftText } } } or an array of strings), or nil.
--   Slots(db, itemID)        the saved count, or nil.   Learn(db, itemID, n)  save one.
--   Seen(db, itemID, data)   a hovered item: learns its count from the tooltip data when it is a bag (and the bags you
--                            wear, at most every 10 s); returns the count or nil.
--   PerSlot(price, slots)    copper a slot, rounded.
--   Pick(keys, c)            the cheapest bag per slot of every price key, by subclass: { [subclass] = { itemID, price,
--                            slots, perSlot } }. c: classOf(id) -> classID, subClassID; slotsOf(id); priceOf(key);
--                            ageOf(id); maxAge (days, 0 = any). Only container items with a known count, a price and
--                            a price no older than maxAge count; a general bag (subclass 0) competes with general bags,
--                            a specialty bag with its own subclass.
--   Cheapest(subclass)       the last finished pass's row for the subclass, and true while a pass is running. The pass
--                            walks every Auctionator price key in the background, B.FRAME_MS of profiler time a frame;
--                            it starts here, is memoised on Auctionator's data stamp and never walks in the caller.
--   ForItem(itemID, slots)   { itemID, slots, price, perSlot, best } for a bag, nil for any other item.
--   Subscribe(fn)            fn() after every finished pass.
local A = AHLedger
local B = {}
A.BagSlots = B

B.CLASS = 1                      -- Enum.ItemClass.Container
B.MAX_SLOTS = 40
B.TTL = 60                       -- seconds before a pass may start again for the same data
B.FRAME_MS = 6                   -- profiler ms per frame a pass may take
B.EQUIPPED_EVERY = 10            -- seconds between reads of the bags you wear
B.INFO_TRIES = 3                 -- C_TooltipInfo answers with lines per bag and session
B.INFO_EMPTY = 20                -- C_TooltipInfo answers without lines (cold cache, nil, an error) per bag and session
B.MAX_FAILS = 3                  -- failed passes in a row with the same context before none starts (as DEDeals)

local function readable(v) return not issecretvalue or not issecretvalue(v) end

local function sane(n)
  return type(n) == "number" and readable(n) and n >= 1 and n <= B.MAX_SLOTS and n == math.floor(n)
end

-- ## Reading a count ----------------------------------------------------------------------

-- Lua pattern of a format string with %d and %s: "%d Slot %s" -> "(%d+) Slot .+"
local function patternOf(fmt)
  local p = fmt:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0")
  p = p:gsub("%%%d*%$?d", "(%%d+)"):gsub("%%%d*%$?s", ".+")
  return p
end

local FALLBACK = "(%d+)%s+[Ss]lot"

function B.ParseSlots(data)
  local lines = type(data) == "table" and (data.lines or data) or nil
  if type(lines) ~= "table" then return nil end
  local pats = {}
  if type(CONTAINER_SLOTS) == "string" and CONTAINER_SLOTS:find("%%%d*%$?d") then pats[1] = patternOf(CONTAINER_SLOTS) end
  pats[#pats + 1] = FALLBACK
  for _, l in ipairs(lines) do
    local t = type(l) == "table" and l.leftText or l
    if type(t) == "string" and readable(t) then
      for _, p in ipairs(pats) do
        local n = tonumber(t:match(p))
        if sane(n) then return n end
      end
    end
  end
  return nil
end

function B.PerSlot(price, slots)
  if not (type(price) == "number" and price > 0 and sane(slots)) then return nil end
  return math.floor(price / slots + 0.5)
end

-- ## Saved counts -------------------------------------------------------------------------

B.version = 0 -- bumped when a hover or a worn bag teaches a count: a finished pass is then out of date

function B.Slots(db, itemID)
  local t = db and db.bagSlots
  local n = type(t) == "table" and itemID and t[itemID] or nil
  return sane(n) and n or nil
end

local function learn(db, itemID, n, quiet)
  if not (type(db) == "table" and type(db.bagSlots) == "table" and type(itemID) == "number" and sane(n)) then return end
  if db.bagSlots[itemID] == n then return end
  db.bagSlots[itemID] = n
  if not quiet then B.version = B.version + 1 end
end

function B.Learn(db, itemID, n) learn(db, itemID, n, false) end

-- The bags you wear: slot count of each from C_Container, the item id from the inventory slot it sits in.
function B.LearnEquipped(db)
  local C = C_Container
  if not (type(C) == "table" and type(C.GetContainerNumSlots) == "function" and type(C.ContainerIDToInventoryID) == "function"
    and type(GetInventoryItemID) == "function") then return end
  for bag = 1, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4 do
    local ok, n, inv = pcall(function() return C.GetContainerNumSlots(bag), C.ContainerIDToInventoryID(bag) end)
    if ok and sane(n) and type(inv) == "number" and readable(inv) then
      local ok2, id = pcall(GetInventoryItemID, "player", inv)
      if ok2 and type(id) == "number" and readable(id) then learn(db, id, n, false) end
    end
  end
end

-- The count of a bag never hovered: the client's tooltip data for the item id, when it has that call.
local tries, empties = {}, {}
local function fromInfo(db, itemID, quiet)
  local f = C_TooltipInfo and C_TooltipInfo.GetItemByID
  if type(f) ~= "function" or (tries[itemID] or 0) >= B.INFO_TRIES or (empties[itemID] or 0) >= B.INFO_EMPTY then return nil end
  local ok, data = pcall(f, itemID)
  -- a cold item cache answers without lines: not a try (the bag is asked again later), but capped separately
  if not (ok and type(data) == "table" and type(data.lines) == "table" and #data.lines > 0) then
    empties[itemID] = (empties[itemID] or 0) + 1
    return nil
  end
  tries[itemID] = (tries[itemID] or 0) + 1
  local n = B.ParseSlots(data)
  if n then learn(db, itemID, n, quiet) end
  return n
end

-- classID, subClassID of an item without a cache (a pass asks for every price key).
local function classOf(itemID)
  local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if type(f) ~= "function" then return nil end
  local ok, _, _, _, _, _, class, sub = pcall(f, itemID)
  if ok and type(class) == "number" then return class, sub end
  return nil
end

local lastEquipped
function B.Seen(db, itemID, data)
  if not (db and itemID) then return nil end
  local now = time()
  if not lastEquipped or now - lastEquipped >= B.EQUIPPED_EVERY then lastEquipped = now; B.LearnEquipped(db) end
  local class = A.StatsMore.ClassOf(itemID)
  if class ~= B.CLASS then return nil end
  local n = B.ParseSlots(data)
  if n then learn(db, itemID, n, false) end
  return n or B.Slots(db, itemID)
end

-- ## The cheapest bag ---------------------------------------------------------------------

local function better(row, cur)
  if not cur then return true end
  if row.perSlot ~= cur.perSlot then return row.perSlot < cur.perSlot end
  if row.slots ~= cur.slots then return row.slots > cur.slots end
  return row.itemID < cur.itemID
end

-- One key into best.
local function consider(key, c, best)
  if type(key) ~= "string" then return end
  local id = tonumber(key:match("^(%d+)$"))
  if not id then return end
  local class, sub = c.classOf(id)
  if class ~= B.CLASS then return end
  local slots = c.slotsOf(id)
  if not slots then return end
  local price = c.priceOf(key)
  local per = B.PerSlot(price, slots)
  if not per then return end
  if (c.maxAge or 0) > 0 then
    local age = c.ageOf(id)
    if age and age > c.maxAge then return end -- the price is old (unknown age is not a reason to skip, as in the Sniper)
  end
  sub = sub or 0
  local row = { itemID = id, price = price, slots = slots, perSlot = per }
  if better(row, best[sub]) then best[sub] = row end
end

function B.Pick(keys, c)
  local best = {}
  if type(keys) == "function" then for k in keys do consider(k, c, best) end
  elseif type(keys) == "table" then for _, k in ipairs(keys) do consider(k, c, best) end end
  return best
end

local function context(db)
  return { classOf = classOf, slotsOf = function(id) return B.Slots(db, id) or fromInfo(db, id, true) end,
    priceOf = A.Market.CurrentPrice, ageOf = A.History.AuctionAge, maxAge = A.Sniper.MaxAgeDays() }
end

-- result: the last finished pass { hard, soft, t, best }. walk: the running one.
local result, walk, fails
local listeners = {}

function B.Subscribe(fn) listeners[#listeners + 1] = fn end

function B.ResetCache() result, walk, fails = nil, nil, nil end

local function notify()
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok and A.UI and A.UI.LogOnce then A.UI.LogOnce("bagslots-sub", "a bag slots handler failed: " .. tostring(err)) end
  end
end

-- What a pass is for: the save, the auction house and the max age. A walk or result of another one is not shown.
local function hardKey(db)
  return table.concat({ tostring(db), A.Util.AH() or "faction", A.Sniper.MaxAgeDays() }, ":")
end

-- One frame of pass w: keys until B.FRAME_MS of profiler time has gone, the rest next frame. Without a profiler
-- clock or timers (tests) it runs to the end at once. The last key publishes w and tells the subscribers next frame.
local function advance(w, from)
  if walk ~= w then return end -- replaced or reset
  if not (A.Modules.On("tooltip") and A.DB.ready) then walk = nil; return end
  if hardKey(A.DB.Get()) ~= w.hard then walk = nil; return end -- the context changed while it ran: its prices are not ours
  local clock = C_Timer and debugprofilestop
  local stop = clock and (from or clock()) + B.FRAME_MS
  local keys, c, best, n = w.keys, w.c, w.best, #w.keys
  local ok, err = pcall(function()
    while w.i < n do
      w.i = w.i + 1
      consider(keys[w.i], c, best)
      if stop and clock() >= stop then break end
    end
  end)
  if not ok then -- a failing slice ends the pass; the next call starts a new one, B.MAX_FAILS times in a row per context
    walk = nil
    if not (fails and fails.hard == w.hard) then fails = { hard = w.hard, n = 0 } end
    fails.n = fails.n + 1
    if A.UI and A.UI.LogOnce then A.UI.LogOnce("bagslots-pass", "the bag price pass failed: " .. tostring(err)) end
    return
  end
  local i = w.i
  if i < n then C_Timer.After(0, function() advance(w) end); return end
  walk, fails, w.keys, w.c = nil, nil, nil, nil
  result = w
  if C_Timer then C_Timer.After(0, notify) else notify() end
end

-- The key list is copied up front (Auctionator may add keys while the pass runs).
local function start(hard, soft, c, now)
  local from = debugprofilestop and debugprofilestop()
  local keys = {}
  for k in A.History.Keys() do keys[#keys + 1] = k end
  walk = { hard = hard, soft = soft, t = now, c = c, keys = keys, i = 0, best = {} }
  advance(walk, from)
end

function B.Cheapest(subclass)
  if not (A.Modules.On("tooltip") and A.DB.ready) then return nil, false end
  local db, now = A.DB.Get(), time()
  local stamp, follows = A.History.Stamp()
  local hard = hardKey(db)
  local soft = table.concat({ stamp, B.version, math.floor(now / 3600) }, ":")
  local r = result
  if not (r and r.hard == hard and (now - r.t < B.TTL or r.soft == soft and follows)) then
    local given = fails and fails.hard == hard and fails.n >= B.MAX_FAILS
    if not given and not (walk and walk.hard == hard) then start(hard, soft, context(db), now) end
    r = result and result.hard == hard and result or nil -- the last pass of this context until the new one is done
  end
  return r and r.best[subclass or 0] or nil, walk ~= nil
end

function B.ForItem(itemID, slots)
  local db = A.DB.Get()
  local class, sub = A.StatsMore.ClassOf(itemID)
  if class ~= B.CLASS then return nil end
  slots = slots or B.Slots(db, itemID) or fromInfo(db, itemID, false)
  if not slots then return nil end
  local price = A.Market.CurrentPrice(tostring(itemID))
  local best = B.Cheapest(sub)
  return { itemID = itemID, slots = slots, price = price, perSlot = B.PerSlot(price, slots), best = best }
end

-- The bags you wear are learned at login and whenever one is swapped.
local function learnWorn()
  if A.DB.ready then B.LearnEquipped(A.DB.Get()) end
end
A.Events.Register("PLAYER_ENTERING_WORLD", learnWorn)
A.Events.Register("PLAYER_EQUIPMENT_CHANGED", learnWorn)
A.OnReady(learnWorn)
