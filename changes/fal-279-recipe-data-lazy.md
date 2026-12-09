---
section: changed
---
- **The recipe data is only built when Recipe sources is on and first needs
  it (FAL-279).** With Recipe sources off, the addon no longer keeps the
  recipe table in memory: about 450 KB less at login. With it on, nothing
  changes.
