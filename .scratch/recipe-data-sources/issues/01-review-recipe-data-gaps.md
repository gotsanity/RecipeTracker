# Review the recipe data gaps

Status: needs-triage

The recipe data refreshes from the client files and QuestieDB with `tools/refresh.py`. Two gaps don't fix themselves. Review them after a game patch, or when someone notices a wrong price or a missing recipe.

Figures are from 2026-12-13: client build 1.60.1.71346, QuestieDB 52ebcc9782.

## 1. Trade-camp prices don't refresh

Merchant's Favor prices and reputation gates for 316 recipes at the 14 trade-camp vendors come from `tools/camp_overrides.json`, which an agent read from Wowhead on 2026-12-01. If Blizzard changes one, the addon shows the old value, and the refresh preview doesn't notice.

To decide:

- Has anything changed at the trade camps since 2026-12-01? If so, an agent collects them again, following "Refreshing the camp data from Wowhead" in `tools/README.md`. Don't ask the user to do it.
- Should the preview warn when QuestieDB lists a recipe at a camp vendor that `camp_overrides.json` doesn't have? It would cover new recipes, not changed prices. As it is, the build would give such a recipe its base gold price, or `?`.
- Is there a better source by now? [Everloot](https://github.com/Everloot/everloot) has a public API built from player reports. When checked, three of the four vendors tried were empty, and it only had gold prices.

Already ruled out by the user:

- What's Training (`fusionpit/WhatsTraining`) as a source. Its prices matched all 314 of ours, but they see it as flaky. QuestieDB is fine.
- Recording prices when the player opens a vendor. The addon is there to send you to vendors you haven't visited.

## 2. Recipes the build skips

`build_recipe_catalog` needs an `ItemSparse` row for the recipe's name, profession and skill. 20 recipes have a vendor or dropper in QuestieDB but no such row, so the addon doesn't list them:

- Leatherworking: Dreamscale Breastplate (20382); Spitfire Bracers, Gauntlets, Breastplate (20506-20508); Sandstalker Bracers, Gauntlets, Breastplate (20509-20511); Bramblewood Belt, Boots, Helm (22769-22771)
- Blacksmithing: Heavy Obsidian Belt (22209), Light Obsidian Belt (22214), Ironvine Breastplate, Gloves, Belt (22766-22768)
- Alchemy: Major Healing Potion (13480), Disorienting Smog Potion (250996)
- Engineering: 9-60 Battery Pack (274049)
- Enchanting: Scroll: Wrath of the Swarm (234271), Enchanted Repellent (234272)

Libram of Binding (282712) is in the same state, but may not be a recipe.

To decide:

- Which of these can a player get in Forever now? A missing row may mean the item isn't released yet. That's a guess. Disorienting Smog Potion is sold by the trade-camp alchemists (248196, 256729), so it probably is available.
- For the ones that are, where do the name, profession and skill come from? QuestieDB has names but no skill level. A small hand-kept table in `build_data.py` would do for a few.

## Done when

- Each gap has a decision, and any work that follows has its own issue.

## Comments
