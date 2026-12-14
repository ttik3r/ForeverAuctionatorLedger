-- Farming's Materials view (FAL-441): the price of every herb, ore, leather, cloth, fish and elemental the price database
-- knows, a kind picked with its chip, and "Add to Watchlist" (once "Watch these") putting them in Market in a group for
-- each kind without moving what the player already watches.
local CLASSIC_KIND = { [5] = "cloth", [6] = "skin", [7] = "ore", [8] = "fish", [9] = "herb", [10] = "elemental" } -- Trade Goods subclasses
local CHIP = { herb = "Herbs", ore = "Mining", skin = "Skinning", cloth = "Cloth", fish = "Fish & meat", elemental = "Elementals" }
local KINDS = { "herb", "ore", "skin", "cloth", "fish", "elemental" }

-- The drawn rows of a list, top to bottom: { data = , text = one plain line, cells = { plain text by column key } }.
local function rowsOf(P, list)
  local out = {}
  list.scrollBox:ForEachFrame(function(row)
    if row.data and row:IsVisible() then
      local cells = {}
      local parts = {}
      for i, c in ipairs(row.cells or {}) do
        if c.fs and c.fs:IsVisible() then
          local t = P.Ids.plain(c.fs:GetText() or "")
          cells[list.columns[i].key] = t
          parts[#parts + 1] = t
        end
      end
      out[#out + 1] = { top = row:GetTop(), text = table.concat(parts, " "), data = row.data, cells = cells, frame = row }
    end
  end)
  table.sort(out, function(a, b) return a.top > b.top end)
  return out
end

-- A change as the list writes it: its sign and whole percent, "0%" for a flat one.
local function signed(v)
  local p = math.floor(math.abs(v) * 100 + 0.5)
  if p == 0 then return "0%" end
  return (v > 0 and "+" or "-") .. p .. "%"
end

return {
  name = "fal-441-gatherables",
  title = "A player opens Farming > Materials, reads every material's price and gold a day, picks a kind, and adds them all to the Market watchlist",
  covers = { "fal-441-gatherables" },
  features = { "What gets counted", "Market" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local U, M, W = A.Util, A.Market, A.Watch
    local s = A.UI.Settings()
    local nameOf = function(id) return M.NameOf(id) end

    -- What the game says is a material: Trade Goods (class 7) of a subclass the Materials view groups.
    local expected, wantKind = {}, {}
    for key in A.History.Keys() do
      local id = type(key) == "string" and key:find("^%d+$") and tonumber(key)
      if id then
        local _, _, _, _, _, class, sub = C_Item.GetItemInfoInstant(id)
        if class == 7 and CLASSIC_KIND[sub] then
          local ok, q = pcall(A.DealMath.Quality, key, time())
          local normal = M.ValueOf(key, time(), P.db()).value
          if (ok and q and q.current) or normal then expected[#expected + 1] = id; wantKind[id] = CLASSIC_KIND[sub] end
        end
      end
    end
    P.expect(#expected > 30, "the price database holds a good number of materials to list", #expected)

    local mine = {}
    P.game("the player already watches one herb in a group of their own and one ore in Ungrouped", function()
      mine.group = W.Create(s, "My herbs")
      for _, id in ipairs(expected) do
        if wantKind[id] == "herb" and not mine.herb then W.Add(s, id, mine.group); mine.herb = id end
        if wantKind[id] == "ore" and not mine.ore and not W.GroupOf(s, id) then W.Add(s, id); mine.ore = id end
      end
    end)
    local oreItem = mine.ore
    P.expect(mine.herb and oreItem and W.GroupOf(s, oreItem) == W.UNGROUPED, "the ore is watched in Ungrouped")

    P.step("open Farming and press Materials")
    P.open("farming")
    local fp = P.view().pages.farming
    P.eq(fp.view, "gathering", "Farming opens on Gathering")
    P.click("Materials")
    P.eq(fp.view, "materials", "the Materials view is shown")
    P.expect(fp.materialsView:IsVisible(), "its list is on screen")
    for _, label in ipairs({ "Item", "Price", "Market value", "24H", "SOLD/DAY", "PER DAY" }) do
      P.see(label:upper(), "the Materials list has a " .. label .. " column")
    end
    for _, k in ipairs(KINDS) do P.see(CHIP[k], "the kind chip " .. CHIP[k] .. " is offered") end

    P.step("every material is listed with the price, the normal price, the 24h change and the gold a day")
    P.eq(#fp.mRows, #expected, "Materials lists every material in the price database")
    local byId = {}
    for _, r in ipairs(fp.mRows) do
      byId[r.itemID] = r
      P.expect(wantKind[r.itemID] == r.kind, "item " .. r.itemID .. " is under the kind of its Trade Goods subclass", r.kind)
    end
    for _, k in ipairs(KINDS) do
      local n = 0
      for _, id in ipairs(expected) do if wantKind[id] == k then n = n + 1 end end
      P.expect(n > 0, "the generated prices hold some " .. CHIP[k])
      local got = 0
      for _, r in ipairs(fp.mRows) do if r.kind == k then got = got + 1 end end
      P.eq(got, n, "all " .. CHIP[k] .. " are listed")
    end
    local shown = rowsOf(P, fp.materials)
    if not P.expect(#shown > 3, "the list draws rows") then return end
    local prev
    for _, r in ipairs(shown) do
      local d = r.data
      P.eq(r.cells.item, nameOf(d.itemID), "the row names its item")
      P.eq(r.cells.kind, CHIP[d.kind], "the Type column says " .. CHIP[d.kind])
      P.eq(r.cells.price, P.Ids.plain(U.CoinsShort(math.floor(d.price + 0.5))), "the row's price: " .. nameOf(d.itemID))
      P.eq(r.cells.normal, P.Ids.plain(U.CoinsShort(math.floor(d.normal + 0.5))), "the row's normal price")
      if d.day then P.eq(r.cells.day, signed(d.day / 100), "the 24h change of " .. nameOf(d.itemID)) end
      if d.vs then P.eq(r.cells.vs, signed(d.vs), "the price against the normal one") end
      local gold = M.AfterCut(d.normal, "faction") * (d.demand or 0)
      P.expect(math.abs(d.gold - gold) < 1, "the gold a day is the normal price after the cut times what sells a day", d.gold .. " vs " .. gold)
      if d.gold > 0 then
        P.eq(r.cells.gold, P.Ids.plain(U.CoinsShort(math.floor(d.gold + 0.5))), "the gold a day shown for " .. nameOf(d.itemID))
      end
      if prev then P.expect(d.gold <= prev, "the list runs from the most gold a day down", d.gold .. " after " .. prev) end
      prev = d.gold
    end
    local looted = 0
    for _, r in ipairs(fp.mRows) do if r.got then looted = looted + 1 end end
    P.eq(P.Ids.plain(fp.materialNote:GetText()), ("%d items, %d you looted"):format(#fp.mRows, looted), "the note counts the items and how many were looted")
    P.look("Farming > Materials")

    P.step("pick a kind: only its items stay, the list is not read again")
    local cache0 = fp.mat
    for _, k in ipairs(KINDS) do
      P.click({ text = CHIP[k], within = fp.materialsView:GetParent() })
      local n = 0
      for _, id in ipairs(expected) do if wantKind[id] == k then n = n + 1 end end
      P.eq(#fp.mRows, n, "the " .. CHIP[k] .. " chip lists the " .. n .. " " .. CHIP[k] .. " items")
      local mixed
      for _, r in ipairs(rowsOf(P, fp.materials)) do if r.data.kind ~= k then mixed = r.data.kind end end
      P.expect(not mixed, "only " .. CHIP[k] .. " rows are on screen", mixed)
    end
    P.expect(fp.mat == cache0, "picking a kind only filters the list")
    P.click({ text = "All", within = fp.materialsView:GetParent() })
    P.eq(#fp.mRows, #expected, "All lists every material again")
    P.look("Farming > Materials, all kinds")

    P.step("Add to Watchlist puts them in Market in a group for each kind")
    local watchedBefore = {}
    for _, k in ipairs(W.All(s)) do watchedBefore[tostring(k)] = true end
    local groupsBefore = #W.Groups(s)
    P.click(fp.watchButton)
    local newItems = 0
    for _, r in ipairs(fp.mRows) do if not watchedBefore[tostring(r.itemID)] then newItems = newItems + 1 end end
    for _, r in ipairs(fp.mRows) do
      P.expect(W.GroupOf(s, r.itemID) ~= nil, nameOf(r.itemID) .. " is on the watchlist")
    end
    for _, k in ipairs(KINDS) do
      local gid = W.FindKind(s, k)
      if P.expect(gid, "there is a Market group for " .. CHIP[k]) then
        for _, r in ipairs(fp.mRows) do
          if r.kind == k and not watchedBefore[tostring(r.itemID)] then
            P.expect(W.GroupOf(s, r.itemID) == gid, nameOf(r.itemID) .. " went to the " .. CHIP[k] .. " group")
          end
        end
      end
    end
    P.eq(W.GroupOf(s, mine.herb), mine.group, "the herb the player already watched stays in their own group")
    P.eq(W.GroupOf(s, oreItem), W.UNGROUPED, "the ore watched in Ungrouped stays there")
    P.expect(P.sees(("%d new in Market"):format(newItems)), "the note says how many were added", tostring(fp.materialNote:GetText()))

    P.step("pressing again adds nothing and makes no second group")
    local groupsAfter = #W.Groups(s)
    P.eq(groupsAfter - groupsBefore <= #KINDS and groupsAfter > groupsBefore, true, "the groups were made, at most one per kind")
    local total = #W.All(s)
    P.click(fp.watchButton)
    P.eq(#W.All(s), total, "nothing more is watched")
    P.eq(#W.Groups(s), groupsAfter, "and no second group of a kind appears")
    P.see("Already watched", "the note says it is all watched")

    P.step("the groups are in Market")
    P.open("market")
    local mv = P.view().pages.market
    for _, k in ipairs(KINDS) do
      P.expect(P.has({ text = CHIP[k], within = mv.groupList }), "Market lists the " .. CHIP[k] .. " group")
    end
    local gid = W.FindKind(s, "herb")
    P.click({ text = CHIP.herb, within = mv.groupList })
    P.eq(mv:Group(), gid, "the Herbs group opens in Market")
    P.look("Market > Herbs group")
  end,
}
