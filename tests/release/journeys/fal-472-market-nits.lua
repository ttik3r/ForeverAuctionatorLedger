-- Market gear versions (FAL-472): when the filters drop every other version of a piece of gear, its row keeps the [-] to
-- close the list again and the list says "All versions hidden by the filters" instead of silently going back to [+].

local function mkt(P) return P.view().pages.market end

local function rowOf(P, mv, key)
  local found
  for _, c in ipairs(P.all({ kind = "Button", within = mv.results.frame })) do
    if c.f.data and c.f.data.key == key then found = c.f end
  end
  return found
end

return {
  name = "fal-472-market-nits",
  title = "A player filters a gear row's versions away and the row keeps its [-] and says why the list is empty",
  covers = { "fal-472-market-nits" },
  features = { "What gets counted" },
  boot = { pro = false },
  run = function(P)
    local A, D = P.A, P.PG.data
    local NOTE = A.L["All versions hidden by the filters"]
    local base, level = "gr:15811:10", "g:15811:55"
    for i, k in ipairs({ "gr:15811:11", level }) do
      D.hist[k], D.cur[k] = D.hist[base], D.cur[base] + 1000 * i
      Auctionator.Database.db[k] = { m = D.cur[k] }
    end
    A.History.Bump()
    local facts = A.Market.ItemFacts(15811)
    P.expect(facts and facts.ilvl and facts.ilvl ~= 55, "the test item's own item level is not 55, the level of the version")
    local s = P.db().settings
    local gid = A.Watch.Create(s, "Gear")
    A.Watch.Add(s, level, gid)

    P.step("open the gear group and its other versions")
    P.open("market")
    local mv = mkt(P)
    P.click({ text = "Gear", within = mv.groupList })
    local row = rowOf(P, mv, level)
    if not P.expect(row and row.expand and row.expand:IsVisible(), "the pinned version has a [+]") then return end
    P.eq(row.expand.fs:GetText(), "+", "the opener reads [+]")
    P.click(row.expand)
    local items = 0
    for _, r in ipairs(mv.results.rows) do if r.kind == "item" then items = items + 1 end end
    P.eq(items, 3, "its two other versions are listed under it")
    P.notSee(NOTE, "no note while versions are listed")

    P.step("an item level filter that fits only the version itself hides the others")
    P.click(mv.buttons.filters)
    P.type(mv.boxes.ilvlMin.edit, "55")
    P.type(mv.boxes.ilvlMax.edit, "55")
    items = 0
    for _, r in ipairs(mv.results.rows) do if r.kind == "item" then items = items + 1 end end
    P.eq(items, 1, "only the version itself is left")
    row = rowOf(P, mv, level)
    P.expect(row and row.expand:IsVisible(), "the row still has its opener")
    P.eq(row.expand.fs:GetText(), "-", "the opener stays [-], it does not go back to [+]")
    P.see(NOTE, "the list says why no version shows")
    P.look("Market versions hidden by the filters")

    P.step("closing it removes the note; opening it brings the note back; clearing the filter lists the versions")
    P.click(row.expand)
    P.notSee(NOTE, "closed, the row has no note under it")
    row = rowOf(P, mv, level)
    P.eq(row.expand.fs:GetText(), "+", "closed, the opener is [+]")
    P.click(row.expand)
    P.see(NOTE, "opened again with the filter still on, the note is back")
    P.click(mv.buttons.clear)
    items = 0
    for _, r in ipairs(mv.results.rows) do if r.kind == "item" then items = items + 1 end end
    P.eq(items, 3, "without the filter the versions are listed again")
    P.notSee(NOTE, "and the note is gone")
  end,
}
