# WoW: Forever recipe vendors: research notes

Researched 2026-12-01, four weeks after WoW: Forever launched. Blizzard hotfixes Forever every few days, so recheck anything here that a hotfix could change (prices, vendor stock, skill requirements).

## How to read this

Every claim carries a tag.

- `[V]` verified. I read it in the cited source.
- `[I]` inferred. It follows from verified facts, but no source states it outright.
- `[S]` secondary. I read it only on a guide site or in a third-party write-up and did not trace it to a primary source.
- `[U]` unverified. Nobody has tested it yet. It needs an in-game check.

Most UI-source citations point at Blizzard's Forever FrameXML as mirrored by `Gethe/wow-ui-source`, branch `forever`, commit `d9c22e32cb` ("1.60.1 (71139)", 2026-11-25). Links use that commit so line numbers stay valid.

What I downloaded, all into a temp directory outside the repo (`%TEMP%\wowf-research-Ytxlnk`): a shallow clone of the `forever` UI branch, four QuestieDB data files, and about 20 single-row wago.tools DB2 pages. I ran none of it. I also opened six Wowhead pages in a browser session to read their embedded data. Nothing was bulk-fetched.

## TL;DR

- WoW: Forever is an official Blizzard game that launched 2026-11-04. It is a reimagined level 1-60 original Azeroth, separate from both retail and Classic Era. The client is Blizzard product `wowf`, version 1.60.1 (latest build 71139), interface number `16001`. The player's description ("official Blizzard version of WoW Classic") is right about the content and wrong about the client. The client is built on the modern retail codebase, internal game type "camelot", in the "mainline" family. Modern APIs apply (`C_TradeSkillUI`, `C_Reputation`, `C_MerchantFrame`, `C_Map`). Classic Era APIs like `GetTradeSkillInfo`, `GetCraftInfo` and `GetFactionInfo` do not.
- Without an addon, `/run` plus `C_TradeSkillUI.GetAllRecipeIDs()` lists known and unknown recipes for whichever profession window is open. It fits in 255 characters. Getting that output into a file is the problem. `/chatlog` exists, but nobody has confirmed whether `print()` output lands in `WoWChatLog.txt`, and the chat window keeps only 128 lines. A tiny SavedVariables addon is the reliable route. Use per-character SavedVariables, partly because of a reproduced Forever beta bug in SavedVariables restoration (details in 2.2).
- Wowhead tracks Forever as its own flavor (`wowhead.com/forever/...`, its own tab in the site's version selector), and the data really differs from Classic. Same recipe, different vendors, prices, skill requirements and NPC reactions. Wowhead Forever is the best vendor source. It has sold-by lists, cost (gold or Merchant's Favor), stock, vendor reputation conditions as text, and NPC coordinates. It has no bulk export, plain HTTP requests to its pages get a 403, and I could not find its terms of use.
- Client data for the Forever build is on wago.tools as per-table CSV (product `wowf`). It is authoritative for recipe item → taught spell → profession, required skill, and item-level reputation requirements. It has nothing about which vendor sells what. That is server-side.
- QuestieDB (GitHub) has Forever NPC and item data with coordinates and vendor lists in Lua. It is Classic Era data converted to Forever maps, plus additions scraped from Wowhead Forever. It never removes a vendor, so a moved recipe still shows its old Classic vendor. Treat it as assumed-from-Classic unless Wowhead Forever or an in-game check confirms it.
- The join key is the recipe's spell ID. `C_TradeSkillUI` recipe IDs are spell IDs. Client DB2 maps item → spell through `ItemXItemEffect` → `ItemEffect` where `TriggerType = 6`. I verified this on two items.
- For this Horde character: Leatherworking and Cooking have plenty of vendor recipes. That includes the new Durotar Supply and Logistics camp west of the Crossroads, where recipes cost Merchant's Favor and some need Honored. First Aid has a handful. Fishing has no recipes, only the Expert book, which a 300 fisher already has. Skinning has none at all.

## Player context

Horde. Leatherworking, Skinning, Cooking, Fishing and First Aid all at 300. The player has several characters and wants the same export on each.

## 1. What is WoW: Forever?

### Blizzard's own description

- Blizzard announced "World of Warcraft: Forever" as a new game set in a reimagined original Azeroth, alongside modern and Classic WoW. It launched globally on November 4, 2026, beta started September 17, and access comes with a normal WoW subscription or Game Time. `[V]` https://worldofwarcraft.blizzard.com/en-us/news/24302093
- Blizzard says it "is built from the original level 1–60 world" and starts in the "Year 1" period of original WoW. `[V]` https://worldofwarcraft.blizzard.com/news/24315643
- Neither Blizzard page gives a client version, interface number, or "based on Classic Era patch X" statement. `[V]` same two URLs. The version facts below come from the UI source, Blizzard's patch CDN as tracked by wago.tools, and warcraft.wiki.gg.

### Client version and interface number

- The Forever UI export is version `1.60.1.71139`. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/version.txt
- The mirror's export job pulls Blizzard product `wowf` for this branch. `[V]` commit "Monitor wowf product", https://github.com/Gethe/wow-ui-source/commit/2c96fb4a5f
- wago.tools lists product `wowf` with builds 1.60.1.71139 (2026-11-25), .71091 and .71037. `[V]` https://wago.tools/api/builds (JSON)
- Interface number `16001`. warcraft.wiki.gg lists Forever 1.60.1 at 16001 on the live, beta and test rows. `[V]` https://warcraft.wiki.gg/wiki/API_GetBuildInfo and https://warcraft.wiki.gg/wiki/TOC_format. Questie's Forever TOC uses `## Interface: 16001`. `[V]` https://github.com/Questie/Questie/blob/master/Questie_Forever.toc

### The client is modern-retail code, not the Classic Era client

