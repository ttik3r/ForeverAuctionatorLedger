-- The tab row's Ledger Shopping list button and Market/Plan order (FAL-365, FAL-371).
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

-- The button opens the Ledger Shopping list window and a second press closes it.
local function toggles(P, shop, label)
  closeShopping(P)
  P.click(shop)
  P.expect(shoppingOpen(P), label .. ": the Ledger Shopping list button opens the Ledger Shopping list window")
  P.click(P.view().shopBtn)
  P.expect(not shoppingOpen(P), label .. ": pressing the Ledger Shopping list button again closes the window")
end

-- Everything on the right of the nav row stays on the window, in order, without overlapping.
local function rowFits(P, label)
  local view = P.view()
  local shop = view.shopBtn
  P.expect(vis(shop), label .. ": the Ledger Shopping list button is on the window")
  if not vis(shop) then return end
  local nl, nb, nr, nt = box(view.nav)
  local sl, sb, sr, st = box(shop)
  P.expect(sl >= nl - 0.5 and sr <= nr + 0.5 and sb >= nb - 0.5 and st <= nt + 0.5,
    label .. ": the Ledger Shopping list button stays inside the tab row")
  local wl, wb, wr, wt = box(P.window())
  P.expect(sl >= wl and sr <= wr and sb >= wb and st <= wt, label .. ": the Ledger Shopping list button stays on the window")
  for name, ctl in pairs({ ["7d"] = view.rangeDrop, Filters = view.filters }) do
    if vis(ctl) then
      P.expect(not overlaps(shop, ctl), label .. ": the Ledger Shopping list button does not overlap " .. name)
      P.expect(select(3, box(ctl)) <= sl + 0.5, label .. ": " .. name .. " sits left of the Ledger Shopping list button")
    end
  end
  if vis(view.rangeDrop) and vis(view.filters) then
    P.expect(not overlaps(view.rangeDrop, view.filters), label .. ": 7d and Filters do not overlap")
  end
end

