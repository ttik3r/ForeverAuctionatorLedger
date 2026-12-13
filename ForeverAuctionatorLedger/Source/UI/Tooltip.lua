-- Item tooltips. Two parts: "Last sold" / "Last bought" double lines right under
-- Auctionator's own price lines (settings.tooltip.lastTrades), then, last on the tooltip after a blank line,
-- the "Ledger" block with lines of market data and our own trade stats. Each Ledger line is Always / Shift / Off
-- (settings.tooltip.lines: Always, Shift, Alt, Ctrl or Off) and is followed as set; the lines left on Always
-- (verdict, sell chance, market value) are the compact tooltip, the rest shows while holding its key.
-- Line building and the sparkline are pure (tested offline); hooks at the bottom.
-- Idea and the post-call hook follow Auctionator Price History & Trends
-- (Apache-2.0, Anahkas); no code is copied.
local A = AHLedger
local L = A.L
local U = A.Util
local IS = A.ItemStats
local T = {}
A.Tooltip = T

-- Order is the order in the tooltip and in Settings. def = the mode without Shift: the compact tooltip is the
-- verdict (header), rate, market and Last sold (outside this list); the rest waits for Shift.
T.LINES = {
  { key = "runnerUp", label = L["Why this verdict: the runner-up and the margin"], def = "shift" },
  { key = "trendVol", label = L["Trend and volume"], def = "shift" },
  { key = "rate", label = L["Sell chance (24 hours)"], def = "always" },
  { key = "market", label = L["Market value, volatility, daily volume (14 days)"], def = "always" },
  { key = "exact", label = L["Price from another version (random-suffix gear)"], def = "always" },
  { key = "sparks", label = L["Price and volume sparklines"], def = "shift" },
  { key = "sold", label = L["Sales: units, gold, avg, min-max"], def = "shift" },
  { key = "failed", label = L["Expired, cancelled, deposits lost"], def = "shift" },
  { key = "bought", label = L["Purchases: units, avg"], def = "shift" },
  { key = "paid", label = L["Paid and profit per unit"], def = "shift" },
  { key = "flips", label = L["Flips: count, average ROI and hold time (Goblinomics)"], def = "shift" },
  { key = "postHint", label = L["Post price hint (90 days)"], def = "shift" },
  { key = "owned", label = L["Owned by your characters"], def = "shift" },
  { key = "stack", label = L["Whole stack: market, vendor and disenchant value"], def = "shift" },
  { key = "ahLowest", label = L["AH lowest price, units listed and its age"], def = "shift" },
  { key = "vendorPrice", label = L["Vendor sell price of one item"], def = "shift" },
  { key = "craftCost", label = L["Crafted items: cost to make and profit if made and sold"], def = "shift" },
  { key = "bagSlot", label = L["Bags: slots, price a slot, cheapest bag a slot"], def = "shift" },
  { key = "verdict", label = L["Sell verdict: AH, vendor or disenchant; keep or destroy for quest items"], def = "always" },
  { key = "disenchant", label = L["Disenchant: what it gives"], def = "shift" },
  { key = "convert", label = L["Convert first: worth more as another item"], def = "shift" },
  { key = "recipeWhere", label = L["Recipes: where to learn it"], def = "always" },
  { key = "recipeWho", label = L["Recipes: which characters know it or can learn it"], def = "always" },
  { key = "recipeProfit", label = L["Recipes: profit per craft and crafts to pay for the recipe"], def = "shift" },
  { key = "crate", label = L["Crates and writs: cheapest fill, gold per Favor or rep (WoW: Forever)"], def = "always" },
}
T.MODES = { "always", "shift", "alt", "ctrl", "off" }
T.MODE_LABEL = { always = L["Always"], shift = L["Shift"], alt = L["Alt"], ctrl = L["Ctrl"], off = L["Off"] }
-- Where the sell verdict goes: right side of the "Ledger" header, or a line of its own.
T.VERDICT_AT = { { value = "header", text = L["On the Ledger header line"] }, { value = "line", text = L["On its own line"] } }

local C_GOLD, C_GREY, C_WHITE = "|cffffd100", "|cff9d9d9d", "|cffffffff"
local C_BRAND = "|cff66ccff" -- the addon's blue (same as its chat prefix), for the tooltip header
local C_UP, C_DOWN, C_LOW, C_END = "|cff20ff20", "|cffff3030", "|cffff9919", "|r"

-- ## Settings -----------------------------------------------------------------

function T.Defaults()
  local lines = {}
  for _, l in ipairs(T.LINES) do lines[l.key] = l.def end
  return { period = "7d", trendThreshold = 5, lowSupply = 5, hint = true, lastTrades = true,
    verdictAt = "header", hideSellPrice = false,
    lines = lines }
end

local function validMode(m)
  for _, v in ipairs(T.MODES) do if v == m then return true end end
  return false
end

-- settings.tooltip with every missing or invalid value filled from defaults.
local defaultsCache -- read-only: T.Config only reads it, so a refresh allocates nothing
function T.Config(settings)
  settings = settings or (A.DB.Get().settings)
  defaultsCache = defaultsCache or T.Defaults()
  local d = defaultsCache
  local c = settings.tooltip
  if type(c) ~= "table" then c = {}; settings.tooltip = c end
  if type(c.hint) ~= "boolean" then c.hint = d.hint end
  if type(c.lastTrades) ~= "boolean" then c.lastTrades = d.lastTrades end
  if type(c.hideSellPrice) ~= "boolean" then c.hideSellPrice = d.hideSellPrice end
  c.show = nil -- the old block-wide Shift switch: per-line modes replaced it
  if c.verdictAt ~= "header" and c.verdictAt ~= "line" then c.verdictAt = d.verdictAt end
  local okPeriod = false
  for _, p in ipairs(IS.PERIODS) do if p.key == c.period then okPeriod = true end end
  if not okPeriod then c.period = d.period end
  if type(c.trendThreshold) ~= "number" or c.trendThreshold < 0 then c.trendThreshold = d.trendThreshold end
  if type(c.lowSupply) ~= "number" or c.lowSupply < 0 then c.lowSupply = d.lowSupply end
  if type(c.lines) ~= "table" then c.lines = {} end
  for k, v in pairs(d.lines) do
    if not validMode(c.lines[k]) then c.lines[k] = v end
  end
  return c
end

-- ## Sparkline ----------------------------------------------------------------

local BAR = "|TInterface\\Buttons\\WHITE8X8:%d:%d:0:%d:8:8:0:8:0:8:%d:%d:%d|t"
local MIN_BAR = 2

-- Bar heights for values: min value -> MIN_BAR, max -> height, flat -> half.
function T.BarHeights(values, height)
  local lo, hi
  for _, v in ipairs(values) do
    if not lo or v < lo then lo = v end
    if not hi or v > hi then hi = v end
  end
  local out = {}
  for i, v in ipairs(values) do
    out[i] = hi == lo and math.floor(height / 2)
      or U.Round(MIN_BAR + (v - lo) / (hi - lo) * (height - MIN_BAR))
  end
  return out
