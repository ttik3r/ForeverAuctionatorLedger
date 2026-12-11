-- What one mailbox visit collected, for the summary toast (UI/MailToast.lua). Hooks the take functions, reads the
-- header of each taken mail (sender, subject, money, COD) and adds it to the visit's tally once. The toast shows
-- IDLE seconds after the last take, or at MAIL_CLOSED when takes are still waiting. MAIL_SHOW starts a new visit.
local A = AHLedger
local U = A.Util
local MS = {}
A.MailSummary = MS

MS.IDLE = 1.5
-- Row order on the card. Letters (no money, no COD, not from the auction house) get no row.
MS.KINDS = { "sold", "gold", "cod", "won", "expired", "cancelled" }
MS.TAKE_FUNCTIONS = { TakeInboxMoney = "money", TakeInboxItem = "item", AutoLootMailItem = "all" }

local visit = { list = {}, byKey = {}, from = {}, waiting = {} }
local timer, pending

function MS.Enabled(s) return s.mailSummary ~= false end

function MS.Reset()
  visit = { list = {}, byKey = {}, from = {}, waiting = {} }
  pending = nil
  if timer then timer:Cancel(); timer = nil end
end

-- Kind, item name and count of a mail header h ({ sender, subject, money, cod, invoiceType, item, itemCount,
-- canReply }). A player's mail (canReply, Mail.AHSubject) never reads as AH mail, whatever its subject.
function MS.Classify(h)
  local kind, name, count = A.Mail.AHSubject(h.subject or "", h.canReply)
  if kind then return kind, name, count or 1 end
  if h.invoiceType == "seller" then return "sold" end
  if h.invoiceType == "buyer" then return "won" end
  if (h.cod or 0) > 0 then return "cod", h.item, h.itemCount or 1 end
  if (h.money or 0) > 0 then return "gold" end
  return "letter"
end

-- A pending sale invoice seen at the mailbox with the client's own delay (seconds): the toast says when gold
-- arrives. Nothing is guessed: no delay from the client, no note.
function MS.ClearWaiting() visit.waiting = {} end

function MS.NoteWaiting(key, seconds)
  if type(seconds) == "number" and seconds > 0 then visit.waiting[key] = seconds end
end

