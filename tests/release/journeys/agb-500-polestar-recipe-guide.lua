-- Guide me to a recipe's source with Polestar (AGB-500): a Crafts > Can learn row's right-click menu and an unlearned
-- craft's detail offer it only while Polestar can guide, set Polestar's guide only when the player presses it, and say
-- in chat why when no guide can be built. Polestar is mocked through the globals its adapter
-- (Source/Integration/Polestar.lua) calls: API.version, Lookup.BuildGuide, RegisterGuide and Engine.SetGuide.
-- the Alchemy recipe nobody knows (Crafts): Free Action Potion, not a transmute, since cooldown crafts are no Crafts rows
-- (AGB-614, #574); it makes money once its Blackmouth Oil has Auctionator prices (below)
local ALCH, OIL = 5642, 6370
local ENTRY = "Guide me to its source (Polestar)"

-- a recipe's row (not the item row under it), scrolled into view
local function rowOf(P, list, pred)
  list:ScrollTo(function(d) return not d.childOf and pred(d) end)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and not d.childOf and pred(d) then return c.f, d end
  end
end

local function labels(P)
  local out = {}
  for _, e in ipairs(P.menu()) do out[#out + 1] = e.label end
  return table.concat(out, " | ")
end

return {
  name = "agb-500-polestar-recipe-guide",
  title = "A player right-clicks a recipe in Can learn, or opens an unlearned craft, and sends Polestar's guide to its source only by pressing Guide me; a failure says why in chat",
  covers = { "agb-500-polestar-recipe-guide" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A, PG = P.A, P.PG
    local built, registered, set = {}, {}, {}
    local refuse, answers = nil, {}
    local function chatSince(mark)
      local out = {}
      for i = mark + 1, #PG.chat do out[#out + 1] = P.Ids.plain(tostring(PG.chat[i])) end
      return table.concat(out, "\n")
    end
    P.game("no Polestar is loaded; Auctionator has two weeks of Blackmouth Oil at 5s", function()
      Polestar = nil
      local D, key = PG.data, tostring(OIL)
      local h = {}
      for i = 1, 14 do h[i] = { rawDay = D.today() - (14 - i), minSeen = 500, maxSeen = 500, available = 20 } end
      D.hist[key], D.cur[key] = h, 500
      Auctionator.Database.db[key] = { m = 500 }
      A.History.Bump()
      A.Data.Changed()
    end)

    P.step("without Polestar the Can learn row's menu has no Guide me")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    local list = learn.list
    P.click(learn.allChip)
    P.choose(learn.profButton, "Tailoring")
    local row, first = rowOf(P, list, function(d) return type(d.itemID) == "number" end)
    if not P.expect(row, "a recipe is listed") then return end
    local REP = first.itemID
    P.rightClick(row)
    P.expect(P.menuOpen(), "the row's right-click menu opens")
    P.expect(not labels(P):find("Guide me", 1, true), "it offers no Guide me", labels(P))
    P.escape()

    P.step("Polestar loads: the menu offers Guide me, and opening it sets nothing")
    P.game("Polestar loads with a guide builder", function()
      Polestar = {
        API = { version = 1 },
        Lookup = { BuildGuide = function(kind, id)
          built[#built + 1] = { kind, id }
          if answers[id] then return nil, answers[id] end
          return { id = "recipe:" .. id }
        end },
        RegisterGuide = function(guide) registered[#registered + 1] = guide.id; return refuse == nil, refuse end,
        Engine = { SetGuide = function(id) set[#set + 1] = id; return true end },
      }
    end)
    row = rowOf(P, list, function(d) return d.itemID == REP end)
    P.rightClick(row)
    P.expect(labels(P):find(ENTRY, 1, true), "the menu offers " .. ENTRY, labels(P))
    P.eq(#built + #registered + #set, 0, "opening the menu asks Polestar for nothing")
    P.look("Can learn row menu with Guide me", { PG.menu })

    P.step("pressing Guide me builds the recipe's guide and sets it")
    P.pick(ENTRY)
    P.eq(#built, 1, "Polestar built one guide")
    P.eq(built[1] and built[1][1], "recipe", "of the recipe kind")
    P.eq(built[1] and built[1][2], REP, "for the recipe item the row lists")
    P.eq(registered[1], "recipe:" .. REP, "the guide was registered")
    P.eq(#set, 1, "the guide was set once")
    P.eq(set[1], "recipe:" .. REP, "Polestar's guide is the one built")

    P.step("Polestar knows no source: nothing is set and a chat line says why")
    answers[REP] = "nosource"
    row = rowOf(P, list, function(d) return d.itemID == REP end)
    local mark = #PG.chat
    P.rightClick(row)
    P.pick(ENTRY)
    P.eq(#set, 1, "no second guide was set")
    local chat = chatSince(mark)
    P.expect(chat:find("can't guide you to the recipe: Polestar knows no source for this recipe", 1, true), "chat says Polestar knows no source", chat)
    answers[REP] = "nolocation"
    mark = #PG.chat
    P.rightClick(row)
    P.pick(ENTRY)
    chat = chatSince(mark)
    P.expect(chat:find("its source has no known place", 1, true), "chat says the source has no known place", chat)
    answers[REP], refuse = nil, "no room"
    mark = #PG.chat
    P.rightClick(row)
    P.pick(ENTRY)
    chat = chatSince(mark)
    P.eq(#set, 1, "a guide Polestar refuses to register is not set")
    P.expect(chat:find("can't guide you to the recipe: Polestar refused it (no room)", 1, true), "chat gives Polestar's own refusal", chat)
    refuse = nil

    P.step("an unlearned craft's detail has a Guide me button")
    P.click(page.learnButton)
    P.expect(not learn.frame:IsVisible(), "Can learn closes back to the Crafts list")
    P.click(page.knownButton)
    P.eq(P.db().settings.craftUnlearned, true, "Known recipes only is off, so unlearned crafts are listed")
    local un
    for _, r in ipairs(page.rows) do if r.unlearned and r.learn and r.learn.recipeItem == ALCH then un = r end end
    if not P.expect(un, "the unlearned Alchemy craft is listed") then return end
    local uRow = rowOf(P, page.clist, function(d) return d == un end)
    if not P.expect(uRow, "its row is on screen") then return end
    P.click(uRow)
    local detail = page.craftDetail
    P.expect(detail.frame:IsVisible(), "its detail opens")
    P.expect(detail.guideButton:IsVisible(), "the detail shows Guide me (Polestar)")
    P.see("Guide me (Polestar)")
    P.look("an unlearned craft's detail with Guide me", { detail.frame })
    local before = #set
    P.eq(#built, 4, "opening the detail built nothing")
    P.click(detail.guideButton)
    P.eq(#built, 5, "the button built a guide")
    P.eq(built[5][2], ALCH, "for the craft's recipe item")
    P.eq(#set, before + 1, "and set it")
    P.eq(set[#set], "recipe:" .. ALCH, "Polestar's guide is the Alchemy recipe's")
    answers[ALCH] = "noguide"
    mark = #PG.chat
    P.click(detail.guideButton)
    P.eq(#set, before + 1, "a refused build sets nothing")
    chat = chatSince(mark)
    P.expect(chat:find("Polestar can't build a guide to its source", 1, true), "chat says no guide can be built", chat)

    P.step("a learned craft has no Guide me button")
    P.click(detail.back)
    local known
    for _, r in ipairs(page.rows) do if not r.unlearned and r.who then known = r break end end
    if P.expect(known, "a learned craft is listed") then
      local kRow = rowOf(P, page.clist, function(d) return d == known end)
      if P.expect(kRow, "its row is on screen") then
        P.click(kRow)
        P.expect(detail.frame:IsVisible() and not detail.guideButton:IsVisible(), "its detail has no Guide me")
        P.click(detail.back)
      end
    end

    P.step("Polestar goes away: the detail loses the button again")
    P.game("Polestar is gone", function() Polestar = nil end)
    uRow = rowOf(P, page.clist, function(d) return d.unlearned and d.learn and d.learn.recipeItem == ALCH end)
    P.click(uRow)
    P.expect(not detail.guideButton:IsVisible(), "without Polestar the unlearned craft's detail has no Guide me")
  end,
}
