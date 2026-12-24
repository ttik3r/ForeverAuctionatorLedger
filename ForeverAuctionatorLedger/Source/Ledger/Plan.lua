-- Plan (AHL-81, AHL-105, AHL-194, FAL-343): what to do with an amount of gold. Buys, crafts, gear to disenchant and
-- items a vendor pays more for, ranked by expected net per trade (after a fixed cost of time and effort) and filled within the
-- amount. Suggestions only: nothing here buys, crafts or sells, and nothing scans the AH. Pure Lua except P.Inputs,
-- which gathers the game-side inputs. docs/deal-math.md has the formulas and the data behind every constant.
-- Candidates (each { kind, itemID, itemName, link, qty, gold (copper needed now), cost (all the gold the action
-- puts in; gold is less when the materials are on hand), profit (copper if everything sells, after the AH cut),
-- chance (expected share of the units sold within the horizon), deposit (copper a 24 h post of the units puts down;
-- 0 = none), reposts (24 h posts within the horizon), net = chance x (profit + cost) - cost - (1 - chance) x deposit
-- x reposts - trade (expected: an unsold unit is worth nothing at the horizon), trade (copper of time and effort of
-- a purchase, P.TRADE_COST scaled to the amount (P.Limits); 0 for crafts and crates, which buy nothing to resell), ret = net / cost (nil without a cost), days
-- (days the gold is expected to stay tied up, at least 1), slots (free bag slots needed), confidence (high | medium
-- | low), source, why (in the player's language), whyEn (the same in English, the CSV's), parts ({ label, copper }
-- cost lines), sale, cut (copper, set by P.Decorate), target (where a click goes); what the detail panel
-- (PlanDetail.lua) reads, when the feed has it: listed and demand (the market's units listed and sold a day), seenAt
-- (when the Sniper scan saw a buy), trust (the Sniper row's trust, kept by reference), buyAH, sellAH and age (a
-- flip: the AHs and seconds since its price), deSource (a disenchant's yields: "measured" | other) }):
--   buy      the last Sniper scan's buy list (SellChance.BuyList after Trust.Filter), cheapest listing of an item
--            first: each unit resells at the item's safe price (DealMath.SellPrice, buying), and a unit is bought
--            only while its expected profit (its marginal chance to sell) pays for it; a single auction is all or
--            nothing. gold = the units' cost. Then Sniper Recommended deals (SniperPicks.Compute) of the items the
--            current scan did not search (Sniper.Searched) and has no hit of: one unit at the price Auctionator saw
--            (not checked live; a.seen = seconds since it was seen, nil = today; an item ScanDiff saw sold out since
--            is left out), when the marginal rule says it pays; a click opens its Sniper Recommended row, where Scan
--            searches it live
--   craft    profitable crafts (every material priced) of recipes the character knows (Crafting.Knower) whose craft
--            loop (CraftLoop) shows no loss: the product sells at min(safe price, today's price); crafts are added
--            while the next craft's expected profit pays, at most P.CRAFT_MAX (the craft batch without sales of your
--            own); materials on hand need no gold
--   de       Disenchant rows (DEDeals.Compute with plan: deals within a day, or when every material sells) with a
--            fresh price and an item level the character's Enchanting skill can disenchant (DEDeals.SkillNeeded): one
--            item, profit = DE value after the cut - price,
--            chance = the materials' chances weighted by their share of the DE value; the P.DE_LIMIT best
--   vendor   Vendor deals (VendorDeals.Compute) priced under the vendor, with a fresh price: one item, profit = vendor
--            price - price, chance 1 (a vendor always buys), no AH cut, no deposit; the P.VENDOR_LIMIT best
--   merchant an item a merchant sells for gold (MerchantItems.Rows, FAL-689) whose AH value after the cut and deposit
--            beats its unit price: bought at the merchant (whole purchases of its stack size, at most its stock and
--            P.MERCHANT_MAX units) and posted on the AH, the units sold on the market behind every other buy of
--            it, while the next purchase's expected profit pays. Confidence is the market's: the merchant's price is set.
--            Nothing to open (target nil): the merchant is in the world. An item another buy covers is left out
--   cooldown a ready profession cooldown (Cooldowns.Rows: one per group of recipes that share it, per character, with the
--            group's best recipe) of a recipe a character knows whose craft makes money (FAL-455): one craft of the
--            product, priced and sold like a craft (its market, craft loop and sell chance), labelled with the
--            character it is on; a cooldown that is not ready is no action, and an item a shown craft action makes
--            already gets none. A ready cooldown is the plan's first step, ahead of every other action whatever
--            its net (it still obeys the filters and Min profit)
--   crates   Waylaid Crates (Favor.Crates, FAL-455): filling n crates for their Merchant's Favor, worth what that Favor
--            buys: the recipes a vendor sells for Favor (RecipeSources.FavorSinks) that a character can learn and that
--            make money, at the gold they cost without Favor, the Favor in hand buying the first ones. n is the number
--            that leaves the most over the fills and the crates, and only when that is more than nothing. gold = the
--            materials and crates not on hand, chance 1 (a turn-in pays), no deposit. A writ gives reputation, which
--            nothing prices in gold: no writ action
--   flips    Sniper Flips (Blackwater.Flips, FAL-455): an item cheaper on one AH than it resells for on the other, from the
--            14-day medians at each: buy at the cheap AH, sell at the other after its cut, the units that pay on the
--            selling AH's market (never more than the cheap side listed, at most P.FLIP_MAX). Not checked live:
--            the plan only advises, the buying is the player's, by scanning at the buy-side AH. Confidence is the
--            flip row's trust level (no trust = low), so the confidence floor hides the risky ones; the Sniper
--            click opens Sniper > Flips. An item another action already buys is left out
-- Supply and demand (P.UnitChance): the market (ctx.marketOf, DealMath) takes demand units a day; the k-th unit of
-- yours on it (counting what you hold and list, then the crafts in the plan, then the buys) sells within the horizon
-- with DealMath.Marginal, your own sell chance (SellChance) blended in by DealMath.OwnScale. So every unit you add
-- sells less often and the quantity stops where the market is full. An item whose price data cannot be trusted
-- (DealMath.Quality: stale, under 3 days, too volatile, no demand known; under DealMath.MIN_VOLUME listed a day
-- without sales of your own) gets no action and is counted (noData).
-- Items flagged by Results' stop posting are never bought or crafted. One purchase per item: a Sniper hit wins over
-- a disenchant or vendor deal of the item (a Recommended deal counts as a hit), and of those two the better net
-- stays.
-- A purchase (a kind with buys) costing under P.MIN_COST is left out and counted (cheap): its price is noise and its
-- return a rounding error. The price tiers of one commodity are one purchase: they pay one trade and the minimum cost
-- is judged on their sum. An action expected to return under P.MIN_RETURN is dropped (P.Pays): a thinner margin is
-- price noise. An action whose expected net is under the player's minimum (settings.planMinProfit, P.MinProfit: 1g unless set, 0 = none) is
-- left out too. What is left out is counted by reason (P.Finish). Under P.BANKROLL the trade cost, the minimum cost
-- and the default Min profit scale with the amount (P.Limits, FAL-687): a few silver plans copper and silver trades.
-- Rank: ready profession cooldowns first (a transmute is claimed before anything else, whatever its net), then
-- actions that need no gold, then by net per trade, ties by return. Fill: in rank
-- order within the amount (settings.planInvest, else all the gold on hand), at most P.MAX_SHARE of it on
-- one item, and the free bag slots (unknown = no cap); an action that does not fit is skipped and a cheaper one after
-- it may still fill.
-- Filters (settings.planKindsOff, settings.planRisk; P.Filters): the player hides tools (kinds) and actions under a
-- confidence floor. They only filter the computed actions, before Rank and Fill: nothing is priced again, a hidden
-- action still counts in the supply the others sell behind, and the gold it would have taken goes to the next one.
-- What they hide is counted (hidden, kinds in Finish's result). A hidden action still stands for its item: a deal of
-- the same item that loses to a hidden one is shown instead.
local A = FAL
local L = A.L
local U = A.Util
local DM = A.DealMath
local P = {}
A.Plan = P

P.RELIST_DAYS = 30              -- mail keeps an expired auction this long
P.HORIZONS = { quick = { hours = 48, label = L["2 days"] }, week = { hours = 168, label = L["7 days"] } }
P.DEFAULT_HORIZON = "quick"

P.KINDS = {
  buy = { label = L["Buy to resell"], chip = L["Buy"], color = "green", order = 1, tool = "Sniper", module = "sniper", buys = true },
  flips = { label = L["Cross-AH flip"], chip = L["Flips"], color = "green", order = 2, tool = "Sniper", module = "sniper", buys = true },
  craft = { label = L["Craft and sell"], chip = L["Craft"], color = "orange", order = 3, tool = "Crafts", module = "crafts" },
  cooldown = { label = L["Cooldown craft"], chip = L["Cooldown"], color = "orange", order = 4, tool = "Crafts", module = "cooldowns", needs = "crafts" },
  de = { label = L["Buy to disenchant"], chip = L["Disenchant"], color = "green", order = 5, tool = "Disenchant", module = "disenchant", buys = true },
  vendor = { label = L["Buy to vendor"], chip = L["Vendor"], color = "green", order = 6, tool = "Vendor", module = "vendor", buys = true },
  merchant = { label = L["Buy from a merchant"], chip = L["Merchant"], color = "green", order = 8, tool = "Vendor", module = "vendor", buys = true, merchant = true },
  crates = { label = L["Fill crates"], chip = L["Crates"], color = "gold", order = 7, tool = "Crates", module = "crates", needs = "recipes" },
}
P.DE_LIMIT = 20 -- disenchant actions offered, best profit first
P.VENDOR_LIMIT = 20 -- vendor actions offered, best profit first
P.MIN_RETURN = 0.10 -- expected return an action needs to stay in the plan
P.DEFAULT_MIN_PROFIT = 10000 -- expected copper an action needs to stay in the plan unless the player sets Min profit (1g)
P.TRADE_COST = 5000 -- copper of time and effort one purchase costs (search, buy, post): taken off its net (FAL-547)
P.MIN_COST = 5000 -- copper an item's purchase has to cost to be a trade worth the click: the price of a copper-dust listing is noise
P.BANKROLL = 1000000 -- copper: under this amount (100g) the trade cost, the minimum cost and the default Min profit scale with it (FAL-687)
P.WINDOW_UNITS = 7 -- units of its own pace the market takes within an item's selling window (FAL-548)
P.WINDOW_MIN_DAYS, P.WINDOW_MAX_DAYS = 2, 7 -- an item's selling window: 2 days for bulk, a week for the slow
P.BIG_SHARE = 0.5 -- of the amount the one high-conviction action may put on its item, over P.MAX_SHARE (FAL-548)
P.BIG_RETURN = 0.30 -- expected return a high-conviction action needs
P.BIG_GAP = 1.4 -- its resale over the price paid: the market stands that far above the listing
P.BIG_CHANCE = 0.9 -- sell chance it needs (it sells, not just a good price)
P.GONE = "gone" -- P.SeenOf: the item ScanDiff saw sold out since Auctionator's price
P.MAX_SHARE = 0.25 -- of the amount on one item
P.CRAFT_MAX = 50 -- crafts of one recipe
P.CRATE_MAX = 50 -- crates of one kind
P.FLIP_MAX = 20 -- units of one flip
P.MERCHANT_MAX = 100 -- units of one merchant item
P.BLOCKED = { gold = L["over budget"], slots = L["no bag space"], share = L["over a quarter of the amount on one item"] }
-- English, for CSV exports
P.KIND_NAME = { buy = "Buy to resell", flips = "Cross-AH flip", craft = "Craft and sell", cooldown = "Cooldown craft", de = "Buy to disenchant",
  vendor = "Buy to vendor", crates = "Fill crates", merchant = "Buy from a merchant" }
P.BLOCKED_NAME = { gold = "over budget", slots = "no bag space", share = "over a quarter of the amount on one item" }

local DAY = 86400
local LEVEL = { high = 3, medium = 2, low = 1 }

local function num(v) return type(v) == "number" and v == v and v or nil end
local function pct(v) return math.floor((v or 0) * 100 + 0.5) end

-- ## Settings and caps -------------------------------------------------------------------------------------

-- The horizon key of the settings: "quick" (default) or "week".
function P.Horizon(s)
  return (s and s.planHorizon == "week") and "week" or P.DEFAULT_HORIZON
end

function P.Hours(horizon) return P.HORIZONS[horizon or P.DEFAULT_HORIZON].hours end

-- The selling window (hours) of the item of market m: under Quick the days the market takes P.WINDOW_UNITS units at its
-- pace, from P.WINDOW_MIN_DAYS (bulk) to P.WINDOW_MAX_DAYS (about a unit a day: gear, recipes); the Week setting, an
-- item without a known pace and any `hours` of a week keep the setting's hours. A bulk item sells within 2 days at
-- any rate, a slow one needs its week to earn anything (FAL-548).
function P.Window(m, hours)
  local demand = m and m.demand
  if hours >= P.HORIZONS.week.hours or not (demand and demand > 0) then return hours end
  local days = math.ceil(P.WINDOW_UNITS / demand - 1e-9)
  return math.max(P.WINDOW_MIN_DAYS, math.min(P.WINDOW_MAX_DAYS, days)) * 24
end

-- "2 days", "7 days", "4 days": the window of hours.
function P.WindowLabel(hours, L)
  L = L or A.L
  if hours == P.HORIZONS.quick.hours then return L["2 days"] end
  if hours == P.HORIZONS.week.hours then return L["7 days"] end
  return L["%d days"]:format(math.floor(hours / 24 + 0.5))
end

-- The windows of actions as the summary names them: "2 days" when they all have the same one, "2-7 days" for a mix;
-- actions without a window (vendor deals, crates) count for nothing, and none at all gives the label of `hours`.
function P.WindowRange(actions, hours, L)
  L = L or A.L
  local lo, hi
  for _, a in ipairs(actions or {}) do
    if a.hours then lo, hi = math.min(lo or a.hours, a.hours), math.max(hi or a.hours, a.hours) end
  end
  if not lo then return P.WindowLabel(hours, L) end
  if lo == hi then return P.WindowLabel(lo, L) end
  return L["%d-%d days"]:format(math.floor(lo / 24 + 0.5), math.floor(hi / 24 + 0.5))
end

-- The amount typed in Invest (copper), nil when none is set.
function P.Invest(s)
  local v = num(s and s.planInvest)
  return (v and v > 0) and math.floor(v) or nil
end

-- The plan's limits for an amount (copper; nil = unknown): { trade (P.TRADE_COST), minCost (P.MIN_COST), minProfit
-- (P.DEFAULT_MIN_PROFIT) }. Under P.BANKROLL each is scaled by amount / P.BANKROLL, rounded, at least 1c: a trade
-- costs a starting player's time in proportion to what he has, and a copper deal is worth his click. At or over it,
-- and with no amount known, the constants themselves.
function P.Limits(amount)
  amount = num(amount)
  local f = (amount and amount < P.BANKROLL) and math.max(0, amount) / P.BANKROLL or 1
  local function scale(v) return f < 1 and math.max(1, math.floor(v * f + 0.5)) or v end
  return { trade = scale(P.TRADE_COST), minCost = scale(P.MIN_COST), minProfit = scale(P.DEFAULT_MIN_PROFIT) }
end

-- The least expected net (copper) an action needs to stay in the plan: the setting, else the default for the amount
-- (P.Limits(amount).minProfit: P.DEFAULT_MIN_PROFIT at or over P.BANKROLL or with no amount); nil when the player
-- set 0 (no floor).
function P.MinProfit(s, amount)
  local v = num(s and s.planMinProfit)
  if not v or v < 0 then return P.Limits(amount).minProfit end
  return v > 0 and math.floor(v) or nil
end

-- The Plan page's filters from the settings: { off = { [kind] = true } (tools the player turned off; kinds the plan
-- does not know are ignored), risk = "medium" | "high" (the lowest Confidence an action needs; nil = any) }.
function P.Filters(s)
  local off, saved = {}, s and s.planKindsOff
  if type(saved) == "table" then
    for k, v in pairs(saved) do if v == true and P.KINDS[k] then off[k] = true end end
  end
  local risk = s and s.planRisk
  return { off = off, risk = (risk == "medium" or risk == "high") and risk or nil }
end

-- True when the tool of a kind is available: its module is on, and the module of another tool it reads (KINDS' needs).
function P.KindOn(k)
  local d = P.KINDS[k]
  return A.Modules.On(d.module) and (not d.needs or A.Modules.On(d.needs))
end

-- True when a filter hides something by its setting: a confidence floor is set or a tool is off (of a module that is on:
-- a tool of a module that is off has no chip to turn on again).
function P.FiltersOn(f)
  if not f then return false end
  if f.risk ~= nil then return true end
  for k in pairs(f.off) do
    if P.KindOn(k) then return true end
  end
  return false
end

-- Copper to spend when no amount is typed: all the gold on hand; nil when the gold is unknown.
function P.Budget(gold)
  gold = num(gold)
  if not gold then return nil end
  return math.max(0, math.floor(gold))
end

-- The amount the plan may spend: the typed Invest amount, else the budget; nil = unknown (no cap).
function P.Amount(s, gold)
  return P.Invest(s) or P.Budget(gold)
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

-- How far an item's market can be trusted: your own sell chance's confidence when you sold it, else medium for a
-- steady price (log volatility under 0.25) over 7 days or more, else low.
function P.MarketLevel(m)
  if m.own then return P.Level(m.own.confidence) end
  local q = m.q or {}
  return (q.sigma or 1) < 0.25 and (q.days or 0) >= 7 and "medium" or "low"
end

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
-- The expected net and return of an action from its trade, chance, profit, cost and deposits.
local function value(a)
  a.net = a.chance * (a.profit + a.cost) - a.cost - (1 - a.chance) * a.deposit * a.reposts - a.trade
  a.ret = a.cost > 0 and a.net / a.cost or nil
end
-- ctx.trade: the trade cost of a purchase (P.Limits; nil = P.TRADE_COST).
local function action(a, ctx, cut)
  a.deposit, a.reposts = a.deposit or 0, a.reposts or 1
  a.trade = P.KINDS[a.kind].buys and (ctx.trade or P.TRADE_COST) or 0
  value(a)
  a.days = math.max(1, a.days or 1)
  return P.Decorate(a, cut or ctx.cut)
end

-- Copper a 24 h post of one unit of itemID puts down (ctx.depositOf), 0 when unknown.
local function depositOf(ctx, itemID)
  return ctx.depositOf and ctx.depositOf(itemID) or 0
end

-- True when an action's expected return reaches P.MIN_RETURN (an action without a cost always does).
function P.Pays(a) return a.ret == nil or a.ret >= P.MIN_RETURN end

-- Why the plan leaves an action out: "cheap" (a purchase under P.MIN_COST: noise), "dropped" (its return is under
-- P.MIN_RETURN) or "small" (its expected net is under minProfit); nil when it stands. minCost: the scaled minimum
-- (P.Limits), P.MIN_COST when nil. P.Finish applies it.
function P.LeftOut(a, minProfit, minCost)
  if P.KINDS[a.kind].buys and (a.itemCost or a.cost) < (minCost or P.MIN_COST) then return "cheap" end
  if not P.Pays(a) then return "dropped" end
  if minProfit and a.net < minProfit then return "small" end
  return nil
end

local function unitsText(v) return v < 10 and string.format("%.1f", v) or tostring(math.floor(v + 0.5)) end

-- Chance the k-th unit of yours on m's market sells within hours: DealMath.Marginal at the market's demand, with your
-- own sell chance (m.own) blended in (DealMath.OwnScale).
function P.UnitChance(m, k, hours)
  return DM.OwnScale(DM.Marginal(m.demand, hours / 24, k, m.listed), m, hours / 24)
end

-- Counts item id once in counts.noData (counts.seen holds the items already counted). Returns nothing.
local function countOnce(c, id)
  c.seen = c.seen or {}
  if not c.seen[id] then c.seen[id] = true; c.noData = (c.noData or 0) + 1 end
end

-- The market of itemID for an action, or nil after counting the item once in ctx.counts.noData. buying: a buy at
-- today's price, which a flood of new listings (DealMath's flooded) makes the new price rather than a dip.
local function market(ctx, id, buying)
  local m = ctx.marketOf and ctx.marketOf(id)
  if m and m.ok and not (buying and m.q and m.q.flooded) then return m end
  if ctx.counts then countOnce(ctx.counts, id) end
  return nil
end

-- Units of an item to buy at price (at most units, the k-th you add after k units already on the market) while the
-- unit's expected profit pays: returns the count, the sum of their sell chances and of their expected profits. A
-- single auction (single) is all or nothing: every unit counts even when a late one does not pay.
local function marginalUnits(m, hours, price, units, single, k, sellNet, dep)
  local n, sold, ev = 0, 0, 0
  for j = 1, units do
    local p = P.UnitChance(m, k + j, hours)
    local e = DM.EV(1, p, sellNet, price, dep, hours / 24)
    if e < 0 and not single then break end
    n, sold, ev = j, sold + p, ev + e
  end
  return n, sold, ev
end

-- Counts item id once in counts.dropped (no unit pays); counts.seen holds the items already counted.
local function countDropped(counts, id)
  counts.seen = counts.seen or {}
  if not counts.seen[id] then
    counts.seen[id] = true
    counts.dropped = (counts.dropped or 0) + 1
  end
end

-- The buy action of n units of id sold on market m: p = { n, sold (sum of the units' sell chances), cost, sellNet,
-- dep (deposit per unit), link, itemName, source, seen, confidence, target, whyIn(L) }.
local function buyAction(ctx, m, id, hours, cut, p)
  local n, chance = p.n, p.sold / p.n
  return action({ kind = p.kind or "buy", itemID = id, link = p.link, itemName = p.itemName, qty = n,
    gold = p.cost, cost = p.cost, profit = p.sellNet * n - p.cost, chance = chance, slots = 1, source = p.source,
    seen = p.seen, deposit = math.floor(p.dep * n + 0.5), reposts = hours / 24, days = math.min(hours / 24, n / m.demand), hours = hours,
    confidence = p.confidence,
    parts = { { L["%d at %s"]:format(n, U.CoinsShort(math.floor(p.cost / n + 0.5))), p.cost } },
    listed = m.listed, demand = m.demand, seenAt = p.seenAt, trust = p.trust,
    target = p.target, why = p.whyIn(L), whyEn = p.whyIn(A.EN) }, ctx, cut)
end

-- Buy list rows (SellChance.BuyList, after Trust.Filter). ctx: { stop, hours, cut, marketOf (itemID -> P.Inputs'
-- market), haveOf (itemID -> units you hold and list), queued ({ [itemID] = units the plan already puts on the market
-- before these buys }: the kept buys add theirs), keep(action) -> whether the plan takes it (nil = every one),
-- depositOf (itemID -> deposit per unit of a 24 h post; nil = none known), counts ({ noData, dropped }) }; a hit's own
-- cut (its resale AH) wins over ctx.cut. A row the buy list gave no units (outside its budget) is left out. Returns
-- every buy action, kept or not.
function P.FromBuys(rows, ctx)
  local out, stop, hours = {}, ctx.stop or {}, ctx.hours or P.Hours()
  local queued, counts = ctx.queued or {}, ctx.counts or {}
  local list = {}
  for _, r in ipairs(rows or {}) do
    if r.itemID and (r.score or 0) > 0 and r.unitPrice and not stop[r.itemID] and not (num(r.units) and r.units < 1) then
      list[#list + 1] = r
    end
  end
  -- an item's cheapest listing first: the units it adds sell before the dearer ones'
  table.sort(list, function(a, b)
    if a.itemID ~= b.itemID then return a.itemID < b.itemID end
    return a.unitPrice < b.unitPrice
  end)
  local built, pend = {}, {} -- items with a buy action, and the units those add to the queue before the next tier's
  for _, r in ipairs(list) do
    local id = r.itemID
    local m = market(ctx, id, true)
    if m then
      local hours = m.hours or hours -- the item's own selling window
      local cut = r.cut or ctx.cut
      local sellNet = A.Market.AfterCut(m.buySell, nil, cut)
      local dep = depositOf(ctx, id)
      local k = (ctx.haveOf and ctx.haveOf(id) or 0) + (queued[id] or 0) + (pend[id] or 0)
      local units = (num(r.units) and r.units > 0) and r.units or (num(r.qty) or 1)
      local single = not r.commodity and r.buyout
      local price = single and r.buyout / units or r.unitPrice
      local n, sold, ev = marginalUnits(m, hours, price, units, single, k, sellNet, dep)
      if n == 0 or ev < 0 then
        if not built[id] then countDropped(counts, id) end
      else
        local cost = single and r.buyout or r.unitPrice * n
        local trust = r.trustLevel or (r.trust and r.trust.level)
        local a = buyAction(ctx, m, id, hours, cut, { n = n, sold = sold, cost = cost, sellNet = sellNet, dep = dep,
          link = r.link, itemName = r.itemName, source = "sniper", confidence = lower(P.MarketLevel(m), P.Level(trust)),
          seenAt = r.seenAt, trust = r.trust,
          target = { kind = "hit", itemID = id, auctionID = r.auctionID, commodity = r.commodity },
          whyIn = function(L)
            return L["Resells net %s · %s a day of %s listed%s"]:format(
              U.CoinsShort(sellNet), unitsText(m.demand), m.listed or 0,
              trust and L[" · trust %s"]:format((L == A.EN and trust or U.ConfText(trust)) .. (r.trustScore and (" " .. r.trustScore) or "")) or "")
          end })
        a.tier = r.commodity and true or nil
        out[#out + 1] = a
        built[id], pend[id] = true, (pend[id] or 0) + n
      end
    end
  end
  -- The price tiers of one commodity are one search and one buy: the first tier the plan takes pays the trade, the
  -- others none, and the minimum cost is judged on the tiers together (a.itemCost).
  local total, paid = {}, {}
  for _, a in ipairs(out) do
    if a.tier then total[a.itemID] = (total[a.itemID] or 0) + a.cost end
  end
  for _, a in ipairs(out) do
    local id = a.itemID
    if a.tier then
      a.itemCost = total[id]
      if paid[id] then a.trade = 0; value(a) end
    end
    if not ctx.keep or ctx.keep(a) then
      paid[id] = paid[id] or a.tier
      queued[id] = (queued[id] or 0) + a.qty
    end
  end
  return out
end

-- Sniper Recommended rows (SniperPicks.Compute: itemID, current = the lowest price Auctionator saw today, ...) as buy
-- actions, one per item: one unit at that price, not checked live. Auctionator keeps the lowest price and the units
-- listed, not how many of them sit at that price, so a pick is the one listing it saw; the live search shows the
-- rest. ctx: FromBuys' plus skip ({ [itemID] = true }: items with a live hit or that the current scan searched) and
-- seenOf(itemID) -> seconds since the price was seen (nil = today; P.GONE = ScanDiff saw it sold out since: left
-- out). An item whose market cannot be trusted or is flooded is left out (counts.noData); one where the unit does
-- not pay counts in counts.dropped. Returns every pick action, kept or not.
function P.FromPicks(rows, ctx)
  local out, stop, skip, hours = {}, ctx.stop or {}, ctx.skip or {}, ctx.hours or P.Hours()
  local queued, counts = ctx.queued or {}, ctx.counts or {}
  for _, r in ipairs(rows or {}) do
    local id, price = r.itemID, num(r.current)
    local seen = id and ctx.seenOf and ctx.seenOf(id) or nil
    if id and price and price > 0 and not stop[id] and not skip[id] and seen ~= P.GONE then
      local m = market(ctx, id, true)
      if m then
        local hours = m.hours or hours
        local sellNet = A.Market.AfterCut(m.buySell, nil, ctx.cut)
        local dep = depositOf(ctx, id)
        local k = (ctx.haveOf and ctx.haveOf(id) or 0) + (queued[id] or 0)
        local n, sold, ev = marginalUnits(m, hours, price, 1, false, k, sellNet, dep)
        if n == 0 or ev < 0 then
          countDropped(counts, id)
        else
          local a = buyAction(ctx, m, id, hours, ctx.cut, { n = n, sold = sold, cost = price * n, sellNet = sellNet,
            dep = dep, link = r.link, itemName = r.itemName, source = "picks", seen = seen,
            confidence = "low", target = { kind = "pick", itemID = id },
            whyIn = function(L)
              return L["Lead from Auctionator's scan %s · not checked live, run Scan first · resells net %s · %s a day of %s listed"]:format(
                seen and L["%sh ago"]:format(math.floor(seen / 3600)) or L["today"],
                U.CoinsShort(sellNet), unitsText(m.demand), m.listed or 0)
            end })
          out[#out + 1] = a
          if not ctx.keep or ctx.keep(a) then queued[id] = (queued[id] or 0) + n end
        end
      end
    end
  end
  return out
end

-- Crafting rows (Crafting.Rows: recipeID, recipe, itemID, itemName, cost, canCraft). ctx: { stop, ignoredItems,
-- loop = CraftLoop byID ({ [itemID] = { made, sold, profit } }), batch (crafts), knows(recipeID, recipe) -> boolean
-- (nil = every recipe), marketOf, hours, cut, haveOf(itemID) -> units you hold and list, depositOf, counts }. The
-- product sells at the market's sell price (min(safe, today's)); crafts are added while the next one's expected profit
-- is positive, at most P.CRAFT_MAX, the batch without sales of your own.
function P.FromCrafts(rows, ctx)
  local out, stop, loop, hours = {}, ctx.stop or {}, ctx.loop or {}, ctx.hours or P.Hours()
  local batch = math.max(1, num(ctx.batch) or 5)
  local marks = ctx.ignoredItems
  for _, r in ipairs(rows or {}) do
    local id = r.itemID
    local cost = num(r.cost)
    local l = loop[id]
    local lp = l and num(l.profit)
    if id and cost and not (marks and marks[id] ~= nil) and not stop[id] and not (lp and lp <= 0)
      and not (ctx.knows and not ctx.knows(r.recipeID, r.recipe or {})) then
      local m = market(ctx, id)
      local per = num(r.recipe and r.recipe.q) or 1
      local sellNet = m and A.Market.AfterCut(m.sell, nil, ctx.cut)
      if m and sellNet * per > cost then
        local hours = m.hours or hours
        local reposts = hours / 24
        local most = m.own and P.CRAFT_MAX or math.min(P.CRAFT_MAX, batch)
        local have = ctx.haveOf and ctx.haveOf(id) or 0
        local dep = depositOf(ctx, id)
        local n, sold = 0, 0
        while n < most do
          local ev, s = -cost, 0
          for j = 1, per do
            local p = P.UnitChance(m, have + n * per + j, hours)
            s, ev = s + p, ev + DM.EV(1, p, sellNet, 0, dep, reposts)
          end
          if ev < 0 then break end
          n, sold = n + 1, sold + s
        end
        if n >= 1 then
          local held = math.min(n, math.max(0, num(r.canCraft) or 0))
          local buyN = n - held
          local profit = sellNet * per - cost
          local chance = sold / (n * per)
          local function whyIn(L)
            return L["+%s per craft · %s · %s · market takes %s a day, you have %d"]:format(U.CoinsShort(math.floor(profit + 0.5)),
              held > 0 and L["%s of %s from your materials"]:format(held, n) or L["materials %s each"]:format(U.CoinsShort(cost)),
              lp and L["made %d, sold %d"]:format(l.made or 0, l.sold or 0) or L["no crafts recorded yet"],
              unitsText(m.demand), have)
          end
          out[#out + 1] = action({ kind = "craft", itemID = id, link = r.link, itemName = r.itemName, qty = n, units = n * per,
            gold = cost * buyN, cost = cost * n, profit = profit * n, chance = chance, slots = 1, source = "crafts",
            listed = m.listed, demand = m.demand, hours = hours,
            deposit = math.floor(dep * n * per + 0.5), reposts = reposts, days = math.min(hours / 24, n * per / m.demand),
            confidence = lp and P.MarketLevel(m) or "low",
            parts = { { held > 0 and L["Materials, %d of %d on hand"]:format(held, n) or L["Materials"], cost * n } },
            target = { kind = "craft", recipeID = r.recipeID, itemID = id },
            why = whyIn(L), whyEn = whyIn(A.EN) }, ctx)
        end
      end
    end
  end
  return out
end

-- Disenchant deals (DEDeals.Compute rows: key, itemID, itemName, link, ilvl, quality, price, de, profit, source, mats =
-- { { id, chance, qty, price (nil: untrusted) } }, stale). ctx: { skill (the character's Enchanting skill; nil = cannot
-- disenchant), marketOf, haveOf, hours, cut, counts, queued ({ [itemID] = units the plan already puts on the market }:
-- the kept deals add their yields), keep(action) -> whether the plan takes it (nil = every one) }. The action's profit
-- is what the materials bring after the cut when every unit sells (row.de already weighs each by its sell chance: the
-- action's chance does that here). A material sells with the chance of its expected units on top of what you hold,
-- what the plan already lists of it and what the kept deals before this one yield of it (no trusted market: 0), so
-- buys and deals share the material's demand; the action's chance is the materials' weighted by their share of the DE
-- value, and a deal without one material on a trusted market is counted once in counts.noData. At most P.DE_LIMIT
-- kept, in the rows' order (best profit first).
function P.FromDE(rows, ctx)
  local out, hours, skill, queued = {}, ctx.hours or P.Hours(), ctx.skill, ctx.queued or {}
  if not skill then return out end
  local DD = A.DEDeals
  for _, r in ipairs(rows or {}) do
    if #out >= P.DE_LIMIT then break end
    local need = DD.SkillNeeded(r.ilvl, r.quality)
    if r.itemID and num(r.price) and r.price > 0 and not r.stale and need and need <= skill then
      local w, sum, conf, best, known, yields, rev, bestH = 0, 0, nil, 0, false, {}, 0, hours -- bestH: the window of the biggest material
      for _, mat in ipairs(r.mats or {}) do
        local u = (mat.chance or 0) * (mat.qty or 0)
        local share = u * (mat.price or 0)
        if share > 0 then
          rev = rev + u * A.Market.AfterCut(mat.price, r.ah, ctx.cut)
          local m = ctx.marketOf and ctx.marketOf(mat.via or mat.id) -- an essence sold as its other size sells on that market
          local c, mh = 0, m and m.hours or hours
          if m and m.ok then
            local have = (ctx.haveOf and ctx.haveOf(mat.id) or 0) + (queued[mat.id] or 0)
            yields[mat.id] = (yields[mat.id] or 0) + u
            c = DM.OwnScale((DM.Sold(m.demand, mh / 24, have + u, m.listed) - DM.Sold(m.demand, mh / 24, have, m.listed)) / u, m, mh / 24)
            known = true
          end
          w, sum = w + share * c, sum + share
          if share > best then best, conf, bestH = share, m and m.ok and P.MarketLevel(m) or "low", mh end
        end
      end
      local profit = math.floor(rev) - r.price
      if not known then
        if ctx.counts then countOnce(ctx.counts, r.itemID) end
      elseif profit > 0 then
        local chance = w / sum
        local function whyIn(L)
          return L["Materials net %s (%s) · needs Enchanting %d, you have %d"]:format(
            U.CoinsShort(math.floor(rev)), DD.SourceText(r, L), need, skill)
        end
        local a = action({ kind = "de", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = 1,
          gold = r.price, cost = r.price, profit = profit, chance = chance, slots = 1, source = "disenchant", deSource = r.source,
          days = (bestH / 24) * (1 - chance), hours = bestH,
          confidence = r.source == "measured" and conf or "low",
          parts = { { L["1 at %s"]:format(U.CoinsShort(r.price)), r.price } },
          target = { kind = "de", key = r.key, itemID = r.itemID },
          why = whyIn(L), whyEn = whyIn(A.EN) }, ctx)
        if not ctx.keep or ctx.keep(a) then
          out[#out + 1] = a
          for id, u in pairs(yields) do queued[id] = (queued[id] or 0) + u end
        end
      end
    end
  end
  return out
end

-- Vendor deals (VendorDeals.Compute rows: key, itemID, itemName, link, kind, price, vendor, profit, stale): the
-- "under" rows with a fresh price and a profit, at most P.VENDOR_LIMIT, in the rows' order (best profit first).
-- ctx: { trade } (nil = P.TRADE_COST).
function P.FromVendor(rows, ctx)
  local out = {}
  for _, r in ipairs(rows or {}) do
    if #out >= P.VENDOR_LIMIT then break end
    if r.kind == "under" and r.itemID and num(r.price) and r.price > 0 and (num(r.profit) or 0) > 0 and not r.stale then
      local function whyIn(L)
        return L["Vendor %s, AH %s · no deposit"]:format(U.CoinsShort(r.vendor or 0), U.CoinsShort(r.price))
      end
      out[#out + 1] = action({ kind = "vendor", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = 1,
        gold = r.price, cost = r.price, profit = r.profit, chance = 1, slots = 1, source = "vendor", confidence = "high",
        parts = { { L["1 at %s"]:format(U.CoinsShort(r.price)), r.price } },
        target = { kind = "vendor", key = r.key, itemID = r.itemID },
        why = whyIn(L), whyEn = whyIn(A.EN) }, ctx or {})
    end
  end
  return out
end

-- Merchant items (MerchantItems.Rows: itemID, npc, name (the merchant's), zone, price (copper of one unit), stack, stock
-- (purchases left; nil = unlimited)) as buy actions (kind merchant, FAL-689): whole purchases of the stack while the next
-- one's expected profit pays (the marginal rule of the buys), at most the stock and P.MERCHANT_MAX units; each unit sells
-- at the market's sell price (min(safe, today's)) after the cut, behind what you hold and the plan queues. ctx: FromBuys'
-- (stop, ignoredItems, hours, cut, marketOf, haveOf, queued, depositOf, counts, keep) plus skip ({ [itemID] = true }:
-- items another action buys). Returns every merchant action, kept or not.
function P.FromMerchant(rows, ctx)
  local out, stop, skip, hours = {}, ctx.stop or {}, ctx.skip or {}, ctx.hours or P.Hours()
  local queued, counts, ignored = ctx.queued or {}, ctx.counts or {}, ctx.ignoredItems or {}
  for _, r in ipairs(rows or {}) do
    local id, price, stack = r.itemID, num(r.price), math.max(1, num(r.stack) or 1)
    if id and price and price > 0 and not stop[id] and not skip[id] and not ignored[id] then
      local m = market(ctx, id)
      if m then
        local hours = m.hours or hours
        local sellNet = A.Market.AfterCut(m.sell, nil, ctx.cut)
        local dep = depositOf(ctx, id)
        local k = (ctx.haveOf and ctx.haveOf(id) or 0) + (queued[id] or 0)
        local cap = math.min(P.MERCHANT_MAX, num(r.stock) and r.stock * stack or P.MERCHANT_MAX)
        local n, sold = 0, 0
        while n + stack <= cap do
          local dn, ds, de = marginalUnits(m, hours, price, stack, true, k + n, sellNet, dep)
          if de <= 0 then break end
          n, sold = n + dn, sold + ds
        end
        if n == 0 then
          countDropped(counts, id)
        else
          local a = buyAction(ctx, m, id, hours, ctx.cut, { kind = "merchant", n = n, sold = sold, cost = math.floor(price * n + 0.5),
            sellNet = sellNet, dep = dep, source = "merchant", confidence = P.MarketLevel(m),
            whyIn = function(L)
              return L["%s sells it at %s each · resells net %s · %s a day of %s listed"]:format(
                r.zone and L["%s (%s)"]:format(r.name or L["a merchant"], r.zone) or (r.name or L["a merchant"]), U.CoinsShort(math.floor(price + 0.5)),
                U.CoinsShort(sellNet), unitsText(m.demand), m.listed or 0)
            end })
          a.merchant, a.zone, a.npc = r.name, r.zone, r.npc
          out[#out + 1] = a
          if not ctx.keep or ctx.keep(a) then queued[id] = (queued[id] or 0) + n end
        end
      end
    end
  end
  return out
end

-- Ready profession cooldowns (Cooldowns.Rows' known rows: char, name (the group's best recipe), itemID (its product),
-- ready, readyAt, cost, units (the product's units per craft), reagents, profit (per craft, after the cut)) as craft
-- actions: one craft of the product on that character, when the craft makes money at Crafts' own prices and again at the
-- market's (the product sells at min(safe price, today's price), as a craft does). A cooldown that is not ready gives
-- none, unless ctx.readyBy (seconds) is set and it is ready by then: its action carries readyAt, and P.Finish leaves it
-- out until then (the plan's cache lives an hour). ctx: FromCrafts' (stop, ignoredItems, loop, marketOf, haveOf,
-- depositOf, hours, cut, counts) plus queued ({ [itemID] = units the plan already puts on the market }: the cooldown
-- crafts add theirs), readyBy. Returns every cooldown action.
function P.FromCooldowns(rows, ctx)
  local out, stop, loop, hours = {}, ctx.stop or {}, ctx.loop or {}, ctx.hours or P.Hours()
  local marks, queued = ctx.ignoredItems, ctx.queued or {}
  local chars, seen = {}, {}
  for _, r in ipairs(rows or {}) do
    if r.char and not seen[r.char] then seen[r.char] = true; chars[#chars + 1] = r.char end
  end
  for _, r in ipairs(rows or {}) do
    local id, cost = r.itemID, num(r.cost)
    local l = id and loop[id]
    local lp = l and num(l.profit)
    local soon = not r.ready and ctx.readyBy and num(r.readyAt) and r.readyAt <= ctx.readyBy
    if r.kind == "known" and (r.ready or soon) and id and cost and (num(r.profit) or 0) > 0
      and not (marks and marks[id] ~= nil) and not stop[id] and not (lp and lp <= 0) then
      local m = market(ctx, id)
      local per = num(r.units) or 1
      local sellNet = m and A.Market.AfterCut(m.sell, nil, ctx.cut)
      if m and sellNet * per > cost then
        local hours = m.hours or hours
        local reposts = hours / 24
        local have = ctx.haveOf and ctx.haveOf(id) or 0
        local dep = depositOf(ctx, id)
        local ev, sold = -cost, 0
        for j = 1, per do
          local p = P.UnitChance(m, have + (queued[id] or 0) + j, hours)
          sold, ev = sold + p, ev + DM.EV(1, p, sellNet, 0, dep, reposts)
        end
        if ev >= 0 then
          local onHand = type(r.reagents) == "table" and #r.reagents > 0
          for _, e in ipairs(onHand and r.reagents or {}) do
            if (ctx.haveOf and ctx.haveOf(e[1]) or 0) < (e[2] or 1) then onHand = false; break end
          end
          local profit, chance = sellNet * per - cost, sold / per
          local who = A.Inventory.ShortName(r.char, chars)
          local function whyIn(L)
            return L["Cooldown ready on %s: "]:format(r.char) .. L["+%s per craft · %s · %s · market takes %s a day, you have %d"]:format(
              U.CoinsShort(math.floor(profit + 0.5)),
              onHand and L["%s of %s from your materials"]:format(1, 1) or L["materials %s each"]:format(U.CoinsShort(cost)),
              lp and L["made %d, sold %d"]:format(l.made or 0, l.sold or 0) or L["no crafts recorded yet"],
              unitsText(m.demand), have)
          end
          local a = action({ kind = "cooldown", itemID = id, itemName = L["%s on %s"]:format(r.name, who), qty = 1, units = per,
            gold = onHand and 0 or cost, cost = cost, profit = profit, chance = chance, slots = 1, source = "cooldowns",
            listed = m.listed, demand = m.demand, hours = hours,
            deposit = math.floor(dep * per + 0.5), reposts = reposts, days = math.min(hours / 24, per / m.demand),
            confidence = lp and P.MarketLevel(m) or "low",
            parts = { { onHand and L["Materials, %d of %d on hand"]:format(1, 1) or L["Materials"], cost } },
            target = { kind = "cooldown", itemID = id, char = r.char, name = r.name, key = r.char .. "|" .. tostring(r.name) },
            why = whyIn(L), whyEn = whyIn(A.EN) }, ctx)
          a.readyAt = soon and r.readyAt or nil
          out[#out + 1] = a
          if not soon then queued[id] = (queued[id] or 0) + per end -- a craft not ready yet is no supply for the next one
        end
      end
    end
  end
  return out
end

-- The Merchant's Favor sinks of P.FromCrates from RecipeSources.LearnRows (with RecipeSources.FavorRate as favor): the
-- recipes a vendor sells for Favor that a character can learn now and that make money, worth the gold they cost on the
-- AH (a recipe with no AH price is left out). { { itemID, favor, gold } }, the most gold per Favor first.
function P.FavorSinks(learn)
  local out = {}
  for _, r in ipairs(learn or {}) do
    if r.status == "can" and num(r.favor) and r.favor > 0 and num(r.ah) and r.ah > 0 and (num(r.profit) or 0) > 0 then
      out[#out + 1] = { itemID = r.itemID, favor = r.favor, gold = r.ah }
    end
  end
  table.sort(out, function(a, b)
    local ra, rb = a.gold / a.favor, b.gold / b.favor
    if ra ~= rb then return ra > rb end
    return a.itemID < b.itemID
  end)
  return out
end

-- Waylaid Crates (Favor.Crates rows, cheapest gold per Favor first: crateID, best (the cheapest priced bundle: itemID,
-- qty), fill, cratePrice, owned, favor, favorSource) as actions that fill n of one crate for its Merchant's Favor.
-- The Favor is worth what it buys: ctx.sinks (P.FavorSinks: { favor, gold } best gold per Favor first) are bought in
-- that order, the Favor in hand (ctx.favorHeld) the first ones, a recipe counting once its whole Favor is there.
-- n = the crates (up to P.CRATE_MAX: the ones you hold plus as many as the crate's price lets you buy) that leave the
-- most gold over the fills and the crates (the empty crate at its AH price, held or bought), only when that is more
-- than nothing; the Favor of a kept action is spoken for, so the next crate fills what is left. ctx: sinks, favorHeld,
-- haveOf(itemID) -> units you hold (the bundle's items on hand need no gold), skip ({ [itemID] = true }: crates a
-- purchase of the plan covers already), keep(action) -> whether the plan takes it. Returns every crate action, kept or not.
function P.FromCrates(rows, ctx)
  local out, sinks = {}, ctx.sinks or {}
  if #sinks == 0 then return out end
  local cum, total = {}, 0
  for i, s in ipairs(sinks) do total = total + s.favor; cum[i] = total end
  local function worth(f)
    local g = 0
    for i, s in ipairs(sinks) do
      if cum[i] > f then break end
      g = g + s.gold
    end
    return g
  end
  local used = math.max(0, num(ctx.favorHeld) or 0)
  for _, r in ipairs(rows or {}) do
    local favor, fill = num(r.favor), num(r.fill)
    if favor and favor > 0 and fill and r.best and not (ctx.skip and ctx.skip[r.crateID]) then
      local price, owned = num(r.cratePrice), r.owned or 0
      local per = fill + (price or 0)
      local most = math.min(P.CRATE_MAX, owned + (price and P.CRATE_MAX or 0), math.ceil((total - used) / favor - 1e-9))
      local base, n, over = worth(used), nil, 0
      for k = 1, most do
        local p = worth(used + k * favor) - base - k * per
        if p > over then n, over = k, p end
      end
      if n then
        local fills = r.best.itemID and ctx.haveOf and math.floor((ctx.haveOf(r.best.itemID) or 0) / r.best.qty) or 0
        local gold = math.max(0, n - fills) * fill + math.max(0, n - owned) * (price or 0)
        local value = worth(used + n * favor) - base
        local est = r.favorSource == "estimate"
        local id = r.crateID
        local c = A.CrateData and A.CrateData.CRATES[id]
        local function whyIn(L)
          return L["Fill %s each · %d Favor%s worth %s · buys recipes you can learn that cost more on the AH"]:format(
            U.CoinsShort(math.floor(per + 0.5)), n * favor, est and L[" (est.)"] or "", U.CoinsShort(value))
        end
        -- the name without "Waylaid Crate:" (the Action column says it): a crate's full name is wider than the Item column
        local name = A.Market.NameOf(id) or (c and (A.CrateData.TIERS[c.tier] .. " " .. c.kind)) or nil
        local a = action({ kind = "crates", itemID = id, itemName = name and name:gsub("^Waylaid Crate:%s*", "") or nil,
          qty = n, gold = gold, cost = n * per, profit = value - n * per, chance = 1, slots = gold > 0 and 1 or 0, source = "crates",
          days = 1, confidence = est and "low" or "medium",
          parts = price and { { L["Materials"], n * fill }, { L["Crate"], n * price } } or { { L["Materials"], n * fill } },
          target = { kind = "crate", itemID = id }, why = whyIn(L), whyEn = whyIn(A.EN) }, {}) -- a turn-in has no AH cut
        out[#out + 1] = a
        if not ctx.keep or ctx.keep(a) then used = used + n * favor end
      end
    end
  end
  return out
end

-- Cross-AH flips (Blackwater.Flips rows: key, itemID, dir, buyAH, sellAH, buy, sell, afterCut, cut, listed, trust): buy at the
-- cheap AH, sell on the other. The units sell on the selling AH's market (ctx.marketAt(itemID, sellAH), P.Inputs'): the
-- first unit that pays up to the units the cheap side listed (1 when unknown, at most P.FLIP_MAX), each priced at the
-- lower of the row's median after the cut and the market's price after it. The price is an earlier scan's, not checked
-- live. ctx: FromBuys' (stop, ignoredItems, haveOf, queued, hours, depositOf, counts, keep) plus resaleAH (where what you hold
-- and queued resells: a flip selling at the other AH has none of that supply) and skip ({ [itemID] = true }:
-- items another action buys). Confidence is the row's trust level, low without trust. Returns every flip action.
function P.FromFlips(rows, ctx)
  local out, stop, skip, hours = {}, ctx.stop or {}, ctx.skip or {}, ctx.hours or P.Hours()
  local queued, counts, ignored = ctx.queued or {}, ctx.counts or {}, ctx.ignoredItems or {}
  local flipped = {} -- units of each item the flips queue to sell at each AH
  local function ahText(L, ah) return ah == "blackwater" and L["Blackwater"] or L["faction AH"] end
  for _, r in ipairs(rows or {}) do
    local id = r.itemID
    if id and not stop[id] and not skip[id] and not ignored[id] and num(r.buy) and r.buy > 0 and num(r.afterCut) then
      local m = ctx.marketAt and ctx.marketAt(id, r.sellAH)
      if not (m and m.ok) then
        countOnce(counts, id)
      else
        local hours = m.hours or hours
        local sellNet = math.floor(math.min(r.afterCut, A.Market.AfterCut(m.buySell, nil, r.cut)))
        local price = math.floor(r.buy + 0.5)
        local dep = depositOf(ctx, id)
        -- the supply at the selling AH: what you hold and the crafts and buys queued (they resell at the resale AH, so only
        -- count there) and the flips already queued to sell at it
        local own = r.sellAH .. "|" .. id
        local k = (ctx.resaleAH == r.sellAH and ((ctx.haveOf and ctx.haveOf(id) or 0) + (queued[id] or 0)) or 0) + (flipped[own] or 0)
        local units = math.min(P.FLIP_MAX, (num(r.listed) and r.listed >= 1) and math.floor(r.listed) or 1)
        local n, sold, ev = marginalUnits(m, hours, price, units, false, k, sellNet, dep)
        if n == 0 or ev < 0 then
          countDropped(counts, id)
        else
          local trust = r.trust and r.trust.level
          local cost = price * n
          local function whyIn(L)
            return L["Earlier scans, not checked live · buy at %s, resell at %s, net %s%s"]:format(
              ahText(L, r.buyAH), ahText(L, r.sellAH), U.CoinsShort(sellNet),
              r.trust and L[" · trust %s"]:format((L == A.EN and trust or U.ConfText(trust)) .. " " .. r.trust.score) or "")
          end
          local a = action({ kind = "flips", itemID = id, itemName = A.Market.NameOf(id) or L["Item %s"]:format(id), qty = n,
            gold = cost, cost = cost, profit = sellNet * n - cost, chance = sold / n, slots = 1, source = "flips",
            listed = m.listed, demand = m.demand, buyAH = r.buyAH, sellAH = r.sellAH, age = num(r.age), trust = r.trust,
            deposit = math.floor(dep * n + 0.5), reposts = hours / 24, days = math.min(hours / 24, n / m.demand), hours = hours,
            confidence = P.Level(trust),
            parts = { { L["%d at %s"]:format(n, U.CoinsShort(price)), cost } },
            target = { kind = "flip", itemID = id, key = r.key, dir = r.dir },
            why = whyIn(L), whyEn = whyIn(A.EN) }, ctx, r.cut)
          out[#out + 1] = a
          if not ctx.keep or ctx.keep(a) then flipped[own] = (flipped[own] or 0) + n end
        end
      end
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

-- Sorts actions in place: the ready cooldowns first (by net among themselves; only ready ones are actions), then the
-- ones that need no gold, then by expected net per trade (each action is one trade, its net already after the
-- per-trade cost: a pile of pennies costs a click each), ties by return, kind order, item id.
function P.Rank(actions)
  table.sort(actions, function(a, b)
    if (a.kind == "cooldown") ~= (b.kind == "cooldown") then return a.kind == "cooldown" end
    if a.kind == "cooldown" and a.net ~= b.net then return a.net > b.net end
    if (a.gold == 0) ~= (b.gold == 0) then return a.gold == 0 end
    if a.net ~= b.net then return a.net > b.net end
    if (a.ret or 0) ~= (b.ret or 0) then return (a.ret or 0) > (b.ret or 0) end
    local ka, kb = P.KINDS[a.kind].order, P.KINDS[b.kind].order
    if ka ~= kb then return ka < kb end
    return (a.itemID or 0) < (b.itemID or 0)
  end)
  return actions
end

-- True when a is the kind of buy that may go over P.MAX_SHARE of the amount on its item (FAL-548): gold laid out on the
-- resale of one item bought from a listing (a buy or a flip; a disenchant or a vendor deal has no next listing),
-- expected to return P.BIG_RETURN or more, at a resale P.BIG_GAP times the price paid (the market stands that far
-- above the listing: the next listings sit near it) and a sale that happens (chance P.BIG_CHANCE or more). The
-- price's volatility is already in the resale (the safe price).
function P.Convinced(a)
  if not ((a.kind == "buy" or a.kind == "flips") and (a.cost or 0) > 0) then return false end
  local sale = num(a.sale) or ((a.profit or 0) + a.cost)
  return (a.ret or 0) >= P.BIG_RETURN and sale / a.cost >= P.BIG_GAP and (a.chance or 0) >= P.BIG_CHANCE
end

-- Fill of ranked actions. caps: { gold, slots, share (copper one item may take), big (copper the one convinced action
-- may put on its item, over share) } (nil = no cap). An action whose gold or bag slots do not fit what is left, or
-- that would put more than caps.share on its item, is skipped (a.blocked = P.BLOCKED key) and later ones may still
-- fit, except that the first P.Convinced action in rank order goes over the share, up to caps.big on its item
-- (a.over = true; one per fill). Returns { steps (funded, in rank order; a.step = 1..), rest (the others in rank
-- order), totals = { net, gold, profit, slots }, left = { gold, slots }, cheapest (least gold an action over budget
-- needs; nil without any), over (the action over the share, nil without one) }.
function P.Fill(ranked, caps)
  caps = caps or {}
  local gold, slots, share, big = num(caps.gold), num(caps.slots), num(caps.share), num(caps.big)
  local steps, rest, onItem = {}, {}, {}
  local T = { net = 0, gold = 0, profit = 0, slots = 0 }
  local cheapest, over
  for _, a in ipairs(ranked) do
    a.step, a.blocked, a.over = nil, nil, nil
    local id = a.itemID or false
    if gold and a.gold > gold then a.blocked = "gold"
    elseif slots and a.slots > slots then a.blocked = "slots"
    elseif share and a.gold > 0 and (onItem[id] or 0) + a.gold > share then
      if not over and big and (onItem[id] or 0) + a.gold <= big and P.Convinced(a) then over, a.over = a, true
      else a.blocked = "share" end
    end
    if a.blocked then
      rest[#rest + 1] = a
      if a.blocked == "gold" and (not cheapest or a.gold < cheapest) then cheapest = a.gold end
    else
      steps[#steps + 1] = a
      a.step = #steps
      onItem[id] = (onItem[id] or 0) + a.gold
      if gold then gold = gold - a.gold end
      if slots then slots = slots - a.slots end
      T.net, T.gold, T.profit, T.slots = T.net + a.net, T.gold + a.gold, T.profit + a.profit, T.slots + a.slots
    end
  end
  return { steps = steps, rest = rest, totals = T, left = { gold = gold, slots = slots }, cheapest = cheapest, over = over }
end

-- Why P.Fill's rest is left out, the reason its divider and an empty plan name: "gold" when an action is over budget
-- (res.cheapest is set), else "share" when one would put too much on its item, else "slots"; nil without a rest.
function P.Blocked(res)
  local share, slots
  for _, a in ipairs(res.rest or {}) do
    if a.blocked == "gold" then return "gold" end
    share, slots = share or a.blocked == "share", slots or a.blocked == "slots"
  end
  return share and "share" or slots and "slots" or nil
end

-- The actions that depend only on the records and the settings (P.Refresh caches them): crafts, then cooldown crafts.
-- Returns { actions (unranked), noData (crafts whose product's price data cannot be trusted), seen (those items) }.
function P.Slow(inp)
  local counts = {}
  local ctx = { stop = inp.stop or {}, marketOf = inp.marketOf, loop = inp.loop, batch = inp.batch, cut = inp.cut,
    hours = inp.hours, knows = inp.knows, haveOf = inp.haveOf, depositOf = inp.depositOf,
    ignoredItems = inp.ignoredItems, counts = counts }
  local actions = P.FromCrafts(inp.crafts, ctx)
  -- the cooldown crafts sell behind the crafts of the same item (a hidden craft stands in the supply too)
  local queued = {}
  for _, a in ipairs(actions) do
    if a.units then queued[a.itemID] = (queued[a.itemID] or 0) + a.units end
  end
  ctx.queued, ctx.readyBy = queued, inp.readyBy
  for _, a in ipairs(P.FromCooldowns(inp.cooldowns, ctx)) do actions[#actions + 1] = a end
  return { actions = actions, noData = counts.noData or 0, seen = counts.seen or {} }
end

-- Adds the buy, disenchant and vendor actions (they change without a new record), keeps one purchase per item (a
-- Sniper hit wins, then a Recommended deal of an item without a hit; of a disenchant and a vendor deal of the item the
-- better net, the first disenchant row of an item), drops the actions P.Pays refuses and those whose expected net is
-- under inp.minProfit (nil = no floor), keeps out of the plan those the filters inp.filters (P.Filters) hide, ranks and
-- fills. One queue per item: the units of the kept crafts, then of the kept buys, then of the kept Recommended
-- deals, then the materials of the kept disenchants; each action sells behind what is in it before (a filtered-out
-- action too: filters hide, they do not reprice). An item's one purchase is chosen among the actions the filters let
-- through: a buy, disenchant or vendor deal they hide leaves its item to the next deal. slow: P.Slow result (not
-- changed). Returns P.Fill's result plus actions (ranked, the ones the filters let through), caps, limits (P.Limits of
-- inp.gold: the trade cost every purchase pays and the minimum cost), dropped
-- (actions P.Pays refuses, and buys where no unit pays), cheap (purchases under limits.minCost), small (the others under
-- inp.minProfit) and noData (items left
-- out for price data that cannot be trusted, each once); left.why = { gold, share, slots }: the actions P.Fill left out
-- by reason; hidden (the actions the filters hid) and kinds ({ [kind] = actions of the kind at or over the confidence
-- floor }: what turning that tool on shows).
function P.Finish(slow, inp)
  local seen = {}
  for id in pairs(slow.seen or {}) do seen[id] = true end
  local counts = { noData = slow.noData or 0, dropped = 0, cheap = 0, seen = seen }
  local actions, small = {}, 0
  local minProfit, lim = inp.minProfit, P.Limits(inp.gold)
  local filters = inp.filters
  local floor = filters and filters.risk and LEVEL[filters.risk] or 0
  local off = filters and filters.off
  local hidden, kinds, hid = 0, {}, {}
  local cheap = {} -- the purchases left out under the minimum cost: noise, so they hold no item against other actions
  -- whether the filters let a through
  local function shows(a) return LEVEL[P.Level(a.confidence)] >= floor and not (off and off[a.kind]) end
  -- whether a stands (it pays and is not under the Min profit; the queues take its units even when the filters hide
  -- it); counts it in dropped or small when not, and in hidden when the filters keep it out of the plan (hid[a])
  local function take(a)
    local out = P.LeftOut(a, minProfit, lim.minCost)
    if out == "cheap" then
      if not (a.tier and cheap[a.itemID]) then counts.cheap = counts.cheap + 1 end -- the tiers of one item count once
      cheap[a], cheap[a.itemID] = true, true
    elseif out == "dropped" then
      counts.dropped = counts.dropped + 1
    elseif out == "small" then
      small = small + 1
    else
      if LEVEL[P.Level(a.confidence)] >= floor then kinds[a.kind] = (kinds[a.kind] or 0) + 1 end
      if shows(a) then
        actions[#actions + 1] = a
      else
        hidden, hid[a] = hidden + 1, true
      end
      return true
    end
    return false
  end
  local queued, crafted = {}, {}
  for _, a in ipairs(slow.actions) do
    if a.readyAt and a.readyAt > (inp.now or 0) then
      -- a cooldown not ready yet (the cache is an hour old): no action
    elseif a.kind == "cooldown" and crafted[a.itemID] then
      -- a shown craft of the item stands for it
    elseif take(a) then
      if a.units then queued[a.itemID] = (queued[a.itemID] or 0) + a.units end
      if a.kind == "craft" and not hid[a] then crafted[a.itemID] = true end
    end
  end
  local buys = P.FromBuys(inp.buys, { stop = inp.stop or {}, hours = inp.hours, cut = inp.cut, depositOf = inp.depositOf,
    marketOf = inp.marketOf, haveOf = inp.haveOf, queued = queued, counts = counts, keep = take, trade = lim.trade })
  local bought, skip = {}, {}
  for id in pairs(inp.searched or {}) do skip[id] = true end
  for _, a in ipairs(buys) do
    if not hid[a] and not cheap[a] then bought[a.itemID], skip[a.itemID] = true, true end
  end
  local picks = P.FromPicks(inp.picks, { stop = inp.stop or {}, hours = inp.hours, cut = inp.cut, depositOf = inp.depositOf,
    marketOf = inp.marketOf, haveOf = inp.haveOf, seenOf = inp.seenOf, queued = queued, counts = counts, keep = take,
    skip = skip, trade = lim.trade })
  for _, a in ipairs(picks) do if not hid[a] and not cheap[a] then bought[a.itemID] = true end end
  -- a merchant item no buy covers (FAL-689): bought at the merchant, it sells behind the buys; a shown one is a purchase
  P.FromMerchant(inp.merchant, { stop = inp.stop or {}, ignoredItems = inp.ignoredItems, hours = inp.hours, cut = inp.cut,
    depositOf = inp.depositOf, marketOf = inp.marketOf, haveOf = inp.haveOf, queued = queued, counts = counts, skip = bought,
    keep = function(a)
      if not take(a) then return false end
      if not hid[a] then bought[a.itemID] = true end
      return true
    end })
  local vendors, hiddenVendors = {}, {}
  for _, a in ipairs(P.FromVendor(inp.vendor, { trade = lim.trade })) do
    local list = shows(a) and vendors or hiddenVendors
    local b = list[a.itemID]
    if not bought[a.itemID] and not (b and b.net >= a.net) then list[a.itemID] = a end
  end
  local disenchanted = {}
  P.FromDE(inp.de, { skill = inp.deSkill, marketOf = inp.marketOf, haveOf = inp.haveOf, hours = inp.hours, cut = inp.cut,
    counts = counts, queued = queued, trade = lim.trade, keep = function(a)
      local v = vendors[a.itemID]
      if bought[a.itemID] or disenchanted[a.itemID] or (v and v.net > a.net) or not take(a) then return false end
      disenchanted[a.itemID] = true
      if not hid[a] then vendors[a.itemID] = nil end
      return true
    end })
  for _, a in pairs(vendors) do take(a) end
  -- the vendor deals the filters hide still count, unless the item went to another action
  for id, a in pairs(hiddenVendors) do
    if not disenchanted[id] and not vendors[id] then take(a) end
  end
  -- a flip buys at the cheap AH what no other shown action buys
  if inp.flips then
    local taken = {}
    for id in pairs(bought) do taken[id] = true end
    for id in pairs(disenchanted) do taken[id] = true end
    for _, a in pairs(vendors) do taken[a.itemID] = true end
    P.FromFlips(inp.flips, { stop = inp.stop or {}, ignoredItems = inp.ignoredItems, hours = inp.hours, depositOf = inp.depositOf,
      marketAt = inp.marketAt, resaleAH = inp.ah, haveOf = inp.haveOf, queued = queued, counts = counts, keep = take, skip = taken,
      trade = lim.trade })
  end
  if inp.crates and inp.sinks then
    P.FromCrates(inp.crates, { sinks = inp.sinks, favorHeld = inp.favorHeld, haveOf = inp.haveOf, skip = bought, keep = take })
  end
  if inp.stock then
    for _, a in ipairs(P.FromStock(inp.stock, { now = inp.now, hours = inp.hours, cut = inp.cut, marketOf = inp.marketOf,
      depositOf = inp.depositOf, counts = counts })) do take(a) end
  end
  P.Rank(actions)
  -- the gold the shown vendor sales of held stock bring (FAL-688) funds the rest of the plan
  local freed = 0
  for _, a in ipairs(actions) do freed = freed + (a.frees or 0) end
  local gold = num(inp.gold) and inp.gold + freed
  local caps = { gold = gold, slots = inp.slots, share = gold and gold * P.MAX_SHARE, big = gold and gold * P.BIG_SHARE }
  local R = P.Fill(actions, caps)
  R.left.why = { gold = 0, share = 0, slots = 0 }
  for _, a in ipairs(R.rest) do R.left.why[a.blocked] = R.left.why[a.blocked] + 1 end
  R.actions, R.caps, R.limits, R.dropped, R.small, R.noData, R.cheap = actions, caps, lim, counts.dropped, small, counts.noData, counts.cheap
  R.hidden, R.kinds, R.freed = hidden, kinds, freed
  return R
end

-- Everything at once. inp: { buys, picks, searched, seenOf, crafts, flips, marketAt, cooldowns, readyBy, de, vendor, merchant, crates, sinks,
-- favorHeld, stop, marketOf, knows, deSkill, loop, batch, cut, hours, haveOf, depositOf, gold, slots, minProfit,
-- filters, now }.
function P.Build(inp)
  inp = inp or {}
  return P.Finish(P.Slow(inp), inp)
end

-- ## Game-side inputs -------------------------------------------------------------------------------------------

-- Merchant's Favor in hand (the game's currency), nil when unknown. Read on every refresh: it changes without a record.
function P.FavorHeld()
  local R = A.FavorRec
  return R and R.FavorHeld and (R.FavorHeld()) or nil
end

-- Seconds since an item's price was last seen in a scan at the resale AH ah (the last ScanDiff entry of the item with
-- units listed), when that entry is from today; else nil. P.GONE when the item's last entry is today's sell-out
-- ({ t, 0 }): the units Auctionator saw are gone.
function P.SeenOf(db, ah, now)
  local rings = type(db.scanDiff) == "table" and db.scanDiff[A.ScanDiff.House(ah)] or {}
  local day = date("%Y-%m-%d", now)
  local function today(t) return t ~= nil and date("%Y-%m-%d", t) == day end
  return function(id)
    local ring = type(rings[id]) == "table" and rings[id] or {}
    local last = ring[#ring]
    if last and (num(last[2]) or 0) <= 0 and today(num(last[1])) then return P.GONE end
    for i = #ring, 1, -1 do
      local e = ring[i]
      if (num(e[2]) or 0) > 0 then
        local t = num(e[1])
        return today(t) and math.max(0, now - t) or nil
      end
    end
    return nil
  end
end

-- The market side of the plan's inputs, the part every buy reads: stop (Results' stop list), hours (the horizon),
-- ah (the resale AH), marketAt(id, ah), marketOf(id), cut, ignoredItems, haveOf, depositOf. P.Inputs builds on it, and
-- the merchant window's advice (MerchantItems.Advice) reads it alone. opts: P.Inputs' horizon, ah, demandMult.
-- Stop posting = Results' stop list (Results.StopList: the last 30 days, all characters), the one the item tooltip
-- flags; marketOf = DealMath.Market of DealMath.Quality at the resale AH and SellChance; haveOf = Inventory.Have (held
-- and listed, every character); depositOf = Verdict.Deposit of a 24 h post at the resale AH (your own last deposit,
-- else the vendor-price formula).
function P.MarketInputs(db, now, opts)
  opts = opts or {}
  local hours = P.Hours(opts.horizon)
  local SC = A.SellChance
  local stop = A.Results.StopList(db, now).byID
  local ah = opts.ah or A.Sniper.ResaleAH() -- crafts resell where the buys do: sell chance and cut at that one AH
  -- the market of an item at an AH: built once per AH on its first use (a flip sells at the other one)
  local atAH = {}
  local function marketAt(id, at)
    local e = atAH[at]
    if not e then
      e = { build = SC.Build(db, now, at), chances = {}, markets = {} }
      atAH[at] = e
    end
    local m = e.markets[id]
    if not m then
      local c = e.chances[id or false]
      if not c then
        c = SC.Chance(id, { build = e.build, now = now, hours = hours })
        e.chances[id or false] = c
      end
      local q = DM.Quality(tostring(id), now, at)
      m = DM.Market(q, c, opts.demandMult)
      -- the item's own selling window (P.Window): your own sell chance is read over it, every action sells within it
      local window = P.Window(m, hours)
      if window ~= hours then m = DM.Market(q, SC.Chance(id, { build = e.build, now = now, hours = window }), opts.demandMult) end
      m.hours = window
      e.markets[id] = m
    end
    return m
  end
  local V, H = A.Verdict, A.History
  local learned = A.ItemStats.Cached("sa|dep", now, function() return V.LearnedDeposits(db.postings) end)
  local deposits = {}
  local function deposit(id)
    local d = deposits[id]
    if d == nil then
      d = V.Deposit(learned[id], H and H.VendorPrice and H.VendorPrice(id), V.DEFAULT_DURATION, ah) or false
      deposits[id] = d
    end
    return d or nil
  end
  return {
    stop = stop, hours = hours, ah = ah, marketAt = marketAt, marketOf = function(id) return marketAt(id, ah) end,
    cut = U.Cut(ah), ignoredItems = db.ignoredItems, depositOf = deposit,
    haveOf = function(id) return A.Inventory.Have(db, now)[id] or 0 end,
  }
end

-- The slow inputs of P.Slow from the saved data and the game: P.MarketInputs plus the feeds. opts: { char, range (the
-- craft loop), settings, horizon (P.HORIZONS key), crafts (Crafting.Rows), ah (the resale AH; default
-- Sniper.ResaleAH), demandMult (an event's demand multiplier; nil = 1) }.
-- Also char's recipe filter (Crafting.Knower) and Enchanting skill (Crafting.Skill; 1 when only known able to
-- disenchant, nil when not able).
function P.Inputs(db, now, opts)
  opts = opts or {}
  local s, range = opts.settings or db.settings or {}, opts.range or "30d"
  local inp = P.MarketInputs(db, now, opts)
  local flips
  if A.Modules.On("sniper") and next(db.candlesBW or {}) then
    flips = {}
    for _, r in ipairs(A.Blackwater.Flips(db, now).rows) do
      if r.itemID then flips[#flips + 1] = r end
    end
  end
  local okL, loop = false, nil
  if A.Modules.On("crafts") then okL, loop = pcall(A.CraftLoop.Compute, db, range, nil, now) end
  local char = opts.char or U.Char()
  local canDE = type(db.canDE) == "table" and db.canDE[char]
  local deSkill = canDE ~= false and (A.DEDeals.Skill(db, char) or (canDE and 1)) or nil
  local H = A.History
  -- the feeds that read other tools' lists: ready cooldowns (cooldowns, readyBy) and Favor (crates, sinks)
  local cooldowns, readyBy, crates, sinks
  local M = A.Modules
  local wantCD, wantCrates = M.On("cooldowns") and M.On("crafts"), M.On("crates") and M.On("recipes")
  if wantCD or wantCrates then
    local buy, sell = A.Crafting.Chains(db)
    local price = H and H.HomePrice
    if wantCD then
      readyBy, cooldowns = (math.floor(now / 3600) + 1) * 3600, {}
      for _, r in ipairs(A.Cooldowns.Rows(db, now, buy, sell, price, nil, false, nil)) do
        if r.kind == "known" and (num(r.profit) or 0) > 0 and (r.ready or (num(r.readyAt) or math.huge) <= readyBy) then
          cooldowns[#cooldowns + 1] = r
        end
      end
    end
    local favor = wantCrates and A.RecipeSources.FavorRate(db, now)
    if favor then
      crates = A.Favor.Crates(db, now)
      sinks = P.FavorSinks(A.RecipeSources.LearnRows(db, buy, sell, price, nil, favor))
    end
  end
  -- what merchants of the character's faction sell (FAL-689): read with the slow inputs, a merchant opened is a record
  local merchant = M.On("vendor") and A.MerchantItems.Rows(db, A.MerchantItems.Faction(), char) or nil
  inp.crafts, inp.flips, inp.cooldowns, inp.readyBy, inp.crates, inp.sinks, inp.merchant = opts.crafts, flips, cooldowns, readyBy, crates, sinks, merchant
  inp.loop, inp.batch = okL and loop.byID or nil, A.Crafting.Batch(s)
  inp.knows, inp.deSkill = A.Crafting.Knower(db, char), deSkill
  return inp
end


-- One plan refresh. A module that is off adds no rows and its inputs are not computed: crafts, buys
-- (Sniper), disenchant and vendor. opts: P.Inputs' opts with crafts as a function (called only to rebuild the
-- cache), plus gold (copper on hand; nil unknown), buys(hours) -> Sniper.BuyList rows, picks() -> SniperPicks.Compute
-- rows, searched() -> Sniper.Searched (no Recommended deal of an item the current scan searched), de() ->
-- DEDeals.Compute rows, vendor() -> VendorDeals.Compute rows and key (the caller's own filters). The slow inputs and
-- actions are cached per data version (A.Data.Memo) and per character, range, hour, horizon, craft batch, resale AH,
-- inventory stamp (the crafts' have counts what you hold), Auctionator's data (History.Stamp: the
-- markets) and key; gold, the amount, free slots, the buy list, the Recommended deals, the searched items and the
-- disenchant and vendor deals are read on every refresh, so a new amount, minimum profit or filter only re-ranks. Returns
-- P.Finish's result plus inputs (this refresh's inputs: caps, hours) and amount (copper the plan may spend; nil =
-- unknown), horizon.
function P.Refresh(db, now, opts)
  local s, char = opts.settings or db.settings or {}, opts.char or U.Char()
  local range, horizon, ah = opts.range or "30d", P.Horizon(s), A.Sniper.ResaleAH()
  local key = table.concat({ "plan", char, tostring(type(range) == "table" and range.start or range), horizon,
    tostring(math.floor(now / 3600)), tostring(A.Crafting.Batch(s)), ah,
    tostring(opts.key), A.Modules.Sig(), A.Inventory.Stamp(), tostring(A.History and (A.History.Stamp()) or 0) }, "|")
  local base = A.Data.Memo(db, key, function()
    local M = A.Modules
    local inp = P.Inputs(db, now, { char = char, range = range, settings = s, horizon = horizon, ah = ah,
      crafts = M.On("crafts") and opts.crafts and opts.crafts() or nil })
    inp.stock = M.On("bags") and P.StockRows(db, now, char, ah) or nil
    return { inp = inp, slow = P.Slow(inp) }
  end)
  local inp = {}
  for k, v in pairs(base.inp) do inp[k] = v end
  inp.now, inp.amount, inp.filters = now, P.Amount(s, opts.gold), P.Filters(s)
  inp.minProfit = P.MinProfit(s, inp.amount)
  inp.gold, inp.slots = inp.amount, P.FreeSlots(db, char)
  inp.buys = A.Modules.On("sniper") and opts.buys and opts.buys(inp.hours) or nil
  inp.picks = A.Modules.On("sniper") and opts.picks and opts.picks() or nil
  inp.searched = inp.picks and opts.searched and opts.searched() or nil
  inp.seenOf = P.SeenOf(db, ah, now)
  inp.de = A.Modules.On("disenchant") and opts.de and opts.de() or nil
  inp.vendor = A.Modules.On("vendor") and opts.vendor and opts.vendor() or nil
  inp.favorHeld = inp.crates and P.FavorHeld() or nil
  local R = P.Finish(base.slow, inp)
  R.inputs, R.amount, R.horizon = inp, inp.amount, horizon
  return R
end
