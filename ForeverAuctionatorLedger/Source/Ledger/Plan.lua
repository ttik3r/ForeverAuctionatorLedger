-- Plan (AHL-81, AHL-105): what to do with an amount of gold. Buys, restocks, crafts and gear to disenchant ranked by
-- return on the gold and filled within the amount. Suggestions only: nothing here buys, crafts or sells, and nothing
-- scans the AH. Pure Lua except P.Inputs, which gathers the game-side inputs.
-- Candidates (each { kind, itemID, itemName, link, qty, gold (copper needed now), cost (all the gold the action
-- puts in; gold is less when the materials are on hand), profit (copper if everything sells, after the AH cut),
-- chance (0-1 to sell within the horizon), net = profit x chance (expected), slots (free bag slots needed),
-- confidence (high | medium | low), source, why, parts ({ label, copper } cost lines), sale, cut (copper, set by
-- P.Decorate), target (where a click goes) }):
--   buy      the last Sniper scan's buy list (SellChance.BuyList after Trust.Filter): profit after the cut x units;
--            gold = the listing's cost
--   restock  Restock candidates (short of the stock level, at or below the share of market value): profit per unit x
--            need; items with a buy row are left out
--   craft    profitable Crafting rows (every material priced) of recipes the character knows (Crafting.Knower) whose
--            craft loop (CraftLoop) shows no loss: profit per craft x batch; materials on hand need no gold
--   de       Disenchant deals (DEDeals.Compute) with a profit, a fresh price and an item level the character's
--            Enchanting skill can disenchant (DEDeals.SkillNeeded): one item, profit = DE value after the cut - price;
--            the P.DE_LIMIT best
-- Chances are for the horizon: quick (48 h) or week (168 h), settings.planHorizon; prices are the same in both. An
-- item you never posted (SellChance confidence "inferred") takes Verdict.PRIOR. A disenchant's chance is its
-- materials' chances weighted by their share of the DE value.
-- Items flagged by Results' stop posting are never bought, restocked or crafted.
-- Rank: actions that need no gold first, by net; then net per gold, ties by net. Fill: in rank order within the amount
-- (settings.planInvest, else the gold on hand less the reserve) and the free bag slots (unknown = no cap); an action
-- that does not fit is skipped and a cheaper one after it may still fill.
local A = AHLedger
local U = A.Util
local P = {}
A.Plan = P

P.DEFAULT_RESERVE = 0           -- copper kept back from the gold on hand
P.RELIST_DAYS = 30              -- mail keeps an expired auction this long
P.HORIZONS = { quick = { hours = 48, label = "2 days" }, week = { hours = 168, label = "7 days" } }
P.DEFAULT_HORIZON = "quick"

P.KINDS = {
  buy = { label = "Buy to resell", color = "green", order = 1, tool = "Sniper" },
  restock = { label = "Restock", color = "green", order = 2, tool = "Restock" },
  craft = { label = "Craft and sell", color = "orange", order = 3, tool = "Crafts" },
  de = { label = "Buy to disenchant", color = "green", order = 4, tool = "Disenchant" },
}
P.DE_LIMIT = 20 -- disenchant actions offered, best profit first
P.BLOCKED = { gold = "over budget", slots = "no bag space" }

local DAY = 86400
local LEVEL = { high = 3, medium = 2, low = 1 }

local function num(v) return type(v) == "number" and v == v and v or nil end
local function pct(v) return math.floor((v or 0) * 100 + 0.5) end

-- ## Settings and caps -------------------------------------------------------------------------------------

function P.Reserve(s)
  local v = num(s and s.planReserve)
  return (v and v >= 0) and math.floor(v) or P.DEFAULT_RESERVE
end

-- The horizon key of the settings: "quick" (default) or "week".
function P.Horizon(s)
  return (s and s.planHorizon == "week") and "week" or P.DEFAULT_HORIZON
end

