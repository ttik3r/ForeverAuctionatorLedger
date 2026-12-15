-- Crafts header (FAL-477, since FAL-486 two rows rather than three): at the smallest window and the largest text the controls
-- (Min profit, Known recipes only, Targets, Can learn, Cooldowns) all show in at most two rows, the (?) and Create Auctionator list
-- at the right end of the first, nothing squeezed: no overlap, nothing cut or off the window.
local function centerY(f) return select(2, f:GetCenter()) end

return {
  name = "crafts-header-rows",
  title = "A player at the smallest window and the largest text sees the Crafts header in at most two rows with every control in reach",
  covers = { "fal-486-tool-headers" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local function check(label)
      local page = P.view().pages.goldmaking
      local names = { "minProfitButton", "knownButton", "targetsButton", "learnButton", "cooldownsButton", "createButton", "helpButton" }
      local rows = {}
      for _, n in ipairs(names) do
        local b = page[n]
        if P.expect(b and b:IsVisible(), label .. ": " .. n .. " shows") then
          local y, found = centerY(b), nil
          for _, r in ipairs(rows) do if math.abs(r.y - y) <= 6 then found = r end end
          if not found then found = { y = y, names = {} }; rows[#rows + 1] = found end
          found.names[n] = true
          P.expect(b:GetWidth() > 0 and b:GetHeight() > 0, label .. ": " .. n .. " has a size")
        end
      end
      table.sort(rows, function(a, b) return a.y > b.y end)
      P.expect(#rows <= 2, label .. ": at most two rows", #rows .. " rows")
      local first = rows[1]
      if first then
        P.expect(first.names.minProfitButton, label .. ": Min profit is in the first row")
        P.expect(first.names.createButton and first.names.helpButton, label .. ": (?) and Create Auctionator List are in the first row")
        local page = P.view().pages.goldmaking
        P.expect(page.helpButton:GetRight() <= page.createButton:GetLeft() + 1, label .. ": the (?) sits left of Create Auctionator List")
        for _, n in ipairs({ "minProfitButton", "knownButton", "targetsButton", "learnButton", "cooldownsButton" }) do
          if page[n]:IsVisible() and math.abs(centerY(page[n]) - first.y) <= 6 then
            P.expect(page[n]:GetRight() <= page.helpButton:GetLeft() + 1, label .. ": " .. n .. " ends before the (?)")
          end
        end
      end
      P.look(label)
    end

    P.open("crafts")
    check("default window")
    P.size(840, 498)
    check("smallest window")
    P.textSize("largest")
    check("smallest window, largest text")
  end,
}
