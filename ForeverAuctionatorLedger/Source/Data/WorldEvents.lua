-- Events on WoW: Forever (FAL-244): the Darkmoon Faire and the raid launch. Built by hand; Ledger/WorldEvents.lua turns
-- the rule and the dates into windows and markers. Sources:
--   https://www.wowhead.com/forever/guide/darkmoon-faire-event-overview-guide (checked 2026-12-08)
--   https://www.method.gg/wow-forever/the-darkmoon-faire-in-wow-forever-when-where-and-all-items (checked 2026-12-08)
--   https://wowfdb.com/events/darkmoon-faire/turn-ins/ (checked 2026-12-08)
--   https://timesaver.gg/tools/wow-forever/darkmoon-faire (checked 2026-12-08)
--   https://halfbakedwarcraft.com/news/wow-forever-darkmoon-faire-ticket-cost/ (checked 2026-12-08)
--   https://news.blizzard.com/en-us/article/24303009/ and https://news.blizzard.com/en-us/article/24320506/ (raids, checked 2026-12-08)
--   https://timesaver.gg/blog/wow-forever-raid-stockpile (checked 2026-12-08)
--   item ids and names: Wago ItemSparse of build 1.60.1.71309 (https://wago.tools/db2/ItemSparse/csv?build=1.60.1.71309), checked 2026-12-08.
-- FAIRE: Blizzard publishes no schedule; the rule is from the guides (setup the first Friday of the month, open the
-- Monday after through Sunday, Elwynn Forest in odd months, Mulgore in even). The in-game calendar is the authority.
-- TURNINS = { { item, qty, tickets, level, name, mats = { { itemID, perUnit, name }, ... } }, ... }: hand in qty of
-- item for tickets (currency 515); level = the character level the quest needs; mats = what ONE item costs to make.
-- A row without mats is a grey drop or has a recipe not confirmed. Disputed counts: Copper Modulator (3 or 5) and
-- Big Black Mace (1 or 3) differ between guides; Wowhead's 5 and 1 are used.
-- LAUNCH: the day the WoW: Forever realms opened (docs/research.md); no Faire before it.
-- RAID: UNLOCK.utc is the instant the raids open, in UTC. ITEMS[itemID] = { role, school, need, keep }: role
-- "consumable" (used in the raid), "mat" (made into one) or "newmat" (only exists once the raids open); school = the
-- resistance it covers; need "confirmed" (a source names the requirement: fire for Onyxia) or "speculative" (players
-- buy it, no source requires it); keep = the suggested count to hold. Malleable Essence of Nature (datamined) is in
-- ItemSparse of the build above.
local A = AHLedger
local L = A.L
A.WorldEventData = {
  LAUNCH = "2026-11-04",
  FAIRE = {
    name = "Darkmoon Faire",
    currency = 515,
    WHERE = { odd = "Elwynn Forest", even = "Mulgore" },
    TURNINS = {
      { item = 5134, qty = 5, tickets = 1, level = 1, name = "Small Furry Paw" },
      { item = 3240, qty = 10, tickets = 1, level = 1, name = "Coarse Weightstone" },
      { item = 4363, qty = 5, tickets = 1, level = 1, name = "Copper Modulator" },
      { item = 2309, qty = 3, tickets = 1, level = 1, name = "Embossed Leather Boots" },
      { item = 11407, qty = 5, tickets = 4, level = 10, name = "Torn Bear Pelt" },
      { item = 3486, qty = 7, tickets = 4, level = 10, name = "Heavy Grinding Stone" },
      { item = 4375, qty = 7, tickets = 4, level = 10, name = "Whirring Bronze Gizmo" },
      { item = 2314, qty = 3, tickets = 4, level = 10, name = "Toughened Leather Armor" },
      { item = 4582, qty = 5, tickets = 8, level = 20, name = "Soft Bushy Tail" },
      { item = 3835, qty = 3, tickets = 8, level = 20, name = "Green Iron Bracers" },
      { item = 9313, qty = 36, tickets = 8, level = 20, name = "Green Firework" },
      { item = 5739, qty = 3, tickets = 8, level = 20, name = "Barbaric Harness" },
      { item = 5117, qty = 5, tickets = 12, level = 30, name = "Vibrant Plume" },
      { item = 7945, qty = 1, tickets = 12, level = 30, name = "Big Black Mace" },
      { item = 11590, qty = 6, tickets = 12, level = 30, name = "Mechanical Repair Kit" },
      { item = 8185, qty = 1, tickets = 12, level = 30, name = "Turtle Scale Leggings" },
      { item = 11404, qty = 10, tickets = 20, level = 40, name = "Evil Bat Eye" },
      { item = 19933, qty = 10, tickets = 20, level = 40, name = "Glowing Scorpid Blood" },
      { item = 12644, qty = 8, tickets = 20, level = 40, name = "Dense Grinding Stone",
        mats = { { 12365, 4, "Dense Stone" } } },
      { item = 15994, qty = 6, tickets = 20, level = 40, name = "Thorium Widget",
        mats = { { 12359, 3, "Thorium Bar" }, { 14047, 1, "Runecloth" } } },
      { item = 15564, qty = 8, tickets = 20, level = 40, name = "Rugged Armor Kit",
        mats = { { 8170, 5, "Rugged Leather" } } },
    },
  },
  RAID = {
    UNLOCK = { utc = "2026-12-09 23:00", label = L["Raids open (Onyxia, Hyjal, Barrow Deeps)"], short = L["Raids open"] },
    ITEMS = {
      [13457] = { role = "consumable", school = "fire", need = "confirmed", keep = 20 },    -- Greater Fire Protection Potion
      [6049] = { role = "consumable", school = "fire", need = "confirmed", keep = 10 },     -- Fire Protection Potion
      [13459] = { role = "consumable", school = "shadow", need = "speculative", keep = 10 }, -- Greater Shadow Protection Potion
      [13458] = { role = "consumable", school = "nature", need = "speculative", keep = 10 }, -- Greater Nature Protection Potion
      [13456] = { role = "consumable", school = "frost", need = "speculative", keep = 10 },  -- Greater Frost Protection Potion
      [13510] = { role = "consumable", keep = 2 },  -- Flask of the Titans
      [13511] = { role = "consumable", keep = 2 },  -- Flask of Distilled Wisdom
      [13512] = { role = "consumable", keep = 2 },  -- Flask of Supreme Power
      [13452] = { role = "consumable", keep = 10 }, -- Elixir of the Mongoose
      [13454] = { role = "consumable", keep = 10 }, -- Greater Arcane Elixir
      [9264] = { role = "consumable", keep = 10 },  -- Elixir of Shadow Power
      [13442] = { role = "consumable", keep = 10 }, -- Mighty Rage Potion
      [13446] = { role = "consumable", keep = 20 }, -- Major Healing Potion
      [13444] = { role = "consumable", keep = 20 }, -- Major Mana Potion
      [13468] = { role = "mat", keep = 2 },         -- Black Lotus
      [7068] = { role = "mat", keep = 10 },         -- Elemental Fire
      [13463] = { role = "mat", keep = 20 },        -- Dreamfoil
      [4402] = { role = "mat", keep = 10 },         -- Small Flame Sac
      [274030] = { role = "newmat", keep = 10 },    -- Malleable Essence of Nature (datamined; only from Hyjal and Barrow Deeps)
    },
  },
}
