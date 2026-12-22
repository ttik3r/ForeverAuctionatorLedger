// Builds ForeverAuctionatorLedger/Source/Data/RecipeSources.lua: where each profession recipe item is learned,
// what it teaches and what it makes; and Source/Data/NoDisenchant.lua: the gear the client flags as not
// disenchantable. Run with bun (tools/build-recipes.sh). Downloads go to a folder under /tmp
// (or $FAL_RECIPES_CACHE) and are never committed. Every upstream is pinned below; to move to newer data, change a
// pin, run it again and review the diff of the generated files.
//
// Upstreams:
//   - Wago DB2 CSVs of the WoW: Forever client (product wowf), build WAGO_BUILD: which recipe items exist in
//     Forever, their profession and skill, the spell each teaches, its product and materials, the faction and
//     standing a recipe item needs (ItemSparse, Faction), the skill-up colours of every recipe spell and the
//     profession spells no recipe item teaches (SkillLineAbility): those the trainer teaches and those learned with the profession. The client has no
//     trainer table (the price a trainer asks is not in it); SkillLineAbility's MinSkillLineRank is the skill a
//     recipe needs where it is a real value. Game data is Blizzard's; wago.tools serves the CSVs for public use.
//   - nexus-devs/wow-classic-items (MIT, Copyright (c) 2019 Nakroma) data/json/data.json at NEXUS_SHA: vendor
//     price and quest of Classic recipes.
//   - shagu/pfQuest (MIT, Copyright (c) 2017-2021 Eric Mauser (Shagu)) db files at PFQUEST_SHA: the vendors and
//     mobs of each Classic recipe, NPC names, factions and zones.
//   - EG Link output (CC BY 4.0, data from Efficient Games, https://efficient.games) at EG_SHA: what players recorded
//     in the live WoW: Forever client (product wowf, every build; the beta's wow_classic_beta is left out): the vendors
//     selling each recipe item and their price, the mobs seen dropping one, and the fee and skill each trainer recipe
//     asks. The Wago UiMap table names the zones of its positions.
//   - Polestar's recordings (CC BY 4.0, the Polestar authors, https://github.com/Polestar-Guides/polestar)
//     data/codex/recorded.json at POLESTAR_SHA: what established players of its Polestar Recorder saw in the live
//     client, trusted facts only: the vendors selling each recipe item and the mobs dropping one, with a drop chance
//     where enough players looted the mob.
// Licence texts: THIRD_PARTY_NOTICES.
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { NEXUS_SHA, PFQUEST_SHA, EG_SHA, POLESTAR_SHA, root, localPath, nexusUrl, pfUrl, egUrl, polestarUrl, fetchAll, lua } from "./pf-data";

const WAGO_BUILD = "1.60.1.71542";
// Recipe items from this id up that the Classic data does not have are new in Forever. Below it, items the
// Classic data lacks are Season of Discovery or later leftovers in the client's tables: left out.
const FOREVER_MIN_ID = 248000;
const MAX_VENDORS = 3;
const MAX_MOBS = 3;

const WAGO_TABLES = ["Item", "ItemSparse", "ItemXItemEffect", "ItemEffect", "SpellEffect", "SpellReagents", "SkillLineAbility", "Faction", "UiMap", "CurrencyTypes"];
const PF_FILES = ["items.lua", "units.lua", "quests.lua", "enUS/units.lua", "enUS/zones.lua"];
// EG Link datasets read from each wowf build. The index lists which datasets a build has.
// creature_details.enUS: every creature's name in English (from the game's cache); the other datasets name NPCs in
// whatever language the recording player's client used.
const EG_DATASETS = ["vendors", "loot", "trainers", "npcs", "creature_details.enUS"];

// Skill line -> profession name as the client's profession window names it (Recorder/Recipes.lua stores that).
const PROFS: Record<string, string> = {
  "171": "Alchemy", "164": "Blacksmithing", "185": "Cooking", "333": "Enchanting", "202": "Engineering",
  "129": "First Aid", "2942": "First Aid", "165": "Leatherworking", "197": "Tailoring",
};
const PROF_LIST = [...new Set(Object.values(PROFS))].sort();

const out = join(root, "ForeverAuctionatorLedger/Source/Data/RecipeSources.lua");
const outNoDE = join(root, "ForeverAuctionatorLedger/Source/Data/NoDisenchant.lua");
// ItemSparse Flags_0 bit "no disenchant" (ITEM_FLAG_NO_DISENCHANT).
const NO_DISENCHANT_FLAG = 0x8000;
// Not disenchantable but missing from the client's ItemSparse (the server sends it): Greater Mystic Wand, made by
// Enchanting like the three wands the table flags.
const EXTRA_NO_DE = [11290];

const urls: Record<string, string> = {};
for (const t of WAGO_TABLES) urls[`wago/${t}.csv`] = `https://wago.tools/db2/${t}/csv?build=${WAGO_BUILD}`;
urls["nexus/data.json"] = nexusUrl;
for (const f of PF_FILES) urls[`pf/${f}`] = pfUrl(f);
urls["eg/index.json"] = egUrl("index.json");
urls["polestar/recorded.json"] = polestarUrl;

// A download lives under a folder named after its pin, so a changed pin never reuses an old file.
const pinOf = (key: string) => key.startsWith("wago/") ? WAGO_BUILD : key.startsWith("nexus/") ? NEXUS_SHA : key.startsWith("eg/") ? EG_SHA
  : key.startsWith("polestar/") ? POLESTAR_SHA : PFQUEST_SHA;
const local = (key: string) => localPath(pinOf(key), key);


const text = (key: string) => Bun.file(local(key)).text();

