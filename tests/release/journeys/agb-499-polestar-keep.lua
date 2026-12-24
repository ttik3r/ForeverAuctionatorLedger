-- With Polestar loaded (AGB-499), an item a quest in the log or a guide step ahead still asks for stays in the bags:
-- the Bags lists keep it under Keep, the item tooltip says KEEP, the Disenchant helper never offers it (not even when
-- Polestar starts needing the armed item after the last pass) and the Mail helper leaves it. Polestar is mocked through
-- the global its adapter (Source/Integration/Polestar.lua) reads: Polestar.API.version 1 and IsItemNeeded.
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
local function listRow(P, list, id)
  for _ = 1, 20 do
    for _, r in ipairs(list.rows) do
      if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r end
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

return {
  name = "agb-499-polestar-keep",
  title = "With Polestar needing Linen Cloth and the next item to disenchant, Bags keeps both, the tooltip says KEEP, Disenchant and Mail leave them, and they sell again once the guide moves on",
  covers = { "agb-499-polestar-keep" },
  features = { "Selling" },
  boot = { pro = true },
  run = function(P)
    local A, PG = P.A, P.PG
    local needed = {}

    P.game("the player's AH alt is set, and no Polestar is loaded", function()
      P.db().settings.mailRoutes = { { alt = "Brynna" } }
      Polestar = nil
    end)

    P.step("without Polestar Linen Cloth is for sale and the Disenchant helper offers an item")
    local cols = open(P)
    P.expect(row(cols, LINEN), "Linen Cloth is in a sell column of Bags")
    P.eq(keptCount(P, LINEN), 0, "nothing of it is kept")
    P.click({ pattern = "^Disenchant %(%d+%)$" })
    local helper, btn = A.UI.DisenchantFrame(), A.UI.DisenchantButton()
    if not P.expect(helper and helper:IsVisible(), "the Bags button opens the Disenchant helper") then return end
    P.wait(1)
    local armed = A.UI.DisenchantTarget()
    if not P.expect(armed and btn:GetAttribute("type") == "spell", "the helper is armed with a bag item") then return end
    local armedName = C_Item.GetItemNameByID(armed.itemID)
    P.see("Disenchant next")
    P.expect(helper.pick.name:GetText():find(armedName, 1, true), "the helper names the item it offers", helper.pick.name:GetText())

    P.step("Polestar starts needing the armed item after the last pass: pressing Disenchant casts nothing")
    P.game("Polestar loads and says a guide step ahead needs the item", function()
      needed[armed.itemID] = true
      Polestar = { API = { version = 1, IsItemNeeded = function(id) return needed[id] == true end } }
    end)
    local clicks = #PG.secureClicks
    P.click(btn)
    P.eq(#PG.secureClicks, clicks, "the press on an item Polestar needs casts nothing")

    P.step("the next bag pass keeps it: the helper offers another item")
    P.game("the bags change", function() PG.fireEvent("BAG_UPDATE_DELAYED") end)
    P.wait(1)
    local now = A.UI.DisenchantTarget()
    P.expect(now and now.itemID ~= armed.itemID, "the helper no longer offers " .. armedName, now and now.itemID)
    P.expect(not helper.pick.name:GetText():find(armedName, 1, true), "the helper's label moved off " .. armedName, helper.pick.name:GetText())
    P.expect(helper.pick.name:GetText():find(C_Item.GetItemNameByID(now.itemID), 1, true), "the helper names its new pick", helper.pick.name:GetText())
    P.click(helper.CloseButton)
    P.expect(not helper:IsVisible(), "the helper closes")

    P.step("a quest asks for Linen Cloth too: Bags takes it out of the sell column")
    P.game("Polestar says a quest in the log asks for Linen Cloth", function() needed[LINEN] = true end)
    local total0 = A.SellAdvisor.state.result.total
    P.game("the bags change", function() PG.fireEvent("BAG_UPDATE_DELAYED") end)
    P.wait(1)
    cols = open(P)
    P.eq(row(cols, LINEN), nil, "Linen Cloth leaves the sell column")
    P.expect(keptCount(P, LINEN) > 0, "Linen Cloth is in the Keep group")
    P.expect(keptCount(P, armed.itemID) > 0, armedName .. " is in the Keep group")
    P.see("kept")
    P.expect(A.SellAdvisor.state.result.total < total0, "the kept stacks are out of the bag total")
    P.look("Bags with Polestar's items kept")

    P.step("the Keep group of the auction house panel lists it, and its tooltips say why")
    P.escape()
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    P.eq(panel.section.name:GetText(), "Bags", "the panel opens on Bags")
    local list = panel.bags
    local kept = listRow(P, list, LINEN)
    local group
    for _, e in ipairs(list:Entries()) do
      if e.g then group = e.g.action end
      if e.it and e.it.itemID == LINEN then break end
    end
    P.eq(group, "keep", "Linen Cloth's row sits under the Keep header")
    if P.expect(kept, "Linen Cloth's row is in the panel's list") then
      local tip = P.hover(kept) or ""
      P.expect(tip:find("Needed by Polestar x", 1, true), "its row says Polestar needs it", tip)
      P.unhover()
      local verdict = hoverItem(P, kept, LINEN)
      P.expect(verdict:find("Ledger", 1, true) and verdict:find("KEEP", 1, true), "the item tooltip verdict is KEEP", verdict)
      P.unhover()
    end
    P.ah(false)

    P.step("the Mail helper leaves it in the bags")
    local linen = C_Item.GetItemCount(LINEN)
    P.mail.open()
    P.click({ text = "Send Mail", within = MailFrame })
    local mail = A.UI.MailHelperFrame()
    if not P.expect(mail and mail:IsVisible() and mail.lines[1], "the Ledger Mail panel is beside Send Mail") then return end
    local ahTip = P.hover(mail.lines[1]) or ""
    P.expect(not ahTip:find("Linen Cloth", 1, true), "the AH route's list leaves Linen Cloth off", ahTip)
    P.expect(not ahTip:find(armedName, 1, true), "and the item Polestar needs", ahTip)
    P.unhover()
    local mark = P.mark() + 1
    P.click(mail.lines[1])
    P.expect(next(attached()), "the helper attached some other stock")
    local got = attached()
    P.expect(not got[LINEN] and not got[armed.itemID], "neither Polestar item is attached to the mail")
    P.eq(C_Item.GetItemCount(LINEN), linen, "Linen Cloth stays in the bags")
    P.eq(P.calls("SendMail", mark), 0, "the helper fills but does not send")
    P.mail.close()
    P.escape()

    P.step("the guide moves on: nothing is needed, the items sell again")
    P.game("Polestar no longer needs either item", function() needed = {} end)
    P.game("the bags change", function() PG.fireEvent("BAG_UPDATE_DELAYED") end)
    P.wait(1)
    cols = open(P)
    P.eq(keptCount(P, LINEN), 0, "Linen Cloth leaves the Keep group")
    P.expect(row(cols, LINEN), "Linen Cloth is in a sell column again")
    local verdict = hoverItem(P, row(cols, LINEN), LINEN)
    P.expect(not verdict:find("KEEP", 1, true), "its tooltip no longer says KEEP", verdict)
    P.unhover()
  end,
}