local function lookLikeButtons(P, label)
  local view = P.view()
  local shop, filters = view.shopBtn, view.filters
  P.expect(vis(shop) and vis(filters), label .. ": Ledger Shopping list and Filters are both on the row")
  if not (vis(shop) and vis(filters)) then return end
  local _, sb, _, st = box(shop)
  local _, fb, _, ft = box(filters)
  P.expect(math.abs((st - sb) - (ft - fb)) < 0.5, label .. ": the Ledger Shopping list button is as tall as Filters",
    string.format("%.1f vs %.1f", st - sb, ft - fb))
  P.expect(math.abs(sb - fb) < 0.5, label .. ": the Ledger Shopping list button lines up with Filters",
    string.format("bottoms %.1f vs %.1f", sb, fb))
  if vis(view.rangeDrop) then
    local _, rb, _, rt = box(view.rangeDrop)
    P.expect(math.abs((st - sb) - (rt - rb)) < 0.5, label .. ": the Ledger Shopping list button is as tall as 7d")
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
    title = "In Goblinomics the tab row puts Market before Plan and ends with a Ledger Shopping list button",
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

      P.step("The Ledger Shopping list button is at the right end of the row")
      local shop = view.shopBtn
      P.expect(vis(shop), "Goblinomics shows the Ledger Shopping list button")
      local lastTab = vis(view.tradeFlow.more) and view.tradeFlow.more or view.tradeTabs.stats
      local tl, _, tw = lastTab:GetRect()
      P.expect(shop:GetRect() >= tl + tw, "the Ledger Shopping list button sits right of the last tab")
      local tip = P.hover(shop) or ""
      P.expect(tip:find("Ledger Shopping list", 1, true) and tip:find("/fal shopping", 1, true),
        "hovering the button names the Ledger Shopping list and /fal shopping", tip)
      P.unhover()
      rowFits(P, "Goblinomics")

      P.step("Open and close the Ledger Shopping list from the button")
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
    title = "The Ledger Shopping list button in the tab row, in both modes and every skin, looks like 7d and Filters",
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
  {
    name = "tabrow-ledger-crates",
    title = "In Ledger mode Crates sits between Market and Bags with Goblinomics' crates and writs lists, survives a mode switch, and folds into More when the row is short of room",
    covers = { "ledger-crates-tab" },
    features = { "Goblinomics tools" },
    boot = { pro = false, size = "960x588" },
    run = function(P)
      local A = P.A
      local view = P.view()
      local function rowsOf(list)
        local out = {}
        for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
          if c.f.data and c.f.data.crateID ~= nil then out[#out + 1] = c.f end
        end
        return out
      end
      local function crates() return P.view().pages.goldmaking end
      -- the Crates page as the player sees it: the crates list, or the writs list after the Writs chip
      local function listShown() return vis(crates().cr.list.frame) end

      P.step("Ledger mode: Crates sits between Market and Bags")
      P.open("ledger")
      local order = { "ledger", "activity", "market", "crates", "bags", "stats" }
      local prev
      for _, key in ipairs(order) do
        local tab = view.tabs[key]
        P.expect(vis(tab), "the " .. key .. " tab is on the Ledger row")
        if vis(tab) then
          if prev then P.expect(tab:GetRect() > prev, "the " .. key .. " tab sits right of the one before it") end
          prev = tab:GetRect()
        end
      end
      P.expect(not (view.ledgerFlow and vis(view.ledgerFlow.more)), "at 960 wide every Ledger tab fits, so there is no More")
      P.look("Ledger tab row", { view.nav })

      P.step("Click Crates: the same list as in Goblinomics")
      P.click(view.tabs.crates)
      P.wait(2)
      P.eq(view.page, "goldmaking", "the Crates tab opens the Goldmaking page")
      P.eq(view.trade, "crates", "the page shows Crates")
      P.expect(not P.pro(), "opening Crates leaves Ledger mode on")
      P.expect(view.tabs.crates.selected and not view.tabs.market.selected, "Crates is the lit tab")
      P.see("PER FAVOR")
      local rows = rowsOf(crates().cr.list)
      P.expect(#rows > 0, "the Crates list shows crate rows")
      P.expect(not vis(view.rangeDrop), "Crates shows no date range, as in Goblinomics")
      P.look("(FAL) Crates list", { P.window() })
      P.click(crates().cr.chips.writs)
      P.wait(1)
      P.expect(not listShown() and vis(crates().cr.writList.frame), "the Writs chip swaps the crates for the writs list")
      P.see("PER REP")

      P.step("Switch to Goblinomics and back: Crates stays open")
      P.mode(true)
      P.wait(1)
      P.eq(view.trade, "crates", "Goblinomics opens on Crates")
      P.expect(view.tradeTabs.crates.selected, "the Goblinomics Crates tab is lit")
      P.expect(vis(crates().cr.writList.frame), "the writs list is still open")
      P.click(crates().cr.chips.crates)
      P.expect(listShown(), "the Crates chip shows the crates list in Goblinomics")
      P.eq(#rowsOf(crates().cr.list), #rows, "Goblinomics lists as many crates as Ledger mode")
      P.mode(false)
      P.wait(1)
      P.eq(view.page, "goldmaking", "back in Ledger mode the Goldmaking page is open")
      P.eq(view.trade, "crates", "back in Ledger mode it is still Crates")
      P.expect(view.tabs.crates.selected and listShown(), "the (FAL) Crates tab is lit and the list is shown")

      -- Every Ledger tab is either on the row, inside it and clear of the others and of More, or folded into More.
      local function rowHolds(label)
        local flow = view.ledgerFlow
        local more = flow.more
        local nl, nb, nr, nt = box(view.nav)
        local drawn = {}
        for _, it in ipairs(flow.items) do
          local folded = false
          for _, h in ipairs(flow.hidden) do if h == it then folded = true end end
          if folded then
            P.expect(not vis(it.b), label .. ": " .. it.label .. " is folded away, not drawn on the row")
          else
            local l, b, r, t = box(it.b)
            P.expect(vis(it.b) and l >= nl - 0.5 and r <= nr + 0.5 and b >= nb - 0.5 and t <= nt + 0.5,
              label .. ": " .. it.label .. " is on the row")
            P.expect(not P.PG.textLayout(it.b.fs or it.b.text or it.b, it.b:GetWidth()).cut, label .. ": " .. it.label .. " is not cut")
            if vis(more) then P.expect(not overlaps(it.b, more), label .. ": " .. it.label .. " does not overlap More") end
            for _, o in ipairs(drawn) do P.expect(not overlaps(it.b, o.b), label .. ": " .. it.label .. " does not overlap " .. o.label) end
            drawn[#drawn + 1] = it
          end
        end
        if vis(more) then
          local l, b, r, t = box(more)
          P.expect(l >= nl - 0.5 and r <= nr + 0.5 and b >= nb - 0.5 and t <= nt + 0.5, label .. ": More is inside the tab row")
        end
        return #flow.hidden
      end

      P.step("Smallest window, largest text: the Ledger row holds every tab")
      P.size(840, 498)
      P.textSize("largest")
      P.settle()
      rowHolds("840x498, largest text")
      P.look("Ledger tab row at the smallest window", { P.window() })

      -- English reaches no fold at the smallest supported window, so the player-visible fold is checked on a window
      -- squeezed narrower than the least width the game allows.
      P.step("A window too narrow for the row: tabs fold into More")
      P.size(540, 498)
      P.settle()
      local flow = view.ledgerFlow
      P.expect(vis(flow.more) and #flow.hidden > 0, "tabs that do not fit fold into More")
      P.eq(rowHolds("narrow window"), #flow.hidden, "the hidden tabs are the folded ones")
      if vis(flow.more) and flow.hidden[1] then
        local target = flow.hidden[1]
        P.click(flow.more)
        local listed = {}
        for _, e in ipairs(P.menu()) do listed[e.label] = true end
        for _, h in ipairs(flow.hidden) do P.expect(listed[h.label], "the More menu lists " .. h.label) end
        P.pick(target.label)
        P.wait(2)
        P.eq(view.trade or view.page, target.entry.key, "picking " .. target.label .. " in More opens it")
        -- the page may need no Filters or range, which frees room for its tab on the row
        P.expect(vis(target.b) and target.b.selected or flow.more.selected, target.label .. " is lit once opened from More")
        P.see(target.label, "the window names the page opened from More")
      end
    end,
  },
}
