-- The window's title bar: the last scan (FAL-378).
local function lastScan(P)
  local ls = P.window().lastScan
  return ls and ls:IsVisible() and ls.text:GetText() or ""
end

return {
  {
    name = "titlebar-last-scan",
    title = "A player sees in the title bar how long ago Auctionator scanned, at every skin, window size and text size",
    covers = { "fal-378-last-scan" },
    features = { "How it works" },
    boot = { pro = false },
    run = function(P)
      P.step("the window shows the playground's last scan")
      local text = lastScan(P)
      P.expect(text:match("^Last scan %d+ min$") ~= nil, "the title bar says how long ago Auctionator scanned", text)
      P.see(text)
      P.look("the title bar with the last scan")

      P.step("Auctionator scans; the title bar catches up within 15 seconds")
      P.scan()
      P.wait(16)
      P.eq(lastScan(P), "Last scan 0 min", "the last scan is the one just made")

      P.step("the smallest window at the largest text, with the first-run pointer, in each skin")
      P.size(840, 498)
      P.textSize("largest")
      P.game("the player has not used Goblinomics yet", function()
        P.A.UI.Settings().goblinHintSeen = nil
        P.A.Mode.Notify()
      end)
      for _, skin in ipairs({ "stone", "blizzard", "terminal" }) do
        P.skin(skin)
        P.expect(lastScan(P) == "Last scan 0 min", skin .. ": the last scan still shows", lastScan(P))
        P.look("the title bar in " .. skin)
      end
    end,
  },
}