end

-- Inline-texture bar chart. opts: bars (7), height (12), width (3), color {r,g,b} 0-255.
-- Bars are bottom-aligned by a negative yOffset (texture is centred on the text line).
function T.Sparkline(values, opts)
  opts = opts or {}
  local height, width = opts.height or 12, opts.width or 3
  local vals = IS.Downsample(values or {}, opts.bars or 7)
  local col = opts.color or { 150, 150, 150 }
  local parts = {}
  for i, h in ipairs(T.BarHeights(vals, height)) do
    parts[i] = BAR:format(h, width, -math.floor((height - h) / 2), col[1], col[2], col[3])
  end
  return table.concat(parts)
end

local TREND_RGB = { up = { 64, 220, 64 }, down = { 240, 64, 64 }, stable = { 160, 160, 160 } }
local VOL_RGB, LOW_RGB = { 150, 150, 150 }, { 255, 153, 25 }

-- ## Lines --------------------------------------------------------------------

local function ago(now, t)
  local s = math.max(0, now - t)
  if s < 3600 then return L["%sm"]:format(math.max(1, math.floor(s / 60))) end
  if s < 86400 then return L["%sh"]:format(math.floor(s / 3600)) end
  return L["%sd"]:format(math.floor(s / 86400))
end

local function money(c) return U.CoinsShort(c) end
local function num(x) return tostring(U.Round(x)) end

local function join(parts) return #parts > 0 and table.concat(parts, "   ") or nil end

local builders = {}

local function isPro() return A.Mode and A.Mode.Pro() end

