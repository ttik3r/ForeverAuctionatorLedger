# Releasing

`main` holds the live release: the code on CurseForge. It moves once per release, only
with the maintainer's approval, by the pull request of a tested `release/<version>` branch, and the same zip then goes
to CurseForge. Everything else lands in `next` first ([CONTRIBUTING.md](../CONTRIBUTING.md), "Branches").
Versions are `X.Y.Z` (semver: Z for fixes, Y for features, X for a saved-data break), or `X.Y.Z.W` for a patch
release of `X.Y.Z` that the maintainer names that way; the tag is `v` and the version, and the version lives in
`## Version:` of `ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc`.
Each version has a GitHub milestone named after it (no `v`): every pull request merged into next goes into the
open milestone of the next release, so the milestone lists what the release holds. A fix for a release branch goes
into that release's milestone.

## A release

`V` below is the new version, for example `V=0.2.0`.

0. **Release test on next**: follow [skills/fal-release-test/SKILL.md](../skills/fal-release-test/SKILL.md). Write
   a journey for each changelog fragment without one (`lua5.1 tests/release/run.lua --coverage` lists them), then
   run `scripts/release-test.sh`. Cut the branch only when its summary passes, or every failure has a ticket the
   maintainer has seen.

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
   on every file) writes `dist/ForeverAuctionatorLedger-v$V-forever.zip`. CI must be green on the branch.

4. **Test in game**, from the zip, not the repo: unzip into `Interface/AddOns/` of the WoW: Forever client,
   `/reload`, and go through the release's changes (`scripts/changelog.sh show`), an AH visit (post,
   cancel, a Sniper scan), the mailbox and `/fal bug`. Nothing is tagged before it passes. The release test from
   step 0 is not run again for the version bump; a fix goes into `release/$V` with a journey for its fragment, then
   `scripts/release-test.sh` on a local `release/$V` equal to `origin/release/$V`, and repeat from step 3.

   A wider test before the release: tag `v$V-rc.N` on the release branch and push the tag
   (`git push origin refs/tags/v$V-rc.N`). The Release workflow publishes it as a prerelease with the zip and the
   entries waiting in `changes/` as notes; add the pre-release line from [release-notes.md](release-notes.md).
   main does not move and no changelog is built. A published prerelease is immutable like a release: a new
   candidate is the next N.

5. **Build the changelog** and commit: `scripts/changelog.sh build $V`, check the new section in
   CHANGELOG.md, `git commit -am "Release $V"`, then repeat step 3 so the zip is built from this commit.
   The build also rewrites `ForeverAuctionatorLedger/Source/Core/WhatsNew.lua` from the player entries (Added,
   Changed, Fixed and Removed) for the in-game What's new, `/fal new`; `scripts/changelog.sh check` fails when
   that file is out of date.

6. **Release**: a pull request moves main, then the tag publishes the release.

   First take main into the release branch. `git log --oneline release/$V..origin/main` lists what main has that
   the release lacks. When every commit there copies repository files from next (made while main was the
   default branch), record main as merged and keep the release's files, which are those files or newer:

   ```sh
   git switch release/$V && git merge -s ours origin/main -m "Merge main (copies of next's files) into release $V"
   git push origin refs/heads/release/$V:refs/heads/release/$V
   ```

   Any other commit there: `git merge origin/main`, resolve, and repeat steps 3-4. A hotfix branch is cut from
   main's history, so `hotfix/$V` always takes main by a plain `git merge origin/main`. Then open the release pull
   request:

   ```sh
   gh pr create --base main --head release/$V --title "Release $V" --body "Release $V."
   ```

   The maintainer merges it with a merge commit once **Tests** and **Base branch** pass (the ruleset **main**:
   only a repository admin, only by pull request). If GitHub reports a conflict, main has a commit the release
   branch lacks: go back to the start of this step. GitHub deletes `release/$V` on the merge. Tag main and push the tag:

   ```sh
   git fetch origin
   git tag -a v$V origin/main -m "Forever Auctionator Ledger $V"
   git push origin refs/tags/v$V
   ```

   The tag starts the **Release** workflow (`.github/workflows/release.yml`): it checks the tag against the .toc's
   version, reruns CI's checks on the tagged commit, builds `ForeverAuctionatorLedger-v$V-forever.zip` with
   `scripts/package.sh` and publishes the GitHub Release `v$V` with the zip and `scripts/changelog.sh notes $V`
   (the CHANGELOG.md section with emoji group headings) as notes.
   Watch it with `gh run watch "$(gh run list --workflow release.yml -L 1 --json databaseId -q '.[0].databaseId')"`.
   If it fails before publishing, delete the tag (`git push origin :refs/tags/v$V`, `git tag -d v$V`), recreate
   `release/$V` from main (`git push origin refs/remotes/origin/main:refs/heads/release/$V`), fix it there by pull
   request and repeat this step from the release pull request. A published release is immutable: its zip and tag
   never change, so a broken one is fixed by a new version (a hotfix). Once it is published, fill in the notes
   from the GitHub template in [release-notes.md](release-notes.md): the bold top line, known issues, install and
   thanks.

   The merge into main also starts the **Pages** workflow (`.github/workflows/pages.yml`): it rebuilds the website,
   https://ttik3r.github.io/ForeverAuctionatorLedger/, from main's docs, help and changelog.

