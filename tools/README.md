# Regenerating RecipeTracker/Data.lua

## Refresh to the newest data

Use `refresh.py` for this. It wraps `build_data.py` with a review step.

```sh
py -I -B tools/refresh.py --check            # is there a newer game build or QuestieDB?
py -I -B tools/refresh.py                    # build a preview and show what would change
py -I -B tools/refresh.py --apply            # install the preview into the repo
py -I -B tools/refresh.py --apply --deploy   # the same, then run deploy.ps1
py -I -B tools/refresh.py --restore          # put the last backup back
```

The preview lists recipes, NPCs and quests added, removed and changed, and never touches the repo. `--apply` installs exactly that file. It refuses if `Data.lua` changed in the meantime, or if more than 25 recipes would disappear (`--allow-removals` overrides that). After editing `build_data.py`, use `--force` to preview its effect even when the versions are the newest.

"Check by hand" lists what the hand-kept tables in `build_data.py` may need: build warnings, new instances, and untagged vendors with many unpriced recipes, which is how a new raid vendor would look. Trade-camp prices aren't refreshed, because they need an agent with a browser; see below.

Downloads, the preview and the last 5 backups are in `%LOCALAPPDATA%\RecipeTrackerData`.

`build_data.py` writes `RecipeTracker/Data.lua`. The format is the data contract in `docs/addon-design.md`. Don't edit `Data.lua` by hand. Change the script or `camp_overrides.json` and run it again.

## Run the build directly

Python 3 with only the standard library. No Lua is needed, because the script parses QuestieDB's Lua tables itself and never executes them.

```sh
mkdir "%TEMP%\rt-data"        # any new, empty directory outside the repo
py -I -B tools/build_data.py "%TEMP%\rt-data" --build 1.60.1.71139 --questiedb-ref 04f6d2784a11d5cb683dcf4650612c0f5378cce5
```

Leave out `--build` to use the newest `wowf` build listed at `https://wago.tools/api/builds`. Leave out `--questiedb-ref` to use QuestieDB `master`. The script turns the ref into a commit SHA and writes it in the header of `Data.lua`. Pin both values when you want the same bytes again. Output is deterministic apart from `meta.generated`, which you can set with `--date YYYY-MM-DD`.

The work directory caches every download as `wago/<build>/<Table>.csv` and `questiedb/<sha>/<path>`. A second run reuses the cache. `--refresh` downloads everything again. A clean run downloads about 20 MB and takes under 10 seconds.

The summary on stderr has a per-profession table (vendor, drops, zoneDrop, worldDrop, drop-only, confirmed, assumed, vendor recipes with unknown cost), the drop thresholds, instance NPC counts and the file size. `--stats FILE` writes the same numbers as JSON, plus the dropped recipes, every instance NPC and where each NPC's spawns came from.

The script checks its own output before writing it. It re-parses the Lua and stops if any of these fail:

- every recipe has a source, and at most one of `drops`/`zoneDrop`/`worldDrop`
- every NPC in `vendors`, `drops` and a quest's `givers` is in `npcs`, and every NPC in `npcs` is used by one of them
- every quest in `quests` is in some recipe's list, and the other way round
- every `rep`/`sideRep` faction is in `factions`
- every point has x and y in 0..1, an unnamed `zoneDrop` has one point per map, and a 4th point element is a non-empty instance name (allowed only in `zoneDrop`)
- `camp` is 2586 or 2587, and `instance` is a non-empty string

## Where the data comes from

- **wago.tools client data** for the chosen build. `Item` (ClassID 9 marks recipes; `ItemSparse` has no class column), `ItemSparse` (name, required skill and rank, `MinFactionID`/`MinReputation`, `BuyPrice`), `ItemXItemEffect` + `ItemEffect` (the craft spell is the effect with `TriggerType` 6), `SkillLine` (names, and child lines folded into their parent, e.g. First Aid 2942 becomes 129), `Faction` (names) `UiMap` (the list of maps a spawn may use), and `AreaTable` + `Map` (which instances are raids).
- **QuestieDB** for vendors, droppers, spawns and dungeon entrances. The script starts from the raw files `data/Forever/foreverItemDB.lua` and `foreverNpcDB.lua`, then applies the static correction layers in the order QuestieDB documents in `docs/forever-delta-base.md`.
  1. `legacy/` Classic corrections (`classicItemFixes`, `classicNPCFixes`)
  2. `generated/` delta-base from Wowhead Forever (`foreverBaseItem`, `foreverBaseNpc`)
  3. `traces/` aggregated from in-game sessions (`foreverItemTraces` adds droppers, `foreverNpcTraces` positions)
  4. authored Forever corrections (`foreverItemFixes`, `foreverNPCFixes`)

  Quests come from `foreverQuestDB.lua` through the same layers, with the quest relation traces after the quest traces.

  From items it reads `vendors`, `npcDrops`, `questRewards` and `itemDrops`. From NPCs it reads name, title, faction, spawns and `zoneID`. Faction-dependent and dynamic corrections are skipped. Dungeon entrances come from `support/Forever/Zones/dungeons.lua`, with `subZoneToParentZone.lua` to place dungeon subareas.
