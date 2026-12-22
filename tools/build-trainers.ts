// Builds ForeverAuctionatorLedger/Source/Data/Trainers.lua: where the profession trainers stand and the highest rank each
// teaches (FAL-619: the Level up train pins set a waypoint to the nearest one). Run with bun (tools/build-recipes.sh runs
// it after build-recipes.ts). Downloads go to the cache tools/pf-data.ts names and are never committed.
//
// Upstreams (licence texts: THIRD_PARTY_NOTICES):
//   - EG Link output (CC BY 4.0, data from Efficient Games, https://efficient.games) at EG_SHA: the trainer windows
//     players opened in the live WoW: Forever client (product wowf, every build): each trainer's services (the rank
//     spells below), where it stands (instance, world and map position), its title and its side. EG Link gives no
//     side for an NPC friendly to both factions.
//   - shagu/pfQuest (MIT, Copyright (c) 2017-2021 Eric Mauser (Shagu)) db/units.lua at PFQUEST_SHA: an NPC's side
//     ("A", "H", "AH" both), read first.
//   - Wago DB2 UiMap of the WoW: Forever client, build WAGO_BUILD: which maps are continents.
// A trainer's side: pfQuest's, else EG Link's, else both when EG Link knows the NPC without a side; an NPC neither
// knows is left out. Its rank: the highest rank spell players saw on it, or its title's rank when higher
// ("Artisan Alchemist", "Master Blacksmith"): a player sees only the ranks their own skill lets them train. Its spot:
// the most seen one on a zone map; seen only on a continent map, the zone map of the nearest NPC anyone saw there,
// with the trainer's map spot worked out from that map's other recorded spots.
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { EG_SHA, PFQUEST_SHA, WAGO_BUILD, root, localPath, egUrl, pfUrl, wagoUrl, fetchAll, lua, csv } from "./pf-data";

// The rank spells of each profession the Level up planner climbs: Apprentice, Journeyman, Expert, Artisan.
const RANKS: Record<string, number[]> = {
  Alchemy: [2259, 3101, 3464, 11611], Blacksmithing: [2018, 3100, 3538, 9785], Cooking: [2550, 3102, 3413, 18260],
  Enchanting: [7411, 7412, 7413, 13920], Engineering: [4036, 4037, 4038, 12656], "First Aid": [3273, 3274, 7924, 10846],
  Leatherworking: [2108, 3104, 3811, 10662], Tailoring: [3908, 3909, 3910, 12180],
};
// The title words of each profession's trainers ("<rank> <noun>"), and the rank each title word stands for.
const NOUNS: Record<string, string[]> = {
  Alchemy: ["Alchemist"], Blacksmithing: ["Blacksmith"], Cooking: ["Cook", "Chef"], Enchanting: ["Enchanter"],
  Engineering: ["Engineer"], "First Aid": ["Physician", "Medic"], Leatherworking: ["Leatherworker"], Tailoring: ["Tailor"],
};
const TITLE_RANK: Record<string, number> = { Apprentice: 1, Journeyman: 2, Expert: 3, Artisan: 4, Master: 4 };
// How far (yards) the nearest NPC on a zone map may stand from a trainer seen only on a continent map.
const NEAR_ZONE = 500;
const out = join(root, "ForeverAuctionatorLedger/Source/Data/Trainers.lua");

type EgPos = { instance?: number; uiMap?: number; mapX?: number; mapY?: number; worldX?: number; worldY?: number };
type EgTrainer = { name?: string; positions?: EgPos[]; services?: Record<string, unknown> };
type Placed = Required<EgPos>;
type PfUnit = { fac?: string };

const text = (pin: string, key: string) => Bun.file(localPath(pin, key)).text();

const placed = (p: EgPos): p is Placed => !!p.uiMap && p.instance !== undefined && p.mapX !== undefined
  && p.mapY !== undefined && p.worldX !== undefined && p.worldY !== undefined;

// The spot seen most among ps (rounded to a yard).
function mostSeen(ps: Placed[]): Placed | undefined {
  const counts = new Map<string, { n: number; p: Placed }>();
  for (const p of ps) {
    const k = `${p.uiMap}:${Math.round(p.worldX)}:${Math.round(p.worldY)}`;
    const c = counts.get(k) || counts.set(k, { n: 0, p }).get(k)!;
    c.n++;
  }
  let best: { n: number; p: Placed } | undefined;
  for (const c of counts.values()) if (!best || c.n > best.n) best = c;
  return best?.p;
}