7. **Merge back** into next by pull request, so the version bump, the changelog, any release fixes and main's
   release merge reach it (next takes no direct push: Repository settings). The release merge deleted
   `release/$V`; push it again at main:

   ```sh
   git fetch origin
   git push origin refs/remotes/origin/main:refs/heads/release/$V
   gh pr create --base next --head release/$V --title "Merge release $V back into next" --body "Release $V."
   ```

   Merge it with a merge commit once **Tests** and **Base branch** pass; GitHub deletes `release/$V`. A hotfix
   merged back conflicts in CHANGELOG.md and `Core/WhatsNew.lua` when next has changed them: keep both releases'
   sections in CHANGELOG.md, newest first. A hotfix built from a tag before the groups has a `### For players`
   heading: sort its entries into Added, Changed, Fixed and Removed, each with a bold subject (`changelog.sh
   check` fails on any other heading). Then regenerate the other file with
   `scripts/changelog.sh whatsnew > ForeverAuctionatorLedger/Source/Core/WhatsNew.lua`.

8. **Announce**: close the issues the release fixed with a link to the release, and upload the release's zip
   (`gh release download v$V`) wherever the addon is listed (CurseForge: game version WoW: Forever, the
   changelog as [release-notes.md](release-notes.md), "CurseForge", says). Close the milestone `$V` with the
   release's link in its description, and open the next version's milestone if it is not open yet:

   ```sh
   n=$(gh api repos/ttik3r/ForeverAuctionatorLedger/milestones -q ".[] | select(.title == \"$V\") | .number")
   gh api -X PATCH repos/ttik3r/ForeverAuctionatorLedger/milestones/$n -f state=closed \
     -f description="Release: https://github.com/ttik3r/ForeverAuctionatorLedger/releases/tag/v$V"
   gh api repos/ttik3r/ForeverAuctionatorLedger/milestones -f title=<next version>
   ```

## A hotfix

An urgent fix to the live release, without what waits in next: cut `hotfix/$V` from the live tag
(`git switch -c hotfix/$V v<live version>`), take the fix by pull request with that base, then steps 2-8
with `hotfix/$V` in place of `release/$V`. A live tag older than the Release workflow (v0.1.0 and before) has
no `ci.yml` or `release.yml` that runs: first copy them onto the hotfix branch
(`git checkout origin/next -- .github/workflows/ci.yml .github/workflows/release.yml`, commit, push), or publish
the release by hand (`scripts/package.sh`, then `gh release create v$V --verify-tag --notes-file <notes> <zip>`).

## Repository settings

- Default branch `next`; contributors clone and branch from it, and `main` holds the live release. Pull requests merge with a
  merge commit; head branches are deleted on merge.
- The front page, the issue forms and the pull request template come from next, the default branch, so a change
  to them shows as soon as it merges.
- The repository is public, with private vulnerability reporting, secret scanning with push protection,
  Dependabot alerts and release immutability on (a published release's zip and tag never change). The ruleset
  **next** requires the **Tests** and **Base branch** checks on next and blocks deleting and force-pushing it, with
  no bypass, so next moves only by pull request. The ruleset **main** restricts updates and blocks deleting and
  force-pushing main; a repository admin bypasses it only by pull request, so main moves only by the release pull
  request (step 6). The tag ruleset **v\*** lets only a repository admin create, move or delete a `v*` tag.
- GitHub Actions runs CI (`ci.yml`), PR base (`pr-base.yml`), Stale (`stale.yml`), Release (`release.yml`) and Pages
  (`pages.yml`), all on standard GitHub-hosted Linux runners, free on a public repository. CI and PR base run on pull
  requests ready for review (a draft runs nothing) and CI on pushes to `release/` and `hotfix/` branches; Pages builds
  on ready pull requests that touch what the site reads, and deploys on each push to main. Pushes to next run nothing.
  Keep it at no cost: no larger, macOS or self-hosted runners, no uploaded artifacts but the one a Pages deploy needs
  (kept a day; the release zip is a Release asset), no cache but Stale's small state, a `timeout-minutes` on every
  job. The account's Actions budget (Settings, Billing, Budgets) stays at $0 with usage stopped at the limit.
- Pages: source GitHub Actions; the `github-pages` environment deploys from main and next. A push to main deploys;
  a manual run (`gh workflow run pages.yml --ref next`) deploys next, whose docs may be ahead of the release.
- Milestones: one per version, named after it. The integration owner sets the open one on each pull request it merges
  into next (`gh api -X PATCH repos/ttik3r/ForeverAuctionatorLedger/issues/<pr> -F milestone=<number>`).
