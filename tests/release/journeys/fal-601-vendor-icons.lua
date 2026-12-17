-- Vendor lines show their item (FAL-601): what a player buys or sells at a merchant reads in Recent activity and in
-- Activity > Other as an auction row does, with the item's icon, its name in the quality colour and its count in its own
-- place. A line saved before the add-on kept the item finds it by the name when the client or the trade history knows it;
-- a line whose name nothing knows has the question mark, as an auction line does. A quest or a trainer line is no item.
local SILK, UNKNOWN = 4306, "Zork Unknown Trinket"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark" -- an item the add-on cannot name yet

-- The Recent activity row that reads `text`, if one is on screen.
local function recentRow(P, text)
  for _, r in ipairs(P.view().pages.ledger.recentRows) do
    if r:IsVisible() and r.e and P.Ids.plain(r.name:GetText() or "") == text then return r end
  end
end

-- The Activity > Other row whose source text is `source`, and a cell of it by column key.
local function otherRow(P, source)
  local list = P.view().pages.activity.other.list
  for _, c in ipairs(P.all({ within = list.frame })) do
    if c.f.data and c.f.data.source == source then return c.f, list end
  end
end
local function cellOf(list, row, key)
  for i, col in ipairs(list.columns) do if col.key == key then return row.cells[i] end end
end

local function iconOf(id) return "fileid:" .. C_Item.GetItemIconByID(id) end

return {
  name = "fal-601-vendor-icons",
  title = "A player who buys and sells at a merchant sees each item's icon, name and count in Recent activity and in Activity > Other",
  covers = { "fal-601-vendor-icons" },
  features = { "Activity" },
  boot = { data = "empty", pro = false },
  run = function(P)
    local A = P.A
    local LINEN = 2589
    local runeID = C_Container.GetContainerItemInfo(0, 1).itemID -- the stack the player sells

    P.step("Visit a merchant: buy a pack of five linen cloth and sell a stack of runecloth")
    P.escape()
    P.vendor.open { stock = { { id = LINEN, price = 250, count = 5 } } }
    P.vendor.buy(1)
    P.vendor.sell(0, 1)
    P.vendor.close()
    local bought, sold
    for _, r in ipairs(P.db().other) do
      if r.source == "Linen Cloth \195\151 5" then bought = r end
      if r.source == "Runecloth \195\151 38" then sold = r end
    end
    if P.expect(bought and sold, "the purchase and the sale are two lines of the Other history") then
      P.eq(bought.itemID, LINEN, "the purchase keeps the item's id")
      P.eq(bought.itemCount, 5, "the purchase keeps the count")
      P.eq(sold.itemID, runeID, "the sale keeps the item's id")
      P.eq(sold.itemCount, 38, "the sale keeps the count")
    end

    P.step("A save from before this change has vendor lines with no item id: one named for an item the client knows, one nobody knows")
    P.game("older vendor lines", function()
      local db = P.db()
      local at = time() - 30
      db.other[#db.other + 1] = { id = A.DB.NextId(), t = at, char = A.Util.Char(), kind = "vendor", amount = -400,
        source = C_Item.GetItemNameByID(SILK) .. " \195\151 3" }
      db.other[#db.other + 1] = { id = A.DB.NextId(), t = at - 5, char = A.Util.Char(), kind = "vendor", amount = -90,
        source = UNKNOWN .. " \195\151 4" }
      db.other[#db.other + 1] = { id = A.DB.NextId(), t = at - 6, char = A.Util.Char(), kind = "quest", amount = 500, source = "The Last Beacon" }
      db.other[#db.other + 1] = { id = A.DB.NextId(), t = at - 7, char = A.Util.Char(), kind = "trainer", amount = -200, source = "Herbalism" }
      A.Data.Changed()
    end)

    P.step("Recent activity on the Ledger shows the item with its icon, name and count")
    P.open("ledger")
    P.wait(1)
    local silkName = C_Item.GetItemNameByID(SILK)
    local want = { { "Linen Cloth", LINEN, 5 }, { "Runecloth", runeID, 38 }, { silkName, SILK, 3 } }
    for _, w in ipairs(want) do
      local row = recentRow(P, w[1])
      if P.expect(row, "Recent activity has a row reading " .. w[1]) then
        P.expect(row.icon:IsVisible() and row.icon.tex:GetTexture() == iconOf(w[2]), w[1] .. ": the icon is the item's")
        P.eq(P.Ids.plain(row.qty:GetText() or ""), "x" .. w[3], w[1] .. ": the count has its own place")
      end
    end
    local lost = recentRow(P, UNKNOWN)
    if P.expect(lost, "the line nobody knows is listed by its name, the count out of it") then
      P.expect(lost.icon:IsVisible() and lost.icon.tex:GetTexture() == QUESTION, "the line nobody knows has the question mark for an icon")
      P.eq(P.Ids.plain(lost.qty:GetText() or ""), "x4", "the line nobody knows has its count")
    end
    for _, text in ipairs({ "The Last Beacon", "Herbalism" }) do
      local row = recentRow(P, text)
      if P.expect(row, "Recent activity has the " .. text .. " line") then
        P.expect(not row.icon:IsVisible(), text .. ": a line that is no item has no icon")
        P.eq(row.qty:GetText() or "", "", text .. ": and no count")
      end
    end
    P.look("Recent activity after a visit to the merchant")

    P.step("Activity > Other shows the same lines, the count in the Qty column")
    P.open("activity")
    P.click(P.view().pages.activity.viewButtons.other)
    for _, w in ipairs({ { "Linen Cloth \195\151 5", LINEN, "5" }, { "Runecloth \195\151 38", runeID, "38" },
        { silkName .. " \195\151 3", SILK, "3" } }) do
      local row, list = otherRow(P, w[1])
      if P.expect(row, "Activity > Other lists " .. w[1]) then
        local source = cellOf(list, row, "source")
        P.expect(source.icon:IsVisible() and source.icon.tex:GetTexture() == iconOf(w[2]), w[1] .. ": the icon is the item's")
        P.expect(not P.Ids.plain(source.fs:GetText() or ""):find("\195\151", 1, true), w[1] .. ": the name has no count in it")
        P.eq(P.Ids.plain(cellOf(list, row, "qty").fs:GetText() or ""), w[3], w[1] .. ": the Qty column has the count")
      end
    end
    local row, list = otherRow(P, UNKNOWN .. " \195\151 4")
    if P.expect(row, "Activity > Other lists the line nobody knows") then
      local source = cellOf(list, row, "source")
      P.expect(source.icon:IsVisible() and source.icon.tex:GetTexture() == QUESTION, "the line nobody knows has the question mark for an icon")
      P.eq(P.Ids.plain(source.fs:GetText() or ""), UNKNOWN, "the line nobody knows reads as its name, the count out of it")
      P.eq(P.Ids.plain(cellOf(list, row, "qty").fs:GetText() or ""), "4", "the line nobody knows has its count")
    end
    for _, text in ipairs({ "The Last Beacon", "Herbalism" }) do
      local qrow, qlist = otherRow(P, text)
      if P.expect(qrow, "Activity > Other lists the " .. text .. " line") then
        local source = cellOf(qlist, qrow, "source")
        P.expect(not source.icon:IsVisible(), text .. ": a line that is no item has no icon")
        P.eq(P.Ids.plain(cellOf(qlist, qrow, "qty").fs:GetText() or ""), "", text .. ": and no count")
      end
    end
    P.look("Other activity after a visit to the merchant")
  end,
}
