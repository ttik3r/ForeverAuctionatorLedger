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
    local okInset, inset = pcall(CreateFrame, "Frame", nil, self, "InsetFrameTemplate")
    if okInset and inset then
      inset:SetAllPoints(self)
      self.Inset = inset
    end
    local view = A.UI.CreateLedgerView(self)
    view.frame:SetPoint("TOPLEFT", self, "TOPLEFT", 12, -10)
    view.frame:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -12, 10)
    self.view = view
  end)
  if not ok then A.UI.LogOnce("tabview", "Ledger tab view failed: " .. tostring(err)) end
end

function I.Register()
  local ok, err = pcall(function()
    assert(Auctionator and Auctionator.Tabs and Auctionator.Tabs.Register, "Auctionator.Tabs.Register missing")
    Auctionator.Tabs.Register({
      name = "AH Ledger",
      textLabel = "Ledger",
      tabTemplate = "AHLedgerTabFrameTemplate",
      tabHeader = "AH Ledger",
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
