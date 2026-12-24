# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

The shipped surface is the WoW: Forever game client (Lua frames, Interface 16001). The browser playground (`playground/`) runs the same Lua in a mock client and is where UI is iterated and checked. Platform is recorded as `web` because that is the closest supported value: the design language is the game's, not iOS or Android.

## Users

WoW: Forever players who use Auctionator. The addon is released publicly.

- **Ledger mode** (default): casual to regular AH sellers who want to know what they really earned after the AH cut, deposits, cancels and expiries, at the AH or away from it.
- **Goblinomics mode**: goldmakers who want a ranked plan of next actions (relist, snipe, craft, disenchant, vendor) within their gold, bag slots and minutes.

## Product Purpose

Track what a player actually earns on the auction house, then use that history to find deals and suggest what to sell. Success: the numbers match the gold the player really made, and the next profitable action is obvious.

## Positioning

An Auctionator plugin, not a replacement AH: it takes Auctionator's prices and never scans. Profit comes from the game's actual cut and deposits. It works fully offline in the client, with no companion app, server prices or public database. Everything comes from the player's own history.

## Operating Context

- Two entry points: a narrow side panel docked to the AH window, and the full standalone window (minimap button, addon compartment, panel), usable away from the AH.
- One title-bar switch changes the workspace between Ledger mode (Ledger, Activity, Market, Bags, Stats) and Goblinomics (trading navigation that opens on the Ledger page, with Activity, Bags and Stats as tabs too). Both use the same history, prices and watchlists.
- The switch on each feature card in Settings turns that feature off, live: the Market, Bags and Stats pages, the Sniper, Crafts, Disenchant and Vendor tools, the Auction House panel, the minimap button, tooltip lines and the cooldown and mail alerts. Plan, Ledger, Activity, Settings and the price recorder are core.
- Data is account-wide SavedVariables; imports from Journalator, Forever Profiteer, TSM and Auctionator posts exist with undo.

## Capabilities and Constraints

- Interface 16001 (WoW: Forever). Auctionator is required and is the only price source. Never copy Auctionator code.
- Auctionator is reached only from `Source/Integration/`: no other file names its global (`Auctionator`, `AuctionatorTabs_Selling`, ...) or its saved variables (`AUCTIONATOR_POSTING_HISTORY`), `Auctionator.API.v1` included. Prefer `Auctionator.API.v1`. An internal (its price database, event bus, tooltip hook, formatters, Selling tab, posting history) is allowed only there, behind a wrapper that is `pcall`-guarded and has a fallback when the internal is missing: no data, `nil`, `false`, our own formatter, or a one-line reason for the player. `tests/integration_rule.lua` scans `Source/` for the rule and stubs each internal away.
- One purchase per hardware event: no auto-buy, no unattended scan. No posting, cancel, mail or vendor automation.
- Store the AH cut and deposit from game data, never hardcoded percentages.
- Looks like Classic WoW and Auctionator: Blizzard frame outside, the addon's own skin inside. The supported skins are Stone, Classic and Terminal, plus EllesmereUI while EllesmereUI is loaded, switched live; the standalone window follows the one the player picks.
- Helpers that attach to a default Blizzard window (the AH helper panel, and any like it) always use the Classic skin. Other helpers either keep a fixed skin or follow the selected one.
- The player's text size scales all UI; layouts must hold at the minimum window size and the largest text size.
- Iterate in the browser playground before deploying. The HTML/CSS detector and live element picking do not apply: the playground draws the Lua UI on a canvas.
- Terminology: Ledger mode, Goblinomics (name is fixed), Plan (the daily plan), Desk-style Ledger page, Activity, Market, Stats, Sniper, Crafts, Disenchant, Vendor, Bags, Blackwater (the 15% neutral AH).

## Brand Commitments

- Name: Auctionator Goblin (AGB for short). Mode names: Ledger mode and Goblinomics.
- Assets: `AuctionatorGoblin/Media/Goblinomics.tga` (goblin in a jewelled top hat; the logo and the Goblinomics switch, always in colour, its ring lit when the mode is on), `Media/Cog.tga`.
- Voice: plain, short, factual player-facing text.

## Evidence on Hand

- Playground demo data: `playground/data/dummy.lua` (invented characters and trades; not real player data).
- No testimonials, user counts, reviews or press exist; do not fabricate any.

## Product Principles

1. Real numbers over estimates: every figure traces to recorded events and the game's own fees.
2. Plug into Auctionator, never replace it.
3. Offline and self-contained: nothing leaves the client.
4. The player stays in control: suggestions and one-press actions, no automation of protected actions.
5. Two workspaces, one truth: Ledger mode for accounting, Goblinomics for trading, over the same data.

## Accessibility & Inclusion

The addon's text-size setting is the requirement: every page must stay readable and free of overlaps as text grows.
