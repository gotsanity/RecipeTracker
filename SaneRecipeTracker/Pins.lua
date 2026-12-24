-- Sane Recipe Tracker pins: choose a source spot (vendor, dropping monster or zone-drop
-- point), set the Blizzard user waypoint and super-track it, draw a labelled
-- world-map pin, and optionally add a TomTom waypoint.

local addonName, ns = ...

local Pins = {}
ns.Pins = Pins

local PIN_TEMPLATE = "SaneRecipeTrackerMapPinTemplate" -- Pins.xml
local MAP_TYPE_WORLD = Enum and Enum.UIMapType and Enum.UIMapType.World or 1
local MAP_TYPE_COSMIC = Enum and Enum.UIMapType and Enum.UIMapType.Cosmic or 0

-- { npcID, name, uiMapID, x, y, itemID, area }. With area, the zone map also gets a
-- dot at every other spawn of the same NPC.
Pins.current = nil

local provider
local tomtomUID
local DOT_TEMPLATE = "SaneRecipeTrackerMapDotTemplate" -- Pins.xml
local cycle = { itemID = nil, placeKey = nil, list = nil, index = 0 }

-------------------------------------------------------------------------------
-- World coordinates
-------------------------------------------------------------------------------

local function MapPosToWorld(uiMapID, x, y)
	if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
		return nil
	end
	-- pcall: a bad uiMapID in the data must not break the click handler.
	local ok, continentID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(x, y))
	if ok and continentID and worldPos and worldPos.x and worldPos.y then
		return { cont = continentID, x = worldPos.x, y = worldPos.y }
	end
	return nil
end

-- Spawn positions never change, so cache their world positions.
local worldCache = {}
local function GetCachedWorldPos(uiMapID, x, y)
	local key = uiMapID .. ":" .. x .. ":" .. y
	local cached = worldCache[key]
	if cached == nil then
		cached = MapPosToWorld(uiMapID, x, y) or false
		worldCache[key] = cached
	end
	return cached or nil
end

local function GetPlayerWorldPos()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then
		return nil
	end
	local mapID = C_Map.GetBestMapForUnit("player")
	if not mapID then
		return nil
	end
	local pos = C_Map.GetPlayerMapPosition(mapID, "player") -- nil in instances
	if not (pos and pos.x and pos.y) then
		return nil
	end
	return MapPosToWorld(mapID, pos.x, pos.y)
end

-------------------------------------------------------------------------------
-- Choosing a spawn
-------------------------------------------------------------------------------

-- Source groups, in click order.
local GROUP_VENDOR, GROUP_QUEST, GROUP_DROPPER, GROUP_ZONE = 1, 2, 3, 4
local OUT_OF_SEASON = 10 -- added to the group, so holiday sources come last while it's off

local function CompareCandidates(a, b)
	if a.group ~= b.group then
		return a.group < b.group
	end
	if a.dist and b.dist then
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
	elseif a.dist then
		return true
	elseif b.dist then
		return false
	end
	return a.order < b.order
end

local function AddNPCSpawns(list, npcID, group, suffix, event)
	local npc = ns.GetNPC(npcID)
	if not (npc and type(npc.spawns) == "table") then
		return
	end
	if not (ns.IsInSeason(npc.event) and ns.IsInSeason(event)) then
		group = group + OUT_OF_SEASON
	end
	-- Instance NPCs' spawns are the instance entrances; the label names the instance.
	local label = ns.GetNPCLabel(npcID) .. (suffix or "")
	for _, spawn in ipairs(npc.spawns) do
		if ns.IsValidSpawn(spawn) then
			list[#list + 1] = {
				group = group,
				npcID = npcID,
				name = label,
				uiMapID = spawn[1],
				x = spawn[2],
				y = spawn[3],
				order = #list + 1,
			}
		end
	end
end