// ## CSV (quoted fields, "" escapes) ---------------------------------------------------------------------------
function csv(src: string): Record<string, string>[] {
  const rows: string[][] = [];
  let row: string[] = [], f = "", q = false;
  for (let i = 0; i < src.length; i++) {
    const c = src[i];
    if (q) {
      if (c === '"') { if (src[i + 1] === '"') { f += '"'; i++; } else q = false; } else f += c;
    } else if (c === '"') q = true;
    else if (c === ",") { row.push(f); f = ""; }
    else if (c === "\n") { row.push(f); rows.push(row); row = []; f = ""; }
    else if (c !== "\r") f += c;
  }
  if (f !== "" || row.length) { row.push(f); rows.push(row); }
  const head = rows[0];
  return rows.slice(1).filter(r => r.length === head.length).map(r => Object.fromEntries(head.map((k, i) => [k, r[i]])));
}

// The shapes of the pfQuest and nexus files this reads (only the fields used). The files are pinned by commit, so
// their layout is known: the parsed values are cast to these shapes, not validated.
type ById<T> = Record<number, T | undefined>;
type PfItem = { V?: Record<string, number>; U?: Record<string, number>; O?: Record<string, number> };
// Lua arrays parse into objects keyed from 1: a coords entry { x, y, zone, respawn } is { 1: x, 2: y, 3: zone, 4: respawn }.
type PfUnit = { fac?: string; coords?: Record<string, Record<number, number>> };
type PfQuest = { start?: { U?: Record<string, number> } };
type Costs = Record<string, number>;
type NexusItem = { itemId: number; class: string; source?: { category: string; cost?: number; quests?: { questId: number }[] } };
// The EG Link output's files (only the fields used). Pinned by commit, so the layout is known: cast, not validated.
type EgPos = { uiMap?: number };
type EgVendor = {
  name?: string; positions?: EgPos[]; visits?: number;
  entries?: Record<string, { itemId?: number; costs?: Costs; bartered?: Record<string, Costs>; costItems?: { currencyId?: number; itemId?: number; amount?: number }[] }>;
};
type EgLoot = { sources?: Record<string, { positions?: EgPos[]; items?: Record<string, { drops?: number }> }> };
type EgTrainer = { services?: Record<string, { costs?: Costs; bartered?: Record<string, Costs>; skillRank?: number }> };
// A vendor seen selling a recipe item in Forever: its price is the highest of its standings (no reputation discount),
// cur and amt what it asks besides gold (a currency id, or minus an item id) and how many, fac its side ("A", "H" or "" when no player recorded it), map the UiMap
// it stands on most, zone that map's index into the emitted zones (or zname's, the zone name of a vendor only Polestar
// saw), visits how often EG Link saw it, voters how many Polestar players did (a vendor only Polestar saw).
type Sold = { npc: number; name: string; map: number; zone?: number; zname?: string; price?: number; cur?: number; amt?: number; fac: string; visits: number; voters?: number };
// Polestar's data/codex/recorded.json (only the fields used): per NPC, the items its loot windows or merchant list held.
type PsRecorded = {
  drops?: Record<string, { items?: Record<string, { voters: number; chance: number | null; trusted: boolean }> }>;
  vendors?: Record<string, Record<string, { voters: number; trusted: boolean }>>;
};

// ## Build ------------------------------------------------------------------------------------------------------
type Row = {
  id: number; prof: number; skill: number; kind: string; spell: number; out?: number; outQty?: number;
  reagents?: number[]; cost?: number; vendors?: number[]; mobs?: [number, number][]; mobCount?: number; quest?: number;
  faction?: number; rep?: number; forever?: boolean;
};
// A spell a profession trainer teaches: its skill-up colours are SkillLineAbility's yellow (TrivialSkillLineRankLow) and
// grey (TrivialSkillLineRankHigh), its skill (orange) the MinSkillLineRank where that is a real value, else the skill a
// Forever trainer asked for it (EG Link); fee is that trainer's price. An enchant (an Enchanting spell that enchants an
// item) makes no item: no out or outQty.
type Trainer = { spell: number; prof: number; yellow: number; grey: number; orange?: number; fee?: number; out?: number; outQty?: number; reagents: number[]; starter: boolean };
// The skill-up thresholds of one recipe spell. Orange is the skill the recipe needs (MinSkillLineRank).
type Levels = { yellow: number; grey: number; orange?: number };
// SkillLineAbility's MinSkillLineRank is 1 for nearly every row (a placeholder); a real skill is above 1 and no higher
// than the yellow colour. Anything else is no skill (undefined).
const realSkill = (min: string, yellow: number): number | undefined => {
  const m = Number(min);
  return m > 1 && m <= yellow ? m : undefined;
};

