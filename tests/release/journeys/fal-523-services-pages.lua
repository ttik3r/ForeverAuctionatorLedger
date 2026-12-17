-- The Services pages (FAL-523): a mage's water and portal tips and a rogue's lockbox tip, each on its own page and
-- row; a tip set on one page; Post to Trade sends only the page's own rows.

-- The row of a window list (a Lists.lua list: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

local function tile(P, inst, i) return P.Ids.plain(inst.tiles[i].value:GetText() or "") end
local function coins(P, v) return P.Ids.plain(P.A.Util.CoinsShort(v)) end
local function cols(list)
  local col = {}
  for i, c in ipairs(list.columns) do col[c.key] = i end
  return col
end

return {
  name = "fal-523-services-pages",
  title = "A mage and a rogue read each service's tips on its own page, price it and post it to Trade",
  covers = { "fal-523-services-pages", "fal-list-name-capitals" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    local now, me = time(), A.Util.Char()
    local rogue = "Sneaky-" .. (me:match("%-(.+)$") or "Realm")
    local sent = {}

    P.game("the mage was tipped for water and a portal, the rogue for a lockbox; what each knows is recorded", function()
      local db = P.db()
      db.other = {
        { id = 99201, t = now - 3600, char = me, kind = "trade", amount = 2000, source = "Amy", service = "conjure",
          conjured = { [8079] = 20 } },
        { id = 99202, t = now - 1800, char = me, kind = "trade", amount = 5000, source = "Bob", service = "portal", spell = 11416 },
        { id = 99203, t = now - 600, char = rogue, kind = "trade", amount = 3000, source = "Cid", service = "lockpick", item = 4636 },
      }
      db.classes = { [me] = "MAGE", [rogue] = "ROGUE" }
      db.serviceSpells = { [me] = { [10140] = true, [11416] = true }, [rogue] = { [1804] = true } }
      db.lockpicking = { [rogue] = 140 }
      local function price(id) return id == 17032 and 1000 or nil end -- a Rune of Portals: 10s
      A.Market.FairPrice, A.History.HomePrice = price, price
      A.Data.Changed()
    end)
    P.game("the player is in a city: General and Trade - City; chat sends are recorded", function()
      GetChannelList = function() return 1, "General - Stormwind City", false, 2, "Trade - City", false end
      GetChannelName = function(name) return name == "Trade - City" and 2 or 0 end
      local function record(text, kind, _, target) sent[#sent + 1] = { text = text, kind = kind, target = target } end
      SendChatMessage = record
      if C_ChatInfo then C_ChatInfo.SendChatMessage = record end
    end)

    P.step("Services opens on Overview: one row per service")
    P.open("helpers")
    local hp = view.pages.helpers
    local sv = hp.instances.services
    P.click(sv.pageTabs.overview)
    if not P.expect(sv and sv.frame:IsVisible() and sv.page == "overview", "Services opens on Overview") then return end
    P.choose(view.rangeDrop, "7 days")
    P.eq(tile(P, sv, 1), coins(P, 10000), "Tips earned: every service")
    for _, page in ipairs({ "conjure", "portal", "lockpick" }) do
      P.expect(rowOf(P, sv.services, function(d) return d.id == page and d.times == 1 end), "Overview lists " .. page)
      P.expect(sv.pageTabs[page] and sv.pageTabs[page]:IsVisible(), "the page row offers " .. page)
    end
    P.expect(not (sv.pageTabs.summon and sv.pageTabs.summon:IsVisible()), "no Summons page: nobody knows the ritual")
    P.look("Services Overview")

    P.step("Water & Food: the water's row, a tip typed in, Post sends it")
    P.click(sv.pageTabs.conjure)
    P.eq(tile(P, sv, 1), coins(P, 2000), "Tips earned: the water")
    local pl = sv.prices.conjure
    local water = pl and rowOf(P, pl, function(d) return d.key == "conjure:8079" end)
    if not P.expect(water, "the water the mage conjures is in the price list") then return end
    P.eq(water.data.charge, 2000, "its charge is the average tip: water has no mats")
    P.expect(not cols(pl).mats, "Water & Food has no Mats now column")
    P.choose(water.cells[cols(pl).tip].dd.frame, "Gold")
    water = rowOf(P, pl, function(d) return d.key == "conjure:8079" end)
    P.type(water.cells[cols(pl).tip].edit.edit, "25s", { enter = true })
    water = rowOf(P, pl, function(d) return d.key == "conjure:8079" end)
    P.eq(water and water.data.charge, 2500, "the charge is Your tip")
    P.click(water.cells[cols(pl).post].btn)
    P.click(sv.postButton)
    P.eq(#sent, 1, "one press sends one message")
    P.expect(sent[1] and sent[1].text:find("^Water & Food: ") and sent[1].text:find(" 25s$"),
      "the message lists the water at 25s", sent[1] and sent[1].text)

    P.step("Portals: a Rune of Portals as mats; Post sends only the portal")
    P.click(sv.pageTabs.portal)
    pl = sv.prices.portal
    local port = pl and rowOf(P, pl, function(d) return d.key == "portal:11416" end)
    if not P.expect(port, "the portal the mage knows is in the price list") then return end
    P.eq(port.data.mats, 1000, "its mats: a Rune of Portals")
    P.eq(port.data.charge, 6000, "the charge: the rune plus the average tip")
    P.click(port.cells[cols(pl).post].btn)
    P.click(sv.postButton)
    P.eq(#sent, 2, "one more press, one more message")
    local text = sent[2] and sent[2].text or ""
    P.expect(text:find("^Portals: ") and text:find(" 60s$") and not text:find("Water", 1, true),
      "the message lists the portal only", text)

    P.step("Lockboxes: the boxes the rogue's skill opens")
    P.click(sv.pageTabs.lockpick)
    P.eq(tile(P, sv, 1), coins(P, 3000), "Tips earned: the lockbox")
    P.expect(rowOf(P, sv.services, function(d) return d.id == "lockpick:4636" and d.times == 1 end), "the tip counts under its lockbox")
    pl = sv.prices.lockpick
    P.eq(pl and #pl.rows, 4, "skill 140 opens four lockboxes")
    P.eq(pl and pl.columns[2].title, "Lockbox", "the list's first column is Lockbox")
    local help = P.hover(hp.helpButton)
    P.expect(help and help:find("Each lockbox your Lockpicking skill opens.", 1, true), "the (?) describes Lockboxes", help)
    P.unhover()
    P.look("Services Lockboxes")
    P.wait(5)
    P.eq(#sent, 2, "nothing more is sent without another press")
  end,
}
