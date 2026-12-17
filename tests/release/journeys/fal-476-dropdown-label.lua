-- A dropdown's label stays centred (FAL-476): with the arrow added, the label still sits in the middle of the button, with
-- the same room on both sides (clear of the arrow) and the arrow close to the right edge. Checked on every skin, for the
-- dropdowns of Settings > Look, before and after the player picks another value.
local function dropdowns(P)
  local out, seen = {}, {}
  for _, c in ipairs(P.all({ kind = "Button" })) do
    if c.f.dropdown and c.f.chev and not seen[c.f] then seen[c.f] = true; out[#out + 1] = c.f end
  end
  return out
end

-- The button's label is centred on the button and the room each side of it is equal and clears the arrow.
local function centred(P, b, where)
  local fs, ch = b.fs, b.chev
  local label = P.Ids.plain(fs:GetText() or "")
  P.eq(fs._justH, "CENTER", where .. " '" .. label .. "': the label is centred text")
  local left, right = fs:GetLeft() - b:GetLeft(), b:GetRight() - fs:GetRight()
  P.expect(math.abs(left - right) < 0.5, where .. " '" .. label .. "': the same room on both sides", left .. " vs " .. right)
  P.expect(ch:GetLeft() >= fs:GetRight() - 0.5, where .. " '" .. label .. "': the room clears the arrow", ch:GetLeft() .. " vs " .. fs:GetRight())
  P.expect(b:GetRight() - ch:GetRight() <= 8, where .. " '" .. label .. "': the arrow is close to the right edge", tostring(b:GetRight() - ch:GetRight()))
  local text = fs:GetStringWidth()
  if text > 0 and text < fs:GetWidth() then
    -- the text itself is drawn in the middle of the button
    local mid = (fs:GetLeft() + fs:GetRight()) / 2
    P.expect(math.abs(mid - (b:GetLeft() + b:GetRight()) / 2) < 0.5, where .. " '" .. label .. "': the text is in the middle of the button")
  end
end

return {
  name = "fal-476-dropdown-label",
  title = "A player looks at the dropdowns on every skin, picks another value, and the label stays in the middle of the button",
  covers = { "fal-476-dropdown-label" },
  features = { "Setup, profiles and settings" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    for _, skin in ipairs(A.UI.Themes.order) do
      P.step(skin .. ": Settings dropdowns")
      P.skin(skin)
      P.open("settings")
      P.settingsCard("everyday", "look")
      local m = #dropdowns(P)
      P.expect(m >= 2, skin .. ": Settings > Everyday > Look has dropdowns", tostring(m))
      for _, b in ipairs(dropdowns(P)) do centred(P, b, skin .. " Settings") end
    end

    P.step("picking another value keeps the new label in the middle")
    P.skin("stone")
    P.open("settings")
    P.settingsCard("everyday", "look")
    local skinDrop
    for _, b in ipairs(dropdowns(P)) do if P.Ids.plain(b.fs:GetText() or "") == "Stone" then skinDrop = b end end
    if not P.expect(skinDrop, "the Skin dropdown shows Stone") then return end
    P.choose(skinDrop, "Terminal")
    P.eq(P.Ids.plain(skinDrop.fs:GetText() or ""), "Terminal", "the dropdown shows its new value")
    centred(P, skinDrop, "Skin after picking Terminal")
    P.choose(skinDrop, "Classic dark")
    centred(P, skinDrop, "Skin after picking Classic dark")
    P.look("centred dropdown labels")
    P.choose(skinDrop, "Stone")
    P.eq(P.Ids.plain(skinDrop.fs:GetText() or ""), "Stone", "and back")
    centred(P, skinDrop, "Skin back on Stone")
  end,
}
