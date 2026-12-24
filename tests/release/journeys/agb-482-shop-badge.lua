-- The Ledger Shopping list button's count badge (AGB-482, AGB-527: the total quantity to buy, not the number of items): a small number on the button's corner (99+ above 99) that follows the
-- list as items are added from any page and removed in the Ledger Shopping list window, pops with a gold flash once when an item
-- is added, and a tooltip that says how many items are on the list.

local function plain(s) return ((s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

return {
  name = "agb-482-shop-badge",
  title = "A player adds items to the Ledger Shopping List and the button's badge counts them, pops on an add and reads 99+",
  covers = { "agb-482-shop-badge", "agb-527-shopping-badge-qty" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local view = P.view()
    local shop = view.shopBtn
    local badge = shop.badge
    local function badgeText() return badge:IsShown() and badge.text:GetText() or nil end
    local pops, realPop = 0, badge.Pop
    P.game("count the badge's pops", function() badge.Pop = function(self) pops = pops + 1; return realPop(self) end end)

    -- The badge rides the button's top-right corner and stays inside the window and the nav row.
    local function badgeInside(where)
      if not P.expect(badge:IsShown(), where .. ": the badge shows") then return end
      local bl, bb, bw, bh = badge:GetRect()
      local sl, sb, sw, sh = shop:GetRect()
      local wl, wb, ww, wh = P.window():GetRect()
      P.expect(bl and bl + bw <= sl + sw + 0.5 and bw >= bh, where .. ": the badge ends at the button's right edge")
      P.expect(bb + bh >= sb + sh - 0.5 and bb > sb + sh / 2 - 1, where .. ": the badge sits on the button's top edge, clear of the icon's middle")
      P.expect(bl >= wl and bl + bw <= wl + ww and bb + bh <= wb + wh, where .. ": the badge stays inside the window")
    end

    P.step("an empty list: no badge, and the tooltip says so")
    P.game("the shopping list is empty", function() A.Shopping.Clear(db) end)
    P.open("market")
    P.expect(shop:IsVisible(), "the Ledger Shopping List button is on screen")
    P.expect(not badge:IsShown(), "an empty list shows no badge")
    local tip = P.hover(shop)
    P.expect(tip and tip:find("The list is empty", 1, true), "the tooltip says the list is empty", tip)
    P.unhover()
    P.eq(pops, 0, "no pop without an add")

    P.step("add an item from Market: the badge shows 1, pops and flashes gold once")
    local mv = P.view().pages.market
    local function marketRow(skip)
      for _, c in ipairs(P.all({ kind = "Button", within = mv.results.frame })) do
        local d = c.f.data
        if d and d.itemID and d.kind ~= "header" and not A.Shopping.Has(db, d.itemID) and not (skip and skip[d.itemID]) then return c.f, d.itemID end
      end
    end
    local row, firstID = marketRow()
    if not P.expect(row, "Market lists an item that is not on the list") then return end
    P.rightClick(row)
    P.pick("Add to Ledger Shopping List")
    P.expect(A.Shopping.Has(db, firstID), "the row menu put the item on the list")
    P.eq(badgeText(), "1", "the badge counts one item")
    P.eq(pops, 1, "the add pops the badge and flashes the button once")
    local sc = badge.pop:GetAnimations()
    P.expect(sc:GetDuration() == 0.18 and sc._scaleFrom[1] == 1.35 and sc._scaleTo[1] == 1, "the pop is a 0.18 s scale from 1.35 to 1")
    local up, down = badge.flash:GetAnimations()
    P.expect(up._toAlpha == 0.55 and up:GetDuration() == 0.06 and down._toAlpha == 0 and down:GetDuration() == 0.24, "the glow flashes to 0.55 in 0.06 s and fades in 0.24 s")
    P.expect(badge.pop:GetLooping() == "NONE" and badge.flash:GetLooping() == "NONE", "it plays once and does not loop")
    badgeInside("one item")
    tip = P.hover(shop)
    P.expect(tip and tip:find("1 item on the list", 1, true), "the tooltip counts one item", tip)
    P.unhover()
    P.wait(0.6)
    P.expect(not badge.pop:IsPlaying() and not badge.flash:IsPlaying(), "the pop is one shot")
    P.eq(pops, 1, "nothing pops again by itself")
    P.eq(badge.glow:GetAlpha(), 0, "the glow ends transparent")
    P.look("shopping badge with one item")

    P.step("add another from Market: 2 and another pop; one from the AH panel's Recent rows makes 3")
    local row2 = marketRow()
    if not P.expect(row2, "Market lists another item that is not on the list") then return end
    P.rightClick(row2)
    P.pick("Add to Ledger Shopping List")
    P.eq(badgeText(), "2", "the badge counts two items")
    P.eq(pops, 2, "this add pops it again")
    P.wait(0.6)
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "recent" then P.click(tab) end end
    local arow, secondID
    for _, r in ipairs(panel.rows) do
      if r:IsVisible() and r.e and r.e.itemID and not A.Shopping.Has(db, r.e.itemID) then arow, secondID = r, r.e.itemID; break end
    end
    if not P.expect(arow, "Recent has an item that is not on the list yet") then return end
    P.rightClick(arow)
    P.pick("Add to Ledger Shopping List")
    P.ah(false)
    P.eq(badgeText(), "3", "the badge follows an add made at the AH panel")
    P.eq(pops, 2, "the Market button was not on screen then, so it does not pop")

    P.step("a quantity change and a page switch do not pop; removing in the Ledger Shopping List window counts down")
    P.game("the player raises the first item to five", function() A.Shopping.SetQty(db, firstID, 5) end)
    P.eq(badgeText(), "7", "a quantity edit moves the badge to the total quantity (5 + 1 + 1)")
    P.eq(pops, 2, "and does not pop")
    P.open("ledger")
    P.eq(badgeText(), "7", "the count stays on another page")
    tip = P.hover(shop)
    P.expect(tip and tip:find("3 items on the list", 1, true) and tip:find("7 to buy in all", 1, true), "the tooltip gives the items and the total", tostring(tip))
    P.unhover()
    P.eq(pops, 2, "a page switch does not pop")
    badgeInside("Ledger page")
    P.slash("/agb shopping")
    local sw = A.UI.ShoppingFrame()
    P.expect(sw and sw:IsVisible(), "/agb shopping opens the Ledger Shopping List")
    P.click(sw.rows[1].remove)
    P.eq(badgeText(), "2", "removing the item with five takes its whole quantity off the badge")
    P.eq(pops, 2, "and does not pop")
    P.click(sw.CloseButton)

    P.step("a player types a quantity of 10 in the Ledger Shopping List window: the badge reads it")
    P.game("the list holds one item", function()
      A.Shopping.Clear(db)
      A.Shopping.Add(db, firstID)
    end)
    P.slash("/agb shopping")
    sw = A.UI.ShoppingFrame()
    P.click(sw.rows[1].qty.edit)
    P.game("the player types 10", function() sw.rows[1].qty.edit:SetText("10") end)
    P.wait(0.5)
    P.eq(badgeText(), "10", "ten to buy reads 10 on the badge")
    P.game("a second item, three of it, and four of the first", function()
      A.Shopping.Add(db, secondID); A.Shopping.SetQty(db, secondID, 3); A.Shopping.SetQty(db, firstID, 4)
    end)
    P.eq(badgeText(), "7", "4 and 3 read 7")
    P.click(sw.CloseButton)

    P.step("100 items read 99+, and a small window with big text keeps the badge on the corner")
    P.game("the list holds a hundred items", function()
      for i = 1, 100 do A.Shopping.Add(db, 900000 + i, "Test item " .. i) end
    end)
    P.eq(A.Shopping.Count(db) >= 100, true, "the list holds over a hundred items")
    P.eq(badgeText(), "99+", "above 99 the badge reads 99+")
    tip = P.hover(shop)
    P.expect(tip and tip:find("to buy in all", 1, true), "the tooltip has the exact total", tip)
    P.unhover()
    P.open("market")
    badgeInside("99+ at the normal size")
    P.look("shopping badge reading 99+")
    P.textSize("largest")
    P.size(840, 498)
    badgeInside("99+ at the smallest window and the largest text")
    P.look("shopping badge at the smallest window and the largest text")

    P.step("clearing the list hides the badge")
    P.game("the list is cleared", function() A.Shopping.Clear(db) end)
    P.expect(not badge:IsShown(), "an empty list shows no badge again")
  end,
}
