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
  local env = { AHLedger = {} }
  if chunk then setfenv(chunk, env)(); end
  return env.AHLedger.WhatsNew or {}
end

local notes = generate()
eq(#notes, 3, "the contributors-only release is left out")
eq(notes[1].version, "0.4.0", "newest first")
eq(notes[1].date, "2027-02-01", "the date")
eq(notes[1].items[1], 'Prices say "fresh". C:\\AddOns paths show; 100% of the docs and code.',
  "quotes, a backslash and % survive; link targets, backticks and bold go")
eq(notes[1].items[2], "A wrapped item that goes on to the next line.", "a wrapped item in another group is one line")
eq(#notes[1].items, 2, "contributor entries are not player entries")
eq(notes[2].version, "0.2.0", "the next release with player entries follows")
eq(notes[2].items[1], "Second release.", "a Removed entry is a player entry")
eq(#notes[3].items, 1, "a release's intro paragraph is not an entry")

notes = generate(2)
eq(#notes, 2, "the cap counts releases with player entries only")
eq(notes[2].version, "0.2.0", "the contributors-only release does not use up the cap")

local release = run("notes 0.4.0")
eq(release:sub(1, #"## 🌱 Added"), "## 🌱 Added", "the notes start at the first group, with its emoji heading")
eq(release:find("## 🐛 Fixed", 1, true) ~= nil, true, "Fixed gets its emoji heading")
eq(release:find("## 🔧 For contributors", 1, true) ~= nil, true, "For contributors gets its emoji heading")
eq(release:find("###", 1, true), nil, "no plain group heading is left")
eq(release:find("Contributors only", 1, true), nil, "the notes stop at the next release")
eq(release:find("- **A wrapped item** that goes on to the next line.\n", 1, true) ~= nil, true,
  "a wrapped item is one line in the notes")
eq(run("notes 0.1.0"):sub(1, 27), "The first release, wrapped.", "a release's intro paragraph comes first, one line")
eq(run("notes 9.9.9"), "", "no notes for a version CHANGELOG.md does not have")

print(count .. " checks, " .. fails .. " failed")
if fails > 0 then os.exit(1) end
