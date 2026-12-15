-- Settings > Tooltips: it opens with the Item tooltip lines switch (the Modules page's switch) and dims the lines while it is
-- off; the lines sit under Advice, Market, Your trades, Values and Recipes and crates; every row has a (?) that says in one
-- line what it shows; the mode that shows every time is called On.
local LINEN = 2589

local post
local function hoverItem(P, id, shift)
  P.press(shift and "hold Shift" or "release Shift", P.PG.setMods, shift and true or false, false, false)
  P.game("the game shows the item tooltip", function()
    GameTooltip.IsForbidden = function() return false end
    if not post then
      local processor, enums = TooltipDataProcessor, Enum
      TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0 } }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
    end
    local tip = GameTooltip
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)) }
    tip:SetHyperlink(data.hyperlink)
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    P.A.Tooltip.Process(tip, data)
  end)
end

local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end

local function rowWith(P, text)
  for _, r in ipairs(rows(P)) do if r:find(text, 1, true) then return r end end
end

local function rowStarting(P, label)
  for _, r in ipairs(rows(P)) do if r:sub(1, #label) == label then return r end end
end

local function onScreen(P, f)
  if not (f and f:IsVisible()) then return false end
  for _, c in ipairs(P.Ids.controls(P.PG, { f }, nil, nil, true)) do
    if c.f == f then return not c.covered end
  end
  return false
end

local function reach(P, page, f)
  if onScreen(P, f) then return true end
  for _, delta in ipairs({ -2, 2 }) do
    while true do
      local before = page.scroll:GetVerticalScroll()
      P.wheel(page.scroll, delta)
      if onScreen(P, f) then return true end
      if page.scroll:GetVerticalScroll() == before then break end
    end
  end
  P.emit("missing-control", "fail", "reach " .. P.Ids.label(f), "the control never scrolled into view")
  return false
end


local function plain(P, f) return P.Ids.plain(f:GetText() or "") end

-- A font string with this text anywhere under the frame, scrolled into view or not.
local function textIn(P, frame, text)
  for _, r in ipairs({ frame:GetRegions() }) do
    if r:GetObjectType() == "FontString" and plain(P, r) == text then return r end
  end
  for _, c in ipairs({ frame:GetChildren() }) do
    local found = textIn(P, c, text)
    if found then return found end
  end
end

return {
  name = "fal-511-tooltip-settings",
  title = "A player opens Settings > Tooltips: the master switch, the topic headings over the line chips, a help on every row, and the mob lines' On/Shift/Alt/Off",
  covers = { "fal-511-tooltip-settings" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local T, Mod = A.Tooltip, A.Modules

    P.step("open Settings > Tooltips")
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.tooltips)
    local master = page.tipMaster
    P.expect(master and master:IsVisible() and master:GetChecked(), "the page opens with the Item tooltip lines switch on")
    P.eq(plain(P, master.text or master.label or master), "Item tooltip lines", "the switch is the Modules page's Item tooltip lines")
    local firstLine = page.tipChips[T.LINES[1].key]
    P.expect(master:GetTop() > firstLine:GetTop(), "the switch sits above the lines")

    P.step("the lines sit under topic headings, in order")
    local names = { advice = "ADVICE", market = "MARKET", trades = "YOUR TRADES", values = "VALUES", recipes = "RECIPES AND CRATES", }
    local headTop = {}
    for _, g in ipairs(T.GROUPS) do
      if names[g.key] then
        local h = textIn(P, page.scroll, names[g.key])
        P.expect(h, "the heading " .. names[g.key] .. " is on the page")
        headTop[g.key] = h and h:GetTop()
      end
    end
    P.expect(textIn(P, page.scroll, "MOB AND NODE TOOLTIPS"), "the mob and node lines have their own Mob and node tooltips heading")
    for i, g in ipairs(T.GROUPS) do
      if names[g.key] then
      local nextTop = T.GROUPS[i + 1] and names[T.GROUPS[i + 1].key] and headTop[T.GROUPS[i + 1].key] or -math.huge
      local count = 0
      for _, l in ipairs(T.LINES) do
        if l.group == g.key and not l.unit then
          count = count + 1
          local top = page.tipChips[l.key]:GetTop()
          P.expect(headTop[g.key] and top < headTop[g.key] and top > nextTop, l.key .. " sits under " .. names[g.key] .. " and above the next heading", tostring(top))
        end
      end
      P.expect(count > 0, names[g.key] .. " has lines")
      end
    end

    P.step("every row has a (?) that says in one line what it shows")
    local helpOf = {}
    for _, e in ipairs(P.PG.frameOrder()) do
      local f = e.f
      if f._cname == "Button" and type(f.text) == "string" and f:IsVisible() then helpOf[f.text] = f end
    end
    for _, l in ipairs(T.LINES) do
      local btn = helpOf[l.help]
      if l.unit then P.expect(btn, "the " .. l.key .. " row has a (?)") end -- a chip has its help on hover
      P.expect(not l.help:find("\n", 1, true) and #l.help < 140, l.key .. "'s help is one line", l.help)
      if not l.unit and (l.key == "verdict" or l.key == "droppedBy" or l.key == "crate") then
        local chip = page.tipChips[l.key]
        if reach(P, page, chip) then
          local tip = P.hover(chip)
          P.expect(tip and tip:gsub("%s+", " "):find(l.help, 1, true), "hovering the chip of " .. l.key .. " shows its help", tip)
          P.unhover()
        end
      elseif btn and l.key == "mobWorth" then
        if reach(P, page, btn) then
          local tip = P.hover(btn)
          P.expect(tip and tip:gsub("%s+", " "):find(l.help, 1, true), "hovering the (?) of " .. l.key .. " shows its help", tip)
          P.unhover()
        end
      end
    end

    P.step("the mode that shows every time is On")
    local verdict = page.tipLines.mobWorth
    reach(P, page, verdict)
    T.Config().lines.mobWorth = "always"; P.click(page.rows.tooltips)
    reach(P, page, verdict)
    P.eq(plain(P, verdict.fs), "On", "its button reads On")
    local seen = { "On" }
    for _, want in ipairs({ "shift", "alt", "off", "always" }) do
      P.click(verdict)
      P.eq(T.Config().lines.mobWorth, want, "a click moves to " .. want)
      seen[#seen + 1] = plain(P, verdict.fs)
    end
    P.eq(table.concat(seen, ","), "On,Shift,Alt,Off,On", "the button cycles On, Shift, Alt, Off")
    local tip = P.hover(verdict)
    P.expect(tip and tip:find("> On", 1, true), "its tooltip marks On as the mode", tip)
    P.unhover()

    P.step("the master switch dims the lines and takes the Ledger lines off the item tooltips")
    hoverItem(P, LINEN, true)
    P.expect(rowStarting(P, "Ledger"), "with the lines on the item tooltip has the Ledger header", P.tooltip())
    reach(P, page, master)
    P.click(master)
    P.eq(Mod.On("tooltip"), false, "clicking the switch turns the Item tooltip lines module off")
    for _, l in ipairs(T.LINES) do
      P.expect(not (page.tipChips[l.key] or page.tipLines[l.key]):IsEnabled(), l.key .. " is dimmed")
    end
    P.expect(not page.tipDEAH:IsEnabled(), "the Disenchant AH button is dimmed")
    hoverItem(P, LINEN, true)
    P.expect(not rowStarting(P, "Ledger") and not rowStarting(P, "Market value"), "the item tooltip has no Ledger lines", P.tooltip())
    P.click(page.rows.modules)
    P.expect(page.moduleRows.tooltip.check:GetChecked() == false, "the Modules page shows the same switch off")
    P.click(page.rows.tooltips)
    reach(P, page, master)
    P.click(master)
    P.eq(Mod.On("tooltip"), true, "switching on again")
    for _, l in ipairs(T.LINES) do
      P.expect((page.tipChips[l.key] or page.tipLines[l.key]):IsEnabled(), l.key .. " is live again")
    end
    hoverItem(P, LINEN, true)
    P.expect(rowStarting(P, "Ledger"), "the Ledger lines are back", P.tooltip())
  end,
}
