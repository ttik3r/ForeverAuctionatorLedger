-- Plan (AHL-81, AHL-105, AHL-194): what to do with an amount of gold. Buys, crafts, gear to disenchant and items a
-- vendor pays more for, ranked by expected return on the gold and filled within the amount. Suggestions only: nothing
-- here buys, crafts or sells, and nothing scans the AH. Pure Lua except P.Inputs, which gathers the game-side inputs.
-- Candidates (each { kind, itemID, itemName, link, qty, gold (copper needed now), cost (all the gold the action
-- puts in; gold is less when the materials are on hand), profit (copper if everything sells, after the AH cut),
-- chance (0-1 to sell within the horizon), deposit (copper an unsold post loses; 0 = none), net = profit x chance -
-- deposit x (1 - chance) (expected), ret = net / cost (expected return; nil without a cost), inferred (the chance is
-- SellChance's prior estimate: you never posted the item), slots (free bag slots needed), confidence (high | medium |
-- low), source, why (in the player's language), whyEn (the same in English, the CSV's), parts ({ label, copper }
-- cost lines), sale, cut (copper, set by P.Decorate), target (where a click goes) }):
--   buy      the last Sniper scan's buy list (SellChance.BuyList after Trust.Filter): profit after the cut x units;
--            gold = the listing's cost; deposit = a 24 h post of the units
--   craft    profitable Crafting rows (every material priced) of recipes the character knows (Crafting.Knower) whose
--            craft loop (CraftLoop) shows no loss: profit per craft x crafts; materials on hand need no gold. Crafts:
--            with sales of your own in SellChance's window, the units you sell within the horizon at that pace less
--            the units you hold and list (none when those cover it), at most P.CRAFT_MAX; without, the craft batch.
--            deposit = a 24 h post of the product
--   de       Disenchant deals (DEDeals.Compute) with a profit, a fresh price and an item level the character's
--            Enchanting skill can disenchant (DEDeals.SkillNeeded): one item, profit = DE value after the cut - price;
--            the P.DE_LIMIT best
--   vendor   Vendor deals (VendorDeals.Compute) priced under the vendor, with a fresh price: one item, profit = vendor
--            price - price, chance 1 (a vendor always buys), no AH cut, no deposit; the P.VENDOR_LIMIT best
-- Chances are SellChance's for the horizon: quick (48 h) or week (168 h), settings.planHorizon; prices are the same
-- in both. An item you never posted takes SellChance's prior estimate. A disenchant's chance is its materials'
-- chances weighted by their share of the DE value (the prior estimate without priced materials).
-- Items flagged by Results' stop posting are never bought or crafted. One purchase per item: a Sniper hit wins over
-- a disenchant or vendor deal of the item, and of those two the better net stays.
-- An action whose expected return is under P.MIN_RETURN is dropped (P.Pays): a thinner margin is price noise. An
-- action whose profit (if everything sells) is under the player's minimum (settings.planMinProfit, P.MinProfit) is
-- left out too: not worth the time at that amount.
-- Rank: actions that need no gold first, by net; then net per gold, ties by net. Fill: in rank order within the amount
-- (settings.planInvest, else the gold on hand less the reserve) and the free bag slots (unknown = no cap); an action
-- that does not fit is skipped and a cheaper one after it may still fill.
local A = AHLedger
local L = A.L
local U = A.Util
local P = {}
A.Plan = P

P.DEFAULT_RESERVE = 0           -- copper kept back from the gold on hand
P.RELIST_DAYS = 30              -- mail keeps an expired auction this long
P.HORIZONS = { quick = { hours = 48, label = L["2 days"] }, week = { hours = 168, label = L["7 days"] } }
P.DEFAULT_HORIZON = "quick"

