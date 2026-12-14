// The site's text comes from the repository at build time, so it never drifts from the addon: the .toc's version,
// docs/features.md, the in-game help topics (Help.lua) and CHANGELOG.md. The build runs in site/.
import { readFileSync } from "node:fs";
import { join, posix } from "node:path";
import { Marked, type Tokens } from "marked";

export const REPO = "https://github.com/ttik3r/ForeverAuctionatorLedger";
export const CURSEFORGE = "https://www.curseforge.com/wow/addons/forever-auctionator-ledger";
export const DISCORD = "https://discord.gg/ah7rYrht85";
export const BASE = import.meta.env.BASE_URL.replace(/\/?$/, "/");

const ROOT = join(process.cwd(), "..");
const read = (path: string) => readFileSync(join(ROOT, path), "utf8");

// The repository files that have a page here; any other relative link goes to the file on GitHub (main is the
// release on CurseForge).
const PAGES: Record<string, string> = {
  "README.md": BASE,
  "docs/features.md": `${BASE}docs/`,
  "CHANGELOG.md": `${BASE}changelog/`,
};

function siteHref(href: string, from: string) {
  if (/^([a-z]+:|#)/i.test(href)) return href;
  const [path, hash] = href.split("#");
  const file = posix.normalize(posix.join(posix.dirname(from), path));
  const page = PAGES[file];
  if (page) return hash ? `${page}#${hash}` : page;
  return `${REPO}/blob/main/${file}${hash ? `#${hash}` : ""}`;
}

export const slug = (text: string) =>
  text.toLowerCase().replace(/<[^>]+>/g, "").replace(/&[a-z]+;/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");

export interface Heading { id: string; text: string }

// Markdown to HTML with ids on h2/h3 and links pointed at the site or GitHub; returns the h2s for a contents list.
// An h3's id starts with its h2's, so the groups every release repeats (### Added, ### Fixed) stay unique.
function render(markdown: string, from: string) {
  const headings: Heading[] = [];
  let section = "";
  const md = new Marked({
    walkTokens(token) {
      if (token.type === "link") token.href = siteHref(token.href, from);
    },
    renderer: {
      heading({ tokens, depth }: Tokens.Heading) {
        const html = this.parser.parseInline(tokens);
        const id = depth === 3 && section ? `${section}-${slug(html)}` : slug(html);
        if (depth === 2) {
          section = id;
          headings.push({ id, text: html.replace(/<[^>]+>/g, "") });
        }
        return `<h${depth} id="${id}">${html}</h${depth}>\n`;
      },
    },
  });
  return { html: md.parse(markdown, { async: false }) as string, headings };
}

export function version() {
  const m = read("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc").match(/^##\s*Version:\s*(\S+)/m);
  if (!m) throw new Error("No ## Version: in the .toc");
  return m[1];
}

// docs/features.md without its title and opening line (the Docs page has its own).
export function features() {
  const src = read("docs/features.md");
  return render(src.slice(src.indexOf("\n## ")), "docs/features.md");
}

// CHANGELOG.md from the first release down.
export function changelog() {
  const src = read("CHANGELOG.md");
  const start = src.indexOf("\n## ");
  if (start < 0) throw new Error("CHANGELOG.md has no release");
  return render(src.slice(start), "CHANGELOG.md");
}

export interface Topic { id: string; title: string; q: { q: string; a: string }[] }

// The Help page's topics from H.TOPICS in Help.lua, without What's new (the Changelog page has it). The site shows
// the English: a string is read whether or not it is wrapped in L[...]. An answer is one string literal or several
// joined with `..`, where A.Mode.ABOUT stands for the text in Mode.lua. A change to the table's shape fails the
// build rather than dropping or cutting short a topic or question: every `q = "` (or `q = L["`) in the table must be
// read.
export function help(): Topic[] {
  const src = read("ForeverAuctionatorLedger/Source/Core/Help.lua");
  const start = src.indexOf("H.TOPICS = {");
  const end = src.indexOf("\n}\n", start);
  if (start < 0 || end < 0) throw new Error("Help.lua: no H.TOPICS table");
  const body = src.slice(start, end);
  const str = String.raw`(?:L\[)?"((?:[^"\\]|\\.)*)"\]?`;
  const unquote = (s: string) => s.replace(/\\(.)/g, (_, c) => (c === "n" ? "\n" : c));
  const about = read("ForeverAuctionatorLedger/Source/Core/Mode.lua").match(new RegExp(String.raw`^Mode\.ABOUT = ${str}`, "m"));
  if (!about) throw new Error("Mode.lua: no Mode.ABOUT; update site/src/lib/repo.ts");
  const term = String.raw`(?:${str}|A\.Mode\.ABOUT)`;
  const answer = (expr: string) =>
    [...expr.matchAll(new RegExp(term, "g"))].map((m) => (m[1] === undefined ? unquote(about[1]) : unquote(m[1]))).join("");
  const heads = [...body.matchAll(new RegExp(String.raw`\{ key = (?:"\w+"|H\.NEW), title = ${str}, q = \{`, "g"))];
  const topics = heads.map((h, i) => {
    const part = body.slice(h.index! + h[0].length, heads[i + 1]?.index ?? body.length);
    const q = [...part.matchAll(new RegExp(String.raw`\{ q = ${str},\s*a = (${term}(?:\s*\.\.\s*${term})*)(?=\s*[,}])`, "g"))].map((m) => ({
      q: unquote(m[1]),
      a: answer(m[2]),
    }));
    const entries = part.match(/\bq = (?:L\[)?"/g)?.length ?? 0;
    if (q.length !== entries) {
      throw new Error(`Help.lua: read ${q.length} of ${entries} questions in "${h[1]}"; update site/src/lib/repo.ts`);
    }
    const title = unquote(h[1]);
    return { id: slug(title), title, q };
  });
  const listed = topics.filter((t) => t.q.length > 0);
  if (listed.length < 5 || listed.length !== topics.length - 1) {
    throw new Error(`Help.lua: read ${listed.length} of ${topics.length} topics; update site/src/lib/repo.ts`);
  }
  return listed;
}
