-- Layout findings of the generated-data sweep that the UI still has (AHL-169 fixes them).
-- A row is { kind, widget path, second widget path, cells, ticket }, grouped by page. Paths are the named
-- ancestors down to the widget, so they hold no item or character names. A cell is skin/window size/text size.
-- A finding that is not listed fails the run, and so does a listed cell that no longer shows it.
-- Regenerate with: lua5.1 scripts/real_smoke.lua --layout-only --update-known
return {
  ["ah goblinomics tab crafts"] = {
    { "truncated", "surface/list/kind", "", "blizzard/960x588/largest blizzard/960x588/normal stone/960x588/largest stone/960x588/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics activity"] = {
    { "truncated", "AHLedgerWindow/row/cell7/FontString1", "", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics activity ah"] = {
    { "truncated", "AHLedgerWindow/row/cell7/FontString1", "", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics activity group none"] = {
    { "truncated", "AHLedgerWindow/row/cell7/FontString1", "", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics goldmaking plan"] = {
    { "truncated", "AHLedgerWindow/row/cell2/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell6/FontString1", "", "blizzard/840x498/largest stone/840x498/largest", "AHL-169" },
  },
  ["goblinomics goldmaking snipe"] = {
    { "truncated", "AHLedgerWindow/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["goblinomics item peek"] = {
    { "truncated", "AHLedgerWindow/surface/FontString4", "", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/surface/FontString5", "", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics ledger"] = {
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/totalLabel", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/text", "AHLedgerWindow/totalLabel", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/name", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/text", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics market"] = {
    { "truncated", "AHLedgerWindow/FontString4", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString5", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString8", "", "blizzard/840x498/largest blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics market item 1"] = {
    { "truncated", "AHLedgerWindow/FontString4", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString5", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics market item 2"] = {
    { "truncated", "AHLedgerWindow/FontString4", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString5", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString8", "", "blizzard/840x498/largest blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics market item 3"] = {
    { "truncated", "AHLedgerWindow/FontString4", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString5", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString8", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics market item 4"] = {
    { "truncated", "AHLedgerWindow/FontString4", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString5", "", "blizzard/960x588/largest stone/960x588/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString8", "", "blizzard/840x498/largest blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics settings people"] = {
    { "control-overlap", "AHLedgerWindow/cb", "AHLedgerWindow/cb", "terminal/840x498/normal terminal/960x588/normal", "AHL-169" },
    { "control-overlap", "AHLedgerWindow/del", "AHLedgerWindow/del", "terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "control-overlap", "AHLedgerWindow/ren", "AHLedgerWindow/ren", "terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics stats"] = {
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/name", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics stats blackwater"] = {
    { "covered", "AHLedgerWindow/FontString4", "AHLedgerWindow/Texture5", "stone/840x498/largest stone/960x588/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString4", "AHLedgerWindow/Texture6", "stone/840x498/largest stone/960x588/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString4", "AHLedgerWindow/bg", "stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button2", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button4", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString4", "AHLedgerWindow/row/cell1/FontString1", "blizzard/840x498/largest stone/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString4", "AHLedgerWindow/row/cell2/FontString1", "blizzard/840x498/largest stone/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString4", "AHLedgerWindow/row/cell3/FontString1", "blizzard/840x498/largest stone/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString4", "AHLedgerWindow/row/cell4/FontString1", "blizzard/840x498/largest stone/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString4", "AHLedgerWindow/row/cell5/FontString1", "blizzard/840x498/largest stone/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell1/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell2/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell3/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell5/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
  },
  ["goblinomics stats buyers"] = {
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button1", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button2", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button4", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics stats capital"] = {
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button4", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button8", "blizzard/840x498/normal blizzard/960x588/normal stone/840x498/normal stone/960x588/normal terminal/840x498/normal terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/value", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString2", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell2/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell3/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell4/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell5/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell6/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell7/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell8/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell9/FontString1", "", "terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics stats categories"] = {
    { "covered", "AHLedgerWindow/FontString1", "AHLedgerWindow/Texture4", "stone/840x498/largest stone/960x588/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString1", "AHLedgerWindow/Texture6", "stone/840x498/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString1", "AHLedgerWindow/bg", "stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell1/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell2/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell3/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell4/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell5/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
  },
  ["goblinomics stats chars"] = {
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/label", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell5/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/value", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["goblinomics stats crafts"] = {
    { "covered", "AHLedgerWindow/FontString3", "AHLedgerWindow/Texture4", "stone/840x498/normal stone/960x588/normal", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString3", "AHLedgerWindow/Texture6", "stone/840x498/largest stone/840x498/normal", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString3", "AHLedgerWindow/bg", "stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/FontString2", "AHLedgerWindow/Button5", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/FontString2", "AHLedgerWindow/Button6", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/FontString2", "AHLedgerWindow/Button7", "terminal/840x498/normal terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/fs", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString3", "AHLedgerWindow/row/cell1/FontString1", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString3", "AHLedgerWindow/row/cell2/FontString1", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString3", "AHLedgerWindow/row/cell3/FontString1", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString3", "AHLedgerWindow/row/cell4/FontString1", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString3", "AHLedgerWindow/row/cell5/FontString1", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString3", "AHLedgerWindow/row/cell6/FontString1", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics stats durations"] = {
    { "covered", "AHLedgerWindow/FontString2", "AHLedgerWindow/Texture4", "stone/840x498/largest stone/960x588/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString2", "AHLedgerWindow/Texture6", "stone/840x498/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString2", "AHLedgerWindow/bg", "stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell1/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell2/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell3/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell4/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell5/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["goblinomics stats fees"] = {
    { "truncated", "AHLedgerWindow/label", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics stats flips"] = {
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button1", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell3/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["goblinomics stats items"] = {
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button12", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button7", "blizzard/840x498/normal blizzard/960x588/normal stone/840x498/normal stone/960x588/normal terminal/840x498/normal terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/fs", "AHLedgerWindow/fs", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell10/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell12/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell13/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell5/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell6/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell8/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
  },
  ["goblinomics stats losses"] = {
    { "truncated", "AHLedgerWindow/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/name", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
  },
  ["goblinomics stats money"] = {
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/value", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/label", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["goblinomics stats overview"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics stats phases"] = {
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button1", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button2", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button3", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString4", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell1/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell2/FontString1", "", "blizzard/960x588/largest stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell5/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
  },
  ["goblinomics stats records"] = {
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/name", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["goblinomics stats results"] = {
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/value", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString3", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/text", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["goblinomics stats tts"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["ledger item peek"] = {
    { "truncated", "AHLedgerWindow/surface/FontString4", "", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/surface/FontString5", "", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["ledger ledger"] = {
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/totalLabel", "blizzard/840x498/largest stone/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/text", "AHLedgerWindow/totalLabel", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/name", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/text", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["ledger market"] = {
    { "truncated", "AHLedgerWindow/FontString8", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["ledger market item 2"] = {
    { "truncated", "AHLedgerWindow/FontString8", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["ledger market item 3"] = {
    { "truncated", "AHLedgerWindow/FontString8", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["ledger market item 4"] = {
    { "truncated", "AHLedgerWindow/FontString8", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["ledger settings people"] = {
    { "control-overlap", "AHLedgerWindow/cb", "AHLedgerWindow/cb", "terminal/840x498/normal terminal/960x588/normal", "AHL-169" },
    { "control-overlap", "AHLedgerWindow/del", "AHLedgerWindow/del", "terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "control-overlap", "AHLedgerWindow/ren", "AHLedgerWindow/ren", "terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["ledger stats"] = {
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/name", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["ledger stats blackwater"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
  },
  ["ledger stats buyers"] = {
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button1", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button2", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button4", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["ledger stats capital"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
  },
  ["ledger stats categories"] = {
    { "covered", "AHLedgerWindow/FontString1", "AHLedgerWindow/Texture4", "stone/840x498/largest stone/960x588/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString1", "AHLedgerWindow/Texture6", "stone/840x498/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString1", "AHLedgerWindow/bg", "stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell1/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell2/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell3/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell4/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString1", "AHLedgerWindow/row/cell5/FontString1", "blizzard/960x588/largest stone/960x588/largest", "AHL-169" },
  },
  ["ledger stats chars"] = {
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/label", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell5/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/value", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["ledger stats crafts"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
  },
  ["ledger stats durations"] = {
    { "covered", "AHLedgerWindow/FontString2", "AHLedgerWindow/Texture4", "stone/840x498/largest stone/960x588/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString2", "AHLedgerWindow/Texture6", "stone/840x498/largest", "AHL-169" },
    { "covered", "AHLedgerWindow/FontString2", "AHLedgerWindow/bg", "stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell1/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell2/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell3/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell4/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/FontString2", "AHLedgerWindow/row/cell5/FontString1", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["ledger stats fees"] = {
    { "truncated", "AHLedgerWindow/label", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["ledger stats flips"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
  },
  ["ledger stats items"] = {
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button12", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "text-control", "AHLedgerWindow/fs", "AHLedgerWindow/Button7", "blizzard/840x498/normal blizzard/960x588/normal stone/840x498/normal stone/960x588/normal terminal/840x498/normal terminal/960x588/normal", "AHL-169" },
    { "text-overlap", "AHLedgerWindow/fs", "AHLedgerWindow/fs", "blizzard/840x498/normal stone/840x498/normal terminal/840x498/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/fs", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell10/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell12/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell13/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell5/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell6/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
    { "truncated", "AHLedgerWindow/row/cell8/FontString1", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
  },
  ["ledger stats losses"] = {
    { "truncated", "AHLedgerWindow/FontString1", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/name", "", "blizzard/840x498/largest blizzard/840x498/normal stone/840x498/largest stone/840x498/normal terminal/840x498/largest terminal/840x498/normal", "AHL-169" },
  },
  ["ledger stats money"] = {
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/value", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/label", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest blizzard/960x588/normal stone/840x498/largest stone/840x498/normal stone/960x588/largest stone/960x588/normal terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest terminal/960x588/normal", "AHL-169" },
  },
  ["ledger stats overview"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
  },
  ["ledger stats phases"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
  },
  ["ledger stats records"] = {
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/name", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
  ["ledger stats results"] = {
    { "text-overlap", "AHLedgerWindow/label", "AHLedgerWindow/value", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/FontString3", "", "blizzard/840x498/largest blizzard/840x498/normal blizzard/960x588/largest stone/840x498/largest stone/840x498/normal stone/960x588/largest terminal/840x498/largest terminal/840x498/normal terminal/960x588/largest", "AHL-169" },
    { "truncated", "AHLedgerWindow/text", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["ledger stats tts"] = {
    { "truncated", "AHLedgerWindow/sub", "", "blizzard/840x498/largest stone/840x498/largest terminal/840x498/largest", "AHL-169" },
  },
  ["round trip goblinomics"] = {
    { "truncated", "AHLedgerWindow/row/cell7/FontString1", "", "blizzard/840x498/largest blizzard/960x588/largest stone/840x498/largest stone/960x588/largest terminal/840x498/largest terminal/960x588/largest", "AHL-169" },
  },
}