async function build() {
  await fetchAll(Object.entries(urls).map(([key, url]) => ({ pin: pinOf(key), key, url })));
  const [item, sparse, ixe, ie, se, sr, sla, fac, uiMap, currency] = await Promise.all(WAGO_TABLES.map(async t => csv(await text(`wago/${t}.csv`))));
  const nexus = JSON.parse(await text("nexus/data.json")) as NexusItem[];
  const pfItems = lua(await text("pf/items.lua")) as unknown as ById<PfItem>;
  const pfUnits = lua(await text("pf/units.lua")) as unknown as ById<PfUnit>;
  const pfQuests = lua(await text("pf/quests.lua")) as unknown as ById<PfQuest>;
  const pfNames = lua(await text("pf/enUS/units.lua")) as unknown as ById<string>;
  const pfZones = lua(await text("pf/enUS/zones.lua")) as unknown as ById<string>;

  const classOf = new Map(item.map(r => [r.ID, r.ClassID]));
  const effect = new Map(ie.map(r => [r.ID, r]));
  const learns = new Map<string, string>(); // item -> taught spell (an "on learn" item effect)
  for (const r of ixe) {
    const e = effect.get(r.ItemEffectID);
    if (e && e.TriggerType === "6" && Number(e.SpellID) > 0) learns.set(r.ItemID, e.SpellID);
  }
  const creates = new Map<string, [number, number]>(); // spell -> [item, qty]
  for (const r of se) if (r.Effect === "24" && Number(r.EffectItemType) > 0 && r.EffectIndex === "0")
    creates.set(r.SpellID, [Number(r.EffectItemType), Math.max(1, Math.round(Number(r.EffectBasePointsF) || 1))]);
  const reagents = new Map<string, number[]>();
  for (const r of sr) {
    const flat: number[] = [];
    for (let k = 0; k < 8; k++) {
      const id = Number(r[`Reagent_${k}`]), n = Number(r[`ReagentCount_${k}`]);
      if (id > 0 && n > 0) flat.push(id, n);
    }
    if (flat.length) reagents.set(r.SpellID, flat);
  }
  const nex = new Map<number, NexusItem>();
  for (const x of nexus) if (x.class === "Recipe") nex.set(x.itemId, x);

  const factionName = new Map(fac.map(r => [r.ID, r.Name_lang]));
  const factionsUsed = new Set<number>();
  const rows: Row[] = [];
  const skipped: Record<string, number> = {};
  const skip = (why: string) => { skipped[why] = (skipped[why] || 0) + 1; };
  for (const s of sparse) {
    if (classOf.get(s.ID) !== "9") continue;
    const prof = PROFS[s.RequiredSkill];
    if (!prof) continue;
    const id = Number(s.ID), spell = learns.get(s.ID);
    if (!spell) { skip("teaches no spell"); continue; }
    const row: Row = { id, prof: PROF_LIST.indexOf(prof) + 1, skill: Number(s.RequiredSkillRank) || 0, kind: "", spell: Number(spell) };
    if (Number(s.MinFactionID) > 0 && factionName.has(s.MinFactionID)) {
      row.faction = Number(s.MinFactionID);
      row.rep = Number(s.MinReputation) + 1; // the client's standing id: 1 Hated .. 8 Exalted (the item stores it from 0)
      factionsUsed.add(row.faction);
    }
    const made = creates.get(spell);
    if (made) [row.out, row.outQty] = made;
    const mats = reagents.get(spell);
    if (mats) row.reagents = mats;
    const nx = nex.get(id), pf = pfItems[id];
    const src = nx && nx.source;
    if (pf && pf.V) {
      const ids = Object.keys(pf.V).map(Number).sort((a, b) => a - b);
      row.vendors = pickVendors(ids, id => (pfUnits[id] && pfUnits[id].fac) || "");
    }
    if (pf && pf.U) {
      const all = Object.entries(pf.U).map(([k, v]) => [Number(k), Number(v)] as [number, number]).sort((a, b) => b[1] - a[1] || a[0] - b[0]);
      row.mobs = all.slice(0, MAX_MOBS).map(([k, v]) => [k, Math.round(v * 100) / 100] as [number, number]);
      if (all.length > MAX_MOBS) row.mobCount = all.length;
    }
    const quest = src && src.category === "Quest" && src.quests && src.quests[0];
    if (row.vendors) {
      row.kind = "v";
      const cost = src && src.category === "Vendor" && Number(src.cost) > 0 ? Number(src.cost) : Number(s.BuyPrice);
      if (cost > 0) row.cost = cost;
      delete row.mobs; delete row.mobCount;
    } else if (quest && pfQuests[quest.questId]) {
      row.kind = "q"; row.quest = quest.questId;
    } else if (row.mobs || (pf && pf.O) || (src && /Drop/.test(src.category))) {
      row.kind = "d";
    } else if (!nx && id >= FOREVER_MIN_ID) {
      row.kind = "f";
    } else { skip(nx ? "no Classic source" : "not Classic, not new in Forever"); continue; }
    rows.push(row);
  }
  rows.sort((a, b) => a.id - b.id);

  // Trainer spells: a profession spell no recipe item teaches that makes an item from materials and has skill-up colours,
  // or an enchant (an Enchanting spell with materials and colours that makes no item: the level up planner climbs on it).
  // The ones learned with the profession (AcquireMethod 1, starter = true) go to their own table: nobody buys them.
  const taught = new Set(learns.values());
  const inClient = new Set(sparse.map(s => Number(s.ID)));
  const trainers = new Map<number, Trainer>();
  for (const a of sla) {
    const prof = PROFS[a.SkillLine];
    if (!prof || (a.AcquireMethod !== "0" && a.AcquireMethod !== "1") || trainers.has(Number(a.Spell))) continue;
    // a recipe item may also teach a spell learned with the profession (Herb Baked Egg): it stays a starter
    if (taught.has(a.Spell) && a.AcquireMethod !== "1") continue;
    const yellow = Number(a.TrivialSkillLineRankLow), grey = Number(a.TrivialSkillLineRankHigh);
    const orange = realSkill(a.MinSkillLineRank, yellow);
    const made = creates.get(a.Spell), mats = reagents.get(a.Spell);
    if (made && !inClient.has(made[0])) { skip("product is not an item in the Forever client"); continue; }
    // Classic's skill cap is 300: a craft that turns yellow above it is a quest or discovery craft, not a trainer's.
    if (yellow > 300) { skip("yellow above the skill cap of 300 (a quest or discovery craft)"); continue; }
    const enchant = !made && prof === "Enchanting";
    if (!(made || enchant) || !mats || !(grey > yellow)) { skip("profession spell with no product, materials or skill-up colours"); continue; }
    trainers.set(Number(a.Spell), { spell: Number(a.Spell), prof: PROF_LIST.indexOf(prof) + 1, yellow, grey, orange, out: made && made[0], outQty: made && made[1], reagents: mats, starter: a.AcquireMethod === "1" });
  }

  // The skill-up thresholds of every spell a recipe item teaches (a spell with no yellow below its grey has none: it
  // never gives a skill-up).
  const levels = new Map<number, Levels>();
  const slaOf = new Map<string, Record<string, string>>();
  for (const a of sla) if (PROFS[a.SkillLine] && !slaOf.has(a.Spell)) slaOf.set(a.Spell, a);
  for (const r of rows) {
    const a = slaOf.get(String(r.spell));
    if (!a || levels.has(r.spell)) continue;
    const yellow = Number(a.TrivialSkillLineRankLow), grey = Number(a.TrivialSkillLineRankHigh);
    if (!(grey > yellow)) { skip("recipe spell with no skill-up colours"); continue; }
    levels.set(r.spell, { yellow, grey, orange: realSkill(a.MinSkillLineRank, yellow) });
  }

  // What players recorded in Forever: EG Link's vendors, drops and trainers' fees, and Polestar's vendors and drops.
  const recipeIds = new Set(rows.map(r => r.id));
  const eg = await readEG(recipeIds, new Set(trainers.keys()));
  const ps = await readPolestar(recipeIds);
  const mapName = new Map(uiMap.map(r => [Number(r.ID), r.Name_lang]));
  // A Classic drop some mob of its Classic list was seen dropping in Forever is confirmed and keeps its Classic chances;
  // a Forever-only recipe, or a Classic drop only other mobs dropped, gets the mobs seen dropping it: those Polestar
  // gives a chance first, highest first, then the others, most seen first, with no chance (a few kills say nothing
  // about the rate).
  for (const r of rows) {
    const egBy = eg.drops.get(r.id), psBy = ps.drops.get(r.id);
    if ((!egBy && !psBy) || (r.kind !== "d" && r.kind !== "f")) continue;
    r.forever = true;
    const seen = new Set([...(egBy?.keys() ?? []), ...(psBy?.keys() ?? [])]);
    const classic = pfItems[r.id]?.U || {};
    if (r.kind === "d" && [...seen].some(n => classic[n] !== undefined)) continue;
    const all = [...seen].map(n => ({ n, chance: psBy?.get(n)?.chance ?? 0, seen: (egBy?.get(n) ?? 0) + (psBy?.get(n)?.voters ?? 0) }))
      .sort((a, b) => b.chance - a.chance || b.seen - a.seen || a.n - b.n);
    r.kind = "d";
    r.mobs = all.slice(0, MAX_MOBS).map(m => [m.n, Math.round(m.chance * 100) / 100] as [number, number]);
    r.mobCount = all.length > MAX_MOBS ? all.length : undefined;
  }
  for (const t of trainers.values()) {
    const f = !t.starter && eg.fees.get(t.spell);
    if (!f) continue;
    if (f.fee) t.fee = f.fee;
    if (t.orange === undefined && f.skill && f.skill >= 1 && f.skill <= t.yellow) t.orange = f.skill;
  }

  // NPCs the rows name (vendors, mobs, quest givers), with the zone they are seen in most.
  const npcIds = new Set<number>();
  const questGiver = new Map<number, number>();
  for (const r of rows) {
    for (const v of r.vendors || []) npcIds.add(v);
    for (const m of r.mobs || []) npcIds.add(m[0]);
    if (r.quest) {
      const g = pfQuests[r.quest]?.start?.U?.[1];
      if (g) { questGiver.set(r.quest, g); npcIds.add(g); }
    }
  }
  const zoneIdx = new Map<string, number>(), zoneList: string[] = [];
  const zoneNamed = (name: string | undefined) => {
    if (!name) return 0;
    if (!zoneIdx.has(name)) { zoneList.push(name); zoneIdx.set(name, zoneList.length); }
    return zoneIdx.get(name)!;
  };
  // The zone a pfQuest NPC spawns in most.
  const pfZoneOf = (u: PfUnit) => {
    const counts = new Map<number, number>();
    for (const c of Object.values(u.coords || {})) counts.set(c[3], (counts.get(c[3]) || 0) + 1);
    let zone = 0, best = 0;
    for (const [z, n] of counts) if (n > best || (n === best && z < zone)) { zone = z; best = n; }
    return pfZones[zone];
  };
  const npcs: [number, string, number, string][] = [];
  for (const id of [...npcIds].sort((a, b) => a - b)) {
    const u = pfUnits[id], name = pfNames[id] || eg.names.get(id);
    if (!name) continue;
    if (!u) { npcs.push([id, name, zoneNamed(mapName.get(eg.mobMap.get(id) ?? 0)), ""]); continue; }
    npcs.push([id, name, zoneNamed(pfZoneOf(u)), u.fac || ""]);
  }
  // Polestar's vendors of an item that EG Link did not see selling it there, named by pfQuest or EG Link (unnamed ones
  // are left out), placed where EG Link saw the vendor, else where pfQuest spawns it; priced as the item's dearest EG
  // Link vendor asks (else what it asks besides gold), else at its Classic price.
  const classicCost = new Map(rows.map(r => [r.id, r.cost]));
  for (const [itemID, by] of ps.vendors) {
    const list = eg.sold.get(itemID) ?? [];
    const egList = [...list];
    const priced = egList.reduce<Sold | undefined>((m, s) => (s.price || 0) > (m?.price || 0) ? s : m, undefined) ?? egList.find(s => s.cur);
    for (const [npc, voters] of by) {
      const name = pfNames[npc] || eg.names.get(npc);
      if (!name || egList.some(s => s.npc === npc)) continue;
      const u = pfUnits[npc], fac = eg.sides.get(npc) ?? (u?.fac === "A" || u?.fac === "H" ? u.fac : "");
      const map = eg.vendorMap.get(npc) ?? 0;
      const s: Sold = { npc, name, map, zname: map ? undefined : (u ? pfZoneOf(u) : mapName.get(eg.mobMap.get(npc) ?? 0)), fac, visits: 0, voters };
      if (priced) { s.price = priced.price; s.cur = priced.cur; s.amt = priced.amt; } else s.price = classicCost.get(itemID);
      list.push(s);
    }
    if (list.length) eg.sold.set(itemID, list);
  }
  // The vendors seen selling each recipe item, up to MAX_VENDORS, each side in turn: EG Link's first, most visited
  // first (it has their prices), then Polestar's, most voters first.
  const sold = new Map<number, Sold[]>();
  for (const [itemID, list] of eg.sold) {
    const byNpc = new Map(list.map(s => [s.npc, s]));
    const ids = [...list].sort((a, b) => Number(a.voters !== undefined) - Number(b.voters !== undefined) || b.visits - a.visits
      || (b.voters ?? 0) - (a.voters ?? 0) || a.npc - b.npc).map(s => s.npc);
    const pick = pickVendors(ids, id => byNpc.get(id)!.fac).map(id => byNpc.get(id)!);
    for (const s of pick) s.zone = zoneNamed(s.zname ?? mapName.get(s.map));
    sold.set(itemID, pick);
  }

  // ## Emit
  const L: string[] = [];
  const q = (s: string) => JSON.stringify(s);
  L.push(`-- Recipe sources (AHL-220). Generated by tools/build-recipes.ts, don't edit: change the pins there and run`);
  L.push(`-- tools/build-recipes.sh again.`);
  L.push(`-- Upstreams (licence texts in THIRD_PARTY_NOTICES):`);
  L.push(`--   Wago DB2 CSVs of the WoW: Forever client, build ${WAGO_BUILD} (https://wago.tools/db2/<table>/csv?build=${WAGO_BUILD},`);
  L.push(`--     tables ${WAGO_TABLES.join(", ")}). Game data (c) Blizzard Entertainment.`);
  L.push(`--   nexus-devs/wow-classic-items ${NEXUS_SHA}, data/json/data.json. MIT, Copyright (c) 2019 Nakroma.`);
  L.push(`--   shagu/pfQuest ${PFQUEST_SHA}, db/${PF_FILES.join(", db/")}. MIT, Copyright (c) 2017-2021 Eric Mauser (Shagu).`);
  L.push(`--   EG Link output (https://github.com/JIVESCORP/eg-link-output-wowf) ${EG_SHA}, data/wowf/<every build>/`);
  L.push(`--     {${EG_DATASETS.join(",")}}.json: data from Efficient Games (https://efficient.games), licensed under CC BY 4.0`);
  L.push(`--     (https://creativecommons.org/licenses/by/4.0/). Changed: reduced to recipe vendors, recipe drops and trainer`);
  L.push(`--     skills and fees, merged across builds and reshaped into this table's layout.`);
  L.push(`--   Polestar's recordings (https://github.com/Polestar-Guides/polestar) ${POLESTAR_SHA}, data/codex/recorded.json: what`);
  L.push(`--     established players of the Polestar Recorder saw, (c) the Polestar authors, licensed under CC BY 4.0`);
  L.push(`--     (https://creativecommons.org/licenses/by/4.0/). Changed: reduced to the trusted vendors and drops of recipe`);
  L.push(`--     items, merged with EG Link's and reshaped into this table's layout.`);
  L.push(`-- Sources other than "new in Forever" are original Classic's, not checked in Forever, unless marked seen in Forever:`);
  L.push(`-- Ledger/RecipeSources.lua labels them "Classic data" until the recipe is seen at a vendor in game.`);
  L.push(`-- recipes[recipe itemID] = { profession (index into profs), skill to learn, kind (v vendor, d drop, q quest,`);
  L.push(`--   f new in Forever), spell taught (the recipe id), product itemID, units per craft, materials { itemID, count, ... },`);
  L.push(`--   vendor price (copper), vendors { npcID, ... }, mobs { npcID, drop % (0: not known), ... }, mobs that drop it in all,`);
  L.push(`--   quest id, faction id the recipe item needs (a key of A.RecipeFactions), standing it needs (1 Hated .. 8 Exalted, the`);
  L.push(`--   client's id), 1 when its drop was seen in Forever (EG Link, Polestar) }`);
  L.push(`-- sold[recipe itemID] = { { npcID, vendor name, zone (index into zones), price (copper), what it costs besides gold (a`);
  L.push(`--   key of currencies), how many, side "A", "H" or "" }, ... }: vendors players saw selling it in Forever (EG Link,`);
  L.push(`--   Polestar), each side in turn; no price or cost when none is known. currencies[id] = a currency's English name`);
  L.push(`--   (CurrencyTypes), currencies[-itemID] an item's (ItemSparse); the client's own name goes over it.`);
  L.push(`-- trainer[spell] = { profession, yellow (skill where an orange craft stops: SkillLineAbility's`);
  L.push(`--   TrivialSkillLineRankLow), grey (no skill-ups from here, TrivialSkillLineRankHigh), product itemID, units per craft`);
  L.push(`--   (both nil for an enchant, which makes no item),`);
  L.push(`--   materials { itemID, count, ... }, orange (the skill the trainer asks: SkillLineAbility's MinSkillLineRank where it is`);
  L.push(`--   a real value, above 1 and not above yellow, else the skill a Forever trainer asked (EG Link); absent when neither`);
  L.push(`--   has one, then Ledger/RecipeSources.lua estimates it from the colours), fee (the copper a Forever trainer asks, EG`);
  L.push(`--   Link; absent when no player saw it) }: profession spells no recipe item teaches.`);
  L.push(`-- starter[spell] = { the same fields }: the profession spells learned with the profession (AcquireMethod 1), so known`);
  L.push(`--   to everyone who has it; the level up planner climbs from skill 1 on them and the trainer's.`);
  L.push(`-- levels[spell] = { yellow, grey, orange }: the same skill-up thresholds for every spell a recipe item teaches (orange as`);
  L.push(`--   in trainer). Green is not stored: it is the midpoint, floor((yellow + grey) / 2), and everything below yellow is orange.`);
  L.push(`-- A.RecipeFactions[faction id] = faction name (English), for the factions recipe items need: small, kept outside the`);
  L.push(`--   built table so the reputation recorder never builds it.`);
  L.push(`-- npcs[npcID] = { name, zone (index into zones), faction "A", "H", "AH" or "" (hostile) }; quests[id] = { giver npcID }.`);
  L.push(`-- The table is built by A.RecipeDataBuild on first use (Ledger/RecipeSources.lua, RS.Data), so a session with`);
  L.push(`-- the module off never holds it.`);
  L.push(`local A = FAL`);
  L.push(`A.RecipeFactions = { ${[...factionsUsed].sort((a, b) => a - b).map(id => `[${id}] = ${q(factionName.get(String(id))!)}`).join(", ")} }`);
  L.push(`A.RecipeDataBuild = function()`);
  L.push(`return {`);
  L.push(`  build = ${q(WAGO_BUILD)},`);
  L.push(`  profs = { ${PROF_LIST.map(q).join(", ")} },`);
  L.push(`  zones = { ${zoneList.map(q).join(", ")} },`);
  L.push(`  recipes = {`);
  const num = (v: number | undefined) => v === undefined ? "nil" : String(v);
  for (const r of rows) {
    const f = [num(r.prof), num(r.skill), q(r.kind), num(r.spell), num(r.out), num(r.outQty),
      r.reagents ? `{${r.reagents.join(",")}}` : "nil", num(r.cost),
      r.vendors ? `{${r.vendors.join(",")}}` : "nil",
      r.mobs ? `{${r.mobs.flat().join(",")}}` : "nil", num(r.mobCount), num(r.quest), num(r.faction), num(r.rep), r.forever ? "1" : "nil"];
    while (f.length && f[f.length - 1] === "nil") f.pop();
    L.push(`[${r.id}]={${f.join(",")}},`);
  }
  L.push(`  },`);
  L.push(`  sold = {`);
  const curUsed = new Set<number>();
  for (const [itemID, list] of [...sold].sort((a, b) => a[0] - b[0])) {
    for (const s of list) if (s.cur) curUsed.add(s.cur);
    const e = list.map(s => `{${s.npc},${q(s.name)},${s.zone},${num(s.price)},${num(s.cur)},${num(s.amt)},${q(s.fac)}}`);
    L.push(`[${itemID}]={${e.join(",")}},`);
  }
  L.push(`  },`);
  const curName = new Map(currency.map(r => [Number(r.ID), r.Name_lang]));
  const itemName = new Map(sparse.filter(r => curUsed.has(-Number(r.ID))).map(r => [-Number(r.ID), r.Display_lang]));
  L.push(`  currencies = { ${[...curUsed].sort((a, b) => a - b).map(id => `[${id}] = ${q((id > 0 ? curName : itemName).get(id) || "?")}`).join(", ")} },`);
  L.push(`  trainer = {`);
  const trainerRow = (t: Trainer) =>
    `[${t.spell}]={${t.prof},${t.yellow},${t.grey},${num(t.out)},${num(t.outQty)},{${t.reagents.join(",")}}${t.orange || t.fee ? `,${num(t.orange)}` : ""}${t.fee ? `,${t.fee}` : ""}},`;
  const bySpell = [...trainers.values()].sort((a, b) => a.spell - b.spell);
  for (const t of bySpell) if (!t.starter) L.push(trainerRow(t));
  L.push(`  },`);
  L.push(`  starter = {`);
  for (const t of bySpell) if (t.starter) L.push(trainerRow(t));
  L.push(`  },`);
  L.push(`  levels = {`);
  for (const [spell, v] of [...levels].sort((a, b) => a[0] - b[0]))
    L.push(`[${spell}]={${v.yellow},${v.grey}${v.orange ? `,${v.orange}` : ""}},`);
  L.push(`  },`);
  L.push(`  npcs = {`);
  for (const [id, name, zone, fac] of npcs) L.push(`[${id}]={${q(name)},${zone},${q(fac)}},`);
  L.push(`  },`);
  L.push(`  quests = {`);
  for (const r of rows) if (r.quest) L.push(`[${r.quest}]={${num(questGiver.get(r.quest))}},`);
  L.push(`  },`);
  L.push(`}`);
  L.push(`end`);
  const body = L.join("\n") + "\n";
  mkdirSync(dirname(out), { recursive: true });
  writeFileSync(out, body);
  const kinds: Record<string, number> = {};
  for (const r of rows) kinds[r.kind] = (kinds[r.kind] || 0) + 1;
  console.log(`wrote ${out}: ${rows.length} recipes ${JSON.stringify(kinds)} (${rows.filter(r => r.forever).length} drops seen in Forever), ${sold.size} sold by a vendor seen in Forever, ${bySpell.filter(t => !t.starter).length} trainer spells (${bySpell.filter(t => !t.starter && t.orange).length} with a skill, ${bySpell.filter(t => t.fee).length} with a fee), ${bySpell.filter(t => t.starter).length} starter spells, ${levels.size} spells with thresholds (${[...levels.values()].filter(v => v.orange).length} with a skill), ${rows.filter(r => r.faction).length} with a reputation, ${npcs.length} NPCs, ${body.length} bytes`);
  console.log(`left out: ${JSON.stringify(skipped)}`);
  writeNoDisenchant(item, sparse);
}

