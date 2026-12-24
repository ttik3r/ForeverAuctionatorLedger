-- Plan's vendor deals show on the Vendor tab (AGB-609): a Buy to vendor step's Open tool opens the Vendor tab with its
-- Min profit and Max price boxes cleared, so the deal it names is listed even when the player's own boxes hid every row.
-- And while only the Vendor tab's own filtered search runs, Plan does not say it is looking for deals.

local PENDING = "Looking through Auctionator's prices for deals..."

local function gm(P) return P.view().pages.goldmaking end

local function rowFor(P, pv, a)
  for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
    local d = c.f.data
    if d == a or (d and d.action == a) then return c.f end
  end
end

return {
  name = "agb-609-vendor-p3",
  title = "A Buy to vendor step in Plan opens the Vendor tab with Min profit and Max price cleared and its deal listed; Plan does not say it is looking for deals while only the Vendor tab's filtered search runs",
  covers = { "agb-609-vendor-p3" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local st = P.db().settings

    -- The playground's vendor deals make copper, under the 50s a trade costs Plan (AGB-547): vendors pay a thousand
    -- times more in this game, so a deal clears it and Plan offers Buy to vendor.
    P.game("vendors pay a thousand times more", function()
      local function scaled(get)
        return function(...)
          local r = { get(...) }
          if r[11] then r[11] = r[11] * 1000 end
          return unpack(r, 1, math.max(select("#", get(...)), 11))
        end
      end
      C_Item.GetItemInfo = scaled(C_Item.GetItemInfo)
      if GetItemInfo then GetItemInfo = scaled(GetItemInfo) end
    end)

    P.step("the Vendor tab's own boxes hide every deal")
    P.open("vendor")
    P.wait(3)
    local vd = gm(P).vd
    if not P.expect(#vd.rows > 0, "the Vendor tab lists deals (" .. #vd.rows .. ")") then return end
    P.type(vd.minProfitBox.edit, "99999g")
    P.type(vd.maxPriceBox.edit, "1c")
    P.wait(3)
    P.eq(#vd.rows, 0, "Min profit 99999g and Max price 1c hide every deal")
    P.see(P.Ids.plain(A.L["Current min profit: %s"]:format(A.Util.CoinsShort(999990000))), "the empty list names the minimum")
    P.look("vendor tab with every deal filtered out")

    P.step("Plan offers Buy to vendor")
    P.open("plan")
    P.wait(3)
    local pv = gm(P).planView
    local action
    for _, a in ipairs(pv.result.actions) do if a.kind == "vendor" then action = a; break end end
    if not P.expect(action, "the Plan has a Buy to vendor action") then return end
    local row = rowFor(P, pv, action)
    for _ = 1, 40 do -- scroll the list down to the step, as a player does
      if row then break end
      P.wheel(pv.list.frame, -1)
      row = rowFor(P, pv, action)
    end
    if not P.expect(row, "the Buy to vendor step is a row of the Plan list") then return end
    P.click(row)
    P.see("Buy to vendor")
    P.look("plan with a Buy to vendor step selected")

    P.step("Open tool: the Vendor tab opens with both boxes cleared and the deal listed")
    local start = P.mark()
    P.click(pv.go)
    P.wait(3)
    vd = gm(P).vd
    P.eq(gm(P).mode, "vendor", "Open tool opens the Vendor tab")
    P.eq(st.vendorMinProfit, nil, "the Min profit is cleared")
    P.eq(st.vendorMaxPrice, nil, "the Max price is cleared")
    P.eq(vd.minProfitBox.edit:GetText(), "", "the Min profit box shows empty")
    P.eq(vd.maxPriceBox.edit:GetText(), "", "the Max price box shows empty")
    P.eq(st.vendorView, nil, "the Under the vendor price section is up")
    local listed
    for _, r in ipairs(vd.rows) do if r.key == action.target.key then listed = r end end
    if P.expect(listed, "the deal the Plan named is in the Vendor list") then
      P.see(listed.name, "its row is on screen")
    end
    P.eq(P.calls(nil, start + 1), 0, "nothing is bought")
    P.look("vendor tab opened from Plan")

    P.step("the Vendor tab's own filtered search runs, a frame at a time")
    local kept, settle = debugprofilestop, P.SETTLE
    local ms = 0
    debugprofilestop = function() ms = ms + 4; return ms end -- each unit of walk work costs half a frame: we assert waiting, not speed
    P.SETTLE = { 0 }
    P.type(vd.maxPriceBox.edit, "50g")
    P.wait(0.5) -- the tab refreshes its data after a typed change
    local walking = A.DEDeals.Pending(true)
    P.expect(walking, "the Vendor tab's filtered search is still running")
    if walking then
      P.see(PENDING, "the Vendor tab says it is looking")
      P.eq(A.DEDeals.Pending(), false, "the shared deal search is not waiting on it")
      P.step("Plan, while only the Vendor tab's search runs")
      P.open("plan")
      P.notSee(PENDING, "Plan does not say it is looking for deals")
      P.expect(A.DEDeals.Pending(true), "the Vendor tab's search still runs meanwhile")
    end
    debugprofilestop, P.SETTLE = kept, settle

    P.step("the Vendor tab's search finishes")
    P.open("vendor")
    P.wait(5)
    P.eq(A.DEDeals.Pending(true), false, "the search is done")
    P.notSee(PENDING, "and the Vendor tab no longer says it is looking")
    for _, r in ipairs(vd.rows) do
      if r.price > 500000 then P.emit("expectation", "fail", "max price", "a deal over the 50g Max price is listed: " .. tostring(r.name)) break end
    end
    P.type(vd.maxPriceBox.edit, "")
    P.wait(3)
  end,
}
