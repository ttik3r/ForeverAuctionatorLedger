---
section: contributors
---
- **CI runs on GitHub again** once a pull request is ready for review (drafts
  run nothing). Tests (syntax, tests under Lua 5.1 and LuaJIT, changelog,
  package build) and the PR base check must pass to merge into next. A pushed
  vX.Y.Z tag builds the zip and publishes the GitHub Release.
