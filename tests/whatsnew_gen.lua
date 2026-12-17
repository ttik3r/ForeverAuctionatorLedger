-- The What's new generator (scripts/changelog.sh whatsnew, AHL-221) over a fixture CHANGELOG: its Lua output
-- loads in Lua 5.1 and every entry comes back as the plain text a player reads. Also the release notes
-- (scripts/changelog.sh notes) cut from the same fixture. Run by scripts/test.sh.
local fails, count = 0, 0
local function eq(got, want, label)
  count = count + 1
  if got ~= want then fails = fails + 1; print("FAIL " .. label .. ": got " .. tostring(got) .. " want " .. tostring(want)) end
end

local fixture = [[
# Changelog

Intro text.

## 0.4.0 (2027-02-01)

### Added

- **Prices say "fresh".** C:\AddOns paths show; 100% of [the docs](docs/x.md) and `code`.
- **A tooltip entry.** Its intro
  goes on.
  - A row with no heading.
  - **Clicks**
    - **Shift-click:** link it
    - A row that goes on
      to the next line.
  - `a = b / c`
  - *(thanks @tom)*

### Fixed

- **A wrapped item** that goes on
  to the next line.

### For contributors

- **Not for players.**

## 0.3.0 (2027-01-15)

### For contributors

- **Contributors only.**

### For players

- **A leftover heading from before the groups is not a player group.**

## 0.2.0 (2027-01-01)

### Removed

- **Second release.**
- An entry with no bold subject.

## 0.1.0 (2026-12-01)

The first
release, wrapped.

### Added

- **First release.**
]]

local function run(cmd, max)
  local path = os.tmpname()
  local fh = assert(io.open(path, "w"))
  fh:write(fixture)
  fh:close()
  local p = assert(io.popen("FAL_CHANGELOG='" .. path .. "'" .. (max and (" FAL_WHATSNEW_MAX=" .. max) or "")
    .. " scripts/changelog.sh " .. cmd))
  local out = p:read("*a")
  p:close()
  os.remove(path)
  return out
end

local function generate(max)
  local chunk, err = loadstring(run("whatsnew", max))
  eq(err, nil, "the generated table is valid Lua 5.1")
  local env = { FAL = {} }
  if chunk then setfenv(chunk, env)(); end
  return env.FAL.WhatsNew or {}
end

local notes = generate()
eq(#notes, 3, "the contributors-only release is left out")
eq(notes[1].version, "0.4.0", "newest first")
eq(notes[1].date, "2027-02-01", "the date")
local one, two = notes[1].items[1], notes[1].items[3]
eq(one.subject, 'Prices say "fresh".', "the bold start is the subject, its quotes kept")
eq(one.text, 'C:\\AddOns paths show; 100% of the docs and code.',
  "a backslash and % survive in the rest; link targets and backticks go")
eq(one.group, "added", "an entry knows its group")
eq(two.subject, "A wrapped item", "a subject whose sentence goes on")
eq(two.text, "that goes on to the next line.", "a wrapped item in another group is one line")
eq(two.group, "fixed", "a Fixed entry is a fix")
eq(#notes[1].items, 3, "contributor entries are not player entries")
local tipped = notes[1].items[2]
eq(tipped.text, "Its intro goes on.", "the first item's rest is the intro, its lines joined")
local secs = tipped.sections or {}
eq(#secs, 3, "a headless row, a headed section, then a headless section after it")
eq(secs[1].heading, nil, "rows before any heading have none")
eq(secs[1].rows[1], "A row with no heading.", "a nested item is a row")
eq(secs[2].heading, "Clicks", "a bold item alone heads the items under it")
eq(secs[2].rows[1].term .. "|" .. secs[2].rows[1].text, "Shift-click|link it", "**Term:** text is a term row")
eq(secs[2].rows[2], "A row that goes on to the next line.", "a row's wrapped lines are joined")
eq(secs[3].rows[1].formula, "a = b / c", "a code span alone is a formula")
eq(tipped.foot, "(thanks @tom)", "an italic last item is the foot")
eq(one.sections, nil, "a prose entry has no sections")
eq(notes[2].version, "0.2.0", "the next release with player entries follows")
eq(notes[2].items[1].subject .. "|" .. notes[2].items[1].group, "Second release.|removed", "a Removed entry is a player entry")
eq(notes[2].items[2].subject .. "|" .. notes[2].items[2].text, "An entry with no bold subject.|",
  "an entry without bold is all subject")
eq(#notes[3].items, 1, "a release's intro paragraph is not an entry")

notes = generate(2)
eq(#notes, 2, "the cap counts releases with player entries only")
eq(notes[2].version, "0.2.0", "the contributors-only release does not use up the cap")

local release = run("notes 0.4.0")
eq(release:sub(1, #"<details><summary>All 4 changes</summary>\n\n### 🌱 Added\n"),
  "<details><summary>All 4 changes</summary>\n\n### 🌱 Added\n", "the notes are one collapsed block counting every entry")
eq(release:find("- **A tooltip entry.**\n", 1, true) ~= nil, true, "an entry with nested items is cut to its subject")
eq(release:find("Shift-click", 1, true), nil, "its nested items stay out")
eq(release:find("### 🐛 Fixed", 1, true) ~= nil, true, "Fixed gets its emoji heading")
eq(release:find("### 🔧 For contributors", 1, true) ~= nil, true, "For contributors gets its emoji heading")
eq(release:find("### Fixed", 1, true), nil, "no plain group heading is left")
eq(release:find("Contributors only", 1, true), nil, "the notes stop at the next release")
eq(release:find("- **A wrapped item**\n", 1, true) ~= nil, true, "a wrapped entry is cut to its subject")
eq(release:find("goes on", 1, true), nil, "an entry's sentences after the subject stay out")
eq(release:find("- **Prices say \"fresh\".**\n", 1, true) ~= nil, true, "a subject keeps its quotes and closing period")
eq(release:sub(-#"\n\n</details>\n"), "\n\n</details>\n", "the block closes after the last entry")
local first = run("notes 0.1.0")
eq(first, "The first release, wrapped.\n\n<details><summary>1 change</summary>\n\n### 🌱 Added\n\n- **First release.**\n\n</details>\n",
  "a release's intro paragraph comes first, one line, then its one change")
eq(run("notes 9.9.9"), "", "no notes for a version CHANGELOG.md does not have")

print(count .. " checks, " .. fails .. " failed")
if fails > 0 then os.exit(1) end