function P.Hours(horizon) return P.HORIZONS[horizon or P.DEFAULT_HORIZON].hours end

-- The amount typed in Invest (copper), nil when none is set.
function P.Invest(s)
  local v = num(s and s.planInvest)
  return (v and v > 0) and math.floor(v) or nil
end

-- Copper to spend: gold on hand minus the reserve (never below 0); nil when the gold is unknown.
function P.Budget(gold, reserve)
  gold = num(gold)
  if not gold then return nil end
  return math.max(0, math.floor(gold - (reserve or 0)))
end

-- The amount the plan may spend: the typed Invest amount, else the budget; nil = unknown (no cap).
function P.Amount(s, gold)
  return P.Invest(s) or P.Budget(gold, P.Reserve(s))
end

-- Free general bag slots of char from the last bag snapshot (Inventory.SetFree); nil = unknown.
function P.FreeSlots(db, char)
  local inv = db and db.inv and db.inv[char]
  return inv and num(inv.free) or nil
end

-- Confidence words of the other modules to high / medium / low.
function P.Level(c)
  if c == "high" or c == "medium" then return c end
  return "low"
end
local function lower(a, b) return LEVEL[a] <= LEVEL[b] and a or b end

-- ## Candidates ---------------------------------------------------------------------------------------------

-- Sets sale and cut (copper) of an action from its cost, profit and the AH cut ratio: profit is after the cut, so
-- sale = (profit + cost) / (1 - cut). Without a ratio they stay nil.
function P.Decorate(a, cut)
  if cut and cut >= 0 and cut < 1 then
    local net = a.profit + a.cost
    a.sale = math.floor(net / (1 - cut) + 0.5)
    a.cut = a.sale - net
  end
  return a
end

local function hoursText(hours) return hours >= 168 and "7 days" or "2 days" end
local function action(a, ctx)
  a.net = a.profit * a.chance
  return P.Decorate(a, ctx.cut)
end

-- Buy list rows (SellChance.BuyList, after Trust.Filter). ctx: { stop, hours, cut }. A hit on an item you never
-- posted (confidence "inferred") takes Verdict.PRIOR, as every other plan row.
function P.FromBuys(rows, ctx)
  local out, stop, hours = {}, ctx.stop or {}, ctx.hours or P.Hours()
  for _, r in ipairs(rows or {}) do
    if r.itemID and (r.score or 0) > 0 and r.unitPrice and not stop[r.itemID] then
      local units = (num(r.units) and r.units > 0) and r.units or (num(r.qty) or 1)
      local cost = (r.commodity or not r.buyout) and r.unitPrice * units or r.buyout
      local trust = r.trustLevel or (r.trust and r.trust.level)
      local chance = r.confidence == "inferred" and A.Verdict.PRIOR or r.chance or 0
      out[#out + 1] = action({ kind = "buy", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = units,
        gold = cost, cost = cost, profit = (r.estProfitUnit or 0) * units, chance = chance, slots = 1, source = "sniper",
        confidence = lower(P.Level(r.confidence), P.Level(trust)),
        parts = { { string.format("%d at %s", units, U.CoinsShort(math.floor(cost / units + 0.5))), cost } },
        target = { kind = "hit", itemID = r.itemID, auctionID = r.auctionID, commodity = r.commodity },
        why = string.format("%d%% of value, +%s per unit after the cut, %d%% sells within %s%s", pct(r.pctOfValue),
          U.CoinsShort(math.floor((r.estProfitUnit or 0) + 0.5)), pct(chance), hoursText(hours),
          trust and (", trust " .. trust .. (r.trustScore and (" " .. r.trustScore) or "")) or "") }, ctx)
    end
  end
  return out
end

