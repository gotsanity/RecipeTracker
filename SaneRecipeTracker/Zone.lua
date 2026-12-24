-- Sane Recipe Tracker zone lookup: where the player is (a zone map or a dungeon), and which
-- missing recipes have a source there. ZoneUI.lua draws the result.

local addonName, ns = ...

local Zone = {}
ns.Zone = Zone

local MAP_TYPE_ZONE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3

-- Instance map ID -> the dungeon name Data.lua uses, for dungeons the game may name
-- differently ("Sunken Temple", "Stormwind Stockade"). These are the long-standing
-- Classic IDs and haven't been checked in Forever, so the name is tried first.
local INSTANCE_NAMES = {
	[33] = "Shadowfang Keep",
	[34] = "The Stockade",
	[36] = "The Deadmines",
	[43] = "Wailing Caverns",
	[47] = "Razorfen Kraul",
	[48] = "Blackfathom Deeps",
	[70] = "Uldaman",
	[90] = "Gnomeregan",
	[109] = "The Temple of Atal'Hakkar",
	[129] = "Razorfen Downs",
	[189] = "Scarlet Monastery",
	[209] = "Zul'Farrak",
	[229] = "Blackrock Spire",
	[230] = "Blackrock Depths",
	[249] = "Onyxia's Lair",
	[289] = "Scholomance",
	[309] = "Zul'Gurub",
	[329] = "Stratholme",
	[349] = "Maraudon",
	[389] = "Ragefire Chasm",
	[409] = "Molten Core",
	[429] = "Dire Maul",
	[469] = "Blackwing Lair",
	[509] = "Ruins of Ahn'Qiraj",
	[531] = "Temple of Ahn'Qiraj",
	[533] = "Naxxramas",
}

local dataMaps = {} -- uiMapID -> true, for every map with at least one source
local dataInstances = {} -- normalized name -> name as written in Data.lua

local function Normalize(name)
	return (name:lower():gsub("^the%s+", ""):gsub("[^%w]", ""))
end

local function AddInstance(name)
	if type(name) == "string" and name ~= "" then
		dataInstances[Normalize(name)] = name
	end
end

-- Called once Data.lua has been validated.
function Zone.Init()
	if not ns.dataOK then
		return
	end
	for _, npc in pairs(ns.Data.npcs) do
		AddInstance(npc.instance)
		for _, spawn in ipairs(npc.spawns or {}) do
			dataMaps[spawn[1]] = true
		end
	end
	for _, recipe in pairs(ns.Data.recipes) do
		for _, point in ipairs(recipe.zoneDrop or {}) do
			dataMaps[point[1]] = true
			AddInstance(point[4])
		end
	end
end

-------------------------------------------------------------------------------
-- Where the player is
-------------------------------------------------------------------------------

local function FindInstanceName(gameName, instanceID)
	local key = type(gameName) == "string" and Normalize(gameName) or ""
	if dataInstances[key] then
		return dataInstances[key]
	end
	if INSTANCE_NAMES[instanceID] then
		return INSTANCE_NAMES[instanceID]
	end
	-- Wings and variants: "Lower Blackrock Spire", "Scarlet Monastery - Library".
	for dataKey, name in pairs(dataInstances) do
		if key:find(dataKey, 1, true) then
			return name
		end
	end
	return nil
end

-- A cave or other sub-map counts as its parent zone, unless the data has sources on
-- that map itself (cities, for example).
local function FindZoneMap(mapID)
	local id = mapID
	for _ = 1, 10 do
		if dataMaps[id] then
			return id
		end
		local info = C_Map.GetMapInfo(id)
		if type(info) ~= "table" then
			break
		end
		if info.mapType and info.mapType <= MAP_TYPE_ZONE then
			return id
		end
		if not info.parentMapID or info.parentMapID == 0 then
			break
		end
		id = info.parentMapID
	end
	return mapID
end

