-- AGB-644: a player whose Forever Profiteer 0.9.0 synced its ledger from another computer imports it from Settings >
-- Your data > Export, import and backups: the synced sale keeps an AH cut, gold between their own characters is a
-- transfer, XE day totals are skipped and counted in chat; after Profiteer updates a purchase and folds more loot, a
-- second press adds nothing.
local WHO = "Journey Smith-CAMWOWUS2Realm1PvE"
local ITEM = "Release Synced Cloth"
local BOUGHT = "Release Settled Cloth"

local function backupPage(P)
  P.open("settings")
  local page = P.view().pages.settings
  P.settingsData("backup")
  return page
end

-- Scrolls the page until the button labelled `label` shows; its target.
local function reach(P, page, label)
  local target = { text = P.A.L[label], within = page.scroll }
  local scroll = page.scroll
  while not P.has(target) do
    local before = scroll:GetVerticalScroll()
    P.wheel(scroll, -4)
    if scroll:GetVerticalScroll() == before then break end
  end
  return target
end

local function import(P, page)
  P.click(reach(P, page, "Import Forever Profiteer history"))
  for _ = 1, 20 do
    if not P.A.ProfiteerImport.running then break end
    P.wait(0.5)
  end
  P.expect(not P.A.ProfiteerImport.running, "the import finishes")
end

local function chatSince(P, mark, text)
  for i = mark + 1, #P.PG.chat do
    if P.PG.chat[i]:find(text, 1, true) then return true end
  end
  return false
end

local function count(list, pred)
  local n = 0
  for _, r in ipairs(list) do if pred(r) then n = n + 1 end end
  return n
end

return {
  name = "agb-644-profiteer-sync",
  title = "A player imports a Forever Profiteer ledger synced from another computer, then imports again after Profiteer updated it",
  covers = { "agb-644-profiteer-sync" },
  features = { "Backups, imports and exports" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local now = time()
    local ledger

    P.game("Forever Profiteer 0.9.0 holds synced entries, an XE day total, a live purchase and fresh loot", function()
      ledger = { chars = { [WHO] = { faction = "Alliance" } }, tx = {
        { type = "deposit", t = now - 7200, char = WHO, amount = 20, itemID = 90013, name = ITEM, qty = 5, synced = true },
        { type = "sale", t = now - 3600, char = WHO, amount = 400, itemID = 90013, name = ITEM, qty = 5, refund = 20,
          synced = true },
        { type = "mailout", t = now - 3000, char = WHO, amount = 50000, own = true, synced = true },
        { type = "loot", t = now - 86400 * 40, char = WHO, amount = 9000, n = 60, note = "mob, day total", xe = true },
        { type = "buy", t = now - 2400, char = WHO, amount = 860, itemID = 90014, name = BOUGHT, qty = 8,
          tiers = { { 100, 5 }, { 120, 3 } }, await = 8 },
        { type = "loot", t = now - 300, char = WHO, amount = 40, n = 2 },
      } }
      ForeverProfiteerDB = { ledger = ledger }
      A.Data.Changed()
    end)

    P.step("Import Forever Profiteer history brings in the synced sale with its AH cut and the mail as a transfer")
    local page = backupPage(P)
    local mark = #P.PG.chat
    import(P, page)
    local db = P.db()
    local sale
    for _, s in ipairs(db.sales) do if s.itemName == ITEM then sale = s end end
    P.expect(sale ~= nil and (sale.cut or 0) > 0, "the synced sale has an AH cut, not 0")
    P.expect(sale ~= nil and sale.gross - sale.cut == 380, "the synced sale keeps what reached the mail")
    P.eq(count(db.other, function(o) return o.src == "profiteer" and A.Other.Kind(o) == "transfer" end), 1,
      "the gold mailed to an own character is a transfer")
    P.eq(count(db.purchases, function(r) return r.itemName == BOUGHT end), 2, "the purchase comes in at its two prices")
    P.eq(count(db.other, function(o) return o.src == "profiteer" and o.kind == "loot" end), 0,
      "loot Profiteer can still add to waits, and the XE day total is skipped")
    P.expect(chatSince(P, mark, A.L["Skipped %d day totals from XE (a sum per day, not single entries)."]:format(1)),
      "chat says the XE day total was skipped")
    P.look("after the synced Profiteer import")

    P.game("Profiteer settles the purchase at what was paid and folds more loot in", function()
      local buy, loot = ledger.tx[5], ledger.tx[6]
      buy.amount, buy.tiers = 850, nil
      loot.amount, loot.n = 95, 4
    end)

    P.step("a second press adds nothing")
    local after = A.DB.Counts(P.db()).total
    import(P, page)
    P.eq(A.DB.Counts(P.db()).total, after, "no record is added")
    P.eq(count(P.db().purchases, function(r) return r.itemName == BOUGHT end), 2, "still the one purchase")

    P.game("Forever Profiteer is disabled again", function() ForeverProfiteerDB = nil; A.Data.Changed() end)
  end,
}
