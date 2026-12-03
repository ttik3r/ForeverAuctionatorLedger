-- Daily plan (AHL-81): your next actions ranked with your own rates and costs, filled within the gold, bag
-- slots and minutes you have. Suggestions only: nothing here buys, posts, crafts, sells or takes mail, and
-- nothing scans the AH. Pure Lua except P.Inputs, which gathers the game-side inputs.
-- Candidates (each { kind, itemID, itemName, link, qty, net (expected copper), gold (copper needed now),
-- slots (bag slots used; negative = freed), minutes, confidence (high | medium | low), source, why, cash
-- (copper back at once: vendor, mail gold), target (where a click goes) }):
--   post     bag items whose best way to sell is the AH (Verdict via SellAdvisor), priced at the price
--            curve's best point (PriceCurve.Advise, expected net per posting), else Verdict.PostingNet at
--            market with the verdict's sell chance (low confidence); gold = the deposit
--   vendor   bag items a vendor pays most for; de: items worth most disenchanted (a character can DE)
--   buy      the last Sniper scan's buy list (SellChance.BuyList after Trust.Filter): profit after the cut x
--            chance to sell within 48 h x units; gold = the listing's cost
--   restock  Restock candidates (short of the stock level, at or below the share of market value):
--            profit per unit x need x your sell chance; items with a buy row are left out
--   craft    profitable Crafting rows (every material priced) whose craft loop (CraftLoop) shows no loss:
--            profit per craft x batch x your sell chance of the product; materials on hand need no gold
--   relist   your expired auctions of the last P.RELIST_DAYS days still in this character's mail (inventory
--            mail snapshot), when the AH is still their best way; priced like post
--   mail     this character's mail with items or gold expiring within settings.mailExpiryDays; net = the gold
-- Items flagged by Results' stop posting are never posted, relisted, bought, restocked or crafted.
-- Rank: expected net per minute (P.MIN_MINUTES floor), then net. Fill: greedy in rank order within gold,
-- free bag slots (unknown = no cap) and minutes; an action freeing slots (post, vendor) or paying cash
-- (vendor, mail gold) gives that back to the caps, and actions held back for slots or gold are retried then.
-- Minutes per AH action (post, buy, relist): your AH time over the last P.AH_DAYS days divided by the
-- postings and cancels made during those visits, once there are P.MIN_AH_ACTIONS; else P.MINUTES.ah.
local A = AHLedger
local U = A.Util
local P = {}
A.Plan = P

P.DEFAULT_MINUTES = 30
P.DEFAULT_RESERVE = 0           -- copper kept back from the gold on hand
P.MINUTES = { ah = 0.5, vendor = 0.1, de = 0.1, craft = 0.05, mail = 0.15 } -- defaults per action
P.MIN_AH_ACTIONS = 10           -- measured actions before your own minutes per AH action are used
P.AH_DAYS = 30
P.PER_ACTION_MIN, P.PER_ACTION_MAX = 0.05, 10
P.RELIST_DAYS = 30              -- mail keeps an expired auction this long
P.MIN_MINUTES = 0.05            -- floor of an action's minutes in the net per minute
P.BUY_HOURS = 48                -- sell chance window of buy, restock and craft actions

P.KINDS = {
  post = { label = "Post", color = "gold", order = 1 },
  relist = { label = "Relist", color = "gold", order = 2 },
  mail = { label = "Collect mail", color = "blue", order = 3 },
  vendor = { label = "Vendor", color = "muted", order = 4 },
  de = { label = "Disenchant", color = "muted", order = 5 },
  buy = { label = "Buy to resell", color = "green", order = 6 },
  restock = { label = "Restock", color = "green", order = 7 },
  craft = { label = "Craft and sell", color = "orange", order = 8 },
}
P.BLOCKED = { gold = "not enough gold", slots = "no bag space", time = "out of time" }

local DAY = 86400
local LEVEL = { high = 3, medium = 2, low = 1 }

local function num(v) return type(v) == "number" and v == v and v or nil end
local function pct(v) return math.floor((v or 0) * 100 + 0.5) end

