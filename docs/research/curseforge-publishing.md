# Publishing RecipeTracker on CurseForge: research notes

Researched 2026-12-24, seven weeks after WoW: Forever launched. CurseForge's moderation pages, the packager and the Forever interface number all change over time, so recheck anything a release depends on.

## How to read this

Every claim carries a tag.

- `[V]` verified. I read it in the cited source.
- `[I]` inferred. It follows from verified facts, but no source states it outright.
- `[S]` secondary. I read it only on a blog, forum or third-party page and did not trace it to a primary source.
- `[U]` unverified. Nobody has tested it yet.

Packager citations point at `BigWigsMods/packager` `master`, commit `e45e037683`. I read `release.sh` there to check how it handles Forever, because the README doesn't cover it. Line numbers are from that commit.

What I did: read CurseForge support articles, the Overwolf mod-author terms, the packager README, wiki and `release.sh`, warcraft.wiki.gg's TOC pages, Blizzard's add-on policy, and QuestieDB's `LICENSE.md` and `PROVENANCE.md`. I made one read-only call to Wago's public game-data endpoint. I could not run the packager on a throwaway clone (the tool permission was denied), so the example `.pkgmeta` below is checked against the `release.sh` source, not by a real run.

## TL;DR

- CurseForge has a Forever flavor. In its WoW search it shows up as "Forever" with game version type ID `88568`, and Forever addons list game version `1.60.1`. Interface `16001` maps to `1.60.1`. The packager detects `16???` as Forever and uploads to type `88568`. Wago has a `forever` patch list with `1.60.1`. So the current single TOC with `## Interface: 16001` needs no change for flavor detection.
- The only hard blocker on our side is the license. The repo has no LICENSE file. CurseForge asks for a license when the project is created, and `Data.lua` is built from QuestieDB, whose own license is "all rights reserved" with a GPLv3 offer from the Questie team. GPLv3 for RecipeTracker is the choice that lines up with that offer. Credit QuestieDB in the README and on the project page. The user has to pick the license.
- The name is a likely moderation problem. A Classic TBC addon called "Recipe Tracker" (slug `recipe-tracker`) already exists, and CurseForge asks for unique names. The CurseForge display name probably needs to differ, for example "RecipeTracker: Missing Recipes & Vendor Pins". The in-game folder can stay `RecipeTracker`.
- The CurseForge avatar must be our own 400×400 PNG. Blizzard's `INV_Scroll_04` icon counts as copyrighted imagery there.
- Automated releases work with `BigWigsMods/packager@v2` on tag push. The addon lives in a subfolder, so `.pkgmeta` needs `package-as` plus `move-folders`, and it must ignore `docs/`, `tools/`, `CLAUDE.md` and `GLOSSARY.md`. The token variable is `CF_API_TOKEN`. The wiki's `CF_API_KEY` still works but is marked deprecated.
- The user must create the CurseForge account, accept the author terms, create the project (name, avatar, license, description), make the API token and add it as a GitHub secret. An agent can write the `.pkgmeta`, the workflow, the TOC ID line, the LICENSE file, the attribution text and the description draft.

## 1. Account, project and moderation review

### Creating the project

- The submission form asks, in order: game, project name, logo, one-line summary, class, main category, up to four more categories, whether comments are allowed, "Experimental", editor type, description and license. Then it goes to moderation with "automated and manual checks". `[V]` https://support.curseforge.com/support/solutions/articles/9000199552-project-submission-guide-and-tips
- After creation you add images and files from the project page. `[V]` same URL.
- The logo must be a PNG of at least 400×400 at 1:1. It can't be a single-colour square, another project's avatar or a generic game graphic. `[V]` same URL. The moderation policies say avatars must not contain "copyrighted imagery" and warn about a webp bug. `[V]` https://support.curseforge.com/en/support/solutions/articles/9000197279
- Pick a license from the list or "Custom". `[V]` https://support.curseforge.com/support/solutions/articles/9000199552-project-submission-guide-and-tips
- The submission guide gives no review time. `[V]` same URL. A CurseForge contest page says moderation can take "a few days". `[S]` https://mod.curseforge.com/modding-contests/wow_midnight-addon_contest/terms-and-conditions/
- Authors must be "at least the legal age of majority" where they live, and accept the Mod Authors Terms (last updated 2025-08-05). Those terms give Overwolf a royalty-free licence to distribute the mod (2.3). They also require the author to hold the rights to everything in the mod (4.1(ii), (iv), (vi)) and to include the attributions that third-party open-source code needs (4.1(xi)). `[V]` https://legal.overwolf.com/docs/curseforge/mod-authors-terms

