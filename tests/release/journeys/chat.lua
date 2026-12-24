-- Chat journeys for AGB-384: what !pc says in chat.
local SWORD = 15210 -- Raider Shortsword: has an Auctionator price in the playground world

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
    covers = { "agb-384-price-check" },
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
      P.slash("/agb pc on")
      P.eq(P.db().settings.priceCheck, true, "/agb pc on turns the price check on")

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
}
