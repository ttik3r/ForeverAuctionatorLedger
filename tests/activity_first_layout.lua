-- FAL-124: the Activity feed must draw its headers and rows the first time it is shown, even when the client gave it no
-- width while it was built hidden and fires OnSizeChanged only on a real size change (a frame shown at the size it
-- already reported gets none). lua5.1 tests/activity_first_layout.lua  (run from the repo root)
local say = print
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
dofile("playground/wow/load.lua")
local PG = PG
local failures = 0
local function check(cond, msg) if not cond then failures = failures + 1; say("FAIL: " .. msg) end end

PG.boot({ seed = 1, skin = "terminal" })
local A = AHLedger
A.UI.DATA_REFRESH = 0
A.Mode.Set(false)

-- The client's rule for a frame shown for the first time: its rect is not resolved until the next frame, and a frame
-- shown at the size it already reported gets no OnSizeChanged. The mock resolves a rect on demand and reports any
-- change, so the list's content frame is held at 0 wide until the first tick and its OnSizeChanged never fires.
local resolved = false
local realTick = PG.tick
PG.tick = function(dt) realTick(dt); resolved = true end
local realCreate = A.UI.CreateList
A.UI.CreateList = function(parent, cols, opts)
  local list = realCreate(parent, cols, opts)
  local c = list.content
  local width = c.GetWidth
  c.GetWidth = function(self) if not resolved then return 0 end return width(self) end
  c:SetScript("OnSizeChanged", nil)
  return list
end

-- 600 mixed events on top of the generated ones
do
  local db = A.DB.Get()
  local now = time()
  for i = 1, 300 do
    db.sales[#db.sales + 1] = { id = 900000 + i, t = now - i * 900, house = "Normal-Alliance", itemName = "Linen Cloth", itemID = 2589,
      qty = 5, gross = 5000, cut = 250, depositBack = 100, buyer = "Zed", char = "Hero", ah = "faction" }
    db.failures[#db.failures + 1] = { id = 910000 + i, t = now - i * 900, house = "Normal-Alliance", itemName = "Runecloth",
      itemID = 14047, qty = 5, kind = i % 2 == 0 and "expired" or "cancelled", depositLost = 50, char = "Hero", ah = "faction" }
  end
  A.Data.Invalidate()
end

local win = A.UI.GetWindow()
win:Hide()
A.UI.OpenPage("activity")
for _ = 1, 8 do PG.tick(0.25) end
local page = win.view.pages.activity
local feed = page.feed
local events = #page:Events()
check(events >= 550, "the test needs 550+ events, has " .. events)
check(feed.frame:IsVisible(), "the Activity feed is not on screen")
local headers = 0
for i, b in ipairs(feed.headers) do if b:IsVisible() and b:GetWidth() > 0 then headers = headers + 1 end end
check(headers >= 5, "the feed shows " .. headers .. " column headers, want at least 5")
local rows = 0
feed.scrollBox:ForEachFrame(function(row)
  if row:IsVisible() and row.data and row.cells then
    for i = 1, #feed.columns do
      local fs = row.cells[i].fs
      if fs and fs:IsVisible() and row.cells[i].frame:GetWidth() > 0 and (fs:GetText() or "") ~= "" then rows = rows + 1; break end
    end
  end
end)
check(rows >= 5, "the feed draws " .. rows .. " rows with text for " .. events .. " events")

if failures > 0 then say(failures .. " failure(s)"); os.exit(1) end
say("activity_first_layout: ok (" .. events .. " events, " .. rows .. " rows, " .. headers .. " headers)")
