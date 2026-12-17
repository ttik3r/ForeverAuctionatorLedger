-- Crafts > Can learn filter bar (FAL-611): under the Can learn now / All recipes chips, Skill at least / at most, Max craft
-- cost, Max recipe price, Min profit, Pays back and a source menu narrow both lists. The chips and the profession menu count
-- what the filters leave, a recipe whose amount is unknown is hidden while that filter is set, the row tooltip has the
-- craft cost, the filters are kept across a /reload, and Clear filters brings every recipe back.
local function plain(P, s) return P.Ids.plain(s or "") end

local function count(list, pred)
  local n = 0
  for _, r in ipairs(list) do if pred(r) then n = n + 1 end end
  return n
end

local function every(rows, pred)
  if #rows == 0 then return false end
  for _, r in ipairs(rows) do if not pred(r) then return false end end
  return true
end

-- What the chip shows, "All recipes (12)": the number.
local function chipN(P, chip) return tonumber(plain(P, chip:GetText()):match("%((%d+)%)$")) end

-- The recipe rows (not the item rows under them) on screen: { f, d }.
local function shown(P, ll)
  local out = {}
  for _, c in ipairs(P.all({ kind = "Button", within = ll.list.frame })) do
    local d = c.f.data
    if d and d.itemID and not d.childOf and c.f:IsVisible() then out[#out + 1] = { f = c.f, d = d, y = c.y } end
  end
  table.sort(out, function(a, b) return a.y > b.y end)
  return out
end

local function openCanLearn(P)
  P.open("crafts")
  local page = P.view().pages.goldmaking
  if not page.learn.frame:IsVisible() then P.click(page.learnButton) end
  return page.learn
end

return {
  name = "fal-611-can-learn-filters",
  title = "A Goblinomics player narrows Crafts > Can learn by skill, craft cost, recipe price, profit, payback and source, reads the counts, finds the filters kept after a reload and clears them",
  covers = { "fal-611-can-learn-filters" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  phases = {
    function(P)
      local A = P.A
      local s = A.DB.Get().settings
      local ll = openCanLearn(P)
      local fb = ll.filterBoxes
      local base
      if not P.expect(ll.frame:IsVisible(), "Can learn opens") then return end

      P.step("the filter bar sits under the chips, nothing is filtered, Clear filters is off")
      P.click(ll.allChip)
      base = { all = #ll.rows, noCost = count(ll.rows, function(r) return r.cost == nil end),
        noProfit = count(ll.rows, function(r) return r.profit == nil end) }
      P.eq(chipN(P, ll.allChip), base.all, "the All recipes chip counts every recipe")
      P.click(ll.nowChip)
      base.now = #ll.rows
      P.eq(chipN(P, ll.nowChip), base.now, "the Can learn now chip counts the recipes a character can learn")
      P.click(ll.allChip)
      P.expect(base.noCost > 0 and base.noProfit > 0, "some recipes have no known craft cost or profit")
      for _, t in ipairs({ "SKILL", "MAX CRAFT COST", "MAX RECIPE PRICE", "MIN PROFIT", "PAYS BACK", "Any source", "Clear filters" }) do
        P.see(t, "the filter bar shows " .. t)
      end
      P.expect(not ll.clearButton:IsEnabled(), "Clear filters is off while nothing is set")
      P.look("can learn, filter bar")

      P.step("the source menu lists AH, Vendor, Drop, Quest and Trainer; Vendor leaves the vendor recipes")
      P.click(ll.sourceButton)
      local labels = {}
      for _, e in ipairs(P.menu()) do labels[#labels + 1] = e.label end
      P.eq(table.concat(labels, ","), "Any source,AH,Vendor,Drop,Quest,Trainer", "the source menu")
      P.pick("Vendor")
      local nVendor = count(ll.all, function(r) return r.srcKind == "vendor" end)
      P.eq(s.learnSource, "vendor", "the source is saved")
      P.eq(plain(P, ll.sourceButton:GetText()), "Vendor", "the menu names the source")
      P.expect(nVendor > 0 and #ll.rows == nVendor and every(ll.rows, function(r) return r.srcKind == "vendor" end), "only the vendor recipes are left", #ll.rows)
      P.eq(chipN(P, ll.allChip), nVendor, "the All recipes chip counts what the filter leaves")
      P.eq(chipN(P, ll.nowChip), count(ll.all, function(r) return r.srcKind == "vendor" and r.status == "can" and not r.skillEst end),
        "and so does Can learn now")
      P.expect(ll.clearButton:IsEnabled(), "Clear filters is on")
      local vis = shown(P, ll)
      P.expect(#vis > 0 and every((function() local t = {} for i, v in ipairs(vis) do t[i] = v.d end return t end)(), function(r) return r.srcKind == "vendor" end),
        "the rows on screen are vendor recipes")

      P.step("the profession menu counts the recipes the filter leaves")
      P.click(ll.profButton)
      local byProf = {}
      for _, r in ipairs(ll.rows) do byProf[r.prof] = (byProf[r.prof] or 0) + 1 end
      local menu = P.menu()
      local seen = 0
      for _, e in ipairs(menu) do
        local name, n = e.label:match("^(.-) %((%d+)%)$")
        if name then
          seen = seen + 1
          P.eq(tonumber(n), byProf[name], "the menu counts " .. name)
        end
      end
      P.expect(seen > 0 and seen == count(menu, function() return true end) - 1, "every profession in the menu has its count", seen)
      P.escape()

      P.step("Max recipe price leaves the vendor recipes at or under it; one with no price is hidden")
      P.type(fb.maxPrice.edit, "10g", { enter = true })
      P.eq(s.learnMaxPrice, 100000, "10g is saved")
      local nPrice = #ll.rows
      P.expect(nPrice > 0 and nPrice < nVendor and every(ll.rows, function(r) return r.srcKind == "vendor" and r.price and r.price <= 100000 end),
        "vendor recipes priced 10g or less", nPrice)
      P.eq(chipN(P, ll.allChip), nPrice, "the chip follows")

      P.step("Clear filters brings every recipe back and empties the boxes")
      P.click(ll.clearButton)
      P.eq(#ll.rows, base.all, "every recipe again")
      P.eq(s.learnSource, nil, "the source is cleared")
      P.eq(s.learnMaxPrice, nil, "the recipe price is cleared")
      P.eq(plain(P, ll.sourceButton:GetText()), "Any source", "the source menu is back")
      P.eq(fb.maxPrice:GetText(), "", "the Max recipe price box is empty")
      P.expect(not ll.clearButton:IsEnabled(), "Clear filters is off again")

      P.step("Max craft cost: a recipe with no known cost is hidden; the tooltip shows the craft cost")
      P.type(fb.maxCost.edit, "1g", { enter = true })
      P.eq(s.learnMaxCost, 10000, "1g is saved")
      P.expect(#ll.rows > 0 and #ll.rows <= base.all - base.noCost and every(ll.rows, function(r) return r.cost and r.cost <= 10000 end),
        "recipes costing 1g or less to craft, none with an unknown cost", #ll.rows)
      vis = shown(P, ll)
      if P.expect(#vis > 0, "recipes are on screen") then
        local row = vis[1]
        local tip = P.hover(row.f)
        local want = "Craft cost: " .. plain(P, A.Util.Coins(row.d.cost, true))
        P.expect(tip and tip:find(want, 1, true), "the row tooltip has the craft cost", tip)
        P.unhover()
      end
      P.click(ll.clearButton)
      P.eq(#ll.rows, base.all, "Clear filters: every recipe again")

      P.step("Min profit 0 leaves recipes that earn; Pays back within 10 crafts leaves the ones with a priced payback")
      P.type(fb.minProfit.edit, "0", { enter = true })
      P.eq(s.learnMinProfit, 0, "a profit of 0 is a filter: any profit")
      P.expect(#ll.rows > 0 and #ll.rows <= base.all - base.noProfit and every(ll.rows, function(r) return r.profit and r.profit >= 0 end),
        "recipes with a known profit of 0 or more", #ll.rows)
      P.type(fb.payback.edit, "10", { enter = true })
      P.wait(0.6)
      P.eq(s.learnPayback, 10, "10 crafts is saved")
      P.expect(#ll.rows > 0 and every(ll.rows, function(r) return r.payback and r.payback <= 10 and not r.climbWhy and r.profit >= 0 end),
        "recipes that pay back within 10 crafts", #ll.rows)
      P.eq(chipN(P, ll.allChip), #ll.rows, "the chip follows")
      P.click(ll.clearButton)

      P.step("Skill at least and at most keep recipes in that skill range; nothing left says so")
      P.type(fb.skillMin.edit, "200")
      P.wait(0.6)
      P.type(fb.skillMax.edit, "250")
      P.wait(0.6)
      P.eq(s.learnSkillMin, 200, "Skill at least is saved")
      P.eq(s.learnSkillMax, 250, "Skill at most is saved")
      P.expect(#ll.rows > 0 and #ll.rows < base.all and every(ll.rows, function(r) return r.skill >= 200 and r.skill <= 250 end),
        "recipes of skill 200 to 250", #ll.rows)
      P.eq(chipN(P, ll.allChip), #ll.rows, "the chip follows")
      P.type(fb.skillMin.edit, "9999")
      P.wait(0.6)
      P.eq(#ll.rows, 0, "no recipe needs that skill")
      P.see("Nothing matches the filters", "the empty list names the filters")
      P.type(fb.skillMin.edit, "200")
      P.wait(0.6)
      P.expect(#ll.rows > 0, "recipes again at 200")
      P.type(fb.maxCost.edit, "5g", { enter = true })
      P.expect(#ll.rows > 0 and every(ll.rows, function(r) return r.skill >= 200 and r.skill <= 250 and r.cost and r.cost <= 50000 end),
        "the filters narrow together", #ll.rows)
      P.look("can learn, filtered")
    end,
    function(P)
      local A = P.A
      local s = A.DB.Get().settings
      local ll = openCanLearn(P)
      local fb = ll.filterBoxes

      P.step("after the reload the filters are still set: boxes, rows and chips")
      P.eq(s.learnSkillMin, 200, "Skill at least is kept")
      P.eq(s.learnSkillMax, 250, "Skill at most is kept")
      P.eq(s.learnMaxCost, 50000, "Max craft cost is kept")
      P.eq(fb.skillMin:GetText(), "200", "the Skill at least box shows it")
      P.eq(fb.skillMax:GetText(), "250", "the Skill at most box shows it")
      P.eq(plain(P, fb.maxCost:GetText()), "5g", "the Max craft cost box shows it")
      local kept = #ll.rows
      P.expect(kept > 0 and every(ll.rows, function(r) return r.skill >= 200 and r.skill <= 250 and r.cost and r.cost <= 50000 end),
        "the recipes left fit the filters", kept)
      P.eq(chipN(P, ll.allChip), kept, "and the chip counts them")
      P.expect(ll.clearButton:IsEnabled(), "Clear filters is on")

      P.step("Clear filters brings every recipe back")
      P.click(ll.clearButton)
      local all = #ll.all
      P.expect(all > kept, "there are recipes the filters hid", all)
      P.eq(#ll.rows, all, "every recipe again")
      P.eq(chipN(P, ll.allChip), all, "the chip counts them all")
      P.eq(s.learnSkillMin, nil, "Skill at least is cleared")
      P.eq(s.learnSkillMax, nil, "Skill at most is cleared")
      P.eq(s.learnMaxCost, nil, "Max craft cost is cleared")
      P.eq(fb.skillMin:GetText(), "", "the Skill box is empty")
      P.eq(fb.maxCost:GetText(), "", "the Max craft cost box is empty")
      P.expect(not ll.clearButton:IsEnabled(), "Clear filters is off")
      P.click(ll.nowChip)
      P.eq(#ll.rows, count(ll.all, function(r) return r.status == "can" and not r.skillEst end), "Can learn now lists its own recipes")
      P.eq(chipN(P, ll.nowChip), #ll.rows, "and its chip counts them")
    end,
  },
}