function builders.trendVol(S, Mk, cfg, now)
  if not Mk then return nil end
  local label = C_GREY .. L["Trend %s"]:format(IS.PeriodLabel(cfg.period)) .. C_END
  if not Mk.enough then
    return { text = label, right = C_GREY .. L["Not enough history (%d/%d)"]:format(Mk.n, Mk.need) .. C_END }
  end
  local col = Mk.dir == "up" and C_UP or (Mk.dir == "down" and C_DOWN or C_GREY)
  local words = { up = L["Up"], down = L["Down"], stable = L["Stable"] }
  local rows = { { text = label, right = col .. words[Mk.dir] .. string.format(" %+.1f%%", Mk.pct) .. C_END } }
  if Mk.listedNow then
    local v = num(Mk.listedNow)
    if Mk.avgListed then v = v .. " " .. C_GREY .. L["(avg %s)"]:format(num(Mk.avgListed)) .. C_END end
    rows[#rows + 1] = { text = C_GREY .. L["Listed"] .. C_END, right = v }
  end
  if Mk.lowSupply then rows[#rows + 1] = C_LOW .. L["Low supply"] .. C_END end
  return rows
end

-- Sell chance: SellChance.Chance (24 h), the number the verdict uses, whatever you posted; "(estimate)" when it is
-- the prior only (you never posted the item), "(inferred)" when that prior came from AH scans. Then the sell speed
-- from Auctionator's scans (ScanDiff) when the item has any stored, and the stop-posting flag of the last 30 days
-- (Results.StopOf).
function builders.rate(S)
  local rows = {}
  local c = S.exposure
  if c then
    local badge = S.confidence or (c.confidence == "inferred" and L["estimate"] or nil)
    rows[#rows + 1] = { text = C_GREY .. L["Sell chance"] .. (badge and (" (" .. badge .. ")") or "") .. C_END,
      right = string.format("%d%% ", U.Round(c.chance * 100)) .. C_GREY .. "(" .. L["%sh"]:format(c.horizon) .. ")" .. C_END }
    if c.speed then rows[#rows + 1] = { text = C_GREY .. L["Speed"] .. C_END, right = A.ScanDiff.Text(c.speed) } end
  end
  if S.stop then rows[#rows + 1] = { text = C_DOWN .. L["Stop posting"] .. C_END, right = C_GREY .. L["(%s, 30 days)"]:format(S.stop) .. C_END } end
  return #rows > 0 and rows or nil
end

-- Market value (value right), Volatility and Volume rows. S.value = Market.ComputeValue result.
function T.MarketText(v)
  if not v or not v.value then return nil end
  local left = C_GREY .. L["Market value"] .. C_END
  if v.source == "current" or v.source == "thin" then
    left = left .. " " .. C_GREY .. L["(current price, %s/%s days of history)"]:format(v.days, A.Market.VALUE_MIN_DAYS) .. C_END
  end
  local rows = { { text = left, right = money(v.value) } }
  if v.volatility then
    local word, col = A.Market.VolatilityLabel(v.volatility)
    local rgb = col == "green" and C_UP or (col == "red" and C_DOWN or C_LOW)
    rows[#rows + 1] = { text = C_GREY .. L["Volatility"] .. C_END, right = rgb .. string.format("%.0f%% %s", v.volatility, word) .. C_END }
  end
  if v.volume then rows[#rows + 1] = { text = C_GREY .. L["Volume"] .. C_END, right = L["%s/day"]:format(num(v.volume)) } end
  return rows
end

function builders.market(S) return T.MarketText(S.value) end

-- "~ Price from another version" when Auctionator has no data for this exact link (S.exact == false,
-- History.IsExact); unknown (nil) and exact show nothing.
T.EXACT_TEXT = L["~ Price from another version"]
function T.ExactText(exact)
  if exact ~= false then return nil end
  return C_LOW .. T.EXACT_TEXT .. C_END .. " " .. C_GREY .. L["(no Auctionator data for this suffix)"] .. C_END
end

function builders.exact(S) return T.ExactText(S.exact) end

function builders.sparks(S, Mk)
  if not Mk or not Mk.enough then return nil end
  local parts = { C_GREY .. L["Price"] .. " " .. C_END .. T.Sparkline(Mk.prices, { color = TREND_RGB[Mk.dir] }) }
  if #Mk.volumes >= 2 then
    parts[#parts + 1] = C_GREY .. L["Volume"] .. " " .. C_END ..
      T.Sparkline(Mk.volumes, { color = Mk.lowSupply and LOW_RGB or VOL_RGB })
  end
  return join(parts)
end

function builders.sold(S)
  if S.soldQty <= 0 then return nil end
  local v = L["%sSold%s %d for %s   %sAvg%s %s"]:format(C_GREY, C_END, S.soldQty, money(S.gross), C_GREY,
    C_END, money(S.avgSell))
  if S.minSell and S.maxSell and S.minSell ~= S.maxSell then
    v = v .. string.format("   %s-%s", money(S.minSell), money(S.maxSell))
  end
  if S.perDay then
    v = v .. L["   %s%s/day%s"]:format(C_GREY, S.perDay < 10 and string.format("%.1f", S.perDay) or num(S.perDay), C_END)
  end
  return v
end

function builders.failed(S)
  if S.lostQty <= 0 and S.depositLost <= 0 then return nil end
  local parts = {}
  if S.expired > 0 then parts[#parts + 1] = C_GREY .. L["Expired"] .. " " .. C_END .. S.expired end
  if S.cancelled > 0 then parts[#parts + 1] = C_GREY .. L["Cancelled"] .. " " .. C_END .. S.cancelled end
  if S.depositLost > 0 then parts[#parts + 1] = C_GREY .. L["Deposits lost"] .. " " .. C_END .. money(S.depositLost) end
  return join(parts)
end

function builders.bought(S)
  if S.boughtQty <= 0 then return nil end
  return L["%sBought%s %d for %s   %sAvg%s %s"]:format(C_GREY, C_END, S.boughtQty, money(S.spent), C_GREY,
    C_END, money(S.avgBuy))
end

function builders.paid(S)
  if not S.cost then return nil end
  local label = A.Cost.SOURCE_LABEL[S.costSource]
  local v = L["%sPaid%s %s"]:format(C_GREY, C_END, money(S.cost))
  if label and S.costSource ~= "purchases" then v = v .. " " .. C_GREY .. "(" .. label .. ")" .. C_END end
  if S.profitPerUnit then
    local n = U.Round(S.profitPerUnit)
    v = L["%s   %sProfit%s %s%s%s"]:format(v, C_GREY, C_END, n >= 0 and C_UP or C_DOWN,
      (n < 0 and "-" or "+") .. money(math.abs(n)), C_END)
    if S.profitPct then
      v = v .. string.format(" %s(%+.0f%%)%s", n >= 0 and C_UP or C_DOWN, S.profitPct, C_END)
    end
  end
  return v
end

-- "Flips: 4 · avg ROI +18% · avg hold 2d". f = Flips.ItemROI result.
function T.FlipsText(f)
  if not f or f.flips <= 0 then return nil end
  local roi = f.avgROI or f.roi
  local v = L["%sFlips%s %d"]:format(C_GREY, C_END, f.flips)
  if roi then
    v = v .. L[" \194\183 %savg ROI%s %s%+.0f%%%s"]:format(C_GREY, C_END, roi >= 0 and C_UP or C_DOWN, roi, C_END)
  end
  if f.avgHold then
    local h = f.avgHold
    v = v .. L[" \194\183 %savg hold%s %s"]:format(C_GREY, C_END,
      U.HoldText(h))
  end
  return v
end

function builders.flips(S)
  if not isPro() then return nil end -- Goblinomics only
  return T.FlipsText(S.flips)
end

-- Text of the post hint: typical sell price, median time to sell, how postings above and below fared.
function T.HintText(h)
  if not h then return nil end
  local v = L["%sPost near%s %s %s(%d sold%s)%s"]:format(C_GREY, C_END, money(h.price), C_GREY, h.n,
    h.hours and (", " .. L["~%s to sell"]:format(h.hours < 1 and L["<1h"] or h.hours < 48 and L["%sh"]:format(U.Round(h.hours)) or L["%sd"]:format(U.Round(h.hours / 24)))) or "", C_END)
  local function tier(label, t)
    local p = t and t.rate
    return p and string.format("%s%s%s %d%%", C_GREY, label, C_END, U.Round(p * 100)) or nil
  end
  local a, b = tier(L["at or below"], h.atOrBelow), tier(L["above"], h.above)
  if a or b then v = v .. "   " .. table.concat({ a or "", b or "" }, a and b and "   " or "") end
  if h.badge then v = v .. " " .. C_GREY .. "(" .. h.badge .. ")" .. C_END end
  return v
end

function builders.postHint(S) return T.HintText(S.hint) end

-- "Owned 14: Aldric 6, Brynna 8" (units in bags, bank, mail and on the AH); at most 4 characters.
T.OWNED_CHARS = 4
function T.OwnedText(o, allChars)
  if not o or o.total <= 0 then return nil end
  local parts = {}
  for i, e in ipairs(o.chars) do
    if i > T.OWNED_CHARS then
      parts[#parts + 1] = C_GREY .. L["+%s more"]:format(#o.chars - T.OWNED_CHARS) .. C_END
      break
    end
    parts[#parts + 1] = A.Inventory.ShortName(e.char, allChars) .. " " .. e.total
  end
  return L["%sOwned%s %d: %s"]:format(C_GREY, C_END, o.total, table.concat(parts, ", "))
end

function builders.owned(S) return T.OwnedText(S.owned, S.ownedChars) end

-- "16 slots · 15s a slot · Cheapest now: Netherweave Bag 12s a slot"; b = BagSlots.ForItem result (nil: not a bag).
-- No price: no price a slot; no finished pass yet (or no bag to compare): no cheapest part.
function T.BagSlotText(b)
  if not (b and b.slots) then return nil end
  local sep = C_GREY .. " · " .. C_END
  local parts = { (b.slots == 1 and L["%d slot"] or L["%d slots"]):format(b.slots) }
  if b.perSlot then parts[#parts + 1] = L["%s a slot"]:format(money(b.perSlot)) end
  local best = b.best
  if best then
    if best.itemID == b.itemID then parts[#parts + 1] = C_UP .. L["The cheapest now"] .. C_END
    else
      local name = A.Market.NameOf(best.itemID) or L["item %s"]:format(best.itemID)
      parts[#parts + 1] = L["%sCheapest now:%s %s %s a slot"]:format(C_GREY, C_END, name, money(best.perSlot))
    end
  end
  return table.concat(parts, sep)
end

function builders.bagSlot(S) return T.BagSlotText(S.bagSlot) end

-- "AH beats vendor" with the margin right: the verdict's runner-up. v = Verdict.Compute result;
-- nil without a runner-up (nothing to compare).
local WAY_NAME = { ah = L["AH"], vendor = L["vendor"], de = L["disenchant"] }
local WAY_WORD = { ah = C_UP .. L["AH"], vendor = C_LOW .. L["Vendor"], de = "|cffa335ee" .. L["Disenchant"] }
function T.RunnerUpText(v)
  if not (v and v.runner) then return nil end
  return { text = L["%s%s %sbeats%s %s %s"]:format(WAY_WORD[v.best], C_END, C_GREY, C_END, WAY_NAME[v.runner], money(v.runnerNet)),
    right = C_UP .. "+" .. money(v.margin) .. C_END }
end

function builders.runnerUp(S) return T.RunnerUpText(S.verdict) end

-- Header form: one coloured word, "AH", "VENDOR" or "DISENCHANT"; nil without a runner-up, like the line, except
-- for a bound item (v.bound: the AH is no way, so the one way left is the advice). A kept item (Ledger/Kept.lua,
-- v = T.KEPT) or a quest item a quest uses (SellAdvisor.QUEST_KEEP) says "KEEP": no way to sell it is suggested;
-- a quest item no quest uses that nothing pays for says "DESTROY" (SellAdvisor.DESTROY).
local VERDICT_WORD = { ah = C_UP .. L["AH"], vendor = C_LOW .. L["VENDOR"], de = "|cffa335ee" .. L["DISENCHANT"], keep = "|cff80c0ff" .. L["KEEP"],
  destroy = C_DOWN .. L["DESTROY"] }
T.KEPT = { best = "keep", kept = true }
function T.VerdictWord(v)
  if not (v and (v.runner or v.kept or v.bound or v.destroy)) then return nil end
  return VERDICT_WORD[v.best] .. C_END
end

-- The verdict line when it is not on the header: "Sell verdict AH" with the same coloured word.
function builders.verdict(S, Mk, cfg)
  local word = T.VerdictWord(S.verdict)
  if cfg.verdictAt == "header" or not word then return word end
  return C_GREY .. L["Sell verdict"] .. " " .. C_END .. word
end

-- "Worth more as Linen Bolt (+12s each after the cut)"; v = Convert.Verdict result, nil when none.
function T.ConvertText(v)
  if not v then return nil end
  local name = (A.Market.NameOf and A.Market.NameOf(v.outputID)) or v.name or L["item %s"]:format(v.outputID)
  return L["Worth more as %s %s(%s+%s%s each after the cut)%s"]:format(name, C_GREY, C_UP, money(v.gain), C_GREY, C_END)
end

-- "Disenchant (estimate)" with the value right, then one indented row per material: icon, name in its quality colour, dim
-- "4-6x 75%", and the line's expected value right. d =
-- ItemStats.Destroy result: the one disenchant value (after the AH cut, as the deals and the bag advisor show it) and
-- its source: "estimate" (the static table), "your N casts" (measured) or "Auctionator" (its own price; when our yield is known
-- but none of its materials is priced, its materials and chances are listed too, as "Auctionator, materials not priced").
T.DE_INDENT = "    " -- one tab's width: the tooltip does not draw tab characters
local function rangeText(lo, hi)
  local function n(x) return (string.format("%.1f", x):gsub("%.0$", "")) end
  if lo == hi then return n(lo) end
  return n(lo) .. "-" .. n(hi)
end
-- The item's inline icon, "" while the client has not loaded it.
local function itemIcon(id)
  local get = C_Item and C_Item.GetItemIconByID or GetItemIcon
  if not get then return "" end
  local ok, icon = pcall(get, id)
  if ok and icon then return "|T" .. icon .. ":0|t " end
  return ""
end
function T.DisenchantLines(d)
  if not (d and d.net and d.source) then return nil end
  local src = d.source == "measured" and L["your %d casts"]:format(d.deN or 0)
    or d.source == "estimate" and L["estimate"]
    or d.mats and L["Auctionator, materials not priced"] or "Auctionator"
  local out = { { text = C_GREY .. L["Disenchant"] .. " (" .. src .. ")" .. C_END, right = money(d.net) } }
  local keep = d.ah and 1 - U.Cut(d.ah) or 1 -- rows after the AH cut, like the header
  local function qualityColor(id)
    local ok, q = pcall(C_Item and C_Item.GetItemQualityByID or error, id)
    local c = ok and q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    local hex = c and c.hex
    return hex and (hex:sub(1, 2) == "|c" and hex or "|c" .. hex) or C_WHITE
  end
  for _, m in ipairs(d.mats or {}) do
    local name = (A.Market.NameOf and A.Market.NameOf(m.id)) or L["item %s"]:format(m.id)
    local color = qualityColor(m.id)
    local lo, hi = m.low or m.qty, m.high or m.qty
    local value = m.price and m.price > 0 and money(U.Round(m.price * (m.qty or (lo + hi) / 2) * m.chance * keep))
      or (C_GREY .. L["no price"] .. C_END)
    out[#out + 1] = { text = T.DE_INDENT .. itemIcon(m.id) .. color .. name .. C_END .. " " .. C_GREY
      .. rangeText(lo, hi) .. "x " .. U.Round(m.chance * 100) .. "%" .. C_END, right = value }
  end
  return out
end
function builders.disenchant(S) return T.DisenchantLines(S.deValue) end

-- "Stack of 20: market 12g, vendor 3g, disenchant 1g"; st = { n, market, vendor, de } unit values times the stack.
function T.StackText(st)
  if not (st and st.n and st.n > 1) then return nil end
  local parts = {}
  if st.market then parts[#parts + 1] = C_GREY .. L["Market"] .. " " .. C_END .. money(st.market * st.n) end
  if st.vendor and st.vendor > 0 then parts[#parts + 1] = C_GREY .. L["Vendor"] .. " " .. C_END .. money(st.vendor * st.n) end
  if st.de then parts[#parts + 1] = C_GREY .. L["Disenchant"] .. " " .. C_END .. money(st.de * st.n) end
  if #parts == 0 then return nil end
  return L["%sStack of %d%s   %s"]:format(C_GREY, st.n, C_END, table.concat(parts, "   "))
end
function builders.stack(S) return T.StackText(S.stack) end

-- "AH lowest 12g (14 listed, 1h ago)"; a = { price, listed, t } (t: when the price was seen), the parts left out when unknown.
function T.AHLowestText(a, now)
  if not (a and a.price and a.price > 0) then return nil end
  local parts = {}
  if a.listed then parts[#parts + 1] = L["%d listed"]:format(a.listed) end
  if a.t then parts[#parts + 1] = L["%s ago"]:format(ago(now, a.t)) end
  local text = C_GREY .. L["AH lowest"] .. C_END
  if #parts > 0 then text = text .. " " .. C_GREY .. table.concat(parts, ", ") .. C_END end
  return { text = text, right = money(a.price) }
end
function builders.ahLowest(S, Mk, cfg, now) return T.AHLowestText(S.ahLowest, now) end

-- "Vendor 3g" for a single item; a stack has it in the stack line (shown here when that line is off).
function T.VendorText(v)
  if not (v and v > 0) then return nil end
  return { text = C_GREY .. L["Vendor"] .. C_END, right = money(v) }
end
function builders.vendorPrice(S) return T.VendorText(S.vendorPrice) end

-- Crafted item: "Cost to make 12g (Tailoring, known by Aldric)" / "(Tailoring, not learned)" and "Profit if made and
-- sold +3g after the cut" (the loss in red). c = { cost, profit, prof, known = {chars}, chars } per item.
function T.CraftLines(c)
  if not (c and c.cost) then return nil end
  local who = #c.known > 0 and L["known by %s"]:format(A.RecipeSources.Names(c.known, c.chars)) or L["not learned"]
  local out = { L["%sCost to make%s %s %s(%s)%s"]:format(C_GREY, C_END, money(c.cost), C_GREY,
    c.prof and (c.prof .. ", " .. who) or who, C_END) }
  if c.profit then
    out[2] = L["%sProfit if made and sold%s %s%s%s%s %safter the cut%s"]:format(C_GREY, C_END, c.profit >= 0 and C_UP or C_DOWN,
      c.profit >= 0 and "+" or "-", money(math.abs(c.profit)), C_END, C_GREY, C_END)
  end
  return out
end
function builders.craftCost(S) return T.CraftLines(S.craft) end

-- What making one unit of a crafted item costs and earns, or nil (not a product we know a recipe of, a material
-- with no price). Prices follow the Crafts page's chains; the recipe is found through an index built once.
function T.CraftFor(db, itemID)
  local c = A.RecipeSources.CraftOf(db, itemID, A.Modules.On("recipes"))
  if not c then return nil end
  local buy, sell = A.Crafting.Chains(db)
  local bd = A.Crafting.Breakdown(c.rec, buy, nil, sell)
  if not bd.cost then return nil end
  local q = c.rec.q or 1
  c.cost = U.Round(bd.cost / q)
  c.profit = bd.profit and U.Round(bd.profit / q) or nil
  return c
end

-- Auctionator's lowest price now with the units listed (its last scan day's quantity) and when it was seen: the
-- last scan's time on the day of a scan, else the day. nil without a price.
function T.AHLowestFor(itemID, dbKey, now)
  local H = A.History
  if not H then return nil end
  -- a version's own key (gr: gear) prices that version, as H.HomePriceOf does; else the item id
  local price
  if dbKey and dbKey ~= tostring(itemID) then price = H.HomePrice(nil, dbKey) -- no own price: no line, never the base item's
  else price = H.HomePrice(itemID, dbKey) end
  if not (price and price > 0) then return nil end
  local a = { price = price }
  local key = dbKey or (itemID and tostring(itemID))
  local day = key and H.LastDay(key)
  a.listed = day and H.AvailableOn(key, day) or nil
  local days = H.AuctionAge(dbKey or itemID)
  if days == 0 then
    local t = H.LastScanTime()
    a.t = t and t <= now and now - t < 86400 and t or nil
  elseif days then
    a.t = now - days * 86400
  end
  return a
end

function builders.convert(S) return T.ConvertText(S.convert) end
function builders.crate(S) return S.crate end

-- Recipe items (Ledger/RecipeSources.lua); r = RecipeSources.ForTooltip result, nil for other items.
-- "Sold by Kendor Kabonka (Stormwind City) for 40s (Classic data)"
function T.RecipeWhereText(r)
  if not r then return nil end
  return r.where .. (r.classic and (" " .. C_GREY .. L["(Classic data)"] .. C_END) or "")
end

-- "Your best: Aldric, Friendly" (green when it is enough, red when not) for a recipe that needs a standing, once one of
-- your characters has a standing recorded with that faction (grey "not recorded yet" until one has); else nil.
function T.RecipeStandingText(r)
  local rep = r and r.rep
  local text = rep and A.RecipeSources.StandingText(rep, r.chars)
  if not text then return nil end
  return (not rep.best and C_GREY or rep.met and C_UP or C_DOWN) .. text .. C_END
end

-- "You know it: Aldric   Can learn: Brynna"; "Needs Tailoring 125" when no character has it.
function T.RecipeWhoText(r)
  if not r then return nil end
  local parts = {}
  local RS = A.RecipeSources
  if #r.known > 0 then parts[#parts + 1] = C_UP .. L["You know it:"] .. C_END .. " " .. RS.Names(r.known, r.chars) end
  if #r.can > 0 then parts[#parts + 1] = C_GOLD .. L["Can learn:"] .. C_END .. " " .. RS.Names(r.can, r.chars) end
  if #parts == 0 and r.short and #r.short > 0 then
    return C_GREY .. L["Short of the standing:"] .. C_END .. " " .. RS.Names(r.short, r.chars)
  end
  if #parts == 0 then
    local row = r.row
    return row.prof and row.skill and (C_GREY .. L["Needs %s %s"]:format(row.prof, row.skill) .. C_END) or nil
  end
  return table.concat(parts, "   ")
end

-- "Each craft +1g 20s   Pays for itself after 12 crafts"; nil without a profit (a price missing, an enchant).
function T.RecipeProfitText(r)
  if not (r and r.profit) then return nil end
  local each = L["%sEach craft%s %s%s%s%s"]:format(C_GREY, C_END, r.profit >= 0 and C_UP or C_DOWN,
    r.profit >= 0 and "+" or "-", money(math.abs(r.profit)), C_END)
  if not r.payback then return each end
  return (r.payback == 1 and L["%s   %sPays for itself after %d craft%s"] or L["%s   %sPays for itself after %d crafts%s"]):format(each, C_GREY, r.payback, C_END)
end

function builders.recipeWhere(S)
  local where = T.RecipeWhereText(S.recipe)
  local standing = where and T.RecipeStandingText(S.recipe)
  return standing and { where, standing } or where
end
function builders.recipeWho(S) return T.RecipeWhoText(S.recipe) end
function builders.recipeProfit(S) return T.RecipeProfitText(S.recipe) end

-- Is a line with this mode shown with these modifiers held? mods: { shift, alt, ctrl } (true alone: Shift).
function T.Visible(mode, mods)
  if mode == "always" then return true end
  if mods == true then return mode == "shift" end
  return type(mods) == "table" and (mode == "shift" or mode == "alt" or mode == "ctrl") and mods[mode] == true
end

-- A builder returns a string, a row { text, right } (right: the value, right-aligned by AddDoubleLine) or a list of those.
local function pushRows(out, key, t)
  if type(t) ~= "table" then out[#out + 1] = { key = key, text = t }
  elseif t.text ~= nil then out[#out + 1] = { key = key, text = t.text, right = t.right }
  else for _, x in ipairs(t) do pushRows(out, key, x) end end
end

local HOLD = { shift = L["Shift"], alt = L["Alt"], ctrl = L["Ctrl"] }
local function holdHint(need)
  if need.shift and not (need.alt or need.ctrl) then return L["Hold Shift for more"] end
  local names = {}
  for _, m in ipairs({ "shift", "alt", "ctrl" }) do if need[m] then names[#names + 1] = HOLD[m] end end
  return L["Hold %s for more"]:format(table.concat(names, "/"))
end

-- Returns an array of { key, text } for the lines to show, in T.LINES order (a builder may return several texts: one
-- entry each), then the grey "Hold Shift for more" hint (Alt and Ctrl named when lines wait for them) when lines with
-- content are hidden. With verdictAt = "header" a shown verdict is `header` = { key, text } instead of an array entry.
-- S: ItemStats.Compute result, Mk: ItemStats.Market result or nil, shift: whether Shift is held, or { shift, alt, ctrl }.
function T.BuildLines(S, Mk, cfg, shift, now)
  local out, need = {}, {}
  for _, l in ipairs(T.LINES) do
    local mode = cfg.lines[l.key] or l.def
    -- a stack's vendor value is in the stack line: the plain Vendor line is for single items and for stacks whose stack
    -- line is not shown now (off, or waiting for a key that is not held)
    local stackShown = l.key == "vendorPrice" and S.stack and cfg.lines.stack ~= "off" and T.Visible(cfg.lines.stack, shift)
      and T.StackText(S.stack)
    if mode ~= "off" and not stackShown then
      local text = builders[l.key](S, Mk, cfg, now)
      if text then
        if not T.Visible(mode, shift) then need[mode] = true
        elseif l.key == "verdict" and cfg.verdictAt == "header" then out.header = { key = l.key, text = text }
        else pushRows(out, l.key, text) end
      end
    end
  end
  if next(need) and cfg.hint then
    out[#out + 1] = { key = "hint", text = holdHint(need), grey = true }
  end
  return out
end

-- Unit values of the stack under the cursor: { n, market, vendor, de }, each nil when unknown.
function T.StackValues(item, now, extra)
  local db = A.DB.Get()
  local key = (A.History and A.History.DBKeyForItem(item.link or item.itemID)) or tostring(item.itemID)
  local v = A.Market.ValueOf(key, now)
  local d = extra.deValue
  if d == nil and A.Modules.On("disenchant") then d = IS.Destroy(item, now) end
  return { n = item.stack, market = v and v.value or nil, vendor = A.History and A.History.VendorPrice(item.itemID, item.link) or nil,
    de = d and d.net or nil }
end

-- Output of the stats for an item in the shape the tooltip needs.
-- item = { itemID, name, link, flags (SellAdvisor.TooltipFlags) }, dbKey for the market side (nil = no market data).
function T.Gather(item, dbKey, cfg, now)
  now = now or time()
  local S = IS.Stats(A.DB.Get(), item, cfg.period, now)
  local Mk = IS.MarketFor(dbKey, cfg.period, cfg, now)
  local extra = {}
  if cfg.lines.postHint ~= "off" then extra.hint = IS.Hint(A.DB.Get(), item, now) end
  if cfg.lines.owned ~= "off" and item.itemID then
    extra.owned, extra.ownedChars = IS.Owned(A.DB.Get(), item.itemID, now)
  end
  if cfg.lines.disenchant ~= "off" and item.itemID and A.Modules.On("disenchant") then
    local d = IS.Destroy(item, now)
    extra.deValue = d and d.net and d or nil
  end
  if cfg.lines.stack ~= "off" and item.itemID and (item.stack or 0) > 1 then extra.stack = T.StackValues(item, now, extra) end
  if cfg.lines.ahLowest ~= "off" and item.itemID then extra.ahLowest = T.AHLowestFor(item.itemID, dbKey, now) end
  if cfg.lines.vendorPrice ~= "off" and item.itemID and A.History then -- BuildLines drops it where the stack line shows
    extra.vendorPrice = A.History.VendorPrice(item.itemID, item.link)
  end
  if cfg.lines.craftCost ~= "off" and item.itemID and A.Modules.On("crafts") then
    extra.craft = T.CraftFor(A.DB.Get(), item.itemID)
  end
  if cfg.lines.bagSlot ~= "off" and item.itemID then extra.bagSlot = A.BagSlots.ForItem(item.itemID, item.slots) end
  if cfg.lines.flips ~= "off" and A.Flips and isPro() then extra.flips = A.Flips.ItemROI(item.itemID, item.name) end
  if cfg.lines.market ~= "off" then
    local key = dbKey or (item.itemID and tostring(item.itemID))
    if key then extra.value = A.Market.ValueOf(key, now) end
  end
  if cfg.lines.exact ~= "off" and A.History then extra.exact = A.History.IsExact(item.link or item.itemID) end
  local db = A.DB.Get()
  -- a kept item, or one you hold no more than a Targets keep row asks for: read outside the stats cache, a mark shows at once
  local kept = item.itemID and (A.Kept.Is(db, item.itemID) or A.Targets.AtKeep(db, item.itemID, now))
  if kept then
    if cfg.lines.verdict ~= "off" then extra.verdict = T.KEPT end -- no runner-up or convert hint: nothing to sell
  else
    if cfg.lines.verdict ~= "off" or cfg.lines.runnerUp ~= "off" then extra.verdict = A.SellAdvisor.ForItem(item, now) end
    if cfg.lines.convert ~= "off" and A.Convert then extra.convert = A.Convert.ForItem(item.itemID, now) end
  end
  if item.itemID and A.Modules.On("recipes")
    and (cfg.lines.recipeWhere ~= "off" or cfg.lines.recipeWho ~= "off" or cfg.lines.recipeProfit ~= "off") then
    extra.recipe = A.RecipeSources.ForTooltip(A.DB.Get(), item.itemID, A.History and A.History.HomePrice)
  end
  if cfg.lines.crate ~= "off" and item.itemID and A.Favor and A.Modules.On("crates") then
    extra.crate = A.Favor.TooltipText(A.DB.Get(), item.itemID, now)
  end
  if next(extra) then S = setmetatable(extra, { __index = S }) end
  return S, Mk
end

-- Example data for the options preview when there are no records yet.
function T.Sample(now)
  local S = { soldQty = 12, gross = 1440000, cut = 72000, expired = 3, cancelled = 1, lostQty = 4, depositLost = 1800,
    boughtQty = 5, spent = 400000, avgSell = 120000, minSell = 100000, maxSell = 140000, avgBuy = 80000,
    exposure = { chance = 0.8, horizon = 24, confidence = "medium" }, sellChance = 0.8,
    perDay = 1.7, cost = 80000, costSource = "purchases",
    profitPerUnit = 34000, profitPct = 42.5, hasTrades = true,
    flips = { flips = 4, qty = 9, profit = 150000, roi = 18.4, avgROI = 17.6, avgHold = 2 * 86400 },
    owned = { total = 14, chars = { { char = "Aldric-Realm", total = 6 }, { char = "Brynna-Realm", total = 8 } } },
    verdict = { best = "ah", net = 51200, runner = "vendor", runnerNet = 50000, margin = 1200, chance = 0.8, hours = 24 },
    value = { value = 118000, source = "median", days = 12, volatility = 6.4, volume = 340 },
    hint = { price = 125000, low = 100000, high = 140000, n = 12, hours = 6, atOrBelow = { rate = 0.9, units = 20 }, above = { rate = 0.4, units = 10 } } }
  local Mk = { enough = true, n = 7, pct = 12.3, dir = "up", prices = { 100, 104, 103, 109, 111, 108, 115 },
    volumes = { 12, 10, 9, 7, 6, 4, 3 }, listedNow = 3, avgListed = 7.3, lowSupply = false }
  return S, Mk
end

-- Add the block to a tooltip, under a blank line. Returns true when something was added.
function T.AddBlock(tooltip, S, Mk, cfg, shift, now)
  local lines = T.BuildLines(S, Mk, cfg, shift, now)
  if #lines == 0 and not lines.header then return false end
  tooltip:AddLine(" ")
  if lines.header then tooltip:AddDoubleLine(C_BRAND .. "Ledger" .. C_END, lines.header.text)
  else tooltip:AddLine(C_BRAND .. "Ledger" .. C_END) end
  for _, l in ipairs(lines) do
    if l.grey then tooltip:AddLine(l.text, 0.55, 0.55, 0.55)
    elseif l.right then tooltip:AddDoubleLine(l.text, l.right, 1, 1, 1, 1, 1, 1)
    else tooltip:AddLine(l.text, 1, 1, 1, false) end
  end
  return true
end

-- Rows for the last sold / last bought lines: { text = "Last sold <grey>2h</grey>", price = unit copper }, sold first.
-- last = ItemStats.LastTrades result or nil.
function T.LastTradeLines(last, now)
  local out = {}
  if not last then return out end
  local function add(word, t, price)
    if not t then return end
    out[#out + 1] = { text = word .. " " .. C_GREY .. ago(now, t) .. C_END, price = price }
  end
  add(L["Last sold"], last.soldT, last.soldUnit)
  add(L["Last bought"], last.boughtT, last.boughtUnit)
  return out
end

-- ## Hooks (game only) --------------------------------------------------------

local done = setmetatable({}, { __mode = "k" }) -- tooltips that got the Ledger block
local lastDone = setmetatable({}, { __mode = "k" }) -- tooltips that got the last sold / bought lines
local pending = setmetatable({}, { __mode = "k" }) -- tooltips waiting for the block: the post call's data (false: none)
local onUpdateHooked = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
-- Frame (GetTime) and item id of the last deferred block, and the item id whose block goes on at once: its owner
-- re-set the tooltip in the same frame the deferred block went on, so a deferred block would never be drawn.
local addedT, addedID, refill = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })

local function readable(v)
  return not issecretvalue or not issecretvalue(v)
end

-- Units in the stack the tooltip's item GUID points at (bag, bank or equipment slot), or nil (a link, no GUID).
function T.StackOf(data)
  local guid = data and data.guid
  if not (readable(guid) and type(guid) == "string" and C_Item and C_Item.GetItemLocation and C_Item.GetStackCount) then return nil end
  local ok, loc = pcall(C_Item.GetItemLocation, guid)
  if not ok or type(loc) ~= "table" then return nil end
  local ok2, n = pcall(C_Item.GetStackCount, loc)
  if ok2 and readable(n) and type(n) == "number" and n > 0 then return n end
  return nil
end

-- ## Vendor sell price ----------------------------------------------------------
-- settings.tooltip.hideSellPrice drops the client's Sell Price line from item tooltips, for players whose
-- other addons already show vendor value. T.HideSellPrice is a SellPrice line pre-call: returning true
-- consumes the line before the client adds its text and money (min and max included).
function T.HideSellPrice()
  return A.DB.ready and T.Config().hideSellPrice or false
end

local function onCleared(self)
  if done[self] and addedT[self] ~= nil and GetTime and addedT[self] == GetTime() then refill[self] = addedID[self] end
  done[self] = nil; lastDone[self] = nil; pending[self] = nil
end

local function trackLifecycle(tooltip)
  if hooked[tooltip] or not tooltip.HookScript then return end
  hooked[tooltip] = true
  pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", onCleared)
  pcall(tooltip.HookScript, tooltip, "OnHide", function(self) refill[self] = nil end)
end

-- { itemID, name, link } of the item a tooltip shows, or nil. data: the tooltip data when the caller has it.
local function identify(tooltip, data)
  local id, link = data and data.id, data and data.hyperlink
  if not link and tooltip.GetItem then
    local _, l = tooltip:GetItem()
    link = l
  end
  if not readable(id) or not readable(link) then return nil end
  if type(link) ~= "string" then link = nil end
  if type(id) ~= "number" then id = link and U.ItemIDFromLink(link) or nil end
  if not id and not link then return nil end
  local name = link and U.NameFromLink(link)
  if not name and id and C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(id) end
  return { itemID = id, name = name, link = link }
end

-- Where the tooltip's copy of the item is: "equipped", "bags" (bags or bank) or nil (not this character's: a
-- link). The tooltip data's item GUID tells (C_Item.GetItemLocation); without one the item counts as held when
-- this character has a copy in its bags or bank, and as equipped when it wears one.
function T.HeldAt(data, itemID)
  local guid = data and data.guid
  if readable(guid) and type(guid) == "string" and C_Item and C_Item.GetItemLocation then
    local ok, loc = pcall(C_Item.GetItemLocation, guid)
    if ok and type(loc) == "table" and loc.IsEquipmentSlot then
      local okE, eq = pcall(loc.IsEquipmentSlot, loc)
      if okE and eq == true then return "equipped" end
      return "bags"
    end
  end
  if not itemID then return nil end
  local isEq = (C_Item and C_Item.IsEquippedItem) or IsEquippedItem
  if type(isEq) == "function" then
    local ok, eq = pcall(isEq, itemID)
    if ok and eq == true then return "equipped" end
  end
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  if type(count) == "function" then
    local ok, n = pcall(count, itemID, true)
    if ok and readable(n) and type(n) == "number" and n > 0 then return "bags" end
  end
  return nil
end

-- Money as Auctionator writes its own price lines (coin icons, padded to line up).
local function priceText(copper)
  return A.History.PaddedMoney(copper) or U.Coins(copper, true)
end

-- Last sold / last bought, once per tooltip. The label keeps AddDoubleLine's default colour, which is
-- what Auctionator's own lines use, and the age is grey; the price is white like theirs. Returns true when a line was added.
local function addLastTrades(tooltip, item, cfg)
  if lastDone[tooltip] or not cfg.lastTrades then return false end
  lastDone[tooltip] = true
  local now = time()
  local rows = T.LastTradeLines(IS.LastTrades(A.DB.Get(), item, now), now)
  for _, row in ipairs(rows) do
    tooltip:AddDoubleLine(row.text, C_WHITE .. priceText(row.price) .. C_END)
  end
  return #rows > 0
end

-- The tooltip's text, one line each (the tooltip data's lines, else its left font strings); unreadable lines skipped.
local function tooltipText(tooltip, data)
  local parts = {}
  if data and type(data.lines) == "table" then
    for _, l in ipairs(data.lines) do
      local t = type(l) == "table" and l.leftText
      if readable(t) and type(t) == "string" then parts[#parts + 1] = t end
    end
  end
  local name = #parts == 0 and tooltip.GetName and tooltip.NumLines and tooltip:GetName()
  if name then
    for i = 1, tooltip:NumLines() do
      local fs = _G[name .. "TextLeft" .. i]
      local t = fs and fs.GetText and fs:GetText()
      if readable(t) and type(t) == "string" then parts[#parts + 1] = t end
    end
  end
  return table.concat(parts, "\n")
end

-- A Waylaid Crate the crate table does not know: its bundles come from its own tooltip (Favor.ParseBundles, English).
-- Runs with the Crates module on, whether or not the tooltip lines module is.
local function learnCrate(tooltip, data, item)
  if not (item.itemID and type(item.name) == "string" and item.name:find("^Waylaid Crate")) then return end
  if A.Favor.IsCrate(A.DB.Get(), item.itemID) then return end -- in the table or learned already
  local b = A.Favor.ParseBundles(tooltipText(tooltip, data))
  if b then A.Favor.LearnBundles(A.DB.Get(), item.itemID, b) end
end

-- Adds the Last sold / bought rows and the Ledger block to a tooltip; the post call's body (tests call it).
local function process(tooltip, data)
  if not A.DB.ready then return end
  local tipOn, cratesOn = A.Modules.On("tooltip"), A.Modules.On("crates")
  if not (tipOn or cratesOn) then return end
  if tooltip.IsForbidden and tooltip:IsForbidden() then return end
  local item = identify(tooltip, data)
  if not item then return end
  if cratesOn then learnCrate(tooltip, data, item) end
  if not tipOn then return end
  local cfg = T.Config()
  local now = time()
  -- Auctionator's hook normally added the last sold / bought lines already; this covers the items it
  -- does not price (and a missing Auctionator).
  local added = addLastTrades(tooltip, item, cfg)
  local shift = { shift = IsShiftKeyDown and IsShiftKeyDown() or false, alt = IsAltKeyDown and IsAltKeyDown() or false,
    ctrl = IsControlKeyDown and IsControlKeyDown() or false }
  if not done[tooltip] then
    local dbKey = A.History and A.History.DBKeyForItem(item.link or item.itemID)
    item.flags, item.held = A.SellAdvisor.TooltipFlags(data), T.HeldAt(data, item.itemID)
    item.stack = T.StackOf(data)
    if cfg.lines.bagSlot ~= "off" then item.slots = A.BagSlots.Seen(A.DB.Get(), item.itemID, data) end
    local S, Mk = T.Gather(item, dbKey, cfg, now)
    if T.AddBlock(tooltip, S, Mk, cfg, shift, now) then
      done[tooltip] = true
      added = true
    end
  end
  if added and tooltip.Show then tooltip:Show() end
end

T.Process = process

-- Last sold / bought now: right after Auctionator wrote its Auction line (AddAuctionTip), else in our post
-- call for the items it does not price, so they stay above the lines other addons add.
local function lastTradesNow(tooltip, data)
  if not A.DB.ready or lastDone[tooltip] or not A.Modules.On("tooltip") then return end
  if tooltip.IsForbidden and tooltip:IsForbidden() then return end
  trackLifecycle(tooltip)
  local item = identify(tooltip, data)
  if item then addLastTrades(tooltip, item, T.Config()) end
end

local function onAuctionTip(tooltip) lastTradesNow(tooltip) end

local function guarded(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then A.Debug("tooltip error: " .. tostring(err)) end
  end
end

local safeProcess, safeAuctionTip, safeLastTrades = guarded(process), guarded(onAuctionTip), guarded(lastTradesNow)

-- Does the tooltip show another item than the post call's data (both readable)? Then its fill was
-- replaced without a clear, and the pending block belongs to nothing on it.
local function showsOther(tooltip, data)
  local id = data.id
  if not readable(id) or type(id) ~= "number" or not tooltip.GetItem then return false end
  local ok, _, link = pcall(tooltip.GetItem, tooltip)
  if not ok or not readable(link) or type(link) ~= "string" then return false end
  local shown = U.ItemIDFromLink(link)
  return shown ~= nil and shown ~= id
end

-- The block waits for the tooltip's next OnUpdate, so it comes after every line other addons add while the
-- tooltip is set (their post calls, their hooks on SetBagItem and the like). A hooked OnUpdate runs after the
-- tooltip's own, so GameTooltip's timed refresh gets its block back in the same frame. A tooltip whose
-- OnUpdate cannot be hooked gets the block at once, and so does one whose owner re-sets it every frame after
-- the tooltip's OnUpdate (the profession window's crafted item icon, TradeSkillItem_OnEnter in its OnUpdate):
-- once a re-set wipes the deferred block in the frame it went on, that item gets it in the post call until the
-- tooltip hides or shows another item.
local function runPending(tooltip)
  local data = pending[tooltip]
  if data == nil then return end
  pending[tooltip] = nil
  if data and showsOther(tooltip, data) then return end
  safeProcess(tooltip, data or nil)
  if done[tooltip] and data and readable(data.id) then addedT[tooltip], addedID[tooltip] = GetTime and GetTime(), data.id end
end

local function deferProcess(tooltip, data)
  local id = refill[tooltip]
  if id ~= nil then
    if data and readable(data.id) and data.id == id then return safeProcess(tooltip, data) end
    refill[tooltip] = nil
  end
  if onUpdateHooked[tooltip] == nil then
    onUpdateHooked[tooltip] = tooltip.HookScript and pcall(tooltip.HookScript, tooltip, "OnUpdate", runPending) or false
  end
  if not onUpdateHooked[tooltip] then return safeProcess(tooltip, data) end
  pending[tooltip] = data or false
end

-- Auctionator registers its own item post call at load (it is a dependency), so its price lines are
-- on the tooltip before ours runs; hooking AddAuctionTip puts ours between its Auction line and the
-- lines other addons add after it.
local function hookAuctionator()
  A.History.HookAuctionTip(safeAuctionTip)
end

function T.Install()
  pcall(hookAuctionator)
  local ok = pcall(function()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
      TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        trackLifecycle(tooltip)
        safeLastTrades(tooltip, data)
        deferProcess(tooltip, data)
      end)
      T.hooked = "processor"
      if Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice then
        TooltipDataProcessor.AddLinePreCall(Enum.TooltipDataLineType.SellPrice, T.HideSellPrice)
      end
    else
      for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip and tip.HasScript and tip:HasScript("OnTooltipSetItem") then
          trackLifecycle(tip)
          tip:HookScript("OnTooltipSetItem", function(self) safeLastTrades(self); deferProcess(self, nil) end)
          T.hooked = "script"
        end
      end
    end
  end)
  if not ok then T.hooked = nil end
end

-- Holding or releasing Shift, Alt or Ctrl rebuilds the shown item tooltip. RefreshData only:
-- RebuildFromTooltipInfo threw errors on Forever.
local function refreshShown()
  if not A.DB.ready or not GameTooltip or not GameTooltip.IsShown or not GameTooltip:IsShown() then return end
  if not A.Modules.On("tooltip") then return end
  local isItem = false
  pcall(function() isItem = GameTooltip.GetItem and GameTooltip:GetItem() ~= nil end)
  if not isItem then return end
  pcall(GameTooltip.RefreshData, GameTooltip)
end

local MODIFIER_KEYS = { LSHIFT = "shift", RSHIFT = "shift", LALT = "alt", RALT = "alt", LCTRL = "ctrl", RCTRL = "ctrl" }
-- Does some line use this key's mode? Shift always rebuilds; Alt and Ctrl only when a line waits for them.
function T.UsesModifier(mod)
  if mod == "shift" then return true end
  if not A.DB.ready then return false end
  for _, mode in pairs(T.Config().lines) do if mode == mod then return true end end
  return false
end
function T.OnModifier(_, key)
  if key and not MODIFIER_KEYS[key] then return end
  if key and not T.UsesModifier(MODIFIER_KEYS[key]) then return end
  refreshShown()
end
local function onModifier(...) return T.OnModifier(...) end

A.Events.Register("MODIFIER_STATE_CHANGED", onModifier)
A.BagSlots.Subscribe(refreshShown) -- a finished pass of the cheapest bag shows on the tooltip still open
A.OnReady(T.Install)
