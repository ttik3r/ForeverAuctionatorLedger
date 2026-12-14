-- Chat and shopping-list journeys for FAL-384: what !pc says in chat, and the Ledger Targets list when Auctionator
-- will not make the bigger list the add-on asks for.
local TARGETS = "Ledger Targets"
local SWORD = 15210 -- Raider Shortsword: has an Auctionator price in the playground world

local function copy(list)
  local out = {}
  for i, v in ipairs(list or {}) do out[i] = v end
  return out
end

-- The game's SendChatMessage (the mock has none): every line the add-on sends is kept.
local function chatSent(P)
  local sent = {}
  P.game("the game's SendChatMessage records what the add-on says", function()
    SendChatMessage = function(msg, chatType, _, target)
      sent[#sent + 1] = { msg = msg, type = chatType, target = target }
    end
  end)
  return sent
end

-- The lines sent after the first `from`, one per line.
local function sentSince(sent, from)
  local out = {}
  for i = from + 1, #sent do out[#out + 1] = sent[i].type .. ": " .. sent[i].msg end
  return table.concat(out, "\n")
end

return {
  {
    name = "chat-price-check",
    title = "A player turns !pc on; party answers never repeat the asker's words and a flooding sender is held",
    covers = { "fal-384-price-check" },
    features = { "Alerts and chat" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local sent = chatSent(P)
      local name = C_Item.GetItemNameByID(SWORD)
      local words = "buy cheap gold at example dot com"
      local function ask(sender, text) P.event("CHAT_MSG_PARTY", text, sender) end

      P.step("!pc is off until the player turns it on")
      ask("Early-Realm", "!pc " .. name)
      P.eq(#sent, 0, "with !pc off nobody gets a reply")
      P.slash("/fal pc on")
      P.eq(P.db().settings.priceCheck, true, "/fal pc on turns the price check on")

      P.step("a request that names no item")
      ask("Gnomey-Realm", "!pc " .. words)
      P.eq(#sent, 1, "the request is answered once")
      P.eq(sent[1] and sent[1].type, "PARTY", "in the channel it came from")
      P.eq(sent[1] and sent[1].msg, "[Item]: no price data", "the reply names no item and has no price")
      P.expect(not (sent[1] and sent[1].msg:lower():find("gold", 1, true)), "the asker's words are not in the reply",
        sent[1] and sent[1].msg)

      P.step("a real item name")
      local before = #sent
      P.wait(11)
      ask("Buyer-Realm", "!pc " .. name)
      local reply = sentSince(sent, before)
      local price = A.History.HomePriceOf(SWORD)
      P.expect(price, name .. " has an Auctionator price")
      P.eq(reply, "PARTY: [" .. name .. "]: AH min " .. A.PriceCheck.Plain(price) .. " (Auctionator, now)",
        "the reply names the item and gives its AH price")

      P.step("one sender keeps asking")
      P.wait(61) -- every reply so far has left the six-a-minute window
      local flooder = "Flooder-Realm"
      local start = #sent
      for i = 1, 5 do
        ask(flooder, "!pc " .. words)
        P.eq(#sent, start + i, "request " .. i .. " from " .. flooder .. " is answered")
        P.wait(11)
      end
      ask(flooder, "!pc " .. words)
      P.eq(#sent, start + 5, "the sixth request after five replies in 5 minutes gets no reply")
      ask("Friend-Realm", "!pc " .. name)
      P.eq(#sent, start + 6, "another player is still answered")
      P.expect(sentSince(sent, start + 5):find("[" .. name .. "]", 1, true), "with their own item's price")

      P.step("asking while held keeps the sender held")
      P.wait(200)
      ask(flooder, "!pc " .. name)
      P.eq(#sent, start + 6, "a request 200 s later is still not answered")
      P.wait(200)
      ask(flooder, "!pc " .. name)
      P.eq(#sent, start + 6, "nor the next one 200 s after that: each request restarts the hold")

      P.step("5 quiet minutes")
      P.wait(300)
      ask(flooder, "!pc " .. name)
      P.eq(#sent, start + 7, "after 5 minutes without a request the sender is answered again")
      P.expect(sentSince(sent, start + 6):find("[" .. name .. "]: AH min", 1, true), "with the price")

      P.step("the asker's words are in none of the replies")
      for i, s in ipairs(sent) do
        P.expect(not s.msg:find("gold", 1, true) and not s.msg:find("example", 1, true),
          "reply " .. i .. " repeats nothing the asker typed", s.msg)
      end
    end,
  },
  {
    name = "shopping-list-kept",
    title = "A player adds a target while Auctionator refuses the bigger list; the Ledger Targets list keeps its entries",
    covers = { "fal-384-shopping-restore" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local PG = P.PG
      local lists = PG.data.shoppingLists -- Auctionator's side
      local refuse, refused = false, 0

      P.step("the Targets list is on Auctionator")
      P.wait(3)
      local old = copy(lists[TARGETS])
      if not P.expect(#old > 0, "Auctionator holds a \"" .. TARGETS .. "\" list with entries") then return end

      P.game("Auctionator will not make a list bigger than the one it had", function()
        local api = Auctionator.API.v1
        local create = api.CreateShoppingList
        api.CreateShoppingList = function(caller, listName, strings)
          if refuse and listName == TARGETS and #strings > #old then
            refused = refused + 1
            error("Auctionator keeps lists to " .. #old .. " entries", 0)
          end
          return create(caller, listName, strings)
        end
      end)

      P.step("the player keeps another item")
      refuse = true
      local mark = #PG.chat
      P.slash("/fal target Linen Cloth 5000")
      P.wait(3) -- the list is brought up to date a moment after the change
      P.expect(refused > 0, "the add-on asked Auctionator for the bigger list and was refused")
      local now = lists[TARGETS]
      if P.expect(now ~= nil, "Auctionator still has the \"" .. TARGETS .. "\" list") then
        P.eq(table.concat(now, "\n"), table.concat(old, "\n"), "with the entries it had")
      end

      P.step("the player pushes the list by hand")
      local pushes = refused
      P.slash("/fal craftlist")
      P.expect(refused > pushes, "the push asked again and was refused again")
      local said = table.concat(PG.chat, "\n", mark + 1)
      P.expect(said:find("Auctionator list not updated: Auctionator keeps lists to " .. #old .. " entries", 1, true),
        "chat gives Auctionator's reason", said)
      now = lists[TARGETS]
      if P.expect(now ~= nil, "the list is still there after the second refusal") then
        P.eq(table.concat(now, "\n"), table.concat(old, "\n"), "with the same entries")
      end

      P.step("Auctionator accepts the list")
      refuse = false
      P.slash("/fal craftlist")
      now = lists[TARGETS] or {}
      P.expect(#now > #old, "the list now has more entries than before")
      local hasLinen = false
      for _, e in ipairs(now) do if e:find("Linen Cloth", 1, true) then hasLinen = true end end
      P.expect(hasLinen, "and one for Linen Cloth")
    end,
  },
}