-- The player's place, or nil while the game doesn't know (loading screens):
--   { key, name, mapID }     outdoors or in a city
--   { key, name, instance }  in a dungeon or raid; instance is the Data.lua name, or
--                            the game's name when the data has nothing for it
function Zone.GetCurrentPlace()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then
		return nil
	end
	local mapID = C_Map.GetBestMapForUnit("player")
	if IsInInstance and IsInInstance() and GetInstanceInfo then
		local gameName, _, _, _, _, _, _, instanceID = GetInstanceInfo()
		local instance = FindInstanceName(gameName, instanceID)
		if instance or not (mapID and dataMaps[mapID]) then
			instance = instance or gameName
			if type(instance) ~= "string" or instance == "" then
				return nil
			end
			return { key = "instance:" .. instance, name = instance, instance = instance }
		end
	end
	if not mapID then
		return nil
	end
	mapID = FindZoneMap(mapID)
	return { key = "map:" .. mapID, name = ns.GetZoneName(mapID), mapID = mapID }
end

-------------------------------------------------------------------------------
-- Recipes there
-------------------------------------------------------------------------------

local function IsNPCInPlace(npcID, place)
	local npc = ns.GetNPC(npcID)
	if not npc then
		return false
	end
	if place.instance then
		return npc.instance == place.instance
	end
	-- Dungeon NPCs' spawns are the entrances, so they count for the zone outside.
	for _, spawn in ipairs(npc.spawns or {}) do
		if spawn[1] == place.mapID and ns.IsValidSpawn(spawn) then
			return true
		end
	end
	return false
end

local function FilterNPCs(npcIDs, place)
	local out = {}
	for _, npcID in ipairs(npcIDs) do
		if IsNPCInPlace(npcID, place) then
			out[#out + 1] = npcID
		end
	end
	return out
end

local function FilterPoints(points, place)
	local out = {}
	for _, point in ipairs(points) do
		local here
		if place.instance then
			here = point[4] == place.instance
		else
			here = point[1] == place.mapID
		end
		if here then
			out[#out + 1] = point
		end
	end
	return out
end

-- Quests with a giver in the place.
local function FilterQuests(questIDs, place)
	local out = {}
	for _, questID in ipairs(questIDs) do
		if #FilterNPCs(ns.GetQuestGivers(ns.GetQuest(questID)), place) > 0 then
			out[#out + 1] = questID
		end
	end
	return out
end

-- A recipe's sources in one place. Done quests are left out: there's nothing to go to.
-- World drops have no place, so they never count.
function Zone.GetSources(recipe, place, ignoreFilters)
	local all = ns.GetSources(recipe, ignoreFilters)
	local sources = {
		vendors = FilterNPCs(all.vendors, place),
		droppers = FilterNPCs(all.droppers, place),
		zoneDrops = FilterPoints(all.zoneDrops, place),
		worldDrop = false,
		quests = FilterQuests(all.quests, place),
		doneQuests = {},
	}
	sources.any = #sources.vendors > 0 or #sources.droppers > 0 or #sources.zoneDrops > 0 or #sources.quests > 0
	return sources
end

-- Missing recipes for one profession with a source in this place, sorted by skill then
-- name, and how many more the filters hide.
function Zone.GetMissingRecipes(prof, place)
	local entries, hidden = {}, 0
	local usableOnly = ns.IsFilterOn("usable")
	for _, itemID in ipairs(ns.recipesBySkillLine[prof.skillLine] or {}) do
		local recipe = ns.GetRecipe(itemID)
		if Zone.GetSources(recipe, place, true).any and not ns.IsRecipeLearned(recipe) then
			local sources = Zone.GetSources(recipe, place)
			local entry = ns.CreateEntry(itemID, recipe, sources, prof)
			if sources.any and not (usableOnly and (entry.skillTooHigh or entry.questBlocked or entry.offSeason
				or not entry.repMet)) then
				entries[#entries + 1] = entry
			else
				hidden = hidden + 1
			end
		end
	end
	table.sort(entries, ns.CompareEntries)
	return entries, hidden
end
