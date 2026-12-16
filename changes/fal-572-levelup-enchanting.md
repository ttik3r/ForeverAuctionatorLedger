---
section: fixed
---
- **/fal levelup plans Enchanting (FAL-572).** Enchants make no item, so the
  planner skipped them and an Enchanting plan came out empty ("Enchanting 28
  to 28: cost 0"). It now plans on the enchants your Enchanting window shows
  and the trainer's, so a plan from skill 1 works too: an enchant's step
  costs its materials and has no resale. Open the Enchanting window once so
  its colours are recorded. When none of your recipes gives skill-ups at your
  skill, /fal levelup now says it can't plan from there instead of printing
  an empty plan, and asks you to open the profession window when some of
  your recipes have no skill-up colours yet.