-- Every pinnable spot for a recipe, after the window filters: usable vendor spawns,
-- then quest givers, then dropper spawns, then zone-drop points. Within a group, spots on the player's
-- continent come first, nearest first; the rest keep data order.
-- With a place (see Zone.lua), only spots on that zone's map, and one spot per source:
-- the map dots show an NPC's other spawns, so stepping through them all is no use.
local function BuildCandidates(recipe, place)
	local sources = place and ns.Zone.GetSources(recipe, place) or ns.GetSources(recipe)
	local list = {}
	for _, npcID in ipairs(sources.vendors) do
		AddNPCSpawns(list, npcID, GROUP_VENDOR)
	end
	for _, questID in ipairs(sources.quests) do
		local quest = ns.GetQuest(questID)
		for _, npcID in ipairs(ns.GetQuestGivers(quest)) do
			AddNPCSpawns(list, npcID, GROUP_QUEST, " - " .. quest.name, quest.event)
		end
	end
	for _, npcID in ipairs(sources.droppers) do
		AddNPCSpawns(list, npcID, GROUP_DROPPER)
	end
	for _, point in ipairs(sources.zoneDrops) do
		-- Optional 4th element: instance name, for drops spread across several dungeons.
		local instance = type(point[4]) == "string" and point[4] ~= "" and point[4]
		list[#list + 1] = {
			group = GROUP_ZONE,
			name = instance and ("Dungeon drop (" .. instance .. ")") or "Zone drop",
			uiMapID = point[1],
			x = point[2],
			y = point[3],
			order = #list + 1,
		}
	end
	local player = GetPlayerWorldPos()
	if player then
		for _, c in ipairs(list) do
			local w = GetCachedWorldPos(c.uiMapID, c.x, c.y)
			if w and w.cont == player.cont then
				local dx, dy = w.x - player.x, w.y - player.y
				c.dist = dx * dx + dy * dy
			end
		end
	end
	table.sort(list, CompareCandidates)
	if not place then
		return list
	end
	local here, seen = {}, {}
	for _, c in ipairs(list) do
		local source = c.npcID or c.name
		if c.uiMapID == place.mapID and not seen[source] then
			seen[source] = true
			here[#here + 1] = c
		end
	end
	return here
end

-------------------------------------------------------------------------------
-- Blizzard waypoint and TomTom
-------------------------------------------------------------------------------

local function SetBlizzardWaypoint(pin)
	if not (C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.SetUserWaypoint
		and UiMapPoint and UiMapPoint.CreateFromCoordinates) then
		return false
	end
	if not C_Map.CanSetUserWaypointOnMap(pin.uiMapID) then
		return false
	end
	local point = UiMapPoint.CreateFromCoordinates(pin.uiMapID, pin.x, pin.y)
	if C_Map.SetUserWaypoint(point) == false then -- returns wasSet in Forever
		return false
	end
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
	end
	return true
end

-- True if the current Blizzard user waypoint is the one we set for this pin.
local function IsOurWaypoint(pin)
	if not (pin and C_Map and C_Map.HasUserWaypoint and C_Map.GetUserWaypoint) then
		return false
	end
	if not C_Map.HasUserWaypoint() then
		return false
	end
	local wp = C_Map.GetUserWaypoint()
	if type(wp) ~= "table" or wp.uiMapID ~= pin.uiMapID or not wp.position then
		return false
	end
	return math.abs((wp.position.x or -1) - pin.x) < 0.001 and math.abs((wp.position.y or -1) - pin.y) < 0.001
end

-- TomTom isn't installed, so its API is unverified here; every call is guarded.
local function RemoveTomTom()
	if tomtomUID and TomTom and TomTom.RemoveWaypoint then
		pcall(TomTom.RemoveWaypoint, TomTom, tomtomUID)
	end
	tomtomUID = nil
end

local function SetTomTom(pin)
	if not (TomTom and TomTom.AddWaypoint) then
		return
	end
	RemoveTomTom()
	local ok, uid = pcall(TomTom.AddWaypoint, TomTom, pin.uiMapID, pin.x, pin.y, { title = pin.name })
	tomtomUID = ok and uid or nil
end

-------------------------------------------------------------------------------
-- World map data provider
-------------------------------------------------------------------------------

local function IsDrawableMap(mapID)
	local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	if type(info) ~= "table" then
		return false
	end
	return info.mapType ~= MAP_TYPE_WORLD and info.mapType ~= MAP_TYPE_COSMIC
end

-- Where the pin falls on the displayed map, or nil if it isn't on that map.
local function GetPinPositionOnMap(pin, mapID)
	if mapID == pin.uiMapID then
		return pin.x, pin.y
	end
	if not (C_Map.GetMapPosFromWorldPos and IsDrawableMap(mapID)) then
		return nil
	end
	local w = GetCachedWorldPos(pin.uiMapID, pin.x, pin.y)
	local center = GetCachedWorldPos(mapID, 0.5, 0.5)
	if not (w and center and center.cont == w.cont) then
		return nil
	end
	-- GetMapPosFromWorldPos(continentID, worldPos, overrideUiMapID) is in the Forever
	-- docs; that the override returns coordinates relative to that map is inferred.
	local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, w.cont, CreateVector2D(w.x, w.y), mapID)
	if not (ok and pos and pos.x and pos.y) then
		return nil
	end
	if pos.x < 0 or pos.x > 1 or pos.y < 0 or pos.y > 1 then
		return nil
	end
	return pos.x, pos.y
