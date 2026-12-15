-- Plan cooldown names (FAL-517): a cooldown action is named "<recipe> on <character>" ("Mooncloth on Elowen"), too long
-- for the Item column at the smallest window and the largest text, where the list cut it ("Mooncloth on E..."). With a
-- cooldown in the table the rows are two lines tall and the Item column wraps the name, so the player reads the whole
-- name, in every language, without the tooltip. Runs in each locale (tests/release/run.lua LOCALIZED).

local function planView(P) return P.view().pages.goldmaking.planView end
local function plain(P, s) return P.Ids.plain(s or "") end

-- The saved data the three feeds read: Elowen's Mooncloth and Cassiel's transmutes are ready, Auctionator prices a
-- recipe Cassiel can learn from a Favor vendor far above its crate fill (the player holds two crates), and an item's
-- price at the other auction house has stood three times its home price for two weeks.
local FLIP, RECIPE, CRATE = "13464", 12958, 248704
local function feedData(P)
  P.game("Elowen's Mooncloth and Cassiel's transmutes are ready, the player holds crates, a Favor vendor sells a pricey recipe, "
    .. "and an item sells at three times its home price at the other auction house", function()
    local A, PG = P.A, P.PG
    local db = A.DB.Get()
    local now = time()
    for _, cds in pairs(db.cooldowns) do
      for _, cd in pairs(cds) do if cd.readyAt then cd.readyAt = now - 3600 end end
    end
    -- Cassiel holds no Arcanite: the transmute pays on its materials
    for _, inv in pairs(db.inv) do
      for _, where in ipairs({ "bags", "bank", "mail" }) do if inv[where] then inv[where][12360] = nil end end
    end
    -- Mooncloth sells fast: 35 a day leave its listings, of which DealMath reads 40% as sales (its listings fell by
    -- that much the days before, in Auctionator's history and in the add-on's own candles)
    local D, drop = PG.data, math.floor(35 / A.DealMath.MARKET_SHARE)
    local old, h = D.hist["14342"], {}
    for i, e in ipairs(old) do h[i] = { rawDay = e.rawDay, minSeen = e.minSeen, maxSeen = e.maxSeen, available = 84 + drop * (#old - i) } end
    D.hist["14342"] = h
    Auctionator.Database.db["14342"] = { m = D.cur["14342"] } -- the mock answers from its history, not from the stored entry
    local mday = A.Market.DayOf(now, A.Market.Day0())
    for day, c in pairs(db.candles["14342"] or {}) do c.a = 84 + drop * (mday - day) end
    A.History.Bump()
    -- the flip
    local days = db.candlesBW[FLIP]
    local today = A.Market.DayOf(now, A.Market.Day0())
    local home = days[today].c
    local hist = {}
    -- listings falling to 12: the market takes 2 a day, which is 5 a day off the listings (DealMath reads 40% of them)
    local drop = math.floor(2 / A.DealMath.MARKET_SHARE + 0.5)
    for ago = 14, 0, -1 do hist[today - ago] = { c = home * 3, a = 12 + drop * ago, n = 4 } end
    db.candlesBW[FLIP] = hist
    -- the crate: a recipe that costs 10 Merchant's Favor, priced far above the fill
    A.RecipeSources.RecordSeen(db, RECIPE, 1234, { name = "Favor Vendor", zone = "Town", currency = "Merchant's Favor", amount = 10 }, now)
    Auctionator.Database.db[tostring(RECIPE)] = { m = 300000 }
    PG.data.cur[tostring(RECIPE)] = 300000
    db.inv["Aldric-Normal"].bags[CRATE] = 2
    -- the two crates lie in the player's real bags, so a bag scan keeps them
    local bagInfo = C_Container.GetContainerItemInfo
    local slot
    for sl = 1, C_Container.GetContainerNumSlots(0) do if not bagInfo(0, sl) then slot = sl; break end end
    C_Container.GetContainerItemInfo = function(bag, sl)
      if bag == 0 and sl == slot then
        return { itemID = CRATE, stackCount = 2, quality = 2, isBound = false,
          hyperlink = "|cff1eff00|Hitem:" .. CRATE .. "::::::::80:::::|h[Waylaid Crate: Apprentice Parts]|h|r" }
      end
      return bagInfo(bag, sl)
    end
    -- A cooldown row abbreviates its name in the Item column like an item row does; the layout check lets a row cut a
    -- name it knows (the detail panel shows it whole), so it learns the two names the Plan builds.
    PG.itemNames = PG.itemNames or {}
    PG.itemNames["cd1"] = { name = "Mooncloth on Elowen" }
    PG.itemNames["cd2"] = { name = "Transmute: Arcanite on Cassiel" }
    A.Data.Changed()
  end)
  P.event("BAG_UPDATE_DELAYED")
end

return {
  name = "fal-517-plan-cooldown-names",
  title = "A cooldown's full name, recipe and character, is readable in the Plan's Item column at the smallest window and the largest text, in every language",
  covers = { "fal-517-plan-cooldown-names" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    feedData(P)
    P.step("the smallest window with the largest text: open the Plan")
    P.size(840, 498)
    P.textSize("largest")
    P.open("plan")
    P.wait(3)
    local pv = planView(P)
    local rows = {}
    for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
      local d = c.f.data
      if d and d.kind == "cooldown" then rows[#rows + 1] = { row = c.f, data = d } end
    end
    if not P.expect(#rows == 2, "the Plan shows both cooldown rows (" .. #rows .. ")") then return end
    P.look("plan cooldown rows at the smallest window")

    P.step("each cooldown's whole name is drawn: no cut, no ellipsis, inside its row")
    local rowH = pv.list.rowH
    for _, r in ipairs(rows) do
      local name = plain(P, r.data.itemName)
      local cell = r.row.cells[3] -- the Item column
      local fs = cell.fs
      local _, _, w, h = fs:GetRect()
      local lay = P.PG.textLayout(fs, w)
      local drawn = {}
      for _, ln in ipairs(lay.lines) do
        local s = {}
        for _, atom in ipairs(ln.atoms) do s[#s + 1] = atom.s or "" end
        drawn[#drawn + 1] = table.concat(s)
      end
      local shown = table.concat(drawn, " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
      P.expect(not lay.cut and #lay.lines <= 2, name .. ": the name is not cut (" .. #lay.lines .. " lines in " .. math.floor(w) .. " px: " .. shown .. ")")
      P.expect(not shown:find("...", 1, true), name .. ": no ellipsis in '" .. shown .. "'")
      P.expect(lay.h <= rowH, name .. ": its lines (" .. lay.h .. " px) fit the row (" .. rowH .. " px)")
      P.expect(h <= rowH, name .. ": the text box is inside the row")
      P.expect(lay.w <= w + 0.01, name .. ": the widest line (" .. math.ceil(lay.w) .. " px) fits the " .. math.floor(w) .. " px column")
      -- the text drawn is the whole name: the recipe and the character, in the language's own "<recipe> on <character>"
      P.expect(shown:gsub("%s", "") == name:gsub("%s", ""), name .. ": the lines read the whole name, not '" .. shown .. "'")
    end

    P.step("an item row among them keeps its name on one line when it fits")
    local one
    for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
      local d = c.f.data
      if d and not d.divider and d.kind ~= "cooldown" then one = c.f; break end
    end
    if P.expect(one, "the Plan lists another action") then P.expect(one.cells[3].fs:GetHeight() <= rowH, "its name is inside the row") end

    P.step("without a cooldown the rows are one line again")
    local tallH = pv.list.rowH
    P.click(pv.chips.cooldown)
    P.expect(pv.list.rowH < tallH, "turning the Cooldown chip off: rows " .. tallH .. " px, then " .. pv.list.rowH .. " px")
    P.click(pv.chips.cooldown)
    P.eq(pv.list.rowH, tallH, "and back to " .. tallH .. " px with the chip on")
  end,
}