-- Restock candidates (Restock.Short: itemID, itemName, current, value, profit, need). ctx: { stop, skip
-- (items with a buy action), chanceOf(itemID) -> { chance, confidence }, hours, cut }.
function P.FromRestock(cands, ctx)
  local out, stop, skip, hours = {}, ctx.stop or {}, ctx.skip or {}, ctx.hours or P.Hours()
  for _, c in ipairs(cands or {}) do
    local need, profit, current = num(c.need) or 0, num(c.profit) or 0, num(c.current)
    if c.itemID and need > 0 and profit > 0 and current and not stop[c.itemID] and not skip[c.itemID] then
      local ch = ctx.chanceOf and ctx.chanceOf(c.itemID) or { chance = A.Verdict.PRIOR }
      if profit * need * ch.chance > 0 then
        out[#out + 1] = action({ kind = "restock", itemID = c.itemID, link = c.link, itemName = c.itemName, qty = need,
          gold = current * need, cost = current * need, profit = profit * need, chance = ch.chance, slots = 1,
          source = "restock", confidence = P.Level(ch.confidence),
          parts = { { string.format("%d at %s", need, U.CoinsShort(current)), current * need } },
          target = { kind = "restock", itemID = c.itemID },
          why = string.format("%d%% of value, +%s per unit, %d%% sells within %s", pct(c.value and current / c.value),
            U.CoinsShort(math.floor(profit + 0.5)), pct(ch.chance), hoursText(hours)) }, ctx)
      end
    end
  end
  return out
end

-- Crafting rows (Crafting.Rows: recipeID, recipe, itemID, itemName, cost, profit per craft, canCraft). ctx: { stop,
-- loop = CraftLoop byID ({ [itemID] = { made, sold, profit } }), batch (crafts), knows(recipeID, recipe) -> boolean
-- (nil = every recipe), chanceOf, hours, cut }.
function P.FromCrafts(rows, ctx)
  local out, stop, loop, hours = {}, ctx.stop or {}, ctx.loop or {}, ctx.hours or P.Hours()
  local batch = math.max(1, num(ctx.batch) or 5)
  for _, r in ipairs(rows or {}) do
    local profit, cost = num(r.profit), num(r.cost)
    local l = r.itemID and loop[r.itemID]
    local lp = l and num(l.profit)
    if r.itemID and profit and profit > 0 and cost and not stop[r.itemID] and not (lp and lp <= 0)
      and not (ctx.knows and not ctx.knows(r.recipeID, r.recipe or {})) then
      local held = math.min(batch, math.max(0, num(r.canCraft) or 0))
      local buyN = batch - held
      local ch = ctx.chanceOf and ctx.chanceOf(r.itemID) or { chance = A.Verdict.PRIOR }
      if profit * batch * ch.chance > 0 then
        out[#out + 1] = action({ kind = "craft", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = batch,
          gold = cost * buyN, cost = cost * batch, profit = profit * batch, chance = ch.chance, slots = 1, source = "crafts",
          confidence = lp and P.Level(ch.confidence) or "low",
          parts = { { held > 0 and string.format("Materials, %d of %d on hand", held, batch) or "Materials", cost * batch } },
          target = { kind = "craft", recipeID = r.recipeID, itemID = r.itemID },
          why = string.format("+%s per craft, %d%% sells within %s, %s%s", U.CoinsShort(math.floor(profit + 0.5)), pct(ch.chance),
            hoursText(hours), held > 0 and (held .. " of " .. batch .. " from your materials") or ("materials " .. U.CoinsShort(cost) .. " each"),
            lp and string.format(", made %d sold %d", l.made or 0, l.sold or 0) or ", no crafts recorded yet") }, ctx)
      end
    end
  end
  return out
end

