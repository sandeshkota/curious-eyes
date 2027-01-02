# Step 91B — World Discovery and personal library

## What changed

- **My Worlds:** lists enabled, unlocked bundled worlds and verified downloaded
  worlds, including partially downloaded worlds. A catalog refresh no longer
  adds uninstalled content to the library. The existing level row/progress UI
  remains. Each world has its public ID and Copy action. Downloaded worlds
  also have Remove; bundled worlds cannot be removed.
- **Discover more worlds:** opens a separate screen. Only opening this screen
  or selecting Refresh begins a catalog check (subject to network settings
  and the existing refresh interval). Search by name or full public World ID,
  select All / Not downloaded / Downloaded, and browse up to 12 worlds per
  page. A bundled world is also identifiable by an explicit search. Cards
  show level counts and download size before the player confirms a download.
- **Public World IDs:** six uppercase alphanumeric characters, displayed
  as three plus three (e.g. K7M-4XP). No O, I, 0 or 1. The canonical stored
  value has no hyphen. Names and old internal category/level IDs remain
  unchanged. IDs are generated once and stored in the authored registry.
  The 32-character alphabet gives 1,073,741,824 possible values; uniqueness
  is checked within the authored library. Deleted aliases are reserved.
  Public IDs are identifiers, not passwords; existing unlock codes are
  separate and entered using **Enter world code** in Discover Worlds.
- **Download management:** a world appears in My Worlds after its first
  verified level finishes installing. You can finish the remaining levels
  or update them later. Removing a world requires confirmation and removes
  its downloaded package revisions without erasing completion, rewards,
  settings, unlock codes or player history. Redownload via Discover.
  Unpublished installed levels remain playable and removable offline.
- **Platform support:** Web now uses the same validated ZIP install path as
  Android. It stores downloads in browser user storage (separate from the
  Android app and separate between origins/devices). Browser settings,
  private browsing, quota or clearing site data may remove those files;
  the game cannot guarantee permanent browser storage. Offline play after
  loading the app is distinct from offline launching of the web page.
  Downloaded content is not shared across devices.
- **Exports:** supported staged Web and Android builds remove downloadable
  level JSON files and remote-only artwork from their temporary export
  copy, preserving shared artwork, bundled levels, tutorial assets, and
  authored source files. This is a data-only catalog; it cannot deliver
  scripts or change gameplay code. The catalog schema/protocol stay at 1.

## One-time setup

1. Back up/commit your current game project. Extract the Step 91B patch
   **inside the curious-eyes game project root**, replacing corresponding
   files (requires Steps 90 and 91). It does not include your game registry,
   export presets, project settings, CI workflow, or artwork.
2. Restart your level editor Python process and hard-refresh its page.
   In the Categories/Levels area, expand the group and select
   **Assign missing World IDs**. This writes only missing public IDs to
   your existing registry, using the normal version check and registry
   backup. Alternatively, from the game repository root, run:

   ```sh
   python3 tools/world_ids.py
   ```

   The CLI creates a backup in .godot/level_editor/backups before writing.
   Run this once before the first Step 91B content publication and game
   export, so legacy IDs are fixed together. Do not manually replace,
   regenerate, or repurpose saved share_id values (or retired aliases).
3. Existing categories show their ID in the editor category list and
   read-only in the Edit Category dialog. New categories get their own
   ID automatically. Distribution and optional unlock code stay configurable.
4. Make sure your downloadable worlds have enabled categories and at
   least one enabled level. Use Step 91's publishing dashboard to Build &
   Review, then Confirm Publish to curious-eyes-content, or use the old
   Generate Content.command launcher. The catalog and per-world manifest
   now have an additional share_id field; unchanged ZIPs are reused.

   Manual method:
   ```sh
   python3 tools/content_publish.py
   ```

   Copy the generated **contents** of build/content-publish (catalog.json,
   worlds/, .nojekyll) to the separate curious-eyes-content repository root
   using your existing process. Do not overwrite its .git folder. Commit
   and push that repository. Do not move it inside the game checkout.
5. Commit the patch plus the migrated authored registry in the game repo.
   Publish a new Web build and Android APK once so players get the new
   Discover interface and public IDs. If using the Step 88 release CI
   workflow, it already calls tools/release.py; its new version applies
   this staging automatically. The old direct Godot editor export bypasses
   staging, so may still bundle all downloadable worlds. Use the release
   pipeline (with your existing SDK/signing/metadata settings), or locally,
   with installed export templates and a fresh output path:

   ```sh
   python3 tools/release.py build --target web --output build/release-91b
   ```

   Or, for Web only without release metadata/archive:
   ```sh
   python3 tools/asset_pipeline.py export --preset Web --output build/web-91b/index.html
   ```

   Android: use the existing Android CI signing and SDK configuration;
   the staged pipeline sets Internet permission. Do not replace your
   production release keys or uninstall an existing app to upgrade it.
6. Check GitHub Pages after the workflow completes. On a real phone and
   web browser, open My Worlds → Discover more worlds → Refresh worlds.
   Verify a newly published world appears only in Discover, search by
   the ID displayed in the editor, download, return to My Worlds, play
   and complete a level, then remove and download again. Check completion
   persists. Open Discover with offline networking to verify it uses
   the last saved catalog and keeps installed worlds.

## Future publication

Create a downloadable world in the editor, enable its levels, review and
publish from the content dashboard. Share the short World ID with players.
No game rebuild for new data-only worlds after Step 91B. Players decide
which worlds to download. For locked worlds, the player still needs the
unlock code; this is a UX gate only, not security for public GitHub Pages
content. Publishing a change to an existing world retains its ID.
Unpublishing stops advertising the removed content; it does not remotely
delete installed content or player progress.

## Design and limits

- The full lightweight catalog metadata is fetched/cached in one request;
  actual level ZIPs are downloaded only after confirmation. Pagination
  limits visible cards, not network metadata. Current protocol limits:
  100 downloadable worlds, 100 levels per world, 2,000 levels total, and
  a catalog of at most 1 MiB. A larger catalog will require a future
  segmented/versioned index. ID space is not the catalog size limit.
- Existing content catalogs without share_id remain readable; IDs are
  derived deterministically as a compatibility fallback. Persist and
  republish the authored IDs to ensure cross-build stability even if
  categories collide, are added or removed.
- World removal affects only local package storage. Previous completion,
  statistics and achievements are retained in their existing save systems.
  Browser site-data clearing or app uninstall can still erase local saves.
- Downloaded metadata cache uses private user storage. Internet permission
  is required on Android; HTTPS and host CORS support are required on Web.
- Installation remains bounded by package/hash validation, configurable
  storage limits, and browser/device free space. No online account or
  server-side player-data storage is introduced.

## Tests

From the game project root:
```sh
python3 tools/run_tests.py --suite world_discovery
python3 tools/run_tests.py
python3 -m unittest discover -s tools/content_tests -v
python3 -m unittest discover -s tools/level_editor/tests -v
python3 -m unittest discover -s tools/release_tests -v
python3 -m unittest discover -s tools/performance/tests -v
node --test tools/level_editor/tests/*.test.js
```

Headless tests use isolated regression content and user data. The Web
pack check verifies staged resource creation, not actual browser networking
or persistence. A real browser and Android device smoke test is necessary.
