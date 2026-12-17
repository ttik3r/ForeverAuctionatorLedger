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

-- A card of Settings opened by its section's row and its header, as the player does (P.settingsCard).
function H.card(P, page, section, card)
  return P.settingsCard(section, card)
end

-- The card a setting key lives in (Settings.WHERE), opened.
function H.at(P, page, key)
  local at = P.A.Settings.WHERE[key]
  return P.settingsCard(at[1], at[2])
end

-- Every card of a section open, the page scrolled back to its top.
function H.openAll(P, page, section)
  P.click(page.rows[section])
  for _, c in ipairs(P.A.Settings.CARDS[section] or {}) do
    local card = page.cards[c.key]
    if card and card.frame:IsVisible() then P.settingsCard(section, c.key) end
  end
  for _ = 1, 60 do
    local before = page.scroll:GetVerticalScroll()
    if before <= 0 then break end
    P.wheel(page.scroll, 4)
    if page.scroll:GetVerticalScroll() == before then break end
  end
end

-- Is the frame inside the settings scroll area (its rows and headings, not scrolled out of it)?
function H.inScroll(page, f)
  local sc = page.scroll
  return f and f:IsVisible() and sc:IsVisible() and f:GetTop() <= sc:GetTop() + 0.5 and f:GetBottom() >= sc:GetBottom() - 0.5 or false
end