### What the review checks

- Project statuses: New, Changes Required, Changes Made, Approved, Rejected, Inactive, Abandoned. A project needs at least one file before it can be reviewed. A Rejected project "can not be re-evaluated or approved at a later date". Changes Required is the status you can fix and resubmit. Files are reviewed after the project page is approved. `[V]` https://support.curseforge.com/en/support/solutions/articles/9000197905-project-statuses-101
- Name: must not contain "game name, class name versions, file versions", and must be in English. Summary: about one sentence. Description: must say what the project adds or changes. `[V]` https://support.curseforge.com/en/support/solutions/articles/9000197279
- Files: archives must be `.zip`. External download links are not allowed. Every update "must include a change log". `[V]` same URL.
- Code: "Obfuscated or encrypted code or assets will be treated as suspicious". Code generated or loaded at runtime must come from the mod file itself. Personal player data needs opt-in consent. No bundled executables. `[V]` https://support.curseforge.com/support/solutions/articles/9000305672-code-and-file-safety-policy. That page is written for Minecraft-style mods and doesn't mention WoW. `Data.lua` is a plain, readable Lua table, so it should pass. `[I]`
- Blizzard's add-on policy says the same thing: add-ons must be free, the code "must in no way be hidden or obfuscated", and no ads or donation requests in game. `[V]` https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534

### Common rejection and "changes required" reasons

- Description problems are "by far the most common reason for requesting changes": walls of text, heavy capitals, vague comparisons. Generic names and summaries and personal statements also get flagged. So do re-uploads of someone else's project and avatars that use other people's assets. `[V]` https://blog.curseforge.com/how-to-pass-moderation-review-on-curseforge-2/ (CurseForge's own blog, 2025-02-09).
- Automatic file rejections that could hit a WoW zip: "File is a duplicate", "Invalid file extension, expected zip" (also triggered by a zip inside the zip), special or non-English characters in file names, and macOS `__MACOSX`/`.DS_Store` entries. `[V]` https://support.curseforge.com/support/solutions/articles/9000205250-system-rejection-messages. The packager builds the zip on Linux in CI, so the macOS case doesn't arise. `[I]`

### Risks specific to RecipeTracker

- **Name clash.** A search for "recipe tracker" shows an existing addon called exactly "Recipe Tracker" (slug `recipe-tracker`, Classic TBC) and many Forever recipe trackers ("Krabs - RecipeTracker", "BoomRecipeTracker", "Profession Recipe Tracker Forever"). `[V]` https://www.curseforge.com/wow/search?class=addons&search=recipe%20tracker. The submission guide says to pick a unique name and check for similar ones. `[V]` https://support.curseforge.com/support/solutions/articles/9000199552-project-submission-guide-and-tips. "RecipeTracker" alone will probably get Changes Required. `[I]` The display name and slug can differ from the folder and TOC name. `[I]`
- **Folder clash.** If another listed addon also installs a folder called `RecipeTracker`, users of both would overwrite each other. I didn't download the other addon to check its folder name. `[U]`
- **"Forever" in the name.** The rule against the game name in project names would also cover "Forever". `[I]` Many listed Forever addons have it in their names anyway (see the search above), so moderators may not enforce it. `[S]` Leave it out to be safe.
- **Avatar.** Don't use the in-game `INV_Scroll_04` icon. It's Blizzard art. `[I]` from the avatar rule above.

## 2. Which flavor and game version

