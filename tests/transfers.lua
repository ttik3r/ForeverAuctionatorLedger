-- Tests for own-character transfers (AHL-51). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local O, SM = A.Other, A.StatsMore
  fresh()
  local db = A.DB.Get()
  db.gold["Alt-Realm"] = { [1] = 5 }
  db.inv["Banker-"] = {}
  db.worth["Mule-Forever"] = {}
  db.settings.ignoredChars = { ["Hidden-Realm"] = true }

  eq(O.IsOwn("alt"), true, "IsOwn bare lowercase")
  eq(O.IsOwn("ALT-Other"), true, "IsOwn any case, any realm")
  eq(O.IsOwn("Banker"), true, "IsOwn blank-realm key")
  eq(O.IsOwn("Mule"), true, "IsOwn from worth")
  eq(O.IsOwn("Hidden"), true, "IsOwn ignored char")
  eq(O.IsOwn("Stranger"), false, "IsOwn stranger")
  eq(O.IsOwn(nil), false, "IsOwn nil")
  eq(O.IsOwn(""), false, "IsOwn empty")

  local own = O.OwnSet(db)
  local function k(kind, source) return O.Kind({ kind = kind, source = source }, own) end
  eq(k("mail", "Alt: Gold"), "transfer", "mail from own char")
  eq(k("mail", "Alt"), "transfer", "mail from own char, no subject")
  eq(k("mail", "To Banker: stuff"), "transfer", "sent mail to own char")
  eq(k("mail", "COD to Mule: x"), "transfer", "COD to own char")
  eq(k("mail", "Postage to Banker"), "mail", "postage stays mail")
  eq(k("mail", "Stranger: Hi"), "mail", "mail from stranger")
  eq(k("trade", "alt"), "transfer", "trade with own char")
  eq(k("trade", "Stranger"), "trade", "trade with stranger")
  eq(k("vendor", "Alt"), "vendor", "other kinds untouched")
  -- Forever two-part names
  db.gold["Aldric Stonehand-PvP"] = { [1] = 1 }
  local own2 = O.OwnSet(db)
  eq(O.Kind({ kind = "mail", source = "Aldric Stonehand: Gold" }, own2), "transfer", "two-part name mail")
  eq(O.Kind({ kind = "mail", source = "To Aldric Stonehand: x" }, own2), "transfer", "two-part name sent")
  eq(O.Kind({ kind = "trade", source = "Aldric Stonehand" }, own2), "transfer", "two-part name trade")
  eq(O.Kind({ kind = "mail", source = "Aldric Other: x" }, own2), "mail", "same first name, other surname")
  -- A character keyed by its first name only (the client answered the surname as the realm, or no surname at all) is
  -- still the one a mail to "First Surname" reaches, and a key with the surname is reached by the first name alone.
  db.gold["Brynna-Vale"] = { [1] = 1 } -- the surname as the realm
  db.inv["Corin-PvP"] = {} -- a first name on a ruleset realm: any surname
  local own3 = O.OwnSet(db)
  eq(O.IsOwn("Brynna Vale", own3), true, "first-name key, surname as realm: the full name is own")
  eq(O.IsOwn("Brynna Ashford", own3), false, "first-name key, surname as realm: another surname is not")
  eq(O.IsOwn("Corin Duskmane", own3), true, "first-name key on a ruleset realm: a name with a surname is own")
  eq(O.IsOwn("Aldric", own3), true, "a key with a surname: the first name alone is own")
  eq(O.Kind({ kind = "mail", source = "To Brynna Vale: gold" }, own3), "transfer", "gold sent with the surname to a first-name key")
  eq(O.Kind({ kind = "mail", source = "To Corin Duskmane: gold" }, own3), "transfer", "gold sent with a surname to a first-name key")
  eq(O.Kind({ kind = "mail", source = "To Aldric: gold" }, own3), "transfer", "gold sent with the first name to a surname key")
  eq(O.Kind({ kind = "mail", source = "Postage to Brynna Vale" }, own3), "mail", "its postage stays mail")
  eq(O.Kind({ kind = "mail", source = "To Aldric Other: gold" }, own3), "mail", "same first name, other surname, still a stranger")
  eq(O.Kind({ kind = "mail", source = "To Corin Duskmane" }, own3), "transfer", "no subject, a surname to a ruleset first-name key")
  -- A first-name key reaches any surname only while no key names that character in full: a stranger sharing the first
  -- name stays a stranger once the full name is known.
  do
    local guard = { gold = { ["Anna-PvP"] = { [1] = 1 }, ["Anna Bell-PvP"] = { [1] = 1 }, ["Elra-Unknown"] = { [1] = 1 } } }
    local own4 = O.OwnSet(guard)
    eq(O.IsOwn("Anna Bell", own4), true, "the full name known: it is own")
    eq(O.IsOwn("Anna Smith", own4), false, "the full name known: another Anna is a stranger")
    eq(O.Kind({ kind = "mail", source = "To Anna Smith: gold" }, own4), "mail", "gold to a stranger sharing the first name stays mail")
    eq(O.IsOwn("Elra Moss", own4), true, "no full name known: a surname still reaches the first-name key")
  end
  -- Sends between your characters net to zero across both over the last 7 days: out on the sender, in on the receiver,
  -- postage the only cost; with a subject or none, to a key with the surname as the realm or on a ruleset realm.
  do
    local saved = db.other
    db.other = {}
    local function put(char, amount, source)
      db.other[#db.other + 1] = { id = A.DB.NextId(), t = NOW - 2 * 86400, char = char, kind = "mail", amount = amount, source = source }
    end
    put("Aldric Stonehand-PvP", -7000, "To Brynna Vale: gold")
    put("Aldric Stonehand-PvP", -30, "Postage to Brynna Vale")
    put("Brynna-Vale", 7000, "Aldric Stonehand: gold")
    put("Aldric Stonehand-PvP", -4000, "To Corin Duskmane")
    put("Aldric Stonehand-PvP", -30, "Postage to Corin Duskmane")
    put("Corin-PvP", 4000, "Aldric Stonehand")
    local function flow(char)
      local out = {}
      for _, r in ipairs(SM.GoldFlow(db, "7d", char, NOW).rows) do out[r.key] = r end
      return out
    end
    local all, a, b, c = flow(nil), flow("Aldric Stonehand-PvP"), flow("Brynna-Vale"), flow("Corin-PvP")
    eq(all.transfer.out, 11000, "own sends: 7 days, Transfers out")
    eq(all.transfer.inn - all.transfer.out, 0, "own sends: transfers net to zero across the characters")
    eq(all.mail.out, 60, "own sends: only the postage is mail spending")
    eq(a.transfer.out, 11000, "own sends: transfers out on the sender"); eq(a.mail.out, 60, "own sends: the sender's postage")
    eq(b.transfer.inn, 7000, "own send: a transfer in on the receiver"); eq(b.mail.inn, 0, "own send: no mail income on the receiver")
    eq(c.transfer.inn, 4000, "own send, no subject: a transfer in on the receiver")
    eq(SM.GoldFlow(db, "7d", nil, NOW).total.net, -60, "own sends: the total is the postage")
    db.other = saved
  end
  eq(k("transfer", "x"), "transfer", "idempotent")

  -- Gold flow: own transfers are a row, excluded from the total by default.
  local t = NOW - 100
  local function rec(kind, amount, source) db.other[#db.other + 1] = { id = A.DB.NextId(), t = t, char = "Hero-Realm", kind = kind, amount = amount, source = source } end
  rec("mail", 1000, "Alt: gold")
  rec("mail", -1000, "To Alt: gold")
  rec("mail", -30, "Postage to Alt")
  rec("trade", 500, "Stranger")
  rec("quest", 200, "Q")
  local function row(gf, key) for _, r in ipairs(gf.rows) do if r.key == key then return r end end end
  local gf = SM.GoldFlow(db, "all", nil, NOW)
  eq(row(gf, "transfer").inn, 1000, "transfer row in"); eq(row(gf, "transfer").out, 1000, "transfer row out")
  eq(row(gf, "transfer").count, 2, "transfer row count")
  eq(row(gf, "mail").out, 30, "postage in mail row"); eq(row(gf, "mail").inn, 0, "no transfer in mail row")
  eq(gf.total.net, -30 + 500 + 200, "total excludes transfers by default")
  db.settings.includeTransfers = true
  eq(SM.GoldFlow(db, "all", nil, NOW).total.count, 5, "setting includes transfers in total count")
  db.settings.includeTransfers = nil

  -- Other activity rows and chip filter
  local rows = O.Rows(db, "all", nil, NOW)
  local n = 0
  for _, r in ipairs(rows) do if r.kind == "transfer" then n = n + 1 end end
  eq(n, 2, "Rows reports transfers")
  eq(#O.Rows(db, "all", nil, NOW, { transfer = true }), 2, "transfer chip filter")
  eq(O.Totals(rows).net, -30 + 500 + 200, "Totals exclude transfers by default")
  eq(O.KIND_LABEL.transfer, "Transfers", "transfer label")
  eq(db.other[1].kind, "mail", "stored kind untouched (no destructive migration)")
  eq(SM.GoldFlow(db, "all", nil, NOW).total.net, -30 + 500 + 200, "GoldFlow idempotent")
end
