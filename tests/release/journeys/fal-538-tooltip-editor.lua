-- Settings > Tooltips is an editor: presets, one chip per item line under the key the preview's switch names, and a
-- preview tooltip beside the window. A click on a preview row turns that line off; the mob lines stay cycle buttons in their
-- own section.
local function plain(P, f) return P.Ids.plain(f:GetText() or "") end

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

local function tab(P, view)
  for _, e in ipairs(P.PG.frameOrder()) do
    if e.f.view == view and e.f.SetSelected and e.f:IsVisible() then return e.f end
  end
end

local function previewText(TP)
  local out, tip = {}, TP.Tooltip()
  for i = 1, tip:NumLines() do
    local fs = _G["AHLedgerPreviewTooltipTextLeft" .. i]
    out[#out + 1] = fs and fs:GetText() or ""
  end
  return table.concat(out, "\n")
end

return {
  name = "fal-538-tooltip-editor",
  title = "A player edits the item tooltip in Settings > Tooltips: presets, chips, the preview and its rows",
  covers = { "fal-538-tooltip-editor" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local T, TP = A.Tooltip, A.UI.TooltipPreview

    P.step("open Settings > Tooltips: the panel shows beside the page, on No key")
    P.open("settings")
    local page = P.view().pages.settings
    P.expect(not TP.Shown(), "no preview panel before the section is open")
    P.click(page.rows.tooltips)
    P.expect(TP.Shown(), "the preview panel shows with Settings > Tooltips")
    P.eq(TP.View(), "always", "it opens on No key")
    P.expect(page.tipPresets.minimal.selected, "a fresh page is on Minimal")
    P.look("Settings > Tooltips with the preview")

    P.step("Shift shows the lines that wait for Shift")
    T.Config().lines.market = "shift"
    P.A.UI.RefreshSettings()
    local noKey = previewText(TP)
    P.click(tab(P, "shift"))
    P.eq(TP.View(), "shift", "the Shift tab switches the preview")
    local withShift = previewText(TP)
    P.expect(#withShift > #noKey, "the preview gains the market lines under Shift", noKey .. " -> " .. withShift)

    P.step("ticking a chip adds its line to the preview, a click on the preview row takes it off")
    T.Config().lines.rate = "off"
    P.A.UI.RefreshSettings()
    local chip = page.tipChips.rate
    reach(P, page, chip)
    local before = previewText(TP)
    P.click(chip)
    P.eq(T.Config().lines.rate, "shift", "a tick under Shift stores Shift")
    P.expect(#previewText(TP) > #before, "the preview shows the sell chance line")
    local row
    for _, ov in ipairs(TP.Overlays()) do if ov.key == "rate" and ov:IsShown() then row = ov end end
    P.expect(row, "the sell chance row is clickable in the preview")
    if row then
      P.click(row)
      P.eq(T.Config().lines.rate, "off", "a click on the row turns the line off")
      P.expect(not chip:GetChecked(), "its chip is unticked")
    end

    P.step("a preset sets every item line, and Reset goes back to Minimal")
    P.click(tab(P, "always"))
    P.click(page.tipPresets.trader)
    P.eq(T.PresetOf(T.Config()), "trader", "Trader is the preset now")
    P.expect(page.tipPresets.trader.selected, "its button is marked")
    P.eq(T.Config().lastTrades, true, "Last sold and last bought are on")
    A.Settings.ResetSectionNow("tooltips")
    A.UI.RefreshSettings()
    P.eq(T.PresetOf(T.Config()), "minimal", "Reset goes back to Minimal")

    P.step("each sample item draws")
    local samples = TP.Samples()
    P.expect(#samples >= 4, "the preview offers sample items", #samples)
    for i = 1, #samples do
      for _, e in ipairs(P.PG.frameOrder()) do
        if e.f.sample == samples[i] and e.f:IsVisible() then P.click(e.f) end
      end
      P.eq(select(2, TP.Samples()), i, "sample " .. i .. " is selected")
      P.expect(TP.Tooltip():NumLines() > 0, "sample " .. i .. " draws")
    end

    P.step("the mob and node lines are their own section, with cycle buttons")
    for _, key in ipairs({ "mobWorth", "mobMore", "mobSkin", "nodeHerb", "nodeOre" }) do
      P.expect(page.tipLines[key], key .. " keeps its button")
      P.expect(not page.tipChips[key], key .. " is not a chip")
    end

    P.step("leaving the section hides the panel")
    P.click(page.rows.look)
    P.expect(not TP.Shown(), "the panel is gone with the section")
  end,
}
