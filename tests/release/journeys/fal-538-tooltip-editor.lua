-- The Tooltip Editor (FAL-538, FAL-552): Settings > Tooltips opens a window of its own with presets, every line with its
-- On / Shift / Alt / Off buttons, and a live preview under the key the Holding switch names. A click on a preview row
-- cycles that line's mode; the edit and player views; each sample draws; Reset goes back to the defaults.
local function keyButton(P, view)
  local TE = P.A.UI.TooltipEditor
  for _, e in ipairs(P.PG.frameOrder()) do
    if e.f.view == view and e.f.SetSelected and e.f:IsVisible() and e.f:GetParent() and e.f:GetParent():GetParent() == TE.Frame() then return e.f end
  end
end

local function previewText(TE)
  local out, tip = {}, TE.Tooltip()
  for i = 1, tip:NumLines() do
    local fs = _G["AHLedgerPreviewTooltipTextLeft" .. i]
    out[#out + 1] = fs and fs:GetText() or ""
  end
  return table.concat(out, "\n")
end

return {
  name = "fal-538-tooltip-editor",
  title = "A player edits the item tooltip in the Tooltip Editor: presets, the line buttons, the preview and its rows",
  covers = { "fal-538-tooltip-editor", "fal-552-tooltip-editor" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local T, TE = A.Tooltip, A.UI.TooltipEditor

    P.step("Settings > Tooltips opens the Tooltip Editor on Gear, No key and the edit view")
    P.expect(not TE.Shown(), "no editor before its button is clicked")
    P.tipEditor()
    P.expect(TE.Shown(), "the button opens the Tooltip Editor")
    P.eq(TE.View(), "always", "it opens on No key")
    P.expect(TE.Edit(), "it opens on the edit view")
    P.expect(TE.Presets().minimal.selected, "a fresh config is on Minimal")
    P.look("the Tooltip Editor")

    P.step("Holding Shift shows the lines that wait for Shift, in the player view")
    P.tipLine("market", "shift")
    P.click({ text = "Player view", within = TE.Frame() })
    P.expect(not TE.Edit(), "the Player view button switches the view")
    local noKey = previewText(TE)
    P.click(keyButton(P, "shift"))
    P.eq(TE.View(), "shift", "the Shift switch switches the preview")
    local withShift = previewText(TE)
    P.expect(#withShift > #noKey, "the preview gains the market lines under Shift", noKey .. " -> " .. withShift)
    P.click(keyButton(P, "always"))
    P.press("back to the edit view", TE.SetEdit, true)

    P.step("a click on a preview row cycles its line")
    P.tipLine("rate", "always")
    local row
    for _, ov in ipairs(TE.Overlays()) do if ov.key == "rate" and ov.first and ov:IsShown() then row = ov end end
    P.expect(row, "the sell chance row is clickable in the preview")
    if row then
      P.click(row)
      P.eq(T.Config().lines.rate, "shift", "a click on the row moves the line to Shift")
      P.expect(TE.Rows().rate.modes.shift.selected, "its Shift button is marked in the list")
    end

    P.step("a preset sets every item line, and Reset goes back to the defaults")
    P.click(TE.Presets().trader)
    P.eq(T.PresetOf(T.Config()), "trader", "Trader is the preset now")
    P.expect(TE.Presets().trader.selected, "its button is marked")
    P.eq(T.Config().lastTrades, true, "Last sold and last bought are on")
    P.click({ text = "Reset", within = TE.Frame() })
    P.eq(T.PresetOf(T.Config()), "minimal", "Reset goes back to Minimal")
    P.expect(T.OrderIsDefault(T.Config()), "and to the default order")

    P.step("each sample draws")
    local samples = TE.Samples()
    P.expect(#samples >= 7, "the editor offers seven samples", #samples)
    for _, s in ipairs(samples) do
      P.tipSample(s.key)
      P.eq(TE.Samples()[select(2, TE.Samples())], s, s.key .. " is selected")
      P.expect(TE.Tooltip():NumLines() > 0, s.key .. " draws")
    end

    P.step("Escape closes the editor")
    P.escape()
    P.expect(not TE.Shown(), "the editor is gone")
  end,
}
