-- A click on an item in Crafts and Bags opens the item peek, not the Market tab (AGB-469): a Crafts > Cooldowns row, the
-- craft detail's Market graph button, and a Bags row each show the item beside the window and the page stays.
local MOON, FELCLOTH, BOLT = 18560, 14256, 14342
local PRICE = { [FELCLOTH] = 20000, [BOLT] = 120000 }
local DAY = 86400

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f, d end
  end
end

-- The peek is open for the item and the page is still `page`; closes it.
local function peeked(P, page, itemID, what)
  local peek = P.window().peek
  P.expect(peek and peek.frame:IsVisible(), what .. " opens the item peek")
  P.eq(peek and peek:Key(), tostring(itemID), what .. ": the peek is for the item")
  P.eq(P.view().page, page, what .. ": the page stays on " .. page)
  P.look(what .. " with the peek open")
  if peek and peek.frame:IsVisible() then P.click({ text = P.A.L["Close"], within = peek.frame }) end
  P.expect(peek and not peek.frame:IsVisible(), what .. ": the peek closes")
end

return {
  name = "peek-clicks",
  title = "A player clicks an item in Crafts Cooldowns, a craft's detail and Bags and the item peek opens beside the window",
  covers = { "peek-clicks", "agb-612-market-graph" },
  features = { "Goblinomics tools", "Activity" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local db = P.db()
    local me = A.Util.Char()

    P.game("Mooncloth known, ready in three days, with prices", function()
      A.LevelUp.RecordSkill(db, me, "Tailoring", 300, 300)
      db.recipes[MOON] = { n = "Mooncloth", o = BOLT, q = 1, r = { { FELCLOTH, 2 } }, p = "Tailoring", kb = { [me] = true } }
      db.cooldowns[me] = db.cooldowns[me] or {}
      db.cooldowns[me][MOON] = { name = "Mooncloth", readyAt = time() + 3 * DAY + 60, len = 4 * DAY }
      local fair, home = A.Market.FairPrice, A.History.HomePrice
      A.Market.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      A.Data.Changed()
    end)

    P.step("a Transmutes item row")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.cooldownsButton)
    local row = rowOf(P, page.cooldowns.list, function(d) return d.childOf and d.childOf.name == "Mooncloth" end)
    if P.expect(row, "Mooncloth's item row is on the Transmutes list") then
      P.click(row)
      peeked(P, "goldmaking", BOLT, "a Transmutes item row")
    end
    P.click(page.cooldownsButton)

    P.step("the craft detail's Market graph button")
    local crow, d = rowOf(P, page.clist, function(d) return d.itemID == BOLT or d.name == "Mooncloth" or d.itemName == "Mooncloth" end)
    if not crow then crow, d = rowOf(P, page.clist, function(d) return d.itemID ~= nil end) end
    if P.expect(crow, "the crafts list has a craft to open") then
      P.click(crow)
      P.expect(page.craftDetail.frame:IsVisible(), "the craft's detail opens")
      P.see("Market graph")
      P.notSee("Open in Market")
      local product = page.craftDetail.row and page.craftDetail.row.itemID
      P.click({ text = "Market graph", within = page.craftDetail.frame })
      peeked(P, "goldmaking", product, "Market graph")
      P.expect(page.craftDetail.frame:IsVisible(), "the craft's detail is still open")
      P.click(page.craftDetail.back)
    end

    P.step("a Bags row, the AH closed")
    P.ah(false)
    P.open("bags")
    P.wait(1)
    local cols = P.view().pages.bags.columns
    local target
    for _, col in ipairs(cols.cols) do
      for _, r in ipairs(col.rows) do
        if not target and r:IsVisible() and r.e and r.e.it and r.e.it.itemID then target = r end
      end
    end
    if P.expect(target, "Bags lists an item") then
      local id = target.e.it.itemID
      P.click(target)
      peeked(P, "bags", id, "a Bags row")
    end
  end,
}
