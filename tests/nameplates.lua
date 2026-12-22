-- Tests for mob worth on nameplates (UI/Nameplates.lua, FAL-495): the settings and their defaults, the text a mob gets,
-- and the text on the plates (NAME_PLATE_UNIT_ADDED / REMOVED, the settings, a new build of your mobs), with players,
-- secret names, forbidden plates and addon restrictions left alone. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local NP, F, U = A.Nameplates, A.Farming, A.Util

  -- ## The settings
  eq(NP.Enabled(nil), false, "no settings: off"); eq(NP.Enabled({}), false, "off by default")
  eq(NP.Enabled({ plateWorth = true }), true, "on")
  eq(NP.MinWorth({}), NP.MIN_WORTH, "the default minimum")
  eq(NP.MinWorth({ plateWorthMin = 10000 }), 10000, "a minimum from the list")
  eq(NP.MinWorth({ plateWorthMin = 1234 }), NP.MIN_WORTH, "an amount not in the list reads as the default")
  eq(NP.Place({}), "above", "above the plate by default")
  eq(NP.Place({ plateWorthAt = "left" }), "left", "a place from the list")
  eq(NP.Place({ plateWorthAt = "middle" }), "above", "an unknown place falls back")
  eq(NP.Size({}), NP.SIZE, "the default text size")
  eq(NP.Size({ plateWorthSize = 14 }), 14, "a size from the list")
  eq(NP.Size({ plateWorthSize = 99 }), NP.SIZE, "a size not in the list reads as the default")
  local x, y = NP.Nudge({})
  eq(x .. "," .. y, "0,0", "no nudge by default")
  x, y = NP.Nudge({ plateWorthX = -4, plateWorthY = 8 })
  eq(x .. "," .. y, "-4,8", "the nudges from the list")
  x, y = NP.Nudge({ plateWorthX = 3.5, plateWorthY = "up" })
  eq(x .. "," .. y, "0,0", "a nudge not in the list reads as none")

  -- ## The text: what a kill gave on average, "/kill", grey under Farming.FEW_KILLS kills
  local function worth(v) return U.CoinsUnit(v) .. "/kill" end
  local boar = { name = "Boar", kills = 25, perKill = 1234, few = false }
  eq(NP.Text(boar, {}), worth(1234), "a kill's worth, said to be a kill's")
  eq(NP.Text(boar, { plateWorthMin = 10000 }), nil, "under the minimum: none")
  eq(NP.Text({ kills = 25, perKill = 99.6 }, { plateWorthMin = 100 }), worth(100), "the worth is rounded before the minimum")
  eq(NP.Text({ kills = 3, perKill = 1234, few = true }, {}), "|c" .. U.COLORS.muted .. worth(1234) .. "|r", "few kills: grey")
  eq(NP.Text(nil, {}), nil, "no mob: none"); eq(NP.Text({ kills = 0, perKill = 0 }, {}), nil, "no kill: none")

  -- ## The plates
  local saved = { C_NamePlate = C_NamePlate, UnitName = UnitName, UnitIsPlayer = UnitIsPlayer, C_Timer = C_Timer,
    UnitPlayerControlled = UnitPlayerControlled, issecretvalue = issecretvalue, OwnMob = F.OwnMob,
    TooltipPricer = F.TooltipPricer }
  local calls = { points = 0, fonts = 0 }
  local function newPlate(unit, forbidden)
    local p = { made = 0, forbidden = forbidden, namePlateUnitToken = unit }
    function p:IsForbidden() return self.forbidden end
    function p:CreateFontString(_, layer, font)
      self.made = self.made + 1
      local fs = { layer = layer, font = font, size = 10, shown = true }
      function fs:GetFont() return "Fonts\\FRIZQT__.TTF", self.size, "" end
      function fs:SetFont(path, size, flags) calls.fonts = calls.fonts + 1; self.path, self.size, self.flags = path, size, flags end
      function fs:ClearAllPoints() self.point = nil end
      function fs:SetPoint(...) calls.points = calls.points + 1; self.point = { ... } end
      function fs:SetText(t) self.text = t end
      function fs:Show() self.shown = true end
      function fs:Hide() self.shown = false end
      return fs
    end
    return p
  end
  local plates = {}
  for i = 1, 5 do plates["nameplate" .. i] = newPlate("nameplate" .. i, i == 4) end
  plates.nameplate5.UnitFrame = {}
  local names = { nameplate1 = "Boar", nameplate2 = "Hero", nameplate3 = "SECRET", nameplate4 = "Boar", nameplate5 = "Boar" }
  local shown, reads = {}, 0 -- the plates the game shows (GetNamePlates leaves the forbidden ones out), unit reads
  C_NamePlate = {
    GetNamePlateForUnit = function(unit) reads = reads + 1; return plates[unit] end,
    GetNamePlates = function()
      local out = {}
      for i = 1, 5 do local p = plates["nameplate" .. i]; if shown[p] and not p.forbidden then out[#out + 1] = p end end
      return out
    end,
  }
  UnitName = function(u) reads = reads + 1; return names[u] end
  UnitIsPlayer = function(u) return names[u] == "Hero" end
  UnitPlayerControlled = function() return false end
  issecretvalue = function(v) return v == "SECRET" end
  F.OwnMob = function(_, name) if name == "Boar" then return boar end end
  fresh()
  local s = A.DB.Get().settings
  eq(NP.Enabled(s), false, "a new install: off by default (no setting, migration or first run turns it on)")
  local function text(unit) local fs = plates[unit].falWorth; return fs and fs.shown and fs.text or nil end
  local function add(unit) shown[plates[unit]] = true; A.Events.Dispatch("NAME_PLATE_UNIT_ADDED", unit) end
  local function remove(unit) shown[plates[unit]] = nil; A.Events.Dispatch("NAME_PLATE_UNIT_REMOVED", unit) end

  NP.Apply()
  eq(NP.Listening(), false, "off: the plate events are not registered")
  add("nameplate1"); remove("nameplate1"); add("nameplate1")
  eq(reads, 0, "off: no handler runs, no plate or unit is read")
  eq(plates.nameplate1.made, 0, "off: nothing is made on the plate")
  s.plateWorth = true; NP.Apply()
  eq(NP.Listening(), true, "on: the plate events are registered")
  eq(text("nameplate1"), worth(1234), "turned on: a plate already shown gets its mob's worth")
  local fs = plates.nameplate1.falWorth
  eq(table.concat({ fs.point[1], tostring(fs.point[2] == plates.nameplate1), fs.point[3], fs.point[4], fs.point[5] }, ","),
    "BOTTOM,true,TOP,0,0", "above the plate by default")
  eq(fs.size, NP.SIZE, "the default size"); eq(fs.flags, "OUTLINE", "outlined, to read over the world")
  add("nameplate2"); add("nameplate3"); add("nameplate4")
  eq(text("nameplate2"), nil, "a player gets none, even with a mob's name")
  eq(text("nameplate3"), nil, "a secret name is never read")
  eq(plates.nameplate3.made, 0, "nor is anything made on its plate")
  eq(plates.nameplate4.made, 0, "a forbidden plate is not touched")
  add("nameplate5")
  eq(plates.nameplate5.falWorth.point[2], plates.nameplate5.UnitFrame, "placed by the plate's unit frame when it has one")
  local p0, f0 = calls.points, calls.fonts
  NP.Apply()
  eq(calls.points .. "," .. calls.fonts, p0 .. "," .. f0, "a redraw with nothing changed neither moves nor resizes a text")

  s.plateWorthAt, s.plateWorthSize, s.plateWorthX, s.plateWorthY = "right", 14, 4, -2
  NP.Apply()
  eq(table.concat({ fs.point[1], fs.point[3], fs.point[4], fs.point[5] }, ","), "LEFT,RIGHT,4,-2", "right of the plate, nudged")
  eq(fs.size, 14, "the picked size")
  s.plateWorthMin = 10000; NP.Apply()
  eq(text("nameplate1"), nil, "a mob worth less than the minimum loses its text")
  s.plateWorthMin = nil; NP.Apply()

  remove("nameplate1")
  eq(fs.shown, false, "a plate that goes away hides its text (the game gives the plate to another unit)")
  names.nameplate1 = "Wolf"; add("nameplate1")
  eq(text("nameplate1"), nil, "a mob you never looted gets none")
  names.nameplate1 = "Boar"; remove("nameplate1"); add("nameplate1")
  eq(text("nameplate1"), worth(1234), "the plate back on a looted mob shows it again")
  eq(plates.nameplate1.made, 1, "one text per plate, reused")

  -- an addon restriction (Midnight: combat in an instance) hides every text, reads nothing, and redraws at its end
  C_Timer = nil -- the restriction's end reconciles the gold at once (an earlier test's timer would run it in a loop)
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
  eq(text("nameplate1"), nil, "restricted: the text hides")
  reads = 0
  remove("nameplate5"); add("nameplate5")
  eq(reads, 0, "restricted: no unit is read")
  eq(text("nameplate5"), nil, "restricted: a new plate gets none")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
  eq(text("nameplate1") ~= nil and text("nameplate5") ~= nil, true, "the restriction over: the plates show it again")

  -- the first build of your mobs comes a frame after the first plate asks: the plates shown then get their text
  local later = {}
  C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
  F.OwnMob = saved.OwnMob
  F.TooltipPricer = function() return function() return 500 end end
  fresh()
  s = A.DB.Get().settings
  s.plateWorth = true
  local db = A.DB.Get()
  for i = 1, 3 do
    db.loot[#db.loot + 1] = { t = NOW - 100 + i, char = "Hero-Realm", itemID = 2589, qty = 1, source = "mob", sourceName = "Boar",
      guid = "Creature-b" .. i }
  end
  remove("nameplate1"); add("nameplate1")
  eq(text("nameplate1"), nil, "no build yet: no text")
  for _, fn in ipairs(later) do fn() end
  later = {}
  eq(text("nameplate1"), "|c" .. U.COLORS.muted .. worth(500) .. "|r", "the build in: the plate shows the mob's worth")
  -- new loot: a hover asks for a new build OWN_TTL after it, the plates only once the build is OWN_MAX_AGE old
  local builds = 0
  local offBuilt = F.OnOwnBuilt(function() builds = builds + 1 end)
  local function flush() local fns = later; later = {}; for _, fn in ipairs(fns) do fn() end end
  A.Data.Changed(); flush()
  local t = time() + F.OWN_TTL + 5
  F.OwnMob(db, "Boar", t, NP.PLATE_TTL); flush()
  eq(builds, 0, "the plates do not rebuild the loot history after each loot")
  F.OwnMob(db, "Boar", t); flush()
  eq(builds, 1, "a hover does")
  offBuilt()

  s.plateWorth = nil; NP.Apply()
  eq(text("nameplate1"), nil, "turned off: every text hides")
  eq(NP.Listening(), false, "turned off: the plate events are unregistered again")
  reads = 0
  remove("nameplate1"); add("nameplate1")
  eq(reads .. "," .. tostring(text("nameplate1")), "0,nil", "turned off: no handler runs")
  C_NamePlate, UnitName, UnitIsPlayer, C_Timer = saved.C_NamePlate, saved.UnitName, saved.UnitIsPlayer, saved.C_Timer
  UnitPlayerControlled, issecretvalue, F.OwnMob, F.TooltipPricer = saved.UnitPlayerControlled, saved.issecretvalue, saved.OwnMob,
    saved.TooltipPricer
  fresh()
end