-- ## Settings and caps -------------------------------------------------------------------------------------

function P.Reserve(s)
  local v = num(s and s.planReserve)
  return (v and v >= 0) and math.floor(v) or P.DEFAULT_RESERVE
end

function P.Minutes(s)
  local v = num(s and s.planMinutes)
  return (v and v > 0) and v or P.DEFAULT_MINUTES
end

-- Copper to spend: gold on hand minus the reserve (never below 0); nil when the gold is unknown.
function P.Budget(gold, reserve)
  gold = num(gold)
  if not gold then return nil end
  return math.max(0, math.floor(gold - (reserve or 0)))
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

-- ## Minutes per AH action ----------------------------------------------------------------------------------

local function bisect(list, t) -- last index with list[i][1] <= t
  local lo, hi, at = 1, #list, nil
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if list[mid][1] <= t then at = mid; lo = mid + 1 else hi = mid - 1 end
  end
  return at
end

-- { ah (minutes per AH action), measured (true when from your visits), actions, minutes (AH time) }.
-- Actions = postings and cancels made during a visit of the same character (ignored characters left out).
function P.AHMinutes(db, now)
  local R = { ah = P.MINUTES.ah, measured = false, actions = 0, minutes = 0 }
  if type(db) ~= "table" then return R end
  local Q, Visits = A.Query, A.AHVisits
  local start = now - P.AH_DAYS * DAY
  local byChar, seconds = {}, 0
  for _, v in ipairs(type(db.ahVisits) == "table" and db.ahVisits or {}) do
    if type(v) == "table" and num(v.t) and v.char and not Q.IsIgnored(v.char) then
      local a, b = math.max(v.t, start), math.min(Visits.End(v, now), now)
      if b > a then
        seconds = seconds + (b - a)
        local l = byChar[v.char] or {}
        byChar[v.char] = l
        l[#l + 1] = { a, b }
      end
    end
  end
  if seconds <= 0 then return R end
  for _, l in pairs(byChar) do table.sort(l, function(x, y) return x[1] < y[1] end) end
  local function during(r)
    local l, t = r.char and byChar[r.char], num(r.t)
    if not (l and t and t >= start) then return false end
    local i = bisect(l, t)
    return i ~= nil and t <= l[i][2]
  end
  local view = A.Archive.View(db, start)
  local n = 0
  for _, p in ipairs(Q.PostingList(view, start)) do if during(p) then n = n + 1 end end
  for _, f in ipairs(view.failures or {}) do if f.kind == "cancelled" and during(f) then n = n + 1 end end
  R.actions, R.minutes = n, seconds / 60
  if n >= P.MIN_AH_ACTIONS then
    R.ah = math.max(P.PER_ACTION_MIN, math.min(P.PER_ACTION_MAX, R.minutes / n))
    R.measured = true
  end
  return R
end

-- Minutes per action kind: the defaults with the AH one replaced by ah (P.AHMinutes().ah) when given.
function P.ActionMinutes(ah)
  local m = {}
  for k, v in pairs(P.MINUTES) do m[k] = v end
  if num(ah) then m.ah = ah end
  return m
end

-- ## Candidates ---------------------------------------------------------------------------------------------

-- Net per unit of one posting of an item whose best way is the AH: the price curve's best point when advice
-- (PriceCurve.Advise) is given, else Verdict.PostingNet at the market price with the verdict's sell chance.
-- Returns { net, price, chance, confidence, label, curve }.
function P.PostUnit(verdict, advice, cut)
  if advice and advice.points and advice.points[advice.best] then
    local b = advice.points[advice.best]
    return { net = b.net, price = b.price, chance = b.chance, confidence = P.Level(b.confidence), label = b.label, curve = true }
  end
  local ah = verdict.options.ah
  local net = A.Verdict.PostingNet(ah.price, ah.chance, ah.deposit, cut)
  return { net = net, price = ah.price, chance = ah.chance, confidence = "low", label = "Market" }
end

local function postAction(kind, it, qty, ctx, extra)
  local v = it.verdict
  local hours = A.Verdict.DURATION_HOURS[v.duration or A.Verdict.DEFAULT_DURATION] or 24
  local adv = ctx.advise and ctx.advise(it.itemID, v.options.ah.price, v.deposit, hours) or nil
  local u = P.PostUnit(v, adv, ctx.cut)
  local net = u.net * qty
  if net <= 0 then return nil end
  local a = { kind = kind, itemID = it.itemID, link = it.link, itemName = it.name, qty = qty, net = net,
    gold = math.ceil((v.deposit or 0) * qty), confidence = u.confidence, unit = u,
    why = string.format("%s %s: %d%% sells in %d h, %s per unit%s", u.label, U.CoinsShort(u.price), pct(u.chance), hours,
      U.CoinsShort(math.floor(u.net + 0.5)), u.curve and "" or " (no price curve yet)") }
  for k, x in pairs(extra) do a[k] = x end
  return a
end

-- Bag items: { itemID, link, name, count, slots (stacks), verdict (Verdict.Compute) } (SellAdvisor's pass).
-- ctx: { stop = { [itemID] = true }, advise(itemID, market, deposit, hours) -> PriceCurve.Advise | nil,
-- cut, mins (P.ActionMinutes) }.
function P.FromBags(items, ctx)
  local out, mins, stop = {}, ctx.mins or P.MINUTES, ctx.stop or {}
  for _, it in ipairs(items or {}) do
    local v, count = it.verdict, num(it.count) or 0
    if v and it.itemID and count > 0 then
      local stacks = math.max(1, num(it.slots) or 1)
      if v.best == "ah" and v.options and v.options.ah then
        if not stop[it.itemID] then
          out[#out + 1] = postAction("post", it, count, ctx, { slots = -stacks, minutes = stacks * mins.ah, source = "bags",
            target = { kind = "bags", itemID = it.itemID } })
        end
      elseif (v.best == "vendor" or v.best == "de") and (v.net or 0) > 0 then
        local vendor = v.best == "vendor"
        local runner = v.runner and string.format(", +%s over %s", U.CoinsShort(math.floor((v.margin or 0) * count + 0.5)),
          P.KINDS[v.runner] and P.KINDS[v.runner].label:lower() or "AH") or ""
        out[#out + 1] = { kind = v.best, itemID = it.itemID, link = it.link, itemName = it.name, qty = count,
          net = v.net * count, gold = 0, cash = vendor and v.net * count or 0, slots = vendor and -stacks or (1 - stacks),
          minutes = vendor and stacks * mins.vendor or count * mins.de, confidence = vendor and "high" or "medium",
          source = "bags", target = { kind = "bags", itemID = it.itemID },
          why = string.format("%s per unit%s%s", U.CoinsShort(v.net), runner, vendor and ", frees bag space" or "") }
      end
    end
  end
  return out
end

-- Buy list rows (SellChance.BuyList, after Trust.Filter). ctx: { stop, mins }.
function P.FromBuys(rows, ctx)
  local out, mins, stop = {}, ctx.mins or P.MINUTES, ctx.stop or {}
  for _, r in ipairs(rows or {}) do
    if r.itemID and (r.score or 0) > 0 and r.unitPrice and not stop[r.itemID] then
      local units = (num(r.units) and r.units > 0) and r.units or (num(r.qty) or 1)
      local cost = (r.commodity or not r.buyout) and r.unitPrice * units or r.buyout
      local trust = r.trustLevel or (r.trust and r.trust.level)
      out[#out + 1] = { kind = "buy", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = units,
        net = r.score * units, gold = cost, slots = 1, minutes = 2 * mins.ah, source = "sniper",
        confidence = lower(P.Level(r.confidence), P.Level(trust)),
        target = { kind = "hit", itemID = r.itemID, auctionID = r.auctionID, commodity = r.commodity },
        why = string.format("%d%% of value, +%s per unit after the cut, %d%% sells in %d h%s", pct(r.pctOfValue),
          U.CoinsShort(math.floor((r.estProfitUnit or 0) + 0.5)), pct(r.chance), P.BUY_HOURS,
          trust and (", trust " .. trust .. (r.trustScore and (" " .. r.trustScore) or "")) or "") }
    end
  end
  return out
end

-- Restock candidates (Restock.Short: itemID, itemName, current, value, profit, need). ctx: { stop, skip
-- (items with a buy action), chanceOf(itemID) -> { chance, confidence }, mins }.
function P.FromRestock(cands, ctx)
  local out, mins, stop, skip = {}, ctx.mins or P.MINUTES, ctx.stop or {}, ctx.skip or {}
  for _, c in ipairs(cands or {}) do
    local need, profit, current = num(c.need) or 0, num(c.profit) or 0, num(c.current)
    if c.itemID and need > 0 and profit > 0 and current and not stop[c.itemID] and not skip[c.itemID] then
      local ch = ctx.chanceOf and ctx.chanceOf(c.itemID) or { chance = A.Verdict.PRIOR }
      local net = profit * need * ch.chance
      if net > 0 then
        out[#out + 1] = { kind = "restock", itemID = c.itemID, link = c.link, itemName = c.itemName, qty = need, net = net,
          gold = current * need, slots = 1, minutes = 2 * mins.ah, source = "restock", confidence = P.Level(ch.confidence),
          target = { kind = "market", itemID = c.itemID },
          why = string.format("%d%% of value, +%s per unit, %d%% sells in %d h", pct(c.value and current / c.value),
            U.CoinsShort(math.floor(profit + 0.5)), pct(ch.chance), P.BUY_HOURS) }
      end
    end
  end
  return out
end

-- Crafting rows (Crafting.Rows: recipeID, recipe, itemID, itemName, cost, profit per craft, canCraft). ctx: { stop,
-- loop = CraftLoop byID ({ [itemID] = { made, sold, profit } }), batch (crafts), chanceOf, mins }.
function P.FromCrafts(rows, ctx)
  local out, mins, stop, loop = {}, ctx.mins or P.MINUTES, ctx.stop or {}, ctx.loop or {}
  local batch = math.max(1, num(ctx.batch) or 5)
  for _, r in ipairs(rows or {}) do
    local profit, cost = num(r.profit), num(r.cost)
    local l = r.itemID and loop[r.itemID]
    local lp = l and num(l.profit)
    if r.itemID and profit and profit > 0 and cost and not stop[r.itemID] and not (lp and lp <= 0) then
      local held = math.min(batch, math.max(0, num(r.canCraft) or 0))
      local buyN = batch - held
      local ch = ctx.chanceOf and ctx.chanceOf(r.itemID) or { chance = A.Verdict.PRIOR }
      local net = profit * batch * ch.chance
      if net > 0 then
        local nMats = r.recipe and r.recipe.r and #r.recipe.r or 1
        out[#out + 1] = { kind = "craft", itemID = r.itemID, link = r.link, itemName = r.itemName, qty = batch, net = net,
          gold = cost * buyN, slots = 1, minutes = (buyN > 0 and nMats * mins.ah or 0) + batch * mins.craft + mins.ah,
          source = "crafts", confidence = lp and P.Level(ch.confidence) or "low",
          target = { kind = "craft", recipeID = r.recipeID, itemID = r.itemID },
          why = string.format("+%s per craft, %d%% sells in %d h, %s%s", U.CoinsShort(math.floor(profit + 0.5)), pct(ch.chance),
            P.BUY_HOURS, held > 0 and (held .. " of " .. batch .. " from your materials") or ("materials " .. U.CoinsShort(cost) .. " each"),
            lp and string.format(", made %d sold %d", l.made or 0, l.sold or 0) or ", no crafts recorded yet") }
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

-- Relist items: P.Relists entries with name, link and verdict (Verdict.Compute). ctx as for FromBags.
function P.FromRelist(items, ctx)
  local out, mins, stop = {}, ctx.mins or P.MINUTES, ctx.stop or {}
  for _, it in ipairs(items or {}) do
    local v = it.verdict
    if v and it.itemID and v.best == "ah" and v.options and v.options.ah and not stop[it.itemID] and (it.qty or 0) > 0 then
      local a = postAction("relist", it, it.qty, ctx, { slots = 0, minutes = mins.mail + mins.ah, source = "mail",
        target = { kind = "bags", itemID = it.itemID } })
      if a then a.why = "Expired, in your mail. " .. a.why; out[#out + 1] = a end
    end
  end
  return out
end

-- Mail of the character's snapshot (MailExpiry: { s, f, n, m, x, k, i }) expiring after now and within days.
-- ctx: { relisted = { [item name] = true } (expired-auction mail a relist action already takes), mins }.
-- The match uses the stored kind and full item name (k, i); s is cut for display, so it is only parsed for
-- snapshots taken before k and i were stored.
function P.FromMail(mails, now, days, ctx)
  local out, mins, relisted = {}, ctx.mins or P.MINUTES, ctx.relisted or {}
  local limit = now + (days or 3) * DAY
  local ME, Mail = A.MailExpiry, A.Mail
  for _, m in ipairs(mails or {}) do
    local x, n, money = num(m.x), num(m.n) or 0, num(m.m) or 0
    if x and x > now and x <= limit and (n > 0 or money > 0) then
      local kind, name = m.k, m.i
      if kind == nil and Mail and Mail.ParseSubject and type(m.s) == "string" then kind, name = Mail.ParseSubject(m.s) end
      if not ((kind == "expired" or kind == "cancelled") and name and relisted[name]) then
        local left = ME and ME.Left and ME.Left(x - now) or (math.floor((x - now) / 3600) .. "h")
        out[#out + 1] = { kind = "mail", itemName = m.s or "Mail", sender = m.f, qty = math.max(1, n), net = money, gold = 0,
          cash = money, slots = n, minutes = math.max(1, n) * mins.mail, source = "mail", confidence = "high",
          expires = x, why = string.format("Expires in %s%s%s", left,
            n > 0 and (", " .. n .. (n == 1 and " item" or " items")) or "", money > 0 and (", " .. U.CoinsShort(money)) or "") }
      end
    end
  end
  return out
end

-- ## Rank and fill --------------------------------------------------------------------------------------------

-- Sorts actions in place: expected net per minute (a.perMin), then net, then kind order, then item id.
function P.Rank(actions)
  for _, a in ipairs(actions) do a.perMin = a.net / math.max(a.minutes or 0, P.MIN_MINUTES) end
  table.sort(actions, function(a, b)
    if a.perMin ~= b.perMin then return a.perMin > b.perMin end
    if a.net ~= b.net then return a.net > b.net end
    local ka, kb = P.KINDS[a.kind].order, P.KINDS[b.kind].order
    if ka ~= kb then return ka < kb end
    if (a.expires or 0) ~= (b.expires or 0) then return (a.expires or 0) < (b.expires or 0) end
    return (a.itemID or 0) < (b.itemID or 0)
  end)
  return actions
end

-- Greedy fill of ranked actions. caps: { gold, slots, minutes } (nil = no cap). Returns { steps (picked, in the
-- order to do them; a.step = 1..), rest (the others in rank order, a.blocked = P.BLOCKED key), totals = { net,
-- gold, minutes, slots, cash }, left = { gold, slots, minutes } }.
function P.Fill(ranked, caps)
  caps = caps or {}
  local gold, slots, mins = num(caps.gold), num(caps.slots), num(caps.minutes)
  local steps, waiting = {}, {}
  local T = { net = 0, gold = 0, minutes = 0, slots = 0, cash = 0 }
  local function blocked(a)
    if mins and a.minutes > mins + 1e-9 then return "time" end
    if gold and a.gold > gold then return "gold" end
    if slots and a.slots > 0 and a.slots > slots then return "slots" end
    return nil
  end
  local function take(a)
    steps[#steps + 1] = a
    a.step, a.blocked = #steps, nil
    if mins then mins = mins - a.minutes end
    if gold then gold = gold - a.gold + (a.cash or 0) end
    if slots then slots = slots - a.slots end
    T.net, T.gold, T.minutes = T.net + a.net, T.gold + a.gold, T.minutes + a.minutes
    T.slots, T.cash = T.slots + a.slots, T.cash + (a.cash or 0)
  end
  local function retry()
    local again = true
    while again do
      again = false
      for i, w in ipairs(waiting) do
        if not blocked(w) then
          table.remove(waiting, i)
          take(w)
          again = true
          break
        end
      end
    end
  end
  for _, a in ipairs(ranked) do
    a.step = nil
    local why = blocked(a)
    if why then
      a.blocked = why
      if why ~= "time" then waiting[#waiting + 1] = a end
    else
      take(a)
      if a.slots < 0 or (a.cash or 0) > 0 then retry() end
    end
  end
  local rest = {}
  for _, a in ipairs(ranked) do
    if not a.step then a.blocked = blocked(a) or a.blocked; rest[#rest + 1] = a end
  end
  return { steps = steps, rest = rest, totals = T, left = { gold = gold, slots = slots, minutes = mins } }
end

-- The actions that depend only on the records, the bags and the settings (P.Refresh caches them): bags, relists,
-- restock, crafts. Returns { actions (unranked), relisted = { [item name] = true } }.
function P.Slow(inp)
  local ctx = { stop = inp.stop or {}, advise = inp.advise, chanceOf = inp.chanceOf, loop = inp.loop, batch = inp.batch,
    cut = inp.cut, mins = inp.mins or P.MINUTES }
  local actions, relisted = {}, {}
  local function add(list) for _, a in ipairs(list) do actions[#actions + 1] = a end end
  add(P.FromBags(inp.bags, ctx))
  local relist = P.FromRelist(inp.relist, ctx)
  add(relist)
  for _, a in ipairs(relist) do if a.itemName then relisted[a.itemName] = true end end
  add(P.FromRestock(inp.restock, ctx))
  add(P.FromCrafts(inp.crafts, ctx))
  return { actions = actions, relisted = relisted }
end

-- Adds the mail and buy actions (they change without a new record), drops restock actions a buy covers, ranks
-- and fills. slow: P.Slow result (not changed). Returns P.Fill's result plus actions (ranked) and caps.
function P.Finish(slow, inp)
  local mins = inp.mins or P.MINUTES
  local buys = P.FromBuys(inp.buys, { stop = inp.stop or {}, mins = mins })
  local bought = {}
  for _, a in ipairs(buys) do bought[a.itemID] = true end
  local actions = {}
  for _, a in ipairs(slow.actions) do
    if not (a.kind == "restock" and bought[a.itemID]) then actions[#actions + 1] = a end
  end
  for _, a in ipairs(buys) do actions[#actions + 1] = a end
  for _, a in ipairs(P.FromMail(inp.mails, inp.now or time(), inp.mailDays, { relisted = slow.relisted, mins = mins })) do
    actions[#actions + 1] = a
  end
  P.Rank(actions)
  local caps = { gold = inp.gold, slots = inp.slots, minutes = inp.minutes }
  local R = P.Fill(actions, caps)
  R.actions, R.caps = actions, caps
  return R
end

-- Everything at once. inp: { bags, relist (FromRelist items), mails, mailDays, buys, restock, crafts, stop, advise,
-- chanceOf, loop, batch, cut, mins, now, gold, slots, minutes }.
function P.Build(inp)
  inp = inp or {}
  return P.Finish(P.Slow(inp), inp)
end

-- ## Game-side inputs -------------------------------------------------------------------------------------------

-- The slow inputs of P.Slow from the saved data and the game. opts: { char, range (stop posting and the craft
-- loop), settings, bags (SellAdvisor items), restock (Restock.Short rows), crafts (Crafting.Rows), nameOf(itemID) }.
-- Stop posting = Results' rule (Results.IsStop) over Query.Items of the range, all characters.
function P.Inputs(db, now, opts)
  opts = opts or {}
  local char, s, range = opts.char or U.Char(), opts.settings or db.settings or {}, opts.range or "30d"
  local SC, PC, SA = A.SellChance, A.PriceCurve, A.SellAdvisor
  local stop = {}
  for _, it in ipairs(A.Query.Items(db, range, nil, now, nil)) do
    if it.itemID and A.Results.IsStop(it) then stop[it.itemID] = true end
  end
  local build = SC.Build(db, now)
  local chances = {}
  local function chanceOf(id)
    local c = chances[id]
    if not c then
      c = SC.Chance(id, { build = build, now = now, hours = P.BUY_HOURS })
      chances[id] = c
    end
    return c
  end
  local saCtx = SA.Context(db, now)
  local function advise(id, market, deposit, hours)
    local ok, adv = pcall(PC.Advise, { curve = PC.Curve(id, { db = db, now = now, hours = hours }), market = market,
      deposit = deposit, cut = saCtx.cut })
    return ok and adv or nil
  end
  local relist = {}
  for _, r in ipairs(P.Relists(db, char, now)) do
    local name = opts.nameOf and opts.nameOf(r.itemID) or nil
    local ok, v = pcall(SA.Evaluate, { itemID = r.itemID, name = name }, saCtx)
    relist[#relist + 1] = { itemID = r.itemID, qty = r.qty, name = name, verdict = ok and v or nil }
  end
  local okL, loop = false, nil
  if A.Modules.On("crafts") then okL, loop = pcall(A.CraftLoop.Compute, db, range, nil, now) end
  local ahm = P.AHMinutes(db, now)
  return {
    bags = opts.bags, relist = relist, restock = opts.restock, crafts = opts.crafts, stop = stop, advise = advise,
    chanceOf = chanceOf, loop = okL and loop.byID or nil, batch = A.Crafting.Batch(s), cut = saCtx.cut,
    mins = P.ActionMinutes(ahm.ah), ahm = ahm,
  }
end

-- One plan refresh. A module that is off adds no rows and its inputs are not computed: bags (Bags), restock, crafts,
-- buys (Sniper) and mails (Expiring mail alerts). opts: P.Inputs' opts with bags, restock and crafts as functions (called only to rebuild the
-- cache), plus gold (copper on hand; nil unknown), buys(budget) -> Sniper.BuyList rows, bagsT (time of the bag
-- pass the bags come from) and key (the caller's own filters). The slow inputs and actions are cached per data
-- version (A.Data.Memo) and per character, range, hour, bag pass, craft batch, restock settings and key; gold,
-- reserve, minutes, free slots, mail and the buy list are read on every refresh, so new caps only re-rank.
-- Returns P.Finish's result plus inputs (this refresh's inputs: caps, mins, ahm, reserve).
function P.Refresh(db, now, opts)
  local s, char = opts.settings or db.settings or {}, opts.char or U.Char()
  local range = opts.range or "30d"
  local key = table.concat({ "plan", char, tostring(type(range) == "table" and range.start or range),
    tostring(math.floor(now / 3600)), tostring(opts.bagsT), tostring(A.Crafting.Batch(s)), tostring(s.restockBelow),
    tostring(s.restockLevel), tostring(opts.key), A.Modules.Sig() }, "|")
  local base = A.Data.Memo(db, key, function()
    local M = A.Modules
    local inp = P.Inputs(db, now, { char = char, range = range, settings = s, nameOf = opts.nameOf,
      bags = M.On("bags") and opts.bags and opts.bags() or nil, restock = M.On("restock") and opts.restock and opts.restock() or nil,
      crafts = M.On("crafts") and opts.crafts and opts.crafts() or nil })
    return { inp = inp, slow = P.Slow(inp) }
  end)
  local inp = {}
  for k, v in pairs(base.inp) do inp[k] = v end
  local me = db.mailExpiry and db.mailExpiry[char]
  inp.now, inp.reserve = now, P.Reserve(s)
  inp.gold, inp.slots, inp.minutes = P.Budget(opts.gold, inp.reserve), P.FreeSlots(db, char), P.Minutes(s)
  inp.mails = A.Modules.On("mailexpiry") and me and me.mails or nil
  inp.mailDays = A.MailExpiry and A.MailExpiry.Days(s) or 3
  inp.buys = A.Modules.On("sniper") and opts.buys and opts.buys(inp.gold) or nil
  local R = P.Finish(base.slow, inp)
  R.inputs = inp
  return R
end
