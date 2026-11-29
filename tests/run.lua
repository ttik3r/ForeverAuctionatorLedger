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
function UnitName() return "Jandro" end
function GetRealmName() return "Realm" end
function UnitFactionGroup() return "Alliance" end

local inbox = {}
function GetInboxNumItems() return #inbox end
function GetInboxHeaderInfo(i) local m = inbox[i]; return nil, nil, "AH", m.subject, m.money, 0, m.daysLeft, false, m.wasRead end
function GetInboxInvoiceInfo(i) local inv = inbox[i].invoice or {}; return unpack(inv, 1, 12) end

for _, f in ipairs({ "Core/Init", "Core/Util", "Core/Data", "Core/DB", "Ledger/Match", "Ledger/Query", "Recorder/Posting",
  "Recorder/System", "Recorder/Purchase", "Recorder/Mail", "Core/Slash" }) do
  dofile("AHLedger/Source/" .. f .. ".lua")
end

local A = AHLedger
local fails, count = 0, 0
local function eq(got, want, label)
  count = count + 1
  if got ~= want then fails = fails + 1; print("FAIL " .. label .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end
local function fresh() AHLEDGER_DB = nil; A.DB.Init(); inbox = {} end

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
eq(p.char, "Jandro-Realm", "char"); eq(p.house, "Realm-Alliance", "house")
A.Posting.OnCreated(999)
eq(p.state, "open", "open"); eq(p.auctionID, 999, "auctionID")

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

-- Purchase
fresh()
inbox = { { subject = "Auction won: Silk Cloth (5)", money = 0, daysLeft = 30,
  invoice = { "buyer", "Silk Cloth", "Seller", 500, 5, 0, 0, 0, 0, 0, 5, false } } }
A.Mail.Scan()
eq(#AHLEDGER_DB.purchases, 1, "purchase"); eq(AHLEDGER_DB.purchases[1].price, 500, "price"); eq(AHLEDGER_DB.purchases[1].qty, 5, "pqty")
A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
eq(#AHLEDGER_DB.pendingPurchase, 1, "pendingPurchase")

-- Query: totals, filters, sorting
fresh()
local Q = A.Query
local D = 86400
local function rec(list, r) r.id = AHLEDGER_DB.nextId; AHLEDGER_DB.nextId = r.id + 1; table.insert(AHLEDGER_DB[list], r) end
rec("sales", { itemName = "Swiftthistle", qty = 3, gross = 2490, cut = 124, depositBack = 2, char = "Jandro-Realm", t = NOW - 100 })
rec("sales", { itemName = "Silk Cloth", qty = 17, gross = 1000, cut = 50, depositBack = 0, char = "Other-Realm", t = NOW - 3 * D })
rec("sales", { itemName = "Old", qty = 1, gross = 500, cut = 25, depositBack = 1, char = "Jandro-Realm", t = NOW - 40 * D })
rec("failures", { itemName = "Rosecap", qty = 2, kind = "expired", depositLost = 6, char = "Jandro-Realm", t = NOW - 200 })
rec("failures", { itemName = "Light Leather", qty = 8, kind = "cancelled", char = "Jandro-Realm", t = NOW - 5 * D })
rec("purchases", { itemName = "Silk Cloth", qty = 5, price = 500, unit = 100, seller = "Bob", char = "Jandro-Realm", t = NOW - 300 })
local T = Q.Totals(AHLEDGER_DB, "all", nil, NOW)
eq(T.gross, 3990, "q gross"); eq(T.cut, 199, "q cut"); eq(T.netSales, 3791, "q netSales")
eq(T.depositBack, 3, "q depBack"); eq(T.depositLost, 6, "q depLost"); eq(T.spent, 500, "q spent")
eq(T.netCash, 3791 - 6 - 500, "q netCash")
eq(T.soldQty, 21, "q soldQty"); eq(T.expiredQty, 2, "q expiredQty"); eq(T.cancelledQty, 8, "q cancelledQty")
eq(T.saleRate, 21 / 31, "q saleRate")
T = Q.Totals(AHLEDGER_DB, "today", nil, NOW)
eq(T.gross, 2490, "q today gross"); eq(T.depositLost, 6, "q today lost"); eq(T.cancelledQty, 0, "q today cancelled")
T = Q.Totals(AHLEDGER_DB, "7d", nil, NOW)
eq(T.gross, 3490, "q 7d gross"); eq(T.cancelledQty, 8, "q 7d cancelled")
T = Q.Totals(AHLEDGER_DB, "30d", "Other-Realm", NOW)
eq(T.gross, 1000, "q char gross"); eq(T.spent, 0, "q char spent"); eq(T.soldQty, 17, "q char soldQty")
T = Q.Totals(AHLEDGER_DB, "today", "Other-Realm", NOW)
eq(T.saleRate, nil, "q empty saleRate"); eq(T.netCash, 0, "q empty netCash")
local chars = Q.Chars(AHLEDGER_DB)
eq(#chars, 2, "q chars"); eq(chars[1], "Jandro-Realm", "q chars sorted")
local rows = Q.Rows("sales", AHLEDGER_DB, "30d", nil, "t", false, NOW)
eq(#rows, 2, "q rows filtered"); eq(rows[1].itemName, "Swiftthistle", "q rows newest first")
eq(rows[1].unit, 830, "q unit"); eq(rows[1].net, 2366, "q row net")
rows = Q.Rows("sales", AHLEDGER_DB, "all", nil, "gross", true, NOW)
eq(rows[1].gross, 500, "q sort asc"); eq(rows[3].gross, 2490, "q sort asc last")
rows = Q.Rows("sales", AHLEDGER_DB, "all", nil, "itemName", true, NOW)
eq(rows[1].itemName, "Old", "q sort name")
rows = Q.Rows("failures", AHLEDGER_DB, "all", nil, "depositLost", false, NOW)
eq(rows[1].depositLost, 6, "q fail sort"); eq(rows[2].depositLost, nil, "q nil last")
rows = Q.Rows("purchases", AHLEDGER_DB, "all", "Jandro-Realm", "t", false, NOW)
eq(#rows, 1, "q purchases"); eq(rows[1].total, 500, "q purchase total"); eq(rows[1].seller, "Bob", "q seller")
eq(A.Util.SignedMoney(-150), "-" .. A.Util.Money(150), "signed money")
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

print(string.format("%d checks, %d failed", count, fails))
os.exit(fails == 0 and 0 or 1)
