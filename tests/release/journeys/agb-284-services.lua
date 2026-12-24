-- The Services helper on the Services tab (AGB-284): tips tied to a service, the enchant price list with the player's
-- own tip, and Post to Trade, one message per press, only to the Trade channel.

-- The row of a window list (a Lists.lua list: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

local function tile(P, inst, i) return P.Ids.plain(inst.tiles[i].value:GetText() or "") end
local function coins(P, v) return P.Ids.plain(P.A.Util.CoinsShort(v)) end

return {
  name = "agb-284-services",
  title = "A player reads the tips they got for services, sets their own tip on an enchant, and posts it to Trade",
  covers = { "agb-284-services" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    local now, me = time(), A.Util.Char()
    local sent = {}

    P.game("three trades: one with no service, a portal tip and an enchant tip; the player knows that enchant", function()
      local db = P.db()
      db.other = {
        { id = 99101, t = now - 7200, char = me, kind = "trade", amount = 4000, source = "Cid" },
        { id = 99102, t = now - 3600, char = me, kind = "trade", amount = 10000, source = "Amy", service = "portal" },
        { id = 99103, t = now - 600, char = me, kind = "trade", amount = 20000, source = "Bob", service = "enchant", spell = 7443 },
      }
      db.knownRecipes = { [me] = { [7443] = true } }
      A.Market.FairPrice = function(id) return id == 10938 and 300 or nil end
      A.History.HomePrice = function(id) return id == 10938 and 300 or nil end
      A.Data.Changed()
    end)
    P.game("the player is in a city: General and Trade - City; chat sends are recorded", function()
      GetChannelList = function() return 1, "General - Stormwind City", false, 2, "Trade - City", false end
      GetChannelName = function(name) return name == "Trade - City" and 2 or 0 end
      local function record(text, kind, _, target) sent[#sent + 1] = { text = text, kind = kind, target = target } end
      SendChatMessage = record
      if C_ChatInfo then C_ChatInfo.SendChatMessage = record end
    end)

    P.step("Overview in the Services row: the tips of the week")
    P.open("helpers")
    local hp = view.pages.helpers
    local sv = hp.instances.services
    P.click(sv.pageTabs.overview)
    if not P.expect(sv and sv.frame:IsVisible() and sv.pageTabs.overview.selected, "the row shows Overview") then return end
    P.choose(view.rangeDrop, "7 days")
    P.eq(tile(P, sv, 1), coins(P, 30000), "Tips earned: the portal and the enchant")
    P.eq(tile(P, sv, 2), coins(P, 15000), "the average tip")
    P.eq(tile(P, sv, 3), "Bob", "the best customer")
    P.eq(#sv.tiles, 3, "three cards, none for trades with no service")
    P.expect(rowOf(P, sv.feed, function(d) return d.from == "Amy" and d.tip == 10000 end), "the feed lists Amy's tip")
    P.expect(rowOf(P, sv.services, function(d) return d.id == "portal" and d.label == "Portals" and d.times == 1 end),
      "Overview's Service list has Portals")

    P.step("the Enchanting page: the enchant price list")
    P.click(sv.pageTabs.enchant)
    P.eq(tile(P, sv, 1), coins(P, 20000), "Tips earned: the enchant")
    local ench = rowOf(P, sv.enchants, function(d) return d.spellID == 7443 end)
    if not P.expect(ench, "the enchant the player knows is in the price list") then return end
    P.eq(ench.data.mats, 300, "its materials at today's price")
    P.eq(ench.data.charge, 20300, "the charge: materials plus the average tip for it")
    P.look("Services helper")
    local help = P.hover(hp.helpButton)
    P.expect(help and help:find("Charge = mats now + your tip", 1, true) and help:find("message per press", 1, true),
      "the (?) beside Pop out explains the charge and the posting", help)
    P.expect(not (hp.actionButton and hp.actionButton:IsShown()), "Services has no action button on the top row")
    P.unhover()

    P.step("the player picks Gold for the row and types their own tip: the charge follows")
    local col = {}
    for i, c in ipairs(sv.enchants.columns) do col[c.key] = i end
    P.choose(ench.cells[col.tip].dd.frame, "Gold")
    ench = rowOf(P, sv.enchants, function(d) return d.spellID == 7443 end)
    P.type(ench.cells[col.tip].edit.edit, "1g", { enter = true })
    ench = rowOf(P, sv.enchants, function(d) return d.spellID == 7443 end)
    P.eq(ench and ench.data.tip, 10000, "Your tip is saved")
    P.eq(ench and ench.data.charge, 10300, "the charge is materials plus Your tip")

    P.step("Post to Trade: nothing ticked sends nothing; one press, one message")
    P.click(sv.postButton)
    P.eq(#sent, 0, "nothing ticked: nothing is sent")
    P.click(ench.cells[col.post].btn)
    P.expect(P.db().settings.servicePost and P.db().settings.servicePost[7443], "the tick is saved")
    P.click(sv.postButton)
    P.eq(#sent, 1, "one press sends one message")
    P.eq(sent[1] and sent[1].kind, "CHANNEL", "to a channel")
    P.eq(sent[1] and sent[1].target, 2, "the Trade channel")
    P.expect(sent[1] and sent[1].text:find("1g 3s", 1, true), "the message carries the charge", sent[1] and sent[1].text)
    P.wait(5)
    P.eq(#sent, 1, "nothing more is sent without another press")

    P.step("outside a city there is no Trade channel: nothing is sent")
    P.game("the player leaves the city", function()
      GetChannelList = function() return 1, "General - Elwynn Forest", false end
    end)
    P.click(sv.postButton)
    P.eq(#sent, 1, "no Trade channel: nothing is sent")

    P.step("Pop out opens the Services window on the page picked")
    P.click(hp.popButton)
    local hw = A.UI.HelperWindow("services")
    P.expect(hw and hw:IsShown() and hw.inst and hw.inst.page == "enchant" and tile(P, hw.inst, 1) == coins(P, 20000),
      "the Services window shows Enchanting's tips")
    P.escape()
  end,
}
