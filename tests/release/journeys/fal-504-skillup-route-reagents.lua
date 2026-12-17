-- SkillUp Forever's tracked routes (FAL-504): the reagents a tracked route still needs stay in the bags, listed under Keep
-- up to what the route needs with the route as the reason, outside the sell totals; the Disenchant and Mail helpers do not
-- offer them; untracking the route sells them again. SkillUp is mocked through the global its adapter
-- (Source/Integration/SkillUp.lua) reads: SkillUpForever.API at version 1, Subscribe and ShoppingList.
local LINEN = 2589

local function open(P)
  P.open("bags")
  P.wait(1)
  return P.view().pages.bags.columns
end

local function row(cols, id)
  for _, col in ipairs(cols.cols) do
    for _, r in ipairs(col.rows) do
      if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r, col end
    end
  end
end

local function keptCount(P, id)
  local group = P.A.SellAdvisor.KeepGroup(P.A.SellAdvisor.state.result)
  local n = 0
  for _, it in ipairs(group and group.items or {}) do if it.itemID == id then n = n + it.count end end
  return n
end

-- The toolkit mock paints the base tooltip but doesn't dispatch TooltipDataProcessor post calls.
local post
local function hoverItem(P, target, id)
  if not post then
    local processor, enums = TooltipDataProcessor, Enum
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
    Enum = { TooltipDataType = { Item = 0 } }
    P.A.Tooltip.Install()
    TooltipDataProcessor, Enum = processor, enums
  end
  local tip = GameTooltip
  P.PG.fire(tip, "OnTooltipCleared")
  P.unhover()
  P.hover(target)
  local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)) }
  P.game("game populates the item tooltip", function()
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    tip.RefreshData = function()
      P.PG.fire(tip, "OnTooltipCleared")
      tip:SetHyperlink(data.hyperlink)
      P.A.Tooltip.Process(tip, data)
    end
    P.A.Tooltip.Process(tip, data)
  end)
  return P.tooltip() or ""
end

-- The row of an item in the Auction House panel's narrow Bags list, scrolled into view (its Keep group is last).
local function listRow(P, list, id, held)
  for _ = 1, 20 do
    for _, r in ipairs(list.rows) do
      if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id and (not held or r.e.it.held) then return r end
    end
    local before = list.offset
    P.wheel(list.frame, -3)
    if list.offset == before then return nil end
  end
end

-- The attachments of the Send Mail form, by item id.
local function attached()
  local out = {}
  for i = 1, ATTACHMENTS_MAX_SEND do
    local _, id = GetSendMailItem(i)
    if id then out[id] = true end
  end
  return out
end

local NEED = 30 -- units of Linen Cloth the Tailoring route still needs, of the 80 in the bags