- warcraft.wiki.gg diffs the Forever API against mainline 12.1.5 (build 69952 → 1.60.1). `[V]` https://warcraft.wiki.gg/wiki/Patch_1.60.1/API_changes
- The Forever UI ships the modern Professions frame. `Blizzard_Professions.toc` declares `AllowLoadGameType: mainline` and loads `[Game]\...` overrides only for game type `camelot`. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_Professions/Blizzard_Professions.toc#L5-L23
- The glue screen uses the constant `WOW_PROJECT_CAMELOT`. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_GlueParent/Mainline/GlueParent.lua#L193-L194
- The TOC format page lists game types `forever` and `camelot` in the `mainline` family, next to `standard`, `plunderstorm` and `wowhack`. Addon TOC suffixes `_Forever.toc` and `_Camelot.toc` both work. `[V]` https://warcraft.wiki.gg/wiki/TOC_format. The API changes page says "Forever is now accepted as an alias for Camelot in TOC file suffixes." `[V]` https://warcraft.wiki.gg/wiki/Patch_1.60.1/API_changes
- So "Camelot" is the internal codename for Forever. `[I]`
- The game content descends from Classic. The wiki says Forever "has its roots in Classic". `[V]` https://warcraft.wiki.gg/wiki/WoW_Forever. QuestieDB built its Forever data by converting Classic Era build 1.15.9.69722 data to Forever map coordinates. `[V]` https://github.com/Questie/QuestieDB/blob/master/docs/forever-data.md. Wowhead's Forever item tooltips mirror Classic items with Forever-specific changes. `[V]` see section 3.2.

What this means for everything below. Use the modern APIs that warcraft.wiki.gg tags with game type "forever". Do not use Classic Era API docs or Classic Era vendor data without checking. `[I]`

### What the 300 skill cap says

- In Forever, Leatherworking and Cooking top out at Artisan 226-300. `[V]` https://warcraft.wiki.gg/wiki/Forever_leatherworking_patterns and https://warcraft.wiki.gg/wiki/Forever_cooking_recipes. Fishing is the same, with Artisan 225-300 from a quest. `[V]` https://warcraft.wiki.gg/wiki/Forever_fishing_techniques
- Retail removed First Aid in patch 8.0.1. It "remains in Classic and Forever". The Classic table raises the cap to 300 at 225 and to 375 at 300 (TBC). `[V]` https://warcraft.wiki.gg/wiki/First_Aid
- Five professions at exactly 300, one of them First Aid, rules out retail and TBC Anniversary (375 cap). It fits Classic Era or Forever. Combined with the player's statement, it supports Forever. `[I]`

## 2. Exporting learned recipes per profession

### 2.1 Without an addon: `/chatlog` and `/run`

`/chatlog` exists in Forever.
- The Forever slash-command code registers `CHATLOG`, which toggles `LoggingChat()` and prints the enabled/disabled message. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_ChatFrameBase/Shared/SlashCommands.lua#L845-L854
- `LoggingChat` "Gets or sets whether logging chat to Logs\WoWChatLog.txt is enabled", and the wiki tags it for Forever 1.60.1. `[V]` https://warcraft.wiki.gg/wiki/API_LoggingChat
- For Forever, the file should land in `World of Warcraft\_forever_\Logs\WoWChatLog.txt`. `_forever_` as the product folder comes from guide sites. `[S]` https://blog.curseforge.com/wow-forever-migrate-addons-beta-to-live/. The full path is `[I]`.
- Open question. Does `print()` or `ChatFrame:AddMessage` output get written to the chat log, or only real chat messages from the server? No source I found says. `[U]` My expectation is that it does not, so test before building on it. Run `/chatlog`, then `/run print("logtest")`, then `/chatlog`, and search the file for `logtest`.

`/run` exists, with conditions.
- The `SCRIPT` command (`/run`, `/script`) returns without doing anything if the client is in kiosk mode, if `C_AddOns.GetScriptsDisallowedForBeta()` is true, or if the game rule `Enum.GameRule.UserScriptsDisabled` is active. The first use shows the `DANGEROUS_SCRIPTS_WARNING` popup. Accepting it calls `SetAllowDangerousScripts(true)`. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_ChatFrameBase/Shared/SlashCommands.lua#L1224-L1236 and https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_StaticPopup_Game/GameDialogDefs.lua#L3209
- Which slash commands exist depends on the active game mode. `Standard` gets every category. Plunderstorm and WoWHack get a reduced list without debug commands like `/run`. `[V]` same file, https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_ChatFrameBase/Shared/SlashCommands.lua#L234-L269
- I could not see from the source which game mode Forever reports or whether its servers turn on `UserScriptsDisabled`. `[U]` Addons clearly run on Forever (Questie ships a Forever TOC), so a script ban seems unlikely. `[I]` A one-line `/run print(1)` settles it.

