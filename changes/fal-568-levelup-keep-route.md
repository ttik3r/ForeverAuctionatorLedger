---
section: changed
---
- **The level up planner keeps the route you bought materials for (FAL-568).**
  After /fal levelup ... list, later plans keep that route.
  - **Kept route**
    - The same recipes over the same skill, marked "kept".
    - It stays even when prices move.
    - Skill you gain drops the crafts already done.
    - The list asks only for what is still missing.
  - A kept recipe that turns grey early or can't be priced is let go with a
    note.
  - **/fal levelup replan:** drop the kept route and plan at today's prices.
