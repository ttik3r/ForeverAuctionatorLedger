<!-- Base branch: next, never main (release/ and hotfix/ branches only when the maintainer asks). See CONTRIBUTING.md, "Branches". -->

## Issues

<!-- One line per issue this fixes: "closes #N". That links this pull request to the issue. "See #N" is only a link. -->

- [ ] I checked for open pull requests on the same issue (`gh pr list --state open --search "<N>"`) and found none, or say here how this one differs:

## What and why

<!-- What changes for the player, and why. -->

## Tested in game

<!-- What you did in the WoW: Forever client and what you saw. "Not tried in game" is an answer too: say so. -->

## Checks

<!-- Run what you changed; see CONTRIBUTING.md "Checks". -->

- [ ] I ran the checks for what I changed and give their results here: `scripts/test.sh` under Lua 5.1 and `LUA=luajit scripts/test.sh` (or one file: `scripts/test.sh tests/<file>.lua`), and `scripts/changelog.sh check`
- [ ] Not run, and why:
- [ ] A changelog fragment in `changes/` (`scripts/changelog.sh add ...`), crediting the reporter
- [ ] An AI agent wrote or helped with this. **Model and tool:** ____

## Maintainer review

<!-- Safety read of the full diff before running any code (CONTRIBUTING.md, "How a pull request is reviewed"), then release scope. -->
