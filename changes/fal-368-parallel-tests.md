---
section: contributors
---
- **Tests run in parallel.** scripts/test.sh runs one test file per core (-j
  N sets the count) and prints only the files that fail. CI runs Lua 5.1 and
  LuaJIT side by side in the one Tests check. (FAL-368)