// A map's spot from a world spot: map x runs with world y, map y with world x, both straight lines; fitted by least
// squares over every spot recorded on the map. undefined when the map has too few spots to fit.
function fitter(ps: Placed[]): ((x: number, y: number) => [number, number]) | undefined {
  if (ps.length < 3) return undefined;
  const line = (u: number[], v: number[]) => {
    const n = u.length, mu = u.reduce((a, b) => a + b, 0) / n, mv = v.reduce((a, b) => a + b, 0) / n;
    let su = 0, suv = 0;
    for (let i = 0; i < n; i++) { su += (u[i] - mu) ** 2; suv += (u[i] - mu) * (v[i] - mv); }
    return su > 0 ? (w: number) => mv + suv / su * (w - mu) : undefined;
  };
  const fx = line(ps.map(p => p.worldY), ps.map(p => p.mapX)), fy = line(ps.map(p => p.worldX), ps.map(p => p.mapY));
  return fx && fy ? (x, y) => [fx(y), fy(x)] : undefined;
}

async function build() {
  await fetchAll([{ pin: EG_SHA, key: "eg/index.json", url: egUrl("index.json") }, { pin: PFQUEST_SHA, key: "pf/units.lua", url: pfUrl("units.lua") },
    { pin: WAGO_BUILD, key: "wago/UiMap.csv", url: wagoUrl("UiMap") }]);
  const index = JSON.parse(await text(EG_SHA, "eg/index.json")) as { products: { wowf: Record<string, Record<string, unknown>> } };
  const order = (b: string) => b.split(".").map(Number).reduce((a, n) => a * 100000 + n, 0);
  const builds = Object.keys(index.products.wowf).sort((a, b) => order(a) - order(b));
  const sets = ["trainers", "npcs", "creature_details.enUS"];
  const has = (b: string, d: string) => index.products.wowf[b][d] !== undefined;
  await fetchAll(builds.flatMap(b => sets.filter(d => has(b, d)).map(d => ({ pin: EG_SHA, key: `eg/${b}/${d}.json`, url: egUrl(`wowf/${b}/${d}.json`) }))));
  const pfUnits = lua(await text(PFQUEST_SHA, "pf/units.lua")) as unknown as Record<string, PfUnit | undefined>;
  // UiMap Type: 0 cosmic, 1 world, 2 continent, 3 zone, 4 dungeon, 5 micro, 6 orphan.
  const mapType = new Map(csv(await text(WAGO_BUILD, "wago/UiMap.csv")).map(m => [Number(m.ID), Number(m.Type)]));
  const zoneMap = (m: number) => (mapType.get(m) ?? 0) >= 3;

  // Every build, oldest first: a trainer's services add up, its positions too; later sides and names win.
  const trainers = new Map<string, { name?: string; services: Set<number>; positions: EgPos[] }>();
  const side = new Map<string, string>(), names = new Map<string, string>(), titles = new Map<string, string>();
  const known = new Set<string>(), seen: Placed[] = [];
  for (const b of builds) {
    const read = async <T>(d: string): Promise<T | undefined> => has(b, d) ? JSON.parse(await text(EG_SHA, `eg/${b}/${d}.json`)) as T : undefined;
    for (const [npc, t] of Object.entries((await read<{ trainers?: Record<string, EgTrainer> }>("trainers"))?.trainers || {})) {
      if (!t) continue;
      const e = trainers.get(npc) || trainers.set(npc, { services: new Set(), positions: [] }).get(npc)!;
      e.name = t.name || e.name;
      for (const s of Object.keys(t.services || {})) e.services.add(Number(s));
      e.positions.push(...(t.positions || []));
    }
    for (const [npc, n] of Object.entries((await read<{ npcs?: Record<string, { side?: string; positions?: EgPos[] }> }>("npcs"))?.npcs || {})) {
      if (!n) continue;
      known.add(npc);
      if (n.side) side.set(npc, n.side);
      for (const p of n.positions || []) if (placed(p)) seen.push(p);
    }
    for (const [npc, c] of Object.entries((await read<{ creatures?: Record<string, { name?: string; title?: string }> }>("creature_details.enUS"))?.creatures || {})) {
      if (c && c.name) names.set(npc, c.name);
      if (c && c.title) titles.set(npc, c.title);
    }
  }

  // Every recorded spot on a zone map, by map, and each map's fitter, made when first asked for.
  const onMap = new Map<number, Placed[]>();
  for (const t of trainers.values()) for (const p of t.positions) if (placed(p)) seen.push(p);
  for (const p of seen) if (zoneMap(p.uiMap)) (onMap.get(p.uiMap) || onMap.set(p.uiMap, []).get(p.uiMap)!).push(p);
  const fits = new Map<number, ReturnType<typeof fitter>>();
  const fitOf = (m: number) => fits.has(m) ? fits.get(m) : fits.set(m, fitter(onMap.get(m) || [])).get(m);
  // A trainer's spot: the most seen one on a zone map; seen only on a continent, the zone map of the nearest NPC
  // recorded there (when within NEAR_ZONE yards and the spot fits on it), else the continent spot.
  const spot = (ps: EgPos[]): Placed | undefined => {
    const ok = ps.filter(placed);
    const zone = mostSeen(ok.filter(p => zoneMap(p.uiMap)));
    if (zone) return zone;
    const p = mostSeen(ok);
    if (!p) return undefined;
    let near: Placed | undefined, nearD = NEAR_ZONE ** 2;
    for (const q of seen) {
      if (q.instance !== p.instance || (mapType.get(q.uiMap) ?? 0) !== 3) continue;
      const d = (q.worldX - p.worldX) ** 2 + (q.worldY - p.worldY) ** 2;
      if (d < nearD) { near = q; nearD = d; }
    }
    const fit = near && fitOf(near.uiMap);
    if (!near || !fit) return p;
    const [mapX, mapY] = fit(p.worldX, p.worldY);
    return mapX >= 0 && mapX <= 1 && mapY >= 0 && mapY <= 1 ? { ...p, uiMap: near.uiMap, mapX, mapY } : p;
  };
  // The rank a trainer's title names for prof ("Artisan Alchemist" 4), or 0.
  const titleRank = (npc: string, prof: string) => {
    const m = /^(\S+) (.+)$/.exec(titles.get(npc) || "");
    return m && NOUNS[prof].includes(m[2]) ? TITLE_RANK[m[1]] || 0 : 0;
  };

  const sideOf = (npc: string) => {
    const fac = pfUnits[npc]?.fac;
    if (fac === "AH") return "";
    if (fac === "A" || fac === "H") return fac;
    const s = side.get(npc);
    return s === "Alliance" ? "A" : s === "Horde" ? "H" : known.has(npc) ? "" : undefined;
  };
  const q = (s: string) => JSON.stringify(s);
  const r = (v: number, d: number) => Number(v.toFixed(d));
  const L: string[] = [];
  L.push(`-- Profession trainers (FAL-619). Generated by tools/build-trainers.ts, don't edit: change the pins there and run`);
  L.push(`-- tools/build-recipes.sh again.`);
  L.push(`-- Upstreams (licence texts in THIRD_PARTY_NOTICES):`);
  L.push(`--   EG Link output (https://github.com/JIVESCORP/eg-link-output-wowf) ${EG_SHA}, data/wowf/<every build>/`);
  L.push(`--     {trainers,npcs,creature_details.enUS}.json: data from Efficient Games (https://efficient.games), licensed under CC BY 4.0`);
  L.push(`--     (https://creativecommons.org/licenses/by/4.0/). Changed: reduced to the trainers of the professions below, their rank`);
  L.push(`--     spells, title, side and most seen spot, merged across builds and reshaped into this table's layout.`);
  L.push(`--   shagu/pfQuest ${PFQUEST_SHA}, db/units.lua: an NPC's side. MIT, Copyright (c) 2017-2021 Eric Mauser (Shagu).`);
  L.push(`--   Wago DB2 UiMap of the WoW: Forever client, build ${WAGO_BUILD}: which maps are continents. Game data (c) Blizzard`);
  L.push(`--     Entertainment.`);
  L.push(`-- A.TrainerData[profession, English] = { { npcID, name, side ("A", "H", "" for both), rank (the highest it teaches: 1`);
  L.push(`--   Apprentice, 2 Journeyman, 3 Expert, 4 Artisan), instance (UnitPosition's continent id), world x (north), world y`);
  L.push(`--   (west), uiMapID, map x, map y (0 to 1) }, ... }, by npcID. Side: pfQuest's, else EG Link's, else both for an NPC EG`);
  L.push(`--   Link knows without one; an NPC neither knows is left out. Rank: the highest rank spell players saw, or the title's.`);
  L.push(`local A = FAL`);
  L.push(`A.TrainerData = {`);
  for (const prof of Object.keys(RANKS).sort()) {
    const rows: string[] = [];
    const ids = [...trainers.keys()].sort((a, b) => Number(a) - Number(b));
    for (const npc of ids) {
      const t = trainers.get(npc)!;
      let rank = 0;
      RANKS[prof].forEach((spell, i) => { if (t.services.has(spell)) rank = i + 1; });
      if (rank) rank = Math.max(rank, titleRank(npc, prof));
      const s = sideOf(npc), p = spot(t.positions);
      if (!rank || s === undefined || !p) continue;
      rows.push(`    {${npc},${q(names.get(npc) || t.name || "?")},${q(s)},${rank},${p.instance},${r(p.worldX!, 1)},${r(p.worldY!, 1)},${p.uiMap},${r(p.mapX!, 4)},${r(p.mapY!, 4)}},`);
    }
    L.push(`  [${q(prof)}] = {`, ...rows, `  },`);
  }
  L.push(`}`);
  writeFileSync(out, L.join("\n") + "\n");
  console.error(`wrote ${out}`);
}

await build();
