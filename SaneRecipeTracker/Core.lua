-- Sane Recipe Tracker core: saved variables, events, learned-recipe scanning,
-- data helpers shared by Pins.lua and UI.lua, and slash commands.
--
-- APIs below were checked against the Forever UI source (Gethe/wow-ui-source,
-- branch forever, build 1.60.1.71139) unless a comment says otherwise.

local addonName, ns = ...

local PREFIX = "|cff33ff99Sane Recipe Tracker|r: "

function ns.Print(msg)
	print(PREFIX .. tostring(msg))
end

local function Pack(...)
	return { n = select("#", ...), ... }
end

-------------------------------------------------------------------------------
-- Data (ns.Data comes from the generated Data.lua)
-------------------------------------------------------------------------------

ns.dataOK = false
ns.recipesBySkillLine = {} -- skillLine -> { recipe item ID, ... }

local function ValidateData()
	local D = ns.Data
	if type(D) ~= "table" then
		ns.Print("|cffff4040Data.lua is missing or failed to load, so there is no recipe data. "
			.. "Reinstall the whole SaneRecipeTracker folder; it must contain Data.lua.|r")
		return false
	end
	for _, key in ipairs({ "meta", "professions", "factions", "raids", "npcs", "quests", "recipes" }) do
		if type(D[key]) ~= "table" then
			D[key] = {}
		end
	end
	return true
end