return {
  name = "fal-504-skillup-route-reagents",
  title = "With a SkillUp Forever route tracked, Bags keeps the reagents the route needs under Keep with the route as the reason, Disenchant and Mail leave them, and untracking the route sells them again",
  covers = { "fal-504-skillup-route-reagents" },
  features = { "Selling" },
  boot = { pro = true },
  run = function(P)
    local A, PG = P.A, P.PG
    local routes, subs = {}, {}

    P.game("the player's AH alt is set, and SkillUp Forever is not loaded", function()
      P.db().settings.mailRoutes = { { alt = "Brynna" } }
      SkillUpForever = nil
    end)
    -- SkillUp tells its subscribers when the player tracks or untracks a route
    local function skillupSays(why)
      P.game(why, function() for _, f in ipairs(subs) do f() end end)
    end

    P.step("without SkillUp all 80 Linen Cloth are for sale, and the Disenchant helper offers an item")
    local cols = open(P)
    local sale = row(cols, LINEN)
    if not P.expect(sale, "Linen Cloth is in a sell column of Bags") then return end
    local stack = sale.e.it.count
    local whole = sale.e.it.total
    local total0 = A.SellAdvisor.state.result.total
    P.eq(keptCount(P, LINEN), 0, "nothing of it is kept")
    P.click({ pattern = "^Disenchant %(%d+%)$" })
    local helper, btn = A.UI.DisenchantFrame(), A.UI.DisenchantButton()
    if not P.expect(helper and helper:IsVisible(), "the Bags button opens the Disenchant helper") then return end
    P.wait(1)
    local armed = A.UI.DisenchantTarget()
    if not P.expect(armed and btn:GetAttribute("type") == "spell", "the helper is armed with a bag item") then return end
    local armedName = C_Item.GetItemNameByID(armed.itemID)
    local armedWorth = 0 -- what the bag pass counts the armed item at: it leaves the total once a route holds it
    for _, it in ipairs(A.SellAdvisor.state.result.items) do
      if it.itemID == armed.itemID then armedWorth = armedWorth + (it.total or 0) end
    end
    P.expect(helper.pick.name:GetText():find(armedName, 1, true), "the helper names the item it offers", helper.pick.name:GetText())

    P.step("a route starts needing the armed item after the last pass: pressing Disenchant casts nothing")
    P.game("SkillUp Forever loads with a tracked Enchanting route that needs the item", function()
      routes = { { profession = "Enchanting", target = 75, items = { { itemID = armed.itemID, need = 1 } } } }
      SkillUpForever = { API = { version = 1,
        Subscribe = function(f) subs[#subs + 1] = f end,
        ShoppingList = function() return routes end } }
    end)
    local clicks = #PG.secureClicks
    P.click(btn)
    P.eq(#PG.secureClicks, clicks, "the press on a reagent of a tracked route casts nothing")
    P.game("the bags change", function() PG.fireEvent("BAG_UPDATE_DELAYED") end)
    P.wait(1)
    local now = A.UI.DisenchantTarget()
    P.expect(now and now.itemID ~= armed.itemID, "the helper no longer offers " .. armedName, now and now.itemID)
    P.expect(not helper.pick.name:GetText():find(armedName, 1, true), "the helper's label moved off " .. armedName, helper.pick.name:GetText())
    P.click(helper.CloseButton)

    P.step("the player tracks a Tailoring route that needs 30 Linen Cloth: Bags holds that many back")
    P.game("SkillUp tracks a Tailoring route", function()
      routes = { { profession = "Tailoring", target = 150, items = { { itemID = LINEN, need = NEED } } },
        { profession = "Enchanting", target = 75, items = { { itemID = armed.itemID, need = 1 } } } }
    end)
    skillupSays("SkillUp tells its subscribers the routes changed")
    P.wait(1)
    P.expect(#subs > 0, "the add-on subscribed to SkillUp")
    cols = open(P)
    P.eq(keptCount(P, LINEN), NEED, "the Keep group holds the units the route needs")
    P.eq(keptCount(P, armed.itemID), 1, armedName .. " is kept too")
    sale = row(cols, LINEN)
    P.eq(sale and sale.e.it.count, stack - NEED, "the rest of the stack stays in the sell column")
    P.see("kept")
    -- FAL-603 (#566) prices a split stack again for the units it sells (SellAdvisor.HoldBack): the deposit and the stack
    -- model see 50 Linen Cloth, not 80, so the 50 left for sale are worth a little more each than in the whole stack.
    local R = A.SellAdvisor.state.result
    local v = sale and A.SellAdvisor.Evaluate(sale.e.it, A.SellAdvisor.Context(P.db(), R.t, R.ah))
    if P.expect(v and v.net, "the rest of the stack has a verdict") then
      P.eq(sale.e.it.total, A.Util.Round(v.net * (stack - NEED)), "the rest of the stack is priced for the units it sells")
      P.eq(R.total, total0 - whole + sale.e.it.total - armedWorth,
        "the sell total drops by the held units: the whole stack's worth out, the rest's worth back in")
    end
    P.look("Bags with a SkillUp route's reagents kept")

    P.step("the auction house panel's Keep group names the route")
    P.escape()
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    P.eq(panel.section.name:GetText(), "Bags", "the panel opens on Bags")
    local held = listRow(P, panel.bags, LINEN, true)
    if P.expect(held, "a Keep row holds Linen Cloth") then
      local group
      for _, e in ipairs(panel.bags:Entries()) do
        if e.g then group = e.g.action end
        if e.it == held.e.it then break end
      end
      P.eq(group, "keep", "it sits under the Keep header")
      local tip = P.hover(held) or ""
      P.expect(tip:find("SkillUp route: Tailoring to 150 x" .. NEED, 1, true), "its tooltip gives the route as the reason", tip)
      P.unhover()
      local verdict = hoverItem(P, held, LINEN)
      P.expect(verdict:find("Ledger", 1, true), "the item tooltip is the Ledger's", verdict)
      P.unhover()
    end
    P.ah(false)

    P.step("the Mail helper leaves the stack in the bags")
    local linen = C_Item.GetItemCount(LINEN)
    P.mail.open()
    P.click({ text = "Send Mail", within = MailFrame })
    local mail = A.UI.MailHelperFrame()
    if not P.expect(mail and mail:IsVisible() and mail.lines[1], "the Ledger Mail panel is beside Send Mail") then return end
    local ahTip = P.hover(mail.lines[1]) or ""
    P.expect(not ahTip:find("Linen Cloth", 1, true), "the AH route's list leaves Linen Cloth off", ahTip)
    P.unhover()
    local mark = P.mark() + 1
    P.click(mail.lines[1])
    local got = attached()
    P.expect(next(got), "the helper attached some other stock")
    P.expect(not got[LINEN] and not got[armed.itemID], "no reagent of the route is attached to the mail")
    P.eq(C_Item.GetItemCount(LINEN), linen, "Linen Cloth stays in the bags")
    P.eq(P.calls("SendMail", mark), 0, "the helper fills but does not send")
    P.mail.close()
    P.escape()

    P.step("the player untracks the routes: everything sells again")
    P.game("SkillUp has no tracked route", function() routes = {} end)
    skillupSays("SkillUp tells its subscribers the routes changed")
    P.wait(1)
    cols = open(P)
    P.eq(keptCount(P, LINEN), 0, "nothing of Linen Cloth is kept")
    sale = row(cols, LINEN)
    P.eq(sale and sale.e.it.count, stack, "the whole stack is in the sell column again")
    P.eq(A.SellAdvisor.state.result.total, total0, "the bag total is what it was before the route")

    P.step("SkillUp goes away: nothing changes")
    P.game("SkillUp Forever is not loaded", function() SkillUpForever = nil end)
    P.game("the bags change", function() PG.fireEvent("BAG_UPDATE_DELAYED") end)
    P.wait(1)
    P.eq(keptCount(P, LINEN), 0, "still nothing kept")
    P.eq(A.SellAdvisor.state.result.total, total0, "and the same total")
  end,
}
