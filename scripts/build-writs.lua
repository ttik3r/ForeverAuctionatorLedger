-- Builds ForeverAuctionatorLedger/Source/Data/Writs.lua (AHL-219): every Craftsman's Writ on WoW: Forever, the item it
-- asks for and the profession that makes it, from the client's DB2 tables as Wago exports them.
--
-- Usage (repo root):  lua5.1 scripts/build-writs.lua [--csv DIR] [--out FILE]
--   --csv DIR   read ItemSparse.csv, SpellEffect.csv, SkillLineAbility.csv and SkillLine.csv from DIR instead of
--               downloading them (the tests run it on a small fixture set).
--   --out FILE  where to write (default ForeverAuctionatorLedger/Source/Data/Writs.lua).
-- Without --csv the four tables are downloaded with curl into $TMPDIR/fal-wago-<build>/ (never into the repo: the CSVs
-- are not committed) from https://wago.tools/db2/<Table>/csv?build=<BUILD>.
--
-- Pinned build: 1.60.1.71542, product wowf (WoW: Forever), build config 8974db196b2e67b4609f41ce1a88f552, listed by
-- https://wago.tools/api/builds on 2026-12-22. Change BUILD and BUILD_CONFIG together, run it, review the diff.
--
-- Rules:
--   * A writ is an item named "Craftsman's Writ: <item>" (the colon form; the old Argent Dawn "Craftsman's Writ - X"
--     items are not WoW: Forever writs). Its StartQuestID is the quest it starts.
--   * The requested item is the item of that name a profession recipe creates (SpellEffect 24 "create item" on a spell
--     of SkillLineAbility in one of PROFESSIONS). Names are compared case-blind without punctuation; ALIAS holds the
--     writs whose text spells the item differently from the item itself.
--   * band: writ item ids run through the professions in PROFESSIONS order three times; each pass is one band (1, 2,
--     3), taken as the Journeyman, Expert and Artisan writs (Ledger/Favor.lua WRIT_REP, estimated). An item two
--     professions make takes the profession of the writ before it.
-- Any writ it cannot match stops the build with the list (exit 1): fix ALIAS, never hand-edit the output.

local BUILD = "1.60.1.71542"
local BUILD_CONFIG = "8974db196b2e67b4609f41ce1a88f552"
local TABLES = { "ItemSparse", "SpellEffect", "SkillLineAbility", "SkillLine" }
local PROFESSIONS = { "Alchemy", "Blacksmithing", "Engineering", "Leatherworking", "Tailoring" }
local ALIAS = { -- writ text -> the item's own name
  ["Elixir of Ogre's Strength"] = "Elixir of Ogre Strength",
  ["Gyromatic Micro-Adjuster"] = "Gyromatic Micro-Adjustor",
}
local PREFIX = "Craftsman's Writ: "

local csvDir, out = nil, "ForeverAuctionatorLedger/Source/Data/Writs.lua"
local i = 1
while arg[i] do
  if arg[i] == "--csv" then csvDir = arg[i + 1]; i = i + 2
  elseif arg[i] == "--out" then out = arg[i + 1]; i = i + 2
  else io.stderr:write("unknown argument " .. tostring(arg[i]) .. "\n"); os.exit(2) end
end

local function fail(msg) io.stderr:write("build-writs: " .. msg .. "\n"); os.exit(1) end

if not csvDir then
  csvDir = (os.getenv("TMPDIR") or "/tmp"):gsub("/$", "") .. "/fal-wago-" .. BUILD
  os.execute("mkdir -p '" .. csvDir .. "'")
  for _, t in ipairs(TABLES) do
    local path = csvDir .. "/" .. t .. ".csv"
    local f = io.open(path)
    if f then f:close() else
      local url = "https://wago.tools/db2/" .. t .. "/csv?build=" .. BUILD
      io.stderr:write("downloading " .. url .. "\n")
      if os.execute("curl -fsS -m 600 -o '" .. path .. ".part' '" .. url .. "' && mv '" .. path .. ".part' '" .. path .. "'") ~= 0 then
        fail("download failed: " .. url)
      end
    end
  end
end

