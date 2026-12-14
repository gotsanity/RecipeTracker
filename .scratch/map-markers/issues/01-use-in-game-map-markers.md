# Use the in-game map marker, so it can be removed

Status: needs-triage

Clicking a recipe should mark the spot with the game's own map marker and nothing that behaves differently from it. The player must be able to remove the marker from the map. Today they can't: the only way is `/rtrack clear`.

## What happens now

A click puts up to three things on the map (`RecipeTracker/Pins.lua`, `Pins.xml`):

1. The game's own waypoint (`C_Map.SetUserWaypoint`), which also gives the on-screen arrow.
2. A custom label with the vendor's or monster's name, because the game's waypoint can't carry a name.
3. From the zone window, blue dots at every other spawn of that NPC.

The label and dots ignore the mouse, so they can't be clicked away. They also outlive the waypoint. When the player removes the waypoint, `USER_WAYPOINT_UPDATED` only redraws our pin, and since the game's marker is gone, it draws our own icon in its place. To the player, the marker can't be removed. It's saved in `RecipeTrackerCharDB.pin` too, so it returns after a `/reload`.

## What the user should see

- One click sets the game's marker at the recipe's source.
- Removing that marker the normal way, on the map, removes everything the addon added, and it stays gone after a `/reload`.
- Setting a waypoint somewhere else also clears the addon's markers.
- `/rtrack clear` still works.

## To decide

- **The name label.** Drop it, or keep it attached to the game's marker so both go together? Without it, the name only shows in chat and in the addon's windows.
- **The blue dots.** The game allows one waypoint at a time, so it can't replace these. Drop them, or keep them and remove them together with the marker? They show the area a monster can be found in, which one point doesn't.
- **Maps that don't allow a waypoint** (`C_Map.CanSetUserWaypointOnMap` is false). The custom icon is the only marker there. If it stays, it needs its own way to be removed, such as a right-click.

A possible middle way: keep the label and dots, but clear them in the `USER_WAYPOINT_UPDATED` handler when our waypoint is gone. Three things to watch:

- The event also fires while the addon sets its own waypoint.
- The handler is only registered while the world map is open, so it misses a waypoint removed any other way.
- The saved pin is restored at login without setting the waypoint again, so a missing waypoint doesn't always mean the player removed it. Check in game whether the waypoint itself survives a `/reload` or a relog.

## Done when

- The behaviour above works in game, and the Pinning sections of `RecipeTracker/README.md` and `docs/addon-design.md` match it.

## Comments
