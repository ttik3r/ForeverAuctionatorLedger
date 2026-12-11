// Builds ForeverAuctionatorLedger/Source/Data/DropSources.lua: which Classic mobs drop an item worth listing at the
// auction house, so the Farming tab can answer "who drops this?" for an item you never looted. Run with bun
// (tools/build-drops.sh). Downloads go to a folder under /tmp (or $FAL_RECIPES_CACHE) and are never committed; the
// pins (PFQUEST_SHA, NEXUS_SHA) are shared with tools/build-recipes.ts in tools/pf-data.ts. To move to newer data,
// change a pin, run it again and review the diff of the generated file.
//
// Upstreams:
//   - shagu/pfQuest (MIT, Copyright (c) 2017-2021 Eric Mauser (Shagu)) db files at PFQUEST_SHA: items.lua (drop
//     chance per mob `U`, reference loot tables `R`), refloot.lua (the mobs that share a reference loot table),
//     units.lua (levels, spawn zones), enUS/units.lua, enUS/zones.lua and enUS/items.lua (names).
//   - nexus-devs/wow-classic-items (MIT, Copyright (c) 2019 Nakroma) data/json/data.json at NEXUS_SHA: item class,
//     quality and tooltip, to tell what can be sold at the auction house.
// Licence texts: THIRD_PARTY_NOTICES.
//
// The filter (written into the generated file's header too). An item is listed when
//   - nexus has it (an item nexus does not know is not Classic data we can classify), and
//   - its quality is not Poor (grey vendor trash) or Heirloom, and its class is not Quest, and
//   - its tooltip has no "Binds when picked up", "Binds to account", "Soulbound ..." or "Quest Item" line (it can be
//     traded; "Binds when equipped" and "Binds when used" items stay), and
//   - pfQuest gives it a name that is not a retired test entry (OLD..., zzz..., DEPRECATED...), and
//   - at least one mob drops it: a direct drop with a chance above 0, or a reference loot table with member mobs.
// Units with any pfQuest fac value ("A", "H" or "AH": faction NPCs, guards, vendors, trainers) are never listed as
// a source (hostile mobs carry no fac); mobs without a name are not either.
// Per item: up to MAX_MOBS direct mobs by drop chance (mobs with the same name merged: best chance, widest level
// range), each with its level range and the zone where it has the most spawns; and, for reference loot (world
// drops such as Staff of Jordan), the number of member mobs and their level range.
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { NEXUS_SHA, PFQUEST_SHA, root, localPath, nexusUrl, pfUrl, fetchAll, lua } from "./pf-data";

const MAX_MOBS = 8;
const PF_FILES = ["items.lua", "refloot.lua", "units.lua", "enUS/units.lua", "enUS/zones.lua", "enUS/items.lua"];
const out = join(root, "ForeverAuctionatorLedger/Source/Data/DropSources.lua");

type ById<T> = Record<number, T | undefined>;
type PfItem = { U?: Record<string, number>; R?: Record<string, number> };
type PfUnit = { fac?: string; lvl?: string; coords?: Record<string, Record<number, number>> };
type PfRef = { U?: Record<string, number> };
type NexusItem = { itemId: number; name: string; class: string; quality: string; tooltip?: { label?: string }[] };

const text = (pin: string, key: string) => Bun.file(localPath(pin, key)).text();

// A Lua string literal: ASCII as is, anything else as the \ddd bytes of its UTF-8.
function q(s: string): string {
  let r = "";
  for (const b of new TextEncoder().encode(s)) {
    const c = String.fromCharCode(b);
    if (c === "\\" || c === '"') r += "\\" + c;
    else if (b < 32 || b > 126) r += "\\" + String(b).padStart(3, "0");
    else r += c;
  }
  return `"${r}"`;
}

// "24-25" -> [24, 25]; "60" -> [60, 60]; anything else -> null.
function levels(lvl: string | undefined): [number, number] | null {
  const m = /^(\d+)(?:-(\d+))?$/.exec(lvl || "");
  if (!m) return null;
  const a = Number(m[1]), b = m[2] ? Number(m[2]) : a;
  return a > 0 ? [Math.min(a, b), Math.max(a, b)] : null;
}

const BOUND = /^(Binds when picked up|Binds to account|Soulbound|Quest Item)/;