P.KINDS = {
  buy = { label = L["Buy to resell"], color = "green", order = 1, tool = "Sniper" },
  craft = { label = L["Craft and sell"], color = "orange", order = 3, tool = "Crafts" },
  de = { label = L["Buy to disenchant"], color = "green", order = 4, tool = "Disenchant" },
  vendor = { label = L["Buy to vendor"], color = "green", order = 5, tool = "Vendor" },
}
P.DE_LIMIT = 20 -- disenchant actions offered, best profit first
P.VENDOR_LIMIT = 20 -- vendor actions offered, best profit first
P.MIN_RETURN = 0.10 -- expected return an action needs to stay in the plan
P.CRAFT_MAX = 50 -- crafts of one recipe sized by your sales
P.BLOCKED = { gold = L["over budget"], slots = L["no bag space"] }
-- English, for CSV exports
P.KIND_NAME = { buy = "Buy to resell", craft = "Craft and sell", de = "Buy to disenchant", vendor = "Buy to vendor" }
P.BLOCKED_NAME = { gold = "over budget", slots = "no bag space" }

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

-- The least profit (copper, if everything sells) an action needs to stay in the plan, nil when none is set.
function P.MinProfit(s)
  local v = num(s and s.planMinProfit)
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

-- Each why is built by a whyIn(L) closure, once with A.L (why) and once with A.EN (whyEn).
local function hoursText(hours, L) return hours >= 168 and L["7 days"] or L["2 days"] end
local function action(a, ctx, cut)
  a.deposit = a.deposit or 0
  a.net = a.profit * a.chance - a.deposit * (1 - a.chance)
  a.ret = a.cost > 0 and a.net / a.cost or nil
  return P.Decorate(a, cut or ctx.cut)
end

-- Copper a 24 h post of `units` of itemID puts down (ctx.depositOf: per unit), 0 when unknown.
local function depositFor(ctx, itemID, units)
  local d = ctx.depositOf and ctx.depositOf(itemID)
  return d and math.floor(d * units + 0.5) or 0
end

-- True when an action's expected return reaches P.MIN_RETURN (an action without a cost always does).
function P.Pays(a) return a.ret == nil or a.ret >= P.MIN_RETURN end

local function unitsText(v) return v < 10 and string.format("%.1f", v) or tostring(math.floor(v + 0.5)) end

-- Buy list rows (SellChance.BuyList, after Trust.Filter). ctx: { stop, hours, cut, depositOf (itemID -> deposit per
-- unit of a 24 h post; nil = none known) }; a hit's own cut (its resale AH) wins over ctx.cut. A row's chance is the
-- buy list's (SellChance). A row the buy list gave no units (its item already holds its Targets keep, or the stock
-- cap) is left out.
function P.FromBuys(rows, ctx)
  local out, stop, hours = {}, ctx.stop or {}, ctx.hours or P.Hours()
  for _, r in ipairs(rows or {}) do
    if r.itemID and (r.score or 0) > 0 and r.unitPrice and not stop[r.itemID] and not (num(r.units) and r.units < 1) then
      local units = (num(r.units) and r.units > 0) and r.units or (num(r.qty) or 1)
      local cost = (r.commodity or not r.buyout) and r.unitPrice * units or r.buyout
      local trust = r.trustLevel or (r.trust and r.trust.level)
      local chance = r.chance or 0
      local function whyIn(L)
        return L["%d%% of value, +%s per unit after the cut, %d%% sells within %s%s"]:format(pct(r.pctOfValue),
          U.CoinsShort(math.floor((r.estProfitUnit or 0) + 0.5)), pct(chance), hoursText(hours, L),
          trust and L[", trust %s"]:format((L == A.EN and trust or U.ConfText(trust)) .. (r.trustScore and (" " .. r.trustScore) or "")) or "")
      end
      out[#out + 1] = action({ kind = "buy", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = units,
        gold = cost, cost = cost, profit = (r.estProfitUnit or 0) * units, chance = chance, slots = 1, source = "sniper",
        deposit = depositFor(ctx, r.itemID, units), inferred = r.confidence == "inferred",
        confidence = lower(P.Level(r.confidence), P.Level(trust)),
        parts = { { L["%d at %s"]:format(units, U.CoinsShort(math.floor(cost / units + 0.5))), cost } },
        target = { kind = "hit", itemID = r.itemID, auctionID = r.auctionID, commodity = r.commodity },
        why = whyIn(L), whyEn = whyIn(A.EN) }, ctx, r.cut)
    end
  end
  return out
