-- Tests for AHL-221: the Settings search matcher (Core/Settings.lua), the Help topics and their links, the What's new
-- line after an update (Core/Help.lua) and A.Version (Core/Init.lua). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local SE, H = A.Settings, A.Help

  -- ## Search: every word, any case, in index order; hidden sections skipped; capped with the full count
  fresh()
  A.Mode.Set(false)
  local index = {
    { section = "everyday", tab = "look", text = "Text size" },
    { section = "everyday", tab = "look", text = "Window scale" },
    { section = "everyday", tab = "minimap", text = "Show the minimap button" },
    { section = "market", tab = "sniper", pro = true, text = "Sniper budget" },
    { section = "everyday", tab = "look", text = "Look Skin, text size, scale", kind = "section" },
    { section = "everyday", tab = "look", text = "TEXT SIZE" }, -- the same label in the same place counts once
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
  eq(texts((SE.Search(index, "BUDGET"))), "Sniper budget", "in Goblinomics mode it is")
  A.Mode.Set(false)
  hits, n = SE.Search(index, "s", 2)
  eq(#hits, 2, "the hits are capped")
  eq(n, 4, "the count is not")
  eq(select(2, SE.Search(index, "t.s")), 0, "the query is plain text, not a pattern")
  eq(SE.SearchPlace(index[1]), "Everyday > Look", "a row's place is its section and card")
  eq(SE.SearchPlace(index[4]), "Prices and deals > Deals and the Sniper", "a Goblinomics row's place names its card")
  eq(SE.SearchPlace({ section = "about", text = "x" }), "About", "a row of a section with no card is placed by the section")

  -- ## FAL-299: hits grouped by place, in the order each place first comes, with the sidebar heading
  local places = SE.SearchPlaces({ index[1], index[3], index[5], index[2], index[4] })
  eq(#places, 3, "three places")
  eq(places[1].place .. "|" .. #places[1].rows .. "|" .. tostring(places[1].sec == index[5]),
    "Everyday > Look|2|true", "Look gathers its two rows and its own record, wherever they came in the hits")
  eq(places[1].rows[2], index[2], "rows keep their order")
  eq(places[2].section .. "|" .. places[2].tab, "everyday|minimap", "the minimap card is a place of its own")
  eq(places[3].place .. "|" .. places[3].tab, "Prices and deals > Deals and the Sniper|sniper", "a Goblinomics card is a place of its own")

  -- the match runs, case-folded and merged
  local function runs(text, q)
    local t = {}
    for _, r in ipairs(SE.SearchMarks(text, SE.SearchWords(q))) do t[#t + 1] = text:sub(r[1], r[2]) end
    return table.concat(t, "|")
  end
  eq(runs("Text size", "SIZE"), "size", "a match ignores case")
  eq(runs("Text size", "ext xt"), "ext", "overlapping words merge")
  eq(runs("Sell price, buy price", "price"), "price|price", "every occurrence is marked")
  eq(runs("Text size", "zzz"), "", "no match, no run")

  -- Cyrillic capitals fold too (ruRU): a lower-case query finds a capitalised label, Ё included, and the marks fit
  local ru = { { section = "everyday", tab = "look", text = "Размер текста" }, { section = "everyday", tab = "look", text = "Ёмкость сумок" }, { section = "everyday", tab = "look", text = "ЯЩИК" } }
  eq(texts((SE.Search(ru, "размер"))), "Размер текста", "a lower-case Cyrillic query finds a capitalised word")
  eq(texts((SE.Search(ru, "ёмкость"))), "Ёмкость сумок", "Ё folds to ё")
  eq(texts((SE.Search(ru, "ящик"))), "ЯЩИК", "the end of the alphabet (Я, Щ) folds")
  eq(texts((SE.Search(ru, "ТЕКСТА"))), "Размер текста", "an upper-case query finds a lower-case word")
  eq(runs("Размер текста", "РАЗМЕР"), "Размер", "the gold run covers the capitalised word")

  -- a place's count holds every match there, not only the hits kept
  local many = {}
  for i = 1, 15 do many[i] = { section = "everyday", tab = "look", text = "Row " .. i } end
  many[16] = { section = "mail", text = "Row on Mail" }
  local kept, total, counts = SE.Search(many, "row")
  eq(#kept .. "|" .. total, "12|16", "twelve kept of sixteen")
  local ps = SE.SearchPlaces(kept, counts)
  eq(#ps .. "|" .. ps[1].count .. "|" .. #ps[1].rows, "1|15|12", "Look's bar counts its fifteen matches though twelve show")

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
  eq(H.LinkValid({ settings = "market", tab = "nope" }), false, "an unknown card does not resolve")
  eq(H.LinkValid({ settings = "mail", tab = "mailhelper" }), true, "a card resolves")
  eq(H.LinkValid({ settings = "general" }), false, "an old section key is not a place any more")
  eq(H.LinkValid({ page = "nope" }), false, "an unknown page does not resolve")
  eq(H.SettingsShown({ settings = "market", tab = "safety" }), false, "a Goblinomics card's link hides in Ledger mode")
  eq(H.SettingsShown({ settings = "market", tab = "tooltip" }), true, "a plain card's link shows in Ledger mode")
  eq(H.SettingsShown({ settings = "market" }), true, "a section's link shows in Ledger mode")
  A.Mode.Set(true)
  eq(H.SettingsShown({ settings = "market", tab = "safety" }), true, "a Goblinomics card's link shows in Goblinomics mode")
  A.Mode.Set(false)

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

  -- ## The window's rows: releases since the one seen, entries cut to their subject, fixes counted in one row
  notes = {
    { version = "1.3.0", date = "2027-01-03", items = {
      { group = "fixed", subject = "F1.", text = "x" }, { group = "added", subject = "A1.", text = "More." },
      { group = "changed", subject = "C1.", text = "" }, { group = "fixed", subject = "F2.", text = "" } } },
    { version = "1.2.0", items = { { group = "removed", subject = "R1.", text = "" }, { group = "fixed", subject = "F3.", text = "" } } },
    { version = "1.1.0", items = { { group = "added", subject = "Old.", text = "" } } },
  }
  eq(#H.Since("1.1.0", notes), 2, "the releases after the one seen")
  eq(#H.Since("0.9.0", notes), 3, "a version older than the notes: every release")
  eq(#H.Since("1.3.0", notes), 0, "the newest seen: none")
  eq(#H.Since("1.2.5", notes, "1.3.0"), 1, "a seen version the notes leave out (contributors only) still bounds them")
  eq(#H.Since("1.1.0", notes, "1.2.0"), 1, "nothing newer than the version running")
  eq(#H.Since("1.3.0", notes, "1.2.0"), 0, "a downgrade: none")
  local dotted = { { version = "0.1.10" }, { version = "0.1.6.1" }, { version = "0.1.6" } }
  eq(#H.Since("0.1.6", dotted), 2, "versions compare number by number: 0.1.6.1 and 0.1.10 are newer than 0.1.6")
  eq(#H.Since("0.1.6.1", dotted), 1, "0.1.10 is newer than 0.1.6.1")
  eq(#H.Since("0.1.9", dotted), 1, "0.1.10 is newer than 0.1.9")
  eq(H.Full(notes[1].items[2]), "A1. More.", "the whole entry: subject, then the rest")
  eq(H.Full(notes[1].items[3]), "C1.", "an entry that is only a subject")
  eq(H.Full({ subject = "Mail", text = ", too." }), "Mail, too.", "a rest that goes on with punctuation: no space before it")
  eq(H.Full({ subject = "S.", text = "Intro.", sections = { { rows = { "Row." } },
    { heading = "Clicks", rows = { { term = "Shift-click", text = "link it" }, { formula = "a = b" } } } }, foot = "(thanks @tom)" }),
    "S. Intro.\n  - Row.\n  Clicks\n  - Shift-click: link it\n  - a = b\n  (thanks @tom)",
    "an entry's tooltip rows follow, one per line, under their headings")
  local rowText = function(rows)
    local t = {}
    for i, r in ipairs(rows) do t[i] = r.kind .. ":" .. (r.item and r.item.subject or r.text) end
    return table.concat(t, "|")
  end
  db = { whatsNewSeen = "1.1.0" }
  local line, since = H.CheckNews(db, "1.3.0", false, notes)
  eq(line, "Updated to 1.3.0. /fal new shows what changed.", "two releases at once still say so")
  local rows = H.NewsRows(since)
  eq(rowText(rows), "version:Version 1.3.0 (2027-01-03)|group:New features|item:A1.|group:Changes|item:C1.|fixes:Plus 2 fixes."
    .. "|version:Version 1.2.0|group:Removed|item:R1.|fixes:Plus 1 fix.",
    "newest first; new, changed and removed entries one row each, under their heading; the fixes counted last")
  eq(rows[6].items[1].subject .. rows[6].items[2].subject, "F1.F2.", "the fixes row keeps its fixes for the hover")
  eq(#H.NewsRows({}), 0, "no releases: no rows")
  db = { whatsNewSeen = "1.2.5" }
  line, since = H.CheckNews(db, "1.3.0", false, notes)
  eq(since and #since, 1, "seen a contributors-only release: only the releases after it")
  db = { whatsNewSeen = "1.3.0" }
  eq(H.CheckNews(db, "1.2.0", false, notes), nil, "a downgrade says nothing")
  eq(db.whatsNewSeen, "1.2.0", "and is marked seen")

  -- ## the login check and A.Version, against the client's metadata API
  local print0, said = A.Print, {}
  A.Print = function(msg) said[#said + 1] = tostring(msg) end
  local addons0, meta0, news0 = C_AddOns, GetAddOnMetadata, A.WhatsNew
  A.WhatsNew = { { version = "2.1.0", items = { { group = "added", subject = "A change.", text = "" } } } }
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
  -- ## the window instead of the line, unless the player turned it off
  local ui0, shown = A.UI.ShowWhatsNew, nil
  A.UI.ShowWhatsNew = function(releases) shown = releases; return true end
  A.WhatsNew = { { version = "2.3.0", items = { { group = "added", subject = "New.", text = "" } } },
    { version = "2.2.0", items = { { group = "added", subject = "Seen.", text = "" } } } }
  GetAddOnMetadata = function() return "2.3.0" end
  H.Notice()
  eq(#said, 1, "the window, no line")
  eq(shown and #shown, 1, "with the releases since the one seen")
  eq(AHLEDGER_DB.whatsNewSeen, "2.3.0", "and the version is seen")
  AHLEDGER_DB.whatsNewSeen, shown = "2.2.0", nil
  AHLEDGER_DB.settings.whatsNewPopup = false
  H.Notice()
  eq(shown, nil, "turned off: no window")
  eq(said[2], "Updated to 2.3.0. /fal new shows what changed.", "the line instead")
  A.UI.ShowWhatsNew = ui0
  C_AddOns, GetAddOnMetadata, A.WhatsNew = addons0, meta0, news0
  A.Print = print0
end