// Armor and weapons, green to epic (what disenchanting could take), that the client flags as not disenchantable.
function writeNoDisenchant(item: Record<string, string>[], sparse: Record<string, string>[]) {
  const gear = new Set(item.filter(r => r.ClassID === "2" || r.ClassID === "4").map(r => r.ID));
  const ids = new Set(EXTRA_NO_DE);
  for (const r of sparse) {
    const q = Number(r.OverallQualityID);
    if (gear.has(r.ID) && q >= 2 && q <= 4 && (Number(r.Flags_0) & NO_DISENCHANT_FLAG)) ids.add(Number(r.ID));
  }
  const sorted = [...ids].sort((a, b) => a - b);
  const L = [
    "-- Gear (armor and weapons, green to epic) that cannot be disenchanted. Generated by tools/build-recipes.ts, don't",
    "-- edit: change the pins there and run tools/build-recipes.sh again.",
    `-- Upstream: Wago DB2 CSVs of the WoW: Forever client, build ${WAGO_BUILD} (Item, ItemSparse): the items whose`,
    "-- ItemSparse Flags_0 has the no-disenchant bit, plus EXTRA_NO_DE. Game data (c) Blizzard Entertainment.",
    "-- [itemID] = true. Ledger/DEDeals.lua DD.Disenchantable reads it.",
    "local A = FAL",
    "A.NoDisenchant = {",
  ];
  for (let i = 0; i < sorted.length; i += 12) L.push(sorted.slice(i, i + 12).map(id => `[${id}]=true,`).join(""));
  L.push("}");
  const body = L.join("\n") + "\n";
  writeFileSync(outNoDE, body);
  console.log(`wrote ${outNoDE}: ${sorted.length} items, ${body.length} bytes`);
}

