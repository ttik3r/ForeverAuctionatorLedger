-- The recipe, crate and writ data follow the WoW: Forever client of 18 Dec 2026 (FAL-643, build 1.60.1.71542): Flask of
-- the Titans takes 20 Gromsblood and 6 Stonescale Oil (was 30 and 10), so Crafts > Can learn prices it that way; a
-- Journeyman writ pays 175 reputation (was 75), so Goblinomics > Crates > Writs shows it and the gold per reputation.
local RS_TITANS, TITANS = 13519, 13510
local PRICE = { [TITANS] = 100000, [8846] = 1000, [13423] = 500, [13468] = 20000, [8925] = 100 } -- flask, Gromsblood, Stonescale Oil, Black Lotus, Crystal Vial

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
  name = "fal-643-game-data",
  title = "A player prices Flask of the Titans at its new 20 Gromsblood and reads a Journeyman writ's 175 reputation",
  covers = { "fal-643-data-71542" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M = A.Market

    P.game("prices for Flask of the Titans and its materials", function()
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      A.Data.Changed()
    end)

    P.step("Crafts > Can learn > All recipes > Alchemy: Flask of the Titans is priced at 20 Gromsblood and 6 Stonescale Oil")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    if not P.expect(learn.frame:IsVisible(), "Can learn opens over the Crafts list") then return end
    P.click(learn.allChip)
    P.choose(learn.profButton, "Alchemy")
    learn.list:ScrollTo(function(r) return r.itemID == RS_TITANS end)
    local row, d = rowOf(P, learn.list, function(r) return r.itemID == RS_TITANS end)
    if not P.expect(row, "Recipe: Flask of the Titans is listed") then return end
    local mats = 20 * PRICE[8846] + 6 * PRICE[13423] + PRICE[13468] + PRICE[8925]
    P.eq(d.profit, math.floor(M.AfterCut(PRICE[TITANS], "faction")) - mats,
      "profit per craft: the flask after the cut less 20 Gromsblood, 6 Stonescale Oil, a Black Lotus and a Crystal Vial")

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
    P.expect(tip and tip:find("About 175 reputation", 1, true), "its tooltip says about 175 reputation", tip)
    P.unhover()
  end,
}
