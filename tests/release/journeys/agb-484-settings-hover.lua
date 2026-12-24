-- Settings rows no longer turn solid white when you point at them (AGB-484): the hover highlight of a check box row is a
-- faint tint (the highlight texture draws at a small alpha), before and after a click on it, and none at all while it is
-- disabled. Checked on every Settings section, so no row hides its label.
local FAINT = 0.2

-- The alpha a highlight draws with: its colour's or its vertex colour's, times the region's own alpha.
local function drawn(t)
  local a = t._color and t._color[4] or (select(4, t:GetVertexColor()))
  return (a or 1) * (t._alpha or 1)
end

-- Every visible button in the page's scroll area with its own highlight texture: { frame, alpha }.
local function highlights(P, scroll)
  local out = {}
  for _, f in ipairs(P.PG.frames) do
    local hl = f._hl
    if hl and hl._shown ~= false and P.PG.visible(f) and P.Ids.under(f, scroll) and (hl._color or hl._file == "Interface\\Buttons\\WHITE8X8") then
      out[#out + 1] = { f = f, a = drawn(hl) }
    end
  end
  return out
end

return {
  name = "agb-484-settings-hover",
  title = "A player points at and clicks Settings check boxes and the row highlight stays a faint tint that never hides the label",
  covers = { "agb-484-settings-hover" },
  features = { "Setup, profiles and settings" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local L = A.L
    P.open("settings")
    local page = P.view().pages.settings

    P.step("every section's highlights are faint")
    local total = 0
    local keys = {}
    for k, r in pairs(page.rows) do if type(r) == "table" and r.IsVisible then keys[#keys + 1] = k end end
    table.sort(keys)
    for _, k in ipairs(keys) do
      if page.rows[k]:IsVisible() then
        P.click(page.rows[k])
        for _, c in ipairs(A.Settings.CARDS[k] or {}) do -- every card in turn (each tab shows its own), so its check boxes are on the page
          if A.Settings.CardShown(c) then
            P.settingsCard(k, c.key)
            for _, h in ipairs(highlights(P, page.scroll)) do
              total = total + 1
              P.expect(h.a <= 0.5, "Settings " .. k .. ": a highlight draws at " .. h.a .. " on " .. P.Ids.label(h.f))
            end
          end
        end
      end
    end
    P.expect(total > 5, "the Settings sections built highlights to check", tostring(total))

    P.step("pointing at a check box row and clicking it keeps it faint")
    P.settingsCard("selling", "cards")
    local found = P.find({ text = L["Sound with each card"] })
    local box = found and found.f
    if not P.expect(box, "the Sound with each card check box is on the page") then return end
    local hl = box:GetHighlightTexture()
    P.expect(hl and drawn(hl) > 0 and drawn(hl) <= FAINT, "at rest the row's highlight is a faint tint", hl and drawn(hl))
    P.hover(box)
    P.expect(drawn(hl) > 0 and drawn(hl) <= FAINT, "hovering the row, the highlight is a faint tint", drawn(hl))
    local was = box:GetChecked()
    P.click(box)
    P.eq(box:GetChecked(), not was, "clicking the row toggles the setting")
    P.expect(drawn(hl) > 0 and drawn(hl) <= FAINT, "after the click the highlight is still faint, not solid white", drawn(hl))
    P.click(box)
    P.eq(box:GetChecked(), was, "and back")
    P.expect(drawn(hl) > 0 and drawn(hl) <= FAINT, "and after toggling back", drawn(hl))
    P.look("hovered Settings row")
    P.unhover()

    P.step("a disabled check box draws no highlight")
    P.settingsCard("tooltips", "tooltip")
    local gated = P.find({ text = L["Ledger rows in the item tooltips of Ledger's own lists"] })
    gated = gated and gated.f
    if not P.expect(gated, "a gated check box is on the Item tooltip lines card") then return end
    P.click(page.cards.tooltip.switch)
    P.eq(drawn(gated:GetHighlightTexture()), 0, "off, the gated check box has no highlight")
    P.click(page.cards.tooltip.switch)
    local back = drawn(gated:GetHighlightTexture())
    P.expect(back > 0 and back <= FAINT, "on again, it has the faint highlight", back)
  end,
}
