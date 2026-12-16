-- Settings > Tooltips: it opens with the Item tooltip lines switch (the Modules page's switch) above the Open Tooltip Editor
-- button; in the editor the lines sit under Advice, Market, Your trades, Values, Recipes and crates and Mob and node
-- tooltips; hovering a row says in one line what it shows; the mode that shows every time is called On.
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
  title = "A player opens Settings > Tooltips and its Tooltip Editor: the master switch, the topic headings over the lines, a help on every row, and the On/Shift/Alt/Off buttons",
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
    P.expect(page.tipEditorBtn and master:GetTop() > page.tipEditorBtn:GetTop(), "the switch sits above the Open Tooltip Editor button")

    P.step("in the Tooltip Editor the lines sit under topic headings, in order")
    local TE = P.tipEditor()
    if not TE then return end
    P.press("list every line", TE.SetOnlyItem, false)
    local names = { advice = "ADVICE", market = "MARKET", trades = "YOUR TRADES", values = "VALUES", recipes = "RECIPES AND CRATES", mobs = "MOB AND NODE TOOLTIPS" }
    local headTop = {}
    for _, g in ipairs(T.GROUPS) do
      local h = textIn(P, TE.Frame(), names[g.key] or g.label:upper())
      P.expect(h, "the heading " .. tostring(names[g.key]) .. " is in the list")
      headTop[g.key] = h and h:GetTop()
    end
    for i, g in ipairs(T.GROUPS) do
      local nextTop = T.GROUPS[i + 1] and headTop[T.GROUPS[i + 1].key] or -math.huge
      local count = 0
      for _, l in ipairs(T.LINES) do
        if l.group == g.key and TE.Rows()[l.key].frame:IsShown() then
          count = count + 1
          local top = TE.Rows()[l.key].frame:GetTop()
          P.expect(headTop[g.key] and top < headTop[g.key] and top > nextTop, l.key .. " sits under its heading and above the next", tostring(top))
        end
      end
      P.expect(count > 0, g.key .. " has lines")
    end

    P.step("hovering a row says in one line what it shows")
    for _, l in ipairs(T.LINES) do
      P.expect(not l.help:find("\n", 1, true) and #l.help < 140, l.key .. "'s help is one line", l.help)
      if l.key == "verdict" or l.key == "droppedBy" or l.key == "crate" or l.key == "mobWorth" then
        P.press("show " .. l.key .. "'s row", TE.SetFilter, TE.Rows()[l.key].title)
        local tip = P.hover(TE.Rows()[l.key].label)
        P.expect(tip and tip:gsub("%s+", " "):find(l.help, 1, true), "hovering the row of " .. l.key .. " shows its help", tip)
        P.unhover()
      end
    end
    P.press("clear the filter", TE.SetFilter, "")

    P.step("the mode that shows every time is On")
    local r = TE.Rows().mobWorth
    local seen = {}
    for _, m in ipairs(T.MODES) do seen[#seen + 1] = plain(P, r.modes[m].fs) end
    P.eq(table.concat(seen, ","), "On,Shift,Alt,Off", "the row's buttons read On, Shift, Alt, Off")
    for _, want in ipairs({ "shift", "alt", "off", "always" }) do
      P.tipLine("mobWorth", want)
      P.eq(T.Config().lines.mobWorth, want, "its " .. want .. " button stores " .. want)
    end
    P.press("close the Tooltip Editor", TE.Close)

    P.step("the master switch takes the Ledger lines off the item tooltips")
    hoverItem(P, LINEN, true)
    P.expect(rowStarting(P, "Ledger"), "with the lines on the item tooltip has the Ledger header", P.tooltip())
    P.click(page.rows.tooltips)
    P.click(master)
    P.eq(Mod.On("tooltip"), false, "clicking the switch turns the Item tooltip lines module off")
    P.expect(page.tipEditorBtn:IsEnabled(), "the editor's button stays live")
    hoverItem(P, LINEN, true)
    P.expect(not rowStarting(P, "Ledger") and not rowStarting(P, "Market value"), "the item tooltip has no Ledger lines", P.tooltip())
    P.click(page.rows.modules)
    P.expect(page.moduleRows.tooltip.check:GetChecked() == false, "the Modules page shows the same switch off")
    P.click(page.rows.tooltips)
    P.click(master)
    P.eq(Mod.On("tooltip"), true, "switching on again")
    hoverItem(P, LINEN, true)
    P.expect(rowStarting(P, "Ledger"), "the Ledger lines are back", P.tooltip())
  end,
}