end

local function Provider_RemoveAllData(self)
	local map = self:GetMap()
	if map then
		map:RemoveAllPinsByTemplate(PIN_TEMPLATE)
		map:RemoveAllPinsByTemplate(DOT_TEMPLATE)
	end
end

-- A round blue dot with a dark rim. Map pins are pooled, so this runs once per frame.
local function SetupDot(dot)
	if dot.rtReady then
		return
	end
	dot.rtReady = true
	local function AddCircle(size, level, r, g, b)
		local circle = dot:CreateTexture(nil, "ARTWORK", nil, level)
		circle:SetSize(size, size)
		circle:SetPoint("CENTER")
		circle:SetColorTexture(r, g, b, 1)
		local mask = dot:CreateMaskTexture()
		mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(circle)
		circle:AddMaskTexture(mask)
	end
	AddCircle(10, 0, 0, 0, 0)
	AddCircle(7, 1, 0.4, 0.73, 1)
end

-- Only on the pin's own zone map; on a continent map the dots would be one blob.
local function DrawAreaDots(map, mapID, pin)
	local npc = pin.area and mapID == pin.uiMapID and ns.GetNPC(pin.npcID)
	if not npc then
		return
	end
	for _, spawn in ipairs(npc.spawns or {}) do
		if ns.IsValidSpawn(spawn) and spawn[1] == mapID and not (spawn[2] == pin.x and spawn[3] == pin.y) then
			local dot = map:AcquirePin(DOT_TEMPLATE)
			SetupDot(dot)
			dot:UseFrameLevelType("PIN_FRAME_LEVEL_WAYPOINT_LOCATION")
			dot:SetScalingLimits(1, 1.0, 1.2)
			dot:SetPosition(spawn[2], spawn[3])
			dot:ApplyCurrentScale()
		end
	end
end

local function Provider_RefreshAllData(self)
	self:RemoveAllData()
	local map = self:GetMap()
	local pin = Pins.current
	if not (map and pin) then
		return
	end
	local mapID = map:GetMapID()
	if not mapID then
		return
	end
	local x, y = GetPinPositionOnMap(pin, mapID)
	if not x then
		return
	end

	DrawAreaDots(map, mapID, pin)

	local frame = map:AcquirePin(PIN_TEMPLATE)
	frame:UseFrameLevelType("PIN_FRAME_LEVEL_WAYPOINT_LOCATION")
	frame:SetScalingLimits(1, 1.0, 1.2)
	frame.Label:SetText(pin.name)
	-- Blizzard draws its own waypoint pin wherever GetUserWaypointPositionForMap
	-- answers (WaypointLocationDataProvider.lua); only draw our icon when it doesn't.
	local blizzardShown = IsOurWaypoint(pin) and C_Map.GetUserWaypointPositionForMap
		and C_Map.GetUserWaypointPositionForMap(mapID) ~= nil
	frame.Icon:SetShown(not blizzardShown)
	frame:SetPosition(x, y)
	frame:ApplyCurrentScale()
end

local function Provider_OnShow(self)
	self:RegisterEvent("USER_WAYPOINT_UPDATED")
end

local function Provider_OnHide(self)
	self:UnregisterEvent("USER_WAYPOINT_UPDATED")
end

local function Provider_OnEvent(self)
	self:RefreshAllData()
end

local function AttachProvider()
	if provider or not (WorldMapFrame and WorldMapFrame.AddDataProvider and MapCanvasDataProviderMixin and CreateFromMixins) then
		return provider ~= nil
	end
	provider = CreateFromMixins(MapCanvasDataProviderMixin)
	provider.RemoveAllData = Provider_RemoveAllData
	provider.RefreshAllData = Provider_RefreshAllData
	provider.OnShow = Provider_OnShow
	provider.OnHide = Provider_OnHide
	provider.OnEvent = Provider_OnEvent
	WorldMapFrame:AddDataProvider(provider)
	return true
end

local function RefreshProvider()
	if provider and provider:GetMap() then
		provider:RefreshAllData()
	end
end

