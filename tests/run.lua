-- Offline tests: lua5.1 tests/run.lua  (run from the repo root)
local NOW = 1800000000
function time() return NOW end
date = os.date
ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"
AUCTION_REMOVED_MAIL_SUBJECT = "Auction canceled: %s"
AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
AUCTION_WON_MAIL_SUBJECT = "Auction won: %s"
RETRIEVING_DATA = "Retrieving data..."
SlashCmdList = {}
function UnitName() return "Hero" end
function GetRealmName() return "Realm" end
function UnitFactionGroup() return "Alliance" end

local inbox = {}
function GetInboxNumItems() return #inbox end
function GetInboxHeaderInfo(i) local m = inbox[i]; return nil, nil, "AH", m.subject, m.money, 0, m.daysLeft, false, m.wasRead end
function GetInboxInvoiceInfo(i) local inv = inbox[i].invoice or {}; return unpack(inv, 1, 12) end

-- The .toc is the only list of addon files: load them in its order. Only the UI files below
-- load offline here (the rest need the WoW frame mock; tests/ui_smoke.lua loads everything).
do
  local offlineUI = { ["UI/Common"] = true, ["UI/Themes"] = true, ["UI/Tooltip"] = true, ["UI/WindowFade"] = true,
    ["UI/Nameplates"] = true }
  for line in io.lines("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc") do
    local f = line:match("^Source/(.+)%.lua%s*$")
    if f and (not f:match("^UI/") or offlineUI[f]) then dofile("ForeverAuctionatorLedger/Source/" .. f .. ".lua") end
  end
end

local A = FAL
local fails, count = 0, 0
local function eq(got, want, label)
  count = count + 1
  if got ~= want then fails = fails + 1; print("FAIL " .. label .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end

-- ADDON_LOADED only fires with the folder name; it must match or the DB never initialises.
do
  local tocs = io.popen("ls ForeverAuctionatorLedger/*.toc"):read("*l")
  eq(A.name .. ".toc", tocs:match("([^/]+)$"), "addon name matches folder/toc")
end
local function fresh() AHLEDGER_DB = nil; AHLEDGER_META = nil; AHLEDGER_BAK = nil; A.DB.Init(); inbox = {}; A.Mail.Reset() end

-- Pattern building
fresh()
eq(A.Util.PatternFromGlobal("Auction canceled: %s"), "^Auction canceled%: (.+)$", "pattern")
eq(A.Util.PatternFromGlobal("a (b) %1$s.")  , "^a %(b%) (.+)%.$", "pattern positional")
local k, n, c = A.Mail.ParseSubject("Auction canceled: Light Leather (68)")
eq(k, "cancelled", "k1"); eq(n, "Light Leather", "n1"); eq(c, 68, "c1")
k, n, c = A.Mail.ParseSubject("Auction expired: Rosecap")
eq(k, "expired", "k2"); eq(n, "Rosecap", "n2"); eq(c, nil, "c2")
k, n, c = A.Mail.ParseSubject("Auction successful: Silk Cloth (17)")
eq(k, "sold", "k3"); eq(n, "Silk Cloth", "n3"); eq(c, 17, "c3")
k, n, c = A.Mail.ParseSubject("Auction expired: Foo (Bar) (2)")
eq(n, "Foo (Bar)", "n4"); eq(c, 2, "c4")
eq(A.Mail.ParseSubject("Hello friend"), nil, "non-AH")

-- Sold chat notice
local link = "|cff1eff00|Hitem:2453::::::::|h[Bruiseweed]|h|r"
eq(A.System.Parse("A buyer has been found for your auction of " .. link .. "."), "Bruiseweed", "sold notice link")
eq(A.System.Parse("A buyer has been found for your auction of Swiftthistle."), "Swiftthistle", "sold notice plain")
eq(A.System.Parse("something else"), nil, "notice nomatch")

-- Posting lifecycle
fresh()
local p = A.Posting.Add({ itemID = 2453, link = link, qty = 3, unit = 830, duration = 2, deposit = 2 })
eq(p.state, "pending", "pending")
eq(p.char, "Hero-Realm", "char"); eq(p.house, "Normal-Alliance", "house")
A.Posting.OnCreated(999)
eq(p.state, "open", "open"); eq(p.auctionID, 999, "auctionID")

-- AHL-162: a failed post never takes the next post's auction id
do
  local savedAH, clock = C_AuctionHouse, 50
  GetTime = function() return clock end
  local sw = "|cff1eff00|Hitem:2452::::::::|h[Swiftthistle]|h|r"
  local function post(id, l) return A.Posting.Add({ itemID = id, link = l, qty = 1, unit = 100, duration = 2, deposit = 2 }) end
  fresh()
  local a = post(2453, link)
  A.Posting.OnPostError() -- the server refuses a (AUCTION_HOUSE_SHOW_ERROR / AUCTION_HOUSE_POST_ERROR)
  local b = post(2452, sw)
  A.Posting.OnCreated(1001)
  eq(b.state, "open", "failed post: the next post opens"); eq(b.auctionID, 1001, "failed post: the next post keeps its auction id")
  eq(AHLEDGER_DB.postings[a.id], nil, "failed post: dropped")
  -- both error events for one failure drop one post
  clock = 60
  local c, d = post(2453, link), post(2452, sw)
  A.Posting.OnShowError("AUCTION_HOUSE_SHOW_ERROR"); A.Posting.OnPostError()
  eq(AHLEDGER_DB.postings[c.id], nil, "one failure: its post dropped"); eq(d.state, "pending", "one failure: the later post stays")
  A.Posting.OnCreated(1003)
  eq(d.auctionID, 1003, "one failure: the next auction goes to the later post")
  -- an error code only bids produce drops no post; another code does
  local savedEnum = Enum
  Enum = { AuctionHouseError = { HigherBid = 3, BidOwn = 5, DatabaseError = 1 } }
  clock = 70
  local g = post(2453, link)
  A.Posting.OnShowError("AUCTION_HOUSE_SHOW_ERROR", 3)
  clock = 71; A.Posting.OnShowError("AUCTION_HOUSE_SHOW_ERROR", 5)
  eq(AHLEDGER_DB.postings[g.id], g, "bid-only error: the post stays")
  clock = 72; A.Posting.OnShowError("AUCTION_HOUSE_SHOW_ERROR", 1)
  eq(AHLEDGER_DB.postings[g.id], nil, "post error code: the post is dropped")
  Enum = savedEnum
  -- a SHOW_ERROR 5 s after a post is about something else (a failed buy or cancel); a POST_ERROR still counts
  clock = 80
  local h = post(2453, link)
  NOW = NOW + 5; A.Posting.OnShowError("AUCTION_HOUSE_SHOW_ERROR")
  eq(AHLEDGER_DB.postings[h.id], h, "show error 5 s after a post: the post stays")
  clock = 81; A.Posting.OnPostError()
  eq(AHLEDGER_DB.postings[h.id], nil, "post error 5 s after a post: the post is dropped")
  NOW = NOW - 5
  -- the AH names the auction's item: the auction goes to a post of that item
  fresh()
  C_AuctionHouse = { GetAuctionInfoByID = function(id) return id == 1002 and { itemKey = { itemID = 2452 } } or nil end }
  local e, f = post(2453, link), post(2452, sw)
  A.Posting.OnCreated(1002)
  eq(f.auctionID, 1002, "named item: its post gets the auction"); eq(e.state, "pending", "named item: the other post waits")
  C_AuctionHouse, GetTime = savedAH, nil
end

-- Sale: Swiftthistle numbers (bid 2490, deposit 2, cut 124, count 3, money 2368), partial then full
fresh()
local sw = "|cff1eff00|Hitem:2452::::::::|h[Swiftthistle]|h|r"
local post = A.Posting.Add({ itemID = 2452, link = sw, qty = 3, unit = 830, duration = 2, deposit = 2 })
A.Posting.OnCreated(1)
A.Events.Dispatch("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of " .. sw .. ".")
AHLEDGER_DB.soldNotices[1].t = NOW - 600
inbox = { { subject = "Auction successful: Swiftthistle (3)", money = 2368, daysLeft = 30, wasRead = false,
  invoice = { "seller", "Swiftthistle", nil, 2490, 3, 2, 124, 0, 0, 0, 3, false } } }
A.Mail.Scan()
local s = AHLEDGER_DB.sales[1]
eq(#AHLEDGER_DB.sales, 1, "one sale")
eq(s.gross, 2490, "gross"); eq(s.cut, 124, "cut"); eq(s.depositBack, 2, "depositBack"); eq(s.qty, 3, "qty")
eq(s.postingId, post.id, "postingId"); eq(post.state, "sold", "post sold"); eq(post.remaining, 0, "remaining")
eq(s.t, NOW - 600, "time from notice"); eq(#AHLEDGER_DB.soldNotices, 0, "notice consumed")
eq(s.moneyMismatch, nil, "money sane")
-- Dedupe on rescan
A.Mail.Scan(); A.Mail.Scan()
eq(#AHLEDGER_DB.sales, 1, "dedupe rescan")
-- Time passes: daysLeft shrinks, still deduped
NOW = NOW + 5 * 86400; inbox[1].daysLeft = 25
A.Mail.Scan()
eq(#AHLEDGER_DB.sales, 1, "dedupe later")
NOW = 1800000000

-- Mass opener: mails are taken in a burst and leave the inbox before MAIL_INBOX_UPDATE fires
fresh()
do
  local clock = 100
  function GetTime() return clock end
  local taken = {}
  rawset(_G, "TakeInboxMoney", function(i) taken[#taken + 1] = i end)
  rawset(_G, "AutoLootMailItem", function(i) taken[#taken + 1] = i end)
  C_Mail = { TakeInboxItem = function() end }
  local wrapped = {}
  function hooksecurefunc(owner, name, fn)
    local orig = owner[name]
    owner[name] = function(...) local r = orig(...); fn(...); return r end
    wrapped[#wrapped + 1] = name
  end
  A.Mail.InstallHooks()
  eq(table.concat(A.Mail.hooked, ","), "TakeInboxMoney,C_Mail.TakeInboxItem,AutoLootMailItem", "mass opener hooks installed where they exist")
  local function sale(name, bid) return { subject = "Auction successful: " .. name .. " (1)", money = bid - 5, daysLeft = 30, wasRead = false,
    invoice = { "seller", name, "Bob", bid, 1, 0, 5, 0, 0, 0, 1, false } } end
  inbox = { sale("Mass A", 100), sale("Mass B", 200), sale("Mass C", 300) }
  -- the opener takes all three in one frame; the server empties the inbox before any update event
  TakeInboxMoney(1); AutoLootMailItem(2); TakeInboxMoney(3)
  inbox = {}
  A.Events.Dispatch("MAIL_INBOX_UPDATE")
  eq(#AHLEDGER_DB.sales, 3, "mass opener: every mail recorded")
  local gross = 0
  for _, r in ipairs(AHLEDGER_DB.sales) do gross = gross + r.gross end
  eq(gross, 600, "mass opener: amounts")
  -- the same mails appearing again (a failed take) are not recorded twice
  inbox = { sale("Mass A", 100), sale("Mass B", 200), sale("Mass C", 300) }
  clock = clock + 5
  TakeInboxMoney(1)
  A.Events.Dispatch("MAIL_INBOX_UPDATE")
  eq(#AHLEDGER_DB.sales, 3, "mass opener: recorded once")
  -- a burst is scanned once (the first take), later takes within the gap are skipped
  local scans = 0
  local realScan = A.Mail.Scan
  A.Mail.Scan = function() scans = scans + 1 end
  clock = clock + 5
  TakeInboxMoney(1); TakeInboxMoney(2); TakeInboxMoney(3)
  eq(scans, 1, "mass opener: one prescan per burst")
  clock = clock + 1
  TakeInboxMoney(1)
  eq(scans, 2, "mass opener: next burst scanned again")
  A.Mail.Scan = realScan
  rawset(_G, "TakeInboxMoney", nil); rawset(_G, "AutoLootMailItem", nil); C_Mail = nil; GetTime = nil
  hooksecurefunc = nil
  inbox = {}
end

-- Two identical sales in one scan are both recorded; unmatched has no postingId
fresh()
local inv = { "seller", "Silk Cloth", "Bob", 1000, 17, 10, 50, 0, 0, 0, 17, false }
local one = { subject = "Auction successful: Silk Cloth (17)", money = 960, daysLeft = 30, wasRead = true, invoice = inv }
inbox = { one, one }
A.Mail.Scan(); A.Mail.Scan()
eq(#AHLEDGER_DB.sales, 2, "identical x2")
eq(AHLEDGER_DB.sales[1].postingId, nil, "unmatched")
eq(AHLEDGER_DB.sales[1].buyer, "Bob", "buyer")

-- Sale with no invoice yet: not seen, retried
fresh()
inbox = { { subject = "Auction successful: Silk Cloth (17)", money = 1, daysLeft = 30, wasRead = false, invoice = {} } }
A.Mail.Scan()
eq(#AHLEDGER_DB.sales, 0, "no invoice no sale")
eq(next(AHLEDGER_DB.seenMail), nil, "not marked seen")

-- AHL-162: a mail is its character, content and send time, so identical mails sent apart each record once
do
  local function silk(daysLeft) return { subject = "Auction successful: Silk Cloth (17)", money = 960, daysLeft = daysLeft, wasRead = true, invoice = inv } end
  fresh()
  inbox = { silk(30) }
  A.Mail.Scan()
  inbox = {}; A.Mail.Scan() -- taken
  NOW = NOW + 4500 -- an identical sale 75 minutes later
  inbox = { silk(30) }
  A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 2, "identical sales 75 min apart, first taken: both recorded")
  A.Mail.Scan(); NOW = NOW + 600; inbox[1].daysLeft = 30 - 600 / 86400; A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 2, "rescans of the second: deduped")
  -- a client that refreshes daysLeft only on an inbox reload: the estimate moves with the clock
  NOW = NOW + 1800; A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 2, "stale daysLeft within a visit: deduped")
  -- a new visit reads fresh values
  A.Events.Dispatch("MAIL_CLOSED"); NOW = NOW + 86400; inbox[1].daysLeft = 30 - (86400 + 2400) / 86400
  A.Events.Dispatch("MAIL_SHOW")
  eq(#AHLEDGER_DB.sales, 2, "next visit: deduped")
  -- an alt gets an identical mail sent at the same moment
  local realName = UnitName
  UnitName = function() return "Alt" end; A.Util.ResetCharCache()
  A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 3, "an alt's identical mail: recorded")
  eq(AHLEDGER_DB.sales[3] and AHLEDGER_DB.sales[3].char, "Alt-Realm", "an alt's identical mail: on the alt")
  A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 3, "an alt's mail rescanned: deduped")
  UnitName = realName; A.Util.ResetCharCache()
  NOW = 1800000000
  -- a save from before keeps deduping its inbox: old account-wide keys move to seenMailOld and still count
  fresh()
  local oldKey = "Auction successful: Silk Cloth (17)|1000|10|50|17|" .. math.floor((NOW - 3600) / 3600 + 0.5) .. ":1"
  AHLEDGER_DB = { version = 3, seenMail = { [oldKey] = NOW - 3600 } }
  A.DB.Init()
  eq(AHLEDGER_DB.seenMail[oldKey], nil, "old key migrated out of seenMail")
  eq(AHLEDGER_DB.seenMailOld and AHLEDGER_DB.seenMailOld[oldKey], NOW - 3600, "old key kept in seenMailOld")
  inbox = { silk(30 - 3600 / 86400) }
  A.Mail.Scan(); A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 0, "old-format key still dedupes")
  eq(AHLEDGER_DB.seenMailOld, nil, "old key replaced by the new form")
  inbox = { silk(30 - 3600 / 86400), silk(30 - 3600 / 86400) }
  A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 1, "a second identical mail next to the migrated one: recorded")
  -- old keys age out after the mail lifetime
  fresh()
  AHLEDGER_DB = { version = 3, seenMail = { ["prov|Auction successful: X|1:1"] = NOW - 40 * 86400 } }
  A.DB.Init(); A.Mail.Scan()
  eq(AHLEDGER_DB.seenMailOld, nil, "expired old keys pruned")
end

-- AHL-162: a revisit 5-30 min later whose first scans get the cached inbox (old daysLeft) records nothing
do
  local mail = { subject = "Auction successful: Silk Cloth (17)", money = 960, daysLeft = 30, wasRead = true, invoice = inv }
  fresh()
  inbox = { mail }
  A.Events.Dispatch("MAIL_SHOW")
  eq(#AHLEDGER_DB.sales, 1, "revisit: the first visit records")
  A.Events.Dispatch("MAIL_CLOSED")
  NOW = NOW + 1200 -- the inbox is not loaded at MAIL_SHOW, then arrives with daysLeft from the first visit
  inbox = {}; A.Events.Dispatch("MAIL_SHOW")
  inbox = { mail }; A.Events.Dispatch("MAIL_INBOX_UPDATE")
  eq(#AHLEDGER_DB.sales, 1, "revisit 20 min later, stale daysLeft: nothing recorded")
  A.Events.Dispatch("MAIL_CLOSED")
  NOW = NOW + 600; A.Events.Dispatch("MAIL_SHOW")
  eq(#AHLEDGER_DB.sales, 1, "revisit 30 min later, stale daysLeft at MAIL_SHOW: nothing recorded")
  mail.daysLeft = 30 - 1800 / 86400; A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 1, "revisit, fresh daysLeft: nothing recorded")
  -- an identical sale sent after that visit arrives while the first is still listed: its own row and send time
  A.Events.Dispatch("MAIL_CLOSED"); NOW = NOW + 2700
  mail.daysLeft = 30 - 4500 / 86400
  local newer = { subject = mail.subject, money = 960, daysLeft = 30 - 2500 / 86400, wasRead = true, invoice = inv }
  inbox = { newer, mail }; A.Events.Dispatch("MAIL_SHOW")
  eq(#AHLEDGER_DB.sales, 2, "identical sale while the first is listed: recorded")
  eq(AHLEDGER_DB.sales[2] and AHLEDGER_DB.sales[2].t, NOW - 2500, "identical sale while the first is listed: at its own send time")
  A.Events.Dispatch("MAIL_CLOSED")
  NOW = 1800000000
end

-- Money mismatch flagged
fresh()
inbox = { { subject = "Auction successful: Silk Cloth (17)", money = 5, daysLeft = 30, wasRead = false, invoice = inv } }
A.Mail.Scan()
eq(AHLEDGER_DB.sales[1].moneyMismatch, 5, "mismatch flagged")

-- Failures: cancelled / expired match open posting, partial deposit loss
fresh()
local ll = "|cffffffff|Hitem:2318::::::::|h[Light Leather]|h|r"
local lp = A.Posting.Add({ itemID = 2318, link = ll, qty = 68, unit = 10, duration = 1, deposit = 34 })
A.Posting.OnCreated(5)
local other = A.Posting.Add({ itemID = 2318, link = ll, qty = 10, unit = 10, duration = 1, deposit = 5 })
A.Posting.OnCreated(6)
inbox = { { subject = "Auction canceled: Light Leather (68)", money = 0, daysLeft = 30, invoice = {} } }
A.Mail.Scan()
local f = AHLEDGER_DB.failures[1]
eq(f.kind, "cancelled", "kind"); eq(f.qty, 68, "fqty"); eq(f.depositLost, 34, "lost full")
eq(f.postingId, lp.id, "oldest matched"); eq(lp.state, "cancelled", "post cancelled")
inbox[2] = { subject = "Auction expired: Light Leather (4)", money = 0, daysLeft = 30, invoice = {} }
A.Mail.Scan()
f = AHLEDGER_DB.failures[2]
eq(f.kind, "expired", "kind2"); eq(f.postingId, other.id, "match other"); eq(f.depositLost, 2, "lost partial (5*4/10)")
eq(other.state, "open", "still open"); eq(other.remaining, 6, "remaining 6")
-- qty bigger than any one posting -> spills over the open postings, oldest first
inbox[3] = { subject = "Auction expired: Light Leather (50)", money = 0, daysLeft = 30, invoice = {} }
A.Mail.Scan()
f = AHLEDGER_DB.failures[3]
eq(f.postingId, other.id, "spill first posting"); eq(f.depositLost, 3, "spill deposit share (6*5/10)")
eq(other.state, "expired", "spilled posting closed"); eq(other.remaining, 0, "spilled remaining 0")
eq(#AHLEDGER_DB.failures, 3, "3 failures")

-- Other character's posting is not matched
fresh()
A.Posting.Add({ itemID = 1, link = "[x]|h[Rosecap]|h", qty = 1, unit = 1, duration = 1, deposit = 1 })
A.Posting.OnCreated(1)
AHLEDGER_DB.postings[1].char = "Other-Realm"
inbox = { { subject = "Auction expired: Rosecap", money = 0, daysLeft = 30, invoice = {} } }
A.Mail.Scan()
eq(AHLEDGER_DB.failures[1].postingId, nil, "other char unmatched")

-- FAL-380: a player can type an AH subject, but can't send mail that cannot be answered (canReply false, the AH's
-- own). A player's "expired" or "sold" mail records nothing; the same mail from the AH does.
do
  local header, canReply = GetInboxHeaderInfo, true
  GetInboxHeaderInfo = function(i)
    local m = inbox[i]
    return nil, nil, "Griefer", m.subject, m.money, 0, m.daysLeft, false, m.wasRead, false, true, canReply, false
  end
  fresh()
  A.Posting.Add({ itemID = 1, link = "[x]|h[Rosecap]|h", qty = 1, unit = 1, duration = 1, deposit = 1 })
  A.Posting.OnCreated(1)
  inbox = { { subject = "Auction expired: Rosecap", money = 0, daysLeft = 30, invoice = {} },
            { subject = "Auction successful: Rosecap", money = 900, daysLeft = 30, invoice = {} } }
  A.Mail.Scan()
  inbox = {}
  A.Mail.Scan() -- the "sold" mail left unread: an AH one would now be recorded from its subject
  eq(#AHLEDGER_DB.failures, 0, "a player's mail with an expired subject records no expiry")
  eq(#AHLEDGER_DB.sales, 0, "a player's mail with a sold subject records no sale")
  canReply = false
  inbox = { { subject = "Auction expired: Rosecap", money = 0, daysLeft = 30, invoice = {} } }
  A.Mail.Scan()
  eq(#AHLEDGER_DB.failures, 1, "the AH's expired mail records the expiry")
  GetInboxHeaderInfo = header
end

-- Purchase
fresh()
inbox = { { subject = "Auction won: Silk Cloth (5)", money = 0, daysLeft = 30,
  invoice = { "buyer", "Silk Cloth", "Seller", 500, 5, 0, 0, 0, 0, 0, 5, false } } }
A.Mail.Scan()
eq(#AHLEDGER_DB.purchases, 1, "purchase"); eq(AHLEDGER_DB.purchases[1].price, 500, "price"); eq(AHLEDGER_DB.purchases[1].qty, 5, "pqty")
A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
eq(#AHLEDGER_DB.pendingPurchase, 1, "pendingPurchase")

-- Purchase item ids: ITEM_PURCHASED arg, commodity confirm hook, cached-name fallback
do
  local names = { [101] = "Auction Sword", [202] = "Peacebloom", [303] = "Bag Item" }
  C_Item = { GetItemNameByID = function(id) return names[id] end,
    GetItemInfoInstant = function(n) if n == "Bag Item" then return 303 end end }
  local function invoice(name) return { subject = "Auction won: " .. name .. " (1)", money = 0, daysLeft = 30,
    invoice = { "buyer", name, "Seller", 500, 1, 0, 0, 0, 0, 0, 1, false } } end
  fresh()
  A.Events.Dispatch("ITEM_PURCHASED", 101)
  inbox = { invoice("Auction Sword") }; A.Mail.Scan()
  eq(AHLEDGER_DB.purchases[1].itemID, 101, "ITEM_PURCHASED id reaches the mail purchase")
  -- commodity path through the confirm hook
  fresh()
  C_AuctionHouse = { ConfirmCommoditiesPurchase = function() end }
  local hook
  local oldHook = hooksecurefunc
  function hooksecurefunc(owner, name, fn) if name == "ConfirmCommoditiesPurchase" then hook = fn end end
  A.Purchase.InstallHooks()
  hooksecurefunc = oldHook
  eq(type(hook), "function", "confirm hook installed")
  hook(202, 20)
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  eq(AHLEDGER_DB.pendingPurchase[1].itemID, 202, "commodity id stored on the pending purchase")
  inbox = { invoice("Peacebloom") }; A.Mail.Scan()
  eq(AHLEDGER_DB.purchases[1].itemID, 202, "commodity id reaches the mail purchase")
  -- a pending purchase of another item does not match
  fresh()
  A.Events.Dispatch("ITEM_PURCHASED", 101)
  inbox = { invoice("Peacebloom") }; A.Mail.Scan()
  eq(AHLEDGER_DB.purchases[1].itemID, nil, "no id when nothing matches by name")
  -- name-only fallback from the client cache
  fresh()
  inbox = { invoice("Bag Item") }; A.Mail.Scan()
  eq(AHLEDGER_DB.purchases[1].itemID, 303, "GetItemInfoInstant fallback")
  C_Item, C_AuctionHouse = nil, nil
end

-- Query: totals, filters, sorting
fresh()
local Q = A.Query
local D = 86400
local function rec(list, r) r.id = AHLEDGER_DB.nextId; AHLEDGER_DB.nextId = r.id + 1; table.insert(AHLEDGER_DB[list], r) end
-- the "today" records sit after local midnight in any time zone (NOW is local midnight in UTC-8)
local recent = math.max(NOW - 200, Q.RangeStart("today", NOW))
rec("sales", { itemName = "Swiftthistle", qty = 3, gross = 2490, cut = 124, depositBack = 2, char = "Hero-Realm", t = recent + 100 })
rec("sales", { itemName = "Silk Cloth", qty = 17, gross = 1000, cut = 50, depositBack = 0, char = "Other-Realm", t = NOW - 3 * D })
rec("sales", { itemName = "Old", qty = 1, gross = 500, cut = 25, depositBack = 1, char = "Hero-Realm", t = NOW - 40 * D })
rec("failures", { itemName = "Rosecap", qty = 2, kind = "expired", depositLost = 6, char = "Hero-Realm", t = recent })
rec("failures", { itemName = "Light Leather", qty = 8, kind = "cancelled", char = "Hero-Realm", t = NOW - 5 * D })
rec("purchases", { itemName = "Silk Cloth", qty = 5, price = 500, unit = 100, seller = "Bob", char = "Hero-Realm", t = NOW - 300 })
local T = Q.Totals(AHLEDGER_DB, "all", nil, NOW)
eq(T.gross, 3990, "q gross"); eq(T.cut, 199, "q cut"); eq(T.netSales, 3791, "q netSales")
eq(T.depositBack, 3, "q depBack"); eq(T.depositLost, 6, "q depLost"); eq(T.spent, 500, "q spent")
eq(T.netCash, 3791 - 6 - 500, "q netCash")
eq(T.soldQty, 21, "q soldQty"); eq(T.expiredQty, 2, "q expiredQty"); eq(T.cancelledQty, 8, "q cancelledQty")
eq(T.saleRate, 21 / 23, "q saleRate: sold / (sold + expired), a cancel is no failure")
T = Q.Totals(AHLEDGER_DB, "today", nil, NOW)
eq(T.gross, 2490, "q today gross"); eq(T.depositLost, 6, "q today lost"); eq(T.cancelledQty, 0, "q today cancelled")
T = Q.Totals(AHLEDGER_DB, "7d", nil, NOW)
eq(T.gross, 3490, "q 7d gross"); eq(T.cancelledQty, 8, "q 7d cancelled")
T = Q.Totals(AHLEDGER_DB, "30d", "Other-Realm", NOW)
eq(T.gross, 1000, "q char gross"); eq(T.spent, 0, "q char spent"); eq(T.soldQty, 17, "q char soldQty")
T = Q.Totals(AHLEDGER_DB, "today", "Other-Realm", NOW)
eq(T.saleRate, nil, "q empty saleRate"); eq(T.netCash, 0, "q empty netCash")
local chars = Q.Chars(AHLEDGER_DB)
eq(#chars, 2, "q chars"); eq(chars[1], "Hero-Realm", "q chars sorted")
local ev = Q.Activity(AHLEDGER_DB, "30d", nil, NOW)
eq(#ev, 5, "q events filtered"); eq(ev[1].itemName, "Swiftthistle", "q events newest first"); eq(ev[1].kind, "sold", "q kind")
eq(ev[1].unit, 830, "q unit"); eq(ev[1].amount, 2368, "q sold amount = in - cut"); eq(ev[1].inn, 2492, "q sold in")
local all = Q.Activity(AHLEDGER_DB, "all", nil, NOW)
eq(#all, 6, "q events all")
Q.Sort(all, "amount", true)
eq(all[1].kind, "bought", "q sort amount asc"); eq(all[1].amount, -500, "q purchase signed out"); eq(all[6].amount, nil, "q nil amount last")
Q.Sort(all, "itemName", true)
eq(all[1].itemName, "Light Leather", "q sort name")
local fail = Q.FilterKinds(Q.Activity(AHLEDGER_DB, "all", nil, NOW), { expired = true })
eq(#fail, 1, "q kind filter"); eq(fail[1].depositLost, 6, "q fail deposit lost"); eq(fail[1].amount, nil, "q fail no amount")
eq(#Q.FilterKinds(all, nil), 6, "q kind filter nil keeps all")
eq(#Q.Activity(AHLEDGER_DB, "all", "Hero-Realm", NOW), 5, "q events char")
local buy = Q.FilterKinds(Q.Activity(AHLEDGER_DB, "all", "Hero-Realm", NOW), { bought = true })
eq(#buy, 1, "q purchases"); eq(buy[1].out, 500, "q purchase out"); eq(buy[1].seller, "Bob", "q seller")
eq(A.Util.SignedMoney(-150), "-" .. A.Util.Money(150), "signed money")
-- Cash flow: In = gross + deposits refunded; Out = cut + deposits paid + purchases.
-- Deposits lost (expired/cancelled) are informational and never added to Out.
local function post(id, name, dep, state, t, char, house)
  AHLEDGER_DB.postings[id] = { id = id, itemName = name, qty = 1, unit = 10, deposit = dep, state = state,
    t = t, char = char or "Hero-Realm", house = house or "Realm-Alliance" }
  A.Data.Changed() -- direct DB edits tell the query caches, as the recorders do
end
post(101, "Swiftthistle", 2, "sold", NOW - 200)
post(102, "Rosecap", 10, "expired", NOW - 300)
post(103, "Old", 3, "sold", NOW - 41 * D)
post(104, "Never", 99, "pending", NOW - 10)
post(105, "Silk Cloth", 4, "open", NOW - 2 * D, "Other-Realm", "Realm-Horde")
T = Q.Totals(AHLEDGER_DB, "all", nil, NOW)
eq(T.depositPaid, 19, "flow depositPaid (pending excluded)")
eq(T.inflow, 3990 + 3, "flow in"); eq(T.outflow, 199 + 19 + 500, "flow out")
eq(T.net, T.inflow - T.outflow, "flow net")
eq(T.net, (3990 - 199) + 3 - 19 - 500, "flow net = real cash")
eq(T.depositLostExpired, 6, "lost expired"); eq(T.depositLostCancelled, 0, "lost cancelled")
eq(T.outflow, T.cut + T.depositPaid + T.spent, "lost deposits not double counted")
do -- events add up to the totals; every grouping does too
  local sum = 0
  local events = Q.Activity(AHLEDGER_DB, "all", nil, NOW)
  for _, e in ipairs(events) do sum = sum + (e.amount or 0) end
  eq(sum, T.net, "event amounts add up to net")
  for _, mode in ipairs({ "type", "char", "day", "month" }) do
    local bi, bo, bn = 0, 0, 0
    for _, r in ipairs(Q.GroupEvents(events, mode)) do bi = bi + r.inn; bo = bo + r.out; bn = bn + r.net end
    eq(bi, T.inflow, "group in " .. mode); eq(bo, T.outflow, "group out " .. mode); eq(bn, T.net, "group net " .. mode)
  end
  local bt = Q.GroupEvents(events, "type")
  local order = {}
  for _, r in ipairs(bt) do order[#order + 1] = r.key .. "=" .. r.count end
  eq(table.concat(order, ","), "sold=3,bought=1,posted=4,expired=1,cancelled=1", "group by type order and counts")
  local bc = Q.GroupEvents(events, "char")
  eq(#bc, 2, "by char rows"); eq(bc[1].name, "Hero-Realm", "by char sorted")
  local bd = Q.GroupEvents(events, "day")
  eq(bd[1].name, date("%Y-%m-%d", recent + 100), "by day newest first"); eq(bd[1].name > bd[#bd].name, true, "by day order")
  eq(Q.GroupEvents(events, "month")[1].name, date("%Y-%m", recent + 100), "by month key")
  local csv = Q.ActivityCSV({ events[1] })
  eq(csv:find("^Time,Type,Item,Quantity,Unit price,Amount,Character\n"), 1, "activity csv header")
  eq(csv:find(",Sold,Swiftthistle,3,830,2368,Hero%-Realm$") ~= nil, true, "activity csv row")
  eq(Q.GroupCSV(bt):find("^Group,Events,In,Out,Net\nSold,3,"), 1, "group csv")
end
-- search, realm, postings
eq(#Q.Activity(AHLEDGER_DB, "all", nil, NOW, { search = "silk" }), 3, "search events")
eq(#Q.Activity(AHLEDGER_DB, "all", nil, NOW, { search = "zzz" }), 0, "search none")
T = Q.Totals(AHLEDGER_DB, "all", nil, NOW, { search = "swift" })
eq(T.gross, 2490, "search totals gross"); eq(T.depositPaid, 2, "search totals deposit")
eq(Q.RealmOf("Normal-Alliance"), "Normal", "realm of house"); eq(Q.RealmOf("RPPvP-Horde"), "RPPvP", "realm of house rp-pvp")
eq(Q.RealmOf(nil), nil, "realm of no house")
do -- realm scope: records on another realm drop out with their characters; records without a house stay
  local rdb = { sales = {
    { id = 1, t = NOW - 60, itemName = "A", qty = 1, gross = 100, cut = 5, depositBack = 0, char = "Ann-Normal", house = "Normal-Alliance" },
    { id = 2, t = NOW - 60, itemName = "B", qty = 1, gross = 200, cut = 10, depositBack = 0, char = "Bo-Normal", house = "Normal-Horde" },
    { id = 3, t = NOW - 60, itemName = "C", qty = 1, gross = 400, cut = 20, depositBack = 0, char = "Cy-PvP", house = "PvP-Horde" },
    { id = 4, t = NOW - 60, itemName = "D", qty = 1, gross = 800, cut = 40, depositBack = 0, char = "Di-Normal" },
  }, purchases = {}, failures = {}, postings = {} }
  eq(Q.Totals(rdb, "all", nil, NOW, { realm = "Normal" }).gross, 1100, "realm filter: both factions and houseless records")
  eq(Q.Totals(rdb, "all", nil, NOW, { realm = "PvP" }).gross, 1200, "realm filter: the other realm's records")
  eq(#Q.Activity(rdb, "all", nil, NOW, { realm = "Normal" }), 3, "realm filter events")
  eq(table.concat(Q.Chars(rdb, "Normal"), ","), "Ann-Normal,Bo-Normal,Di-Normal", "chars on the realm")
  eq(table.concat(Q.Chars(rdb, "PvP"), ","), "Cy-PvP,Di-Normal", "chars on another realm (houseless records stay)")
end
local posted = Q.FilterKinds(Q.Activity(AHLEDGER_DB, "all", nil, NOW), { posted = true })
eq(#posted, 4, "posting events (pending left out)"); eq(posted[1].itemName, "Swiftthistle", "posting newest first")
eq(posted[1].out, 2, "posting deposit"); eq(posted[1].amount, -2, "posting amount")
eq(#Q.Activity(AHLEDGER_DB, "7d", "Other-Realm", NOW), 2, "events char/range")
eq(Q.Chars(AHLEDGER_DB)[1], "Hero-Realm", "chars still sorted")
eq(Q.RangeStart("1d", NOW), NOW - D, "1d covers the last 24 hours")
eq(Q.RangeStart("90d", NOW), NOW - 90 * D, "90d")
-- items
local items = Q.Items(AHLEDGER_DB, "all", nil, NOW, nil, "itemName", true)
local byName = {}
for _, it in ipairs(items) do byName[it.itemName] = it end
eq(byName["Swiftthistle"].avgPrice, 830, "item avg"); eq(byName["Swiftthistle"].net, 2366, "item net")
eq(byName["Swiftthistle"].saleRate, 1, "item rate 100%")
eq(byName["Rosecap"].saleRate, 0, "item rate 0"); eq(byName["Rosecap"].depositLost, 6, "item dep lost")
eq(byName["Rosecap"].net, -6, "item net loss"); eq(byName["Rosecap"].avgPrice, nil, "item no sales")
eq(byName["Silk Cloth"].soldQty, 17, "item sold"); eq(byName["Silk Cloth"].boughtQty, 5, "item bought")
eq(byName["Silk Cloth"].avgBuy, 100, "item avg buy"); eq(items[1].itemName, "Light Leather", "item sort name asc")
eq(Q.Items(AHLEDGER_DB, "all", nil, NOW, nil, "net", false)[1].itemName, "Swiftthistle", "item sort net")
-- csv + formatting helpers
eq(Q.CSV({ "a", "b" }, { { 1, 'x,"y"' }, { nil, "z" } }), 'a,b\n1,"x,""y"""\n,z', "csv")
do -- FAL-253: a list past Lua 5.1's unpack limit (~8000 values) still exports, one line per row
  local many = {}
  for i = 1, 12000 do many[i] = { i, "r" .. i } end
  local big = Q.CSV({ "n", "r" }, many)
  local _, lines = big:gsub("\n", "")
  eq(lines, 12000, "csv 12000 rows: header + 12000 lines"); eq(big:sub(-12), "12000,r12000", "csv last row")
end
eq(A.Util.Elapsed(5), "5 Sec", "elapsed sec"); eq(A.Util.Elapsed(22 * 60 + 26), "22 Min 26 Sec", "elapsed min")
eq(A.Util.Elapsed(3 * 3600 + 5 * 60 + 9), "3 Hr 5 Min", "elapsed hr"); eq(A.Util.Elapsed(2 * D + 3), "2 Days", "elapsed days")
eq(A.Util.Elapsed(D), "1 Day", "elapsed day")
eq(A.Util.Coins(0), "", "coins zero hidden"); eq(A.Util.Coins(1037):find("^10|T.-Silver"), 1, "coins silver first")
eq(A.Util.Coins(1037):find("Gold"), nil, "coins no gold"); eq(A.Util.Coins(0, true):find("^0|T"), 1, "coins showZero")
eq(A.Util.Colored(100, "green"):find("^|cff20ff20"), 1, "colored"); eq(A.Util.Colored(0, "red"), "", "colored zero")
-- Data hub fires on recorded sales
local fired = 0
A.Data.Subscribe(function() fired = fired + 1 end)
A.Match.RecordSale({ itemName = "X", qty = 1, gross = 10, cut = 1, depositBack = 0, t = NOW })
A.Purchase.Record({ itemName = "X", qty = 1, price = 10, t = NOW })
A.Match.RecordFailure("expired", { itemName = "X", qty = 1, t = NOW })
eq(fired, 3, "Data.Changed fired")

-- Stale pending dropped; slash does not error
fresh()
local sp = A.Posting.Add({ itemID = 1, link = "|h[A]|h", qty = 1, unit = 1, duration = 1, deposit = 1 })
NOW = NOW + 500
A.Posting.OnCreated(1)
eq(AHLEDGER_DB.postings[sp.id], nil, "stale dropped")
NOW = 1800000000
print = print
A.SlashHandler("dump 5"); A.SlashHandler("stats"); A.SlashHandler("reset")
eq(AHLEDGER_DB.nextId > 1, true, "reset needs confirm")
A.SlashHandler("reset confirm")
eq(AHLEDGER_DB.nextId, 1, "reset done")

-- Journalator import (made-up, already-decoded data)
local function src(char) return { character = char or "Hero", realm = "Realm", faction = "Alliance" } end
local function fixture()
  return { { id = "Logs-1", logs = {
    Posting = {
      { itemName = "Tin Ore", buyout = 100, count = 10, deposit = 20, time = NOW - 9000, source = src(),
        itemLink = "|cffffffff|Hitem:2771::::::::|h[Tin Ore]|h|r" },
      { itemName = "Copper Ore", buyout = 50, count = 5, deposit = 10, time = NOW - 8000, source = src() },
      { itemName = "Rune Sword", buyout = 900, bid = 800, count = 1, deposit = 7, time = NOW - 7000, source = src() },
      { itemName = "Linen Cloth", buyout = 30, count = 4, deposit = 8, time = NOW - 6000, source = src("Alt") },
    },
    Invoices = {
      { invoiceType = "seller", itemName = "Tin Ore", count = 10, value = 1000, deposit = 20, consignment = 50,
        time = NOW - 5000, source = src(), playerName = "Buyer" },
      { invoiceType = "buyer", itemName = "Silk Cloth", count = 4, value = 400, deposit = 0, consignment = 0,
        time = NOW - 4000, source = src(), playerName = "Seller" },
    },
    Failures = {
      { failedType = "expired", itemName = "Copper Ore", count = 5, time = NOW - 3000, source = src() },
      { failedType = "cancelled", itemName = "Rune Sword", count = 1, time = NOW - 2900, source = src() },
      { failedType = "expired", itemName = "Mystery", count = 2, time = NOW - 2800, source = src() },
    },
  } } }
end

fresh()
local J = A.JImport
local plan = J.Map(fixture())
eq(plan.stats.sales, 1, "j sales"); eq(plan.stats.purchases, 1, "j purchases")
eq(plan.stats.postings, 4, "j postings"); eq(plan.stats.failures, 3, "j failures")
J.Import(fixture())
local db = AHLEDGER_DB
eq(#db.sales, 1, "j db sales"); eq(#db.purchases, 1, "j db purchases"); eq(#db.failures, 3, "j db failures")
local sale = db.sales[1]
eq(sale.gross, 1000, "j gross"); eq(sale.cut, 50, "j cut"); eq(sale.depositBack, 20, "j depositBack")
eq(sale.buyer, "Buyer", "j buyer"); eq(sale.char, "Hero-Realm", "j char"); eq(sale.house, "Realm-Alliance", "j house")
eq(sale.src, "journalator", "j src"); eq(sale.t, NOW - 5000, "j t"); eq(sale.qty, 10, "j qty")
eq(sale.link ~= nil, true, "j link from posting"); eq(sale.itemID, 2771, "j itemID")
eq(db.purchases[1].price, 400, "j price"); eq(db.purchases[1].unit, 100, "j unit"); eq(db.purchases[1].seller, "Seller", "j seller")
local byName = {}
for _, f in ipairs(db.failures) do byName[f.itemName] = f end
eq(byName["Copper Ore"].kind, "expired", "j expired"); eq(byName["Copper Ore"].depositLost, 10, "j depositLost derived")
eq(byName["Rune Sword"].kind, "cancelled", "j cancelled"); eq(byName["Rune Sword"].depositLost, 7, "j cancel depositLost")
eq(byName["Mystery"].depositLost, nil, "j depositLost unknown")
local states, units, np = {}, {}, 0
for _, p in pairs(db.postings) do
  np = np + 1; states[p.itemName] = p.state; units[p.itemName] = p.unit
  eq(p.remaining, 0, "j posting remaining"); eq(p.src, "journalator", "j posting src")
end
eq(np, 4, "j posting count")
eq(states["Tin Ore"], "sold", "j state sold"); eq(states["Copper Ore"], "expired", "j state expired")
eq(states["Rune Sword"], "cancelled", "j state cancelled"); eq(states["Linen Cloth"], "imported", "j state imported")
eq(units["Tin Ore"], 100, "j commodity unit"); eq(units["Rune Sword"], 900, "j item unit")
local jItem = J.Map({ { id = "Logs-2", logs = { Posting = {
  { itemName = "Bronze Mace", buyout = 500, bid = 400, count = 3, deposit = 9, time = NOW - 6500, source = src() },
} } } })
eq(jItem.postings[1] and jItem.postings[1].unit, 500, "j item post of 3 keeps the unit buyout")
eq(sale.postingId ~= nil and db.postings[sale.postingId].itemName == "Tin Ore", true, "j sale postingId")
-- Imported postings never open: no future mail can match them
eq(A.Match.FindOpen("Tin Ore", "Hero-Realm", 1), nil, "j FindOpen tin")
eq(A.Match.FindOpen("Linen Cloth", "Alt-Realm", 1), nil, "j FindOpen linen")
eq(A.Match.FindOpen("Copper Ore", "Hero-Realm", 1), nil, "j FindOpen copper")
A.Match.RecordSale({ itemName = "Linen Cloth", qty = 4, gross = 10, cut = 1, depositBack = 0, t = NOW, char = "Alt-Realm" })
eq(db.sales[#db.sales].postingId, nil, "j future sale not matched to imported posting")
-- Totals include imported records
local JT = A.Query.Totals(db, "all", nil, NOW)
eq(JT.gross, 1010, "j totals gross"); eq(JT.depositPaid, 45, "j totals deposits")
-- Run twice: nothing new
local before = { #db.sales, #db.purchases, #db.failures, np }
local plan2 = J.Map(fixture())
eq(plan2.stats.dup, 9, "j rerun dup"); eq(plan2.stats.sales + plan2.stats.purchases + plan2.stats.postings + plan2.stats.failures, 0, "j rerun none")
J.Import(fixture())
local np2 = 0; for _ in pairs(db.postings) do np2 = np2 + 1 end
eq(#db.sales, before[1], "j rerun sales"); eq(#db.purchases, before[2], "j rerun purchases")
eq(#db.failures, before[3], "j rerun failures"); eq(np2, before[4], "j rerun postings")

-- Skip records our own recorder already logged
fresh()
A.Match.RecordSale({ itemName = "Tin Ore", qty = 10, gross = 1000, cut = 50, depositBack = 20, t = NOW - 5000 + 1800 })
A.Purchase.Record({ itemName = "Silk Cloth", qty = 4, price = 400, t = NOW - 4000 - 100 })
A.Match.RecordFailure("expired", { itemName = "Copper Ore", qty = 5, t = NOW - 3000 })
local native = A.Posting.Add({ itemID = 2771, link = "|h[Tin Ore]|h", qty = 10, unit = 100, duration = 2, deposit = 20 })
native.t = NOW - 9000 + 30; native.state = "open"
local pn = J.Map(fixture())
eq(pn.stats.native, 4, "j native skipped"); eq(pn.stats.sales, 0, "j native sale"); eq(pn.stats.purchases, 0, "j native buy")
eq(pn.stats.failures, 2, "j native failure"); eq(pn.stats.postings, 3, "j native posting")
-- Journalator logs the time the mail was closed, we log its send time: a mail opened 12 hours (or 20 days)
-- late is still ours. A native record 3 hours after Journalator's is another sale.
fresh()
A.Match.RecordSale({ itemName = "Tin Ore", qty = 10, gross = 1000, cut = 50, depositBack = 20, t = NOW - 5000 - 12 * 3600 })
A.Match.RecordFailure("expired", { itemName = "Copper Ore", qty = 5, t = NOW - 3000 - 20 * 86400 })
local late = J.Map(fixture()).stats
eq(late.sales, 0, "j mail opened 12 h late: native sale kept, not imported")
eq(late.failures, 2, "j mail opened 20 days late: native expiry kept, not imported")
fresh()
A.Match.RecordSale({ itemName = "Tin Ore", qty = 10, gross = 1000, cut = 50, depositBack = 20, t = NOW - 5000 + 3 * 3600 })
eq(J.Map(fixture()).stats.sales, 1, "j native 3 h after Journalator: imported")
-- each native absorbs one imported record only
fresh()
local two = fixture()
table.insert(two[1].logs.Invoices, { invoiceType = "seller", itemName = "Tin Ore", count = 10, value = 1000,
  deposit = 20, consignment = 50, time = NOW - 4900, source = src(), playerName = "Buyer" })
A.Match.RecordSale({ itemName = "Tin Ore", qty = 10, gross = 1000, cut = 50, depositBack = 20, t = NOW - 5000 })
eq(J.Map(two).stats.sales, 1, "j native absorbs one only")
-- identical entries in one store stay distinct
fresh()
local twin = fixture()
table.insert(twin[1].logs.Invoices, twin[1].logs.Invoices[1])
eq(J.Map(twin).stats.sales, 2, "j identical entries kept")
-- bad entries counted, not fatal
fresh()
local bad = { { id = "x", logs = { Invoices = { { invoiceType = "weird", itemName = "A", time = NOW, source = src() }, {} },
  Failures = { { failedType = "expired", itemName = "A", count = 1, time = NOW } } } } }
eq(J.Map(bad).stats.invalid, 3, "j invalid entries")
-- Undo of the last import (Journalator)
fresh()
A.Match.RecordSale({ itemName = "Native", qty = 1, gross = 5, cut = 0, depositBack = 0, t = NOW - 100 })
J.Import(fixture())
eq(#AHLEDGER_DB.sales, 2, "undo setup sales"); eq(#AHLEDGER_DB.imports, 1, "import logged"); eq(AHLEDGER_DB.imports[1].n, 9, "import log count")
eq(A.ImportLog.Describe(A.ImportLog.Last(AHLEDGER_DB)):find("Journalator, 9 records", 1, true) ~= nil, true, "import log text")
do
  local keys = 0; for _ in pairs(AHLEDGER_DB.importedKeys) do keys = keys + 1 end
  eq(keys, 9, "import keys stored")
  local c = A.ImportLog.Undo(AHLEDGER_DB)
  eq(c.sales, 1, "undo removed sales"); eq(c.purchases, 1, "undo removed purchases"); eq(c.failures, 3, "undo removed failures"); eq(c.postings, 4, "undo removed postings")
  eq(#AHLEDGER_DB.sales, 1, "undo keeps native records"); eq(AHLEDGER_DB.sales[1].itemName, "Native", "undo kept the native sale")
  keys = 0; for _ in pairs(AHLEDGER_DB.importedKeys) do keys = keys + 1 end
  eq(keys, 0, "undo forgets keys"); eq(#AHLEDGER_DB.imports, 0, "undo pops the log"); eq(A.ImportLog.Undo(AHLEDGER_DB), nil, "undo with nothing")
  J.Import(fixture()); eq(#AHLEDGER_DB.sales, 2, "re-import after undo")
  -- archived imported records are undone too
  A.Archive.Run(AHLEDGER_DB, 1, NOW + 400 * 86400)
  eq(#AHLEDGER_DB.sales, 0, "archived for the test")
  A.ImportLog.Undo(AHLEDGER_DB)
  local left = 0
  for _, m in pairs(AHLEDGER_DB.archive) do left = left + #m.sales + #m.purchases + #m.failures end
  eq(left, 1, "undo reaches the archive (only the native sale stays)")
end

-- AHL-162: import ids never repeat, so "Undo last import" after a restore removes only the last import
do
  fresh()
  local function plan(name)
    return { other = { { kind = "quest", amount = 100, source = name, t = NOW - 100, char = "Hero-Realm",
      house = "Realm-Alliance", src = "journalator", key = name } } }
  end
  J.Apply(plan("first"), function() end)
  A.DB.Safety("test"); A.DB.Restore("safety") -- a copy taken after the first import
  J.Apply(plan("second"), function() end)
  eq(AHLEDGER_BAK.safety.reason, "before import", "an addon import takes a safety copy first")
  eq(#AHLEDGER_BAK.safety.data.other, 1, "the safety copy holds the records from before the import")
  local res = A.ImportLog.Undo(AHLEDGER_DB)
  eq(res and res.other, 1, "undo after restore: removes only the last import")
  eq(#AHLEDGER_DB.other, 1, "undo after restore: the earlier import stays")
  eq(AHLEDGER_DB.other[1] and AHLEDGER_DB.other[1].source, "first", "undo after restore: the earlier record")
  res = A.ImportLog.Undo(AHLEDGER_DB)
  eq(res and res.other, 1, "the restored log still undoes the earlier import")
end

-- AHL-179: running a stopped import again keeps the first safety copy, taken before any record was added
do
  fresh()
  AHLEDGER_DB.sales[1] = { id = A.DB.NextId(), t = NOW - 5000, itemID = 1, itemName = "Native", qty = 1, gross = 10, cut = 1, char = "Hero-Realm" }
  local function rec(n, key)
    return { kind = "quest", amount = 100, source = "q" .. n, t = NOW - 100 - n, char = "Hero-Realm",
      house = "Realm-Alliance", src = "journalator", key = key }
  end
  local plan = { other = { rec(1, "k1"), rec(2, "k2"), rec(3, nil), rec(4, "k4") } } -- the third has no key and fails
  local finished
  J.Apply(plan, function(ok) finished = ok end)
  eq(finished, false, "a failing batch stops the import")
  eq(#AHLEDGER_DB.other, 2, "the records before the failure are kept")
  eq(AHLEDGER_BAK.safety.counts.total, 1, "the safety copy holds the state from before the import")
  J.Apply({ other = { rec(3, "k3"), rec(4, "k4") } }, function() end)
  eq(#AHLEDGER_DB.other, 4, "the second run adds the rest")
  eq(AHLEDGER_BAK.safety.counts.total, 1, "running again keeps the first safety copy")
  J.Apply({ other = { rec(5, "k5") } }, function() end)
  eq(AHLEDGER_BAK.safety.counts.total, 5, "a later, unrelated import takes a new safety copy")
end

-- AHL-162: a Replace import from an export string keeps this machine's mail dedupe
do
  fresh()
  inbox = { { subject = "Auction successful: Silk Cloth (17)", money = 960, daysLeft = 30, wasRead = true, invoice = inv } }
  A.Mail.Scan()
  local str = A.Export.Build(AHLEDGER_DB, NOW)
  A.Export.Import(str, "replace")
  eq(#AHLEDGER_DB.sales, 1, "replace import: the sale comes back from the string")
  A.Mail.Scan()
  eq(#AHLEDGER_DB.sales, 1, "replace import, then the mailbox: nothing added")
  inbox = {}
end

-- TSM Accounting CSV import (synthetic file)
do
  local T = A.TSMImport
  local csv = table.concat({
    "itemString,stackSize,quantity,price,otherPlayer,player,time,source",
    "i:2771,20,20,500,Buyer,Hero,1799990000,Auction",
    'i:2772::0,1,3,"1,200",Buyer2,Alt-Realm,1799990100,Auction',
    "i:2447,5,5,40,,Hero,1799990200,Vendor",
    "i:765,1,2,60,Other,Hero,2027-01-15 10:30:00,Auction",
    "garbage",
    "i:9999,1,0,10,X,Hero,1799990300,Auction",
  }, "\n")
  fresh()
  local plan, why = T.Map(csv, "sale")
  eq(plan.stats.sales, 2, "tsm sales"); eq(plan.stats.skipped, 1, "tsm vendor row skipped"); eq(plan.stats.invalid, 3, "tsm invalid rows")
  eq(plan.sales[1].itemID, 2771, "tsm item id"); eq(plan.sales[1].gross, 10000, "tsm gross is price x quantity"); eq(plan.sales[1].cut, 0, "tsm cut unknown")
  eq(plan.sales[1].char, "Hero-Realm", "tsm char gets the realm"); eq(plan.sales[1].src, "tsm", "tsm src"); eq(plan.sales[1].buyer, "Buyer", "tsm buyer")
  eq(plan.sales[2].t, 1799990000 + 0 > 0 and T.ParseDate("2027-01-15 10:30:00") or 0, "tsm date column")
  eq(plan.sales[2].qty, 2, "tsm qty"); eq(plan.sales[2].itemName, "Item 765", "tsm placeholder name")
  eq(T.Map("", "sale"), nil, "tsm empty text"); eq(select(2, T.Map("a,b\n1,2", "sale")) ~= nil, true, "tsm needs columns")
  -- no kind: rows are invalid without a type column or a hint
  eq(T.Map(csv, nil).stats.sales, 0, "tsm needs a kind")
  -- type column decides per row; quoted number with a comma is not a price
  local mixed = table.concat({ "Item,Quantity,Price,Player,Time,Type",
    "Tin Ore,10,100,Hero,1799990000,Sale", "Tin Ore,10,90,Hero,1799990500,Buy", "Tin Ore,5,0,Hero,1799990600,Expired",
    "Tin Ore,5,0,Hero,1799990700,Cancelled" }, "\n")
  local pm = T.Map(mixed, nil)
  eq(pm.stats.sales, 1, "tsm typed sale"); eq(pm.stats.purchases, 1, "tsm typed buy"); eq(pm.stats.failures, 2, "tsm typed failures")
  eq(pm.purchases[1].price, 900, "tsm buy total"); eq(pm.purchases[1].unit, 90, "tsm buy unit"); eq(pm.failures[1].kind, "expired", "tsm failure kind")
  eq(pm.sales[1].itemName, "Tin Ore", "tsm name column")
  -- semicolon and tab delimiters, link items
  eq(T.Map("item;quantity;price;time\nTin Ore;2;50;1799990000", "sale").stats.sales, 1, "tsm semicolons")
  eq(T.Map("item\tquantity\tprice\ttime\nTin Ore\t2\t50\t1799990000", "buy").stats.purchases, 1, "tsm tabs")
  eq(T.Map("item,quantity,price,time\n|cffffffff|Hitem:2771::::|h[Tin Ore]|h|r,2,50,1799990000", "sale").sales[1].itemID, 2771, "tsm link item")
  eq(T.ParseTime("1799990000000"), 1799990000, "tsm ms time"); eq(T.ParseDate("1970-01-02"), 86400, "tsm date math")
  eq(T.ParseDate("2000-03-01 00:00:00"), 951868800, "tsm date math leap year")
  -- import, dedupe, undo
  local st = T.Run(csv, "sale")
  eq(#AHLEDGER_DB.sales, 2, "tsm import writes"); eq(AHLEDGER_DB.sales[1].imp, 1, "tsm records carry the import id")
  eq(AHLEDGER_DB.imports[1].source, "tsm", "tsm logged")
  T.Run(csv, "sale"); eq(#AHLEDGER_DB.sales, 2, "tsm re-import adds nothing"); eq(#AHLEDGER_DB.imports, 1, "empty import not logged")
  eq(T.Map(csv, "sale").stats.dup, 2, "tsm re-import counted as dup")
  A.ImportLog.Undo(AHLEDGER_DB); eq(#AHLEDGER_DB.sales, 0, "tsm undo"); T.Run(csv, "sale"); eq(#AHLEDGER_DB.sales, 2, "tsm import after undo")
  -- identical rows in one file stay distinct
  fresh()
  local twin = "item,quantity,price,time\nTin Ore,2,50,1799990000\nTin Ore,2,50,1799990000"
  eq(T.Map(twin, "sale").stats.sales, 2, "tsm identical rows kept")
  -- skip what our recorder already logged (amount may be gross or net of the cut)
  fresh()
  A.Match.RecordSale({ itemName = "Tin Ore", qty = 2, gross = 100, cut = 5, depositBack = 0, t = 1799990000 + 600 })
  A.Match.RecordSale({ itemName = "Tin Ore", qty = 4, gross = 400, cut = 20, depositBack = 0, t = 1799990000 + 700 })
  local nat = T.Map("item,quantity,price,time\nTin Ore,2,50,1799990000\nTin Ore,4,95,1799990000", "sale")
  eq(nat.stats.native, 2, "tsm skips native records (gross and net amounts)"); eq(nat.stats.sales, 0, "tsm native none left")
  -- pretend failure rows through a journalator-imported record: all earlier imports count too
  fresh()
  J.Import(fixture())
  local over = T.Map("item,quantity,price,time\nTin Ore,10,100,1799990000\nTin Ore,10,100," .. (NOW - 5000), "sale")
  eq(over.stats.native, 1, "tsm dedupes against journalator imports")
end

-- Journalator other activity (made-up shape-only data)
do
  local function ofix()
    return { { id = "Logs-1", logs = {
      Questing = { { questName = "Test Quest", rewardMoney = 500, state = "turned in", time = NOW - 1000, source = src() },
        { questName = "No Gold", rewardMoney = 0, time = NOW - 990, source = src() } },
      LootContainers = { { name = "Test Mob", type = "npc", money = 120, time = NOW - 900, source = src() },
        { name = "Empty", type = "npc", money = 0, time = NOW - 890, source = src() } },
      BasicMailReceived = { { sender = "Friend", subject = "Gift", money = 300, cod = 0, time = NOW - 800, source = src() },
        { sender = "Shop", subject = "Parcel", money = 0, cod = 70, time = NOW - 790, source = src() } },
      BasicMailSent = { { recipient = "Pal", subject = "Loan", money = 200, cod = 0, sendCost = 30, time = NOW - 700, source = src() } },
      Trades = { { player = "Dealer", moneyIn = 1000, moneyOut = 400, itemsIn = { {}, {} }, itemsOut = {}, time = NOW - 600, source = src() } },
      Vendoring = { { itemName = "Junk", count = 1, unitPrice = 5, vendorType = "sell", time = NOW - 500, source = src() },
        { itemName = "Junk", count = 1, unitPrice = 5, vendorType = "sell", time = NOW - 490, source = src() },
        { itemName = "Cloth", itemLink = "|cffffffff|Hitem:2589::::::::|h[Cloth]|h|r", count = 4, unitPrice = 25, vendorType = "sell", time = NOW - 480, source = src() },
        { itemName = "Thread", itemLink = "|cffffffff|Hitem:2320::::::::|h[Thread]|h|r", count = 2, unitPrice = 10, vendorType = "purchase", time = NOW - 470, source = src() },
        { itemName = "Sword", itemLink = "|cffffffff|Hitem:2133::::::::|h[Sword]|h|r", count = 1, unitPrice = 90, vendorType = "buyback", time = NOW - 460, source = src() },
        { itemName = "Free", count = 1, unitPrice = 0, vendorType = "sell", time = NOW - 450, source = src() },
        { itemName = "Odd", count = 1, unitPrice = 3, vendorType = "weird", time = NOW - 440, source = src() } },
      VendorRepairs = { { money = 60, time = NOW - 430, source = src() } },
      TrainingCosts = { { item = "Apprentice Cooking", group = "Cooking", money = 100, time = NOW - 420, source = src() } },
      Taxis = { { money = 40, origin = "A", target = "B", time = NOW - 400, source = src() },
        { money = 0, origin = "A", target = "C", time = NOW - 390, source = src() } },
      Invented = { { time = NOW - 300, source = src() } },
    } } }
  end
  fresh()
  local po = J.Map(ofix())
  eq(po.stats.other.quest, 1, "jo quest"); eq(po.stats.other.loot, 1, "jo loot")
  eq(po.stats.other.mail, 4, "jo mail"); eq(po.stats.other.trade, 2, "jo trade")
  eq(po.stats.other.vendor, 5, "jo vendor"); eq(po.stats.other.repair, 1, "jo repairs"); eq(po.stats.other.taxi, 1, "jo taxi"); eq(po.stats.other.trainer, 1, "jo trainer")
  eq(po.stats.otherSkipped, 1, "jo skipped unknown/untracked")
  J.Import(ofix())
  local by = {}
  for _, r in ipairs(AHLEDGER_DB.other) do
    by[r.kind .. ":" .. r.source] = r
    eq(r.src, "journalator", "jo src"); eq(r.char, "Hero-Realm", "jo char"); eq(r.house, "Realm-Alliance", "jo house")
    eq(r.imp, 1, "jo imp"); eq(AHLEDGER_DB.importedKeys[r.key], true, "jo key")
  end
  eq(#AHLEDGER_DB.other, 16, "jo records")
  eq(by["vendor:Junk"].amount, 5, "jo vendor sell"); eq(by["vendor:Cloth × 4"].amount, 100, "jo vendor sell stack")
  eq(by["vendor:Thread × 2"].amount, -20, "jo vendor purchase"); eq(by["vendor:Buyback: Sword"].amount, -90, "jo vendor buyback")
  eq(by["vendor:Cloth × 4"].itemID, 2589, "jo vendor sell keeps the item id from the link"); eq(by["vendor:Cloth × 4"].itemCount, 4, "jo vendor sell keeps the count")
  eq(by["vendor:Thread × 2"].itemID, 2320, "jo vendor purchase keeps the item id"); eq(by["vendor:Buyback: Sword"].itemID, 2133, "jo vendor buyback keeps the item id")
  eq(by["vendor:Junk"].itemID, nil, "jo vendor line without a link has no item id"); eq(by["vendor:Junk"].itemCount, nil, "jo vendor line without a link has no count")
  eq(by["repair:Repair"].amount, -60, "jo repair"); eq(by["taxi:B"].amount, -40, "jo taxi")
  eq(by["trainer:Apprentice Cooking"].amount, -100, "jo trainer")
  eq(by["quest:Test Quest"].amount, 500, "jo quest amount"); eq(by["quest:Test Quest"].t, NOW - 1000, "jo t")
  eq(by["loot:Test Mob"].amount, 120, "jo loot amount")
  eq(by["mail:Friend: Gift"].amount, 300, "jo mail in")
  eq(by["mail:COD to Shop: Parcel"].amount, -70, "jo mail cod")
  eq(by["mail:To Pal: Loan"].amount, -200, "jo mail sent")
  eq(by["mail:Postage to Pal"].amount, -30, "jo postage")
  eq(by["trade:Dealer"] ~= nil, true, "jo trade")
  local tin, tout = 0, 0
  for _, r in ipairs(AHLEDGER_DB.other) do if r.kind == "trade" then if r.amount > 0 then tin = r.amount else tout = r.amount end end end
  eq(tin, 1000, "jo trade received"); eq(tout, -400, "jo trade given")
  -- re-import adds nothing
  local rp = J.Map(ofix())
  eq(rp.stats.dup, 16, "jo rerun dup"); eq(#rp.other, 0, "jo rerun none")
  J.Import(ofix()); eq(#AHLEDGER_DB.other, 16, "jo rerun count")
  -- undo removes them, and the keys
  local c = A.ImportLog.Undo(AHLEDGER_DB)
  eq(c.other, 16, "jo undo count"); eq(#AHLEDGER_DB.other, 0, "jo undo removed"); eq(next(AHLEDGER_DB.importedKeys), nil, "jo undo keys")
  -- skip what our own recorder has (same char, kind, amount, within a minute); one native absorbs one
  fresh()
  table.insert(AHLEDGER_DB.other, A.DB.Stamp({ kind = "quest", amount = 500, source = "Own", t = NOW - 1000 + 45 }))
  table.insert(AHLEDGER_DB.other, A.DB.Stamp({ kind = "loot", amount = 120, source = "Own", t = NOW - 900 + 90 }))
  local pn2 = J.Map(ofix())
  eq(pn2.stats.native, 1, "jo native skipped"); eq(pn2.stats.other.quest, 0, "jo native quest")
  eq(pn2.stats.other.loot, 1, "jo outside 60s imported")
  -- archived native records count too
  fresh()
  table.insert(AHLEDGER_DB.other, A.DB.Stamp({ kind = "trade", amount = 1000, source = "Own", t = NOW - 600 }))
  A.Archive.Run(AHLEDGER_DB, 1, NOW + 400 * 86400)
  eq(J.Map(ofix()).stats.other.trade, 1, "jo archived native skipped")
  -- undo also reaches archived imported records
  fresh(); J.Import(ofix()); A.Archive.Run(AHLEDGER_DB, 1, NOW + 400 * 86400)
  eq(#AHLEDGER_DB.other, 0, "jo archived for the test")
  eq(A.ImportLog.Undo(AHLEDGER_DB).other, 16, "jo archived undo")
  eq(#A.Archive.OtherList(AHLEDGER_DB), 0, "jo archived gone")
  -- an entry with no source is unusable, not fatal
  fresh()
  eq(J.Map({ { id = "x", logs = { Questing = { { rewardMoney = 5, time = NOW }, "junk" } } } }).stats.invalid, 2, "jo invalid")
  -- a sendCost that holds the gold: the postage alone; the import key keeps the raw sendCost, so an older import of
  -- the same entry (amount = sendCost) matches, and the load repair of that line does not let it in again
  local function gfix()
    return { { id = "Logs-1", logs = { BasicMailSent = {
      { recipient = "Brynna Vale", subject = "gold", money = 7000, cod = 0, sendCost = 7000, time = NOW - 400, source = src() },
      { recipient = "Corin Duskmane", subject = "", money = 0, cod = 0, sendCost = 390, time = NOW - 300, source = src() } } } } }
  end
  fresh()
  J.Import(gfix())
  local post, items
  for _, r in ipairs(AHLEDGER_DB.other) do
    if r.source == "Postage to Brynna Vale" then post = r elseif r.source == "Postage to Corin Duskmane" then items = r end
  end
  eq(post and post.amount, -30, "jo postage holding the gold: the postage alone")
  eq(items and items.amount, -390, "jo postage with no gold sent: kept")
  local n = #AHLEDGER_DB.other
  post.amount = -7000 -- what an import before the fix saved
  if AHLEDGER_DB.applied then AHLEDGER_DB.applied.sendPostage2 = nil end
  A.DB.Init()
  eq(post.amount, -30, "jo old import line repaired on load")
  J.Import(gfix()); eq(#AHLEDGER_DB.other, n, "jo re-import after the repair adds nothing")
end

-- Availability messages without Journalator
fresh()
JOURNALATOR_ARCHIVE, JOURNALATOR_LOGS = nil, nil
local okA, why = J.Available()
eq(okA, false, "j unavailable"); eq(why:find("not loaded") ~= nil, true, "j reason")
-- Run: legacy plain-table logs need no libraries, and run twice adds nothing
fresh()
JOURNALATOR_LOGS = fixture()[1].logs
J.Run()
eq(#AHLEDGER_DB.sales, 1, "j run legacy sales"); eq(J.running, false, "j run finished")
J.Run()
eq(#AHLEDGER_DB.sales, 1, "j run twice")
-- Encoded archive without libraries: stops with a message, imports nothing
fresh()
JOURNALATOR_LOGS = nil
JOURNALATOR_ARCHIVE = { stores = { SometimesLocked = { ["Logs-1"] = { data = "abc" } } } }
J.Run()
eq(#AHLEDGER_DB.sales, 0, "j no libs"); eq(J.running, false, "j no libs not running")
JOURNALATOR_ARCHIVE = nil

-- ## Archive
do
  local AR = A.Archive
  fresh()
  local db = AHLEDGER_DB
  local DAY = 86400
  local function post(age, state, name)
    local id = A.DB.NextId()
    db.postings[id] = { id = id, t = NOW - age * DAY, itemID = 100, itemName = name or "Foo", qty = 2, unit = 50, deposit = 4,
      state = state, remaining = state == "open" and 2 or 0, char = "A-R", house = "R-A" }
    return id
  end
  local oldPost, newPost, openOld = post(100, "sold"), post(2, "sold"), post(120, "open")
  local function sale(age, gross, pid) db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - age * DAY, itemID = 100, itemName = "Foo",
    qty = 2, gross = gross, cut = 10, depositBack = 4, postingId = pid, char = "A-R" } end
  sale(100, 200, oldPost); sale(95, 300, oldPost); sale(2, 400, newPost)
  db.purchases[1] = { id = A.DB.NextId(), t = NOW - 110 * DAY, itemID = 100, itemName = "Foo", qty = 10, price = 500, char = "A-R" }
  db.purchases[2] = { id = A.DB.NextId(), t = NOW - 1 * DAY, itemID = 100, itemName = "Foo", qty = 10, price = 700, char = "A-R" }
  db.failures[1] = { id = A.DB.NextId(), t = NOW - 150 * DAY, itemID = 100, itemName = "Foo", qty = 2, kind = "expired", depositLost = 4, char = "A-R" }
  local before = {
    all = A.Query.Totals(db, "all", nil, NOW), d30 = A.Query.Totals(db, "30d", nil, NOW),
    acts = #A.Query.Activity(db, "all", nil, NOW), items = A.Query.Items(db, "all", nil, NOW)[1],
  }
  local view0 = AR.View(db, nil)
  eq(view0, db, "archive view is the db itself while nothing is archived")
  eq(AR.Run(db, 0, NOW).sales, 0, "archive off by 0 months")
  local moved = AR.Run(db, 3, NOW) -- cutoff 90 days
  eq(moved.sales, 2, "archived old sales"); eq(moved.purchases, 1, "archived old purchase"); eq(moved.failures, 1, "archived old failure")
  eq(moved.postings, 1, "archived the old closed posting, not the open one")
  eq(#db.sales, 1, "live sales left"); eq(#db.purchases, 1, "live purchases left"); eq(db.postings[openOld] ~= nil, true, "open posting stays live")
  eq(db.postings[oldPost], nil, "old posting left the live map"); eq(AR.PostingByID(db, oldPost).id, oldPost, "archived posting found by id")
  local months = AR.Months(db)
  eq(#months >= 1, true, "archive has months"); eq(AR.Counts(db).sales, 2, "archive counts")
  -- still queryable: all-time totals, activity and items are unchanged
  local after = A.Query.Totals(db, "all", nil, NOW)
  for _, k in ipairs({ "gross", "cut", "depositBack", "depositLost", "depositPaid", "spent", "soldQty", "postCount", "net" }) do
    eq(after[k], before.all[k], "archive keeps all-time " .. k)
  end
  eq(A.Query.Totals(db, "30d", nil, NOW).net, before.d30.net, "archive keeps 30d net")
  eq(#A.Query.Activity(db, "all", nil, NOW), before.acts, "archive keeps activity")
  local it = A.Query.Items(db, "all", nil, NOW)[1]
  eq(it.soldQty, before.items.soldQty, "archive keeps item sold"); eq(it.avgBuy, before.items.avgBuy, "archive keeps avg buy")
  eq(A.Cost.Basis(db, { itemID = 100, name = "Foo" }), 60, "cost basis uses archived purchases")
  eq(#A.Market.ItemRecords(db, { itemID = 100, name = "Foo" }, nil, "Foo").sales, 3, "item records reach the archive")
  eq(#A.Market.ItemRecords(db, { itemID = 100, name = "Foo" }, NOW - 30 * DAY, "Foo").sales, 1, "short range stays live")
  eq(#A.Market.NetSeries(db, nil, NOW, A.Market.Day0()) > 0, true, "net series reaches the archive")
  local ST = A.Stats.Compute(db, "all", nil, NOW)
  eq(ST.totals.net, before.all.net, "stats compute over merged data")
  eq(AR.View(db, NOW - 7 * DAY), db, "view skips the merge for ranges after the archive")
  -- new records still land in the live list; running again moves nothing
  eq(AR.Run(db, 3, NOW).sales, 0, "second run moves nothing")
  sale(1, 100, newPost)
  eq(#db.sales, 2, "new sale lives"); eq(A.Query.Totals(db, "all", nil, NOW).soldQty, before.all.soldQty + 2, "totals include new and archived")
  -- restore
  local back = AR.Restore(db)
  eq(back.sales, 2, "restored sales"); eq(#db.sales, 4, "live sales after restore"); eq(db.postings[oldPost] ~= nil, true, "posting restored")
  eq(next(db.archive), nil, "archive empty after restore")
  eq(A.Query.Totals(db, "all", nil, NOW).gross, before.all.gross + 100, "totals after restore")
  eq(AR.Setting({ archiveMonths = 6 }), 6, "setting valid"); eq(AR.Setting({ archiveMonths = 5 }), 0, "setting invalid"); eq(AR.Setting({}), 0, "setting default")
  -- erase clears the archive too
  AR.Run(db, 3, NOW)
  A.DB.EraseRecords()
  eq(next(AHLEDGER_DB.archive), nil, "erase clears the archive")
end

-- ## Public API v1
do
  local V1 = FAL.API.v1
  A.DB.ready = false
  eq(V1.GetItemStats(100), nil, "api not ready returns nil")
  fresh()
  local db = AHLEDGER_DB
  db.sales[1] = { id = 1, t = NOW - 100, qty = 4, gross = 800, cut = 40, itemID = 100, itemName = "Foo", char = "A-R" }
  db.sales[2] = { id = 2, t = NOW - 40 * 86400, qty = 1, gross = 300, cut = 15, itemID = 100, itemName = "Foo", char = "A-R" }
  db.failures[1] = { id = 3, t = NOW - 90, qty = 1, kind = "expired", depositLost = 3, itemID = 100, itemName = "Foo", char = "A-R" }
  db.purchases[1] = { id = 4, t = NOW - 200, qty = 5, price = 500, itemID = 100, itemName = "Foo", char = "A-R" }
  eq(V1.GetVersion(), 1, "api version")
  local st = V1.GetItemStats(100, "7d")
  eq(st.soldQty, 4, "api sold 7d"); eq(st.avgSell, 200, "api avg sell"); eq(st.avgBuy, 100, "api avg buy"); eq(st.cost, 100, "api cost")
  eq(st.costSource, "purchases", "api cost source"); eq(st.profitPerUnit, 200 - 10 - 100, "api profit per unit")
  eq(V1.GetItemStats(100).soldQty, 5, "api default period is all")
  eq(V1.GetItemStats("|cffffffff|Hitem:100::::::::|h[Foo]|h|r", "7d").soldQty, 4, "api accepts a link")
  eq(V1.GetItemStats("Foo", "7d").soldQty, 4, "api accepts a name")
  eq(V1.GetItemStats(100, "bogus").soldQty, 5, "api bad period falls back to all")
  st.soldQty = 99
  eq(V1.GetItemStats(100, "7d").soldQty, 4, "api returns copies")
  eq(math.abs(V1.GetSaleRate(100, "7d") - 4 / 5) < 1e-9, true, "api sale rate")
  local lu, lt = V1.GetLastSold(100)
  eq(lu, 200, "api last sold unit"); eq(lt, NOW - 100, "api last sold time")
  local bu, bt = V1.GetLastBought(100)
  eq(bu, 100, "api last bought unit"); eq(bt, NOW - 200, "api last bought time")
  local c, src = V1.GetCostBasis(100)
  eq(c, 100, "api cost basis"); eq(src, "purchases", "api cost basis source")
  local pu, pp = V1.GetProfitPerUnit(100, "7d")
  eq(pu, 90, "api profit per unit call"); eq(math.abs(pp - 90) < 1e-9, true, "api profit pct")
  eq(V1.GetItemStats(999), nil, "api unknown item"); eq(V1.GetSaleRate(999), nil, "api unknown sale rate")
  eq(V1.GetItemStats(nil), nil, "api nil item"); eq(V1.GetItemStats({}), nil, "api bad item type"); eq(V1.GetItemStats(""), nil, "api empty name")
  local tot = V1.GetTotals("7d")
  eq(tot.gross, 800, "api totals gross"); eq(tot.soldQty, 4, "api totals qty"); eq(V1.GetTotals().gross, 1100, "api totals all")
  -- an error inside never reaches the caller
  local realCompute = A.ItemStats.Compute
  A.ItemStats.Compute = function() error("boom") end
  A.ItemStats.Invalidate() -- the API reads the cached stats
  eq(V1.GetItemStats(100), nil, "api swallows errors")
  A.ItemStats.Compute = realCompute
  -- archived records still count
  A.Archive.Run(db, 1, NOW)
  eq(V1.GetItemStats(100).soldQty, 5, "api sees archived records")
end

-- ## Indicators
do
  local I = A.Indicators
  local v = { 1, 2, 3, 4, 5, 6 }
  local sma = I.SMA(v, 3)
  eq(sma[1], nil, "sma warmup"); eq(sma[2], nil, "sma warmup 2"); eq(sma[3], 2, "sma first"); eq(sma[6], 5, "sma last")
  eq(#I.SMA({ 1, 2 }, 5), 0, "sma short input")
  local ema = I.EMA({ 10, 10, 10 }, 5)
  eq(ema[1], 10, "ema seed"); eq(ema[3], 10, "ema flat")
  local e2 = I.EMA({ 0, 3 }, 2) -- k = 2/3
  eq(math.abs(e2[2] - 2) < 1e-9, true, "ema step")
  local bb = I.Bollinger({ 2, 4, 4, 4, 5, 5, 7, 9 }, 8, 2) -- mean 5, population sd 2
  eq(bb.mid[8], 5, "bb mid"); eq(bb.upper[8], 9, "bb upper"); eq(bb.lower[8], 1, "bb lower"); eq(bb.upper[7], nil, "bb warmup")
  local flat = I.Bollinger({ 5, 5, 5 }, 3, 2)
  eq(flat.upper[3], 5, "bb flat has no width"); eq(flat.lower[3], 5, "bb flat lower")
  local st = {}
  local c = I.Config(st)
  eq(c.ref, false, "ind ref off by default"); eq(c.bb, false, "ind bb off by default"); eq(st.marketInd, c, "ind config stored")
  st.marketInd.bb = "junk"
  local kept = { marketInd = { ref = true, sma = true } }
  eq(I.Config(kept).ref, true, "a stored indicator choice is kept"); eq(I.Config(kept).sma, true, "a stored sma choice is kept")
  eq(I.Config(st).bb, false, "ind bad value reset")
end

-- ## Market helpers
do
  local M, H, U = A.Market, A.History, A.Util
  local D0 = 1700000000 - (1700000000 % 86400)  -- a day-aligned "day 0"
  local function day(n) return D0 + n * 86400 end
  H.Day0 = function() return D0 end
  eq(M.DayOf(day(5) + 100, D0), 5, "mkt dayOf")
  eq(M.StartT("7d", NOW), NOW - 7 * 86400, "mkt startT 7d"); eq(M.StartT("all", NOW), nil, "mkt startT all")

  -- adapter without Auctionator degrades
  eq(H.Available(), false, "adapter unavailable"); eq(#H.History("1"), 0, "adapter empty history")
  eq(H.Current(5), nil, "adapter current nil"); eq(H.DBKeyForItem(123), "123", "dbkey id")
  eq(H.DBKeyForItem("|cff|Hitem:2589::::|h[Cloth]|h|r"), "2589", "dbkey link"); eq(H.Keys()(), nil, "adapter keys empty")

  -- keys
  eq(M.ParseKey("123").itemID, 123, "key item"); eq(M.ParseKey("gr:5:9").variant, "9", "key gear")
  eq(M.ParseKey("g:5:200").variantKind, "g", "key g"); eq(M.ParseKey("n:Foo Bar").name, "Foo Bar", "key name")
  eq(M.ParseKey("p:44").kind, "pet", "key pet")
  eq(M.DisplayName(M.ParseKey("g:5:200"), function() return "Sword" end), "Sword (ilvl 200)", "display ilvl")
  eq(M.DisplayName(M.ParseKey("gr:5:9"), function() return "Sword" end), "Sword (variant 9)", "display variant")
  eq(M.DisplayName(M.ParseKey("7"), function() return nil end), nil, "display unknown")

  -- scaling
  local lo, hi, ticks = M.Scale(100, 400, 4)
  eq(#ticks, 4, "scale 4 ticks"); eq(lo <= 100 and hi >= 400, true, "scale covers"); eq(ticks[1], lo, "scale first tick")
  eq(ticks[4], hi, "scale last tick"); eq(ticks[2] - ticks[1], ticks[3] - ticks[2], "scale even")
  lo, hi = M.Scale(500, 500, 4); eq(lo < 500 and hi > 500, true, "scale flat")
  lo = M.Scale(3, 9, 4); eq(lo >= 0, true, "scale non-negative")
  lo, hi = M.Scale(-300, 200, 4); eq(lo <= -300 and hi >= 200, true, "scale negative")
  eq(M.Scale(nil, nil), nil, "scale nil")
  eq(M.NiceStep(37), 50, "nice step"); eq(M.NiceStep(0.2), 1 * 0.2, "nice step small")

  -- series: history + trades
  local hist = { { day = 10, t = day(10), low = 100, high = 120, available = 5 },
    { day = 11, t = day(11), low = 110, high = 130, available = 8 },
    { day = 12, t = day(12), low = 150, high = 150, available = 2 } }
  local recs = { sales = { { t = day(11) + 50, qty = 2, gross = 260 }, { t = day(11) + 90, qty = 1, gross = 120 } },
    purchases = { { t = day(13) + 5, qty = 4, price = 400 } },
    failures = { { t = day(10) + 5, qty = 3, kind = "expired" } } }
  local pts, priced = M.Series(hist, recs, nil, D0)
  eq(#pts, 4, "series points"); eq(priced, 3, "series priced"); eq(pts[2].soldQty, 3, "series sold qty")
  eq(#pts[2].sells, 2, "series sells"); eq(pts[2].sells[1].unit, 130, "series sell unit")
  eq(pts[4].low, nil, "series trade-only day"); eq(pts[4].buys[1].unit, 100, "series buy unit")
  eq(pts[1].lostQty, 3, "series lost")
  pts = M.Series(hist, recs, day(11), D0); eq(#pts, 3, "series range cut")
  eq(#M.Series({}, { sales = {}, purchases = {}, failures = {} }, nil, D0), 0, "series empty")
  eq(select(2, M.Series({ hist[1] }, nil, nil, D0)), 1, "series one point")

  -- change %
  local ch = M.Change((M.Series(hist, nil, nil, D0)))
  eq(ch.first, 100, "change first"); eq(ch.last, 150, "change last"); eq(ch.pct, 50, "change pct"); eq(ch.diff, 50, "change diff")
  eq(M.Change({}), nil, "change none")
  eq(M.Change({ { low = 0 }, { low = 5 } }).pct, nil, "change zero base")
  eq(M.HistoryChange(hist, day(11)).first, 110, "history change range")
  -- the change over a range needs two priced days in it: one day is no change, not a 0%
  local rc = M.RangeChange(hist, "7d", day(11))
  eq(rc.first, 110, "range change first"); eq(rc.last, 150, "range change last"); eq(rc.diff, 40, "range change diff")
  eq(M.RangeChange(hist, "7d", day(12)), nil, "range change one priced day")
  eq(M.RangeChange(hist, "7d", day(13)), nil, "range change no priced day")
  eq(M.RangeChange(hist, "all", nil).pct, 50, "range change all history"); eq(M.RangeChange(nil, "all", nil), nil, "range change no history")
  eq(M.RangeChange(hist, "7d", day(11)).first, M.HistoryChange(hist, day(11)).first, "range change is the history change with two days")
  eq(M.RangeChange(hist, "7d", day(12) - 86400).first, 110, "range change counts the price at the range's start")
  eq(M.RangeChange({ { day = 1, t = day(1), low = 0 }, { day = 2, t = day(2), low = 5 } }, "all", nil).pct, nil, "range change zero base keeps the change")
  -- a range of a day or less (Session, Today, 1d) holds at most today's price, as Auctionator keeps one a day and
  -- yesterday's lies before the range's start (Q.RangeStart: now - 86400): they read the 24h change instead, the latest
  -- priced day against the one before it
  for _, key in ipairs({ "1d", "today", "session" }) do
    local c = M.RangeChange(hist, key, day(12) + 3600 - 86400)
    eq(c and c.first, 110, "day range " .. key .. " first"); eq(c and c.last, 150, "day range " .. key .. " last")
    eq(c and c.diff, 40, "day range " .. key .. " diff")
    eq(M.RangeChange({ hist[3] }, key, day(12)), nil, "day range " .. key .. " one price")
    eq(M.RangeChange({ { day = 1, t = day(1), low = 100 }, { day = 9, t = day(9), low = 90 } }, key, day(9)), nil, "day range " .. key .. " gap too big")
    eq(M.RangeChange(nil, key, day(9)), nil, "day range " .. key .. " no history")
  end
  eq(M.RangeChange(hist, "1d", nil).pct, M.Change24h(hist).pct, "the 1d change is the 24h change")
  eq(M.RangeChange(hist, "reset", day(12) + 3600 - 86400), nil, "a week's range keeps the two day rule")
  local c24 = M.Change24h({ { day = 1, low = 100 }, { day = 2, low = 90 }, { day = 3, low = 99 } })
  eq(c24.first, 90, "24h prev"); eq(c24.last, 99, "24h last"); eq(c24.pct, 10, "24h pct")
  eq(M.Change24h({ { day = 1, low = 100 }, { day = 9, low = 90 } }), nil, "24h gap too big")
  eq(M.Change24h({ { day = 1, low = 100 } }), nil, "24h one point"); eq(M.Change24h(nil), nil, "24h nil")
  -- group basket: summed prices, keys without a 24h change left out; an expensive item weighs more
  local changes = { a = { first = 100, last = 120 }, b = { first = 900, last = 880 } }
  local function cOf(k) return changes[k] end
  local sc = M.SumChange({ "a", "b", "c" }, cOf)
  eq(sc.first, 1000, "sum change first"); eq(sc.last, 1000, "sum change last"); eq(sc.pct, 0, "sum change pct cancels")
  eq(M.SumChange({ "a", "c" }, cOf).pct, 20, "sum change skips unpriced")
  eq(M.SumChange({ "c" }, cOf), nil, "sum change no prices"); eq(M.SumChange({}, cOf), nil, "sum change empty")
  local rs = M.RangeStats({ { day = 1, low = 5, high = 9, available = 10, soldQty = 2 }, { day = 3, low = 4, high = 8, available = 20, soldQty = 4 }, { day = 4, soldQty = 0 } }, nil, nil)
  eq(rs.high, 9, "range high"); eq(rs.low, 4, "range low"); eq(rs.avgSupply, 15, "range avg supply"); eq(rs.soldPerDay, 1.5, "range sold/day all")
  eq(M.RangeStats({ { day = 1, soldQty = 14 } }, 0, 7 * 86400).soldPerDay, 2, "range sold/day by range")
  eq(M.RangeStats({}, nil, nil).high, nil, "range stats empty")
  eq(M.PctText(12.34), "+12.3%", "pct text up"); eq(M.PctText(-5), "-5.0%", "pct text down"); eq(M.PctText(nil), "", "pct text nil")

  -- net curve (In - Out as Query defines them)
  fresh()
  local db = AHLEDGER_DB
  db.sales[1] = { id = 1, t = day(20) + 10, qty = 1, gross = 1000, cut = 50, depositBack = 20, itemName = "A" }
  db.purchases[1] = { id = 2, t = day(21) + 10, qty = 1, price = 300, itemName = "A" }
  db.postings[1] = { id = 3, t = day(20) + 5, deposit = 20, state = "sold", itemName = "A", qty = 1 }
  db.postings[2] = { id = 4, t = day(20) + 6, deposit = 99, state = "pending", itemName = "A", qty = 1 }
  local net = M.NetSeries(db, nil, day(23) + 100, D0)
  eq(#net, 4, "net days through today"); eq(net[1].net, 1000 + 20 - 50 - 20, "net day 1"); eq(net[2].net, -300, "net day 2")
  eq(net[4].cum, 950 - 300, "net cum"); eq(net[3].net, 0, "net empty day")
  eq(M.NetSeries(db, day(21), day(23), D0)[1].cum, -300, "net range starts at zero")
  eq(#M.NetSeries({ sales = {}, purchases = {}, postings = {} }, nil, NOW, D0), 0, "net empty")
  local T = A.Query.Totals(db, "all", nil, NOW)
  eq(net[#net].cum, T.net, "net curve matches Totals")

  -- default watchlist + pinning
  fresh(); db = AHLEDGER_DB
  local function sale(name, id, qty, ago) db.sales[#db.sales + 1] = { id = #db.sales + 1, itemName = name, itemID = id, qty = qty, gross = 10, t = NOW - ago * 86400 } end
  sale("Rose", 11, 5, 1); sale("Rose", 11, 3, 2); sale("Iron", 22, 9, 3); sale("Old", 33, 99, 40); sale("Tin", nil, 2, 1)
  db.purchases[1] = { id = 50, itemName = "Rose", qty = 1, price = 5, t = NOW }
  local wl = M.DefaultWatchlist(db, NOW, 10)
  eq(#wl, 3, "default wl size"); eq(wl[1], "22", "default wl first"); eq(wl[2], "11", "default wl second")
  eq(wl[3], "n:Tin", "default wl name-only"); eq(#M.DefaultWatchlist(db, NOW, 2), 2, "default wl limit")
  local map = M.OurItems(db, NOW); eq(map["11"].sold30, 8, "our items sold30"); eq(map["11"].name, "Rose", "our items name")
  local settings = {}
  eq(select(2, M.Watchlist(settings, db, NOW)), true, "wl default flag")
  eq(M.TogglePin(settings, "99", db, NOW), true, "pin"); eq(#M.WatchItems(settings), 4, "pin seeds defaults")
  eq(M.TogglePin(settings, "22", db, NOW), false, "unpin"); eq(M.IsPinned(M.WatchItems(settings), "22"), false, "unpinned")
  eq(select(2, M.Watchlist(settings, db, NOW)), false, "wl saved flag")

  -- records of an item (id match, then name match for id-less records)
  local irec = M.ItemRecords(db, M.ParseKey("11"), nil, "Rose")
  eq(#irec.sales, 2, "item records sales"); eq(#irec.purchases, 1, "item records name-matched buy")
  local st = M.ItemStats(irec)
  eq(st.soldQty, 8, "stats sold"); eq(st.avgSell, 2, "stats avg sell"); eq(st.avgBuy, 5, "stats avg buy")
  eq(st.saleRate, 1, "stats rate"); eq(st.lastT, NOW - 86400, "stats last sold")
  -- FAL-383: the character, AH and realm picked in Filters narrow an item's records (Market's Sold, Net, detail)
  db.sales[#db.sales + 1] = { id = 90, itemName = "Rose", itemID = 11, qty = 4, gross = 40, t = NOW - 3600, char = "Alt-Realm",
    house = "Hardcore-Horde", ah = "faction" }
  db.sales[1].char, db.sales[1].house, db.sales[1].ah = "Main-Realm", "Normal-Alliance", "faction"
  db.sales[2].char, db.sales[2].house, db.sales[2].ah = "Main-Realm", "Normal-Alliance", "blackwater"
  A.Data.Changed()
  local function soldOf(char, extra) return M.ItemStats(M.ItemRecords(db, M.ParseKey("11"), nil, "Rose", char, extra)).soldQty end
  eq(soldOf(), 12, "no filter: every character's sales")
  eq(soldOf("Main-Realm"), 8, "a character picked: only its sales")
  eq(soldOf(nil, { realm = "Normal" }), 8, "the realm: the Hardcore sale left out")
  eq(soldOf(nil, { realm = "Normal", ah = "blackwater" }), 3, "Blackwater picked: its sale only")
  eq(soldOf(nil, { realm = "Normal", ah = "faction", faction = "Alliance" }), 5, "Alliance picked: its sale only")
  eq(#M.ItemRecords(db, M.ParseKey("11"), nil, "Rose", "Main-Realm").purchases, 0, "a character picked: a buy by nobody known is left out")

  -- search
  local names = { [100] = "Peacebloom", [101] = "Silverleaf", [102] = "Bloodthistle", [103] = "Heavy Leather" }
  local missing = {}
  local function nameFn(it) return M.DisplayName(it, function(id) return names[id] end) end
  local oursList = { { key = "101", itemID = 101 }, { key = "n:Blooded Mace", name = "Blooded Mace", kind = "name" } }
  local keys = { "100", "101", "102", "103", "104", "gr:103:5" }
  local function iter() local i = 0; return function() i = i + 1; return keys[i] end end
  local function ix() return M.NewSearchIndex({ keys = iter, name = nameFn }) end
  local res = M.Search("bloo", oursList, 50, function(it) missing[#missing + 1] = it.key end, ix())
  eq(#res, 3, "search count"); eq(res[1].displayName, "Blooded Mace", "search ours+prefix first")
  eq(res[2].displayName, "Bloodthistle", "search prefix"); eq(res[3].displayName, "Peacebloom", "search contains")
  eq(missing[1], "104", "search reports unnamed"); eq(#missing, 1, "search missing once")
  eq(#M.Search("b", oursList, nil, nil, ix()), 0, "search min 2 chars")
  eq(#M.Search("LEATHER", oursList, nil, nil, ix()), 2, "search case + gear variant")
  eq(M.Search("leather", oursList, nil, nil, ix())[2].displayName, "Heavy Leather (variant 5)", "search gear label")
  eq(#M.Search("bloo", oursList, 2, nil, ix()), 2, "search limit")
  eq(M.Search("104", nil, nil, nil, ix())[1].key, "104", "search by id")

  -- the index answers exactly what a search over every key (parse, name, sort all, cut) answers
  do
    local function oracle(query, ours, keyList, nameOf, limit)
      local q = query:lower():gsub("^%s+", ""):gsub("%s+$", "")
      if #q < 2 then return {} end
      local idQuery = q:match("^%d+$")
      local seen, found = {}, {}
      local function consider(item, mine)
        if seen[item.key] then return end
        seen[item.key] = true
        local name = M.DisplayName(item, nameOf)
        local rank
        if name then
          local pos = name:lower():find(q, 1, true)
          if pos then rank = (pos == 1 and 0 or 2) + (mine and 0 or 1) end
        end
        if not rank and idQuery and item.key:find(q, 1, true) == 1 then rank = 4 end
        if rank then found[#found + 1] = { item = item, name = name or item.key, rank = rank } end
      end
      for _, it in ipairs(ours) do consider(it, true) end
      for _, key in ipairs(keyList) do if not seen[key] then consider(M.ParseKey(key), false) end end
      table.sort(found, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.name ~= b.name then return a.name < b.name end
        return a.item.key < b.item.key
      end)
      local out = {}
      for i = 1, math.min(limit, #found) do out[i] = found[i].name .. "|" .. found[i].item.key end
      return out
    end
    local words = { "Peacebloom", "Silverleaf", "Heavy Leather", "Bloodthistle", "ARCANE Dust", "Linen Cloth", "Mageroyal", "Iron Bar" }
    local state = 12345
    local function rnd(n) state = (state * 1103515245 + 12345) % 2147483648; return state % n + 1 end
    local nm, keyList, oursL = {}, {}, {}
    for id = 1, 400 do
      if rnd(10) > 2 then nm[id] = words[rnd(#words)] .. (rnd(2) == 1 and " " .. rnd(30) or "") end
      keyList[#keyList + 1] = tostring(id)
      if rnd(4) == 1 then keyList[#keyList + 1] = (rnd(2) == 1 and "gr:" or "g:") .. id .. ":" .. rnd(300) end
      if rnd(40) == 1 then keyList[#keyList + 1] = "p:" .. id end
      if rnd(40) == 1 then keyList[#keyList + 1] = "n:" .. words[rnd(#words)] .. " " .. id end
      if rnd(8) == 1 then oursL[#oursL + 1] = M.ParseKey(tostring(id)) end
    end
    local function nameOf(id) return nm[id] end
    local index = M.NewSearchIndex({ keys = function() local i = 0; return function() i = i + 1; return keyList[i] end end,
      name = function(it) return M.DisplayName(it, nameOf) end })
    local bad = 0
    for _, q in ipairs({ "bloo", "  ARCANE ", "an", "dust", "iron bar 1", "12", "3", "10", "gr:1", "(ilvl", "zzz", "e", "lea" }) do
      for _, limit in ipairs({ 1, 5, 50, 100000 }) do
        local want = oracle(q, oursL, keyList, nameOf, limit)
        local got = {}
        for i, it in ipairs(M.Search(q, oursL, limit, nil, index)) do got[i] = it.displayName .. "|" .. it.key end
        if table.concat(want, "\n") ~= table.concat(got, "\n") then
          bad = bad + 1
          print("search differs: " .. q .. " limit " .. limit .. ": " .. #want .. " vs " .. #got)
        end
      end
    end
    eq(bad, 0, "search index equals the full walk")
  end

  -- the key list follows its stamp; a name that loads later is found without rebuilding the list
  do
    local ks, nm, stamp, epoch, walks, named = { "100", "101" }, { [100] = "Peacebloom" }, 1, 1, 0, 0
    local index = M.NewSearchIndex({
      keys = function() walks = walks + 1; local i = 0; return function() i = i + 1; return ks[i] end end,
      name = function(it) named = named + 1; return M.DisplayName(it, function(id) return nm[id] end) end,
      stamp = function() return stamp end, epoch = function() return epoch end })
    eq(#M.Search("silver", nil, nil, nil, index), 0, "name not known yet")
    eq(#M.Search("peace", nil, nil, nil, index), 1, "named key found")
    eq(walks, 1, "the key list is walked once while the stamp holds")
    local before = named
    M.Search("peace", nil, nil, nil, index); M.Search("bloom", nil, nil, nil, index)
    eq(named, before, "names are not asked again while the epoch holds")
    nm[101] = "Silverleaf"; epoch = 2
    local r = M.Search("silver", nil, nil, nil, index)
    eq(#r == 1 and r[1].key, "101", "a name that loads later is found when the epoch moves")
    eq(walks, 1, "a late name does not rebuild the key list")
    ks[#ks + 1] = "102"; nm[102] = "Silverbark"
    eq(#M.Search("silver", nil, nil, nil, index), 1, "a new key is not seen before the stamp moves")
    stamp = 2
    eq(#M.Search("silver", nil, nil, nil, index), 2, "a new key is found once the stamp moves")
    eq(walks, 2, "the list is rebuilt when the stamp moves")
  end

  -- a stamp that is not tracking Auctionator's updates (second value false) cannot be trusted for a minute
  do
    local ks = { "100" }
    local index = M.NewSearchIndex({
      keys = function() local i = 0; return function() i = i + 1; return ks[i] end end,
      name = function(it) return M.DisplayName(it, function(id) return "Peacebloom" .. id end) end,
      stamp = function() return 1, false end })
    eq(#M.Search("peace", nil, nil, nil, index), 1, "loose stamp: first search")
    ks[2] = "101"
    eq(#M.Search("peace", nil, nil, nil, index), 1, "loose stamp: a new key is not there at once")
    NOW = NOW + 6
    eq(#M.Search("peace", nil, nil, nil, index), 2, "loose stamp: a new key shows within 6 seconds")
    NOW = NOW - 6
  end

  -- search filters (FAL-448)
  do
    local function fact(t) t.full = t.full ~= false; return t end
    local gear = { kind = "gear" }
    -- level boxes
    local f = { ilvlMin = 40, ilvlMax = 50 }
    eq(M.MatchesFilter(gear, f, fact({ class = 4, sub = 4, quality = 2, ilvl = 45, req = 40 })), true, "filter: item level inside the range")
    eq(M.MatchesFilter(gear, f, fact({ class = 4, sub = 4, quality = 2, ilvl = 39, req = 40 })), false, "filter: item level under the range")
    eq(M.MatchesFilter(gear, f, fact({ class = 4, sub = 4, quality = 2, ilvl = 51, req = 40 })), false, "filter: item level over the range")
    eq(M.MatchesFilter({ kind = "gear", variantKind = "g", variant = "60" }, f, fact({ class = 4, sub = 4, quality = 2, ilvl = 45, req = 40 })), false,
      "filter: a g: key brings its own item level")
    eq(M.MatchesFilter(gear, f, fact({ class = 7, sub = 5, quality = 1, ilvl = 0, req = 0 })), false, "filter: an item with no item level fails an item level range")
    eq(M.MatchesFilter(gear, { reqMin = 10, reqMax = 20 }, fact({ class = 4, sub = 1, quality = 1, ilvl = 9, req = 15 })), true, "filter: required level inside")
    eq(M.MatchesFilter(gear, { reqMin = 10, reqMax = 20 }, fact({ class = 4, sub = 1, quality = 1, ilvl = 9, req = 25 })), false, "filter: required level over")
    eq(M.MatchesFilter(gear, { reqMax = 0 }, fact({ class = 7, sub = 1, quality = 1, ilvl = 0, req = 0 })), true, "filter: no level needed counts as 0")
    eq(M.MatchesFilter(gear, { quality = 3 }, fact({ class = 4, sub = 1, quality = 3, ilvl = 9, req = 0 })), true, "filter: quality")
    eq(M.MatchesFilter(gear, { quality = 3 }, fact({ class = 4, sub = 1, quality = 2, ilvl = 9, req = 0 })), false, "filter: another quality")
    -- category and subclass
    eq(M.MatchesFilter(gear, { cat = 4, sub = 1 }, fact({ class = 4, sub = 1, quality = 1, ilvl = 1, req = 0 })), true, "filter: class and subclass")
    eq(M.MatchesFilter(gear, { cat = 4, sub = 1 }, fact({ class = 4, sub = 2, quality = 1, ilvl = 1, req = 0 })), false, "filter: another subclass")
    eq(M.MatchesFilter(gear, { cat = 4 }, nil), false, "filter: a class needs the item's class")
    -- info not loaded yet: fails what needs it, passes what does not
    local early = { class = 4, sub = 1, full = false }
    eq(M.MatchesFilter(gear, { quality = 1 }, early), false, "filter: unloaded item fails a quality filter")
    eq(M.MatchesFilter(gear, { cat = 4 }, early), true, "filter: the class is known before the item loads")
    eq(M.FilterNeedsInfo({ cat = 4, sub = 1, exact = "x" }), false, "filter: category and name need no item info")
    eq(M.FilterNeedsInfo({ usable = {} }), true, "filter: usable needs item info")
    -- an item level range on a g: key reads the key's level and waits for no item info
    local gkey = { kind = "gear", variantKind = "g", variant = "45" }
    eq(M.ItemNeedsInfo(gkey, { ilvlMin = 40 }), false, "filter: a g: key brings its level, no info to wait for")
    eq(M.ItemNeedsInfo({ kind = "item" }, { ilvlMin = 40 }), true, "filter: a plain key waits for the item's level")
    eq(M.ItemNeedsInfo(gkey, { ilvlMin = 40, quality = 2 }), true, "filter: a quality waits for the item")
    eq(M.MatchesFilter(gkey, { ilvlMin = 40, ilvlMax = 50 }, nil), true, "filter: a g: key passes its own item level without item info")
    eq(M.MatchesFilter(gkey, { ilvlMin = 46 }, nil), false, "filter: a g: key under the item level range")
    eq(M.FilterActive({}), false, "filter: nothing set is no filter")
    eq(M.FilterActive({ reqMax = 0 }), true, "filter: a zero bound is a filter")
    -- exact name
    eq(M.MatchesFilter({ name = "Linen Cloth" }, { exact = "linen cloth" }, nil), true, "filter: exact name ignores case")
    eq(M.MatchesFilter({ name = "Bolt of Linen Cloth" }, { exact = "linen cloth" }, nil), false, "filter: exact name is the whole name")
    -- usable
    local plate = fact({ class = 4, sub = 4, req = 40, equip = "INVTYPE_CHEST" })
    eq(M.UsableBy(plate, { level = 60, class = "WARRIOR" }), true, "usable: a warrior wears plate")
    eq(M.UsableBy(plate, { level = 60, class = "MAGE" }), false, "usable: a mage does not wear plate")
    eq(M.UsableBy(plate, { level = 30, class = "WARRIOR" }), false, "usable: too low a level")
    eq(M.UsableBy(plate, { level = 60, class = "HUNTER" }), false, "usable: a hunter stops at mail")
    eq(M.UsableBy(fact({ class = 4, sub = 1, req = 1, equip = "INVTYPE_CHEST" }), { level = 60, class = "WARRIOR" }), true, "usable: anyone wears cloth")
    eq(M.UsableBy(fact({ class = 4, sub = 0, req = 1, equip = "INVTYPE_CLOAK" }), { level = 60, class = "MAGE" }), true, "usable: cloaks are for everyone")
    eq(M.UsableBy(fact({ class = 4, sub = 6, req = 1, equip = "INVTYPE_SHIELD" }), { level = 60, class = "MAGE" }), false, "usable: a mage has no shield")
    eq(M.UsableBy(fact({ class = 4, sub = 6, req = 1, equip = "INVTYPE_SHIELD" }), { level = 60, class = "SHAMAN" }), true, "usable: a shaman has a shield")
    eq(M.UsableBy(fact({ class = 4, sub = 7, req = 1 }), { level = 60, class = "PALADIN" }), true, "usable: a paladin has a libram")
    eq(M.UsableBy(fact({ class = 2, sub = 1, req = 1 }), { level = 60, class = "MAGE" }), true, "usable: weapons are not checked")
    eq(M.UsableBy(nil, { level = 60 }), false, "usable: no item info is not usable")
    -- Classic: warriors and paladins wear plate from 40 (mail before), hunters and shamans mail from 40 (leather before)
    local mail = fact({ class = 4, sub = 3, req = 20, equip = "INVTYPE_CHEST" })
    local leather = fact({ class = 4, sub = 2, req = 20, equip = "INVTYPE_CHEST" })
    local plate30 = fact({ class = 4, sub = 4, req = 30, equip = "INVTYPE_CHEST" })
    eq(M.UsableBy(plate30, { level = 35, class = "WARRIOR" }), false, "usable: a warrior below 40 does not wear plate")
    eq(M.UsableBy(plate30, { level = 35, class = "PALADIN" }), false, "usable: a paladin below 40 does not wear plate")
    eq(M.UsableBy(mail, { level = 35, class = "WARRIOR" }), true, "usable: a warrior below 40 wears mail")
    eq(M.UsableBy(fact({ class = 4, sub = 4, req = 40, equip = "INVTYPE_CHEST" }), { level = 40, class = "WARRIOR" }), true, "usable: a warrior wears plate from 40")
    eq(M.UsableBy(mail, { level = 35, class = "HUNTER" }), false, "usable: a hunter below 40 does not wear mail")
    eq(M.UsableBy(mail, { level = 35, class = "SHAMAN" }), false, "usable: a shaman below 40 does not wear mail")
    eq(M.UsableBy(leather, { level = 35, class = "HUNTER" }), true, "usable: a hunter below 40 wears leather")
    eq(M.UsableBy(fact({ class = 4, sub = 3, req = 40, equip = "INVTYPE_CHEST" }), { level = 40, class = "HUNTER" }), true, "usable: a hunter wears mail from 40")
    eq(M.UsableBy(mail, { class = "HUNTER" }), true, "usable: no level, the class's best type")
    -- row columns
    eq(M.RowLevel({ kind = "gear", variantKind = "g", variant = "42" }, nil), 42, "a g: key names its item level")
    eq(M.RowLevel({ kind = "item" }, fact({ ilvl = 33 })), 33, "a plain key has the item's level")
    eq(M.RowLevel({ kind = "item" }, fact({ ilvl = 0 })), nil, "an item with no level has none")
    eq(M.RowLevel({ kind = "item" }, { ilvl = 33 }), nil, "an unloaded item has no level")
    -- ranges as typed
    local function range(t) local lo, hi, ok = M.ParseRange(t); return tostring(lo) .. "/" .. tostring(hi) .. "/" .. tostring(ok) end
    eq(range("10-40"), "10/40/true", "range: both bounds")
    eq(range(" 10 - 40 "), "10/40/true", "range: spaces")
    eq(range("10+"), "10/nil/true", "range: at least")
    eq(range("-40"), "nil/40/true", "range: at most")
    eq(range("40-10"), "10/40/true", "range: typed the wrong way round")
    eq(range("25"), "25/25/true", "range: exactly")
    eq(range(""), "nil/nil/true", "range: empty clears")
    eq(range("ten"), "nil/nil/false", "range: words are no range")
    eq(range("4-x"), "nil/nil/false", "range: half a range")
    -- item facts and the category tree, with a client that answers
    local savedItem, savedGet = C_Item, GetItemInfo
    C_Item = {
      GetItemInfoInstant = function(id) return id, "t", "s", "INVTYPE_CHEST", 1, 4, 2 end,
      RequestLoadItemDataByID = function() end,
      GetItemInfo = function(id) if id == 910001 then return "Tunic", nil, 3, 25, 20, nil, nil, nil, nil, nil, nil, 4, 2 end end,
      GetItemSubClassInfo = function(c, s) if c == 4 and s <= 2 then return ({ [0] = "Miscellaneous", "Cloth", "Leather" })[s] end end,
    }
    GetItemInfo = nil
    local ok, err = pcall(function()
      local loaded = M.ItemFacts(910001, true)
      eq(loaded.full and loaded.class == 4 and loaded.sub == 2 and loaded.quality == 3 and loaded.ilvl == 25 and loaded.req == 20, true, "facts: a loaded item")
      local unloaded = M.ItemFacts(910002)
      eq(unloaded and unloaded.class == 4 and unloaded.sub == 2 and not unloaded.full, true, "facts: the class is known before the item loads")
      eq(M.ItemFacts(910001) == loaded, true, "facts: kept for the session")
      eq(M.ItemFacts("x"), nil, "facts: no item id")
      eq(M.RequestName(910003) == true and M.RequestName(910003) == false and M.RequestName(nil) == false, true, "request: an item is asked for once, and says so")
      local tree = M.CategoryTree({ { 4, "Armor" }, { 7, "Trade goods" } })
      eq(#tree, 2, "tree: one entry per class")
      eq(tree[1].class == 4 and tree[1].name == "Armor" and #tree[1].subs == 3 and tree[1].subs[2].sub == 1 and tree[1].subs[2].name == "Cloth", true, "tree: the subclasses the client names")
      eq(tree[2].subs, nil, "tree: a class with no named subclass stays flat")
    end)
    C_Item, GetItemInfo = savedItem, savedGet
    eq(ok, true, "facts and tree run on a client that answers: " .. tostring(err))
  end

  -- gear versions of an item (FAL-449)
  do
    local list = { "100", "g:7:60", "g:7:45", "gr:7:12", "gr:7:3", "gr:7:x", "g:8:20", "p:5", "gr:abc:1", "n:Thing" }
    local i = 0
    local map = M.GroupVariants(function() i = i + 1; return list[i] end)
    local order = {}
    for _, v in ipairs(map[7] or {}) do order[#order + 1] = v.key end
    eq(table.concat(order, " "), "g:7:45 g:7:60 gr:7:3 gr:7:12 gr:7:x", "variants: item level versions first by level, then suffixes by number")
    eq(map[7][1].kind == "g" and map[7][1].ilvl == 45 and map[7][3].kind == "gr" and map[7][3].ilvl == nil, true, "variants: a g key carries its item level, a gr key none")
    eq(#map[8] == 1 and map[8][1].variant, "20", "variants: another item has its own list")
    eq(map[100] == nil and map[5] == nil and map.Thing == nil, true, "variants: plain, pet and name keys are no versions")
  end

  eq(U.CoinsShort(0):find("0") ~= nil, true, "coins short zero")
  eq(U.CoinsShort(1250000):find("^125") ~= nil, true, "coins short 125g")
  eq(U.CoinsShort(125000):find("^12.5") ~= nil, true, "coins short 12.5g")
  local silver, copper = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t", "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
  eq(U.CoinsShort(9999), "99" .. silver .. " 99" .. copper, "coins short 99s 99c keeps its copper")
  eq(U.CoinsShort(199), "1" .. silver .. " 99" .. copper, "coins short 1s 99c keeps its copper")
  eq(U.CoinsUnit(4512), "45" .. silver, "coins unit 45s 12c shows one unit")
  eq(U.CoinsUnit(100), "1" .. silver, "coins unit 1s")
  eq(U.CoinsUnit(9999), "99" .. silver, "coins unit 99s 99c stays in silver")
  eq(U.CoinsUnit(-4500), "-45" .. silver, "coins unit negative silver")
  eq(U.CoinsUnit(37), "37" .. copper, "coins unit copper only")
  eq(U.CoinsUnit(125000), U.CoinsShort(125000), "coins unit from 1g on is CoinsShort")
  eq(U.CoinsCompact(999990000):find("^99,?999|T") ~= nil, true, "coins compact keeps 99,999g in full")
  eq(U.CoinsCompact(1234567890):find("^123k|T") ~= nil, true, "coins compact 123k")
  eq(U.CoinsCompact(99999990000):find("^9.9M|T") ~= nil, true, "coins compact 9,999,999g rounds down to 9.9M")
  eq(U.CoinsCompact(-123456780000):find("^-12M|T") ~= nil, true, "coins compact negative 12M")
  eq(U.CoinsShort(-500):sub(1, 1), "-", "coins short negative")
end

do -- own price recorder
  local P, M, Hh = A.Prices, A.Market, A.History
  local c = {}
  P.Fold(c, "100", 5, 50, 7); P.Fold(c, "100", 5, 80); P.Fold(c, "100", 5, 30); P.Fold(c, "100", 5, 60, 9)
  local d = c["100"][5]
  eq(d.o, 50, "candle open"); eq(d.h, 80, "candle high"); eq(d.l, 30, "candle low"); eq(d.c, 60, "candle close")
  eq(d.n, 4, "candle samples"); eq(d.a, 9, "candle available last")
  P.Fold(c, "100", 6, 10); P.Fold(c, "101", 1, 10)
  eq(P.Prune(c, 369, 365), 1, "prune removes old day"); eq(c["101"], nil, "prune drops empty item")
  eq(c["100"][5] ~= nil and c["100"][6] ~= nil, true, "prune keeps recent")

  -- Series merge
  local day0 = 0
  local hist = { { day = 5, t = 5 * 86400, low = 40, high = 90, available = 3 },
    { day = 6, t = 6 * 86400, low = 11, high = 12 } }
  local pts = M.Series(hist, {}, nil, day0, { [5] = d, [6] = { o = 1, h = 2, l = 1, c = 2, n = 1 } })
  eq(pts[1].low, 30, "merge n>=2 low"); eq(pts[1].high, 80, "merge high"); eq(pts[1].open, 50, "merge open")
  eq(pts[1].close, 60, "merge close"); eq(pts[1].samples, 4, "merge samples"); eq(pts[1].value, 60, "value = close")
  eq(pts[2].low, 11, "n<2 keeps Auctionator low"); eq(pts[2].open, nil, "n<2 no open"); eq(pts[2].value, 11, "value = low")

  -- tracked keys, sampling and coalescing with a synchronous queue
  fresh()
  local db = AHLEDGER_DB
  db.sales[1] = { itemID = 100, itemName = "A", t = NOW, qty = 1, gross = 1 }
  db.settings.watchGroups = { { id = "ungrouped", name = "Ungrouped", items = { "gr:200:5", "100", "n:Foo" } } }
  local keys = P.TrackedKeys(db, db.settings, NOW)
  eq(#keys, 2, "tracked: ours + pins, deduped, no name keys"); eq(keys[1], "100", "tracked ours first")
  eq(#P.TrackedKeys(db, db.settings, NOW, (function() local l = { "100", "300" }; local i = 0; return function() i = i + 1; return l[i] end end)()), 3, "tracked all adds keys")

  local queue, prices = {}, { ["100"] = 50, ["gr:200:5"] = 70 }
  P.after = function(fn) queue[#queue + 1] = fn end
  Hh.Current = function(id) return prices[tostring(id)] end
  Hh.PriceByKey = function(k) return prices[k] end
  P.BATCH = 1
  local function drain() while #queue > 0 do table.remove(queue, 1)() end end
  P.Run(); P.Run(); P.Run()   -- two extra triggers while running
  eq(P.state.running, true, "pass running"); eq(P.state.pending, true, "pending recorded")
  drain()
  eq(P.state.passes, 2, "coalesced to one extra pass"); eq(P.state.running, false, "idle after")
  local day = M.DayOf(NOW)
  eq(db.candles["100"][day].n, 2, "one sample per pass"); eq(db.candles["gr:200:5"][day].c, 70, "gear key by price key")
  prices["100"] = 20; P.Run(); drain()
  eq(db.candles["100"][day].l, 20, "later pass folds low"); eq(P.Status().candles, 2, "status candles")
  -- an item that throws is skipped and logged; the pass still ends, so the next pass runs
  local realFold = P.Fold
  P.Fold = function() error("bad candle") end
  prices["100"] = 15; P.Run(); pcall(drain)
  eq(P.state.running, false, "a price error does not leave the pass running")
  eq(A.ErrorLog[#A.ErrorLog] and A.ErrorLog[#A.ErrorLog].event, "price recorder", "the price error is logged")
  P.Fold = realFold
  prices["100"] = 10; P.Run(); drain()
  eq(db.candles["100"][day].l, 10, "the next pass records")
  eq(P.CandleDays(), 365, "default candle days")
  fresh(); eq(next(AHLEDGER_DB.candles), nil, "fresh DB has candles table")
  AHLEDGER_DB = { sales = {} }; A.DB.Init(); eq(type(AHLEDGER_DB.candles), "table", "old saves gain candles")
end

do -- ItemStats, tooltip lines, sparkline, ignored characters, erase
  local IS, T, Q = A.ItemStats, A.Tooltip, A.Query
  fresh()
  local db = AHLEDGER_DB
  local function sale(t, qty, gross, cut, extra)
    local r = { id = #db.sales + 1, t = t, qty = qty, gross = gross, cut = cut, itemID = 100, itemName = "Foo", char = "A-R" }
    for k, v in pairs(extra or {}) do r[k] = v end
    db.sales[#db.sales + 1] = r
  end
  sale(NOW - 100, 2, 200, 10); sale(NOW - 50, 3, 450, 22); sale(NOW - 20 * 86400, 5, 400, 20)
  sale(NOW - 10, 9, 900, 0, { itemID = 200, itemName = "Bar" })
  db.failures[1] = { id = 1, t = NOW - 60, kind = "expired", qty = 3, depositLost = 6, itemID = 100, itemName = "Foo", char = "A-R" }
  db.failures[2] = { id = 2, t = NOW - 70, kind = "cancelled", qty = 1, depositLost = 2, itemID = 100, itemName = "Foo", char = "A-R" }
  db.purchases[1] = { id = 1, t = NOW - 30, qty = 4, price = 240, itemID = 100, itemName = "Foo", char = "A-R" }
  local item = { itemID = 100, name = "Foo" }
  local S7 = IS.Compute(db, item, IS.StartT("7d", NOW))
  eq(S7.soldQty, 5, "is sold qty"); eq(S7.gross, 650, "is gross"); eq(S7.avgSell, 130, "is avg sell")
  eq(S7.minSell, 100, "is min"); eq(S7.maxSell, 150, "is max")
  eq(S7.lastSoldT, NOW - 50, "is last sold t"); eq(S7.lastSoldUnit, 150, "is last sold unit")
  eq(S7.expired, 3, "is expired"); eq(S7.cancelled, 1, "is cancelled"); eq(S7.depositLost, 8, "is deposit lost")
  eq(math.abs(S7.rate - 5 / 8) < 1e-9, true, "is sale rate: sold / (sold + expired)")
  eq(S7.avgBuy, 60, "is avg buy"); eq(S7.lastBoughtUnit, 60, "is last bought unit")
  eq(math.abs(S7.netPerUnit - (130 - 32 / 5 - 60)) < 1e-9, true, "is net per unit")
  local S30 = IS.Compute(db, item, IS.StartT("30d", NOW))
  eq(S30.soldQty, 10, "is 30d sold"); eq(S30.minSell, 80, "is 30d min"); eq(S30.avgSell, 105, "is 30d avg")
  local SA = IS.Compute(db, item, nil)
  eq(SA.soldQty, 10, "is all sold")
  local none = IS.Compute(db, { itemID = 999, name = "Nope" }, nil)
  eq(none.hasTrades, false, "is no trades"); eq(none.rate, nil, "is no rate"); eq(none.netPerUnit, nil, "is no net")
  db.purchases = {}
  eq(IS.Compute(db, item, nil).netPerUnit, nil, "is net only with buys")
  -- Cost basis: no source -> unknown; purchases, then crafts; override wins
  local Co = A.Cost
  eq(Co.Basis(db, item), nil, "cost unknown without source")
  eq(IS.Compute(db, item, nil).cost, nil, "is cost nil"); eq(IS.Compute(db, item, nil).profitPerUnit, nil, "is profit nil without cost")
  -- addon status with the mock client
  eq(select(1, A.Settings.AddonStatus("NoSuchAddon")), "missing", "missing addon status")
  local adb = { recipes = { [501] = { n = "Mine", o = 600, q = 1, r = { { 700, 1 } } } } }
  eq(A.Crafting.AllRecipes(adb)[501].n, "Mine", "all recipes are our cached ones")
  eq(A.Crafting.Count(adb), 1, "crafting count is our cached recipes"); eq(A.Crafting.Count({}), 0, "no cached recipes, no count")
  db.purchases[1] = { id = 1, t = NOW - 30, qty = 4, price = 240, itemID = 100, itemName = "Foo", char = "A-R" }
  db.purchases[2] = { id = 2, t = NOW - 40 * 86400, qty = 6, price = 480, itemID = 100, itemName = "Foo", char = "A-R" }
  local pc, psrc = Co.Basis(db, item)
  eq(pc, 72, "cost purchases weighted all time"); eq(psrc, "purchases", "cost source purchases")
  Co.SetOverride(db, item, 50)
  local oc, osrc = Co.Basis(db, item)
  eq(oc, 50, "cost override wins"); eq(osrc, "override", "cost source override")
  local SC = IS.Compute(db, item, IS.StartT("7d", NOW))
  eq(math.abs(SC.profitPerUnit - (130 - 32 / 5 - 50)) < 1e-9, true, "is profit per unit")
  eq(math.abs(SC.profitPct - SC.profitPerUnit / 50 * 100) < 1e-9, true, "is profit pct")
  local pl = A.Tooltip.BuildLines(SC, nil, (function() local c = A.Tooltip.Defaults(); c.lines.paid = "always"; return c end)(), false, NOW)
  local paidLine
  for _, l in ipairs(pl) do if l.key == "paid" and not paidLine then paidLine = l end end
  eq(paidLine ~= nil, true, "paid line shown"); eq(paidLine and (paidLine.text .. paidLine.right):find("manual", 1, true) ~= nil, true, "paid line names source")
  Co.SetOverride(db, item, nil)
  eq(Co.Basis(db, item), 72, "override cleared")
  eq(db.costOverrides["100"], nil, "override removed from db")
  -- Q.Items: avg cost, profit and profit % of the range
  local rows = Q.Items(db, "7d", nil, NOW, nil, "itemName", true)
  local foo
  for _, r in ipairs(rows) do if r.itemName == "Foo" then foo = r end end
  eq(foo.avgCost, 72, "items avg cost"); eq(foo.costSource, "purchases", "items cost source")
  eq(foo.profit, 650 - 32 - 8 - 72 * 5, "items profit"); eq(math.abs(foo.profitPct - foo.profit / 360 * 100) < 1e-9, true, "items profit pct")
  local bar
  for _, r in ipairs(rows) do if r.itemName == "Bar" then bar = r end end
  eq(bar.avgCost, nil, "items no cost"); eq(bar.profit, nil, "items no profit without cost")
  eq(Co.ParseMoney("12g 5s 3c"), 120503, "parse g s c"); eq(Co.ParseMoney("12.5"), 125000, "parse plain gold")
  eq(Co.ParseMoney("5s"), 500, "parse silver"); eq(Co.ParseMoney("abc"), nil, "parse junk")
  eq(Co.ParseMoney("1050s"), 105000, "silver rolls over: 1050s is 10g 50s"); eq(Co.ParseMoney("250c"), 250, "copper rolls over: 250c is 2s 50c")
  eq(Co.ParseMoney("1g 150s 5c"), 25005, "rollover adds up across units"); eq(Co.ParseMoney("5b"), nil, "b is no unit")
  local pi, pv = Co.ParseCommand("|cffffffff|Hitem:100::::::::|h[Foo Bar]|h|r 3g 50s")
  eq(pi.itemID, 100, "cmd id"); eq(pv, 35000, "cmd value")
  pi, pv = Co.ParseCommand("Silk Cloth 2")
  eq(pi.name, "Silk Cloth", "cmd name"); eq(pv, 20000, "cmd name value")
  pi, pv = Co.ParseCommand("Silk Cloth clear")
  eq(pv, false, "cmd clear"); eq(Co.ParseCommand("Silk Cloth"), nil, "cmd needs amount")
  A.SlashHandler("cost Silk Cloth 1g")
  eq(AHLEDGER_DB.costOverrides["n:Silk Cloth"], 10000, "slash sets override")
  A.SlashHandler("cost Silk Cloth clear")
  eq(AHLEDGER_DB.costOverrides["n:Silk Cloth"], nil, "slash clears override")
  db.sales[#db.sales + 1] = { id = 99, t = NOW, qty = 1, gross = 50, cut = 0, itemName = "Baz", char = "A-R" }
  eq(IS.Compute(db, { name = "Baz" }, nil).soldQty, 1, "is name-only match")
  eq(IS.Compute(db, { itemID = 5, name = "Baz" }, nil).soldQty, 1, "is id item matches name-only record")

  -- cache
  local calls = 0
  local function f() calls = calls + 1; return calls end
  IS.Invalidate()
  eq(IS.Cached("k", NOW, f), 1, "cache miss"); eq(IS.Cached("k", NOW + 4, f), 1, "cache hit")
  eq(IS.Cached("k", NOW + 6, f), 2, "cache expires")
  A.Data.Changed()
  eq(IS.Cached("k", NOW + 6, f), 3, "cache invalidated on data change")

  -- trend
  local function hist(prices, avail)
    local h = {}
    for i, p in ipairs(prices) do h[i] = { t = NOW - (#prices - i) * 86400, low = p, available = avail and avail[i] } end
    return h
  end
  local cfg = { trendThreshold = 5, lowSupply = 5 }
  local m = IS.Market(hist({ 100, 104, 110 }, { 10, 8, 3 }), nil, cfg)
  eq(m.dir, "up", "trend up"); eq(math.abs(m.pct - 10) < 1e-9, true, "trend pct")
  eq(m.listedNow, 3, "listed now"); eq(m.avgListed, 7, "avg listed"); eq(m.lowSupply, false, "not low supply")
  eq(IS.Market(hist({ 100, 90 }), nil, cfg).dir, "down", "trend down")
  eq(IS.Market(hist({ 100, 103 }), nil, cfg).dir, "stable", "trend stable below threshold")
  eq(IS.Market(hist({ 100, 105 }), nil, cfg).dir, "up", "threshold inclusive")
  eq(IS.Market(hist({ 100, 110 }), nil, { trendThreshold = 20 }).dir, "stable", "custom threshold")
  eq(IS.Market(hist({ 10, 10 }, { 2, 3 }), nil, cfg).lowSupply, true, "low supply flag")
  local ne = IS.Market(hist({ 100 }), nil, cfg)
  eq(ne.enough, false, "not enough history"); eq(ne.n, 1, "history n"); eq(ne.need, 2, "history need")
  eq(IS.Market(hist({ 100, 120, 130 }), NOW - 1, cfg).enough, false, "period limits points")
  -- 1d: Auctionator's points sit at day starts, one per day; 1d compares today's with yesterday's
  do
    local daily = {}
    for i, p in ipairs({ 80, 100, 110 }) do daily[i] = { t = NOW - 3600 - (3 - i) * 86400, low = p } end
    local m1 = IS.Market(daily, IS.MarketStartT("1d", NOW), cfg)
    eq(m1.enough, true, "1d market has two daily points"); eq(m1.n, 2, "1d market leaves out the day before yesterday")
    eq(math.abs(m1.pct - 10) < 1e-9, true, "1d trend is today against yesterday")
  end
  -- no scan today: the 2-day window counts back from the newest point, and the tooltip shows its age
  do
    local DAY = 86400
    local stale = {}
    for i, p in ipairs({ 80, 100, 100 }) do stale[i] = { t = NOW - 3600 - (4 - i) * DAY, low = p } end -- 3, 2 and 1 days old
    local lastT = stale[3].t
    eq(IS.Market(stale, IS.MarketStartT("1d", NOW), cfg).enough, false, "from now, a day without a scan leaves one point")
    local ms = IS.Market(stale, IS.MarketStartT("1d", NOW, lastT), cfg)
    eq(ms.enough, true, "1d without a scan today reads the newest two points"); eq(ms.n, 2, "1d without a scan: two points")
    eq(ms.dir, "stable", "1d without a scan: trend of yesterday against the day before"); eq(ms.lastT, lastT, "market result keeps the newest point's time")
    eq(IS.MarketStartT("1d", NOW, NOW - 3600), IS.MarketStartT("1d", NOW), "a point today leaves the window alone")
    eq(IS.Market({ stale[3] }, IS.MarketStartT("1d", NOW, lastT), cfg).enough, false, "one point in all stays not enough history")
  end
  eq(IS.MarketStartT("7d", NOW), IS.StartT("7d", NOW), "7d market window unchanged")
  eq(IS.MarketStartT("all", NOW), nil, "all-time market window unbounded")
  eq(#IS.Downsample({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }, 5), 5, "downsample")
  eq(IS.Downsample({ 1, 3 }, 5)[2], 3, "downsample short list untouched")

  -- sparkline
  local sp = T.Sparkline({ 1, 2, 3, 4, 5 }, { height = 12, color = { 10, 20, 30 } })
  local bars = 0
  for _ in sp:gmatch("|T") do bars = bars + 1 end
  eq(bars, 5, "sparkline bar count")
  eq(select(2, T.Sparkline({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }):gsub("|T", "")), 7, "sparkline max bars")
  local hs = T.BarHeights({ 10, 20, 30 }, 12)
  eq(hs[1], 2, "min bar height"); eq(hs[3], 12, "max bar height"); eq(hs[2], 7, "mid bar height")
  eq(T.BarHeights({ 5, 5 }, 12)[1], 6, "flat bars half height")
  eq(sp:find("WHITE8X8:2:3:0:%-5:8:8:0:8:0:8:10:20:30|t", 1) ~= nil, true, "sparkline bottom aligned offset and colour")
  eq(sp:find("WHITE8X8:12:3:0:0:", 1, true) ~= nil, true, "tallest bar offset 0")
  eq(T.Sparkline({}), "", "empty sparkline")

  -- session, weekly reset, wallet
  do
    local Q3, W = A.Query, A.Wallet
    local T0 = 1700000000
    local reset = Q3.LastWeeklyReset(T0, nil)
    eq(reset <= T0 and T0 - reset < 7 * 86400, true, "reset within a week")
    eq(date("!%w %H:%M", reset), "2 15:00", "fallback reset is Tuesday 15:00 UTC")
    eq(Q3.LastWeeklyReset(T0, 3600), T0 + 3600 - 7 * 86400, "reset from the client's seconds until reset")
    eq(Q3.LastWeeklyReset(T0, 99 * 86400), reset, "bad seconds until reset falls back")
    fresh(); AHLEDGER_DB.sessionStart = NOW - 600
    eq(Q3.RangeStart("session", NOW), NOW - 600, "session start from the db")
    eq(Q3.RangeStart("reset", NOW) <= NOW, true, "reset range start")
    AHLEDGER_DB.sales[1] = { id = 1, t = NOW - 300, qty = 1, gross = 100, cut = 5, itemName = "S", char = "A-R" }
    AHLEDGER_DB.sales[2] = { id = 2, t = NOW - 3000, qty = 1, gross = 100, cut = 5, itemName = "S", char = "A-R" }
    eq(Q3.Totals(AHLEDGER_DB, "session", nil, NOW).soldCount, 1, "session range filters records")
    eq(A.Market.StartT("session", NOW), NOW - 600, "market start for session")
    eq(A.Market.StartT("bogus", NOW), nil, "market start unknown")
    -- wallet
    fresh()
    local g = AHLEDGER_DB
    local d0 = math.floor(NOW / 86400)
    W.Record(g, "A-R", 1000, (d0 - 4) * 86400 + 100); W.Record(g, "A-R", 1500, (d0 - 4) * 86400 + 5000)
    W.Record(g, "A-R", 2000, (d0 - 2) * 86400); W.Record(g, "B-R", 300, (d0 - 1) * 86400)
    local ser = W.Series(g, nil, nil, NOW)
    eq(#ser, 5, "wallet days"); eq(ser[1].value, 1500 + 300, "wallet backfills a new alt flat")
    eq(ser[3].value, 2000 + 300, "wallet carries forward"); eq(ser[5].value, 2300, "wallet today"); eq(ser[2].change, 0, "wallet change")
    eq(ser[3].change, 500, "wallet change up")
    eq(#W.Series(g, "B-R", nil, NOW), 2, "wallet per character")
    eq(#W.Series(g, nil, NOW - 2 * 86400, NOW), 3, "wallet range")
    A.Query.SetIgnored(g.settings, "B-R", true)
    eq(W.Series(g, nil, nil, NOW)[5].value, 2000, "wallet skips ignored characters")
    A.Query.SetIgnored(g.settings, "B-R", false)
    local sm = W.Summary(W.Series(g, nil, nil, NOW))
    eq(sm.high, 2300, "wallet high"); eq(sm.low, 1800, "wallet low"); eq(sm.diff, 500, "wallet diff")
    eq(#W.Series({ gold = {} }, nil, nil, NOW), 0, "wallet empty")
    do -- FAL-639: past W.MAX_BREAKDOWN characters the hover keeps the richest and sums the rest
      local m = { gold = {}, settings = {} }
      local n = W.MAX_BREAKDOWN + 3
      for i = 1, n do W.Record(m, "C" .. i .. "-R", i * 100, NOW - 60) end
      local p = W.Series(m, nil, nil, NOW)[1]
      local kept, smallest = 0, math.huge
      for _, v in pairs(p.chars) do kept = kept + 1; smallest = math.min(smallest, v) end
      eq(kept, W.MAX_BREAKDOWN, "the hover names MAX_BREAKDOWN characters")
      eq(smallest, 400, "the richest ones: the three poorest fold")
      eq(p.more == 3 and p.moreValue == 100 + 200 + 300, true, "the rest are counted and summed")
      eq(W.NetWorth(m, nil, nil, NOW)[1].chars, nil, "net worth points carry no breakdown")
    end
    W.Prune(g, NOW + 900 * 86400); eq(next(g.gold["A-R"]), nil, "wallet prune")
    -- recorder
    fresh(); GetMoney = function() return 4242 end
    -- the client's order: PLAYER_LOGIN (no payload), then PLAYER_ENTERING_WORLD (isInitialLogin, isReloadingUi)
    A.Events.Dispatch("PLAYER_LOGIN"); A.Events.Dispatch("PLAYER_ENTERING_WORLD", true, false)
    eq(AHLEDGER_DB.gold["Hero-Realm"][math.floor(NOW / 86400)], 4242, "gold snapshot on login")
    eq(AHLEDGER_DB.sessionStart, NOW, "login starts a session")
    AHLEDGER_DB.sessionStart = NOW - 99
    A.Events.Dispatch("PLAYER_LOGIN"); A.Events.Dispatch("PLAYER_ENTERING_WORLD", false, true)
    eq(AHLEDGER_DB.sessionStart, NOW - 99, "reload keeps the session")
    A.Events.Dispatch("PLAYER_ENTERING_WORLD", false, false)
    eq(AHLEDGER_DB.sessionStart, NOW - 99, "a loading screen keeps the session")
    -- a 0 read while loading or logging out keeps the day's real balance; PLAYER_MONEY's 0 is real
    local today = math.floor(NOW / 86400)
    GetMoney = function() return 0 end
    A.Events.Dispatch("PLAYER_LOGIN"); A.Events.Dispatch("PLAYER_ENTERING_WORLD", false, true); A.Events.Dispatch("PLAYER_LOGOUT")
    eq(AHLEDGER_DB.gold["Hero-Realm"][today], 4242, "a 0 read at login, entering the world or logout is not written")
    A.Events.Dispatch("PLAYER_MONEY")
    eq(AHLEDGER_DB.gold["Hero-Realm"][today], 0, "PLAYER_MONEY writes a real 0")
    GetMoney = function() return 777 end; A.Events.Dispatch("PLAYER_ENTERING_WORLD")
    eq(AHLEDGER_DB.gold["Hero-Realm"][today], 777, "entering the world writes the balance")
    GetMoney = nil; fresh()
  end

  -- crafting
  do
    local Cr = A.Crafting
    fresh()
    local d7 = AHLEDGER_DB
    eq(Cr.Add(d7, 1, { o = 100, q = 2, r = { { 10, 3 }, { 11, 1 } }, n = "Potion", p = "Alchemy" }), true, "recipe added")
    eq(Cr.Add(d7, 2, { o = 100, r = {} }), false, "recipe without reagents"); eq(Cr.Add(d7, "x", {}), false, "recipe bad id")
    eq(Cr.Add(d7, 3, { o = 101, r = { { 10, 0 }, { "bad", 1 } } }), false, "recipe with unusable reagents")
    eq(Cr.Count(d7), 1, "recipe count"); eq(d7.recipes[1].q, 2, "recipe quantity")
    eq(Cr.Add(d7, 4, { o = 101, q = -1, r = { { 10, 1 } } }), true, "recipe default quantity"); eq(d7.recipes[4].q, 1, "quantity defaults to 1")
    d7.recipes[4] = nil
    -- schematic reading
    local basic = 1
    local rec = Cr.FromSchematic({ outputItemID = 100, quantityMin = 1, quantityMax = 3, reagentSlotSchematics = {
      { reagents = { { itemID = 10 }, { itemID = 12 } }, quantityRequired = 3, reagentType = 1 },
      { reagents = { { itemID = 11 } }, quantityRequired = 1 },
      { reagents = { { itemID = 99 } }, quantityRequired = 1, reagentType = 2 },
      { reagents = {}, quantityRequired = 2, reagentType = 1 } } }, "Potion", "Alchemy", basic)
    eq(#rec.r, 2, "schematic keeps basic reagents with an item"); eq(rec.r[1][1], 10, "schematic first reagent of a slot"); eq(rec.q, 2, "schematic average output")
    eq(Cr.FromSchematic({ outputItemID = 100, reagentSlotSchematics = {} }, "x", nil, basic), nil, "schematic without reagents")
    eq(Cr.FromSchematic("garbage", "x", nil, basic), nil, "schematic garbage"); eq(Cr.FromSchematic({}, "x", nil, basic), nil, "schematic empty")
    -- price chain order and failures
    local calls = {}
    local chain = Cr.PriceChain({
      auctionator = function(id) calls[#calls + 1] = "a"; if id == 3 then error("boom") end return (id == 1 or id == 2) and 222 or nil end,
      cost = function(id) calls[#calls + 1] = "c"; return id == 4 and 444 or nil end,
      candle = function(id) calls[#calls + 1] = "k"; return id == 5 and 555 or nil end })
    local p1, s1 = chain(1); eq(p1, 222, "chain asks Auctionator first"); eq(s1, "auctionator", "chain source")
    local p2, s2 = chain(2); eq(p2, 222, "chain second id from Auctionator"); eq(s2, "auctionator", "chain second source")
    eq(select(2, chain(4)), "cost", "chain own cost"); eq(select(2, chain(5)), "candle", "chain own candle"); eq(chain(3), nil, "chain survives a failing source and finds nothing")
    eq(Cr.PriceChain({})(1), nil, "chain without sources")
    -- rows with own stats, held, sorting; the product sells at DealMath's price (DEDeals.ItemMarket, stubbed: m)
    local prices = { [10] = 100, [11] = 50, [100] = 1000 }
    local po = function(id) return prices[id], prices[id] and "auctionator" or nil end
    local distrust = {}
    local function mkt(id)
      local q = { ok = not distrust[id], reason = distrust[id] and "thin" or nil }
      return { q = q, ok = q.ok and prices[id] ~= nil, sell = prices[id], demand = math.huge, listed = 0, deposit = 0 }
    end
    Cr.Add(d7, 2, { o = 200, q = 1, r = { { 10, 10 } }, n = "Other" })
    prices[200] = 900
    local items = { { itemName = "Potion", itemID = 100, saleRate = 0.8, perDay = 1.5, soldQty = 12, gross = 1200, cut = 120 } }
    local rows, rst = Cr.Rows(d7, po, items, function(id) return id == 10 and 7 or 0 end, function(id) return id == 100 and "Potion" or nil end, mkt)
    eq(#rows, 1, "a craft that loses money is no row (FAL-344)"); eq(rst.noData, 0, "every price trusted")
    eq(rows[1].itemName, "Potion", "the paying craft"); eq(rows[1].saleRate, 0.8, "own sale rate"); eq(rows[1].perDay, 1.5, "own per day")
    eq(rows[1].sell, 1900, "sells within the day: expected = after the cut of the item's AH (faction 5%)"); eq(rows[1].canCraft, 0, "can make needs every reagent")
    -- Plan weighs every priced recipe at its own horizon: the losing craft too, the deal's row the same table
    eq(#rst.priced == 2 and rawequal(rst.priced[1], rows[1]) and rst.priced[2].itemName, "Other", "every priced recipe reaches st.priced, the deals first")
    eq(rst.priced[2].profit < 0 and rst.priced[2].cost, 1000, "a losing craft keeps its cost and profit there")
    prices[200] = 1200
    local paid = Cr.Rows(d7, po, items, function() return 0 end, nil, mkt)
    eq(paid[2] and paid[2].itemName, "Other", "name falls back to the recipe name"); eq(paid[2].profit, 1140 - 1000, "row profit uses the default cut")
    -- a cooldown craft (Transmute: Arcanite, Mooncloth) is the Cooldowns list's alone: no row, not priced, not unlearned (FAL-614)
    Cr.Add(d7, 17187, { o = 200, q = 1, r = { { 11, 1 } }, n = "Transmute" })
    local cdLearn = { list = { { id = 18560, itemID = 9001, row = {}, recipe = { o = 200, q = 1, r = { { 11, 1 } } } },
      { id = 3, itemID = 9002, row = {}, recipe = { o = 200, q = 1, r = { { 11, 2 } } } } }, offer = function() return {} end }
    local cdRows, cdSt = Cr.Rows(d7, po, items, function() return 0 end, nil, mkt, nil, cdLearn)
    eq(#cdRows == 2 and #cdSt.priced, 2, "a cached cooldown craft is neither a row nor priced")
    eq(#cdSt.unlearned == 1 and cdSt.unlearned[1].recipeID, 3, "an unlearned cooldown craft is no row, an unlearned craft is")
    d7.recipes[17187] = nil
    -- data DealMath does not trust, a material's or the product's: no row, counted (FAL-344)
    distrust[10] = true
    local nd, ndst = Cr.Rows(d7, po, items, function() return 0 end, nil, mkt)
    eq(#nd == 0 and ndst.noData, 2, "an untrusted material: both crafts are not enough data")
    eq(#ndst.priced == 2 and ndst.priced[1].cost ~= nil and ndst.priced[1].profit, nil, "not enough data: priced, with no profit")
    -- the minimum profit per craft (Crafting.Floor) holds for the would-be deals: Other makes 140 today, Potion 1550
    eq(select(2, Cr.Rows(d7, po, items, function() return 0 end, nil, mkt, 1000)).noData, 1, "a would-be deal under the minimum is not counted")
    distrust[10], distrust[100] = nil, true
    nd, ndst = Cr.Rows(d7, po, items, function() return 0 end, nil, mkt)
    eq(#nd == 1 and nd[1].itemName == "Other" and ndst.noData, 1, "an untrusted product: not enough data")
    -- counted only when it would pay at today's prices: not a craft that loses anyway, nor a product with no price
    distrust[100], distrust[10], prices[200] = nil, true, 900
    nd, ndst = Cr.Rows(d7, po, items, function() return 0 end, nil, mkt)
    eq(#nd == 0 and ndst.noData, 1, "a craft that loses at today's price is no would-be deal")
    prices[200], prices[100] = 1200, nil
    nd, ndst = Cr.Rows(d7, po, items, function() return 0 end, nil, mkt)
    eq(#nd == 0 and ndst.noData, 1, "a product with no price is no would-be deal: a scan cannot make it one")
    distrust[10], prices[100] = nil, 1000
    distrust[100], prices[200] = nil, 900
    local rows2 = Cr.Rows(d7, po, items, function(id) return 100 end, nil, mkt)
    eq(rows2[1].canCraft >= 1, true, "can make with enough held")
    -- Breakdown (AHL-89): the one cost path behind the list rows and the craft detail
    do
      local rec = d7.recipes[1] -- 2 x Potion from 3 x item 10 and 1 x item 11
      local bd = Cr.Breakdown(rec, po, 0.05, nil, { heldOf = function(id) return id == 10 and 7 or 2 end, depositOf = function(id) return 30 end })
      eq(#bd.reagents, 2, "breakdown lists every reagent"); eq(bd.reagents[1].itemID, 10, "breakdown reagent order")
      eq(bd.reagents[1].qty, 3, "reagent qty"); eq(bd.reagents[1].unit, 100, "reagent unit price"); eq(bd.reagents[1].source, "auctionator", "reagent source")
      eq(bd.reagents[1].cost, 300, "line cost is qty x unit"); eq(bd.reagents[2].cost, 50, "second line cost"); eq(bd.reagents[1].held, 7, "units held")
      eq(bd.cost, bd.reagents[1].cost + bd.reagents[2].cost, "total cost is the sum of the lines"); eq(#bd.missing, 0, "nothing missing")
      eq(bd.outQty, 2, "output units per craft"); eq(bd.unitSell, 1000, "sale price per unit"); eq(bd.gross, 2000, "gross = unit x output")
      eq(bd.cutAmt, 100, "the cut is 5% of the sale"); eq(bd.net, bd.gross - bd.cutAmt, "net = gross - cut"); eq(bd.deposit, 60, "deposit per product unit x output")
      eq(bd.profit, bd.gross - bd.cutAmt - bd.cost, "profit = sale - cut - materials"); eq(bd.profit, 1550, "profit value")
      eq(math.abs(bd.margin - bd.profit / bd.cost) < 1e-9, true, "margin = profit / cost"); eq(bd.reason, nil, "no reason when priced")
      eq(Cr.Breakdown(rec, po, 0.15).cutAmt, 300, "a 15% AH cuts 15% of the sale")
      eq(bd.perHour, nil, "no pace: no per-hour profit"); eq(bd.craftsPerHour, nil, "no pace: no crafts per hour")
      local paced = Cr.Breakdown(rec, po, 0.05, nil, { unitsPerHour = 20 })
      eq(paced.craftsPerHour, 10, "20 units an hour of a 2-unit craft is 10 crafts an hour"); eq(paced.perHour, 15500, "per hour = profit per craft x crafts an hour")
      -- a missing price: no cost and no profit, with the reason; the priced lines stay
      prices[11] = nil
      bd = Cr.Breakdown(rec, po, 0.05)
      eq(Cr.Breakdown(rec, po, 0.05, nil, { unitsPerHour = 20 }).perHour, nil, "no per-hour profit without a profit")
      eq(bd.profit, nil, "no fake profit with a missing price"); eq(bd.cost, nil, "no total cost with a missing price"); eq(bd.margin, nil, "no margin without profit")
      eq(#bd.missing, 1, "one missing price"); eq(bd.missing[1], 11, "the unpriced reagent is listed"); eq(bd.reason, "no price for 1 material", "missing price reason")
      eq(bd.reagents[2].unit, nil, "unpriced line has no unit price"); eq(bd.reagents[1].cost, 300, "priced lines keep their cost"); eq(bd.net, 1900, "sale side still computed")
      prices[11] = 50; prices[100] = nil
      bd = Cr.Breakdown(rec, po, 0.05)
      eq(bd.profit, nil, "no profit without a sale price"); eq(bd.reason, "no sale price", "sale price reason"); eq(bd.gross, nil, "no gross without a sale price"); eq(bd.cost, 350, "cost still known")
      prices[100] = 1000
      -- a vendor-sourced reagent is priced at the vendor price, after the other sources
      local chain = Cr.PriceChain({ auctionator = function(id) return id == 10 and 100 or id == 100 and 1000 or nil end,
        vendor = function(id) return id == 11 and 40 or nil end })
      bd = Cr.Breakdown(rec, chain, 0.05)
      eq(bd.reagents[2].source, "vendor", "vendor source"); eq(bd.reagents[2].unit, 40, "vendor reagent uses the vendor price"); eq(bd.cost, 340, "cost with a vendor price")
      -- with the deal math (opts.market): the product's sell chance within C.SELL_DAYS, its deposit lost when unsold
      local m100 = { q = { ok = true }, ok = true, sell = 1000, demand = 1, listed = 0, deposit = 30 }
      local function dmkt(id) return id == 100 and m100 or mkt(id) end
      bd = Cr.Breakdown(rec, po, 0.05, nil, { market = dmkt })
      local c = A.DealMath.Sold(1, Cr.SELL_DAYS, 2, 0) / 2
      eq(math.abs(bd.chance - c) < 1e-9 and c < 1, true, "chance = the share of the 2 units sold within the day")
      eq(bd.deposit, 60, "deposit per unit x output"); eq(bd.expected, math.floor(c * 1900 - (1 - c) * 60), "expected = chance x net - (1 - chance) x deposit")
      eq(bd.profit, bd.expected - 350, "profit = expected - materials"); eq(bd.sellSource, "realistic", "sells at DealMath's price")
      m100.own = { chance = 0.2, sold = 2, closed = 5 }
      local own = c * (1 + 0.5 * (0.2 / A.DealMath.Sold(1, Cr.SELL_DAYS, 1, 0) - 1))
      eq(math.abs(Cr.Breakdown(rec, po, 0.05, nil, { market = dmkt }).chance - own) < 1e-9 and own < c, true,
        "your own sell chance blended in (5 closed postings weigh half)")
      m100.own, m100.ok = nil, false
      bd = Cr.Breakdown(rec, po, 0.05, nil, { market = dmkt })
      eq(bd.noData == true and bd.profit == nil and bd.reason == "not enough data", true, "a product DealMath does not trust: no profit")
      distrust[11] = true
      bd = Cr.Breakdown(rec, po, 0.05, nil, { market = mkt })
      eq(bd.reagents[2].noData == "thin" and bd.profit == nil and bd.cost == 350, true, "an untrusted material: the line says why, no profit")
      distrust[11] = nil
      -- the Crafts list and the breakdown are one computation
      for _, r in ipairs(rows) do
        local b = Cr.Breakdown(r.recipe, po, r.cutRatio, nil, { market = function(id) return mkt(id, r.ah) end })
        eq(r.profit, b.profit, "list profit equals the breakdown profit: " .. r.itemName); eq(r.cost, b.cost, "list cost equals the breakdown cost: " .. r.itemName)
        eq(r.sell, b.expected, "list sell equals the breakdown expected: " .. r.itemName); eq(r.margin, b.margin, "list margin equals the breakdown margin: " .. r.itemName)
      end
    end
    -- Known recipes only off: the recipes no character knows join as unlearned rows (FAL-447)
    do
      local none = function() return 0 end
      eq(table.concat(Cr.KnownBy({ knownRecipes = { ["A-R"] = { [7] = true } } }, 7, { kb = { ["B-R"] = true } }), ","), "A-R,B-R",
        "known by: the recipe cache's knowers and the characters marked as knowing it")
      eq(#Cr.KnownBy({}, 7, {}, {}), 0, "known by: nobody for a recipe no one is recorded for")
      local offers = 0
      local un = { list = {
        { id = 900, itemID = 901, row = { itemID = 901 }, recipe = { o = 100, q = 2, r = { { 10, 3 }, { 11, 1 } }, p = "Alchemy" }, can = { "A-R" } },
        { id = 901, itemID = 902, row = { itemID = 902 }, recipe = { o = 200, q = 1, r = { { 10, 10 } } } },
        { id = 902, itemID = 903, row = { itemID = 903 }, recipe = { o = 100, q = 1, r = { { 10, 1 } } } } },
        offer = function(row) offers = offers + 1; return { price = row.itemID == 901 and 3100 or nil } end }
      d7.knownRecipes = { ["A-Realm"] = { [1] = true } }
      local kr, kst = Cr.Rows(d7, po, items, none, nil, mkt, 0, un)
      d7.knownRecipes = nil
      local rich = function() return 1000 end
      local asked = offers
      local r2, rst = Cr.Rows(d7, po, items, rich, nil, mkt, 0, un)
      offers = asked
      eq(r2[1].canCraft > 0 and rst.unlearned[1].canCraft == 0 and rst.unlearned[2].canCraft == 0, true,
        "an unlearned recipe can be made 0 times, whatever the bags hold")
      eq(#kr, 1, "unlearned rows never join the known rows")
      eq(#kr[1].knownBy, 1, "a known row names who knows it")
      eq(kr[1].who ~= nil and kr[1].who:find("A", 1, true) ~= nil, true, "and its short names")
      eq(kr[1].unlearned, nil, "a known row is not unlearned")
      eq(#kst.priced, 2, "unlearned crafts are not in the priced list Plan weighs")
      eq(#kst.unlearned, 2, "the unlearned crafts that make money: the loser (200) is left out")
      local u1 = kst.unlearned[1]
      eq(u1.unlearned == true and u1.knownBy == nil and u1.who == nil, true, "an unlearned row has no knowers")
      eq(u1.recipePrice, 3100, "its recipe price from the offer")
      eq(u1.payback, math.ceil(3100 / u1.profit), "payback = recipe price / profit per craft")
      eq(u1.learn.row.itemID, 901, "it keeps the recipe item's data")
      eq(u1.learn.can[1], "A-R", "and who could learn it")
      eq(u1.named, false, "a name the client has not given: not named")
      local u2 = kst.unlearned[2]
      eq(u2.recipePrice == nil and u2.payback == nil, true, "no recipe price: no payback")
      eq(offers, 2, "the recipe's price is asked only for crafts that make money")
      eq(kst.noData, 0, "unlearned crafts are not counted as missing data")
      local _, again = Cr.Rows(d7, po, items, none, nil, mkt, 0, nil)
      eq(#again.unlearned, 0, "without the unlearned list: none")
      eq(#Cr.Missing(kst.unlearned, 5, none), 0, "no shopping list for a recipe no character knows")
      -- trust of the product, once per product and AH
      local realTrust, contexts, assessed = A.Trust, 0, {}
      A.Trust = { Assess = function(ctx, price, cut, opts)
        assessed[#assessed + 1] = { price = price, cut = cut, noMargin = opts and opts.noMargin }
        return { level = "medium", score = 55, checks = {} }
      end }
      local both = { kr[1], u1 }
      local cache = {}
      Cr.AssessRows(both, function(id, ah) contexts = contexts + 1; return { id = id, ah = ah } end, cache)
      A.Trust = realTrust
      eq(contexts, 1, "one product, one context")
      eq(#assessed, 1, "and one assessment")
      eq(assessed[1].price, math.floor(kr[1].cost / 2), "the price asked is the cost of one product unit")
      eq(assessed[1].noMargin, true, "without the margin check")
      eq(kr[1].trust.score == 55 and u1.trustLevel == "medium" and u1.trustScore == 55, true, "each row carries the trust")
      Cr.AssessRows({ kr[1] }, function() contexts = contexts + 1; return {} end, cache)
      eq(contexts, 1, "a kept cache answers without asking again")
      local bad = { { itemID = 5, ah = "faction", cost = 10, cutRatio = 0.05, recipe = { q = 1 } } }
      Cr.AssessRows(bad, function() error("boom") end)
      eq(bad[1].trust, nil, "a context that fails: no trust, no error")
    end
    -- missing materials for a batch
    local miss, used = Cr.Missing({ rows[1], { profit = -145, recipe = d7.recipes[2] } }, 5, function(id) return id == 10 and 20 or 0 end)
    eq(used, 1, "only profitable recipes counted (other loses money)")
    eq(#miss, 1, "missing mats: enough of the first on hand"); eq(miss[1].itemID, 11, "missing second reagent only"); eq(miss[1].need, 5, "missing quantity")
    local miss2 = Cr.Missing(rows, 5, function() return 0 end)
    local needs = {}; for _, m in ipairs(miss2) do needs[m.itemID] = m.need end
    eq(needs[10], 15, "missing need for the batch"); eq(needs[11], 5, "missing second reagent")
    local specs, skipped = Cr.ShoppingSpecs(miss2, function(id) return id == 10 and "Mat A" or nil end)
    eq(#specs, 1, "specs skip unnamed"); eq(skipped, 1, "skipped count"); eq(specs[1].quantity, 15, "spec quantity"); eq(specs[1].isExact, true, "spec exact")
    eq(Cr.Batch({ craftBatch = 10 }), 10, "batch setting"); eq(Cr.Batch({ craftBatch = 7 }), 5, "batch fallback")
    -- minimum profit per craft: a listed choice or off; the bound is inclusive
    eq(Cr.MinProfit({ craftMinProfit = 500 }), 500, "min profit setting"); eq(Cr.MinProfit({ craftMinProfit = 7 }), 0, "min profit fallback")
    eq(Cr.MinProfit(nil), 0, "min profit without settings")
    local kept = Cr.AtLeast({ { profit = 600 }, { profit = 500 }, { profit = 499 }, { profit = -100 }, {} }, 500)
    eq(#kept, 2, "min profit keeps rows at or above it"); eq(kept[2].profit, 500, "min profit keeps the bound")
    eq(Cr.AtLeast(rows, 0), rows, "min profit off keeps every row, losses included")
    -- the minimum deal profit: whole copper from 1, else off; Crafting.Floor takes the higher of the two
    eq(A.Market.MinDealProfit({ dealMinProfit = 5000 }), 5000, "min deal profit setting")
    eq(A.Market.MinDealProfit({ dealMinProfit = 0.5 }), 0, "min deal profit under 1c is off")
    eq(A.Market.MinDealProfit({ dealMinProfit = "1g" }), 0, "min deal profit not a number is off")
    eq(A.Market.MinDealProfit({}), 0, "min deal profit unset is off")
    local fl, fromDeal = Cr.Floor({ craftMinProfit = 500, dealMinProfit = 2000 })
    eq(fl, 2000, "floor: the deal minimum when higher"); eq(fromDeal, true, "floor names the deal minimum")
    fl, fromDeal = Cr.Floor({ craftMinProfit = 5000, dealMinProfit = 2000 })
    eq(fl, 5000, "floor: the craft minimum when higher"); eq(fromDeal, false, "floor names the craft minimum")
    -- standalone default sources without Auctionator: own cost, then candle
    Auctionator = nil
    local savedHistory = A.History; A.History = nil
    d7.purchases[1] = { id = 1, t = NOW, qty = 2, price = 60, itemID = 10, itemName = "Mat A", char = "A-R" }
    d7.candles["100"] = { [5] = { c = 777, n = 3 }, [9] = { c = 888, n = 3 } }
    local own = Cr.PriceChain(Cr.DefaultSources(d7))
    local oc, osrc = own(10); eq(oc, 30, "standalone own cost"); eq(osrc, "cost", "standalone cost source")
    local ok2, ksrc = own(100); eq(ok2, 888, "standalone latest candle"); eq(ksrc, "candle", "standalone candle source")
    A.History = savedHistory
    -- recipe recorder with fake C_TradeSkillUI
    fresh()
    local RC = A.Recipes
    RC.after = function(_, fn) fn() end
    C_TradeSkillUI = nil
    eq((RC.Scan()), false, "scan without the profession API")
    local schem = { [1] = { outputItemID = 100, reagentSlotSchematics = { { reagents = { { itemID = 10 } }, quantityRequired = 2, reagentType = 1 } } },
      [2] = { outputItemID = 101, reagentSlotSchematics = { { reagents = { { itemID = 11 } }, quantityRequired = 1, reagentType = 1 } } },
      [3] = { outputItemID = 102, reagentSlotSchematics = {} } }
    C_TradeSkillUI = { GetAllRecipeIDs = function() return { 1, 2, 3, 4 } end,
      GetRecipeSchematic = function(id) if id == 4 then error("no data") end return schem[id] end,
      GetRecipeInfo = function(id) return { name = "R" .. id, learned = id ~= 2 } end,
      GetBaseProfessionInfo = function() return { professionName = "Alchemy" } end }
    eq(RC.Scan(), true, "scan runs")
    local kr = AHLEDGER_DB.knownRecipes["Hero-Realm"] or {}
    eq(kr[1] == true and kr[2] == nil and kr[3] == true, true, "scan records learned recipes, those with no materials too, not unlearned ones")
    eq(Cr.Count(AHLEDGER_DB), 1, "scan keeps learned recipes with reagents only"); eq(AHLEDGER_DB.recipes[1].n, "R1", "scan stores the name")
    eq(AHLEDGER_DB.recipes[1].p, "Alchemy", "scan stores the profession"); eq(RC.state.lastSeen, 4, "scan counts recipes seen"); eq(RC.state.running, false, "scan finished")
    C_TradeSkillUI.GetAllRecipeIDs = function() error("not open") end
    eq((RC.Scan()), false, "scan survives a failing recipe list")
    -- a recipe that throws is skipped and logged; the scan still ends, so the next scan runs
    C_TradeSkillUI.GetAllRecipeIDs = function() return { 1 } end
    local realAdd = Cr.Add
    Cr.Add = function() error("odd recipe") end
    pcall(RC.Scan)
    eq(RC.state.running, false, "a recipe error does not leave the scan running")
    eq(A.ErrorLog[#A.ErrorLog] and A.ErrorLog[#A.ErrorLog].event, "recipe recorder", "the recipe error is logged")
    Cr.Add = realAdd
    eq(RC.Scan(), true, "the next scan runs"); eq(RC.state.running, false, "and finishes")
    C_TradeSkillUI.GetAllRecipeIDs = function() return { 2 } end
    C_TradeSkillUI.GetRecipeInfo = function() error("no info") end
    eq(RC.Scan(), true, "a scan with failing recipe info runs")
    eq((AHLEDGER_DB.knownRecipes["Hero-Realm"] or {})[2], nil, "a recipe whose info failed is not marked known")
    C_TradeSkillUI = nil; RC.after = function(sec, fn) if C_Timer then C_Timer.After(sec, fn) else fn() end end
    fresh()
  end

  -- tags
  do
    local Tg = A.Tags
    fresh()
    local d6 = AHLEDGER_DB
    eq(Tg.Create(d6, "  Herbs  "), "Herbs", "tag create trims"); eq(Tg.Create(d6, "herbs"), nil, "tag names are unique ignoring case")
    eq(select(2, Tg.Create(d6, "   ")), "A tag needs a name.", "tag needs a name")
    eq(Tg.Clean(string.rep("x", 40)), string.rep("x", 24), "tag name capped"); eq(Tg.Clean("a|cffff0000b"), "acffff0000b", "tag name strips pipes")
    Tg.Create(d6, "Flips")
    eq(table.concat(Tg.List(d6), ","), "Flips,Herbs", "tags sorted")
    local ore, plain = { itemID = 2771, itemName = "Tin Ore" }, { itemName = "Mystery" }
    eq(Tg.Set(d6, "Herbs", ore, true), true, "tag an item"); eq(Tg.Has(d6, "Herbs", ore), true, "item has the tag")
    eq(Tg.Has(d6, "Herbs", { itemID = 2771 }), true, "tag matches by id alone"); eq(Tg.Has(d6, "Flips", ore), false, "other tag empty")
    eq(Tg.Set(d6, "herbs", plain, true), true, "tag lookup ignores case"); eq(Tg.Has(d6, "Herbs", { itemName = "Mystery" }), true, "name-only tag")
    eq(Tg.Has(d6, "Herbs", { itemID = 5, itemName = "Mystery" }), true, "name key still matches when an id appears")
    Tg.Set(d6, "Herbs", { itemID = 9, itemName = "Mystery" }, true)
    eq(d6.tags.Herbs["n:Mystery"], nil, "name key replaced by the id key"); eq(d6.tags.Herbs["9"], true, "id key stored")
    eq(Tg.Count(d6, "Herbs"), 2, "tag count"); eq(Tg.Set(d6, "nope", ore, true), false, "tag unknown")
    Tg.Set(d6, "Herbs", ore, false); eq(Tg.Has(d6, "Herbs", ore), false, "untag")
    Tg.Set(d6, "Flips", ore, true); eq(table.concat(Tg.TagsOf(d6, ore), ","), "Flips", "tags of an item")
    eq(Tg.Rename(d6, "Flips", "Quick flips"), "Quick flips", "tag rename"); eq(Tg.Has(d6, "Quick flips", ore), true, "rename keeps items")
    eq(select(2, Tg.Rename(d6, "Quick flips", "HERBS")), "There is already a tag called Herbs.", "rename clash")
    eq(Tg.Rename(d6, "Quick flips", "QUICK FLIPS"), "QUICK FLIPS", "rename to another case of itself")
    -- filter through Query
    fresh()
    d6 = AHLEDGER_DB
    d6.sales[1] = { id = 1, t = NOW - 100, qty = 10, gross = 1000, cut = 50, itemID = 2771, itemName = "Tin Ore", char = "A-R" }
    d6.sales[2] = { id = 2, t = NOW - 90, qty = 5, gross = 300, cut = 15, itemName = "Linen Cloth", char = "A-R" }
    d6.sales[3] = { id = 3, t = NOW - 80, qty = 1, gross = 77, cut = 3, itemID = 999, itemName = "Other", char = "A-R" }
    d6.failures[1] = { id = 1, t = NOW - 70, qty = 5, kind = "expired", itemName = "Linen Cloth", char = "A-R" }
    Tg.Create(d6, "Mats"); Tg.Set(d6, "Mats", { itemID = 2771, itemName = "Tin Ore" }, true); Tg.Set(d6, "Mats", { itemName = "Linen Cloth" }, true)
    local ex = { tagMatch = Tg.Matcher(d6, "Mats") }
    eq(A.Query.Totals(d6, "all", nil, NOW, ex).gross, 1300, "tag filter totals")
    eq(#A.Query.Items(d6, "all", nil, NOW, ex, "net", false), 2, "tag filter items")
    eq(#A.Query.Activity(d6, "all", nil, NOW, ex), 3, "tag filter activity")
    eq(A.Query.Totals(d6, "all", nil, NOW, nil).gross, 1377, "no tag no filter"); eq(Tg.Matcher(d6, nil), nil, "no matcher without tag"); eq(Tg.Matcher(d6, "gone"), nil, "no matcher for unknown tag")
    -- per-tag totals
    Tg.Create(d6, "Empty")
    local tt = Tg.Totals(d6, "all", nil, NOW, nil)
    eq(#tt, 2, "totals per tag"); eq(tt[1].name, "Mats", "totals sorted by gross"); eq(tt[1].gross, 1300, "tag gross"); eq(tt[1].items, 2, "tag items")
    eq(math.abs(tt[1].saleRate - 15 / 20) < 1e-9, true, "tag sale rate"); eq(tt[1].profitItems, 0, "tag profit needs costs")
    A.Cost.SetOverride(d6, { itemID = 2771, name = "Tin Ore" }, 40)
    tt = Tg.Totals(d6, "all", nil, NOW, nil)
    eq(tt[1].profitItems, 1, "tag profit with a known cost"); eq(tt[1].profit, 1000 - 50 - 40 * 10, "tag profit value")
    eq(tt[2].gross, 0, "empty tag totals")
    local stv = A.Stats.Compute(d6, "all", nil, NOW, nil)
    eq(#stv.tags, 2, "stats carry tags"); eq(select(1, A.Stats.Headline("tags", stv)), "2", "stats tags headline")
    eq(A.Stats.CSV(stv):find("By tag", 1, true) ~= nil, true, "stats csv has tags")
    -- tags survive erasing records
    A.DB.EraseRecords(); eq(AHLEDGER_DB.tags.Mats ~= nil, true, "tags survive erase records")
    fresh()
  end

  -- destroy value
  do
    local Dx = A.Destroy
    for id, e in pairs(Dx.YIELDS) do
      eq(type(id) == "number" and e.verify == true and (e.kind == "mill" or e.kind == "prospect") and #e.out > 0, true, "yield entry " .. id .. " is data to verify")
      for _, o in ipairs(e.out) do eq(type(o[1]) == "number" and o[2] > 0 and o[2] < 1, true, "yield output of " .. id) end
    end
    eq(Dx.Lookup(999999), nil, "no yield for unknown items"); eq(Dx.Lookup(nil), nil, "no yield for nil")
    local v = Dx.Value(2770, function(id) return id == 774 and 1000 or (id == 818 and 2000 or nil) end)
    eq(v.perUnit, math.floor(1000 * 0.12 + 2000 * 0.12), "prospect value per ore"); eq(v.unpriced, 1, "unpriced outputs counted"); eq(v.kind, "prospect", "kind")
    eq(Dx.Value(2770, function() return nil end), nil, "no value without output prices")
    eq(Dx.Value(1, function() return 5 end), nil, "no value for unlisted items")
    -- disenchant through Auctionator's API, guarded
    local H = A.History
    eq(H.DisenchantPrice("|Hitem:5|h[x]|h", 5), nil, "disenchant without Auctionator")
    Auctionator = { API = { v1 = { GetDisenchantPriceByItemLink = function(_, l) if l:find("item:5") then return 777 end end,
      GetDisenchantPriceByItemID = function(_, id) if id == 6 then return 888 end error("boom") end } } }
    eq(H.DisenchantPrice("|Hitem:5|h[x]|h", 5), 777, "disenchant by link"); eq(H.DisenchantPrice(nil, 6), 888, "disenchant by id")
    eq(H.DisenchantPrice(nil, 7), nil, "disenchant api error swallowed"); eq(H.DisenchantPrice("|Hitem:9|h[y]|h", nil), nil, "disenchant not disenchantable")
    local IS2 = A.ItemStats; IS2.Invalidate()
    local dd = IS2.Destroy({ itemID = 6, name = "x" }, NOW)
    eq(dd.de, 888, "item stats destroy disenchant"); eq(dd.yield, nil, "item stats destroy no yield")
    eq(IS2.Destroy({ itemID = 1234, name = "plain" }, NOW), nil, "item stats destroy nothing")
    Auctionator = nil; IS2.Invalidate()
  end

  -- inventory and net worth
  do
    local I, W, R = A.Inventory, A.Wallet, A.InventoryRecorder
    fresh()
    local d4 = AHLEDGER_DB
    I.Set(d4, "A-R", "bags", { [100] = 5, [200] = 0, [300] = 2, bad = 3 }, NOW)
    I.Set(d4, "A-R", "bank", { [100] = 20 }, NOW)
    I.Set(d4, "B-R", "bags", { [100] = 7 }, NOW); I.Set(d4, "B-R", "mail", { [100] = 1, [300] = 4 }, NOW)
    eq(d4.inv["A-R"].bags[200], nil, "inventory drops zero counts"); eq(d4.inv["A-R"].bags.bad, nil, "inventory drops bad keys")
    eq(d4.inv["A-R"].t.bank, NOW, "inventory keeps the scan time")
    I.Set(d4, "A-R", "nonsense", { [1] = 1 }, NOW); eq(d4.inv["A-R"].nonsense, nil, "inventory rejects unknown locations")
    d4.postings[1] = { id = 1, itemID = 100, itemName = "Foo", t = NOW - 3600, duration = 3, qty = 5, remaining = 3, state = "open", char = "C-R" }
    d4.postings[2] = { id = 2, itemID = 100, itemName = "Foo", t = NOW - 90 * 3600, duration = 3, qty = 9, remaining = 9, state = "open", char = "C-R" }
    local o = I.Owned(d4, 100, NOW, "B-R")
    eq(o.total, 5 + 20 + 7 + 1 + 3, "owned total across bags, bank, mail and AH")
    eq(o.chars[1].char, "B-R", "owned lists the current character first"); eq(o.chars[2].char, "A-R", "owned then the most units")
    eq(o.chars[3].ah, 3, "owned counts live auctions only"); eq(o.chars[2].bank, 20, "owned bank")
    eq(I.Owned(d4, 999, NOW, "A-R"), nil, "owned nothing")
    A.Query.SetIgnored(d4.settings, "A-R", true)
    eq(I.Owned(d4, 100, NOW, "B-R").total, 7 + 1 + 3, "owned skips ignored characters")
    local held, listed = I.Holdings(d4, NOW)
    eq(held[100], 7 + 1, "holdings: bags, bank and mail of the characters not ignored"); eq(listed[100], 3, "holdings: live auctions only")
    eq(I.Have(d4, NOW)[100], 7 + 1 + 3, "have: held plus listed")
    A.Query.SetIgnored(d4.settings, "A-R", false)
    local val, unp = I.Value(d4, "A-R", function(id) return id == 100 and 10 or nil end, NOW)
    eq(val, 250, "value of holdings"); eq(unp, 1, "value counts unpriced items")
    eq(I.Value(d4, "C-R", function() return 1 end, NOW), 3, "value includes open auctions")
    local _, _, parts = I.Value(d4, "A-R", function(id) return ({ [100] = 10, [300] = 4 })[id] end, NOW,
      function(id) return id == 100 and 7 or 2 end)
    eq(parts.mat, 250, "worth parts: trade goods are materials (bags and bank)"); eq(parts.gear, 8, "worth parts: weapons are gear")
    eq(parts.cons + parts.other, 0, "worth parts: no consumables or other")
    local _, _, ahParts = I.Value(d4, "C-R", function() return 2 end, NOW, function() return nil end)
    eq(ahParts.other, 6, "worth parts: open auctions count, an unknown class is Other")
    eq(I.Category(0), "cons", "consumables category"); eq(I.Category(5), "mat", "reagents are materials"); eq(I.Category(4), "gear", "armor is gear")
    I.RecordWorth(d4, "A-R", 123.7, NOW); eq(d4.worth["A-R"][math.floor(NOW / 86400)], 123, "worth recorded per day")
    eq(I.ShortName("Aldric-Realm", { "Aldric-Realm", "B-Realm" }), "Aldric", "short name one realm")
    eq(I.ShortName("Aldric-Realm", { "Aldric-Realm", "B-Other" }), "Aldric-Realm", "full name across realms")
    -- net worth series
    fresh()
    local d5 = AHLEDGER_DB
    local u0 = math.floor(NOW / 86400)
    W.Record(d5, "A-R", 1000, (u0 - 2) * 86400); W.Record(d5, "A-R", 1200, (u0 - 1) * 86400); W.Record(d5, "A-R", 1100, u0 * 86400)
    I.RecordWorth(d5, "A-R", 500, (u0 - 1) * 86400); I.RecordWorth(d5, "A-R", 700, u0 * 86400)
    local nw = W.NetWorth(d5, nil, nil, NOW)
    eq(#nw, 3, "net worth days"); eq(nw[1].items, 500, "net worth backfills the first value")
    eq(nw[2].value, 1700, "net worth adds items"); eq(nw[3].gold, 1100, "net worth gold part"); eq(nw[3].items, 700, "net worth items part")
    eq(nw[3].change, 100, "net worth change")
    eq(#W.NetWorth(d5, nil, NOW - 86400, NOW), 2, "net worth range")
    -- per-character latest net worth
    I.RecordWorth(d5, "A-R", 700, u0 * 86400, { mat = 600.5, gear = 100 })
    I.RecordWorth(d5, "B-R", 40, (u0 - 20) * 86400, { mat = 40 }) -- breakdown of an older value
    W.Record(d5, "B-R", 300, (u0 - 10) * 86400); I.RecordWorth(d5, "B-R", 50, (u0 - 10) * 86400)
    W.Record(d5, "Z-R", 9999, u0 * 86400)
    A.Query.SetIgnored(d5.settings, "Z-R", true)
    local pc = W.PerChar(d5, nil, NOW)
    eq(#pc, 2, "per-char skips ignored"); eq(pc[1].char, "A-R", "per-char biggest first")
    eq(pc[1].value, 1800, "per-char latest value"); eq(pc[1].gold, 1100, "per-char gold"); eq(pc[1].items, 700, "per-char items")
    eq(pc[2].value, 350, "per-char other"); eq(pc[2].t, (u0 - 10) * 86400, "per-char age")
    eq(pc[1].parts.gear, 100, "per-char breakdown"); eq(pc[1].parts.mat, 600, "per-char breakdown floored")
    eq(pc[2].parts, nil, "per-char breakdown only with the newest value")
    eq(#W.PerChar(d5, "B-R", NOW), 1, "per-char filter"); eq(#W.PerChar({}, nil, NOW), 0, "per-char empty")
    A.Query.SetIgnored(d5.settings, "Z-R", false)
    local noItems = W.NetWorth({ gold = { ["A-R"] = { [u0] = 50 } }, worth = {} }, nil, nil, NOW)
    eq(noItems[1].value, 50, "net worth without item snapshots")
    -- recorder counting with fake containers
    local bags = { [0] = { { itemID = 100, stackCount = 5 }, { itemID = 100, stackCount = 3 }, { itemID = 200 } }, [1] = { { itemID = 300, stackCount = 2 } } }
    local counts = R.Count({ 0, 1, 2 }, function(b) if not bags[b] then error("no bag") end return #bags[b] end,
      function(b, s) return bags[b][s] end)
    eq(counts[100], 8, "bag stacks add up"); eq(counts[200], 1, "stack count defaults to 1"); eq(counts[300], 2, "second bag")
    -- scans through the C_Container API
    fresh()
    C_Container = { GetContainerNumSlots = function(b) return bags[b] and #bags[b] or 0 end,
      GetContainerItemInfo = function(b, s) return bags[b] and bags[b][s] end }
    R.after = function(_, fn) fn() end
    R.state.lastWorthT = 0
    R.ScanBags()
    eq(AHLEDGER_DB.inv["Hero-Realm"].bags[100], 8, "scan bags writes counts")
    eq(AHLEDGER_DB.inv["Hero-Realm"].bank, nil, "bank not scanned while closed")
    R.ScanBank(); eq(AHLEDGER_DB.inv["Hero-Realm"].bank, nil, "bank scan needs the window")
    R.BankOpened(); eq(AHLEDGER_DB.inv["Hero-Realm"].bank ~= nil, true, "bank scanned when opened")
    R.BankClosed(); eq(R.state.bankOpen, false, "bank closed")
    R.state.mailOpen = false; R.ScanMail(); eq(AHLEDGER_DB.inv["Hero-Realm"].mail, nil, "mail not scanned while closed")
    local oldInboxN = GetInboxNumItems
    GetInboxNumItems = function() return 1 end
    GetInboxItem = function(i, j) if j == 1 then return "Foo", 100, "tex", 4 end end
    R.MailOpened(); eq(AHLEDGER_DB.inv["Hero-Realm"].mail[100], 4, "mail attachments counted")
    GetInboxNumItems, GetInboxItem = oldInboxN, nil; R.MailClosed()
    eq(AHLEDGER_DB.worth["Hero-Realm"] ~= nil, true, "scan records worth")
    -- gold waiting in the mailbox (FAL-435): the money of the inbox headers, COD ignored, read again at every inbox update
    do
      local function mailGold(db, char, now) -- the mailbox part of net worth, summed as the title bar does
        local s = 0
        for _, d in ipairs(W.PerChar(db, char, now)) do s = s + (d.mail or 0) end
        return s
      end
      local oldHeader, oldNum = GetInboxHeaderInfo, GetInboxNumItems
      local box = { { money = 5000 }, { money = 2500, cod = 900 }, { money = 0, cod = 300 } }
      GetInboxNumItems = function() return #box end
      GetInboxHeaderInfo = function(i) return nil, nil, "Someone", "Subject", box[i].money, box[i].cod or 0, 20, 0, false end
      local hero = function() return AHLEDGER_DB.inv["Hero-Realm"] end
      local stored = function() local m = hero().mailGold; return m and m[math.floor(time() / 86400)] end
      local cash = 100000
      local function record() W.Record(AHLEDGER_DB, "Hero-Realm", cash, time()) end
      R.state.mailOpen = false; R.ScanMail(); eq(hero().mailGold, nil, "mail gold not read while the mailbox is closed")
      eq(select(3, R.CountMail()), 7500, "the inbox gold adds the headers' money, not the COD")
      R.MailOpened()
      eq(stored(), 7500, "opening the mailbox records the inbox gold"); eq(type(hero().mailGold), "table", "inbox gold is kept per day")
      record()
      local function worth() local pc = W.PerChar(AHLEDGER_DB, "Hero-Realm", time()); return pc[1] end
      eq(worth().mail, 7500, "net worth lists the mailbox gold"); eq(worth().gold, 100000, "cash stays cash")
      local items = worth().items
      eq(worth().value, 100000 + items + 7500, "net worth adds the mailbox gold to cash and items")
      eq(mailGold(AHLEDGER_DB, "Hero-Realm", time()), 7500, "mailbox gold of one character"); eq(mailGold(AHLEDGER_DB, nil, time()), 7500, "mailbox gold of the account")
      local ws = W.Series(AHLEDGER_DB, "Hero-Realm", nil, time()); eq(ws[#ws].value, 100000, "the gold curve stays cash")
      -- taking the first mail's money: cash up, the inbox update reads the rest, the total does not change
      box[1].money = 0; cash = cash + 5000; record()
      R.state.mailOpen = true; R.ScanMail()
      eq(stored(), 2500, "taking the money lowers the recorded inbox gold"); eq(worth().value, 100000 + items + 7500, "taking mail money does not count it twice")
      -- taking the rest empties the inbox: the reading is 0 and the net worth is the cash
      box[2].money = 0; cash = cash + 2500; record(); R.ScanMail()
      eq(stored(), 0, "an emptied inbox reads 0"); eq(worth().mail, 0, "no mailbox gold left in net worth"); eq(worth().value, 100000 + items + 7500, "the cash holds what the mail did")
      eq(mailGold(AHLEDGER_DB, nil, time()), 0, "no mailbox gold to show")
      -- the first read after opening, with nothing loaded yet, keeps the last reading; a header that does not read does too
      box[1].money = 4000; R.ScanMail(); eq(stored(), 4000, "new mail gold is recorded")
      box[1].money = 0; local keepN = #box; box[1], box[2], box[3] = nil, nil, nil
      R.ScanMail(true); eq(stored(), 4000, "an empty inbox at opening is not trusted yet")
      R.ScanMail(); eq(stored(), 0, "an empty inbox is confirmed by the inbox update")
      box[1] = { money = 900 }; R.ScanMail(); eq(stored(), 900, "mail gold again")
      GetInboxHeaderInfo = function() error("closed") end
      R.ScanMail(); eq(stored(), 900, "an unreadable header keeps the last reading")
      GetInboxHeaderInfo = function() return nil, nil, "S", "T", nil, 0, 20, 0, false end
      R.ScanMail(); eq(stored(), 900, "a missing money keeps the last reading")
      local secret = issecretvalue
      issecretvalue = function(v) return v == 777 end
      GetInboxHeaderInfo = function() return nil, nil, "S", "T", 777, 0, 20, 0, false end
      R.ScanMail(); eq(stored(), 900, "a secret money keeps the last reading")
      issecretvalue = secret
      -- the series: a day takes the last reading at or before it; taking the gold later leaves the days before as they were
      local d6, u = AHLEDGER_DB, math.floor(NOW / 86400)
      d6.gold["Hero-Realm"] = { [u - 5] = 1000, [u - 4] = 1000, [u - 3] = 1000, [u - 2] = 1000, [u - 1] = 1000, [u] = 1000 }; d6.worth = {}
      d6.inv["Hero-Realm"].mailGold = nil
      local rev = I.Stamp()
      I.SetMailGold(d6, "Hero-Realm", 500, (u - 4) * 86400); I.SetMailGold(d6, "Hero-Realm", 0, (u - 1) * 86400)
      eq(I.Stamp(), rev, "a mailbox reading does not touch the inventory stamp")
      eq(I.SetMailGold(d6, "Hero-Realm", 0, (u - 1) * 86400), false, "the same reading again is no change")
      local nw = W.NetWorth(d6, "Hero-Realm", nil, NOW)
      eq(nw[1].mail, 0, "no mailbox gold before it was read"); eq(nw[2].mail, 500, "mailbox gold from its reading day on")
      eq(nw[3].mail, 500, "the days after the reading keep it"); eq(nw[4].mail, 500, "the days up to the taking keep it")
      eq(nw[5].mail, 0, "the day it was taken reads 0"); eq(nw[6].mail, 0, "nothing in the mailbox after")
      eq(nw[2].value, 1500, "net worth point adds it"); eq(nw[2].change, 500, "the day it came in is a change")
      eq(nw[5].change, -500, "the day it was taken leaves the cash to make up for it")
      eq(mailGold(d6, nil, NOW), 0, "taken mail gold is not in the mailbox now")
      -- a reading counts for MAIL_DAYS: an alt not opened again does not hold gold forever
      d6.inv["Hero-Realm"].mailGold = {}; I.SetMailGold(d6, "Hero-Realm", 700, (u - 2) * 86400)
      eq(mailGold(d6, nil, (u - 2 + W.MAIL_DAYS) * 86400), 700, "a reading counts on its last day"); eq(mailGold(d6, nil, (u - 2 + W.MAIL_DAYS + 1) * 86400), 0, "a reading older than 30 days is dropped")
      d6.gold["Hero-Realm"][u - 2 + W.MAIL_DAYS + 1] = 1000
      local late = W.NetWorth(d6, "Hero-Realm", nil, (u - 2 + W.MAIL_DAYS + 1) * 86400)
      eq(late[#late].mail, 0, "the net worth point after 30 days has no mailbox gold"); eq(late[#late - 1].mail, 700, "and the day before still has")
      W.Prune(d6, (u + W.KEEP_DAYS + 10) * 86400); eq(next(d6.inv["Hero-Realm"].mailGold), nil, "old mailbox readings are pruned")
      I.SetMailGold(d6, "Hero-Realm", 500, u * 86400)
      A.Query.SetIgnored(d6.settings, "Hero-Realm", true)
      eq(mailGold(d6, nil, NOW), 0, "an ignored character's mailbox is not counted"); A.Query.SetIgnored(d6.settings, "Hero-Realm", false)
      -- a mail scan values the holdings again soon, past the worth throttle
      AHLEDGER_DB.worth = {}; R.state.lastWorthT = time(); R.ScanMail()
      eq(AHLEDGER_DB.worth["Hero-Realm"] ~= nil, true, "a mail scan forces the holdings value")
      GetInboxHeaderInfo, GetInboxNumItems = oldHeader, oldNum; R.MailClosed()
    end
    C_Container = nil; fresh()
  end

  -- units per day and listed stock
  do
    local Q2 = A.Query
    eq(Q2.PerDay(14, NOW - 7 * 86400, nil, NOW), 2, "per day by range")
    eq(Q2.PerDay(3, nil, NOW - 86400 / 2, NOW), 3, "per day at least one day")
    eq(Q2.PerDay(0, NOW - 86400, nil, NOW), nil, "per day without units"); eq(Q2.PerDay(4, nil, nil, NOW), nil, "per day without start")
    fresh()
    local d3 = AHLEDGER_DB
    d3.sales[1] = { id = 1, t = NOW - 5 * 86400, qty = 10, gross = 1000, cut = 50, itemID = 100, itemName = "Foo", char = "A-R" }
    local rows = Q2.Items(d3, "30d", nil, NOW, nil, "net", false)
    eq(math.abs(rows[1].perDay - 10 / 30) < 1e-9, true, "items per day 30d")
    rows = Q2.Items(d3, "all", nil, NOW, nil, "net", false)
    eq(math.abs(rows[1].perDay - 2) < 1e-9, true, "items per day all uses first sale")
    eq(math.abs(IS.Compute(d3, { itemID = 100, name = "Foo" }, nil).perDay - 2) < 1e-9, true, "itemstats per day")
    d3.postings[1] = { id = 1, itemID = 100, itemName = "Foo", t = NOW - 3600, duration = 3, qty = 5, remaining = 4, state = "open", char = "A-R" }
    d3.postings[2] = { id = 2, itemID = 100, itemName = "Foo", t = NOW - 100 * 3600, duration = 3, qty = 9, remaining = 9, state = "open", char = "A-R" }
    d3.postings[3] = { id = 3, itemID = 100, itemName = "Foo", t = NOW - 3600, duration = 3, qty = 9, remaining = 0, state = "sold", char = "A-R" }
    local L = Q2.ListedQty(d3, NOW, nil, nil)
    eq(L.byID[100], 4, "listed qty counts open, unexpired postings"); eq(L.byName.Foo, 4, "listed by name")
    A.ItemStats.Invalidate(); fresh()
  end

  -- post price hint
  do
    local D = A.ItemStats
    local posts = {
      { id = 1, t = 1000, unit = 100, qty = 5, state = "sold" }, { id = 2, t = 2000, unit = 120, qty = 5, state = "sold" },
      { id = 3, t = 3000, unit = 200, qty = 5, state = "expired" }, { id = 4, t = 4000, unit = 90, qty = 5, state = "open" },
      { id = 5, t = 5000, unit = 130, qty = 5, state = "cancelled" } }
    local sales = { { id = 1, t = 1000 + 3600, qty = 5, gross = 500, postingId = 1 }, { id = 2, t = 2000 + 7200, qty = 5, gross = 650, postingId = 2 } }
    local fails = { { id = 1, qty = 5, postingId = 3 }, { id = 2, qty = 5, postingId = 5 } }
    local h = D.PostHint(sales, fails, posts)
    eq(h.n, 2, "hint n"); eq(h.price, 115, "hint median price"); eq(h.low, 100, "hint low"); eq(h.high, 130, "hint high")
    eq(h.hours, 1.5, "hint median hours")
    eq(h.atOrBelow.rate, 1, "hint rate at or below"); eq(h.atOrBelow.units, 5, "hint units at or below")
    eq(math.abs(h.above.rate - 1 / 3) < 1e-9, true, "hint rate above"); eq(h.above.units, 15, "hint units above (open skipped)")
    eq(D.PostHint({}, {}, {}), nil, "hint without sales")
    local lone = D.PostHint({ { qty = 2, gross = 300 } }, nil, nil)
    eq(lone.price, 150, "hint without postings"); eq(lone.hours, nil, "hint no wait"); eq(lone.atOrBelow.rate, nil, "hint no tier rate")
    eq(A.Tooltip.HintText(nil), nil, "hint text nil")
    eq(A.Tooltip.HintText(h)[1].text:find("Post near", 1, true) ~= nil, true, "hint text")
    -- through the db: postings and sales of the item in the last 90 days
    fresh()
    local d2 = AHLEDGER_DB
    d2.postings[1] = { id = 1, itemID = 100, itemName = "Foo", t = NOW - 7200, unit = 100, qty = 2, state = "sold", char = "A-R" }
    d2.sales[1] = { id = 1, t = NOW - 3600, qty = 2, gross = 220, itemID = 100, itemName = "Foo", postingId = 1, char = "A-R" }
    local hh = A.ItemStats.Hint(d2, { itemID = 100, name = "Foo" }, NOW)
    eq(hh.price, 110, "hint via db price"); eq(hh.hours, 1, "hint via db hours")
    eq(A.API.v1.GetPostHint(100).price, 110, "api post hint")
    eq(A.API.v1.GetPostHint(5), nil, "api post hint none")
    eq(A.API.v1.GetMarketValue(5), nil, "api market value none without prices")
    A.ItemStats.Invalidate()
    fresh()
  end

  -- line filtering
  local Sx, Mx = T.Sample(NOW)
  local c = T.Defaults()
  local function keys(lines) local o = {}; for _, l in ipairs(lines) do if o[#o] ~= l.key then o[#o + 1] = l.key end end; return table.concat(o, ",") end
  eq(keys(T.BuildLines(Sx, Mx, c, false, NOW)), "hint", "without a key: the verdict on the header, then the hint")
  eq(T.BuildLines(Sx, Mx, c, false, NOW).header.key, "verdict", "without Shift: the verdict is on the header")
  c.lines.flips = "shift"
  local shiftAll = T.BuildLines(Sx, Mx, c, true, NOW)
  eq(keys(shiftAll), "market,marketVolatility,marketVolume,trendVol", "shift shows the market lines (no Flips in Ledger mode)")
  eq(shiftAll.header and shiftAll.header.key, "verdict", "verdict on the header line by default")
  A.Mode.Set(true)
  eq(keys(T.BuildLines(Sx, Mx, c, true, NOW)), "market,marketVolatility,marketVolume,trendVol,flips", "Goblinomics adds the Flips line")
  A.Mode.Set(false)
  c.lines.flips = "off"
  eq(keys(T.BuildLines(Sx, Mx, c, { alt = true }, NOW)), "hint", "Alt alone: the Shift lines wait, the hint says so")
  c.hint = false
  eq(keys(T.BuildLines(Sx, Mx, c, false, NOW)), "", "hint setting off")
  c.hint = true; c.lines.rate = "always"; c.lines.paid = "always"; c.lines.market = "off"
  eq(keys(T.BuildLines(Sx, Mx, c, false, NOW)), "rate,paid,hint", "off and always modes")
  c.lines.sold = "alt"
  eq(keys(T.BuildLines(Sx, Mx, c, { alt = true }, NOW)), "rate,sold,paid,hint", "Alt shows an Alt line, Shift lines still wait")
  for k in pairs(c.lines) do c.lines[k] = "always" end
  eq(keys(T.BuildLines(Sx, Mx, c, false, NOW)), "runnerUp,rate,market,marketLowest,marketVolatility,marketVolume,trendVol,trend7d,trend30d,sparks,sellThrough,sold,failed,bought,paid,postHint,owned", "all always, no hint")
  c.verdictAt = "line"
  eq(keys(T.BuildLines(Sx, Mx, c, false, NOW)), "verdict,rate,market,marketLowest,marketVolatility,marketVolume,trendVol,trend7d,trend30d,sparks,sellThrough,sold,failed,bought,paid,postHint,owned", "verdict as its own line, the runner-up in its row")
  c.verdictAt = "header"
  for k in pairs(c.lines) do c.lines[k] = "shift" end
  eq(keys(T.BuildLines(Sx, Mx, c, false, NOW)), "hint", "all shift")
  eq(#T.BuildLines(Sx, Mx, T.Defaults(), true, NOW) <= 19, true, "shift block within 20 lines with header")
  local cr = T.Defaults(); cr.lines.rate = "shift"
  local nl = T.BuildLines(none, nil, cr, true, NOW)
  eq(#nl == 1 and nl[1].key == "rate" and nl[1].right:find("no data yet", 1, true) ~= nil and not nl[1].right:find("%%"), true, "no data: only the sell chance line, saying no data yet")
  local line
  local thin = setmetatable({ trend = { enough = false, n = 1, need = 2 } }, { __index = Sx })
  for _, l in ipairs(T.BuildLines(thin, Mx, T.Defaults(), true, NOW)) do if l.key == "trendVol" then line = l.text .. " " .. l.right end end
  eq(line:find("Not enough history (1/2)", 1, true) ~= nil, true, "not enough history text")
  eq(line:find("Trend 1d", 1, true) ~= nil, true, "the trend reads the last day, whatever the period")
  do -- Trend 1d, 7d and 30d are lines of their own, each with its window's read, so 1d and 7d can show together
    local ct = T.Defaults(); ct.lines.trend7d = "shift"
    local rows = {}
    for _, l in ipairs(T.BuildLines(Sx, Mx, ct, true, NOW)) do rows[l.key] = (rows[l.key] or "") .. l.text .. " " .. (l.right or "") end
    eq(rows.trendVol ~= nil and rows.trendVol:find("Trend 1d", 1, true) ~= nil, true, "Trend 1d shows beside Trend 7d")
    eq(rows.trend7d ~= nil and rows.trend7d:find("Trend 7d", 1, true) ~= nil and rows.trend7d:find("Stable -2.4%", 1, true) ~= nil, true,
      "Trend 7d reads its own window: " .. tostring(rows.trend7d))
    eq(rows.trend30d, nil, "Trend 30d is off by default")
    ct.lines.trend30d = "shift"
    local thin30 = setmetatable({ trend30d = { enough = false, n = 3, need = 4 } }, { __index = Sx })
    rows = {}
    for _, l in ipairs(T.BuildLines(thin30, Mx, ct, true, NOW)) do rows[l.key] = (rows[l.key] or "") .. l.text .. " " .. (l.right or "") end
    eq(rows.trend30d ~= nil and rows.trend30d:find("Trend 30d", 1, true) ~= nil and rows.trend30d:find("Not enough history (3/4)", 1, true) ~= nil,
      true, "Trend 30d without enough history says so: " .. tostring(rows.trend30d))
  end
  do
    local DAY = 86400
    local stale = {}
    for i, p in ipairs({ 80, 100, 100 }) do stale[i] = { t = NOW - 3600 - (4 - i) * DAY, low = p } end
    local Tk = IS.Market(stale, IS.MarketStartT("1d", NOW, stale[3].t), cfg)
    local thinS = setmetatable({ trend = Tk }, { __index = Sx })
    local aged
    for _, l in ipairs(T.BuildLines(thinS, Mx, T.Defaults(), true, NOW)) do if l.key == "trendVol" then aged = l.text .. " " .. l.right end end
    eq(aged and aged:find("Stable +0.0%", 1, true) ~= nil and aged:find("(1d ago)", 1, true) ~= nil, true, "trend without a scan today shows its age")
    Tk.lastT = NOW - 3600
    for _, l in ipairs(T.BuildLines(thinS, Mx, T.Defaults(), true, NOW)) do if l.key == "trendVol" then aged = l.text .. " " .. l.right end end
    eq(aged:find("ago", 1, true), nil, "a trend from today shows no age")
  end
  eq(T.Config({}).period, "7d", "config default period")
  local st = { tooltip = { lines = { paid = "bogus" }, period = "weird", trendThreshold = -3 } }
  local cc = T.Config(st)
  eq(cc.lines.paid, "off", "config repairs mode"); eq(cc.period, "7d", "config repairs period")
  eq(cc.trendThreshold, 5, "config repairs threshold"); eq(cc.lines.verdict, "always", "config default always")
  do local s = { tooltip = { linesV = 1, lines = { sold = "ctrl", paid = "shift" } } }; A.DB.MigrateSettings(s); eq(T.Config(s).lines.sold, "alt", "a Ctrl line moves to Alt") end
  eq(T.Config({ tooltip = { period = "all" } }).period, "all", "config keeps valid period")
  eq(T.Config({}).lastTrades, false, "last trades lines off by default")
  eq(T.Config({ tooltip = { lastTrades = true } }).lastTrades, true, "config keeps last trades on")
  eq(T.Config({ tooltip = { lastTrades = "yes" } }).lastTrades, false, "config repairs last trades")

  -- last sold / last bought lines: newest record of all time, unit prices, ignored characters left out
  fresh(); db = AHLEDGER_DB; IS.Invalidate()
  db.sales[1] = { id = 1, t = NOW - 50 * 86400, qty = 1, gross = 999, cut = 0, itemID = 100, itemName = "Foo", char = "A-R" }
  db.sales[2] = { id = 2, t = NOW - 40 * 86400, qty = 2, gross = 300, cut = 0, itemID = 100, itemName = "Foo", char = "A-R" }
  db.sales[3] = { id = 3, t = NOW - 60, qty = 1, gross = 5, cut = 0, itemID = 100, itemName = "Foo", char = "B-R" }
  db.purchases[1] = { id = 1, t = NOW - 3 * 3600, qty = 4, price = 240, itemID = 100, itemName = "Foo", char = "A-R" }
  local lt = IS.LastTrades(db, { itemID = 100, name = "Foo" }, NOW)
  eq(lt.soldT, NOW - 60, "last trades newest sale"); eq(lt.soldUnit, 5, "last trades sale unit price")
  eq(lt.boughtT, NOW - 3 * 3600, "last trades newest purchase"); eq(lt.boughtUnit, 60, "last trades purchase unit price")
  Q.SetIgnored(db.settings, "B-R", true); IS.Invalidate()
  lt = IS.LastTrades(db, { itemID = 100, name = "Foo" }, NOW)
  eq(lt.soldT, NOW - 40 * 86400, "last trades reach past the tooltip period"); eq(lt.soldUnit, 150, "last trades skip ignored characters")
  eq(IS.LastTrades(db, { itemID = 999, name = "Nope" }, NOW), nil, "last trades none for an unknown item")
  local rows = T.LastTradeLines(lt, NOW)
  local G, E = "|cff9d9d9d", "|r" -- the age is grey
  eq(#rows, 2, "last trade rows"); eq(rows[1].text, "Last sold " .. G .. "40d" .. E, "last sold text"); eq(rows[1].price, 150, "last sold price")
  eq(rows[2].text, "Last bought " .. G .. "3h" .. E, "last bought text"); eq(rows[2].price, 60, "last bought price")
  rows = T.LastTradeLines({ boughtT = NOW - 30, boughtUnit = 7 }, NOW)
  eq(#rows, 1, "only the line with data"); eq(rows[1].text, "Last bought " .. G .. "1m" .. E, "line without a sale")
  eq(#T.LastTradeLines(nil, NOW), 0, "no rows without trades")
  Q.SetIgnored(db.settings, "B-R", false); IS.Invalidate()

  -- hide the vendor sell price
  eq(T.Config({}).hideSellPrice, false, "sell price shown by default")
  eq(T.Config({ tooltip = { hideSellPrice = true } }).hideSellPrice, true, "config keeps hide sell price")
  do
    local ready = A.DB.ready
    A.DB.ready = true
    T.Config().hideSellPrice = true
    eq(T.HideSellPrice(), true, "sell price line consumed when the setting is on")
    T.Config().hideSellPrice = false
    eq(T.HideSellPrice(), false, "sell price line kept when the setting is off")
    T.Config().hideSellPrice = true
    A.DB.ready = false
    eq(T.HideSellPrice(), false, "sell price line kept before the saved variables load")
    A.DB.ready = ready
    T.Config().hideSellPrice = false
  end

  -- ignored characters
  fresh(); db = AHLEDGER_DB
  db.sales[1] = { id = 1, t = NOW - 5, qty = 1, gross = 10, cut = 0, itemID = 100, itemName = "Foo", char = "A-R" }
  db.sales[2] = { id = 2, t = NOW - 5, qty = 1, gross = 10, cut = 0, itemID = 100, itemName = "Foo", char = "B-R" }
  eq(#Q.Filter(db.sales, "all", nil, NOW), 2, "no ignored chars")
  Q.SetIgnored(db.settings, "B-R", true)
  eq(Q.IsIgnored("B-R"), true, "ignored flag")
  eq(#Q.Filter(db.sales, "all", nil, NOW), 1, "ignored char hidden")
  eq(#Q.Filter(db.sales, "all", "B-R", NOW), 1, "explicit char filter still shows it")
  eq(IS.Compute(db, { itemID = 100, name = "Foo" }, nil).soldQty, 1, "ignored char out of item stats")
  eq(#Q.Chars(db), 2, "chars list keeps ignored")
  Q.SetIgnored(db.settings, "B-R", false)
  eq(#Q.Filter(db.sales, "all", nil, NOW), 2, "unignore")

  -- erase keeps settings and candles
  db.settings.modules = { minimap = false }; db.candles["100"] = { [1] = { n = 1 } }
  A.DB.EraseRecords()
  eq(#AHLEDGER_DB.sales, 0, "erase records"); eq(AHLEDGER_DB.settings.modules.minimap, false, "erase keeps settings")
  eq(AHLEDGER_DB.candles["100"] ~= nil, true, "erase keeps candles")

  -- recorder switch
  AHLEDGER_DB.settings.recordPrices = false
  local before = A.Prices.state.passes
  A.Prices.Run()
  eq(A.Prices.state.running, false, "recorder off does not start a pass"); eq(A.Prices.state.passes, before, "recorder off no pass")
end

do -- UI v2 helpers: ago text, previous period, open listings, scoped db
  local U = A.Util
  eq(U.Ago(10), "now", "ago now"); eq(U.Ago(300), "5m ago", "ago min"); eq(U.Ago(3 * 3600 + 5), "3h ago", "ago hours")
  eq(U.Ago(2 * 86400), "2d ago", "ago days"); eq(U.Ago(15 * 86400), "2w ago", "ago weeks")
  fresh()
  local function sale(gross, cut, back, t, char) rec("sales", { itemName = "X", qty = 1, gross = gross, cut = cut, depositBack = back, char = char or "A-R", t = t }) end
  sale(1000, 50, 0, NOW - 2 * D); sale(400, 20, 0, NOW - 9 * D); sale(200, 10, 0, NOW - 20 * D)
  local R = Q.PrevRange("7d", NOW)
  eq(R.start, NOW - 14 * D, "prev range start"); eq(R.stop, NOW - 7 * D, "prev range stop"); eq(Q.PrevRange("all", NOW), nil, "no prev for all")
  eq(#Q.Filter(AHLEDGER_DB.sales, R, nil, NOW), 1, "filter by window")
  local ch = A.DeskData.Tiles(AHLEDGER_DB, "7d", nil, NOW).range
  eq(ch.net, 950, "net now"); eq(ch.prev, 380, "net prev"); eq(ch.diff, 570, "net diff"); eq(ch.pct, nil, "no pct against a previous net under 1 gold")
  eq(A.DeskData.Tiles(AHLEDGER_DB, "all", nil, NOW).range.prev, nil, "net all has no prev")
  eq(A.DeskData.Tiles(AHLEDGER_DB, "90d", nil, NOW).range.pct, nil, "empty prev gives no pct")
  eq(A.DeskData.Tiles(AHLEDGER_DB, "7d", "B-R", NOW).range.net, 0, "net other char")
  eq(#Q.Scoped(AHLEDGER_DB, "B-R", NOW).sales, 0, "scoped char"); eq(#Q.Scoped(AHLEDGER_DB, nil, NOW).sales, 3, "scoped all")
  -- open listings: duration 1/2/3 = 2/8/24 h on Forever
  local function open(id, dur, ageH, unit, qty, remaining, state)
    AHLEDGER_DB.postings[id] = { id = id, itemName = "P" .. id, qty = qty, remaining = remaining, unit = unit, duration = dur,
      deposit = 0, state = state or "open", t = NOW - ageH * 3600, char = "A-R", house = "Realm-Alliance" }
  end
  open(201, 2, 7.5, 100, 5, 3)        -- 30 min left: counts, expires soon
  open(202, 1, 3, 999, 1, 1)          -- 2 h post, 3 h old: waiting for the expiry mail
  open(203, 3, 1, 50, 2, 2)           -- 23 h left
  open(204, 2, 1, 7, 1, 1, "sold")    -- not open
  open(205, 3, 23, 10, 1, 1)         -- 1 h left: soon
  local L = Q.OpenListings(AHLEDGER_DB, NOW)
  eq(L.count, 3, "open count"); eq(L.gold, 300 + 100 + 10, "open gold uses remaining"); eq(L.qty, 6, "open qty")
  eq(L.soon, 2, "expire within 2h"); eq(L.overdue, 1, "overdue not listed")
  eq(Q.OpenListings(AHLEDGER_DB, NOW, "B-R").count, 0, "open listings char filter")
  eq(Q.DURATION_HOURS[1], 2, "2h"); eq(Q.DURATION_HOURS[2], 8, "8h"); eq(Q.DURATION_HOURS[3], 24, "24h")
end

do -- movers, settings migration
  local M = A.Market
  local function hist(...) local h = {} for i, v in ipairs({ ... }) do h[i] = { t = NOW - (10 - i) * D, low = v } end return h end
  local mv = M.Movers({ { key = "1", history = hist(100, 110, 120) }, { key = "2", history = hist(100, 50) },
    { key = "3", history = hist(100) }, { key = "4", history = hist(100, 101) } }, nil, 2)
  eq(#mv, 2, "movers limited"); eq(mv[1].entry.key, "2", "biggest absolute move first"); eq(mv[1].change.pct, -50, "mover pct")
  eq(mv[2].entry.key, "1", "second mover"); eq(#mv[2].values, 3, "mover values for the sparkline")
  eq(#M.Movers({ { key = "3", history = hist(100) } }, nil, 5), 0, "one point is no move")
  eq(#M.Movers({ { key = "1", history = hist(100, 110, 120) } }, NOW - 7 * D - 1, 5), 0, "range cuts history")

  -- market value: median of daily closes over 14 days, own candles beat Auctionator's daily low
  do
    local day0, now = 0, 100 * 86400 + 3600
    local function h(day, low, avail) return { day = day, low = low, available = avail } end
    local hist = { h(70, 5000, 1), h(90, 100, 10), h(92, 120, 20), h(94, 100, 30), h(96, 140, 40), h(99, 1000, 50), h(101, 7, 1) }
    local v = M.ComputeValue(hist, { [99] = { c = 130, a = 60 }, [98] = { c = 110 } }, 90, now, day0)
    -- window days 87..100: 90:100 92:120 94:100 96:140 98:110 99:130 (the 1000 low is replaced by the candle close)
    eq(v.days, 6, "value days (old and future days ignored)"); eq(v.source, "median", "value source"); eq(v.value, 115, "median of daily closes")
    eq(math.abs(v.volatility - 15 / 115 * 100) < 1e-9, true, "volatility = median absolute deviation / value")
    eq(v.volume, 30, "typical volume = median listed quantity")
    local thin = M.ComputeValue({ h(99, 100), h(100, 120) }, nil, 150, now, day0)
    eq(thin.value, 150, "under 3 days falls back to the current price"); eq(thin.source, "current", "current source"); eq(thin.volatility, nil, "no volatility from thin history")
    local last = M.ComputeValue({ h(99, 100), h(100, 120) }, nil, nil, now, day0)
    eq(last.value, 110, "thin history without a current price uses what exists"); eq(last.source, "thin", "thin source")
    eq(M.ComputeValue({}, nil, nil, now, day0).value, nil, "nothing known, no value")
    eq(M.ComputeValue({ h(1, 100), h(2, 100), h(3, 100) }, nil, 50, now, day0).source, "current", "days outside the window do not count")
    eq(M.ComputeValue({ h(98, 100), h(99, 100), h(100, 100) }, nil, nil, now, day0).volatility, 0, "flat prices have zero volatility")
    -- a price step (FAL-645): the latest 3+ priced days all more than 40% from the 14-day median, on one side, are the
    -- value; a one- or two-day spike and noise are not, nor a step down on a market of under 5 listed a day
    local function series(...) local s = { ... } local out = {} for i, p in ipairs(s) do out[i] = h(100 - #s + i, p, 20) end return out end
    local function listedLast(hist, n) for i = #hist - 2, #hist do hist[i].available = n end return hist end
    local function rep(p, n, t) t = t or {} for _ = 1, n do t[#t + 1] = p end return t end
    local stepped = M.ComputeValue(series(unpack(rep(230, 1, rep(220, 1, rep(210, 1, rep(1000, 11)))))), nil, nil, now, day0)
    eq(stepped.value, 220, "a step down held 3 days is the value"); eq(stepped.source, "median", "a step value is a median"); eq(stepped.days, 14, "a step keeps the window's days")
    eq(math.abs(stepped.volatility - 10 / 220 * 100) < 1e-9, true, "a step's volatility is over the days the value rests on")
    eq(M.ComputeValue(series(unpack(rep(220, 2, rep(1000, 12)))), nil, nil, now, day0).value, 1000, "a step of 2 days is not yet the price")
    eq(M.ComputeValue(series(unpack(rep(3000, 3, rep(1000, 11)))), nil, nil, now, day0).value, 3000, "a step up held 3 days is the value")
    eq(M.ComputeValue(series(unpack(rep(200, 1, rep(1000, 13)))), nil, nil, now, day0).value, 1000, "a one-day dip is no step")
    eq(M.ComputeValue(series(unpack(rep(5000, 2, rep(1000, 12)))), nil, nil, now, day0).value, 1000, "a two-day spike is no step")
    eq(M.ComputeValue(series(unpack(rep(1000, 1, rep(200, 3, rep(1000, 10))))), nil, nil, now, day0).value, 1000, "a dip the price came back from is no step")
    eq(M.ComputeValue(series(1000, 1250, 800, 1150, 700, 1300, 950, 1100, 750, 1200, 900, 660, 650, 640), nil, nil, now, day0).value, 925, "noise of under 40% stays the 14-day median")
    eq(M.ComputeValue(series(unpack(rep(220, 7, rep(1000, 7)))), nil, nil, now, day0).value, 220, "a step half the window old reads the new price, not the middle")
    local gapped = { h(87, 1000), h(88, 1000), h(89, 1000), h(90, 1000), h(91, 1000), h(92, 1000), h(93, 1000), h(94, 1000), h(96, 220, 20), h(98, 220, 20), h(100, 220, 20) }
    eq(M.ComputeValue(gapped, nil, nil, now, day0).value, 220, "the step counts priced days, gaps between them allowed")
    eq(M.ComputeValue(listedLast(series(unpack(rep(220, 3, rep(1000, 11)))), 4), nil, nil, now, day0).value, 1000, "a step down with under 5 listed a day is no step: one cheap listing can be the low")
    eq(M.ComputeValue(listedLast(series(unpack(rep(220, 3, rep(1000, 11)))), nil), nil, nil, now, day0).value, 1000, "a step down without a listed count is no step")
    eq(M.ComputeValue(listedLast(series(unpack(rep(3000, 3, rep(1000, 11)))), 1), nil, nil, now, day0).value, 3000, "a step up needs no listed count: the low rose past every cheaper listing")
    eq(M.ComputeValue({}, { [98] = { c = 220, a = 5 }, [99] = { c = 220, a = 5 }, [100] = { c = 220, a = 5 },
      [90] = { c = 1000 }, [91] = { c = 1000 }, [92] = { c = 1000 }, [93] = { c = 1000 } }, nil, now, day0).value, 220, "a step down on our own candles, 5 listed a day")
    eq(M.VolatilityLabel(2), "steady", "volatility steady"); eq(M.VolatilityLabel(10), "moderate", "volatility moderate")
    eq(M.VolatilityLabel(40), "volatile", "volatility volatile"); eq(M.VolatilityLabel(nil), nil, "no volatility label")
    local function flat(r) return r.text .. " " .. r.right end
    local tx = table.concat({ flat(A.Tooltip.MarketText(v)), flat(A.Tooltip.VolatilityText(v)), flat(A.Tooltip.VolumeText(v)) }, "\n")
    eq(tx:find("Market value", 1, true) ~= nil and tx:find("Volatility", 1, true) ~= nil and tx:find("Listed", 1, true) ~= nil and tx:find("Volume", 1, true) == nil, true, "market tooltip line: the daily number is listings, not volume")
    eq(flat(A.Tooltip.MarketText(thin)):find("current price", 1, true) ~= nil, true, "market tooltip names the fallback")
    eq(A.Tooltip.VolatilityText(thin), nil, "thin history: no volatility row")
    eq(A.Tooltip.MarketText({ days = 0 }), nil, "no market line without a value")
  end

  local S2 = { range = "weird", marketRange = "90d", defaultTab = "sales" }
  A.DB.MigrateSettings(S2)
  eq(S2.range, "90d", "unknown range falls back to the old marketRange"); local S3 = { range = "today" }; A.DB.MigrateSettings(S3); eq(S3.range, "today", "today is a valid range"); eq(S2.marketRange, nil, "marketRange removed"); eq(S2.defaultTab, "activity", "sales tab maps to activity")
  S2 = { marketRange = "90d", defaultTab = "summary" }
  A.DB.MigrateSettings(S2)
  eq(S2.range, "90d", "market range adopted when no ledger range"); eq(S2.defaultTab, "ledger", "summary maps to ledger")
  for saved, want in pairs({ desk = "ledger", ledger = "ledger", activity = "activity", sales = "activity", market = "market", sniper = "goldmaking" }) do
    local S4 = { defaultTab = saved }; A.DB.MigrateSettings(S4); eq(S4.defaultTab, want, "defaultTab " .. saved .. " -> " .. want)
  end
  S2 = { range = "all", marketRange = "7d", defaultTab = "market" }
  A.DB.MigrateSettings(S2)
  eq(S2.range, "all", "ledger range wins"); eq(S2.defaultTab, "market", "market stays")
  for _, old in ipairs({ "purchases", "postings", "failures" }) do
    S2 = { defaultTab = old }; A.DB.MigrateSettings(S2); eq(S2.defaultTab, "activity", old .. " maps to activity")
  end
  S2 = { defaultTab = "items", range = "30d" }; A.DB.MigrateSettings(S2); eq(S2.defaultTab, "stats", "items maps to stats"); eq(S2.statsSection, "items", "items opens Stats > By item"); eq(S2.range, "30d", "30d stays")
  S2 = { defaultTab = "deals", dealsMode = "crafts", flipMargin = 0.2 }; A.DB.MigrateSettings(S2)
  eq(S2.defaultTab, "goldmaking", "deals maps to goldmaking"); eq(S2.goldTab, "crafts", "crafts mode carried over"); eq(S2.dealsMode, nil, "dealsMode removed"); eq(S2.flipMargin, nil, "flipMargin removed")
  S2 = { dealsMode = "restock" }; A.DB.MigrateSettings(S2); eq(S2.goldTab, nil, "an old restock deals mode sets no tab"); eq(S2.dealsMode, nil, "dealsMode removed")
  for _, k in ipairs({ "ledger", "activity", "market", "goldmaking", "stats" }) do
    S2 = { defaultTab = k }; A.DB.MigrateSettings(S2); eq(S2.defaultTab, k, k .. " is a valid page")
  end
  S2 = { defaultTab = "bogus", range = "bogus" }; A.DB.MigrateSettings(S2); eq(S2.defaultTab, nil, "unknown page dropped"); eq(S2.range, nil, "unknown range dropped")
  A.DB.MigrateSettings(S2); eq(S2.range, nil, "migration is idempotent")
  fresh()
  AHLEDGER_DB = { version = 3, settings = { defaultTab = "failures" } }; A.DB.Init()
  eq(AHLEDGER_DB.settings.defaultTab, "activity", "Init migrates settings")
end

do -- skins: theme lookup and the settings.skin migration
  local T = A.UI.Themes
  for _, k in ipairs(A.DB.SKIN_KEYS) do
    local th = T.Get(k)
    eq(th.name, k, "theme " .. k .. " found")
    eq(T[k].label ~= nil, true, "theme " .. k .. " has a label")
    for _, tok in ipairs({ "bg", "panel", "border", "gold", "text", "muted", "dim", "green", "red", "label", "num", "line", "area", "grid", "hi",
      "rowline", "btnBg", "btnSelBg", "btnFg", "btnSelFg", "btnLight", "btnDark", "navBg", "badgeBg", "field", "fieldEdge",
      "catAh", "catMail", "catTrade", "catQuest", "catVendor", "catLoot", "catSpend", "catOther" }) do
      eq(type(th.c[tok]), "table", "theme " .. k .. " colour " .. tok)
    end
    eq(th.btn ~= nil and th.nav ~= nil and th.badge ~= nil and th.panel ~= nil and th.chrome ~= nil, true, "theme " .. k .. " style fields")
  end
  eq(T.Get(nil).name, "stone", "no name gives stone"); eq(T.Get("bogus").name, "stone", "unknown name gives stone")
  eq(T.Get("order").name, "stone", "non-theme key gives stone"); eq(T.Get("midnight").name, "stone", "removed skin gives stone")
  eq(#T.order, #A.DB.SKIN_KEYS, "theme order matches the skin keys")
  local S3 = {}; A.DB.MigrateSettings(S3); eq(S3.skin, "stone", "missing skin becomes stone")
  S3 = { skin = "midnight" }; A.DB.MigrateSettings(S3); eq(S3.skin, "stone", "removed midnight skin becomes stone")
  S3 = { skin = "blizzard" }; A.DB.MigrateSettings(S3); eq(S3.skin, "blizzard", "blizzard kept")
  S3 = { skin = "tritone" }; A.DB.MigrateSettings(S3); eq(S3.skin, "stone", "removed tritone becomes stone")
  eq(T.order[1], "stone", "stone first"); eq(T.order[2], "blizzard", "Classic second"); eq(T.Get("blizzard").label, "Classic", "Classic label")
  S3 = { skin = "neon" }; A.DB.MigrateSettings(S3); eq(S3.skin, "stone", "unknown skin becomes stone")
  A.DB.MigrateSettings(S3); eq(S3.skin, "stone", "skin migration is idempotent")
  S3 = { skin = "ellesmere" }; A.DB.MigrateSettings(S3); eq(S3.skin, "ellesmere", "ellesmere kept")
  T.TintEllesmere(0.9, 0.3, 0.6, 0.1, 0.1, 0.12)
  local ec = T.ellesmere.c
  eq(ec.gold[1] == 0.9 and ec.label[2] == 0.3 and ec.ring[3] == 0.6 and ec.area[4] == 0.10 and ec.btnSelBg[4] == 0.22, true,
    "EllesmereUI skin: accent tokens follow the tint")
  eq(ec.panel[3] == 0.12 and ec.dialog[3] == 0.12 and ec.bg[3] == 0.06 and T.ellesmere.plaque.text == ec.gold, true,
    "EllesmereUI skin: panel tokens follow the tint")
  T.TintEllesmere(1, 1, 1, 0.9, 0.9, 0.9); eq(T.ellesmere.c.btnBg[1], 1, "EllesmereUI skin: shades of a light panel tone stay a colour")
  T.TintEllesmere(); eq(T.ellesmere.c.gold[2] == 0.824 and T.ellesmere.c.panel[1] == 0.08, true, "EllesmereUI skin: no colours = its defaults")
  local E = A.Ellesmere -- EllesmereUI absent: nothing attached
  eq(E.Loaded(), false, "EllesmereUI absent: not loaded"); eq(E.FontPath(), nil, "EllesmereUI absent: the game font")
  eq(E.SkinName("ellesmere"), "stone", "EllesmereUI absent: a saved EllesmereUI skin draws as the default")
  eq(E.SkinName("terminal"), "terminal", "EllesmereUI absent: other skins draw as saved"); eq(E.SkinName(nil), nil, "no saved skin")
  fresh(); eq(AHLEDGER_DB.settings.skin, "stone", "fresh DB defaults to stone")
end

do -- Stats: money, listings, losses, records and patterns on synthetic records
  fresh()
  local db = AHLEDGER_DB
  local function at(day, hour, min) return os.time({ year = 2027, month = 1, day = day, hour = hour, min = min or 0 }) end
  local function post(id, t, qty, unit, deposit, name, char)
    db.postings[id] = { id = id, t = t, qty = qty, unit = unit, deposit = deposit, itemName = name, char = char, state = "sold", remaining = 0 }
  end
  post(1, at(10, 12), 10, 1000, 50, "Silk", "A-Realm")
  post(2, at(11, 12), 5, 2000, 80, "Wool", "A-Realm")
  post(3, at(12, 8), 2, 5000, 120, "Gem", "B-Realm")
  post(4, at(11, 13), 4, 100, 40, "Linen", "A-Realm")
  post(5, at(11, 14), 3, 100, 30, "Linen", "A-Realm")
  local function sale(name, t, qty, gross, cut, back, pid, char)
    db.sales[#db.sales + 1] = { id = #db.sales + 1, itemName = name, t = t, qty = qty, gross = gross, cut = cut,
      depositBack = back, postingId = pid, char = char }
  end
  sale("Silk", at(10, 14), 10, 9500, 475, 50, 1, "A-Realm")
  sale("Wool", at(11, 18), 5, 9000, 450, 80, 2, "A-Realm")
  sale("Gem", at(12, 9), 2, 10000, 500, 120, 3, "B-Realm")
  sale("Silk", at(14, 20), 1, 100, 5, 0, nil, "A-Realm")
  local function fail(name, kind, qty, lost, hour)
    db.failures[#db.failures + 1] = { id = #db.failures + 1, itemName = name, kind = kind, qty = qty, depositLost = lost,
      t = at(12, hour), char = "A-Realm" }
  end
  fail("Linen", "cancelled", 4, 40, 10); fail("Linen", "expired", 3, 30, 11)
  fail("Wool", "expired", 2, 10, 12); fail("Wool", "cancelled", 1, 5, 13)

  local st = A.Stats.Compute(db, "all", nil, NOW, nil)
  local T = A.Query.Totals(db, "all", nil, NOW, nil)
  eq(st.money.gross, 28600, "stats gross"); eq(st.money.net, T.net, "stats net matches Totals")
  eq(st.money.depositLost, 85, "stats deposits lost"); eq(st.money.depositLostExpired, 40, "stats lost to expiries")
  eq(st.money.depositLostCancelled, 45, "stats lost to cancels")
  eq(st.money.depositPaid, 320, "stats deposits paid"); eq(st.money.depositBack, 250, "stats deposits refunded")
  eq(st.money.activeDays, 4, "stats active days")
  eq(st.money.avgNetPerDay, math.floor(T.net / 4), "stats avg net per active day")
  eq(st.money.bestDay.date, os.date("%Y-%m-%d", at(12, 12)), "stats best day"); eq(st.money.bestDay.net, 9500, "stats best day net")
  eq(st.money.worstDay.date, os.date("%Y-%m-%d", at(14, 12)), "stats worst day"); eq(st.money.worstDay.net, 95, "stats worst day net")

  local L = st.listings
  eq(L.posts, 5, "stats posts"); eq(L.postUnits, 24, "stats units posted")
  eq(L.soldCount, 4, "stats sold count"); eq(L.soldQty, 18, "stats sold units")
  eq(L.expiredCount, 2, "stats expired count"); eq(L.expiredQty, 5, "stats expired units")
  eq(L.cancelledCount, 2, "stats cancelled count"); eq(L.cancelledQty, 5, "stats cancelled units")
  eq(string.format("%.4f", L.saleRate), string.format("%.4f", 18 / 23), "stats sale rate: sold / (sold + expired)")
  eq(string.format("%.4f", L.cancelRate), string.format("%.4f", 5 / 28), "stats cancel rate")
  eq(string.format("%.4f", L.expiryRate), string.format("%.4f", 5 / 23), "stats expiry rate: expired / (sold + expired)")
  eq(L.avgTimeToSell, 10800, "stats avg time to sell"); eq(L.timedSales, 3, "stats timed sales")
  eq(string.format("%.3f", L.medianPriceChange), "-0.050", "stats median price change vs listing")

  eq(#st.losses.byDeposit, 2, "stats top deposits list size")
  eq(st.losses.byDeposit[1].name, "Linen", "stats top deposit item"); eq(st.losses.byDeposit[1].depositLost, 70, "stats top deposit amount")
  eq(st.losses.byDeposit[2].name, "Wool", "stats second deposit item")
  eq(st.losses.byCancel[1].name, "Linen", "stats top cancel item (more units on a tie)")
  eq(st.losses.byCancel[1].cancels, 1, "stats cancel count"); eq(st.losses.byCancel[1].cancelQty, 4, "stats cancel units")

  local R = st.records
  eq(R.biggestSale.name, "Gem", "stats biggest sale item"); eq(R.biggestSale.gross, 10000, "stats biggest sale amount")
  eq(R.mostSold.name, "Silk", "stats most sold item"); eq(R.mostSold.qty, 11, "stats most sold units")
  eq(R.mostProfitable.name, "Gem", "stats most profitable item"); eq(R.mostProfitable.net, 9500, "stats most profitable net")
  eq(R.busiestDay.date, os.date("%Y-%m-%d", at(12, 12)), "stats most active day"); eq(R.busiestDay.events, 6, "stats most active day events")
  eq(R.streak, 3, "stats longest sale streak"); eq(R.streakEnd, os.date("%Y-%m-%d", at(12, 12)), "stats streak end")
  eq(R.distinctItems, 3, "stats distinct items"); eq(R.activeChars, 2, "stats characters active")
  -- FAL-628: By item lists every item with a record (an expired-only item too), so its count is the table's, not the traded one
  eq(R.itemRows, #A.Query.Items(db, "all", nil, NOW, nil), "stats item rows are By item's rows")
  eq(R.itemRows > R.distinctItems, true, "an item that only expired is a row of By item but not a traded item")
  eq((A.Stats.Headline("items", st)), tostring(R.itemRows), "the items headline counts the table's rows")

  eq(#st.weekday, 7, "stats weekday buckets"); eq(#st.hour, 24, "stats hour buckets")
  eq(st.weekday[1].label, "Mon", "stats weekday starts Monday")
  eq(st.weekday[1].count, 1, "stats Monday count"); eq(st.weekday[1].gold, 9000, "stats Monday gold")
  eq(st.weekday[2].gold, 10000, "stats Tuesday gold"); eq(st.weekday[4].count, 1, "stats Thursday count")
  eq(st.weekday[7].gold, 9500, "stats Sunday gold"); eq(st.weekday[3].count, 0, "stats Wednesday empty")
  eq(st.hour[15].count, 1, "stats 14h bucket"); eq(st.hour[15].gold, 9500, "stats 14h gold")
  eq(st.hour[10].gold, 10000, "stats 9h gold"); eq(st.hour[1].count, 0, "stats 0h empty")
  eq(#st.chars, 2, "stats per-character rows"); eq(st.chars[1].name, "A-Realm", "stats characters sorted by gross")
  eq(st.chars[1].gross, 18600, "stats char A gross"); eq(st.chars[2].gross, 10000, "stats char B gross")
  eq(st.chars[2].net, 10000 + 120 - 500 - 120, "stats char B net")
  eq(string.format("%.4f", st.chars[1].saleRate), string.format("%.4f", 16 / 21), "stats char A sale rate")
  eq(st.empty, false, "stats not empty")

  -- section list, headlines, waterfall
  eq(#A.Stats.SECTIONS, 20, "stats sections"); eq(A.Stats.SectionKey("timing"), "timing", "stats section key kept")
  for _, old in ipairs({ "weekday", "hour", "besttimes", "durations" }) do eq(A.Stats.SectionKey(old), "timing", "old stats key " .. old .. " opens timing") end
  do
    local order, headers = {}, {}
    for _, e in ipairs(A.Stats.ListEntries()) do
      if e.header then headers[#headers + 1] = e.header; order[#order + 1] = "#" .. e.header else order[#order + 1] = e.section.key end
    end
    eq(table.concat(order, ","), "overview,records,#Money,money,fees,losses,#Selling,results,listings,tts,timing,market,#Items,items,categories,tags,#Trading,flips,capital,crafts,blackwater,phases,#More,chars,buyers", "stats list order and headers")
    eq(table.concat(headers, ","), "Money,Selling,Items,Trading,More", "stats group headers")
  end
  eq(A.Stats.SectionKey("flips", false), "overview", "Ledger mode refuses the Flips section"); eq(A.Stats.SectionKey("flips", true), "flips", "Goblinomics keeps Flips")
  do
    local n = 0
    for _, e in ipairs(A.Stats.ListEntries(false)) do
      if e.section then n = n + 1; eq(e.section.pro, nil, "no trading section in Ledger mode: " .. e.section.key) end
      eq(e.header ~= "Trading", true, "no Trading header in Ledger mode")
    end
    eq(n, 15, "Ledger mode lists 15 stats sections")
  end
  eq(A.Stats.SectionKey("nope"), "overview", "unknown stats section becomes overview"); eq(A.Stats.SectionKey(nil), "overview", "no stats section is overview")
  local function head(k, x) local t, c = A.Stats.Headline(k, x or st); return t, c end
  local t1, c1 = head("money"); eq(t1:sub(1, 1), "+", "money headline is the signed net"); eq(c1, "green", "money headline colour")
  t1, c1 = head("listings"); eq(t1, "78%", "listings headline is the sale rate"); eq(c1, "green", "listings headline colour")
  t1, c1 = head("losses"); eq(t1, A.Util.CoinsShort(85), "losses headline is deposits lost"); eq(c1, "red", "losses headline colour")
  eq((head("records")), A.Util.CoinsShort(10000), "records headline is the biggest sale")
  eq((head("timing")), "-", "timing headline is the page's own (ExtraHead), not Stats.Headline")
  eq((head("chars")), "-", "characters headline without net worth data")
  do
    local g = A.DB.Get()
    A.Wallet.Record(g, "Alpha-R", 30000, NOW - 60); A.Wallet.Record(g, "Beta-R", 12000, NOW - 60)
    local sum = 0
    for _, d in ipairs(A.Wallet.PerChar(g, nil, time())) do sum = sum + d.value end
    eq(sum >= 42000, true, "net worth covers both characters")
    local t2, c2 = head("chars"); eq(t2, A.Util.CoinsShort(sum), "characters headline is the net worth total"); eq(c2, "gold", "characters headline colour")
    -- FAL-628: the headline follows the character picked, as the pane does
    eq((A.Stats.Headline("chars", st, "Beta-R")), A.Util.CoinsShort(A.Wallet.PerChar(g, "Beta-R", time())[1].value), "characters headline follows the character filter")
    eq(A.Stats.Shows("chars", { empty = true }), true, "Characters shows its net worth in an empty range")
  end
  eq(A.Stats.PeakIndex(st.weekday), 2, "peak weekday index"); eq(A.Stats.PeakIndex({ { gold = 0 } }), nil, "no peak without gold")
  local wf = A.Stats.Waterfall(st.money)
  eq(#wf, 6, "waterfall steps"); eq(wf[1].value, st.money.gross, "waterfall starts at gross"); eq(wf[6].kind, "total", "waterfall ends in the total")
  eq(wf[5].key, "fees", "waterfall has the cancel fees step"); eq(wf[5].value, -(st.money.cancelFees or 0), "cancel fees step is negative")
  local sum = 0
  for i = 1, 5 do sum = sum + wf[i].value end
  eq(sum, st.money.net, "waterfall steps add up to net")
  eq(wf[2].value, -st.money.cut, "waterfall cut is negative")

  local only = A.Stats.Compute(db, "all", "B-Realm", NOW, nil)
  eq(only.money.gross, 10000, "stats char filter gross"); eq(#only.chars, 1, "stats char filter rows")
  eq(only.records.activeChars, 1, "stats char filter active chars")
  local csv = A.Stats.CSV(st)
  eq(csv:find("Section,Label,Value,Count", 1, true) == 1, true, "stats csv header")
  eq(csv:find("Money,Gross sales,28600", 1, true) ~= nil, true, "stats csv money row")
  eq(csv:find("By weekday,Mon,9000,1", 1, true) ~= nil, true, "stats csv weekday row")
  eq(csv:find("Top deposits lost,Linen,70", 1, true) ~= nil, true, "stats csv top deposits row")

  fresh()
  local none = A.Stats.Compute(AHLEDGER_DB, "all", nil, NOW, nil)
  eq(none.empty, true, "stats empty db"); eq(none.money.avgNetPerDay, nil, "stats empty avg"); eq(none.records.streak, 0, "stats empty streak")
  eq(none.listings.saleRate, nil, "stats empty sale rate"); eq(#none.chars, 0, "stats empty chars")
  eq((A.Stats.Headline("listings", none)), "-", "empty listings headline"); eq((A.Stats.Headline("timing", none)), "-", "empty timing headline")
  eq((A.Stats.Headline("records", none)), "-", "empty records headline"); eq((A.Stats.Headline("losses", none)), "0", "empty losses headline")
end

do -- settings logic: scale, text size, sections, reset, key strings
  local SE = A.Settings
  eq(SE.Scale({}), 1, "scale default 100%"); eq(SE.Scale({ scale = 1.2 }), 1.2, "scale 120%")
  eq(SE.Scale({ scale = 0.83 }), 0.8, "scale snaps to the nearest choice"); eq(SE.Scale({ scale = "x" }), 1, "scale junk becomes 100%")
  eq(SE.Scale({ scale = 9 }), 1.2, "scale clamps high"); eq(SE.Scale({ scale = -1 }), 0.8, "scale clamps low")
  local s = {}
  SE.SetScale(s, 1.1); eq(s.scale, 1.1, "set scale"); SE.SetScale(s, 1); eq(s.scale, nil, "100% stores nothing")
  eq(SE.TextSize({}).key, "normal", "text size default"); eq(SE.TextOffset({}), 0, "text offset default")
  eq(SE.TextOffset({ textSize = "smaller" }), -2, "smaller offset"); eq(SE.TextOffset({ textSize = "small" }), -1, "small offset")
  eq(SE.TextOffset({ textSize = "large" }), 2, "large offset"); eq(SE.TextOffset({ textSize = "huge" }), 0, "unknown text size is normal")
  SE.SetTextSize(s, "large"); eq(s.textSize, "large", "set text size"); SE.SetTextSize(s, "normal"); eq(s.textSize, nil, "normal stores nothing")
  eq(SE.Font({}), "ellesmere", "font default is EllesmereUI's"); SE.SetFont(s, "game"); eq(s.font, "game", "game font stored")
  eq(SE.Font(s), "game", "game font read"); SE.SetFont(s, "ellesmere"); eq(s.font, nil, "EllesmereUI font stores nothing")
  eq(#SE.SECTIONS, 9, "settings sections"); eq(SE.SECTIONS[#SE.SECTIONS].key, "about", "about is last"); eq(SE.SectionKey(nil), "everyday", "no settings section is Everyday")
  do
    local function keys(list) local k = {} for _, d in ipairs(list) do k[#k + 1] = d.key end return table.concat(k, ",") end
    eq(keys(SE.SECTIONS), "everyday,selling,mail,bags,market,tooltips,crafting,yours,about", "the sections, in sidebar order")
    fresh()
    eq(A.Mode.Pro(), false, "settings sections: Ledger mode")
    eq(SE.SectionKey("goblinomics"), "market", "a stored Goblinomics section goes to Prices and deals in either mode")
    -- FAL-623: Tooltips is a group of its own after Prices and deals, with one tab, Tooltip Editor
    do
      local keys = {}
      for _, d in ipairs(SE.SECTIONS) do keys[#keys + 1] = d.key end
      eq(table.concat(keys, ","), "everyday,selling,mail,bags,market,tooltips,crafting,yours,about", "Tooltips sits right after Prices and deals")
      local t = SE.Tabs("tooltips")
      eq(#t == 1 and t[1].key or "", "tooltip", "Tooltips has one tab")
      eq(SE.TabLabel(t[1]), "Tooltip Editor", "its tab is the Tooltip Editor")
      for _, tab in ipairs(SE.Tabs("market")) do eq(tab.key ~= "tooltip", true, "Prices and deals has no tooltip tab") end
      eq(SE.SectionKey("tooltips"), "tooltips", "the stored Tooltips section stays")
      local sec, card = SE.Target("market", "tooltip")
      eq(sec .. "/" .. tostring(card), "tooltips/tooltip", "an old link to the market tooltip card lands on Tooltips")
    end
    -- a Goblinomics-only card is listed only in that mode; a link to it opens its section at the top in Ledger mode
    for _, c in ipairs({ { "market", "safety" } }) do
      eq(SE.CardDef(c[1], c[2]).pro, true, c[1] .. "/" .. c[2] .. " is a Goblinomics card")
      eq(SE.CardShown(SE.CardDef(c[1], c[2])), false, c[1] .. "/" .. c[2] .. " is not listed in Ledger mode")
      local sec, card = SE.Target(c[1], c[2])
      eq(sec == c[1] and card == nil, true, "a link to " .. c[1] .. "/" .. c[2] .. " opens the section alone in Ledger mode")
    end
    eq(SE.CardShown(SE.CardDef("selling", "cards")), true, "a plain card is listed in Ledger mode")
    -- Vendor drives Ledger surfaces (the Bags Vendor column, tooltips, the verdict): its switch shows in both modes
    eq(SE.CardShown(SE.CardDef("selling", "vendor")), true, "the Vendor card is listed in Ledger mode")
    eq(select(2, SE.Target(SE.ModuleCard("vendor"))), "vendor", "a link to the Vendor switch opens its card in Ledger mode")
    A.Mode.Set(true)
    for _, c in ipairs({ { "market", "safety" } }) do
      eq(SE.CardShown(SE.CardDef(c[1], c[2])), true, c[1] .. "/" .. c[2] .. " is listed in Goblinomics mode")
      local sec, card = SE.Target(c[1], c[2])
      eq(sec == c[1] and card == c[2], true, "a link to " .. c[1] .. "/" .. c[2] .. " opens that card in Goblinomics mode")
    end
    A.Mode.Set(false)
    -- every module has its switch on exactly one card, and a card names a module the registry knows
    local onCard = {}
    for _, d in ipairs(SE.SECTIONS) do
      for _, c in ipairs(SE.CARDS[d.key] or {}) do
        if c.module then
          eq(onCard[c.module], nil, "module " .. c.module .. " has one card")
          onCard[c.module] = true
          local s2, c2 = SE.ModuleCard(c.module)
          eq(s2 == d.key and c2 == c.key, true, "ModuleCard finds the card of " .. c.module)
        end
        eq(SE.CardLabel(c) ~= nil, true, "card " .. d.key .. "/" .. c.key .. " has a title")
      end
    end
    for _, m in ipairs(A.Modules.LIST) do eq(onCard[m.key], true, "module " .. m.key .. " has a card") end
  end
  do -- ## FAL-605: the groups -> tabs model
    for _, d in ipairs(SE.SECTIONS) do
      local inTab = {}
      for _, t in ipairs(d.tabs or {}) do
        for _, ck in ipairs(t.cards) do
          eq(inTab[ck], nil, d.key .. "/" .. ck .. " is in one tab only"); inTab[ck] = t.key
          eq(SE.CardDef(d.key, ck) ~= nil, true, "tab " .. d.key .. "/" .. t.key .. " names a real card: " .. ck)
        end
      end
      for _, c in ipairs(SE.CARDS[d.key] or {}) do
        eq(inTab[c.key], c.tab, "card " .. d.key .. "/" .. c.key .. " is in the tab its def names")
      end
      for _, k in ipairs(d.essentials or {}) do
        local w = SE.WHERE[k]
        eq(w ~= nil and w[1] == d.key and inTab[w[2]] ~= nil, true, "essential " .. k .. " has a home card in " .. d.key)
      end
      eq(SE.TabKey(d.key, "no-such-tab"), (SE.Tabs(d.key)[1] or {}).key, d.key .. ": an unknown tab falls back to the first")
      eq(SE.TabKey(d.key, nil), (SE.Tabs(d.key)[1] or {}).key, d.key .. ": no tab is the first")
    end
    local c1 = SE.CARDS.everyday[1]
    local prefix = SE.SectionDef("everyday").label .. " > " .. SE.TabLabel(SE.TabDef("everyday", c1.tab))
    eq(SE.Place("everyday"), SE.SectionDef("everyday").label, "a group alone is its name")
    eq(SE.Place("everyday", c1.key):sub(1, #prefix), prefix, "Place reads Group > Tab")
    local sell = SE.SectionDef("selling")
    local tab3, card3
    for _, t in ipairs(sell.tabs) do
      for i, ck in ipairs(t.cards) do
        if i > 1 and SE.CardLabel(SE.CardDef("selling", ck)) ~= SE.TabLabel(t) then tab3, card3 = t, ck end
      end
    end
    eq(card3 ~= nil, true, "Selling has a card that is not first on its tab")
    eq(SE.Place("selling", card3), sell.label .. " > " .. SE.TabLabel(tab3) .. " > " .. SE.CardLabel(SE.CardDef("selling", card3)), "Place reads Group > Tab > Card")
    -- a card's reset keys leave out what Reset settings keeps
    for k, w in pairs(SE.WHERE) do
      local has = false
      for _, rk in ipairs(SE.CardResetKeys(w[1], w[2])) do if rk == k then has = true end end
      eq(has, not SE.ResetKeeps(k, false), "CardResetKeys holds " .. k .. " unless it is kept")
    end
    -- ResetKeysNow: keys back to their defaults, the given modules on
    fresh()
    local def = SE.Defaults()
    local rk = SE.CardResetKeys("everyday", "look")
    eq(#rk > 0, true, "the Look card has keys to reset")
    local st = A.DB.Get().settings
    for _, k in ipairs(rk) do if type(def[k]) ~= "table" then st[k] = "x-changed" end end
    local mod = A.Modules.LIST[1].key
    A.Modules.Set(mod, false); eq(A.Modules.On(mod), false, "the module is off before the reset")
    SE.ResetKeysNow(rk, { mod })
    st = A.DB.Get().settings
    for _, k in ipairs(rk) do
      if type(def[k]) ~= "table" then eq(st[k], def[k], "ResetKeysNow puts " .. k .. " back to its default") end
    end
    eq(A.Modules.On(mod), true, "ResetKeysNow turns the given module on")
  end
  eq(SE.SectionKey("market"), "market", "valid settings section kept"); eq(SE.SectionKey("nope"), "everyday", "unknown settings section is Everyday")
  for old, new in pairs({ display = "everyday", alerts = "mail", recorder = "yours", characters = "yours", tags = "yours", general = "everyday",
    modules = "everyday", chat = "mail", people = "yours", data = "yours", de = "selling" }) do
    eq(SE.SectionKey(old), new, "old settings section " .. old .. " maps to " .. new)
  end
  for _, d in ipairs(SE.SECTIONS) do eq(d.icon ~= nil and d.desc ~= nil, true, "settings section " .. d.key .. " has icon and description") end
  local old = { settingsOpen = true, settingsSections = { a = true } }; A.DB.MigrateSettings(old)
  eq(old.settingsOpen, nil, "migration drops settingsOpen"); eq(old.settingsSections, nil, "migration drops settingsSections")
  old = { settingsExpand = true, skin = "stone" }; A.DB.MigrateSettings(old)
  eq(old.settingsExpand, nil, "migration drops the gone Expand less common settings switch"); eq(old.skin, "stone", "and keeps the rest")

  fresh()
  local st = AHLEDGER_DB.settings
  st.skin = "blizzard"; st.scale = 1.2; st.textSize = "large"; st.defaultTab = "stats"; st.range = "7d"; st.modules = { minimap = false }
  st.tooltip = { period = "30d" }; st.ignoredChars = { ["A-B"] = true }; st.watchGroups = { { id = "ungrouped", name = "Ungrouped", items = { "x" } }, { id = "g2", name = "G2", items = { "y" } } }; st.window = { point = "TOPLEFT", x = 5, y = 5 }
  st.phaseMarkers = { { id = "u1", t = 86400, label = "P2" } }; st.goblinomics = true; st.setupDone = true
  st.settingsSection = "market"; st.settingsGoblinTab = "vendor"
  AHLEDGER_DB.sales[1] = { id = 1 }; AHLEDGER_DB.candles["i"] = { [1] = {} }
  local same = st
  SE.Reset(st)
  eq(same, AHLEDGER_DB.settings, "reset keeps the same settings table")
  eq(st.skin, "stone", "reset skin"); eq(st.scale, nil, "reset scale"); eq(st.textSize, nil, "reset text size"); eq(st.defaultTab, nil, "reset page")
  eq(st.range, nil, "reset range"); eq(st.modules, nil, "reset modules"); eq(st.tooltip == nil or next(st.tooltip) == "linesV" and st.tooltip.linesV == A.DB.TOOLTIP_LINES_V, true, "reset tooltip"); eq(st.window, nil, "reset window")
  eq(st.ignoredChars["A-B"], true, "reset settings keeps ignored characters")
  eq(#A.Market.WatchItems(st), 2, "reset settings keeps the watched items"); eq(#st.watchGroups, 2, "reset settings keeps the watch groups")
  eq(st.phaseMarkers[1].label, "P2", "reset settings keeps phase markers"); eq(st.goblinomics, true, "reset settings keeps the mode")
  eq(st.setupDone, true, "reset settings keeps setup done")
  eq(st.settingsSection, "market", "reset keeps the selected settings section")
  eq(st.settingsGoblinTab, "vendor", "reset keeps the selected Goblinomics sub-tab")
  eq(#AHLEDGER_DB.sales, 1, "reset keeps records"); eq(AHLEDGER_DB.candles["i"] ~= nil, true, "reset keeps candles")
  eq(A.Tooltip.Config().period, A.Tooltip.Defaults().period, "tooltip config falls back to defaults after reset")
  SE.Reset(st, true)
  eq(st.ignoredChars, nil, "reset everything clears ignored characters")
  eq(#A.Market.WatchItems(st), 0, "reset everything clears the watchlist"); eq(#st.watchGroups, 1, "reset everything leaves only Ungrouped")
  eq(st.phaseMarkers == nil and st.goblinomics == nil, true,
    "reset everything clears the markers and mode")
  eq(st.setupDone, nil, "reset everything clears setup done (setup runs again)")
  eq(st.settingsSection == "market" and st.settingsGoblinTab == "vendor", true, "reset everything keeps the page state")
  eq(#AHLEDGER_DB.sales, 1, "reset everything keeps records")

  -- the dialogs' lists come from the reset itself: every key the page knows is cleared exactly when its line is in
  -- Cleared, kept exactly when it is in Kept, and no line stands for nothing
  for _, everything in ipairs({ false, true }) do
    local lines, s, mark = SE.ResetLines(everything), {}, {}
    local function has(list, line) for _, l in ipairs(list) do if l == line then return true end end end
    for _, map in ipairs({ SE.WHERE, SE.NO_CONTROL }) do for k in pairs(map) do mark[k] = {}; s[k] = mark[k] end end
    SE.Reset(s, everything)
    local used = {}
    for k, m in pairs(mark) do
      local cleared, line = s[k] ~= m, SE.ResetLine(k, everything)
      eq(cleared, not SE.ResetKeeps(k, everything), "reset (" .. tostring(everything) .. ") clears " .. k .. " as ResetKeeps says")
      if cleared then
        eq(has(lines.clear, line) or has(lines.made, line), true, "dialog Cleared lists " .. k .. " (" .. line .. ")")
        used[line] = true
      elseif not SE.KEEP[k] then
        eq(has(lines.keep, line) and not has(lines.clear, line), true, "dialog Kept lists " .. k .. " (" .. line .. ")")
      end
    end
    for _, list in ipairs({ lines.clear, lines.made }) do
      for _, line in ipairs(list) do eq(used[line], true, "dialog line '" .. line .. "' names something the reset clears") end
    end
    eq(#lines.made, everything and #SE.MADE or 0, "Cleared lists the made things only for Reset everything")
    eq(#lines.keep, #SE.RESET_ALWAYS + (everything and 0 or #SE.MADE), "Kept lists the made things only for Reset settings")
    eq(has(lines.keep, "Records, price history, tags, My list, kept and ignored items"), true, "Kept names kept and ignored items")
  end

  -- the Danger block's resets keep the settings as they were (db.resetUndo); Restore puts them back and never touches
  -- the records, the shared data settings or the safety slot
  fresh()
  AHLEDGER_DB.sales[1] = { id = 1 }
  local migrationCopy = { t = 1, reason = "before migration", counts = { total = 1 }, keepUntil = time() + 86400, data = {} }
  AHLEDGER_BAK = { safety = migrationCopy }
  st = AHLEDGER_DB.settings
  st.skin = "terminal"; st.goblinomics = true; st.candleDays = 90; st.candleWeeks = 40; st.archiveMonths = 6
  SE.ResetNow(false)
  eq(AHLEDGER_BAK.safety, migrationCopy, "reset settings leaves the safety slot, a before-migration copy, alone")
  eq(st.skin == "stone" and st.goblinomics == true, true, "reset settings: skin back, mode kept")
  eq(st.candleDays == 90 and st.candleWeeks == 40 and st.archiveMonths == 6, true, "reset settings keeps the shared data settings")
  eq(SE.UndoInfo().profile, "Default", "the undo copy names the profile")
  AHLEDGER_DB.sales[2] = { id = 2 } -- a sale made after the reset
  A.DB.Init() -- a /reload: the undo copy is saved with the db
  eq(SE.UndoInfo() ~= nil, true, "the undo copy survives a reload")
  eq(SE.UndoReset(), true, "restore works")
  eq(AHLEDGER_DB.settings, st, "restore refills the same settings table")
  eq(st.skin == "terminal" and st.goblinomics == true, true, "restore brings the skin back")
  eq(#AHLEDGER_DB.sales, 2, "restore keeps the sale made after the reset")
  eq(SE.UndoInfo(), nil, "restore uses the copy up")
  eq(AHLEDGER_BAK.safety, migrationCopy, "restore leaves the safety slot alone")
  st.setupDone = true
  SE.ResetNow(true)
  eq(AHLEDGER_BAK.safety, migrationCopy, "reset everything leaves the safety slot alone")
  eq(st.goblinomics == nil and st.setupDone == nil, true, "reset everything clears the mode and setup done")
  eq(st.candleDays == 90 and st.candleWeeks == 40 and st.archiveMonths == 6, true, "reset everything keeps the shared data settings")
  A.DB.Safety("test copy")
  eq(AHLEDGER_BAK.safety.data.resetUndo, nil, "backups do not carry the undo copy")
  AHLEDGER_BAK.safety = migrationCopy
  -- another profile active: restore is refused and nothing changes
  eq(A.Profiles.Create("Other", "blank"), true, "a second profile")
  eq(A.Profiles.Switch("Other"), true, "switch profile")
  local ok, why = SE.UndoReset()
  eq(ok, nil, "restore is refused on another profile"); eq(why:find("Default", 1, true) ~= nil, true, "the refusal names the profile")
  eq(AHLEDGER_DB.settings.goblinomics == nil and AHLEDGER_DB.settings.skin == "stone" and SE.UndoInfo() ~= nil, true, "the refusal changes nothing and keeps the copy")
  eq(A.Profiles.Switch("Default"), true, "switch back")
  eq(AHLEDGER_DB.profiles.Other ~= nil and AHLEDGER_DB.settings.goblinomics == nil, true, "the other profile is still stored, Default still reset")
  eq(SE.UndoReset(), true, "restore on the profile that was reset")
  eq(AHLEDGER_DB.settings.goblinomics == true and AHLEDGER_DB.settings.setupDone == true, true, "restore brings the mode and setup done back")

  -- a page's own reset (the footer's Reset <page>, FAL-299), on every page: it clears exactly that page's SE.WHERE keys
  -- less what Reset settings keeps, leaves every other setting (what you made, the mode, the shared data settings,
  -- the other pages) as it was, stores the undo copy, and Restore brings the page back
  local function dcopy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = dcopy(x) end
    return t
  end
  local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, x in pairs(a) do if not same(x, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
  end
  local kept = {}
  for k in pairs(SE.KEEP) do kept[k] = true end
  for k in pairs(SE.SHARED) do kept[k] = true end
  for _, m in ipairs(SE.MADE) do kept[m.key] = true end
  local pagesWithKeys, otherReset = 0, {}
  for _, d in ipairs(SE.SECTIONS) do
    local want = {}
    for k, w in pairs(SE.WHERE) do if w[1] == d.key and not kept[k] then want[#want + 1] = k end end
    table.sort(want)
    local keys = SE.SectionResetKeys(d.key)
    eq(table.concat(keys, ","), table.concat(want, ","), "Reset " .. d.key .. ": its own keys less the kept ones")
    if #keys > 0 then pagesWithKeys = pagesWithKeys + 1 end
    fresh()
    st = AHLEDGER_DB.settings
    local def = dcopy(st)
    st.watchGroups = { { name = "Herbs", items = { [2447] = true } } }
    st.ignoredChars = { ["Alt-Realm"] = true }
    st.goblinomics = true
    st.candleDays = 90
    -- every setting off its default (most defaults are unset and read as "x or default"): the values a control
    -- writes for the strings, numbers and tables, a flip for the booleans; the migration below drops a value it does
    -- not accept, so only what survives it counts
    local SAMPLE = { skin = def.skin == "terminal" and "stone" or "terminal", textSize = "small", scale = 1.1,
      font = "game", range = "7d", defaultTab = "items", sniperBudget = 5000, sniperDefaultPct = 55,
      sniperMaxAgeDays = 9, sniperReserve = 12345, sniperSpendCap = 54321, sniperAskAbove = 777, sniperMinVolume = 4,
      sniperMinProfit = 333, sniperScanTop = 7, craftBatch = 3, craftMinProfit = 222, planReserve = 1111,
      vendorMargin = 15, dealMinProfit = 444, mailExpiryDays = 5, fadeMovingPct = 40,
      priceCheckChannels = { GUILD = true }, tooltip = { lastSold = false }, mailRoutes = { { item = 2447, to = "Alt" } } }
    for k in pairs(SE.WHERE) do
      if not kept[k] and k ~= "modules" then
        if SAMPLE[k] ~= nil then st[k] = dcopy(SAMPLE[k])
        elseif type(def[k]) == "boolean" then st[k] = not def[k]
        else st[k] = false end -- the unset booleans read as "x ~= false" or "x == true": false is off its default
      end
    end
    A.Modules.Set("tooltip", false)
    A.DB.MigrateSettings(st)
    local before = dcopy(st)
    local flipped = 0
    for _, k in ipairs(keys) do
      if not same(before[k], def[k]) then
        flipped = flipped + 1
        if type(before[k]) ~= "boolean" then otherReset[type(before[k])] = true end
      end
    end
    SE.ResetSectionNow(d.key)
    local mine, bad = {}, {}
    for _, k in ipairs(keys) do mine[k] = true end
    local seen = {}
    for _, t in ipairs({ before, st }) do
      for k in pairs(t) do
        if not seen[k] and k ~= "modules" then
          seen[k] = true
          local expect = before[k]
          if mine[k] then expect = def[k] end
          -- a reset key may come back unset where the fresh default was false (debug: the one-time quiet flag set it);
          -- both read as off
          local ok = same(st[k], expect) or (mine[k] and expect == false and st[k] == nil)
          if not ok then bad[#bad + 1] = k end
        end
      end
    end
    table.sort(bad)
    eq(table.concat(bad, ","), "", "Reset " .. d.key .. ": only its own keys go back to their defaults")
    eq(A.Modules.On("tooltip"), d.key == "tooltips",
      "Reset " .. d.key .. ": the item tooltip switch is on only after Reset Tooltips, the section whose card holds it")
    local made = next(before.watchGroups) ~= nil and next(before.ignoredChars) ~= nil
    eq(made and same(st.watchGroups, before.watchGroups) and same(st.ignoredChars, before.ignoredChars)
      and st.goblinomics == true and st.candleDays == 90, true,
      "Reset " .. d.key .. " keeps watch groups, ignored characters, the mode and the shared data settings")
    local u = SE.UndoInfo()
    eq(u ~= nil and u.profile == "Default" and same(u.settings, before), true, "Reset " .. d.key .. " stores the settings from before")
    if flipped > 0 then
      eq(same(st, before), false, "Reset " .. d.key .. " changed a setting it holds")
      eq(SE.UndoReset(), true, "Restore after Reset " .. d.key)
      eq(same(st, before), true, "Restore brings the " .. d.key .. " settings back")
    end
  end
  eq(pagesWithKeys >= 6, true, "most pages have settings to reset")
  eq(otherReset.number and otherReset.string, true, "the page resets put a number and a string setting back, not only check boxes")

  eq(SE.KeyString("K", false, false, false), "K", "plain key"); eq(SE.KeyString("k", true, false, false), "SHIFT-K", "shift key, upper-cased")
  eq(SE.KeyString("F5", true, true, true), "ALT-CTRL-SHIFT-F5", "all modifiers in client order")
  eq(SE.KeyString("LSHIFT", true, false, false), nil, "bare modifier waits"); eq(SE.KeyString("RCTRL", false, true, false), nil, "bare right ctrl waits")
  eq(SE.KeyString("", false, false, false), nil, "empty key"); eq(SE.KeyString(nil, false, false, false), nil, "nil key")
  eq(SE.KeyString("ALT", false, false, true), nil, "bare alt waits")
  eq(SE.ACTION, "FAL_TOGGLE", "binding action name")
end

do -- Sniper engine
  local SN = A.Sniper
  local savedMoney = GetMoney
  GetMoney = function() return 1000000 end
  local calls, throttledNow = {}, false
  local rows = {}      -- [itemID] = array of result rows
  C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) calls[#calls + 1] = "search:" .. key.itemID end,
    IsThrottledMessageSystemReady = function() return not throttledNow end,
    GetNumCommoditySearchResults = function(id) return #(rows[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return rows[id][i] end,
    GetNumItemSearchResults = function(key) return #(rows[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return rows[key.itemID][i] end,
    PlaceBid = function(id, price) calls[#calls + 1] = "bid:" .. id .. ":" .. price end,
    StartCommoditiesPurchase = function(id, q) calls[#calls + 1] = "startc:" .. id .. ":" .. q end,
    ConfirmCommoditiesPurchase = function(id, q) calls[#calls + 1] = "confirmc:" .. id .. ":" .. q end,
    CancelCommoditiesPurchase = function() calls[#calls + 1] = "cancelc" end,
  }
  Enum = { AuctionHouseSortOrder = { Price = 4 } }
  local values = { [100] = 1000, [200] = 5000, [300] = 200 }
  local function open() A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
  local function close() A.Events.Dispatch("AUCTION_HOUSE_CLOSED") end
  local function reset()
    close(); fresh(); calls = {}; throttledNow = false; rows = {}
    AHLEDGER_DB.settings.sniperAsk = "above" -- the quotes below rise over the scan; the ask window has its own tests (sniper_safety)
    SN.SetValueProvider(function(id) return values[id] end)
  end

  -- guard while the AH is closed
  reset()
  eq(SN.Ready(), false, "sniper not ready closed")
  local ok, why = SN.Start({ 100 }); eq(ok, false, "start guarded"); eq(why, "AH is closed", "closed reason")
  ok = SN.Step(); eq(ok, false, "step guarded")
  ok = SN.Buy({ itemID = 1 }, 1); eq(ok, false, "buy guarded")
  ok = SN.Confirm(); eq(ok, false, "confirm guarded")
  open(); eq(SN.Ready(), true, "ready after show")

  -- list: pct / max, validation, defaults
  eq(SN.Add(100), true, "add default")
  eq(SN.List()[1].pct, 0.7, "default pct 0.7")
  eq(SN.Threshold(100), 700, "pct threshold")
  AHLEDGER_DB.settings.sniperDefaultPct = 0.5
  eq(SN.Add(200), true, "add 2"); eq(SN.Threshold(200), 2500, "setting default pct")
  eq(SN.Add(300, { mode = "max", max = 150 }), true, "add max")
  eq(SN.Threshold(300), 150, "max threshold")
  eq(SN.Threshold(999), nil, "unknown item threshold nil")
  eq(SN.Set(100, { pct = 0.9 }), true, "set pct"); eq(SN.Threshold(100), 900, "new pct")
  eq((SN.Set(100, { pct = 5 })), false, "reject pct 5"); eq(SN.Threshold(100), 900, "unchanged after reject")
  eq((SN.Add(100, { mode = "max" })), false, "max without price")
  eq(SN.List()[1].mode, "pct", "mode unchanged after reject")
  eq((SN.Add(-4)), false, "bad id"); eq((SN.Add("x")), false, "string id"); eq((SN.Add(nil)), false, "nil id")
  eq((SN.Add(7, { max = "lots" })), false, "garbage max"); eq((SN.Set(8, {})), false, "set missing")
  eq((SN.Add(100, nil)), true, "re-add existing keeps")
  eq(#SN.List(), 3, "three entries")
  SN.List()[1].pct = 0.01; eq(SN.List()[1].pct, 0.9, "List returns copies")
  values[200] = nil; eq(SN.Threshold(200), nil, "missing value no threshold")
  eq(SN.Remove(200), true, "remove"); eq((SN.Remove(200)), false, "remove again")
  values[200] = 5000

  -- scan: one search per Step, unpriced item skipped, results -> sorted hits
  reset(); open()
  SN.Add(100); SN.Add(200); SN.Add(300, { mode = "max", max = 150 }); SN.Add(400)
  eq(SN.Start(SN.List()), true, "start")
  ok, why = SN.Step(); eq(ok, true, "step 1"); eq(#calls, 1, "one search"); eq(calls[1], "search:100", "first item")
  ok, why = SN.Step(); eq(ok, false, "second click waits"); eq(why, "waiting for results", "reason waiting"); eq(#calls, 1, "still one search")
  eq(SN.Busy(), true, "a search waiting for its answer: busy (the Undercut scan holds its searches)")
  rows[100] = { { unitPrice = 900, quantity = 5, auctionID = 11 }, { unitPrice = 650, quantity = 2, auctionID = 15 },
    { unitPrice = 600, quantity = 2, auctionID = 12 }, { unitPrice = 701, quantity = 1, auctionID = 13 },
    { unitPrice = 500, quantity = 1, auctionID = 14, containsOwnerItem = true } }
  local seen = {}
  local off = SN.OnUpdate(function(kind) seen[#seen + 1] = kind end)
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 999) -- not the awaited item
  eq(#SN.Hits(), 0, "other item ignored")
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  local hits = SN.Hits()
  eq(#hits, 2, "two commodity hits (own listing and dearer ones skipped)")
  eq(hits[1].auctionID, 12, "cheapest first"); eq(hits[1].pctOfValue, 0.6, "pct of value")
  eq(hits[1].estProfitUnit, 350, "profit per unit after 5% cut"); eq(hits[1].estProfit, 700, "total profit")
  eq(hits[1].commodity, true, "commodity flag"); eq(hits[1].threshold, 700, "threshold on the hit")
  eq(seen[#seen], "hits", "update callback fired")
  eq(SN.Busy(), false, "answered: not busy")
  do -- an Undercut scan search waiting for its answer holds the Sniper's next search
    local usBusy, nCalls = A.UndercutScan.Busy, #calls
    A.UndercutScan.Busy = function() return true end
    ok, why = SN.Step()
    eq(why, "waiting for results", "an Undercut scan search waiting: the Sniper holds its own"); eq(#calls, nCalls, "no search sent")
    A.UndercutScan.Busy = usBusy
  end
  ok = SN.Step(); eq(ok, true, "step 2"); eq(calls[2], "search:200", "second item")
  rows[200] = { { buyoutAmount = 4000, quantity = 1, auctionID = 21 }, { buyoutAmount = 2000, quantity = 1, auctionID = 22 },
    { buyoutAmount = 0, quantity = 1, auctionID = 23 }, { buyoutAmount = 3000, quantity = 1, auctionID = 24 } }
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  hits = SN.Hits()
  eq(#hits, 4, "two item hits added (3500 cap, no-buyout skipped)")
  for i = 2, #hits do eq(hits[i - 1].pctOfValue <= hits[i].pctOfValue, true, "sorted ascending " .. i) end
  eq(hits[1].auctionID, 22, "item at 40% first"); eq(hits[1].commodity, false, "item flag"); eq(hits[1].buyout, 2000, "buyout kept")
  ok = SN.Step(); eq(ok, true, "step 3 (max mode)"); eq(calls[3], "search:300", "third")
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 300) -- no rows: no hits, no error
  eq(#SN.Hits(), 4, "no new hits")
  ok, why = SN.Step(); eq(ok, false, "queue done (400 has no value)"); eq(why, "done", "done reason"); eq(#calls, 3, "no search for unpriced")
  eq(seen[#seen], "done", "done callback")
  off()
  local st = SN.Status()
  eq(st.done, true, "status done"); eq(st.scanned, 3, "three scanned"); eq(st.skipped, 1, "one skipped"); eq(st.hits, 4, "hit count")

  -- unpriced items are skipped without a search
  reset(); open()
  eq(SN.Start({ 555, 100 }), true, "start 555,100")
  ok = SN.Step(); eq(ok, true, "step skips 555"); eq(calls[1], "search:100", "search went to 100"); eq(SN.Status().skipped, 1, "one skipped")
  eq(SN.Start({ 555 }), true, "start only unpriced")
  ok, why = SN.Step(); eq(ok, false, "nothing to search"); eq(why, "done", "finished without search"); eq(#calls, 1, "no extra search")

  -- ignored items (FAL-294) leave the snipe list, the scan and the hits (the entry stays stored)
  reset(); open()
  SN.Add(100); SN.Add(200)
  local dbi = A.DB.Get()
  A.IgnoredItems.Set(dbi, 200, true, NOW)
  eq(#SN.List(), 1, "an ignored item is not in the listed snipe list"); eq(SN.List()[1].itemID, 100, "the other one stays")
  eq(#dbi.sniper, 2, "the entry stays stored")
  A.IgnoredItems.Set(dbi, 300, true, NOW)
  ok, why = SN.Add(300)
  eq(ok == false and why:find("/fal unignore", 1, true) ~= nil, true, "can't add an ignored item; says how to bring it back")
  eq(#dbi.sniper, 2, "the ignored addition didn't change the list")
  A.IgnoredItems.Set(dbi, 300, false)
  eq(SN.Start({ 200, 100 }), true, "start with an ignored item queued")
  ok = SN.Step(); eq(ok, true, "step"); eq(calls[1], "search:100", "the ignored item is not searched first")
  rows[100] = { { unitPrice = 600, quantity = 2, auctionID = 12 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  eq(#SN.Hits(), 1, "a hit on the other item")
  ok, why = SN.Step(); eq(ok, false, "nothing left to search"); eq(why, "done", "the ignored item was dropped from the queue"); eq(#calls, 1, "one search in all")
  A.IgnoredItems.Set(dbi, 100, true, NOW)
  eq(#SN.Hits(), 0, "ignoring an item hides its hits at once")
  eq(#SN.Shown({ { itemID = 100, estProfit = 500 }, { itemID = 300, estProfit = 500 } }), 1, "Shown drops the ignored item's hits")
  A.IgnoredItems.Set(dbi, 100, false)
  eq(#SN.Hits(), 1, "no longer ignored: the hit is back")
  -- ignored while queued: skipped without a search
  reset(); open()
  SN.Start({ 100, 200 })
  ok = SN.Step(); eq(calls[1], "search:100", "first search")
  A.IgnoredItems.Set(A.DB.Get(), 200, true, NOW)
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  ok, why = SN.Step(); eq(why, "done", "an item ignored mid-scan is skipped"); eq(#calls, 1, "and never searched"); eq(SN.Status().skipped, 1, "counted as skipped")

  -- default provider order: Market.FairPrice, then Auctionator price, then nil
  SN.SetValueProvider(nil)
  local oldH, oldMV = A.History, A.Market.FairPrice
  A.History = { Current = function(id) return id == 100 and 1234 or nil end }
  A.Market.FairPrice = nil
  SN.Add(100, { pct = 1 }); eq(SN.Threshold(100), 1234, "falls back to Auctionator price")
  A.Market.FairPrice = function() return 2000 end
  eq(SN.Threshold(100), 2000, "Market.FairPrice wins when present")
  A.Market.FairPrice = function() error("boom") end
  eq(SN.Threshold(100), nil, "provider error means skip")
  A.Market.FairPrice = nil; A.History = { Current = function() return nil end }
  eq(SN.Threshold(100), nil, "no value anywhere")
  A.History, A.Market.FairPrice = oldH, oldMV

  -- throttle
  reset(); open()
  SN.Start({ 100, 200 })
  throttledNow = true
  ok, why = SN.Step(); eq(ok, false, "throttled step"); eq(why, "throttled", "throttle reason"); eq(#calls, 0, "no search while throttled")
  throttledNow = false
  ok, why = SN.Step(); eq(ok, false, "flag holds until the ready event"); eq(why, "throttled", "flag reason")
  A.Events.Dispatch("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  ok = SN.Step(); eq(ok, true, "step after ready"); eq(#calls, 1, "search sent")

  -- a search that never answers: the next click after the timeout moves on
  NOW = NOW + 20
  ok = SN.Step(); eq(ok, true, "timeout moves to next item"); eq(calls[2], "search:200", "next item searched"); eq(SN.Status().failed, 1, "timeout counted")
  -- browse failure frees the slot
  A.Events.Dispatch("AUCTION_HOUSE_BROWSE_FAILURE")
  eq(SN.Status().awaiting, false, "browse failure clears the wait"); eq(SN.Status().failed, 2, "failure counted")

  -- a missing or failing search API fails soft
  reset(); open()
  local sq = C_AuctionHouse.SendSearchQuery
  C_AuctionHouse.SendSearchQuery = nil
  SN.Start({ 100 })
  ok, why = SN.Step(); eq(ok, false, "no search api"); eq(why, "search API unavailable", "reason api")
  C_AuctionHouse.SendSearchQuery = function() error("hw event needed") end
  ok = SN.Step(); eq(ok, false, "search error caught"); eq(SN.Status().failed, 1, "error counted")
  C_AuctionHouse.SendSearchQuery = sq

  -- AH closed resets everything
  reset(); open(); SN.Start({ 100 }); SN.Step()
  close()
  eq(SN.Status().running, false, "closed: not running"); eq(#SN.Hits(), 0, "closed: hits cleared")
  eq(SN.Pending(), nil, "closed: no pending")
  ok = SN.Step(); eq(ok, false, "closed: step refused")

  -- buy: item path
  reset(); open()
  local hit = { itemID = 200, unitPrice = 2000, qty = 1, auctionID = 22, buyout = 2000, threshold = 2500, commodity = false }
  ok = SN.Buy(hit, 1); eq(ok, true, "item buy starts with a re-check"); eq(calls[#calls], "search:200", "item buy re-searches first")
  rows[200] = { { buyoutAmount = 2000, quantity = 1, auctionID = 22 } }
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  eq(SN.Pending().status, "confirm", "item armed after re-check")
  ok = SN.Confirm(); eq(ok, true, "item confirm"); eq(calls[#calls], "bid:22:2000", "PlaceBid at the buyout")
  hit.unitPrice = 2600; hit.buyout = 2600
  ok, why = SN.Buy(hit, 1); eq(ok, false, "above threshold refused"); eq(why, "price is above the Buy at price", "reason threshold")
  eq((SN.Buy("junk", 1)), false, "garbage hit"); eq((SN.Buy(nil)), false, "nil hit"); eq((SN.Buy({ itemID = 1 })), false, "hit without threshold")
  eq((SN.Buy({ itemID = 200, unitPrice = 100, threshold = 500, auctionID = 3 })), false, "item hit without buyout")
  SN.Start({ 200 }); SN.Step()
  rows[200] = { { buyoutAmount = 2000, quantity = 1, auctionID = 22 } }
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  eq(#SN.Hits(), 1, "hit present"); A.Events.Dispatch("BID_PLACED", 22); eq(#SN.Hits(), 0, "bought hit removed")

  -- buy: commodity two-step
  reset(); open()
  local chit = { itemID = 100, unitPrice = 600, qty = 5, auctionID = 12, threshold = 700, commodity = true }
  ok = SN.Confirm(); eq(ok, false, "nothing to confirm")
  ok = SN.Buy(chit, 3); eq(ok, true, "commodity start"); eq(calls[#calls], "startc:100:3", "StartCommoditiesPurchase")
  eq(SN.Pending().status, "waiting", "waiting for price")
  ok = SN.Confirm(); eq(ok, false, "confirm before price"); eq(#calls, 1, "no confirm sent")
  ok = SN.Buy(chit, 1); eq(ok, false, "second purchase refused while pending")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 650, 1950)
  eq(SN.Pending().status, "confirm", "price ok: confirm"); eq(SN.Pending().totalPrice, 1950, "total quoted")
  ok = SN.Confirm(); eq(ok, true, "confirm"); eq(calls[#calls], "confirmc:100:3", "ConfirmCommoditiesPurchase")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED"); eq(SN.Pending(), nil, "cleared after success")
  -- price rose above the threshold: refused, never confirmed
  calls = {}
  SN.Buy(chit, 3)
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 720, 2160)
  eq(SN.Pending().status, "refused", "increase refused")
  eq(SN.Pending().offer, true, "the new price is offered")
  ok, why = SN.Confirm(); eq(ok, false, "confirm refused"); eq(why, "ask", "the player must press OK at the new price")
  for _, c in ipairs(calls) do eq(c:find("confirmc") == nil, true, "never confirmed") end
  eq(SN.CancelPurchase(), true, "cancel clears"); eq(SN.Pending(), nil, "nothing pending")
  eq(calls[#calls], "cancelc", "purchase cancelled")
  -- unit price fine but the average over the quantity is not
  SN.Buy(chit, 3); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 690, 2400)
  eq(SN.Pending().status, "refused", "total over threshold refused")
  SN.CancelPurchase()
  -- unavailable and failed
  SN.Buy(chit, 2); A.Events.Dispatch("COMMODITY_PRICE_UNAVAILABLE"); eq(SN.Pending(), nil, "unavailable clears")
  SN.Buy(chit, 2); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 1200); SN.Confirm()
  A.Events.Dispatch("COMMODITY_PURCHASE_FAILED"); eq(SN.Pending(), nil, "failed clears")
  -- qty is clamped to the listing
  SN.Buy(chit, 99); eq(calls[#calls], "startc:100:5", "qty clamped"); SN.CancelPurchase()
  -- a missing purchase API
  local sp = C_AuctionHouse.StartCommoditiesPurchase
  C_AuctionHouse.StartCommoditiesPurchase = nil
  ok = SN.Buy(chit, 1); eq(ok, false, "missing API handled"); eq(SN.Pending(), nil, "nothing pending")
  C_AuctionHouse.StartCommoditiesPurchase = sp
  -- the ledger is not written by the sniper
  eq(#AHLEDGER_DB.purchases, 0, "no purchase recorded by the sniper")

  -- seeds
  reset(); open()
  AHLEDGER_DB.settings.watchGroups = { { id = "ungrouped", name = "Ungrouped", items = { "100", "gr:200:5", "n:Some Name" } }, { id = "g2", name = "G2", items = { "p:9", "100", 300 } } }
  local wl = SN.FromWatchlist()
  eq(#wl, 3, "watchlist: items and gear kept, dupes/names/pets dropped"); eq(wl[1], 100, "wl 1"); eq(wl[2], 200, "wl 2"); eq(wl[3], 300, "wl 3")
  AHLEDGER_DB.settings.watchGroups = nil; eq(#SN.FromWatchlist(), 0, "no watchlist")
  AHLEDGER_DB.settings.watchGroups = "junk"; eq(#SN.FromWatchlist(), 0, "garbage watchlist")

  -- garbage into Start and the events
  reset(); open()
  eq((SN.Start(nil)), false, "start without list"); eq((SN.Start("junk")), false, "start junk")
  eq((SN.Start({ "a", {}, { itemID = "x" }, false, -3 })), false, "start garbage entries")
  eq((SN.Start({ { itemID = 100, mode = "max", max = "no", pct = 9 } })), true, "bad entry fields normalised")
  eq(SN.Status().total, 1, "one queued")
  ok = SN.Step(); eq(ok, true, "searches with the default pct")
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", nil)
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", nil)
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", nil, nil)
  eq(SN.Stop(), true, "stop"); eq(SN.Status().running, false, "stopped")
  C_AuctionHouse, Enum = nil, nil
  reset(); open(); SN.Start({ 100 }); ok, why = SN.Step(); eq(ok, false, "no C_AuctionHouse at all"); eq(why, "search API unavailable", "reason without api")
  close()
  GetMoney = savedMoney
end
dofile("tests/stats_more.lua")(A, eq, fresh, NOW)
dofile("tests/buyers_durations.lua")(A, eq, fresh, NOW)
dofile("tests/quiet_chat.lua")(A, eq, fresh, NOW)
dofile("tests/desk_v2.lua")(A, eq, fresh, NOW)
dofile("tests/hygiene.lua")(A, eq, fresh, NOW)
dofile("tests/relink.lua")(A, eq, fresh, NOW)
dofile("tests/sale_links.lua")(A, eq, fresh, NOW)
dofile("tests/mail_dedupe.lua")(A, eq, fresh, NOW)
dofile("tests/flips.lua")(A, eq, fresh, NOW)
dofile("tests/transfers.lua")(A, eq, fresh, NOW)
dofile("tests/candles_ah.lua")(A, eq, fresh, NOW)
dofile("tests/candle_rollup.lua")(A, eq, fresh, NOW)
dofile("tests/saved_data.lua")(A, eq, fresh, NOW)
dofile("tests/export.lua")(A, eq, fresh, NOW)
dofile("tests/auctionator_posts.lua")(A, eq, fresh, NOW)
dofile("tests/profiteer_import.lua")(A, eq, fresh, NOW)
dofile("tests/sniper_trust.lua")(A, eq, fresh, NOW)
dofile("tests/sell_advisor.lua")(A, eq, fresh, NOW)
dofile("tests/trend_smooth.lua")(A, eq, fresh, NOW)
dofile("tests/skillup.lua")(A, eq, fresh, NOW)
dofile("tests/kept.lua")(A, eq, fresh, NOW)
dofile("tests/bag_badges.lua")(A, eq, fresh, NOW)
dofile("tests/ignored_items.lua")(A, eq, fresh, NOW)
dofile("tests/shopping.lua")(A, eq, fresh, NOW)
dofile("tests/sell_guard.lua")(A, eq, fresh, NOW)
dofile("tests/mail_helper.lua")(A, eq, fresh, NOW)
dofile("tests/mail_expiry.lua")(A, eq, fresh, NOW)
dofile("tests/unattributed.lua")(A, eq, fresh, NOW)
dofile("tests/restricted_gold.lua")(A, eq, fresh, NOW)
dofile("tests/big_spends.lua")(A, eq, fresh, NOW)
dofile("tests/away_report.lua")(A, eq, fresh, NOW)
dofile("tests/robustness.lua")(A, eq, fresh, NOW)
dofile("tests/ah_tag.lua")(A, eq, fresh, NOW)
dofile("tests/ruleset.lua")(A, eq, fresh, NOW)
dofile("tests/capture.lua")(A, eq, fresh, NOW)
dofile("tests/blackwater.lua")(A, eq, fresh, NOW)
dofile("tests/perf.lua")(A, eq, fresh, NOW)
dofile("tests/phases.lua")(A, eq, fresh, NOW)
dofile("tests/world_events.lua")(A, eq, fresh, NOW)
dofile("tests/other_labels.lua")(A, eq, fresh, NOW)
dofile("tests/vendor_items.lua")(A, eq, fresh, NOW)
dofile("tests/activity_fold.lua")(A, eq, fresh, NOW)
dofile("tests/capture_more.lua")(A, eq, fresh, NOW)
dofile("tests/activity_extra.lua")(A, eq, fresh, NOW)
dofile("tests/mail_openers.lua")(A, eq, fresh, NOW)
dofile("tests/mail_summary.lua")(A, eq, fresh, NOW)
dofile("tests/alerts.lua")(A, eq, fresh, NOW)
dofile("tests/panel_hints.lua")(A, eq, fresh, NOW)
dofile("tests/undercut_scan.lua")(A, eq, fresh, NOW)
dofile("tests/tooltip_verdict.lua")(A, eq, fresh, NOW)
dofile("tests/sell_chance_one.lua")(A, eq, fresh, NOW)
dofile("tests/scan_diff.lua")(A, eq, fresh, NOW)
dofile("tests/sell_chance_no_data.lua")(A, eq, fresh, NOW)
dofile("tests/destroy_yields.lua")(A, eq, fresh, NOW)
dofile("tests/helpers.lua")(A, eq, fresh, NOW)
dofile("tests/sale_time.lua")(A, eq, fresh, NOW)
dofile("tests/sniper_extra.lua")(A, eq, fresh, NOW)
dofile("tests/sniper_safety.lua")(A, eq, fresh, NOW)
dofile("tests/mass_buy.lua")(A, eq, fresh, NOW)
dofile("tests/buy_days_warn.lua")(A, eq, fresh, NOW)
dofile("tests/sniper_picks.lua")(A, eq, fresh, NOW)
dofile("tests/sniper_detail.lua")(A, eq, fresh, NOW)
dofile("tests/plan_detail.lua")(A, eq, fresh, NOW)
dofile("tests/deal_chime.lua")(A, eq, fresh, NOW)
dofile("tests/window_fade.lua")(A, eq, fresh, NOW)
dofile("tests/bag_slots.lua")(A, eq, fresh, NOW)
dofile("tests/tooltip_disenchant.lua")(A, eq, fresh, NOW)
dofile("tests/tooltip_lines.lua")(A, eq, fresh, NOW)
dofile("tests/tooltip_parts.lua")(A, eq, fresh, NOW)
dofile("tests/tooltip_settings.lua")(A, eq, fresh, NOW)
dofile("tests/tooltip_editor.lua")(A, eq, fresh, NOW)
dofile("tests/tooltip_owned.lua")(A, eq, fresh, NOW)
dofile("tests/tooltip_mobs.lua")(A, eq, fresh, NOW)
dofile("tests/nameplates.lua")(A, eq, fresh, NOW)
dofile("tests/cost_rate.lua")(A, eq, fresh, NOW)
dofile("tests/craft_loop.lua")(A, eq, fresh, NOW)
dofile("tests/results.lua")(A, eq, fresh, NOW)
dofile("tests/flip_outcomes.lua")(A, eq, fresh, NOW)
dofile("tests/ledger_edge_cases.lua")(A, eq, fresh, NOW)
dofile("tests/price_curve.lua")(A, eq, fresh, NOW)
dofile("tests/capital.lua")(A, eq, fresh, NOW)
dofile("tests/plan.lua")(A, eq, fresh, NOW)
dofile("tests/deal_math.lua")(A, eq, fresh, NOW)
dofile("tests/tools_card.lua")(A, eq, fresh, NOW)
dofile("tests/de_deals.lua")(A, eq, fresh, NOW)
dofile("tests/vendor_deals.lua")(A, eq, fresh, NOW)
dofile("tests/convert_deals.lua")(A, eq, fresh, NOW)
dofile("tests/list_names.lua")(A, eq, fresh, NOW)
dofile("tests/level_up.lua")(A, eq, fresh, NOW)
dofile("tests/suffix_price.lua")(A, eq, fresh, NOW)
dofile("tests/suffix_stats.lua")(A, eq, fresh, NOW)
dofile("tests/suffix_stats_market.lua")(A, eq, fresh, NOW)
dofile("tests/suffix_stats_rows.lua")(A, eq, fresh, NOW)
dofile("tests/storage.lua")(A, eq, fresh, NOW)
dofile("tests/held_prices.lua")(A, eq, fresh, NOW)
dofile("tests/modes.lua")(A, eq, fresh, NOW)
dofile("tests/watch_groups.lua")(A, eq, fresh, NOW)
dofile("tests/price_check.lua")(A, eq, fresh, NOW)
dofile("tests/cooldowns.lua")(A, eq, fresh, NOW)
dofile("tests/modules.lua")(A, eq, fresh, NOW)
dofile("tests/profiles.lua")(A, eq, fresh, NOW)
dofile("tests/setup.lua")(A, eq, fresh, NOW)
dofile("tests/bug_report.lua")(A, eq, fresh, NOW)
dofile("tests/keyboard.lua")(A, eq, fresh, NOW)
dofile("tests/item_box.lua")(A, eq, fresh, NOW)
dofile("tests/item_pick.lua")(A, eq, fresh, NOW)
dofile("tests/settings_keys.lua")(A, eq, fresh, NOW)
dofile("tests/game_libs.lua")(A, eq, fresh, NOW)
dofile("tests/numbers.lua")(A, eq, fresh, NOW)
dofile("tests/integration_rule.lua")(A, eq, fresh, NOW)
dofile("tests/recipe_sources.lua")(A, eq, fresh, NOW)
dofile("tests/drop_sources.lua")(A, eq, fresh, NOW)
dofile("tests/help.lua")(A, eq, fresh, NOW)
dofile("tests/crates.lua")(A, eq, fresh, NOW)
dofile("tests/de_helper.lua")(A, eq, fresh, NOW)
dofile("tests/services.lua")(A, eq, fresh, NOW)
dofile("tests/journalator_pairing.lua")(A, eq, fresh, NOW)
dofile("tests/farming.lua")(A, eq, fresh, NOW)
dofile("tests/place_points.lua")(A, eq, fresh, NOW)
dofile("tests/rename.lua")(A, eq, fresh, NOW)
dofile("tests/char_keys.lua")(A, eq, fresh, NOW)
dofile("tests/surname_realm_key.lua")(A, eq, fresh, NOW)
dofile("tests/hardcore.lua")(A, eq, fresh, NOW)

do -- Bindings.xml: loaded by the client from the addon folder, calls a global we define
  local x = io.open("ForeverAuctionatorLedger/Bindings.xml"):read("*a")
  eq(x:find('<Binding name="FAL_TOGGLE" header="FAL" category="ADDONS">FAL_ToggleWindow()</Binding>', 1, true) ~= nil, true, "bindings.xml declares the toggle")
  eq(x:find('<Binding name="CLICK FALDEButton:LeftButton" category="ADDONS"></Binding>', 1, true) ~= nil, true,
    "bindings.xml has Disenchant next click the helper's secure button (no Lua body: a body cannot press it)")
  local win = io.open("ForeverAuctionatorLedger/Source/UI/Window.lua"):read("*a")
  eq(win:find("\nfunction FAL_ToggleWindow()", 1, true) ~= nil, true, "toggle global is defined")
  local toc = io.open("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc"):read("*a")
  eq(toc:find("Bindings.xml", 1, true), nil, "bindings.xml is not listed in the toc")
  -- FAL-490: one binding per helper window, named after its key, toggling it through a global Helpers.lua defines
  local helpers = io.open("ForeverAuctionatorLedger/Source/UI/Helpers.lua"):read("*a")
  eq(helpers:find("\nfunction FAL_ToggleHelper(key)", 1, true) ~= nil, true, "helper toggle global is defined")
  local n = 0
  for name, key in x:gmatch('<Binding name="FAL_HELPER_(%u+)" category="ADDONS">FAL_ToggleHelper%("(%l+)"%)</Binding>') do
    n = n + 1
    eq(name, key:upper(), "helper binding " .. name .. " toggles its own helper")
  end
  eq(n >= 1 and x:find('FAL_ToggleHelper("disenchanting")', 1, true) ~= nil, true, "bindings.xml toggles the Disenchanting window")
end

do -- .toc order: a file that captures A.X at load must load after the file defining A.X
  local defined, ok = {}, true
  for line in io.lines("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc") do
    local path = line:match("^(Source/.-%.lua)%s*$")
    if path then
      local src = io.open("ForeverAuctionatorLedger/" .. path):read("*a")
      for mod in src:gmatch("\nlocal %w+ = A%.(%u%w*)%s*\n") do
        if not defined[mod] and mod ~= "UI" then ok = false; print("  load order: " .. path .. " uses A." .. mod .. " before it is defined") end
      end
      for mod in src:gmatch("\nA%.(%u%w*) = ") do defined[mod] = true end
      for mod in src:gmatch("\nlocal %w+ = {}\nA%.(%u%w*) = ") do defined[mod] = true end
    end
  end
  eq(true, ok, "toc load order satisfies module captures")
end

do -- other activity: quests, loot, mail, trades (Ledger/Other.lua, Recorder/OtherGold.lua)
  GOLD_AMOUNT, SILVER_AMOUNT, COPPER_AMOUNT = "%d Gold", "%d Silver", "%d Copper"
  YOU_LOOT_MONEY, LOOT_MONEY_SPLIT = "You loot %s", "Your share of the loot is %s."
  ERR_TRADE_COMPLETE = "Trade complete."
  local O, OG = A.Other, A.OtherGold
  eq(O.ParseMoney("1 Gold, 20 Silver, 5 Copper"), 12005, "other money g s c")
  eq(O.ParseMoney("3 Silver"), 300, "other money silver only")
  eq(O.ParseMoney("12 Copper"), 12, "other money copper only")
  eq(O.ParseMoney("1,234 Gold 2 Copper"), 12340002, "other money thousands")
  eq(O.ParseMoney("an item"), nil, "other money none")
  local amt, split = O.ParseLoot("You loot 2 Silver, 15 Copper")
  eq(amt, 215, "loot solo amount"); eq(split, false, "loot solo not split")
  amt, split = O.ParseLoot("Your share of the loot is 1 Gold, 3 Silver.")
  eq(amt, 10300, "loot split amount"); eq(split, true, "loot split flag")
  eq(O.ParseLoot("Bob loots 3 Copper."), nil, "loot other player ignored")

  -- recorder: loot dedupe between the chat line and the loot slot fallback
  fresh()
  A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 2 Silver, 15 Copper")
  A.Events.Dispatch("CHAT_MSG_MONEY", "Your share of the loot is 40 Copper.")
  eq(#AHLEDGER_DB.other, 2, "two loot records")
  eq(AHLEDGER_DB.other[1].kind, "loot", "loot kind"); eq(AHLEDGER_DB.other[1].amount, 215, "loot recorded")
  eq(AHLEDGER_DB.other[2].source, "group share", "split source")
  local lt = O.NewLootTracker()
  eq(lt:Chat(215, false, "Wolf", 100) ~= nil, true, "tracker chat records")
  lt:Slot(215, "Wolf", 100.2)
  eq(#lt:Flush(105), 0, "slot after chat of same amount is not recorded twice")
  lt:Slot(77, "Wolf", 200)
  eq(#lt:Flush(200.1), 0, "slot waits for the chat line")
  local fl = lt:Flush(202)
  eq(#fl, 1, "slot without chat line is the fallback"); eq(fl[1].amount, 77, "fallback amount")
  lt:Slot(50, "Wolf", 300)
  eq(lt:Chat(50, false, "Wolf", 300.5) ~= nil, true, "chat after slot records")
  eq(#lt:Flush(310), 0, "slot dropped when chat arrived after it")
  -- in a group the slot shows the corpse's whole coin and the line the player's share: only the share books (FAL-379)
  lt:Slot(600, "Wolf", 400)
  eq(lt:Chat(120, true, "Wolf", 400.3).amount, 120, "group share recorded")
  eq(#lt:Flush(410), 0, "the slot's whole coin is not booked beside the share")
  eq(lt:Chat(150, true, "Wolf", 500).source, "group share", "share line before its slot")
  lt:Slot(750, "Wolf", 500.2)
  eq(#lt:Flush(510), 0, "a slot after the share line is not booked either")
  lt:Slot(90, "Wolf", 600); lt:Slot(91, "Boar", 600.1)
  lt:Chat(30, true, "Wolf", 600.2)
  fl = lt:Flush(610)
  eq(#fl, 1, "one share line confirms one slot"); eq(fl[1].amount, 91, "the other slot is the fallback")

  -- quests: TURNED_IN, fallback attribution window, dedupe both orders
  local qt = O.NewQuestTracker()
  local r = qt:TurnedIn("Wanted: Hogger", 5000, 100)
  eq(r.amount, 5000, "quest turned in"); eq(r.source, "Wanted: Hogger", "quest title")
  eq(qt:TurnedIn("x", 0, 101), nil, "quest without money")
  qt:Complete("A Fine Mess", 1234, 200)
  eq(qt:Money(999, 201), nil, "gain differs from the reward")
  r = qt:Money(1234, 203)
  eq(r and r.source, "A Fine Mess", "quest fallback attribution")
  eq(qt:Money(1234, 204), nil, "fallback attributes once")
  eq(qt:TurnedIn("A Fine Mess", 1234, 204), nil, "turn-in after fallback is a duplicate")
  qt:Complete("Late", 500, 300)
  eq(qt:Money(500, 300 + O.WINDOW + 1), nil, "fallback outside the window")
  qt:Complete("Both", 700, 400)
  eq(qt:TurnedIn(nil, 700, 400).source, "Both", "turn-in uses the remembered title")
  eq(qt:Money(700, 401), nil, "money after turn-in is a duplicate")
  fresh()
  A.Events.Dispatch("QUEST_TURNED_IN", 12, 100, 4500)
  eq(AHLEDGER_DB.other[1].kind, "quest", "recorder quest"); eq(AHLEDGER_DB.other[1].amount, 4500, "recorder quest amount")

  -- mail: money, COD, AH mail skipped, sending, dedupe
  local m = { sender = "Tharok", subject = "Herbs", money = 50000, cod = 0 }
  local recs = O.MailTake(m, "money")
  eq(#recs, 1, "mail money one record"); eq(recs[1].amount, 50000, "mail money amount"); eq(recs[1].source, "Tharok: Herbs", "mail source")
  eq(#O.MailTake(m, "item"), 0, "no cod no record")
  recs = O.MailTake({ sender = "Bob", subject = "Bolts", money = 0, cod = 900 }, "item")
  eq(recs[1].amount, -900, "cod paid is outgoing")
  eq(#O.MailTake({ sender = "Auction House", subject = "Auction successful: Silk Cloth (17)", money = 5000, cod = 0 }, "all"), 0, "AH mail skipped by subject")
  eq(#O.MailTake({ sender = "Auction House", subject = "weird", money = 5000, cod = 0, invoiceType = "seller" }, "money"), 0, "AH mail skipped by invoice")
  eq(#O.MailTake({ sender = "Auction House", subject = "Outbid on Silk Cloth", money = 5000, cod = 0 }, "money"), 0,
    "an outbid refund is the player's bid coming back, not mail income")
  recs = O.MailTake({ sender = "Griefer", subject = "Auction successful: Silk Cloth (17)", money = 5000, cod = 0, canReply = true }, "money")
  eq(#recs, 1, "a player's gold under an AH subject is mail income")
  eq(#O.MailTake({ sender = "Griefer", subject = "Auction expired: Silk Cloth", money = 5000, cod = 0, canReply = 1 }, "money"), 1,
    "any true canReply (1 too) marks a player's mail")
  eq(A.Mail.AHSubject("Auction expired: Silk Cloth", 1), nil, "Mail.AHSubject: canReply 1 is a player's mail")
  eq(A.Mail.AHSubject("Auction expired: Silk Cloth", false), "expired", "Mail.AHSubject: the AH's own mail parses")
  recs = O.MailSend("Bob", "Gold", 20000, 0, 30)
  eq(#recs, 2, "send gold and postage"); eq(recs[1].amount, -20000, "send gold out"); eq(recs[2].amount, -30, "postage out")
  eq(#O.MailSend("Bob", "Axe", 5000, 7000, 30), 1, "cod send has no gold, only postage")
  fresh()
  inbox = { { subject = "Herbs", money = 50000, daysLeft = 20, wasRead = false } }
  function GetInboxHeaderInfo(i) local x = inbox[i]; return nil, nil, "Tharok", x.subject, x.money, x.cod or 0, x.daysLeft, false, x.wasRead end
  function GetInboxInvoiceInfo() end
  local hooks = {}
  function hooksecurefunc(owner, name, fn) hooks[name] = fn end
  local noop = function() end
  TakeInboxMoney, TakeInboxItem, AutoLootMailItem, SendMail = noop, noop, noop, noop
  OG.InstallHooks()
  eq(#OG.hooked, 4, "four mail hooks installed")
  hooks.TakeInboxMoney(1); hooks.TakeInboxMoney(1)
  eq(#AHLEDGER_DB.other, 1, "taking twice records once")
  inbox[1] = { subject = "Auction successful: Silk Cloth (17)", money = 5000, daysLeft = 20 }
  hooks.TakeInboxMoney(1)
  eq(#AHLEDGER_DB.other, 1, "AH mail not recorded by the other recorder")
  inbox[1] = { subject = "Outbid on Silk Cloth", money = 7000, daysLeft = 20 }
  hooks.TakeInboxMoney(1)
  eq(#AHLEDGER_DB.other, 1, "an outbid refund taken from the mailbox is not mail income")
  inbox[1] = { subject = "Pay up", money = 0, cod = 400, daysLeft = 20 }
  hooks.TakeInboxItem(1); hooks.AutoLootMailItem(1)
  eq(#AHLEDGER_DB.other, 2, "cod recorded once across openers"); eq(AHLEDGER_DB.other[2].amount, -400, "cod amount")
  function GetSendMailMoney() return 1000 end
  function GetSendMailCOD() return 0 end
  function GetSendMailPrice() return 30 end
  hooks.SendMail("Bob", "gold"); hooks.SendMail("Bob", "gold")
  eq(#AHLEDGER_DB.other, 4, "send records gold and postage once")
  A.Events.Dispatch("MAIL_FAILED")
  eq(#AHLEDGER_DB.other, 2, "failed send retracts its records")
  -- FAL-329: a take the server has to refuse books nothing, and the retry that gets through books once
  local rawMoney, cap = GetMoney, A.MailHelper.GoldCap()
  GetMoney = function() return cap - 100 end
  inbox[1] = { subject = "Tip", money = 200, daysLeft = 19 }
  hooks.TakeInboxMoney(1); hooks.AutoLootMailItem(1)
  eq(#AHLEDGER_DB.other, 2, "gold cap: a take past the cap books nothing")
  GetMoney = function() return cap - 300 end
  hooks.TakeInboxMoney(1); hooks.TakeInboxMoney(1)
  eq(#AHLEDGER_DB.other, 3, "gold cap: the retry with room books once"); eq(AHLEDGER_DB.other[3].amount, 200, "gold cap: its gold")
  GetMoney = function() return cap - 200 end
  inbox[1] = { subject = "Tip again", money = 200, daysLeft = 18 }
  hooks.TakeInboxMoney(1)
  eq(#AHLEDGER_DB.other, 4, "gold cap: gold that fills the wallet to the cap exactly books")
  GetMoney = function() return 300 end
  inbox[1] = { subject = "Dues", money = 0, cod = 400, daysLeft = 17 }
  hooks.TakeInboxItem(1)
  eq(#AHLEDGER_DB.other, 4, "a C.O.D. above the money on hand books nothing")
  GetMoney = function() return 400 end
  hooks.TakeInboxItem(1)
  eq(#AHLEDGER_DB.other, 5, "the C.O.D. books once it can be paid"); eq(AHLEDGER_DB.other[5].amount, -400, "C.O.D. amount")
  GetMoney = rawMoney
  GetSendMailMoney, GetSendMailCOD, GetSendMailPrice, GetInboxHeaderInfo, GetInboxInvoiceInfo, hooksecurefunc = nil, nil, nil, nil, nil, nil
  TakeInboxMoney, TakeInboxItem, AutoLootMailItem, SendMail = nil, nil, nil, nil

  -- trades: both close/complete orders, cancel, no double
  local tt = O.NewTradeTracker()
  tt:Show("Bob"); tt:Money(0, 25000); tt:Items(0, 1); tt:Money(10000, 25000); tt:Items(2, 1)
  eq(tt:Closed(100), nil, "close alone records nothing")
  local tr = tt:Complete(101)
  eq(#tr, 2, "complete after close"); eq(tr[1].amount, 25000, "trade received"); eq(tr[2].amount, -10000, "trade given")
  eq(tr[1].source, "Bob", "trade partner"); eq(tr[2].itemCount, 2, "trade items given")
  tt:Show("Amy"); tt:Money(500, 0)
  tr = tt:Complete(200)
  eq(#tr, 1, "complete before close"); eq(tr[1].amount, -500, "given only")
  eq(tt:Closed(200.5), nil, "close after complete is not recorded again")
  tt:Show("Cat"); tt:Money(9000, 9000); tt:Closed(300)
  eq(tt:Complete(300 + O.WINDOW + 5), nil, "cancelled trade, late complete ignored")
  tt:Show("Dan"); tt:Money(0, 0); tt:Closed(400)
  eq(tt:Complete(401), nil, "item-only trade has no gold")
  fresh()
  A.Events.Dispatch("TRADE_SHOW")
  eq(OG.trade.active ~= nil, true, "trade opened")
  OG.trade:Money(0, 7000)
  A.Events.Dispatch("TRADE_CLOSED")
  A.Events.Dispatch("UI_INFO_MESSAGE", 1, "Trade complete.")
  A.Events.Dispatch("UI_INFO_MESSAGE", 1, "Trade complete.")
  eq(#AHLEDGER_DB.other, 1, "trade recorded once"); eq(AHLEDGER_DB.other[1].amount, 7000, "trade amount")

  -- vendors: sells, buys, buybacks, repairs, unattributed gold, window handling
  local vt = O.NewVendorTracker()
  eq(vt:Money(100, 1), nil, "money outside a merchant window is not vendor gold")
  vt:Open(10)
  vt:Declare("sell", "Linen Cloth \195\151 5", 25, 10)
  local vr = vt:Money(25, 10.2)
  eq(vr and vr[1].kind, "vendor", "sell kind"); eq(vr[1].amount, 25, "sell amount"); eq(vr[1].source, "Linen Cloth \195\151 5", "sell source")
  vt:Declare("buy", "Thread", 10, 11); vt:Declare("buyback", "Buyback: Sword", 90, 11)
  vr = vt:Money(-90, 11.1)
  eq(vr[1].source, "Buyback: Sword", "exact expected amount picks its action"); eq(vr[1].amount, -90, "buyback out")
  vr = vt:Money(-12, 11.2)
  eq(vr[1].source, "Thread", "actual change recorded when it differs from the expectation"); eq(vr[1].amount, -12, "actual amount")
  vt:Declare("repair", "Repair", nil, 12)
  vr = vt:Money(-300, 12.5)
  eq(vr[1].source, "Repair", "repair without a known cost"); eq(vr[1].kind, "repair", "repairs are their own kind")
  vt:Declare("sell", nil, nil, 13); vt:Declare("sell", "Fang", nil, 13)
  eq(vt:Money(7, 13.1)[1].source, "Vendor", "unknown names fall back to Vendor; oldest pending first")
  eq(vt:Money(9, 13.2)[1].source, "Fang", "second sell takes the next change")
  eq(vt:Money(40, 14)[1].source, "Vendor", "unexplained gold in the window is a generic Vendor line")
  vt:Declare("buy", "Late", 5, 20)
  eq(vt:Money(-5, 20 + O.PENDING + 1)[1].source, "Vendor", "expired action leaves a generic line")
  vt:Declare("sell", "Gain", 10, 30)
  eq(vt:Money(-10, 30.1)[1].source, "Vendor", "a drop never matches a sell")
  vt:Close(40)
  eq(vt:Money(-3, 41)[1].source, "Vendor", "money right after close still counts")
  eq(vt:Money(-3, 40 + O.MERCHANT_GRACE + 1), nil, "money long after close is ignored")
  vt:Declare("sell", "X", 1, 50)
  eq(#vt.pending, 0, "no declarations with the window closed")
  eq(O.ItemSource("Iron", 1), "Iron", "single item source"); eq(O.ItemSource("Iron", 3), "Iron \195\151 3", "stack source"); eq(O.ItemSource(nil, 3), nil, "no name")

  local tx = O.NewCostTracker("taxi", "Flight")
  tx:Declare("Orgrimmar, Durotar", 4000, 100)
  eq(tx:Money(-3000, 100.5), nil, "drop of another size is not the flight")
  local tr2 = tx:Money(-4000, 101)
  eq(tr2[1].kind, "taxi", "taxi kind"); eq(tr2[1].amount, -4000, "taxi out"); eq(tr2[1].source, "Orgrimmar, Durotar", "taxi destination")
  eq(tx:Money(-4000, 102), nil, "a flight confirms once")
  tx:Declare(nil, 0, 110); eq(#tx.pending, 0, "free flight not declared")
  tx:Declare(nil, 500, 120); eq(tx:Money(-500, 120 + O.PENDING + 1), nil, "unconfirmed flight expires")
  tx:Declare(nil, 500, 130); eq(tx:Money(-500, 131)[1].source, "Flight", "nameless flight falls back")

  -- recorder: hooks plus PLAYER_MONEY
  fresh()
  local money, T = 100000, 500
  function GetTime() return T end
  function GetMoney() return money end
  local rh = {}
  function hooksecurefunc(owner, name, fn) rh[name] = fn end
  local bag = { link = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r", count = 5 }
  function GetContainerItemInfo() return nil, bag.count, false, 1, false, false, bag.link end
  function GetItemInfo() return "Linen Cloth", nil, nil, nil, nil, nil, nil, nil, nil, nil, 5 end
  local merchantItem = 2320
  function GetMerchantItemInfo(i) return "Thread", nil, 100, 5, -1 end
  function GetMerchantItemID(i) return merchantItem end
  function GetItemInfoInstant(item) if item == 5656 then return 5656, "Miscellaneous", "Mount", "", 1, 15, 5 end return item, "Trade Goods", "Cloth", "", 1, 7, 5 end
  function GetBuybackItemInfo() return "Sword", nil, 900, 1 end
  function GetBuybackItemLink() return "|cffffffff|Hitem:2133::::::::|h[Sword]|h|r" end
  local rcost = 700
  function GetRepairAllCost() return rcost, true end
  function InRepairMode() return false end
  function TaxiNodeCost() return 600 end
  function TaxiNodeName() return "Thorium Point, Searing Gorge" end
  function GetTrainerServiceCost() return 100 end
  function GetTrainerServiceInfo() return "Apprentice Cooking" end
  local nop = function() end
  UseContainerItem, PickupInventoryItem, BuyMerchantItem, BuybackItem, RepairAllItems = nop, nop, nop, nop, nop
  TakeTaxiNode, BuyTrainerService = nop, nop
  OG.InstallHooks()
  local function pm(delta) money = money + delta; A.Events.Dispatch("PLAYER_MONEY") end
  A.Events.Dispatch("PLAYER_LOGIN")
  local function last() return AHLEDGER_DB.other[#AHLEDGER_DB.other] end
  rh.UseContainerItem(0, 1); pm(25)
  eq(#AHLEDGER_DB.other, 0, "no vendor record without a merchant window")
  A.Events.Dispatch("MERCHANT_SHOW"); T = 501
  rh.UseContainerItem(0, 1); rh.UseContainerItem(0, 1); pm(25)
  eq(#AHLEDGER_DB.other, 1, "sell records once even when hooked twice")
  eq(last().kind, "vendor", "sell kind"); eq(last().amount, 25, "sell amount"); eq(last().source, "Linen Cloth \195\151 5", "sell source")
  eq(last().itemID, 2589, "sell keeps the item id from the bag link"); eq(last().itemCount, 5, "sell keeps the stack count")
  T = 502; rh.BuyMerchantItem(3, 5); pm(-100)
  eq(last().amount, -100, "buy amount"); eq(last().source, "Thread \195\151 5", "buy source")
  eq(last().itemID, 2320, "buy keeps the merchant item id"); eq(last().itemCount, 5, "buy keeps the quantity")
  T = 503; rh.BuyMerchantItem(3, 1); pm(-20)
  eq(last().amount, -20, "partial stack buy"); eq(last().source, "Thread", "single buy source")
  eq(last().itemID, 2320, "a single buy keeps the item id"); eq(last().itemCount, 1, "a single buy is a count of 1")
  T = 504; rh.BuybackItem(1); pm(-900)
  eq(last().amount, -900, "buyback amount"); eq(last().source, "Buyback: Sword", "buyback source")
  eq(last().itemID, 2133, "buyback keeps the item id from the buyback link"); eq(last().itemCount, 1, "buyback keeps its count")
  merchantItem = 5656; T = 504.5; rh.BuyMerchantItem(3, 1); pm(-100)
  eq(last().kind, "other", "a mount is an other line"); eq(last().source, "Mount: Thread", "mount source")
  eq(last().itemID, 5656, "a mount keeps its item id"); eq(last().itemCount, 1, "a mount is a count of 1")
  merchantItem = 2320
  T = 505; rh.RepairAllItems(false); rcost = 0; pm(-700)
  eq(last().amount, -700, "repair amount"); eq(last().source, "Repair", "repair source"); eq(last().kind, "repair", "repair kind")
  T = 506; rh.RepairAllItems(true); pm(0)
  T = 507; pm(-33)
  eq(last().amount, -33, "unattributed money in the window"); eq(last().source, "Vendor", "generic vendor line")
  T = 508; InRepairMode = function() return true end
  rh.UseContainerItem(0, 2); pm(-50)
  eq(last().source, "Repair", "per-item repair"); InRepairMode = function() return false end
  local nVendor = #AHLEDGER_DB.other
  A.Events.Dispatch("MERCHANT_CLOSED"); T = 520
  pm(-9)
  eq(#AHLEDGER_DB.other, nVendor, "money after the window closes is not vendor gold")
  T = 530; rh.TakeTaxiNode(7); pm(-600)
  eq(last().kind, "taxi", "taxi recorded"); eq(last().amount, -600, "taxi amount"); eq(last().source, "Thorium Point, Searing Gorge", "taxi source")
  T = 540; rh.TakeTaxiNode(7); T = 560; pm(-600)
  eq(last().kind, "taxi", "late drop is not matched again"); eq(#AHLEDGER_DB.other, nVendor + 1, "unconfirmed flight records nothing")
  T = 570; rh.BuyTrainerService(2); pm(-100)
  eq(last().kind, "trainer", "trainer recorded"); eq(last().amount, -100, "trainer amount"); eq(last().source, "Apprentice Cooking", "trainer source")
  T = 580; rh.BuyTrainerService(2); pm(-250)
  eq(last().kind, "trainer", "unmatched drop is not the training"); eq(#AHLEDGER_DB.other, nVendor + 2, "no extra record for an unrelated drop")
  GetTime, GetMoney, hooksecurefunc = nil, nil, nil
  GetContainerItemInfo, GetItemInfo, GetMerchantItemInfo, GetBuybackItemInfo, GetRepairAllCost, InRepairMode = nil, nil, nil, nil, nil, nil
  GetMerchantItemID, GetItemInfoInstant, GetBuybackItemLink = nil, nil, nil
  TaxiNodeCost, TaxiNodeName, GetTrainerServiceCost, GetTrainerServiceInfo = nil, nil, nil, nil
  UseContainerItem, PickupInventoryItem, BuyMerchantItem, BuybackItem, RepairAllItems, TakeTaxiNode, BuyTrainerService = nil, nil, nil, nil, nil, nil, nil
  A.Events.Dispatch("MERCHANT_CLOSED")

  -- queries, totals, csv, archive, erase
  fresh()
  local db = AHLEDGER_DB
  local function rec(kind, amount, ago, char, source)
    OG.Add({ kind = kind, amount = amount, t = NOW - ago, char = char or "Hero-Realm", source = source or "s" })
  end
  rec("quest", 1000, 100); rec("loot", 50, 200); rec("mail", -30, 300, "Alt-Realm"); rec("trade", 400, 40 * 86400)
  local rows = O.Rows(db, "30d", nil, NOW)
  eq(#rows, 3, "other rows respect the range"); eq(rows[1].kind, "quest", "newest first")
  eq(#O.Rows(db, "all", nil, NOW), 4, "other rows all time")
  eq(#O.Rows(db, "30d", "Alt-Realm", NOW), 1, "other rows respect the character")
  eq(#O.Rows(db, "30d", nil, NOW, { loot = true }), 1, "other rows respect type chips")
  local tot = O.Totals(rows)
  eq(tot.inn, 1050, "totals in"); eq(tot.out, 30, "totals out"); eq(tot.net, 1020, "totals net")
  local csv = O.CSV(rows)
  eq(csv:find("Time,Type,Source,Amount,Character", 1, true) == 1, true, "csv header")
  eq(csv:find("Questing", 1, true) ~= nil, true, "csv type label")
  local moved = A.Archive.Run(db, 1, NOW)
  eq(moved.other, 1, "archive moves old other records"); eq(#db.other, 3, "live other kept")
  eq(#O.Rows(db, "all", nil, NOW), 4, "archived other still listed")
  eq(A.Archive.Counts(db).other, 1, "archive counts other")
  eq(A.Archive.Restore(db).other, 1, "restore other"); eq(#db.other, 4, "restored")
  A.DB.EraseRecords()
  eq(#AHLEDGER_DB.other, 0, "erase clears other records")
  local ms = { activityView = "junk" }; A.DB.MigrateSettings(ms); eq(ms.activityView, nil, "bad activityView reset")
  ms = { activityView = "other" }; A.DB.MigrateSettings(ms); eq(ms.activityView, "other", "activityView other kept")
  ms = { bagsChar = "X-Y" }; A.DB.MigrateSettings(ms); eq(ms.bagsChar, nil, "a saved bagsChar is cleared")
  A.DB.MigrateSettings(ms); eq(ms.bagsChar, nil, "clearing bagsChar again leaves it cleared")
end

do -- gold flow by source (AHL-41)
  local O, OG = A.Other, A.OtherGold
  fresh()
  local db = AHLEDGER_DB
  local GF = A.StatsMore.GoldFlow
  local e0 = GF(db, "all", nil, NOW)
  eq(#e0.rows, 1 + #O.KINDS, "goldflow empty keeps one row per source"); eq(e0.total.inn, 0, "goldflow empty total in")
  eq(e0.rows[1].key, "ah", "goldflow AH first"); eq(e0.rows[2].key, O.KINDS[1].key, "goldflow kinds in KINDS order")
  db.sales[#db.sales + 1] = { id = 1, t = NOW - 100, qty = 1, gross = 1000, cut = 50, depositBack = 20, itemName = "X", char = "Hero-Realm" }
  db.purchases[#db.purchases + 1] = { id = 2, t = NOW - 100, qty = 1, price = 300, itemName = "Y", char = "Hero-Realm" }
  db.sales[#db.sales + 1] = { id = 3, t = NOW - 100, qty = 1, gross = 500, cut = 0, itemName = "Z", char = "Alt-Realm" }
  local function rec(kind, amount, ago, char) OG.Add({ kind = kind, amount = amount, t = NOW - ago, char = char or "Hero-Realm", source = "s" }) end
  rec("quest", 1000, 100); rec("quest", 200, 120); rec("loot", 50, 200); rec("mail", -30, 300, "Alt-Realm"); rec("trade", 400, 40 * 86400)
  local g = GF(db, "30d", nil, NOW)
  local T = Q.Totals(db, "30d", nil, NOW)
  eq(g.rows[1].inn, T.inflow, "goldflow AH in is Totals.inflow"); eq(g.rows[1].out, T.outflow, "goldflow AH out is Totals.outflow")
  eq(g.rows[1].net, T.net, "goldflow AH net")
  local by = {}; for _, r in ipairs(g.rows) do by[r.key] = r end
  eq(by.quest.inn, 1200, "goldflow quest summed"); eq(by.quest.count, 2, "goldflow quest count"); eq(by.loot.inn, 50, "goldflow loot")
  eq(by.mail.out, 30, "goldflow mail out"); eq(by.mail.net, -30, "goldflow mail net"); eq(by.trade.inn, 0, "goldflow range excludes old trade")
  eq(g.total.inn, T.inflow + 1250, "goldflow total in"); eq(g.total.out, T.outflow + 30, "goldflow total out")
  eq(g.total.net, g.total.inn - g.total.out, "goldflow total net")
  local al = GF(db, "all", nil, NOW); local alby = {}; for _, r in ipairs(al.rows) do alby[r.key] = r end
  eq(alby.trade.inn, 400, "goldflow all-time includes old trade")
  local c = GF(db, "30d", "Alt-Realm", NOW)
  eq(c.rows[1].inn, 500, "goldflow char filter AH"); eq(c.total.out, 30, "goldflow char filter total out")
  db.settings.ignoredChars = { ["Alt-Realm"] = true }
  local ig = GF(db, "30d", nil, NOW)
  eq(ig.total.out, T.outflow, "goldflow leaves ignored characters out")
  db.settings.ignoredChars = nil
  eq(A.StatsMore.Overview(db, "30d", nil, NOW).allNet, g.total.net, "overview allNet")
end

do -- never assign Blizzard globals (taint): only our own names may be written
  local allowed = { AHLEDGER_DB = true, AHLEDGER_META = true, AHLEDGER_BAK = true, FAL = true, SLASH_FALEDGER1 = true,
    FAL_ToggleWindow = true, FAL_ToggleHelper = true, FAL_SnipeScan = true, FAL_SnipeBuy = true,
    FAL_MassBuy = true,
    BINDING_HEADER_FAL = true, BINDING_NAME_FAL_TOGGLE = true,
    BINDING_NAME_FAL_SNIPE_SCAN = true, BINDING_NAME_FAL_SNIPE_BUY = true, BINDING_NAME_FAL_MASS_BUY = true,
    BINDING_NAME_FAL_HELPER_DISENCHANTING = true, BINDING_NAME_FAL_HELPER_SERVICES = true,
    AHLedger = true, AHLedger_ToggleWindow = true, AHLedger_ToggleHelper = true, AHLedger_SnipeScan = true, -- FAL-571
    AHLedger_SnipeBuy = true, AHLedger_MassBuy = true } -- FAL-571: the old globals, aliases through 0.1.7 (Core/Rename.lua)
  local function reads(cmd)
    -- Lua 5.1 doesn't report the child exit status through pipe:close().
    local out = assert(io.popen(cmd .. " && printf '\\n__AHL_OK__\\n'"))
    local text = out:read("*a")
    out:close()
    return text:match("^(.*)\n__AHL_OK__\n$")
  end
  -- The global writes of one compiler listing, as names. luac 5.1 and LuaJIT name every write (SETGLOBAL, GSET; LuaJIT
  -- cuts a name past 40 characters and marks it with ~, kept here as "<first 40>~": allowedName matches its prefix).
  -- luac 5.4 and 5.5 name it only while the key's constant fits the instruction (SETTABUP); past the first 256
  -- constants of a function they load _ENV and the key into registers (GETUPVAL ; _ENV, LOADK ; "name", SETTABLE),
  -- so those registers are followed: any other instruction that writes a register forgets what it held.
  local NO_WRITE = { SETTABLE = true, SETFIELD = true, SETI = true, SETTABUP = true, SETUPVAL = true, SETLIST = true,
    RETURN = true, RETURN0 = true, RETURN1 = true, TEST = true, EQ = true, LT = true, LE = true, EQK = true, EQI = true,
    LTI = true, LEI = true, GTI = true, GEI = true, JMP = true, CLOSE = true, TBC = true }
  local function globalWrites(listing)
    local names, env, str = {}, {}, {}
    for line in listing:gmatch("[^\n]+") do
      local jit, cut = line:match('%s GSET%s.-;%s+"([^"]+)"(~?)')
      local name = line:match("%]%s+SETGLOBAL%s.-;%s+(%S+)%s*$") or (jit and jit .. cut)
        or line:match('%]%s+SETTABUP%s.-;%s+_ENV%s+"([^"]+)"')
      if name then names[#names + 1] = name end
      if line:match("^main <") or line:match("^function <") then env, str = {}, {} end
      local op, a, b = line:match("%]%s+(%u+%d*)%s+(%d+)%s*(%d*)")
      if op == "SETTABLE" and env[a] and str[b] then
        names[#names + 1] = str[b]
      elseif op and not NO_WRITE[op] then
        env[a], str[a] = nil, nil
        if op == "GETUPVAL" and line:match(";%s*_ENV%s*$") then env[a] = true
        elseif op == "LOADK" then str[a] = line:match(';%s*"(.-)"%s*$') end
      end
    end
    return names
  end
  local function allowedName(name)
    if allowed[name] then return true end
    local prefix = name:match("^(.+)~$")
    if not prefix then return false end
    for a in pairs(allowed) do if a:sub(1, #prefix) == prefix then return true end end
    return false
  end
  -- A probe the check must catch: a plain global write, and one past a function's first 300 constants.
  local probe = { "AHLTaintProbe = true", "local t = {}" }
  for i = 1, 300 do probe[#probe + 1] = ("t[%d] = \"k%d\""):format(i, i) end
  probe[#probe + 1] = "AHLTaintProbeFar = true"
  probe = table.concat(probe, "\\n") .. "\\n"
  local compiler
  for _, c in ipairs({ { "luac5.1", "luac5.1 -l -p" }, { "luajit", "luajit -bl" }, { "luac5.4", "luac5.4 -l -p" },
    { "luac5.5", "luac5.5 -l -p" }, { "luac", "luac -l -p" } }) do
    if reads("command -v " .. c[1]) then
      -- Test the listing format with writes we know must be detected. Never
      -- accept a compiler whose format would make this check pass vacuously.
      local found = {}
      for _, n in ipairs(globalWrites(reads("printf '" .. probe .. "' | " .. c[2] .. " -") or "")) do found[n] = true end
      if found.AHLTaintProbe and found.AHLTaintProbeFar then compiler = c[2]; break end
    end
  end
  assert(compiler, "taint check needs luac5.1, luajit, or a luac 5.4/5.5 whose listing it reads, on PATH")
  local bad = {}
  local files = assert(reads("find ForeverAuctionatorLedger/Source -name '*.lua'"))
  assert(files:find("%.lua"), "taint check found no addon source files")
  for path in files:gmatch("[^\n]+") do
    local listing = assert(reads(compiler .. " '" .. path:gsub("'", "'\\''") .. "'"), "taint check could not compile " .. path)
    for _, name in ipairs(globalWrites(listing)) do
      if not allowedName(name) then bad[#bad + 1] = path .. ": " .. name end
    end
  end
  if #bad > 0 then print("  global writes: " .. table.concat(bad, ", ")) end
  eq(0, #bad, "no Blizzard globals assigned")
end

-- Character keys survive an empty realm and a bare first name
do
  local U = A.Util
  local oName, oRealm, oFull = UnitName, GetRealmName, UnitFullName
  local nm, rl = "Aldric", ""
  UnitName = function() return nm end
  GetRealmName = function() return rl end
  UnitFullName = nil
  AHLEDGER_DB = nil; A.DB.Init(); U.ResetCharCache()
  eq(U.Char():sub(-1) ~= "-", true, "unprimed empty realm: no trailing dash")
  eq(U.House():sub(1, 1) ~= "-", true, "unprimed empty realm: house has no leading dash")
  nm, rl = "Aldric Stonehand", "PvP"
  eq(U.Char(), "Aldric Stonehand-PvP", "full key")
  eq(U.House(), "PvP-Alliance", "full house")
  nm, rl = "Aldric", ""
  eq(U.Char(), "Aldric Stonehand-PvP", "empty realm uses cached key")
  eq(U.House(), "PvP-Alliance", "empty realm uses cached house")
  nm, rl = "Aldric", "PvP"
  eq(U.Char(), "Aldric Stonehand-PvP", "surname wins over bare first name")
  eq(AHLEDGER_DB.lastChar, "Aldric Stonehand-PvP", "key persisted")
  U.ResetCharCache(); nm, rl = "Aldric", ""
  eq(U.Char(), "Aldric Stonehand-PvP", "saved key used after reload")
  nm, rl = "Aldric", "Stonehand"
  eq(U.Char(), "Aldric Stonehand-PvP", "surname answered as realm keeps the full key")
  eq(AHLEDGER_DB.lastChar, "Aldric Stonehand-PvP", "bogus key not persisted")
  U.ResetCharCache(); nm, rl = "Aldric", "Stonehand"
  eq(U.Char(), "Aldric Stonehand-PvP", "surname as realm after reload uses saved key")
  -- lastChar is another character: the recorded "First Surname" key still wins over "First-Surname"
  U.ResetCharCache(); AHLEDGER_DB.lastChar, AHLEDGER_DB.lastRealm = "Brynna Vale-PvP", "PvP"
  AHLEDGER_DB.gold = { ["Aldric Stonehand-PvP"] = { [1] = 5 } }; nm, rl = "Aldric", "Stonehand"
  eq(U.Char(), "Aldric Stonehand-PvP", "surname as realm, other lastChar: the recorded full key")
  eq(AHLEDGER_DB.lastChar, "Aldric Stonehand-PvP", "and it is saved for the next load")
  -- several recorded realms: this client's ruleset first, else the only real one ("Unknown" is not one)
  U.ResetCharCache(); AHLEDGER_DB.lastChar, AHLEDGER_DB.lastRealm, AHLEDGER_DB.lastRuleset = "Brynna Vale-PvP", "PvP", "PvP"
  AHLEDGER_DB.gold = { ["Aldric Stonehand-Hardcore"] = { [1] = 1 }, ["Aldric Stonehand-Unknown"] = { [1] = 1 } }
  AHLEDGER_DB.inv = { ["Aldric Stonehand-PvP"] = { t = {} } }
  eq(U.Char(), "Aldric Stonehand-PvP", "several recorded realms: this client's ruleset")
  U.ResetCharCache(); AHLEDGER_DB.lastChar, AHLEDGER_DB.lastRealm = "Brynna Vale-PvP", "PvP"; AHLEDGER_DB.inv = {}
  eq(U.Char(), "Aldric Stonehand-Hardcore", "one real realm recorded (Unknown skipped): that one")
  U.ResetCharCache(); AHLEDGER_DB.lastChar, AHLEDGER_DB.lastRealm = "Brynna Vale-PvP", "PvP"
  AHLEDGER_DB.gold = { ["Aldric Stonehand-Hardcore"] = { [1] = 1 }, ["Aldric Stonehand-RP"] = { [1] = 1 } }
  eq(U.Char(), "Aldric Stonehand-PvP", "two other realms recorded: no guess among them, this client's ruleset (FAL-593)")
  U.ResetCharCache(); AHLEDGER_DB.gold = {}; AHLEDGER_DB.lastChar = nil
  eq(U.Char(), "Aldric Stonehand-PvP", "no record of the full name: the surname joins the first name on this ruleset (FAL-593)")
  U.ResetCharCache(); nm, rl = "Other Guy", ""
  eq(U.Char():sub(-1) ~= "-" and U.Char() ~= "Aldric Stonehand-PvP", true, "saved key ignored for another character")
  UnitName, GetRealmName, UnitFullName = oName, oRealm, oFull
  U.ResetCharCache()
end

-- Repair keys recorded with an empty realm
do
  local function mk()
    return {
      sales = { { id = 1, char = "Aldric-", house = "-Alliance" }, { id = 2, char = "Aldric Stonehand-PvP", house = "PvP-Alliance" } },
      purchases = { { id = 3, char = "Aldric-", house = "PvP-Alliance" } },
      failures = { { id = 4, char = "Brynna Vale-PvP", house = "PvP-Horde" } },
      other = { { id = 5, char = "Aldric-", house = "-Alliance" }, { id = 6, char = "Ghost-", house = "-Neutral" } },
      pendingPurchase = { { char = "Aldric-" } },
      postings = { [7] = { id = 7, char = "Aldric-", house = "-Alliance", state = "open" } },
      archive = { ["2026-01"] = { sales = { { char = "Aldric-" } }, purchases = {}, failures = {}, postings = {} } },
      inv = { ["Aldric-"] = { bags = { [1] = 5 }, free = 7, t = { bags = 200, free = 200 } },
              ["Aldric Stonehand-PvP"] = { bags = { [1] = 1 }, mail = { [2] = 2 }, free = 3, t = { bags = 100, mail = 100, free = 100 } } },
      worth = { ["Aldric-"] = { [10] = 50, [11] = 70 }, ["Aldric Stonehand-PvP"] = { [10] = 60, [12] = 5 } },
      gold = { ["Aldric-"] = { [10] = 9 } },
      enchants = { [7418] = { n = "Enchant Bracer - Minor Health", r = { { 10940, 1 } }, kb = { ["Aldric-"] = true } } },
      settings = { ignoredChars = { ["Aldric-"] = true } },
    }
  end
  local db = mk()
  local c = A.DB.RepairKeys(db)
  eq(db.sales[1].char, "Aldric Stonehand-PvP", "sales char repaired")
  eq(db.sales[1].house, "PvP-Alliance", "sales house repaired")
  eq(db.purchases[1].char, "Aldric Stonehand-PvP", "purchases char repaired")
  eq(db.other[1].house, "PvP-Alliance", "other house repaired")
  eq(db.other[2].char, "Ghost-", "unknown char left")
  eq(db.other[2].house, "-Neutral", "unknown house left")
  eq(db.pendingPurchase[1].char, "Aldric Stonehand-PvP", "pendingPurchase repaired")
  eq(db.postings[7].char, "Aldric Stonehand-PvP", "posting char repaired")
  eq(db.postings[7].house, "PvP-Alliance", "posting house repaired")
  eq(db.archive["2026-01"].sales[1].char, "Aldric Stonehand-PvP", "archive repaired")
  eq(db.inv["Aldric-"], nil, "inv bad key gone")
  eq(db.inv["Aldric Stonehand-PvP"].bags[1], 5, "inv keeps newer bags")
  eq(db.inv["Aldric Stonehand-PvP"].mail[2], 2, "inv keeps other locations")
  eq(db.inv["Aldric Stonehand-PvP"].free, 7, "inv keeps the newer free-slot count")
  eq(db.inv["Aldric Stonehand-PvP"].t.free, 200, "inv keeps the free-slot time")
  eq(db.worth["Aldric Stonehand-PvP"][10], 60, "worth keeps max per day")
  eq(db.worth["Aldric Stonehand-PvP"][11], 70, "worth adds missing day")
  eq(db.gold["Aldric Stonehand-PvP"][10], 9, "gold moved")
  eq(db.enchants[7418].kb["Aldric Stonehand-PvP"], true, "an enchant's knower moved")
  eq(db.enchants[7418].kb["Aldric-"], nil, "...from the bad key")
  eq(db.settings.ignoredChars["Aldric Stonehand-PvP"], true, "ignoredChars moved")
  eq(db.settings.ignoredChars["Aldric-"], nil, "ignoredChars bad key gone")
  eq(c.sales.char, 1, "sales count")
  local again = A.DB.RepairKeys(db)
  eq(next(again), nil, "second run changes nothing")
  -- surname answered as the realm: "Aldric-Stonehand"
  db = { gold = { ["Aldric-Stonehand"] = { [20] = 40 }, ["Aldric Stonehand-PvP"] = { [19] = 30 } },
    worth = { ["Aldric-Stonehand"] = { [20] = 50 } }, inv = { ["Aldric-Stonehand"] = { bags = { [1] = 2 }, t = { bags = 5 } } },
    sales = { { char = "Aldric-Stonehand", house = "PvP-Alliance" }, { char = "Aldric Stonehand-PvP", house = "PvP-Alliance" } },
    lastChar = "Aldric-Stonehand", lastRealm = "Stonehand" }
  A.DB.RepairKeys(db)
  eq(db.gold["Aldric-Stonehand"], nil, "split key gold gone")
  eq(db.gold["Aldric Stonehand-PvP"][20], 40, "split key gold merged")
  eq(db.gold["Aldric Stonehand-PvP"][19], 30, "split key keeps old days")
  eq(db.worth["Aldric Stonehand-PvP"][20], 50, "split key worth moved")
  eq(db.inv["Aldric Stonehand-PvP"].bags[1], 2, "split key inv moved")
  eq(db.sales[1].char, "Aldric Stonehand-PvP", "split key record repaired")
  eq(db.lastChar, "Aldric Stonehand-PvP", "lastChar repaired")
  eq(db.lastRealm, "PvP", "lastRealm repaired")
  -- a real two-part name stays: "Ann-Realm" with no "Ann Realm-*" known
  db = { gold = { ["Ann-Realm"] = { [1] = 1 }, ["Bob Smith-PvP"] = { [1] = 1 } } }
  A.DB.RepairKeys(db)
  eq(db.gold["Ann-Realm"][1], 1, "plain key untouched")
  -- surname as the house realm; the newer net worth breakdown; skills, cooldowns and recipe knowers follow the key
  db = { sales = { { char = "Aldric-Stonehand", house = "Stonehand-Alliance" }, { char = "Aldric Stonehand-PvP", house = "PvP-Alliance" },
      { char = "Brynna Vale-PvP", house = "Vale-Horde" } },
    inv = { ["Aldric-Stonehand"] = { t = {}, worth = { t = 20, mat = 5 } }, ["Aldric Stonehand-PvP"] = { t = {}, worth = { t = 10, mat = 1 } } },
    profSkill = { ["Aldric-Stonehand"] = { Cooking = { cur = 20, t = 20 }, Mining = { cur = 5, t = 1, kb = true } },
      ["Aldric Stonehand-PvP"] = { Cooking = { cur = 10, t = 10, kb = true }, Mining = { cur = 9, t = 9 } } },
    cooldowns = { ["Aldric-Stonehand"] = { [7] = { name = "X", readyAt = 500 } },
      ["Aldric Stonehand-PvP"] = { [7] = { name = "X", readyAt = 300 }, [8] = { name = "Y", readyAt = 100 } } },
    recipes = { [50] = { kb = { ["Aldric-Stonehand"] = true } } } }
  A.DB.RepairKeys(db)
  eq(db.sales[1].house, "PvP-Alliance", "surname house: the realm of its character")
  eq(db.sales[3].house, "PvP-Horde", "surname house of another character")
  eq(db.inv["Aldric Stonehand-PvP"].worth.mat, 5, "the newer net worth breakdown kept")
  local sk = db.profSkill["Aldric Stonehand-PvP"]
  eq(db.profSkill["Aldric-Stonehand"], nil, "split skill key gone")
  eq(sk.Cooking.cur, 20, "newer skill reading kept"); eq(sk.Cooking.kb, true, "and the other key's scan mark")
  eq(sk.Mining.cur, 9, "newer skill reading kept"); eq(sk.Mining.kb, true, "scan mark from the older reading")
  eq(db.cooldowns["Aldric Stonehand-PvP"][7].readyAt, 500, "the later cooldown kept")
  eq(db.cooldowns["Aldric Stonehand-PvP"][8].readyAt, 100, "other cooldowns kept")
  eq(db.recipes[50].kb["Aldric Stonehand-PvP"], true, "recipe knower moved"); eq(db.recipes[50].kb["Aldric-Stonehand"], nil, "split knower gone")
  eq(next(A.DB.RepairKeys(db)), nil, "second run changes nothing")
  -- a real character on a realm named like a surname keeps its house; a record without a character is mapped
  -- only when no real character is on that realm
  db = { sales = { { char = "Bob-Stonehand", house = "Stonehand-Alliance" }, { char = "Aldric Stonehand-PvP", house = "PvP-Alliance" },
    { house = "Stonehand-Alliance" }, { char = "Brynna Vale-PvP", house = "PvP-Horde" }, { house = "Vale-Horde" } } }
  A.DB.RepairKeys(db)
  eq(db.sales[1].house, "Stonehand-Alliance", "a house on its own character's realm stays")
  eq(db.sales[3].house, "Stonehand-Alliance", "no character, a real character on that realm: stays")
  eq(db.sales[5].house, "PvP-Horde", "no character, one character with that surname: its realm")
  -- a split key matching two full keys stays (no pick by hash order)
  db = { gold = { ["Ann-Stonehand"] = { [1] = 1 }, ["Ann Stonehand-PvP"] = { [2] = 2 }, ["Ann Stonehand-Hardcore"] = { [3] = 3 } },
    sales = { { char = "Ann-Stonehand", house = "Stonehand-Alliance" } }, recipes = { [50] = { kb = { ["Ann-Stonehand"] = true } } } }
  A.DB.RepairKeys(db)
  eq(db.gold["Ann-Stonehand"][1], 1, "two full keys: the split key stays"); eq(db.sales[1].char, "Ann-Stonehand", "and its records")
  eq(db.sales[1].house, "Stonehand-Alliance", "and their house"); eq(db.recipes[50].kb["Ann-Stonehand"], true, "and its recipe knowers")
  -- old repair lines (vendor kind, source "Repair") move to the repair kind on load
  AHLEDGER_DB = { other = { { kind = "vendor", source = "Repair", amount = -5 }, { kind = "vendor", source = "Junk", amount = 3 } } }
  A.DB.Init()
  eq(AHLEDGER_DB.other[1].kind, "repair", "old repair migrated"); eq(AHLEDGER_DB.other[2].kind, "vendor", "vendor sale stays")
  -- ambiguous: two known characters share the first name; two known houses share the faction
  db = { sales = { { char = "Ann-", house = "-Alliance" }, { char = "Ann One-PvP", house = "PvP-Alliance" },
    { char = "Ann Two-PvP", house = "Other-Alliance" } } }
  A.DB.RepairKeys(db)
  eq(db.sales[1].char, "Ann-", "ambiguous char left")
  eq(db.sales[1].house, "-Alliance", "ambiguous house left")
end

print(string.format("%d checks, %d failed", count, fails))
os.exit(fails == 0 and 0 or 1)
