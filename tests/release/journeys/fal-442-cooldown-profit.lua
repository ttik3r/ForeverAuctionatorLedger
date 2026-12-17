-- Crafts > Transmutes (FAL-442, FAL-615, FAL-624): All lists every cooldown recipe once, who knows it, what one craft earns after
-- the AH cut and per day of the cooldown; a cooldown recipe nobody has learned shows its price and the days of cooldown
-- profit that pay it back (for a transmute, the gain over the best one you know). My timers lists each character's
-- cooldowns and when they are ready; recipes that share one cooldown (the transmutes) count once, with the best one per
-- day; ready cooldowns stay; the profession window records a length.
local MOON, ARC, IRON, MITH = 18560, 17187, 11479, 11480
local EARTH, FIRE = 13482, 13483 -- cooldown recipe items nobody has: Essence of Fire transmute (spell 17559), 17560
local DAY = 86400
-- Mooncloth: 14256 x2 -> 14342. Transmute: Arcanite 12359 + 12363 -> 12360; Iron to Gold 3575 -> 3577; Mithril to Truesilver
-- 3860 -> 6037. Recipe 13482: 7082 -> 7078 (priced high); 13483: 7078 -> 7076 (a loss)
local PRICE = { [14256] = 20000, [14342] = 120000, [12359] = 5000, [12363] = 8000, [12360] = 30000, [3575] = 6000, [3577] = 8000,
  [3860] = 8000, [6037] = 9000, [7082] = 1000, [7078] = 60000, [7076] = 500 }

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f, d end
  end
end
local function colOf(list, key)
  for i, c in ipairs(list.columns) do if c.key == key then return i end end
end
local function cell(P, row, list, key) return P.Ids.plain(row.cells[colOf(list, key)].fs:GetText() or "") end

