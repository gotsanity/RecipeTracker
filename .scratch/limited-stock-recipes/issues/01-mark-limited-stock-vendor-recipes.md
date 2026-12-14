# Mark recipes a vendor sells in limited quantity

Status: needs-triage

Some vendors stock only one or a few of a recipe at a time and restock it later. The addon lists those like any other vendor recipe, so a player can travel to the vendor and find it sold out. Show which recipes are limited before the player sets off.

## What the user should see

- A marker on the recipe's row when the vendor's stock is limited, in the main window and the zone window.
- In the tooltip, "Limited stock" next to each vendor it applies to, with the quantity if it's known.
- Stock belongs to a vendor and recipe together: the same recipe can be limited at one vendor and unlimited at another. The row marker should mean that every vendor shown for it is limited.
- If it isn't known whether stock is limited, don't show it as unlimited.

## Where the data could come from

This is the open question. None of the data the build uses today has it:

- The client files don't include vendor stock, and QuestieDB has vendors but no quantities (`docs/research/wow-forever-recipe-vendors.md`, section 3.1).
- Wowhead's Forever pages have it (`stock` on item pages, `avail` on NPC pages, where -1 seems to mean unlimited). Scripts are blocked there, so an agent would have to read the pages in a browser. The trade-camp import snippet in `tools/README.md` already saves `avail`, but `--import-wowhead` drops it, so `camp_overrides.json` doesn't have it.
- CMaNGOS classic-db is said to list limited stock per vendor. It's Classic data, so Forever's changes wouldn't be in it, and anything from it would need the "assumed from Classic" mark. Not checked yet, including its license (GPL-3.0 according to another project).
- Everloot's public API reports whether a vendor's item is limited, but had almost no vendor data on 2026-12-13.

The user accepts QuestieDB as a dependency but sees smaller addons as flaky, and doesn't want to collect data by hand or rely on vendors they've already visited.

## To decide

- Which source to use, and whether Classic data is good enough for a first version.
- How the marker looks. The orange `*` is taken ("assumed from Classic").
- Whether it needs a filter like the others.

## Done when

- Limited recipes are marked in both windows and the tooltip, the source is documented in `tools/README.md`, and `refresh.py` shows stock changes in its preview.

## Comments