end

-- Crafting rows (Crafting.Rows: recipeID, recipe, itemID, itemName, cost, profit per craft, canCraft). ctx: { stop, ignoredItems,
-- loop = CraftLoop byID ({ [itemID] = { made, sold, profit } }), batch (crafts), knows(recipeID, recipe) -> boolean
-- (nil = every recipe), chanceOf (itemID -> SellChance.Chance; nil itemID = the prior estimate), hours, cut,
-- room(itemID) -> units its Targets row is short (nil = no row), demandOf(itemID) -> units you sell within the horizon
-- at your pace (nil = no sales), haveOf(itemID) -> units you hold and list, depositOf }. Crafts: with a demand,
-- (demand - have) / units per craft rounded up, at most P.CRAFT_MAX, none when what you have covers it; else the batch.
-- An item with a Targets row is crafted only up to its row: at most short / units per craft, rounded up; none when it
-- is stocked.
function P.FromCrafts(rows, ctx)
  local out, stop, loop, hours = {}, ctx.stop or {}, ctx.loop or {}, ctx.hours or P.Hours()
  local batch = math.max(1, num(ctx.batch) or 5)
  local marks = ctx.ignoredItems
  for _, r in ipairs(rows or {}) do
    local id = r.itemID
    if id and not (marks and marks[id] ~= nil) then
      local profit, cost = num(r.profit), num(r.cost)
      local l = loop[id]
      local lp = l and num(l.profit)
      local per = num(r.recipe and r.recipe.q) or 1
      local room = ctx.room and ctx.room(id)
      local demand = ctx.demandOf and ctx.demandOf(id)
      local have = demand and ctx.haveOf and ctx.haveOf(id) or 0
      local n = batch
      if demand then n = math.min(P.CRAFT_MAX, math.ceil((demand - have) / per - 1e-9)) end
      if room then n = math.min(n, math.ceil(room / per - 1e-9)) end
      if n >= 1 and profit and profit > 0 and cost and not stop[id] and not (lp and lp <= 0)
        and not (ctx.knows and not ctx.knows(r.recipeID, r.recipe or {})) then
        local held = math.min(n, math.max(0, num(r.canCraft) or 0))
        local buyN = n - held
        local ch = ctx.chanceOf(id)
        if profit * n * ch.chance > 0 then
          local function whyIn(L)
            return L["+%s per craft, %d%% sells within %s, %s%s%s%s"]:format(U.CoinsShort(math.floor(profit + 0.5)),
              pct(ch.chance), hoursText(hours, L),
              held > 0 and L["%s of %s from your materials"]:format(held, n) or L["materials %s each"]:format(U.CoinsShort(cost)),
              lp and L[", made %d sold %d"]:format(l.made or 0, l.sold or 0) or L[", no crafts recorded yet"],
              demand and L[", you sell %s in %s and have %d"]:format(unitsText(demand), hoursText(hours, L), have)
                or L[", no sales yet: a batch"],
              room and L[", %d short of your target"]:format(room) or "")
          end
          out[#out + 1] = action({ kind = "craft", itemID = id, link = r.link, itemName = r.itemName, qty = n,
            gold = cost * buyN, cost = cost * n, profit = profit * n, chance = ch.chance, slots = 1, source = "crafts",
            deposit = depositFor(ctx, id, n * per), inferred = ch.confidence == "inferred",
            confidence = lp and P.Level(ch.confidence) or "low",
            parts = { { held > 0 and L["Materials, %d of %d on hand"]:format(held, n) or L["Materials"], cost * n } },
            target = { kind = "craft", recipeID = r.recipeID, itemID = id },
            why = whyIn(L), whyEn = whyIn(A.EN) }, ctx)
        end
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
      local w, sum, conf, best, known = 0, 0, nil, 0, false
      for _, m in ipairs(r.mats or {}) do
        local share = (m.chance or 0) * (m.qty or 0) * (m.price or 0)
        if share > 0 then
          local ch = ctx.chanceOf(m.id)
          w, sum = w + share * ch.chance, sum + share
          if share > best then best, conf = share, ch.confidence end
          if ch.confidence ~= "inferred" then known = true end
        end
      end
      local chance = sum > 0 and w / sum or ctx.chanceOf(nil).chance
      local function whyIn(L)
        return L["disenchants for %s after the cut (%s), +%s, needs Enchanting %d (you have %d), %d%% the materials sell within %s"]:format(
          U.CoinsShort(r.de or 0), DD.SourceText(r, L), U.CoinsShort(math.floor(r.profit + 0.5)), need, skill, pct(chance),
          hoursText(hours, L))
      end
      out[#out + 1] = action({ kind = "de", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = 1,
        gold = r.price, cost = r.price, profit = r.profit, chance = chance, slots = 1, source = "disenchant",
        inferred = not known,
        confidence = r.source == "measured" and P.Level(conf) or "low",
        parts = { { L["1 at %s"]:format(U.CoinsShort(r.price)), r.price } },
        target = { kind = "de", key = r.key, itemID = r.itemID },
        why = whyIn(L), whyEn = whyIn(A.EN) }, ctx)
    end
  end
  return out
