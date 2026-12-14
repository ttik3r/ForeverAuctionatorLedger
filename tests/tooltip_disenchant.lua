-- Tests for FAL-292: one disenchant value (measured casts from 5 on, else the table) on the tooltip, the bag advisor and
-- the disenchant deals; low-high quantities; the tooltip's Disenchant and Whole stack lines; Alt and Ctrl modes.
-- Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local D, DD, IS, T, U = A.Destroy, A.DEDeals, A.ItemStats, A.Tooltip, A.Util
  local STRANGE, LASTRAL, SGLIM = 10940, 10998, 10978
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local saved = { GetItemInfo = GetItemInfo, Current = A.History.Current, NameOf = A.Market.NameOf, Auctionator = Auctionator,
    IsAltKeyDown = IsAltKeyDown, IsControlKeyDown = IsControlKeyDown, IsShiftKeyDown = IsShiftKeyDown }
  -- green armor, item level 22: the static table says 4-6 dust (75%), 1-2 essence (15%), 1 shard (10%)
  function GetItemInfo() return "Mail Coif", nil, 2, 22, nil, nil, nil, nil, "INVTYPE_HEAD", nil, nil, 4, 4 end
  local price = { [STRANGE] = 100, [LASTRAL] = 1000, [SGLIM] = 400 }
  A.History.Current = function(id) return price[id] end
  A.Market.NameOf = function(id) return ({ [STRANGE] = "Strange Dust", [LASTRAL] = "Lesser Astral Essence", [SGLIM] = "Small Glimmering Shard" })[id] end
  Auctionator = { API = { v1 = { GetDisenchantPriceByItemID = function() return 99999 end } } }
  local item = { itemID = 6 }
  local keep = 1 - U.Cut(U.AH() or "faction")

  -- ## Estimate below 5 casts: the table, never Auctionator's price
  fresh(); local db = A.DB.Get(); IS.Invalidate()
  local gross = 0.75 * 5 * 100 + 0.15 * 1.5 * 1000 + 0.10 * 400
  for i = 1, 4 do D.Record(db, NOW, "de", 7, 1, { { STRANGE, 2 + i } }, 2, 22) end
  IS.Invalidate()
  local d = IS.Destroy(item, NOW)
  eq(d.source, "estimate", "four casts: the table's estimate"); eq(d.deN, nil, "an estimate has no cast count")
  near(d.de, gross, "estimate: the table's value, not Auctionator's 99999")
  eq(d.net, math.floor(gross * keep), "estimate: value after the cut")
  eq(d.mats[1].low, 4, "estimate: dust low"); eq(d.mats[1].high, 6, "estimate: dust high")

  -- ## Measured at 5 casts: ranges and chances from the casts
  D.Record(db, NOW, "de", 7, 1, { { STRANGE, 5 }, { LASTRAL, 2 } }, 2, 22)
  IS.Invalidate()
  d = IS.Destroy(item, NOW)
  eq(d.source, "measured", "five casts: measured"); eq(d.deN, 5, "measured: the cast count")
  local by = {}
  for _, m in ipairs(d.mats) do by[m.id] = m end
  eq(by[STRANGE].low, 3, "dust low from the casts"); eq(by[STRANGE].high, 6, "dust high from the casts")
  near(by[STRANGE].chance, 1, "dust in every cast"); near(by[STRANGE].qty, 23 / 5, "dust mean")
  near(by[LASTRAL].chance, 0.2, "essence in one cast of five"); eq(by[LASTRAL].low, 2, "essence low"); eq(by[LASTRAL].high, 2, "essence high")
  eq(by[SGLIM], nil, "a material never seen is not listed")
  local m = D.Measured(db, "de:2:20")
  eq(m.lo[STRANGE], 3, "Measured keeps the least per material"); eq(m.hi[STRANGE], 6, "Measured keeps the most per material")

  -- ## One yield for the tooltip, the verdict (bags) and the deals; the deals sell it at DealMath's price (stubbed: every
  -- material sells within the day at today's price), so with every unit sold the value is the tooltip's
  price[STRANGE], price[LASTRAL] = 100, 1000
  local rows = DD.Compute({ db = db, now = NOW, ah = "faction", keys = { "6" }, infoOf = function()
    return { name = "Mail Coif", quality = 2, ilvl = 22, classID = 4, equipLoc = "INVTYPE_HEAD", vendor = 0 } end,
    priceOf = function(key, ah) if key == "6" then return 1 end return A.DEDeals.PriceAt(key, ah, db, NOW, { kind = "item", itemID = tonumber(key) }) end,
    marketOf = function(id) return price[id] and { ok = true, sell = price[id], demand = math.huge, listed = 0, deposit = 0 } or nil end,
    ageOf = function() return 0 end })
  eq(#rows, 1, "the deals list the item"); eq(rows[1].source, "measured", "deals: measured too")
  local tip = IS.Destroy(item, NOW)
  if U.AH() == nil or U.AH() == "faction" then eq(rows[1].de, tip.net, "deals and tooltip: the same value when every unit sells") end
  local v = A.Verdict.Compute({ de = tip.de, canDE = true, cut = U.Cut("faction"), chance = 0.5 })
  eq(v.options.de.net, math.floor(tip.de * (1 - U.Cut("faction"))), "the bag advisor nets the same value")

  -- ## Auctionator's price only when neither table nor casts give a priced yield
  price[STRANGE], price[LASTRAL], price[SGLIM] = nil, nil, nil
  IS.Invalidate()
  d = IS.Destroy(item, NOW)
  eq(d.source, "auctionator", "no material price: Auctionator's own"); eq(d.de, 99999, "Auctionator's value")
  eq(d.mats ~= nil and #d.mats, 2, "unpriced measured materials still come with Auctionator's value")
  local ul = T.DisenchantLines(d)
  eq(#ul, 3, "header and one line per material")
  eq(ul[1].text:find("Auctionator, materials not priced", 1, true) ~= nil, true, "the label says why: " .. ul[1].text)
  eq(ul[2].text:find("3-6x 100%%") ~= nil and ul[2].right:find("no price", 1, true) ~= nil, true, "unpriced material: range, chance, no price: " .. ul[2].text .. " | " .. ul[2].right)
  eq(d.net, math.floor(99999 * keep), "the value stays Auctionator's")
  price[STRANGE], price[LASTRAL], price[SGLIM] = 100, 1000, 400

  -- ## Tooltip lines: header with the value right, then indented material rows: name, odds, the line's value right
  IS.Invalidate()
  local lines = T.DisenchantLines(IS.Destroy(item, NOW))
  eq(lines[1].text:find("Disenchant", 1, true) ~= nil and lines[1].text:find("your 5 casts", 1, true) ~= nil, true, "header names the source: " .. lines[1].text)
  eq(lines[1].right, U.CoinsShort(IS.Destroy(item, NOW).net), "the header's value is on the right")
  eq(lines[1].text:sub(1, 1) ~= " ", true, "the header is not indented")
  eq(#lines, 3, "one line per material")
  eq(lines[2].text:sub(1, #T.DE_INDENT), T.DE_INDENT, "material lines are indented")
  eq(lines[2].text:find("Strange Dust", 1, true) ~= nil and lines[2].text:find("3-6x 100%%") ~= nil, true, "material: name, range and chance: " .. lines[2].text)
  eq(lines[2].right, U.CoinsShort(U.Round(460 * keep)), "material: price times the average count times the chance after the AH cut, on the right")
  eq(lines[3].text:find("2x 20%%") ~= nil, true, "material: one count shows as 2x, with the essence's chance")
  eq(lines[3].right, U.CoinsShort(U.Round(400 * keep)), "material: the essence's value")
  eq(U.Round(460 * keep) + U.Round(400 * keep) >= IS.Destroy(item, NOW).net - 1 and U.Round(460 * keep) + U.Round(400 * keep) <= IS.Destroy(item, NOW).net + 1, true, "the rows add up to the header within rounding")
  eq(lines[2].text:find("|T", 1, true), nil, "no icon while the client has none cached")
  eq(lines[2].text:find("|cffffffffStrange Dust|r", 1, true) ~= nil, true, "no quality known: the name is white")
  -- icon and quality colour once the client knows the materials
  local savedItem, savedColors = C_Item, ITEM_QUALITY_COLORS
  local qual = { [STRANGE] = 1, [LASTRAL] = 2, [SGLIM] = 3 }
  C_Item = { GetItemIconByID = function(id) return 130000 + id end, GetItemQualityByID = function(id) return qual[id] end }
  ITEM_QUALITY_COLORS = { [1] = { hex = "|cffffffff" }, [2] = { hex = "|cff1eff00" }, [3] = { hex = "|cff0070dd" } }
  lines = T.DisenchantLines(IS.Destroy(item, NOW))
  eq(lines[2].text:find("|T" .. 130000 + STRANGE .. ":0|t", 1, true) ~= nil, true, "material: the inline icon: " .. lines[2].text)
  eq(lines[3].text:find("|cff1eff00Lesser Astral Essence|r", 1, true) ~= nil, true, "material: the name in its quality colour: " .. lines[3].text)
  eq(lines[2].text:find("|cffffffffStrange Dust|r", 1, true) ~= nil, true, "material: white for common")
  C_Item = { GetItemIconByID = function() error("not cached") end, GetItemQualityByID = function() error("not cached") end }
  lines = T.DisenchantLines(IS.Destroy(item, NOW))
  eq(lines[2].text:find("|T", 1, true), nil, "an icon lookup that errors: no icon, no error")
  eq(lines[2].text:find("Strange Dust", 1, true) ~= nil, true, "a quality lookup that errors: the name stays")
  C_Item, ITEM_QUALITY_COLORS = savedItem, savedColors
  D.Prune(db); db.destroys = {}; IS.Invalidate()
  lines = T.DisenchantLines(IS.Destroy(item, NOW))
  eq(lines[1].text:find("(estimate)", 1, true) ~= nil, true, "no casts: the line says estimate")
  eq(lines[1].text:find("materials not priced", 1, true), nil, "a priced yield is not labelled unpriced")
  eq(lines[2].text:find("4-6x 75%%") ~= nil, true, "estimate: the table's range and chance")
  eq(#lines, 4, "estimate: header and three materials")
  eq(T.DisenchantLines(nil), nil, "no value, no line")

  -- ## Modes: Alt and Ctrl per line
  eq(T.MODE_LABEL.alt, "Alt"); eq(T.MODE_LABEL.ctrl, "Ctrl")
  eq(T.Visible("alt", { alt = true }), true, "alt line with Alt held"); eq(T.Visible("alt", { shift = true }), false, "alt line without Alt")
  eq(T.Visible("ctrl", { ctrl = true }), true, "ctrl line with Ctrl held"); eq(T.Visible("ctrl", { alt = true }), false, "ctrl line with Alt held")
  eq(T.Visible("shift", { shift = true }), true, "shift line with Shift held"); eq(T.Visible("shift", true), true, "shift as a boolean")
  eq(T.Visible("always", {}), true, "always"); eq(T.Visible("off", { shift = true, alt = true, ctrl = true }), false, "off")
  local S, Mk = T.Sample(NOW)
  S.deValue = IS.Destroy(item, NOW)
  local cfg = T.Defaults()
  local function shows(mods)
    for _, l in ipairs(T.BuildLines(S, Mk, cfg, mods, NOW)) do if l.key == "disenchant" then return true end end
    return false
  end
  eq(shows({}), true, "default: always"); cfg.lines.disenchant = "shift"; eq(shows({}), false, "Shift mode: hidden with nothing held"); eq(shows({ shift = true }), true, "Shift mode: shown with Shift")
  do -- the default tooltip with nothing held: a handful of rows, each a label and a value
    local lines = T.BuildLines(S, Mk, T.Defaults(), {}, NOW)
    local out = { lines.header and "header" or "" }
    for _, l in ipairs(lines) do
      out[#out + 1] = l.grey and "hint" or (l.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
      eq(l.grey or l.right ~= nil, true, "every default row has two columns: " .. l.text)
    end
    eq(table.concat(out, "/"), "header/Disenchant (estimate)/    Strange Dust 4-6x 75%/    Lesser Astral Essence 1-2x 15%/    Small Glimmering Shard 1x 10%/Sell chance/Market value/Your auctions/hint", "default rows: verdict, disenchant and its materials, sell chance, market value, your auctions sold, the Shift hint")
    local held = T.BuildLines(S, Mk, T.Defaults(), { shift = true }, NOW)
    local labels = {}
    for _, l in ipairs(held) do labels[#labels + 1] = l.text end
    local all = table.concat(labels, "\n")
    eq(#held > #lines and all:find("Volatility", 1, true) ~= nil and all:find("Volume", 1, true) ~= nil and all:find("Hold Shift", 1, true) == nil, true,
      "Shift adds the hidden rows (volatility, volume) and drops the hint")
    eq(#lines <= 10, true, "the default tooltip has at most 10 rows: " .. #lines)
  end
  cfg.lines.disenchant = "alt"
  eq(shows({ shift = true }), false, "Alt mode: Shift does not show it"); eq(shows({ alt = true }), true, "Alt mode: Alt shows it")
  cfg.lines.disenchant = "ctrl"
  eq(shows({ alt = true }), false, "Ctrl mode: Alt does not show it"); eq(shows({ ctrl = true }), true, "Ctrl mode: Ctrl shows it")
  local hint
  for _, l in ipairs(T.BuildLines(S, Mk, cfg, {}, NOW)) do if l.key == "hint" then hint = l.text end end
  eq(hint ~= nil and hint:find("Ctrl", 1, true) ~= nil, true, "the hint names the key a hidden line waits for: " .. tostring(hint))
  cfg.lines.disenchant = "off"; eq(shows({ shift = true, alt = true, ctrl = true }), false, "Off: never")
  local n = 0
  for _, l in ipairs(T.BuildLines(S, Mk, (function() local c = T.Defaults(); c.lines.disenchant = "always"; return c end)(), {}, NOW)) do
    if l.key == "disenchant" then n = n + 1 end
  end
  eq(n, 4, "a shown line gives one row per text (header and three materials)")

  -- ## Whole stack: unit values times the stack under the cursor
  local st = T.StackText({ n = 20, market = 150, vendor = 7, de = nil })
  st = st.text .. " " .. st.right
  eq(st:find("Stack of 20", 1, true) ~= nil, true, "stack text names the stack: " .. st)
  eq(st:find(U.CoinsShort(3000), 1, true) ~= nil, true, "market is the unit value times 20")
  eq(st:find(U.CoinsShort(140), 1, true) ~= nil, true, "vendor is the unit value times 20")
  eq(T.StackText({ n = 1, market = 150 }), nil, "a single unit has no stack line")
  C_Item = { GetItemLocation = function(guid) return { guid = guid } end, GetStackCount = function(loc) return loc.guid == "Item-1" and 14 or nil end }
  eq(T.StackOf({ guid = "Item-1" }), 14, "the stack under the cursor from the item GUID")
  eq(T.StackOf({}), nil, "no GUID, no stack"); C_Item = nil

  -- ## Cache key: items of one base id and level share an entry whatever the link's suffix
  IS.Invalidate()
  local l1, l2 = "|cff1eff00|Hitem:6::::::::60:::::-12|h[Coif of A]|h|r", "|cff1eff00|Hitem:6::::::::60:::::-34|h[Coif of B]|h|r"
  eq(rawequal(IS.Destroy({ itemID = 6, link = l1 }, NOW), IS.Destroy({ itemID = 6, link = l2 }, NOW)), true, "two links, one entry")
  local realInfo = GetItemInfo
  function GetItemInfo() return "Mail Coif", nil, 2, 31, nil, nil, nil, nil, "INVTYPE_HEAD", nil, nil, 4, 4 end
  eq(rawequal(IS.Destroy({ itemID = 6, link = l1 }, NOW), IS.Destroy({ itemID = 6, link = l2 }, NOW)), true, "same level again")
  local other = IS.Destroy({ itemID = 6, link = l1 }, NOW)
  GetItemInfo = realInfo
  eq(rawequal(other, IS.Destroy({ itemID = 6, link = l1 }, NOW)), false, "another level is another entry")

  -- ## The Forever client has C_Item.GetItemInfo and no global GetItemInfo: the table's materials, not Auctionator's price
  price[STRANGE], price[LASTRAL], price[SGLIM] = 100, 1000, 400
  fresh(); IS.Invalidate()
  local globalInfo, savedItem = GetItemInfo, C_Item
  GetItemInfo, C_Item = nil, { GetItemInfo = globalInfo }
  d = IS.Destroy(item, NOW)
  GetItemInfo, C_Item = globalInfo, savedItem
  eq(d and d.source, "estimate", "C_Item only: the table's estimate")
  eq(d and d.mats and #d.mats, 3, "C_Item only: the tooltip lists the three materials")

  -- ## Gear the client flags as not disenchantable (Data/NoDisenchant.lua): Greater Magic Wand has no disenchant value,
  -- not the table's and not Auctionator's, and no deal row
  local WAND = 11288
  local wandInfo = { name = "Greater Magic Wand", quality = 2, ilvl = 23, classID = 2, subclassID = 19, equipLoc = "INVTYPE_RANGEDRIGHT", vendor = 0 }
  eq(DD.Disenchantable(wandInfo, WAND), false, "the flagged wand is not disenchantable")
  eq(DD.Disenchantable(wandInfo, 6), true, "the same facts on an unflagged item are")
  local coifInfo = GetItemInfo
  function GetItemInfo() return "Greater Magic Wand", nil, 2, 23, nil, nil, nil, nil, "INVTYPE_RANGEDRIGHT", nil, nil, 2, 19 end
  IS.Invalidate()
  eq(IS.Destroy({ itemID = WAND }, NOW), nil, "the wand: no disenchant value, Auctionator's included")
  GetItemInfo = function() end
  IS.Invalidate()
  eq(IS.Destroy({ itemID = WAND }, NOW), nil, "the wand while the client has not loaded it: still none")
  GetItemInfo = coifInfo
  local wandRows = DD.Compute({ db = A.DB.Get(), now = NOW, ah = "faction", keys = { tostring(WAND) }, infoOf = function() return wandInfo end,
    priceOf = function(key, ah) if key == tostring(WAND) then return 1 end return DD.PriceAt(key, ah, A.DB.Get(), NOW, { kind = "item", itemID = tonumber(key) }) end,
    marketOf = function(id) return price[id] and { ok = true, sell = price[id], demand = math.huge, listed = 0, deposit = 0 } or nil end,
    ageOf = function() return 0 end })
  eq(#wandRows, 0, "the deals leave the wand out")

  -- ## Alt and Ctrl presses rebuild the tooltip only when a line uses that key
  local refreshed, savedTip = 0, GameTooltip
  GameTooltip = { IsShown = function() return true end, GetItem = function() return "x", "y" end,
    RefreshData = function() refreshed = refreshed + 1 end }
  local c = T.Config()
  for k in pairs(c.lines) do if c.lines[k] == "alt" or c.lines[k] == "ctrl" then c.lines[k] = "shift" end end
  T.OnModifier(nil, "LALT"); T.OnModifier(nil, "LCTRL")
  eq(refreshed, 0, "no line on Alt or Ctrl: no rebuild")
  T.OnModifier(nil, "LSHIFT"); eq(refreshed, 1, "Shift always rebuilds")
  c.lines.disenchant = "alt"
  T.OnModifier(nil, "RALT"); eq(refreshed, 2, "a line on Alt: Alt rebuilds")
  T.OnModifier(nil, "LCTRL"); eq(refreshed, 2, "Ctrl still skipped")
  c.lines.disenchant = "ctrl"
  T.OnModifier(nil, "LCTRL"); eq(refreshed, 3, "a line on Ctrl: Ctrl rebuilds")
  T.OnModifier(nil, "SOMETHING"); eq(refreshed, 3, "other keys never")
  GameTooltip = savedTip

  GetItemInfo, A.History.Current, A.Market.NameOf, Auctionator = saved.GetItemInfo, saved.Current, saved.NameOf, saved.Auctionator
  IS.Invalidate()
end
