-- The tab row's Shopping list button and Market/Plan order (FAL-365, FAL-371).
local function vis(f) return f ~= nil and f:IsShown() and f:IsVisible() end

local function shoppingOpen(P)
  local w = P.A.UI.ShoppingFrame()
  return w ~= nil and w:IsShown()
end

local function closeShopping(P)
  if shoppingOpen(P) then P.click(P.view().shopBtn) end
end

-- Left, bottom, right, top of a frame in screen units.
local function box(f)
  local l, b, w, h = f:GetRect()
  return l, b, l + w, b + h
end

local function overlaps(a, b)
  local al, ab, ar, at = box(a)
  local bl, bb, br, bt = box(b)
  return al < br - 0.5 and bl < ar - 0.5 and ab < bt - 0.5 and bb < at - 0.5
end

-- The button opens the Shopping list window and a second press closes it.
local function toggles(P, shop, label)
  closeShopping(P)
  P.click(shop)
  P.expect(shoppingOpen(P), label .. ": the Shopping list button opens the Shopping list window")
  P.click(P.view().shopBtn)
  P.expect(not shoppingOpen(P), label .. ": pressing the Shopping list button again closes the window")
end

-- Everything on the right of the nav row stays on the window, in order, without overlapping.
local function rowFits(P, label)
  local view = P.view()
  local shop = view.shopBtn
  P.expect(vis(shop), label .. ": the Shopping list button is on the window")
  if not vis(shop) then return end
  local nl, nb, nr, nt = box(view.nav)
  local sl, sb, sr, st = box(shop)
  P.expect(sl >= nl - 0.5 and sr <= nr + 0.5 and sb >= nb - 0.5 and st <= nt + 0.5,
    label .. ": the Shopping list button stays inside the tab row")
  local wl, wb, wr, wt = box(P.window())
  P.expect(sl >= wl and sr <= wr and sb >= wb and st <= wt, label .. ": the Shopping list button stays on the window")
  for name, ctl in pairs({ ["7d"] = view.rangeDrop, Filters = view.filters }) do
    if vis(ctl) then
      P.expect(not overlaps(shop, ctl), label .. ": the Shopping list button does not overlap " .. name)
      P.expect(select(3, box(ctl)) <= sl + 0.5, label .. ": " .. name .. " sits left of the Shopping list button")
    end
  end
  if vis(view.rangeDrop) and vis(view.filters) then
    P.expect(not overlaps(view.rangeDrop, view.filters), label .. ": 7d and Filters do not overlap")
  end
end

local function lookLikeButtons(P, label)
  local view = P.view()
  local shop, filters = view.shopBtn, view.filters
  P.expect(vis(shop) and vis(filters), label .. ": Shopping list and Filters are both on the row")
  if not (vis(shop) and vis(filters)) then return end
  local _, sb, _, st = box(shop)
  local _, fb, _, ft = box(filters)
  P.expect(math.abs((st - sb) - (ft - fb)) < 0.5, label .. ": the Shopping list button is as tall as Filters",
    string.format("%.1f vs %.1f", st - sb, ft - fb))
  P.expect(math.abs(sb - fb) < 0.5, label .. ": the Shopping list button lines up with Filters",
    string.format("bottoms %.1f vs %.1f", sb, fb))
  if vis(view.rangeDrop) then
    local _, rb, _, rt = box(view.rangeDrop)
    P.expect(math.abs((st - sb) - (rt - rb)) < 0.5, label .. ": the Shopping list button is as tall as 7d")
  end
  local tex = tostring(shop.icon:GetTexture())
  P.expect(tex:lower():find("tracking\\auctioneer", 1, true), label .. ": the button carries the auctioneer's coin stack", tex)
  P.expect(shop.icon:IsShown(), label .. ": the coin stack is drawn")
  local il, ib, ir, it = box(shop.icon)
  local bl, bb, br, bt = box(shop)
  P.expect(il >= bl and ib >= bb and ir <= br and it <= bt, label .. ": the coin stack sits inside the button")
  P.expect(shop.bg and shop.edge, label .. ": the button has the frame of Filters and 7d")
  local fcol = filters.bg and { filters.bg:GetVertexColor() } or nil
  local scol = shop.bg and { shop.bg:GetVertexColor() } or nil
  if fcol and scol then
    P.expect(fcol[1] == scol[1] and fcol[2] == scol[2] and fcol[3] == scol[3],
      label .. ": the button's face is the same colour as Filters")
  end
