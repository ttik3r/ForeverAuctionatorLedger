-- The detail of one Plan action (FAL-478): what the panel beside the Plan table shows for the selected row. Pure, no
-- frames. Nothing here prices anything again: the numbers are the action's own (Plan.lua), so the panel agrees with the
-- table. Only what an action does not carry is read for the selected row alone: the trust of a Recommended deal and the
-- market checks of a craft (Trust at the resale AH). Each feed fills only the sections it has data for.
local A = AHLedger
local L = A.L
local U = A.Util
local P = A.Plan

local D = {}
A.PlanDetail = D

local function num(v) return type(v) == "number" and v == v and v or nil end
local function coins(v) return U.CoinsShort(math.floor((v or 0) + 0.5)) end
local function unitsText(v) return v < 10 and string.format("%.1f", v) or tostring(math.floor(v + 0.5)) end

-- The name of the auction house a flip buys or sells at.
local function ahName(ah) return A.SniperDetail.AHName(ah) end

-- How long ago, in the Sniper pane's words: seconds -> "7m ago", nil -> "today".
local function ago(sec) return sec and U.Ago(sec) or L["today"] end

-- The trust of a Recommended deal, read now for the selected row (one unit at the price Auctionator saw), nil when it cannot be.
local function assess(a, now, cut, ah)
  local T = A.Trust
  if not T then return nil end
  local ok, ctx = pcall(T.Context, a.itemID, now, nil, ah)
  if not ok then return nil end
  local ok2, v = pcall(T.Assess, ctx, a.cost / math.max(1, a.qty), cut)
  return ok2 and v or nil
end

-- The market checks of a product you craft (Trust.Valuation: history, pushed, trend, flood, fresh), nil when they cannot be read.
local function market(a, now, ah)
  local T = A.Trust
  if not T then return nil end
  local ok, ctx = pcall(T.Context, a.itemID, now, nil, ah)
  if not ok then return nil end
  ctx.perDay = a.demand
  local ok2, v = pcall(T.Valuation, ctx)
  return ok2 and v or nil
end

-- Why a vendor, disenchant or crate action is as sure as it is, as one check line ({ status, points, text }).
local function reasonOf(a)
  if a.kind == "vendor" then
    return { status = "ok", points = 0, text = L["A vendor always pays its set price: nothing to sell on the AH."] }
  elseif a.kind == "de" then
    if a.deSource == "measured" then
      return { status = "ok", points = 0, text = L["The materials are what your own disenchants gave."] }
    end
    return { status = "warn", points = 0, text = L["The materials are an estimate: too few disenchants of this kind recorded."] }
  elseif a.kind == "crates" then
    if a.confidence == "low" then
      return { status = "warn", points = 0, text = L["What the Favor buys is an estimate."] }
    end
    return { status = "ok", points = 0, text = L["What the Favor buys is learned from your own turn-ins."] }
  end
end