end

-- Vendor deals (VendorDeals.Compute rows: key, itemID, itemName, link, kind, price, vendor, profit, stale): the
-- "under" rows with a fresh price and a profit, at most P.VENDOR_LIMIT, in the rows' order (best profit first).
function P.FromVendor(rows)
  local out = {}
  for _, r in ipairs(rows or {}) do
    if #out >= P.VENDOR_LIMIT then break end
    if r.kind == "under" and r.itemID and num(r.price) and r.price > 0 and (num(r.profit) or 0) > 0 and not r.stale then
      local function whyIn(L)
        return L["a vendor pays %s and the AH asks %s: +%s, no AH cut, no deposit"]:format(U.CoinsShort(r.vendor or 0),
          U.CoinsShort(r.price), U.CoinsShort(r.profit))
      end
      out[#out + 1] = action({ kind = "vendor", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = 1,
        gold = r.price, cost = r.price, profit = r.profit, chance = 1, slots = 1, source = "vendor", confidence = "high",
        parts = { { L["1 at %s"]:format(U.CoinsShort(r.price)), r.price } },
        target = { kind = "vendor", key = r.key, itemID = r.itemID },
        why = whyIn(L), whyEn = whyIn(A.EN) }, {})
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

-- The actions that depend only on the records and the settings (P.Refresh caches them): crafts.
-- Returns { actions (unranked) }.
function P.Slow(inp)
  local ctx = { stop = inp.stop or {}, chanceOf = inp.chanceOf, loop = inp.loop, batch = inp.batch, cut = inp.cut,
    hours = inp.hours, knows = inp.knows, room = inp.room, demandOf = inp.demandOf, haveOf = inp.haveOf,
    depositOf = inp.depositOf, ignoredItems = inp.ignoredItems }
  local actions = {}
  local function add(list) for _, a in ipairs(list) do actions[#actions + 1] = a end end
  add(P.FromCrafts(inp.crafts, ctx))
  return { actions = actions }
end

-- Adds the buy, disenchant and vendor actions (they change without a new record), keeps one purchase per item (a
-- Sniper hit wins; of a disenchant and a vendor deal of the item the better net), drops the actions P.Pays refuses
-- and those under inp.minProfit, ranks and fills. slow: P.Slow result (not changed). Returns P.Fill's result plus
-- actions (ranked), caps, dropped (actions under P.MIN_RETURN), small (the others under inp.minProfit) and guess
-- (true when every action's chance is the prior estimate).
function P.Finish(slow, inp)
  local buys = P.FromBuys(inp.buys, { stop = inp.stop or {}, hours = inp.hours, cut = inp.cut, depositOf = inp.depositOf })
  local bought, deals = {}, {}
  for _, a in ipairs(buys) do bought[a.itemID] = true end
  local function deal(a)
    local b = deals[a.itemID]
    if not bought[a.itemID] and not (b and b.net >= a.net) then deals[a.itemID] = a end
  end
  for _, a in ipairs(P.FromDE(inp.de, { skill = inp.deSkill, chanceOf = inp.chanceOf, hours = inp.hours, cut = inp.cut })) do deal(a) end
  for _, a in ipairs(P.FromVendor(inp.vendor)) do deal(a) end
  local actions, dropped, small, guess = {}, 0, 0, true
  local minProfit = inp.minProfit
  local function add(a)
    if not P.Pays(a) then
      dropped = dropped + 1
    elseif minProfit and a.profit < minProfit then
      small = small + 1
    else
      actions[#actions + 1] = a
      if not a.inferred then guess = false end
    end
  end
  for _, a in ipairs(slow.actions) do add(a) end
  for _, a in ipairs(buys) do add(a) end
  for _, a in pairs(deals) do add(a) end
  P.Rank(actions)
  local caps = { gold = inp.gold, slots = inp.slots }
  local R = P.Fill(actions, caps)
  R.actions, R.caps, R.dropped, R.small, R.guess = actions, caps, dropped, small, #actions > 0 and guess
  return R
end

-- Everything at once. inp: { buys, crafts, de, vendor, stop, chanceOf, knows, deSkill, loop, batch, cut, hours, room,
-- demandOf, haveOf, depositOf, gold, slots, minProfit }.
function P.Build(inp)
  inp = inp or {}
  return P.Finish(P.Slow(inp), inp)
end

-- ## Game-side inputs -------------------------------------------------------------------------------------------

-- The slow inputs of P.Slow from the saved data and the game. opts: { char, range (the craft loop), settings,
-- horizon (P.HORIZONS key), crafts (Crafting.Rows), ah (the resale AH; default Sniper.ResaleAH) }.
-- Stop posting = Results' stop list (Results.StopList: the last 30 days, all characters), the one the item
-- tooltip flags. Also char's recipe
-- filter (Crafting.Knower) and Enchanting skill (Crafting.Skill; 1 when only known able to disenchant, nil when
-- not able); demandOf = your units sold in SellChance's window / its days x the horizon's days (nil without sales);
-- haveOf = Targets.Have (held and listed, every character); depositOf = Verdict.Deposit of a 24 h post at the
-- resale AH (your own last deposit, else the vendor-price formula).
function P.Inputs(db, now, opts)
  opts = opts or {}
  local s, range = opts.settings or db.settings or {}, opts.range or "30d"
  local hours = P.Hours(opts.horizon)
  local SC = A.SellChance
  local stop = A.Results.StopList(db, now).byID
  local ah = opts.ah or A.Sniper.ResaleAH() -- crafts resell where the buys do: sell chance and cut at that one AH
  local build = SC.Build(db, now, ah)
  local chances = {}
  local function chanceOf(id)
    local c = chances[id or false]
    if not c then
      c = SC.Chance(id, { build = build, now = now, hours = hours })
      chances[id or false] = c
    end
    return c
  end
  local okL, loop = false, nil
  if A.Modules.On("crafts") then okL, loop = pcall(A.CraftLoop.Compute, db, range, nil, now) end
  local char = opts.char or U.Char()
  local canDE = type(db.canDE) == "table" and db.canDE[char]
  local deSkill = canDE ~= false and (A.Crafting.Skill(db, char, A.DEDeals.PROFESSION) or (canDE and 1)) or nil
  local V, H = A.Verdict, A.History
  local learned = A.ItemStats.Cached("sa|dep", now, function() return V.LearnedDeposits(db.postings) end)
  local deposits = {}
  local function depositOf(id)
    local d = deposits[id]
    if d == nil then
      d = V.Deposit(learned[id], H and H.VendorPrice and H.VendorPrice(id), V.DEFAULT_DURATION, ah) or false
      deposits[id] = d
    end
    return d or nil
  end
  return {
    crafts = opts.crafts, stop = stop, chanceOf = chanceOf, hours = hours, ignoredItems = db.ignoredItems,
    loop = okL and loop.byID or nil, batch = A.Crafting.Batch(s), cut = U.Cut(ah),
    knows = A.Crafting.Knower(db, char), deSkill = deSkill,
    room = function(id) return A.Targets.Room(db, id, now) end,
    demandOf = function(id)
      local sold = chanceOf(id).sold or 0
      return sold > 0 and sold / SC.WINDOW_DAYS * hours / 24 or nil
    end,
    haveOf = function(id) return A.Targets.Have(db, now)[id] or 0 end,
    depositOf = depositOf,
  }
end

-- One plan refresh. A module that is off adds no rows and its inputs are not computed: crafts, buys
-- (Sniper), disenchant and vendor. opts: P.Inputs' opts with crafts as a function (called only to rebuild the
-- cache), plus gold (copper on hand; nil unknown), buys(hours) -> Sniper.BuyList rows, de() -> DEDeals.Compute rows,
-- vendor() -> VendorDeals.Compute rows and key (the caller's own filters). The slow inputs and actions are cached per
-- data version (A.Data.Memo) and per character, range, hour, horizon, craft batch, resale AH, inventory stamp
-- (Targets' rooms and the crafts' have count what you hold) and key; gold, the amount, reserve, free slots, the buy
-- list and the disenchant and vendor deals are read on every refresh, so a new amount or minimum profit only
-- re-ranks. Returns P.Finish's result plus inputs (this refresh's inputs: caps, hours) and amount (copper the plan
-- may spend; nil = unknown), horizon.
function P.Refresh(db, now, opts)
  local s, char = opts.settings or db.settings or {}, opts.char or U.Char()
  local range, horizon, ah = opts.range or "30d", P.Horizon(s), A.Sniper.ResaleAH()
  local key = table.concat({ "plan", char, tostring(type(range) == "table" and range.start or range), horizon,
    tostring(math.floor(now / 3600)), tostring(A.Crafting.Batch(s)), ah,
    tostring(opts.key), A.Modules.Sig(), A.Inventory.Stamp() }, "|")
  local base = A.Data.Memo(db, key, function()
    local M = A.Modules
    local inp = P.Inputs(db, now, { char = char, range = range, settings = s, horizon = horizon, ah = ah,
      crafts = M.On("crafts") and opts.crafts and opts.crafts() or nil })
    return { inp = inp, slow = P.Slow(inp) }
  end)
  local inp = {}
  for k, v in pairs(base.inp) do inp[k] = v end
  inp.now, inp.reserve, inp.amount, inp.minProfit = now, P.Reserve(s), P.Amount(s, opts.gold), P.MinProfit(s)
  inp.gold, inp.slots = inp.amount, P.FreeSlots(db, char)
  inp.buys = A.Modules.On("sniper") and opts.buys and opts.buys(inp.hours) or nil
  inp.de = A.Modules.On("disenchant") and opts.de and opts.de() or nil
  inp.vendor = A.Modules.On("vendor") and opts.vendor and opts.vendor() or nil
  local R = P.Finish(base.slow, inp)
  R.inputs, R.amount, R.horizon = inp, inp.amount, horizon
  return R
end