- CurseForge's WoW search has the flavors Retail, Classic, Forever, Classic TBC, MoP Classic, WotLK Classic, Cataclysm Classic and Titan Reforged Classic. The "Forever" filter uses `gameVersionTypeId=88568`. `[V]` https://www.curseforge.com/wow/search?class=addons&pageSize=20&sortBy=popularity&gameVersionTypeId=88568
- A live Forever addon file shows "1.60.1" and flavor "Forever". `[V]` https://www.curseforge.com/wow/addons/forever-quests/files/9280389
- So RecipeTracker goes under **Forever**, game version **1.60.1**. It isn't Classic (Classic Era is `11509`, 1.15.9). `[I]`
- Interface numbers: Forever `16001`, Forever test `16002`, Classic Era (Vanilla) `11509`. `[V]` https://warcraft.wiki.gg/wiki/TOC_format
- The packager turns an interface number into a version as `major.minor(2 digits).patch(2 digits)`, so `16001` becomes `1.60.1`. `[V]` `release.sh` line 1377. Any `16???` is Forever (`toc_to_type`, line 212). The CurseForge upload looks the version up under type `88568` (line 2909). If the exact version is missing, it falls back to the nearest lower one and prints a warning (lines 2913-2925). `[V]` https://github.com/BigWigsMods/packager/blob/e45e037683/release.sh
- Wago lists `"forever": ["1.60.1"]` and `supported_forever_patches: "1.60.1"`, and accepts the TOC suffixes `_Forever` and `_Camelot`. `[V]` https://addons.wago.io/api/data/game
- WoWInterface: the packager maps Forever to WoWI type "Forever". `[V]` `release.sh` line 3028. I didn't confirm WoWInterface's own Forever category. `[U]`

## 3. TOC fields

The current TOC, `RecipeTracker/RecipeTracker.toc`:

```toc
## Interface: 16001
## Title: RecipeTracker
## Notes: Lists vendor, quest and drop recipes this character hasn't learned, and pins where to get them on the map.
## Version: 2.4.1
## IconTexture: Interface\Icons\INV_Scroll_04
## SavedVariablesPerCharacter: RecipeTrackerCharDB
```

| Field | Status | Notes |
|---|---|---|
| `## Interface` | OK | `16001` is Forever. Comma-separated lists are allowed, such as `## Interface: 16001, 16002` to cover the test realm too. `[V]` https://warcraft.wiki.gg/wiki/TOC_format. The packager reads every value. `[V]` https://github.com/BigWigsMods/packager#readme. Add `16002` only after testing on the test client, since the README warns against listing versions "you haven't tested your addon against". `[V]` same URL. |
| Per-flavor TOC files | Not needed | Only needed for one addon on several flavors. Forever's suffixes are `_Forever.toc` and `_Camelot.toc`. `[V]` https://warcraft.wiki.gg/wiki/TOC_format. The packager's TOC scan only looks for `_Camelot` among the Forever suffixes, not `_Forever` (lines 1187, 1424). `[V]` https://github.com/BigWigsMods/packager/blob/e45e037683/release.sh. So if a flavor TOC is ever added, name it `RecipeTracker_Camelot.toc`. `[I]` |
| `## Title` | OK | "Name displayed in the AddOn List". `[V]` https://warcraft.wiki.gg/wiki/TOC_format |
| `## Notes` | OK | The AddOn List tooltip. `[V]` same URL. |
| `## Version` | OK | Shown in the AddOn List tooltip. Some update tools expect it to start with a number. `[V]` same URL. See the versioning note in section 4. |
| `## IconTexture` | OK | Icon in the AddOn List. `[V]` same URL. |
| `## X-Curse-Project-ID` | **Missing** | Tells the packager which CurseForge project to upload to. The ID is in the "About Project" box on the project page. `[V]` https://github.com/BigWigsMods/packager#readme. It exists only after the user creates the project. |
| `## X-Wago-ID` | Missing, optional | From the Wago developer dashboard. `[V]` same URL. |
| `## X-WoWI-ID` | Missing, optional | The number in the WoWInterface addon URL. `[V]` same URL. You get it after the first manual WoWInterface upload. `[I]` |
| `## Category` | Missing, optional | A collapsible header in the in-game AddOn List. Use the standard names. `[V]` https://warcraft.wiki.gg/wiki/TOC_format. The standard name here is `Professions` (deDE `Berufe`, frFR `Métiers`, and so on). Localized lines look like `## Category-deDE: Berufe`. `[V]` https://warcraft.wiki.gg/wiki/Addon_Categories. Neither page says whether the Forever client reads it. Forever runs on the modern retail code, so it probably does. `[I]` See `wow-forever-recipe-vendors.md` section 1. |
| `## Author`, `## X-Website` | Missing, optional | `X-` fields are free-form and readable with `C_AddOns.GetAddOnMetadata`. `[V]` https://warcraft.wiki.gg/wiki/TOC_format. CurseForge doesn't need them. `[I]` |

