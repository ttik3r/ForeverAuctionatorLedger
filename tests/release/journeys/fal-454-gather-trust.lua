-- Farming's 7d and Confidence (FAL-454): What to gather and Materials show each item's price change over the last week
-- and how far its gold a day can be trusted, the reasons are in the row's tooltip, a low-confidence row is dimmed and
-- never hidden, the rank stays by gold a day, and the figures follow a new scan and a new day.
local SPELL_HERB = 2366 -- Herb Gathering
local DREAMFOIL, SANSAM, SILVERSAGE = 13463, 13464, 13465
local CH = { DREAMFOIL, SANSAM, SILVERSAGE }

local function plain(P, s) return P.Ids.plain(s or "") end

-- What the client says while the player loots a herb node: the zone, the loot window's slots and the node.
local function lootClient(P)
  local win = { items = {} }
  P.game("the client reports the zone and the loot window the player has", function()
    GetRealZoneText = function() return win.zone end
    GetSubZoneText = function() return win.sub end
    IsInInstance = function() return false end
    GetNumLootItems = function() return #win.items end
    GetLootSlotType = function() return 1 end
    GetLootSourceInfo = function() return win.guid, 1 end
    GetLootSlotLink = function(i) local id = win.items[i][1]; return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(id, C_Item.GetItemNameByID(id)) end
    GetLootSlotInfo = function(i) return nil, C_Item.GetItemNameByID(win.items[i][1]), win.items[i][2] end
  end)
  return function(w)
    win.zone, win.sub, win.items = w.zone, w.sub or "", w.items
    win.guid = "GameObject-0-0-0-0-" .. w.id .. "-" .. w.n
    P.event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", SPELL_HERB)
    P.event("LOOT_READY")
    for i = 1, #w.items do P.event("LOOT_SLOT_CLEARED", i) end
    P.event("LOOT_CLOSED")
    P.wait(w.after or 1)
  end
end

