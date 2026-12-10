-- Controls are found through the add-on's frames and translated labels.
local H = {}

-- The control of a settings key (page.keys[key].control), the frame the page tagged for it.
function H.ctl(page, key)
  local k = page.keys[key]
  return k and k.control
end

-- Is the frame on screen where a click can reach it (not scrolled out of the page, not clipped away)?
function H.onScreen(P, f)
  if not (f and f:IsVisible()) then return false end
  for _, c in ipairs(P.Ids.controls(P.PG, { f }, nil, nil, true)) do
    if c.f == f then return not c.covered end
  end
  return false
end

-- Scrolls a page (its `scroll` frame) with the mouse wheel, as a player does, until the control shows.
function H.reach(P, page, f)
  if H.onScreen(P, f) then return true end
  local scroll = page.scroll
  for _, delta in ipairs({ -2, 2 }) do
    while true do
      local before = scroll:GetVerticalScroll()
      P.wheel(scroll, delta)
      if H.onScreen(P, f) then return true end
      if scroll:GetVerticalScroll() == before then break end
    end
  end
  P.emit("missing-control", "fail", "reach " .. P.Ids.label(f), "the control never scrolled into view: " .. P.Ids.label(f))
  return false
end

function H.clickCtl(P, page, f, o)
  if H.reach(P, page, f) then return P.click(f, o) end
  return false
end

-- The settings page, opened through the cog.
function H.settings(P)
  P.open("settings")
  return P.view().pages.settings
end

