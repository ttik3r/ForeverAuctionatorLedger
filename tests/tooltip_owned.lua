-- AGB-583: the Owned tooltip block. A grey "Owned" header with the total on the right, then a row for each character that holds the
-- item (class icon, name in its class colour, a small icon and count for each place with units: bags, bank, mail, on the AH, in
-- that order; the character's total on the right), at most four characters then "+N more" with the rest's units.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local T, I, IS = A.Tooltip, A.Inventory, A.ItemStats
  local ID = 7455
  local saved = { colors = rawget(_G, "RAID_CLASS_COLORS"), coords = rawget(_G, "CLASS_ICON_TCOORDS"), pk = A.History and A.History.PriceKey }
  rawset(_G, "RAID_CLASS_COLORS", { DRUID = { r = 1, g = 0.49, b = 0.04, colorStr = "ffff7d0a" }, MAGE = { r = 0.25, g = 0.78, b = 0.92, colorStr = "ff3fc7eb" } })
  rawset(_G, "CLASS_ICON_TCOORDS", { DRUID = { 0.75, 0.98, 0.25, 0.5 }, MAGE = { 0.25, 0.5, 0, 0.25 } })

  -- a row as the player reads it: each icon as a word in brackets, colours dropped
  local ICONS = { Bag_10_Blue = "[bags]", Box_02 = "[bank]", Letter_15 = "[mail]", Auctioneer = "[ah]", Classes = "[class]" }
  local function plain(s)
    s = s:gsub("|T(.-)|t", function(spec)
      for key, word in pairs(ICONS) do if spec:find(key, 1, true) then return word end end
      return "[?]"
    end)
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  end
  local function plainRows(rows)
    local out = {}
    for _, r in ipairs(rows or {}) do out[#out + 1] = (plain(r.text) .. " | " .. plain(r.right)) end
    return out
  end
  local function e(char, bags, bank, mail, ah) return { char = char, bags = bags, bank = bank, mail = mail, ah = ah, total = bags + bank + mail + ah } end
  local function owned(...)
    local o = { total = 0, chars = { ... } }
    for _, c in ipairs(o.chars) do o.total = o.total + c.total end
    return o
  end
  local ALL = { "Aldric-R", "Brynna-R", "Cassiel-R", "Dunmar-R", "Elowen-R", "Fenwick-R", "Gwyn-R" }

  -- ## nobody owns it: no block
  eq(T.OwnedRows(nil, ALL), nil, "no holdings: no block")
  eq(T.OwnedRows({ total = 0, chars = {} }, ALL), nil, "a total of 0: no block")

  -- ## one row per character, the places in a fixed order, a place with none has no icon
  local rows = T.OwnedRows(owned(e("Aldric-R", 4, 2, 1, 3), e("Brynna-R", 0, 11, 0, 6)), ALL)
  eq(table.concat(plainRows(rows), "\n"), "Owned | 27\n    Aldric [bags]4 [bank]2 [mail]1 [ah]3 | 10\n    Brynna [bank]11 [ah]6 | 17",
    "the header's total, a row for each character, the places in the order bags, bank, mail, AH")
  eq(rows[1].text, "|cff9d9d9dOwned|r", "the header is a grey label")
  eq(rows[1].right, "27", "the total is on the right of the header")
  eq(rows[2].text:find("^    "), 1, "a character's row is indented like the Disenchant rows")

  -- ## zeros are hidden: a character with nothing has no row
  rows = T.OwnedRows(owned(e("Aldric-R", 3, 0, 0, 0), e("Brynna-R", 0, 0, 0, 0), e("Cassiel-R", 0, 0, 2, 0)), ALL)
  eq(table.concat(plainRows(rows), "\n"), "Owned | 5\n    Aldric [bags]3 | 3\n    Cassiel [mail]2 | 2", "a character with 0 has no row, a place with 0 no icon")

  -- ## class icon and colour: from db.classes, the client's colours and icon coordinates; plain white without a class
  fresh()
  local db = A.DB.Get()
  db.classes = { ["Aldric-R"] = "DRUID", ["Brynna-R"] = "MAGE" }
  rows = T.OwnedRows(owned(e("Aldric-R", 1, 0, 0, 0), e("Brynna-R", 1, 0, 0, 0), e("Cassiel-R", 1, 0, 0, 0)), ALL)
  eq(rows[2].text:find("|cffff7d0aAldric|r", 1, true) ~= nil, true, "a druid's name is in the druid colour")
  eq(rows[3].text:find("|cff3fc7ebBrynna|r", 1, true) ~= nil, true, "a mage's name is in the mage colour")
  eq(rows[4].text:find("|cffffffffCassiel|r", 1, true) ~= nil, true, "a name without a recorded class is white")
  eq(plain(rows[2].text):find("^    %[class%] Aldric") ~= nil, true, "the class icon comes first")
  eq(rows[2].text:find("UI-CharacterCreate-Classes:0:0:0:0:256:256:192:251:64:128|t", 1, true) ~= nil, true, "the icon is the druid's tile of the class atlas")
  eq(plain(rows[4].text):find("^    Cassiel"), 1, "no class: no class icon")
  rawset(_G, "CLASS_ICON_TCOORDS", nil)
  eq(plain(T.OwnedRows(owned(e("Aldric-R", 1, 0, 0, 0)), ALL)[2].text):find("^    Aldric"), 1, "a client without icon coordinates: no class icon")
  rawset(_G, "CLASS_ICON_TCOORDS", { DRUID = { 0.75, 0.98, 0.25, 0.5 }, MAGE = { 0.25, 0.5, 0, 0.25 } })

  -- ## at most four characters, then "+N more" with the rest's units
  local many = { e("A1-R", 5, 0, 0, 0), e("A2-R", 4, 0, 0, 0), e("A3-R", 3, 0, 0, 0), e("A4-R", 2, 0, 0, 0), e("A5-R", 0, 2, 0, 0), e("A6-R", 0, 0, 0, 1) }
  rows = T.OwnedRows(owned(unpack(many)), ALL)
  eq(#rows, 6, "the header, four characters and a +N more row")
  eq(plain(rows[5].text) .. " | " .. plain(rows[5].right), "    A4 [bags]2 | 2", "the fourth character is the last one named")
  eq(plain(rows[6].text) .. " | " .. plain(rows[6].right), "    +2 more | 3", "the rest: how many characters, and their units on the right")
  eq(rows[6].text:find("|cff9d9d9d", 1, true) ~= nil and rows[6].right:find("|cff9d9d9d", 1, true) ~= nil, true, "the +N more row is dim")
  eq(rows[1].right, "17", "the header counts every character, shown or not")
  eq(#T.OwnedRows(owned(unpack(many, 1, 4)), ALL), 5, "exactly four characters: no +N more row")
  rows = T.OwnedRows(owned(e("A1-R", 1, 0, 0, 0), e("A2-R", 1, 0, 0, 0), e("A3-R", 1, 0, 0, 0), e("A4-R", 1, 0, 0, 0), e("A5-R", 0, 0, 0, 0),
    e("A6-R", 0, 0, 0, 0), e("A7-R", 0, 0, 0, 2)), ALL)
  eq(plain(rows[6].text) .. " | " .. plain(rows[6].right), "    +1 more | 2", "characters with nothing are not counted in +N more")

  -- ## from the real holdings: the current character first, then the most units; ignored characters and zeros left out
  fresh()
  db = A.DB.Get()
  db.inv = {
    ["Aldric-R"] = { bags = { [ID] = 2 }, bank = {}, mail = {}, t = {} },
    ["Brynna-R"] = { bags = { [ID] = 1 }, bank = { [ID] = 9 }, mail = { [ID] = 3 }, t = {} },
    ["Cassiel-R"] = { bags = {}, bank = { [ID] = 5 }, mail = {}, t = {} },
    ["Dunmar-R"] = { bags = { [999] = 4 }, bank = {}, mail = {}, t = {} },
  }
  db.postings[1] = { id = 1, itemID = ID, itemName = "Mail Coif", t = NOW - 3600, duration = 3, qty = 6, remaining = 6, state = "open", char = "Cassiel-R" }
  A.Data.Changed(); IS.Invalidate()
  local o, chars = IS.Owned(db, ID, NOW)
  rows = T.OwnedRows(o, chars)
  local got = {}
  for _, r in ipairs(plainRows(rows)) do got[#got + 1] = r end
  local cur = A.Util.Char()
  eq(#rows, 4, "three characters hold it: the header and three rows (Dunmar holds another item)")
  eq(got[2], "    Brynna [bags]1 [bank]9 [mail]3 | 13", "the most units first when no character here holds it: " .. got[2])
  eq(got[3], "    Cassiel [bank]5 [ah]6 | 11", "the AH units are the open postings'")
  eq(got[4], "    Aldric [bags]2 | 2", "then the fewest")
  local first = I.Owned(db, ID, NOW, "Aldric-R")
  eq(plainRows(T.OwnedRows(first, chars))[2], "    Aldric [bags]2 | 2", "the current character comes first, with fewer units than the others")
  eq(cur ~= "Aldric-R", true, "(the test's current character is none of the holders)")
  A.Query.SetIgnored(db.settings, "Brynna-R", true)
  A.Data.Changed(); IS.Invalidate()
  o, chars = IS.Owned(db, ID, NOW)
  eq(#T.OwnedRows(o, chars), 3, "an ignored character has no row")
  eq(T.OwnedRows(o, chars)[1].right, "13", "and its units are not in the total")
  A.Query.SetIgnored(db.settings, "Brynna-R", false)

  -- ## a random-suffix version: only that version's units
  local GR = "gr:" .. ID .. ":4"
  A.History = A.History or {}
  A.History.PriceKey = function(id, vk) return vk end
  db.postings[1] = nil
  db.inv["Aldric-R"].versions = { bags = { [ID] = { [GR] = 1 } } }
  A.Data.Changed(); IS.Invalidate()
  o, chars = IS.Owned(db, ID, NOW, GR)
  eq(table.concat(plainRows(T.OwnedRows(o, chars)), "\n"), "Owned | 1\n    Aldric [bags]1 | 1", "the version's own units only")
  o, chars = IS.Owned(db, ID, NOW)
  eq(T.OwnedRows(o, chars)[1].right, "19", "the plain item: the units without a version")
  A.History.PriceKey = saved.pk

  -- ## the line: Off by default, Alt in Trader and Full, its rows are the block's own; a player who sets it On sees them
  eq(T.Defaults().lines.owned, "off", "Owned is off by default")
  eq(T.PRESETS.minimal.lines.owned, "off", "Minimal: off")
  eq(T.PRESETS.trader.lines.owned, "alt", "Trader: Alt")
  eq(T.PRESETS.full.lines.owned, "alt", "Full: Alt")
  local S, Mk = T.Sample(NOW)
  local cfg = T.Defaults()
  local function ownedLines(mods)
    local n = 0
    for _, l in ipairs(T.BuildLines(S, Mk, cfg, mods, NOW)) do if l.key == "owned" then n = n + 1 end end
    return n
  end
  eq(ownedLines({ alt = true }), 0, "off: no rows even with Alt")
  cfg.lines.owned = "alt"
  eq(ownedLines({}), 0, "Alt mode: no rows without Alt"); eq(ownedLines({ alt = true }), 3, "Alt mode: the header and a row for each of the two characters")
  cfg.lines.owned = "always"
  eq(ownedLines({}), 3, "On: shown without a key")
  S.owned = nil
  eq(ownedLines({}), 0, "nobody owns it: no rows")

  rawset(_G, "RAID_CLASS_COLORS", saved.colors); rawset(_G, "CLASS_ICON_TCOORDS", saved.coords)
  IS.Invalidate()
end
