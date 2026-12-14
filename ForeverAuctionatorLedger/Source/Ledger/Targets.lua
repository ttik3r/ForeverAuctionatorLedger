-- Targets (AHL-177): one "keep N of this item" store for craft stocks, dated target sets (raid prep) and the
-- Sniper's stock cap. Pure Lua apart from Refresh, which pushes the one shopping list "Ledger Targets" through the
-- adapter (Integration/AuctionatorHistory.lua).
--   AHLEDGER_DB.targets = {
--     cap   = n,  -- default keep of every item the Sniper buys that has no row of its own (nil = T.DEFAULT_CAP, 0 = off)
--     items = { [itemID] = { keep = N, set = setID, recipe = key, extra = crafts, extraT = t, t = t } },
--     sets  = { [setID] = { name = "Raid", day = "YYYY-MM-DD" } },
--   }
--   keep    units wanted on hand; nil = no target (the entry only holds extra crafts, see Ledger/CraftStock.lua)
--   set     the dated set the row belongs to; a set ends after its day and its rows stop counting until the
--           day is moved (they stay in the store)
--   recipe, extra, extraT   craft fields (Ledger/CraftStock.lua); t = last edit (an import merge keeps the newer row)
-- Have = units held by every character not ignored (bags, bank, mail) + units on open postings.
-- Short = keep - have. One row per item; its source says where the shortage goes:
--   craft       a row with no set whose item has a cached recipe: the reagents of the crafts, while the craft profits
--               (CraftStock.Compute); extra crafts always
--   keep        a row with no set and no recipe: the item itself
--   <set> · <d> a row in an active set: the item itself
--   sniper cap  every item on the snipe list with no row, while the cap is on: keep = the cap. Not pushed: the Sniper
--               buys up to it. The cap is the default keep of the Sniper's buys and recommendations (SniperKeep); a
--               row of any source overrides it for its item.
-- Everything pushed, merged by item, makes the Auctionator shopping list "Ledger Targets".
-- Ignoring an item does not change a target you set or remove a material another target needs.
local A = AHLedger
local L = A.L
local T = {}
A.Targets = T

T.LIST_NAME = "Ledger Targets"
T.OLD_LIST = "AHLedger Crafts" -- the craft stock list before AHL-177: deleted from Auctionator once it is seen
-- ("Ledger Raid prep" stays: it was made on request and may hold your own edits)
T.DEFAULT_CAP = 20
T.CAP_CHOICES = { 0, 5, 10, 20, 40, 80, 200 }
T.DEBOUNCE = 2 -- seconds after the last change before the list is brought up to date
T.state = { gen = 0, lastSig = nil, last = nil, oldGone = nil, waitName = nil }