CurseForge's own categories are set on the project page, not in the TOC. For WoW they include "Professions" (with Cooking, First Aid, Fishing, Leatherworking and other subcategories), "Map & Minimap" and "Tooltip". `[V]` https://www.curseforge.com/wow/search?class=addons&pageSize=20&sortBy=popularity&gameVersionTypeId=88568. A good fit is main category Professions, with Map & Minimap and Tooltip as extras. `[I]`

Suggested TOC lines to add once the project exists (`NNNNNN` is the real ID):

```toc
## Category: Professions
## X-Curse-Project-ID: NNNNNN
```

## 4. Packaging and automated releases

### Zip layout

- A WoW addon is a folder under `Interface\AddOns\`, and "The TOC file and folder name must match". `[V]` https://warcraft.wiki.gg/wiki/TOC_format. So the zip must hold one top-level folder `RecipeTracker/` with `RecipeTracker.toc` directly inside it, which is what the addon README's install steps already describe. `[I]`
- CurseForge's file articles give no WoW-specific layout. They require `.zip`, no nested zip, and no macOS junk. `[V]` https://support.curseforge.com/support/solutions/articles/9000197242-file-project-types-and-additional-fields and https://support.curseforge.com/support/solutions/articles/9000205250-system-rejection-messages
- Expected contents:

```text
RecipeTracker-v2.4.1.zip
└── RecipeTracker/
    ├── RecipeTracker.toc
    ├── Core.lua  Data.lua  Minimap.lua  Pins.lua  Pins.xml
    ├── UI.lua  Zone.lua  ZoneUI.lua
    └── README.md
```

### Why this repo needs `package-as` and `move-folders`

- The packager names the package after the shortest `.toc` in the repo root. If there is none, it stops with "Could not find an addon TOC file. In another directory? Set 'package-as' in .pkgmeta". `[V]` `release.sh` lines 1408-1415, https://github.com/BigWigsMods/packager/blob/e45e037683/release.sh. Our TOC is in `RecipeTracker/`, so `package-as` is required. `[I]`
- With `package-as: RecipeTracker`, the whole repo is copied into `.release/RecipeTracker/` (`pkgdir`, line 1523), which would give `RecipeTracker/RecipeTracker/...`. `move-folders` paths include the package name as their root. `[V]` https://github.com/BigWigsMods/packager/wiki/Preparing-the-PackageMeta-File. Moving `RecipeTracker/RecipeTracker` to `RecipeTracker` pulls the addon files up one level. `release.sh` allows a move into the folder's own parent (the `"$srcdir" != "$destdir/"*` check, lines 2766-2776). The same `move-folders` entry tells the TOC scan where the real TOC is (lines 1118-1123, 1431-1440). `[V]` same URL. I haven't run it. `[U]`
- `ignore` paths are working-copy paths and aren't affected by `move-folders`. Files starting with a dot (`.pkgmeta`, `.github`, `.gitignore`, `.gitattributes`) are always ignored. `[V]` https://github.com/BigWigsMods/packager/wiki/Preparing-the-PackageMeta-File. Untracked and git-ignored files (the local `RecipeTrackerAddon.zip`) are added to the ignore list. `[V]` `release.sh` "Add untracked/ignored files to the ignore list".
- The packager rewrites `.lua`, `.md`, `.toc`, `.txt` and `.xml` files: it substitutes keywords and converts line endings. `plain-copy` copies files as they are, and "can speed up packaging if your addon includes large data files". `[V]` https://github.com/BigWigsMods/packager/wiki/Preparing-the-PackageMeta-File. `Data.lua` is about 550 KB of generated data, so list it there. `[I]`

### Example `.pkgmeta` (repo root)

```yaml
package-as: RecipeTracker

move-folders:
  RecipeTracker/RecipeTracker: RecipeTracker

ignore:
  - docs
  - tools
  - CLAUDE.md
  - GLOSSARY.md

plain-copy:
  - RecipeTracker/Data.lua