-- The model of the panel for action a. opts: { now (seconds, default time()), horizon (P.HORIZONS key), ah (the resale AH, for
-- the trust read now) }. Returns:
--   listed   units of the item listed on the market it sells on, nil when unknown
--   what     the one sentence of what to do
--   prices   { { label, sub (grey source or age, nil = none), copper, neg (a cost: shown with a minus) }, ... }
--   conf     { level (the plan's: high | medium | low), score (the trust's, nil without trust), trustLevel, label, color,
--              rated (the plan's level is lower than the trust's), checks = { { status, points, text } } }
--   chance, horizonLabel, speed ({ demand, listed } or nil)
--   net, each (net per unit of qty), ret, qty, profit (if everything sells)
function D.Build(a, opts)
  opts = opts or {}
  local now = opts.now or time()
  local hLabel = P.HORIZONS[opts.horizon or P.DEFAULT_HORIZON].label
  local qty = math.max(1, a.qty or 1)
  local units = math.max(1, a.units or qty)
  local unit = a.cost / qty                           -- paid for one unit (a buy, flip, vendor deal or disenchant)
  local gain = a.profit + a.cost                      -- what the sale brings after the cut (all units)
  local sellUnit = (a.sale or gain) / units           -- the price it posts at, before the cut
  local cutPct = (a.sale and a.sale > 0 and a.cut) and a.cut / a.sale * 100 or 0
  local cutText = string.format("%.0f%%", cutPct)
  local m = { listed = num(a.listed), prices = {}, horizonLabel = hLabel, chance = a.chance, qty = qty, net = a.net,
    each = a.net / qty, ret = a.ret, profit = a.profit }
  local function row(label, sub, copper, neg) m.prices[#m.prices + 1] = { label = label, sub = sub, copper = copper, neg = neg } end
  local function parts() for _, p in ipairs(a.parts or {}) do row(p[1], nil, p[2]) end end
  local function cutRow(perUnit)
    if not a.sale then return end
    row(L["AH cut"], nil, a.cut / perUnit, true)
    row(L["After the %.0f%% cut"]:format(cutPct), nil, gain / perUnit)
  end
  local function deposit()
    if (a.deposit or 0) > 0 then row(L["Deposit to post it"], L["lost if it doesn't sell"], a.deposit, true) end
  end
  local kind = a.kind

  if kind == "buy" or kind == "flips" then
    local sub
    if kind == "flips" then sub = L["Earlier scan, %s"]:format(ago(a.age))
    elseif a.source == "picks" then sub = L["Auctionator, %s"]:format(ago(num(a.seen)))
    elseif a.seenAt then sub = L["Sniper scan, %s"]:format(U.Ago(now - a.seenAt)) end
    row(kind == "flips" and L["Buy at %s"]:format(ahName(a.buyAH)) or L["Lowest listing"], sub, unit)
    if qty > 1 then parts() end
    row(kind == "flips" and L["Sell at %s"]:format(ahName(a.sellAH)) or L["Resale price"], L["safe 14-day price"], sellUnit)
    cutRow(units)
    deposit()
    if kind == "flips" then
      m.what = L["Buy %d at %s for %s each and post them at %s at about %s each: you keep %s each after the %s cut, if they sell within %s."]:format(
        qty, ahName(a.buyAH), coins(unit), ahName(a.sellAH), coins(sellUnit), coins(a.profit / qty), cutText, hLabel)
    elseif qty > 1 then
      m.what = L["Buy %d at %s each and post them again at about %s each: you keep %s each after the %s cut, if they sell within %s."]:format(
        qty, coins(unit), coins(sellUnit), coins(a.profit / qty), cutText, hLabel)
    else
      m.what = L["Buy it at %s and post it again at about %s: you keep %s after the %s cut, if it sells within %s."]:format(
        coins(unit), coins(sellUnit), coins(a.profit), cutText, hLabel)
    end
  elseif kind == "craft" or kind == "cooldown" then
    parts()
    row(L["Resale price"], L["the lower of the safe price and today's lowest"], sellUnit)
    cutRow(units)
    deposit()
    if kind == "craft" then
      m.what = L["Craft %d and post them at about %s each: you keep %s in all after the %s cut and the materials, if they sell within %s."]:format(
        qty, coins(sellUnit), coins(a.profit), cutText, hLabel)
    elseif units > 1 then
      m.what = L["Craft %d with the ready cooldown and post them at about %s each: you keep %s in all after the %s cut and the materials, if they sell within %s."]:format(
        units, coins(sellUnit), coins(a.profit), cutText, hLabel)
    else
      m.what = L["Craft it with the ready cooldown and post the result at about %s: you keep %s after the %s cut and the materials, if it sells within %s."]:format(
        coins(sellUnit), coins(a.profit), cutText, hLabel)
    end
  elseif kind == "de" then
    parts()
    row(L["Materials sell for"], nil, a.sale or gain)
    cutRow(1)
    deposit()
    m.what = L["Buy it at %s, disenchant it and post the materials, worth about %s in all: you keep %s after the %s cut, if they sell within %s."]:format(
      coins(a.cost), coins(a.sale or gain), coins(a.profit), cutText, hLabel)
  elseif kind == "vendor" then
    parts()
    row(L["A vendor pays"], nil, gain)
    m.what = L["Buy it at %s and sell it to a vendor for %s: you keep %s, with no AH cut and no deposit."]:format(
      coins(a.cost), coins(gain), coins(a.profit))
  elseif kind == "crates" then
    parts()
    row(L["The Favor is worth"], nil, gain)
    m.what = L["Fill %d crates and turn them in for Merchant's Favor worth %s: you keep %s after the materials and the crates."]:format(
      qty, coins(gain), coins(a.profit))
  end

  -- Confidence: the Sniper's trust (a scan listing's and a flip's come with the action) with each check's reason; a
  -- Recommended deal's is read now; a craft shows the market checks of its product; the rest give their one reason.
  local trust = a.trust
  local checks
  if not trust and kind == "buy" and a.source == "picks" then
    trust = assess(a, now, a.sale and a.sale > 0 and a.cut / a.sale or nil, opts.ah)
  end
  if trust then
    checks = trust.checks
  elseif kind == "craft" or kind == "cooldown" then
    checks = market(a, now, opts.ah)
  else
    local r = reasonOf(a)
    checks = r and { r } or nil
  end
  local level = P.Level(a.confidence)
  local conf = { level = level, checks = checks or {} }
  if trust and num(trust.score) then
    local lv = A.Trust.LEVELS[trust.level]
    conf.score, conf.trustLevel = trust.score, trust.level
    conf.label, conf.color = lv and lv.label or U.ConfText(trust.level), lv and lv.color or "dim"
    conf.rated = trust.level ~= level
  end
  m.conf = conf
  local demand = num(a.demand)
  if demand and demand > 0 then m.speed = { demand = demand, listed = num(a.listed) } end
  return m
end

-- "17 a day of 98 listed" (or "17 a day" when the listing is not known).
function D.SpeedText(speed)
  if speed.listed then return L["%s a day of %d listed"]:format(unitsText(speed.demand), speed.listed) end
  return L["%s a day"]:format(unitsText(speed.demand))
end