return {
  name = "fal-442-cooldown-profit",
  title = "A player opens Crafts > Transmutes: every cooldown recipe with its profit per craft and per day and the payback of the ones nobody learned, then My timers: shared cooldowns once, ready ones",
  covers = { "fal-442-cooldown-profit", "fal-615-transmutes-views", "fal-624-transmute-item-rows" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M, U, CD = A.Market, A.Util, A.Cooldowns
    local db = P.db()
    local me = A.Util.Char()
    local cut = function(v) return math.floor(M.AfterCut(v, "faction")) end
    local now = time()

    P.game("Mooncloth known by this character (length not recorded yet), three transmutes of Cassiel, prices, a client that knows the cooldowns", function()
      A.LevelUp.RecordSkill(db, me, "Tailoring", 300, 300)
      db.recipes[MOON] = { n = "Mooncloth", o = 14342, q = 1, r = { { 14256, 2 } }, p = "Tailoring", kb = { [me] = true } }
      db.recipes[ARC] = { n = "Transmute: Arcanite", o = 12360, q = 1, r = { { 12359, 1 }, { 12363, 1 } }, p = "Alchemy", kb = { ["Cassiel-Normal"] = true } }
      db.recipes[IRON] = { n = "Transmute: Iron to Gold", o = 3577, q = 1, r = { { 3575, 1 } }, p = "Alchemy", kb = { ["Cassiel-Normal"] = true } }
      db.recipes[MITH] = { n = "Transmute: Mithril to Truesilver", o = 6037, q = 1, r = { { 3860, 1 } }, p = "Alchemy", kb = { ["Cassiel-Normal"] = true } }
      for _, list in pairs(db.cooldowns) do list[MOON] = nil end
      db.cooldowns[me] = db.cooldowns[me] or {}
      db.cooldowns[me][MOON] = { name = "Mooncloth", readyAt = now + 3 * DAY + 60 } -- no length: saved before lengths were kept
      db.cooldowns["Cassiel-Normal"] = {}
      for _, id in ipairs({ ARC, IRON, MITH }) do
        db.cooldowns["Cassiel-Normal"][id] = { name = db.recipes[id].n, readyAt = now + 17 * 3600, len = DAY }
      end
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      local base = GetSpellBaseCooldown
      GetSpellBaseCooldown = function(spell)
        if spell == 17559 or spell == 17560 then return DAY * 1000, 0 end
        if spell == MOON then return 4 * DAY * 1000, 0 end
        return 0, 0
      end
      CD.baseLen = {}
      A.Data.Changed()
    end)

    P.step("the Crafts bar's Transmutes button opens the list over the crafts list, at All")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.eq(P.Ids.plain(page.cooldownsButton:GetText() or ""), "Transmutes", "the button is named Transmutes")
    P.click(page.cooldownsButton)
    local cl = page.cooldowns
    if not P.expect(cl.frame:IsVisible(), "the Transmutes list opens") then return end
    P.eq(cl:View(), "all", "at All")
    P.expect(not page.clist.frame:IsVisible(), "the crafts list gives way to it")
    P.expect(not page.minProfitButton:IsVisible() and not page.createButton:IsVisible(), "Min profit and Create belong to the crafts list")
    local list = cl.list

    P.step("All: a known recipe, who knows it, its profit per craft")
    local moonRow, moon = rowOf(P, list, function(d) return d.name == "Mooncloth" end)
    if not P.expect(moonRow, "Mooncloth is listed") then return end
    P.eq(cell(P, moonRow, list, "who"), "Aldric", "the character that knows it")
    P.eq(moon.profit, cut(PRICE[14342]) - 2 * PRICE[14256], "profit of one craft: the bolt after the AH cut less 2 felcloth")
    P.eq(cell(P, moonRow, list, "profit"), P.Ids.plain(A.UI.Skin.Signed(moon.profit)), "the Profit cell")
    P.eq(moon.perDay, nil, "no length recorded: no profit per day yet")
    P.eq(cell(P, moonRow, list, "len"), "-", "and no length")

    P.step("All: each transmute once, with its own profit per day")
    local n = 0
    for _, r in ipairs(cl.rows) do if r.kind == "known" and r.name:find("^Transmute") then n = n + 1 end end
    P.eq(n, 3, "the three transmutes are three recipes")
    local arcRow, arc = rowOf(P, list, function(d) return d.name == "Transmute: Arcanite" end)
    local arcProfit = cut(PRICE[12360]) - PRICE[12359] - PRICE[12363]
    if P.expect(arcRow, "Transmute: Arcanite is on screen") then
      P.eq(arc.perDay, arcProfit, "its profit per day of a one day cooldown")
      P.eq(cell(P, arcRow, list, "who"), "Cassiel", "who knows it")
      P.eq(cell(P, arcRow, list, "len"), "1d 0h", "the cooldown's length")
    end

    P.step("All: a cooldown recipe nobody learned: its price, and the days of cooldown profit that pay it back")
    local fire, f = rowOf(P, list, function(d) return d.recipeItemID == EARTH end)
    if not P.expect(fire, "the recipe nobody has learned is listed") then return end
    P.eq(cell(P, fire, list, "who"), "Not learned", "marked Not learned")
    P.eq(f.price, 15000, "it costs the vendor's price")
    local fProfit = cut(PRICE[7078]) - PRICE[7082]
    P.eq(f.profit, fProfit, "profit of one craft")
    P.eq(f.gain, fProfit - arcProfit, "a transmute counts only its gain over the best one you know")
    P.eq(f.payback, math.ceil(15000 / (fProfit - arcProfit)), "days of cooldown profit to pay the recipe")
    P.eq(cell(P, fire, list, "payback"), f.payback .. (f.payback == 1 and " day" or " days"), "the Pays back cell")
    local tip = P.hover(fire)
    P.expect(tip and tip:find("Recipe costs " .. P.Ids.plain(U.Coins(15000, true)), 1, true), "the tooltip has the price", tip)
    P.expect(tip and tip:find("Shares its cooldown with Transmute: Arcanite, so only the gain over it counts", 1, true), "and the shared cooldown", tip)
    P.expect(tip and tip:find("Pays for itself after " .. f.payback .. " days of cooldown profit", 1, true), "and the days it pays back in", tip)
    P.unhover()
    local loss, l = rowOf(P, list, function(d) return d.recipeItemID == FIRE end)
    if P.expect(loss, "a recipe that loses money is listed too") then
      P.expect(l.profit and l.profit < 0, "its craft loses money", tostring(l.profit))
      P.eq(l.payback, nil, "it never pays back")
      P.eq(cell(P, loss, list, "payback"), "-", "the Pays back cell is empty")
    end

    P.step("All: under each recipe, the item it makes, with its price each")
    local function itemRow(pred)
      return rowOf(P, list, function(d) return d.childOf and pred(d.childOf) end)
    end
    local moonItem, mi = itemRow(function(r) return r.name == "Mooncloth" end)
    if P.expect(moonItem, "Mooncloth's recipe has its item row") then
      P.eq(mi.itemID, 14342, "the item is the Mooncloth bolt")
      P.expect(cell(P, moonItem, list, "name"):find(M.NameOf(14342) or "Mooncloth", 1, true), "the row names the item", cell(P, moonItem, list, "name"))
      P.eq(cell(P, moonItem, list, "profit"), P.Ids.plain(U.CoinsShort(PRICE[14342])), "its price each under Profit")
      P.eq(cell(P, moonItem, list, "who"), "", "nothing under Known by")
      local shown = list.rows
      for i, d in ipairs(shown) do
        if d == mi then P.expect(shown[i - 1] == mi.childOf, "the item row sits right under its recipe") end
      end
      local itip = P.hover(moonItem)
      P.expect(itip and itip:find("Market value: " .. P.Ids.plain(U.Coins(PRICE[14342], true)) .. " each", 1, true), "its tooltip has the price each", itip)
      P.unhover()
    end
    local fireItem, fi = itemRow(function(r) return r.recipeItemID == EARTH end)
    if P.expect(fireItem, "the unlearned recipe has its item row") then
      P.eq(fi.itemID, 7078, "the item the transmute makes")
      P.eq(cell(P, fireItem, list, "profit"), P.Ids.plain(U.CoinsShort(PRICE[7078])), "its price each")
    end

    P.step("My timers: each character's cooldowns and when they are ready")
    P.click(cl.chips.timers)
    P.eq(cl:View(), "timers", "the My timers view")
    list = cl.list
    moonRow = rowOf(P, list, function(d) return d.name == "Mooncloth" end)
    if P.expect(moonRow, "Mooncloth's timer is listed") then
      P.eq(cell(P, moonRow, list, "who"), "Aldric", "the character")
      P.eq(cell(P, moonRow, list, "readyAt"), "3d 0h", "when it is ready")
    end
    P.expect(not rowOf(P, list, function(d) return d.kind == "unlearned" end), "no recipe nobody learned: it has no timer")

    P.step("My timers: the transmutes of one character share a cooldown: one row, the best per day")
    local tRow, t = rowOf(P, list, function(d) return d.others == 2 end)
    if not P.expect(tRow, "the transmute row is on screen") then return end
    P.eq(t.name, "Transmute: Arcanite", "it shows the one that earns the most per day")
    P.eq(t.perDay, arcProfit, "and its profit per day")
    P.eq(cell(P, tRow, list, "who"), "Cassiel", "whose cooldown it is")
    tip = P.hover(tRow)
    P.expect(tip and tip:find("Recipes sharing this cooldown: 3 (the best is shown)", 1, true), "the tooltip says three recipes share it", tip)
    P.unhover()

    P.step("My timers: a ready cooldown stays, first")
    local salt = rowOf(P, list, function(d) return d.kind == "known" and d.ready end)
    if P.expect(salt, "a ready cooldown is listed") then P.eq(cell(P, salt, list, "readyAt"), "Ready", "marked Ready") end
    P.expect(cl.rows[1] and cl.rows[1].ready, "ready timers come first")

    P.step("opening the profession window records the length of the cooldown")
    P.game("the Mooncloth cooldown in the client's profession window", function()
      GetNumTradeSkills = function() return 1 end
      GetTradeSkillInfo = function() return "Mooncloth", "optimal" end
      GetTradeSkillRecipeLink = function() return "|cffffd000|Henchant:18560|h[Mooncloth]|h|r" end
      GetTradeSkillCooldown = function() return 3 * DAY + 60 end
      GetTradeSkillLine = function() return "Tailoring", 300, 300 end
    end)
    P.event("TRADE_SKILL_SHOW")
    P.wait(A.Recipes.DEBOUNCE + 1)
    P.eq(db.cooldowns[me][MOON].len, 4 * DAY, "the length is saved")
    P.click(page.learnButton) -- Can learn replaces Transmutes ...
    P.click(page.cooldownsButton) -- ... and the Transmutes list again, still at My timers
    P.eq(cl:View(), "timers", "the view is remembered")
    moonRow, moon = rowOf(P, list, function(d) return d.name == "Mooncloth" end)
    if P.expect(moonRow, "Mooncloth is still listed") then
      P.eq(cell(P, moonRow, list, "len"), "4d 0h", "the Every column shows the length")
      P.eq(moon.perDay, math.floor(moon.profit / 4 + 0.5), "and the profit per day is the craft's profit over 4 days")
    end

    P.step("both views hold at the smallest window and the largest text")
    P.size(840, 498)
    P.textSize("largest")
    for _, v in ipairs({ { "timers", { "who", "readyAt", "perDay" } }, { "all", { "who", "perDay" } } }) do
      P.click(cl.chips[v[1]])
      list = cl.list
      P.look("Transmutes " .. v[1] .. ", smallest window, largest text")
      local r = rowOf(P, list, function(d) return d.name == "Mooncloth" end)
      if P.expect(r, "Mooncloth is still drawn in " .. v[1]) then
        for _, key in ipairs(v[2]) do
          local fs = r.cells[colOf(list, key)].fs
          local lay = P.PG.textLayout(fs, fs:GetWidth())
          P.expect(lay and not lay.cut, "Mooncloth " .. key .. " is cut in " .. v[1] .. ": " .. cell(P, r, list, key))
        end
      end
    end

    P.step("a recipe's item row opens the product's peek and keeps the page")
    local before = P.view().page
    P.click(rowOf(P, list, function(d) return d.childOf and d.childOf.name == "Mooncloth" end))
    local peek = P.window().peek
    P.expect(peek and peek.frame:IsVisible() and peek:Key() == "14342", "the Mooncloth bolt's peek opens", peek and peek:Key())
    P.eq(P.view().page, before, "and the page stays on Crafts")
    if peek then P.click(peek.closeButton) end
  end,
}
