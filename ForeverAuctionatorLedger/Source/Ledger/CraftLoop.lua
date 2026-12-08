-- Craft profit loop: what you crafted, what sold and what is still held, with the realised profit and the
-- profit per hour of crafting. Pure Lua (offline tests), O(records): one pass over crafts, one over sales.
--   made     units crafted in the range (db.crafts, qty summed)
--   sold     units of that item sold (db.sales) at or after the item's first craft in the range
--   held     units still owned: bags, bank and mail of every character, plus units listed on the AH (now)
--   cost     copper per unit: the cost recorded on each craft when it was made (`cost` = total copper of its
--            reagents, Crafts.CostAtCraft); crafts recorded without one take the average cost of those crafts with
--            their reagents at today's market (opts.priceFn), and the item is marked `estimated`;
--            nil = unknown (no profit)
--   profit   net per sold unit (gross - cut) x units - cost x units, over min(sold, made) units so stock that
--            was not crafted never counts; realised when every craft carries its cost, else estimated
--   Sessions a character's craft times grouped while the gap to the previous craft is under 10 minutes;
--            a session lasts last - first + 1 minute. Profit per hour = realised profit / hours in sessions.
--            An item's hours are each session's duration shared by that item's share of the session's crafts.
local A = AHLedger
local U = A.Util
local Q = A.Query
local CL = {}
A.CraftLoop = CL

CL.GAP = 600      -- seconds: crafts closer than this share a session
CL.PAD = 60       -- seconds added to a session (last - first + PAD)

local function num(v) return type(v) == "number" and v == v and v or nil end

