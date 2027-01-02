# Curious Eyes — Step 91: content publishing dashboard

## Install (requires Step 90)
1. Commit or back up your existing game project. Close the local editor server.
2. Extract the Step 91 ZIP **into the Curious Eyes game project root**, not into the content repository. Merge directories. The ZIP replaces five editor files and adds the publishing backend, tests, and this guide. Review the Git diff if you have customized the editor since Step 90.
3. Start the editor as usual using `tools/launchers/Prepare and Start Editor.command` (or `python3 tools/level_editor/server.py` using the environment where Pillow is installed). Refresh the browser if it is already open.
4. Open the new **Publishing** tab next to Settings. The editor also links to it from Categories & levels.

No changes to Godot scenes, gameplay scripts, game config, authored levels, artwork, Android signing, export presets, or GitHub CI are included. The new code is inside the existing ignored/excluded editor directory. Drafts, checkout configuration, and push receipts live in `.godot/level_editor/publishing/`; this is local cache, not game content, and must not be committed. No APK rebuild is required if Step 90 is already installed.

## Connect once
If you already cloned and initialized the content repository, use that existing checkout. Otherwise clone into a separate path (the folder must not already exist):

```sh
cd ~/Projects/games
git clone https://github.com/sandeshkota/curious-eyes-content.git
cd curious-eyes-content
git status
git remote -v
git branch --show-current
pwd
```

The repository needs the Step 90 initial catalog committed and pushed, and GitHub Pages must serve the branch root. If you use a different checkout location or branch, enter those actual values instead. The dashboard does not create a new repository, configure Pages, or collect passwords/tokens. Use your existing Git authentication (HTTPS credential helper or SSH agent), and configure Git user.name/user.email normally. The selected origin must be the Curious Eyes content repository; the selected branch must be checked out.

Enter the path printed by `pwd` and the publishing branch (usually `main`) in Publishing → Content repository → Connect. A local connection does not contact GitHub. **Run Git commands inside the intended checkout**, never from a parent directory containing both repositories.

## Publish a world
1. In Editor, create/edit a world and set Distribution = Downloadable world. Enable the world and its desired levels. Save and register each level. Keep one enabled bundled starter level.
2. Open Publishing. Unsaved edits remain in the editor and are not packaged.
3. Click **Build & review release**. The dashboard validates the saved registry and all enabled downloadable levels using Godot, performs the existing lossless PNG optimization, and generates the complete catalog, per-world manifests and deterministic data-only level ZIPs. It does not downscale or quantize source artwork. The original assets remain untouched. Asset paths, IDs, sizes and hashes are verified.
4. Review the world-level status and counts, expand a world in the review table to see individual level IDs and old/new revision hashes, inspect any non-blocking warnings, and check the package sizes. New revision bytes are the sum of new catalog references, not necessarily the amount Git will transfer. Unchanged ZIP names/hashes are reused in the checkout. A world may be marked “Updated” even if only metadata or order changes.
5. Tick the review checkbox, then click **Commit & push reviewed release** and confirm. The server rejects stale draft tokens, modified source files, Git branch changes, dirty checkouts, changed package hashes, and remote divergence. The commit contains only catalog, manifests, required package files and .nojekyll. No force-push.
6. Once the remote branch is confirmed, allow Pages to deploy. Check:
   https://sandeshkota.github.io/curious-eyes-content/catalog.json
7. On an installed Step 90 Android app, Explore Worlds → Refresh worlds. Download/update the world or level. Verify play offline afterwards.

A successful push is **not** proof of a successful Pages deployment. The existing Step 90 web build still uses bundled content only. The dashboard reports the local checkout catalog and last confirmed push; it does not contact GitHub or claim that the live Pages site is up-to-date during a normal refresh.

