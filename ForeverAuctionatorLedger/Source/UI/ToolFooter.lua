-- The one-line footer under the list of a Goldmaking tool (FAL-452): Sniper results, Crafts, Disenchant and Vendor
-- share it. Left: "12 shown, 9 profitable, total profit 3g 40s, 2 risky hidden"; right: "Your scan 1h ago" (the last
-- scan Auctionator started, History.LastScanTime) or "No scan yet". The counts come from the rows the page built in
-- this refresh (UI.ToolFooterStats walks them once); a part that does not apply is left out, and when the line is
-- too narrow the lowest-priority parts go first (profitable, risky hidden, the scan age, total profit) instead of
-- the text being cut. It follows the skin and the text size (the height and the fit are laid out again for both).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util

local PAD = 8 -- keeps the text off the window's border, as the toolbar's info line does
local GAP = 16 -- least room between the counts and the scan age
local DAY = 86400
local TIERS = 5 -- fit levels: 1 every part ... 5 only the shown count (and no scan age)
local TICK = 15 -- seconds between two reads of the scan age (as the window's Last scan)

-- Counts of a built list: { shown = rows listed, profitable = rows whose `field` is above 0, profit = their sum, total =
-- `total` when the list holds fewer rows than exist (a row limit, Min profit), else nil }.
-- Callers add `risky` (hits hidden for low trust) where the page has a trust filter.
function UI.ToolFooterStats(rows, field, total)
  local profitable, sum = 0, 0
  for i = 1, #rows do
    local v = rows[i][field]
    if type(v) == "number" and v > 0 then profitable = profitable + 1; sum = sum + v end
  end
  return { shown = #rows, profitable = profitable, profit = sum, total = total and total > #rows and total or nil }
end

-- "Your scan 1h ago", or "No scan yet"; the second return is true when it is old (over a day) or missing.
function UI.ToolFooterScan(now)
  local t = A.History and A.History.LastScanTime()
  if not t then return L["No scan yet"], true end
  local sec = math.max(0, (now or time()) - t)
  return L["Your scan %s"]:format(U.Ago(sec)), sec > DAY
end

-- The two texts of the footer at fit level `tier` (1 = all parts). `st` may be nil: only the scan age shows.
function UI.ToolFooterText(st, tier, now)
  local left = {}
  if st and st.shown then
    left[#left + 1] = st.total and L["%d of %d shown"]:format(st.shown, st.total) or L["%d shown"]:format(st.shown)
    if tier < 2 and (st.profitable or 0) > 0 and st.profitable < st.shown then
      left[#left + 1] = L["%d profitable"]:format(st.profitable)
    end
    if tier < 5 and (st.profit or 0) > 0 then
      left[#left + 1] = S.Color(L["total profit %s"]:format(U.CoinsShort(st.profit)), "green")
    end
    if tier < 3 and (st.risky or 0) > 0 then
      left[#left + 1] = S.Color(L["%d risky hidden"]:format(st.risky), "orange")
    end
  end
  local right = ""
  if tier < 4 then
    local text, old = UI.ToolFooterScan(now)
    right = old and S.Color(text, "orange") or text
  end
  return table.concat(left, ", "), right
end

-- parent: the page frame; the footer sits along its bottom edge. Returns { frame, Set(stats), Hide(), Fit() }; a list
-- ends at frame's top edge.
function UI.CreateToolFooter(parent)
  local obj = {}
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
  frame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  frame:Hide()
  obj.frame = frame
  local left = S.Text(frame, S.FONT_SMALL, "LEFT", C.muted)
  left:SetPoint("LEFT", frame, "LEFT", PAD, 0)
  local right = S.Text(frame, S.FONT_SMALL, "RIGHT", C.muted)
  right:SetPoint("RIGHT", frame, "RIGHT", -PAD, 0)
  obj.left, obj.right = left, right

  local function height() return math.ceil(select(2, S.Fonts.small:GetFont()) or 11) + 6 end
  frame:SetHeight(height())

  -- Every part that fits, in priority order. The width is not known before the first layout (OnSizeChanged fits again).
  function obj:Fit()
    if math.abs((frame:GetHeight() or 0) - height()) > 0.5 then frame:SetHeight(height()) end
    local room = (frame:GetWidth() or 0) - 2 * PAD
    local now = time()
    for tier = 1, TIERS do
      local l, r = UI.ToolFooterText(self.stats, tier, now)
      left:SetText(l)
      right:SetText(r)
      if room <= 0 or tier == TIERS
        or left:GetUnboundedStringWidth() + (r ~= "" and GAP + right:GetUnboundedStringWidth() or 0) <= room then
        return
      end
    end
  end

  -- stats: UI.ToolFooterStats (plus risky), or nil to show the scan age alone (a list still being built).
  function obj:Set(stats)
    self.stats = stats
    frame:Show()
    self:Fit()
  end

  function obj:Hide() frame:Hide() end

  frame:SetScript("OnSizeChanged", function() obj:Fit() end)
  frame:HookScript("OnShow", function() obj:Fit() end) -- the scan age has moved on while the page was away
  S.OnRelayout(function() obj:Fit() end)
  -- the age moves on while the page stays up: read again every TICK seconds (OnUpdate runs only while shown), and at
  -- once when Auctionator finishes a scan
  local waited = 0
  frame:SetScript("OnUpdate", function(_, dt)
    waited = waited + (dt or 0)
    if waited >= TICK then waited = 0; obj:Fit() end
  end)
  if A.History and A.History.RegisterForScanComplete then
    A.History.RegisterForScanComplete(function() if frame:IsShown() then obj:Fit() end end)
  end
  return obj
end
