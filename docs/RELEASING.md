# Releasing

`main` is the default branch and holds the live release: the code on CurseForge. It moves once per release, only
with the maintainer's approval, by fast-forward to a tested `release/<version>` branch, and the same zip then goes
to CurseForge. Everything else lands in `next` first ([CONTRIBUTING.md](../CONTRIBUTING.md), "Branches").
Versions are `X.Y.Z` (semver: Z for fixes, Y for features, X for a saved-data break); the tag is `vX.Y.Z`
and the version lives in `## Version:` of `ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc`.

## A release

`V` below is the new version, for example `V=0.2.0`.

1. **Cut the branch** from next and push it:

   ```sh
   git fetch origin
   git switch -c release/$V origin/next
   git push -u origin refs/heads/release/$V:refs/heads/release/$V
   ```

   From here next keeps taking pull requests; a fix for the release goes to `release/$V` (pull request
   with that base) and comes back to next in step 7.

2. **Bump the version** in the .toc and commit:

   ```sh
   sed -i.tmp "s/^## Version: .*/## Version: $V/" ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc && rm ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc.tmp
   git commit -am "Release $V: version"
   ```

3. **Check and package**: `scripts/test.sh`, then `scripts/package.sh` (tests, toc file list, `luac5.1 -p`
   on every file) writes `dist/ForeverAuctionatorLedger-v$V-forever.zip`. `LUA=luajit scripts/test.sh` must pass
   on the branch too.

4. **Test in game**, from the zip, not the repo: unzip into `Interface/AddOns/` of the WoW: Forever client,
   `/reload`, and go through the release's changes (`scripts/changelog.sh show`), an AH visit (post,
   cancel, a Sniper scan), the mailbox and `/fal bug`. Nothing is tagged before this passes. A fix goes into
   `release/$V`, then repeat from step 3.

   A wider test before the release: tag `v$V-rc.N` on the release branch and publish it with
   `gh release create v$V-rc.N --prerelease ...` (step 6). main does not move and no changelog is built.

5. **Build the changelog** and commit: `scripts/changelog.sh build $V`, check the new section in
   CHANGELOG.md, `git commit -am "Release $V"`, then repeat step 3 so the zip is built from this commit.
   The build also rewrites `ForeverAuctionatorLedger/Source/Core/WhatsNew.lua` from the "For players" entries
   (the in-game What's new, `/fal new`); `scripts/changelog.sh check` fails when that file is out of date.

6. **Release**: move main, tag, push, and publish.

   First take main into the release branch. `git log --oneline release/$V..origin/main` lists what main has that
   the release lacks. When every commit there copies repository files from next (Repository settings), record
   main as merged and keep the release's files, which are those files or newer:

   ```sh
   git switch release/$V && git merge -s ours origin/main -m "Merge main (copies of next's files) into release $V"
   git push origin refs/heads/release/$V:refs/heads/release/$V
   ```

   Any other commit there: `git merge origin/main`, resolve, and repeat steps 3-4. A hotfix branch is cut from
   main's history, so `hotfix/$V` always takes main by a plain `git merge origin/main`. Then:

   ```sh
   git switch main && git pull --ff-only
   git merge --ff-only release/$V
   git tag -a v$V -m "Forever Auctionator Ledger $V"
   git push origin refs/heads/main:refs/heads/main refs/tags/v$V
   awk -v v="$V" 'index($0, "## " v " ") == 1 { f = 1; next } /^## / && f { exit } f' CHANGELOG.md > dist/notes-$V.md
   gh release create v$V --verify-tag --title "Forever Auctionator Ledger $V" \
     --notes-file dist/notes-$V.md dist/ForeverAuctionatorLedger-v$V-forever.zip
   ```

   If `--ff-only` refuses, main has a commit the release branch lacks: go back to the start of this step. Never
   force main.

7. **Merge back** into next, so the version bump, the changelog and any release fixes reach it:

   ```sh
   git switch next && git pull --ff-only
   git merge --no-ff release/$V -m "Merge release $V back into next"
   git push origin refs/heads/next:refs/heads/next
   git push origin --delete release/$V
   ```

8. **Announce**: close the issues the release fixed with a link to the release, and upload the same zip
   wherever the addon is listed (CurseForge: game version WoW: Forever).

## A hotfix

An urgent fix to the live release, without what waits in next: cut `hotfix/$V` from the live tag
(`git switch -c hotfix/$V v<live version>`), take the fix by pull request with that base, then steps 2-8
with `hotfix/$V` in place of `release/$V`.

## Repository settings

- Default branch `main`, the live release; contributors clone and branch from `next`. Pull requests merge with a
  merge commit; head branches are deleted on merge.
- GitHub Actions is off: the CI, PR base and Stale workflows are disabled in the repository's Actions settings,
  and their files stay. Every check runs locally: before a merge, `scripts/test.sh` under Lua 5.1 and with
  `LUA=luajit`, and `scripts/changelog.sh check`, on the pull request merged into next. No workflow is enabled,
  run by hand or rerun.
- The front page and the issue forms come from main. A change to README.md, LICENSE, CONTRIBUTING.md,
  SECURITY.md or `.github/` on next reaches main at the release, or sooner by a commit that copies those files
  from next, with the maintainer's approval. Such a commit leaves out `.github/workflows/ci.yml` while main lacks
  the `scripts/` it runs.
- The repository is public, with private vulnerability reporting, secret scanning with push protection and
  Dependabot alerts on. main and next have no protection rules or rulesets; only the maintainer merges.
