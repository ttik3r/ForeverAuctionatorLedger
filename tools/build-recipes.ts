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
// Licence texts: THIRD_PARTY_NOTICES.
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { NEXUS_SHA, PFQUEST_SHA, root, localPath, nexusUrl, pfUrl, fetchAll, lua } from "./pf-data";

const WAGO_BUILD = "1.60.1.71309";
// Recipe items from this id up that the Classic data does not have are new in Forever. Below it, items the
// Classic data lacks are Season of Discovery or later leftovers in the client's tables: left out.
const FOREVER_MIN_ID = 248000;
const MAX_VENDORS = 3;
const MAX_MOBS = 3;

const WAGO_TABLES = ["Item", "ItemSparse", "ItemXItemEffect", "ItemEffect", "SpellEffect", "SpellReagents", "SkillLineAbility", "Faction"];
const PF_FILES = ["items.lua", "units.lua", "quests.lua", "enUS/units.lua", "enUS/zones.lua"];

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

// A download lives under a folder named after its pin, so a changed pin never reuses an old file.
const pinOf = (key: string) => key.startsWith("wago/") ? WAGO_BUILD : key.startsWith("nexus/") ? NEXUS_SHA : PFQUEST_SHA;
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
type NexusItem = { itemId: number; class: string; source?: { category: string; cost?: number; quests?: { questId: number }[] } };

