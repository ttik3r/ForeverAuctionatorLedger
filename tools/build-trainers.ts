// Builds ForeverAuctionatorLedger/Source/Data/Trainers.lua: where the profession trainers stand and the highest rank each
// teaches (FAL-619: the Level up train pins set a waypoint to the nearest one). Run with bun (tools/build-recipes.sh runs
// it after build-recipes.ts). Downloads go to the cache tools/pf-data.ts names and are never committed.
//
// Upstreams (licence texts: THIRD_PARTY_NOTICES):
//   - EG Link output (CC BY 4.0, data from Efficient Games, https://efficient.games) at EG_SHA: the trainer windows
//     players opened in the live WoW: Forever client (product wowf, every build): each trainer's services (the rank
//     spells below), where it stands (instance, world and map position) and its side.
//   - shagu/pfQuest (MIT, Copyright (c) 2017-2021 Eric Mauser (Shagu)) db/units.lua at PFQUEST_SHA: an NPC's side when
//     EG Link has none ("AH": both).
// A trainer teaches every rank up to the highest rank spell players saw on it. A trainer with no known side is left
// out, so a waypoint never leads to a hostile one.
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { EG_SHA, PFQUEST_SHA, root, localPath, egUrl, pfUrl, fetchAll, lua } from "./pf-data";

// The rank spells of each profession the Level up planner climbs: Apprentice, Journeyman, Expert, Artisan.
const RANKS: Record<string, number[]> = {
  Alchemy: [2259, 3101, 3464, 11611], Blacksmithing: [2018, 3100, 3538, 9785], Cooking: [2550, 3102, 3413, 18260],
  Enchanting: [7411, 7412, 7413, 13920], Engineering: [4036, 4037, 4038, 12656], "First Aid": [3273, 3274, 7924, 10846],
  Leatherworking: [2108, 3104, 3811, 10662], Tailoring: [3908, 3909, 3910, 12180],
};
const out = join(root, "ForeverAuctionatorLedger/Source/Data/Trainers.lua");

type EgPos = { instance?: number; uiMap?: number; mapX?: number; mapY?: number; worldX?: number; worldY?: number };
type EgTrainer = { name?: string; positions?: EgPos[]; services?: Record<string, unknown> };
type PfUnit = { fac?: string };

const text = (pin: string, key: string) => Bun.file(localPath(pin, key)).text();

// The spot a trainer was seen at most (rounded to a yard), on its most seen map.
function spot(ps: EgPos[]): EgPos | undefined {
  const ok = ps.filter(p => p.uiMap && p.instance !== undefined && p.mapX !== undefined && p.mapY !== undefined
    && p.worldX !== undefined && p.worldY !== undefined);
  const counts = new Map<string, { n: number; p: EgPos }>();
  for (const p of ok) {
    const k = `${p.uiMap}:${Math.round(p.worldX!)}:${Math.round(p.worldY!)}`;
    const c = counts.get(k) || counts.set(k, { n: 0, p }).get(k)!;
    c.n++;
  }
  let best: { n: number; p: EgPos } | undefined;
  for (const c of counts.values()) if (!best || c.n > best.n) best = c;
  return best?.p;
}

async function build() {
  await fetchAll([{ pin: EG_SHA, key: "eg/index.json", url: egUrl("index.json") }, { pin: PFQUEST_SHA, key: "pf/units.lua", url: pfUrl("units.lua") }]);
  const index = JSON.parse(await text(EG_SHA, "eg/index.json")) as { products: { wowf: Record<string, Record<string, unknown>> } };
  const order = (b: string) => b.split(".").map(Number).reduce((a, n) => a * 100000 + n, 0);
  const builds = Object.keys(index.products.wowf).sort((a, b) => order(a) - order(b));
  const sets = ["trainers", "npcs", "creature_details.enUS"];
  const has = (b: string, d: string) => index.products.wowf[b][d] !== undefined;
  await fetchAll(builds.flatMap(b => sets.filter(d => has(b, d)).map(d => ({ pin: EG_SHA, key: `eg/${b}/${d}.json`, url: egUrl(`wowf/${b}/${d}.json`) }))));
  const pfUnits = lua(await text(PFQUEST_SHA, "pf/units.lua")) as unknown as Record<string, PfUnit | undefined>;

  // Every build, oldest first: a trainer's services add up, its positions too; later sides and names win.
  const trainers = new Map<string, { name?: string; services: Set<number>; positions: EgPos[] }>();
  const side = new Map<string, string>(), names = new Map<string, string>();
  for (const b of builds) {
    const read = async <T>(d: string): Promise<T | undefined> => has(b, d) ? JSON.parse(await text(EG_SHA, `eg/${b}/${d}.json`)) as T : undefined;
    for (const [npc, t] of Object.entries((await read<{ trainers?: Record<string, EgTrainer> }>("trainers"))?.trainers || {})) {
      if (!t) continue;
      const e = trainers.get(npc) || trainers.set(npc, { services: new Set(), positions: [] }).get(npc)!;
      e.name = t.name || e.name;
      for (const s of Object.keys(t.services || {})) e.services.add(Number(s));
      e.positions.push(...(t.positions || []));
    }
    for (const [npc, n] of Object.entries((await read<{ npcs?: Record<string, { side?: string }> }>("npcs"))?.npcs || {})) if (n && n.side) side.set(npc, n.side);
    for (const [npc, c] of Object.entries((await read<{ creatures?: Record<string, { name?: string }> }>("creature_details.enUS"))?.creatures || {})) if (c && c.name) names.set(npc, c.name);
  }

  const sideOf = (npc: string) => {
    const fac = pfUnits[npc]?.fac;
    if (fac === "AH") return "";
    if (fac === "A" || fac === "H") return fac;
    const s = side.get(npc);
    return s === "Alliance" ? "A" : s === "Horde" ? "H" : undefined;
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
  L.push(`--     spells, side and most seen spot, merged across builds and reshaped into this table's layout.`);
  L.push(`--   shagu/pfQuest ${PFQUEST_SHA}, db/units.lua: an NPC's side. MIT, Copyright (c) 2017-2021 Eric Mauser (Shagu).`);
  L.push(`-- A.TrainerData[profession, English] = { { npcID, name, side ("A", "H", "" for both), rank (the highest it teaches: 1`);
  L.push(`--   Apprentice, 2 Journeyman, 3 Expert, 4 Artisan), instance (UnitPosition's continent id), world x (north), world y`);
  L.push(`--   (west), uiMapID, map x, map y (0 to 1) }, ... }, by npcID. A trainer players never saw a side for is left out.`);
  L.push(`local A = FAL`);
  L.push(`A.TrainerData = {`);
  for (const prof of Object.keys(RANKS).sort()) {
    const rows: string[] = [];
    const ids = [...trainers.keys()].sort((a, b) => Number(a) - Number(b));
    for (const npc of ids) {
      const t = trainers.get(npc)!;
      let rank = 0;
      RANKS[prof].forEach((spell, i) => { if (t.services.has(spell)) rank = i + 1; });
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