-- Sessions of one character's crafts. recs: records of one char sorted by t.
-- Returns list of { char, first, last, duration, crafts, items = { [itemID] = craft count } }.
local function sessionsOf(recs, gap)
  local out, cur = {}, nil
  for _, c in ipairs(recs) do
    if cur and c.t - cur.last < gap then
      cur.last = c.t
    else
      cur = { char = c.char, first = c.t, last = c.t, crafts = 0, items = {} }
      out[#out + 1] = cur
    end
    cur.crafts = cur.crafts + 1
    cur.items[c.itemID] = (cur.items[c.itemID] or 0) + 1
    cur.last = c.t
  end
  for _, s in ipairs(out) do s.duration = s.last - s.first + CL.PAD end
  return out
end

-- Units held per item (all characters, bags + bank + mail + listed on the AH).
local function heldMap(db, now)
  local held = {}
  for char, inv in pairs(db.inv or {}) do
    if not Q.IsIgnored(char) then
      for _, loc in ipairs(A.Inventory.LOCS) do
        for id, n in pairs(inv[loc] or {}) do held[id] = (held[id] or 0) + n end
      end
    end
  end
  for char, m in pairs(A.Inventory.ListedByChar(db, now)) do
    if not Q.IsIgnored(char) then
      for id, n in pairs(m) do held[id] = (held[id] or 0) + n end
    end
  end
  return held
end

-- db: ledger DB. range / char / now / extra as for Query.Filter (extra filters sales only).
-- opts.priceFn: reagent price source for crafts without a recorded cost (default Sessions.DefaultPrice);
-- opts.gap: session gap in seconds.
-- Returns { items = { { itemID, made, sold, held, cost, estimated, net, profit, hours, perHour } best profit first },
--   byID, made, sold, held, profit, estimated (any item's profit estimated), sessions, hours, perHour }.
function CL.Compute(db, range, char, now, extra, opts)
  opts = type(opts) == "table" and opts or {}
  now = num(now) or time()
  local gap = num(opts.gap) or CL.GAP
  local R = { items = {}, byID = {}, made = 0, sold = 0, held = 0, profit = 0, sessions = {}, hours = 0 }
  if type(db) ~= "table" then return R end
  local crafts = Q.Filter(db.crafts, range, char, now)
  if #crafts == 0 then return R end

  -- Crafts: units, first time and recorded cost per item; per-character lists for the sessions.
  local by, perChar, priceFn = R.byID, {}, opts.priceFn
  for _, c in ipairs(crafts) do
    local id, qty = c.itemID, num(c.qty)
    if type(id) == "number" and qty and qty > 0 and num(c.t) then
      local it = by[id]
      if not it then
        it = { itemID = id, made = 0, sold = 0, soldAll = 0, gross = 0, cut = 0, first = c.t, recUnits = 0, recCost = 0,
          mktUnits = 0, mktCost = 0 }
        by[id] = it
        R.items[#R.items + 1] = it
      end
      it.made = it.made + qty
      if c.t < it.first then it.first = c.t end
      if num(c.cost) then
        it.recUnits = it.recUnits + qty; it.recCost = it.recCost + c.cost
      else
        local m = A.Crafts.CostAtCraft(c.reagents, nil, priceFn) -- no db: reagents at today's price only
        if m then it.mktUnits = it.mktUnits + qty; it.mktCost = it.mktCost + m end
      end
      local list = perChar[c.char or ""]
      if not list then list = {}; perChar[c.char or ""] = list end
      list[#list + 1] = c
    end
  end

  -- Sales of those items from the item's first craft on.
  for _, s in ipairs(Q.Filter(A.Archive.View(db, nil).sales, range, char, now, extra)) do
    local it = by[s.itemID or U.ItemIDFromLink(s.link)]
    if it and (s.t or 0) >= it.first then
      it.soldAll = it.soldAll + (s.qty or 0)
      it.gross = it.gross + (s.gross or 0)
      it.cut = it.cut + (s.cut or 0)
    end
  end

  local held = heldMap(db, now)
  for _, it in ipairs(R.items) do
    it.sold = it.soldAll
    it.held = held[it.itemID] or 0
    -- Cost per unit: recorded craft costs, the rest at the average market cost of the unrecorded crafts.
    local rest = it.made - it.recUnits
    local fallback = it.mktUnits > 0 and it.mktCost / it.mktUnits or nil
    if rest <= 0 then
      it.cost = it.recCost / it.made
    elseif fallback then
      it.cost = (it.recCost + fallback * rest) / it.made
      it.estimated = true
    end
    if it.sold > 0 then it.net = it.gross - it.cut end
    if it.cost and it.net then
      local units = math.min(it.sold, it.made)
      it.profit = math.floor(it.net / it.sold * units - it.cost * units + 0.5)
      R.profit = R.profit + it.profit
      if it.estimated then R.estimated = true end
    end
    R.made, R.sold, R.held = R.made + it.made, R.sold + it.sold, R.held + it.held
  end

  -- Sessions: per character, in time order.
  local chars = {}
  for k in pairs(perChar) do chars[#chars + 1] = k end
  table.sort(chars)
  local seconds = 0
  for _, k in ipairs(chars) do
    local list = perChar[k]
    table.sort(list, function(a, b) return a.t < b.t end)
    for _, s in ipairs(sessionsOf(list, gap)) do
      R.sessions[#R.sessions + 1] = s
      seconds = seconds + s.duration
      for id, n in pairs(s.items) do
        local it = by[id]
        it.seconds = (it.seconds or 0) + s.duration * n / s.crafts
      end
    end
  end
  R.hours = seconds / 3600
  if R.hours > 0 and #R.items > 0 then R.perHour = math.floor(R.profit / R.hours + 0.5) end
  for _, it in ipairs(R.items) do
    it.hours = (it.seconds or 0) / 3600
    if it.profit and it.hours > 0 then it.perHour = math.floor(it.profit / it.hours + 0.5) end
  end
  table.sort(R.items, function(a, b)
    local x, y = a.profit, b.profit
    if x ~= y then
      if x == nil then return false elseif y == nil then return true end
      return x > y
    end
    if a.made ~= b.made then return a.made > b.made end
    return a.itemID < b.itemID
  end)
  return R
end

-- Units of itemID you craft per hour of crafting, from your own craft sessions (all time): units made / session hours.
-- nil without a craft of it on record.
function CL.UnitsPerHour(db, itemID, now)
  local it = CL.Compute(db, "all", nil, now).byID[itemID]
  if it and it.hours > 0 and it.made > 0 then return it.made / it.hours end
  return nil
end

-- "Made 40 · sold 31 · 12g/h" for the profession window; nil when the item has no craft.
function CL.Hint(item)
  if type(item) ~= "table" then return nil end
  local s = "Made " .. item.made .. " · sold " .. item.sold
  if item.perHour then s = s .. " · " .. U.CoinsShort(item.perHour) .. "/h" end
  return s
end
