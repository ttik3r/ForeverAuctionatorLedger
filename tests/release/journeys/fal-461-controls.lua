-- Buttons, dropdowns, headings and icon buttons look the same everywhere (FAL-461, FAL-462, FAL-464): every button takes
-- the skin's own height (Stone 24, Classic 22, Terminal 20), dropdowns end in a chevron, section headings use the skin's
-- heading colour, the settings cog is dim at rest and gold when hovered, and a disabled check box dims and ignores clicks.
local BTN_H = { stone = 24, blizzard = 22, classicdark = 22, terminal = 20, ellesmere = 20 }
local PAGES = { "ledger", "activity", "settings", "bags", "market", "crafts", "farming", "help", "stats" }

local function colour(fs, c)
  local r, g, b = fs:GetTextColor()
  return r and c and math.abs(r - c[1]) + math.abs(g - c[2]) + math.abs(b - c[3]) < 0.01
end
local function vertex(tex, c)
  local r, g, b = tex:GetVertexColor()
  return r and c and math.abs(r - c[1]) + math.abs(g - c[2]) + math.abs(b - c[3]) < 0.01
end

-- Every visible FontString of root's tree showing exactly `text`.
local function textOf(root, text, out)
  out = out or {}
  for _, r in ipairs({ root:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsVisible() and (r:GetText() or "") == text then out[#out + 1] = r end
  end
  for _, c in ipairs({ root:GetChildren() }) do textOf(c, text, out) end
  return out
end

return {
  name = "fal-461-controls",
  title = "A player flips through the pages on every skin and buttons, dropdowns, headings, cog and a disabled check follow the skin",
  covers = { "fal-461-controls", "fal-0.1.6-dropdown-arrow" },
  features = { "Setup, profiles and settings" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local L = A.L
    local S = A.UI.Skin
    for _, skin in ipairs(A.UI.Themes.order) do
      P.step(skin .. ": every button has the skin's height; dropdowns end in a chevron")
      P.skin(skin)
      local btnH = BTN_H[skin]
      P.eq(S.theme.btnH, btnH, skin .. ": the skin's button height")
      for _, pg in ipairs(PAGES) do
        P.open(pg)
        if pg == "settings" then P.click(P.view().pages.settings.rows.look) end
        local seen, wrong = {}, {}
        for _, c in ipairs(P.all({ kind = "Button" })) do
          local f = c.f
          if f.autoH and not seen[f] then
            seen[f] = true
            local want = f.autoH == "compact" and S.Compact("btnH") or btnH
            if math.abs(f:GetHeight() - want) > 0.5 then wrong[#wrong + 1] = P.Ids.text(f) .. " " .. f:GetHeight() end
            local dd = f.dropdown
            if dd then
              local ch = f.chev
              P.expect(ch and ch:IsVisible() and ch:GetWidth() > 0, skin .. ": the dropdown '" .. P.Ids.text(f) .. "' has a chevron")
              if ch then
                P.expect(ch:GetRight() <= f:GetRight() and f:GetRight() - ch:GetRight() <= 10, skin .. ": its chevron is at the right edge")
                P.expect(f.fs:GetRight() <= ch:GetLeft() + 0.5, skin .. ": its label stops before the chevron")
                local cr, cg, cb = ch:GetVertexColor()
                P.expect(cr and cr + cg + cb > 0.3, skin .. ": its chevron is light enough to read")
                P.expect(not ch._flipY and (ch._rot or 0) == 0, skin .. ": its chevron points down (the arrow texture as it is)")
              end
            end
          end
        end
        P.expect(#wrong == 0, skin .. ": on " .. pg .. " every button is " .. btnH .. " high", table.concat(wrong, ", "))
      end
    end

    P.step("section headings use the skin's heading colour, small headings the accent")
    for _, skin in ipairs(A.UI.Themes.order) do
      P.skin(skin)
      P.open("help")
      local help = P.view().pages.help
      local q
      for _, body in pairs(help.bodies) do
        if body:IsVisible() and body.entries[1] then q = body.entries[1].q end
      end
      if P.expect(q, skin .. ": Help shows a topic's first heading") then
        P.expect(colour(q, S.C.head), skin .. ": the section heading is the skin's heading colour")
      end
      P.open("settings")
      local page = P.view().pages.settings
      P.click(page.rows.chat)
      P.settingsTab("alerts")
      local hs = textOf(page.scroll, L["Auction cards"]:upper())
      if P.expect(#hs > 0, skin .. ": the Auction cards sub-heading is on the page") then
        P.expect(colour(hs[1], S.C.accent), skin .. ": the small heading is the accent colour")
      end
    end
    P.skin("stone")

    P.step("the settings cog is dim at rest and gold when hovered")
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.chat)
    P.settingsTab("alerts")
    local cog
    for _, g in ipairs(page.gears) do
      if not cog and g.cog:IsVisible() then
        for _, c in ipairs(P.Ids.controls(P.PG, { g.cog }, nil, nil, true)) do
          if c.f == g.cog and not c.covered then cog = g.cog end
        end
      end
    end
    if P.expect(cog, "a cog beside a setting is on screen") then
      P.expect(vertex(cog.icon, S.C.dim), "the cog is dim at rest")
      P.hover(cog)
      P.expect(vertex(cog.icon, S.C.gold), "hovering the cog turns it gold")
      P.unhover()
      P.expect(vertex(cog.icon, S.C.dim), "and it dims again when the mouse leaves")
    end

    P.step("a disabled check box dims and ignores a click")
    P.click(page.rows.tooltips)
    local hint = L["Ledger rows in the item tooltips of Ledger's own lists"]
    local found = P.find({ text = hint })
    local box = found and found.f
    if not P.expect(box, "the Ledger rows check box is on the Tooltips page") then return end
    P.expect(box:IsEnabled(), "the check box works while the item tooltip lines are on")
    local was = box:GetChecked()
    P.click(page.tipMaster)
    P.expect(not A.Modules.On("tooltip"), "the master switch is off")
    P.expect(not box:IsEnabled(), "the gated check box is disabled")
    P.expect(colour(box.fs, S.C.dim), "its label is dim")
    P.click(box)
    P.eq(box:GetChecked(), was, "a click on the disabled check box does nothing")
    P.click(page.tipMaster)
    P.expect(box:IsEnabled() and not colour(box.fs, S.C.dim), "back on, the check box is enabled and no longer dim")
    P.click(box)
    P.eq(box:GetChecked(), not was, "and a click toggles it")
    P.click(box)
    P.eq(box:GetChecked(), was, "and back")
  end,
}
