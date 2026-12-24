# Minimap button collectors: why EllesmereUI misses RecipeTracker's button

Researched 2026-12-24 against RecipeTracker 2.4.1 and the WoW: Forever client 1.60.1 (71619). Collector addons change often, so recheck the pinned commits below before acting on line numbers.

## How to read this

Every claim carries a tag.

- `[V]` verified. I read it in the cited source.
- `[I]` inferred. It follows from verified facts, but no source states it outright.
- `[S]` secondary. I read it only in a third-party write-up and did not trace it to a primary source.
- `[U]` unverified. Nobody has tested it yet. It needs an in-game check.

Sources and pins:

- EllesmereUI: `EllesmereGaming/EllesmereUI`, commit `72aa5741cb` (2026-12-24). Links use that commit.
- LibDBIcon-1.0: the WowAce Subversion repo, repository revision 168 (file last changed in r165, `DBICON10_MINOR = 57`). Links use the `!svn/bc/168` form so they stay pinned. SexyMap's `.pkgmeta` points at this same repo as the library's home.
- LibDataBroker-1.1: `tekkub/libdatabroker-1-1`, commit `1a63ede024`. The library has been at minor version 4 since 2008, and SexyMap still ships that same file.
- SexyMap: `funkydude/SexyMap`, commit `eb80ab50b7` (2026-12-09).
- MinimapButtonButton: `Qblolz/MinimapButtonButton`, commit `117fc3afe5`. This is a public copy of the addon's code. I could not confirm that it is the author's own repo, and its TOC targets retail 10.1, so treat it as representative, not current.
- MinimapButtonBag: `cbwln/MinimapButtonBag`, commit `57cf212caa`.
- Blizzard FrameXML for Forever: `Gethe/wow-ui-source`, branch `forever`, commit `2b3f09328b` ("1.60.1 (71619)", 2026-12-22).

I cloned or downloaded all of these into a temp directory outside the repo and ran none of it. No forum posts were needed.

## TL;DR