-- CSV rows as tables keyed by the header's column names. Quoted fields may hold commas, quotes ("") and newlines.
local function readCSV(name, want)
  local f = io.open(csvDir .. "/" .. name .. ".csv", "rb")
  if not f then fail("missing " .. csvDir .. "/" .. name .. ".csv") end
  local text = f:read("*a")
  f:close()
  local rows, header, pos, len = {}, nil, 1, #text
  while pos <= len do
    local fields = {}
    while true do
      local field
      if text:sub(pos, pos) == '"' then
        local buf, p = {}, pos + 1
        while true do
          local q = text:find('"', p, true)
          if not q then fail(name .. ": unterminated quote") end
          buf[#buf + 1] = text:sub(p, q - 1)
          if text:sub(q + 1, q + 1) == '"' then buf[#buf + 1] = '"'; p = q + 2 else pos = q + 1; break end
        end
        field = table.concat(buf)
      else
        local e = text:find("[,\r\n]", pos) or len + 1
        field = text:sub(pos, e - 1)
        pos = e
      end
      fields[#fields + 1] = field
      local c = text:sub(pos, pos)
      if c == "," then pos = pos + 1
      else
        if c == "\r" then pos = pos + 1 end
        if text:sub(pos, pos) == "\n" then pos = pos + 1 end
        break
      end
    end
    if not header then
      header = {}
      for k, v in ipairs(fields) do header[v] = k end
      for _, col in ipairs(want) do if not header[col] then fail(name .. ": no column " .. col) end end
    elseif #fields > 1 then
      local r = {}
      for _, col in ipairs(want) do r[col] = fields[header[col]] end
      rows[#rows + 1] = r
    end
  end
  return rows
end

local function norm(s) return (s:lower():gsub("[^%w]", "")) end

local profIndex, skillProf = {}, {}
for k, p in ipairs(PROFESSIONS) do profIndex[p] = k end
for _, r in ipairs(readCSV("SkillLine", { "ID", "DisplayName_lang" })) do
  if profIndex[r.DisplayName_lang] then skillProf[tonumber(r.ID)] = r.DisplayName_lang end
end
local spellProfs = {} -- [spellID] = { profession = true }
for _, r in ipairs(readCSV("SkillLineAbility", { "SkillLine", "Spell" })) do
  local p = skillProf[tonumber(r.SkillLine)]
  if p then
    local s = tonumber(r.Spell)
    spellProfs[s] = spellProfs[s] or {}
    spellProfs[s][p] = true
  end
end
local itemProfs = {} -- [itemID] = { profession = true }: a profession recipe creates it
for _, r in ipairs(readCSV("SpellEffect", { "Effect", "EffectItemType", "SpellID" })) do
  local item = tonumber(r.EffectItemType)
  local ps = r.Effect == "24" and item and item > 0 and spellProfs[tonumber(r.SpellID)]
  if ps then
    itemProfs[item] = itemProfs[item] or {}
    for p in pairs(ps) do itemProfs[item][p] = true end
  end
end

local writs, byName = {}, {} -- byName[norm(name)] = { itemID, ... } of crafted items
for _, r in ipairs(readCSV("ItemSparse", { "ID", "Display_lang", "StartQuestID" })) do
  local id = tonumber(r.ID)
  local name = r.Display_lang
  if name:sub(1, #PREFIX) == PREFIX then
    writs[#writs + 1] = { id = id, quest = tonumber(r.StartQuestID), want = name:sub(#PREFIX + 1) }
  end
  if itemProfs[id] then
    local k = norm(name)
    byName[k] = byName[k] or {}
    table.insert(byName[k], { id = id, name = name })
  end
end
table.sort(writs, function(a, b) return a.id < b.id end)

local missing, band, lastIdx, lastProf = {}, 1, nil, nil
for _, w in ipairs(writs) do
  local cands = byName[norm(ALIAS[w.want] or w.want)]
  if not cands or not w.quest or w.quest == 0 then
    missing[#missing + 1] = string.format("%d %s%s", w.id, w.want, (w.quest or 0) == 0 and " (no quest)" or "")
  else
    table.sort(cands, function(a, b) return a.id < b.id end)
    local item = cands[1]
    local profs = {}
    for p in pairs(itemProfs[item.id]) do profs[#profs + 1] = p end
    table.sort(profs, function(a, b) return profIndex[a] < profIndex[b] end)
    local prof = profs[1]
    if lastProf and itemProfs[item.id][lastProf] then prof = lastProf end
    local idx = profIndex[prof]
    if lastIdx and idx < lastIdx then band = band + 1 end
    lastIdx, lastProf = idx, prof
    w.item, w.name, w.prof, w.band = item.id, item.name, prof, band
  end
end
if #missing > 0 then fail("unmatched writs:\n  " .. table.concat(missing, "\n  ")) end
if #writs == 0 then fail("no writs found") end

local lines = {
  "-- Craftsman's Writs on WoW: Forever, the item each asks for and the profession that makes it (AHL-219).",
  "-- GENERATED by scripts/build-writs.lua: do not edit; change the script and run it again.",
  "-- Source: Wago DB2 exports of build " .. BUILD .. " (product wowf, build config " .. BUILD_CONFIG .. "),",
  "-- https://wago.tools/db2/<Table>/csv?build=" .. BUILD .. " for " .. table.concat(TABLES, ", ") .. ".",
  "-- [writ item id] = { quest (the quest it starts), item (the item to deliver), name (its English name, the",
  "-- shopping-list fallback), prof, band (1-3, the writ's pass through the professions; reputation per band is",
  "-- estimated, see Ledger/Favor.lua WRIT_REP) }. How many to deliver is read from the quest log (Recorder/Favor.lua).",
  "local A = FAL",
  "A.WritData = {",
  string.format("  BUILD = %q,", BUILD),
  "  LIST = {",
}
for _, w in ipairs(writs) do
  lines[#lines + 1] = string.format("    [%d] = { quest = %d, item = %d, name = %q, prof = %q, band = %d },",
    w.id, w.quest, w.item, w.name, w.prof, w.band)
end
lines[#lines + 1] = "  },"
lines[#lines + 1] = "}"
local f = io.open(out, "wb")
if not f then fail("cannot write " .. out) end
f:write(table.concat(lines, "\n") .. "\n")
f:close()
local per = {}
for _, w in ipairs(writs) do per[w.band] = (per[w.band] or 0) + 1 end
print(string.format("build-writs: %d writs in %d bands (%s) -> %s", #writs, band,
  table.concat(per, "/"), out))