async function build() {
  await fetchAll([
    { pin: NEXUS_SHA, key: "nexus/data.json", url: nexusUrl },
    ...PF_FILES.map(f => ({ pin: PFQUEST_SHA, key: `pf/${f}`, url: pfUrl(f) })),
  ]);
  const pf = (f: string) => text(PFQUEST_SHA, `pf/${f}`);
  const nexus = JSON.parse(await text(NEXUS_SHA, "nexus/data.json")) as NexusItem[];
  const pfItems = lua(await pf("items.lua")) as unknown as ById<PfItem>;
  const refloot = lua(await pf("refloot.lua")) as unknown as ById<PfRef>;
  const pfUnits = lua(await pf("units.lua")) as unknown as ById<PfUnit>;
  const unitNames = lua(await pf("enUS/units.lua")) as unknown as ById<string>;
  const zoneNames = lua(await pf("enUS/zones.lua")) as unknown as ById<string>;
  const itemNames = lua(await pf("enUS/items.lua")) as unknown as ById<string>;

  const nex = new Map<number, NexusItem>();
  for (const x of nexus) nex.set(x.itemId, x);

  const zoneList: string[] = [];
  const zoneIdx = new Map<number, number>();
  // The zone where a unit has the most spawn points (index into zoneList), 0 when it has none we can name.
  const zoneOf = (unit: PfUnit | undefined): number => {
    const counts = new Map<number, number>();
    for (const c of Object.values((unit && unit.coords) || {})) if (zoneNames[c[3]]) counts.set(c[3], (counts.get(c[3]) || 0) + 1);
    let best = 0, n = 0;
    for (const [z, k] of [...counts].sort((a, b) => a[0] - b[0])) if (k > n) { best = z; n = k; }
    if (!best) return 0;
    if (!zoneIdx.has(best)) { zoneList.push(zoneNames[best]!); zoneIdx.set(best, zoneList.length); }
    return zoneIdx.get(best)!;
  };

  const friendly = (id: number) => !!(pfUnits[id] || {}).fac;

  const skipped: Record<string, number> = {};
  const skip = (why: string) => { skipped[why] = (skipped[why] || 0) + 1; };
  const mobList: string[] = []; // "name|min|max|zone"; shared by every item that has the same string
  const mobIdx = new Map<string, number>();
  const mobOf = (s: string) => {
    let i = mobIdx.get(s);
    if (!i) { mobList.push(s); i = mobList.length; mobIdx.set(s, i); }
    return i;
  };

  type Row = { id: number; name: string; row: string; direct: boolean; world: boolean };
  const rows: Row[] = [];
  for (const [key, it] of Object.entries(pfItems)) {
    if (!it || (!it.U && !it.R)) continue;
    const id = Number(key), nx = nex.get(id);
    if (!nx) { skip("not in nexus"); continue; }
    if (nx.quality === "Poor" || nx.quality === "Heirloom" || nx.class === "Quest") { skip("poor, heirloom or quest class"); continue; }
    if ((nx.tooltip || []).some(t => BOUND.test(t.label || ""))) { skip("bound or quest item"); continue; }
    const name = itemNames[id] || nx.name;
    if (!name || /^(OLD|zzz|DEPRECATED)/.test(name) || name.includes("\n")) { skip("no usable name"); continue; }

    // Direct drops: merge mobs of the same name.
    type Mob = { name: string; pct: number; min: number; max: number; zone: number; zoneN: number };
    const byName = new Map<string, Mob>();
    for (const [u, v] of Object.entries(it.U || {})) {
      const uid = Number(u), pct = Math.round(Number(v) * 100) / 100, n = unitNames[uid];
      if (!n || !(pct > 0) || n.includes("|") || friendly(uid)) continue;
      const unit = pfUnits[uid], lv = levels(unit && unit.lvl), zone = zoneOf(unit);
      const cur = byName.get(n);
      if (!cur) byName.set(n, { name: n, pct, min: lv ? lv[0] : 0, max: lv ? lv[1] : 0, zone, zoneN: Object.keys((unit && unit.coords) || {}).length });
      else {
        cur.pct = Math.max(cur.pct, pct);
        if (lv) { cur.min = cur.min ? Math.min(cur.min, lv[0]) : lv[0]; cur.max = Math.max(cur.max, lv[1]); }
        const zn = Object.keys((unit && unit.coords) || {}).length;
        if (zone && zn > cur.zoneN) { cur.zone = zone; cur.zoneN = zn; }
      }
    }
    const direct = [...byName.values()].sort((a, b) => b.pct - a.pct || (a.name < b.name ? -1 : 1)).slice(0, MAX_MOBS);

    // Reference loot: the member mobs of every table the item is in, each counted once.
    const members = new Set<number>();
    for (const r of Object.keys(it.R || {})) for (const u of Object.keys((refloot[Number(r)] || {}).U || {})) if (unitNames[Number(u)] && !friendly(Number(u))) members.add(Number(u));
    let wmin = 0, wmax = 0;
    for (const u of members) {
      const lv = levels((pfUnits[u] || {}).lvl);
      if (lv) { wmin = wmin ? Math.min(wmin, lv[0]) : lv[0]; wmax = Math.max(wmax, lv[1]); }
    }
    if (!direct.length && !members.size) { skip("no mob drops it"); continue; }

    const dm = direct.map(m => `${mobOf(`${m.name}|${m.min}|${m.max}|${m.zone}`)}:${m.pct}`).join(",");
    rows.push({ id, name, row: members.size ? `${dm};${members.size},${wmin},${wmax}` : dm, direct: direct.length > 0, world: members.size > 0 });
  }
  // Search order: lowercase name, then id.
  rows.sort((a, b) => { const x = a.name.toLowerCase(), y = b.name.toLowerCase(); return x < y ? -1 : x > y ? 1 : a.id - b.id; });

  const body = `-- Drop sources (FAL-390). Generated by tools/build-drops.ts, don't edit: change the pins there and run
-- tools/build-drops.sh again.
-- Upstreams (licence texts in THIRD_PARTY_NOTICES), original Classic data, not checked in Forever:
--   shagu/pfQuest ${PFQUEST_SHA}, db/items.lua, db/refloot.lua, db/units.lua, db/enUS/units.lua, db/enUS/zones.lua,
--     db/enUS/items.lua. MIT, Copyright (c) 2017-2021 Eric Mauser (Shagu).
--   nexus-devs/wow-classic-items ${NEXUS_SHA}, data/json/data.json. MIT, Copyright (c) 2019 Nakroma.
-- Filter: an item is listed when nexus knows it, its quality is not Poor or Heirloom, its class is not Quest, its
--   tooltip has no "Binds when picked up", "Binds to account", "Soulbound" or "Quest Item" line, pfQuest names it
--   (not an OLD/zzz/DEPRECATED entry) and at least one mob drops it (a direct chance above 0, or a reference loot
--   table with member mobs). Units with a pfQuest fac value (faction NPCs) never count as a source. Per item: up to ${MAX_MOBS} direct mobs by chance (same-name mobs merged), and for reference
--   loot (world drops) the member mob count and level range.
-- ids[i], names[i], rows[i] describe one item, sorted by lowercase name then id (the order Search returns).
-- rows[i] = "mob:pct,mob:pct;count,minLevel,maxLevel": mob indexes mobs[], pct in percent, the part after ";"
--   present for reference loot. mobs[n] = "name|minLevel|maxLevel|zone" (zone indexes zones[], 0 none, level 0 unknown).
-- The table is built by A.DropDataBuild on first use (Ledger/DropSources.lua, DS.Data), so a session that never asks
-- for a drop source never holds it.
local A = AHLedger
A.DropDataBuild = function()
return {
  build = ${q(PFQUEST_SHA.slice(0, 7) + "/" + NEXUS_SHA.slice(0, 7))},
  zones = { ${zoneList.map(q).join(", ")} },
  mobs = {
${mobList.map(q).join(",\n")},
  },
  ids = {
${chunk(rows.map(r => r.id), 16)},
  },
  names = {
${rows.map(r => q(r.name)).join(",\n")},
  },
  rows = {
${rows.map(r => q(r.row)).join(",\n")},
  },
}
end
`;
  mkdirSync(dirname(out), { recursive: true });
  writeFileSync(out, body);
  const both = rows.filter(r => r.direct && r.world).length;
  console.log(`wrote ${out}: ${rows.length} items (${rows.filter(r => r.direct).length} with direct mobs, ${rows.filter(r => r.world).length} with reference loot, ${both} both), ${mobList.length} mob strings, ${zoneList.length} zones, ${Buffer.byteLength(body)} bytes`);
  console.log(`left out: ${JSON.stringify(skipped)}`);
}

function chunk(nums: number[], n: number): string {
  const lines: string[] = [];
  for (let i = 0; i < nums.length; i += n) lines.push(nums.slice(i, i + n).join(","));
  return lines.join(",\n");
}

await build();
