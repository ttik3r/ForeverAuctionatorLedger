-- Sniper wheel buying (off until the player turns it on), and the Plan fixes: the AH panel's Plan tab and the Plan
-- export show the Plan page's own profit, an ended target set keeps its rows, the Plan leaves out what the Sniper
-- searched today after the AH closes, and the Enchanting skill is found in any game language.

-- ------------------------------------------------------------------------------------------------- helpers
local function sniperPage(P) return P.view().pages.goldmaking end

-- The row of a window list (a Lists.lua list: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

-- The player's press on a StaticPopup button: the mock shows no popup frame, so a journey runs the dialog's own
-- handler as the player's press. text is what the player types into the dialog's box.
local function catchPopups(P)
  local rec = { shown = {} }
  local real = StaticPopup_Show
  StaticPopup_Show = function(which, text, text2, data)
    local d = { which = which, text = text, text2 = text2, data = data }
    rec.shown[#rec.shown + 1] = d
    rec.last = d
    return d
  end
  function rec.restore() StaticPopup_Show = real end
  function rec.accept(text, desc)
    local d = rec.last
    local dlg = d and StaticPopupDialogs[d.which]
    if not dlg then P.emit("missing-control", "fail", desc, "no popup is showing"); return end
    rec.last = nil
    local self = { editBox = { GetText = function() return text or "" end } }
    P.press("press " .. (dlg.button1 or "OK") .. " in the window: " .. (desc or d.which), function() dlg.OnAccept(self, d.data) end)
  end
  return rec
end

-- Is the frame on screen where a click can reach it (not scrolled out of the page, not clipped away)?
local function onScreen(P, f)
  if not (f and f:IsVisible()) then return false end
  for _, c in ipairs(P.Ids.controls(P.PG, { f }, nil, nil, true)) do
    if c.f == f then return not c.covered end
  end
  return false
end

-- Scrolls a page with the mouse wheel until the control shows, then clicks it.
local function clickOnPage(P, page, f)
  if not onScreen(P, f) then
    for _, delta in ipairs({ -2, 2 }) do
      while not onScreen(P, f) do
        local before = page.scroll:GetVerticalScroll()
        P.wheel(page.scroll, delta)
        if page.scroll:GetVerticalScroll() == before then break end
      end
      if onScreen(P, f) then break end
    end
  end
  return P.click(f)
end

-- ----------------------------------------------------------------------- Auctionator's prices (the server's side)
local function auctionatorLastSaw(P, id, days)
  P.ages = P.ages or {}
  if not P.agesPatched then
    local api = Auctionator.API.v1
    local real = api.GetAuctionAgeByItemID
    api.GetAuctionAgeByItemID = function(caller, item)
      if type(item) == "number" and P.ages[item] then return P.ages[item] end
      return real(caller, item)
    end
    P.agesPatched = true
  end
  P.ages[id] = days
end
local function auctionatorPrices(P, id, o)
  local D = P.PG.data
  local key = tostring(id)
  local today, n, h = D.today(), #o.lows, {}
  for i, low in ipairs(o.lows) do
    h[i] = { rawDay = today - (o.ago or 0) - (n - i), minSeen = low, maxSeen = math.floor(low * 1.1), available = o.listed[i] }
  end
  D.hist[key] = h
  D.cur[key] = o.now or o.lows[n]
  Auctionator.Database.db[key] = { m = D.cur[key] }
  auctionatorLastSaw(P, id, o.age)
end
local function auctionatorScanned(P)
  P.game("Auctionator finishes a scan", function()
    for _, cb in ipairs(P.PG.data.dbCallbacks) do cb() end
  end)
end
local function steadyLows(base, n)
  local t = {}
  for i = 1, n do t[i] = math.floor(base * (1 + ((i * 7) % 5 - 2) * 0.01)) end
  return t
end
local function dipToday(base, n, today)
  local t = steadyLows(base, n)
  t[n] = today
  return t
end
local function listedFalling(start, perDay, n)
  local t = {}
  for i = 1, n do t[i] = start - perDay * (i - 1) end
  return t
end

-- One real dip Sniper recommends (usual 28g, 15g today, steady for two weeks, about four units a day leave), the
-- other Goblinomics tools off so the Plan holds only buys.
local DIP = 7077
local function dipMarket(P)
  local A = P.A
  P.game("the player keeps to buying: Disenchant, Vendor and Crafts are off", function()
    for _, m in ipairs({ "disenchant", "vendor", "crafts" }) do A.Modules.Set(m, false) end
  end)
  auctionatorPrices(P, DIP, { lows = dipToday(280000, 14, 150000), listed = listedFalling(60, 4, 14) })
  auctionatorScanned(P)
  P.wait(65) -- the add-on reads Auctionator's prices again after a minute
end

-- The Plan page's rows (data) with their row frames.
local function planRows(P, pv)
  local out = {}
  for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
    local d = c.f.data
    if d and not d.divider and d.itemID then out[#out + 1] = { d = d, row = c.f } end
  end
  return out
end
local function cellText(P, pv, row, key)
  for i, col in ipairs(pv.list.columns) do
    if col.key == key then local c = row.cells and row.cells[i]; return c and c.fs and P.Ids.plain(c.fs:GetText() or "") or "" end
  end
  return ""
end

-- A CSV text as rows of fields (quotes and doubled quotes), as a spreadsheet reads it.
local function parseCSV(text)
  local rows, row, field, q = {}, {}, {}, false
  local i, n = 1, #text
  while i <= n do
    local c = text:sub(i, i)
    if q then
      if c == '"' and text:sub(i + 1, i + 1) == '"' then field[#field + 1] = '"'; i = i + 1
      elseif c == '"' then q = false
      else field[#field + 1] = c end
    elseif c == '"' then q = true
    elseif c == "," then row[#row + 1] = table.concat(field); field = {}
    elseif c == "\n" then row[#row + 1] = table.concat(field); field = {}; rows[#rows + 1] = row; row = {}
    else field[#field + 1] = c end
    i = i + 1
  end
  if #field > 0 or #row > 0 then row[#row + 1] = table.concat(field); rows[#rows + 1] = row end
  return rows
end

-- Scans one My list item at the AH, as the Sniper journeys do; returns its first commodity row's data after opening
-- the window on the Sniper.
local function scanMyList(P)
  local A = P.A
  P.ah(true)
  local panel = A.UI.AHPanelFrame()
  for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
  P.click(panel.scanBtn)
  P.wait(1)
  P.click(panel.open)
  P.open("snipe")
  return sniperPage(P)
end

return {
  -- ------------------------------------------------------------------------------------ mouse-wheel buying
  {
    name = "sniper-wheel-opt-in",
    title = "A fresh Goblinomics player's mouse wheel over the Sniper results never buys, until they turn it on in Settings",
    covers = { "fal-382-wheel-off" },
    features = { "Goblinomics tools", "Setup, profiles and settings" },
    boot = { pro = true },
    run = function(P)
      local A, Sn = P.A, P.A.Sniper
      local st = A.DB.Get().settings
      P.eq(st.sniperWheel, nil, "a fresh player has no wheel setting saved")

      P.step("scan a listing and arm its purchase")
      local start = P.mark()
      local dp = scanMyList(P)
      local row = rowOf(P, dp.rlist, function(h) return h.rank == 1 and h.commodity end)
      if not P.expect(row ~= nil, "the scan ranked a commodity listing first") then return end
      local unit = row.data.unitPrice
      -- The mock scrolls a ScrollBox itself and never runs the add-on's mouse-wheel hook, which the game runs on a
      -- tick over the results: the journey fires that script as the player's wheel press.
      local function wheel(delta)
        P.press("wheel " .. delta .. " over the results", P.PG.fire, sniperPage(P).rlist.scrollBox, "OnMouseWheel", delta)
      end
      local popups = catchPopups(P)
      P.click({ text = "Buy", within = row })
      local quote = Sn.Pending()
      if not P.expect(quote and quote.status == "confirm", "Buy quotes the commodity") then popups.restore(); return end
      P.event("COMMODITY_PRICE_UPDATED", unit, unit * quote.qty)
      P.wait(Sn.WHEEL_PAUSE + 0.5)
      P.expect(Sn.Pending() and Sn.Pending().armed, "the purchase is armed at the quoted price")
      P.notSee("Pause on the wheel", "no wheel hint before a tick")

      P.step("a wheel tick up over the results, after the pause, buys nothing")
      wheel(1)
      P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 0, "wheel buying is off by default: a wheel tick does not pay")
      P.expect(Sn.Pending() and Sn.Pending().armed, "the armed purchase waits for a click on Confirm")
      P.wait(Sn.WHEEL_PAUSE + 0.5)
      wheel(1)
      P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 0, "not after another pause either")
      wheel(-1)
      P.expect(Sn.Pending() and Sn.Pending().armed, "a wheel tick down keeps the armed purchase too")

      P.step("Settings shows the checkbox off, and the player turns it on")
      P.open("settings")
      local page = P.view().pages.settings
      P.click(page.rows.goblinomics)
      P.settingsTab("sniper")
      local ctl = page.keys.sniperWheel and page.keys.sniperWheel.control
      if not P.expect(ctl ~= nil, "Settings has the wheel checkbox") then popups.restore(); return end
      P.see(A.L["Mouse wheel over the results buys (up) or skips (down)"])
      P.expect(not ctl:GetChecked(), "the checkbox is off by default")
      clickOnPage(P, page, ctl)
      P.eq(st.sniperWheel, true, "the checkbox saves wheel buying on")
      P.expect(ctl:GetChecked(), "the checkbox shows on")

      P.step("back on the Sniper, a wheel tick right after the pause buys")
      P.open("snipe")
      dp = sniperPage(P)
      P.wait(Sn.WHEEL_PAUSE + 0.5)
      wheel(1)
      P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 1, "with wheel buying on, a wheel tick after the pause confirms")
      popups.restore()
    end,
  },

  -- ------------------------------------------------------------------------------------ the AH panel and the export
  {
    name = "plan-profit-everywhere",
    title = "The AH panel's Plan tab and the Plan's CSV export show the Plan page's own profit and return",
    covers = { "fal-382-plan-fixes" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      dipMarket(P)

      P.step("the Plan page shows a row whose profit is after the chance to sell")
      P.open("plan")
      P.wait(2)
      local pv = sniperPage(P).planView
      local rows = planRows(P, pv)
      local r
      for _, x in ipairs(rows) do if x.d.itemID == DIP then r = x end end
      if not P.expect(r ~= nil, "the Plan lists the Recommended deal") then return end
      local net, profit = math.floor(r.d.net + 0.5), math.floor(r.d.profit + 0.5)
      P.expect(net ~= profit, "the deal's net (" .. net .. ") is not its profit if everything sells (" .. profit .. ")")
      local pageProfit = cellText(P, pv, r.row, "profit"):gsub("%s", "")
      P.expect(pageProfit ~= "", "the Profit cell shows an amount")

      P.step("the AH panel's Plan tab shows the same amount for that row")
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      for _, tab in ipairs(panel.tabs) do if tab.key == "plan" then P.click(tab); break end end
      P.eq(panel.section.name:GetText(), "Plan", "the panel opens the Plan tab")
      P.wait(2)
      local panelRow
      for _, pr in ipairs(panel.rows) do
        if pr:IsShown() and pr.e and pr.e.itemID == DIP then panelRow = pr end
      end
      if P.expect(panelRow ~= nil, "the Plan tab lists the deal") then
        local shown = P.Ids.plain(panelRow.amount:GetText() or ""):gsub("%s", "")
        P.eq(shown, pageProfit, "the panel's amount is the Plan page's Profit, not the profit if everything sells")
      end
      P.look("AH panel Plan", { panel })
      P.ah(false)

      P.step("the Plan's CSV export has the same Profit and Return %")
      P.open("plan")
      P.open("settings")
      local page = P.view().pages.settings
      P.click(page.rows.data)
      P.settingsTab("export")
      local btn = { text = A.L["Export CSV..."], within = page.scroll }
      if not P.has(btn) then
        for _ = 1, 20 do P.wheel(page.scroll, -2); if P.has(btn) then break end end
      end
      P.click(btn)
      local box = AHLedgerExportFrame
      if not P.expect(box and box:IsShown(), "Export CSV opens a copyable window") then return end
      local csv = parseCSV(box.edit:GetText())
      P.escape()
      P.eq(csv[1] and csv[1][6], "Profit", "the sixth column is Profit")
      local line
      for _, f in ipairs(csv) do if f[3] == r.d.itemName then line = f end end
      if P.expect(line ~= nil, "the export has the deal's line") then
        P.eq(tonumber(line[6]), net, "the export's Profit is the plan's net")
        P.eq(line[7], r.d.ret and string.format("%.0f", r.d.ret * 100) or "", "the export's Return % is the plan's return")
      end
    end,
  },

  -- ------------------------------------------------------------------------------------ ended target sets
  {
    name = "targets-ended-set-keep",
    title = "A row of an ended target set keeps its set when its keep changes, and a keep of 0 removes it",
    covers = { "fal-382-plan-fixes" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local T, db = A.Targets, A.DB.Get()
      local ITEM = 4501
      local set
      P.game("last week's raid set is saved with an item kept in it", function()
        set = T.AddSet(db, "Raid", "2000-01-01")
        T.SetKeep(db, ITEM, 3, { set = set })
      end)
      P.step("open Targets and pick the ended set")
      P.open("snipe")
      local dp = sniperPage(P)
      P.click(dp.targetsButton)
      local tp = dp.targets
      P.expect(tp.frame:IsVisible(), "Targets opens")
      local label
      for _, s in ipairs(T.Sets(db, time())) do if s.id == set then label = s.label end end
      P.choose(tp.picker, label .. " (ended)")
      local row = rowOf(P, tp.list, function(d) return d.itemID == ITEM end)
      if not P.expect(row ~= nil, "the ended set's row is listed") then return end

      P.step("a new keep stays in the ended set")
      local popups = catchPopups(P)
      P.click(row)
      P.eq(popups.last and popups.last.which, "AHLEDGER_TARGET_KEEP", "a click on the row asks for its keep")
      popups.accept("5", "keep 5")
      local e = T.Items(db)[ITEM]
      P.expect(e and e.keep == 5, "the keep is 5")
      P.eq(e and e.set, set, "the row is still in the ended set, not moved out to the live targets")
      P.expect(rowOf(P, tp.list, function(d) return d.itemID == ITEM and d.keep == 5 end) ~= nil, "the set's list shows the new keep")

      P.step("a keep of 0 removes it")
      row = rowOf(P, tp.list, function(d) return d.itemID == ITEM end)
      P.click(row)
      popups.accept("0", "keep 0")
      P.eq(T.Items(db)[ITEM], nil, "a keep of 0 removes the row")
      P.expect(rowOf(P, tp.list, function(d) return d.itemID == ITEM end) == nil, "the row leaves the set's list")
      popups.restore()
      P.look("targets after removing", { P.window() })
    end,
  },

  -- ------------------------------------------------------------------------------------ searched items stay out
  {
    name = "plan-after-sniper-search",
    title = "Plan does not offer again a Recommended deal the Sniper searched today, after the player closes the AH",
    covers = { "fal-382-plan-fixes" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A, Sn = P.A, P.A.Sniper
      dipMarket(P)
      P.step("before any search the Plan offers the deal")
      P.open("plan")
      P.wait(2)
      local pv = sniperPage(P).planView
      local function offered()
        for _, x in ipairs(planRows(P, pv)) do if x.d.itemID == DIP then return true end end
        return false
      end
      P.expect(offered(), "the Plan lists the Recommended deal")
      P.eq(Sn.Searched()[DIP], nil, "nothing is searched yet")

      P.step("the player scans the Recommended deals at the AH")
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
      local presses = 0
      while not Sn.Status().done and presses < 40 do
        presses = presses + 1
        P.click(panel.scanBtn)
        P.wait(1)
      end
      P.expect(Sn.Status().done, "the scan went through the deals")
      P.expect(Sn.Searched()[DIP], "the Sniper searched the deal's item live")

      P.step("closing the AH keeps what was searched, and the Plan leaves the deal out")
      P.ah(false)
      P.expect(Sn.Searched()[DIP], "the searched item is still known after the AH closes")
      P.open("snipe")
      P.open("plan")
      P.wait(2)
      pv = sniperPage(P).planView
      P.expect(not offered(), "the Plan does not offer the deal the Sniper already searched today")
      P.look("plan after the search", { P.window() })

      P.step("another day it is a fresh deal again")
      P.wait(86400)
      P.eq(Sn.Searched()[DIP], nil, "the next day nothing is searched")
    end,
  },

  -- ------------------------------------------------------------------------------------ Enchanting in any language
  {
    name = "plan-enchanting-any-language",
    title = "A German-client enchanter's Plan offers disenchanting from the profession list, without opening Enchanting",
    covers = { "fal-382-plan-fixes" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local realGP, realGPI = GetProfessions, GetProfessionInfo
      local function deActions()
        local out = {}
        for _, a in ipairs(sniperPage(P).planView.result.actions) do
          if a.kind == "de" then out[#out + 1] = a end
        end
        return out
      end

      P.step("a character with no Enchanting reading, whose client lists Verzauberkunst at skill 300")
      P.game("the saved readings hold no Enchanting skill, and no Plan floor hides a small profit", function()
        A.DB.Get().profSkill = {}
        A.DB.Get().settings.planMinProfit = 0
      end)
      P.eq(A.DEDeals.Skill(A.DB.Get(), A.Util.Char()), nil, "no Enchanting skill is known")
      P.game("the client's profession list holds Verzauberkunst (skill line 333), skill 300", function()
        GetProfessions = function() return 1 end
        GetProfessionInfo = function() return "Verzauberkunst", 136244, 300, 300, 0, 0, 333 end
      end)
      P.event("SKILL_LINES_CHANGED")
      P.eq(A.DEDeals.Skill(A.DB.Get(), A.Util.Char()), 300, "the Enchanting skill is read from the profession list under its German name")
      P.eq(A.DB.Get().profSkill[A.Util.Char()].Enchanting, nil, "no English-named reading was ever stored")

      P.step("the Plan offers disenchants for that skill")
      P.open("plan")
      P.wait(3)
      local des = deActions()
      if P.expect(#des > 0, "the Plan offers a disenchant") then
        for _, a in ipairs(des) do
          P.expect(a.why:find("you have 300", 1, true), "the disenchant of " .. tostring(a.itemName) .. " is weighed against the enchanter's 300 skill", a.why)
        end
      end
      P.look("plan with disenchants", { P.window() })
      P.game("the client is back to normal", function() GetProfessions, GetProfessionInfo = realGP, realGPI end)
    end,
  },
}
