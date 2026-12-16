-- Bag badges (FAL-563): a short code in a corner of each bag and bank item button, the way the Bags page sells the item:
-- AH (post it on the AH; BW while the Blackwater AH is open, the AH the verdict is priced at then), DE (disenchant),
-- V (vendor) or K (keep: a kept item, a profession tool, an item Polestar says is needed, or every unit held back for
-- Targets or a SkillUp route). What the Bags page leaves out gets none: ignored and openable items, quest items a quest
-- uses, and items no way pays for. Off by default (settings.bagBadges: Settings > Chat & alerts > Bags, /fal badges),
-- and only with the Bags module on; settings.bagBadgeCorner is the corner on the game's bags (Baganator puts it where
-- its own corner settings say). Integration/BagButtons.lua draws them.
-- A verdict is worked out when a button asks for it, per item (its link, and whether that copy is bound), BB.BATCH
-- items a frame, and kept until the bags change (BAG_UPDATE_DELAYED), prices or records change (an Auctionator scan,
-- Data.Changed), the AH opens or closes, an item the client had not loaded arrives, or a module or the setting
-- changes. Until the new verdicts are in, the buttons keep the previous ones. No OnUpdate.
-- BB.Badge and BB.ActionOf are pure (tested offline).
local A = AHLedger
local L = A.L
local BB = {}
A.BagBadges = BB

BB.BATCH = 4 -- items priced per frame (pricing reads the item's records)
BB.CORNERS = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }
BB.DEFAULT_CORNER = "TOPLEFT" -- the stack count sits bottom right
BB.CORNER_LABEL = { TOPLEFT = L["Top left"], TOPRIGHT = L["Top right"], BOTTOMLEFT = L["Bottom left"],
  BOTTOMRIGHT = L["Bottom right"] }

-- The badge of each way, in the Bags page's colours (SellAdvisor.COLOR). The codes stay as they are in every language,
-- like the game's own short labels on an icon; the Settings line under the switch says what each means.
BB.BADGE = {
  ah = { text = "AH", r = 1, g = 0.82, b = 0 },
  blackwater = { text = "BW", r = 1, g = 0.5, b = 0.25 },
  vendor = { text = "V", r = 0.82, g = 0.82, b = 0.82 },
  de = { text = "DE", r = 0.64, g = 0.21, b = 0.93 },
  keep = { text = "K", r = 0.5, g = 0.75, b = 1 },
}

local function readable(v) return not issecretvalue or not issecretvalue(v) end

-- settings.bagBadges with its default (off); s = db.settings.
function BB.Enabled(s) return s ~= nil and s.bagBadges == true end

-- settings.bagBadgeCorner when it is one of BB.CORNERS, else BB.DEFAULT_CORNER.
function BB.Corner(s)
  local c = s and s.bagBadgeCorner
  return BB.CORNER_LABEL[c] and c or BB.DEFAULT_CORNER
end

-- Badges show now: the saved data is loaded, the Bags module is on and so is the setting.
function BB.On()
  return A.DB.ready and A.Modules.On("bags") and BB.Enabled(A.DB.Get().settings) or false
end

-- The badge { text, r, g, b } of a way ("ah" | "vendor" | "de" | "keep") at an AH (U.AH: "blackwater" makes AH read BW),
-- or nil for anything else.
function BB.Badge(action, ah)
  if action == "ah" and ah == "blackwater" then return BB.BADGE.blackwater end
  return action and BB.BADGE[action] or nil
end

