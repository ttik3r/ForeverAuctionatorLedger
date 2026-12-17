-- Sales linked to a posting that is not theirs (the old matcher took the oldest open posting that held the units, at any
-- price) are moved to the posting they came from at the next login; a sale that fits its posting is left alone, and no
-- gold changes.

local NAME, ID = "Relink Test Linen", 2589
local HOURS = { [1] = 2, [2] = 8, [3] = 24 }

return {
  name = "fal-582-sale-links",
  title = "A save with sales on the wrong postings: the login repair moves each to its posting and leaves the right ones",
  covers = { "fal-582-sale-links" },
  features = { "What gets counted", "Activity" },
  boot = { data = "empty", pro = false },
  phases = { function(P)
    local A = P.A
    P.step("Finish first login")
    P.wait(3.5)
    P.click("Skip setup")

    P.game("the saved records hold a posting that two sales sit on, a sale on a stale posting at another price, and a "
      .. "partial sale that is right", function()
      local db, U = P.db(), A.Util
      local char, house = U.Char(), U.House()
      local day = time() - 6 * 86400
      local function post(t, qty, unit, extra)
        local p = { id = A.DB.NextId(), t = t, house = house, char = char, itemID = ID, itemName = NAME, qty = qty, remaining = qty,
          unit = unit, deposit = qty * 2, duration = 2, state = "open", ah = "faction" }
        for k, v in pairs(extra or {}) do p[k] = v end
        db.postings[p.id] = p
        return p
      end
      local function sale(p, qty, unit, t, extra)
        local s = { id = A.DB.NextId(), t = t, itemID = ID, itemName = NAME, qty = qty, gross = qty * unit,
          cut = math.floor(qty * unit * 0.05), depositBack = qty * 2, char = char, house = house, ah = "faction", postingId = p.id }
        for k, v in pairs(extra or {}) do s[k] = v end
        db.sales[#db.sales + 1] = s
        return s
      end
      local function sold(p, qty, t)
        p.remaining, p.soldQty = p.remaining - qty, (p.soldQty or 0) + qty
        if p.remaining <= 0 then p.state, p.endT = "sold", math.min(t, p.t + HOURS[p.duration] * 3600) end
      end
      -- 4 at 329 sold; 2 at 503 sold from another posting that closed with no sale, yet the sale was linked to the first
      local a = post(day, 4, 329); sold(a, 4, a.t + 3600); sale(a, 4, 329, a.t + 3600)
      local b = post(day + 25 * 3600, 2, 503); sold(b, 2, b.t + 3600)
      local s2 = sale(a, 2, 503, a.t + 8 * 3600, { mailT = b.t + 3 * 3600 })
      -- 6 at 188 sold from a posting made a day later; the sale went to an older open posting of 10 at 130
      local old = post(day + 3 * 3600, 10, 130)
      local new = post(day + 2 * 86400, 6, 188)
      sale(old, 6, 188, new.t + 3 * 3600); sold(old, 6, new.t + 3 * 3600)
      -- 5 of 20 at 250 sold at 250: a partial sale, right as it is
      local part = post(day + 3 * 86400, 20, 250, { duration = 3 }); sold(part, 5, part.t + 3600); sale(part, 5, 250, part.t + 3600)
      A.Data.Changed()
      db.applied.saleLinks = nil -- the repair has not run on this save yet
    end)
  end, function(P)
    P.step("After the reload: the sales are on their postings")
    local db = P.db()
    P.eq(db.applied.saleLinks, true, "the login repair ran")
    local by, posts = {}, {}
    for _, s in ipairs(db.sales) do by[s.gross] = s end
    for _, p in pairs(db.postings) do posts[p.qty .. "@" .. p.unit] = p end
    local s1, s2, s3, s4 = by[4 * 329], by[2 * 503], by[6 * 188], by[5 * 250]
    local a, b, old, new, part = posts["4@329"], posts["2@503"], posts["10@130"], posts["6@188"], posts["20@250"]
    P.eq(s1.postingId, a.id, "the sale that fills its posting stays on it")
    P.eq(s2.postingId, b.id, "the second sale moves to the posting at its price")
    P.eq(b.state, "sold", "that posting is closed as sold")
    P.eq(b.soldQty, 2, "with its two units sold")
    P.eq(s3.postingId, new.id, "the sale at 188 moves off the older posting at 130")
    P.eq(new.state, "sold", "the posting it came from is closed as sold")
    P.eq(old.state, "open", "the older posting is open again")
    P.eq(old.remaining, 10, "with all its units back")
    P.eq(old.soldQty, nil, "and nothing sold")
    P.eq(s4.postingId, part.id, "a partial sale at its posting's price is left alone")
    P.eq(part.remaining, 15, "and the posting keeps its 15 units")
    P.eq(s2.gross, 2 * 503, "no sale's gold changes")
    P.eq(s2.t - b.t, 3 * 3600, "the sale is dated by its mail again, no longer cut back to the wrong posting's end")
    P.eq(s2.mailT, nil, "so it needs no separate mail time")

    P.step("Activity lists the sales")
    P.open("activity")
    P.click(P.view().pages.activity.viewButtons.ah)
    P.see(NAME)
    P.look("Activity after the login repair of the sale links")
  end },
}
