-- The only file that touches Auctionator internals: registers a "Ledger" tab
-- in its AH window. If Auctionator changes the contract, registration fails
-- once with a message and the standalone window keeps working.
-- Contract (as used by the MIT plugins Collectionator and PointBlankSniper):
-- Auctionator.Tabs.Register{ name, textLabel, tabTemplate, tabHeader,
-- tabFrameName, tabOrder }; tabTemplate is a virtual XML frame with a
-- parentKey equal to tabFrameName, created as a child of the AH frame.
local A = AHLedger
local I = {}
A.Integration = I

local TAB_ORDER = 7
local TAB_KEY = "AHLedgerTabFrame"

AHLedgerTabFrameMixin = {}

function AHLedgerTabFrameMixin:OnLoad()
  local ok, err = pcall(function()
    -- The nav bar and pages live inside this frame (the AH frame's own tabs hang below it).
    local view = A.UI.CreateLedgerView(self, { dock = AuctionHouseFrame or self:GetParent(), scaleView = true })
    view.frame:SetPoint("TOPLEFT", self, "TOPLEFT", 6, -6)
    view.frame:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -6, 4)
    self.view = view
  end)
  if not ok then A.UI.LogOnce("tabview", "Ledger tab view failed: " .. tostring(err)) end
end

function I.Register()
  if A.DB.Get().settings.showTab == false then return false end -- applied at next reload
  local ok, err = pcall(function()
    assert(Auctionator and Auctionator.Tabs and Auctionator.Tabs.Register, "Auctionator.Tabs.Register missing")
    Auctionator.Tabs.Register({
      name = "Forever Auctionator Ledger",
      textLabel = "Ledger",
      tabTemplate = "AHLedgerTabFrameTemplate",
      tabHeader = "Forever Auctionator Ledger",
      tabFrameName = TAB_KEY,
      tabOrder = TAB_ORDER,
    })
  end)
  if not ok then
    A.UI.LogOnce("tab", "could not add the Ledger tab to Auctionator (" .. tostring(err) ..
      "). Use /ahl or the minimap button.")
  end
  return ok
end

A.OnReady(I.Register)