// ## Build ------------------------------------------------------------------------------------------------------
type Row = {
  id: number; prof: number; skill: number; kind: string; spell: number; out?: number; outQty?: number;
  reagents?: number[]; cost?: number; vendors?: number[]; mobs?: [number, number][]; mobCount?: number; quest?: number;
  faction?: number; rep?: number;
};
// A spell a profession trainer teaches: its skill-up colours are SkillLineAbility's yellow (TrivialSkillLineRankLow) and
// grey (TrivialSkillLineRankHigh), its skill (orange) the MinSkillLineRank where that is a real value; the client's
// tables have no trainer price. An enchant (an Enchanting spell that enchants an item) makes no item: no out or outQty.
type Trainer = { spell: number; prof: number; yellow: number; grey: number; orange?: number; out?: number; outQty?: number; reagents: number[]; starter: boolean };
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
  const [item, sparse, ixe, ie, se, sr, sla, fac] = await Promise.all(WAGO_TABLES.map(async t => csv(await text(`wago/${t}.csv`))));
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
    if (pf && pf.V) row.vendors = pickVendors(Object.keys(pf.V).map(Number), pfUnits);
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
  const zoneIdx = new Map<number, number>(), zoneList: string[] = [];
  const zoneOf = (z: number) => {
    if (!pfZones[z]) return 0;
    if (!zoneIdx.has(z)) { zoneList.push(pfZones[z]); zoneIdx.set(z, zoneList.length); }
    return zoneIdx.get(z)!;
  };
  const npcs: [number, string, number, string][] = [];
  for (const id of [...npcIds].sort((a, b) => a - b)) {
    const u = pfUnits[id] || {}, name = pfNames[id];
    if (!name) continue;
    const counts = new Map<number, number>();
    for (const c of Object.values(u.coords || {})) counts.set(c[3], (counts.get(c[3]) || 0) + 1);
    let zone = 0, best = 0;
    for (const [z, n] of counts) if (n > best || (n === best && z < zone)) { zone = z; best = n; }
    npcs.push([id, name, zoneOf(zone), u.fac || ""]);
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
  L.push(`-- Sources other than "new in Forever" are original Classic's, not checked in Forever: Ledger/RecipeSources.lua`);
  L.push(`-- labels them "Classic data" until the recipe is seen at a vendor in game.`);
  L.push(`-- recipes[recipe itemID] = { profession (index into profs), skill to learn, kind (v vendor, d drop, q quest,`);
  L.push(`--   f new in Forever), spell taught (the recipe id), product itemID, units per craft, materials { itemID, count, ... },`);
  L.push(`--   vendor price (copper), vendors { npcID, ... }, mobs { npcID, drop %, ... }, mobs that drop it in all, quest id,`);
  L.push(`--   faction id the recipe item needs (a key of A.RecipeFactions), standing it needs (1 Hated .. 8 Exalted, the client's id) }`);
  L.push(`-- trainer[spell] = { profession, yellow (skill where an orange craft stops: SkillLineAbility's`);
  L.push(`--   TrivialSkillLineRankLow), grey (no skill-ups from here, TrivialSkillLineRankHigh), product itemID, units per craft`);
  L.push(`--   (both nil for an enchant, which makes no item),`);
  L.push(`--   materials { itemID, count, ... }, orange (the skill the trainer asks: SkillLineAbility's MinSkillLineRank where it is`);
  L.push(`--   a real value, above 1 and not above yellow; absent for the placeholder 1, then Ledger/RecipeSources.lua estimates`);
  L.push(`--   it from the colours) }: profession spells no recipe item teaches. The client has no trainer table, so the price a`);
  L.push(`--   trainer asks is not here.`);
  L.push(`-- starter[spell] = { the same fields }: the profession spells learned with the profession (AcquireMethod 1), so known`);
  L.push(`--   to everyone who has it; the level up planner climbs from skill 1 on them and the trainer's.`);
  L.push(`-- levels[spell] = { yellow, grey, orange }: the same skill-up thresholds for every spell a recipe item teaches (orange as`);
  L.push(`--   in trainer). Green is not stored: it is the midpoint, floor((yellow + grey) / 2), and everything below yellow is orange.`);
  L.push(`-- A.RecipeFactions[faction id] = faction name (English), for the factions recipe items need: small, kept outside the`);
  L.push(`--   built table so the reputation recorder never builds it.`);
  L.push(`-- npcs[npcID] = { name, zone (index into zones), faction "A", "H", "AH" or "" (hostile) }; quests[id] = { giver npcID }.`);
  L.push(`-- The table is built by A.RecipeDataBuild on first use (Ledger/RecipeSources.lua, RS.Data), so a session with`);
  L.push(`-- the module off never holds it.`);
  L.push(`local A = AHLedger`);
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
      r.mobs ? `{${r.mobs.flat().join(",")}}` : "nil", num(r.mobCount), num(r.quest), num(r.faction), num(r.rep)];
    while (f.length && f[f.length - 1] === "nil") f.pop();
    L.push(`[${r.id}]={${f.join(",")}},`);
  }
  L.push(`  },`);
  L.push(`  trainer = {`);
  const trainerRow = (t: Trainer) =>
    `[${t.spell}]={${t.prof},${t.yellow},${t.grey},${num(t.out)},${num(t.outQty)},{${t.reagents.join(",")}}${t.orange ? `,${t.orange}` : ""}},`;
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
  console.log(`wrote ${out}: ${rows.length} recipes ${JSON.stringify(kinds)}, ${bySpell.filter(t => !t.starter).length} trainer spells (${bySpell.filter(t => !t.starter && t.orange).length} with a skill), ${bySpell.filter(t => t.starter).length} starter spells, ${levels.size} spells with thresholds (${[...levels.values()].filter(v => v.orange).length} with a skill), ${rows.filter(r => r.faction).length} with a reputation, ${npcs.length} NPCs, ${body.length} bytes`);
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
    "local A = AHLedger",
    "A.NoDisenchant = {",
  ];
  for (let i = 0; i < sorted.length; i += 12) L.push(sorted.slice(i, i + 12).map(id => `[${id}]=true,`).join(""));
  L.push("}");
  const body = L.join("\n") + "\n";
  writeFileSync(outNoDE, body);
  console.log(`wrote ${outNoDE}: ${sorted.length} items, ${body.length} bytes`);
}

// Up to MAX_VENDORS vendors, taking Alliance, Horde and neutral ones in turn so each faction gets one when it has one.
function pickVendors(ids: number[], units: ById<PfUnit>): number[] {
  const by: Record<string, number[]> = { A: [], H: [], AH: [], "": [] };
  for (const id of ids.sort((a, b) => a - b)) (by[(units[id] && units[id].fac) || ""] ||= []).push(id);
  const pick: number[] = [];
  for (let round = 0; pick.length < MAX_VENDORS && round < ids.length; round++)
    for (const f of ["A", "H", "AH", ""]) if (by[f][round] !== undefined && pick.length < MAX_VENDORS) pick.push(by[f][round]);
  return pick;
}

await build();