-- The nav entry of a section (Settings' left list) clicked; returns the page.
function H.section(P, page, key)
  P.click(page.rows[key])
  return page.section == key
end
return {
  {
    name = "settings-walk",
    title = "A player opens every Settings section from its nav entry and changes what other pages show",
    covers = {},
    features = { "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local SE = A.Settings
      local st = function() return A.DB.Get().settings end

      P.step("open Settings")
      local page = H.settings(P)
      P.eq(P.view().page, "settings", "the cog opens Settings")
      P.see(A.L["Search settings"], "the search box shows its prompt")

      P.step("every section in Ledger mode")
      local shown = SE.VisibleSections()
      P.eq(#shown, #SE.SECTIONS - 1, "Ledger mode lists every section but Goblinomics")
      for _, s in ipairs(shown) do
        P.expect(H.section(P, page, s.key), "the nav entry of " .. s.key .. " opens it")
        P.eq(st().settingsSection, s.key, "the open section is remembered")
        P.see(s.label, "the section's title is drawn")
        P.see(s.desc, "the section's description is drawn")
        P.look("settings " .. s.key)
      end
      P.expect(not page.rows.goblinomics:IsShown(), "the Goblinomics section is not listed in Ledger mode")

      P.step("search finds a setting and a click jumps to it")
      H.section(P, page, "general")
      local label = A.L["Text size"]
      P.type(page.search.edit, label)
      P.expect(page.hits:IsShown(), "typing in the search box shows the hits")
      local hit
      for i, rec in ipairs(page.hitList or {}) do if rec.text == label then hit = i end end
      P.expect(hit ~= nil, "the search finds the Text size setting")
      if hit then
        P.click(page.hits.rows[hit])
        P.eq(page.section, "look", "a click on the hit opens its section")
        P.expect(not page.hits:IsShown(), "the hit list closes")
        P.eq(page.search:GetText(), "", "the search box is cleared")
      end
      P.type(page.search.edit, "zzzqqq")
      P.see(A.L["No setting matches."], "a search with no match says so")
      P.escape()
      P.eq(page.search:GetText(), "", "Escape clears the search box")
      P.expect(not page.hits:IsShown(), "Escape closes the hit list")
      P.type(page.search.edit, A.L["Goblinomics mode"])
      local found = false
      for _, rec in ipairs(page.hitList or {}) do if rec.text == A.L["Goblinomics mode"] and rec.section == "general" then found = true end end
      P.expect(found, "the Goblinomics mode switch is found by its name in Ledger mode")
      P.escape()

      P.step("Goblinomics mode from Settings changes the window")
      H.section(P, page, "general")
      local sw = H.ctl(page, "goblinomics")
      P.expect(sw ~= nil, "the Goblinomics mode switch is tagged on the page")
      H.clickCtl(P, page, sw)
      P.eq(P.pro(), true, "the switch turns Goblinomics mode on")
      P.eq(P.view().page, "settings", "Settings stays open when the mode changes")
      P.expect(page.rows.goblinomics:IsShown(), "the Goblinomics section appears in the list")
      P.expect(P.view().tradeTabs and P.view().tradeTabs.plan and P.view().tradeTabs.plan:IsVisible(), "the trading tools row appears")
      H.section(P, page, "goblinomics")
      P.see(A.L["Min profit per deal"], "the Goblinomics section has its settings")
      P.look("settings goblinomics")
      local tabs = page.goblinTabs or {}
      P.expect(#tabs == #SE.GOBLIN_TABS, "a button per Goblinomics tab")
      for i, t in ipairs(SE.GOBLIN_TABS) do
        if tabs[i] then
          P.click(tabs[i])
          P.eq(st().settingsGoblinTab, t.key, "the " .. t.key .. " tab opens")
          P.look("settings goblinomics " .. t.key)
        end
      end
      H.section(P, page, "general")
      H.clickCtl(P, page, H.ctl(page, "goblinomics"))
      P.eq(P.pro(), false, "the switch turns it off again")
      P.expect(not page.rows.goblinomics:IsShown(), "the Goblinomics section leaves the list")

      P.step("modules switch pages off and on")
      H.section(P, page, "modules")
      local bags = page.moduleRows.bags
      P.expect(P.view().tabs.bags:IsVisible(), "the Bags tab is there")
      H.clickCtl(P, page, bags.check)
      P.eq(A.Modules.On("bags"), false, "the Bags module switches off")
      P.expect(not P.view().tabs.bags:IsVisible(), "the Bags tab leaves the nav")
      H.clickCtl(P, page, bags.check)
      P.eq(A.Modules.On("bags"), true, "the Bags module switches back on")
      P.expect(P.view().tabs.bags:IsVisible(), "the Bags tab returns")
      local minimap = page.moduleRows.minimap
      H.clickCtl(P, page, minimap.check)
      P.expect(not AHLedgerMinimapButton:IsShown(), "the minimap button hides when its module is off")
      H.clickCtl(P, page, minimap.check)
      P.expect(AHLedgerMinimapButton:IsShown(), "and returns")
      P.look("settings modules")

      P.step("the time range from General shows on the Ledger page")
      H.section(P, page, "general")
      local range = H.ctl(page, "range")
      local want = A.Market.RANGES[#A.Market.RANGES]
      H.reach(P, page, range)
      P.click(range)
      P.pick(want.full or want.label)
      P.eq(A.UI.Range(), want.key, "the range menu picks the range")
      P.open("ledger")
      P.eq(P.view().page, "ledger", "the Ledger tab opens")
      P.look("ledger with the chosen range")
      P.open("settings")

      P.step("chat and debug options agree with the slash commands")
      H.section(P, page, "chat")
      local dbg = H.ctl(page, "debug")
      H.clickCtl(P, page, dbg)
      P.eq(st().debug, true, "the Debug messages check turns debug on")
      P.slash("/fal debug")
      local on = false
      for _, line in ipairs(P.PG.chat) do if tostring(line):find(A.L["debug messages in chat are on; /fal log lists the debug log either way."], 1, true) then on = true end end
      P.expect(on, "/fal debug reports the setting the box turned on")
      H.clickCtl(P, page, dbg)
      P.eq(st().debug, false, "the box turns it off again")
      local pc = H.ctl(page, "priceCheck")
      H.clickCtl(P, page, pc)
      P.eq(st().priceCheck, true, "the price check box turns !pc on")
      H.clickCtl(P, page, pc)
      P.expect(st().priceCheck == nil, "and off")
      P.look("settings chat")
    end,
  },
  {
    name = "settings-look",
    title = "A player tries all five skins, the text sizes, the scale and Reset window in Settings > Look",
    covers = { "classic-dark-skin" },
    features = { "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local SE, S, UI = A.Settings, A.UI.Skin, A.UI
      local st = function() return A.DB.Get().settings end
      local page = H.settings(P)
      H.section(P, page, "look")
      local skin = H.ctl(page, "skin")

      P.step("the skin menu offers four skins without EllesmereUI")
      P.click(skin)
      local labels = {}
      for _, e in ipairs(P.menu()) do labels[e.label] = true end
      for _, k in ipairs(A.DB.SKIN_KEYS) do
        if k ~= "ellesmere" then P.expect(labels[UI.Themes[k].label], "the skin menu lists " .. k) end
      end
      P.expect(not labels[UI.Themes.ellesmere.label], "EllesmereUI's skin is not offered without EllesmereUI")
      P.escape()
      P.expect(not P.menuOpen(), "Escape closes the skin menu")

      P.step("EllesmereUI hands over its look")
      P.game("EllesmereUI hands the add-on its facade", function()
        A.Ellesmere.Attach({
          GetFont = function() return "Fonts\\FRIZQT__.TTF", "" end,
          GetAccentColor = function() return 0.9, 0.3, 0.6 end,
          GetPanelColor = function() return 0.1, 0.1, 0.12, 0.92 end,
        })
      end)
      P.expect(A.Ellesmere.Loaded(), "the add-on follows EllesmereUI once it attaches")

      for _, k in ipairs(A.DB.SKIN_KEYS) do
        P.step("skin " .. k)
        H.reach(P, page, skin)
        P.choose(skin, UI.Themes[k].label)
        P.eq(st().skin, k, "the skin is saved")
        P.eq(S.theme.name, k, "the window draws the " .. k .. " skin")
        P.look("skin " .. k)
        if k == "classicdark" then
          local th, c = S.theme, S.C
          P.expect(th.headRule and th.goldCheck and th.sideSel == "solid" and th.nav == "fill",
            "Classic dark has the gold rule under headings, gold check boxes, a filled tab and sidebar item")
          P.expect(c.bg[1] < 0.1 and c.panel[1] < 0.15 and c.panel[3] < 0.15, "the panels are flat near-black")
          P.expect(c.gold[1] > 0.9 and c.gold[2] > 0.7 and c.gold[3] < 0.2, "the accent is gold")
          for _, key in ipairs({ "ledger", "activity", "settings" }) do
            P.open(key)
            P.look("classic dark " .. key)
          end
          P.open("settings")
          H.section(P, page, "look")
        end
      end
      P.expect(math.abs(S.C.gold[1] - 0.9) < 0.01, "the EllesmereUI skin takes its accent colour")
      H.reach(P, page, skin)
      P.choose(skin, UI.Themes.stone.label)
      P.eq(S.theme.name, "stone", "back to the stock skin")

      P.step("text sizes")
      for _, t in ipairs(SE.TEXT_SIZES) do
        H.reach(P, page, H.ctl(page, "textSize"))
        P.click({ text = t.label, within = page.scroll })
        P.eq(SE.TextSize(st()).key, t.key, "the " .. t.key .. " text size is chosen")
        P.eq(S.textOffset, t.offset, "the fonts follow the " .. t.key .. " size")
        P.look("text size " .. t.key)
      end
      P.click({ text = SE.TEXT_SIZES[3].label, within = page.scroll })
      P.expect(st().textSize == nil, "the Normal size is the default, nothing saved")

      P.step("scale and Reset window")
      local scale = H.ctl(page, "scale")
      H.reach(P, page, scale)
      local want = SE.SCALES[#SE.SCALES]
      P.choose(scale, string.format("%d%%", math.floor(want * 100 + 0.5)))
      P.eq(st().scale, want, "the scale is saved")
      P.eq(P.window():GetScale(), want, "the window takes the scale")
      P.look("scale " .. want)
      P.choose(scale, "100%")
      P.expect(st().scale == nil or st().scale == 1, "100% is the default scale")
      P.size(1100, 700)
      local w0 = P.window():GetWidth()
      local rw = { text = A.L["Reset window"], within = page.scroll }
      if not P.has(rw) then for _ = 1, 20 do P.wheel(page.scroll, -2); if P.has(rw) then break end end end
      P.click(rw)
      P.expect(P.window():GetWidth() ~= w0, "Reset window puts the window back to its default size")
      P.eq(st().windowSize, nil, "no saved size is left")
    end,
  },
  {
    name = "settings-profiles",
    title = "A player creates, renames, uses and deletes profiles while keeping their records",
    covers = {},
    features = { "Setup, profiles and settings" },
    boot = { pro = false, size = "1100x700" },
    run = function(P)
      local A, L = P.A, P.A.L
      local profiles = A.Profiles
      local original = profiles.Active()
      local records = A.DB.Counts(A.DB.Get()).total
      local page = H.settings(P)
      H.section(P, page, "look")
      P.choose(H.ctl(page, "skin"), A.UI.Themes.terminal.label)
      local function general()
        page = H.settings(P)
        H.section(P, page, "general")
      end
      local function row(name)
        for _, r in ipairs(page.profileList.rows) do
          if r:IsShown() and r.profile == name then return r end
        end
        error("no profile row for " .. name)
      end
      -- Blizzard popup rendering is not part of the playground; press the accept action of the requested popup.
      local function accept(which, label, click, name)
        local show, pending = StaticPopup_Show
        StaticPopup_Show = function(id, _, _, data) pending = { id, data } end
        click()
        StaticPopup_Show = show
        if not P.expect(pending and pending[1] == which, "the profile action shows " .. which) then return end
        local dialog = StaticPopupDialogs[which]
        local popup = { editBox = { GetText = function() return name end } }
        P.press(label, dialog.OnAccept, popup, pending[2])
      end
      local function button(label) P.click({ text = L[label], within = page.scroll }) end

      P.step("copy the active profile and rename the copy")
      general()
      accept("AHLEDGER_NEW_PROFILE", "name and accept the copied profile", function() button("New copy of this profile...") end, "Release Copy")
      P.eq(profiles.Active(), "Release Copy", "the new copy becomes active")
      P.eq(A.UI.Skin.theme.name, "terminal", "the copy starts with the original profile's skin")
      general()
      accept("AHLEDGER_RENAME_PROFILE", "accept the new name", function()
        H.clickCtl(P, page, row("Release Copy").ren)
      end, "Release Renamed")
      P.eq(profiles.Active(), "Release Renamed", "Rename keeps the renamed profile active")

      P.step("a blank profile uses defaults and opens setup")
      accept("AHLEDGER_NEW_PROFILE", "name and accept the blank profile", function() button("New blank profile...") end, "Release Blank")
      P.eq(profiles.Active(), "Release Blank", "the new blank profile becomes active")
      P.eq(A.UI.Skin.theme.name, A.DB.DEFAULT_SKIN, "a blank profile does not copy the old skin")
      P.eq(P.view().page, "setup", "a blank profile opens setup")
      P.click(L["Skip setup"])
      general()

      P.step("use and delete from the profile rows")
      H.clickCtl(P, page, row("Release Renamed").use)
      P.eq(profiles.Active(), "Release Renamed", "Use switches to the renamed profile")
      P.eq(A.UI.Skin.theme.name, "terminal", "Use applies that profile's skin immediately")
      general()
      accept("AHLEDGER_DELETE_PROFILE", "confirm deleting the inactive profile", function()
        H.clickCtl(P, page, row("Release Blank").del)
      end)
      P.notSee("Release Blank", "the deleted profile leaves the list")
      H.clickCtl(P, page, row(original).use)
      P.eq(profiles.Active(), original, "the original profile can still be used")
      P.eq(A.DB.Counts(A.DB.Get()).total, records, "profiles share the same records")
      P.look("profiles after switching")
    end,
  },
  {
    name = "settings-keys",
    title = "In Settings > Key bindings, Escape cancels a binding, a key sets it and Clear removes it",
    covers = {},
    features = { "Setup, profiles and settings" },
    run = function(P)
      local A, L = P.A, P.A.L
      local page = H.settings(P)
      H.section(P, page, "keys")
      P.look("key bindings")
      local function key(k)
        -- PG.key only dispatches to a focused EditBox. A captured input goes to the actual button handler.
        P.press("press " .. k, page.keyButton:GetScript("OnKeyDown"), page.keyButton, k)
      end
      P.step("cancel a key capture")
      P.eq(P.Ids.text(page.keyButton), L["Not Bound"], "there is no existing binding")
      P.click(page.keyButton)
      P.eq(P.Ids.text(page.keyButton), L["Press a key..."], "the button prompts for a key")
      key("ESCAPE")
      P.eq(P.Ids.text(page.keyButton), L["Not Bound"], "Escape leaves the binding unset")
      P.step("assign and clear a key")
      P.click(page.keyButton)
      key("F8")
      P.eq(A.Settings.BoundKeys()[1], "F8", "the game now binds F8 to the Ledger")
      P.eq(P.Ids.text(page.keyButton), "F8", "the key name is shown in Settings")
      P.click(page.clearKey)
      P.eq(A.Settings.BoundKeys()[1], nil, "Clear removes the binding from the game")
      P.eq(P.Ids.text(page.keyButton), L["Not Bound"], "Settings shows the cleared binding")
    end,
  },
  {
    name = "settings-persist",
    title = "The selected skin, text size and Goblinomics mode survive /reload",
    covers = {},
    features = { "Setup, profiles and settings", "Installing and where data lives" },
    phases = {
      function(P)
        local A = P.A
        local page = H.settings(P)
        P.step("turn on Goblinomics and choose a skin and text size")
        H.section(P, page, "general")
        local mode = H.ctl(page, "goblinomics")
        if P.pro() then P.click(mode) end
        P.click(mode)
        P.eq(P.pro(), true, "the switch turns the mode on")
        H.section(P, page, "look")
        P.choose(H.ctl(page, "skin"), A.UI.Themes.classicdark.label)
        P.click({ text = A.L["Large"], within = page.scroll })
        P.eq(A.UI.Skin.theme.name, "classicdark", "Classic dark is drawn before reload")
        P.eq(A.Settings.TextSize(A.DB.Get().settings).key, "large", "Large is selected before reload")
        P.look("Look settings before reload")
      end,
      function(P)
        local A = P.A
        P.step("read the window after reload")
        P.eq(P.pro(), true, "Goblinomics remains on")
        P.eq(A.UI.Skin.theme.name, "classicdark", "the active skin is still Classic dark")
        P.eq(A.Settings.TextSize(A.DB.Get().settings).key, "large", "the selected size is still Large")
        P.expect(A.UI.Skin.textOffset > 0, "the window paints the larger text")
        local page = H.settings(P)
        P.expect(page.rows.goblinomics:IsShown(), "Goblinomics settings are still listed")
        H.section(P, page, "look")
        P.eq(P.Ids.text(H.ctl(page, "skin")), A.UI.Themes.classicdark.label, "the skin picker still shows Classic dark")
        P.look("Look settings after reload")
      end,
    },
  },
  {
    name = "alerts-flash-and-fade",
    title = "A player opts into flashing for a deal and fades the Ledger only while moving",
    covers = { "fal-296-flash-fade" },
    features = { "Alerts and chat" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local settings = A.DB.Get().settings
      local fade = A.UI.WindowFade
      local page = H.settings(P)
      H.section(P, page, "chat")
      local flash, move, opacity = H.ctl(page, "flashOnDeal"), H.ctl(page, "fadeMoving"), H.ctl(page, "fadeMovingPct")
      P.step("flash and fade are opt-in")
      P.eq(A.Chime.FlashOn(settings), false, "the flash starts off")
      P.eq(fade.Enabled(settings), false, "fading starts off")
      H.clickCtl(P, page, flash)
      P.eq(A.Chime.FlashOn(settings), true, "the Flash checkbox turns the taskbar flash on")
      H.clickCtl(P, page, move)
      P.eq(fade.Enabled(settings), true, "the Fade checkbox turns fading on")
      H.reach(P, page, opacity)
      P.choose(opacity, "60%")
      P.eq(fade.Pct(settings), 60, "the requested opacity is saved")
      P.look("Chat & alerts options")

      P.step("move, stop, and move again with Fade off")
      local speed, readSpeed = 0, GetUnitSpeed
      GetUnitSpeed = function() return speed end
      local win = P.window()
      local alpha = win:GetAlpha()
      speed = 7
      P.wait(0.5)
      P.eq(win:GetAlpha(), 0.6, "the visible window fades to 60% while moving")
      speed = 0
      P.wait(0.5)
      P.eq(win:GetAlpha(), alpha, "the window returns to its original opacity on stopping")
      speed = 7
      H.clickCtl(P, page, move)
      P.wait(0.5)
      P.eq(win:GetAlpha(), alpha, "turning Fade off keeps the window opaque while moving")
      GetUnitSpeed = readSpeed

      P.step("a new Sniper deal chimes and flashes")
      -- The player scans from the AH panel's Scan button. The first scan since the AH opened only seeds the alerts; the
      -- game then shows a cheaper listing, so the next scan finds a deal the player has not seen.
      local Sn = A.Sniper
      local flashClient, playSound = FlashClientIcon, PlaySound
      local flashes, sounds = 0, 0
      FlashClientIcon = function() flashes = flashes + 1 end
      PlaySound = function() sounds = sounds + 1 end
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
      -- A press on a finished scan starts the next one; each press searches one item.
      local function scanAll()
        for _ = 1, 40 do
          P.click(panel.scanBtn)
          P.wait(1)
          if Sn.Status().done then return true end
        end
        return false
      end
      P.expect(scanAll(), "the first Scan finishes")
      P.eq(flashes, 0, "the first scan seeds the alerts without flashing")
      P.eq(sounds, 0, "the first scan seeds the alerts without a chime")
      local cheaper = C_AuctionHouse.GetCommoditySearchResultInfo
      P.game("every commodity listing is one copper cheaper now", function()
        C_AuctionHouse.GetCommoditySearchResultInfo = function(id, i)
          local r = cheaper(id, i)
          if r and r.unitPrice and r.unitPrice > 1 then r.unitPrice = r.unitPrice - 1 end
          return r
        end
      end)
      P.expect(scanAll(), "the next Scan finishes")
      P.expect(sounds >= 1, "a new listing in the next scan chimes")
      P.eq(flashes, sounds, "every chime also flashes the taskbar icon")
      P.look("AH Sniper after the deal", { panel })
      FlashClientIcon, PlaySound = flashClient, playSound
      P.game("the listings return to their old prices", function() C_AuctionHouse.GetCommoditySearchResultInfo = cheaper end)

      P.step("the window and the AH panel both fade while moving")
      P.slash("/fal")
      P.expect(win:IsShown() and panel:IsShown(), "the window and the AH panel are both open")
      H.reach(P, page, move)
      if not fade.Enabled(settings) then H.clickCtl(P, page, move) end
      local panelAlpha, winAlpha = panel:GetAlpha(), win:GetAlpha()
      speed = 7
      GetUnitSpeed = function() return speed end
      P.wait(0.5)
      P.eq(panel:GetAlpha(), 0.6, "the AH panel fades to 60% while moving")
      P.eq(win:GetAlpha(), 0.6, "the window fades to 60% while moving")
      speed = 0
      P.wait(0.5)
      P.eq(panel:GetAlpha(), panelAlpha, "the AH panel returns to its opacity on stopping")
      P.eq(win:GetAlpha(), winAlpha, "the window returns to its opacity on stopping")
      GetUnitSpeed = readSpeed
      P.ah(false)
    end,
  },
  {
    name = "quest-keeps-trade-cache",
    title = "Collecting quest gold leaves the Activity trade tooltip and its cached history unchanged",
    covers = { "fal-255-trade-version" },
    features = { "Activity" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      P.step("read a traded item's details")
      P.open("activity")
      local page = P.view().pages.activity
      local row, before
      for _, c in ipairs(P.all({ within = page.frame, kind = "Button" })) do
        if c.f:GetScript("OnEnter") then
          local tip = P.hover(c.f)
          if tip and tip:find(A.L["Deposit"], 1, true) then row, before = c.f, tip; break end
        end
      end
      if not P.expect(row ~= nil, "the Activity table shows a posting's tooltip") then return end
      P.unhover()
      local db, clock = A.DB.Get(), time()
      local sale = db.sales[#db.sales]
      local item = { itemID = sale.itemID, name = sale.itemName }
      local warmed = A.ItemStats.LastTrades(db, item, clock)
      local trade, version, count = A.Data.tradeVersion, A.Data.version, #A.DB.Get().other
      P.step("turn in a quest for 500 copper")
      P.event("QUEST_TURNED_IN", 123, 0, 500)
      local other = A.DB.Get().other
      P.eq(#other, count + 1, "the quest gold is recorded")
      P.eq(other[#other].amount, 500, "the recorded reward is what the game reported")
      P.expect(A.Data.version > version, "the gold record triggers a data refresh")
      P.eq(A.Data.tradeVersion, trade, "the gold record does not invalidate trade caches")
      P.expect(rawequal(A.ItemStats.LastTrades(db, item, clock), warmed), "the tooltip's trade cache entry stays warm")
      P.eq(P.hover(row), before, "the posting's tooltip is still the same")
    end,
  },
  {
    name = "played-own-reply",
    title = "The session keeps only the first time-played reply following the add-on's request",
    covers = { "fal-309-played-own-reply" },
    features = { "Alerts and chat" },
    boot = { data = "empty" },
    run = function(P)
      local A = P.A
      local calls, saved = 0, RequestTimePlayed
      RequestTimePlayed = function() calls = calls + 1 end
      local session = A.CaptureRec.Session()
      P.step("ignore an unsolicited time-played event")
      P.event("TIME_PLAYED_MSG", 3600, 1200)
      P.eq(session.played, nil, "a reply with no add-on request is ignored")
      P.step("store just the first reply to our request")
      P.wait(8)
      P.eq(calls, 1, "the recorder asks the game for played time once")
      P.event("TIME_PLAYED_MSG", 7200, 1400)
      P.eq(session.played, 7200, "the requested total time is recorded")
      P.eq(session.playedLevel, 1400, "the requested level time is recorded")
      P.event("TIME_PLAYED_MSG", 9000, 1700)
      P.eq(session.played, 7200, "a second reply does not overwrite the recorded total")
      P.eq(session.playedLevel, 1400, "a second reply does not overwrite the recorded level time")
      RequestTimePlayed = saved
    end,
  },
  {
    name = "played-late-reply",
    title = "A time-played reply that arrives after the request window is ignored",
    covers = { "fal-309-played-own-reply" },
    features = { "Alerts and chat" },
    boot = { data = "empty" },
    run = function(P)
      local calls, saved = 0, RequestTimePlayed
      RequestTimePlayed = function() calls = calls + 1 end
      P.step("let the request window expire")
      P.wait(8)
      P.eq(calls, 1, "the request went out")
      P.wait(16)
      P.event("TIME_PLAYED_MSG", 7200, 1400)
      P.eq(P.A.CaptureRec.Session().played, nil, "a late reply does not change the session")
      RequestTimePlayed = saved
    end,
  },
}
