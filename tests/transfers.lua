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
  eq(k("transfer", "x"), "transfer", "idempotent")

  -- Gold flow: own transfers are a row, excluded from the total by default.
  local t = NOW - 100
  local function rec(kind, amount, source) db.other[#db.other + 1] = { id = A.DB.NextId(), t = t, char = "Jandro-Realm", kind = kind, amount = amount, source = source } end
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
