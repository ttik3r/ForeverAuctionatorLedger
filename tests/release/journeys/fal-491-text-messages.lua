-- Shorter, consistent text for shopping lists, Goblinomics and /fal help (FAL-491): a shopping list says what it did once,
-- in chat and not in the window; Goblinomics mode has one explanation wherever it is explained; the usage list is one
-- command per line without the old names (which still work); and the hints that told the obvious are gone.
local function chatFrom(P, mark)
  local out = {}
  for i = mark + 1, #P.PG.chat do out[#out + 1] = P.Ids.plain(P.PG.chat[i]) end
  return out
end

local function count(lines, pat, plainFind)
  local n = 0
  for _, l in ipairs(lines) do if l:find(pat, 1, plainFind ~= false) then n = n + 1 end end
  return n
end

local function tipText(P)
  local out = {}
  for _, l in ipairs(GameTooltip._lines or {}) do out[#out + 1] = P.Ids.plain(l.text or "") end
  return table.concat(out, "\n")
end

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

return {
{
  name = "fal-491-text-messages",
  title = "A player adds to a shopping list, switches Goblinomics mode and asks for /fal usage and every message is short, once and in chat",
  covers = { "fal-491-text-messages", "fal-crate-list-crates", "fal-list-name-capitals" },
  features = { "Commands and bug reports", "Goblinomics tools", "Selling" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local L = A.L

    P.step("an unknown /fal command prints one command per line, without the old names")
    local mark = #P.PG.chat
    P.slash("/fal release-test-unknown-command")
    local lines = chatFrom(P, mark)
    local usage = {}
    for _, l in ipairs(lines) do if l:find("^AHLedger: /fal") then usage[#usage + 1] = l end end
    P.expect(#usage >= 30, "the usage is a long list of lines", tostring(#usage))
    for _, l in ipairs(usage) do
      local _, n = l:gsub("/fal ", "")
      P.expect(l:find("^AHLedger: /fal[: ]") ~= nil and n <= 3, "a usage line starts with its command", l)
      P.expect(not l:find("old name", 1, true) and not l:find(" | ", 1, true), "and has no old names or crammed alternatives", l)
    end
    for _, cmd in ipairs({ "/fal ledger, activity", "/fal goldmaking, plan", "/fal pro [on|off]", "/fal shopping", "/fal help:", "/fal bug" }) do
      P.expect(count(usage, cmd) == 1, "the usage has '" .. cmd .. "' once")
    end
    P.step("the old names still work")
    P.slash("/fal desk")
    P.eq(P.view().page, "ledger", "/fal desk still opens the Ledger")
    P.slash("/fal sniper")
    P.eq(P.view().page, "goldmaking", "/fal sniper still opens the Goblinomics tools")

    P.step("Goblinomics mode has one explanation and a short chat line")
    local ABOUT = A.Mode.ABOUT
    mark = #P.PG.chat
    P.slash("/fal pro off")
    P.expect(count(chatFrom(P, mark), "AHLedger: Goblinomics off") == 1, "/fal pro off says Goblinomics off, once")
    P.slash("/fal pro on")
    P.expect(count(chatFrom(P, mark), "AHLedger: Goblinomics on") == 1, "/fal pro on says Goblinomics on, once")
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.general)
    local text = P.text():gsub("\n", " ")
    P.expect(text:find(ABOUT, 1, true), "Settings explains Goblinomics mode with the one sentence", ABOUT)
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    P.hover(panel.gob)
    P.expect(("\n" .. tipText(P) .. "\n"):find("\n" .. ABOUT .. "\n", 1, true), "the AH panel's switch says the same sentence", tipText(P))
    P.unhover()
    P.ah(false)
    P.escape()

    P.step("a shopping list says what it did once, in chat, not in the window")
    local api = Auctionator.API.v1
    local writes = 0
    P.game("Auctionator counts the list writes", function()
      local create = api.CreateShoppingList
      api.CreateShoppingList = function(...) writes = writes + 1; return create(...) end
    end)
    P.open("vendor")
    P.wait(3)
    local row = rowOf(P, P.view().pages.goldmaking.vd.list, function(d) return d.kind == "under" and d.itemID and d.name end)
    if P.expect(row, "Vendor lists a deal to add") then
      local name = row.data.itemName
      mark = #P.PG.chat
      P.shiftClick(row)
      local added = chatFrom(P, mark)
      P.eq(count(added, "AHLedger: Added " .. name .. ' to "' .. A.VendorDeals.LIST_NAME .. '"'), 1,
        "chat says Added <item> to \"<list>\", once (" .. table.concat(added, " / ") .. ")")
      P.eq(count(added, "Added"), 1, "and nothing else about it in chat")
      P.notSee("Added " .. name, "the window does not repeat it")
      P.notSee("added to the Auctionator shopping list")
      P.notSee("to the shopping list")
    end
    P.ah(true)
    local ap = A.UI.AHPanelFrame()
    for _, tab in ipairs(ap.tabs) do
      if tab.key == "vendor" and tab:IsVisible() then P.click(tab) end
    end
    P.wait(3)
    if P.expect(ap.listBtn and ap.listBtn:IsEnabled(), "the Vendor tab has a list button to press") then
      mark = #P.PG.chat
      P.click(ap.listBtn)
      local msg = chatFrom(P, mark)
      P.eq(count(msg, 'AHLedger: Auctionator List "' .. A.VendorDeals.LIST_NAME .. '": '), 1, "the list button says what it did once, in chat (" .. table.concat(msg, " / ") .. ")")
      local mine = 0
      for _, l in ipairs(msg) do
        if l:find('^AHLedger: ') and l:find('Auctionator List "' .. A.VendorDeals.LIST_NAME:gsub("%p", "%%%0") .. '": %d+ items') then mine = mine + 1 end
      end
      P.eq(mine, 1, "and says it with its item count")
    end
    for _, tab in ipairs(ap.tabs) do
      if tab.key == "crates" and tab:IsVisible() then P.click(tab) end
    end
    P.wait(3)
    -- The Crates tab has no whole-page list button: a Shift-click on a crate row builds its list, the crate then its fill.
    P.expect(not ap.listBtn:IsVisible(), "the Crates tab has no list button")
    local row
    for _, r in ipairs(ap.rows) do if not row and r:IsVisible() and r.e and r.e.specs then row = r end end
    if P.expect(row, "the Crates tab lists a crate row") then
      mark = #P.PG.chat
      P.shiftClick(row)
      local list = P.PG.data.shoppingLists[A.Favor.CRATE_LIST] or {}
      P.expect(#list >= 2 and tostring(list[1]):find("Waylaid Crate", 1, true), "the crate's list holds the crate first, then its fill (" .. #list .. " entries)")
      local ours = 0
      for _, l in ipairs(chatFrom(P, mark)) do if l:find("^AHLedger: Added ") then ours = ours + 1 end end
      P.eq(ours, 1, "and says what it added once, in chat")
    end
    P.ah(false)
    P.escape()

    P.step("hints that told the obvious are gone")
    P.open("plan")
    P.wait(3)
    P.notSee("Select an action to see why it is here.")
    P.slash("/fal setup")
    P.notSee("Click a card, or press its number")
    P.notSee("Click a name, or press its number")
    P.notSee("Click a tile to switch it")
    P.click(L["Skip setup"])
    P.open("stats")
    local st = P.view().pages.stats
    P.click(st.rows.categories)
    P.notSee("Click a category to show or hide its subcategories.")
    P.click(st.rows.capital)
    P.notSee("click a header to sort")
    P.open("ledger")
    local lp = P.view().pages.ledger
    for _, r in ipairs({ lp.recentRows[1], lp.sourceRows[1] }) do
      P.hover(r)
      P.expect(not tipText(P):find("show its details", 1, true), "a row's tooltip no longer says 'show its details'", tipText(P))
      P.unhover()
    end
  end,
},
{
  name = "fal-491-goblin-pointer",
  title = "A player who has not used Goblinomics sees a short pointer at the logo",
  covers = {},
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    P.game("the player has not used Goblinomics yet", function()
      P.A.UI.Settings().goblinHintSeen = nil
      P.A.Mode.Notify()
    end)
    P.open("ledger")
    local hint = P.window().gobHint
    P.expect(hint and hint:IsShown(), "the first-run pointer shows by the logo")
    P.eq(hint and hint.text:GetText(), "<--- Goblinomics", "and it reads <--- Goblinomics")
    P.notSee("click me for Goblinomics mode")
    P.look("the Goblinomics pointer")
  end,
},
}
