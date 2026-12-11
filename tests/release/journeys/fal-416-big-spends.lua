-- Big spends keep their own names (FAL-416): a dual spec bought at the class trainer is Dual spec, a mount bought from a
-- vendor is Mount, and a respec or a mount bought while the add-on is restricted (still in combat) keeps its name
-- instead of landing in Unexplained (restricted).
local RAM, RAM_PRICE = 5872, 800000 -- a ram from the mountain vendor, 80g
local DUAL = 500000 -- 50g

local function lines(P)
  local got = {}
  for _, r in ipairs(P.db().other) do got[r.kind .. ":" .. r.source] = (got[r.kind .. ":" .. r.source] or 0) + r.amount end
  return got
end

return {
  name = "fal-416-big-spends",
  title = "A dual spec, a respec and a mount show under their own names in Activity > Other, also bought in combat",
  covers = { "fal-416-big-spends" },
  features = { "What gets counted", "Activity" },
  boot = { data = "empty", pro = false },
  run = function(P)
    local A = P.A
    local start = GetMoney()
    local HOLD = 2.5 -- the recorder waits 2 s for a record that explains a change
    local groups = 1
    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()
    P.game("the character has one talent spec", function()
      GetNumTalentGroups = function() return groups end
      local name = UnitName
      UnitName = function(unit) if unit == "npc" then return "Zorvash Hellmane" end return name(unit) end
    end)
    P.event("PLAYER_TALENT_UPDATE")
    P.wait(10) -- what the talents report just after login is the baseline

    P.step("Buy a dual spec at the class trainer: the dialog names its cost, the gold leaves, a second spec appears")
    P.event("GOSSIP_SHOW")
    P.event("GOSSIP_CONFIRM", 52113, "Purchase a Dual Talent Specialization?", DUAL)
    P.money(-DUAL)
    P.game("the second talent spec is learned", function() groups = 2 end)
    P.event("PLAYER_TALENT_UPDATE")
    P.event("GOSSIP_CLOSED")
    P.wait(HOLD)
    P.eq(lines(P)["other:Dual spec"], -DUAL, "the 50g is one Dual spec line")

    P.step("Pull a mob, and reset talents at the trainer while still in combat")
    P.event("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    P.event("CONFIRM_TALENT_WIPE", 30000)
    P.money(-30000)
    P.event("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    P.wait(HOLD)
    P.eq(lines(P)["respec:Talent respec"], -30000, "the 3g reset is a Talent respec, not Unexplained (restricted)")

    P.step("Buy a ram from the mountain vendor while still in combat")
    P.game("the game knows the ram: item class Miscellaneous, Mount", function()
      local info, nameOf, instant = C_Item.GetItemInfo, C_Item.GetItemNameByID, C_Item.GetItemInfoInstant
      C_Item.GetItemInfo = function(x, ...)
        if x == RAM then return "Brown Ram", "|cff0070dd|Hitem:5872::::::::|h[Brown Ram]|h|r", 3 end
        return info(x, ...)
      end
      C_Item.GetItemNameByID = function(x) if x == RAM then return "Brown Ram" end return nameOf(x) end
      C_Item.GetItemInfoInstant = function(x)
        if x == RAM then return RAM, "Miscellaneous", "Mount", "", 132248, 15, 5 end
        return instant(x)
      end
    end)
    P.vendor.open { stock = { { id = RAM, price = RAM_PRICE } } }
    P.event("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    P.vendor.buy(1)
    P.wait(0.5)
    P.event("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    P.wait(HOLD)
    P.vendor.close()
    local got = lines(P)
    P.eq(got["other:Mount: Brown Ram"], -RAM_PRICE, "the 80g ram is a Mount line")
    P.eq(got["other:Unexplained (restricted)"], nil, "nothing is left Unexplained (restricted)")
    P.eq(GetMoney() - start, -DUAL - 30000 - RAM_PRICE, "the wallet moved by the three purchases")

    P.step("Read the lines in Activity > Other and on the Ledger")
    P.open("activity")
    P.click(P.view().pages.activity.viewButtons.other)
    P.see("Dual spec")
    P.see("Mount: Brown Ram")
    P.see("Talent respec")
    P.look("Other activity with named big spends")
    local net = 0
    for _, r in ipairs(A.Other.Rows(P.db(), nil, nil, time())) do net = net + r.amount end
    P.eq(net, -DUAL - 30000 - RAM_PRICE, "Activity counts every purchase once in the Other net")
    P.open("ledger")
    P.see("WHERE GOLD CAME FROM")
    P.look("Ledger with named big spends")
  end,
}
