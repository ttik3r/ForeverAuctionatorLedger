---
section: contributors
---
- Opt-in real data for the playground and a headless run:
  scripts/fetch-saves.sh copies your SavedVariables from the test PC into a
  folder outside the repo, ?data=real in the playground and
  scripts/real_smoke.lua then use them instead of the generated data. The
  default data, ui_smoke and CI are unchanged.
