-- Item tooltips. Two parts: "Last sold" / "Last bought" double lines right under
-- Auctionator's own price lines (settings.tooltip.lastTrades), then, last on the tooltip after a blank line,
-- the "Ledger" block with rows of market data and our own trade stats. Each Ledger line is On / Shift / Alt / Off
-- (settings.tooltip.lines) and is followed as set; by default only the verdict shows with no key held, the market lines wait
-- for Shift and the crafting lines for Alt (FAL-537). Every row is a label left and a value right.
-- Line building and the sparkline are pure (tested offline); hooks at the bottom. A mob's tooltip gets a Ledger block of its
-- own, the mob lines (unit = "mob" in T.LINES), from your loot of it, and a herb or ore node's the node lines (unit =
-- "node"), from your gathers of it.
-- Idea and the post-call hook follow Auctionator Price History & Trends
-- (Apache-2.0, Anahkas); no code is copied.
local A = FAL
local L = A.L
local U = A.Util
local IS = A.ItemStats
local T = {}
A.Tooltip = T

-- Order is the order in the tooltip and in Settings, by topic (T.GROUPS): advice, market, your trades, values, recipes, mobs. group
-- is the line's topic, the heading it sits under in Settings; help what the (?) beside it says: what it shows, in one line.
-- def = the mode with no key held. A fact with sub-rows has a key for each (rate, market and its AH lowest, volatility and
-- volume), so one can be hidden alone. A key missing from a save takes its def (T.Config): a new line needs no migration.
-- head: the topic's short name on its "Ledger <head>" header in the tooltip (settings.tooltip.groupHeads, FAL-682); the
-- advice topic, first, has none: its header reads "Ledger" (the verdict, disenchant and convert lines fit no one name).
T.GROUPS = {
  { key = "advice", label = L["Advice"] },
  { key = "market", label = L["Market"], head = L["Market"] },
  { key = "trades", label = L["Your trades"], head = L["Trades"] },
  { key = "values", label = L["Values"], head = L["Values"] },
  { key = "recipes", label = L["Recipes and crates"], head = L["Recipes"] },
  { key = "mobs", label = L["Mobs"], head = L["Mobs"] },
}
T.LINES = {
  -- advice
  { key = "verdict", group = "advice", label = L["Sell verdict: AH, vendor or disenchant; keep or destroy for quest items"],
    help = L["The way to sell that nets the most after fees, as one word."], def = "always" },
  { key = "runnerUp", group = "advice", label = L["Verdict runner-up and its margin"],
    help = L["The next best way to sell, and how much less it nets than the verdict."], def = "off" },
  { key = "disenchant", group = "advice", label = L["Disenchant: what it gives"],
    help = L["The materials it breaks into with their chances, and what they sell for net of the AH cut."], def = "shift" },
  { key = "convert", group = "advice", label = L["Convert first: worth more as another item"],
    help = L["Another item you can turn it into that sells for more, and the gain."], def = "off" },
  -- market
  { key = "rate", group = "market", label = L["Sell chance (24h)"],
    help = L["The sell chance: the odds that a posting sells within a day at today's price, from your history and the supply."], def = "off" },
  { key = "rateSpeed", group = "market", label = L["Sell speed from Auctionator's scans"],
    help = L["How fast it sells, read from the auction scans Auctionator saved."], def = "off" },
  { key = "rateStop", group = "market", label = L["Stop posting warning (30d)"],
    help = L["A warning when most of your postings of it failed in the last 30 days."], def = "shift" },
  { key = "market", group = "market", label = L["Market value"],
    help = L["The market value over the period, not the cheapest one listed now."], def = "shift" },
  { key = "marketLowest", group = "market", label = L["AH lowest price, units listed and its age"],
    help = L["The cheapest listing now, how many units are up, and how old the scan is."], def = "off" },
  { key = "marketVolatility", group = "market", label = L["Market volatility"],
    help = L["How far the price swings over the period. A high figure means a risky price."], def = "shift" },
  { key = "marketVolume", group = "market", label = L["Units listed per day"],
    help = L["How many units are listed on the AH a day, typically. This is stock for sale, not how many sell."], def = "shift" },
  { key = "otherAH", group = "market", label = L["Other AH: Blackwater or faction, with the market value there"],
    help = L["Its price at the other AH and the market value there, when both AHs have a price."], def = "off" },
  { key = "auctionMaster", group = "market", label = L["AuctionMaster price where the AH price is missing or old"],
    help = L["AuctionMaster's usual price and its lowest listing, only where Auctionator has no price or one over %d days old."]:format(A.DealMath.MAX_AGE),
    def = "off" },
  { key = "trendVol", group = "market", label = L["Trend %s and low supply"]:format(L["1d"]),
    help = L["Whether the price rose or fell over the last day, and a warning when few units are listed."], def = "shift" },
  { key = "trend7d", group = "market", label = L["Trend %s"]:format(L["7d"]),
    help = L["Whether the price rose or fell over the last 7 days."], def = "off" },
  { key = "trend30d", group = "market", label = L["Trend %s"]:format(L["30d"]),
    help = L["Whether the price rose or fell over the last 30 days."], def = "off" },
  { key = "sparks", group = "market", label = L["Price and volume sparklines"],
    help = L["Two small bar charts: the price and the units listed over the period."], def = "off" },
  -- your trades
  { key = "sellThrough", group = "trades", label = L["Your postings: units sold of those posted"],
    help = L["How many units of your postings sold, out of those that sold, expired or were cancelled."], def = "off" },
  { key = "sold", group = "trades", label = L["Sales: units, gold, avg, min-max"],
    help = L["Your sales of it in the period, with the average price and the range."], def = "off" },
  { key = "failed", group = "trades", label = L["Expired, cancelled, deposits lost"],
    help = L["The postings that expired or you cancelled, and the deposits lost with them."], def = "off" },
  { key = "bought", group = "trades", label = L["Purchases: units, avg"],
    help = L["What you bought in the period and the average price you paid."], def = "off" },
  { key = "paid", group = "trades", label = L["Paid and profit per unit"],
    help = L["What a unit cost you, and what it earned above that."], def = "off" },
  { key = "flips", group = "trades", label = L["Flips: count, average ROI and hold time (Goblinomics)"],
    help = L["Your flips of it: how many, the average return and how long you held. Goblinomics only."], def = "off" },
  { key = "postHint", group = "trades", label = L["Post price hint (90d)"],
    help = L["A price to post at, from your sales of it in 90 days and how fast they went."], def = "off" },
  -- values
  { key = "owned", group = "values", label = L["Owned by your characters"],
    help = L["How many your characters hold in all, and which ones."], def = "off" },
  { key = "stack", group = "values", label = L["Whole stack: market, vendor and disenchant value"],
    help = L["What the whole stack is worth three ways. Shows for a stack of two or more."], def = "off" },
  { key = "vendorPrice", group = "values", label = L["AH net and vendor price of one item"],
    help = L["What one sells for at the AH net of the AH cut, and to a vendor."], def = "off" },
  { key = "craftCost", group = "values", label = L["Crafted items: cost to make and profit if made and sold"],
    help = L["What the materials cost, and the profit if you craft it and sell it at market value."], def = "alt" },
  { key = "bagSlot", group = "values", label = L["Bags: price a slot and the cheapest bag"],
    help = L["For a bag: its price per slot, and the cheapest bag to compare it with."], def = "off" },
  { key = "droppedBy", group = "values", label = L["Dropped by: the mobs that drop it and how often"],
    help = L["The creatures that drop it, from the game's drop tables and your own loot."], def = "off" },
  -- recipes
  { key = "recipeWhere", group = "recipes", label = L["Recipes: where to learn it"],
    help = L["Who teaches the recipe or where it drops, and your standing with them."], def = "alt" },
  { key = "recipeWho", group = "recipes", label = L["Recipes: which characters know it or can learn it"],
    help = L["Which of your characters know the recipe, and which could still learn it."], def = "alt" },
  { key = "recipeProfit", group = "recipes", label = L["Recipes: profit per craft and crafts to pay for the recipe"],
    help = L["The profit of one craft, and how many crafts pay back the recipe."], def = "alt" },
  { key = "crate", group = "recipes", label = L["Crates and writs: cheapest fill, gold per Favor or rep"],
    help = L["For a crate or writ: the cheapest way to fill it and what each Favor or rep point costs."], def = "alt" },
  -- mobs and nodes: tooltips of a unit (unit = "mob", from your own loot, Farming.OwnMob) or of a world object (unit =
  -- "node", from your gathers, Farming.OwnNode); the item tooltip skips them, and so does each of the two for the other
  { key = "mobWorth", group = "mobs", unit = "mob", label = L["Mobs: what a kill is worth and its best drops"],
    help = L["On a mob you looted: a kill's average worth (items at today's value, coin and skins) and its best looted drops."],
    def = "always" },
  { key = "mobMore", group = "mobs", unit = "mob", label = L["Mobs: more drops and coin a kill"],
    help = L["More of the mob's drops, and the coin a kill gave."], def = "shift" },
  { key = "mobSkin", group = "mobs", unit = "mob", label = L["Mobs: what skinning gives"],
    help = L["On a mob you skinned: what skinning a corpse gave on average, and the skins worth the most."], def = "always" },
  { key = "node", group = "mobs", unit = "node", label = L["Nodes: what a gather gives"],
    help = L["On a herb or ore node you gathered: what a gather gave on average, and the items worth the most."], def = "always" },
}
-- Which AH prices the Disenchant materials: where you are (your faction's AH away from the AH), Blackwater, or each material at
-- the one that nets more (settings.tooltip.deAH).
T.DE_AH = { { key = "home", label = L["Current AH"] }, { key = "blackwater", label = L["Blackwater AH"] }, { key = "best", label = L["Best of both AHs"] } }
T.MODES = { "always", "shift", "alt", "off" }
T.MODE_LABEL = { always = L["On"], shift = L["Shift"], alt = L["Alt"], off = L["Off"] }
-- Where the sell verdict goes: right side of the "Ledger" header, or a line of its own.
T.VERDICT_AT = { { value = "header", text = L["On the Ledger header line"] }, { value = "line", text = L["On its own line"] } }

-- Each line by key, each group by key, and each group's keys in T.LINES order: the default order of the lines in its block
-- (settings.tooltip.order).
T.LINE, T.GROUP = {}, {}
local DEFAULT_ORDER = {}
for _, g in ipairs(T.GROUPS) do DEFAULT_ORDER[g.key] = {}; T.GROUP[g.key] = g end
for _, l in ipairs(T.LINES) do
  T.LINE[l.key] = l
  local o = DEFAULT_ORDER[l.group]
  o[#o + 1] = l.key
end

local C_GOLD, C_GREY, C_WHITE = "|cffffd100", "|cff9d9d9d", "|cffffffff"
local C_BRAND = "|cff66ccff" -- the addon's blue (same as its chat prefix), for the tooltip header
local C_UP, C_DOWN, C_LOW, C_END = "|cff20ff20", "|cffff3030", "|cffff9919", "|r"

-- ## Settings -----------------------------------------------------------------

function T.Defaults()
  local lines = {}
  for _, l in ipairs(T.LINES) do lines[l.key] = l.def end
  return { period = "7d", trendThreshold = 5, lowSupply = 5, hint = true, lastTrades = false, listRows = true,
    verdictAt = "header", hideSellPrice = false, deAH = "home", groupHeads = true,
    lines = lines } -- order: none until the player moves a line (T.OrderOf gives T.LINES order)
end

local function validMode(m)
  for _, v in ipairs(T.MODES) do if v == m then return true end end
  return false
end

-- A saved order of group g holds each of its keys once and nothing else (no allocation: a refresh checks it every time).
local function orderOK(o, g)
  local def = DEFAULT_ORDER[g]
  if type(o) ~= "table" or #o ~= #def then return false end
  local n = 0
  for i, k in ipairs(o) do
    if type(k) ~= "string" or not T.LINE[k] or T.LINE[k].group ~= g then return false end
    for j = 1, i - 1 do if o[j] == k then return false end end
    n = i
  end
  return n == #def -- a hole stops ipairs early
end

-- The saved keys of group g that are its own, once each and holes skipped, then each key missing from the save (a line
-- added in a later version) just after the line it follows in T.LINES order, else first.
local function mendOrder(o, g)
  local out, seen = {}, {}
  for i = 1, table.maxn(o) do
    local k = o[i]
    if type(k) == "string" and T.LINE[k] and T.LINE[k].group == g and not seen[k] then out[#out + 1] = k; seen[k] = true end
  end
  local def = DEFAULT_ORDER[g]
  for i, k in ipairs(def) do
    if not seen[k] then
      local at = 0
      for j = i - 1, 1, -1 do
        if seen[def[j]] then
          for x, y in ipairs(out) do if y == def[j] then at = x; break end end
          break
        end
      end
      table.insert(out, at + 1, k)
      seen[k] = true
    end
  end
  return out
end

-- settings.tooltip with every missing or invalid value filled from defaults.
local defaultsCache -- read-only: T.Config only reads it, so a refresh allocates nothing
function T.Config(settings)
  settings = settings or (A.DB.Get().settings)
  defaultsCache = defaultsCache or T.Defaults()
  local d = defaultsCache
  local c = settings.tooltip
  if type(c) ~= "table" then c = { linesV = A.DB.TOOLTIP_LINES_V }; settings.tooltip = c end -- a fresh table holds the new defaults: DB.MigrateSettings leaves it be
  if type(c.hint) ~= "boolean" then c.hint = d.hint end
  if type(c.lastTrades) ~= "boolean" then c.lastTrades = d.lastTrades end
  if type(c.hideSellPrice) ~= "boolean" then c.hideSellPrice = d.hideSellPrice end
  if type(c.listRows) ~= "boolean" then c.listRows = d.listRows end
  if type(c.groupHeads) ~= "boolean" then c.groupHeads = d.groupHeads end
  c.show = nil -- the old block-wide Shift switch: per-line modes replaced it
  if c.verdictAt ~= "header" and c.verdictAt ~= "line" then c.verdictAt = d.verdictAt end
  local okAH = false
  for _, a in ipairs(T.DE_AH) do if a.key == c.deAH then okAH = true end end
  if not okAH then c.deAH = d.deAH end
  local okPeriod = false
  for _, p in ipairs(IS.PERIODS) do if p.key == c.period then okPeriod = true end end
  if not okPeriod then c.period = d.period end
  if type(c.trendThreshold) ~= "number" or c.trendThreshold < 0 then c.trendThreshold = d.trendThreshold end
  if type(c.lowSupply) ~= "number" or c.lowSupply < 0 then c.lowSupply = d.lowSupply end
  if type(c.lines) ~= "table" then c.lines = {} end
  for k, v in pairs(d.lines) do
    -- a saved Ctrl line became Alt in DB.MigrateSettings (v2); anything else invalid takes its default
    if not validMode(c.lines[k]) then c.lines[k] = v end
  end
  -- a block's order is saved once the player moves one of its lines; a block without one follows T.LINES
  if c.order ~= nil and type(c.order) ~= "table" then c.order = nil end
  if c.order then
    for g, o in pairs(c.order) do
      if not DEFAULT_ORDER[g] or type(o) ~= "table" then c.order[g] = nil
      elseif not orderOK(o, g) then c.order[g] = mendOrder(o, g) end
    end
  end
  return c
end

-- ## Editor (UI/TooltipEditor.lua) ---------------------------------------------
-- The Tooltip Editor window sets every line's mode (T.MODES), the order of each block and the switches around the block.
-- Its On / Shift / Alt chips show the tooltip as it reads with no key, Shift or Alt held (a line's mode with nothing held
-- is "always").

-- Short names of the lines, for the editor's list (the long label stays in the search and the hover).
T.CHIP_LABEL = {
  verdict = L["Sell verdict"], runnerUp = L["Runner-up"], disenchant = L["Disenchant"], convert = L["Convert first"],
  rate = L["Sell chance"], rateSpeed = L["Sell speed"], rateStop = L["Stop warning"], market = L["Market value"],
  marketLowest = L["AH lowest"], marketVolatility = L["Volatility"], marketVolume = L["Listed"], otherAH = L["Other AH"], auctionMaster = "AuctionMaster",
  trendVol = L["Trend %s"]:format(L["1d"]), trend7d = L["Trend %s"]:format(L["7d"]), trend30d = L["Trend %s"]:format(L["30d"]),
  sparks = L["Sparklines"],
  sellThrough = L["Postings sold"], sold = L["Sales"], failed = L["Expired"], bought = L["Purchases"],
  paid = L["Paid and profit"], flips = L["Flips"], postHint = L["Post price"],
  owned = L["Owned"], stack = L["Whole stack"], vendorPrice = L["Vendor price"], craftCost = L["Craft cost"],
  bagSlot = L["Bag price"], droppedBy = L["Dropped by"],
  recipeWhere = L["Where to learn"], recipeWho = L["Who knows it"], recipeProfit = L["Recipe profit"], crate = L["Crates and writs"],
  mobWorth = L["Kill worth and best drops"], mobMore = L["More drops and coin"], mobSkin = L["Skinning"],
  node = L["Nodes"],
}

-- The modes of each preset, one row per set of lines: { lines, minimal, trader, full }.
local PRESET_ROWS = {
  { { "verdict" }, "always", "always", "always" },
  { { "rate" }, "off", "always", "always" },
  { { "market" }, "shift", "always", "always" },
  { { "disenchant", "marketVolatility", "marketVolume", "trendVol", "rateStop" }, "shift", "shift", "shift" },
  { { "convert" }, "off", "always", "always" },
  { { "runnerUp", "rateSpeed", "marketLowest", "otherAH", "sellThrough", "sold", "failed", "bought", "paid", "flips", "postHint" },
    "off", "shift", "shift" },
  { { "sparks" }, "off", "off", "shift" },
  -- off in each preset: a save that took Trader or Full before these lines came still names its preset (PresetOf)
  { { "trend7d", "trend30d", "auctionMaster" }, "off", "off", "off" },
  { { "craftCost", "recipeWhere", "recipeWho", "recipeProfit", "crate" }, "alt", "alt", "alt" },
  { { "owned", "stack", "vendorPrice", "bagSlot" }, "off", "alt", "alt" },
  { { "droppedBy" }, "off", "off", "alt" },
}
T.PRESET_ORDER = { "minimal", "trader", "full" }
T.PRESET_LABEL = { minimal = L["Minimal"], trader = L["Trader"], full = L["Full"] }
T.PRESETS = {}
for i, name in ipairs(T.PRESET_ORDER) do
  local lines = {}
  for _, r in ipairs(PRESET_ROWS) do
    for _, key in ipairs(r[1]) do lines[key] = r[i + 1] end
  end
  T.PRESETS[name] = { lines = lines, lastTrades = name ~= "minimal" }
end

-- The preset whose item line modes and Last sold / Last bought switch are the config's, or nil.
function T.PresetOf(cfg)
  for _, name in ipairs(T.PRESET_ORDER) do
    local p = T.PRESETS[name]
    local same = (cfg.lastTrades and true or false) == p.lastTrades
    if same then
      for _, l in ipairs(T.LINES) do
        if not l.unit and (cfg.lines[l.key] or l.def) ~= p.lines[l.key] then same = false; break end
      end
    end
    if same then return name end
  end
  return nil
end

-- Sets every item line and Last sold / Last bought to the preset's; the mob lines stay. False for an unknown name.
function T.ApplyPreset(cfg, name)
  local p = T.PRESETS[name]
  if not p then return false end
  for key, mode in pairs(p.lines) do cfg.lines[key] = mode end
  cfg.lastTrades = p.lastTrades
  return true
end

-- The keys of group g in the config's order: T.LINES order for a block whose order was never saved.
function T.OrderOf(cfg, g)
  return cfg.order and cfg.order[g] or DEFAULT_ORDER[g] -- T.Config mended a saved one
end

-- Whether the config's order of every group is the default one.
function T.OrderIsDefault(cfg)
  for g, def in pairs(DEFAULT_ORDER) do
    local o = T.OrderOf(cfg, g)
    for i, k in ipairs(def) do if o[i] ~= k then return false end end
  end
  return true
end

-- Moves line `key` just before line `target` (just after it with `after`) in their block's saved order; the lines between
-- keep their places. False when either key is unknown, they sit in different blocks, or nothing moves.
function T.MoveLine(cfg, key, target, after)
  local l, t = T.LINE[key], T.LINE[target]
  if not l or not t or l.group ~= t.group or key == target then return false end
  local o = T.OrderOf(cfg, l.group)
  local out = {}
  for _, k in ipairs(o) do
    if k == target then
      if after then out[#out + 1] = k; out[#out + 1] = key else out[#out + 1] = key; out[#out + 1] = k end
    elseif k ~= key then out[#out + 1] = k end
  end
  local same = true
  for i, k in ipairs(o) do if out[i] ~= k then same = false; break end end
  if same then return false end
  cfg.order = cfg.order or {}
  cfg.order[l.group] = out
  return true
end

-- A copy of the config with every line on, for T.Gather in the editor: the facts of the lines that are off are gathered too,
-- so its edit view can show them. The tooltip itself never gathers with it.
function T.AllOn(cfg)
  local c, lines = {}, {}
  for k, v in pairs(cfg) do c[k] = v end
  for _, l in ipairs(T.LINES) do lines[l.key] = "always" end
  c.lines = lines
  return c
end

-- The tooltips that are ours to draw (the editor's preview): the hooks leave them alone.
local skipped = setmetatable({}, { __mode = "k" })
function T.SkipTooltip(tooltip) skipped[tooltip] = true end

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

local function money(c) return U.CoinsShort(U.Round(c or 0)) end -- the verdict's nets are fractional copper
local function num(x) return tostring(U.Round(x)) end

local function lbl(s) return C_GREY .. s .. C_END end
-- One block row: a grey label left, its value right (every row of the block is such a pair; the values keep their own colours).
local function row(label, value) return { text = lbl(label), right = value } end

local builders = {}

local function isPro() return A.Mode and A.Mode.Pro() end

-- One trend row: the price change over a window (Tk = IS.MarketFor of that window), labelled "Trend 1d" etc.
local function trendRow(Tk, period, now)
  local label = lbl(L["Trend %s"]:format(IS.PeriodLabel(period)))
  if not Tk.enough then
    return { text = label, right = lbl(L["Not enough history (%d/%d)"]:format(Tk.n, Tk.need)) }
  end
  local col = Tk.dir == "up" and C_UP or (Tk.dir == "down" and C_DOWN or C_GREY)
  local words = { up = L["Up"], down = L["Down"], stable = L["Stable"] }
  -- no scan today: the trend is of the newest points, so say how old they are
  local age = Tk.lastT and now and now - Tk.lastT >= 86400 and lbl(" (" .. L["%s ago"]:format(ago(now, Tk.lastT)) .. ")") or ""
  return { text = label, right = col .. words[Tk.dir] .. string.format(" %+.1f%%", Tk.pct) .. C_END .. age }
end

-- Trend of the last day (its own 1d read, S.trend, whatever the period), and "Low supply" with the average units
-- listed over the period when that is under the threshold.
function builders.trendVol(S, Mk, cfg, now)
  if not S.trend then return nil end
  local rows = { trendRow(S.trend, "1d", now) }
  if Mk and Mk.lowSupply then rows[2] = { text = C_LOW .. L["Low supply"] .. C_END, right = lbl(L["avg %s"]:format(num(Mk.avgListed))) } end
  return rows
end

-- Trends of the last 7 and 30 days (S.trend7d, S.trend30d), lines of their own so any of the three can show.
function builders.trend7d(S, Mk, cfg, now) return S.trend7d and trendRow(S.trend7d, "7d", now) or nil end
function builders.trend30d(S, Mk, cfg, now) return S.trend30d and trendRow(S.trend30d, "30d", now) or nil end

-- Sell chance: SellChance.Chance (24 h), the number the verdict uses, whatever you posted; "(inferred)" when it came
-- from AH scans. No postings of yours and no scans of the item: "no data yet", in grey, not the prior's percent.
function builders.rate(S)
  local c = S.exposure
  if not c then return nil end
  if c.noData then return { text = lbl(L["Sell chance"]), right = lbl(A.SellChance.NO_DATA) } end
  local badge = S.confidence or (c.confidence == "inferred" and L["estimate"] or nil)
  return { text = lbl(L["Sell chance"] .. (badge and (" (" .. badge .. ")") or "")),
    right = string.format("%d%% ", U.Round(c.chance * 100)) .. lbl("(" .. L["%sh"]:format(c.horizon) .. ")") }
end

-- The sell speed from Auctionator's scans (ScanDiff), when the item has any stored.
function builders.rateSpeed(S)
  local c = S.exposure
  if not (c and c.speed) then return nil end
  return row(L["Speed"], A.ScanDiff.Text(c.speed))
end

-- The stop-posting flag of the last 30 days (Results.StopOf).
function builders.rateStop(S)
  if not S.stop then return nil end
  return { text = C_DOWN .. L["Stop posting"] .. C_END, right = lbl(L["(%s, 30d)"]:format(S.stop)) }
end

-- Market value (value right), then its Volatility and Volume as rows of their own. v = Market.ComputeValue result.
function T.MarketText(v)
  if not v or not v.value then return nil end
  local label = L["Market value"]
  if v.source == "current" or v.source == "thin" then
    label = label .. " " .. L["(current price, %s/%s days of history)"]:format(v.days, A.Market.VALUE_MIN_DAYS)
  end
  return row(label, money(v.value))
end

function T.VolatilityText(v)
  if not (v and v.value and v.volatility) then return nil end
  local word, col = A.Market.VolatilityLabel(v.volatility)
  local rgb = col == "green" and C_UP or (col == "red" and C_DOWN or C_LOW)
  return row(L["Volatility"], rgb .. string.format("%.0f%% %s", v.volatility, word) .. C_END)
end

function T.VolumeText(v)
  if not (v and v.value and v.volume) then return nil end
  return row(L["Listed"], L["%s/day"]:format(num(v.volume)))
end

function builders.market(S) return T.MarketText(S.value) end
function builders.marketVolatility(S) return T.VolatilityText(S.value) end
function builders.marketVolume(S) return T.VolumeText(S.value) end

-- "AH lowest 12g (14 listed, avg 7, 1h ago)": the price Auctionator saw lowest now, a sub-row of the market value. a = { price,
-- listed, t } (t: when the price was seen); the units listed come from Auctionator's scan, else from the market history
-- (Mk.listedNow), with its average (Mk.avgListed). Parts left out when unknown; no price but units listed: a "Listed" row.
function T.AHLowestText(a, now, Mk)
  local price = a and a.price and a.price > 0 and a.price or nil
  local listed = a and a.listed or Mk and Mk.listedNow
  if not (price or listed) then return nil end
  local avg = Mk and Mk.avgListed and L["avg %s"]:format(num(Mk.avgListed)) or nil
  if not price then return row(L["Listed"], num(listed) .. (avg and (" " .. lbl("(" .. avg .. ")")) or "")) end
  local parts = {}
  if listed then parts[#parts + 1] = L["%d listed"]:format(listed) end
  if avg then parts[#parts + 1] = avg end
  if a.t then parts[#parts + 1] = L["%s ago"]:format(ago(now, a.t)) end
  return row(L["AH lowest"], money(price) .. (#parts > 0 and (" " .. lbl("(" .. table.concat(parts, ", ") .. ")")) or ""))
end
function builders.marketLowest(S, Mk, cfg, now) return T.AHLowestText(S.ahLowest, now, Mk) end

-- "Blackwater | 12g (median 11g, 2d ago)": the price the item has at the other auction house, labelled by that house's name,
-- with its market value and how old the price is (the age only when it is not today's). o = T.OtherAHFor result.
local function ahName(ah) return A.SniperDetail.AHName(ah) end
function T.OtherAHText(o)
  if not (o and o.price and o.price > 0) then return nil end
  local parts = {}
  if o.median then parts[#parts + 1] = L["market value %s"]:format(money(o.median)) end
  if o.age and o.age > 0 then parts[#parts + 1] = L["%s ago"]:format(L["%sd"]:format(o.age)) end
  return row((ahName(o.ah):gsub("^%l", string.upper)), money(o.price) .. (#parts > 0 and (" " .. lbl("(" .. table.concat(parts, ", ") .. ")")) or ""))
end
function builders.otherAH(S) return T.OtherAHText(S.otherAH) end

-- "AuctionMaster | 12g (lowest 11g, 3h ago)": AuctionMaster's usual price, then the lowest price in its latest data and how
-- old that is (FAL-326). Without a usual price the lowest leads: "lowest 11g (3h ago)". m = T.AuctionMasterFor result.
function T.AuctionMasterText(m, now)
  if not (m and (m.usual or m.lowest)) then return nil end
  local value, parts = m.usual and money(m.usual) or L["lowest %s"]:format(money(m.lowest)), {}
  if m.usual and m.lowest then parts[#parts + 1] = L["lowest %s"]:format(money(m.lowest)) end
  if m.lowest and m.t then parts[#parts + 1] = L["%s ago"]:format(ago(now, m.t)) end
  return row("AuctionMaster", value .. (#parts > 0 and (" " .. lbl("(" .. table.concat(parts, ", ") .. ")")) or ""))
end
function builders.auctionMaster(S, Mk, cfg, now) return T.AuctionMasterText(S.auctionMaster, now) end

function builders.sparks(S, Mk)
  if not Mk or not Mk.enough then return nil end
  local rows = { row(L["Price"], T.Sparkline(Mk.prices, { color = TREND_RGB[Mk.dir] })) }
  if #Mk.volumes >= 2 then
    rows[2] = row(L["Listed"], T.Sparkline(Mk.volumes, { color = Mk.lowSupply and LOW_RGB or VOL_RGB }))
  end
  return rows
end

-- "Your auctions | 7 of 9 sold": the units sold of the units you posted in the period that sold, expired or were cancelled
-- (the open ones are not counted yet); nothing for an item you never posted.
function T.SellThroughText(S)
  local total = S.soldQty + S.lostQty
  if total <= 0 then return nil end
  return row(L["Your postings"], L["%d of %d sold"]:format(S.soldQty, total))
end
function builders.sellThrough(S) return T.SellThroughText(S) end

function builders.sold(S)
  if S.soldQty <= 0 then return nil end
  local v = { money(S.gross), lbl(L["Avg"]) .. " " .. money(S.avgSell) }
  if S.minSell and S.maxSell and S.minSell ~= S.maxSell then v[#v + 1] = money(S.minSell) .. "-" .. money(S.maxSell) end
  if S.perDay then v[#v + 1] = lbl(L["%s/day"]:format(S.perDay < 10 and string.format("%.1f", S.perDay) or num(S.perDay))) end
  return { text = lbl(L["Sold"]) .. " " .. S.soldQty, right = table.concat(v, "  ") }
end

function builders.failed(S)
  if S.lostQty <= 0 and S.depositLost <= 0 then return nil end
  local parts = {}
  if S.expired > 0 then parts[#parts + 1] = lbl(L["Expired"]) .. " " .. S.expired end
  if S.cancelled > 0 then parts[#parts + 1] = lbl(L["Cancelled"]) .. " " .. S.cancelled end
  if S.depositLost > 0 then parts[#parts + 1] = lbl(L["Deposits lost"]) .. " " .. money(S.depositLost) end
  if #parts == 0 then return nil end
  return row(L["Unsold"], table.concat(parts, "  "))
end

function builders.bought(S)
  if S.boughtQty <= 0 then return nil end
  return { text = lbl(L["Bought"]) .. " " .. S.boughtQty, right = money(S.spent) .. "  " .. lbl(L["Avg"]) .. " " .. money(S.avgBuy) }
end

-- What you paid per unit (with where that cost comes from), then the profit per unit against it.
function builders.paid(S)
  if not S.cost then return nil end
  local label = A.Cost.SOURCE_LABEL[S.costSource]
  local v = money(S.cost)
  if label and S.costSource ~= "purchases" then v = v .. " " .. lbl("(" .. label .. ")") end
  local rows = { row(L["Paid"], v) }
  if S.profitPerUnit then
    local n = U.Round(S.profitPerUnit)
    local col = n >= 0 and C_UP or C_DOWN
    local pv = col .. (n < 0 and "-" or "+") .. money(math.abs(n)) .. C_END
    if S.profitPct then pv = pv .. string.format(" %s(%+.0f%%)%s", col, S.profitPct, C_END) end
    rows[2] = row(L["Profit"], pv)
  end
  return rows
end

-- "Flips 4 | avg ROI +18%  avg hold 2d". f = Flips.ItemROI result.
function T.FlipsText(f)
  if not f or f.flips <= 0 then return nil end
  local roi = f.avgROI or f.roi
  local v = {}
  if roi then v[#v + 1] = lbl(L["avg ROI"]) .. " " .. (roi >= 0 and C_UP or C_DOWN) .. string.format("%+.0f%%", roi) .. C_END end
  if f.avgHold then v[#v + 1] = lbl(L["avg hold"]) .. " " .. U.HoldText(f.avgHold) end
  return { text = lbl(L["Flips"]) .. " " .. f.flips, right = #v > 0 and table.concat(v, "  ") or lbl("-") }
end

function builders.flips(S)
  if not isPro() then return nil end -- Goblinomics only
  return T.FlipsText(S.flips)
end

-- The post hint: typical sell price with the sales it rests on and the median time to sell, then how postings at or below
-- and above it fared (a row each).
function T.HintText(h)
  if not h then return nil end
  local why = { L["%d sold"]:format(h.n) }
  if h.hours then
    why[2] = L["~%s to sell"]:format(h.hours < 1 and L["<1h"] or h.hours < 48 and L["%sh"]:format(U.Round(h.hours)) or L["%sd"]:format(U.Round(h.hours / 24)))
  end
  local rows = { row(L["Post near"], money(h.price) .. " " .. lbl("(" .. table.concat(why, ", ") .. ")" .. (h.badge and (" (" .. h.badge .. ")") or ""))) }
  local function tier(label, t)
    local p = t and t.rate
    if p then rows[#rows + 1] = { text = T.DE_INDENT .. lbl(label), right = U.Round(p * 100) .. "%" } end
  end
  tier(L["at or below"], h.atOrBelow)
  tier(L["above"], h.above)
  return rows
end

function builders.postHint(S) return T.HintText(S.hint) end

-- "Owned" with the total on the right, then a row for each character that has the item (the current one first, then the
-- most units): its class icon, its name in the class colour, a small icon and the count for each place that holds units
-- (bags, bank, mail, on the AH, always in that order), and its total on the right. At most T.OWNED_CHARS characters, then
-- "+N more" with the units of the rest. A place with none and a character with none are left out; nobody owns it: no block.
T.OWNED_CHARS = 4
local OWNED_PLACES = { "bags", "bank", "mail", "ah" }
-- Four hues (blue, red, tan, gold) so the places tell apart at 12 px: a blue bag, a red chest, a letter, the Auctioneer.
local OWNED_ICON = { bags = "Interface\\Icons\\INV_Misc_Bag_10_Blue", bank = "Interface\\Icons\\INV_Box_02",
  mail = "Interface\\Icons\\INV_Letter_15", ah = "Interface\\Minimap\\Tracking\\Auctioneer" }
local CLASS_ATLAS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"

-- The character's class icon (the character-creation atlas, cropped by the client's CLASS_ICON_TCOORDS), "" when its
-- class is not recorded (db.classes) or the client has no coordinates for it.
local function classIcon(char)
  local db = A.DB.Get()
  local file = db and type(db.classes) == "table" and db.classes[char]
  local tc = type(file) == "string" and type(CLASS_ICON_TCOORDS) == "table" and CLASS_ICON_TCOORDS[file]
  if type(tc) ~= "table" or #tc < 4 then return "" end
  local function px(v) return math.floor(v * 256 + 0.5) end
  return string.format("|T%s:0:0:0:0:256:256:%d:%d:%d:%d|t ", CLASS_ATLAS, px(tc[1]), px(tc[2]), px(tc[3]), px(tc[4]))
end

-- The rows of the Owned block (o = Inventory.Owned result, allChars the known characters for the short names); nil
-- when nobody owns the item.
function T.OwnedRows(o, allChars)
  if not o or o.total <= 0 then return nil end
  local out = { row(L["Owned"], tostring(o.total)) }
  local shown = 0
  for i, e in ipairs(o.chars) do
    if e.total > 0 then
      shown = shown + 1
      if shown > T.OWNED_CHARS then
        local rest, n = 0, 0
        for j = i, #o.chars do
          if o.chars[j].total > 0 then rest, n = rest + o.chars[j].total, n + 1 end
        end
        out[#out + 1] = { text = T.DE_INDENT .. lbl(L["+%s more"]:format(n)), right = lbl(tostring(rest)) }
        break
      end
      local parts = {}
      for _, place in ipairs(OWNED_PLACES) do
        if (e[place] or 0) > 0 then parts[#parts + 1] = "|T" .. OWNED_ICON[place] .. ":0|t" .. lbl(tostring(e[place])) end
      end
      out[#out + 1] = { text = T.DE_INDENT .. classIcon(e.char) .. (A.MailHelper.ClassColor(e.char) or C_WHITE)
        .. A.Inventory.ShortName(e.char, allChars) .. C_END .. " " .. table.concat(parts, " "), right = tostring(e.total) }
    end
  end
  return out
end
function builders.owned(S) return T.OwnedRows(S.owned, S.ownedChars) end

-- "Bag | 16 slots · 15s a slot · Cheaper: Netherweave Bag 12s a slot"; b = BagSlots.ForItem result (nil: not a bag).
-- No price: no price a slot; no finished pass yet (or no bag to compare): no cheapest part.
function T.BagSlotText(b)
  if not (b and b.slots) then return nil end
  local sep = C_GREY .. " · " .. C_END
  local parts = { (b.slots == 1 and L["%d slot"] or L["%d slots"]):format(b.slots) }
  if b.perSlot then parts[#parts + 1] = L["%s a slot"]:format(money(b.perSlot)) end
  local best = b.best
  if best then
    if best.itemID == b.itemID then parts[#parts + 1] = C_UP .. L["Cheapest now"] .. C_END
    else
      local name = A.Market.NameOf(best.itemID) or L["item %s"]:format(best.itemID)
      parts[#parts + 1] = L["%sCheaper:%s %s %s a slot"]:format(C_GREY, C_END, name, money(best.perSlot))
    end
  end
  return row(L["Bag"], table.concat(parts, sep))
end

function builders.bagSlot(S) return T.BagSlotText(S.bagSlot) end

-- The mobs that drop an item: the Classic data (DropSources.ForItem: name, pct, zone) with your own loot (Farming.ItemDrops:
-- mob, n of m kills, rate) put over it, by name: your kills replace the Classic percent of that mob, and a mob only you saw
-- drop it joins. Your rate counts from Farming.FEW_KILLS kills of that mob on; fewer keep the Classic percent (a mob only
-- you saw has none, and sorts last) with your count beside it. Rows { name, zone, pct, n, m } by percent, highest first.
function T.DropRows(static, own)
  local rows, byName = {}, {}
  for _, e in ipairs(static and static.mobs or {}) do
    local r = { name = e.name, zone = e.zone, pct = e.pct }
    rows[#rows + 1] = r; byName[e.name] = r
  end
  for _, o in ipairs(own or {}) do
    local r = byName[o.mob.name]
    if not r then r = { name = o.mob.name }; rows[#rows + 1] = r; byName[r.name] = r end
    r.zone = o.mob.zone or r.zone
    r.n, r.m = o.n, o.m
    if o.m >= A.Farming.FEW_KILLS then r.pct = o.rate * 100 end -- a few kills say nothing: they keep the Classic percent, or have none
  end
  table.sort(rows, function(a, b)
    if (a.pct ~= nil) ~= (b.pct ~= nil) then return a.pct ~= nil end
    if a.pct and a.pct ~= b.pct then return a.pct > b.pct end
    return a.name < b.name
  end)
  return rows
end

T.DROPS_SHOWN = 3
local function pctText(p)
  if p >= 10 then return U.Round(p) .. "%" end
  if p < 0.05 then return "<0.1%" end
  return (string.format("%.1f", p):gsub("%.0$", "")) .. "%"
end

-- "Dropped by", then a row for each of the top mobs (name, zone grey; the percent right, with your kills when it is yours)
-- and "+n more"; nil without a mob.
function T.DroppedByText(rows)
  if not rows or #rows == 0 then return nil end
  local out = { row(L["Dropped by"], "") }
  for i = 1, math.min(#rows, T.DROPS_SHOWN) do
    local r = rows[i]
    out[#out + 1] = { text = T.DE_INDENT .. r.name .. (r.zone and (" " .. lbl("(" .. r.zone .. ")")) or ""),
      right = (r.pct and pctText(r.pct) or "") .. (r.n and ((r.pct and " " or "") .. lbl("(" .. L["%d of %d"]:format(r.n, r.m) .. ")")) or "") }
  end
  if #rows > T.DROPS_SHOWN then out[#out + 1] = { text = T.DE_INDENT .. lbl(L["+%s more"]:format(#rows - T.DROPS_SHOWN)), right = "" } end
  return out
end
function builders.droppedBy(S) return T.DroppedByText(S.drops) end

-- One word for each way to sell (and for the two ways not to), in its colour: the "Ledger" header's verdict, the verdict
-- row and the runner-up row all use it. WAY_NAME is the same way in a sentence.
local WAY_NAME = { ah = L["AH"], vendor = L["vendor"], de = L["disenchant"] }
local VERDICT_WORD = { ah = C_UP .. L["AH"], vendor = C_LOW .. L["VENDOR"], de = "|cffa335ee" .. L["DISENCHANT"], keep = "|cff80c0ff" .. L["KEEP"],
  destroy = C_DOWN .. L["DESTROY"] }

-- "AH beats vendor 12s" with the margin right: the verdict's runner-up. v = Verdict.Compute result;
-- nil without a runner-up (nothing to compare). A way held back (v.ahHeld, FAL-591; v.deHeld, FAL-603) says what it would
-- net and why it lost, its gain over the vendor right: its own row, or rows under the runner-up. One row is returned as
-- itself, more as a list.
function T.RunnerUpText(v)
  if not v then return nil end
  local rows = {}
  if v.runner then
    rows[1] = { text = L["%s%s %sbeats%s %s %s"]:format(VERDICT_WORD[v.best], C_END, C_GREY, C_END, WAY_NAME[v.runner], money(v.runnerNet)),
      right = C_UP .. "+" .. money(v.margin) .. C_END }
  end
  local h = v.ahHeld
  if h then
    rows[#rows + 1] = { text = C_GREY .. (h.why == "junk" and L["AH would net %s, but you never sold one"]
      or L["AH would net %s, under your margin"]):format(money(h.net)) .. C_END, right = C_GREY .. "+" .. money(h.gain) .. C_END }
  end
  h = v.deHeld
  if h then
    rows[#rows + 1] = { text = C_GREY .. L["Disenchant would net %s, under your margin"]:format(money(h.net)) .. C_END,
      right = C_GREY .. "+" .. money(h.gain) .. C_END }
  end
  if #rows > 1 then return rows end
  return rows[1]
end

function builders.runnerUp(S) return T.RunnerUpText(S.verdict) end

-- The verdict word: "AH", "VENDOR" or "DISENCHANT"; nil without a runner-up or a held-back way, like the runner-up row, except
-- for a bound item (v.bound: the AH is no way, so the one way left is the advice). A kept item (Ledger/Kept.lua,
-- v = T.KEPT) or a quest item a quest uses (SellAdvisor.QUEST_KEEP) says "KEEP": no way to sell it is suggested;
-- a quest item no quest uses that nothing pays for says "DESTROY" (SellAdvisor.DESTROY).
T.KEPT = { best = "keep", kept = true }
function T.VerdictWord(v)
  if not (v and (v.runner or v.ahHeld or v.deHeld or v.kept or v.bound or v.destroy)) then return nil end
  return VERDICT_WORD[v.best] .. C_END
end

-- The verdict when it is not on the header: "Sell verdict | AH" with the same coloured word (BuildLines puts the runner-up
-- in the right column beside it when that row is shown too).
function builders.verdict(S, Mk, cfg)
  local word = T.VerdictWord(S.verdict)
  if cfg.verdictAt == "header" or not word then return word end
  return row(L["Sell verdict"], word)
end

-- "Worth more as | Linen Bolt +12s each net"; v = Convert.Verdict result, nil when none.
function T.ConvertText(v)
  if not v then return nil end
  local name = (A.Market.NameOf and A.Market.NameOf(v.outputID)) or v.name or L["item %s"]:format(v.outputID)
  return row(L["Worth more as"], name .. " " .. C_UP .. "+" .. money(v.gain) .. C_END .. " " .. lbl(L["each net"]))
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
-- The item's quality colour escape, white when the client does not know it.
local function qualityColor(id)
  local ok, q = pcall(C_Item and C_Item.GetItemQualityByID or error, id)
  local c = ok and q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  local hex = c and c.hex
  return hex and (hex:sub(1, 2) == "|c" and hex or "|c" .. hex) or C_WHITE
end
local function deAHWord(ah) return ah == "best" and L["best AH"] or ahName(ah) end
function T.DisenchantLines(d)
  if not (d and d.net and d.source) then return nil end
  local src = d.source == "measured" and L["your %d casts"]:format(d.deN or 0)
    or d.source == "estimate" and L["estimate"]
    or d.mats and L["Auctionator, materials not priced"] or "Auctionator"
  local home = U.AH() or "faction"
  if d.ah and d.ah ~= home then src = L["%s, %s"]:format(src, deAHWord(d.ah)) end -- priced at the other AH, or at the better of the two
  local out = { { text = C_GREY .. L["Disenchant"] .. " (" .. src .. ")" .. C_END, right = money(d.net) } }
  for _, m in ipairs(d.mats or {}) do
    local name = (A.Market.NameOf and A.Market.NameOf(m.id)) or L["item %s"]:format(m.id)
    local color = qualityColor(m.id)
    local lo, hi = m.low or m.qty, m.high or m.qty
    local at = m.ah or d.ah -- rows after the AH cut, like the header: each material's own AH when the best of both is asked
    local keep = at and 1 - U.Cut(at) or 1
    local value = m.price and m.price > 0 and money(U.Round(m.price * (m.qty or (lo + hi) / 2) * m.chance * keep))
      or (C_GREY .. L["no price"] .. C_END)
    local where = d.ah == "best" and m.ah and m.ah ~= home and (" " .. deAHWord(m.ah)) or "" -- sold at the other AH
    out[#out + 1] = { text = T.DE_INDENT .. itemIcon(m.id) .. color .. name .. C_END .. " " .. C_GREY
      .. rangeText(lo, hi) .. "x " .. U.Round(m.chance * 100) .. "%" .. where .. C_END, right = value }
  end
  return out
end
function builders.disenchant(S) return T.DisenchantLines(S.deValue) end

-- "Stack of 20 | Market 12g  Vendor 3g  Disenchant 1g"; st = { n, market, vendor, de } unit values times the stack (vendor
-- only while the client's own Sell Price line is hidden).
function T.StackText(st)
  if not (st and st.n and st.n > 1) then return nil end
  local parts = {}
  if st.market then parts[#parts + 1] = lbl(L["Market"]) .. " " .. money(st.market * st.n) end
  if st.vendor and st.vendor > 0 then parts[#parts + 1] = lbl(L["Vendor"]) .. " " .. money(st.vendor * st.n) end
  if st.de then parts[#parts + 1] = lbl(L["Disenchant"]) .. " " .. money(st.de * st.n) end
  if #parts == 0 then return nil end
  return row(L["Stack of %d"]:format(st.n), table.concat(parts, "  "))
end
function builders.stack(S) return T.StackText(S.stack) end

-- "AH net 11g": what the AH leaves after the cut, deposit and the chance it does not sell (the verdict's number for it);
-- v = Verdict.Compute result. Nothing for a bound item (the AH is no way) or no profit.
function T.AHNetText(v)
  local net = v and not v.bound and v.options and v.options.ah and v.options.ah.net
  if not (net and net > 0) then return nil end
  return row(L["AH net"], money(U.Round(net)))
end

-- "Vendor 3g" for a single item.
function T.VendorText(v)
  if not (v and v > 0) then return nil end
  return row(L["Vendor"], money(v))
end

-- AH net, then the vendor price. The vendor row is gathered only while the client's Sell Price line is hidden (Gather):
-- with it shown, it says the same.
function builders.vendorPrice(S)
  local ah, vendor = T.AHNetText(S.verdict), T.VendorText(S.vendorPrice)
  if ah and vendor then return { ah, vendor } end
  return ah or vendor
end

-- Crafted item: "Cost to make | 12g (Tailoring, known by Aldric)" / "(Tailoring, not learned)" and "Profit if made and sold |
-- +3g net" (the loss in red). c = { cost, profit, prof, known = {chars}, chars } per item.
function T.CraftLines(c)
  if not (c and c.cost) then return nil end
  local who = #c.known > 0 and L["known by %s"]:format(A.RecipeSources.Names(c.known, c.chars)) or L["not learned"]
  local out = { row(L["Cost to make"], money(c.cost) .. " " .. lbl("(" .. (c.prof and (c.prof .. ", " .. who) or who) .. ")")) }
  if c.profit then
    out[2] = row(L["Profit if made and sold"], (c.profit >= 0 and C_UP or C_DOWN) .. (c.profit >= 0 and "+" or "-") .. money(math.abs(c.profit))
      .. C_END .. " " .. lbl(L["net"]))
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
  local spell = c.spell
  local bd = A.Crafting.Breakdown(c.rec, buy, nil, sell, spell and { parts = function() return A.Crafting.Parts(spell) end } or nil) -- the Crafts row's cost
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
function builders.crate(S) return S.crate and row(L["Crate or writ"], S.crate) or nil end

-- Recipe items (Ledger/RecipeSources.lua); r = RecipeSources.ForTooltip result, nil for other items.
-- "Recipe | Sold by Kendor Kabonka (Stormwind City) for 40s (Classic data)"
function T.RecipeWhereText(r)
  if not r then return nil end
  return row(L["Recipe"], r.where .. (r.classic and (" " .. lbl(L["(Classic data)"])) or ""))
end

-- "Your best: Aldric, Friendly" (green when it is enough, red when not) for a recipe that needs a standing, once one of
-- your characters has a standing recorded with that faction (grey "not recorded yet" until one has); else nil.
function T.RecipeStandingText(r)
  local rep = r and r.rep
  local text = rep and A.RecipeSources.StandingText(rep, r.chars)
  if not text then return nil end
  return (not rep.best and C_GREY or rep.met and C_UP or C_DOWN) .. text .. C_END
end

-- "You know it: | Aldric" and "Can learn: | Brynna" (a row each); "Recipe | Needs Tailoring 125" when no character has it.
function T.RecipeWhoText(r)
  if not r then return nil end
  local rows = {}
  local RS = A.RecipeSources
  if #r.known > 0 then rows[#rows + 1] = { text = C_UP .. L["You know it:"] .. C_END, right = RS.Names(r.known, r.chars) } end
  if #r.can > 0 then rows[#rows + 1] = { text = C_GOLD .. L["Can learn:"] .. C_END, right = RS.Names(r.can, r.chars) } end
  if #rows > 0 then return rows end
  if r.short and #r.short > 0 then return row(L["Short of the standing:"], RS.Names(r.short, r.chars)) end
  local need = r.row
  return need.prof and need.skill and row(L["Recipe"], L["Needs %s %s"]:format(need.prof, need.skill)) or nil
end

-- "Each craft | +1g 20s" and "Pays for itself after | 12 crafts"; nil without a profit (a price missing, an enchant).
function T.RecipeProfitText(r)
  if not (r and r.profit) then return nil end
  local out = { row(L["Each craft"], (r.profit >= 0 and C_UP or C_DOWN) .. (r.profit >= 0 and "+" or "-") .. money(math.abs(r.profit)) .. C_END) }
  if r.payback then
    out[2] = row(L["Pays for itself after"], (r.payback == 1 and L["%d craft"] or L["%d crafts"]):format(r.payback))
  end
  return out
end

function builders.recipeWhere(S)
  local where = T.RecipeWhereText(S.recipe)
  local standing = where and T.RecipeStandingText(S.recipe)
  return standing and { where, row(L["Standing"], standing) } or where
end
function builders.recipeWho(S) return T.RecipeWhoText(S.recipe) end
function builders.recipeProfit(S) return T.RecipeProfitText(S.recipe) end

-- ## Mobs and nodes (unit and world object tooltips) -----------------------------------------------------------
-- A mob you looted (Farming.OwnMob): "Per kill" with what a kill gave on average and the kills, the drops worth the most a
-- kill (icon, name, how often it dropped; its share of a kill's value right), then with mobMore the next drops and the coin
-- a kill. With mobSkin "Skinning", what a skinned corpse gave on average and the skins skinned, then the skins worth the
-- most (the same rows, over the corpses skinned). A herb or ore node you gathered (Farming.OwnNode): "Per gather" with what
-- a gather gave on average and the gathers, then the items worth the most a gather, with how often a gather gave each.
T.MOB_DROPS_SHOWN, T.MOB_DROPS_MORE = 3, 10
local unitBuilders = {}
local bestMemo = setmetatable({}, { __mode = "k" }) -- the mob's drops sorted, kept while the mob (one Farming build) lives
local function bestDrops(m, which)
  local memo = bestMemo[m]
  if not memo then memo = {}; bestMemo[m] = memo end
  if memo[which] then return memo[which] end
  local out = {}
  for id, d in pairs(m[which] or {}) do if d.value > 0 then out[#out + 1] = { id = id, d = d } end end
  table.sort(out, function(a, b)
    if a.d.value ~= b.d.value then return a.d.value > b.d.value end
    return a.id < b.id
  end)
  memo[which] = out
  return out
end
local function dropRow(id, d, of)
  local name = (A.Market.NameOf and A.Market.NameOf(id)) or L["item %s"]:format(id)
  return { text = T.DE_INDENT .. itemIcon(id) .. qualityColor(id) .. name .. C_END .. " " .. lbl(pctText((d.kills or d.gathers) / of * 100)),
    right = money(U.Round(d.value / of)) }
end

function T.MobWorthText(m)
  if not (m and m.kills > 0) then return nil end
  local kills = (m.kills == 1 and L["%d kill"] or L["%d kills"]):format(m.kills)
  local out = { row(L["Per kill"], money(U.Round(m.perKill)) .. " " .. lbl("(" .. kills .. ")")) }
  local best = bestDrops(m, "looted")
  for i = 1, math.min(#best, T.MOB_DROPS_SHOWN) do out[#out + 1] = dropRow(best[i].id, best[i].d, m.kills) end
  return out
end

function T.MobMoreText(m)
  if not (m and m.kills > 0) then return nil end
  local out = {}
  local best = bestDrops(m, "looted")
  for i = T.MOB_DROPS_SHOWN + 1, math.min(#best, T.MOB_DROPS_MORE) do out[#out + 1] = dropRow(best[i].id, best[i].d, m.kills) end
  if #best > T.MOB_DROPS_MORE then
    out[#out + 1] = { text = T.DE_INDENT .. lbl(L["+%s more"]:format(#best - T.MOB_DROPS_MORE)), right = "" }
  end
  if m.coin > 0 then out[#out + 1] = row(L["Coin a kill"], money(U.Round(m.coin / m.kills))) end
  return #out > 0 and out or nil
end

-- What skinning a corpse of the mob gave on average (its skins' value over the corpses skinned) and the skins worth the most.
function T.MobSkinText(m)
  local skins = m and (m.skinned or 0) > 0 and bestDrops(m, "skins") or {}
  if #skins == 0 then return nil end
  local total = 0
  for _, s in ipairs(skins) do total = total + s.d.value end
  local out = { row(L["Skinning"], money(U.Round(total / m.skinned)) .. " " .. lbl("(" .. L["%d skinned"]:format(m.skinned) .. ")")) }
  for i = 1, math.min(#skins, T.MOB_DROPS_SHOWN) do out[#out + 1] = dropRow(skins[i].id, skins[i].d, m.skinned) end
  return out
end

-- What a gather of the node gave on average and the items worth the most.
function T.NodeText(n)
  if not (n and n.gathers > 0) then return nil end
  local gathers = (n.gathers == 1 and L["%d gather"] or L["%d gathers"]):format(n.gathers)
  local out = { row(L["Per gather"], money(U.Round(n.perGather)) .. " " .. lbl("(" .. gathers .. ")")) }
  local best = bestDrops(n, "items")
  for i = 1, math.min(#best, T.MOB_DROPS_SHOWN) do out[#out + 1] = dropRow(best[i].id, best[i].d, n.gathers) end
  return out
end
-- Canned data for the Tooltip Editor's Mob and Node samples (kind "mob" | "node"), in the shape Farming.OwnMob and
-- Farming.OwnNode return (what the unit builders read). Returns the data, the unit T.BuildLines takes ("mob" | "node") and
-- the line under the name on the unit's tooltip.
local function drops(per, rows, count)
  local out = {}
  for _, r in ipairs(rows) do out[r[1]] = { qty = r[2], [count] = r[2], value = r[3] * per } end
  return out
end
function T.SampleUnit(kind)
  if kind == "mob" then
    local kills, skinned = 25, 12
    return { name = L["Timber Wolf"], kills = kills, coin = 1100 * kills, perKill = 4700, value = 3500 * kills,
      looted = drops(kills, { { 750, 8, 2100 }, { 2589, 9, 900 }, { 2934, 15, 500 }, { 2672, 6, 200 }, { 4865, 3, 100 } }, "kills"),
      skinned = skinned, skins = drops(skinned, { { 2318, 10, 2700 }, { 783, 2, 500 } }, "kills") }, "mob", L["Level 7 Beast"]
  elseif kind == "node" then
    local n = 14
    return { name = L["Copper Vein"], kind = "ore", gathers = n, perGather = 11200, value = 11200 * n,
      items = drops(n, { { 2770, 14, 3800 }, { 2835, 10, 4100 }, { 818, 1, 3300 } }, "gathers") }, "node", L["Mining"]
  end
end
function unitBuilders.mobWorth(m) return T.MobWorthText(m) end
function unitBuilders.mobMore(m) return T.MobMoreText(m) end
function unitBuilders.mobSkin(m) return T.MobSkinText(m) end
function unitBuilders.node(n) return T.NodeText(n) end

-- Is a line with this mode shown with these modifiers held? mods: { shift, alt } (true alone: Shift).
function T.Visible(mode, mods)
  if mode == "always" then return true end
  if mods == true then return mode == "shift" end
  return type(mods) == "table" and (mode == "shift" or mode == "alt") and mods[mode] == true
end

-- A builder returns a string, a row { text, right } (right: the value, right-aligned by AddDoubleLine) or a list of those.
local function pushRows(out, key, t)
  if type(t) ~= "table" then out[#out + 1] = { key = key, text = t }
  elseif t.text ~= nil then out[#out + 1] = { key = key, text = t.text, right = t.right }
  else for _, x in ipairs(t) do pushRows(out, key, x) end end
end

local function holdHint(need)
  if need.shift and need.alt then return L["Hold %s for more"]:format(L["Shift"] .. "/" .. L["Alt"]) end
  if need.alt then return L["Hold %s for more"]:format(L["Alt"]) end
  return L["Hold Shift for more"]
end

-- Returns an array of { key, text, right } for the rows to show, block by block (T.GROUPS) and in each block in the config's
-- order (T.OrderOf; a builder may return several rows: one entry each), then the grey "Hold Shift for more" hint (Alt named
-- when lines wait for it) when lines with content are hidden. With verdictAt = "header" a shown verdict is `header` = { key,
-- text } instead of an array entry; on its own line its row also takes the runner-up in its right column, when that line is
-- shown (it has no row then).
-- S: ItemStats.Compute result, Mk: ItemStats.Market result or nil, shift: whether Shift is held, or { shift, alt }.
-- unit: "mob" or "node" for that tooltip's lines instead (S is the Farming mob or node, Mk nil).
-- opts.all (the editor's edit view): the lines that are off or wait for another key come too, dimmed: their first row with
-- dim = true and more = the rows left out; S should come from T.Gather with T.AllOn(cfg). Each row (the header too) then
-- has mode, group and first (the first row of its line), and the hint row comes even when nothing is hidden (dim then, and
-- mode "off" when the hint is switched off).
function T.BuildLines(S, Mk, cfg, shift, now, unit, opts)
  local all = opts and opts.all
  local out, need = {}, {}
  local from = unit and unitBuilders or builders
  -- the verdict on its own line and the runner-up both shown: the runner-up goes in the verdict row's right column and has
  -- no row of its own, wherever the order puts it
  local runner
  if not unit and cfg.verdictAt ~= "header" then
    local vm, rm = cfg.lines.verdict or T.LINE.verdict.def, cfg.lines.runnerUp or T.LINE.runnerUp.def
    if T.Visible(vm, shift) and T.Visible(rm, shift) and builders.verdict(S, Mk, cfg, now) then runner = T.RunnerUpText(S.verdict) end
  end
  for _, g in ipairs(T.GROUPS) do
    for _, key in ipairs(T.OrderOf(cfg, g.key)) do
      local l = T.LINE[key]
      local mode = l and (cfg.lines[key] or l.def)
      if l and (all or mode ~= "off") and (l.unit or false) == (unit or false) and not (key == "runnerUp" and runner) then
        local text = from[key](S, Mk, cfg, now)
        if text then
          local shown = T.Visible(mode, shift)
          local from1 = #out + 1
          if not shown and mode ~= "off" then need[mode] = true end
          if not shown and not all then -- hidden: only the hint tells
          elseif key == "verdict" and cfg.verdictAt == "header" then
            out.header = { key = key, text = text }
            if all then out.header.mode, out.header.group, out.header.first, out.header.dim = mode, g.key, true, not shown or nil end
          elseif shown then
            if key == "verdict" and runner then
              -- the runner-up's first row goes in the verdict row's right column, a held AH row below it
              local first = runner.text and runner or runner[1]
              pushRows(out, key, { text = text.text, right = first.text .. "  " .. first.right })
              for i = 2, #runner do pushRows(out, key, runner[i]) end
            else
              pushRows(out, key, text)
            end
          else
            pushRows(out, key, text)
            local more = #out - from1
            for i = #out, from1 + 1, -1 do out[i] = nil end
            out[from1].dim, out[from1].more = true, more
          end
          if all then
            for i = from1, #out do out[i].mode, out[i].group, out[i].first = mode, g.key, i == from1 end
          end
        end
      end
    end
  end
  if next(need) and cfg.hint then
    out[#out + 1] = { key = "hint", text = holdHint(need), grey = true }
    if all then out[#out].mode, out[#out].first = "always", true end
  elseif all then
    out[#out + 1] = { key = "hint", text = holdHint(need), grey = true, dim = true, mode = cfg.hint and "always" or "off", first = true }
  end
  return out
end

-- Whether line `key` has something to say for S (the editor's "not on this item"), whatever its mode and the keys held.
-- S and Mk as T.BuildLines, from T.Gather with T.AllOn(cfg); unit as T.BuildLines.
function T.HasLine(S, Mk, cfg, key, now, unit)
  local l = T.LINE[key]
  if not l or (l.unit or false) ~= (unit or false) then return false end
  return not not (unit and unitBuilders or builders)[key](S, Mk, cfg, now)
end

-- Unit values of the stack under the cursor: { n, market, vendor, de }, each nil when unknown. The vendor value only
-- with ownVendor (the client's Sell Price line is hidden): else that line shows the stack's. deAH: the AH that prices the
-- Disenchant value (T.DEAH).
function T.StackValues(item, now, extra, ownVendor, deAH)
  local db = A.DB.Get()
  local key = (A.History and A.History.DBKeyForItem(item.link or item.itemID)) or tostring(item.itemID)
  local v = A.Market.ValueOf(key, now)
  local d = extra.deValue
  if d == nil and A.Modules.On("disenchant") then d = IS.Destroy(item, now, deAH) end
  return { n = item.stack, market = v and v.value or nil,
    vendor = ownVendor and A.History and A.History.VendorPrice(item.itemID, item.link) or nil,
    de = d and d.net or nil }
end

-- The AH argument of IS.Destroy for the Disenchant AH setting: nil (the AH in use) for "home".
function T.DEAH(cfg)
  local a = cfg.deAH
  return a ~= "home" and a or nil
end

-- The item's price at the other auction house (the faction AH when Blackwater is the one in use, else Blackwater) with its
-- market value there and the age of the price in days: { ah, price, median, age }, nil without a price there.
function T.OtherAHFor(itemID, dbKey, now)
  local key = dbKey or (itemID and tostring(itemID))
  if not key then return nil end
  local db = A.DB.Get()
  local other = (U.AH() or "faction") == "blackwater" and "faction" or "blackwater"
  local price, age = A.DEDeals.PriceAt(key, other, db, now)
  if not (price and price > 0) then return nil end
  local v = A.Market.ValueOf(key, now, db, other)
  return { ah = other, price = price, median = v and v.source == "median" and v.value or nil, age = age }
end

-- AuctionMaster's prices for an item (FAL-326), only where Auctionator has no price for it or one older than DealMath's stale
-- age (DM.MAX_AGE days; a price of unknown age counts as old): { usual, lowest, t (when the lowest was seen) }, else nil. The
-- Auctionator price is the one the AH lowest line reads (T.AHLowestFor). item as T.Gather's: its link asks for gear's own price.
function T.AuctionMasterFor(item, dbKey, now)
  local AM, H = A.AuctionMaster, A.History
  if not (AM and AM.Loaded()) then return nil end
  if H then
    local price
    if dbKey and dbKey ~= tostring(item.itemID) then price = H.HomePrice(nil, dbKey)
    else price = H.HomePrice(item.itemID, dbKey) end
    local age = price and price > 0 and H.AuctionAge(dbKey or item.itemID)
    if age and age <= A.DealMath.MAX_AGE then return nil end
  end
  local usual, lowest, age = AM.Prices(item.link or item.itemID)
  if not (usual or lowest) then return nil end
  return { usual = usual, lowest = lowest, t = age and now - age or nil }
end

-- The mobs that drop the item, from the Classic data and your own loot (T.DropRows), nil when none does.
function T.DropsFor(itemID, now)
  local DS, F = A.DropSources, A.Farming
  local rows = T.DropRows(DS and DS.ForItem(itemID), F and F.OwnItemDrops(A.DB.Get(), itemID, now))
  return #rows > 0 and rows or nil
end

-- Output of the stats for an item in the shape the tooltip needs.
-- item = { itemID, name, link, vk (the link's version, nil for the item itself), flags (SellAdvisor.TooltipFlags) }, dbKey for the market side (nil = no market data).
function T.Gather(item, dbKey, cfg, now)
  now = now or time()
  local S = IS.Stats(A.DB.Get(), item, cfg.period, now)
  local Mk = IS.MarketFor(dbKey, cfg.period, cfg, now)
  local extra = {}
  local lines = cfg.lines
  if lines.postHint ~= "off" then extra.hint = IS.Hint(A.DB.Get(), item, now) end
  if lines.owned ~= "off" and item.itemID then
    extra.owned, extra.ownedChars = IS.Owned(A.DB.Get(), item.itemID, now, item.vk)
  end
  if lines.disenchant ~= "off" and item.itemID and A.Modules.On("disenchant") then
    local d = IS.Destroy(item, now, T.DEAH(cfg))
    extra.deValue = d and d.net and d or nil
  end
  if lines.stack ~= "off" and item.itemID and (item.stack or 0) > 1 then
    extra.stack = T.StackValues(item, now, extra, cfg.hideSellPrice, T.DEAH(cfg))
  end
  if lines.otherAH ~= "off" and (dbKey or item.itemID) then extra.otherAH = T.OtherAHFor(item.itemID, dbKey, now) end
  if lines.auctionMaster ~= "off" and item.itemID then extra.auctionMaster = T.AuctionMasterFor(item, dbKey, now) end
  if lines.droppedBy ~= "off" and item.itemID then extra.drops = T.DropsFor(item.itemID, now) end
  if lines.trendVol ~= "off" and dbKey then extra.trend = IS.MarketFor(dbKey, "1d", cfg, now) or nil end
  if lines.trend7d ~= "off" and dbKey then extra.trend7d = IS.MarketFor(dbKey, "7d", cfg, now) or nil end
  if lines.trend30d ~= "off" and dbKey then extra.trend30d = IS.MarketFor(dbKey, "30d", cfg, now) or nil end
  if lines.marketLowest ~= "off" and item.itemID then extra.ahLowest = T.AHLowestFor(item.itemID, dbKey, now) end
  if lines.vendorPrice ~= "off" and item.itemID and cfg.hideSellPrice and A.History then -- the client's line says it otherwise
    extra.vendorPrice = A.History.VendorPrice(item.itemID, item.link)
  end
  if lines.craftCost ~= "off" and item.itemID and A.Modules.On("crafts") then
    extra.craft = T.CraftFor(A.DB.Get(), item.itemID)
  end
  if lines.bagSlot ~= "off" and item.itemID then extra.bagSlot = A.BagSlots.ForItem(item.itemID, item.slots) end
  if lines.flips ~= "off" and A.Flips and isPro() then extra.flips = A.Flips.ItemROI(item.itemID, item.name, nil, item.vk) end
  if lines.market ~= "off" or lines.marketVolatility ~= "off" or lines.marketVolume ~= "off" then
    local key = dbKey or (item.itemID and tostring(item.itemID))
    if key then extra.value = A.Market.ValueOf(key, now) end
  end
  local db = A.DB.Get()
  -- a kept item: read outside the stats cache, a mark shows at once
  local kept = item.itemID and A.Kept.Is(db, item.itemID)
  if kept then
    if lines.verdict ~= "off" then extra.verdict = T.KEPT end -- no runner-up or convert hint: nothing to sell
  else
    if lines.verdict ~= "off" or lines.runnerUp ~= "off" or lines.vendorPrice ~= "off" then extra.verdict = A.SellAdvisor.ForItem(item, now) end
    if lines.convert ~= "off" and A.Convert then extra.convert = A.Convert.ForItem(item.itemID, now) end
  end
  if item.itemID and A.Modules.On("recipes")
    and (lines.recipeWhere ~= "off" or lines.recipeWho ~= "off" or lines.recipeProfit ~= "off") then
    extra.recipe = A.RecipeSources.ForTooltip(A.DB.Get(), item.itemID, A.History and A.History.HomePrice)
  end
  if lines.crate ~= "off" and item.itemID and A.Favor and A.Modules.On("crates") then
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
    owned = { total = 14, chars = { { char = "Aldric-Realm", total = 6, bags = 4, bank = 2, mail = 0, ah = 0 },
      { char = "Brynna-Realm", total = 8, bags = 1, bank = 4, mail = 1, ah = 2 } } },
    verdict = { best = "ah", net = 51200, runner = "vendor", runnerNet = 50000, margin = 1200, chance = 0.8, hours = 24 },
    value = { value = 118000, source = "median", days = 12, volatility = 6.4, volume = 340 },
    hint = { price = 125000, low = 100000, high = 140000, n = 12, hours = 6, atOrBelow = { rate = 0.9, units = 20 }, above = { rate = 0.4, units = 10 } },
    trend = { enough = true, n = 2, pct = 6.2, dir = "up" }, trend7d = { enough = true, n = 7, pct = -2.4, dir = "stable" },
    trend30d = { enough = true, n = 30, pct = 18.5, dir = "up" } }
  local Mk = { enough = true, n = 7, pct = 12.3, dir = "up", prices = { 100, 104, 103, 109, 111, 108, 115 },
    volumes = { 12, 10, 9, 7, 6, 4, 3 }, listedNow = 3, avgListed = 7.3, lowSupply = false }
  return S, Mk
end

-- The text of a block header: "Ledger <topic>" for group g (a node tooltip's mob lines say Nodes), "Ledger" without one
-- or for a topic without a head.
function T.HeadText(g, unit)
  local head = g and (unit == "node" and L["Nodes"] or T.GROUP[g].head)
  return C_BRAND .. (head and "Ledger " .. head or "Ledger") .. C_END
end
T.HEAD_INDENT = "  " -- a row under a topic header (a sub-row's T.DE_INDENT comes after it)

-- Add the block to a tooltip, under a blank line. Returns true when something was added.
-- unit: "mob" (S is a Farming mob) or "node" (a Farming node) for that tooltip's lines, else the item lines. marks: a list the
-- rows are appended to as { line = the tooltip's line number, key = the T.LINES key it shows }, for the header (with the
-- verdict on it), each topic header without it (key "groupHeads") and each row but the hint (the editor's preview). opts: as
-- T.BuildLines; with opts.all the dimmed rows are drawn grey, and each row's mark also has mode, group, first, dim and more,
-- the hint row included (key "hint").
-- With cfg.groupHeads (FAL-682) each topic's rows (T.GROUPS) come under a header of their own (T.HeadText), indented;
-- the verdict on the header sits on the advice one, and the hint (no topic) follows the last, not indented. A block of the
-- hint alone gets the one "Ledger" header. In the edit view a topic header whose rows are all dimmed is drawn grey too.
-- Without groupHeads one "Ledger" header sits over every row.
function T.AddBlock(tooltip, S, Mk, cfg, shift, now, unit, marks, opts)
  local all = opts and opts.all
  local lines = T.BuildLines(S, Mk, cfg, shift, now, unit, opts)
  if #lines == 0 and not lines.header then return false end
  local function mark(l)
    if not marks then return end
    local m = { line = tooltip:NumLines(), key = l.key }
    if all then m.mode, m.group, m.first, m.dim, m.more = l.mode, l.group, l.first, l.dim, l.more end
    marks[#marks + 1] = m
  end
  local heads = cfg.groupHeads
  local lit -- the edit view's topic headers: the topics with a row the player sees
  if heads and all then
    lit = {}
    for _, l in ipairs(lines) do
      local def = T.LINE[l.key]
      if def and not l.dim then lit[def.group] = true end
    end
  end
  local cur -- the header drawn last: its topic, or true for the one "Ledger" header
  -- right: the verdict word (h), or nil; dimRight: it is dimmed
  local function header(g, right, dimRight)
    local text = T.HeadText(g, unit)
    if lit and g and not lit[g] and (right == nil or dimRight) then
      tooltip:AddDoubleLine(T.Plain(text), right and T.Plain(right) or "", 0.5, 0.5, 0.5, 0.5, 0.5, 0.5)
    elseif dimRight then tooltip:AddDoubleLine(text, T.Plain(right), 1, 1, 1, 0.5, 0.5, 0.5)
    else tooltip:AddDoubleLine(text, right or "") end
    cur = g or true
    if g and right == nil and marks then marks[#marks + 1] = { line = tooltip:NumLines(), key = "groupHeads", first = true } end
  end
  local h = lines.header
  tooltip:AddLine(" ")
  if not heads then header(nil, h and h.text or "", h and h.dim)
  elseif h then header(T.LINE.verdict.group, h.text, h.dim) end
  if h then mark(h) end
  for _, l in ipairs(lines) do
    local def = heads and T.LINE[l.key]
    local g = def and def.group
    if g and g ~= cur then header(g) elseif not cur then header(nil, "") end
    local text = g and T.HEAD_INDENT .. l.text or l.text
    if l.grey then
      tooltip:AddLine(text, 0.55, 0.55, 0.55)
      if all then mark(l) end
    elseif l.dim then
      tooltip:AddDoubleLine(T.Plain(text), l.right and T.Plain(l.right), 0.5, 0.5, 0.5, 0.5, 0.5, 0.5)
      mark(l)
    else
      tooltip:AddDoubleLine(text, l.right, 1, 1, 1, 1, 1, 1)
      mark(l)
    end
  end
  return true
end

-- Text without its colour codes, so a dimmed row draws in one grey.
function T.Plain(s)
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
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
local mobDone = setmetatable({}, { __mode = "k" }) -- tooltips that got the mob or node lines
local mobSeen = setmetatable({}, { __mode = "k" }) -- tooltip -> the unit of a mob of yours it shows (a key re-fills it)
local nodeSeen = setmetatable({}, { __mode = "k" }) -- tooltips that show a node of yours, or one a build was not ready for (a key or the build re-fills them)
-- Frame (GetTime) and item id of the last deferred block, and the item id whose block goes on at once: its owner
-- re-set the tooltip in the same frame the deferred block went on, so a deferred block would never be drawn.
local addedT, addedID, refill = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })

-- Tooltips that get no Ledger rows: the equipped comparison (ShoppingTooltip1/2 and the chat link's own pair), and the item
-- tooltip of one of our own list rows while settings.tooltip.listRows is off. OwnRow marks the calls that fill the latter:
-- the client runs the post calls inside them.
local ownRow = 0
local function finishOwnRow(...) ownRow = ownRow - 1; return ... end
function T.OwnRow(fn, ...)
  ownRow = ownRow + 1
  return finishOwnRow(pcall(fn, ...))
end

local function readable(v)
  return not issecretvalue or not issecretvalue(v)
end

local ownTip = setmetatable({}, { __mode = "k" }) -- tooltips filled for one of our list rows, until they hide or fill otherwise

local trackLifecycle

-- data: the post call's tooltip data. A tooltip filled in one of our rows stays one over its refreshes (Shift, the timed
-- one: the post call runs again outside OwnRow) until it hides or shows another item.
local function suppressed(tooltip, data)
  if skipped[tooltip] then return true end
  local listRows = T.Config().listRows
  local id = data and readable(data.id) and data.id or false
  if ownRow > 0 then
    ownTip[tooltip] = id
    trackLifecycle(tooltip)
  elseif ownTip[tooltip] ~= nil and id and ownTip[tooltip] and ownTip[tooltip] ~= id then
    ownTip[tooltip] = nil
  end
  if ownTip[tooltip] ~= nil and not listRows then return true end
  local name = tooltip.GetName and tooltip:GetName()
  if type(name) == "string" and name:find("ShoppingTooltip%d") then return true end
  return false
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
  done[self] = nil; lastDone[self] = nil; pending[self] = nil; mobDone[self] = nil; mobSeen[self] = nil; nodeSeen[self] = nil
end

function trackLifecycle(tooltip)
  if hooked[tooltip] or not tooltip.HookScript then return end
  hooked[tooltip] = true
  pcall(tooltip.HookScript, tooltip, "OnTooltipCleared", onCleared)
  pcall(tooltip.HookScript, tooltip, "OnHide", function(self) refill[self] = nil; ownTip[self] = nil; mobSeen[self] = nil; nodeSeen[self] = nil end)
end

-- { itemID, name, link, vk } of the item a tooltip shows, or nil; vk: the version of the link (History.VersionKey), nil
-- for the item itself: a random-suffix version is an item of its own, with its own trade stats. data: the tooltip data
-- when the caller has it.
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
  return { itemID = id, name = name, link = link, vk = A.Versions.Key(link and A.History and A.History.VersionKey(link)) }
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

-- The last sold / last bought rows on a tooltip, when the setting is on. Returns true when a line was added.
function T.AddLastTrades(tooltip, item, cfg)
  if not cfg.lastTrades then return false end
  local now = time()
  local rows = T.LastTradeLines(IS.LastTrades(A.DB.Get(), item, now), now)
  for _, row in ipairs(rows) do
    tooltip:AddDoubleLine(row.text, C_WHITE .. priceText(row.price) .. C_END)
  end
  return #rows > 0
end

-- Last sold / last bought, once per tooltip. The label keeps AddDoubleLine's default colour, which is
-- what Auctionator's own lines use, and the age is grey; the price is white like theirs. Returns true when a line was added.
local function addLastTrades(tooltip, item, cfg)
  if lastDone[tooltip] or not cfg.lastTrades then return false end
  lastDone[tooltip] = true
  return T.AddLastTrades(tooltip, item, cfg)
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
  if tooltip.IsForbidden and tooltip:IsForbidden() or suppressed(tooltip, data) then return end
  local item = identify(tooltip, data)
  if not item then return end
  if cratesOn then learnCrate(tooltip, data, item) end
  if not tipOn then return end
  local cfg = T.Config()
  local now = time()
  -- Auctionator's hook normally added the last sold / bought lines already; this covers the items it
  -- does not price (and a missing Auctionator).
  local added = addLastTrades(tooltip, item, cfg)
  local shift = { shift = IsShiftKeyDown and IsShiftKeyDown() or false, alt = IsAltKeyDown and IsAltKeyDown() or false }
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
  if tooltip.IsForbidden and tooltip:IsForbidden() or suppressed(tooltip, data) then return end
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

-- A unit tooltip: the mob lines when the unit is a mob you looted (by its name, Farming.OwnMob). Players and their pets get
-- none.
local function processUnit(tooltip)
  if not A.DB.ready or not A.Modules.On("tooltip") or mobDone[tooltip] then return end
  if tooltip.IsForbidden and tooltip:IsForbidden() or not tooltip.GetUnit then return end
  local name, unit = tooltip:GetUnit()
  if not (readable(name) and readable(unit) and type(name) == "string" and type(unit) == "string") then return end
  local player = (UnitIsPlayer and UnitIsPlayer(unit)) or (UnitPlayerControlled and UnitPlayerControlled(unit))
  if not readable(player) or player then return end
  trackLifecycle(tooltip)
  local now = time()
  local mob = A.Farming.OwnMob(A.DB.Get(), name, now)
  if not mob then return end
  mobSeen[tooltip] = unit
  local mods = { shift = IsShiftKeyDown and IsShiftKeyDown() or false, alt = IsAltKeyDown and IsAltKeyDown() or false }
  if T.AddBlock(tooltip, mob, nil, T.Config(), mods, now, "mob") then
    mobDone[tooltip] = true
    if tooltip.Show then tooltip:Show() end
  end
end
T.ProcessUnit = processUnit
local safeUnit = guarded(processUnit)

-- A world object's tooltip: the node lines when its title is a herb or ore node you gathered (Farming.OwnNode). A tooltip that
-- shows a unit or an item is none. The post call of the Object data type runs it, else GameTooltip's OnShow.
local function processNode(tooltip)
  if not A.DB.ready or not A.Modules.On("tooltip") or mobDone[tooltip] or skipped[tooltip] then return end
  if tooltip.IsForbidden and tooltip:IsForbidden() or not tooltip.GetName then return end
  if tooltip.GetOwner then -- a world object hovered: the default anchor owns it; a button or list row owns its own tooltip
    local okOwner, owner = pcall(tooltip.GetOwner, tooltip)
    if not okOwner or owner ~= UIParent then return end
  end
  local ok, unitName, unit = pcall(tooltip.GetUnit, tooltip)
  if not ok or not (readable(unitName) and readable(unit)) or unitName or unit then return end
  local okItem, itemName, link = pcall(tooltip.GetItem, tooltip)
  if not okItem or not (readable(itemName) and readable(link)) or itemName or link then return end
  local frame = tooltip:GetName()
  local text = type(frame) == "string" and _G[frame .. "TextLeft1"]
  local title = text and text.GetText and text:GetText()
  if not (readable(title) and type(title) == "string" and title ~= "") then return end
  trackLifecycle(tooltip)
  local now = time()
  local node, built = A.Farming.OwnNode(A.DB.Get(), title, now)
  if node or not built then nodeSeen[tooltip] = true end
  if not node then return end
  local mods = { shift = IsShiftKeyDown and IsShiftKeyDown() or false, alt = IsAltKeyDown and IsAltKeyDown() or false }
  if T.AddBlock(tooltip, node, nil, T.Config(), mods, now, "node") then
    mobDone[tooltip] = true
    if tooltip.Show then tooltip:Show() end
  end
end
T.ProcessNode = processNode
local safeNode = guarded(processNode)
local function hookNodeShow()
  if GameTooltip and GameTooltip.HookScript then GameTooltip:HookScript("OnShow", safeNode) end
end

function T.Install()
  pcall(hookAuctionator)
  local ok = pcall(function()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
      TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if A.DB.ready and suppressed(tooltip, data) then return end
        trackLifecycle(tooltip)
        safeLastTrades(tooltip, data)
        deferProcess(tooltip, data)
      end)
      if Enum.TooltipDataType.Unit then TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, safeUnit) end
      if Enum.TooltipDataType.Object then TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, safeNode)
      else hookNodeShow() end
      T.hooked = "processor"
      if Enum.TooltipDataLineType and Enum.TooltipDataLineType.SellPrice then
        TooltipDataProcessor.AddLinePreCall(Enum.TooltipDataLineType.SellPrice, T.HideSellPrice)
      end
    else
      for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tip and tip.HasScript and tip:HasScript("OnTooltipSetItem") then
          trackLifecycle(tip)
          tip:HookScript("OnTooltipSetItem", function(self)
            if A.DB.ready and suppressed(self) then return end
            safeLastTrades(self); deferProcess(self, nil)
          end)
          T.hooked = "script"
        end
      end
      if GameTooltip and GameTooltip.HasScript and GameTooltip:HasScript("OnTooltipSetUnit") then
        GameTooltip:HookScript("OnTooltipSetUnit", safeUnit)
      end
      hookNodeShow()
    end
  end)
  if not ok then T.hooked = nil end
end

-- Holding or releasing Shift or Alt rebuilds the shown item tooltip. RefreshData only:
-- RebuildFromTooltipInfo threw errors on Forever. A mob's tooltip is set again (SetUnit), which every client has.
local function refreshShown()
  if not A.DB.ready or not GameTooltip or not GameTooltip.IsShown or not GameTooltip:IsShown() then return end
  if not A.Modules.On("tooltip") then return end
  local unit = mobSeen[GameTooltip]
  if unit then
    if GameTooltip.SetUnit then pcall(GameTooltip.SetUnit, GameTooltip, unit) end
    return
  end
  if nodeSeen[GameTooltip] then
    -- a client without RefreshData (3.3.5-style) cannot re-fill a world object: add the block the hover could not (the
    -- build was not ready, or every node line waited for a key)
    if GameTooltip.RefreshData then pcall(GameTooltip.RefreshData, GameTooltip)
    elseif not mobDone[GameTooltip] then safeNode(GameTooltip) end
    return
  end
  if ownTip[GameTooltip] ~= nil and not T.Config().listRows then return end
  local isItem = false
  pcall(function() isItem = GameTooltip.GetItem and GameTooltip:GetItem() ~= nil end)
  if not isItem then return end
  pcall(GameTooltip.RefreshData, GameTooltip)
end

local MODIFIER_KEYS = { LSHIFT = "shift", RSHIFT = "shift", LALT = "alt", RALT = "alt" }
-- Does some line use this key's mode? Shift always rebuilds; Alt only when a line waits for it.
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
-- A finished build of your mobs (the hover only asks for it) shows on the tooltip still open: a unit's is set again,
-- an item's refreshed.
A.Farming.OnOwnBuilt(function()
  if not (A.DB.ready and A.Modules.On("tooltip") and GameTooltip and GameTooltip.IsShown and GameTooltip:IsShown()) then return end
  local ok, _, unit = pcall(GameTooltip.GetUnit, GameTooltip)
  if ok and readable(unit) and type(unit) == "string" and GameTooltip.SetUnit then
    pcall(GameTooltip.SetUnit, GameTooltip, unit)
  else
    refreshShown()
  end
end)
A.OnReady(T.Install)
