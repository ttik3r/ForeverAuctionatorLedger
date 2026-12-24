-- The empty lists of the Disenchant, Vendor and Crates tools, and of the Disenchant helper (AGB-508, AGB-521). The
-- generated data always has deals, so these lines were never on screen in a journey: P.emptyMarket (PG.data.emptyMarket)
-- takes every price from the mock Auctionator. The texts are read through A.L, so they hold in every locale.

local function tabOf(P, key)
  for _, tab in ipairs(P.A.UI.AHPanelFrame().tabs) do
    if tab.key == key and tab:IsVisible() then return tab end
  end
end

return {
  {
    name = "agb-521-empty-tools",
    title = "With no prices in Auctionator, Disenchant, Vendor and Crates say what is missing, in their windows and in the AH panel",
    covers = {},
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local L = A.L
      local pg = P.view().pages.goldmaking

      P.step("Auctionator has no prices, and the add-on knows no crates")
      P.emptyMarket()
      P.game("no crate and no writ is known", function() A.CrateData.CRATES = {}; A.WritData.LIST = {}; A.Data.Changed() end)

      P.step("Disenchant: no gear makes money")
      P.open("de")
      P.wait(3) -- the walk over Auctionator's prices runs over a few frames
      local e = pg.de.list.empty
      P.eq(#pg.de.rows, 0, "Disenchant lists no deal")
      P.expect(e:IsVisible(), "the empty state shows")
      P.eq(e.line:GetText(), L["No gear makes money disenchanted.\nScan the AH so Auctionator has fresh prices."], "Disenchant says why it is empty")
      P.look("Disenchant, no deals")

      P.step("Vendor: no item sells under the vendor price")
      P.open("vendor")
      P.wait(3)
      e = pg.vd.list.empty
      P.eq(#pg.vd.rows, 0, "Vendor lists no deal")
      P.expect(e:IsVisible(), "the empty state shows")
      P.eq(e.line:GetText(), L["No vendor deals yet.\nScan the AH so Auctionator has prices."], "Vendor says why it is empty")
      P.look("Vendor, no deals")

      P.step("Crates: no crate known, then no writ")
      P.open("crates")
      e = pg.cr.list.empty
      P.eq(#pg.cr.rows, 0, "Crates lists no crate")
      P.expect(e:IsVisible(), "the empty state shows")
      P.eq(e.line:GetText(), L["No crate prices yet: Auctionator needs prices for the bundle items (scan or search them)"], "Crates says why it is empty")
      P.look("Crates, none known")
      P.click("Writs")
      e = pg.cr.writList.empty
      P.eq(#pg.cr.writRows, 0, "Writs lists no writ")
      P.expect(e:IsVisible(), "the empty state shows")
      P.eq(e.line:GetText(), L["No writs known"], "Writs says why it is empty")
      P.look("Writs, none known")

      P.step("the AH panel's tabs say the same in a few words, and their list button waits for rows")
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      for _, d in ipairs({
        { "de", L["No Disenchant deals"] },
        { "vendor", L["No Vendor deals"] },
        { "crates", L["No crates known"] },
      }) do
        local tab = tabOf(P, d[1])
        if P.expect(tab, "the " .. d[1] .. " tab is on the panel") then
          P.click(tab)
          P.wait(3)
          P.eq(panel.empty:GetText(), d[2], "the " .. d[1] .. " tab's empty line")
          P.expect(panel.empty:IsVisible(), "and it shows")
          P.see(d[2])
          if d[1] == "crates" then -- a crate row's own click lists it (and its fill): the tab has no list button
            P.expect(not panel.listBtn:IsVisible(), "the crates tab has no list button")
          else
            P.expect(panel.listBtn:IsVisible() and not panel.listBtn:IsEnabled(), "the " .. d[1] .. " tab's list button is greyed: no rows to put on a list")
          end
          P.look("AH panel, " .. d[1] .. " tab, nothing to show")
        end
      end
    end,
  },
  {
    name = "agb-521-empty-disenchant-helper",
    title = "A player with no disenchants reads the Services tab's empty lists and clears the range with Show all, and the Disenchant helper says why it offers nothing",
    covers = {},
    features = { "Goblinomics tools", "Selling" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local L = A.L
      local view = P.view()

      P.step("nothing was ever disenchanted: the Services tab's two lists are empty for the range")
      P.game("no disenchant is recorded", function() P.db().destroys = {}; A.Data.Changed() end)
      P.open("helpers")
      local sv = view.pages.helpers.instances.services
      P.click(sv.pageTabs.disenchanting)
      local de = sv.disenchanting
      if not P.expect(de and de.frame:IsVisible(), "the tab shows the Disenchanting helper") then return end
      P.choose(view.rangeDrop, "7 days")
      local why = L["Range: %s"]:format(A.UI.RANGE_NAME["7d"])
      for name, list in pairs({ items = de.items, mats = de.mats }) do
        local e = list.empty
        P.expect(e:IsVisible(), name .. ": the empty state shows")
        P.eq(e.line:GetText(), L["No disenchants in this range."], name .. ": the line says what is missing")
        P.eq(e.reason:GetText(), why, name .. ": the reason names the range")
        P.expect(e.button:IsShown(), name .. ": Show all is offered")
      end
      P.look("Services, Disenchanting, nothing in the range")

      P.step("Show all puts the range back to all time: the reason and the button go, the line stays")
      P.click(de.items.empty.button)
      P.eq(A.UI.Range(), "all", "the range is all time")
      for name, list in pairs({ items = de.items, mats = de.mats }) do
        local e = list.empty
        P.eq(e.line:GetText(), L["No disenchants in this range."], name .. ": still nothing disenchanted")
        P.expect(not e.reason:IsShown() and not e.button:IsShown(), name .. ": no reason and no button: nothing hides rows now")
      end
      P.look("Services, Disenchanting, all time")

      P.step("the Disenchant helper says why it offers nothing")
      P.open("bags")
      P.wait(1)
      P.click(view.pages.bags.columns.de)
      local helper = A.UI.DisenchantFrame()
      if not P.expect(helper and helper:IsVisible(), "the Bags button opens the helper") then return end
      local function says(text, what)
        P.wait(1)
        P.eq(P.Ids.plain(helper.pick.msg:GetText()), text, what)
        P.expect(helper.pick.msg:IsVisible(), what .. ": and it shows")
        P.eq(A.UI.DisenchantTarget(), nil, what .. ": nothing is queued")
      end
      local knows, sets = IsPlayerSpell, C_EquipmentSet
      P.game("this character does not know Disenchant", function()
        IsPlayerSpell = function() return false end
        A.UI.RefreshDisenchant()
      end)
      says(L["Disenchant not known"], "without the spell")
      P.look("Disenchant helper, spell not known", { helper })
      P.game("the character knows it again, but the equipment sets cannot be read", function()
        IsPlayerSpell = knows
        C_EquipmentSet = { GetEquipmentSetIDs = function() error("the sets are unreadable") end, GetItemIDs = function() return {} end }
        A.UI.RefreshDisenchant()
      end)
      says(L["Can't read equipment sets"], "with unreadable sets")
      P.look("Disenchant helper, sets unreadable", { helper })
      P.game("the sets can be read", function() C_EquipmentSet = sets; A.UI.RefreshDisenchant() end)
      P.wait(1)
      P.expect(A.UI.DisenchantTarget(), "with the sets readable the helper queues a pick again")
    end,
  },
}
