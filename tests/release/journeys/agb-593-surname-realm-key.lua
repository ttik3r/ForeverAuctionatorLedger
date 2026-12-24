-- AGB-593: an alt the client reports as first name plus surname-as-realm was saved as "First-Surname" and listed so in
-- Settings > Your data > Characters. The login repair gives it the full key on its ruleset; its mail from and to your other
-- characters is still a transfer.
local function has(list, key)
  for _, c in ipairs(list) do if c == key then return true end end
  return false
end

return {
  name = "agb-593-surname-realm-key",
  title = "A player's alt saved as First-Surname is listed by its full name and its mail stays a transfer",
  covers = { "agb-593-surname-realm-key" },
  features = { "What gets counted" },
  boot = { data = "empty", pro = false },
  phases = { function(P)
    local A = P.A
    P.step("Finish first login; a save where the alt is under its surname as the realm")
    P.wait(3.5)
    P.click("Skip setup")
    P.game("the alt Rowan has the key Rowan-Thorne; one sale and an ignore on it; gold sent to Rowan Thorne is in the book", function()
      local db = P.db()
      local d = A.Wallet.DayOf(time())
      db.classes = { ["Rowan-Thorne"] = "ROGUE" }
      db.gold["Rowan-Thorne"] = { [d - 2] = 90000, [d - 1] = 95000 }
      db.sales[#db.sales + 1] = A.DB.Stamp({ char = "Rowan-Thorne", house = A.Util.House(), item = "Linen Cloth", itemID = 2589,
        qty = 1, price = 100, gross = 100, cut = 5, t = time() - 86400 })
      db.other[#db.other + 1] = A.DB.Stamp({ char = A.Util.Char(), house = A.Util.House(), kind = "mail", amount = 5000,
        source = "To Rowan Thorne: Gold for you", t = time() - 3600 })
      db.settings.ignoredChars = db.settings.ignoredChars or {}
      db.settings.ignoredChars["Rowan-Thorne"] = true
      db.applied.surnameRealmKeys = nil -- the save was written before the repair
    end)
  end, function(P)
    local A = P.A
    local db = P.db()
    local full = "Rowan Thorne-" .. A.Util.Ruleset()
    P.step("After the reload: the login repair ran")
    P.eq(db.applied.surnameRealmKeys, true, "the login repair ran")
    P.eq(db.gold["Rowan-Thorne"], nil, "the surname-as-realm key is gone")
    P.eq(db.gold[full] ~= nil, true, "its gold is under the full name")
    P.eq(db.sales[#db.sales].char, full, "its sale too")
    P.eq(db.settings.ignoredChars[full], true, "the ignore moved")
    P.eq(A.Other.Kind(db.other[#db.other], A.Other.OwnSet(db)), "transfer", "gold sent to it is still a transfer between your characters")
    P.step("Settings > Your data > Characters lists it by its full name")
    P.size(1180, 700)
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("yours", "chars")
    local list = A.Query.Chars(db)
    P.eq(has(list, full), true, "the Characters list has the full name")
    P.eq(has(list, "Rowan-Thorne"), false, "...and not the old key")
    P.look("Settings > Your data > Characters")
  end },
}