// Up to MAX_VENDORS of ids (in the order given), taking Alliance, Horde and neutral ones in turn so each faction gets one
// when it has one. facOf: an id's faction ("A", "H", "AH" or "").
function pickVendors(ids: number[], facOf: (id: number) => string): number[] {
  const by: Record<string, number[]> = { A: [], H: [], AH: [], "": [] };
  for (const id of ids) (by[facOf(id)] ||= []).push(id);
  const pick: number[] = [];
  for (let round = 0; pick.length < MAX_VENDORS && round < ids.length; round++)
    for (const f of ["A", "H", "AH", ""]) if (by[f][round] !== undefined && pick.length < MAX_VENDORS) pick.push(by[f][round]);
  return pick;
}

// The most common map of positions (0 for none).
function topMap(ps: EgPos[] | undefined): number {
  const counts = new Map<number, number>();
  for (const p of ps || []) if (p.uiMap) counts.set(p.uiMap, (counts.get(p.uiMap) || 0) + 1);
  let map = 0, best = 0;
  for (const [m, n] of counts) if (n > best || (n === best && m < map)) { map = m; best = n; }
  return map;
}

// Reads every wowf build of the EG Link output, oldest first, for the recipe items and trainer spells asked:
// - sold: [itemID] = the vendors selling it, each vendor as its newest build saw it (a patch that took the recipe off its
//   list drops it), zone named later from its UiMap; its price the highest any build saw it at (costs: no reputation or
//   Bartering discount), else, when every player who saw it had the Legacy talent Bartering, the highest bartered price;
// - drops: [itemID] = { [npcID] = drops }, added over builds, from the creature's corpses: "npc:<id>" with any of the
//   |quest, |group, |bountifulHarvest:<rank> or |luremaster:<rank> parts (each a separate set of corpses); skinning and
//   pick pocket (|spell:<id>) are left out;
// - names: [npcID] = its English name (newest build); mobMap: [npcID] = the map it was looted on most (newest build);
// - fees: [spell] = { fee: the highest copper a trainer asked in any build, priced as sold is; skill: the skill it asked }.
// - vendorMap: [npcID] = the map any vendor was seen on most (newest build); sides: [npcID] = "A" or "H" (or "").
async function readEG(recipeItems: Set<number>, trainerSpells: Set<number>) {
  const index = JSON.parse(await text("eg/index.json")) as { products: { wowf: Record<string, Record<string, unknown>> } };
  const order = (b: string) => b.split(".").map(Number).reduce((a, n) => a * 100000 + n, 0);
  const builds = Object.keys(index.products.wowf).sort((a, b) => order(a) - order(b));
  const has = (b: string, d: string) => index.products.wowf[b][d] !== undefined;
  const files = builds.flatMap(b => EG_DATASETS.filter(d => has(b, d)).map(d => ({ pin: EG_SHA, key: `eg/${b}/${d}.json`, url: egUrl(`wowf/${b}/${d}.json`) })));
  await fetchAll(files);
  const vendorAt = new Map<string, EgVendor>(), trainerAt = new Map<string, EgTrainer>(), sideOf = new Map<string, string>();
  const drops = new Map<number, Map<number, number>>(), names = new Map<number, string>(), mobMap = new Map<number, number>();
  // The highest price of a vendor's item ("npc:item") or a trainer's spell, over every build: full prices and bartered ones.
  const full = new Map<string, number>(), bartered = new Map<string, number>();
  const top = (m: Map<string, number>, k: string, c: Costs | undefined) => {
    const p = Math.max(0, ...Object.values(c || {}));
    if (p > (m.get(k) || 0)) m.set(k, p);
  };
  const price = (k: string) => full.get(k) || bartered.get(k);
  for (const b of builds) {
    const read = async <T>(d: string): Promise<T | undefined> => has(b, d) ? JSON.parse(await text(`eg/${b}/${d}.json`)) as T : undefined;
    for (const [npc, v] of Object.entries((await read<{ vendors?: Record<string, EgVendor> }>("vendors"))?.vendors || {})) {
      if (!v) continue;
      vendorAt.set(npc, v);
      for (const e of Object.values(v.entries || {})) {
        if (!e.itemId || !recipeItems.has(e.itemId)) continue;
        top(full, `${npc}:${e.itemId}`, e.costs);
        for (const c of Object.values(e.bartered || {})) top(bartered, `${npc}:${e.itemId}`, c);
      }
    }
    for (const [npc, t] of Object.entries((await read<{ trainers?: Record<string, EgTrainer> }>("trainers"))?.trainers || {})) {
      if (!t) continue;
      trainerAt.set(npc, t);
      for (const [spell, sv] of Object.entries(t.services || {})) {
        if (!trainerSpells.has(Number(spell))) continue;
        top(full, spell, sv.costs);
        for (const c of Object.values(sv.bartered || {})) top(bartered, spell, c);
      }
    }
    for (const [npc, n] of Object.entries((await read<{ npcs?: Record<string, { side?: string }> }>("npcs"))?.npcs || {})) if (n && n.side) sideOf.set(npc, n.side);
    for (const [key, s] of Object.entries((await read<EgLoot>("loot"))?.sources || {})) {
      const m = /^npc:(\d+)(\|(quest|group|bountifulHarvest:\d+|luremaster:\d+))*$/.exec(key);
      if (!m || !s) continue;
      const npc = Number(m[1]);
      let any = false;
      for (const [id, it] of Object.entries(s.items || {})) {
        if (!recipeItems.has(Number(id)) || !(it.drops! > 0)) continue;
        const by = drops.get(Number(id)) || drops.set(Number(id), new Map()).get(Number(id))!;
        by.set(npc, (by.get(npc) || 0) + it.drops!);
        any = true;
      }
      if (any && topMap(s.positions)) mobMap.set(npc, topMap(s.positions));
    }
    const creatures = (await read<{ creatures?: Record<string, { name?: string }> }>("creature_details.enUS"))?.creatures || {};
    for (const [npc, c] of Object.entries(creatures)) if (c && c.name) names.set(Number(npc), c.name);
  }
  const sold = new Map<number, Sold[]>();
  for (const [npc, v] of vendorAt) {
    for (const e of Object.values(v.entries || {})) {
      if (!e.itemId || !recipeItems.has(e.itemId)) continue;
      const costs = e.costItems || [];
      const cur = costs.find(c => c.currencyId && c.amount) || costs.find(c => c.itemId && c.amount);
      const side = sideOf.get(npc);
      const s: Sold = { npc: Number(npc), name: names.get(Number(npc)) || v.name || "?", map: topMap(v.positions), fac: side === "Alliance" ? "A" : side === "Horde" ? "H" : "", visits: v.visits || 0 };
      s.price = price(`${npc}:${e.itemId}`);
      if (cur) { s.cur = cur.currencyId || -cur.itemId!; s.amt = cur.amount; }
      (sold.get(e.itemId) || sold.set(e.itemId, []).get(e.itemId)!).push(s);
    }
  }
  const fees = new Map<number, { fee?: number; skill?: number }>();
  for (const t of trainerAt.values()) for (const [spell, sv] of Object.entries(t.services || {})) {
    if (!trainerSpells.has(Number(spell))) continue;
    const f = fees.get(Number(spell)) || fees.set(Number(spell), {}).get(Number(spell))!;
    f.fee = price(spell);
    if (sv.skillRank && !(f.skill! >= sv.skillRank)) f.skill = sv.skillRank;
  }
  const vendorMap = new Map<number, number>(), sides = new Map<number, string>();
  for (const [npc, v] of vendorAt) if (topMap(v.positions)) vendorMap.set(Number(npc), topMap(v.positions));
  for (const [npc, side] of sideOf) sides.set(Number(npc), side === "Alliance" ? "A" : side === "Horde" ? "H" : "");
  return { sold, drops, names, mobMap, fees, vendorMap, sides };
}