-- Disenchant deals (DEDeals.Compute rows: key, itemID, itemName, link, ilvl, price, de, profit, source, mats = { { id,
-- chance, qty, price } }, stale). ctx: { skill (the character's Enchanting skill; nil = cannot disenchant), chanceOf,
-- hours, cut }. At most P.DE_LIMIT, in the rows' order (best profit first).
function P.FromDE(rows, ctx)
  local out, hours, skill = {}, ctx.hours or P.Hours(), ctx.skill
  if not skill then return out end
  local DD = A.DEDeals
  for _, r in ipairs(rows or {}) do
    if #out >= P.DE_LIMIT then break end
    local need = DD.SkillNeeded(r.ilvl)
    if r.itemID and num(r.price) and r.price > 0 and (num(r.profit) or 0) > 0 and not r.stale and need and need <= skill then
      local w, sum, conf, best = 0, 0, nil, 0
      for _, m in ipairs(r.mats or {}) do
        local share = (m.chance or 0) * (m.qty or 0) * (m.price or 0)
        if share > 0 then
          local ch = ctx.chanceOf and ctx.chanceOf(m.id) or { chance = A.Verdict.PRIOR }
          w, sum = w + share * ch.chance, sum + share
          if share > best then best, conf = share, ch.confidence end
        end
      end
      local chance = sum > 0 and w / sum or A.Verdict.PRIOR
      out[#out + 1] = action({ kind = "de", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = 1,
        gold = r.price, cost = r.price, profit = r.profit, chance = chance, slots = 1, source = "disenchant",
        confidence = r.source == "measured" and P.Level(conf) or "low",
        parts = { { "1 at " .. U.CoinsShort(r.price), r.price } },
        target = { kind = "de", key = r.key, itemID = r.itemID },
        why = string.format("disenchants for %s after the cut (%s), +%s, needs Enchanting %d (you have %d), %d%% the materials sell within %s",
          U.CoinsShort(r.de or 0), DD.SourceText(r), U.CoinsShort(math.floor(r.profit + 0.5)), need, skill, pct(chance),
          hoursText(hours)) }, ctx)
    end
  end
  return out
end