- RecipeTracker's minimap button has no global name. `Minimap.lua` creates it with `CreateFrame("Button", nil, Minimap)`, and it does not use LibDataBroker or LibDBIcon. `[V]`
- EllesmereUI supports Forever (its Minimap module's TOC lists interface `16001`). It finds addon buttons by walking `Minimap:GetChildren()` and keeping only children that are Buttons, have a global name, are at least 20 px wide, and whose name does not end in a digit (unless it starts with `LibDBIcon10_`). An unnamed frame fails the name test, so EllesmereUI never collects it. `[V]`
- The other addons the player sees in EllesmereUI almost certainly use LibDBIcon, whose buttons are always named `LibDBIcon10_<name>` and parented to `Minimap`. `[I]`
- The addon compartment entry does not help either. EllesmereUI hides Blizzard's compartment button by default (`hideAddonCompartment = true`) and parks it on a hidden frame, so RecipeTracker's compartment entry is out of sight unless the player turns "Show Addon Compartment" on. `[V]`
- Root cause, high confidence: the button is anonymous. Smallest fix: give it a global name such as `RecipeTrackerMinimapButton`. That alone satisfies EllesmereUI and MinimapButtonButton. Collectors that read only LibDBIcon's registry (SexyMap, MinimapButtonBag) still won't see it. Full coverage needs LibDBIcon.

## 1. What RecipeTracker does now

- `RecipeTracker/Minimap.lua` makes a hand-built button: `button = CreateFrame("Button", nil, Minimap)`, 31×31, strata `MEDIUM`, fixed frame level 8. The second argument, the global name, is `nil`. `[V]` `RecipeTracker/Minimap.lua`, `CreateButton`
- The file header says "no libraries". The TOC loads no LibStub, CallbackHandler, LibDataBroker or LibDBIcon, and `Core.lua` never calls `LibStub`. `[V]` `RecipeTracker/RecipeTracker.toc`, `RecipeTracker/Core.lua`
- Textures: a 22 px black disc, the icon (`Interface\Icons\INV_Scroll_04`, kept in `button.icon`), the `Interface\Minimap\MiniMap-TrackingBorder` ring, and the `UI-Minimap-ZoomButton-Highlight` highlight. `[V]` same file
- Its position is an angle in `RecipeTrackerCharDB.minimap.angle` (default 225, lower left). It honours `GetMinimapShape()` if some addon defines it. `[V]` same file, `UpdatePosition`; `Core.lua` lines 990-994
- It also registers an addon compartment entry at runtime through `AddonCompartmentFrame:RegisterAddon{...}` when that frame exists. `[V]` same file, `RegisterCompartment`
- `ns.Minimap.Init()` runs at `PLAYER_LOGIN`. `[V]` `RecipeTracker/Core.lua` lines 1009-1020
- `/rtrack minimap` toggles it. If the button was hidden at login, it is created at that moment. `[V]` `Minimap.lua`, `Minimap_.Toggle`

## 2. How EllesmereUI finds minimap buttons

"Ellesmere" here is EllesmereUI by EllesmereGaming, the UI suite with a Minimap module that groups addon buttons into a flyout. The many other "EllesmereUI…" repos on GitHub are plugins or ports of it. `[I]`

### Forever support

- Every EllesmereUI module TOC, including `EllesmereUIMinimap.toc`, lists `16001` next to the retail interface numbers, and the suite ships a Forever-only module (`EllesmereUIForeverEssentials_Camelot.toc`, interface `16001`). `[V]` https://github.com/EllesmereGaming/EllesmereUI/blob/72aa5741cb94cfbf84a2c54c0a6ae3517afc3e14/EllesmereUIMinimap/EllesmereUIMinimap.toc

### The scan

`GatherMinimapButtons` in `EUI_Minimap_Buttons.lua` is the only place it collects addon buttons. `[V]` https://github.com/EllesmereGaming/EllesmereUI/blob/72aa5741cb94cfbf84a2c54c0a6ae3517afc3e14/EllesmereUIMinimap/EUI_Minimap_Buttons.lua#L374-L411

```lua
for _, child in ipairs({ source:GetChildren() }) do   -- source = Minimap (and its own flyout panel)
    local name = child:GetName()
    if flyoutBlacklist[name] then
    elseif IsPinFrame(name) then
    elseif child:IsObjectType("Button") and name
        and (not name:match("%d+$") or name:match("^LibDBIcon10_")) then
        local w = child:GetWidth() or 0
        if w >= 20 or _addonVisible[child] ~= nil then
            ... collect ...
```

A child is collected only if all of these hold. `[V]` same lines

1. It is a direct child of `Minimap`.
2. It is a `Button`. Non-Button frames get in only with a `LibDBIcon10_` name.
3. It has a global name. `child:GetName()` returns `nil` for an anonymous frame, so `and name` fails.
4. The name does not end in a digit, unless it starts with `LibDBIcon10_`.
5. The name is not on the blacklist (`ExpansionLandingPageMinimapButton`, `AddonCompartmentFrame`, a few replacement landing buttons) and does not start with `HandyNotes`, `TomTom`, `HereBeDragons`, `Questie`, `GatherMate`, `pin` or `Pin`. `[V]` same file, lines 186-212 and 323-342
6. It is at least 20 px wide the first time it is seen.

RecipeTracker's button passes 1, 2, 5 and 6 and fails 3. `[V]`

### When it scans

- A full apply scans once. A "late button pass" scans again, debounced by 0.1 s, on every `ADDON_LOADED`, every `PLAYER_ENTERING_WORLD`, and on LibDBIcon's `LibDBIcon_IconCreated` callback. `[V]` https://github.com/EllesmereGaming/EllesmereUI/blob/72aa5741cb94cfbf84a2c54c0a6ae3517afc3e14/EllesmereUIMinimap/EUI_Minimap_Apply.lua#L143-L217
- `PLAYER_ENTERING_WORLD` fires after `PLAYER_LOGIN`, so a named RecipeTracker button made at login would be picked up by that pass. A button first made later by `/rtrack minimap` would wait for the next loading screen or `/reload`. `[I]`

### It does not use LibDBIcon's registry

EllesmereUI asks LibDBIcon only for the creation callback, as a trigger to rescan. It never reads `lib.objects` or `GetButtonList()`. Discovery is purely the name scan above. `[V]` same file, lines 193-204

### What it does to a collected button

- It labels the button in the flyout by its global name, stripping `LibDBIcon10_`, `Lib_GPI_Minimap_`, `_MinimapButton` and `MinimapButton`. A frame named `RecipeTrackerMinimapButton` would show as "RecipeTracker". `[V]` https://github.com/EllesmereGaming/EllesmereUI/blob/72aa5741cb94cfbf84a2c54c0a6ae3517afc3e14/EllesmereUIMinimap/EUI_Minimap_Flyout.lua#L155-L160
- It hides ring and background art it recognises by file: `MiniMap-TrackingBorder`, `UI-Minimap-Background` and `UI-Minimap-ZoomButton-Highlight`. RecipeTracker uses the first and third, so they would be stripped cleanly. The black colour disc is not on that list and would stay. `[V]` same file, lines 44-68
- For its "boxes" look it uses `btn.icon` or `btn.Icon` as the icon. RecipeTracker already sets `button.icon`. `[V]` https://github.com/EllesmereGaming/EllesmereUI/blob/72aa5741cb94cfbf84a2c54c0a6ae3517afc3e14/EllesmereUIMinimap/EUI_Minimap_Layout.lua#L1240-L1272
- For buttons placed on its row it clears `OnDragStart` and `OnDragStop` and positions the button itself. `[V]` same file, lines 1240-1251
- It hooks `Show`, `Hide`, `SetParent` and `SetScale` on collected buttons to track what the owning addon wants. It does not hook `SetPoint`. `[V]` `EUI_Minimap_Buttons.lua` lines 257-321

### The compartment is hidden by default

- EllesmereUI's minimap defaults set `hideAddonCompartment = true`, with the comment "Hidden by default (product decision): users opt in via the Show Addon Compartment toggle." `[V]` https://github.com/EllesmereGaming/EllesmereUI/blob/72aa5741cb94cfbf84a2c54c0a6ae3517afc3e14/EllesmereUIMinimap/EllesmereUIMinimap.lua#L113-L118
- With that setting it reparents `AddonCompartmentFrame` onto a hidden frame and re-asserts that on every Blizzard `Show`, `SetParent`, `SetPoint` and `SetScale`. `[V]` https://github.com/EllesmereGaming/EllesmereUI/blob/72aa5741cb94cfbf84a2c54c0a6ae3517afc3e14/EllesmereUIMinimap/EUI_Minimap_Styles.lua#L30-L41 and lines 95-140
- It also alpha-zeroes `MinimapCluster`, the compartment's normal parent. `[V]` same file, lines 19-27; `EUI_Minimap_Apply.lua` lines 280-293

## 3. How the common collectors find buttons

### LibDBIcon-1.0 (how most addons make their button)

- `createButton` does `CreateFrame("Button", "LibDBIcon10_"..name, Minimap)`, stores it in `lib.objects[name]`, and fires `LibDBIcon_IconCreated` with the button and name. `[V]` https://repos.wowace.com/wow/libdbicon-1-0/!svn/bc/168/trunk/LibDBIcon-1.0/LibDBIcon-1.0.lua lines 251-315
- It uses the same strata and fixed level as RecipeTracker (`MEDIUM`, 8). RecipeTracker's button looks like it was modelled on it. The one difference that matters is the name. `[V]` same file, lines 257-260
- Collectors can list buttons through `lib:GetButtonList()` and `lib:GetMinimapButton(name)`. `[V]` same file, lines 447-457
- `lib:Register(name, ldbObject, db)` needs a LibDataBroker object with an `icon`. Saved position is `db.minimapPos` in degrees, and visibility is `db.hide`. `[V]` same file, lines 363-367; position code around line 161
- If `db.showInCompartment` is set, LibDBIcon also adds the addon to `AddonCompartmentFrame`, using the LDB object's `OnClick`. `[V]` same file, lines 623-662
- The library's TOC lists interface `16001`, so it declares Forever support. Its TOC also says `X-License: All Rights Reserved`. `[V]` https://repos.wowace.com/wow/libdbicon-1-0/!svn/bc/168/trunk/LibDBIcon-1.0.toc
- It requires LibStub, CallbackHandler-1.0 and LibDataBroker-1.1. `[V]` LibDBIcon-1.0.lua lines 9-17

### LibDataBroker-1.1

- `lib:NewDataObject(name, dataobj)` stores the object and fires `LibDataBroker_DataObjectCreated`. It is a data registry. It draws nothing on the minimap. `[V]` https://github.com/tekkub/libdatabroker-1-1/blob/1a63ede0248c11aa1ee415187c1f9c9489ce3e02/LibDataBroker-1.1.lua#L36-L49

### MinimapButtonButton

- It collects every LibDBIcon button from `LibDBIcon.objects` and listens for `LibDBIcon_IconCreated`. `[V]` https://github.com/Qblolz/MinimapButtonButton/blob/117fc3afe5ac3c8094b2b5c3836f00d013901f5d/MinimapButtonButton/Logic/Main.lua#L81-L112 and lines 386-396
- It also scans `Minimap:GetChildren()`. A child counts only if it has a global name, that name is not a secure (Blizzard-owned) global, it does not end in a digit, and it matches one of `^LibDBIcon10_`, `MinimapButton`, `MinimapFrame`, `MinimapIcon`, `[-_]Minimap[-_]` or `Minimap$`. `[V]` same file, lines 155-211
- Players can whitelist extra frames by global name. That too needs a name. `[V]` same file, lines 127-153

### SexyMap

- On mainline-family clients (Forever loads `Buttons.lua` through `[AllowLoadGameType mainline]`), it manages only Blizzard buttons from its own lists and buttons whose name contains `LibDBIcon`. It gets those from `ldbi:GetButtonList()` and the `LibDBIcon_IconCreated` callback, and does not scan `Minimap` children for addon buttons. `[V]` https://github.com/funkydude/SexyMap/blob/eb80ab50b7879fe1b11e6545a834f3d31c600d39/Buttons.lua#L497-L500 and lines 750-758; `SexyMap.toc` lines 43-59

### MinimapButtonBag

- It uses only LibDBIcon: `icon:GetButtonList()` and `LibDBIcon_IconCreated`. `[V]` https://github.com/cbwln/MinimapButtonBag/blob/57cf212caa4858101c6a2e509b0e4c3cfc5d6b0d/MinimapButtonBag.lua#L107-L123

### Summary table

| Collector | Reads LibDBIcon registry | Scans `Minimap` children | Needs a global name | Would a named RecipeTracker button be found? |
|---|---|---|---|---|
| EllesmereUI Minimap | No (callback only, to rescan) | Yes | Yes | Yes `[I]` |
| MinimapButtonButton | Yes | Yes, by name pattern | Yes | Yes, if the name contains `MinimapButton` `[I]` |
| SexyMap (mainline) | Yes | No | n/a | No `[I]` |
| MinimapButtonBag | Yes | No | n/a | No `[I]` |

## 4. The addon compartment on Forever

- Forever has it. `Blizzard_Minimap.toc` loads the mainline `AddonCompartment.lua` for every mainline-family game type and adds the Forever (`camelot`) `AddonCompartment.lua` and `.xml` on top. `[V]` https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_Minimap/Blizzard_Minimap.toc#L48-L51
- On Forever, `AddonCompartmentFrame` is a `DropdownButton` parented to `MinimapCluster` and anchored under `GameTimeFrame`. `[V]` https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_Minimap/Camelot/AddonCompartment.xml
- `RegisterAddon(addonData)` appends to `registeredAddons` and shows the button when at least one addon is registered and the `UserAddonsDisabled` game rule is off. TOC entries `AddonCompartmentFunc`, `AddonCompartmentFuncOnEnter` and `AddonCompartmentFuncOnLeave` register through the same list. `[V]` https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_Minimap/Mainline/AddonCompartment.lua#L102-L173
- So RecipeTracker's compartment entry works on the stock Forever UI. Under EllesmereUI's defaults the compartment button is parked out of sight (section 2), and the entry is unreachable until the player enables "Show Addon Compartment". `[I]`

## 5. Why RecipeTracker's button is missed

**Root cause: the button has no global name.** Confidence: high.

- EllesmereUI's only discovery path is the `Minimap:GetChildren()` scan, and that scan skips any child whose `GetName()` is `nil`. `[V]`
- Every other test in that scan already passes for RecipeTracker's button: Button type, `Minimap` parent, 31 px wide, and no blacklisted name. `[V]`
- The buttons that do show up are LibDBIcon buttons, which always carry a `LibDBIcon10_` name. `[I]` I did not see the player's addon list.
- The fallback the addon relies on, the compartment, is hidden by EllesmereUI's defaults. That is why nothing at all appears for RecipeTracker. `[V]`

What I could not settle from source: whether the anonymous button still draws on the edge of EllesmereUI's square map. EllesmereUI leaves uncollected children alone, sets `GetMinimapShape` to `"SQUARE"` for square maps, and RecipeTracker honours that, so it should sit on the map edge. `[U]` Check in game.

## 6. Fix options

### A. Name the frame (smallest change, recommended first)

Change `CreateFrame("Button", nil, Minimap)` to `CreateFrame("Button", "RecipeTrackerMinimapButton", Minimap)`.

- Fixes EllesmereUI and MinimapButtonButton. The name has no trailing digit, contains `MinimapButton`, and EllesmereUI labels it "RecipeTracker". `[I]`
- One line, no libraries, no change to saved variables.
- Does not help SexyMap or MinimapButtonBag. They only read LibDBIcon's registry. `[V]`
- Some side effects to check in game. Once EllesmereUI collects the button, it takes over position and drag. RecipeTracker's `UpdatePosition` calls `SetPoint` on `Minimap` when a drag ends and when `/rtrack minimap` shows the button again, and EllesmereUI does not hook `SetPoint`, so the button could jump back to the map edge until EllesmereUI's next layout. `[U]` A guard such as "skip `UpdatePosition` when `button:GetParent() ~= Minimap`" would cover the flyout case. The black disc texture stays visible in EllesmereUI's box style because it is not a known border file. `[I]`
- A button made after login by `/rtrack minimap` waits for EllesmereUI's next `ADDON_LOADED` or `PLAYER_ENTERING_WORLD` pass. `[I]`

Don't name it `LibDBIcon10_RecipeTracker` to "pass as" LibDBIcon. EllesmereUI and MinimapButtonButton would accept it, but SexyMap and MinimapButtonBag still wouldn't, because they read `lib.objects`, not names. It would also collide with a real LibDBIcon registration of that name. `[I]`

### B. Use LibDBIcon only if another addon already loaded it

At `PLAYER_LOGIN`, call `LibStub and LibStub("LibDBIcon-1.0", true)`. If it exists, register an LDB launcher and let LibDBIcon build the button. Otherwise fall back to the named hand-made button from option A.

- Works with every collector when any LibDBIcon-using addon is installed, which is the usual case for players who use a collector. `[I]` Every non-load-on-demand addon has loaded by `PLAYER_LOGIN`, when `Minimap.Init` runs. `[I]`
- No third-party code in this public repo.
- Two code paths to keep working, and the button's look and saved position differ by path. Saved position would need mapping between `minimap.angle` and `minimapPos`. Both are degrees with the same 225 default, so the mapping is a rename. `[V]`
- Breaks silently if the player uninstalls the last addon that embeds LibDBIcon. The fallback still works, just without SexyMap support.

### C. Embed LibStub, CallbackHandler-1.0, LibDataBroker-1.1 and LibDBIcon-1.0

The standard approach most addons use.

- Every collector in this report finds the button, and the compartment entry comes free through `db.showInCompartment`. `[V]` for the mechanisms, `[I]` for the outcome
- Removes RecipeTracker's own positioning and drag code. LibDBIcon handles round and square shapes, `GetMinimapShape`, locking and fade-on-hover.
- Adds four libraries to an addon that is deliberately library-free, plus a way to keep them current. `deploy.ps1` copies `RecipeTracker/` as it is, so they would have to be committed, not pulled at package time.
- LibDBIcon's TOC says `X-License: All Rights Reserved`. Embedding it is what nearly every addon does, but committing it to a public repo copies code that no explicit licence lets us redistribute. Weigh that, or use option B. `[V]` for the licence text, `[I]` for the risk
- Saved-variable migration from `minimap.angle` and `minimap.hide` to `minimapPos` and `hide`.

### D. Do nothing in code, tell the player to enable the compartment

Turning on "Show Addon Compartment" in EllesmereUI's minimap options makes RecipeTracker's existing compartment entry reachable. `[I]` It only opens the main window, has no right-click for the zone window, and every EllesmereUI user would have to find it. It is a workaround, not a fix.

### Recommendation

Do A now. It is one line plus a small position guard, and it fixes EllesmereUI, the case the player hit. If SexyMap or MinimapButtonBag users show up, add B on top. Choose C only after deciding the licence question is acceptable for this repo.

## Open questions

- Does the anonymous button currently still draw on the edge of EllesmereUI's minimap? `[U]` One `/reload` with EllesmereUI on will show it.
- After A, does dragging inside EllesmereUI's flyout or row fight with RecipeTracker's `UpdatePosition`? `[U]`
- Which addons does the player see in EllesmereUI's flyout? If any are not LibDBIcon buttons, they would confirm the name scan from the other side. `[U]`