Limits.
- The chat edit box takes 255 visible bytes per line (`visibleBytes="255"`). `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_ChatFrameBase/Mainline/ChatFrameEditBox.xml#L3. Macro text is also capped at 255 letters. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_MacroUI/Blizzard_MacroUI.xml#L123
- Chat frames keep 128 lines, so a long dump scrolls away. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_ChatFrameBase/Mainline/ChatFrameOverrides.lua#L3
- The recipe API only answers for the profession whose window is open. `C_TradeSkillUI.GetAllRecipeIDs()` returns an empty table "if the trade skill panel has yet to be opened". `[V]` https://warcraft.wiki.gg/wiki/API_C_TradeSkillUI.GetAllRecipeIDs. So you open each profession window, then run the command, one profession at a time.
- `CopyToClipboard` exists but is marked `HasRestrictions`, so a script can't push text to the clipboard. `[V]` declaration at https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/OsDocumentation.lua#L10. That it is unusable from `/run` is `[I]`.

### Which API is correct for this client

- `C_TradeSkillUI` is the API. The Forever UI never calls `GetNumTradeSkills`, `GetTradeSkillInfo`, `GetNumCrafts` or `GetCraftInfo`. I grepped the whole branch. `[V]` The wiki shows `GetTradeSkillInfo` removed from retail in 7.0.3 and doesn't list it for Forever. `[V]` https://warcraft.wiki.gg/wiki/API_GetTradeSkillInfo. That the other three are also missing from the Forever client is `[I]`.
- `GetAllRecipeIDs()` "includes both learnt and unlearnt recipes and ignores all filtering". The wiki tags it for Forever. `[V]` https://warcraft.wiki.gg/wiki/API_C_TradeSkillUI.GetAllRecipeIDs. Blizzard's own list uses `GetFilteredRecipeIDs()` and splits learned from unlearned. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_ProfessionsTemplates/Blizzard_Professions.lua#L847
- `C_TradeSkillUI.GetRecipeInfo(recipeSpellID)` returns `TradeSkillRecipeInfo`, which has `recipeID`, `name`, `learned`, `sourceType`, `categoryID` and more. The argument is named `recipeSpellID`. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/TradeSkillUIDocumentation.lua#L639-L653 and https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/TradeSkillUITypesDocumentation.lua#L388-L432
- For an unlearned recipe, the Forever UI shows `C_TradeSkillUI.GetRecipeSourceText(recipeID)` as a tooltip. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_ProfessionsTemplates/Blizzard_ProfessionsRecipeSchematicForm.lua#L640-L660. If Forever fills that text with vendor names, the game itself tells you where each missing recipe comes from. What it actually contains on Forever is `[U]`.
- The profession window lists two primary and up to five secondary professions on Forever (`local prim1, prim2, sec1, sec2, sec3, sec4, sec5 = GetProfessions()`). Each tab appears only if `C_TradeSkillUI.CanTradeSkillShowCraftingUI(spellID)` is true. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_Professions/Camelot/Blizzard_ProfessionsFrame.lua#L4. That rule probably hides Skinning and Fishing, which have no recipes. `[I]`
- `GetAllRecipeIDs` returns every recipe the client knows for the skill line. That can include recipes nobody can get (faction-locked, unused). `[I]` Filter the "missing" list against the vendor catalog instead of trusting it alone.

Example `/run` (242 characters). Open one profession window first, then paste it. It prints each unlearned recipe's spell ID and name, then a count. Every function in it is in the Forever API docs or the wiki with a Forever tag (citations above). I have not run it in game. `[U]`

```
/run local T=C_TradeSkillUI local k,u=0,0 for _,id in ipairs(T.GetAllRecipeIDs()) do local r=T.GetRecipeInfo(id) if r.learned then k=k+1 else u=u+1 print(id,r.name) end end print(T.GetBaseProfessionInfo().professionName,k,"known",u,"missing")
```

Caveat (added on review). `GetAllRecipeIDs` appears nowhere in the Forever UI branch at `d9c22e32cb`: not in `TradeSkillUIDocumentation.lua` or any other generated API doc, and no Blizzard UI code calls it. Only the wiki's Forever tag supports it. `[U]` Blizzard's own recipe list calls `C_TradeSkillUI.GetFilteredRecipeIDs()` (also missing from the generated docs, but used by the UI, so it exists). If `GetAllRecipeIDs` errors in game, swap in `GetFilteredRecipeIDs` and clear the profession window's filters first, since its results respect them.

`GetBaseProfessionInfo()` returns a `ProfessionInfo` with `professionName`, `skillLevel` and `maxSkillLevel`. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/TradeSkillUIDocumentation.lua#L130-L137

My verdict. Use `/run` as a quick check. It does not work as an export. The 128-line buffer, the unknown chat-log behaviour and the one-profession-at-a-time rule all get in the way, and it records nothing about who ran it.

### 2.2 Fallback: a minimal SavedVariables addon (recommended)

Where SavedVariables go on Windows.
- Account-wide, `WTF\Account\ACCOUNTNAME\SavedVariables\AddOnName.lua`. Per-character, `WTF\Account\ACCOUNTNAME\RealmName\CharacterName\SavedVariables\AddOnName.lua`. `[V]` https://warcraft.wiki.gg/wiki/Saving_variables_between_game_sessions
- For Forever that is under `World of Warcraft\_forever_\WTF\`. `[S]` https://blog.curseforge.com/wow-forever-migrate-addons-beta-to-live/
- A TOC declares them with `## SavedVariables:` or `## SavedVariablesPerCharacter:`. `[V]` https://warcraft.wiki.gg/wiki/TOC_format

When they're written.
- "When you log out, disconnect, quit the game, or reload your user interface (`/reload`)." `PLAYER_LOGOUT` is the last event before the write. Only strings, booleans, numbers and tables are saved. `[V]` https://warcraft.wiki.gg/wiki/Saving_variables_between_game_sessions
- The wiki does not cover crashes. Assume a crash loses the session. `[I]`

Per-character vs account-wide. Use per-character.
- Questie's maintainers reproduced a Forever beta bug (build 69913) with a clean 15-line probe addon. After a full client restart, the client handed the addon `nil` even though the file on disk still held the previous session's data. `[V]` https://github.com/Questie/Questie/blob/master/docs/saved-variables-investigation.md. That doc dates from September. Whether live builds still do this is `[U]`.
- Why that matters here. An account-wide table that collects all characters has to be restored at login before you add the current character. If restoration fails, the next logout writes a file containing only the current character, and the others are gone. A per-character file holds one character and gets fully rewritten each session, so it never depends on restoration. `[I]`
- Per-character files also sit in a folder named after realm and character, which identifies the export twice over. Still put name, realm and faction inside the payload. The tool should not trust folder names alone. `[I]`
- The cost is that the reading tool has to glob `WTF\Account\*\*\*\SavedVariables\<AddOn>.lua` across characters. That's easy. `[I]`