-- Add a take (what: "money" | "item" | "all") of mail h to the visit. key identifies the mail across takes, so a
-- money take and an item take on the same mail count it once. Returns true when the tally changed.
function MS.Note(what, key, h)
  local m = visit.byKey[key]
  if not m then
    local kind, name, count = MS.Classify(h)
    local from = tostring(h.sender) .. "|" .. tostring(h.subject)
    -- an inbox reload between two takes gives the mail a new daysLeft; by then its money or COD reads 0, so it
    -- looks like a letter: the same sender and subject already taken is that mail, not a new one
    if kind == "letter" and visit.from[from] then return false end
    visit.from[from] = true
    m = { kind = kind, name = name, count = count, sender = h.sender, money = 0, cod = 0 }
    visit.byKey[key] = m
    visit.list[#visit.list + 1] = m
  end
  local changed = false
  if (what == "money" or what == "all") and not m.moneyDone and (h.money or 0) > 0 then
    m.money, m.moneyDone, changed = h.money, true, true
  end
  if (what == "item" or what == "all") and not m.codDone and (h.cod or 0) > 0 then
    m.cod, m.codDone, changed = h.cod, true, true
  end
  -- a gold mail counts once its money is taken, a COD mail once it is paid, an auction house mail on any take
  local counts = m.kind ~= "letter" and (m.kind == "gold" and m.moneyDone or m.kind == "cod" and m.codDone
    or m.kind ~= "gold" and m.kind ~= "cod")
  if counts and not m.counted then m.counted, changed = true, true end
  return changed
end

-- Names in first-seen order with summed counts: { { name, count } }.
local function addName(names, idx, name, n)
  if not name or name == "" then return end
  local e = idx[name]
  if not e then e = { name = name, count = 0 }; idx[name] = e; names[#names + 1] = e end
  e.count = e.count + (n or 1)
end

-- The visit as rows: { mails, net, cash (rows with money), rows = { { kind, count, money, names } } } in MS.KINDS
-- order. mails: every mail taken, letters too. money: signed copper for sold / gold / cod rows, nil for item rows.
-- names: { { name, count } }, items (senders for gold rows).
function MS.Summary()
  local by, out = {}, { mails = #visit.list, net = 0, cash = 0, rows = {} }
  for _, m in ipairs(visit.list) do
    if m.counted then
      local r = by[m.kind]
      if not r then r = { kind = m.kind, count = 0, names = {}, idx = {} }; by[m.kind] = r end
      r.count = r.count + 1
      if m.kind == "sold" or m.kind == "gold" then r.money = (r.money or 0) + m.money
      elseif m.kind == "cod" then r.money = (r.money or 0) - m.cod end
      if m.kind == "gold" then addName(r.names, r.idx, m.sender, 1)
      else addName(r.names, r.idx, m.name, m.count) end
    end
  end
  for _, sec in pairs(visit.waiting) do
    local min = math.max(1, math.ceil(sec / 60))
    if not out.etaMin or min < out.etaMin then out.etaMin = min end
  end
  for _, k in ipairs(MS.KINDS) do
    local r = by[k]
    if r then
      r.idx = nil
      out.rows[#out.rows + 1] = r
      if r.money then out.net, out.cash = out.net + r.money, out.cash + 1 end
    end
  end
  return out
end

-- Show the toast now when the visit has anything to show (UI/MailToast.lua sets MS.Show).
function MS.Fire()
  pending = nil
  if timer then timer:Cancel(); timer = nil end
  if not (A.DB.ready and MS.Enabled(A.DB.Get().settings)) then return end
  local sum = MS.Summary()
  if #sum.rows > 0 and MS.Show then MS.Show(sum) end
end

local function schedule()
  pending = true
  if timer then timer:Cancel() end
  timer = C_Timer.NewTimer(MS.IDLE, function() timer = nil; MS.Fire() end)
end

-- Hook: a take call on inbox index i (runs after the call; the mail is still in the inbox until the server answers).
function MS.OnTake(what, i)
  if type(i) ~= "number" then return end
  local ok, _, _, sender, subject, money, cod, daysLeft, _, _, _, _, canReply = pcall(GetInboxHeaderInfo, i)
  if not ok or not (U.Readable(subject) and U.Readable(money) and U.Readable(cod) and U.Readable(daysLeft)) then return end
  if type(subject) ~= "string" then return end
  sender = U.Readable(sender) and type(sender) == "string" and sender or nil
  local invoiceType
  if GetInboxInvoiceInfo then
    local okI, t = pcall(GetInboxInvoiceInfo, i)
    if okI and U.Readable(t) then invoiceType = t end
  end
  local item, itemCount
  if (tonumber(cod) or 0) > 0 and GetInboxItem then
    local okA, name, _, _, count = pcall(GetInboxItem, i, 1)
    if okA and U.Readable(name) and type(name) == "string" then item, itemCount = name, U.Readable(count) and tonumber(count) or 1 end
  end
  -- identity: sender, subject and daysLeft (fractional, fixed until the inbox reloads)
  local key = table.concat({ tostring(sender), subject, tostring(daysLeft) }, "|")
  local h = { sender = sender, subject = subject, money = tonumber(money) or 0, cod = tonumber(cod) or 0,
    invoiceType = invoiceType, item = item, itemCount = itemCount, canReply = canReply }
  if MS.Note(what, key, h) then schedule() end
end

function MS.InstallHooks()
  for name, what in pairs(MS.TAKE_FUNCTIONS) do
    for _, owner in ipairs({ _G, C_Mail }) do
      if type(owner) == "table" and type(owner[name]) == "function" then
        pcall(hooksecurefunc, owner, name, function(i) pcall(MS.OnTake, what, i) end)
      end
    end
  end
end
A.OnReady(MS.InstallHooks)

A.Events.Register("MAIL_SHOW", function() MS.Reset() end)
A.Events.Register("MAIL_CLOSED", function() if pending then MS.Fire() end end)