## Status meanings
- **Bundled**: included in the staged game build; not eligible for the downloadable catalog.
- **Draft / Draft in review**: saved eligible downloadable content not in the current committed catalog.
- **In catalog — review changes**: already present in the local checkout catalog; build a review to assess saved edits.
- **Published (checkout)**: the reviewed world's generated catalog data matches the committed checkout.
- **Update in review**: metadata/order or a package revision has changed.
- **Unpublished / Will unpublish**: disabled, empty, removed, or changed to bundled; it will not appear in the regenerated downloadable catalog.
- **Pending push**: a release commit exists locally, but GitHub has not confirmed it. Retry push sends only the exact pending commit. A successful push followed by a connection failure is also recoverable by retry.

To unpublish just one level, disable it in the Editor and build/review/publish. To unpublish a world, disable the category or remove all enabled downloadable levels, then build/review/publish. Existing verified package files are retained for historical revisions. Unpublishing removes a catalog reference; it is not revocation of previously downloaded files or deletion of progress.

## Rollback
Release History shows up to 30 commits that changed catalog.json in the connected clone. Select **Review rollback** next to a previous release. Its catalog and referenced ZIPs are extracted from Git history and checked against their recorded byte sizes and SHA-256 hashes. The review shows what would change relative to the current commit. Confirm to publish it as a **new forward commit**.

Rollback does not reset, rebase or revert your game project, source level files, player save data, or Git history. The next normal release again uses currently saved authored data. Historical ZIPs must exist in that Git commit, so use a full clone rather than a shallow clone for complete history.

## Recovery / limits
- If the repository is dirty or the remote advanced, the dashboard refuses publishing. Inspect the separate content clone in Terminal, resolve any changes, then build a fresh review. It never runs an automatic pull, reset, rebase, or force-push.
- If Git commit fails (identity, signing, disk, etc.), the checkout may have staged/unstaged release files. Inspect `git status` and the diff in the **content** checkout; the remote catalog is unchanged. Resolve the error in Terminal; do not discard user changes blindly.
- After a commit but failed push, the pending receipt is saved before pushing. Use Retry push once Git credentials/network are working. If another person pushed to the remote, reconcile manually. If you manually resolve a pending release or lose the local cache, inspect branch history and remote state before retrying. To clear an obsolete receipt after manually reconciling, stop the editor and move `.godot/level_editor/publishing/pending.json` to a backup location; never clear it to bypass a divergence check.
- The Git identity/credentials are managed by your existing Git configuration, not by the browser. Git hooks are disabled for dashboard-driven commands to keep reviewed data intact; use Terminal if your repository requires custom hooks or interactive signing. The dashboard checks staged package bytes and rejects Git LFS/filters that transform files. It does not bypass branch protection or deploy directly to GitHub Pages.
- The previous Generate Content launcher/CLI remains available for offline/manual packaging, without connecting a clone:
  `python3 tools/content_publish.py`
  Output: `build/content-publish`. Copy and commit manually as in Step 90.
- Public GitHub Pages content, including code-locked worlds, is publicly downloadable. Code locks are not access control. The content repository is data only, not the game project.
- The dashboard serializes editor writes while packaging/publishing. Large libraries can take time. The editor is loopback-only, and release actions require explicit confirmation; all network operations occur through Git. No in-game networking changes are made.

## Tests
From the game repository root:

```sh
python3 -m unittest discover -s tools/level_editor/tests -p 'test_publishing.py' -v
node --test tools/level_editor/tests/publishing_ui.test.js
python3 -m unittest discover -s tools/content_tests -v
python3 tools/run_tests.py --suite downloadable_content
```

Optional wider regression:

```sh
python3 -m unittest discover -s tools/level_editor/tests -v
node --test tools/level_editor/tests/*.test.js
python3 tools/run_tests.py
```

The Python publishing integration uses actual disposable Git repositories and a local bare origin, plus the real Godot validator in an isolated fixture project. No live GitHub write or actual Pages deployment is performed. The JS UI tests simulate the DOM and request/response wiring; visual browser rendering and live Android/GitHub authentication need a manual smoke test.
