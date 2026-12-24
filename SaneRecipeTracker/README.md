# Sane Recipe Tracker

A WoW: Forever addon. It opens a window that lists the recipes your character hasn't learned yet and can get from a vendor, a quest or a monster, grouped by profession and sorted by required skill. Click a recipe and it pins the nearest place to get it on your map.

It targets the Forever client (1.60.1, interface 16001). It won't load on Classic Era or retail.

## Install

1. Close the game, or plan to `/reload` after copying.
2. Copy the whole `SaneRecipeTracker` folder into `World of Warcraft\_forever_\Interface\AddOns\`. You should end up with `...\AddOns\SaneRecipeTracker\SaneRecipeTracker.toc`. Don't nest it one level deeper.
3. Check that the folder contains `Data.lua`. The addon has no recipe list without it and says so in chat at login.
4. At character select, open AddOns and make sure Sane Recipe Tracker is ticked.

When you update from an older version, replace every file in the folder. Your saved settings stay.

Saved data is per character, in `WTF\Account\<account>\<realm>\<character>\SavedVariables\SaneRecipeTracker.lua`.

## Use

Type `/rtrack` or `/recipetracker` to open or close the window. You can also click the scroll button on the minimap edge, or pick Sane Recipe Tracker from the addon list button on the minimap. Escape closes the window. Drag the title bar to move it. The window remembers where you left it on each character.

Open each of your profession windows once. The addon reads which recipes you know while that window is open. Until you do, the profession's header says "open the profession window once to scan". The list still works before a scan, because it also asks the game whether you know each recipe's spell, but the scan is the backup if that check misses something.

### Filters

Six checkboxes sit at the top of the window. All start on, and each character remembers its own settings.

- **Trade camp.** Untick it to hide the vendors at the Merchant's Favor trade camps. A recipe that someone else also sells or drops stays in the list without the camp vendor.
- **Drops.** Untick it to hide monster drops, zone drops and world drops. A recipe that a vendor also sells stays in the list.
- **Quests.** Untick it to hide quest rewards. A recipe with another source stays in the list.
- **Raids.** Untick it to hide what comes from raids outdoor raid bosses like Azuregos, and Aisarra Nightmeadow in Mount Hyjal, who sells the Tier 1 class sets. Dungeons stay. A recipe with another source stays in the list.
- **Raid class.** This button picks a class and hides raid recipes whose item doesn't suit it. Tier 1 set recipes show only for the set's own class. Other armor goes by what the class wears at level 60: cloth for Mage, Priest and Warlock, leather for Druid and Rogue, mail for Hunter and Shaman, plate for Paladin and Warrior. Weapons go by what the class can use. Enchants always show. It only affects raid sources, so a recipe with another source stays in the list.
- **Rep locked.** Untick it to hide recipes that need a reputation you don't have yet. They come back when you reach it.
- **Not available now.** Untick it to hide holiday recipes while their holiday isn't running: Winter Veil and the Lunar Festival. During the holiday they're listed either way. While it's off, they show `Not now: <holiday>` in grey.

The missing counts in the headers follow the filters. If the filters hide everything you're missing in a profession, its header says how many recipes they hide.

### The list

Each profession header shows your skill and how many recipes you're missing. Click a header to collapse or expand it. Professions with no recipe in the data, like Skinning, show "(no recipe sources)".

Each recipe row shows the required skill, the name, and on the right either the price or the kind of drop. Drops are blue: `Drop: <monster>` for one monster, `Drop (N mobs)` for several, `Zone drop`, `Dungeon drop` (drops in several dungeons), or `World drop`. A recipe that a vendor sells shows the price even if it has other sources. A recipe you get from a quest shows `Quest: <name>` in yellow, or `Quest done` in grey if you've already done the quest and nothing else gives the recipe.

- A grey name means your skill is too low to use it yet, it only comes from a quest you can't pick up yet or have already done, or its holiday isn't running.
- A red name means you don't have the reputation the recipe or its vendor needs.
- An orange `*` means at least one source comes from Classic data and nobody has confirmed it for Forever.

Only vendors your faction can use show up. Monsters show up for both factions.

Hover a recipe for its item tooltip, the skill and reputation it needs, the vendors, and the monsters that drop it, each with zone and coordinates. Monsters and vendors inside a dungeon or raid say "inside <instance>" instead. The tooltip lists up to 10 vendors and 10 monsters, with 3 locations each.

For a quest reward, the tooltip also lists what the quest needs: level, skill, reputation, specialization and the quest before it. Green means you have it, red means you don't. Orange marks things the addon can't check, such as a holiday or an item you have to loot first. Quests for the other faction or another class aren't listed.

### Pinning

Click a recipe to pin the nearest place to get it. The addon tries vendors first, then quest givers, then monsters, then zone drops. Holiday vendors and quests come last while their holiday isn't running. The addon sets the game's own map waypoint and tracks it, so you get the arrow and distance on screen. It also writes a label on the world map, because the game's waypoint can't show one:

- a vendor or monster shows its name
- a quest giver shows the name and the quest. If the quest starts from a looted item, the pin marks who takes it.
- an NPC inside a dungeon or raid shows `Name (Instance)`, and the pin sits on the instance entrance
- a zone drop shows `Zone drop`, at the middle of where the dropping monsters spawn
- a recipe that drops in several dungeons shows `Dungeon drop (Instance)` at each dungeon's entrance, nearest first. Shift-click steps through the dungeons. The tooltip lists them all.

Shift-click the same recipe to step through every vendor, monster spawn and zone in that order. Each click replaces the previous pin. If you have TomTom installed, it gets a waypoint too.

A world drop has no spot to pin. Clicking a recipe that only drops that way prints a chat line saying so.

### The zone window

`/rtrack zone` opens a smaller window that lists only the missing recipes you can get where you are now. You can also right-click the minimap button or press "Zone window" in the main window. It switches by itself about a second after you change zones.

- Each recipe has a second line that says who sells it, drops it or gives the quest there. `+2 more` means there are other sources in the same zone. Hover for all of them.
- The list covers the zone you stand in and nothing next to it. In Durotar you don't see Orgrimmar's vendors until you walk in. Caves count as the zone around them.
- A recipe from a dungeon is listed in the zone that holds the entrance, with the dungeon's name. Inside the dungeon, the window lists only that dungeon.
- World drops aren't listed, because they belong to no zone. The main window has them.
- The filters are the same as in the main window, plus one. **Usable now** hides recipes above your skill or reputation, quests you can't pick up yet, and holiday recipes out of season. It starts off.

Click a recipe to mark it on the map. The waypoint goes to the nearest source in this zone, and a blue dot marks every other place that vendor or monster spawns in it. Shift-click steps to the next source. A zone drop has one point in the middle and no dots. Inside a dungeon nothing can be marked, because the data has no positions there.

Drag the title bar to move the window and the bottom-right corner to resize it. The padlock locks it in place: it no longer moves or resizes, but recipes stay clickable. Escape doesn't close it. Each character remembers the position, size, padlock and whether it was open.

### Commands

- `/rtrack` opens or closes the window.
- `/rtrack zone` opens or closes the zone window.
- `/rtrack clear` removes the pin, the map label and the game waypoint the addon set.
- `/rtrack reset` puts both windows back where they started, at their original size.
- `/rtrack minimap` hides or shows the minimap button.
- `/rtrack status` prints the data version, the filter settings, whether each holiday is running, recipe counts and when each profession was last scanned.

Drag the minimap button to move it around the minimap edge. It stays where you leave it.

## Manual test checklist

Run these on a character with at least one crafting profession. Leatherworking or Cooking on a Horde character works well.

Loading

- [ ] The addon appears in the AddOns list at character select with a scroll icon, and isn't flagged out of date.
- [ ] Logging in prints no Lua errors. Turn on `/console scriptErrors 1` first so errors show.
- [ ] `/rtrack status` prints a data build, non-zero recipe and NPC counts, and all filters on.
- [ ] Temporarily rename `Data.lua` and `/reload`. One red chat line says Data.lua is missing, and `/rtrack` opens a window that says the same. Rename it back and `/reload`.

Window

- [ ] `/rtrack` and `/recipetracker` both open and close the window.
- [ ] Escape closes it.
- [ ] Drag it somewhere, `/reload`, open it again. It's where you left it.
- [ ] `/rtrack reset` moves it back to the centre.
- [ ] It opens and closes during combat without errors.

Minimap button and addon list

- [ ] A round button with a scroll icon sits on the minimap edge. Hovering it shows "Sane Recipe Tracker" with click and drag hints.
- [ ] Left-click it. The window opens. Click again and it closes.
- [ ] Drag it around the minimap. It follows the edge. `/reload`. It's where you left it.
- [ ] `/rtrack minimap` hides it and says how to bring it back. `/rtrack minimap` again shows it. `/reload` in between keeps the setting.
- [ ] The addon list button on the minimap (the small one with a number) includes Sane Recipe Tracker with the scroll icon. Clicking it toggles the window.

Scanning

- [ ] Before opening any profession window, each profession header says "open the profession window once to scan".
- [ ] Open a profession window. Within a second the hint goes away for that profession.
- [ ] A recipe you already know doesn't appear in the list.
- [ ] Buy and learn a listed recipe. It disappears from the list without a `/reload`.
- [ ] Open another player's linked profession (shift-click their profession link in chat). Your own list doesn't change.
- [ ] Set a filter in the profession window (for example "Have Materials"), close and reopen it. The list still leaves out recipes you know.

Tree

- [ ] Headers show the profession name, your skill and a missing count.
- [ ] Rows are in order of required skill, then name.
- [ ] Click a header to collapse it. `/reload`, reopen. It's still collapsed.
- [ ] Gold prices show coin icons. Merchant's Favor prices show the currency icon. A vendor recipe with no price shows `?`.
- [ ] Drop-only recipes show a blue `Drop: <monster>`, `Drop (N mobs)`, `Zone drop` or `World drop` instead of a price.
- [ ] A recipe above your skill is grey.
- [ ] A rep-locked recipe is red if you're below the needed standing. Durotar Supply and Logistics patterns at Pawani are a good test below Honored.
- [ ] Recipes marked `*` say "Some source data assumed from Classic" in the tooltip.
- [ ] Skinning or Fishing shows "(no recipe sources)" if you have them.

Filters

- [ ] All boxes are ticked the first time you open the window.
- [ ] Untick Trade camp. Recipes sold only at the trade camp, like most of Pawani's patterns, disappear, and the missing count drops. A recipe also sold elsewhere stays, and its tooltip no longer lists the camp vendor.
- [ ] Untick Drops. Drop-only recipes disappear. A recipe that a vendor also sells stays.
- [ ] Untick both on a profession where that hides everything. The header says how many recipes the filters hide.
- [ ] `/reload`. The boxes keep their state. Tick them again.

Tooltip

- [ ] Hovering a recipe shows the item tooltip first. If it says "Retrieving item information", it fills in within a second or two.
- [ ] Below it are the required skill, any reputation requirement with your current standing, the vendors, and a "Dropped by" section for drop recipes.
- [ ] Recipe: Savory Deviate Delight (Cooking) says "Zone drop in The Barrens".
- [ ] A recipe from a dungeon monster or vendor, for example in Blackrock Depths, says "inside Blackrock Depths".

Pinning

- [ ] Click a vendor recipe. Chat says `Sane Recipe Tracker: pinned <Vendor> - <Zone> (x, y)`.
- [ ] The on-screen waypoint arrow appears and points at the vendor.
- [ ] The world map shows the vendor's name above the waypoint on the vendor's zone map.
- [ ] The label also shows on the continent map.
- [ ] Walk to the coordinates. The vendor is there and sells the recipe. If not, note the recipe and vendor, since the data may be wrong.
- [ ] For a recipe with several vendors, the first click picks the closest one on your continent.
- [ ] Shift-click the same recipe. The pin moves to the next vendor or spawn, and it wraps around after the last one.
- [ ] On a recipe that's sold and also drops, keep shift-clicking. All vendors come first, then monsters, then zone drops.
- [ ] Click a recipe that drops from one monster. The label shows the monster's name.
- [ ] Click Recipe: Savory Deviate Delight. The label says `Zone drop` and sits in The Barrens.
- [ ] Pattern: Prowler's Leather Gauntlets (Leatherworking 250) shows `Dungeon drop`. Its tooltip lists Blackrock Depths, Maraudon, The Temple of Atal'Hakkar, Uldaman and Zul'Farrak once each. Clicking pins `Dungeon drop (<Instance>)` at the nearest entrance, and shift-click steps through the others.
- [ ] Click a recipe from a dungeon NPC. The label says `<Name> (<Instance>)` and sits on the instance entrance.
- [ ] Click a world-drop recipe. Chat says `Sane Recipe Tracker: <Recipe> is a world drop; no specific location.` and the old pin stays.
- [ ] Click a different recipe. The old label is gone and the new one shows.
- [ ] `/rtrack clear` removes the label and the waypoint.
- [ ] `/reload` with a pin set. The map label is still there.

Quests

- [ ] On a Horde Leatherworker who hasn't done them, Pattern: Wild Leather Shoulders shows `Quest: Wild Leather Shoulders`. The tooltip says you need "Wild Leather Armor" first. Clicking pins Jangdor Swiftstrider in Feralas.
- [ ] A requirement you meet is green and one you don't is red.
- [ ] A recipe whose only source is a quest you've done says `Quest done`. Clicking it prints a chat line and the old pin stays.
- [ ] No quest for the other faction is listed.
- [ ] Untick Quests. Quest-only recipes disappear from both windows.
- [ ] Turn in a quest that rewards a listed recipe. The row changes without a `/reload`.
- [ ] In the zone window, the checkboxes fit on two lines at the smallest width.

Raids, reputation and holidays

- [ ] Untick Raids. Recipes that only come from Molten Core, Naxxramas and so on disappear. Dungeon recipes stay.
- [ ] Click Raid class. A menu lists Any class and the nine classes, with "(you)" after yours. If each click steps to the next class instead, the client has no menu API; that's the fallback.
- [ ] On a Leatherworker, pick Rogue. The Scarlet Infiltrator patterns stay and the Scarlet Huntsman ones disappear. Pick Hunter and it's the other way round.
- [ ] Untick Raids. Aisarra Nightmeadow's patterns (Grovekeeper, Wildstalker's, Spiritcaller and so on) disappear. Tick it and pick Druid: of hers, only Grovekeeper shows.
- [ ] The choice applies to both windows and survives a `/reload`. With Raids unticked the button is greyed out.
- [ ] Untick Rep locked. Every red recipe disappears from both windows.
- [ ] Outside Winter Veil, a cook who doesn't know Recipe: Egg Nog sees it in grey as `Not now: Winter Veil`. Untick Not available now and it disappears.
- [ ] Schematic: Snowmaster 9000 (Engineering) is listed as out of season too. Its tooltip names the quest "A Smokywood Pastures' Thank You!" and the gift it comes in.
- [ ] During Winter Veil, Egg Nog shows its price and stays listed with the box unticked. `/rtrack status` says "Winter Veil on".

Zone window

- [ ] `/rtrack zone`, right-clicking the minimap button and the "Zone window" button each open and close it.
- [ ] The title is your current zone, and every recipe's second line names a vendor or monster in that zone.
- [ ] Walk into another zone or a city. The title and list change within a couple of seconds.
- [ ] Enter a cave. The list stays on the zone around it.
- [ ] Enter a dungeon. The title becomes the dungeon's name. If the list is empty for a dungeon that should have recipes, note the exact title.
- [ ] Click a recipe that a monster drops. The waypoint appears, and the zone's map shows blue dots at the monster's other spawns. The continent map shows no dots.
- [ ] Click a vendor recipe that is also sold in another zone. The pin is in this zone.
- [ ] Shift-click a recipe with `+N more`. The pin moves to a different vendor or monster.
- [ ] Click a recipe in the main window. The blue dots go away.
- [ ] Inside a dungeon, clicking a recipe prints a chat line and the old pin stays.
- [ ] Move and resize it, `/reload`. It reopens in the same place at the same size.
- [ ] Click the padlock. The window can't be dragged or resized, and recipes still respond to clicks. `/reload` keeps it locked.
- [ ] Escape doesn't close it.
- [ ] Tick Usable now. Grey and red recipes disappear.
- [ ] Untick Drops. Both windows follow.
- [ ] Collapse a profession, then scroll. The rows don't overlap.
- [ ] Learn a listed recipe. It disappears.

## Known limits

- The addon reads recipe IDs with `C_TradeSkillUI.GetAllRecipeIDs`, which the wiki lists for Forever but Blizzard's own Forever UI never calls. If it's missing, the addon falls back to the list the profession window shows, which respects its filters. Clear the filters before opening a profession if a known recipe still shows as missing.
- Prices are base prices. Reputation discounts can make the real price a little lower.
- Vendors and monsters inside dungeons and raids are pinned at the instance entrance. Once inside, you find them yourself.
- A zone-drop pin marks the middle of where the dropping monsters spawn, not one monster. The addon shows no drop chances.
- Holidays are read from the in-game calendar, by English name. If the game has no calendar, Winter Veil counts as 15 December to 1 January and the Lunar Festival counts as not running.
- Recipes from containers, like chests and lockboxes, aren't covered. The exceptions are the Winter Veil gift and the Lunar Festival rocket recipes, which are listed under the quest that rewards them. A gift may not hold every recipe it's listed for.
- Quest locations are where the quest starts. The tooltip names the quest right before it, not the whole chain, so the giver may not offer it yet.
- Quest data mostly comes from Classic, so quests may have changed in Forever. Those recipes have the orange `*`.
- About 76 recipes, most of them from Aisarra Nightmeadow in Mount Hyjal, show `?` for price because neither the game data nor the camp data has a price for them.
- The minimap button assumes Forever's round minimap. If another addon makes the minimap square, the button only follows the square edge when that addon reports the shape through `GetMinimapShape`.
- The vendor and drop data is a snapshot. Blizzard hotfixes Forever often, so a vendor can move or stop selling something.

## Credits and license

Recipe data is generated from World of Warcraft: Forever client data (via wago.tools), QuestieDB (https://github.com/Questie/QuestieDB, used under the GPLv3 terms its maintainers offer), and trade-camp vendor prices from Wowhead Forever. Sane Recipe Tracker is not affiliated with Questie, Wowhead or Blizzard Entertainment.

Sane Recipe Tracker is free software under the GNU General Public License, version 3. See `LICENSE` in the source repository.
