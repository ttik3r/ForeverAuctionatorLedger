// Shared by tools/build-recipes.ts and tools/build-drops.ts: the pinned upstreams, the download cache and the
// reader of pfQuest's Lua table literals. Every upstream is pinned by commit; a download lives under a folder named
// after its pin, so a changed pin never reuses an old file. Cache: $FAL_RECIPES_CACHE or /tmp/fal-recipes.
import { mkdirSync, existsSync, statSync } from "node:fs";
import { dirname, join } from "node:path";

export const NEXUS_SHA = "8339771805564c6de7850ff9428be8e841f69622";
export const PFQUEST_SHA = "104f35678ca39ab1fb78b655f815cc7016f5e0c8";
export const EG_SHA = "ed9a5e5e5d873b602be3cbfc99d0892db0618c4c";
export const POLESTAR_SHA = "79cbcf04f8bce5496ad9e2faecb8aca1255f2cab";

export const root = join(import.meta.dir, "..");
export const cache = process.env.FAL_RECIPES_CACHE || "/tmp/fal-recipes";

export const nexusUrl = `https://raw.githubusercontent.com/nexus-devs/wow-classic-items/${NEXUS_SHA}/data/json/data.json`;
export const pfUrl = (f: string) => `https://raw.githubusercontent.com/shagu/pfQuest/${PFQUEST_SHA}/db/${f}`;
// A file under the EG Link output's data/ folder (data/index.json, data/wowf/<build>/<dataset>.json).
export const egUrl = (f: string) => `https://raw.githubusercontent.com/JIVESCORP/eg-link-output-wowf/${EG_SHA}/data/${f}`;
// Polestar's snapshot of its players' recordings (data/codex/recorded.json).
export const polestarUrl = `https://raw.githubusercontent.com/Polestar-Guides/polestar/${POLESTAR_SHA}/data/codex/recorded.json`;

// Where a cached download lives: `pin` is the folder (a commit sha or a build), `key` the file below it.
export const localPath = (pin: string, key: string) => join(cache, pin, key);

// Downloads every { pin, key, url } not already cached (non-empty file).
export async function fetchAll(files: { pin: string; key: string; url: string }[]) {
  await Promise.all(files.map(async ({ pin, key, url }) => {
    const path = localPath(pin, key);
    if (existsSync(path) && statSync(path).size > 0) return;
    mkdirSync(dirname(path), { recursive: true });
    const res = await fetch(url);
    if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
    await Bun.write(path, await res.arrayBuffer());
    console.error(`downloaded ${key}`);
  }));
}

// ## Lua table literals (pfQuest's db files) ----------------------------------------------------------------
// Reads `pfDB[...][...] = { ... }`: tables, [key] = value pairs, bare values (arrays), numbers and strings.
export type LuaValue = number | string | boolean | null | LuaTable;
export interface LuaTable { [key: string]: LuaValue }
export function lua(src: string): LuaValue {
  const start = src.indexOf("=") + 1;
  let i = start;
  const ws = () => { while (i < src.length) { const c = src[i]; if (c === " " || c === "\n" || c === "\t" || c === "\r") i++; else if (src.startsWith("--", i)) { while (i < src.length && src[i] !== "\n") i++; } else break; } };
  const value = (): LuaValue => {
    ws();
    const c = src[i];
    if (c === "{") return table();
    if (c === '"') {
      let s = ""; i++;
      while (src[i] !== '"') { if (src[i] === "\\") { i++; s += src[i] === "n" ? "\n" : src[i]; } else s += src[i]; i++; }
      i++; return s;
    }
    const m = /^-?[0-9.]+(e-?\d+)?|^true|^false|^nil/.exec(src.slice(i, i + 32));
    if (!m) throw new Error(`lua: unexpected ${src.slice(i, i + 20)}`);
    i += m[0].length;
    return m[0] === "true" ? true : m[0] === "false" ? false : m[0] === "nil" ? null : Number(m[0]);
  };
  const table = (): LuaTable => {
    i++; // {
    const t: LuaTable = {};
    let n = 1;
    for (;;) {
      ws();
      if (src[i] === "}") { i++; return t; }
      if (src[i] === "[") {
        i++; const k = String(value()); ws(); i++; // ]
        ws(); i++; // =
        t[k] = value();
      } else {
        t[n++] = value();
      }
      ws();
      if (src[i] === "," || src[i] === ";") i++;
    }
  };
  return value();
}
