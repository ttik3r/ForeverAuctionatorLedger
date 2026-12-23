-- A waypoint to the trainer from a Level up train pin (FAL-619). Aldric (Alliance) stands in Stormwind with his Tailoring
-- at its Apprentice cap, 70/75, and plans to 160: the skill bar pins 75 (Journeyman). The pin's tooltip names the nearest
-- Alliance trainer that teaches Journeyman Tailoring; a click sets Polestar's arrow on it, and without Polestar the
-- game's map pin. Chat says which, with the trainer's name.
local LINEN, BOLT = 2589, 2996
local VEST = 2385 -- Brown Linen Vest, a real Tailoring spell

local function visible(f) return f and f:IsVisible() end

return {
  name = "fal-619-train-waypoint",
  title = "A player clicks a Level up train pin and gets a waypoint to the nearest trainer of that rank",
  covers = { "fal-619-train-waypoint" },
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local me = A.Util.Char()
    local LU = A.LevelUp
    local chat = P.PG.chat
    local sent, pinned, saved = nil, nil, {}

    P.game("Aldric (Alliance) stands in Stormwind; his Tailoring is at 70/75 and knows Brown Linen Vest", function()
      A.Market.FairPrice = function(id) return id == LINEN and 5 or 20 end
      A.History.HomePrice = function(id) return id == LINEN and 5 or 20 end
      for id, rec in pairs(db.recipes) do if rec.p == "Tailoring" then db.recipes[id] = nil end end
      db.levelUpPlans = {}
      A.UI.Settings().levelUpWaysOff, A.UI.Settings().levelUpMine = nil, nil
      db.recipes[VEST] = { n = "Brown Linen Vest", o = 2568, q = 1, r = { { BOLT, 1 }, { LINEN, 1 } }, p = "Tailoring", kb = { [me] = true } }
      LU.RecordSkill(db, me, "Tailoring", 70, 75)
      LU.MarkScanned(db, me, "Tailoring")
      for _, n in ipairs({ "UnitPosition", "UnitFactionGroup", "Polestar", "C_Map", "UiMapPoint", "C_SuperTrack" }) do saved[n] = _G[n] end
      UnitPosition = function() return -8950, 800, 0, 0 end
      UnitFactionGroup = function() return "Alliance" end
      A.Data.Changed()
    end)

    P.step("Level up: Aldric's Tailoring to 160 pins Journeyman at 75")
    P.open("levelup")
    local lp = P.view().pages.levelup
    local row
    for _, r in ipairs(lp.railRows.items) do
      if visible(r) and r.sel and r.sel.char == me and r.sel.key == "Tailoring" then row = r end
    end
    if not P.expect(row, "the rail lists Aldric's Tailoring") then return end
    P.click(row)
    P.type(lp.targetBox.edit, "160", { enter = true })
    local pin = lp.trainPins.items[1]
    if not P.expect(visible(pin) and pin.skill == 75, "the skill bar pins 75") then return end
    local trainer = A.Trainers.Find("Tailoring", 75)
    if not P.expect(trainer and trainer[3] ~= "H" and trainer[4] >= 2 and trainer[8] == 1453,
      "a Stormwind trainer of Journeyman Tailoring is the nearest") then return end

    P.step("the pin's tooltip names the nearest trainer and offers the waypoint")
    local tip = P.hover(pin)
    P.expect(tip and tip:find("Nearest trainer", 1, true) and tip:find(trainer[2], 1, true), "the tooltip names the trainer", tip)
    P.expect(tip and tip:find("Click to set a waypoint there.", 1, true), "the tooltip says a click sets a waypoint", tip)
    P.unhover()

    P.step("with Polestar loaded, a click sets its arrow on the trainer")
    P.game("Polestar is loaded with its Nav API", function()
      Polestar = { API = { version = 1 }, Nav = { API = { version = 1, Navigate = function(...) sent = { ... }; return true end } } }
    end)
    local from = #chat
    P.click(pin)
    P.expect(sent and sent[2] == trainer[8] and sent[3] == trainer[9] and sent[4] == trainer[10] and sent[5] == trainer[2],
      "Polestar's arrow points at the trainer's map spot")
    local out = P.Ids.plain(table.concat(chat, "\n", from + 1))
    P.expect(out:find("Waypoint: Polestar's arrow to " .. trainer[2], 1, true), "chat says where the arrow points", out)

    P.step("without Polestar, a click sets the game's map pin on the trainer")
    P.game("Polestar unloads; the client has map pins", function()
      Polestar = nil
      UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { uiMapID = m, x = x, y = y } end }
      C_Map = setmetatable({ SetUserWaypoint = function(p) pinned = p end, CanSetUserWaypointOnMap = function() return true end },
        { __index = saved.C_Map })
      C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
    end)
    from = #chat
    P.click(pin)
    P.expect(pinned and pinned.uiMapID == trainer[8] and pinned.x == trainer[9] and pinned.y == trainer[10],
      "the map pin sits on the trainer's spot")
    out = P.Ids.plain(table.concat(chat, "\n", from + 1))
    P.expect(out:find("Waypoint: map pin on " .. trainer[2], 1, true), "chat names the trainer", out)
    P.look("Level up train pin waypoint")

    P.game("Aldric's client is back to normal", function()
      for n in pairs(saved) do _G[n] = saved[n] end
    end)
  end,
}
