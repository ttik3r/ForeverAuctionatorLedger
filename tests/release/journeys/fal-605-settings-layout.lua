-- The new Settings layout (FAL-605): a player opens Settings with the cog and reads the seven groups in the list on
-- the left, opens each group on its first tab (Essentials where it has one) and its tabs of cards (most with a switch),
-- changes a setting in three groups, reads the counts beside them and the Changed list, puts settings back with the
-- arrow, a right-click on the name and a card's Reset link, hovers a name for its help, and finds no Modules page,
-- no cogs on the rows and no "Expand less common settings" anywhere.

-- The sidebar's group rows top to bottom as the player reads them: { key, label }.
local function groups(page)
  local items = {}
  for key, row in pairs(page.rows) do
    if row:IsVisible() then items[#items + 1] = { key = key, row = row } end
  end
  table.sort(items, function(a, b) return a.row:GetTop() > b.row:GetTop() end)
  for _, it in ipairs(items) do it.label = it.row.name:GetText() end
  return items
end

-- The area of a labelled row (a field, a menu) that shows its help and resets it on a right-click: the frame over the
-- name, left of the control.
local function nameOf(ctl)
  for _, f in ipairs({ ctl:GetParent():GetChildren() }) do
    if f._cname == "Frame" and f:IsVisible() and f:GetScript("OnMouseUp") and f:GetRight() <= ctl:GetLeft()
      and f:GetBottom() < ctl:GetTop() and f:GetTop() > ctl:GetBottom() then
      return f
    end
  end
end

-- The reset arrow beside a changed row: the small button level with the row, left of its control (shown only while the
-- setting is off its default).
local function arrowOf(ctl)
  for _, f in ipairs({ ctl:GetParent():GetChildren() }) do
    if f._cname == "Button" and f:IsVisible() and f:GetWidth() <= 16 and f:GetRight() <= ctl:GetLeft()
      and f:GetBottom() < ctl:GetTop() + 4 and f:GetTop() > ctl:GetBottom() - 4 then
      return f
    end
  end
end

return {
  name = "fal-605-settings-layout",
  title = "A player reads Settings' seven groups and their tabs, changes settings, sees the counts and the Changed list, and puts them back",
  covers = { "fal-605-settings-layout" },
  features = { "Setup, profiles and settings" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local L, SE = A.L, A.Settings
    local st = function() return A.DB.Get().settings end
    local plain = P.Ids.plain

    -- Every Settings frame that draws the cog texture (the rows' old gear buttons).
    local function cogs(under)
      local n = 0
      for _, f in ipairs(P.PG.frames) do
        if f:IsVisible() and f.icon and f.icon._file == A.UI.COG and (not under or P.Ids.under(f, under)) then n = n + 1 end
      end
      return n
    end

    P.step("the cog opens Settings with its seven groups in a list on the left")
    P.open("settings")
    local page = P.view().pages.settings
    P.eq(P.view().page, "settings", "the cog opens Settings")
    P.eq(cogs(), 1, "the window shows one cog: the one that opened Settings")
    local want = { "General", "Selling", "Mail", "Bags and loot", "Prices and deals", "Crafting", "Your data" }
    local rows = groups(page)
    for i, label in ipairs(want) do
      P.eq(rows[i] and rows[i].label, L[label], "group " .. i .. " of the list reads " .. label)
      P.expect(rows[i] and rows[i].row:GetRight() <= page.scroll:GetLeft(), label .. " is in the list on the left of the settings")
    end
    P.eq(rows[8] and rows[8].key, "about", "About closes the list under the seven groups")
    P.eq(#rows, 8, "nothing else is in the list: no Modules page and no old sections")
    for _, old in ipairs({ "modules", "general", "look", "home", "keys", "display", "tooltips", "alerts", "chat", "data" }) do
      P.expect(page.rows[old] == nil, "the list has no " .. old .. " entry")
    end
    P.notSee("Modules", "no Modules entry is on screen")
    P.look("settings list")

    P.step("each group opens on Essentials, or on its first tab where it has none, and holds its cards in tabs")
    local seen, withSwitch, total = {}, 0, 0
    for i, g in ipairs(want) do
      local key = rows[i].key
      local tabs = SE.Tabs(key)
      P.click(page.rows[key])
      P.eq(page.section, key, g .. " opens")
      if SE.SectionDef(key).essentials then
        P.eq(tabs[1].key, SE.ESSENTIALS, g .. " lists Essentials first")
        P.eq(page.tab, SE.ESSENTIALS, g .. " starts on its Essentials tab")
        P.expect(page.tabRows[key][SE.ESSENTIALS].sel:IsShown(), g .. ": the Essentials tab is the selected one")
        P.see(L["Most used"], g .. ": Essentials shows its Most used box")
      else
        P.expect(page.tabRows[key][SE.ESSENTIALS] == nil, g .. " has no Essentials tab")
        P.eq(page.tab, tabs[1].key, g .. " starts on its first tab")
        P.expect(page.tabRows[key][tabs[1].key].sel:IsShown(), g .. ": the first tab is the selected one")
      end
      -- every tab in turn: the tab's own cards show, the others' do not
      for _, t in ipairs(tabs) do
        P.click(page.tabRows[key][t.key])
        P.eq(page.tab, t.key, g .. ": a click opens the " .. t.key .. " tab")
        P.eq(cogs(page.frame), 0, g .. " > " .. t.key .. ": no cog sits on a row")
        P.notSee("Expand less common settings", g .. " > " .. t.key .. " has no Expand less common settings option")
        P.notSee("Modules", g .. " > " .. t.key .. " has no Modules entry")
        if t.key ~= SE.ESSENTIALS then
          for _, c in ipairs(SE.CARDS[key]) do
            if SE.CardShown(c) then
              local card = page.cards[c.key]
              P.eq(card.frame:IsVisible(), c.tab == t.key, g .. ": the " .. c.key .. " card shows on its own tab only")
              if c.tab == t.key and not seen[c.key] then
                seen[c.key] = true
                total = total + 1
                if card.switch then
                  withSwitch = withSwitch + 1
                  P.expect(card.switch:IsVisible(), g .. ": the " .. c.key .. " card shows its switch")
                end
              end
            end
          end
        end
      end
      P.look("settings " .. key .. " tabs")
    end
    P.click(page.rows.everyday)
    P.eq(page.tab, SE.ESSENTIALS, "going back to General from the last tab of Your data opens on Essentials")
    P.expect(withSwitch * 2 > total, "most cards have their own on/off switch (" .. withSwitch .. " of " .. total .. ")")
    P.expect(withSwitch < total, "a few cards have none (" .. withSwitch .. " of " .. total .. ")")
    P.type(page.search.edit, "Expand less common settings")
    P.see(L["No setting matches."], "searching Settings does not find an Expand less common settings option")
    P.escape()

    P.step("a number counts the settings changed in each group and tab")
    local arrowKey, nameKey = "fadeMoving", "verdictMargin"
    P.eq(page.changedBtn:GetText() and plain(page.changedBtn:GetText()), L["Changed %d"]:format(0), "no setting is changed at first")
    for _, g in ipairs(rows) do P.eq(page.rows[g.key].count:GetText(), "", g.label .. " shows no count at first") end
    -- General > Window: a check
    P.settingsCard("everyday", "window")
    local fade = page.keys[arrowKey].control
    P.settingsReach(fade)
    P.click(fade)
    P.eq(st().fadeMoving, true, "a click on the fade switch turns it on")
    -- Selling > Sell verdict: a field
    P.settingsCard("selling", "verdict")
    local margin = page.keys[nameKey].control
    P.settingsReach(margin.edit)
    P.type(margin.edit, "30", { enter = true })
    P.eq(st().verdictMargin, 30, "typing 30 sets the vendor margin")
    -- Mail > Mail helper: a card's own switch
    local helper = P.settingsCard("mail", "mailhelper")
    P.eq(A.Modules.On("mailhelper"), true, "the Mail helper is on by default")
    P.click(helper.switch)
    P.eq(A.Modules.On("mailhelper"), false, "the Mail helper card's switch turns it off")
    P.eq(page.rows.mail.count:GetText(), "1", "Mail shows 1 beside it")
    P.eq(page.tabRows.mail.mailhelper.count:GetText(), "1", "the Mail helper tab shows 1 beside it")
    P.eq(page.tabRows.mail.mailbox.count:GetText(), "", "the Mailbox tab, with nothing changed, shows none")
    P.click(page.rows.everyday)
    P.eq(page.rows.everyday.count:GetText(), "1", "General shows 1 beside it")
    P.eq(page.tabRows.everyday.window.count:GetText(), "1", "its Window tab shows 1")
    P.eq(page.tabRows.everyday.look.count:GetText(), "", "its Look tab shows none")
    P.click(page.rows.selling)
    P.eq(page.rows.selling.count:GetText(), "1", "Selling shows 1 beside it")
    P.eq(page.tabRows.selling.verdict.count:GetText(), "1", "its Sell verdict tab shows 1")
    P.eq(page.tabRows.selling.ah.count:GetText(), "", "its At the Auction House tab shows none")
    P.eq(page.rows.crafting.count:GetText(), "", "Crafting, untouched, shows none")
    P.look("settings counts")

    P.step("the Changed button lists every setting moved off its default")
    P.eq(plain(page.changedBtn:GetText()), L["Changed %d"]:format(3), "the Changed button counts the three settings")
    P.click(page.changedBtn)
    P.eq(page.changedOnly, true, "the Changed button shows the changed list")
    local view = page.changedView
    local bars = {}
    for _, b in ipairs(view.bars) do if b:IsShown() then bars[#bars + 1] = b end end
    P.eq(#bars, 3, "the list has a bar for each of the three groups")
    local names = {}
    for i, b in ipairs(bars) do
      names[i] = plain(b.name:GetText())
      P.eq(plain(b.count:GetText()), L["%d changed"]:format(1), (names[i] or "?") .. " counts one changed setting")
    end
    P.eq(table.concat(names, ","), table.concat({ L["General"], L["Selling"], L["Mail"] }, ","), "the bars are the groups, in list order")
    local places = {}
    for _, r in ipairs(view.rows) do if r:IsShown() then places[#places + 1] = plain(r.text:GetText()) end end
    P.eq(table.concat(places, "|"), table.concat({ SE.Place("everyday", "window"), SE.Place("selling", "verdict"),
      SE.Place("mail", "mailhelper") }, "|"), "a row under each bar names the card that holds the change")
    P.look("settings changed list")
    P.click(page.allBtn)
    P.eq(page.changedOnly, false, "All goes back to the tabs")

    P.step("the arrow beside a changed setting puts it back")
    P.settingsCard("everyday", "window")
    P.settingsReach(fade)
    local arrow = arrowOf(fade)
    if P.expect(arrow, "the changed fade setting shows an arrow beside it") then
      P.expect((P.hover(arrow) or ""):find(L["Back to its default"], 1, true), "pointing at the arrow says it puts the setting back")
      P.unhover()
      P.click(arrow)
      P.expect(not st().fadeMoving, "a click on the arrow puts the fade setting back to off")
      P.expect(not fade:GetChecked(), "the switch shows off again")
      P.expect(not arrow:IsVisible(), "the arrow goes")
      P.eq(page.rows.everyday.count:GetText(), "", "General shows no count again")
      P.eq(page.tabRows.everyday.window.count:GetText(), "", "and its Window tab none")
      P.eq(plain(page.changedBtn:GetText()), L["Changed %d"]:format(2), "the Changed button counts two")
    end

    P.step("hovering a setting's name shows its help, and a right-click on the name puts the setting back")
    P.settingsCard("selling", "verdict")
    P.settingsReach(margin.edit)
    local name = nameOf(margin)
    if P.expect(name, "the field has its name area left of it") then
      local tip = P.hover(name) or ""
      P.expect(tip:find(L["AH must beat vendor by"], 1, true), "pointing at the name shows its title", tip)
      P.expect(tip:find("The AH has to pay this much more than the vendor", 1, true), "and its help", tip)
      P.expect(tip:find(L["Right-click to reset."], 1, true), "a changed setting's tooltip also says how to reset it", tip)
      P.unhover()
      P.rightClick(name)
      P.expect(st().verdictMargin == nil, "a right-click on the name puts the margin back to its default")
      P.eq(margin.edit:GetText(), tostring(A.Verdict.DEFAULT_MARGIN) .. "%", "the field shows the default again")
      P.eq(page.rows.selling.count:GetText(), "", "Selling shows no count again")
      P.eq(plain(page.changedBtn:GetText()), L["Changed %d"]:format(1), "the Changed button counts one")
      P.unhover()
      tip = P.hover(name) or ""
      P.expect(tip:find("The AH has to pay this much more than the vendor", 1, true), "a setting at its default still shows its help", tip)
      P.expect(not tip:find(L["Right-click to reset."], 1, true), "and no longer offers a reset", tip)
      P.unhover()
    end

    P.step("a card's Reset link puts back all its settings")
    local cards = P.settingsCard("selling", "cards")
    local sold, sound = page.keys.alertSold.control, page.keys.alertSound.control
    P.expect(cards.reset and not cards.reset:IsShown(), "the Auction cards card shows no Reset link at its defaults")
    P.settingsReach(sold); P.click(sold)
    P.settingsReach(sound); P.click(sound)
    P.expect(page.isChanged("alertSold") and page.isChanged("alertSound"), "two settings of the card are changed")
    P.eq(page.rows.selling.count:GetText(), "2", "Selling counts both")
    P.eq(page.tabRows.selling.ah.count:GetText(), "2", "and so does its At the Auction House tab")
    P.settingsCard("selling", "cards")
    if P.expect(cards.reset:IsShown(), "the card shows its Reset link") then
      P.click(cards.reset)
      P.expect(not page.isChanged("alertSold") and not page.isChanged("alertSound"), "Reset puts both settings back")
      P.expect(not cards.reset:IsShown(), "the Reset link goes")
      P.eq(page.rows.selling.count:GetText(), "", "Selling shows no count again")
    end
    helper = P.settingsCard("mail", "mailhelper")
    if P.expect(helper.reset:IsShown(), "the Mail helper card shows its Reset link while its switch is off") then
      P.click(helper.reset)
      P.eq(A.Modules.On("mailhelper"), true, "its Reset link turns the card back on")
      P.expect(helper.switch:GetChecked(), "the card's switch shows on")
    end

    P.step("with everything back the Changed list is empty")
    P.eq(plain(page.changedBtn:GetText()), L["Changed %d"]:format(0), "the Changed button counts none")
    for _, g in ipairs(rows) do P.eq(page.rows[g.key].count:GetText(), "", g.label .. " shows no count") end
    P.click(page.changedBtn)
    P.expect(page.changedView.empty:IsShown(), "the list says every setting is at its default")
    P.see(L["Every setting is at its default."], "in those words")
    P.click(page.allBtn)
  end,
}
