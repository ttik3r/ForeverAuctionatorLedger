-- The Services price list's tip modes and the Trade message window (FAL-620): each row's tip is Average, Gold (an
-- amount typed in a box that shows an example), Free (the mats alone) or Their choice (tips welcome); the chat icon beside
-- the (?) opens the message Post to Trade sends, with the player's own wording. Nothing is sent but by Post to Trade.

-- The row of a window list (a Lists.lua list: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

return {
  name = "fal-620-tip-modes",
  title = "A player prices two enchants Gold, Free and Their choice, reads the Trade message and rewords it, then posts",
  covers = { "fal-620-tip-modes" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local Sv = A.Services
    local view = P.view()
    local me = A.Util.Char()
    local sent = {}
    local MINOR, BRACER = 7443, 7418 -- two enchants the player knows

    P.game("the player knows two enchants; materials have a price; the player is in a city, and chat sends are recorded", function()
      local db = P.db()
      db.other, db.enchants, db.knownRecipes = {}, nil, { [me] = { [MINOR] = true, [BRACER] = true } }
      db.settings.serviceTips, db.settings.serviceTipMode, db.settings.servicePostTemplate = nil, nil, nil
      Sv.Remember(db, BRACER, { reagentSlotSchematics = { { reagents = { { itemID = 10940 } }, quantityRequired = 1 } } },
        "Enchant Bracer - Minor Health", me)
      local function price(id) return (id == 10938 and 300) or (id == 10940 and 150) or nil end
      A.Market.FairPrice, A.History.HomePrice = price, price
      GetChannelList = function() return 1, "General - Stormwind City", false, 2, "Trade - City", false end
      GetChannelName = function(name) return name == "Trade - City" and 2 or 0 end
      local function record(text, kind, _, target) sent[#sent + 1] = { text = text, kind = kind, target = target } end
      SendChatMessage = record
      if C_ChatInfo then C_ChatInfo.SendChatMessage = record end
      A.Data.Changed()
    end)

    P.step("the Enchanting page: both rows are Average, with no box, and the chat icon sits beside the (?)")
    P.open("helpers")
    local hp = view.pages.helpers
    local sv = hp.instances.services
    P.click(sv.pageTabs.enchant)
    local col = {}
    for i, c in ipairs(sv.enchants.columns) do col[c.key] = i end
    local function row(id) return rowOf(P, sv.enchants, function(d) return d.spellID == id end) end
    local function charge(id) return P.Ids.plain(row(id).cells[col.charge].fs:GetText() or "") end
    if not P.expect(row(MINOR) and row(BRACER), "both enchants are in the price list") then return end
    P.eq(row(MINOR).data.mode, "avg", "a new row is on Average")
    P.eq(row(MINOR).cells[col.tip].dd.frame.fs:GetText(), "Average", "its menu says Average")
    P.expect(not row(MINOR).cells[col.tip].edit:IsVisible(), "Average has no tip box")
    P.expect(hp.helpButton:GetRight() <= sv.msgButton:GetLeft() + 0.5 and sv.msgButton:GetRight() <= hp.popButton:GetLeft() + 0.5,
      "the chat icon sits between the (?) and Pop out")
    local tip = P.hover(sv.msgButton)
    P.expect(tip and tip:find("Trade message: preview and edit", 1, true), "its tooltip names the Trade message window", tip)
    P.unhover()

    P.step("Gold: the box appears with an example amount that differs from row to row")
    P.choose(row(MINOR).cells[col.tip].dd.frame, "Gold")
    P.choose(row(BRACER).cells[col.tip].dd.frame, "Gold")
    local hint1 = row(MINOR).cells[col.tip].edit.edit.placeholder
    local hint2 = row(BRACER).cells[col.tip].edit.edit.placeholder
    P.expect(hint1:IsVisible() and hint2:IsVisible() and hint1:GetText() ~= hint2:GetText(),
      "the two empty boxes show different examples", hint1:GetText() .. " / " .. hint2:GetText())
    P.look("Services price list on Gold")
    P.type(row(MINOR).cells[col.tip].edit.edit, "1g", { enter = true })
    P.eq(row(MINOR).data.charge, 10300, "1g and the mats of 3s")
    P.eq(P.db().settings.serviceTips[MINOR], 10000, "the Gold amount is saved as copper")

    P.step("Free and Their choice: the charge and what Post to Trade says")
    P.choose(row(MINOR).cells[col.tip].dd.frame, "Free")
    P.eq(charge(MINOR), P.Ids.plain(A.Util.CoinsShort(300)), "Free: the charge is the mats")
    P.expect(not row(MINOR).cells[col.tip].edit:IsVisible(), "Free has no box")
    P.choose(row(BRACER).cells[col.tip].dd.frame, "Their choice")
    P.expect(charge(BRACER):find("+ tip", 1, true), "Their choice: the mats and a + tip marker", charge(BRACER))
    P.click(row(MINOR).cells[col.post].btn)
    P.click(row(BRACER).cells[col.post].btn)
    local post = P.hover(sv.postButton)
    P.expect(post and post:find("(mats only)", 1, true) and post:find("+ tips welcome", 1, true),
      "the Post to Trade tooltip shows both rows", post)
    P.unhover()
    P.look("Services price list on Free and Their choice")

    P.step("the chat icon opens the Trade message: the exact message, its length, and the page's wording")
    P.click(sv.msgButton)
    local dlg = _G.FALServicesMessage
    if not P.expect(dlg and dlg:IsShown(), "the Trade message window opens") then return end
    local shown = P.Ids.plain(dlg.preview:GetText() or "")
    P.expect(shown:find("^Enchants: ") and shown:find("(mats only)", 1, true), "the preview is the message", shown)
    P.eq(P.Ids.plain(dlg.count:GetText() or ""), #shown .. " / " .. Sv.MAX_POST .. " bytes", "its length against the chat limit")
    P.look("Trade message window", { dlg })
    P.type(dlg.edit.edit, "WTS enchants {list} /w me")
    local typed = P.Ids.plain(dlg.preview:GetText() or "")
    P.expect(typed:find("^WTS enchants ") and typed:find(" /w me$"), "the preview follows the wording as it is typed", typed)
    P.eq(#sent, 0, "the window sends nothing")
    P.look("Trade message window, own wording", { dlg })
    P.click(dlg.closeButton)

    P.step("Post to Trade sends the previewed message, once, to the Trade channel")
    P.click(sv.postButton)
    P.eq(#sent, 1, "one press sends one message")
    P.eq(sent[1] and sent[1].text, typed, "the message is the preview")
    P.eq(sent[1] and sent[1].target, 2, "to the Trade channel")

    P.step("Reset to default brings the page's own wording back")
    P.click(sv.msgButton)
    P.click(dlg.reset)
    P.eq(dlg.edit.edit:GetText(), "Enchants: {list}", "the default wording")
    P.expect(not (P.db().settings.servicePostTemplate or {}).enchant, "nothing is kept for the page")

    P.step("with the window open, ticking a row changes the preview, and Post to Trade sends exactly it")
    dlg:ClearAllPoints(); dlg:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    local name = row(MINOR).data.name
    P.expect(P.Ids.plain(dlg.preview:GetText() or ""):find(name, 1, true), "the ticked row is in the preview")
    P.click(row(MINOR).cells[col.post].btn)
    local without = P.Ids.plain(dlg.preview:GetText() or "")
    P.expect(not without:find(name, 1, true), "unticking takes it out of the open preview", without)
    local before = #sent
    P.click(sv.postButton)
    P.eq(sent[before + 1] and sent[before + 1].text, without, "Post to Trade sends what the preview shows")
    P.click(row(MINOR).cells[col.post].btn)
    P.expect(P.Ids.plain(dlg.preview:GetText() or ""):find(name, 1, true), "ticking it again puts it back")
    dlg:ClearAllPoints(); dlg:SetPoint("CENTER")
    P.click(dlg.closeButton)

    P.step("Overview posts nothing, so it has no chat icon; Enchanting brings it back")
    P.click(sv.pageTabs.overview)
    P.expect(not sv.msgButton:IsVisible(), "Overview has no chat icon")
    P.click(sv.pageTabs.enchant)
    P.expect(sv.msgButton:IsVisible(), "Enchanting has it again")

    P.step("Pop out has its own chat icon at the right end of its row")
    P.click(hp.popButton)
    local hw = A.UI.HelperWindow("services")
    P.expect(hw and hw.inst and hw.inst.msgButton:IsVisible(), "the Services window shows the chat icon on Enchanting")
    if hw and hw.inst then
      P.click(hw.inst.msgButton)
      P.expect(dlg:IsShown() and dlg.inst == hw.inst, "it opens the same window on that helper")
      P.look("Trade message window from the Services window", { dlg })
      P.click(dlg.closeButton)
    end
    P.escape()
  end,
}
