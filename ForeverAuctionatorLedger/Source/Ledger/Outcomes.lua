-- Outcomes of your own buys (AHL-77): what happened to the lots Ledger/Flips matched, Sniper-tagged
-- (purchase records with a `snipe` field, Recorder/Purchase) or not. Groups: per item, per item
-- subclass ("c:s") and class ("c") from GetItemInfoInstant (StatsMore.ClassOf, resolved lazily and
-- cached), and the tagged lots per trust level of the hit they were bought from (the calibration).
-- Lots bought to disenchant (snipe.purpose = "de", a Disenchant-deal scan) or for a vendor (purpose = "vendor",
-- a vendor-deal scan) are never resold, so they count nowhere: neither in the item and class records nor in the calibration.
-- A group:
--   lots, bought      purchase records and their units
--   sold              units resold (matched to a later sale)
--   stuck, pending    units still held, bought more / less than STUCK_DAYS ago; pending units are
--                     too young to judge and stay out of the share. Units no longer held (crafted, vendored, mailed on)
--                     are neither: they stay in bought, and out of the share (the inventory decides; none recorded = all held)
--   share             sold / (sold + stuck); shrunk = the same with a Beta prior of PRIOR_LOTS
--                     pseudo-lots (of the group's mean lot size) at PRIOR_SHARE, so a small record
--                     stays near neutral
--   profit            realised net of the resold units (after the cut and their deposits lost)
--   deposits          deposits lost on relists while the lots were held (resold and still held)
--   losing            lots whose resold units made a loss
--   holdDays          median over the lots with a resale of their mean hold, in days
--   tagged lots only: tLots, tSoldLots, tSold, realised (net of the resold units), expected (the hit's
--                     profit per unit x units resold), tCost (their purchase cost), vs = realised /
--                     expected - 1 (nil unless expected is at least MIN_EXPECTED_SHARE of tCost: a
--                     near-zero expected profit makes the ratio meaningless),
--                     vsShrunk = vs x tSoldLots / (tSoldLots + PRIOR_LOTS)
-- Cached per Flips matching (it is rebuilt on the same invalidation) and hour. Pure Lua, no frames.
--
-- API
--   Build(lots, now, classOf, heldOf) -> { items, classes, levels, deals }      from plain Flips lots
--   Get(db, now, opts) -> the same, cached; opts.classOf = fn(itemID) -> classID, subClassID, opts.heldOf = fn(itemID) -> units held (tests)
--   Record(itemID, now, opts) -> group + { scope = "item"|"subclass"|"class", label } or nil
--   Calibration(db, now, opts) -> { deals = group, levels = { [level] = group + { top } }, order }
local A = AHLedger
local O = {}
A.Outcomes = O

O.STUCK_DAYS = 7     -- units held longer than this without a resale are stuck
O.PRIOR_LOTS = 3     -- pseudo-lots of the shrinkage prior
O.PRIOR_SHARE = 0.5  -- neutral resold share the prior pulls toward
O.MIN_LOTS = 3       -- lots an item needs before its own record is used instead of its class
O.LEVELS = { "high", "medium", "low", "unknown" } -- Trust levels, calibration order
O.TOP_ITEMS = 5      -- items per calibration bucket
O.MIN_EXPECTED_SHARE = 0.05 -- expected profit under this share of the resold units' cost gives no vs ratio

local DAY = 86400

local function median(list)
  local n = #list
  if n == 0 then return nil end
  table.sort(list)
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

local function newGroup(key, name)
  return { key = key, name = name, lots = 0, bought = 0, sold = 0, stuck = 0, pending = 0, profit = 0,
    deposits = 0, losing = 0, holds = {}, tLots = 0, tSoldLots = 0, tSold = 0, realised = 0, expected = 0, tCost = 0 }
end

-- held: the units of this lot still held (nil = every unsold unit counts, no inventory to tell otherwise).
local function addLot(g, lot, now, held)
  local sold = lot.sold or (lot.qty - lot.rem)
  g.lots, g.bought, g.sold = g.lots + 1, g.bought + lot.qty, g.sold + sold
  if lot.rem > 0 then
    local open = held or lot.rem
    if now - lot.t > O.STUCK_DAYS * DAY then g.stuck = g.stuck + open else g.pending = g.pending + open end
  end
  g.profit = g.profit + (lot.net or 0)
  g.deposits = g.deposits + (lot.depSold or 0) + (lot.dep or 0)
  if sold > 0 then
    g.holds[#g.holds + 1] = (lot.holdSum or 0) / sold
    if (lot.net or 0) < 0 then g.losing = g.losing + 1 end
  end
  local s = lot.rec and lot.rec.snipe
  if s then
    g.tLots = g.tLots + 1
    if sold > 0 and type(s.profit) == "number" then
      g.tSoldLots, g.tSold = g.tSoldLots + 1, g.tSold + sold
      g.realised, g.expected = g.realised + (lot.net or 0), g.expected + s.profit * sold
      g.tCost = g.tCost + (lot.unit or 0) * sold
    end
  end
end

local function finish(g)
  g.settled = g.sold + g.stuck
  g.share = g.settled > 0 and g.sold / g.settled or nil
  local k = O.PRIOR_LOTS * (g.lots > 0 and g.bought / g.lots or 1)
  g.shrunk = (g.sold + k * O.PRIOR_SHARE) / (g.settled + k)
  local h = median(g.holds)
  g.holdDays = h and h / DAY or nil
  g.holds = nil
  if g.expected > 0 and g.expected >= O.MIN_EXPECTED_SHARE * g.tCost then
    g.vs = g.realised / g.expected - 1
    g.vsShrunk = g.vs * g.tSoldLots / (g.tSoldLots + O.PRIOR_LOTS)
  end
  return g
end

local function get(t, key, name)
  local g = t[key]
  if not g then g = newGroup(key, name); t[key] = g end
  return g
end

local function levelOf(s)
  for _, lv in ipairs(O.LEVELS) do if s.level == lv then return lv end end
  return "unknown"
end

-- A lot bought from a Disenchant-deal or vendor-deal scan: disenchanted or sold to a vendor, not resold.
local function boughtForValue(lot)
  local s = lot.rec and lot.rec.snipe
  return type(s) == "table" and (s.purpose == "de" or s.purpose == "vendor")
end

-- Which units of the open lots are still held. Units bought and then used up (crafted, vendored, mailed on, destroyed)
-- were never resold, but they are not stuck stock either: only what is held can be stuck. The held units are taken
-- from the newest lots first (the oldest sell first). Returns { [lot] = units held of it }, or nil without heldOf.
local function heldLots(lots, heldOf)
  if not heldOf then return nil end
  local left, out = {}, {}
  for i = #lots, 1, -1 do
    local lot = lots[i]
    if lot.rem > 0 and not boughtForValue(lot) then
      local id = lot.itemID
      if not id then
        out[lot] = lot.rem -- no item id to look the stock up by
      else
        if left[id] == nil then left[id] = heldOf(id) or math.huge end -- nil: not known, nothing is capped
        local take = math.min(lot.rem, left[id])
        left[id] = left[id] - take
        out[lot] = take
      end
    end
  end
  return out
end

-- lots: Flips lots (Flips.Matched(db).lots); classOf(itemID) -> classID, subClassID or nil; heldOf(itemID) -> units held
-- now, or nil (a function returning nil, or no function: every unsold unit older than STUCK_DAYS is stuck).
function O.Build(lots, now, classOf, heldOf)
  local out = { items = {}, classes = {}, levels = {}, deals = newGroup("deals", "Deals") }
  local byLevel = {}
  for _, lv in ipairs(O.LEVELS) do out.levels[lv] = newGroup(lv, lv); byLevel[lv] = {} end
  local held = heldLots(lots or {}, heldOf)
  for _, lot in ipairs(lots or {}) do
    if not boughtForValue(lot) then
      local open = held and held[lot] or nil
      local it = get(out.items, lot.key, lot.itemName)
      addLot(it, lot, now, open)
      if lot.itemID and classOf then
        local c, sc = classOf(lot.itemID)
        if c then
          addLot(get(out.classes, tostring(c)), lot, now, open)
          if sc then addLot(get(out.classes, c .. ":" .. sc), lot, now, open) end
        end
      end
      local s = lot.rec and lot.rec.snipe
      if type(s) == "table" then
        local lv = levelOf(s)
        addLot(out.levels[lv], lot, now, open)
        addLot(out.deals, lot, now, open)
        addLot(get(byLevel[lv], lot.key, lot.itemName), lot, now, open)
      end
    end
  end
  for _, g in pairs(out.items) do finish(g) end
  for _, g in pairs(out.classes) do finish(g) end
  finish(out.deals)
  for _, lv in ipairs(O.LEVELS) do
    local top = {}
    for _, g in pairs(byLevel[lv]) do top[#top + 1] = finish(g) end
    table.sort(top, function(a, b)
      if a.lots ~= b.lots then return a.lots > b.lots end
      if a.bought ~= b.bought then return a.bought > b.bought end
      return tostring(a.key) < tostring(b.key)
    end)
    for i = #top, O.TOP_ITEMS + 1, -1 do top[i] = nil end
    out.levels[lv] = finish(out.levels[lv])
    out.levels[lv].top = top
  end
  return out
end

local function defaultClassOf(itemID)
  local SM = A.StatsMore
  if SM and SM.ClassOf then return SM.ClassOf(itemID) end
  return nil
end

-- The units held now, from the inventory the addon recorded (SniperPicks.Held: bags, bank, mail and open auctions of every
-- character). Without any inventory record there is nothing to tell what is gone: no cap (nil).
local heldDB, heldNow
local function defaultHeldOf(itemID)
  return A.SniperPicks.Held(itemID, heldDB, heldNow)
end

-- Valid while Flips.Matched returns the same result (a new one per data version) for the hour. The held units are read when
-- the lots are built and not again at a bag change: looting must not rebuild every lot, and "still held" is a judgement
-- over days (STUCK_DAYS), so the hour is fine enough.
local cache

function O.Get(db, now, opts)
  db = db or A.DB.Get()
  now = now or time()
  local classOf = opts and opts.classOf or defaultClassOf
  local heldOf = opts and opts.heldOf
  if not heldOf and A.SniperPicks and db.inv and next(db.inv) ~= nil then heldOf = defaultHeldOf end
  local R = A.Flips.Matched(db)
  local hour = math.floor(now / 3600)
  if cache and cache.R == R and cache.hour == hour and cache.classOf == classOf and cache.heldOf == heldOf then return cache.out end
  heldDB, heldNow = db, now
  local out = O.Build(R.lots, now, classOf, heldOf)
  cache = { R = R, hour = hour, classOf = classOf, heldOf = heldOf, out = out }
  return out
end

local function className(c, sc)
  local SM = A.StatsMore
  if not (SM and SM.ClassName) then return nil end
  return sc and SM.SubClassName(c, sc) or SM.ClassName(c)
end

-- Your record for an item: its own when it has MIN_LOTS lots, else its subclass, else its class (each
-- needing MIN_LOTS), else whichever of those has any lot, item first. nil when nothing was ever bought.
function O.Record(itemID, now, opts)
  if not itemID then return nil end
  local out = O.Get(opts and opts.db, now, opts)
  local item = out.items[itemID]
  local c, sc = (opts and opts.classOf or defaultClassOf)(itemID)
  local sub = c and sc and out.classes[c .. ":" .. sc] or nil
  local cls = c and out.classes[tostring(c)] or nil
  local pick, scope
  for _, e in ipairs({ { item, "item" }, { sub, "subclass" }, { cls, "class" } }) do
    if e[1] and e[1].lots >= O.MIN_LOTS then pick, scope = e[1], e[2]; break end
  end
  if not pick then
    for _, e in ipairs({ { item, "item" }, { sub, "subclass" }, { cls, "class" } }) do
      if e[1] and e[1].lots > 0 then pick, scope = e[1], e[2]; break end
    end
  end
  if not pick then return nil end
  local r = {}
  for k, v in pairs(pick) do r[k] = v end
  r.scope = scope
  if scope == "subclass" then r.label = className(c, sc)
  elseif scope == "class" then r.label = className(c) end
  return r
end

-- The Sniper deals you bought (tagged lots) per trust level of the hit: is the score working?
function O.Calibration(db, now, opts)
  local out = O.Get(db, now, opts)
  return { deals = out.deals, levels = out.levels, order = O.LEVELS }
end
