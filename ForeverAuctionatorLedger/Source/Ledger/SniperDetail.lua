-- The detail of one Sniper row (FAL-451): what the pane beside the Sniper lists shows for a selected scan listing, a
-- Recommended deal or a Flips row. Pure, no frames. Nothing here computes a price: the numbers are the row's own, so the
-- pane agrees with the table; only a Recommended deal, which carries no trust yet, gets one read here (Trust.Assess at
-- the open AH, for the selected row alone).
local A = AHLedger
local L = A.L
local U = A.Util

local D = {}
A.SniperDetail = D

-- The name of an auction house for a flip side: "faction" is the player's own (Alliance or Horde), "blackwater" Blackwater.
function D.AHName(ah)
  if ah == "blackwater" then return L["Blackwater"] end
  local faction = UnitFactionGroup and UnitFactionGroup("player")
  return faction == "Alliance" and L["Alliance"] or faction == "Horde" and L["Horde"] or L["faction AH"]
end

local function coins(v) return U.CoinsShort(math.floor((v or 0) + 0.5)) end

-- "+5g a unit (+31%)", plus "+15g for 3" when the row buys several units.
local function profitText(profitUnit, buy, qty, total)
  local t = L["%s a unit (%+.0f%% margin)"]:format(coins(profitUnit), buy > 0 and profitUnit / buy * 100 or 0)
  if qty and qty > 1 then t = t .. ", " .. L["%s for %d"]:format(coins(total or profitUnit * qty), qty) end
  return t
end

-- The pane's model for a row of `kind`:
--   "hit"  a scan listing (Sniper.Hits row)
--   "pick" a Recommended deal (SniperPicks row)
--   "flip" a Flips row (Blackwater.Flips)
-- Returns { kind, itemID, facts = { { key, label, text }, ... }, trust = { score, level, label, color, checks }|nil,
-- note = text|nil }. facts, in order: lowest (the listing or price to buy at), value (the normal value, a 14-day
-- median), cut (the value after the AH cut), profit, age. trust.checks are { status, points, text } in the order of the
-- score; status "ok" passed, "warn" or "bad" did not, "unknown" has no data. now: seconds, default time().
function D.Build(kind, row, now)
  now = now or time()
  local m = { kind = kind, itemID = row.itemID, facts = {} }
  local function fact(key, label, text) m.facts[#m.facts + 1] = { key = key, label = label, text = text } end
  local trust = row.trust
  if kind == "hit" then
    local cut = row.cut or A.Sniper.Cut()
    fact("lowest", L["Lowest listing"], coins(row.unitPrice))
    fact("value", L["Normal value (14-day median)"], coins(row.value))
    fact("cut", L["After the %.0f%% cut"]:format(cut * 100), coins(A.Market.AfterCut(row.value, nil, cut)))
    fact("profit", L["Profit"], profitText(row.estProfitUnit, row.unitPrice, row.qty, row.estProfit))
    fact("age", L["Price age"], row.seenAt and L["Scanned %s"]:format(U.Ago(now - row.seenAt)) or "-")
  elseif kind == "pick" then
    local cut = A.Sniper.Cut()
    -- the row's profit is its safe price after the cut less the price now: the cut line is the safe price's
    fact("lowest", L["Lowest listing"], coins(row.current))
    fact("value", L["Usual price"], coins(row.value))
    fact("cut", L["Safe price after the %.0f%% cut"]:format(cut * 100), coins(A.Market.AfterCut(row.safe, nil, cut)))
    fact("profit", L["Profit"], profitText(row.profit, row.current))
    fact("age", L["Price age"], L["Seen today in Auctionator"])
    if not trust and A.Trust then
      local ok, ctx = pcall(A.Trust.Context, row.itemID, now, nil, nil, row.key)
      if ok then
        local ok2, v = pcall(A.Trust.Assess, ctx, row.current, cut)
        trust = ok2 and v or nil
      end
    end
  elseif kind == "flip" then
    local buyAt, sellAt = D.AHName(row.buyAH), D.AHName(row.sellAH)
    fact("lowest", L["Buy at %s"]:format(buyAt), coins(row.buy))
    fact("value", L["Sell at %s (14-day median)"]:format(sellAt), coins(row.sell))
    fact("cut", L["After the %.0f%% cut"]:format(row.cut * 100), coins(row.afterCut))
    fact("profit", L["Profit"], profitText(row.profit, row.buy))
    local age = row.age and U.Ago(row.age) or L["today"]
    fact("age", L["Price age"], row.listed and L["%d listed, %s"]:format(row.listed, age) or age)
    m.note = L["To buy it, open the %s auction house and scan there: this price is from an earlier scan."]:format(buyAt)
  end
  if trust then
    local lv = A.Trust.LEVELS[trust.level]
    m.trust = { score = trust.score, level = trust.level, label = lv.label, color = lv.color, checks = trust.checks }
  end
  return m
end