- **`camp_overrides.json`** for the 14 profession vendors at the two trade camps (Durotar Supply and Logistics 2587, Azeroth Commerce Authority 2586). It records the Merchant's Favor cost and the "Requires Friendly/Honored with this faction" gate of every recipe they sell, copied from Wowhead Forever. Nothing else has that data.

## Rules the script applies

**Spawns.** A spawn is kept if QuestieDB's `areaIdToUiMapId` maps its area to a zone or orphan map that exists in the build's `UiMap` table. Coordinates go from percent to 0..1, rounded to 3 places.

**Instance NPCs.** An NPC whose spawns all lie in a dungeon gets `instance` and that dungeon's entrance points as `spawns`. "In a dungeon" means the area is a `dungeons.lua` entry, one of its listed alternative areas, or a subarea whose parent chain reaches one. An NPC with no spawns at all is placed by its `zoneID` the same way, which is how Ziri "The Wrench" Littlesprocket lands at Gnomeregan. If an NPC also has outdoor spawns, those win.

**Nameless NPCs.** Some new NPCs are in QuestieDB only as trace spawns, with no name yet. Most are mobs in The Barrow Deeps and Hyjal Summit. An NPC with a location but no name is kept as "Unidentified mob (*instance name*)", or "Unidentified mob" outside an instance, so its drops still count. Once QuestieDB gets the name, the next refresh picks it up.

Only the unconditional base table of `dungeons.lua` is used; its `Expansions.Current >= ...` blocks are for other game flavors. QuestieDB converted the entrances on Forever's changed maps (Stockade, Deeprun Tram, Stratholme, Naxxramas). It marks three entries "not Era-converted" (Stratholme - The Gauntlet, Bizmo's Brawlpub, Darkmoon Faire Island). The script doesn't trust those and falls back to an entry of the same name, so the Gauntlet uses Stratholme's converted entrances. Blackrock Mountain instances get both entrances, Searing Gorge and Burning Steppes, on the zone maps.

**Drops.** A recipe's droppers are the NPCs in its effective `npcDrops` that have a location (outdoor spawn or entrance).

- Up to 8 droppers: `drops` lists them.
- More than 8, all inside instances, at most 8 instances: a dungeon drop. `zoneDrop` gets one point per entrance of each instance, `{ uiMapID, x, y, "Instance name" }`. Blackrock Depths gives two points, both named "Blackrock Depths".
- Otherwise droppers are grouped by place. An instance is one place, however many entrances it has. An outdoor dropper counts in every zone map it spawns on. A main place holds at least 15% of the droppers. If there are at most 3 main places and together they hold at least 80% of the droppers, the recipe gets `zoneDrop`. That's one point per zone map, at the mean of the main-place droppers' spawn points there, with no name. Anything wider is `worldDrop`.

The constants are `DROPS_MAX`, `DUNGEON_DROP_MAX_INSTANCES`, `ZONE_DROP_MAX_ZONES`, `ZONE_SHARE_MIN` and `ZONE_COVER_MIN` at the top of the script.

**`confirmed`.** True only when every vendor and every dropper the recipe rests on came from a Forever-specific source: the delta, the traces, the authored Forever corrections or the camp file. A source from the raw file or the legacy layer is Classic data, so one of those makes the recipe `false`. Quest rewards follow the same rule. For an outdoor `zoneDrop` that means the main-place droppers; for a dungeon `zoneDrop` and for `worldDrop`, all located droppers.

**Quests.** A quest is kept if someone who gives it has a location. A quest started by a looted item uses the NPC who takes it, and records the item's name. Race masks are reduced to a side, with a warning if a quest is limited to some races of a side. `classes` is left out when the mask covers every class of a side. Holiday quests are recognized by `zoneOrSort` (`EVENT_SORTS`).

**Raids and holidays.** `raids` holds the used instances whose client map is a raid (`Map.InstanceType` 2). An NPC outdoors with boss rank gets `raid = "boss"`, and the hand-kept `RAID_VENDORS` get `raid = "vendor"`. An NPC whose title is in `EVENT_TITLES` gets `event`; Smokywood Pastures vendors are the only ones so far.