```

If a repo-root `LICENSE` is added (section 5), leave it out of `ignore`. It stays at the package root, which after the move is `RecipeTracker/LICENSE`. `[I]` If root files like `CHANGELOG.md` show up in the zip, add them to `ignore`.

### Tokens and secrets

| Variable | Where to get it | Notes |
|---|---|---|
| `CF_API_TOKEN` | https://authors.curseforge.com/#/settings/api-tokens | Needed for the CurseForge upload. `[V]` https://github.com/BigWigsMods/packager#readme. The wiki workflow still uses `CF_API_KEY`, and `release.sh` accepts it as "deprecated" (line 507). `[V]` |
| `GITHUB_TOKEN` (built in) | Provided by Actions | The packager also accepts `GH_API_TOKEN`, `GITHUB_API_TOKEN` and the deprecated `GITHUB_OAUTH` (lines 508-510). `[V]` It needs `contents: write` and read-write workflow permissions, or the run fails with "Resource not accessible by integration". `[V]` https://github.com/BigWigsMods/packager/wiki/GitHub-Actions-workflow |
| `WAGO_API_TOKEN` | https://addons.wago.io/account/apikeys | Optional. Also needs `## X-Wago-ID`. `[V]` https://github.com/BigWigsMods/packager#readme |
| `WOWI_API_TOKEN` | https://www.wowinterface.com/downloads/filecpl.php?action=apitokens | Optional. Also needs `## X-WoWI-ID`. `[V]` same URL. |

The packager skips any site whose token or ID is missing. For CurseForge it returns early when the slug (the project ID) or the token is empty (`upload_curseforge`, line 2891). `[V]` https://github.com/BigWigsMods/packager/blob/e45e037683/release.sh. So Wago and WoWInterface cost one account, one ID line and one secret each, and can be added later without changing the workflow. `[I]`

The CurseForge upload API takes an `X-Api-Token` header, `GET /api/game/versions` and `POST /api/projects/{projectId}/upload-file` with `changelog`, `gameVersions`, `releaseType` (alpha/beta/release) and `relations`. `[V]` https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-api. The packager does all of this itself. `[V]` `release.sh` lines 2891-2960.

### Release type and versioning

- A tag containing "alpha" becomes an alpha file, one containing "beta" becomes a beta file, and anything else is a release. `[V]` `release.sh` lines 854-859. Only release files sync to the CurseForge app by default. Alpha and beta files sync only for users who opt in. `[V]` https://support.curseforge.com/support/solutions/articles/9000197242-file-project-types-and-additional-fields
- The packager takes the version from the tag on HEAD and builds a changelog from the commits since the previous tag. `[V]` https://github.com/BigWigsMods/packager#readme. CurseForge requires a changelog on every update. `[V]` https://support.curseforge.com/en/support/solutions/articles/9000197279. The automatic one covers that. `[I]`
- `## Version: @project-version@` would let the tag set the version. `[V]` https://github.com/BigWigsMods/packager#readme. But `tools/deploy.ps1` copies the raw repo, so local test installs would show the literal `@project-version@`. Keep the hard-coded `## Version: 2.4.1`, tag `v2.4.1`, and let the workflow stop if they disagree (the guard step below). `[I]`
- Tags must be annotated. `[V]` https://github.com/BigWigsMods/packager/wiki/GitHub-Actions-workflow

### Example workflow: `.github/workflows/release.yml`

Based on the packager wiki example. `[V]` https://github.com/BigWigsMods/packager/wiki/GitHub-Actions-workflow. The version guard is my addition.

```yaml
name: Package and release

on:
  push:
    tags:
      - 'v*'

permissions:
  contents: write

jobs:
  release:
    runs-on: ubuntu-latest

    env:
      CF_API_TOKEN: ${{ secrets.CF_API_TOKEN }}
      WAGO_API_TOKEN: ${{ secrets.WAGO_API_TOKEN }}   # optional; unset secret = Wago skipped
      WOWI_API_TOKEN: ${{ secrets.WOWI_API_TOKEN }}   # optional; unset secret = WoWInterface skipped
      GITHUB_OAUTH: ${{ secrets.GITHUB_TOKEN }}       # built in, creates the GitHub release

    steps:
      - name: Clone project
        uses: actions/checkout@v7
        with:
          fetch-depth: 0   # full history for the automatic changelog

      - name: Check tag matches TOC version
        shell: bash
        run: |
          toc_version=$(sed -n 's/^## Version:[[:space:]]*//p' RecipeTracker/RecipeTracker.toc | tr -d '\r')
          tag="${GITHUB_REF_NAME#v}"
          if [ "$toc_version" != "$tag" ]; then
            echo "Tag $GITHUB_REF_NAME does not match ## Version: $toc_version" >&2
            exit 1
          fi

      - name: Package and release
        uses: BigWigsMods/packager@v2
```

