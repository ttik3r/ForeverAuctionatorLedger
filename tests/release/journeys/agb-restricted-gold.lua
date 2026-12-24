-- Gold booked in combat (the add-on restricted): a readable coin chat line is Loot, once, whether it comes during the
-- fight or just after the reconcile; and a save the old recorder wrote (a restricted line beside the loot that holds
-- the same coins, a whole-balance line from a 0 read at logout) is repaired at the next login.
local function lines(P)
  local got, n = {}, 0
  for _, r in ipairs(P.db().other) do
    got[r.kind .. ":" .. r.source] = (got[r.kind .. ":" .. r.source] or 0) + r.amount
    n = n + 1
  end
  return got, n
end

local U = "Unexplained (restricted)"

return {
  name = "agb-restricted-gold",
  title = "Coin looted in combat is one Loot line, and a save's restricted-gold double counts are repaired at login",
  covers = { "agb-restricted-gold" },
  features = { "What gets counted", "Activity" },
  boot = { data = "empty", pro = false },
  phases = { function(P)
    local A = P.A
    local HOLD = 2.5
    P.step("Finish first login")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()
    P.wait(10)

    P.step("Loot 2s 50c in combat: the coin chat line is Loot, the reconcile adds nothing")
    P.event("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    P.money(250)
    P.event("CHAT_MSG_MONEY", "You loot 2 Silver 50 Copper")
    P.event("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    P.wait(HOLD)
    local got = lines(P)
    P.eq(got["loot:Loot"], 250, "the coin is one Loot line")
    P.eq(got["other:" .. U], nil, "no Unexplained (restricted) line beside it")

    P.step("Loot 1s in combat, its chat line only after the reconcile: still one Loot line")
    P.event("ADDON_RESTRICTION_STATE_CHANGED", 0, 1)
    P.money(100)
    P.event("ADDON_RESTRICTION_STATE_CHANGED", 0, 0)
    P.wait(2.1)
    P.event("CHAT_MSG_MONEY", "You loot 1 Silver")
    P.wait(HOLD)
    got = lines(P)
    P.eq(got["loot:Loot"], 350, "the late coin is Loot")
    P.eq(got["other:" .. U], nil, "the reconcile line gave the coin up")

    P.step("A save from the old version: loot twins and a phantom whole-balance line")
    P.game("the old recorder saved them", function()
      local db, me = P.db(), A.Util.Char()
      local now = time()
      local function put(kind, amount, source, t)
        local r = A.DB.Stamp({ kind = kind, amount = amount, source = source, t = t })
        r.char = me
        db.other[#db.other + 1] = r
        return r
      end
      put("other", 400, U, now - 7200)
      put("loot", 400, "Loot", now - 7200 + 1)
      local day = A.Wallet.DayOf(now) - 5
      local t = day * 86400 + 3600
      db.gold[me] = db.gold[me] or {}
      db.gold[me][day - 1], db.gold[me][day] = 730000, 260000
      put("quest", 90000, "Quest", t - 1800)
      put("other", -815000, U, t)
      put("trainer", -100000, "Training", t + 100)
      db.sessions[#db.sessions + 1] = { char = me, start = t - 3000, stop = t + 25, seen = t + 25, zones = {} }
      db.applied.restrictedGold, db.restrictedGoldFixed = nil, nil
    end)
  end, function(P)
    P.step("After the reload: the twin is gone and the phantom line is what the wallet shows")
    P.eq(P.db().restrictedGoldFixed, true, "the login repair ran")
    local twin, phantom = false, nil
    for _, r in ipairs(P.db().other) do
      if r.source == U and r.amount == 400 then twin = true end
      if r.source == U and r.amount < -100000 then phantom = r.amount end
    end
    P.eq(twin, false, "the restricted line the loot holds twice is gone")
    P.eq(phantom, -460000, "the whole-balance line shrank to the day's wallet change less the other flows")
    P.open("activity")
    P.click(P.view().pages.activity.viewButtons.other)
    P.look("Other activity after the restricted-gold repair")
  end },
}
