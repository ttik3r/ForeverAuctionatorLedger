-- The recipe, crate and writ data follow the WoW: Forever client of 18 Dec 2026 (AGB-643, build 1.60.1.71542): Flask of
-- the Titans takes 20 Gromsblood and 6 Stonescale Oil (was 30 and 10) and Elixir of the Owl 3 Dreamfoil and a Crystal
-- Vial (was 4 and an Imbued Vial), so Crafts > Can learn prices them that way; Pattern: Drums of Glory is one of the six
-- new skill 300 recipes; a Journeyman writ pays 175 reputation (was 75), so Goblinomics > Crates > Writs shows it.
local RS_TITANS, TITANS, RS_OWL, OWL, RS_DRUMS, DRUMS = 13519, 13510, 250373, 250337, 266136, 266149
local PRICE = { [TITANS] = 100000, [8846] = 1000, [13423] = 500, [13468] = 20000, [8925] = 100, -- flask, Gromsblood, Stonescale Oil, Black Lotus, Crystal Vial
  [OWL] = 30000, [13463] = 2000, [13465] = 1500, [18256] = 4000, -- elixir, Dreamfoil, Mountain Silversage, Imbued Vial
  [DRUMS] = 90000, [266142] = 25000, [15407] = 1200, [8170] = 300 } -- drums, Smoldering Hide of the Beast, Cured Rugged Hide, Rugged Leather

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f, d end
  end
end
local function colOf(list, key)
  for i, c in ipairs(list.columns) do if c.key == key then return i end end
end

return {
  name = "agb-643-game-data",
  title = "A player prices Flask of the Titans at its new 20 Gromsblood and reads a Journeyman writ's 175 reputation",
  covers = { "agb-643-data-71542" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M = A.Market

    P.game("prices for the flask, the elixir, the drums and their materials", function()
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      A.Data.Changed()
    end)

    P.step("Crafts > Can learn > All recipes > Alchemy: Flask of the Titans is priced at 20 Gromsblood and 6 Stonescale Oil")
    local cut = function(v) return math.floor(M.AfterCut(v, "faction")) end
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    if not P.expect(learn.frame:IsVisible(), "Can learn opens over the Crafts list") then return end
    P.click(learn.allChip)
    P.choose(learn.profButton, "Alchemy")
    local function recipe(id)
      learn.list:ScrollTo(function(r) return r.itemID == id end)
      return rowOf(P, learn.list, function(r) return r.itemID == id end)
    end
    local row, d = recipe(RS_TITANS)
    if not P.expect(row, "Recipe: Flask of the Titans is listed") then return end
    local mats = 20 * PRICE[8846] + 6 * PRICE[13423] + PRICE[13468] + PRICE[8925]
    P.eq(d.profit, cut(PRICE[TITANS]) - mats,
      "profit per craft: the flask after the cut less 20 Gromsblood, 6 Stonescale Oil, a Black Lotus and a Crystal Vial")

    P.step("Elixir of the Owl takes 3 Dreamfoil and a Crystal Vial, no Imbued Vial")
    row, d = recipe(RS_OWL)
    if P.expect(row, "Recipe: Elixir of the Owl is listed") then
      P.eq(d.profit, cut(PRICE[OWL]) - (3 * PRICE[13463] + 2 * PRICE[13465] + PRICE[8925]),
        "profit per craft: the elixir after the cut less 3 Dreamfoil, 2 Mountain Silversage and a Crystal Vial")
    end

    P.step("Leatherworking lists the new skill 300 Pattern: Drums of Glory")
    P.choose(learn.profButton, "Leatherworking")
    row, d = recipe(RS_DRUMS)
    if P.expect(row, "Pattern: Drums of Glory is listed") then
      P.eq(d.profit, cut(PRICE[DRUMS]) - (PRICE[266142] + 12 * PRICE[15407] + 48 * PRICE[8170]),
        "profit per craft: the drums after the cut less a Smoldering Hide of the Beast, 12 Cured Rugged Hide and 48 Rugged Leather")
    end

    P.step("Goblinomics > Crates > Writs: a Journeyman writ pays about 175 reputation")
    P.open("crates")
    P.click("Writs")
    P.wait(3) -- the walk over Auctionator's prices runs over a few frames
    local cr = P.view().pages.goldmaking.cr
    local wl = cr.writList
    local wrow, w = rowOf(P, wl, function(r) return r.writID and r.rep and A.WritData.LIST[r.writID].band == 1 end)
    if not P.expect(wrow, "a Journeyman writ is listed") then return end
    P.eq(w.rep, 175, "the writ pays 175 reputation")
    P.eq(P.Ids.plain(wrow.cells[colOf(wl, "rep")].fs:GetText() or ""), "~175", "its Rep cell says ~175")
    local tip = P.hover(wrow)
    P.expect(tip and tip:find("About 175 reputation (from Blizzard's hotfix notes)", 1, true),
      "its tooltip says about 175 reputation, from Blizzard's hotfix notes", tip)
    P.unhover()
  end,
}