end

return {
  {
    name = "tabrow-goblin",
    title = "In Goblinomics the tab row puts Market before Plan and ends with a Shopping list button",
    covers = { "fal-365-goblin-tabs" },
    features = { "Goblinomics tools" },
    boot = { pro = true, size = "960x588" },
    run = function(P)
      local A = P.A
      P.step("Open the window in Goblinomics")
      P.open("ledger")
      local view = P.view()
      local order = { "Ledger", "Activity", "Market", "Plan", "Sniper", "Crafts", "Disenchant", "Vendor", "Crates", "Bags", "Stats" }
      local keys = { "ledger", "activity", "market", "plan", "snipe", "crafts", "de", "vendor", "crates", "bags", "stats" }
      local prev
      for i, key in ipairs(keys) do
        local tab = view.tradeTabs[key]
        P.expect(vis(tab), "the " .. order[i] .. " tab is on the row")
        if vis(tab) then
          local l = tab:GetRect()
          if prev then P.expect(l > prev, order[i] .. " comes after " .. order[i - 1] .. " in the tab row") end
          prev = l
        end
      end
      P.expect(vis(view.tradeTabs.market) and vis(view.tradeTabs.plan)
        and view.tradeTabs.market:GetRect() < view.tradeTabs.plan:GetRect(), "Market sits left of Plan")
      P.look("Goblinomics tab row", { view.nav })

      P.step("The Shopping list button is at the right end of the row")
      local shop = view.shopBtn
      P.expect(vis(shop), "Goblinomics shows the Shopping list button")
      local lastTab = vis(view.tradeFlow.more) and view.tradeFlow.more or view.tradeTabs.stats
      local tl, _, tw = lastTab:GetRect()
      P.expect(shop:GetRect() >= tl + tw, "the Shopping list button sits right of the last tab")
      local tip = P.hover(shop) or ""
      P.expect(tip:find("Shopping list", 1, true) and tip:find("/fal shopping", 1, true),
        "hovering the button names the Shopping list and /fal shopping", tip)
      P.unhover()
      rowFits(P, "Goblinomics")

      P.step("Open and close the Shopping list from the button")
      toggles(P, shop, "Goblinomics")

      P.step("Click Market and Plan; the button stays")
      P.click(view.tradeTabs.market)
      P.expect(view.page == "market" and vis(view.shopBtn), "the button stays on Market")
      rowFits(P, "Market")
      P.click(view.tradeTabs.plan)
      P.wait(3)
      P.expect(vis(view.shopBtn), "the button stays on Plan")
      rowFits(P, "Plan")
      toggles(P, view.shopBtn, "Plan")
    end,
  },
  {
    name = "tabrow-shopping-button",
    title = "The Shopping list button in the tab row, in both modes and every skin, looks like 7d and Filters",
    covers = { "fal-371-shopping-button" },
    features = { "Goblinomics tools" },
    boot = { pro = false, size = "960x588" },
    run = function(P)
      local A = P.A
      for _, pro in ipairs({ false, true }) do
        local mode = pro and "Goblinomics" or "Ledger mode"
        P.mode(pro)
        P.open("ledger")
        for _, skin in ipairs(A.UI.Themes.order) do
          P.step(mode .. ", skin " .. skin)
          P.skin(skin)
          P.settle()
          local label = mode .. ", " .. skin
          lookLikeButtons(P, label)
          rowFits(P, label)
          toggles(P, P.view().shopBtn, label)
        end
        P.look(mode .. " tab row", { P.view().nav })
      end

      P.step("Smallest window, largest text")
      P.skin("stone")
      for _, pro in ipairs({ false, true }) do
        local mode = pro and "Goblinomics" or "Ledger mode"
        P.mode(pro)
        P.size(840, 498)
        P.textSize("largest")
        P.open("ledger")
        P.settle()
        local label = mode .. " at 840x498 with the largest text"
        lookLikeButtons(P, label)
        rowFits(P, label)
        toggles(P, P.view().shopBtn, label)
        P.look(label, { P.window() })
      end
    end,
  },
}
