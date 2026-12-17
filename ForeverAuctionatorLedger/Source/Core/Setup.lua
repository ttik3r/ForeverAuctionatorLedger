-- Setup (AHL-189): the logic behind the setup page (UI/SetupPage.lua). The page opens on a profile that has not been
-- through it (settings.setupDone unset: a fresh install, a new blank profile, Reset everything I made; A.Profiles.CheckSetup; Reset settings keeps it)
-- and from /fal setup. Each answer applies at once; the one-time imports run only when setup finishes.
-- state (Setup.NewState): what the page has asked so far. answered.mode, answered[route]: the Mode card and the two
-- Alts rows (a value already set counts as answered, so Use the usual keeps it); seen[step]: steps the player
-- reached; imports[key]: the Data step's switches, off until the Data step (or Use the usual) offers them, so a
-- profile without the Data step imports nothing (AHL-181). The imports are the same calls Settings makes
-- (A.JImport.Run, A.AuctionatorPosts.Run; the TSM tile opens UI.ShowTSMImport), so the import log and undo apply.
local A = FAL
local L = A.L
local Setup = {}
A.Setup = Setup

Setup.STEPS = { "mode", "alts", "addons", "data", "start" }
Setup.LABEL = { mode = L["Mode"], alts = L["Alts"], addons = L["Add-ons"], data = L["Data"], start = L["Start"] }

local function settings() return A.DB.Get().settings end

-- Something the Data step can import: Journalator, Forever Profiteer, Auctionator posts not imported yet, or TSM
-- installed (its Accounting CSV can be pasted).
function Setup.HasImportSource()
  return (A.JImport.Available()) and true or (A.ProfiteerImport.Available()) and true
    or (Setup.PostingCount() or 0) > 0 or A.Settings.AddonStatus("TradeSkillMaster") ~= "missing"
end

-- The add-on the Data step's history tile offers: Journalator, or Forever Profiteer when only it is there (with both,
-- Profiteer's import stays in Settings > Your data).
function Setup.HistorySource()
  if not A.JImport.Available() and A.ProfiteerImport.Available() then return "profiteer" end
  return "journalator"
end

-- The step keys for this profile, in order. Alts is left out when the ledger knows no other character on the realm,
-- Data when there is nothing to import (Setup.HasImportSource).
function Setup.Steps(db)
  local out = {}
  local noAlts = #A.MailHelper.Alts(db or A.DB.Get()) == 0
  local noData = not Setup.HasImportSource()
  for _, k in ipairs(Setup.STEPS) do
    if not ((k == "alts" and noAlts) or (k == "data" and noData)) then out[#out + 1] = k end
  end
  return out
end

-- The only profile (a fresh install, or Reset of the only one): the page welcomes instead of naming the profile.
function Setup.First() return #A.Profiles.List() == 1 end

function Setup.NewState()
  local MH = A.MailHelper
  return {
    answered = { mode = settings().goblinomics ~= nil, MH.Alt(1) ~= nil, MH.Alt(2) ~= nil },
    seen = {},
    imports = { journalator = false, posting = false, profiteer = false },
  }
end

function Setup.SetMode(pro) A.Mode.Set(pro and true or false) end

-- route 1: who sells on the AH, 2: who disenchants (A.MailHelper routes). nil clears it.
function Setup.SetAlt(route, name) A.MailHelper.SetAlt(route, name or "") end

-- Auctionator posts the posting-history import would add (nil without Auctionator's history).
function Setup.PostingCount()
  local h = A.History.PostingHistory()
  if not h then return nil end
  local ok, plan = pcall(A.AuctionatorPosts.Map, h)
  return ok and plan.stats.postings or nil
end

-- The Data step's switches as first offered: on for each import that has something to add (the Journalator and
-- Profiteer counts come later, from their previews).
function Setup.ImportDefaults(state)
  state.imports.journalator = (A.JImport.Available()) and true or false
  state.imports.posting = (Setup.PostingCount() or 0) > 0
  state.imports.profiteer = Setup.HistorySource() == "profiteer"
end

-- Records a Journalator or Profiteer plan (J.Map / J.Preview / P.Map stats) adds.
function Setup.NewRecords(st)
  local n = (st.sales or 0) + (st.purchases or 0) + (st.postings or 0) + (st.failures or 0)
  for _, v in pairs(st.other or {}) do n = n + v end
  return n
end

local function count(n, one, many) return n .. " " .. (n == 1 and one or many) end

local function historySummary(st)
  return L["%s, %s, %s, %s added"]:format(count(st.sales, L["sale"], L["sales"]), count(st.purchases, L["purchase"], L["purchases"]),
    count(st.postings, L["posting"], L["postings"]), count(st.failures, L["failed posting"], L["failed postings"]))
end

local IMPORTS = {
  { key = "journalator", label = "Journalator",
    available = function() return (A.JImport.Available()) and not A.JImport.running end,
    run = function(done) A.JImport.Run(done) end,
    summary = historySummary },
  { key = "posting", label = L["Posting history"],
    available = function() return (A.AuctionatorPosts.Available()) and not A.AuctionatorPosts.running end,
    run = function(done) A.AuctionatorPosts.Run(done) end,
    summary = function(st) return L["%s added"]:format(count(st.postings, L["posting"], L["postings"])) end },
  { key = "profiteer", label = "Forever Profiteer",
    available = function() return (A.ProfiteerImport.Available()) and not A.ProfiteerImport.running end,
    run = function(done) A.ProfiteerImport.Run(done) end,
    summary = historySummary },
}
Setup.IMPORTS = IMPORTS

-- The imports switched on that can run now, in order: { key, label, run(done), summary(stats) }.
function Setup.ImportList(state)
  local out = {}
  for _, it in ipairs(IMPORTS) do
    if state.imports[it.key] and it.available() then out[#out + 1] = it end
  end
  return out
end

-- Runs the imports one after another. onLine(i, text) for each: "<label>: importing..." and then its counts (or
-- that it stopped; the importer said why in chat). onDone() after the last one.
function Setup.RunImports(list, onLine, onDone)
  local i = 0
  local function nextOne()
    i = i + 1
    local it = list[i]
    if not it then
      if onDone then onDone() end
      return
    end
    onLine(i, L["%s: importing..."]:format(it.label))
    it.run(function(stats)
      onLine(i, L["%s: %s"]:format(it.label, stats and it.summary(stats) or L["stopped, see chat"]))
      nextOne()
    end)
  end
  nextOne()
end

-- Use the usual for the rest: defaults for what was not answered (Ledger mode, no alts, the imports that have
-- something to add).
function Setup.Usual(state)
  if not state.answered.mode then Setup.SetMode(false); state.answered.mode = true end
  for route = 1, 2 do
    if not state.answered[route] then Setup.SetAlt(route, nil); state.answered[route] = true end
  end
  if not state.seen.data then Setup.ImportDefaults(state) end
end

function Setup.Finish(list, onLine, onDone)
  settings().setupDone = true
  Setup.RunImports(list or {}, onLine, onDone)
end

-- Skip setup (or close the window on it): what was answered stays, the rest keeps its defaults, nothing imports.
function Setup.Skip()
  settings().setupDone = true
  A.Print(L["setup skipped: /fal setup opens it again."])
end

-- Copy another profile's settings into this one (A.Profiles.CopyFrom) and count it as set up.
function Setup.CopyFrom(name)
  local ok, why = A.Profiles.CopyFrom(name)
  if not ok then return nil, why end
  settings().setupDone = true
  return true
end