-------------------------------------------------------------------------------
-- Public
-------------------------------------------------------------------------------

function Pins.Init()
	if not AttachProvider() then
		-- Blizzard_WorldMap normally loads before addons; wait for it just in case.
		local waiter = CreateFrame("Frame")
		waiter:RegisterEvent("ADDON_LOADED")
		waiter:SetScript("OnEvent", function(self, _, name)
			if name == "Blizzard_WorldMap" and AttachProvider() then
				self:UnregisterEvent("ADDON_LOADED")
				RefreshProvider()
			end
		end)
	end

	-- Restore the label from the last session. The Blizzard waypoint is not re-set.
	local saved = ns.db and ns.db.pin
	if type(saved) == "table" and type(saved.uiMapID) == "number" and type(saved.x) == "number"
		and type(saved.y) == "number" then
		Pins.current = {
			npcID = saved.npcID,
			name = type(saved.name) == "string" and saved.name or ns.GetNPCName(saved.npcID),
			uiMapID = saved.uiMapID,
			x = saved.x,
			y = saved.y,
			itemID = saved.itemID,
			area = saved.area == true,
		}
		RefreshProvider()
	elseif ns.db then
		ns.db.pin = nil
	end
end

local function SetPin(candidate, itemID, area)
	local pin = {
		npcID = candidate.npcID,
		name = candidate.name,
		uiMapID = candidate.uiMapID,
		x = candidate.x,
		y = candidate.y,
		itemID = itemID,
		area = area and candidate.npcID ~= nil,
	}
	Pins.current = pin
	if ns.db then
		ns.db.pin = {
			npcID = pin.npcID, name = pin.name, uiMapID = pin.uiMapID, x = pin.x, y = pin.y, itemID = pin.itemID,
			area = pin.area or nil,
		}
	end

	local waypointSet = SetBlizzardWaypoint(pin)
	SetTomTom(pin)
	RefreshProvider()

	ns.Print(("pinned %s - %s (%s)"):format(pin.name, ns.GetZoneName(pin.uiMapID), ns.FormatCoords(pin.x, pin.y)))
	if not waypointSet then
		ns.Print("the game won't place a waypoint on that map; the world map label still marks the spot.")
	end
end

-- The filters decide which sources exist, so a filter change restarts the cycle.
function Pins.ResetCycle()
	cycle.itemID, cycle.placeKey, cycle.list, cycle.index = nil, nil, nil, 0
end

-- Pin the first spot for a recipe (nearest vendor, else quest giver, else dropper, else a
-- zone-drop point). With advance (shift-click), step to the next spot instead.
-- With a place (the zone window), only use sources there and mark all their spawns.
function Pins.PinRecipe(itemID, advance, place)
	local recipe = ns.GetRecipe(itemID)
	if not recipe then
		return
	end
	if place and not place.mapID then
		ns.Print(("%s is in here, but there are no map positions inside %s."):format(
			ns.GetRecipeName(itemID), place.name))
		return
	end
	local placeKey = place and place.key
	local sameRecipe = cycle.itemID == itemID and cycle.placeKey == placeKey and cycle.list and #cycle.list > 0
	if not (advance and sameRecipe) then
		cycle.itemID = itemID
		cycle.placeKey = placeKey
		cycle.list = BuildCandidates(recipe, place)
		cycle.index = 0
	end
	local count = #cycle.list
	if count == 0 then
		if ns.IsWorldDrop(recipe) then
			ns.Print(ns.GetRecipeName(itemID) .. " is a world drop; no specific location.")
		elseif #ns.GetSources(recipe).doneQuests > 0 then
			ns.Print(ns.GetRecipeName(itemID) .. " was a reward from a quest you've already done; "
				.. "no other source is known.")
		else
			ns.Print("no location known for " .. ns.GetRecipeName(itemID) .. ".")
		end
		return
	end
	cycle.index = cycle.index % count + 1
	SetPin(cycle.list[cycle.index], itemID, place ~= nil)
end

function Pins.Clear(announce)
	local pin = Pins.current
	if pin and IsOurWaypoint(pin) and C_Map.ClearUserWaypoint then
		C_Map.ClearUserWaypoint()
	end
	RemoveTomTom()
	Pins.current = nil
	Pins.ResetCycle()
	if ns.db then
		ns.db.pin = nil
	end
	RefreshProvider()
	if announce then
		ns.Print(pin and "pin cleared." or "nothing is pinned.")
	end
end
