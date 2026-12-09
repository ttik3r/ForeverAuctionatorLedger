---
section: contributors
---
- scripts/deploy-pc.sh and scripts/fetch-saves.sh read the test PC's ssh host
  and game folder from FAL_PC_HOST and FAL_PC_WOW, in the environment or
  .fal_local/pc.env in the main checkout (git-ignored, shared by its
  worktrees); snapshots go to .fal_local/saves unless FAL_SAVES_DEST says
  otherwise.
