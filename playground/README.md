# AH Ledger playground

Runs the addon's real Lua files in a browser against a WoW UI mock, so UI changes can be tried without the game.

```
python3 -m http.server 8000      # from the repo root
open http://localhost:8000/playground/
```

- `wow/` plain-Lua WoW UI mock (frames, anchors, templates, input, draw list); runs under Lua 5.1 and 5.4. Loads the `.toc` at run time.
- `data/dummy.lua` synthetic items, 90 days of prices, a mock Auctionator and a generated `AHLEDGER_DB` (seeded).
- `app.js` loads wasmoon 1.16.0 from jsDelivr, runs the Lua and paints the draw list on a canvas.
- Side panel: mode switch, Reload Lua (re-fetches every file), Randomize data (new seed), Fire Auctionator scan, slash input, chat, Lua errors, missing-API warnings.
- Headless check: `lua5.1 tests/ui_smoke.lua` from the repo root.
- Art: `python3 playground/fetch_art.py` (repo root, about 0.8 MB) downloads the item and spell icons, the tiled rock, marble and dialog backgrounds, and converts the addon's `Media/Cog.tga` and `Logo.tga` into `art/` (git-ignored: the images are Blizzard's). Item icons are cropped by `SetTexCoord`; `data/icons.lua` names the real icon of each fake item. Anything not downloaded keeps a drawn stand-in (`texStyle` in `wow/render.lua`, `drawItemIcon` and `drawSlate` in `app.js`); other textures (borders, buttons, checkmarks) are always stand-ins.
- `?skin=blizzard` picks a skin (stone, blizzard = Classic, midnight).
- Screenshots go in `screenshots/` (git-ignored).