local function BuildIndex()
	local index = {}
	if ns.dataOK then
		for itemID, recipe in pairs(ns.Data.recipes) do
			if type(itemID) == "number" and type(recipe) == "table" and type(recipe.skillLine) == "number" then
				local list = index[recipe.skillLine]
				if not list then
					list = {}
					index[recipe.skillLine] = list
				end
				list[#list + 1] = itemID
			end
		end
	end
	ns.recipesBySkillLine = index
end

function ns.GetRecipe(itemID)
	if not ns.dataOK then
		return nil
	end
	local recipe = ns.Data.recipes[itemID]
	if type(recipe) == "table" then
		return recipe
	end
	return nil
end

function ns.GetNPC(npcID)
	if not ns.dataOK then
		return nil
	end
	local npc = ns.Data.npcs[npcID]
	if type(npc) == "table" then
		return npc
	end
	return nil
end

function ns.GetNPCName(npcID)
	local npc = ns.GetNPC(npcID)
	if npc and type(npc.name) == "string" then
		return npc.name
	end
	return "NPC " .. tostring(npcID)
end

function ns.GetRecipeName(itemID)
	local recipe = ns.GetRecipe(itemID)
	if recipe and type(recipe.name) == "string" then
		return recipe.name
	end
	return "Item " .. tostring(itemID)
end

-------------------------------------------------------------------------------
-- Vendors and faction
-------------------------------------------------------------------------------

function ns.GetPlayerFactionLetter()
	local group = UnitFactionGroup("player")
	if group == "Horde" then
		return "H"
	elseif group == "Alliance" then
		return "A"
	end
	return nil
end

-- A vendor is usable if its faction is unknown, both, or the player's.
function ns.IsVendorUsable(npc)
	if type(npc) ~= "table" then
		return false
	end
	local faction = npc.faction
	if faction == nil or faction == "AH" then
		return true
	end
	local mine = ns.GetPlayerFactionLetter()
	return mine ~= nil and faction == mine
end

function ns.IsValidSpawn(spawn)
	return type(spawn) == "table"
		and type(spawn[1]) == "number"
		and type(spawn[2]) == "number"
		and type(spawn[3]) == "number"
end

local function HasValidSpawn(npc)
	if type(npc.spawns) ~= "table" then
		return false
	end
	for _, spawn in ipairs(npc.spawns) do
		if ns.IsValidSpawn(spawn) then
			return true
		end
	end
	return false
end

-- Window filters, all "show this kind": "camp", "drops", "quests", "raids", "repLocked"
-- and "offSeason" apply to both windows and default to on; "usable" applies to the zone window and defaults to off. A missing db counts as on.
function ns.IsFilterOn(name)
	return not (ns.db and ns.db.filters and ns.db.filters[name] == false)
end

-- "Name (Instance)" for NPCs inside a dungeon or raid, whose spawns are the entrance.
function ns.GetNPCLabel(npcID)
	local name = ns.GetNPCName(npcID)
	local npc = ns.GetNPC(npcID)
	if npc and type(npc.instance) == "string" and npc.instance ~= "" then
		return name .. " (" .. npc.instance .. ")"
	end
	return name
end

-- Usable vendor NPC IDs for a recipe, in data order: the player's faction can use
-- them, they have a mappable spawn, and the trade-camp filter doesn't hide them.
-- `vendors` is optional in v2 (drop-only recipes).
function ns.GetUsableVendors(recipe, ignoreFilters)
	local out = {}
	if type(recipe) ~= "table" or type(recipe.vendors) ~= "table" then
		return out
	end
	local hideCamp = not ignoreFilters and not ns.IsFilterOn("camp")
	for _, npcID in ipairs(recipe.vendors) do
		local npc = ns.GetNPC(npcID)
		if npc and ns.IsVendorUsable(npc) and HasValidSpawn(npc) and not (hideCamp and npc.camp ~= nil) then
			out[#out + 1] = npcID
		end
	end
	return out
end

-- Monsters that drop the recipe and have a mappable spawn. The faction rule is for
-- vendors only: monsters are killable whatever their faction.
function ns.GetDroppers(recipe, ignoreFilters)
	local out = {}
	if type(recipe) ~= "table" or type(recipe.drops) ~= "table" then
		return out
	end
	if not ignoreFilters and not ns.IsFilterOn("drops") then
		return out
	end
	for _, npcID in ipairs(recipe.drops) do
		local npc = ns.GetNPC(npcID)
		if npc and HasValidSpawn(npc) then
			out[#out + 1] = npcID
		end
	end
	return out
end

-- Zone-drop points, { uiMapID, x, y } each.
function ns.GetZoneDrops(recipe, ignoreFilters)
	local out = {}
	if type(recipe) ~= "table" or type(recipe.zoneDrop) ~= "table" then
		return out
	end
	if not ignoreFilters and not ns.IsFilterOn("drops") then
		return out
	end
	for _, point in ipairs(recipe.zoneDrop) do
		if ns.IsValidSpawn(point) then
			out[#out + 1] = point
		end
	end
	return out
end

function ns.IsWorldDrop(recipe, ignoreFilters)
	if type(recipe) ~= "table" or recipe.worldDrop ~= true then
		return false
	end
	return ignoreFilters or ns.IsFilterOn("drops")
end

-- A raid instance by its Data.lua name.
function ns.IsRaid(instance)
	return instance ~= nil and ns.dataOK and ns.Data.raids[instance] == true
end

-- In a raid instance, or an outdoor raid boss or raid vendor.
function ns.IsRaidNPC(npc)
	return npc.raid ~= nil or ns.IsRaid(npc.instance)
end

-- Classes in menu order: { class ID, English name }.
ns.CLASSES = {
	{ 11, "Druid" }, { 3, "Hunter" }, { 8, "Mage" }, { 2, "Paladin" }, { 5, "Priest" },
	{ 4, "Rogue" }, { 7, "Shaman" }, { 9, "Warlock" }, { 1, "Warrior" },
}

-- Class bitmasks in Data.lua use bit (class ID - 1).
function ns.MaskHasClass(mask, classID)
	return math.floor(mask / 2 ^ (classID - 1)) % 2 == 1
end

-- The class ID raid recipes are filtered to, or nil for any class.
function ns.GetRaidClass()
	return ns.db and ns.db.raidClass
end

local function IsForRaidClass(recipe)
	local classID = ns.GetRaidClass()
	return not classID or not recipe.classes or ns.MaskHasClass(recipe.classes, classID)
end

local function Keep(list, test)
	local out = {}
	for _, value in ipairs(list) do
		if test(value) then
			out[#out + 1] = value
		end
	end
	return out
end

-- The raid, reputation and season filters, on top of the ones each source kind has.
local function ApplySourceFilters(sources, recipe)
	if not (ns.IsFilterOn("raids") and IsForRaidClass(recipe)) then
		local function NotRaid(npcID)
			return not ns.IsRaidNPC(ns.GetNPC(npcID))
		end
		sources.vendors = Keep(sources.vendors, NotRaid)
		sources.droppers = Keep(sources.droppers, NotRaid)
		sources.zoneDrops = Keep(sources.zoneDrops, function(point)
			return not ns.IsRaid(point[4])
		end)
	end

	if not ns.IsFilterOn("repLocked") then
		if not ns.CheckRep(recipe.rep) then
			-- The item itself needs the reputation, wherever it comes from.
			sources.vendors, sources.droppers, sources.zoneDrops, sources.quests = {}, {}, {}, {}
			sources.doneQuests, sources.worldDrop = {}, false
		elseif not ns.CheckRep(ns.GetRecipeRep(recipe)) then
			sources.vendors = {} -- sideRep: only the trade-camp vendors need it
		end
		sources.quests = Keep(sources.quests, function(questID)
			return (ns.CheckRep(ns.GetQuest(questID).rep))
		end)
	end

	if not ns.IsFilterOn("offSeason") then
		sources.vendors = Keep(sources.vendors, function(npcID)
			return ns.IsInSeason(ns.GetNPC(npcID).event)
		end)
		sources.quests = Keep(sources.quests, function(questID)
			return ns.IsInSeason(ns.GetQuest(questID).event)
		end)
	end
end

-- Every source of a recipe that the filters let through.
function ns.GetSources(recipe, ignoreFilters)
	local sources = {
		vendors = ns.GetUsableVendors(recipe, ignoreFilters),
		droppers = ns.GetDroppers(recipe, ignoreFilters),
		zoneDrops = ns.GetZoneDrops(recipe, ignoreFilters),
		worldDrop = ns.IsWorldDrop(recipe, ignoreFilters),
	}
	sources.quests, sources.doneQuests = ns.GetQuests(recipe, ignoreFilters)
	if not ignoreFilters then
		ApplySourceFilters(sources, recipe)
	end
	-- A done quest still counts, so the recipe stays listed as missing ("Quest done").
	sources.any = #sources.vendors > 0 or #sources.droppers > 0 or #sources.zoneDrops > 0 or sources.worldDrop
		or #sources.quests > 0 or #sources.doneQuests > 0
	return sources
end

-------------------------------------------------------------------------------
-- Learned detection
-------------------------------------------------------------------------------

local function IsSpellKnownLive(spellID)
	-- Forever has C_SpellBook.IsSpellKnown (SpellBookDocumentation.lua). The global
	-- IsPlayerSpell only exists there as a deprecation wrapper around it
	-- (Blizzard_DeprecatedSpellBook, loaded only when the loadDeprecationFallbacks
	-- CVar is on), so it is the fallback, not the primary call.
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player
		if bank ~= nil then
			return C_SpellBook.IsSpellKnown(spellID, bank) and true or false
		end
		return C_SpellBook.IsSpellKnown(spellID) and true or false
	end
	if IsPlayerSpell then
		return IsPlayerSpell(spellID) and true or false
	end
	return false
end

function ns.IsRecipeLearned(recipe)
	local spellID = type(recipe) == "table" and recipe.spell
	if type(spellID) ~= "number" then
		return false
	end
	if ns.db and ns.db.learned[spellID] then
		return true
	end
	return IsSpellKnownLive(spellID)
end

-------------------------------------------------------------------------------
-- Reputation
-------------------------------------------------------------------------------

local STANDING_FALLBACK = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

function ns.GetStandingLabel(reaction)
	if type(reaction) ~= "number" then
		return "unknown"
	end
	local label = _G["FACTION_STANDING_LABEL" .. reaction]
	if type(label) ~= "string" or label == "" then
		label = STANDING_FALLBACK[reaction] or ("standing " .. reaction)
	end
	return label
end

-- Returns the player's current reaction (1..8) with a faction, or nil if unknown.
function ns.GetFactionReaction(factionID)
	if type(factionID) ~= "number" or not (C_Reputation and C_Reputation.GetFactionDataByID) then
		return nil
	end
	local data = C_Reputation.GetFactionDataByID(factionID)
	if type(data) == "table" and type(data.reaction) == "number" and data.reaction > 0 then
		return data.reaction, data.name
	end
	return nil, type(data) == "table" and data.name or nil
end

function ns.GetFactionName(factionID)
	local name = ns.dataOK and ns.Data.factions[factionID]
	if type(name) == "string" then
		return name
	end
	local _, liveName = ns.GetFactionReaction(factionID)
	if type(liveName) == "string" and liveName ~= "" then
		return liveName
	end
	return "faction " .. tostring(factionID)
end

-- The reputation requirement that applies to this character: the item-level `rep`
-- (same for everyone), else this side's entry in `sideRep` (trade-camp vendor gates,
-- where each camp gates on its own faction). nil if none.
function ns.GetRecipeRep(recipe)
	if type(recipe) ~= "table" then
		return nil
	end
	if type(recipe.rep) == "table" then
		return recipe.rep
	end
	local mine = ns.GetPlayerFactionLetter()
	if mine and type(recipe.sideRep) == "table" and type(recipe.sideRep[mine]) == "table" then
		return recipe.sideRep[mine]
	end
	return nil
end

-- Returns met, currentReaction. A recipe without a valid rep requirement is met.
-- An unknown standing counts as not met.
function ns.CheckRep(rep)
	if type(rep) ~= "table" or type(rep.faction) ~= "number" or type(rep.reaction) ~= "number" then
		return true, nil
	end
	local current = ns.GetFactionReaction(rep.faction)
	if not current then
		return false, nil
	end
	return current >= rep.reaction, current
end

-------------------------------------------------------------------------------
-- Holidays
-------------------------------------------------------------------------------

-- Whether the in-game calendar lists a holiday today. Titles contain the data's name:
-- "Feast of Winter Veil" for "Winter Veil". English clients only, like the rest.
local function IsOnCalendar(event)
	local Cal = C_Calendar
	if not (Cal and Cal.GetMonthInfo and Cal.GetNumDayEvents and Cal.GetDayEvent
		and C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime) then
		return nil
	end
	local today = C_DateAndTime.GetCurrentCalendarTime()
	local shown = Cal.GetMonthInfo() -- month offsets count from the month the calendar shows
	if not (today and shown and shown.month and shown.year) then
		return nil
	end
	local offset = (today.year - shown.year) * 12 + today.month - shown.month
	local key = event:lower():gsub("^the ", "")
	for i = 1, Cal.GetNumDayEvents(offset, today.monthDay) or 0 do
		local info = Cal.GetDayEvent(offset, today.monthDay, i)
		if info and type(info.title) == "string" and info.title:lower():find(key, 1, true) then
			return true
		end
	end
	return false
end

-- true or false, or nil if the game has no calendar to ask.
function ns.IsEventActive(event)
	local onCalendar = IsOnCalendar(event)
	if not onCalendar and event == "Winter Veil" then
		-- Same dates every year, so it doesn't depend on the calendar.
		local now = date("*t")
		return (now.month == 12 and now.day >= 15) or (now.month == 1 and now.day <= 1)
	end
	return onCalendar
end

-- A source without a holiday is always in season. An unknown holiday state counts as out.
function ns.IsInSeason(event)
	return event == nil or ns.IsEventActive(event) == true
end

-- The holiday to wait for if every one of these sources is out of season, else nil.
local function GetOffSeasonEvent(sources)
	if #sources.droppers > 0 or #sources.zoneDrops > 0 or sources.worldDrop then
		return nil
	end
	local waitingFor
	for _, npcID in ipairs(sources.vendors) do
		local event = ns.GetNPC(npcID).event
		if ns.IsInSeason(event) then
			return nil
		end
		waitingFor = event
	end
	for _, questID in ipairs(sources.quests) do
		local event = ns.GetQuest(questID).event
		if ns.IsInSeason(event) then
			return nil
		end
		waitingFor = waitingFor or event
	end
	return waitingFor
end

-------------------------------------------------------------------------------
-- Quest rewards
-------------------------------------------------------------------------------

function ns.GetQuest(questID)
	local quest = ns.dataOK and ns.Data.quests[questID]
	if type(quest) == "table" then
		return quest
	end
	return nil
end

-- Quest givers this character's faction can use. For a quest started by a looted item
-- (quest.item), these are the NPCs who take it.
function ns.GetQuestGivers(quest)
	local out = {}
	for _, npcID in ipairs(quest.givers or {}) do
		local npc = ns.GetNPC(npcID)
		if npc and ns.IsVendorUsable(npc) and HasValidSpawn(npc) then
			out[#out + 1] = npcID
		end
	end
	return out
end

function ns.IsQuestCompleted(questID)
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		return C_QuestLog.IsQuestFlaggedCompleted(questID) and true or false
	end
	return false
end

-- Whether a character of this side and class can ever do the quest.
local function IsQuestForCharacter(quest)
	if quest.side and quest.side ~= ns.GetPlayerFactionLetter() then
		return false
	end
	if quest.classes then
		local _, _, classID = UnitClass("player")
		if type(classID) == "number" and not ns.MaskHasClass(quest.classes, classID) then
			return false
		end
	end
	return #ns.GetQuestGivers(quest) > 0
end

-- Done for good: turned in and not repeatable, or ruled out by a quest it excludes.
local function IsQuestDone(questID, quest)
	if quest.repeatable then
		return false
	end
	if ns.IsQuestCompleted(questID) then
		return true
	end
	for _, otherID in ipairs(quest.excludes or {}) do
		if ns.IsQuestCompleted(otherID) then
			return true
		end
	end
	return false
end

-- The quests that reward a recipe and that this character could do: IDs of the ones
-- still open, then of the ones already done.
function ns.GetQuests(recipe, ignoreFilters)
	local open, done = {}, {}
	if type(recipe) ~= "table" or type(recipe.quests) ~= "table" then
		return open, done
	end
	if not ignoreFilters and not ns.IsFilterOn("quests") then
		return open, done
	end
	for _, questID in ipairs(recipe.quests) do
		local quest = ns.GetQuest(questID)
		if quest and IsQuestForCharacter(quest) then
			local list = IsQuestDone(questID, quest) and done or open
			list[#list + 1] = questID
		end
	end
	return open, done
end

-- What the quest needs: a list of { text, met }, and whether all of it is met.
-- met is nil for things the addon can't check (a looted item, a holiday without a calendar).
function ns.GetQuestRequirements(quest)
	local list, ready = {}, true
	local function Add(text, met)
		list[#list + 1] = { text = text, met = met }
		if met == false then
			ready = false
		end
	end

	if quest.level and quest.level > 1 then
		Add(("Level %d"):format(quest.level), (UnitLevel("player") or 0) >= quest.level)
	end
	if quest.skill then
		local skillLine, needed = quest.skill[1], quest.skill[2]
		local rank = 0
		for _, prof in ipairs(ns.GetPlayerProfessions()) do
			if prof.skillLine == skillLine then
				rank = prof.rank
			end
		end
		if needed > 1 then
			Add(("%s (%d)"):format(ns.Data.professions[skillLine] or "Skill", needed), rank >= needed)
		end
	end
	if quest.spec then
		local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(quest.spec)
		Add("Specialization: " .. (name or ("spell " .. quest.spec)), IsSpellKnownLive(quest.spec))
	end
	if quest.rep then
		Add(("%s with %s"):format(ns.GetStandingLabel(quest.rep.reaction), ns.GetFactionName(quest.rep.faction)),
			(ns.CheckRep(quest.rep)))
	end
	if quest.before then
		-- Any one of them is enough unless beforeAll is set. Only name one in that case.
		local anyDone = false
		for _, before in ipairs(quest.before) do
			local done = ns.IsQuestCompleted(before[1])
			anyDone = anyDone or done
			if quest.beforeAll then
				Add("Quest first: " .. before[2], done)
			end
		end
		if not quest.beforeAll then
			Add("Quest first: " .. quest.before[1][2], anyDone)
		end
	end
	if quest.item then
		Add("Starts from a looted item: " .. quest.item, nil)
	end
	if quest.event then
		Add("Only during " .. quest.event, ns.IsEventActive(quest.event))
	end
	return list, ready
end

-- True if quests are the only source here and none of them can be picked up yet.
local function IsBlockedByQuests(sources)
	if #sources.vendors > 0 or #sources.droppers > 0 or #sources.zoneDrops > 0 or sources.worldDrop then
		return false
	end
	for _, questID in ipairs(sources.quests) do
		local _, ready = ns.GetQuestRequirements(ns.GetQuest(questID))
		if ready then
			return false
		end
	end
	return true
end

-------------------------------------------------------------------------------
-- Professions
-------------------------------------------------------------------------------

-- The character's professions, in GetProfessions() order. The 7th return of
-- GetProfessionInfo is the skill line ID (Camelot Blizzard_ProfessionsFrame.lua).
function ns.GetPlayerProfessions()
	local list = {}
	if not (GetProfessions and GetProfessionInfo) then
		return list
	end
	local seen = {}
	local indices = Pack(GetProfessions())
	for i = 1, indices.n do
		local index = indices[i]
		if index then
			local name, icon, rank, maxRank, _, _, skillLine = GetProfessionInfo(index)
			if type(skillLine) == "number" and not seen[skillLine] then
				seen[skillLine] = true
				local dataName = ns.dataOK and ns.Data.professions[skillLine]
				list[#list + 1] = {
					skillLine = skillLine,
					name = (type(dataName) == "string" and dataName) or name or ("Skill " .. skillLine),
					icon = icon,
					rank = tonumber(rank) or 0,
					maxRank = tonumber(maxRank) or 0,
				}
			end
		end
	end
	return list
end

function ns.CompareEntries(a, b)
	if a.skill ~= b.skill then
		return a.skill < b.skill
	end
	if a.name ~= b.name then
		return a.name < b.name
	end
	return a.itemID < b.itemID
end

-- The quest to name on a row: the first one in season, or nil.
local function GetTopQuest(questIDs)
	for _, questID in ipairs(questIDs) do
		if ns.IsInSeason(ns.GetQuest(questID).event) then
			return questID
		end
	end
	return nil
end

-- One list row: a missing recipe plus the sources to show for it.
function ns.CreateEntry(itemID, recipe, sources, prof)
	local skill = tonumber(recipe.skill) or 0
	-- sideRep is the camp vendors' own gate, so it only matters while one is listed.
	-- An item-level rep always does.
	local rep = recipe.rep or (#sources.vendors > 0 and ns.GetRecipeRep(recipe)) or nil
	local repMet, repCurrent = ns.CheckRep(rep)
	return {
		itemID = itemID,
		recipe = recipe,
		vendors = sources.vendors,
		droppers = sources.droppers,
		zoneDrops = sources.zoneDrops,
		worldDrop = sources.worldDrop,
		quests = sources.quests,
		doneQuests = sources.doneQuests,
		topQuest = GetTopQuest(sources.quests),
		questBlocked = IsBlockedByQuests(sources),
		offSeason = GetOffSeasonEvent(sources),
		skill = skill,
		name = ns.GetRecipeName(itemID),
		skillTooHigh = skill > prof.rank,
		repMet = repMet,
		repCurrent = repCurrent,
	}
end

-- Missing recipes for one profession, sorted by skill then name, after the
-- faction rule and the window filters. Returns:
--   entries    the missing recipes the filters let through
--   available  recipes (learned or not) with at least one source after the filters
--   total      recipes with at least one source this character could use, ignoring filters
--   hidden     missing recipes that only the filters hide
function ns.GetMissingRecipes(prof)
	local entries, available, total, hidden = {}, 0, 0, 0
	local ids = ns.recipesBySkillLine[prof.skillLine]
	if not ids then
		return entries, available, total, hidden
	end
	for _, itemID in ipairs(ids) do
		local recipe = ns.GetRecipe(itemID)
		local sources = ns.GetSources(recipe)
		local anyUnfiltered = sources.any or ns.GetSources(recipe, true).any
		if anyUnfiltered then
			total = total + 1
			if sources.any then
				available = available + 1
			end
			if not ns.IsRecipeLearned(recipe) then
				if sources.any then
					entries[#entries + 1] = ns.CreateEntry(itemID, recipe, sources, prof)
				else
					hidden = hidden + 1
				end
			end
		end
	end
	table.sort(entries, ns.CompareEntries)
	return entries, available, total, hidden
end

-------------------------------------------------------------------------------
-- Formatting helpers
-------------------------------------------------------------------------------

function ns.FormatCoords(x, y)
	return ("%.1f, %.1f"):format((x or 0) * 100, (y or 0) * 100)
end

local zoneNames = {}
function ns.GetZoneName(uiMapID)
	local name = zoneNames[uiMapID]
	if name == nil then
		local info = C_Map and C_Map.GetMapInfo and type(uiMapID) == "number" and C_Map.GetMapInfo(uiMapID)
		name = (type(info) == "table" and type(info.name) == "string" and info.name ~= "") and info.name or false
		zoneNames[uiMapID] = name
	end
	return name or ("map " .. tostring(uiMapID))
end

local function FormatMoney(copper, fontHeight)
	-- Forever has C_CurrencyInfo.GetCoinTextureString (CurrencyInfoDocumentation.lua).
	-- The old global was deprecated in 10.2.6 and isn't tagged for Forever on the wiki.
	if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
		return C_CurrencyInfo.GetCoinTextureString(copper, fontHeight)
	end
	if GetCoinTextureString then
		return GetCoinTextureString(copper, fontHeight)
	end
	if GetMoneyString then
		return GetMoneyString(copper)
	end
	local gold = math.floor(copper / 10000)
	local silver = math.floor((copper % 10000) / 100)
	return ("%dg %ds %dc"):format(gold, silver, copper % 100)
end

local currencyCache = {}
local function GetCurrencyDisplay(currencyID)
	local cached = currencyCache[currencyID]
	if cached then
		return cached.icon, cached.name
	end
	local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(currencyID)
	if type(info) == "table" and info.iconFileID then
		currencyCache[currencyID] = { icon = info.iconFileID, name = info.name }
		return info.iconFileID, info.name
	end
	return nil, (type(info) == "table" and info.name) or ("currency " .. tostring(currencyID))
end

function ns.FormatCost(cost, fontHeight)
	if type(cost) ~= "table" then
		return "?"
	end
	if type(cost.copper) == "number" then
		return FormatMoney(cost.copper, fontHeight)
	end
	if type(cost.currency) == "number" and type(cost.amount) == "number" then
		local icon, name = GetCurrencyDisplay(cost.currency)
		if icon then
			return ("%d |T%s:0|t"):format(cost.amount, tostring(icon))
		end
		return ("%d %s"):format(cost.amount, name or "")
	end
	return "?"
end

-------------------------------------------------------------------------------
-- Refresh and scanning
-------------------------------------------------------------------------------

-- Redraw whichever windows are open.
function ns.RefreshWindows()
	if ns.UI then
		ns.UI.Refresh()
	end
	if ns.ZoneUI then
		ns.ZoneUI.Refresh()
	end
end

local refreshPending = false
function ns.RequestRefresh()
	if refreshPending then
		return
	end
	refreshPending = true
	C_Timer.After(0.1, function()
		refreshPending = false
		ns.RefreshWindows()
	end)
end

-- Mirrors Professions.GetEffectiveSkillLineID() in Blizzard_Professions.lua.
local function GetOpenSkillLineID(T)
	local id
	if T.GetChildProfessionInfo then
		local child = T.GetChildProfessionInfo()
		if type(child) == "table" and child.professionID and child.professionID ~= 0 then
			id = child.parentProfessionID or child.professionID
		end
	end
	if (not id or id == 0) and T.GetBaseProfessionInfo then
		local base = T.GetBaseProfessionInfo()
		if type(base) == "table" then
			id = base.professionID
		end
	end
	if id == 0 then
		return nil
	end
	return id
end

-- Skip other players' linked professions, guild views and NPC crafting.
-- These checks are used by the Forever Professions UI but are not in its generated docs.
local function IsViewingOwnProfession(T)
	for _, fn in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }) do
		if T[fn] and T[fn]() then
			return false
		end
	end
	return true
end

local function GetRecipeIDs(T)
	-- Unverified: C_TradeSkillUI.GetAllRecipeIDs is tagged for Forever only on
	-- warcraft.wiki.gg; the Forever UI source never calls or documents it.
	-- Fallback: GetFilteredRecipeIDs, which the Forever recipe list uses. It honours
	-- the profession window's filters, so a filtered scan can miss learned recipes
	-- (the live IsSpellKnown check still catches those).
	if T.GetAllRecipeIDs then
		local ok, ids = pcall(T.GetAllRecipeIDs)
		if ok and type(ids) == "table" and #ids > 0 then
			return ids
		end
	end
	if T.GetFilteredRecipeIDs then
		local ok, ids = pcall(T.GetFilteredRecipeIDs)
		if ok and type(ids) == "table" and #ids > 0 then
			return ids
		end
	end
	return nil
end

function ns.ScanOpenProfession()
	local T = C_TradeSkillUI
	if not (ns.db and T and T.GetRecipeInfo) then
		return
	end
	if T.IsTradeSkillReady and not T.IsTradeSkillReady() then
		return
	end
	if not IsViewingOwnProfession(T) then
		return
	end
	local skillLine = GetOpenSkillLineID(T)
	if not skillLine then
		return
	end
	local ids = GetRecipeIDs(T)
	if not ids then
		return
	end

	local learned = ns.db.learned
	local changed = false
	for _, id in ipairs(ids) do
		local info = T.GetRecipeInfo(id)
		if type(info) == "table" then
			local spellID = info.recipeID or id
			if info.learned then
				if not learned[spellID] then
					learned[spellID] = true
					changed = true
				end
			elseif info.learned == false and learned[spellID] then
				learned[spellID] = nil
				changed = true
			end
		end
	end

	local firstScan = not ns.db.scanned[skillLine]
	ns.db.scanned[skillLine] = time()
	if changed or firstScan then
		ns.RequestRefresh()
	end
end

local scanPending = false
local function QueueScan()
	if scanPending then
		return
	end
	scanPending = true
	-- TRADE_SKILL_LIST_UPDATE can fire in bursts; scan once per burst.
	C_Timer.After(0.3, function()
		scanPending = false
		ns.ScanOpenProfession()
	end)
end

-------------------------------------------------------------------------------
-- Saved variables and events
-------------------------------------------------------------------------------

-- The variable keeps the name from when the addon was called RecipeTracker, so copying
-- SavedVariables\RecipeTracker.lua to SaneRecipeTracker.lua carries a character's data over.
local function InitDB()
	if type(RecipeTrackerCharDB) ~= "table" then
		RecipeTrackerCharDB = {}
	end
	local db = RecipeTrackerCharDB
	for _, key in ipairs({ "learned", "scanned", "collapsed", "filters", "minimap" }) do
		if type(db[key]) ~= "table" then
			db[key] = {}
		end
	end
	-- Filters shared by both windows, on by default.
	for _, key in ipairs({ "camp", "drops", "quests", "raids", "repLocked", "offSeason" }) do
		if type(db.filters[key]) ~= "boolean" then
			db.filters[key] = true
		end
	end
	if type(db.raidClass) ~= "number" then
		db.raidClass = nil
	end
	-- Zone window only, off by default: hide recipes above your skill or standing.
	if type(db.filters.usable) ~= "boolean" then
		db.filters.usable = false
	end
	-- Zone window: shown, locked, window = { point, relPoint, x, y, width, height }, collapsed.
	if type(db.zone) ~= "table" then
		db.zone = {}
	end
	if type(db.zone.collapsed) ~= "table" then
		db.zone.collapsed = {}
	end
	-- v2: minimap button angle in degrees (225 = lower left) and visibility.
	if type(db.minimap.angle) ~= "number" then
		db.minimap.angle = 225
	end
	db.minimap.hide = db.minimap.hide == true
	db.version = 2
	ns.db = db
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")

eventFrame:SetScript("OnEvent", function(self, event, ...)
	if event == "ADDON_LOADED" then
		if ... == addonName then
			InitDB()
			self:UnregisterEvent("ADDON_LOADED")
		end
	elseif event == "PLAYER_LOGIN" then
		if not ns.db then
			InitDB()
		end
		ns.dataOK = ValidateData()
		BuildIndex()
		if ns.Pins and ns.Pins.Init then
			ns.Pins.Init()
		end
		if ns.Minimap and ns.Minimap.Init then
			ns.Minimap.Init()
		end
		ns.Zone.Init()
		ns.ZoneUI.Init()
		self:RegisterEvent("TRADE_SKILL_SHOW")
		self:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
		self:RegisterEvent("NEW_RECIPE_LEARNED")
		self:RegisterEvent("SKILL_LINES_CHANGED")
		self:RegisterEvent("UPDATE_FACTION")
		self:RegisterEvent("QUEST_TURNED_IN")
		self:RegisterEvent("PLAYER_LEVEL_UP")
		-- Holidays load after OpenCalendar asks for them. Unverified in Forever, hence the pcall.
		if C_Calendar and C_Calendar.OpenCalendar and pcall(self.RegisterEvent, self, "CALENDAR_UPDATE_EVENT_LIST") then
			C_Calendar.OpenCalendar()
		end
	elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
		QueueScan()
	elseif event == "NEW_RECIPE_LEARNED" then
		local recipeID = ...
		if type(recipeID) == "number" and ns.db then
			ns.db.learned[recipeID] = true
		end
		ns.RequestRefresh()
	else
		-- SKILL_LINES_CHANGED, UPDATE_FACTION, QUEST_TURNED_IN, PLAYER_LEVEL_UP,
		-- CALENDAR_UPDATE_EVENT_LIST
		ns.RequestRefresh()
	end
end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------

local function PrintStatus()
	if not ns.dataOK then
		ns.Print("no recipe data loaded (Data.lua missing).")
		return
	end
	local recipes, npcs = 0, 0
	for _ in pairs(ns.Data.recipes) do
		recipes = recipes + 1
	end
	for _ in pairs(ns.Data.npcs) do
		npcs = npcs + 1
	end
	local meta = ns.Data.meta
	ns.Print(("data build %s, generated %s: %d recipes, %d NPCs."):format(
		tostring(meta.build or "?"), tostring(meta.generated or "?"), recipes, npcs))
	local filters = {}
	for _, def in ipairs(ns.UI.FILTERS) do
		filters[#filters + 1] = def.label .. (ns.IsFilterOn(def.key) and " on" or " off")
	end
	ns.Print("filters: " .. table.concat(filters, ", ") .. ", raid class " .. ns.UI.GetRaidClassName() .. ".")
	local seasons = {}
	for _, event in ipairs({ "Winter Veil", "the Lunar Festival" }) do
		local active = ns.IsEventActive(event)
		seasons[#seasons + 1] = event .. (active and " on" or active == false and " off" or " unknown")
	end
	ns.Print("holidays: " .. table.concat(seasons, ", ") .. ".")
	for _, prof in ipairs(ns.GetPlayerProfessions()) do
		local scanned = ns.db and ns.db.scanned[prof.skillLine]
		local entries, available, _, hidden = ns.GetMissingRecipes(prof)
		ns.Print(("%s (%d, skill line %d): %d of %d recipes missing, %d more hidden by filters, %s."):format(
			prof.name, prof.rank, prof.skillLine, #entries, available, hidden,
			scanned and ("scanned " .. date("%Y-%m-%d %H:%M", scanned)) or "not scanned yet"))
	end
end

SLASH_RECIPETRACKER1 = "/rtrack"
SLASH_RECIPETRACKER2 = "/recipetracker"
SlashCmdList["RECIPETRACKER"] = function(msg)
	local cmd = (msg or ""):lower():match("^%s*(.-)%s*$")
	if cmd == "" or cmd == "show" or cmd == "toggle" then
		if ns.UI then
			ns.UI.Toggle()
		end
	elseif cmd == "zone" then
		if ns.ZoneUI then
			ns.ZoneUI.Toggle()
		end
	elseif cmd == "clear" then
		if ns.Pins then
			ns.Pins.Clear(true)
		end
	elseif cmd == "reset" then
		if ns.UI then
			ns.UI.ResetPosition()
		end
		if ns.ZoneUI then
			ns.ZoneUI.ResetPosition()
		end
		ns.Print("window positions reset.")
	elseif cmd == "status" then
		PrintStatus()
	elseif cmd == "minimap" then
		if ns.Minimap then
			ns.Minimap.Toggle()
		end
	else
		ns.Print("commands: /rtrack (toggle window), /rtrack zone (toggle the zone window), "
			.. "/rtrack clear (remove the pin), /rtrack reset (reset both windows' positions), "
			.. "/rtrack minimap (show or hide the minimap button), "
			.. "/rtrack status (data and scan state).")
	end
end
