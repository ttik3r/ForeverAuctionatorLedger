import { defineConfig } from "astro/config";

// Served by GitHub Pages as a project site. The pages read the repository's own files (the addon's .toc and
// help, docs/, CHANGELOG.md), one folder up, so the dev server may read there too.
export default defineConfig({
  site: "https://ttik3r.github.io",
  base: "/ForeverAuctionatorLedger",
  vite: { server: { fs: { allow: [".."] } } },
});