-- Auctionator's price data for one herb, as its database holds it: a close a day (the day's low and high) and the
-- quantity listed, oldest first, the last on today.
local function setPrices(P, id, closes, avail)
  local D, key = P.PG.data, tostring(id)
  local today, h = D.today(), {}
  for i, c in ipairs(closes) do h[i] = { rawDay = today - (#closes - i), minSeen = c, maxSeen = c, available = avail[i] } end
  D.hist[key], D.cur[key] = h, closes[#closes]
  Auctionator.Database.db[key].m = closes[#closes]
  P.A.History.Bump()
end

-- The change of the price over the last 7 days as the list should read it: the least-squares slope of the daily close
-- over the days from today - 6, per day, over the 7 days' median close, times 6; nil under 3 priced days.
local function weekChange(closes, today, lastDay)
  local from, xs, ys = today - 6, {}, {}
  for i, c in ipairs(closes) do
    local day = lastDay - (#closes - i)
    if day >= from and day <= today then xs[#xs + 1] = day - from; ys[#ys + 1] = c end
  end
  local n = #xs
  if n < 3 then return nil end
  local sx, sy, sxx, sxy = 0, 0, 0, 0
  for i = 1, n do sx, sy, sxx, sxy = sx + xs[i], sy + ys[i], sxx + xs[i] ^ 2, sxy + xs[i] * ys[i] end
  local sorted = { unpack(ys) }
  table.sort(sorted)
  local med = n % 2 == 1 and sorted[(n + 1) / 2] or (sorted[n / 2] + sorted[n / 2 + 1]) / 2
  return (n * sxy - sx * sy) / (n * sxx - sx * sx) * 6 / med
end
local function signed(v)
  local p = math.floor(math.abs(v) * 100 + 0.5)
  if p == 0 then return "0%" end
  return (v > 0 and "+" or "-") .. p .. "%"
end

-- The rows of a list as drawn, top to bottom: { data, cells (raw text by column key), top, frame }.
local function rowsOf(list)
  local out = {}
  list.scrollBox:ForEachFrame(function(row)
    if row.data and row:IsVisible() and row.data.itemID then
      local cells = {}
      for i, c in ipairs(row.cells or {}) do if c.fs and c.fs:IsVisible() then cells[list.columns[i].key] = c.fs:GetText() or "" end end
      out[#out + 1] = { top = row:GetTop(), data = row.data, cells = cells, frame = row }
    end
  end)
  table.sort(out, function(a, b) return a.top > b.top end)
  return out
end
local function rowOf(list, id)
  for _, r in ipairs(rowsOf(list)) do if r.data.itemID == id then return r end end
end
-- The row of an item in a long list: the player turns the wheel down the list until it is on screen.
local function scrollTo(P, list, id)
  for _ = 1, 40 do
    local r = rowOf(list, id)
    if r then return r end
    P.wheel(list.frame, -3)
  end
  return rowOf(list, id)
end

return {
  name = "fal-454-gather-trust",
  title = "A player reads the 7d trend and Confidence of What to gather and Materials, hovers a row for the reasons, and sees them follow a scan and a new day",
  covers = { "fal-454-gather-trust", "fal-454-gather-memo" },
  features = { "What gets counted" },
  boot = { pro = false, data = "empty", size = "1300x700" },
  run = function(P)
    local A = P.A
    local S = A.UI.Skin
    local color = function(name) return S.Color("x", name):match("^(|c%x+)") end
    local GREEN, RED, DIM = color("green"), color("red"), color("dim")
    local loot = lootClient(P)
    local today = P.PG.data.today()

    -- Dreamfoil: a month of steady prices and brisk sales, up 3% a day this week. Mountain Silversage: a month, selling
    -- slowly, down 3% a day this week. Golden Sansam: only the last three days, dear and brisk.
    local series = {}
    local function steady(base, rate, step, listed)
      local closes, avail = {}, {}
      for i = 1, 30 do
        closes[i] = i <= 23 and base or math.floor(base * (1 + rate) ^ (i - 23) + 0.5)
        avail[i] = listed - step * i
      end
      return closes, avail
    end
    series[DREAMFOIL] = { steady(5000, 0.03, 12, 800) }
    series[SILVERSAGE] = { steady(3000, -0.03, 2, 130) }
    series[SANSAM] = { { 9500, 9000, 8500 }, { 900, 880, 860 } }

    P.step("the player gathers the three herbs in Felwood, and the Auction House prices them")
    for i, id in ipairs(CH) do
      loot { zone = "Felwood", sub = "Jadefire Glen", id = 176583 + i, n = i, items = { { id, 2 } }, after = 30 }
    end
    P.game("Auctionator holds these prices", function()
      for _, id in ipairs(CH) do setPrices(P, id, series[id][1], series[id][2]) end
    end)

    P.step("open What to gather in Felwood")
    P.open("farming")
    local fp = P.view().pages.farming
    local function placeRow()
      local hit
      fp.places.scrollBox:ForEachFrame(function(row)
        if row.data and row:IsVisible() then
          for _, c in ipairs(row.cells or {}) do
            if c.fs and plain(P, c.fs:GetText()) == "Felwood" then hit = row end
          end
        end
      end)
      return hit
    end
    local felwood = placeRow()
    if not P.expect(felwood, "Felwood is listed among the places") then return end
    P.click(felwood)
    P.click({ text = "What to gather" })
    local what = fp.detailLists.what
    if not P.expect(what.frame:IsVisible(), "the What to gather tab is shown") then return end
    local cols = {}
    for i, col in ipairs(what.columns) do cols[col.key] = i end
    P.expect(cols.trend and cols.conf and not what.off[cols.trend] and not what.off[cols.conf], "the list has its 7d and Confidence columns")
    P.see("7D"); P.see("CONFIDENCE")

    P.step("each row reads its week's change, its confidence, and the list stays by gold a day")
    local want = {
      [DREAMFOIL] = { conf = "high", trend = weekChange(series[DREAMFOIL][1], today, today), color = GREEN },
      [SILVERSAGE] = { conf = "medium", trend = weekChange(series[SILVERSAGE][1], today, today), color = RED },
      [SANSAM] = { conf = "low", trend = weekChange(series[SANSAM][1], today, today), dim = true },
    }
    P.expect(want[DREAMFOIL].trend > 0.1 and want[SILVERSAGE].trend < -0.1, "the test prices rise and fall by over 10% in the week")
    local function read(list)
      local rows = rowsOf(list)
      local seen = {}
      for _, r in ipairs(rows) do seen[r.data.itemID] = r end
      for _, id in ipairs(CH) do
        local w, r, name = want[id], seen[id], C_Item.GetItemNameByID(id)
        if P.expect(r, name .. " is listed" .. (w.dim and ", though its confidence is low" or "")) then
          P.eq(plain(P, r.cells.conf), w.conf, name .. "'s confidence")
          P.eq(plain(P, r.cells.trend), signed(w.trend), name .. "'s 7d change")
          if w.color then P.eq(r.cells.trend:sub(1, #w.color), w.color, name .. "'s 7d change is " .. (w.color == GREEN and "green up" or "red down")) end
          if w.dim then
            for _, key in ipairs({ "item", "price", "trend", "gold" }) do
              P.eq(r.cells[key]:sub(1, #DIM), DIM, name .. "'s " .. key .. " is dimmed")
            end
          else
            P.expect(r.cells.item:sub(1, #DIM) ~= DIM and r.cells.price:sub(1, #DIM) ~= DIM, name .. " is not dimmed")
          end
        end
      end
      return rows
    end
    local rows = read(what)
    P.eq(#rows, 3, "all three herbs are listed, none hidden")
    for i = 2, #rows do
      P.expect(rows[i - 1].data.gold >= rows[i].data.gold, "the list is in order of gold a day, whatever the confidence", rows[i - 1].data.gold .. " then " .. rows[i].data.gold)
    end
    P.eq(rows[1].data.itemID, SANSAM, "the dear, brisk, thinly known herb ranks first although it is low confidence")
    P.look("Farming > Gathering > What to gather")

    P.step("hover a row for the reasons")
    local function tipOf(list, id) return P.hover(rowOf(list, id).frame) end
    local tip = tipOf(what, SANSAM)
    P.expect(tip and tip:find("Confidence", 1, true) and tip:find("3 of the last 30 days have a price", 1, true), "Golden Sansam's tooltip says only 3 days have a price", tip)
    P.expect(tip and tip:find("dimmed", 1, true), "and that the row is dimmed", tip)
    tip = tipOf(what, DREAMFOIL)
    P.expect(tip and tip:find("30 of the last 30 days have a price", 1, true), "Dreamfoil's tooltip counts 30 days with a price", tip)
    P.expect(tip and tip:find("Steady price", 1, true) and tip:find("Sells 12.0 a day", 1, true), "and says its price is steady and it sells 12 a day", tip)
    tip = tipOf(what, SILVERSAGE)
    P.expect(tip and tip:find("Sells slowly: 2.0 a day", 1, true), "Mountain Silversage's tooltip says it sells slowly", tip)
    P.unhover()

    P.step("a new scan brings new prices: the 7d and Confidence follow, the loot is the same")
    local lootCount = #P.db().loot
    P.game("the scan finds Dreamfoil 20% up on a week ago and falling back, and Golden Sansam with a month of history", function()
      local closes, avail = steady(5000, 0, 12, 800)
      closes[24] = 6000 -- 6 days ago the price was higher; since then flat
      for i = 25, 30 do closes[i] = 5000 end
      series[DREAMFOIL] = { closes, avail }
      setPrices(P, DREAMFOIL, closes, avail)
      local c2, a2 = steady(9000, 0.0, 15, 800)
      series[SANSAM] = { c2, a2 }
      setPrices(P, SANSAM, c2, a2)
    end)
    P.scan()
    want[DREAMFOIL] = { conf = "medium", trend = weekChange(series[DREAMFOIL][1], today, today), color = RED }
    want[SANSAM] = { conf = "high", trend = weekChange(series[SANSAM][1], today, today) or 0 }
    P.expect(want[DREAMFOIL].trend < -0.1, "the new Dreamfoil prices fell over 10% in the week")
    -- the player looks at the list again: another tab and back
    P.click({ text = "Items got" })
    P.click({ text = "What to gather" })
    read(what)
    P.eq(#P.db().loot, lootCount, "the loot records did not change")
    P.look("What to gather after a scan")

    P.step("Materials shows the same two columns and sorts by confidence")
    P.click("Materials")
    P.eq(fp.view, "materials", "Materials is shown")
    P.see("7D"); P.see("CONFIDENCE")
    local mat = fp.materials
    local mrow = scrollTo(P, mat, SANSAM)
    if P.expect(mrow, "Golden Sansam is a row of Materials") then
      P.eq(plain(P, mrow.cells.conf), "high", "Materials reads Golden Sansam's confidence")
      P.eq(plain(P, mrow.cells.trend), signed(want[SANSAM].trend), "and its 7d change")
      local tip = P.hover(mrow.frame)
      P.expect(tip and tip:find("30 of the last 30 days have a price", 1, true), "its tooltip lists the reasons", tip)
      P.unhover()
    end
    local dream = scrollTo(P, mat, DREAMFOIL)
    if P.expect(dream, "Dreamfoil is a row of Materials") then
      P.eq(plain(P, dream.cells.conf), "medium", "Materials reads Dreamfoil's confidence")
      P.eq(plain(P, dream.cells.trend), signed(want[DREAMFOIL].trend), "and its 7d change")
      P.eq(dream.cells.trend:sub(1, #RED), RED, "a fall is red")
    end
    for _, r in ipairs(fp.mRows) do
      P.expect(r.conf == "high" or r.conf == "medium" or r.conf == "low", "every material has a confidence", tostring(r.conf))
    end
    for i, col in ipairs(mat.columns) do
      if col.key == "conf" then P.click(mat.headers[i]) end
    end
    P.eq(mat.sortKey, "conf", "the Confidence header sorts Materials")
    local up, down = true, true
    for i = 2, #fp.mRows do
      if fp.mRows[i].confRank > fp.mRows[i - 1].confRank then down = false end
      if fp.mRows[i].confRank < fp.mRows[i - 1].confRank then up = false end
    end
    P.expect(up or down, "the rows run in order of confidence")
    P.look("Farming > Materials with Confidence")

    P.step("a new day: the week moves on and What to gather reads the figures again")
    P.click("Gathering")
    P.click({ text = "What to gather" })
    local before = plain(P, rowOf(what, DREAMFOIL).cells.trend)
    P.eq(before, signed(want[DREAMFOIL].trend), "before midnight Dreamfoil shows its fall")
    P.nextDay()
    -- the day that dropped out of the week was the one with the higher price: the rest are flat
    local flat = weekChange(series[DREAMFOIL][1], today + 1, today)
    P.eq(flat, 0, "the test's prices are flat in the window of the new day")
    P.click({ text = "Items got" })
    P.click({ text = "What to gather" })
    local row = rowOf(what, DREAMFOIL)
    P.eq(plain(P, row.cells.trend), "0%", "Dreamfoil's 7d follows the new day")
    P.eq(plain(P, row.cells.conf), "high", "and its confidence, no longer falling, rises to high")
  end,
}