-- Overridable in tests: after(sec, fn).
function T.after(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end
end

local function count(v)
  v = tonumber(v)
  if v and v == v and v >= 1 and v < 1e6 then return math.floor(v) end
end

-- db given: the change can move keep units, so the last bag pass regroups at once (SellAdvisor.HoldBack).
local function changed(db)
  if db and A.SellAdvisor and A.SellAdvisor.Regroup then A.SellAdvisor.Regroup(db) end
  if A.Data and A.Data.Changed then A.Data.Changed() end
end

function T.Store(db)
  local s = db.targets
  if type(s) ~= "table" then s = {}; db.targets = s end
  if type(s.items) ~= "table" then s.items = {} end
  if type(s.sets) ~= "table" then s.sets = {} end
  return s
end

function T.Items(db) return T.Store(db).items end

-- ## The Sniper's cap ------------------------------------------------------------------------------------------

function T.Cap(db)
  local v = T.Store(db).cap
  return (type(v) == "number" and v >= 0 and v <= 1e6) and math.floor(v) or T.DEFAULT_CAP
end

function T.SetCap(db, n)
  T.Store(db).cap = (type(n) == "number" and n >= 0) and math.floor(n) or nil
  changed()
end

-- ## Dated sets ------------------------------------------------------------------------------------------------

-- "9 Dec" for "2026-12-09".
function T.DayLabel(day)
  local y, m, d = tostring(day or ""):match("^(%d+)-(%d+)-(%d+)$")
  if not y then return "?" end
  return (date("%d %b", A.Phases.Midnight(tonumber(y), tonumber(m), tonumber(d))):gsub("^0", ""))
end

-- A set ends after its day: from the next local midnight on.
function T.Ended(set, now)
  return type(set) == "table" and type(set.day) == "string" and set.day < date("%Y-%m-%d", now or time())
end

function T.SetLabel(set) return (set.name or "?") .. " · " .. T.DayLabel(set.day) end

-- Sets oldest day first: { { id, name, day, label, ended } }.
function T.Sets(db, now)
  local out = {}
  for id, s in pairs(T.Store(db).sets) do
    if type(s) == "table" and type(s.day) == "string" then
      out[#out + 1] = { id = id, name = s.name, day = s.day, label = T.SetLabel(s), ended = T.Ended(s, now) }
    end
  end
  table.sort(out, function(a, b) if a.day ~= b.day then return a.day < b.day end return tostring(a.id) < tostring(b.id) end)
  return out
end

local function cleanName(name)
  name = tostring(name or ""):match("^%s*(.-)%s*$")
  if name == "" then return nil, L["a name is needed"] end
  return name
end

-- New set from a name and "YYYY-MM-DD". Returns its id, or nil and a reason.
function T.AddSet(db, name, dayText)
  local n, why = cleanName(name)
  if not n then return nil, why end
  local day, err = A.Phases.ParseDay(dayText)
  if not day then return nil, err end
  local sets, i = T.Store(db).sets, 1
  while sets["s" .. i] do i = i + 1 end
  sets["s" .. i] = { name = n, day = day }
  changed(db)
  return "s" .. i
end

-- Rename a set or move its day (either may be nil: kept). Returns true, or nil and a reason.
function T.EditSet(db, id, name, dayText)
  local set = T.Store(db).sets[id]
  if not set then return nil, L["no such set"] end
  local n, day, why = set.name, set.day, nil
  if name ~= nil then n, why = cleanName(name); if not n then return nil, why end end
  if dayText ~= nil then day, why = A.Phases.ParseDay(dayText); if not day then return nil, why end end
  set.name, set.day = n, day
  changed(db)
  return true
end

-- Delete a set and its rows. Returns the rows removed, or nil when there is no such set.
function T.RemoveSet(db, id)
  local s = T.Store(db)
  if not s.sets[id] then return nil end
  s.sets[id] = nil
  local n = 0
  for itemID, e in pairs(s.items) do
    if e.set == id then s.items[itemID] = nil; n = n + 1 end
  end
  changed(db)
  return n
end

-- Does a row count now? A row in a set counts until the set ends; a row whose set is gone counts as one without.
function T.Active(db, e, now)
  if type(e) ~= "table" or not e.keep then return false end
  local set = e.set and T.Store(db).sets[e.set]
  return not (set and T.Ended(set, now))
end

-- ## Rows ------------------------------------------------------------------------------------------------------

-- Set the keep of an item (keep >= 1) or clear it (nil, 0, false). opts: { set = setID (move the row into that set)
-- | false (out of its set), recipe = key to remember }. One row per item: a row keeps its set unless opts.set says
-- otherwise, but a row in an ended set is no target: without opts.set a keep moves it out of the set, and clearing
-- leaves the set's row as it is. Returns the row, or nil when it was cleared / nothing was stored.
function T.SetKeep(db, itemID, keep, opts)
  if type(itemID) ~= "number" then return nil end
  opts = opts or {}
  local list = T.Items(db)
  local n, e = count(keep), list[itemID]
  if not (n or e) then return nil end
  local set, out = opts.set, false
  if set == nil and e and e.set then
    local s = T.Store(db).sets[e.set]
    out = s ~= nil and T.Ended(s, time())
  end
  if out and not n then return nil end
  e = e or {}
  list[itemID] = e
  e.keep, e.t = n, time()
  if out then e.set = nil elseif set ~= nil then e.set = set or nil end
  if opts.recipe ~= nil then e.recipe = opts.recipe end
  if not e.keep and not e.extra then list[itemID] = nil end
  changed(db)
  return list[itemID]
end

-- Keep of an item's active row, or nil.
function T.Keep(db, itemID, now)
  local e = T.Items(db)[itemID]
  return T.Active(db, e, now) and e.keep or nil
end

-- What the Sniper may hold of an item: its row's keep, else the cap (nil when the cap is off).
function T.SniperKeep(db, itemID, now)
  local k = T.Keep(db, itemID, now)
  if k then return k end
  local cap = T.Cap(db)
  return cap > 0 and cap or nil
end

-- Units on hand per item (CraftStock.Holdings: bags, bank and mail of every character not ignored, plus open
-- postings), cached per data version, inventory stamp and hour (postings expire). Shared and read-only.
function T.Have(db, now)
  now = now or time()
  return A.Data.Memo(db, "targetsHave|" .. A.Inventory.Stamp() .. "|" .. math.floor(now / 3600), function()
    local inv, listed = A.CraftStock.Holdings(db, now)
    local out = {}
    for id, n in pairs(inv) do out[id] = n end
    for id, n in pairs(listed) do out[id] = (out[id] or 0) + n end
    return out
  end)
end

-- Units still short under an item's row (0 when stocked), or nil when the item has no active row.
function T.Room(db, itemID, now)
  local k = T.Keep(db, itemID, now)
  if not k then return nil end
  return math.max(0, k - (T.Have(db, now)[itemID] or 0))
end

-- Units of an item the bag sell advice holds back (AHL-211 follow-up): the manual and set rows only, never the
-- Sniper's cap. bagUnits of it are in this character's bags now; what the other places and characters hold
-- (Have less this character's recorded bags, which Have counts when it is not ignored) comes off the keep first.
-- Returns min(bagUnits, max(0, keep - elsewhere)), 0 without an active row.
function T.Held(db, itemID, bagUnits, now)
  local k = T.Keep(db, itemID, now)
  if not k then return 0 end
  local mine = db.inv and db.inv[A.Util.Char()]
  local own = mine and not A.Query.IsIgnored(A.Util.Char()) and (mine.bags or {})[itemID] or 0
  local elsewhere = math.max(0, (T.Have(db, now)[itemID] or 0) - own)
  return math.min(bagUnits, math.max(0, k - elsewhere))
end

-- Do you hold some of the item, and no more than its active row keeps (the tooltip's KEEP)? False without a row
-- and when you hold none (nothing to keep or sell).
function T.AtKeep(db, itemID, now)
  local k = T.Keep(db, itemID, now)
  local have = k and (T.Have(db, now)[itemID] or 0)
  return k ~= nil and have > 0 and have <= k
end

T.WHY_TEXT = { stocked = L["stocked"], sniper = L["the Sniper buys up to it"], ended = L["the set has ended"] }

-- Rows and the units to buy. setID: only that set's rows, ended or not (nil = every active row plus the sniper cap
-- rows). opts (tests): CraftStock.Compute's opts (marketOf, costOf, loop, nameOf, cut).
-- Returns { rows = { { itemID, name, keep, have, short, source, kind ("craft" | "keep" | "set" | "cap"), set, ended,
--   onList, why, craft (the CraftStock row) } } by name, buy = { { itemID, need } } by id }.
-- why: nil when on the list, else CraftStock's reason ("no price", "no profit", "reagents held", "stocked"),
-- "stocked", "sniper" or "ended".
local function compute(db, now, setID, opts)
  local R = { rows = {}, buy = {} }
  local s = T.Store(db)
  local nameOf = opts and opts.nameOf or A.Market.NameOf
  local have, need = T.Have(db, now), {}
  local function want(id, n) if n > 0 then need[id] = (need[id] or 0) + n end end
  local crafts = A.Modules.On("crafts")
  local cs = crafts and A.CraftStock.Compute(db, now, opts) or { rows = {}, reagents = {}, want = {} }
  local craftRow = {}
  for _, r in ipairs(cs.rows) do craftRow[r.itemID] = r end
  -- An item that is a reagent and has a row of its own is bought once for both: the crafts' units plus its keep,
  -- less what you hold (below); the other reagents come from CraftStock, held reagents already taken off.
  local own = {}
  for id, e in pairs(s.items) do
    local set = e.set and s.sets[e.set]
    local c = not set and craftRow[id]
    if e.keep and not (set and T.Ended(set, now)) and not (c and c.why ~= "no recipe") then own[id] = true end
  end
  for _, g in ipairs(cs.reagents) do if not own[g.itemID] then want(g.itemID, g.need) end end
  for id, e in pairs(s.items) do
    local set = e.set and s.sets[e.set]
    local ended = set and T.Ended(set, now) or false
    -- Crafts off: a recipe row is neither crafted nor bought as an item
    if e.keep and (setID == nil and not ended or setID ~= nil and e.set == setID) and (crafts or set or not e.recipe) then
      local h = have[id] or 0
      local r = { itemID = id, keep = e.keep, have = h, short = math.max(0, e.keep - h), set = set and e.set or nil, ended = ended }
      local c = not set and craftRow[id]
      if set then
        r.kind, r.source = "set", T.SetLabel(set)
      elseif c and c.why ~= "no recipe" then
        r.kind, r.source, r.craft = "craft", "craft", c
        r.onList, r.why = c.onList, c.why
      else
        r.kind, r.source = "keep", "keep"
      end
      if r.kind ~= "craft" then
        if ended then r.why = "ended"
        else
          local n = (cs.want[id] or 0) + e.keep - h
          if n > 0 then r.onList = true; want(id, n) else r.why = "stocked" end
        end
      end
      r.name = nameOf(id) or (c and c.name) or L["Item %s"]:format(id)
      R.rows[#R.rows + 1] = r
    end
  end
  local cap = T.Cap(db)
  if setID == nil and cap > 0 then
    local seen = {}
    for _, e in ipairs(db.sniper or {}) do
      local id = type(e) == "table" and e.itemID
      if type(id) == "number" and not seen[id] and not T.Active(db, s.items[id], now) then
        seen[id] = true
        local h = have[id] or 0
        R.rows[#R.rows + 1] = { itemID = id, name = nameOf(id) or L["Item %s"]:format(id), keep = cap, have = h,
          short = math.max(0, cap - h), kind = "cap", source = "sniper cap", why = "sniper" }
      end
    end
  end
  for id, n in pairs(need) do R.buy[#R.buy + 1] = { itemID = id, need = n } end
  table.sort(R.buy, function(a, b) return a.itemID < b.itemID end)
  table.sort(R.rows, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.itemID < b.itemID
  end)
  return R
end

-- Without opts the result is cached per data version, inventory stamp, hour (prices) and day (sets end).
-- Shared and read-only.
function T.Compute(db, now, setID, opts)
  now = now or time()
  if opts then return compute(db, now, setID, opts) end
  local key = "targets|" .. tostring(setID or "") .. "|" .. A.Inventory.Stamp() .. "|" .. math.floor(now / 3600)
    .. "|" .. date("%Y-%m-%d", now)
  return A.Data.Memo(db, key, function() return compute(db, now, setID) end)
end

-- The table's row of one item, or nil.
function T.Row(db, itemID, now)
  for _, r in ipairs(T.Compute(db, now).rows) do if r.itemID == itemID then return r end end
end

-- Short reason text for the views and the slash command.
function T.Status(r)
  if r.kind == "craft" then return A.CraftStock.Status(r.craft) end
  if r.onList then return L["yes"] end
  return T.WHY_TEXT[r.why] or L["no"]
end

-- ## The shopping list -----------------------------------------------------------------------------------------

local function signature(specs)
  local parts = {}
  for i, s in ipairs(specs) do parts[i] = s.searchString .. "\1" .. tostring(s.quantity) end
  table.sort(parts)
  return table.concat(parts, "\2")
end

-- The craft stock list before AHL-177 goes once Auctionator says it is gone or deleted it; an Auctionator that cannot
-- delete lists gets it emptied instead, and when that fails too the player is told once. Either way it is tried once
-- a session (a background push waits for the Auction House to close first).
local function dropOldList(background)
  local st, H = T.state, A.History
  if st.oldGone then return end
  local ok, err = H.DeleteShoppingList(T.OLD_LIST, { background = background })
  if err == H.WAIT_AH then return end
  if ok == nil then
    local n, why, stats = H.UpdateShoppingList(T.OLD_LIST, {}, { remove = true, background = background })
    if why == H.WAIT_AH then return end
    if not (n and stats.left == 0) then
      A.Print(L["The old \"%s\" Auctionator list could not be removed; delete it on Auctionator's Shopping tab."]:format(T.OLD_LIST))
    end
  end
  st.oldGone = true
end

-- Bring "Ledger Targets" up to date in place: what is short gets its count, the rest is removed. Skipped when
-- nothing changed since the last push (force pushes anyway). background: a push the player did not ask for, which
-- never creates the list while the AH is open (H.UpdateShoppingList opts.background); it returns nil, H.WAIT_AH
-- then and runs again when the AH closes. An item whose name the client has not loaded yet is left off and its name
-- requested; its arrival (GET_ITEM_INFO_RECEIVED, ITEM_DATA_LOAD_RESULT) schedules the push again (state.waitName).
-- Returns items, err, stats, skipped (names the client has not loaded yet).
function T.Refresh(force, background)
  if not (A.DB and A.DB.ready) then return nil, L["not ready"] end
  if not A.Modules.AnyOn("crafts", "sniper") then return nil, L["Crafts and Sniper are off"] end
  dropOldList(background)
  local db, st = A.DB.Get(), T.state
  if next(T.Items(db)) == nil and not force and (st.lastSig == nil or st.lastSig == "") then return 0 end
  local res = T.Compute(db, time())
  local nameOf = A.Market.NameOf
  local specs, skipped = A.Crafting.ShoppingSpecs(res.buy, nameOf)
  st.waitName = nil
  if skipped > 0 then
    st.waitName = {}
    for _, g in ipairs(res.buy) do
      if not nameOf(g.itemID) then A.Market.RequestName(g.itemID); st.waitName[g.itemID] = true end
    end
  end
  local sig = signature(specs)
  if not force and sig == st.lastSig then return #specs, nil, nil, skipped end
  local H = A.History
  if not H.CanCreateShoppingList() then return nil, L["Auctionator lists are not available"] end
  local n, err, stats = H.UpdateShoppingList(T.LIST_NAME, specs, { remove = true, background = background })
  if n then st.lastSig = sig end
  st.last = { t = time(), n = n, err = err, stats = stats, skipped = skipped }
  return n, err, stats, skipped
end

-- Debounced background refresh: one push T.DEBOUNCE seconds after the last trigger. Crafts and Sniper both off
-- (A.Modules): no push.
function T.Schedule()
  if not A.Modules.AnyOn("crafts", "sniper") then return end
  local st = T.state
  st.gen = st.gen + 1
  local g = st.gen
  T.after(T.DEBOUNCE, function() if g == st.gen then pcall(T.Refresh, false, true) end end)
end

-- A set's items get a watch group of the set's name (created on first use). An empty watchlist starts from the
-- default list. Returns how many items were added to the group.
function T.WatchSet(db, settings, id, now)
  local set = T.Store(db).sets[id]
  if not set then return 0 end
  local M, W = A.Market, A.Watch
  if #W.All(settings) == 0 then
    for _, k in ipairs(M.DefaultWatchlist(db, now, 10)) do W.Add(settings, k) end
  end
  local group = W.Find(settings, set.name) or W.Create(settings, set.name)
  local ids = {}
  for itemID, e in pairs(T.Items(db)) do if e.set == id then ids[#ids + 1] = itemID end end
  table.sort(ids)
  local added = 0
  for _, itemID in ipairs(ids) do
    if W.GroupOf(settings, tostring(itemID)) ~= group then
      W.Add(settings, tostring(itemID), group)
      added = added + 1
    end
  end
  return added
end

-- ## /fal keep [<item> <n|clear>] -------------------------------------------------------------------------------

local SOURCE_TEXT = { craft = L["craft"], keep = L["target"], cap = L["default target"] }
-- A row's source as shown ("craft", "keep", "sniper cap" are stored in English; a set's label is its own).
function T.SourceText(r) return SOURCE_TEXT[r.kind] or r.source end

local function describe(r)
  local bits = { L["%s: target %d, have %d, short %d, %s"]:format( r.name, r.keep, r.have, r.short, T.SourceText(r)) }
  local c = r.craft
  if c then
    local tag = c.source == "realised" and L[" realised"] or c.source == "sales" and L[" from sales, estimated"] or ""
    bits[#bits + 1] = c.profit and (A.Util.CoinsShort(c.profit) .. L["/craft"] .. tag) or L["profit unknown"]
  end
  bits[#bits + 1] = L["on the Auctionator list: %s"]:format(T.Status(r))
  return table.concat(bits, ", ")
end

function T.SlashKeep(arg)
  local db = A.DB.Get()
  local CS = A.CraftStock
  if (arg or "") == "" then
    local rows = T.Compute(db, time()).rows
    if #rows == 0 then return A.Print(L["no targets. /fal target <item> <n|clear>"]) end
    for _, r in ipairs(rows) do A.Print(describe(r)) end
    return
  end
  local id, n = CS.ParseCommand(db, arg)
  if not id then return A.Print(L["/fal target <item link, id or name> <units | clear>"]) end
  if n then
    T.SetKeep(db, id, n, { recipe = (CS.Recipe(db, id, (T.Items(db)[id] or {}).recipe)) })
    local r = T.Row(db, id, time())
    A.Print(r and describe(r) or L["target %s for item %s"]:format(n, id))
  else
    T.SetKeep(db, id, nil)
    A.Print(L["target cleared for %s"]:format(A.Market.NameOf(id) or L["item %s"]:format(id)))
  end
end

-- ## Triggers: record changes (sales, target edits), inventory snapshots, the AH closing (a waiting push), names ------
A.Data.Subscribe(function() if A.DB.ready then T.Schedule() end end)
for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "BANKFRAME_CLOSED", "MAIL_CLOSED", "AUCTION_HOUSE_CLOSED" }) do
  A.Events.Register(ev, function() if A.DB.ready then T.Schedule() end end)
end
-- a name the last push had to leave off has loaded: push again
local function nameLoaded(_, itemID)
  local wait = T.state.waitName
  if wait and wait[itemID] then
    wait[itemID] = nil
    if A.DB.ready then T.Schedule() end
  end
end
A.Events.Register("GET_ITEM_INFO_RECEIVED", nameLoaded)
A.Events.Register("ITEM_DATA_LOAD_RESULT", nameLoaded)
