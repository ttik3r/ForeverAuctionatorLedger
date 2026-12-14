-- Shorter text in Settings, the AH panel, the mail helper and the empty lists (FAL-508): each line says one fact, the old
-- longer wording is nowhere, and the mail button is Take gold.
local function walkText(P, f, out)
  if f:IsShown() == false then return out end
  for _, r in ipairs({ f:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" and r:GetText() then out[#out + 1] = P.Ids.plain(r:GetText()) end
  end
  for _, c in ipairs({ f:GetChildren() }) do walkText(P, c, out) end
  return out
end

local function tipText(P)
  local out = {}
  for _, l in ipairs(GameTooltip._lines or {}) do out[#out + 1] = P.Ids.plain(l.text or "") end
  return table.concat(out, "\n")
end

-- Every Settings section and tab, one after the other: what the player reads there.
local function allSettings(P)
  P.open("settings")
  local page = P.view().pages.settings
  local keys, all = {}, {}
  for k, r in pairs(page.rows) do if type(r) == "table" and r.IsVisible then keys[#keys + 1] = k end end
  table.sort(keys)
  for _, sec in ipairs(keys) do
    P.click(page.rows[sec])
    all[#all + 1] = P.text()
    local bar = page.tabBars[page.section]
    if bar then
      local ks = {}
      for key in pairs(bar.buttons) do ks[#ks + 1] = key end
      table.sort(ks)
      for _, key in ipairs(ks) do P.settingsTab(key); all[#all + 1] = P.text() end
    end
  end
  return table.concat(all, "\n")
end

local function has(text, s) return text:find(s, 1, true) ~= nil end

return {
{
  name = "fal-508-text-settings-ah",
  title = "A player reads Settings, the AH panel tabs, the empty tool lists and the mail button and every line is short, with Take gold as the mail button",
  covers = { "fal-508-text-settings-ah" },
  features = { "Setup, profiles and settings", "Selling", "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A

    P.step("Settings: labels and notes say one thing, old wording is gone")
    local text = allSettings(P)
    for _, s in ipairs({
      "Take gold button beside the Inbox", "Back beside the mail frame", "Sniper budget", "Min profit", "Deals searched per scan",
      "Post hint from your own results", "My list: max price age", "Show low-trust listings",
      "Never suggested for sale.", "Hidden from tool lists and advice.", "Records and settings as one text",
      "Merges or replaces, after a safety copy", "Each profile has its own settings.", "Records, prices and My list are shared.",
    }) do
      P.expect(has(text, s), "Settings shows '" .. s .. "'")
    end
    for _, s in ipairs({
      "Gold only", "Gold Only Open", "Buy list budget", "Recommendations searched per scan", "Show low-trust (risky) listings",
      "Min profit per craft", "My list: max Auctionator price age", "Post hint: prices from your own results",
      "Kept items are never suggested for sale.", "Ignored items are hidden from tool lists and advice.",
      "Records and settings as one copyable text", "Puts the Gold only button back beside the mail frame",
      "Puts the panel back beside the mail frame.", "Records, prices and the snipe list are shared.",
      "Same value as the control on the Crafts page.", "These settings do nothing.",
    }) do
      P.expect(not has(text, s), "Settings no longer says '" .. s .. "'")
    end

    P.step("the AH panel's side tabs name what they list")
    P.open("ledger")
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    local want = {
      recent = "Sales, buys, postings", undercut = "Open postings", bags = "Sell advice", plan = "Buys and crafts",
      snipe = "Below market value",
    }
    local seen = 0
    for _, tab in ipairs(panel.tabs) do
      local w = want[tab.key]
      if w and tab:IsVisible() then
        seen = seen + 1
        P.hover(tab)
        P.expect(GameTooltip:IsShown() and has(tipText(P), w), "the " .. tab.key .. " tab says '" .. w .. "'", tipText(P))
        P.unhover()
      end
    end
    P.eq(seen, 5, "all five side tabs were hovered")
    for _, tab in ipairs(panel.tabs) do
      if tab:IsVisible() and tab.key == "undercut" then
        P.click(tab)
        local hover = P.hover(panel.cancelBtn) or ""
        P.expect(has(hover, "Scan first"), "Cancel undercut before a scan says 'Scan first'", hover)
        P.unhover()
      end
    end
    P.ah(false)
    P.escape()

    P.step("a Sniper listing's trust checks say one fact each")
    P.ah(true)
    for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" and tab:IsVisible() then P.click(tab); break end end
    P.click(panel.scanBtn)
    P.wait(1)
    P.click(panel.open)
    P.open("snipe")
    local sp = P.view().pages.goldmaking
    local hit
    for _, c in ipairs(P.all({ kind = "Button", within = sp.rlist.frame })) do
      if c.f.data and c.f.data.rank == 1 and c.f.data.commodity then hit = c.f end
    end
    if P.expect(hit, "the scan ranked a listing first") then
      P.click(hit)
      local checks = {}
      for i = 1, sp.detail.nChecks or 0 do checks[#checks + 1] = P.Ids.plain(sp.detail.checks[i]:GetText() or "") end
      local all = table.concat(checks, "\n")
      for _, want in ipairs({ "Sell chance: unknown, not posted in %d+ days%.", "%d+ other listings within %d+%% of this price%.",
        "Usual price in line with the last 30 days%." }) do
        P.expect(all:find(want), "a trust check reads '" .. want .. "'", all)
      end
      for _, old in ipairs({ "you have not posted it in", "no listed quantity", "no listing depth", "not enough history", "listed only",
        "Sell chance: unknown, you" }) do
        P.expect(not all:find(old, 1, true), "no trust check says '" .. old .. "' any more", all)
      end
    end
    P.ah(false)
    P.escape()

    P.step("the mailbox button is Take gold")
    P.mail.add { sender = "Brynn", subject = "Here is your share", money = 9123 }
    P.mail.open()
    P.see("Take gold (1)")
    P.notSee("Gold only")
    local gold = A.UI.MailGoldButton()
    P.hover(gold)
    local tip = tipText(P)
    P.expect(tip:find("^Take gold") and has(tip, "Items, letters and C.O.D."), "its tooltip is titled Take gold", tip)
    P.expect(not has(tip, "Settings > Chat & alerts > Mail helper turns it off"), "and no longer repeats where the setting is", tip)
    P.unhover()
    local wallet = GetMoney()
    P.click(gold)
    P.wait(3)
    P.eq(GetMoney() - wallet, 9123, "the click took the mail's gold")
    P.eq(gold:GetText(), "Take gold", "the button is Take gold again, with no count")
    P.notSee("Take gold (1)")

    P.step("at the gold cap the chat line says one fact: the rest stays in your mail")
    local maxMoney = 99999999999
    P.money(maxMoney - 99 - GetMoney())
    P.mail.add { sender = "Brynn", subject = "More to collect", money = 200 }
    local mark = #P.PG.chat
    P.click(gold)
    P.wait(8)
    local said = {}
    for i = mark + 1, #P.PG.chat do said[#said + 1] = P.Ids.plain(P.PG.chat[i]) end
    local line = "AHLedger: Take gold: gold cap reached, the rest stays in your mail."
    local n = 0
    for _, l in ipairs(said) do if l == line then n = n + 1 end end
    P.eq(n, 1, "chat says '" .. line .. "' once (" .. table.concat(said, " / ") .. ")")
    P.expect(not has(table.concat(said, "\n"), "Gold only") and not has(table.concat(said, "\n"), "you are at the gold cap"),
      "and not the old wording")
    P.see("Take gold (1)")
  end,
},
{
  name = "fal-508-empty-lists",
  title = "A player opens each tool page with nothing to show and reads a short empty line",
  covers = {},
  features = { "Goblinomics tools" },
  boot = { data = "empty", pro = true },
  run = function(P)
    P.step("the AH panel's empty tabs say what is missing in a few words")
    P.ah(true)
    local panel = P.A.UI.AHPanelFrame()
    local seen = 0
    for _, d in ipairs({
      { "plan", "Nothing to invest in" },
      { "crafts", "Open a profession window to read recipes" },
      { "snipe", "No deals yet" },
    }) do
      for _, tab in ipairs(panel.tabs) do
        if tab.key == d[1] and tab:IsVisible() then
          seen = seen + 1
          P.click(tab)
          P.wait(3)
          P.eq(panel.empty:GetText(), d[2], "the " .. d[1] .. " tab's empty line")
          P.expect(panel.empty:IsVisible(), "and it shows")
          P.see(d[2])
        end
      end
    end
    P.eq(seen, 3, "the three tool tabs without rows were opened")
    P.notSee("No Sniper hits yet. Click Scan to search.")
    P.notSee("No crafts: open a profession window to read its recipes.")
    P.notSee("No items in the price data sell under")
    P.notSee("Nothing to invest in right now.")
  end,
}
}