Release flow after setup:

```sh
git tag -a v2.4.2 -m "RecipeTracker 2.4.2"
git push origin v2.4.2
```

The first CurseForge file can come from this workflow or from a manual upload. Either way the project must exist first, because its ID goes in the TOC. `[I]`

## 5. Licensing and data attribution

### RecipeTracker's own license

- The repo has no LICENSE file. On GitHub, no license means default copyright. CurseForge asks for a license at project creation and says to check that any source you build on allows it. `[V]` https://support.curseforge.com/support/solutions/articles/9000199552-project-submission-guide-and-tips. CurseForge's blog adds that when no license is given, the default is All Rights Reserved. `[V]` https://blog.curseforge.com/how-to-pass-moderation-review-on-curseforge-2/
- The Mod Authors Terms make the author warrant they have the rights to everything in the mod and include required third-party attributions (4.1(ii), (iv), (vi), (xi)). `[V]` https://legal.overwolf.com/docs/curseforge/mod-authors-terms

### What `Data.lua` is built from

From `tools/README.md` and the `Data.lua` header:

1. **wago.tools client data** for build `1.60.1.71619`: item names, recipe spells, skill and reputation requirements, map IDs. This is Blizzard's game data read from the client. Every add-on works under Blizzard's ToU and EULA anyway. `[V]` https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534. I found no wago.tools terms page in this pass. `[U]`
2. **QuestieDB** (commit `3bd0486064`): vendors, droppers, spawn coordinates, quests, dungeon entrances. Its own `generated/` layer is a "delta-base from Wowhead Forever". `[V]` `tools/README.md`.
3. **`tools/camp_overrides.json`**: Merchant's Favor prices and reputation gates for 14 trade-camp vendors, copied by hand from Wowhead Forever pages. `[V]` `tools/README.md`.

### QuestieDB's license

- The GitHub API reports QuestieDB's license as "Other" (`NOASSERTION`). `[V]` https://api.github.com/repos/Questie/QuestieDB
- `LICENSE.md` says QuestieDB's data, schema and corrections came from Questie and are "subject to Questie's licensing". Because historic contributors never agreed a license, "when in doubt consider QuestieDB content ... as 'all rights reserved'". At the same time, "the Questie team is alright with others forking the repository or copying code from it under the GPLv3 terms, but we can not promise all contributors are". The Questie name and logo are excluded. `[V]` https://github.com/Questie/QuestieDB/blob/master/LICENSE.md
- Questie's own `LICENSE.md` has the same structure. `[V]` https://github.com/Questie/Questie/blob/master/LICENSE.md
- None of the Forever data files carry a file-level license, and the repo has no license file in a subfolder besides a third-party notice under `tools/lua-binary/`. So the root `LICENSE.md` governs the data we use. `[V]` QuestieDB file tree at `master`, and `data/Forever/foreverItemDB.lua` header.

### What that means for RecipeTracker

- `Data.lua` doesn't contain QuestieDB code. It holds facts (IDs, names, coordinates) that our script extracted and reshaped. Whether such facts are protected, and how strongly, depends on jurisdiction. The EU, for example, has a database right. I'm not qualified to settle that, and no source here does. `[U]`
- The low-risk route is to accept the Questie team's GPLv3 offer. License RecipeTracker under GPLv3, and credit QuestieDB with a link and the commit used. `[I]` GPLv3 keeps the source visible, which Blizzard's policy requires anyway. `[I]`
- If the user wants a permissive license such as MIT for the code, the generated `Data.lua` would still be QuestieDB-derived. Then the safer path is to ask the Questie team (GitHub issue or their Discord, per their `LICENSE.md`) whether shipping derived Forever data in another addon is fine. `[I]`
- Don't use the Questie name or logo anywhere on the project page. `[V]` QuestieDB `LICENSE.md`.
- **Wowhead.** I couldn't find Wowhead's terms of use. `https://www.wowhead.com/terms-of-use` returns 404, and the earlier research couldn't find them either (`wow-forever-recipe-vendors.md` section 1). `[U]` The trade-camp file is about 14 vendors' prices and reputation gates, typed in by hand. QuestieDB's generated layer is also Wowhead-derived, and QuestieDB ships it publicly. Credit "Wowhead Forever" in the attribution as a courtesy. `[I]`

