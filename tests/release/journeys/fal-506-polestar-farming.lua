-- Guide me to a farming place with Polestar (FAL-506): a gather's loot window remembers the spot the player stood on for
-- its place, and a right-click on a place in Farming's Gathering view offers Guide me there, which sets Polestar's arrow
-- to the newest spot only when the player presses it. Each place keeps a few spots, and a place the player keeps
-- gathering in is not the one the saved data drops first. Polestar is mocked through the global its adapter
-- (Source/Integration/Polestar.lua) calls: Polestar.API.version and Polestar.Nav.API.Navigate.
local SPELL_HERB = 2366 -- Herb Gathering
local HERBS = { 13463, 13464, 13465, 13466 }
local ENTRY = "Guide me there (Polestar)"
local CALLER = "ForeverAuctionatorLedger"

local function plain(P, s) return P.Ids.plain(s or "") end

return {
  name = "fal-506-polestar-farming",
  title = "A player gathers herbs in a few places and right-clicks a place in Farming > Gathering to send Polestar's arrow to where they gathered, with a few spots kept per place",
  covers = { "fal-506-polestar-farming" },
  features = { "What gets counted" },
  boot = { pro = false, data = "empty", size = "1300x700" },
  run = function(P)
    local A, PG = P.A, P.PG
    local MAP = { id = 1448, pos = { 0.42, 0.65 } } -- what the client says about where the player stands
    local win = { items = {} }
    local count = 0

    P.game("the client reports the zone, the player's map position and the loot window", function()
      GetRealZoneText = function() return win.zone end
      GetSubZoneText = function() return win.sub end
      IsInInstance = function() return win.inst == true end
      C_Map = C_Map or {}
      C_Map.GetBestMapForUnit = function() return MAP.id end
      C_Map.GetPlayerMapPosition = function()
        local p = MAP.pos
        return p and { GetXY = function() return p[1], p[2] end } or nil
      end
      GetNumLootItems = function() return #win.items end
      GetLootSlotType = function() return 1 end
      GetLootSourceInfo = function() return win.guid, 1 end
      GetLootSlotLink = function(i) local id = win.items[i][1]; return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(id, C_Item.GetItemNameByID(id)) end
      GetLootSlotInfo = function(i) return nil, C_Item.GetItemNameByID(win.items[i][1]), win.items[i][2] end
    end)
    -- The player picks one herb node in zone/sub, standing at (x, y) of the map.
    local function gather(zone, sub, x, y, inst)
      count = count + 1
      win.zone, win.sub, win.inst = zone, sub or "", inst
      win.items = { { HERBS[count % #HERBS + 1], 2 } }
      win.guid = "GameObject-0-0-0-0-" .. (180000 + count) .. "-" .. count
      MAP.pos = x and { x, y } or nil
      P.event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", SPELL_HERB)
      P.event("LOOT_READY")
      for i = 1, #win.items do P.event("LOOT_SLOT_CLEARED", i) end
      P.event("LOOT_CLOSED")
      P.wait(30)
    end
    -- The player kills a creature in zone/sub, standing at (x, y), and takes its Linen Cloth.
    local function kill(zone, sub, x, y)
      count = count + 1
      win.zone, win.sub, win.inst = zone, sub or "", nil
      win.items = { { 2589, 3 } }
      win.guid = "Creature-0-0-0-0-" .. (190000 + count) .. "-" .. count
      MAP.pos = { x, y }
      P.event("LOOT_READY")
      for i = 1, #win.items do P.event("LOOT_SLOT_CLEARED", i) end
      P.event("LOOT_CLOSED")
      P.wait(30)
    end
    local function chatSince(mark)
      local out = {}
      for i = mark + 1, #PG.chat do out[#out + 1] = plain(P, tostring(PG.chat[i])) end
      return table.concat(out, "\n")
    end
    local function labels()
      local out = {}
      for _, e in ipairs(P.menu()) do out[#out + 1] = e.label end
      return table.concat(out, " | ")
    end
    local points = function(zone, sub) return P.db().placePoints and P.db().placePoints[zone] and P.db().placePoints[zone][sub or ""] end
    local function near(a, b) return math.abs(a - b) < 0.0006 end

    local sent, taken = {}, true
    local function polestar(version)
      P.game("Polestar loads with its arrow", function()
        Polestar = { API = { version = 1 }, Nav = { API = { version = version or 1, Navigate = function(...)
          sent[#sent + 1] = { ... }
          return taken
        end } } }
      end)
    end
    P.game("no Polestar is loaded", function() Polestar = nil end)

    P.step("the player gathers herbs in four places without Polestar")
    gather("Felwood", "Jadefire Glen", 0.42, 0.65)
    gather("Winterspring", "Everlook", 0.61, 0.38)
    gather("Azshara", "Bay of Storms", nil, nil) -- the client cannot say where the player stands
    gather("Silithus", "The Crystal Vale", 0.5, 0.5, true) -- inside an instance
    P.expect(points("Felwood", "Jadefire Glen") and #points("Felwood", "Jadefire Glen") == 1, "Felwood's gather is remembered once")
    P.expect(not points("Azshara", "Bay of Storms"), "a gather without a position stores nothing")
    P.expect(not points("Silithus", "The Crystal Vale"), "nothing is stored inside an instance")

    P.step("open Farming > Gathering: without Polestar a place's menu has no Guide me there")
    P.open("farming")
    local fp = P.view().pages.farming
    local function placeRow(name, sub)
      local hit
      fp.places.scrollBox:ForEachFrame(function(row)
        local d = row.data
        if d and d.place and row:IsVisible() and (d.sub == true) == (sub == true) then
          for _, c in ipairs(row.cells or {}) do
            if c.fs and plain(P, c.fs:GetText()):gsub("^%s+", "") == name then hit = row end
          end
        end
      end)
      return hit
    end
    local felwood = placeRow("Felwood")
    if not P.expect(felwood, "Felwood is listed among the places") then return end
    P.rightClick(felwood)
    local opened = P.menuOpen()
    P.expect(not opened or not labels():find("Guide me there", 1, true), "no Guide me there without Polestar", labels())
    P.escape()

    P.step("Polestar loads: Felwood offers Guide me there, and opening the menu sets nothing")
    polestar()
    felwood = placeRow("Felwood")
    P.rightClick(felwood)
    P.expect(labels():find(ENTRY, 1, true), "the menu offers " .. ENTRY, labels())
    P.eq(#sent, 0, "opening the menu sends Polestar nothing")
    P.look("a Farming place's menu with Guide me there", { PG.menu })
    P.pick(ENTRY)
    P.eq(#sent, 1, "pressing it sends Polestar one arrow")
    local call = sent[1] or {}
    P.eq(call[1], CALLER, "named for the add-on")
    P.eq(call[2], 1448, "on the map the player stood in")
    P.expect(near(call[3], 0.42) and near(call[4], 0.65), "on the spot the player gathered", tostring(call[3]) .. ", " .. tostring(call[4]))
    P.eq(call[5], "Felwood", "titled with the place")

    P.step("a place with no spot has no entry")
    local azshara = placeRow("Azshara")
    if P.expect(azshara, "Azshara is listed") then
      P.rightClick(azshara)
      P.expect(not P.menuOpen() or not labels():find("Guide me there", 1, true), "a place with no remembered spot offers no Guide me there", labels())
      P.escape()
    end

    P.step("the subzone row guides to its own spot")
    local arrow = felwood.cells[1]
    P.click(arrow.frame or arrow)
    local sub = placeRow("Jadefire Glen", true)
    if P.expect(sub, "the subzone row opens under Felwood") then
      sent = {}
      P.rightClick(sub)
      P.pick(ENTRY)
      P.eq(#sent, 1, "the subzone row sends one arrow")
      P.eq(sent[1] and sent[1][5], "Felwood \194\187 Jadefire Glen", "titled with the zone and subzone")
    end

    P.step("a gather in another spot of the place moves the arrow to the newest spot")
    gather("Felwood", "Jadefire Glen", 0.71, 0.22)
    sent = {}
    P.rightClick(placeRow("Felwood"))
    P.pick(ENTRY)
    call = sent[1] or {}
    P.expect(near(call[3] or 0, 0.71) and near(call[4] or 0, 0.22), "the arrow goes to the newest spot", tostring(call[3]) .. ", " .. tostring(call[4]))

    P.step("a place where the player killed a creature offers its spot too")
    kill("Duskwood", "Raven Hill", 0.33, 0.57)
    P.expect(points("Duskwood", "Raven Hill") and #points("Duskwood", "Raven Hill") == 1, "a creature's loot remembers the spot once")
    local duskwood = placeRow("Duskwood")
    if P.expect(duskwood, "Duskwood, where the player only killed, is listed among the places") then
      sent = {}
      P.rightClick(duskwood)
      P.expect(labels():find(ENTRY, 1, true), "the menu offers " .. ENTRY, labels())
      P.eq(#sent, 0, "opening the menu sends Polestar nothing")
      P.pick(ENTRY)
      P.eq(#sent, 1, "pressing it sends Polestar one arrow")
      call = sent[1] or {}
      P.eq(call[2], 1448, "on the map the player stood in")
      P.expect(near(call[3] or 0, 0.33) and near(call[4] or 0, 0.57), "on the spot the player killed at", tostring(call[3]) .. ", " .. tostring(call[4]))
      P.eq(call[5], "Duskwood", "titled with the place")
    end

    P.step("a place keeps only a few spots, the oldest going first, and a spot beside one it has is not stored again")
    local spots = points("Felwood", "Jadefire Glen")
    local n0 = #spots
    gather("Felwood", "Jadefire Glen", 0.711, 0.221) -- almost the same spot
    P.eq(#points("Felwood", "Jadefire Glen"), n0, "a gather beside a stored spot adds nothing")
    for _, xy in ipairs({ { 0.1, 0.1 }, { 0.2, 0.9 }, { 0.9, 0.9 }, { 0.15, 0.5 }, { 0.85, 0.15 } }) do
      gather("Felwood", "Jadefire Glen", xy[1], xy[2])
    end
    spots = points("Felwood", "Jadefire Glen")
    P.eq(#spots, A.PlacePoints.MAX_POINTS, "Felwood keeps only a few spots")
    local first
    for _, p in ipairs(spots) do if near(p[2], 0.42) and near(p[3], 0.65) then first = p end end
    P.eq(first, nil, "the first spot is the one that went")
    sent = {}
    P.rightClick(placeRow("Felwood"))
    P.pick(ENTRY)
    call = sent[1] or {}
    P.expect(near(call[3] or 0, 0.85) and near(call[4] or 0, 0.15), "the arrow goes to the last spot gathered", tostring(call[3]) .. ", " .. tostring(call[4]))

    P.step("an arrow Polestar refuses is said in chat; another Nav version offers nothing")
    taken = false
    local mark = #PG.chat
    P.rightClick(placeRow("Felwood"))
    P.pick(ENTRY)
    P.expect(chatSince(mark):find("can't guide you there: Polestar would not set its arrow", 1, true), "chat says Polestar would not set its arrow", chatSince(mark))
    taken = true
    polestar(2)
    P.rightClick(placeRow("Felwood"))
    P.expect(not P.menuOpen() or not labels():find("Guide me there", 1, true), "a Nav API of another version offers no Guide me there", labels())
    P.escape()

    P.step("the saved places are capped, and the one the player keeps gathering in is not dropped first")
    polestar()
    P.game("a long session left spots in 399 other places, all older than Felwood's", function()
      local db, all = P.db(), P.db().placePoints
      local old = time() - 86400 * 30
      for i = 1, A.PlacePoints.MAX_PLACES - 1 - select(1, A.PlacePoints.Count(db)) + 1 do
        all["Zone " .. i] = { [""] = { t = old + i, { 1, 0.5, 0.5 } } }
      end
      all["Felwood"]["Jadefire Glen"].t = old -- the oldest of all
    end)
    local places0 = A.PlacePoints.Count(P.db())
    P.expect(places0 >= A.PlacePoints.MAX_PLACES - 1, "the saved data is near its cap of places", places0)
    gather("Felwood", "Jadefire Glen", 0.85, 0.16) -- beside a spot Felwood has: no new spot, but the player is still there
    gather("Mulgore", "Red Cloud Mesa", 0.3, 0.3)
    gather("Tanaris", "Gadgetzan", 0.4, 0.4) -- a new place when the data is full
    P.expect(A.PlacePoints.Count(P.db()) <= A.PlacePoints.MAX_PLACES, "the saved places never pass the cap", A.PlacePoints.Count(P.db()))
    P.expect(points("Felwood", "Jadefire Glen"), "Felwood, gathered in last, is still stored")
    P.expect(points("Tanaris", "Gadgetzan"), "the newest place is stored")
    P.expect(not (P.db().placePoints["Zone 1"] and P.db().placePoints["Zone 1"][""]), "the place stored longest ago was dropped instead")
    sent = {}
    P.open("farming")
    P.rightClick(placeRow("Felwood"))
    P.pick(ENTRY)
    P.eq(#sent, 1, "Felwood still offers Guide me there")
  end,
}
