-- A colour code typed into a Market level box (the 0.1.6 release test): the four level and item level boxes take digits
-- only, so a cut-off escape such as "|cff" never stays in the box or reaches drawn text.
return {
  name = "fal-0.1.6-typed-colour-escape",
  title = "A player types a colour code into the Market level boxes and only its digits stay",
  covers = { "fal-0.1.6-typed-colour-escape" },
  features = { "What gets counted" },
  run = function(P)
    P.open("market")
    local mv = P.view().pages.market
    P.click(mv.buttons.filters)
    for _, key in ipairs({ "reqMin", "reqMax", "ilvlMin", "ilvlMax" }) do
      local box = mv.boxes[key]
      P.step("type a colour code into the " .. key .. " box")
      P.type(box.edit, "|cffff0000red|r")
      local text = box.edit:GetText() or ""
      P.expect(not text:find("|", 1, true), "no colour escape stays in the " .. key .. " box, got " .. text)
      P.expect(not text:find("%D"), "the " .. key .. " box keeps digits only, got " .. text)
      P.look("Market filters after a colour code in " .. key, { P.window() })
    end
  end,
}
