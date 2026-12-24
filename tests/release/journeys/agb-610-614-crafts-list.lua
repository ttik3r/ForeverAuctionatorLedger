-- Crafts list, 0.1.7: Sale rate is a percentage in a narrow column, no bar (AGB-610); transmutes and Mooncloth are not
-- crafts you repeat, so the Crafts list leaves them out, with Known recipes only on or off, and the Transmutes list has
-- them (AGB-614).
local MOON = 18560
local PRICE = { [14256] = 2000, [14342] = 400000 } -- Felcloth cheap, Mooncloth dear: a craft that would top the list

local function rowsOf(P, list)
  local out = {}
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    if c.f.data then out[#out + 1] = c.f end
  end
  return out
end
local function rowOf(P, list, pred)
  for _, f in ipairs(rowsOf(P, list)) do if pred(f.data) then return f, f.data end end
end
local function colOf(list, key)
  for i, c in ipairs(list.columns) do if c.key == key then return i end end
end

return {
  name = "agb-610-614-crafts-list",
  title = "A player reads Sale rate as a percentage on the Crafts list and finds transmutes and Mooncloth only in Transmutes",
  covers = { "agb-610-sale-rate-text", "agb-614-cooldowns-off-crafts" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    P.game("Mooncloth sells far above its Felcloth", function()
      local M = A.Market
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      A.Data.Changed()
    end)

    P.step("Sale rate reads as a percentage, '-' with no sales, and no bar")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    local list = page.clist
    local col = colOf(list, "saleRate")
    if not P.expect(col, "the Crafts list has a Sale rate column") then return end
    local function rate(name)
      local row = rowOf(P, list, function(d) return d.itemName == name end)
      if not P.expect(row, name .. " is on the Crafts list") then return end
      local cell = row.cells[col]
      P.expect(not (cell.bar and cell.bar:IsShown()), name .. ": no Sale rate bar")
      return P.Ids.plain(cell.fs:GetText() or "")
    end
    P.eq(rate("Elixir of the Mongoose"), "75%", "3 of 4 sold: 75%")
    P.eq(rate("Runecloth Bag"), "44%", "4 of 9 sold: 44%, rounded")
    P.eq(rate("Bolt of Mageweave"), "100%", "every one sold: 100%")
    P.eq(rate("Iron Bar"), "-", "never posted: '-'")
    P.expect((list.w[col] or 0) <= 60, "the column is narrow", tostring(list.w[col]))

    P.step("the percentage holds at the smallest window and the largest text")
    P.size(840, 498)
    P.textSize("largest")
    P.look("Crafts list, smallest window, largest text")
    for _, name in ipairs({ "Elixir of the Mongoose", "Bolt of Mageweave" }) do
      local row = rowOf(P, list, function(d) return d.itemName == name end)
      if row and row.cells[col].fs:IsVisible() then
        local fs = row.cells[col].fs
        local lay = P.PG.textLayout(fs, fs:GetWidth())
        P.expect(lay and not lay.cut, name .. ": Sale rate is cut: " .. P.Ids.plain(fs:GetText() or ""))
      end
    end
    P.size(1100, 700)
    P.textSize("normal")

    P.step("no transmute or Mooncloth on the Crafts list, even when it would make the most")
    local function noCooldownCraft(label)
      for _, f in ipairs(rowsOf(P, list)) do
        local d = f.data
        P.expect(not A.Cooldowns.IsCraft(d.recipeID), label .. ": a cooldown craft is listed: " .. tostring(d.itemName))
      end
      P.expect(not rowOf(P, list, function(d) return d.recipeID == MOON end), label .. ": Mooncloth is not listed")
    end
    noCooldownCraft("Known recipes only")
    P.click(page.knownButton)
    P.expect(A.UI.Settings().craftUnlearned, "Known recipes only is off")
    noCooldownCraft("all recipes")
    P.click(page.knownButton)

    P.step("the Transmutes list has them, weighed per day")
    P.click(page.cooldownsButton)
    local cl = page.cooldowns
    if not P.expect(cl.frame:IsVisible(), "the Transmutes list opens") then return end
    local moon = rowOf(P, cl.list, function(d) return d.name == "Mooncloth" end)
    P.expect(moon, "Mooncloth is on the Transmutes list")
    P.expect(rowOf(P, cl.list, function(d) return d.kind == "known" and d.name:find("^Transmute") end), "a transmute is on the Transmutes list")
  end,
}