What the addon should record. A field list, not an implementation.
- Identity. `UnitName("player")`, `GetRealmName()`, `UnitFactionGroup("player")`, `UnitGUID("player")`, a timestamp, and the client build. The Forever UI uses all of these globals. `[V]` grep of the branch.
- Per profession, recorded on `TRADE_SKILL_SHOW` or `TRADE_SKILL_LIST_UPDATE` (both events exist, `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/TradeSkillUIDocumentation.lua#L1388-L1404). Store profession name, skill line ID and skill level, plus every recipe's spell ID, name, `learned`, and the source text for unlearned ones.
- Reputation, as in 2.3.
- Merchant's Favor balance through `C_CurrencyInfo.GetCurrencyInfo(3402)`. The function exists in Forever `[V]` (https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/CurrencyInfoDocumentation.lua#L249). Currency 3402 is Merchant's Favor `[V]` (https://warcraft.wiki.gg/wiki/Merchant's_Favor). Also record gold.
- Known flight paths, as in section 4.
- Optional vendor snapshots, as in 3.5.
- The player still has to open each profession window once. Whether `C_TradeSkillUI.OpenTradeSkill(skillLineID)` can do it from addon code is `[U]`. Blizzard's own code calls it, and the docs don't mark it restricted. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/TradeSkillUIDocumentation.lua#L1113-L1126

Existing addons that already record known recipes on Forever. Named, not evaluated.
- Recipe Registry. MIT license, has a Forever file. Its page says it records what each character knows, shows unlearned recipes, and lists sources (trainer, vendor, drop, quest) with zone and, on Forever, coordinates. `[S]` https://www.curseforge.com/wow/addons/recipe-registry
- ForeverCodex. "All Rights Reserved". Scans profession windows and tracks learned recipes per character. No export mentioned. `[S]` https://www.curseforge.com/wow/addons/forevercodex
- LibProfessionDB, CraftLib, MasterCraft. They showed up in searches as Forever-related, and I didn't open them. `[S]` https://www.curseforge.com/wow/addons/libprofessiondb, https://www.curseforge.com/wow/addons/craftlib, https://www.curseforge.com/wow/addons/mastercraft

### 2.3 Exporting reputation the same way

- The API is `C_Reputation`. Forever's docs list `GetNumFactions`, `GetFactionDataByIndex`, `GetFactionDataByID`, `ExpandAllFactionHeaders`, `ExpandFactionHeader`, `CollapseAllFactionHeaders`, `GetReputationSortType` and `AreLegacyReputationsShown`. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/ReputationInfoDocumentation.lua. The wiki tags `GetNumFactions` and `GetFactionDataByID` for Forever. `[V]` https://warcraft.wiki.gg/wiki/API_C_Reputation.GetNumFactions and https://warcraft.wiki.gg/wiki/API_C_Reputation.GetFactionDataByID
- The old globals `GetNumFactions` and `GetFactionInfo` don't appear anywhere in the Forever UI, including the deprecated-API wrappers. `[V]` grep of the branch. Treat them as gone. `[I]`
- `FactionData` has `factionID`, `name`, `reaction`, `currentStanding`, `currentReactionThreshold`, `nextReactionThreshold`, `isHeader`, `isCollapsed`, `isChild` and `isAccountWide`. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/ReputationInfoDocumentation.lua#L341-L362
- `reaction` is a standing index from 1 (Hated) to 8 (Exalted). The Forever reputation frame builds its label from `"FACTION_STANDING_LABEL" .. factionData.reaction` `[V]` (https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_UIPanels_Game/Camelot/ReputationFrame.lua#L524), and those labels run 1 Hated, 2 Hostile, 3 Unfriendly, 4 Neutral, 5 Friendly, 6 Honored, 7 Revered, 8 Exalted `[V]` (https://warcraft.wiki.gg/wiki/StandingId).

Gotchas.
- Walking by index only sees what the reputation list shows. Collapsed headers hide their children (`isCollapsed`). Forever's reputation frame also has a sort/filter mode (All, Account, Character), and there's a separate legacy-reputation toggle. `[V]` the functions and enum exist, https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_UIPanels_Game/Camelot/ReputationFrame.lua#L7-L26. Whether those settings change what `GetNumFactions` returns is `[I]`.
- Questie flags that the old trick `ExpandFactionHeader(0)` (expand everything) is unverified on the modern API, which has a separate `ExpandAllFactionHeaders`. `[V]` https://github.com/Questie/Questie/blob/master/FOREVER_WORK_LEFT_TO_DO.md. Expanding headers also changes what the player sees in their reputation panel.
- The clean approach is to skip the walk. Call `C_Reputation.GetFactionDataByID(id)` for each faction ID the vendor data needs (section 3.6). No headers involved. `[I]` For example, `/run local f=C_Reputation.GetFactionDataByID(2587) print(f and f.name, f and f.reaction, f and f.currentStanding)` checks Durotar Supply and Logistics. Faction ID 2587 is `[V]` (section 3.3). The snippet itself is `[U]`.
- Forever rule. Characters only gain standing with their own faction's races. `[S]` I read this in a summary of https://warcraft.wiki.gg/wiki/WoW_Forever, not the exact wording. Alliance-only reputations will sit at their starting value forever on a Horde character. `[I]`

## 3. Catalog of vendor-sold recipes

### 3.1 Sources and which fields they have

| Field | Wowhead Forever | wago.tools `wowf` DB2 (client data) | QuestieDB Forever | warcraft.wiki.gg Forever pages |
|---|---|---|---|---|
| Recipe item ID and name | yes `[V]` | yes, `ItemSparse` `[V]` | yes `[V]` | names only `[V]` |
| Profession and required skill | yes, tooltip and `skill` on vendor lists `[V]` | yes, `RequiredSkill`, `RequiredSkillRank` `[V]` | profession via item subclass, no skill `[V]` | yes `[V]` |
| Spell it teaches | yes, tooltip link `[V]` | yes, `ItemXItemEffect` → `ItemEffect` `[V]` | no, `teachesSpell` empty for Forever `[V]` | no |
| Vendor NPC name and ID | yes, "Sold by" `[V]` | no, server-side `[I]` | yes, `vendors` `[V]` | rarely `[V]` |
| Zone | yes, area IDs `[V]` | no | yes, area IDs `[V]` | sometimes |
| x/y | yes on NPC pages, with `uiMapId` `[V]` | no | yes, Forever-converted `[V]` | sometimes |
| Faction | `react` per faction `[V]` field, encoding `[I]` | no | `friendlyToFaction` A/H/AH `[V]` | sometimes |
| Reputation requirement | item-level in tooltip, vendor-level as text `[V]` | item-level only (`MinFactionID`, `MinReputation`) `[V]` | no | no |
| Limited supply | `stock`/`avail`, -1 = unlimited `[V]` field, meaning `[I]` | no | no | no |
| Price | `cost` in copper or currency `[V]` | base `BuyPrice` only `[V]` | no | no |
| Bulk access | no export; pages need a browser; flavor-scoped tooltip JSON `[V]` | CSV per table per build `[V]` | Lua files on GitHub `[V]` | MediaWiki pages |
| Reuse terms | not found `[U]` | not found `[U]` | complicated, see below `[V]` | not checked `[U]` |

Wowhead Forever details.
- Wowhead's version selector has a FOREVER tab between RETAIL and CLASSIC. Forever pages live under `/forever/` and are titled "... - WoW Forever". Classic pages are titled "... - Classic World of Warcraft". `[V]` seen on https://www.wowhead.com/forever/item=19326/pattern-might-of-the-timbermaw and https://www.wowhead.com/classic/item=19326/pattern-might-of-the-timbermaw
- Item pages embed a `sold-by` list. Each row has NPC `id`, `name`, `tag`, `react`, `location` (area IDs), `cost`, `stock` and `envChange`. `[V]` browser read of https://www.wowhead.com/forever/item=18046/recipe-tender-wolf-steak
- NPC pages embed a `sells` list. Rows have item `id`, `name`, `skill`, `cost`, `avail`, `stack`, `standing`, `react`, `envChange`, and `playerConditions` where a condition applies. `[V]` browser read of https://www.wowhead.com/forever/npc=248201/pawani
- `cost` takes two shapes. Gold items are `[[copper]]`. Merchant's Favor items look like `[[0, [[3402, 90]], []]]` (money, then currency ID and amount, then items). `[V]` values. The shape reading is `[I]`.
- Vendor reputation gates show up as text like `"Requires Honored with this faction."`. The faction isn't named. It is the vendor's own faction. `[V]` text, `[I]` faction.
- NPC pages carry map data like `{"17":[{"coords":[[49.6,29.6]],"uiMapId":1413,"uiMapName":"The Barrens"}]}` (area ID, map coordinates, UiMap ID). `[V]` Pawani page.
- Every row on Pawani's list has `envChange.status = "new"`. That looks like Wowhead marking content that is new in Forever relative to Classic. `[I]`
- Structured access scoped to Forever. `https://nether.wowhead.com/forever/tooltip/item/<id>` returned JSON with Forever data. For item 19326 it said "Requires Leatherworking (265)", where the `/classic/` variant said 290. It includes the item-level reputation requirement and the taught-spell link. It does not include vendors. `[V]` fetched once each with curl. A plain curl of a Wowhead page returned CloudFront "403 Request blocked". `[V]` I did not try to get around that.
- Terms. I couldn't find or load Wowhead's terms of use. `[U]` Given the bot blocking, use Wowhead for manual or very low-volume lookups (the player's missing recipes, a few dozen items) and don't copy its database. `[I]`

wago.tools details.
- CSV export works per table and build, e.g. `https://wago.tools/db2/ItemSparse/csv?build=1.60.1.71139`. Tables I confirmed for the Forever build: `ItemSparse`, `ItemXItemEffect`, `ItemEffect`, `SkillLineAbility`, `SpellEffect`, `SpellName`, `SkillLine`, `Faction`, `ItemExtendedCost`, `UiMapAssignment`, `TaxiNodes`, `TaxiPath`, `TaxiPathNode`. `[V]`
- `ItemSparse` columns include `RequiredSkill`, `RequiredSkillRank`, `MinFactionID`, `MinReputation`, `BuyPrice`, `Bonding`. `[V]`
- Vendor inventories and NPC spawns don't exist in the client files for Blizzard-run games. `[I]` This matches the brief.
- I couldn't load the wago.tools homepage (403 to my fetcher), so I haven't seen its terms. `[U]` The data itself is Blizzard's client data.

QuestieDB details.
- Repo https://github.com/Questie/QuestieDB has `data/Forever/foreverItemDB.lua`, `foreverNpcDB.lua`, plus generated Forever corrections in `src/corrections/Forever/generated/`. `[V]`
- Item schema includes `vendors` (NPC IDs) and `teachesSpell`. NPC schema includes `spawns` (by area ID, x/y in map percent), `friendlyToFaction` and `subName`. `[V]` https://github.com/Questie/QuestieDB/blob/master/src/meta/itemMeta.lua and https://github.com/Questie/QuestieDB/blob/master/src/meta/npcMeta.lua. The raw Forever item file has only 15 columns, so `teachesSpell` is never set. `[V]`
- The base is Classic Era 1.15.9 data with coordinates converted to Forever map frames. "This assumes world positions did not move; it does not discover new or relocated content." `[V]` https://github.com/Questie/QuestieDB/blob/master/docs/forever-data.md
- A Wowhead-Forever-derived "delta-base" adds new records and vendor additions. "Uncertain removals are report-only." New spawns on the changed Redridge, Mulgore, Eastern Plaguelands and Stormwind map frames are withheld, and so are item source tabs with 200+ rows. `[V]` https://github.com/Questie/QuestieDB/blob/master/docs/forever-delta-base.md. The Forever item delta has zero `vendors_remove` entries. `[V]` grep. So a recipe that moved still shows its old Classic vendor. `[I]`
- License. The team is "alright with others forking the repository or copying code from it under the GPLv3 terms" but warns "when in doubt consider QuestieDB content ... 'all rights reserved'". `[V]` https://github.com/Questie/QuestieDB/blob/master/LICENSE.md

Official Blizzard change lists.
- Blizzard's Forever hotfix posts and beta development notes mention recipe changes. Dungeon-drop Blacksmithing and Leatherworking recipes became available (Oct 1). Pattern: Centaur Hoofwarmers was fixed to be learnable (Nov 23). "The Old Ways" now grants the Orcish War Leggings recipe through an item (Nov 17). A recipe was renamed: "Recipe: Elixir of Greater Firepower" became "Recipe: Elixir of Holy Power" (Nov 10). `[V]` https://worldofwarcraft.blizzard.com/news/24315281 and https://us.forums.blizzard.com/en/wow/t/wow-forever-beta-development-notes/2360696
- I found no official list of recipes moving between vendors. `[V]` for the pages above. Data comparison is the only way to find moves (3.2, 3.5).

### 3.2 Forever vs Classic: same recipe, different data

Recipe: Tender Wolf Steak, item 18046. `[V]` browser reads of `/forever/item=18046` and `/classic/item=18046`, sold-by lists.

| Vendor (NPC ID, area) | Classic price | Forever price |
|---|---|---|
| Dirge Quikcleave (8125, Tanaris 440) | 12,631c | 11,368c |
| Truk Wildbeard (4782, Hinterlands 47) | 12,000c | 11,400c |
| Innkeeper Fizzgrimble (7733, Tanaris 440) | 12,631c | 11,400c |
| Innkeeper Zizplink (255894, Riverglades 16591) | not sold | 11,368c |

Dirge Quikcleave's `react` is `[1,1]` on Classic and `[0,0]` on Forever. `[V]` QuestieDB places Zizplink in Riverglades at 78.8, 54. `[V]` https://github.com/Questie/QuestieDB/tree/master/src/corrections/Forever/generated (foreverBaseNpc.lua)

Pattern: Might of the Timbermaw, item 19326. `[V]` tooltip JSON and browser reads.

| | Classic | Forever |
|---|---|---|
| Required Leatherworking | 290 | 265 |
| Reputation | Timbermaw Hold, Honored | Timbermaw Hold, Honored |
| "Teaches" spell link | 23711 (the learning spell) | 23703 (the craft spell) |
| Meilosh (11557) price | 23,157c | 20,842c |
| Meilosh `react` | `[1,1]` | `[-1,1]` |
| Crafted belt stats | no Agility line | +14 Agility added |

Takeaways. The separation goes past the website, because the underlying records differ. `[V]` Classic data is wrong for Forever on price, skill, vendor list and sometimes NPC reaction. `[I]` Join on Forever IDs (3.4). Classic Wowhead links a different spell for the same item.

### 3.3 What the Horde character can actually buy, by profession

Item subclass check. The client's recipe subclasses are Book, Leatherworking, Tailoring, Engineering, Blacksmithing, Cooking, Alchemy, First Aid, Enchanting, Fishing, Jewelcrafting and Inscription. There is no Skinning. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/ItemConstantsDocumentation.lua#L521-L539

New in Forever, the trade camps.
- Azeroth Commerce Authority (faction 2586) and Durotar Supply and Logistics (faction 2587). `[V]` wago.tools `Faction` table, build 1.60.1.71139.
- You get Merchant's Favor (currency 3402) and reputation by filling crates and handing them in at either camp. The Horde camp is just west of the Crossroads. `[V]` https://warcraft.wiki.gg/wiki/Merchant's_Favor
- Wiki articles say high-end recipes cost Merchant's Favor "and have a reputation requirement". `[V]` https://warcraft.wiki.gg/wiki/WoW_Forever

Leatherworking. Yes, many vendor recipes.
- Pawani <Leatherworker>, NPC 248201, The Barrens 49.6, 29.6 (UiMap 1413). Wowhead lists 82 items. `[V]` https://www.wowhead.com/forever/npc=248201/pawani. Examples:
  - Pattern: Trapper's Leather Belt (252766), skill 60, 30 Merchant's Favor, no condition.
  - Pattern: Mystic Rugged Armor Kit (252941), skill 235, 90 Favor, "Requires Honored with this faction."
  - Pattern: Mender's Mail Belt (252925), skill 250, 90 Favor, Honored.
  - Leatherworking Certification (271626), 1,000 Favor. `[V]`
- The camp's reputation gate isn't in client data. For those three patterns `ItemSparse.MinFactionID` = 0. The `ItemExtendedCost` rows that cost Merchant's Favor also have `MinFactionID` = 0. `[V]` wago.tools single-row lookups. The gate lives in the server-side vendor entry, and Wowhead is the only place it shows up outside the game. `[I]`
- Classic reputation patterns carry the gate on the item. Pattern: Molten Helm is `MinFactionID` 59 (Thorium Brotherhood), `MinReputation` 4. Pattern: Might of the Timbermaw is 576, 5. Pattern: Primal Batskin Gloves is 270 (Zandalar Tribe), 5. `[V]` wago.tools `ItemSparse`. The wiki shows Might of the Timbermaw as Honored `[V]` (https://warcraft.wiki.gg/wiki/Pattern:_Might_of_the_Timbermaw). So `MinReputation` is 0-based (5 = Honored), and `reaction` = `MinReputation` + 1. `[I]` That rests on one confirmed data point plus the standard server enum.
- The wiki lists more Artisan vendor patterns at 300, including Corehound Belt, Lava Belt, Molten Belt, Molten Helm, Chromatic Gauntlets, Blood Tiger Breastplate and Shoulders, and Primal Batskin Bracers, Gloves and Jerkin. Most are reputation vendors. `[V]` list, https://warcraft.wiki.gg/wiki/Forever_leatherworking_patterns. Who sells each one in Forever needs Wowhead Forever.

Cooking. Yes, many vendor recipes.
- Aza'bek <Chef>, NPC 248198, The Barrens 49.6, 29.2, Horde. `[V]` QuestieDB delta. The Alliance camp equivalent is Kalsey Sanden (256731). `[V]` same.
- The wiki lists about 50 vendor-source cooking recipes from skill 1 to 300 and says Apprentice and Journeyman recipes are sold "throughout the world". `[V]` https://warcraft.wiki.gg/wiki/Forever_cooking_recipes
- Forever added vendors to old recipes. Recipe: Smoked Sagefish (21099) and Recipe: Sagefish Delight (21219) gained ten vendors each, including Aza'bek. `[V]` QuestieDB delta. QuestieDB still lists their Classic vendors too (14 for Smoked Sagefish), unconfirmed for Forever. `[V]` list, `[I]` status.

First Aid. A few vendor recipes. QuestieDB data, so assumed unless Wowhead Forever confirms.
- Expert First Aid - Under Wraps (16084), Manual: Heavy Silk Bandage (16112) and Manual: Mageweave Bandage (16113) are sold by Balai Lok'Wein (13476, Horde, Dustwallow Marsh 36.49, 30.36) and Deneb Walker (Alliance). This is Classic data. `[V]` that QuestieDB says so, `[I]` that it's true in Forever. A 300 First Aider almost certainly owns these already. `[I]`
- Formula: Powerful Anti-Venom (19442) comes from the Argent Dawn quartermasters (10856, 10857, 11536). Classic data. `[V]`/`[I]` as above.
- Manual: Dense Runecloth Bandage (232434) is sold by Apothecary Quinard (17070, Horde) and Chief Expeditionary Requisitioner Enkles (17068, Alliance) in Silithus. This comes from the Wowhead-derived delta. `[V]` QuestieDB.
- Manual: Major Healing Potion (255729) is sold by Pexmit (266901), a rare NPC in Mount Hyjal with several spawn points, friendly to both factions. It is also a quest reward. `[V]` QuestieDB delta.
- Most new Forever manuals (potions, poultices, tourniquets) have drop sources or no known source in QuestieDB. `[V]`

Fishing. No recipes.
- Expert Fishing - The Bass and You is a vendor book, Old Man Heming in Booty Bay. Artisan Fishing comes from the quest "Nat Pagle, Angler Extreme". `[V]` https://warcraft.wiki.gg/wiki/Forever_fishing_techniques. At 300 the player has both. `[I]` The Fish Bowl camping item comes from the trainer. Fishing Rack and Fishing Hut drop. `[V]` same page.

Skinning. Nothing to buy. There's no Skinning recipe subclass. `[V]` see above.

### 3.4 Joining "recipes I know" to "recipe items vendors sell"

- In-game side. `C_TradeSkillUI` gives recipe IDs, and `GetRecipeInfo` takes them as `recipeSpellID`. `[V]` 2.1. That makes the recipe's spell ID the key. `[I]`
- Client-data side, item → spell. `ItemXItemEffect(ItemID)` → `ItemEffect.ID`. The effect with `TriggerType = 6` has the craft spell in `SpellID`. The `TriggerType = 0` effect is a generic "Learning" spell (402265). `[V]` wago.tools, build 71139:
  - Item 252766 → effects 215904 (`TriggerType` 0, spell 402265 "Learning") and 215905 (`TriggerType` 6, spell 1255141 "Trapper's Leather Belt").
  - Item 19326 → effect 223109 (`TriggerType` 6, spell 23703).
- Spell → profession. `SkillLineAbility.Spell` = 1255141 has `SkillLine` 165 (Leatherworking). 23703 also has 165. In Forever, skill line 165 has `ParentSkillLineID` 0, so there are no retail-style per-expansion child skill lines. `[V]` wago.tools.
- Wowhead Forever's tooltip links the same craft spell IDs (1255141, 23703). Wowhead Classic links 23711 for item 19326, which is the old learning spell. `[V]` 3.2. Don't mix Classic spell IDs into the join.
- Don't join on names. Blizzard renames recipes in hotfixes, e.g. "Recipe: Elixir of Greater Firepower" became "Recipe: Elixir of Holy Power". `[V]` https://worldofwarcraft.blizzard.com/news/24315281. Also model item → spell as many-to-one, in case two items teach the same spell. `[I]`

### 3.5 Catching moved recipes in game: vendor snapshots

Yes, the merchant API lets a character record a vendor's real stock while the vendor window is open.
- `GetMerchantItemInfo` is gone. It was deprecated in 11.0.5 and its fallback was removed in 12.0.0, and the wiki doesn't list it for Forever. `[V]` https://warcraft.wiki.gg/wiki/API_GetMerchantItemInfo. The Forever merchant frame uses `C_MerchantFrame.GetItemInfo(index)` instead. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/MerchantFrame.lua#L290
- Available pieces. `GetMerchantNumItems()`. `C_MerchantFrame.GetItemInfo(i)` returns `name`, `price`, `stackCount`, `numAvailable`, `isPurchasable`, `isUsable`, `hasExtendedCost`, `currencyID` and `spellID`. Also `GetMerchantItemID(i)`, `GetMerchantItemLink(i)`, and `GetMerchantItemCostInfo(i)` / `GetMerchantItemCostItem(i, j)` for currency costs. `UnitName("npc")` names the vendor. `C_Map.GetBestMapForUnit` and `C_Map.GetPlayerMapPosition` give the spot. All of these appear in the Forever UI or docs. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/MerchantFrameDocumentation.lua#L126-L141 and MerchantFrame.lua above. The vendor's NPC ID would come from `UnitGUID("npc")`. `[I]`
- `numAvailable` is -1 for unlimited stock (wiki, on the old function). `[V]` https://warcraft.wiki.gg/wiki/API_GetMerchantItemInfo. Assuming the new struct keeps that meaning is `[I]`.

How reliable a snapshot is.
- Filter. The merchant frame resets its filter every time it opens (`ResetSetMerchantFilter()`). The options are per-spec, "All Specializations" (class), "Bind on Equip" and "All". `[V]` MerchantFrame.lua L45-L62 and L156. A recorder should switch to `LE_LOOT_FILTER_ALL` before reading, or it may miss items. Whether recipes get filtered at all is `[U]`.
- Sold-out limited stock still appears, with `numAvailable == 0`, and the frame greys it out. `[V]` MerchantFrame.lua L373. A snapshot catches limited items even when they're sold out. `[I]`
- Items the character can't buy (`isPurchasable == false`) or can't use are tinted red but still listed. `[V]` MerchantFrame.lua L369. Whether the server hides reputation-gated entries instead of sending them red is `[U]`. If it hides them, a low-reputation snapshot under-reports the vendor.
- Item names can come back `nil` until the item cache loads (`MayReturnNothing`). `[V]` docs flag. The recorder needs to rescan on `MERCHANT_UPDATE`. That event exists `[V]` (MerchantFrameDocumentation.lua). The rescan approach is `[I]`.
- It only covers vendors the player visits. Use it to confirm or correct, not to discover. `[I]` A useful check is "Wowhead/QuestieDB says vendor X sells item Y, but X's snapshot doesn't include it".

### 3.6 Sorting into "buyable now" and "locked"

A design sketch. Every rule here is `[I]`, built from the verified pieces above.

1. Missing recipes are spell IDs from the export with `learned == false`, per profession.
2. Map each spell to items with the 3.4 join. Map items to vendors from Wowhead Forever. Fall back to QuestieDB and mark the row "assumed from Classic".
3. For each vendor offer, check:
   - Skill. `ItemSparse.RequiredSkillRank` (or Wowhead `skill`) against the exported skill. The player is at 300, so this passes.
   - Item reputation. `ItemSparse.MinFactionID` / `MinReputation` against `C_Reputation.GetFactionDataByID(MinFactionID).reaction`, with `MinReputation + 1` as the needed reaction.
   - Vendor reputation. Wowhead's `playerConditions` text, with the vendor's faction (Pawani → 2587).
   - Vendor reachable. Wowhead `react` for Horde. Encoding is `[I]`. Meilosh shows `[-1,1]`.
   - Cost. Merchant's Favor (currency 3402) or gold against the exported balances.
4. Output one of:
   - "buyable now"
   - "locked: needs Honored with Durotar Supply and Logistics (currently Friendly)"
   - "can't afford: 90 Merchant's Favor (have 40)"
   - "no known vendor (drop/quest/unknown)"
   - "vendor data assumed from Classic"

## 4. Data for route planning

Coordinates.
- In game, `C_Map.GetWorldPosFromMapPos(uiMapID, mapPosition)` returns `continentID` and a world position. `C_Map.GetMapWorldSize` and `C_Map.GetMapPosFromWorldPos` exist too. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/MapDocumentation.lua#L506-L521
- Offline, `UiMapAssignment` for the Forever build has `UiMin`, `UiMax`, `Region_0..5` (world min/max corners), `UiMapID`, `MapID` and `AreaID`. Example row: UiMap 1411 (Durotar), MapID 1, AreaID 14, region min (-1716.67, -7250.00), max (1808.33, -1962.50). `[V]` wago.tools CSV. Interpolating zone x/y into that box gives continent coordinates. That's the HereBeDragons method, whose source says its transform data is "extracted from UIMapAssignment.db2". `[V]` comment, `[I]` axis details. Check the axis orientation against one in-game `GetWorldPosFromMapPos` call.
- HereBeDragons supports Forever. It has a `WoWForever` flag (`WOW_PROJECT_ID == WOW_PROJECT_CAMELOT`), Forever continent sizes for maps 0 and 1, and no instance transforms. Its TOC lists interface 16001. License is BSD. `[V]` https://github.com/Nevcairiel/HereBeDragons/blob/master/HereBeDragons-2.0.lua and https://github.com/Nevcairiel/HereBeDragons/blob/master/HereBeDragons.toc. It builds its tables at runtime from `C_Map`, so it only helps in game. `[V]`
- Wowhead NPC pages give `uiMapId` with coordinates. QuestieDB gives area IDs plus Forever area→UiMap tables in `support/Forever/Zones/`. `[V]` https://github.com/Questie/QuestieDB/blob/master/docs/forever-data.md
- Forever changed the map frames of Mulgore, Eastern Plaguelands, Redridge Mountains and Stormwind City. `[V]` same doc. It also added zones, including Mount Hyjal, Riverglades, Shen'dralas and Zephras Isle. `[V]` https://warcraft.wiki.gg/wiki/WoW_Forever. Classic coordinates for those four maps are wrong in Forever. `[I]`

Flight paths.
- Client data for the Forever build has `TaxiNodes` (name, position, `ContinentID`, `ConditionID`, mount creature per faction), `TaxiPath` (`FromTaxiNode`, `ToTaxiNode`, `Cost`) and `TaxiPathNode` (path points). First `TaxiNodes` row: "Northshire Abbey". `[V]` wago.tools CSV headers. Flight time isn't stored. Estimate it from path length. `[I]`
- Per character, `C_TaxiMap.GetTaxiNodesForMap(uiMapID)` returns each node's `faction` (Neutral, Horde, Alliance) and `isUndiscovered` without a flight master. `GetAllTaxiNodes` only works at a flight master. `[V]` https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb/Interface/AddOns/Blizzard_APIDocumentationGenerated/TaxiMapDocumentation.lua. The export addon can record known flight paths for each character. `[I]`

Boats, zeppelins, portals.
- Forever has new transport links. The wiki lists Stormwind ↔ Auberdine and Darkshore ↔ Southshore (new), Gadgetzan ↔ Powderfuse Port in Riverglades (new), Skywatcher Plateau ↔ Mulgore, Zephras Isle links, plus Booty Bay ↔ Ratchet and the Orgrimmar/Undercity/Grom'gol zeppelins. `[V]` https://warcraft.wiki.gg/wiki/WoW_Forever. The page doesn't say boat or zeppelin for most links. `[V]`
- These aren't taxi paths. Model them as hand-entered edges with a wait time. Also account for hearthstone location and cooldown, and for continent changes. `[I]`

## Recommended approach

1. Export with a tiny per-character SavedVariables addon (TOC `## Interface: 16001`, `_Forever.toc` suffix). Each character opens each profession window once. The addon records identity, professions, every recipe's spell ID with `learned`, unlearned source text, reputation for the needed faction IDs via `GetFactionDataByID`, Merchant's Favor and gold, known flight paths, and vendor snapshots when the character opens a merchant. Read the files after logout. Keep the 242-character `/run` from 2.1 as a quick check that the API answers.
2. Build the recipe join from wago.tools `wowf` client data, pinned to one build. That gives item → craft spell → skill line, required skill, and item-level reputation. It's Blizzard's own data and comes as CSV.
3. Use Wowhead Forever for vendors, but only for the player's missing recipes (a few dozen lookups, by hand or at a very low rate). Record vendor ID, cost, stock, `playerConditions`, and the NPC page's coordinates and UiMap. Ask Wowhead before doing anything systematic.
4. Use QuestieDB as a fallback and cross-check for NPC coordinates. Label anything that comes only from QuestieDB's Classic base "assumed from Classic". Before redistributing its data, decide whether its GPLv3-with-caveats licensing works for this project.
5. Let vendor snapshots from 1 confirm or overturn 3 and 4 over time.
6. Recipe Registry (MIT) may already do most of this in game. Spend ten minutes on it before building anything.

## Open questions

Things I could not verify.
- Is `/run` enabled on live Forever, or is `UserScriptsDisabled` on? Test with `/run print(1)`.
- Does `print()` output reach `WoWChatLog.txt`?
- What does `C_TradeSkillUI.GetRecipeSourceText` return on Forever? If it names vendors, the game becomes a source.
- Can addon code call `C_TradeSkillUI.OpenTradeSkill`, or must the player click?
- Do vendors hide reputation-locked items, or show them red?
- Has the SavedVariables restore bug from beta build 69913 been fixed on live?
- What are Wowhead's and wago.tools' terms on reuse?
- How exactly is Wowhead's `react` encoded? Why is Meilosh `[-1,1]` in Forever? Does the Timbermaw vendor really refuse Alliance there?
- Why does Wowhead's price differ from `ItemSparse.BuyPrice` (20,842 vs 22,000 copper for item 19326)? A reputation discount at capture time is my guess. `[I]`
- Which recipes moved between Classic and Forever. Blizzard hasn't published a list, so it has to come from comparing data.

Needed from the player.
- Each character's name, realm, faction, region (US/EU), and professions with skill levels. The export can collect all of this.
- Current Merchant's Favor and gold, and standing with Durotar Supply and Logistics. Same for Thorium Brotherhood, Timbermaw Hold, Zandalar Tribe, Argent Dawn and Cenarion Circle if they want those patterns.
- Hearthstone location and known flight paths. The export can collect these too.
- Whether they're willing to install a small private addon. Recommendation 1 assumes yes.
- Whether they want rep-locked recipes in the route, or only "buyable now".