-- Your expired auctions still in char's mail: { { itemID, qty } } by item id. Expiries of the last
-- P.RELIST_DAYS days (lost ones left out), capped by the item's count in the last mail snapshot; nothing
-- without a mail snapshot.
function P.Relists(db, char, now)
  local inv = db and db.inv and db.inv[char]
  local mail = inv and inv.t and inv.t.mail and inv.mail
  if not mail then return {} end
  local Q = A.Query
  local start = now - P.RELIST_DAYS * DAY
  local by, order = {}, {}
  for _, f in ipairs(Q.Filter(A.Archive.View(db, start).failures, { start = start, stop = now + 1 }, char, now)) do
    local id = f.itemID or U.ItemIDFromLink(f.link)
    if f.kind == "expired" and not f.lost and id and (mail[id] or 0) > 0 then
      if not by[id] then by[id] = 0; order[#order + 1] = id end
      by[id] = by[id] + (num(f.qty) or 0)
    end
  end
  table.sort(order)
  local out = {}
  for _, id in ipairs(order) do
    local qty = math.min(by[id], mail[id])
    if qty > 0 then out[#out + 1] = { itemID = id, qty = qty } end
  end
  return out
end

-- ## Rank and fill --------------------------------------------------------------------------------------------

-- Sorts actions in place: no gold needed first (by net), then net per gold (a.perGold), ties by net, kind order,
-- item id.
function P.Rank(actions)
  for _, a in ipairs(actions) do a.perGold = a.gold > 0 and a.net / a.gold or nil end
  table.sort(actions, function(a, b)
    if (a.gold == 0) ~= (b.gold == 0) then return a.gold == 0 end
    if a.perGold ~= b.perGold then return (a.perGold or 0) > (b.perGold or 0) end
    if a.net ~= b.net then return a.net > b.net end
    local ka, kb = P.KINDS[a.kind].order, P.KINDS[b.kind].order
    if ka ~= kb then return ka < kb end
    return (a.itemID or 0) < (b.itemID or 0)
  end)
  return actions
end

-- Fill of ranked actions. caps: { gold, slots } (nil = no cap). An action whose gold or bag slots do not fit what is
-- left is skipped (a.blocked = P.BLOCKED key) and later ones may still fit. Returns { steps (funded, in rank order;
-- a.step = 1..), rest (the others in rank order), totals = { net, gold, profit, slots }, left = { gold, slots },
-- cheapest (least gold an unfunded action needs; nil without any) }.
function P.Fill(ranked, caps)
  caps = caps or {}
  local gold, slots = num(caps.gold), num(caps.slots)
  local steps, rest = {}, {}
  local T = { net = 0, gold = 0, profit = 0, slots = 0 }
  local cheapest
  for _, a in ipairs(ranked) do
    a.step, a.blocked = nil, nil
    if gold and a.gold > gold then a.blocked = "gold"
    elseif slots and a.slots > slots then a.blocked = "slots" end
    if a.blocked then
      rest[#rest + 1] = a
      if not cheapest or a.gold < cheapest then cheapest = a.gold end
    else
      steps[#steps + 1] = a
      a.step = #steps
      if gold then gold = gold - a.gold end
      if slots then slots = slots - a.slots end
      T.net, T.gold, T.profit, T.slots = T.net + a.net, T.gold + a.gold, T.profit + a.profit, T.slots + a.slots
    end
  end
  return { steps = steps, rest = rest, totals = T, left = { gold = gold, slots = slots }, cheapest = cheapest }
end

-- The actions that depend only on the records and the settings (P.Refresh caches them): restock and crafts.
-- Returns { actions (unranked) }.
function P.Slow(inp)
  local ctx = { stop = inp.stop or {}, chanceOf = inp.chanceOf, loop = inp.loop, batch = inp.batch, cut = inp.cut,
    hours = inp.hours, knows = inp.knows }
  local actions = {}
  local function add(list) for _, a in ipairs(list) do actions[#actions + 1] = a end end
  add(P.FromRestock(inp.restock, ctx))
  add(P.FromCrafts(inp.crafts, ctx))
  return { actions = actions }
end

-- Adds the buy and disenchant actions (they change without a new record), drops restock and disenchant actions of an
-- item a buy covers (a Sniper hit bought to disenchant is one purchase), ranks and fills. slow: P.Slow result (not
-- changed). Returns P.Fill's result plus actions (ranked) and caps.
function P.Finish(slow, inp)
  local buys = P.FromBuys(inp.buys, { stop = inp.stop or {}, hours = inp.hours, cut = inp.cut })
  local bought = {}
  for _, a in ipairs(buys) do bought[a.itemID] = true end
  local actions = {}
  for _, a in ipairs(slow.actions) do
    if not (a.kind == "restock" and bought[a.itemID]) then actions[#actions + 1] = a end
  end
  for _, a in ipairs(buys) do actions[#actions + 1] = a end
  for _, a in ipairs(P.FromDE(inp.de, { skill = inp.deSkill, chanceOf = inp.chanceOf, hours = inp.hours, cut = inp.cut })) do
    if not bought[a.itemID] then actions[#actions + 1] = a end
  end
  P.Rank(actions)
  local caps = { gold = inp.gold, slots = inp.slots }
  local R = P.Fill(actions, caps)
  R.actions, R.caps = actions, caps
  return R
end

-- Everything at once. inp: { buys, restock, crafts, de, stop, chanceOf, knows, deSkill, loop, batch, cut, hours, gold,
-- slots }.
function P.Build(inp)
  inp = inp or {}
  return P.Finish(P.Slow(inp), inp)
end

-- ## Game-side inputs -------------------------------------------------------------------------------------------

-- The slow inputs of P.Slow from the saved data and the game. opts: { char, range (stop posting and the craft
-- loop), settings, horizon (P.HORIZONS key), restock (Restock.Short rows), crafts (Crafting.Rows) }.
-- Stop posting = Results' rule (Results.IsStop) over Query.Items of the range, all characters. Also char's recipe
-- filter (Crafting.Knower) and Enchanting skill (Crafting.Skill; 1 when only known able to disenchant, nil when
-- not able).
function P.Inputs(db, now, opts)
  opts = opts or {}
  local s, range = opts.settings or db.settings or {}, opts.range or "30d"
  local hours = P.Hours(opts.horizon)
  local SC = A.SellChance
  local stop = {}
  for _, it in ipairs(A.Query.Items(db, range, nil, now, nil)) do
    if it.itemID and A.Results.IsStop(it) then stop[it.itemID] = true end
  end
  local build = SC.Build(db, now)
  local chances = {}
  local function chanceOf(id)
    local c = chances[id]
    if not c then
      c = SC.Chance(id, { build = build, now = now, hours = hours })
      if c.confidence == "inferred" then c.chance = A.Verdict.PRIOR end -- never posted: no own evidence to go on
      chances[id] = c
    end
    return c
  end
  local okL, loop = false, nil
  if A.Modules.On("crafts") then okL, loop = pcall(A.CraftLoop.Compute, db, range, nil, now) end
  local char = opts.char or U.Char()
  local canDE = type(db.canDE) == "table" and db.canDE[char]
  local deSkill = canDE ~= false and (A.Crafting.Skill(db, char, A.DEDeals.PROFESSION) or (canDE and 1)) or nil
  return {
    restock = opts.restock, crafts = opts.crafts, stop = stop, chanceOf = chanceOf, hours = hours,
    loop = okL and loop.byID or nil, batch = A.Crafting.Batch(s), cut = A.SellAdvisor.Context(db, now).cut,
    knows = A.Crafting.Knower(db, char), deSkill = deSkill,
  }
end

-- One plan refresh. A module that is off adds no rows and its inputs are not computed: restock, crafts, buys
-- (Sniper) and disenchant. opts: P.Inputs' opts with restock and crafts as functions (called only to rebuild the
-- cache), plus gold (copper on hand; nil unknown), buys(hours) -> Sniper.BuyList rows, de() -> DEDeals.Compute rows
-- and key (the caller's own filters). The slow inputs and actions are cached per data version (A.Data.Memo) and per
-- character, range, hour, horizon, craft batch, restock settings and key; gold, the amount, reserve, free slots, the
-- buy list and the disenchant deals are read on every refresh, so a new amount only re-ranks. Returns P.Finish's
-- result plus inputs (this refresh's inputs: caps, hours) and amount (copper the plan may spend; nil = unknown),
-- horizon.
function P.Refresh(db, now, opts)
  local s, char = opts.settings or db.settings or {}, opts.char or U.Char()
  local range, horizon = opts.range or "30d", P.Horizon(s)
  local key = table.concat({ "plan", char, tostring(type(range) == "table" and range.start or range), horizon,
    tostring(math.floor(now / 3600)), tostring(A.Crafting.Batch(s)), tostring(s.restockBelow),
    tostring(s.restockLevel), tostring(opts.key), A.Modules.Sig() }, "|")
  local base = A.Data.Memo(db, key, function()
    local M = A.Modules
    local inp = P.Inputs(db, now, { char = char, range = range, settings = s, horizon = horizon,
      restock = M.On("restock") and opts.restock and opts.restock() or nil,
      crafts = M.On("crafts") and opts.crafts and opts.crafts() or nil })
    return { inp = inp, slow = P.Slow(inp) }
  end)
  local inp = {}
  for k, v in pairs(base.inp) do inp[k] = v end
  inp.now, inp.reserve, inp.amount = now, P.Reserve(s), P.Amount(s, opts.gold)
  inp.gold, inp.slots = inp.amount, P.FreeSlots(db, char)
  inp.buys = A.Modules.On("sniper") and opts.buys and opts.buys(inp.hours) or nil
  inp.de = A.Modules.On("disenchant") and opts.de and opts.de() or nil
  local R = P.Finish(base.slow, inp)
  R.inputs, R.amount, R.horizon = inp, inp.amount, horizon
  return R
end
