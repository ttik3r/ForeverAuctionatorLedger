-- Tests for AHL-221: the Settings search matcher (Core/Settings.lua), the Help topics and their links, the What's new
-- line after an update (Core/Help.lua) and A.Version (Core/Init.lua). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local SE, H = A.Settings, A.Help

  -- ## Search: every word, any case, in index order; hidden sections skipped; capped with the full count
  fresh()
  A.Mode.Set(false)
  local index = {
    { section = "look", text = "Text size" },
    { section = "look", text = "Window scale" },
    { section = "general", text = "Show the minimap button" },
    { section = "goblinomics", tab = "sniper", text = "Buy list budget" },
    { section = "look", text = "Look Skin, text size, scale", kind = "section" },
    { section = "look", text = "TEXT SIZE" }, -- the same label in the same place counts once
  }
  local function texts(list) local t = {} for i, r in ipairs(list) do t[i] = r.text end return table.concat(t, "|") end
  local hits, n = SE.Search(index, "size text")
  eq(texts(hits), "Text size|Look Skin, text size, scale", "every word must match, in any order and case")
  eq(n, 2, "the count holds every match")
  eq(select(2, SE.Search(index, "")), 0, "an empty query finds nothing")
  eq(select(2, SE.Search(index, "   ")), 0, "a blank query finds nothing")
  eq(select(2, SE.Search(index, "size zzz")), 0, "one word missing: no match")
  eq(select(2, SE.Search(index, "budget")), 0, "Goblinomics is not searched in Ledger mode")
  A.Mode.Set(true)
  eq(texts((SE.Search(index, "BUDGET"))), "Buy list budget", "in Goblinomics mode it is")
  A.Mode.Set(false)
  hits, n = SE.Search(index, "s", 2)
  eq(#hits, 2, "the hits are capped")
  eq(n, 4, "the count is not")
  eq(select(2, SE.Search(index, "t.s")), 0, "the query is plain text, not a pattern")
  eq(SE.SearchLabel(index[1]), "Look: Text size", "a row reads section: label")
  eq(SE.SearchLabel(index[5]), "Look", "a section reads its name")
  eq(SE.SearchLabel(index[4]), "Goblinomics > Sniper: Buy list budget", "a Goblinomics row names its tab")

  -- ## Help topics: unique keys, text everywhere, every link goes somewhere real
  local keys = {}
  for _, t in ipairs(H.Topics()) do
    eq(keys[t.key], nil, "topic key " .. t.key .. " is unique")
    keys[t.key] = true
    eq(type(t.title) == "string" and t.title ~= "", true, t.key .. " has a title")
    eq(#t.q > 0, true, t.key .. " has questions")
    for _, e in ipairs(t.q) do
      eq(type(e.q) == "string" and e.q ~= "" and type(e.a) == "string" and e.a ~= "", true, t.key .. ": " .. tostring(e.q))
      if e.link then eq(H.LinkValid(e.link), true, t.key .. ": the link of '" .. e.q .. "' resolves") end
    end
  end
  eq(keys[H.NEW], true, "What's new is a topic")
  eq(H.LinkValid({ settings = "nope" }), false, "an unknown section does not resolve")
  eq(H.LinkValid({ settings = "goblinomics", tab = "nope" }), false, "an unknown tab does not resolve")
  eq(H.LinkValid({ settings = "chat", tab = "mail" }), true, "a block tab resolves")
  eq(H.LinkValid({ page = "nope" }), false, "an unknown page does not resolve")
  eq(H.SettingsShown({ settings = "goblinomics" }), false, "Goblinomics links hide in Ledger mode")

  -- ## What's new: fresh install silent, a new version once, the same version silent, setup first, no version silent
  local db, notes = {}, { { version = "1.2.0", items = {} }, { version = "1.1.0", items = { "A change." } } }
  eq(H.CheckNews(db, "1.0.0", true, notes), nil, "a fresh install says nothing")
  eq(db.whatsNewSeen, "1.0.0", "and remembers the version")
  eq(H.CheckNews(db, "1.0.0", false, notes), nil, "the same version says nothing")
  eq(H.CheckNews(db, "1.1.0", true, notes), nil, "while setup is to do, nothing")
  eq(db.whatsNewSeen, "1.0.0", "and the line waits")
  eq(H.CheckNews(db, "1.1.0", false, notes), "Updated to 1.1.0. /fal new shows what changed.", "an update says so")
  eq(H.CheckNews(db, "1.1.0", false, notes), nil, "once")
  eq(H.CheckNews(db, nil, false, notes), nil, "no version from the client: nothing")
  eq(db.whatsNewSeen, "1.1.0", "and nothing is written")
  eq(H.CheckNews(db, "1.2.0", false, notes), nil, "a version with no player notes says nothing")
  eq(db.whatsNewSeen, "1.2.0", "and is marked seen")
  eq(H.CheckNews(db, "1.3.0", false, notes), nil, "a version missing from the notes says nothing")
  eq(db.whatsNewSeen, "1.3.0", "and is marked seen too")

  -- ## the login check and A.Version, against the client's metadata API
  local print0, said = A.Print, {}
  A.Print = function(msg) said[#said + 1] = tostring(msg) end
  local addons0, meta0, news0 = C_AddOns, GetAddOnMetadata, A.WhatsNew
  A.WhatsNew = { { version = "2.1.0", items = { "A change." } } }
  fresh()
  AHLEDGER_DB.settings.setupDone = true
  C_AddOns, GetAddOnMetadata = nil, nil
  eq(A.Version(), nil, "no metadata API: no version")
  H.Notice()
  eq(#said, 0, "no version: no line")
  eq(AHLEDGER_DB.whatsNewSeen, nil, "and nothing stored")
  GetAddOnMetadata = function() error("boom") end
  eq(A.Version(), nil, "an API that fails: no version")
  C_AddOns = { GetAddOnMetadata = function(name, field) return name == A.name and field == "Version" and "2.0.0" or nil end }
  eq(A.Version(), "2.0.0", "C_AddOns first")
  H.Notice()
  eq(#said, 0, "first run with the feature: silent")
  C_AddOns.GetAddOnMetadata = function() return "" end
  GetAddOnMetadata = function() return "2.1.0" end
  eq(A.Version(), "2.1.0", "an empty field falls through to the global API")
  H.Notice()
  eq(said[1], "Updated to 2.1.0. /fal new shows what changed.", "the update line")
  H.Notice()
  eq(#said, 1, "printed once")
  GetAddOnMetadata = function() return "2.2.0" end
  H.MarkSeen()
  H.Notice()
  eq(#said, 1, "opening What's new marks the version seen")
  C_AddOns, GetAddOnMetadata, A.WhatsNew = addons0, meta0, news0
  A.Print = print0
end
