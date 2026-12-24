-- The Crafts row tooltip names a price source only when it is not Auctionator's data (its price, the market value,
-- the realistic price): none on a recipe priced from the AH, "your cost" for a material priced at what you paid.
local ASSUMED = { auctionator = true, market = true, realistic = true }

local function rows(P, list)
  local out = {}
  for _, c in ipairs(P.all({ within = list.frame })) do
    local d = c.f.data
    if d ~= nil and d.recipe then out[#out + 1] = { f = c.f, d = d, y = c.y } end
  end
  table.sort(out, function(a, b) return a.y > b.y end)
  return out
end

return {
  name = "agb-price-source-line",
  title = "A Crafts row tooltip names only the price sources other than Auctionator",
  covers = { "agb-price-source-line" },
  features = { "Goblinomics tools" },
  run = function(P)
    local A = P.A
    P.open("crafts")
    local page = P.view().pages.goldmaking
    local plain
    for _, r in ipairs(rows(P, page.clist)) do
      local ok = #(r.d.sources or {}) > 0
      for _, s in ipairs(r.d.sources or {}) do if not ASSUMED[s] then ok = false end end
      if ok and not plain then plain = r end
    end
    P.expect(plain ~= nil, "the player has a craft priced from Auctionator alone")
    if not plain then return end
    P.step("hover a craft priced from Auctionator alone")
    local tip = P.hover(plain.f) or ""
    P.expect(tip:find("per craft", 1, true) ~= nil, "the row tooltip shows", tip)
    -- The Trust checks add "Prices from today." (how fresh the prices are): not a price source line, so only the
    -- assumed sources' names are looked for after "Prices from".
    for src in pairs(ASSUMED) do
      local name = A.Crafting.SOURCE_LABEL[src] or src
      P.expect(not tip:find(A.L["Prices from %s"]:format(name), 1, true), "it has no Prices from " .. name .. " line", tip)
    end
    P.unhover()

    P.step("one of its materials has no AH price: it is priced at what you paid")
    local rec, H, Mk, Cost = plain.d.recipe, A.History, A.Market, A.Cost
    local mat, realHome, realFair, realBasis = rec.r[1][1], H.HomePrice, Mk.FairPrice, Cost.Basis
    H.HomePrice = function(id, ...) if id == mat then return nil end return realHome(id, ...) end
    Mk.FairPrice = function(id, ...) if id == mat then return nil end return realFair(id, ...) end
    Cost.Basis = function(db, q, ...) if q and q.itemID == mat then return 1, "purchases" end return realBasis(db, q, ...) end
    A.Data.Changed()
    P.open("crafts")
    local again
    for _, r in ipairs(rows(P, page.clist)) do if r.d.recipe == rec then again = r end end
    P.expect(again ~= nil, "the craft is still a row")
    if again then
      tip = P.hover(again.f) or ""
      P.expect(tip:find("Prices from your cost", 1, true) ~= nil, "the tooltip names your cost", tip)
      P.expect(not tip:find("Auctionator", 1, true) and not tip:find("realistic", 1, true),
        "and no Auctionator source", tip)
      P.look("crafts tooltip your cost", { P.window() })
      P.unhover()
    end
    H.HomePrice, Mk.FairPrice, Cost.Basis = realHome, realFair, realBasis
    A.Data.Changed()
  end,
}