// Reads Polestar's recordings for the recipe items asked, trusted facts only (Polestar's rule: 3 established players
// saw it, the maintainer's own or a vouched-for recording did, or a trusted chance backs it); loot from objects
// (chests) is left out:
// - drops: [itemID] = { [npcID] = { voters, chance: percent, 0 when not trusted } };
// - vendors: [itemID] = { [npcID] = voters }.
async function readPolestar(recipeItems: Set<number>) {
  const rec = JSON.parse(await text("polestar/recorded.json")) as PsRecorded;
  const drops = new Map<number, Map<number, { voters: number; chance: number }>>(), vendors = new Map<number, Map<number, number>>();
  for (const [npc, src] of Object.entries(rec.drops || {})) {
    for (const [id, it] of Object.entries(src.items || {})) {
      if (!it.trusted || !recipeItems.has(Number(id))) continue;
      (drops.get(Number(id)) || drops.set(Number(id), new Map()).get(Number(id))!).set(Number(npc), { voters: it.voters, chance: it.chance || 0 });
    }
  }
  for (const [npc, items] of Object.entries(rec.vendors || {})) {
    for (const [id, it] of Object.entries(items || {})) {
      if (!it.trusted || !recipeItems.has(Number(id))) continue;
      (vendors.get(Number(id)) || vendors.set(Number(id), new Map()).get(Number(id))!).set(Number(npc), it.voters);
    }
  }
  return { drops, vendors };
}

await build();
