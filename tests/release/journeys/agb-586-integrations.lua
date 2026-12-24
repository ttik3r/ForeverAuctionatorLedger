-- A player opens Settings > Your data > Integrations: all seven addons are listed with what the Ledger uses each for and
-- whether it is loaded, disabled or not installed (the status follows the addons as they are enabled or removed); each
-- row's buttons open the Ledger settings that work with it; Use SkillUp Forever and Use Polestar stop the Ledger reading
-- the addon (Can learn goes back to estimates, Guide me leaves the recipe menu) and back on bring it back.
-- The other addons are mocked through the client's addon API (loaded, disabled, missing) and SkillUp's and Polestar's own API.
local TRAINER = 12055 -- Tailoring trainer recipe: SkillUp knows the real skill, the game data only an estimate (8483 has its
-- skill in the game data since the EG Link trainer data, AGB-625)
local ENTRY = "Guide me to its source (Polestar)"

local function rowOf(P, list, pred)
  list:ScrollTo(pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f, d end
  end
end
local function colOf(list, key)
  for i, c in ipairs(list.columns) do if c.key == key then return i end end
end
local function labels(P)
  local out = {}
  for _, e in ipairs(P.menu()) do out[#out + 1] = e.label end
  return table.concat(out, " | ")
end

return {
  name = "agb-586-integrations",
  title = "A player reads Settings > Your data > Integrations, follows each addon's links and unticks Use SkillUp Forever and Use Polestar",
  covers = { "agb-586-integrations-list", "agb-598-integration-settings" },
  features = { "Setup, profiles and settings" },
  boot = { pro = true },
  run = function(P)
    local A, PG = P.A, P.PG
    local L = A.L
    local info = {} -- addon folder -> reason the client gives for it ("DISABLED"), else it is missing
    local getInfo0 = C_AddOns.GetAddOnInfo
    local skillUp = { req = { [TRAINER] = { skill = 185, source = "trainer", trainerFee = 5000 } } }
    local function installSkillUp()
      SkillUpForever = { API = {
        version = 1,
        RecipeRequirement = function(spell) return skillUp.req[spell], skillUp.req[spell] == nil and "none" or nil end,
        RecipeSkill = function(spell) return nil, "none" end,
        Subscribe = function() return function() end end,
      } }
      A.SkillUp.Reset()
      A.Data.Changed()
    end
    local polestar = { built = {} }
    local function installPolestar()
      Polestar = {
        API = { version = 1 },
        Lookup = { BuildGuide = function(kind, id) polestar.built[#polestar.built + 1] = id; return { id = "recipe:" .. id } end },
        RegisterGuide = function() return true end,
        Engine = { SetGuide = function() return true end },
      }
    end

    P.game("Auctionator, SkillUp Forever, Polestar and Baganator are loaded, BetterBags is disabled, Bagnon and EllesmereUI are not installed", function()
      C_AddOns.GetAddOnInfo = function(name)
        if info[name] then return name, name, "", false, info[name] end
        return nil, nil, nil, false, "MISSING"
      end
      PG.loaded.Auctionator, PG.loaded.SkillUpForever, PG.loaded.Polestar, PG.loaded.Baganator = true, true, true, true
      info.BetterBags = "DISABLED"
      installSkillUp()
      installPolestar()
    end)

    -- the state text at the right of an addon's heading
    local function state(page, key) local a = page.addons[key]; return a and a[2]:GetText() end
    -- a link button of an addon's row, by its text
    local function link(page, key, text)
      for i = 3, #(page.addons[key] or {}) do
        local b = page.addons[key][i]
        if b:IsShown() and b:GetText() == text then return b end
      end
    end
    -- Leaves Settings for another page and comes back to the Integrations card, as a player reopens it.
    local function reopen()
      P.open("activity")
      P.open("settings")
      return P.settingsCard("yours", "integrations")
    end

    P.step("the Integrations card lists all seven addons, what each is used for and its state")
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("yours", "integrations")
    for _, name in ipairs({ "Auctionator", "SkillUp Forever", "Polestar", "Baganator", "BetterBags", "Bagnon", "EllesmereUI" }) do
      P.see(name)
    end
    for _, use in ipairs({
      "Required. Prices, price history and Auctionator Lists.",
      "Optional. Trainer skill levels and fees, skill-up colours, what your alts know and the reagents of your tracked routes.",
      "Optional. Keeps items your quests and guide still need off the sell lists; Guide me sets its arrow to a recipe's source or a map point.",
      "Optional. Sell badges on its item buttons, and its categories for the mail helper.",
      "Optional. Its rules for the mail helper.",
      "Optional. The Auctionator Goblin windows take its font, accent colour and panel tone.",
    }) do
      P.see(L[use], "the use line is missing: " .. use)
    end
    for _, key in ipairs({ "auctionator", "skillup", "polestar", "baganator" }) do
      P.expect((state(page, key) or ""):find("^Loaded"), key .. " reads Loaded", state(page, key))
    end
    P.eq(state(page, "betterbags"), "Disabled", "a disabled BetterBags reads Disabled")
    P.eq(state(page, "bagnon"), "Not installed", "a missing Bagnon reads Not installed")
    P.eq(state(page, "ellesmere"), "Not installed", "a missing EllesmereUI reads Not installed")
    P.look("Integrations card")

    P.step("the status follows the addons: enabled, disabled and removed")
    P.game("Baganator is disabled, Bagnon is enabled and loaded, EllesmereUI is installed but off, Polestar is removed", function()
      info.Baganator, PG.loaded.Baganator = "DISABLED", false
      PG.loaded.Bagnon = true
      info.EllesmereUI = "DISABLED"
      PG.loaded.Polestar = false
      Polestar = nil
    end)
    reopen()
    P.eq(state(page, "baganator"), "Disabled", "Baganator now reads Disabled")
    P.expect((state(page, "bagnon") or ""):find("^Loaded"), "Bagnon now reads Loaded", state(page, "bagnon"))
    P.eq(state(page, "ellesmere"), "Disabled", "EllesmereUI now reads Disabled")
    P.eq(state(page, "polestar"), "Not installed", "a removed Polestar reads Not installed")
    P.game("the addons are back as they were", function()
      info.Baganator, PG.loaded.Baganator = nil, true
      PG.loaded.Bagnon = false
      info.EllesmereUI = nil
      PG.loaded.Polestar = true
      installPolestar()
    end)
    reopen()
    P.expect((state(page, "baganator") or ""):find("^Loaded"), "Baganator reads Loaded again", state(page, "baganator"))
    P.eq(state(page, "bagnon"), "Not installed", "Bagnon reads Not installed again")
    P.eq(state(page, "polestar") and state(page, "polestar"):find("^Loaded") ~= nil, true, "Polestar reads Loaded again")

    P.step("each row opens the Ledger settings that work with it")
    P.eq(#page.addons.auctionator, 2, "Auctionator has no settings link")
    P.eq(#page.addons.skillup, 2, "SkillUp Forever has no settings link")
    P.eq(#page.addons.polestar, 2, "Polestar has no settings link")
    local function follow(key, text, section, card, control)
      P.settingsCard("yours", "integrations")
      local b = link(page, key, text)
      if not P.expect(b, key .. " has a " .. text .. " link") then return end
      P.settingsReach(b)
      P.click(b)
      P.eq(page.section, section, key .. " > " .. text .. " opens " .. section)
      P.expect(page.cards[card] and page.cards[card].frame:IsVisible(), key .. " > " .. text .. " shows the " .. card .. " card")
      P.expect(page.keys[control] and page.keys[control].control:IsVisible(), key .. " > " .. text .. " reaches the " .. control .. " setting")
    end
    for _, key in ipairs({ "baganator", "betterbags" }) do
      follow(key, L["Bag badges"], "bags", "bags", "bagBadges")
      follow(key, L["Mail helper"], "mail", "mailhelper", "mailRoutes")
    end
    P.eq(link(page, "bagnon", L["Bag badges"]), nil, "Bagnon has no bag badges link")
    follow("bagnon", L["Mail helper"], "mail", "mailhelper", "mailRoutes")
    follow("ellesmere", L["Look"], "everyday", "look", "skin")
    P.look("Look, reached from EllesmereUI")

    P.step("Crafts > Can learn with SkillUp Forever and Polestar loaded")
    P.open("crafts")
    local crafts = P.view().pages.goldmaking
    P.click(crafts.learnButton)
    local learn = crafts.learn
    local list = learn.list
    P.click(learn.allChip)
    P.choose(learn.profButton, "Tailoring")
    local function skillCell()
      list:ScrollTo(function(d) return d.spell == TRAINER end)
      P.wait(0.2)
      local row = rowOf(P, list, function(d) return d.spell == TRAINER end)
      if not P.expect(row, "the Tailoring trainer recipe is listed") then return end
      return P.Ids.plain(row.cells[colOf(list, "skill")].fs:GetText() or "")
    end
    local function menuHasGuide()
      local row = rowOf(P, list, function(d) return not d.childOf and type(d.itemID) == "number" end)
      if not P.expect(row, "a recipe row with an item is listed") then return end
      P.rightClick(row)
      local has = labels(P):find(ENTRY, 1, true) ~= nil
      P.escape()
      return has
    end
    P.eq(skillCell(), "185", "SkillUp's real skill is shown, not an estimate")
    P.eq(menuHasGuide(), true, "the recipe menu offers Guide me")
    P.eq(A.Polestar.CanGuide(), true, "Polestar can guide")

    P.step("Use SkillUp Forever and Use Polestar are on, and unticking each is saved")
    P.open("settings")
    P.settingsCard("yours", "integrations")
    for _, key in ipairs({ "useSkillUp", "usePolestar" }) do
      local cb = page.keys[key] and page.keys[key].control
      if P.expect(cb, key .. " is on the card") then
        P.eq(cb:GetChecked(), true, key .. " starts on")
        P.eq(P.db().settings[key], nil, key .. " is not stored while on")
      end
    end
    P.see(L["Use SkillUp Forever"])
    P.see(L["Use Polestar"])
    for _, key in ipairs({ "useSkillUp", "usePolestar" }) do
      P.settingsReach(page.keys[key].control)
      local tip = P.hover(page.keys[key].control)
      P.expect(tip and tip:gsub("%s+", " "):find("Off: Auctionator Goblin reads nothing from it, as if it were not installed.", 1, true), key .. "'s tooltip says what off does", tip)
      P.unhover()
    end
    P.settingsReach(page.keys.useSkillUp.control)
    P.click(page.keys.useSkillUp.control)
    P.eq(P.db().settings.useSkillUp, false, "Use SkillUp Forever off is saved")
    P.eq(P.db().settings.usePolestar, nil, "Use Polestar is untouched")
    P.eq(A.SkillUp.Available(), false, "the Ledger reads nothing from SkillUp Forever")
    P.expect(SkillUpForever ~= nil, "SkillUp Forever itself keeps running")
    P.expect((state(page, "skillup") or ""):find("^Loaded"), "the addon still reads Loaded", state(page, "skillup"))
    P.open("crafts")
    P.expect((skillCell() or ""):find("^~"), "Can learn shows an estimate again, with SkillUp off", skillCell())
    P.eq(menuHasGuide(), true, "Guide me is still offered, Polestar is on")

    P.step("unticking Use Polestar takes Guide me out of the recipe menu")
    P.open("settings")
    P.settingsCard("yours", "integrations")
    P.settingsReach(page.keys.usePolestar.control)
    P.click(page.keys.usePolestar.control)
    P.eq(P.db().settings.usePolestar, false, "Use Polestar off is saved")
    P.eq(A.Polestar.Loaded(), false, "the Ledger reads nothing from Polestar")
    P.eq(A.Polestar.CanGuide(), false, "Polestar can no longer guide through the Ledger")
    P.expect(Polestar ~= nil, "Polestar itself keeps running")
    P.open("crafts")
    P.eq(menuHasGuide(), false, "the recipe menu has no Guide me")

    P.step("ticking them again brings both back")
    P.open("settings")
    P.settingsCard("yours", "integrations")
    for _, key in ipairs({ "useSkillUp", "usePolestar" }) do
      P.settingsReach(page.keys[key].control)
      P.click(page.keys[key].control)
      P.eq(P.db().settings[key], nil, key .. " on again clears the stored false")
    end
    P.open("crafts")
    P.eq(skillCell(), "185", "SkillUp's real skill is back")
    P.eq(menuHasGuide(), true, "Guide me is back in the recipe menu")
    P.game("the real addon list is back", function() C_AddOns.GetAddOnInfo = getInfo0 end)
  end,
}
