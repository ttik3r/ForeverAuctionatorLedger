-- One character the game named by its first name at first and in full later was two keys: Net worth counted it twice and
-- listed it by its first name. The login repair folds the keys into the full name; a character whose surname the client
-- reports as its realm is listed with its surname.
local function chars(P, prefix)
  local found = {}
  for _, r in ipairs(P.A.Wallet.PerChar(P.db(), nil, time())) do
    if r.char:sub(1, #prefix) == prefix then found[#found + 1] = r end
  end
  return found
end

return {
  name = "agb-char-key-merge",
  title = "A player's alt, saved under its first name before the game gave its full name, is one Net worth row with its full name",
  covers = { "agb-char-key-merge" },
  features = { "What gets counted" },
  boot = { data = "empty", pro = false },
  phases = { function(P)
    local A = P.A
    P.step("Finish first login; a save where an alt is under two keys")
    P.wait(3.5)
    P.click("Skip setup")
    P.game("the alt Corin was saved as Corin, then as Corin Vane (same class); Brynna's surname is her realm", function()
      local db = P.db()
      local realm = A.Util.Char():match("%-(.+)$")
      local d = A.Wallet.DayOf(time())
      local bare, full = "Corin-" .. realm, "Corin Vane-" .. realm
      db.classes = { [bare] = "MAGE", [full] = "MAGE" }
      db.gold[bare] = { [d - 6] = 100000, [d - 5] = 110000, [d - 4] = 120000 }
      db.gold[full] = { [d - 4] = 125000, [d - 3] = 130000, [d - 1] = 140000 }
      db.gold["Brynna-Vale"] = { [d - 1] = 50000 }
      db.sales[#db.sales + 1] = A.DB.Stamp({ char = bare, house = A.Util.House(), item = "Linen Cloth", itemID = 2589, qty = 1,
        price = 100, gross = 100, cut = 5, t = time() - 4 * 86400 })
      db.applied.charKeyMerge = nil -- the save was written before the repair
    end)
  end, function(P)
    local A = P.A
    local realm = A.Util.Char():match("%-(.+)$")
    P.step("After the reload: the login repair ran, one row for the alt")
    P.eq(P.db().applied.charKeyMerge, true, "the login repair ran")
    P.eq(#chars(P, "Corin"), 1, "the alt is one Net worth row")
    P.eq(P.db().gold["Corin-" .. realm], nil, "its first-name key is gone")
    P.eq(P.db().gold["Corin Vane-" .. realm][A.Wallet.DayOf(time()) - 6], 100000, "its earlier days came over")
    P.eq(P.db().sales[#P.db().sales].char, "Corin Vane-" .. realm, "its sale is under the full name")
    P.size(1180, 700)
    P.open("activity")
    P.open("ledger")
    P.see("Corin Vane")
    P.see("Brynna Vale")
    P.look("Net worth with the alt by its full name")
  end },
}