### Suggested attribution text

For `RecipeTracker/README.md` and the CurseForge description:

> Recipe data is generated from World of Warcraft: Forever client data (via wago.tools), QuestieDB (https://github.com/Questie/QuestieDB, used under the GPLv3 terms its maintainers offer), and trade-camp vendor prices from Wowhead Forever. RecipeTracker is not affiliated with Questie, Wowhead or Blizzard Entertainment.

## 6. Checklist

| # | Step | Who |
|---|---|---|
| 1 | Pick a license (GPLv3 recommended, see section 5). Optionally ask the Questie team about derived data. | **User must do** |
| 2 | Add `LICENSE` at the repo root and the attribution paragraph to `RecipeTracker/README.md`. | Agent can do (after 1) |
| 3 | Choose the CurseForge display name. It must differ from the existing "Recipe Tracker" and leave out "WoW"/"Forever". | **User must do** (agent can suggest) |
| 4 | Make a 400×400 PNG avatar that isn't Blizzard art. | **User must do** (or approve one an agent drafts) |
| 5 | Draft the summary (one sentence) and description (what it does, filters, install, data sources, credits, and links at the bottom). | Agent can do |
| 6 | Take 2-3 in-game screenshots (window, map pins, tooltip). | **User must do** |
| 7 | Create or sign in to the CurseForge author account. Confirm age of majority and accept the Mod Authors Terms. | **User must do** |
| 8 | Create the project: game WoW, class Addons, main category Professions, extras Map & Minimap and Tooltip, comments on, the license from step 1, name, avatar, summary, description. | **User must do** |
| 9 | Copy the project ID from "About Project" and add `## X-Curse-Project-ID` (and `## Category: Professions`) to the TOC. | Agent can do (user gives the ID) |
| 10 | Generate a CurseForge API token at https://authors.curseforge.com/#/settings/api-tokens. | **User must do** |
| 11 | Add it as GitHub repo secret `CF_API_TOKEN`. Set Actions workflow permissions to read-write. | **User must do** (or an agent with `gh secret set`, but the token passes through the user) |
| 12 | Add `.pkgmeta` and `.github/workflows/release.yml` from section 4. Do a dry run with `release.sh -d` (no upload) in a throwaway clone to check the zip layout. | Agent can do |
| 13 | Bump `## Version` if needed, commit, then push an annotated tag `vX.Y.Z`. | Agent can do, once the user agrees to release |
| 14 | Check the Actions run: zip layout, CurseForge game version "1.60.1" under Forever, GitHub release. | Agent can do |
| 15 | Answer moderation notes (Changes Required) on the project page. | **User must do** (agent can draft replies and changes) |
| 16 | Optional: Wago account, project, `## X-Wago-ID`, `WAGO_API_TOKEN` secret. | **User must do** account and token; agent does TOC |
| 17 | Optional: WoWInterface account, first manual upload, `## X-WoWI-ID`, `WOWI_API_TOKEN` secret. | **User must do** account, upload and token; agent does TOC |
| 18 | On each Forever patch: bump `## Interface` once tested (`16002` and later), refresh data, tag. | Agent can do; user tests in game |

## Open questions

- Will moderation accept "RecipeTracker" next to the existing "Recipe Tracker"? Pick a distinct display name to avoid finding out. `[U]`
- Does another CurseForge addon install a folder named `RecipeTracker`? `[U]`
- Does the Forever client read `## Category`? Check in game: does the AddOn List show a "Professions" header? `[U]`
- Wowhead's terms of use and wago.tools' terms for redistributing derived data weren't found. `[U]`
- The example `.pkgmeta` hasn't been run through the packager yet (checklist step 12). `[U]`
