local function chatSince(P, mark, text)
  for i = mark + 1, #P.PG.chat do
    if P.PG.chat[i]:find(text, 1, true) then return true end
  end
  return false
end

local function bugReport(P)
  local d = FALBugReport
  if not P.expect(d and d:IsShown(), "the bug report dialog opens") then return end
  local report = d.edit:GetText()
  P.expect(report:find("Forever Auctionator Ledger bug report", 1, true), "the copyable report identifies the add-on")
  P.expect(report:find(P.A.Version(), 1, true), "the report includes the installed version")
  P.see(P.A.LINKS.discord, "the report dialog shows the Discord invite")
  P.look("bug report", { d })
  P.escape()
  P.expect(not d:IsShown(), "Escape closes the report")
end

-- The mock draws Chinese text one glyph per drawn piece, which P.text() joins with spaces ("入 门"). Compare without
-- whitespace so the journey reads the same text in every client language.
local function seeText(P, s, why)
  local function squeeze(t) return (t:gsub("%s+", "")) end
  P.expect(squeeze(P.text()):find(squeeze(s), 1, true), why or ("\"" .. s .. "\" is not on screen"))
end

return {
  {
    name = "help-and-links",
    title = "A player reads each Help topic and finds the support links",
    covers = { "fal-223-translations", "fal-239-discord", "fal-240-website" },
    features = { "Commands and bug reports", "Installing and where data lives" },
    boot = { pro = false, size = "1100x700" },
    run = function(P)
      local A, L = P.A, P.A.L
      P.step("read each topic from its nav entry")
      P.slash("/fal help")
      P.eq(P.view().page, "help", "/fal help opens Help")
      local page = P.view().pages.help
      for _, topic in ipairs(A.Help.Topics()) do
        P.click(page.rows[topic.key])
        P.eq(page.topic, topic.key, "the nav opens " .. topic.key)
        seeText(P, topic.title)
        seeText(P, topic.q[1].q)
        P.look("help " .. topic.key)
      end
      P.click(page.rows.bugs)
      P.see(A.LINKS.discord, "Reporting a bug gives the Discord invite")
      P.click(page.rows[A.Help.NEW])
      P.eq(page.topic, A.Help.NEW, "the nav selects the release notes")
      local release = A.WhatsNew[1]
      seeText(P, L["Version "] .. release.version)
      for line in A.Help.Full(release.items[1]):gmatch("[^\n]+") do -- the subject and intro, then one line per row
        P.see(line:gsub("^%s*%-?%s*", ""), "What's new keeps the original release note")
      end

      P.step("find support links in Settings > About")
      P.open("settings")
      local settings = P.view().pages.settings
      P.click(settings.rows.about)
      P.see("Forever Auctionator Ledger " .. A.Version())
      P.see(A.LINKS.discord)
      P.see(A.LINKS.issues)
      P.look("about links")
      P.click(settings.aboutBug)
      bugReport(P)
      -- A player expects Escape on the report to close only the report (FAL-354). Reopen Settings either way, so the
      -- rest of the journey runs when the window went too.
      P.expect(P.window():IsShown(), "Escape on the bug report leaves the Ledger window open")
      P.open("settings")
      P.eq(P.view().page, "settings", "the player reopens Settings")
      -- The website link is published in the install README, not in the game window.
      P.step("find the website from the install README")
      local readme = assert(io.open("README.md", "r"))
      local copy = readme:read("*a"); readme:close()
      P.expect(copy:find('href="https://ttik3r.github.io/ForeverAuctionatorLedger/">Website</a>', 1, true),
        "the README's Website link points to the project site")

      P.step("check the client language reaches the window and chat")
      local locale = os.getenv("FAL_LOCALE") or "enUS"
      P.eq(A.LOCALE, locale, "the add-on uses the client locale")
      local translated = { esES = true, esMX = true, ruRU = true, zhCN = true, zhTW = true }
      P.eq(L["Getting started"] ~= "Getting started", translated[locale] == true, "Help follows supported client languages")
      P.eq(L["Key bindings"] ~= "Key bindings", translated[locale] == true, "Settings follows supported client languages")
      P.eq(L["minimap button hidden"] ~= "minimap button hidden", translated[locale] == true, "chat follows supported client languages")
      P.click(settings.rows.keys)
      P.eq(settings.section, "keys", "the localized Key bindings entry opens its section")
      seeText(P, L["Toggle window"], "the localized key binding label is drawn")
      local tip = P.hover(P.view().helpBtn) or ""
      P.expect(tip:find(L["Help and what's new"], 1, true), "the help button's tooltip uses the client language")
      local mark = #P.PG.chat
      P.slash("/fal minimap")
      P.expect(chatSince(P, mark, L["minimap button hidden"]), "the actual chat line uses the client language")
    end,
  },
  {
    name = "command-pages",
    title = "The commands listed in Help open their pages and dialogs",
    covers = { "fal-330-sniper-command", "fal-573-whats-new" },
    features = { "Commands and bug reports" },
    boot = { pro = false },
    run = function(P)
      local A, L = P.A, P.A.L
      P.step("toggle the window and open the Ledger pages")
      if P.window():IsShown() then P.slash("/fal") end
      P.slash("/fal")
      P.expect(P.window():IsShown(), "/fal opens the window")
      P.slash("/fal")
      P.expect(not P.window():IsShown(), "/fal closes the window again")
      for _, key in ipairs({ "ledger", "activity", "market", "bags", "stats", "options", "help" }) do
        P.slash("/fal " .. key)
        P.eq(P.view().page, key == "options" and "settings" or key, "/fal " .. key .. " opens the promised page")
      end
      P.click(P.view().pages.help.rows.commands)
      P.see(L["Opening things"])
      P.see(L["Your data"])
      P.look("the command list in Help")
      P.step("Goblinomics commands")
      P.slash("/fal pro on")
      P.eq(P.pro(), true, "/fal pro on switches modes")
      for _, tool in ipairs({ "plan", "snipe" }) do
        P.slash("/fal " .. (tool == "snipe" and "sniper" or tool))
        P.eq(P.view().page, "goldmaking", "the command opens the tools page")
        P.eq(A.DB.Get().settings.goldTab, tool == "snipe" and "sniper" or tool, "the command picks " .. (tool == "snipe" and "sniper" or tool))
        P.eq(P.view().trade, tool, "the " .. tool .. " tab is the one showing after /fal " .. (tool == "snipe" and "sniper" or tool))
      end
      P.slash("/fal pro off")
      P.eq(P.pro(), false, "/fal pro off switches back")
      P.eq(P.view().page, "ledger", "leaving a tools-only page brings back the Ledger")
      local mark = #P.PG.chat
      P.slash("/fal sniper")
      P.expect(chatSince(P, mark, A.Mode.OffHint()), "a Pro-only command explains why it did not open")

      P.step("bug report, release notes and setup commands")
      P.slash("/fal bug")
      bugReport(P)
      P.slash("/fal new")
      P.expect(_G.FALWhatsNew and _G.FALWhatsNew:IsShown(), "/fal new opens the What's new window")
      P.click(L["Full notes"])
      P.eq(P.view().page, "help", "Full notes opens Help")
      P.eq(P.view().pages.help.topic, A.Help.NEW, "Full notes selects What's new")
      P.slash("/fal setup")
      P.eq(P.view().page, "setup", "/fal setup opens setup again")
      P.click(L["Skip setup"])

      P.step("chat commands and full usage")
      for _, cmd in ipairs({ "dump 1", "counts", "log", "release-test-unknown-command" }) do
        mark = #P.PG.chat
        P.slash("/fal " .. cmd)
        P.expect(#P.PG.chat > mark, "/fal " .. cmd .. " prints to chat")
      end
      for _, cmd in ipairs({ "ledger", "activity", "market", "bags", "stats", "options", "export", "restore", "bug", "setup" }) do
        P.expect(chatSince(P, mark, cmd), "unknown command usage lists " .. cmd)
      end
    end,
  },
  {
    name = "bug-report",
    title = "A player picks where and what in /fal bug and copies one line or a filled-in GitHub link",
    covers = { "fal-347-bug-report" },
    features = { "Commands and bug reports" },
    boot = { pro = false, size = "1100x700" },
    run = function(P)
      local A, L = P.A, P.A.L
      local mark = P.mark()
      P.step("open the report from the Bags page")
      P.open("bags")
      P.slash("/fal bug")
      local d = FALBugReport
      if not P.expect(d and d:IsShown(), "/fal bug opens the report dialog") then return end
      local function report() return d.edit:GetText() end
      P.expect(report():find("Area: bags", 1, true), "the area starts on the page that is open")
      P.eq(d.area.frame:GetText(), A.Modules.Label("bags"), "the area menu reads the open page")
      seeText(P, L["Nothing is sent. No names, realms or gold amounts are in it."])
      P.look("bug report on the Bags page")

      P.step("pick where, what, and say it in a few words")
      P.choose(d.area.frame, A.Modules.Label("sniper"))
      P.eq(d.area.frame:GetText(), A.Modules.Label("sniper"), "the area menu shows the pick")
      P.expect(report():find("Area: sniper", 1, true) and report():find("\nsniper: module on", 1, true),
        "picking Sniper puts its facts in the report")
      P.choose(d.problem.frame, L["A button, key or menu does nothing"])
      P.expect(report():find("Problem: Does nothing", 1, true), "picking what happens changes the report")
      P.type(d.said.edit, "Buy key does nothing")
      P.expect(report():find("What happened: Buy key does nothing", 1, true), "the typed words are in the report")
      P.look("bug report picked")

      P.step("copy the Discord line or the GitHub link")
      local line = d.discord.edit:GetText()
      P.expect(not line:find("\n", 1, true)
        and line:find("Area: sniper | Problem: Does nothing | What happened: Buy key does nothing", 1, true),
        "the Discord box holds one line with the picks and words", line:sub(1, 160))
      local url = d.github.edit:GetText()
      P.expect(url:find(A.BugReport.ISSUE_URL, 1, true) == 1 and url:find("&steps=Buy%20key%20does%20nothing", 1, true)
        and url:find("&version=" .. A.Version(), 1, true),
        "the GitHub box holds the issue link already filled in", url:sub(1, 200))
      P.expect(#url <= A.BugReport.URL_MAX and #line <= A.BugReport.DISCORD_MAX, "both copy boxes stay within what Discord and GitHub accept")
      P.click(d.github.edit)
      P.type(d.github.edit, "typed over")
      P.eq(d.github.edit:GetText(), url, "typing into the link box puts the link back")
      P.type(d.discord.edit, "typed over")
      P.eq(d.discord.edit:GetText(), line, "typing into the Discord box puts the line back")
      P.type(d.edit, "typed over")
      P.eq(d.edit:GetText(), d.text, "typing into the report puts the report back")

      P.step("no names, realms or gold amounts, and nothing sent")
      local who = A.Util.Char() or ""
      for _, part in ipairs({ who, who:match("^[^-]+") or "", who:match("%-(.+)$") or "" }) do
        if #part >= 3 then
          for what, text in pairs({ report = report(), discord = line, github = url }) do
            P.expect(not text:find(part, 1, true), "the " .. what .. " leaves out the character name and realm")
          end
        end
      end
      P.eq(P.calls(nil, mark + 1), 0, "the report spends, posts or cancels nothing")

      P.step("reopened, the words start empty on the page then open")
      P.escape()
      P.expect(not d:IsShown(), "Escape closes the report")
      P.open("ledger")
      P.slash("/fal bug")
      P.eq(d.said:GetText(), "", "a reopened report starts with no words")
      P.expect(report():find("Area: ledger", 1, true), "a reopened report presets the page that is open")
      P.expect(not report():find("What happened", 1, true), "the earlier words are gone")
    end,
  },
  {
    name = "minimap-button",
    title = "A player opens the Ledger or Settings from the minimap and hides the button",
    covers = {},
    features = { "Commands and bug reports" },
    boot = { pro = false, size = "840x498" },
    run = function(P)
      local L = P.A.L
      local b = FALMinimapButton
      P.step("the minimap tooltip and clicks")
      if P.window():IsShown() then P.slash("/fal") end
      local tip = P.hover(b) or ""
      P.expect(tip:find(L["Click"] .. " " .. L["open the Ledger"], 1, true), "the minimap tooltip explains a click", tip)
      P.click(b)
      P.expect(P.window():IsShown(), "left-click opens the Ledger")
      P.click(b)
      P.expect(not P.window():IsShown(), "left-click closes it again")
      P.shiftClick(b)
      P.eq(P.view().page, "settings", "shift-click opens Settings")
      P.look("minimap Settings shortcut")
      P.rightClick(b)
      local labels = {}
      for _, item in ipairs(P.menu()) do labels[item.label] = true end
      for _, key in ipairs({ "Ledger", "Disenchant helper", "Settings" }) do
        P.expect(labels[L[key]], "the minimap menu offers " .. key)
      end
      P.pick(L["Ledger"])
      P.expect(not P.window():IsShown(), "the Ledger menu item toggles the window")
      P.rightClick(b)
      P.pick(L["Settings"])
      P.eq(P.view().page, "settings", "the Settings menu item opens Settings")
      P.step("hide and show the minimap button")
      P.slash("/fal minimap")
      P.expect(not b:IsShown(), "/fal minimap hides the button")
      P.slash("/fal minimap")
      P.expect(b:IsShown(), "/fal minimap shows the button again")
    end,
  },
  {
    name = "escape-dialogs",
    title = "Escape closes the Ledger dialog on top, then the window under it",
    covers = { "fal-354-bug-escape" },
    features = { "Commands and bug reports", "Activity", "Backups, imports and exports" },
    boot = { pro = false, size = "1100x700" },
    run = function(P)
      local function escapes(dialog, what)
        if not P.expect(dialog and dialog:IsShown(), what .. " opens") then return end
        P.escape()
        P.expect(not dialog:IsShown(), "Escape closes " .. what)
        P.expect(P.window():IsShown(), "Escape on " .. what .. " leaves the Ledger window open")
        P.wait(0.1)
        P.escape()
        P.expect(not P.window():IsShown(), "the next Escape after " .. what .. " closes the Ledger window")
      end
      P.step("the bug report over Settings")
      P.open("settings")
      P.click(P.view().pages.settings.rows.about)
      P.click(P.view().pages.settings.aboutBug)
      escapes(FALBugReport, "the bug report")

      P.step("Add entry over Activity")
      P.open("activity")
      P.click(P.view().pages.activity.addButton)
      escapes(FALEntryFrame, "the Add entry dialog")

      P.step("Import string over Settings > Data")
      P.open("settings")
      local page = P.view().pages.settings
      P.click(page.rows.data)
      P.click(page.tabBars.data.buttons.import) -- FAL-299 split Data & backups into tabs
      local target = { text = P.A.L["Import string..."], within = page.scroll }
      while not P.has(target) do
        local before = page.scroll:GetVerticalScroll()
        P.wheel(page.scroll, -4)
        if page.scroll:GetVerticalScroll() == before then break end
      end
      P.click(target)
      escapes(FALDataImportFrame, "the import dialog")

      P.step("with no dialog open, Escape closes the window at once")
      P.open("activity")
      P.escape()
      P.expect(not P.window():IsShown(), "Escape closes the Ledger window")
    end,
  },
}
