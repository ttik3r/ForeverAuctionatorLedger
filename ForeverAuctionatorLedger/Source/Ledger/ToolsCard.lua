-- The Ledger page's "From your tools" card in Goblinomics (AHL-105): one line per module that is on and has
-- something to say, from the same cached computations the tools use. Pure: the UI supplies the sources in ctx and
-- draws the lines.
--
-- TC.Lines(db, now, ctx) -> { { key, label, text, value, target, signed, prefix, suffix } } in this order: To do,
-- Sniper, Crafts, Disenchant, Vendor, Bags, Market. value is copper (signed: shown with a sign), a
-- ready string (Market), or nil. prefix and suffix go around the value ("best +4.2g", "+1.1g each").
-- target: { page = "bags" | "market", arg = market key } opens a page, { tool = "snipe" | "crafts" | ... } a
-- Goblinomics tool.
-- ctx: { char, range (a Ledger range key), key (the caller's own filters, part of the cache key), settings,
--   sniper() -> { scanned, rows (Sniper.BuyList rows after Trust.Filter), picks (deals recommended, SniperPicks),
--     pickBest (profit per unit of the top recommendation) },
--   crafts() -> Crafting.Rows, bags() -> SellAdvisor.state.result | nil,
--   verdict(itemID) -> Verdict.Compute result for a relist (default SellAdvisor.Evaluate), nameOf(key) -> market name }.
-- A source is only called when its module is on. The slow part is cached per data version (A.Data.Memo).
local A = AHLedger
local U = A.Util
local TC = {}
A.ToolsCard = TC

TC.MOVE = 10 -- % a watched item must have moved over the range to count
local DAY = 86400

local function num(v) return type(v) == "number" and v == v and v or nil end
local function plural(n, one, many) return n == 1 and one or many end

-- The To do parts that need no live clock: relists (Plan.Relists the AH is still the best way for) and posts (bag
-- items whose best way is the AH).
local function relistCount(db, char, now, ctx)
  local SA = A.SellAdvisor
  local list = A.Plan.Relists(db, char, now)
  if #list == 0 then return 0 end
  local verdict = ctx.verdict
  if not verdict then
    local sa = SA.Context(db, now)
    verdict = function(id)
      local ok, v = pcall(SA.Evaluate, { itemID = id }, sa)
      return ok and v or nil
    end
  end
  local n = 0
  for _, r in ipairs(list) do
    local v = verdict(r.itemID)
    if v and v.best == "ah" then n = n + 1 end
  end
  return n
end

-- Bag items of a SellAdvisor result by best way: { ah = n, de = { n, gain }, vendor = { n, gain }, total }.
local function bagWays(R)
  local W = { ah = 0, de = { n = 0, gain = 0 }, vendor = { n = 0, gain = 0 }, total = num(R.total) or 0 }
  for _, g in ipairs(R.groups or {}) do
    for _, it in ipairs(g.action ~= "keep" and g.items or {}) do -- kept items (Ledger/Kept.lua) are not for sale
      local v = it.verdict
      if v and (it.count or 0) > 0 then
        if v.best == "ah" then
          W.ah = W.ah + 1
        elseif (v.best == "de" or v.best == "vendor") and (v.net or 0) > 0 then
          local w = W[v.best]
          w.n = w.n + 1
          w.gain = w.gain + (num(v.margin) or v.net) * it.count
        end
      end
    end
  end
  return W
end

local function sniperLine(ctx)
  local S = ctx.sniper()
  if not S or not S.scanned then
    local n = S and S.picks or 0
    if n > 0 then
      return { key = "sniper", label = A.L["Sniper"], target = { tool = "snipe" },
        text = A.L["%d %s recommended"]:format(n, plural(n, A.L["deal"], A.L["deals"])),
        value = S.pickBest and math.floor(S.pickBest) or nil, signed = true, prefix = A.L["best "] }
    end
    return { key = "sniper", label = A.L["Sniper"], text = A.L["No scan yet"], target = { tool = "snipe" } }
  end
  local n, top = 0, nil
  for _, r in ipairs(S.rows or {}) do
    if r.inBudget then
      n = n + 1
      top = top or r
    end
  end
  if n == 0 then return nil end
  return { key = "sniper", label = A.L["Sniper"], target = { tool = "snipe" },
    text = A.L["%d %s from the last scan"]:format(n, plural(n, A.L["buy"], A.L["buys"])),
    value = top.estProfitUnit and math.floor(top.estProfitUnit) or nil, signed = true, prefix = A.L["best "] }
end

local function craftsLine(db, now, ctx)
  local loop
  if ctx.loop ~= nil then loop = ctx.loop
  elseif A.CraftLoop then
    local ok, L = pcall(A.CraftLoop.Compute, db, ctx.range or "30d", nil, now)
    loop = ok and L and L.byID or nil
  end
  loop = loop or {}
  local best
  for _, r in ipairs(ctx.crafts() or {}) do
    local profit, cost = num(r.profit), num(r.cost)
    local l = r.itemID and loop[r.itemID]
    local lp = l and num(l.profit)
    if r.itemID and profit and profit > 0 and cost and not (lp and lp <= 0) and (not best or profit > best.profit) then
      best = { profit = profit, name = r.itemName }
    end
  end
  if not best then return nil end
  return { key = "crafts", label = A.L["Crafts"], target = { tool = "crafts" }, text = best.name or A.L["Craft"],
    value = math.floor(best.profit), signed = true, suffix = A.L[" each"] }
end

local function wayLine(key, label, text, W)
  if W.n == 0 then return nil end
  return { key = key, label = label, target = { page = "bags", arg = key }, signed = true,
    text = string.format(text, W.n, plural(W.n, A.L["item"], A.L["items"])), value = W.gain > 0 and math.floor(W.gain) or nil }
end

local function marketLine(now, ctx)
  local M, W, H = A.Market, A.Watch, A.History
  local startT = M.StartT(ctx.range or "30d", now)
  local n, big = 0, nil
  for _, key in ipairs(W.All(ctx.settings)) do
    local change = M.HistoryChange(H.History(key), startT)
    local pct = change and change.pct
    if pct and math.abs(pct) > TC.MOVE then
      n = n + 1
      if not big or math.abs(pct) > math.abs(big.pct) then big = { key = key, pct = pct } end
    end
  end
  if n == 0 then return nil end
  local name = ctx.nameOf and ctx.nameOf(big.key) or tostring(big.key)
  return { key = "market", label = A.L["Market"], target = { page = "market", arg = big.key },
    text = A.L["%d watched %s moved over %d%%"]:format(n, plural(n, A.L["item"], A.L["items"]), TC.MOVE),
    value = string.format("%s %s", name or tostring(big.key), M.PctText(big.pct)) }
end

-- Everything but the mail part of To do. Cached: the sources are the tools' own and cost a pass over the records.
local function slow(db, now, ctx)
  local M = A.Modules
  local char = ctx.char or U.Char()
  local r = { lines = {} }
  local function add(l) if l then r.lines[#r.lines + 1] = l end end
  add(M.On("sniper") and ctx.sniper and sniperLine(ctx) or nil)
  add(M.On("crafts") and ctx.crafts and craftsLine(db, now, ctx) or nil)
  r.relists, r.posts = 0, 0
  local R = M.On("bags") and ctx.bags and ctx.bags() or nil
  if R then
    local W = bagWays(R)
    r.posts = W.ah
    if M.On("disenchant") then add(wayLine("de", A.L["Disenchant"], A.L["%d bag %s worth more as dust"], W.de)) end
    if M.On("vendor") then add(wayLine("vendor", A.L["Vendor"], A.L["%d bag %s worth more to a vendor"], W.vendor)) end
    add({ key = "bags", label = A.L["Bags"], text = A.L["In bags at the best way each"], value = W.total > 0 and math.floor(W.total) or nil,
      target = { page = "bags" } })
  end
  if R and A.Plan and A.Plan.Relists then r.relists = relistCount(db, char, now, ctx) end -- relist advice is the Bags module's
  add(M.On("market") and ctx.settings and marketLine(now, ctx) or nil)
  return r
end

-- The To do line from the live mail snapshot and the cached relist and post counts, or nil with nothing to do.
local function todoLine(db, now, ctx, r)
  local M = A.Modules
  local parts, gold = {}, 0
  if M.On("mailexpiry") then
    local snap = db.mailExpiry and db.mailExpiry[ctx.char or U.Char()]
    local limit = now + A.MailExpiry.Days(ctx.settings or db.settings) * DAY
    local n, first = 0, nil
    for _, m in ipairs(snap and snap.mails or {}) do
      local x = tonumber(m.x)
      if x and x > now and x <= limit and ((m.n or 0) > 0 or (m.m or 0) > 0) then
        n, gold = n + 1, gold + (m.m or 0)
        if not first or x < first then first = x end
      end
    end
    if n > 0 then
      parts[#parts + 1] = (n == 1 and A.L["collect %d mail (first expires in %s)"]
        or A.L["collect %d mails (first expires in %s)"]):format(n, A.MailExpiry.Left(first - now, true))
    end
  end
  if r.relists > 0 then parts[#parts + 1] = A.L["relist %s"]:format(r.relists) end
  if r.posts > 0 then parts[#parts + 1] = A.L["post %s"]:format(r.posts) end
  if #parts == 0 then return nil end
  return { key = "todo", label = A.L["To do"], text = table.concat(parts, " \194\183 "), value = gold > 0 and gold or nil,
    target = (r.relists > 0 or r.posts > 0) and { page = "bags" } or nil } -- mail has no page of its own
end

function TC.Lines(db, now, ctx)
  ctx = ctx or {}
  local key = table.concat({ "toolscard", tostring(ctx.char), tostring(type(ctx.range) == "table" and ctx.range.start or ctx.range),
    tostring(ctx.key), tostring(math.floor(now / 3600)), A.Modules.Sig() }, "|")
  local r = A.Data.Memo(db, key, function() return slow(db, now, ctx) end)
  local out = {}
  local todo = todoLine(db, now, ctx, r)
  if todo then out[1] = todo end
  for _, l in ipairs(r.lines) do out[#out + 1] = l end
  return out
end