**Raid classes.** A recipe with a raid source gets `classes` from the item its spell makes (`SpellEffect.EffectItemType`): `ARMOR_CLASSES` or `WEAPON_CLASSES` by item subclass, narrowed by `AllowableClass`. Recipes from `RAID_VENDORS` use the class of their Tier 1 set instead (`RAID_SET_CLASSES`); a recipe that matches no set gives a warning. It's left out for enchants, cloaks and anything else that suits everyone.

**`cost`.** Only set for recipes with vendors. When only camp vendors sell a recipe, it's the camp price, usually `{ currency = 3402, amount = N }`. Camp items priced in gold use `ItemSparse.BuyPrice`, because Wowhead shows a reputation-discounted price. Everything else is `{ copper = BuyPrice }`, or nil when `BuyPrice` is 0.

**`rep` and `sideRep`.** `rep` is the item-level requirement (`MinFactionID`, reaction = `MinReputation` + 1). `sideRep` holds the camp gates per player side, built only when every vendor of the recipe is a camp vendor. A side with an ungated camp vendor gets no entry.

**`camp`.** Set on the 14 camp vendors to their camp's faction ID, from `camp_overrides.json`.

## Refreshing the camp data from Wowhead

Wowhead blocks plain HTTP requests, so the scripts can't do this step. An agent with a browser does it; never ask the user to. It reads 14 NPC pages in a normal browser, at a normal pace. Don't automate it beyond that.

1. Open `https://www.wowhead.com/forever/npc=<id>` for 248196-248202 (Horde camp, The Barrens) and 256729-256735 (Alliance camp, Redridge Mountains).
2. On each page, run this in the browser console and save the result as `wh-npc-<id>.json` in a folder outside the repo:

   ```js
   (() => { const lv = g_listviews['sells']; const h1 = document.querySelector('h1.heading-size-1');
     return JSON.stringify({url: location.href, title: document.title, heading: h1 && h1.textContent,
       mapper: (typeof g_mapperData !== 'undefined') ? g_mapperData : null, totalRows: lv.data.length,
       otherRows: lv.data.filter(r => r.classs !== 9).map(r => [r.id, r.name, r.classs]),
       recipes: lv.data.filter(r => r.classs === 9).map(r => ({id: r.id, name: r.name, skill: r.skill,
         cost: r.cost, conditions: r.playerConditions || [], standing: r.standing, avail: r.avail}))}); })()
   ```
3. Convert the files and rebuild:

   ```sh
   py -I -B tools/build_data.py --import-wowhead <folder>
   py -I -B tools/build_data.py <workdir>
   ```

The importer stops on a cost or condition it can't map to the contract. That would be a price in items, two currencies, or condition text it doesn't recognize. If the camp file is missing, the build still runs. Recipes sold only at the camps then get `cost = nil`, no `sideRep` and no `camp` marker.

## Known gaps (data as of 2026-12-24)

- 4 recipes are left out because none of their vendors or droppers has a location: Pattern: Cloak of Fire (14486), Pattern: Chromatic Cloak (18517), Pattern: Shifting Cloak (18519) and Blueprint: Field Guide (273098). Overall, 76 of the 3,738 vendors and droppers the recipes reference have no location.
- 106 recipes are dungeon drops with named entrance points. Most are Forever's new dungeon-set patterns spread over 4 to 8 instances. A recipe whose droppers are mostly, but not all, inside dungeons still follows the zone rule, so a few of those end up as `worldDrop`.
- 76 vendor recipes have `cost = nil` because `BuyPrice` is 0 and their vendor isn't a camp vendor. Most come from Aisarra Nightmeadow (264797, Mount Hyjal), who probably charges a currency. Wowhead would know, but this script only reads the camp pages there.
- Recipe items with no `TriggerType` 6 effect are skipped (8 in build 71619). Those are the Expert First Aid, Cooking and Fishing books and a few deprecated patterns. They teach ranks, not recipes.
- Containers aren't sources: QuestieDB's `objectDrops` (chests) and `itemDrops` (bags, lockboxes). The exceptions are the holiday parcels in `HOLIDAY_PARCELS`, whose recipes count as rewards of the parcel's quests. That leaves 26 recipes found only in containers.
- One quest reward is left out because nobody gives the quest: 8869 Sweet Serenity, a duplicate of 5305.

# Deploying the addon

`deploy.ps1` makes the installed `RecipeTracker` folder match the one in this repo: it copies new and changed files, deletes files the repo no longer has, and checks the result by hash. It touches nothing else in the WoW install. Saved settings are kept, because they live in `WTF`.

```sh
powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy.ps1 -DryRun   # preview
powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy.ps1
```

The last line says whether `/reload` is enough or the game needs a restart. The default target is `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns`; use `-AddOnsDir` for another one.
