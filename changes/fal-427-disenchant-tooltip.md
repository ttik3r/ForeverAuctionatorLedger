---
section: fixed
---
- **The item tooltip lists the disenchant materials and chances in game, and
  enchanter-made wands get no disenchant value (FAL-427).** The tooltip read
  item facts through a lookup the WoW: Forever client lacks, so it fell back to
  Auctionator's bare price with no materials; your disenchants were saved
  without the item's quality and level, so they never added up to measured
  chances. Both now read the client's item facts. Gear the game won't let you
  disenchant (Lesser and Greater Magic Wand, Lesser and Greater Mystic Wand,
  PvP rank rewards and more, from the client's own item flags) no longer shows
  a disenchant value on the tooltip, in the sell advice or on the Disenchant
  tab.
