local function other(P)
  P.open("activity")
  P.click(P.view().pages.activity.viewButtons.other)
  P.look("Other activity")
end

local function rows(P, expected)
  local got, sum, want = {}, 0, 0
  for _, r in ipairs(P.db().other) do
    local key = r.kind .. ":" .. r.source
    got[key] = (got[key] or 0) + r.amount
    sum = sum + r.amount
  end
  for key, amount in pairs(expected) do
    P.eq(got[key], amount, key .. " is recorded with the right amount")
    want = want + amount
  end
  P.eq(sum, want, "the amounts add up without dropping or double-counting gold")
end

return {
  {
    name = "vendor-and-repairs",
    title = "Fast vendor sales retain their amounts and small repairs group as repairs",
    covers = { "fal-310-repairs", "fal-310-vendor-batches" },
    features = { "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local money = GetMoney()
      P.step("Rapidly sell two stacks before the server sends the balance")
      P.escape()
      P.vendor.open { repair = 2450, batch = true, stock = { { id = 2589, price = 250, count = 5 } } }
      P.vendor.sell(0, 1) -- Runecloth × 38 at 250c
      P.vendor.sell(0, 3) -- Linen Cloth × 60 at 13c
      P.vendor.flush(17) -- another unnamed copper gain arrives with this balance update
      P.eq(GetMoney() - money, 9500 + 780 + 17, "the vendor pays for both stacks and the balance includes the extra gain")
      P.eq(C_Container.GetContainerItemInfo(0, 1), nil, "the sold runecloth left its slot")
      P.eq(C_Item.GetItemCount(2589), 20, "the other linen stack is still carried")
      P.step("Repair a damaged item and then the remaining gear")
      P.vendor.repair(675) -- the equipment repair does not use the RepairAllItems API
      P.vendor.repair()
      P.eq(money + 9500 + 780 + 17 - GetMoney(), 2450, "both repairs are paid once")
      P.step("Buy a pack of cloth at the repair merchant")
      local beforeBuy = GetMoney()
      P.vendor.buy(1)
      P.eq(GetMoney(), beforeBuy - 250, "the pack price is charged once")
      P.eq(C_Item.GetItemCount(2589), 25, "the purchased cloth goes into the bags")
      P.vendor.close()
      other(P)
      P.see("Runecloth × 38")
      P.see("Linen Cloth × 60")
      P.see("Linen Cloth × 5")
      P.see("Repair × 2")
      rows(P, { ["vendor:Runecloth × 38"] = 9500, ["vendor:Linen Cloth × 60"] = 780, ["vendor:Vendor"] = 17,
        ["vendor:Linen Cloth × 5"] = -250, ["repair:Repair"] = -2450 })
      P.eq(#P.db().other, 6, "four vendor lines and two repair records, grouped into one repair row")
      P.open("ledger")
      P.see("WHERE GOLD CAME FROM")
      P.look("Ledger after visiting a vendor")
    end,
  },
  {
    name = "loot-and-quest-gold",
    title = "Activity names looted sources and quests already removed from the log",
    covers = { "fal-310-loot-sources", "fal-310-quest-titles" },
    features = { "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      P.step("Loot a corpse and a chest, then receive loot without a source")
      P.loot.open(235, "Ashen Crawler", "Creature")
      P.loot.take()
      P.loot.close()
      P.loot.open(420, "Battered Lockbox", "GameObject")
      P.loot.take()
      P.loot.close()
      P.wait(2)
      P.loot.receive(531)
      P.step("Turn in quests after their log entries disappeared")
      P.quest.accept(101, "The Last Beacon")
      P.quest.turnIn(101, 829)
      P.quest.reward(102, "The Lantern Watch", 0)
      P.quest.turnIn(102, 2114)
      other(P)
      for _, name in ipairs({ "Ashen Crawler", "Battered Lockbox", "The Last Beacon", "The Lantern Watch" }) do P.see(name) end
      rows(P, { ["loot:Ashen Crawler"] = 235, ["loot:Battered Lockbox"] = 420, ["loot:Loot"] = 531,
        ["quest:The Last Beacon"] = 829, ["quest:The Lantern Watch"] = 2114 })
      P.eq(#P.db().other, 5, "one row for each loot and quest action")
    end,
  },
}
