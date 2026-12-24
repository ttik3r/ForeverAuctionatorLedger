-- The Services tab (AGB-490) and its Disenchanting helper: what the player disenchanted, by range and character, in the
-- tab and in its own window. The Services helper has its own journey (agb-284-services.lua).

-- The row of a window list (a Lists.lua list: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

local function tile(P, inst, i) return P.Ids.plain(inst.tiles[i].value:GetText() or "") end
local function coins(P, v) return P.Ids.plain(P.A.Util.CoinsShort(v)) end

return {
  {
    name = "agb-490-helpers",
    title = "A Ledger player opens the Services tab, reads what they disenchanted by range and character, and pops it out",
    covers = { "agb-490-helpers", "agb-530-helpers-help", "agb-541-services-one-row" },
    features = { "Selling", "Commands and bug reports" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local view = P.view()
      local M = A.Market
      local cut = function(v) return math.floor(M.AfterCut(v, "faction")) end
      local now, me = time(), A.Util.Char()

      P.game("three disenchants: two this week with the worth then, one from before that was recorded", function()
        local PRICE = { [10940] = 1000, [10938] = 5000 }
        M.FairPrice = function(id) return PRICE[id] end
        local db = P.db()
        db.destroys = {}
        A.Destroy.Record(db, now - 3600, "de", 2589, 1, { { 10940, 2 } }, 2, 20)
        A.Destroy.Record(db, now - 2 * 86400, "de", 2589, 1, { { 10938, 1 } }, 2, 20)
        db.destroys[#db.destroys + 1] = { t = now - 20 * 86400, method = "de", srcItemID = 14047, srcQty = 1,
          results = { { 10940, 3 } } }
        A.Data.Changed()
      end)

      P.step("the Services tab sits between Crates and Bags; its one row of pages runs from Overview to Disenchanting")
      P.open("helpers")
      P.eq(view.page, "helpers", "the Services tab opens its page")
      local hp = view.pages.helpers
      local sv = hp.instances.services
      P.expect(#P.all({ text = "Services" }) > 0 and #P.all({ text = "Helpers" }) == 0, "the tab reads Services, nothing reads Helpers")
      P.expect(sv and sv.pageTabs.overview:IsVisible() and sv.pageTabs.disenchanting:IsVisible(), "the row offers Overview and Disenchanting")
      P.click(sv.pageTabs.disenchanting)
      local de = sv.disenchanting
      if not P.expect(de and de.frame:IsVisible() and sv.pageTabs.disenchanting.selected, "the Disenchanting page shows the Disenchanting helper") then return end
      P.expect(view.rangeDrop:IsVisible() and view.filters:IsVisible(), "the range and Filters show on Services")

      P.step("the (?) beside Pop out explains Disenchanting; the cards take the full width")
      local help, pop = hp.helpButton, hp.popButton
      P.expect(help:IsVisible() and math.abs(help:GetTop() - pop:GetTop()) < 2 and help:GetRight() <= pop:GetLeft(),
        "the (?) sits on the page row, left of Pop out")
      local right = 0
      for _, t in ipairs(de.tiles) do right = math.max(right, t:GetRight()) end
      P.expect(math.abs(right - de.frame:GetRight()) < 1.5, "the cards reach the helper's right edge", right .. " vs " .. de.frame:GetRight())
      local text = P.hover(help)
      P.expect(text and text:find("at the prices when you got them", 1, true) and text:find("Disenchants are kept for a year.", 1, true),
        "the (?) reads the Disenchanting help, term by term", text)
      P.unhover()

      P.step("Disenchant helper right of the (?) opens the Disenchant helper")
      local go = hp.actionButton
      P.expect(go and go:IsVisible() and help:GetRight() <= go:GetLeft() + 0.5 and go:GetRight() <= pop:GetLeft() + 0.5,
        "the buttons read (?), Disenchant helper, Pop out")
      local tabsRight = 0
      for _, key in ipairs(sv.pages) do
        local b = sv.pageTabs[key]
        if b:IsVisible() then
          tabsRight = math.max(tabsRight, b:GetRight())
          P.expect(math.abs(b:GetTop() - pop:GetTop()) < 2, "the page tab " .. key .. " shares the buttons' row")
        end
      end
      if sv.pageDrop.frame:IsVisible() then tabsRight = sv.pageDrop.frame:GetRight() end
      P.expect(tabsRight <= help:GetLeft() + 0.5, "the page tabs end before the (?): one row, nothing overlapping", tabsRight .. " vs " .. help:GetLeft())
      P.expect(pop:GetBottom() - de.frame:GetTop() < 14, "the content starts right under that row")
      P.click(go)
      local dw = A.UI.DisenchantFrame()
      P.expect(dw and dw:IsShown(), "the button opens the Disenchant helper")
      if dw and dw:IsShown() then P.click(dw.CloseButton) end

      P.step("7 days: the two casts, the materials at their worth then")
      P.choose(view.rangeDrop, "7 days")
      P.eq(tile(P, de, 1), "2", "two disenchants in 7 days")
      P.eq(tile(P, de, 2), coins(P, cut(2000) + cut(5000)), "Materials got is what they were worth then")
      P.expect(rowOf(P, de.items, function(d) return d.itemID == 2589 and d.times == 2 end), "Linen Cloth is listed, twice")
      P.expect(not rowOf(P, de.items, function(d) return d.itemID == 14047 end), "the cast from 20 days ago is out of range")
      P.look("Services tab, Disenchanting, 7 days")

      P.step("prices double after the casts: Materials got keeps the worth then, Worth now follows the market")
      P.wait(2) -- the helper keeps what it worked out for the same second
      P.game("every material is worth twice what it was", function()
        M.FairPrice = function(id) return ({ [10940] = 2000, [10938] = 10000 })[id] end
        A.Data.Changed()
      end)
      P.wait(1)
      P.eq(tile(P, de, 2), coins(P, cut(2000) + cut(5000)), "Materials got still shows what they were worth then")
      P.eq(tile(P, de, 3), coins(P, cut(4000) + cut(10000)), "Worth now shows the doubled prices")

      P.step("All time takes in the old cast, priced today, and one character leaves it out")
      P.choose(view.rangeDrop, "All time")
      P.eq(tile(P, de, 1), "3", "three disenchants all time")
      P.eq(tile(P, de, 2), coins(P, cut(2000) + cut(5000) + cut(6000)), "the old cast is valued at today's (doubled) prices")
      local tip = P.hover(de.tiles[2])
      P.expect(tip and tip:find("1 disenchants from before this was recorded", 1, true), "the tile's tip names the old cast", tip)
      P.unhover()
      P.choose(view.filters, me)
      P.eq(tile(P, de, 1), "2", "one character: only casts recorded with it")
      P.choose(view.filters, "All characters")

      P.step("Pop out opens the same helper in its own window, which follows the range and closes with Escape")
      P.click(hp.popButton)
      local hw = A.UI.HelperWindow("disenchanting")
      if not P.expect(hw and hw:IsShown() and hw.inst, "Pop out opens the Disenchanting window") then return end
      P.eq(tile(P, hw.inst, 1), "3", "the window shows the tab's numbers")
      P.expect(P.Ids.plain(hw.info:GetText() or ""):find("All time", 1, true), "the window names the range")
      P.game("the window moved clear of the range menu", function()
        hw:ClearAllPoints(); hw:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
      end)
      P.choose(view.rangeDrop, "7 days")
      P.eq(tile(P, hw.inst, 1), "2", "the window follows the range picked in the main window")
      P.look("Disenchanting window")
      P.eq(#P.all({ text = "(?)", within = hw }), 0, "the window has no (?)")
      P.eq(#P.all({ text = "Disenchant helper", within = hw }), 0, "nor the Disenchant helper button")
      P.escape()
      P.expect(not hw:IsShown(), "Escape closes the window")

      P.step("/agb services disenchanting opens and closes the window; /agb services opens the tab")
      P.slash("/agb services disenchanting")
      P.expect(hw:IsShown(), "/agb services disenchanting opens the window")
      P.slash("/agb services disenchanting")
      P.expect(not hw:IsShown(), "and closes it again")
      P.open("activity")
      P.slash("/agb services")
      P.eq(view.page, "helpers", "/agb services opens the Services tab")
    end,
  },
}