-- The sidebar top to bottom as the player sees it: the visible sections (by key). Every row must lie in its panel
-- and clear of the next one.
function H.sidebar(P, page, where)
  local items = {}
  for key, row in pairs(page.rows) do
    if row:IsVisible() then items[#items + 1] = { key, row } end
  end
  table.sort(items, function(a, b) return a[2]:GetTop() > b[2]:GetTop() end)
  local panel = page.rows.everyday:GetParent()
  local keys = {}
  for i, it in ipairs(items) do
    keys[i] = it[1]
    local f, nx = it[2], items[i + 1]
    P.expect(f:GetBottom() >= panel:GetBottom() - 0.5 and f:GetTop() <= panel:GetTop() + 0.5,
      where .. ": the sidebar item " .. it[1] .. " is outside its panel")
    if nx then
      P.expect(f:GetBottom() >= nx[2]:GetTop() - 0.5, where .. ": the sidebar item " .. it[1] .. " overlaps " .. nx[1])
    end
  end
  return table.concat(keys, ",")
end

-- A hit row of the search list (a setting under its place's bar), by section (and card) and label.
function H.hitRow(page, section, text, card)
  for _, r in ipairs(page.hits.rows) do
    if r:IsShown() and r.rec.section == section and r.rec.text == text and (not card or r.rec.tab == card) then return r end
  end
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

-- The check rows (name left, box right) the player sees in the open Settings page, top to bottom.
function H.checkRows(P, page)
  local rows = {}
  for _, e in ipairs(P.PG.frameOrder()) do
    local f = e.f
    if f.box and f.tick and f.fs and f.fs:GetObjectType() == "FontString" and (f.fs:GetText() or "") ~= "" and H.inScroll(page, f) then
      local p = f
      while p and p ~= page.scroll do p = p:GetParent() end
      if p then rows[#rows + 1] = f end
    end
  end
  table.sort(rows, function(a, b)
    if math.abs(a:GetTop() - b:GetTop()) > 1 then return a:GetTop() > b:GetTop() end
    return a:GetLeft() < b:GetLeft()
  end)
  return rows
end

-- Each row has its name left of its box on one line, whole and inside the page; returns the number of columns
-- (distinct left edges) and of rows that share a line with another.
function H.rowGeometry(P, page, rows, where)
  local lefts, paired = {}, 0
  local right = page.scroll:GetRight()
  for i, f in ipairs(rows) do
    local label = f.fs:GetText()
    P.expect(f.fs:GetRight() <= f.box:GetLeft() + 0.5 and f.fs:GetLeft() < f.box:GetLeft(),
      where .. ": the name of " .. label .. " is not left of its box")
    local mid = (f.box:GetTop() + f.box:GetBottom()) / 2
    P.expect(mid <= f.fs:GetTop() + 0.5 and mid >= f.fs:GetBottom() - 0.5,
      where .. ": the name of " .. label .. " is not on the box's line")
    P.expect(f.box:GetRight() <= right + 0.5 and f:GetLeft() >= page.scroll:GetLeft() - 0.5,
      where .. ": the row of " .. label .. " runs off the settings page")
    P.expect(not P.PG.textLayout(f.fs, f.fs:GetWidth()).cut, where .. ": the name of " .. label .. " is cut", label)
    local seen = false
    for _, x in ipairs(lefts) do if math.abs(x - f:GetLeft()) < 1 then seen = true end end
    if not seen then lefts[#lefts + 1] = f:GetLeft() end
    local nx = rows[i + 1]
    -- on one line: the two rows' heights overlap (a row of two lines beside one of one line starts higher or lower)
    if nx and math.abs(nx:GetLeft() - f:GetLeft()) > 1 and nx:GetTop() > f:GetBottom() + 0.5 and nx:GetBottom() < f:GetTop() - 0.5 then
      paired = paired + 1
      P.expect(f:GetRight() <= nx:GetLeft() + 0.5, where .. ": " .. label .. " overlaps " .. nx.fs:GetText())
    elseif nx then
      P.expect(nx:GetTop() <= f:GetBottom() + 0.5, where .. ": " .. nx.fs:GetText() .. " overlaps " .. label)
    end
  end
  return #lefts, paired
end

-- Answers the popup a press asks for: runs `press` with the popup shown held back, then the accept or cancel
-- handler the way the client does. Returns the popup's name and data.
function H.popup(P, which, answer, press)
  local show, pending = StaticPopup_Show
  P.game("the game holds back its popup window", function()
    StaticPopup_Show = function(id, text, _, data) pending = { id = id, text = text, data = data } end
  end)
  press()
  P.game("the popup window is allowed again", function() StaticPopup_Show = show end)
  if not P.expect(pending and pending.id == which, "the press asks first (" .. which .. ")") then return end
  local dialog = StaticPopupDialogs[which]
  if answer == "accept" then
    P.press("press Accept", dialog.OnAccept, nil, pending.data)
  elseif answer == "cancel" then
    P.expect(dialog.button2 ~= nil, "the popup offers Cancel")
    P.press("press Cancel", function()
      if dialog.OnCancel then dialog.OnCancel(nil, pending.data, "clicked") end
      if dialog.OnHide then dialog.OnHide(nil, pending.data) end
    end)
  end
  return pending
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
      P.eq(#SE.SECTIONS, 8, "Settings has eight sections")
      for _, s in ipairs(SE.SECTIONS) do
        P.expect(page.rows[s.key]:IsVisible(), "the nav lists " .. s.key .. " in Ledger mode")
        P.expect(H.section(P, page, s.key), "the nav entry of " .. s.key .. " opens it")
        P.eq(st().settingsSection, s.key, "the open section is remembered")
        P.see(s.label, "the section's title is drawn")
        P.see(s.desc, "the section's description is drawn")
        P.look("settings " .. s.key)
      end
      H.card(P, page, "market", "sniper")
      P.expect(not page.cards.safety.frame:IsVisible() and page.cards.sniper.frame:IsVisible(),
        "Ledger mode hides the Goblinomics-only card and keeps the rest")

      P.step("search finds a setting and a click jumps to it")
      H.section(P, page, "everyday")
      local label = A.L["Text size"]
      P.type(page.search.edit, label)
      P.expect(page.hits:IsShown(), "typing in the search box shows the hits")
      local hit
      for _, row in ipairs(page.hits.rows) do
        if row:IsShown() and row.rec.text == label and row.rec.section == "everyday" and row.rec.tab == "look" then hit = row end
      end
      P.expect(hit ~= nil, "the search finds the Text size setting")
      if hit then
        P.click(hit)
        P.expect(page.section == "everyday" and page.tab == "look" and page.cards.look.frame:IsVisible(), "a click on the hit opens its card")
        P.expect(H.inScroll(page, H.ctl(page, "textSize")), "the click on the hit lands on the Text size setting")
        P.expect(not page.hits:IsShown(), "the hit list closes")
        P.eq(page.search:GetText(), "", "the search box is cleared")
      end
      P.type(page.search.edit, "zzzqqq")
      P.see(A.L["No setting matches."], "a search with no match says so")
      P.escape()
      P.eq(page.search:GetText(), "", "Escape clears the search box")
      P.expect(not page.hits:IsShown(), "Escape closes the hit list")
      P.type(page.search.edit, A.L["Goblinomics"])
      local found = false
      for _, rec in ipairs(page.hitList or {}) do if rec.text == A.L["Goblinomics"] and rec.section == "everyday" then found = true end end
      P.expect(found, "the Goblinomics mode switch is found by its name in Ledger mode")
      P.escape()

      P.step("Goblinomics mode from Settings changes the window")
      local mode = H.card(P, page, "everyday", "mode")
      P.expect(mode and mode.switch ~= nil, "the Goblinomics mode card has its switch")
      H.clickCtl(P, page, mode.switch)
      P.eq(P.pro(), true, "the switch turns Goblinomics mode on")
      P.eq(P.view().page, "settings", "Settings stays open when the mode changes")
      P.expect(P.view().tradeTabs and P.view().tradeTabs.plan and P.view().tradeTabs.plan:IsVisible(), "the trading tools row appears")
      for _, d in ipairs(SE.SECTIONS) do
        for _, c in ipairs(SE.CARDS[d.key] or {}) do
          if c.pro then
            H.card(P, page, d.key, c.key)
            P.expect(page.cards[c.key].frame:IsVisible(), "the Goblinomics card " .. c.key .. " appears")
            P.look("settings " .. d.key .. " " .. c.key)
          end
        end
      end
      H.card(P, page, "market", "sniper")
      P.see(A.L["Min profit"], "the Sniper card has its settings")
      H.card(P, page, "everyday", "mode")
      H.clickCtl(P, page, page.cards.mode.switch)
      P.eq(P.pro(), false, "the switch turns it off again")
      H.card(P, page, "market", "sniper")
      P.expect(not page.cards.safety.frame:IsVisible(), "the Goblinomics cards leave the page")

      P.step("module switches turn pages off and on")
      local bagSec, bagCard = SE.ModuleCard("bags")
      H.section(P, page, bagSec)
      local bags = page.cards[bagCard]
      P.expect(P.view().tabs.bags:IsVisible(), "the Bags tab is there")
      H.clickCtl(P, page, bags.switch)
      P.eq(A.Modules.On("bags"), false, "the Bags module switches off")
      P.expect(not P.view().tabs.bags:IsVisible(), "the Bags tab leaves the nav")
      H.clickCtl(P, page, bags.switch)
      P.eq(A.Modules.On("bags"), true, "the Bags module switches back on")
      P.expect(P.view().tabs.bags:IsVisible(), "the Bags tab returns")
      local mapSec, mapCard = SE.ModuleCard("minimap")
      local minimap = H.card(P, page, mapSec, mapCard)
      H.clickCtl(P, page, minimap.switch)
      P.expect(not FALMinimapButton:IsShown(), "the minimap button hides when its module is off")
      H.clickCtl(P, page, minimap.switch)
      P.expect(FALMinimapButton:IsShown(), "and returns")
      P.look("settings module switches")

      P.step("the time range from Everyday shows on the Ledger page")
      H.card(P, page, "everyday", "window")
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
      H.card(P, page, "yours", "debug")
      local dbg = H.ctl(page, "debug")
      H.clickCtl(P, page, dbg)
      P.eq(st().debug, true, "the Debug messages check turns debug on")
      P.slash("/fal debug")
      local on = false
      for _, line in ipairs(P.PG.chat) do if tostring(line):find(A.L["debug messages in chat are on; /fal log lists the debug log either way."], 1, true) then on = true end end
      P.expect(on, "/fal debug reports the setting the box turned on")
      H.clickCtl(P, page, dbg)
      P.eq(st().debug, false, "the box turns it off again")
      H.card(P, page, "market", "pc")
      local pc = H.ctl(page, "priceCheck")
      H.clickCtl(P, page, pc)
      P.eq(st().priceCheck, true, "the price check box turns !pc on")
      H.clickCtl(P, page, pc)
      P.expect(st().priceCheck == nil, "and off")
      P.look("settings debug and price check")
    end,
  },
  {
    name = "settings-groups",
    title = "A player finds their way in Settings: the eight sections, search grouped by place",
    covers = { "fal-299-settings-groups" },
    features = { "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local L, SE, PG = A.L, A.Settings, P.PG
      local goldHex = A.UI.Skin.Color("x", "gold"):match("^|c%x%x(%x%x%x%x%x%x)"):lower()
      local largest
      for _, t in ipairs(SE.TEXT_SIZES) do if not largest or t.offset > largest.offset then largest = t end end
      local sections = "everyday,selling,mail,bags,market,crafting,yours,about"

      P.step("open Settings")
      local page = H.settings(P)
      if not P.expect(page.rows and page.hits.bars, "Settings has a sidebar and grouped search hits") then return end

      for _, size in ipairs({ { "normal" }, { "smallest window, largest text", 840, 498 } }) do
        local where = size[1]
        if size[2] then
          P.step("resize: " .. where)
          P.size(size[2], size[3])
          P.textSize(largest.key)
        end

        P.step("the sidebar lists the eight sections in both modes: " .. where)
        P.eq(H.sidebar(P, page, where), sections, where .. ": the Ledger sidebar reads")
        P.look("sidebar " .. where)
        P.mode(true)
        P.eq(H.sidebar(P, page, where), sections, where .. ": the Goblinomics sidebar reads")
        P.look("sidebar Goblinomics " .. where)
        P.mode(false)
        P.eq(H.sidebar(P, page, where), sections, where .. ": back in Ledger mode it reads the same")
        P.click(page.rows.yours)
        P.expect(page.section == "yours" and page.rows.yours.sel:IsVisible(), where .. ": the Your data entry opens it and shows as selected")
        P.look("your data " .. where)

        P.step("search groups hits by place: " .. where)
        local label = L["Undo last import"]
        P.type(page.search.edit, label)
        local bar = page.hits.bars[1]
        P.expect(bar:IsShown(), where .. ": a bar names the place of the hit")
        P.eq(P.Ids.plain(bar.text:GetText()), SE.Place("yours", "backup"), where .. ": the bar reads its section and card")
        P.eq(bar.count:GetText(), tostring(bar.place.count), where .. ": the bar shows how many hits the place holds")
        local row = H.hitRow(page, "yours", label, "backup")
        P.expect(row ~= nil, where .. ": the search finds " .. label)
        if row then
          -- a card starts under no sub-heading, so the row is the setting's label alone
          local under = row.rec.under and not row.rec.head and ("  " .. row.rec.under) or ""
          P.eq(P.Ids.plain(row.text:GetText()), label .. under, where .. ": the row names the setting")
          P.expect(row:GetTop() <= bar:GetBottom() + 0.5 and row.text:GetLeft() >= bar.text:GetLeft() + 8,
            where .. ": the row sits indented under its bar")
          local golden = {}
          for _, p in ipairs(PG.drawList(true)) do
            if p.k == "t" and p.o == row.text and (p.c or ""):lower() == goldHex then golden[#golden + 1] = p.s:match("^%s*(.-)%s*$") end
          end
          P.eq(table.concat(golden, ","), (label:gsub(" ", ",")), where .. ": the matching words are drawn in gold")
          P.look("search hits " .. where)
          P.click(row)
          P.expect(page.section == "yours" and page.tab == "backup" and page.cards.backup.frame:IsVisible(), where .. ": a click on the row opens its card")
          P.expect(H.inScroll(page, page.undoButton), where .. ": and shows the " .. label .. " button on screen")
          P.expect(not page.hits:IsShown(), where .. ": the hit list closes")
        end
        P.type(page.search.edit, label)
        P.click(page.hits.bars[1])
        P.expect(page.section == "yours" and page.tab == "backup" and page.cards.backup.frame:IsVisible() and not page.hits:IsShown() and H.inScroll(page, page.cards.backup.name),
          where .. ": a click on the bar opens its card in view")

        -- several places: each row under the bar of its own place, the bars in sidebar order
        P.type(page.search.edit, "price")
        local items = {}
        for _, list in ipairs({ page.hits.bars, page.hits.rows }) do
          for _, r in ipairs(list) do if r:IsShown() then items[#items + 1] = r end end
        end
        table.sort(items, function(a, b) return a:GetTop() > b:GetTop() end)
        local order = {}
        for i, d in ipairs(SE.SECTIONS) do order[d.key] = i end
        local place, bars, last = nil, 0, 0
        for _, r in ipairs(items) do
          if r.place then
            bars = bars + 1
            place = r.place.place
            P.expect(order[r.place.section] >= last, where .. ": the bars follow the sidebar order")
            last = order[r.place.section]
          else
            P.expect(place and SE.SearchPlace(r.rec) == place, where .. ": \"" .. r.rec.text .. "\" sits under another place's bar")
          end
        end
        P.expect(bars >= 2, where .. ": a query over several places draws a bar for each (" .. bars .. ")")
        P.look("search price " .. where)

        -- a bar counts every match of its place, also the ones past the hits kept (the first hits are the sections' and
        -- cards' own titles, one per place: try queries until a place holds more than the hits kept)
        local beyond = false
        for _, q in ipairs({ "a", "price", "the", "item", "sell" }) do
          P.type(page.search.edit, q)
          local full = {}
          for _, rec in ipairs((SE.Search(page.index, q, 100000))) do
            local k = SE.SearchPlaceKey(rec) -- two cards can read alike ("General > Window"): count by the place itself
            full[k] = (full[k] or 0) + 1
          end
          for _, b in ipairs(page.hits.bars) do
            if b:IsShown() then
              P.eq(b.count:GetText(), tostring(full[SE.SearchPlaceKey(b.place)]), where .. ": the bar " .. b.place.place .. " counts all its matches")
            end
          end
          for _, p in ipairs(SE.SearchPlaces(page.hitList, page.hitCounts)) do
            if full[SE.SearchPlaceKey(p)] > #p.rows + (p.sec and 1 or 0) then beyond = true end
          end
          if beyond then break end
        end
        P.expect(beyond, where .. ": a short query leaves a place with more matches than hits shown")
        P.escape()
        P.eq(page.search:GetText(), "", where .. ": Escape clears the search box")

        P.step("a hit lands on its setting in every section: " .. where)
        local pickList = {}
        local titles = {} -- a row named like its own card counts once, as the card's hit
        for _, rec in ipairs(page.index) do if rec.kind == "section" then titles[rec.section .. "\0" .. (rec.tab or "") .. "\0" .. rec.text] = true end end
        for _, d in ipairs(SE.SECTIONS) do
          local mine = {}
          for _, rec in ipairs(page.index) do
            if rec.section == d.key and rec.kind ~= "section" and not rec.head and #rec.text <= 40 and not rec.pro and not (rec.shown and not rec.shown())
              and not titles[rec.section .. "\0" .. (rec.tab or "") .. "\0" .. rec.text] then
              mine[#mine + 1] = rec
            end
          end
          if mine[1] then pickList[#pickList + 1] = mine[#mine > 1 and 2 or 1] end
          if #mine > 2 then pickList[#pickList + 1] = mine[#mine] end
        end
        P.expect(#pickList >= 8, where .. ": the index holds settings in most sections (" .. #pickList .. ")")
        for _, rec in ipairs(pickList) do
          P.type(page.search.edit, rec.text)
          local r
          for _, h in ipairs(page.hits.rows) do if h:IsShown() and h.rec == rec then r = h end end
          if P.expect(r, where .. ": searching \"" .. rec.text .. "\" shows its hit") then
            P.click(r)
            P.eq(page.section, rec.section, where .. ": the hit for \"" .. rec.text .. "\" opens " .. rec.section)
            local top, bottom = PG.SH - page.scroll:GetTop(), PG.SH - page.scroll:GetBottom()
            local seen = false
            for _, p in ipairs(PG.drawList(true)) do
              if p.k == "t" and p.o and p.o.GetText and P.Ids.plain(p.o:GetText()) == (rec.via or rec.text) and p.y >= top and p.y <= bottom then seen = true end
            end
            P.expect(seen, where .. ": \"" .. (rec.via or rec.text) .. "\" is on screen after the click")
          end
        end
        P.look("after the hits " .. where)
      end

      P.step("a Goblinomics setting is found in Goblinomics mode")
      P.mode(true)
      local pick
      for _, rec in ipairs(page.index) do
        if rec.pro and rec.kind ~= "section" and not rec.head and #rec.text <= 40 and not pick then pick = rec end
      end
      if P.expect(pick, "the index holds a Goblinomics setting") then
        P.type(page.search.edit, pick.text)
        local bar = page.hits.bars[1]
        P.expect(bar and bar:IsShown() and P.Ids.plain(bar.text:GetText()) == SE.SearchPlace(pick), "the bar of a Goblinomics hit names its place")
        local r
        for _, h in ipairs(page.hits.rows) do if h:IsShown() and h.rec == pick then r = h end end
        if P.expect(r, "searching \"" .. pick.text .. "\" shows its hit") then
          P.click(r)
          P.expect(page.section == pick.section and page.cards[pick.tab].frame:IsVisible(), "the Goblinomics hit opens its card")
          P.see(pick.text, "the setting is on screen after the click")
        end
      end
      P.mode(false)
    end,
  },
  {
    name = "settings-look",
    title = "A player tries all five skins, the text sizes, the scale and Reset window in Settings > Everyday",
    covers = { "classic-dark-skin" },
    features = { "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local SE, S, UI = A.Settings, A.UI.Skin, A.UI
      local st = function() return A.DB.Get().settings end
      local page = H.settings(P)
      H.card(P, page, "everyday", "look")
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
          H.card(P, page, "everyday", "look")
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
      H.card(P, page, "everyday", "window")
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
      H.card(P, page, "everyday", "look")
      P.choose(H.ctl(page, "skin"), A.UI.Themes.terminal.label)
      local function general()
        page = H.settings(P)
        H.card(P, page, "yours", "profiles")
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
      accept("FAL_NEW_PROFILE", "name and accept the copied profile", function() button("New copy of this profile...") end, "Release Copy")
      P.eq(profiles.Active(), "Release Copy", "the new copy becomes active")
      P.eq(A.UI.Skin.theme.name, "terminal", "the copy starts with the original profile's skin")
      general()
      accept("FAL_RENAME_PROFILE", "accept the new name", function()
        H.clickCtl(P, page, row("Release Copy").ren)
      end, "Release Renamed")
      P.eq(profiles.Active(), "Release Renamed", "Rename keeps the renamed profile active")

      P.step("a blank profile uses defaults and opens setup")
      accept("FAL_NEW_PROFILE", "name and accept the blank profile", function() button("New blank profile...") end, "Release Blank")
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
      accept("FAL_DELETE_PROFILE", "confirm deleting the inactive profile", function()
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
    name = "settings-check-wrap",
    title = "A player picks a skin, opens Settings > Selling and Mail for the first time and no row is drawn over a wrapped label",
    covers = { "fal-336-check-wrap" },
    features = { "Setup, profiles and settings", "Alerts and chat" },
    boot = { pro = false, size = "960x588" },
    -- One phase per skin, each in a fresh client (a /reload between): a section is built once, on its first visit,
    -- and the bug was in that first measurement.
    phases = (function()
      local out = {}
      for _, key in ipairs({ "blizzard", "classicdark", "terminal", "ellesmere" }) do
        out[#out + 1] = function(P)
          local A = P.A
          local page = H.settings(P)
          P.step("choose the " .. key .. " skin in Settings > Look")
          if key == "ellesmere" then
            P.game("EllesmereUI hands the add-on its facade", function()
              A.Ellesmere.Attach({
                GetFont = function() return "Fonts\\FRIZQT__.TTF", "" end,
                GetAccentColor = function() return 0.9, 0.3, 0.6 end,
                GetPanelColor = function() return 0.1, 0.1, 0.12, 0.92 end,
              })
            end)
          end
          H.card(P, page, "everyday", "look")
          P.choose(H.ctl(page, "skin"), A.UI.Themes[key].label)
          P.eq(A.UI.Skin.theme.name, key, "the window draws the " .. key .. " skin")
          P.eq(P.window():GetWidth(), 960, "the window is 960 wide")
          P.expect(P.window():GetHeight() >= 586 and P.window():GetHeight() <= 588, "the window is 960x588, not " .. P.window():GetHeight() .. " high")
          P.expect(rawget(page.secs, "selling") == nil and rawget(page.secs, "mail") == nil, "Selling and Mail are not built before this visit")

          P.step("open Selling and Mail for the first time in the " .. key .. " skin")
          local wrapped, total = 0, 0
          for _, sec in ipairs({ "selling", "mail" }) do
            H.section(P, page, sec)
            P.eq(page.section, sec, "the " .. sec .. " entry opens it")
            P.look("settings " .. sec .. " first visit " .. key)
            -- Each check's row holds its whole label (two lines or more), and the next check starts below the label, in
            -- every card of the section.
            local walked = {}
            local function audit(checks)
              table.sort(checks, function(a, b) return a:GetTop() > b:GetTop() end)
              total = total + #checks
              for i, f in ipairs(checks) do
                local lay = P.PG.textLayout(f.fs, f.fs:GetWidth())
                local name = P.Ids.plain(f.fs:GetText())
                if #lay.lines > 1 then wrapped = wrapped + 1 end
                P.expect(f:GetHeight() >= lay.h, key .. ": the row of \"" .. name .. "\" holds its " .. #lay.lines .. " lines (" .. f:GetHeight() .. " high, needs " .. lay.h .. ")")
                local nx -- the next check down the same column (rows may sit in two columns)
                for j = i + 1, #checks do
                  if math.abs(checks[j]:GetLeft() - f:GetLeft()) < 1 then nx = checks[j]; break end
                end
                if nx then
                  P.expect(f.fs:GetTop() - lay.h >= nx:GetTop() - 0.5,
                    key .. ": the check under \"" .. name .. "\" starts below its last line")
                end
              end
            end
            for _, c in ipairs(A.Settings.CARDS[sec]) do
              if A.Settings.CardShown(c) then
                H.card(P, page, sec, c.key)
                if not walked[c.tab] then
                  walked[c.tab] = true
                  local checks = {} -- one tab at a time: every tab's view starts at the top of the page
                  local function walk(f)
                    if f.box and f.fs and f:IsVisible() and (f.fs:GetText() or "") ~= "" then checks[#checks + 1] = f end
                    for _, ch in ipairs({ f:GetChildren() }) do walk(ch) end
                  end
                  walk(rawget(page.secs, sec).views[c.tab].body)
                  audit(checks)
                end
              end
            end
          end
          P.expect(total >= 5, "Selling and Mail list their checkboxes (" .. total .. ")")
          -- Chinese labels all fit on one line at this width; the other locales reach the wrapped case.
          if not GetLocale():find("^zh") then
            P.expect(wrapped >= 1, key .. ": at least one label wraps to two lines at 960x588, so the test reaches the wrapped case")
          end
          -- the next client opens Settings on Look, so its Selling and Mail are again a first visit
          H.card(P, page, "everyday", "look")
        end
      end
      return out
    end)(),
  },
  {
    name = "settings-keys",
    title = "In Settings > Everyday > Key bindings, Escape cancels a binding, a key sets it and Clear removes it",
    covers = {},
    features = { "Setup, profiles and settings" },
    run = function(P)
      local A, L = P.A, P.A.L
      local page = H.settings(P)
      H.card(P, page, "everyday", "keys")
      P.look("key bindings")
      local row = page.keyRows[A.Settings.ACTION]
      local function key(k)
        -- PG.key only dispatches to a focused EditBox. A captured input goes to the actual button handler.
        P.press("press " .. k, row.button:GetScript("OnKeyDown"), row.button, k)
      end
      P.step("cancel a key capture")
      P.eq(P.Ids.text(row.button), L["Not Bound"], "there is no existing binding")
      P.click(row.button)
      P.eq(P.Ids.text(row.button), L["Press a key..."], "the button prompts for a key")
      key("ESCAPE")
      P.eq(P.Ids.text(row.button), L["Not Bound"], "Escape leaves the binding unset")
      P.step("assign and clear a key")
      P.click(row.button)
      key("F8")
      P.eq(A.Settings.BoundKeys()[1], "F8", "the game now binds F8 to the Ledger")
      P.eq(P.Ids.text(row.button), "F8", "the key name is shown in Settings")
      P.click(row.clear)
      P.eq(A.Settings.BoundKeys()[1], nil, "Clear removes the binding from the game")
      P.eq(P.Ids.text(row.button), L["Not Bound"], "Settings shows the cleared binding")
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
        local mode = H.card(P, page, "everyday", "mode").switch
        if P.pro() then P.click(mode) end
        P.click(mode)
        P.eq(P.pro(), true, "the switch turns the mode on")
        H.card(P, page, "everyday", "look")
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
        H.card(P, page, "market", "sniper")
        P.expect(page.cards.safety.frame:IsVisible(), "Goblinomics settings are still listed")
        H.card(P, page, "everyday", "look")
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
      H.at(P, page, "flashOnDeal") -- the sections are built on a first visit
      H.at(P, page, "fadeMoving")
      local flash, move, opacity = H.ctl(page, "flashOnDeal"), H.ctl(page, "fadeMoving"), H.ctl(page, "fadeMovingPct")
      P.step("flash and fade are opt-in")
      P.eq(A.Chime.FlashOn(settings), false, "the flash starts off")
      P.eq(fade.Enabled(settings), false, "fading starts off")
      H.at(P, page, "flashOnDeal")
      H.clickCtl(P, page, flash)
      P.eq(A.Chime.FlashOn(settings), true, "the Flash checkbox turns the taskbar flash on")
      H.at(P, page, "fadeMoving")
      H.clickCtl(P, page, move)
      P.eq(fade.Enabled(settings), true, "the Fade checkbox turns fading on")
      H.reach(P, page, opacity)
      P.choose(opacity, "60%")
      P.eq(fade.Pct(settings), 60, "the requested opacity is saved")
      P.look("flash and fade options")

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
      H.at(P, page, "fadeMoving"); H.clickCtl(P, page, move)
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
      if not fade.Enabled(settings) then H.at(P, page, "fadeMoving"); H.clickCtl(P, page, move) end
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
  {
    name = "settings-density-rows",
    title = "A player sees each setting as one row (name left, control right), two columns when wide, tabs and cogs",
    covers = { "fal-299-settings-density" },
    features = { "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local page = H.settings(P)

      P.step("a wide window: rows go two to a line")
      P.size(1280, 800)
      H.card(P, page, "selling", "disenchant")
      P.expect(#H.checkRows(P, page) >= 2, "the Disenchant card shows its check rows", tostring(#H.checkRows(P, page)))
      local cols, paired = 0, 0
      for _ = 1, 12 do -- down the page: a pair of rows can sit further down than the first screen
        local c, n = H.rowGeometry(P, page, H.checkRows(P, page), "Disenchant at 1280x800")
        cols, paired = math.max(cols, c), math.max(paired, n)
        local before = page.scroll:GetVerticalScroll()
        P.wheel(page.scroll, -2)
        if page.scroll:GetVerticalScroll() == before then break end
      end
      P.eq(cols, 2, "Disenchant at 1280x800 has two columns of rows")
      P.expect(paired >= 1, "two rows share a line at 1280x800")
      P.look("settings disenchant wide")

      P.step("the smallest window: one row to a line")
      P.size(840, 498)
      for _, at in ipairs({ { "selling", "disenchant" }, { "selling", "cards" }, { "mail", "mailhelper" }, { "bags", "bags" }, { "market", "history" } }) do
        H.card(P, page, at[1], at[2])
        local where = at[1] .. " > " .. at[2] .. " at 840x498"
        local n, together = H.rowGeometry(P, page, H.checkRows(P, page), where)
        P.eq(n, 1, where .. " has one column of rows")
        P.eq(together, 0, where .. " has no two rows on one line")
      end
      P.look("settings prices and deals small")

      P.step("a card is always open: its rows show, with no caret")
      P.size(1280, 800)
      local card = H.card(P, page, "mail", "mailhelper")
      P.expect(card and card.caret == nil and H.reach(P, page, H.ctl(page, "mailGold")), "the Mail helper card shows the mail gold row with no caret")
      P.look("settings mail helper card")
    end,
  },
  {
    name = "settings-footer",
    title = "A player resets one Settings page after being asked, reloads the UI and closes Settings with Done",
    covers = { "fal-299-settings-density" },
    features = { "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A, L = P.A, P.A.L
      local SE = A.Settings
      local st = function() return A.DB.Get().settings end
      local page = H.settings(P)
      local bagSec, bagCard = SE.ModuleCard("bags")

      P.step("a changed setting on two pages")
      H.at(P, page, "debug")
      local dbg = H.ctl(page, "debug")
      H.clickCtl(P, page, dbg)
      P.eq(st().debug, true, "Debug messages is on")
      H.section(P, page, bagSec)
      H.clickCtl(P, page, page.cards[bagCard].switch)
      P.eq(A.Modules.On("bags"), false, "the Bags module is off on its card")

      P.step("the footer sits under the page, Reset first and Done last")
      H.section(P, page, "yours")
      for _, size in ipairs({ { 1280, 800 }, { 840, 498 } }) do
        P.size(size[1], size[2])
        local where = "footer at " .. size[1] .. "x" .. size[2]
        P.expect(page.resetBtn:IsVisible() and page.reloadBtn:IsVisible() and page.doneBtn:IsVisible(), where .. " shows Reset, Reload UI and Done")
        P.eq(page.resetBtn:GetText(), L["Reset %s"]:format(L["Your data"]), where .. ": the Reset button names the page")
        P.expect(page.resetBtn:GetRight() <= page.reloadBtn:GetLeft() + 0.5, where .. ": Reset is left of Reload UI")
        P.expect(page.reloadBtn:GetRight() < page.doneBtn:GetLeft(), where .. ": Done is right of Reload UI")
        P.expect(page.resetBtn:GetTop() <= page.scroll:GetBottom() + 0.5, where .. ": the footer sits under the settings")
        local win = P.window()
        P.expect(page.doneBtn:GetRight() <= win:GetRight() and page.resetBtn:GetBottom() >= win:GetBottom(), where .. ": the footer is inside the window")
        for _, b in ipairs({ page.resetBtn, page.reloadBtn, page.doneBtn }) do
          P.expect(not P.PG.textLayout(b.fs or b.text or b, b:GetWidth()).cut, where .. ": " .. tostring(b:GetText()) .. " is cut")
        end
      end
      P.size(1280, 800)
      P.look("settings footer")

      P.step("Reset asks first and Cancel changes nothing")
      local undo = A.DB.Get().resetUndo
      local asked = H.popup(P, "FAL_RESET_SECTION", "cancel", function() P.click(page.resetBtn) end)
      P.expect(asked and asked.data and asked.data.key == "yours", "Reset on Your data asks about that page")
      P.eq(st().debug, true, "Cancel keeps Debug messages on")
      P.eq(A.DB.Get().resetUndo, undo, "Cancel keeps no undo copy")
      P.eq(A.Modules.On("bags"), false, "Cancel keeps the Bags module off")

      P.step("Accept resets this page and keeps the other")
      H.popup(P, "FAL_RESET_SECTION", "accept", function() P.click(page.resetBtn) end)
      P.expect(not st().debug, "Accept puts Debug messages back to off")
      P.eq(A.Modules.On("bags"), false, "the Bags page keeps its setting")
      H.section(P, page, bagSec)
      P.expect(not page.cards[bagCard].switch:GetChecked(), "the Bags card still shows off")

      P.step("Reload UI reloads once")
      local reloads, real = 0, ReloadUI
      P.game("the game's reload is noted instead of run", function() ReloadUI = function() reloads = reloads + 1 end end)
      P.click(page.reloadBtn)
      P.game("the game's reload is put back", function() ReloadUI = real end)
      P.eq(reloads, 1, "Reload UI asks the game to reload once")

      P.step("Done closes Settings")
      P.click(page.doneBtn)
      P.expect(P.view().page ~= "settings", "Done leaves the Settings page")
      P.expect(not page.frame:IsShown(), "the Settings page is hidden after Done")
      P.open("settings")
      P.eq(P.view().page, "settings", "the cog opens Settings again")
      -- put the world back for the other journeys' sake
      H.section(P, page, bagSec)
      H.clickCtl(P, page, page.cards[bagCard].switch)
    end,
  },
  {
    name = "settings-tooltips-switch",
    title = "A player turns the Item tooltip lines module off and on from its card and the item tooltip follows",
    covers = { "fal-299-settings-density" },
    features = { "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local LINEN = 2589
      local page = H.settings(P)
      local row = H.card(P, page, "market", "tooltip")
      P.expect(row and row.switch ~= nil, "the Item tooltip lines card has its switch")
      local post
      -- The mock tooltip does not dispatch the game's item post call: the world fills it, then runs the add-on's hook.
      local function hoverLinen()
        P.game("the game shows the item tooltip", function()
          GameTooltip.IsForbidden = function() return false end
          if not post then
            local processor, enums = TooltipDataProcessor, Enum
            TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
            Enum = { TooltipDataType = { Item = 0 } }
            A.Tooltip.Install()
            TooltipDataProcessor, Enum = processor, enums
          end
          local tip = GameTooltip
          P.PG.fire(tip, "OnTooltipCleared")
          tip:Hide()
          tip:SetOwner(UIParent, "ANCHOR_RIGHT")
          local data = { id = LINEN, hyperlink = select(2, C_Item.GetItemInfo(LINEN)) }
          tip:SetHyperlink(data.hyperlink)
          tip.GetItem = function() return C_Item.GetItemNameByID(LINEN), data.hyperlink end
          post(tip, data)
          P.PG.fire(tip, "OnTooltipCleared")
          A.Tooltip.Process(tip, data)
        end)
        return P.tooltip() or ""
      end

      P.step("Item tooltip lines is on: the card is lit and the item tooltip has the Ledger block")
      P.expect(row.switch:IsVisible() and row.switch:GetChecked() and P.Ids.plain(row.summary:GetText() or "") ~= "Off", "the card has a lit on switch")
      P.expect(hoverLinen():find("Ledger", 1, true), "an item tooltip carries the Ledger block")

      P.step("the switch turns it off")
      P.click(row.switch)
      P.eq(A.Modules.On("tooltip"), false, "the switch turns the Item tooltip lines module off")
      P.expect(not row.switch:GetChecked(), "the switch shows off")
      P.eq(P.Ids.plain(row.summary:GetText() or ""), "Off", "the card's summary says it is off")
      local tip = hoverLinen()
      P.expect(not tip:find("Ledger", 1, true), "an item tooltip has no Ledger block while Tooltips are off", tip)
      P.look("settings tooltips off")

      P.step("the switch turns it back on")
      P.click(row.switch)
      P.eq(A.Modules.On("tooltip"), true, "the switch turns Item tooltip lines back on")
      P.expect(row.switch:GetChecked() and P.Ids.plain(row.summary:GetText() or "") ~= "Off", "the card is lit again")
      P.expect(hoverLinen():find("Ledger", 1, true), "the item tooltip has its Ledger block again")
    end,
  },
  {
    name = "settings-tabs-changed",
    title = "A player finds a setting on its tab, sees it counted as changed, resets it with its arrow and from the Changed list",
    covers = {},
    features = { "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local SE = A.Settings
      local st = function() return A.DB.Get().settings end
      local page = H.settings(P)

      P.step("a group opens on its first tab and its other tabs are one click away")
      H.section(P, page, "market")
      P.eq(page.tab, SE.TabKey("market", page.tab), "the group shows one of its tabs")
      local tabs = SE.Tabs("market")
      P.expect(#tabs >= 3 and tabs[1].key == SE.ESSENTIALS, "Prices and deals lists Essentials first and its other tabs")
      P.click(page.tabRows.market[tabs[#tabs].key])
      P.eq(page.tab, tabs[#tabs].key, "a click on a tab opens it")
      P.eq(st().settingsTab, tabs[#tabs].key, "the open tab is remembered")
      P.eq(page.cards.pc.frame:IsVisible(), true, "the tab shows its card, always open")

      P.step("a changed setting is counted and its reset arrow puts it back")
      H.card(P, page, "everyday", "window")
      local ctl = H.ctl(page, "fadeMoving")
      P.expect(ctl and ctl.pill, "a check is a pill switch")
      P.eq(page.isChanged("fadeMoving"), false, "the setting starts at its default")
      P.eq(page.changedBtn:GetText() and P.Ids.plain(page.changedBtn:GetText()), A.L["Changed %d"]:format(0), "the Changed chip counts none")
      H.clickCtl(P, page, ctl)
      P.eq(page.isChanged("fadeMoving"), true, "a click changes it")
      P.eq(P.Ids.plain(page.changedBtn:GetText()), A.L["Changed %d"]:format(1), "the Changed chip counts it")
      local arrow
      for _, ch in ipairs({ ctl:GetParent():GetChildren() }) do
        if ch:IsVisible() and ch._cname == "Button" and ch:GetRight() <= ctl:GetLeft() and math.abs(ch:GetTop() - ctl:GetTop()) < 14 then arrow = ch end
      end
      if P.expect(arrow, "the changed row shows a reset arrow beside it") then
        P.click(arrow)
        P.eq(page.isChanged("fadeMoving"), false, "the arrow puts it back to its default")
        P.expect(not arrow:IsVisible(), "and the arrow goes")
      end

      P.step("the Changed list names the card and resets it")
      H.clickCtl(P, page, ctl)
      P.click(page.changedBtn)
      P.eq(page.changedOnly, true, "the Changed chip shows the changed list")
      local row = page.changedView.rows[1]
      P.expect(row and row:IsShown(), "a row names the changed card")
      if row then
        P.eq(P.Ids.plain(row.text:GetText()), SE.Place("everyday", "window"), "the row reads Group > Tab > Card")
        P.click(row)
        P.expect(page.changedOnly == false and page.section == "everyday" and page.tab == "window" and page.cards.window.frame:IsVisible(), "a click on the row opens the card")
      end
      H.clickCtl(P, page, ctl)
      P.eq(page.isChanged("fadeMoving"), false, "toggled back")
      P.click(page.changedBtn)
      P.expect(page.changedView.empty:IsShown(), "with nothing changed the list says every setting is at its default")
      P.click(page.allBtn)
      P.eq(page.changedOnly, false, "All returns to the tabs")
    end,
  },
}