-- The way the Bags page sells an item, from what is known of it: nil (no badge: ignored, skipped by SellAdvisor.Plan, or
-- no way pays), "keep" (kept, a tool or a Polestar item, or held back whole: held >= units) or the verdict's way.
-- o = { ignored, skip, kept, units, held, verdict (Verdict.Compute's) }.
function BB.ActionOf(o)
  if o.ignored or o.skip then return nil end
  if o.kept then return "keep" end
  local held = o.held or 0
  if held > 0 and held >= (o.units or 1) then return "keep" end
  return o.verdict and o.verdict.best or nil
end

-- Units of the item in the bags (the hold-back is counted over them, as the Bags page does), at least the slot's.
local function units(e)
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  local n
  if type(count) == "function" then
    local ok, v = pcall(count, e.itemID)
    if ok and type(v) == "number" then n = v end
  end
  return math.max(n or 0, e.count or 1)
end

BB.waiting = {} -- items priced before the client loaded them (SellAdvisor.waiting): their arrival prices them again

-- The way for one item, as the Bags page works it out (SellAdvisor.Scan, HoldBack and Group). e = a SellAdvisor.ReadSlot
-- result (or the same fields from a link), ctx = SellAdvisor.Context.
function BB.Compute(e, ctx)
  local SA, db = A.SellAdvisor, ctx.db
  local o = { ignored = A.IgnoredItems.Is(db, e.itemID) }
  if o.ignored then return nil end
  local p = SA.Plan(e, ctx)
  o.skip = p.skip
  if p.skip then return nil end
  o.kept = A.Kept.Is(db, e.itemID) or p.tool == true or p.polestar == true
  if not o.kept then
    o.units = units(e)
    o.held = SA.HeldUnits(db, e.itemID, o.units, ctx.now)
    if o.held < o.units then
      e.noAH, e.deSelf, e.count = p.noAH, p.deSelf, o.units
      local ok, v = pcall(SA.Evaluate, e, ctx)
      o.verdict = ok and v or nil
      if SA.waiting[e.itemID] then BB.waiting[e.itemID] = true end
    end
  end
  return BB.ActionOf(o)
end

-- The fields SellAdvisor.Plan and Evaluate read, from a link alone (Baganator, or a slot that holds another item by now):
-- bound as the caller says, the quest, quest-start and openable lines from the link's tooltip.
local function fromLink(link, bound)
  local id = A.Util.ItemIDFromLink(link)
  if not id then return nil end
  local e = { itemID = id, link = link, count = 1, bound = bound == true }
  if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
    if ok then
      local f = A.SellAdvisor.TooltipFlags(data)
      e.quest, e.starts, e.openable, e.account = f.quest, f.starts, f.openable, f.account
    end
  end
  if A.StatsMore and A.StatsMore.ClassOf then e.classID, e.subClassID = A.StatsMore.ClassOf(id) end
  return e
end

local cache, prev = {}, {} -- key -> way, false for none; prev: the ways before the last changes, shown until repriced
local queue, queued = {}, {}  -- keys to price, in order; key -> { link, bound, bag, slot }
local ctx, running = nil, false
-- What the buttons asked for: key -> { link, bound, bag, slot, gen }, gen = the cache generation of the last ask. A
-- change prices again what was asked in the last BB.KEEP_GENS generations (Baganator asks after the redraw that
-- follows a reprice, so in the next one); what no button asks for any more drops out.
local seen, gen = {}, 0
BB.KEEP_GENS = 2

function BB.after(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end
end

-- Redraw the badges (Integration/BagButtons.lua).
function BB.Notify()
  local BI = A.BagButtons
  if BI and BI.Refresh then BI.Refresh() end
end

local function step()
  local SA, n, priced = A.SellAdvisor, 0, false
  while n < BB.BATCH and #queue > 0 do
    local k = table.remove(queue, 1)
    local w = queued[k]
    queued[k] = nil
    if w and cache[k] == nil and BB.On() then
      n = n + 1
      ctx = ctx or SA.Context(A.DB.Get(), time())
      local e
      if w[3] and w[4] then
        local api = SA.ContainerApi()
        e = api and SA.ReadSlot(api, w[3], w[4]) or nil
        if e and e.link ~= w[1] then e = nil end -- the slot holds another item by now
      end
      e = e or fromLink(w[1], w[2])
      local ok, way = false, nil
      if e then ok, way = pcall(BB.Compute, e, ctx) end
      cache[k] = ok and way or false
      priced = true
    end
  end
  if #queue > 0 then BB.after(0, step); return end
  running = false
  if priced then BB.Notify() end
end

local function enqueue(k, w)
  if not queued[k] then
    queued[k] = w
    queue[#queue + 1] = k
  end
  if not running then running = true; BB.after(0, step) end
end

-- The way for the item a button shows ("ah" | "vendor" | "de" | "keep") or nil. link: the item's link, bound: that copy
-- is bound, bag and slot (optional): where it is, for the slot's own flags (soulbound or account-bound, quest). An item
-- not priced yet is queued (priced over the next frames, then BB.Notify) and gets its previous way meanwhile.
function BB.Action(link, bound, bag, slot)
  if type(link) ~= "string" or not readable(link) or not BB.On() then return nil end
  local k = bound and (link .. "\1b") or link
  local w = seen[k]
  if w then w[3], w[4], w[5] = bag, slot, gen else w = { link, bound, bag, slot, gen }; seen[k] = w end
  local v = cache[k]
  if v == nil then
    enqueue(k, w)
    v = cache[k]
    if v == nil then v = prev[k] end
  end
  return v or nil
end

-- Drop the cached ways; prev keeps every way not priced again yet (a second change in the middle of a reprice must
-- not lose the ones the first had not reached).
local function forget()
  for k, v in pairs(cache) do prev[k] = v end
  cache, ctx = {}, nil
end

-- Something the ways depend on changed: price again what the buttons showed, keeping the old ways on them meanwhile,
-- and redraw once when all are in (step).
function BB.Invalidate()
  forget()
  if not BB.On() then return end
  gen = gen + 1
  for k, w in pairs(seen) do
    if w[5] >= gen - BB.KEEP_GENS then enqueue(k, w) else seen[k] = nil end
  end
end

-- The setting, the corner or a module changed (or a profile, reset or import did): forget the ways and redraw, which
-- also takes the badges away when they went off.
function BB.Apply()
  forget()
  if not BB.On() then prev, seen = {}, {} end
  BB.Notify()
end

for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
  A.Events.Register(ev, function() BB.Invalidate() end)
end
A.Events.Register("GET_ITEM_INFO_RECEIVED", function(_, itemID)
  if itemID and BB.waiting[itemID] then BB.waiting[itemID] = nil; BB.Invalidate() end
end)
A.Data.Subscribe(function() BB.Invalidate() end)
A.Modules.Subscribe(function(key)
  if key == nil or key == "bags" or key == "vendor" or key == "disenchant" then BB.Apply() end
end)
A.Events.Register("PLAYER_LOGIN", function()
  local H = A.History
  if H and H.RegisterForScanComplete then H.RegisterForScanComplete(function() BB.Invalidate() end) end
  BB.Apply()
end)
