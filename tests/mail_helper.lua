-- Tests for the Mail helper (Ledger/MailHelper.lua, AHL-187): routes, the bag addon read paths, the sell verdict
-- fallback, the panel lines and filling the Send Mail frame.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local MH, SA = A.MailHelper, A.SellAdvisor
  local saved = { C_Container = C_Container, LibStub = LibStub, BAGANATOR_CONFIG = BAGANATOR_CONFIG,
    Baganator = Baganator, Syndicator = Syndicator, Bagnon_Sets = Bagnon_Sets, Evaluate = SA.Evaluate,
    SendMailFrame = SendMailFrame, SendMailNameEditBox = SendMailNameEditBox, GetSendMailItem = GetSendMailItem,
    MailFrame = MailFrame,
    ClickSendMailItemButton = ClickSendMailItemButton }

  local function link(id, name) return "|cff1eff00|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r" end
  -- bag 0 holds these slots (nil = empty)
  local bag = {}
  local used = {}
  C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end,
    GetContainerItemInfo = function(b, s)
      local it = b == 0 and bag[s]
      if not it then return nil end
      return { itemID = it.id, stackCount = it.n or 1, hyperlink = link(it.id, it.name), isBound = it.bound, isLocked = it.locked }
    end,
    UseContainerItem = function(b, s) used[#used + 1] = s; bag[s].locked = true end,
  }
  local function ids(list) local t = {} for _, e in ipairs(list) do t[#t + 1] = e.itemID end return table.concat(t, ",") end
  local function plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

  -- Routes: default words, any case, an empty or default word clears the setting
  fresh()
  eq(MH.Word(1), "Auction", "route 1 word defaults to Auction")
  eq(MH.Word(2), "Disenchant", "route 2 word defaults to Disenchant")
  eq(MH.Alt(1), nil, "no alt until one is picked")
  eq(MH.RouteFor("My AUCTION stuff"), 1, "a category holding the word, any case")
  eq(MH.RouteFor("disenchant"), 2, "route 2 by its word")
  eq(MH.RouteFor("Junk"), nil, "other categories go nowhere")
  MH.SetWord(1, "  AH  ")
  eq(MH.Word(1), "AH", "a custom word, trimmed")
  eq(MH.RouteFor("To the AH"), 1, "the custom word matches")
  MH.SetWord(1, "auction")
  eq(A.DB.Get().settings.mailRoutes, nil, "the default word (any case) leaves no setting behind")
  MH.SetAlt(2, "Dustmancer")
  eq(MH.Alt(2), "Dustmancer", "alt saved")
  MH.SetAlt(2, "")
  eq(MH.Alt(2), nil, "an empty alt clears it")

  -- Alts: this realm's characters by name, not the current one
  fresh()
  local db = A.DB.Get()
  db.gold = { ["Hero-Realm"] = {}, ["Goldbank-Realm"] = {}, ["Faraway-OtherRealm"] = {} }
  db.inv = { ["Dustmancer-Realm"] = {} }
  eq(table.concat(MH.Alts(db), ","), "Dustmancer,Goldbank", "same-realm alts, sorted, without the current character")

  -- No bag addon: the sell verdict picks (AH -> route 1, disenchant -> route 2, vendor -> none), soulbound items never
  fresh()
  LibStub, BAGANATOR_CONFIG, Baganator, Bagnon_Sets = nil, nil, nil, nil
  bag = { { id = 101, name = "Silk" }, { id = 102, name = "Green Sword" }, { id = 103, name = "Grey Junk" },
    { id = 104, name = "Bound Ring", bound = true } }
  local best = { [101] = "ah", [102] = "de", [103] = "vendor", [104] = "ah" }
  SA.Evaluate = function(e) return { best = best[e.itemID] } end
  eq(MH.Source(), nil, "no bag addon")
  local s = MH.Scan()
  eq(s.decides, true, "the verdict decides")
  eq(ids(s.routes[1].items), "101", "items best posted go on the AH route")
  eq(ids(s.routes[2].items), "102", "items best disenchanted go on the Disenchant route; soulbound skipped")
  MH.SetFallback(false)
  s = MH.Scan()
  eq(s.decides, false, "fallback off: nothing decides")
  eq(#s.routes[1].items + #s.routes[2].items, 0, "fallback off: no items")
  MH.SetFallback(true)
  eq(A.DB.Get().settings.mailNoFallback, nil, "fallback back on leaves no setting")

  -- BetterBags: the slot's category without Recent Items
  local cats = { ["0_1"] = { itemInfo = { category = "Auction" } },
    ["0_2"] = { itemInfo = { category = "Recent Items" }, derived = { base = "Disenchant" } },
    ["0_3"] = { itemInfo = { category = "Trade Goods" } } }
  local items = { GetItemDataFromSlotKey = function(_, key) return cats[key] end }
  local bb = { GetModule = function(_, name) return name == "Items" and items or nil end }
  local ace = { GetAddon = function(_, name) return name == "BetterBags" and bb or nil end }
  LibStub = function(name) return name == "AceAddon-3.0" and ace or nil end
  bag = { { id = 101, name = "Silk" }, { id = 102, name = "Green Sword" }, { id = 103, name = "Grey Junk" } }
  eq(MH.Source(), "betterbags", "BetterBags found through AceAddon")
  s = MH.Scan()
  eq(ids(s.routes[1].items), "101", "BetterBags: the Auction category")
  eq(ids(s.routes[2].items), "102", "BetterBags: a new item in Recent Items counts in its own category")
  LibStub = nil

  -- Baganator: items dragged into a category win, then the category's search
  BAGANATOR_CONFIG = {
    custom_categories = { c1 = { name = "Auction", search = "cloth" }, c2 = { name = "Disenchant", search = "" },
      c3 = { name = "Keep" } },
    category_modifications = { c2 = { addedItems = { ["i:102"] = true } }, c3 = { addedItems = { ["i:103"] = true } } },
  }
  Baganator = {}
  Syndicator = { Search = { CheckItem = function(item, search) return search == "cloth" and item.itemID ~= 102 end } }
  eq(MH.Source(), "baganator", "Baganator found")
  s = MH.Scan()
  eq(ids(s.routes[1].items), "101", "Baganator: the Auction category's search matches")
  eq(ids(s.routes[2].items), "102", "Baganator: an item dragged into Disenchant")
  BAGANATOR_CONFIG, Baganator, Syndicator = nil, nil, nil

  -- Bagnon: custom search rules titled with the word; macro rules are never run
  Bagnon_Sets = { customRules = { { title = "Auction", search = "silk" }, { title = "Disenchant", macro = "return true" } } }
  local search = { Matches = function(_, l, q) return q == "silk" and l:find("Silk", 1, true) ~= nil end }
  LibStub = function(name) return name == "ItemSearch-1.3" and search or nil end
  eq(MH.Source(), "bagnon", "Bagnon found")
  s = MH.Scan()
  eq(ids(s.routes[1].items), "101", "Bagnon: the Auction rule's search")
  eq(#s.routes[2].items, 0, "Bagnon: a macro rule matches nothing")
  LibStub, Bagnon_Sets = nil, nil

  -- Lines and filling the mail (no bag addon: the verdict picks)
  fresh()
  local attach = {}
  local to = ""
  -- MailFrame holds SendMailFrame: visible = its own flag and the parent's (IsShown is only its own)
  local mfShown, sfShown = true, false
  MailFrame = { selectedTab = 1, IsVisible = function() return mfShown end, IsShown = function() return mfShown end }
  SendMailFrame = { IsVisible = function() return mfShown and sfShown end, IsShown = function() return sfShown end }
  local function sendTab() sfShown = true; MailFrame.selectedTab = 2 end
  SendMailNameEditBox = { GetText = function() return to end, SetText = function(_, t) to = t end }
  GetSendMailItem = function(k) return attach[k] end
  ClickSendMailItemButton = function(k, clear) if clear then attach[k] = nil end end
  bag = {}
  for k = 1, 14 do bag[k] = { id = 200 + k, name = "Cloth " .. k } end
  bag[15] = { id = 300, name = "Bracers" }
  SA.Evaluate = function(e) return { best = e.itemID == 300 and "de" or "ah" } end
  s = MH.Scan()
  local text, act = MH.Line(1, s)
  eq(plain(text), "Pick an alt for AH items", "no alt: the line asks for one")
  eq(act, "alt", "no alt: a click opens the settings")
  MH.SetAlt(1, "Goldbank"); MH.SetAlt(2, "Dustmancer")
  text, act = MH.Line(1, s)
  eq(plain(text), "Send 14 AH items to Goldbank", "the send line")
  eq(act, "fill", "a click fills the mail")
  eq(plain((MH.Line(2, s))), "Send 1 Disenchant item to Dustmancer", "one item, no plural")
  eq(plain((MH.Label(1, s))), "Send 14 AH", "the short send label")
  eq(MH.Fill(1), nil, "mailbox not open: nothing is filled")
  A.Events.Dispatch("MAIL_SHOW")
  eq(MH.Fill(1), nil, "Inbox tab: nothing is filled")
  eq(#used, 0, "no bag item used on the Inbox tab")
  sendTab()
  eq(MH.Fill(1), 12, "12 attachments at most")
  eq(to, "Goldbank", "To: is the alt")
  for _, k in ipairs(used) do attach[#attach + 1] = "Cloth" end
  s = MH.Scan()
  text, act = MH.Line(1, s)
  eq(plain(text), "12 of 14 AH items attached, press Send", "after the fill")
  eq(plain((MH.Label(1, s))), "12/14 AH attached", "the short attached label")
  eq(act, nil, "a full mail: nothing more to attach")
  bag = { { id = 213, name = "Cloth 13" } }
  eq(plain((MH.Label(2, MH.Scan()))), "None to Disenchant", "the short empty label")
  bag = { { id = 300, name = "Bracers" } }
  eq(plain((MH.Label(1, MH.Scan()))), "None for AH", "the short empty AH label")
  MH.SetAlt(2, "Hero")
  eq(plain((MH.Label(2, MH.Scan()))), "Can't send to self", "the alt is the character playing")
  eq(select(2, MH.Line(2, MH.Scan())), nil, "a click does nothing on the alt itself")
  eq(select(2, MH.Fill(2)), "you are that alt", "no mail to yourself")
  MH.SetAlt(2, "Dustmancer")
  -- the player presses Send: the 12 leave the bags
  bag = { { id = 213, name = "Cloth 13" }, { id = 214, name = "Cloth 14" }, { id = 300, name = "Bracers" } }
  attach, to, used = {}, "", {}
  s = MH.Scan()
  eq(plain((MH.Line(1, s))), "Send 2 AH items to Goldbank", "the rest after Send")
  eq(MH.Fill(1), 2, "a second click attaches the rest")
  -- another alt's line while the mail is filled: the attachments go back first
  for _ = 1, 2 do attach[#attach + 1] = "Cloth" end
  used = {}
  eq(MH.Fill(2), 1, "the Disenchant route attaches its item")
  eq(to, "Dustmancer", "To: switches to the other alt")
  eq(#attach, 0, "the other alt's attachments went back to the bags")
  eq(used[1], 3, "the Bracers were attached")
  -- no way to give attachments back: the mail stays as it is
  ClickSendMailItemButton = nil
  attach = { "Bracers" }
  to = "Goldbank"
  bag[3].locked = nil
  local n, why = MH.Fill(2)
  eq(n, nil, "attachments that cannot be taken off: no fill")
  eq(why, "take the attachments off first", "the reason says what to do")
  eq(to, "Goldbank", "To: is left alone")
  -- the mailbox closes: MailFrame hides, SendMailFrame keeps its own shown flag. Nothing may use a bag item now
  -- (at a merchant it would sell it).
  ClickSendMailItemButton = saved.ClickSendMailItemButton or function() end
  attach, to, used = {}, "", {}
  mfShown = false
  A.Events.Dispatch("MAIL_CLOSED")
  eq(MH.SendOpen(), false, "closed mailbox: Send Mail is not open, though SendMailFrame:IsShown()")
  eq(MH.Fill(2), nil, "closed mailbox: nothing is filled")
  eq(#used, 0, "closed mailbox: no bag item used")
  mfShown = true
  eq(MH.SendOpen(), false, "frames on screen without MAIL_SHOW: still closed")
  A.Events.Dispatch("MAIL_SHOW")
  MailFrame.selectedTab = 1
  eq(MH.SendOpen(), false, "the Inbox tab selected: not writing a mail")
  A.Events.Dispatch("MAIL_CLOSED")
  eq(MH.SameName("goldbank-Realm", "Goldbank"), true, "Name-Realm names the alt")
  eq(MH.SameName("Goldbanker", "Goldbank"), false, "a longer name is someone else")

  -- Gold only (FAL-283): one press takes the gold of every mail without C.O.D., one mail at a time, highest index
  -- first; items, letters and C.O.D. mail stay in the inbox. The next take waits for the server's answer.
  fresh()
  local rawG = { GetInboxNumItems = rawget(_G, "GetInboxNumItems"), GetInboxHeaderInfo = rawget(_G, "GetInboxHeaderInfo"),
    TakeInboxMoney = rawget(_G, "TakeInboxMoney"), TakeInboxItem = rawget(_G, "TakeInboxItem"),
    AutoLootMailItem = rawget(_G, "AutoLootMailItem"), C_Timer = rawget(_G, "C_Timer"), A_Print = A.Print }
  local inbox, takes, itemTakes, printed = {}, {}, 0, {}
  local answer = true -- the server hands the gold over
  rawset(_G, "GetInboxNumItems", function() return #inbox end)
  rawset(_G, "GetInboxHeaderInfo", function(i)
    local m = inbox[i]
    return nil, nil, m.sender or "Auction House", m.subject or "mail", m.money or 0, m.cod or 0, 29, m.item ~= nil, false
  end)
  rawset(_G, "TakeInboxMoney", function(i)
    takes[#takes + 1] = inbox[i].subject
    if not answer then return end
    inbox[i].money = 0
    if not inbox[i].item and not inbox[i].text then table.remove(inbox, i) end -- the server deletes an emptied AH mail
  end)
  rawset(_G, "TakeInboxItem", function() itemTakes = itemTakes + 1 end)
  rawset(_G, "AutoLootMailItem", function() itemTakes = itemTakes + 1 end)
  local timers = {}
  rawset(_G, "C_Timer", { After = function(_, fn) fn() end, NewTimer = function(sec, fn)
    local t = { sec = sec, fn = fn, Cancel = function(self) self.cancelled = true end }
    timers[#timers + 1] = t
    return t
  end })
  local function live() local out = {} for _, t in ipairs(timers) do if not t.cancelled then out[#out + 1] = t end end return out end
  local function elapse() for _, t in ipairs(live()) do t.cancelled = true; t.fn() end end
  A.Print = function(msg) printed[#printed + 1] = msg end
  local gfShown = true
  MailFrame = { selectedTab = 1, IsVisible = function() return gfShown end, IsShown = function() return gfShown end }
  local function stocked()
    return {
      { subject = "Auction successful: Silk Cloth", money = 50000 },
      { subject = "storage", sender = "Hero", item = "Arcanite Bar" },
      { subject = "gold and bags", sender = "Goldbank", money = 10000, item = "Bag" },
      { subject = "ore", sender = "Vendor", cod = 3000, item = "Thorium Ore" },
      { subject = "hi", sender = "Friend", text = true },
    }
  end
  inbox = stocked()
  local g = MH.GoldScan()
  eq(g.n, 2, "gold only: two mails hold gold without C.O.D.")
  eq(g.money, 60000, "gold only: their gold added up")
  eq(MH.GoldStart(), nil, "gold only: nothing taken before the mailbox opens")
  eq(#takes, 0, "gold only: no take with the mailbox closed")
  A.Events.Dispatch("MAIL_SHOW")
  eq(MH.GoldStart(), true, "gold only: the press starts it")
  eq(table.concat(takes, ","), "gold and bags", "gold only: highest index first, one take until the server answers")
  eq(MH.GoldRunning(), true, "gold only: running")
  eq(select(2, MH.GoldStart()), "already taking", "gold only: a second press while running starts nothing")
  eq(#live(), 1, "gold only: one timer waits for the answer")
  eq(live()[1].sec, MH.GOLD_WAIT, "gold only: the wait is the give-up time")
  A.Events.Dispatch("MAIL_INBOX_UPDATE")
  eq(#live(), 1, "gold only: the answer swaps the wait for one short step")
  eq(live()[1].sec, MH.GOLD_STEP, "gold only: the short step after an answer")
  elapse()
  eq(table.concat(takes, ","), "gold and bags,Auction successful: Silk Cloth", "gold only: then the next mail")
  A.Events.Dispatch("MAIL_INBOX_UPDATE")
  elapse()
  eq(MH.GoldRunning(), false, "gold only: stops when no gold is left")
  eq(MH.goldLast.why, "done", "gold only: done")
  eq(MH.goldLast.mails, 2, "gold only: two mails taken from")
  eq(itemTakes, 0, "gold only: never takes an item or pays C.O.D.")
  eq(#inbox, 4, "gold only: the stored items, the bags, the C.O.D. and the letter stay")
  eq(inbox[2].item, "Bag", "gold only: the mail with gold and items keeps its items")
  eq(#printed, 0, "gold only: nothing in chat when it went well")
  eq(#live(), 0, "gold only: no timer left")

  -- the server refuses: the same mail comes back GOLD_TRIES times, then it stops and says so
  takes, printed, answer = {}, {}, false
  inbox = stocked()
  MH.GoldStart()
  for _ = 1, MH.GOLD_TRIES + 2 do elapse() end
  eq(#takes, MH.GOLD_TRIES, "gold only: a refused mail is tried GOLD_TRIES times")
  eq(MH.GoldRunning(), false, "gold only: refused stops it")
  eq(MH.goldLast.why, "refused", "gold only: refused")
  eq(MH.goldLast.mails, 0, "gold only: a refused mail is not counted")
  eq(#printed, 1, "gold only: one chat line when the mailbox refuses")
  answer = true

  -- the mailbox closes mid-way: it stops and takes nothing more
  takes = {}
  inbox = stocked()
  MH.GoldStart()
  A.Events.Dispatch("MAIL_CLOSED")
  gfShown = false
  eq(MH.GoldRunning(), false, "gold only: closing the mailbox stops it")
  eq(MH.goldLast.why, "closed", "gold only: closed")
  elapse()
  eq(#takes, 1, "gold only: nothing taken after the mailbox closed")
  gfShown = true

  -- the second press stops it
  A.Events.Dispatch("MAIL_SHOW")
  takes = {}
  inbox = stocked()
  MH.GoldStart()
  MH.GoldStop()
  eq(MH.goldLast.why, "stopped", "gold only: stopped by the player")
  elapse()
  eq(#takes, 1, "gold only: nothing taken after the stop")
  inbox = {}
  eq(select(2, MH.GoldStart()), "no gold in your mail", "gold only: an inbox without gold starts nothing")
  A.Events.Dispatch("MAIL_CLOSED")

  -- the setting: on by default, off is saved as false, back on leaves no setting
  eq(MH.GoldOn(), true, "gold only: the button is on by default")
  MH.SetGoldOn(false)
  eq(A.DB.Get().settings.mailGold, false, "gold only: off is saved")
  eq(MH.GoldOn(), false, "gold only: off")
  MH.SetGoldOn(true)
  eq(A.DB.Get().settings.mailGold, nil, "gold only: back on leaves no setting")

  for k, v in pairs(rawG) do if k ~= "A_Print" then rawset(_G, k, v) end end
  A.Print = rawG.A_Print

  C_Container, LibStub, BAGANATOR_CONFIG, Baganator = saved.C_Container, saved.LibStub, saved.BAGANATOR_CONFIG, saved.Baganator
  Syndicator, Bagnon_Sets, SA.Evaluate = saved.Syndicator, saved.Bagnon_Sets, saved.Evaluate
  SendMailFrame, SendMailNameEditBox, GetSendMailItem = saved.SendMailFrame, saved.SendMailNameEditBox, saved.GetSendMailItem
  MailFrame = saved.MailFrame
  ClickSendMailItemButton = saved.ClickSendMailItemButton
end
