-- Sane Recipe Tracker window: a movable frame with source filters and a collapsible
-- ScrollBox tree of professions and their missing recipes.

local addonName, ns = ...

local UI = {}
ns.UI = UI

-- UISpecialFrames looks frames up by global name, so closing with Escape needs one.
local FRAME_NAME = "SaneRecipeTrackerFrame"
local ROW_HEIGHT = 18
local INDENT = 12
local COST_FONT_HEIGHT = 12

local C_GOLD = "|cffffd100"
local C_GREY = "|cff9d9d9d"
local C_RED = "|cffff4040"
local C_ORANGE = "|cffff9900"
local C_GREEN = "|cff40ff40"
local C_WHITE = "|cffffffff"
local C_DROP = "|cff66bbff" -- drop-source labels
local C_QUEST = "|cffffe066" -- quest rewards
local DROP_R, DROP_G, DROP_B = 0.4, 0.73, 1
local MAX_SOURCE_WIDTH = 190 -- recipe rows: cap the right column so names stay readable

local frame, scrollBox, emptyText, filterButtons, raidClassButton

local function Color(color, text)
	return color .. text .. "|r"
end

-------------------------------------------------------------------------------
-- Tooltips
-------------------------------------------------------------------------------

local MAX_NPCS = 10
local MAX_SPAWNS = 3

-- With a mapID, only list spawns on that map.
local function AddNPCLines(npcID, mapID)
	local npc = ns.GetNPC(npcID)
	if not npc then
		return
	end
	local label = ns.GetNPCName(npcID)
	if type(npc.title) == "string" and npc.title ~= "" then
		label = label .. " <" .. npc.title .. ">"
	end
	-- Instance NPCs' spawns are the entrances, so name the instance instead.
	if type(npc.instance) == "string" and npc.instance ~= "" then
		local where = "inside " .. npc.instance .. (ns.IsRaid(npc.instance) and " (raid)" or "")
		GameTooltip:AddDoubleLine(label, where, 1, 1, 1, 0.8, 0.8, 0.8)
		return
	end
	if npc.raid then
		label = label .. " (raid " .. npc.raid .. ")" -- "boss" or "vendor"
	end
	local shown, total = 0, 0
	for _, spawn in ipairs(npc.spawns) do
		if ns.IsValidSpawn(spawn) and (not mapID or spawn[1] == mapID) then
			total = total + 1
			if shown < MAX_SPAWNS then
				shown = shown + 1
				local where = ("%s (%s)"):format(ns.GetZoneName(spawn[1]), ns.FormatCoords(spawn[2], spawn[3]))
				GameTooltip:AddDoubleLine(shown == 1 and label or " ", where, 1, 1, 1, 0.8, 0.8, 0.8)
			end
		end
	end
	if total > shown then
		GameTooltip:AddDoubleLine(" ", ("+%d more locations"):format(total - shown), 1, 1, 1, 0.6, 0.6, 0.6)
	end
	if npc.event then
		if ns.IsInSeason(npc.event) then
			GameTooltip:AddLine("  Only during " .. npc.event, 0.25, 1, 0.25)
		else
			GameTooltip:AddLine("  Only during " .. npc.event .. " - not here now", 1, 0.25, 0.25)
		end
	end
end

local function AddNPCList(npcIDs, noun, mapID)
	for i, npcID in ipairs(npcIDs) do
		if i > MAX_NPCS then
			GameTooltip:AddLine(("+%d more %s"):format(#npcIDs - MAX_NPCS, noun), 0.6, 0.6, 0.6)
			break
		end
		AddNPCLines(npcID, mapID)
	end
end

local function AddQuestLines(questID, mapID)
	local quest = ns.GetQuest(questID)
	GameTooltip:AddLine(quest.name, 1, 1, 1)
	local requirements = ns.GetQuestRequirements(quest)
	for _, need in ipairs(requirements) do
		if need.met == nil then
			GameTooltip:AddLine("  " .. need.text, 1, 0.6, 0)
		elseif need.met then
			GameTooltip:AddLine("  " .. need.text, 0.25, 1, 0.25)
		else
			GameTooltip:AddLine("  " .. need.text, 1, 0.25, 0.25)
		end
	end
	if quest.parcel then
		GameTooltip:AddLine("  Inside the reward: " .. quest.parcel, 0.8, 0.8, 0.8)
	end
	if quest.item then
		GameTooltip:AddLine("  Turn it in to:", 0.8, 0.8, 0.8)
	end
	AddNPCList(ns.GetQuestGivers(quest), "quest givers", mapID)
end

local function ShowRecipeTooltip(button)
	local data = button.rtData
	local recipe = data and data.kind == "recipe" and ns.GetRecipe(data.itemID)
	if not recipe then
		return
	end
	local prof = data.prof
	local place = data.place -- set on zone-window rows, whose sources are all there
	local mapID = place and place.mapID

	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	-- Shows "Retrieving item information" until the item is cached; UpdateTooltip
	-- (set in OnEnter) rebuilds the tooltip so it fills in once the data arrives.
	GameTooltip:SetItemByID(data.itemID)
	GameTooltip:AddLine(" ")

	local skill = tonumber(recipe.skill) or 0
	local skillOK = skill <= prof.rank
	GameTooltip:AddDoubleLine(
		("Requires %s (%d)"):format(prof.name, skill), ("you have %d"):format(prof.rank),
		skillOK and 1 or 0.62, skillOK and 1 or 0.62, skillOK and 1 or 0.62,
		skillOK and 0.25 or 0.62, skillOK and 1 or 0.62, skillOK and 0.25 or 0.62)

	local rep = ns.GetRecipeRep(recipe)
	if type(rep) == "table" and type(rep.faction) == "number" and type(rep.reaction) == "number" then
		local met, current = ns.CheckRep(rep)
		local need = ("Requires %s with %s"):format(ns.GetStandingLabel(rep.reaction), ns.GetFactionName(rep.faction))
		local have = current and ("you are " .. ns.GetStandingLabel(current)) or "standing unknown"
		if met then
			GameTooltip:AddDoubleLine(need, have, 1, 1, 1, 0.25, 1, 0.25)
		else
			GameTooltip:AddDoubleLine(need, have, 1, 0.25, 0.25, 1, 0.25, 0.25)
		end
	end

	if recipe.classes then
		local names = {}
		for _, class in ipairs(ns.CLASSES) do
			if ns.MaskHasClass(recipe.classes, class[1]) then
				names[#names + 1] = class[2]
			end
		end
		GameTooltip:AddDoubleLine("Raid recipe for", table.concat(names, ", "), 1, 1, 1, 0.8, 0.8, 0.8)
	end

	if #data.vendors > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Sold by", ns.FormatCost(recipe.cost), 1, 0.82, 0, 1, 1, 1)
		AddNPCList(data.vendors, "vendors", mapID)
	end

	if #data.quests > 0 or #data.doneQuests > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Quest reward", 1, 0.88, 0.4)
		for _, questID in ipairs(data.quests) do
			AddQuestLines(questID, mapID)
		end
		for _, questID in ipairs(data.doneQuests) do
			GameTooltip:AddDoubleLine(ns.GetQuest(questID).name, "no longer available", 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
		end
	end

	local hasDrops = #data.droppers > 0 or #data.zoneDrops > 0 or data.worldDrop
	if hasDrops then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Dropped by", DROP_R, DROP_G, DROP_B)
		AddNPCList(data.droppers, "monsters", mapID)
		local seenZoneLines = {}
		for _, point in ipairs(data.zoneDrops) do
			local instance = type(point[4]) == "string" and point[4] ~= "" and point[4]
			local line = instance and ("Dungeon drop in " .. instance) or ("Zone drop in " .. ns.GetZoneName(point[1]))
			if not seenZoneLines[line] then -- a dungeon with two entrances is listed once
				seenZoneLines[line] = true
				GameTooltip:AddLine(line, 1, 1, 1)
			end
		end
		if data.worldDrop then
			GameTooltip:AddLine("World drop (no specific location)", 1, 1, 1)
		end
	end

	if recipe.confirmed == false then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Some source data assumed from Classic, not confirmed for Forever.", 1, 0.6, 0, true)
	end

	GameTooltip:AddLine(" ")
	if place and not mapID then
		GameTooltip:AddLine("There are no map positions inside dungeons, so this can't be pinned.", 0.5, 0.8, 1, true)
	elseif place then
		GameTooltip:AddLine("Click: mark it on the map. Shift-click: next source in this zone.", 0.5, 0.8, 1, true)
	elseif #data.vendors > 0 or #data.quests > 0 or #data.droppers > 0 or #data.zoneDrops > 0 then
		GameTooltip:AddLine("Click: pin the nearest source. Shift-click: next one.", 0.5, 0.8, 1, true)
	elseif data.worldDrop then
		GameTooltip:AddLine("World drop: there is no spot to pin.", 0.5, 0.8, 1, true)
	else
		GameTooltip:AddLine("You've already done this quest, and no other source is known.", 0.5, 0.8, 1, true)
	end
	GameTooltip:Show()
end

local function ShowHeaderTooltip(button)
	local data = button.rtData
	if not (data and data.kind == "header") then
		return
	end
	local prof = data.prof
	GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
	GameTooltip:SetText(prof.name, 1, 0.82, 0)
	GameTooltip:AddLine(("Skill %d / %d"):format(prof.rank, prof.maxRank), 1, 1, 1)
	if data.place then
		GameTooltip:AddLine(("%d missing recipes in %s"):format(data.count, data.place.name), 1, 1, 1)
		if data.hidden > 0 then
			GameTooltip:AddLine(("%d more hidden by the filters"):format(data.hidden), 0.6, 0.6, 0.6)
		end
	elseif data.total == 0 then
		GameTooltip:AddLine("No recipes with a known source for this profession.", 0.6, 0.6, 0.6, true)
	else
		GameTooltip:AddLine(("%d of %d recipes missing"):format(data.count, data.available), 1, 1, 1)
		if data.hidden > 0 then
			GameTooltip:AddLine(("%d more missing recipes hidden by the filters"):format(data.hidden), 0.6, 0.6, 0.6)
		end
	end
	if data.scanned then
		GameTooltip:AddLine("Last scanned " .. date("%Y-%m-%d %H:%M", data.scanned), 0.6, 0.6, 0.6)
	else
		GameTooltip:AddLine("Not scanned yet. Open this profession's window once so learned recipes are recorded.",
			1, 0.6, 0, true)
	end
	if data.count > 0 then
		GameTooltip:AddLine("Click to collapse or expand.", 0.5, 0.8, 1)
	end
	GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

local function UpdateToggleIcon(button, collapsed)
	if collapsed then
		button.Toggle:SetTexture("Interface\\Buttons\\UI-PlusButton-Up")
	else
		button.Toggle:SetTexture("Interface\\Buttons\\UI-MinusButton-Up")
	end
end

local function Row_OnClick(button)
	local data = button.rtData
	if not data then
		return
	end
	if data.kind == "header" then
		local node = button.rtNode
		if data.count > 0 and node then
			local collapsed = node:ToggleCollapsed()
			data.collapsedStore[data.skillLine] = collapsed and true or nil
			-- The ScrollBox may have re-initialised this button for another row.
			if button.rtNode == node then
				UpdateToggleIcon(button, collapsed)
			end
		end
	elseif ns.Pins then
		ns.Pins.PinRecipe(data.itemID, IsShiftKeyDown(), data.place)
	end
end

local function Row_OnEnter(button)
	local data = button.rtData
	if not data then
		return
	end
	if data.kind == "header" then
		button.UpdateTooltip = nil
		ShowHeaderTooltip(button)
	else
		-- GameTooltip's OnUpdate calls owner:UpdateTooltip() while it is shown.
		button.UpdateTooltip = ShowRecipeTooltip
		ShowRecipeTooltip(button)
	end
end

local function Row_OnLeave(button)
	button.UpdateTooltip = nil
	GameTooltip:Hide()
end

local function SetupRowWidgets(button)
	if button.rtReady then
		return
	end
	button.rtReady = true
	button:SetHeight(ROW_HEIGHT)
	button:RegisterForClicks("LeftButtonUp")

	button.Bg = button:CreateTexture(nil, "BACKGROUND")
	button.Bg:SetAllPoints()
	button.Bg:SetColorTexture(1, 1, 1, 0.06)

	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetColorTexture(1, 1, 1, 0.08)

	button.Toggle = button:CreateTexture(nil, "ARTWORK")
	button.Toggle:SetSize(14, 14)
	button.Toggle:SetPoint("LEFT", 2, 0)

	button.Right = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	button.Right:SetPoint("RIGHT", -4, 0)
	button.Right:SetJustifyH("RIGHT")
	button.Right:SetWordWrap(false)

	button.Left = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightLeft")
	button.Left:SetPoint("RIGHT", button.Right, "LEFT", -6, 0)
	button.Left:SetJustifyH("LEFT")
	button.Left:SetWordWrap(false)

	button:SetScript("OnClick", Row_OnClick)
	button:SetScript("OnEnter", Row_OnEnter)
	button:SetScript("OnLeave", Row_OnLeave)
end

local function InitHeader(button, data, node)
	local prof = data.prof
	button.Bg:Show()
	button.Left:SetFontObject(GameFontNormalLeft)
	button.Left:SetPoint("LEFT", 20, 0)

	local left = ("%s (%d)"):format(prof.name, prof.rank)
	if data.total > 0 then
		left = left .. Color(C_WHITE, (" - %d missing"):format(data.count))
	end
	button.Left:SetText(left)

	local right = ""
	if data.total == 0 then
		right = Color(C_GREY, "(no recipe sources)")
	elseif not data.scanned then
		right = Color(C_ORANGE, "open the profession window once to scan")
	elseif data.count == 0 and data.hidden > 0 then
		right = Color(C_GREY, ("%d hidden by filters"):format(data.hidden))
	elseif data.count == 0 then
		right = Color(C_GREEN, "all learned")
	end
	button.Right:SetWidth(0)
	button.Right:SetText(right)

	if data.count > 0 then
		button.Toggle:Show()
		UpdateToggleIcon(button, node:IsCollapsed())
	else
		button.Toggle:Hide()
	end
end

-- Right column: the price if a vendor sells it, else the quest, else what kind of drop it is.
local function GetSourceLabel(data)
	if data.offSeason then
		return Color(C_GREY, "Not now: " .. data.offSeason)
	elseif #data.vendors > 0 then
		return ns.FormatCost(data.recipe.cost, COST_FONT_HEIGHT)
	elseif data.topQuest then
		return Color(C_QUEST, "Quest: " .. ns.GetQuest(data.topQuest).name)
	elseif #data.droppers == 1 then
		return Color(C_DROP, "Drop: " .. ns.GetNPCName(data.droppers[1]))
	elseif #data.droppers > 1 then
		return Color(C_DROP, ("Drop (%d mobs)"):format(#data.droppers))
	elseif #data.zoneDrops > 0 then
		local point = data.zoneDrops[1]
		if type(point[4]) == "string" and point[4] ~= "" then
			return Color(C_DROP, "Dungeon drop")
		end
		return Color(C_DROP, "Zone drop")
	elseif data.worldDrop then
		return Color(C_DROP, "World drop")
	elseif #data.doneQuests > 0 then
		return Color(C_GREY, "Quest done")
	end
	return "?"
end

-- "[skill] name", colored by whether the character can use it.
local function GetRecipeText(data)
	local skillText = ("[%d]"):format(data.skill)
	local nameColor = C_WHITE
	if not data.repMet then
		nameColor = C_RED
	elseif data.skillTooHigh or data.questBlocked or data.offSeason then
		nameColor = C_GREY
	end
	local text = Color(data.skillTooHigh and C_GREY or C_GOLD, skillText) .. " " .. Color(nameColor, data.name)
	if data.recipe.confirmed == false then
		text = text .. Color(C_ORANGE, " *")
	end
	return text
end

local function InitRecipe(button, data)
	button.Bg:Hide()
	button.Toggle:Hide()
	button.Left:SetFontObject(GameFontHighlightLeft)
	button.Left:SetPoint("LEFT", 4, 0)
	button.Left:SetText(GetRecipeText(data))

	button.Right:SetWidth(0)
	button.Right:SetText(GetSourceLabel(data))
	if button.Right:GetStringWidth() > MAX_SOURCE_WIDTH then
		button.Right:SetWidth(MAX_SOURCE_WIDTH)
	end
end

local function InitRow(button, node)
	SetupRowWidgets(button)
	local data = node:GetData()
	button.rtData = data
	button.rtNode = node
	if data.kind == "header" then
		InitHeader(button, data, node)
	else
		InitRecipe(button, data)
	end
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

local function SavePosition()
	if not (frame and ns.db) then
		return
	end
	local point, _, relPoint, x, y = frame:GetPoint(1)
	if point then
		ns.db.window = { point = point, relPoint = relPoint, x = x, y = y }
	end
end

local function ApplyPosition()
	frame:ClearAllPoints()
	local saved = ns.db and ns.db.window
	if type(saved) == "table" and type(saved.point) == "string" and type(saved.x) == "number"
		and type(saved.y) == "number" then
		frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x, saved.y)
	else
		frame:SetPoint("CENTER")
	end
end

local FILTERS = {
	{
		key = "camp",
		label = "Trade camp",
		tip = "Show vendors at the Merchant's Favor trade camps. Off hides those vendors; "
			.. "a recipe stays listed if someone else sells or drops it.",
	},
	{
		key = "drops",
		label = "Drops",
		tip = "Show drop sources: monsters, zone drops and world drops. Off hides them; "
			.. "a recipe stays listed if it has another source.",
	},
	{
		key = "quests",
		label = "Quests",
		tip = "Show quest rewards. Off hides them; a recipe stays listed if it has another source.",
	},
	{
		key = "raids",
		label = "Raids",
		newLine = true,
		tip = "Show sources in raids, outdoor raid bosses, and the Tier 1 set vendor in Mount Hyjal. Off hides them; "
			.. "a recipe stays listed if it has another source.",
	},
	{
		key = "repLocked",
		label = "Rep locked",
		tip = "Show recipes that need a reputation you don't have yet. Off hides them until you reach it.",
	},
	{
		key = "offSeason",
		label = "Not available now",
		tip = "Show holiday recipes, like Winter Veil's, while their holiday isn't running. "
			.. "They are always listed during it.",
	},
}

local function Filter_OnClick(button)
	local checked = button:GetChecked() and true or false
	if ns.db then
		ns.db.filters[button.filterKey] = checked
	end
	if PlaySound and SOUNDKIT then
		PlaySound(checked and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
	end
	if ns.Pins and ns.Pins.ResetCycle then
		ns.Pins.ResetCycle()
	end
	ns.RefreshWindows() -- both windows share the filters
end

local function Filter_OnEnter(button)
	GameTooltip:SetOwner(button, "ANCHOR_TOPLEFT")
	GameTooltip:SetText(button.filterLabel, 1, 0.82, 0)
	GameTooltip:AddLine(button.filterTip, 1, 1, 1, true)
	GameTooltip:Show()
end

local function Filter_OnLeave()
	GameTooltip:Hide()
end

-- UICheckButtonArtTemplate rather than UICheckButtonTemplate: the latter names its
-- label "$parentText", which would create a global for an unnamed checkbox.
-- Returns the checkboxes, for UpdateFilterBar. The caption is optional. A filter with
-- newLine starts a second line under the first checkbox.
local function CreateFilterBar(parent, filters, captionText)
	local buttons = {}
	local anchor, anchorPoint, xOffset, yOffset = parent, "TOPLEFT", 10, -39
	if captionText then
		local caption = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		caption:SetPoint("TOPLEFT", 14, -34)
		caption:SetText(captionText)
		anchor, anchorPoint, xOffset, yOffset = caption, "RIGHT", 6, 0
	end
	for _, def in ipairs(filters) do
		if def.newLine and buttons[1] then
			anchor, anchorPoint, xOffset, yOffset = buttons[1], "BOTTOMLEFT", 0, -11
		end
		local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonArtTemplate")
		cb:SetSize(22, 22)
		cb:SetPoint("LEFT", anchor, anchorPoint, xOffset, yOffset)
		cb.filterKey, cb.filterLabel, cb.filterTip = def.key, def.label, def.tip

		local label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		label:SetPoint("LEFT", cb, "RIGHT", 1, 0)
		label:SetText(def.label)
		-- Let clicks on the label toggle the box too.
		cb:SetHitRectInsets(0, -(label:GetStringWidth() + 4), 0, 0)

		cb:SetScript("OnClick", Filter_OnClick)
		cb:SetScript("OnEnter", Filter_OnEnter)
		cb:SetScript("OnLeave", Filter_OnLeave)
		buttons[#buttons + 1] = cb
		anchor, anchorPoint, xOffset, yOffset = label, "RIGHT", 14, 0
	end
	return buttons
end

local function UpdateFilterBar(buttons)
	for _, cb in ipairs(buttons) do
		cb:SetChecked(ns.IsFilterOn(cb.filterKey))
	end
end

-------------------------------------------------------------------------------
-- Raid class picker
-------------------------------------------------------------------------------

local ANY_CLASS = 0 -- menu value; saved as nil

function UI.GetRaidClassName()
	local classID = ns.GetRaidClass()
	for _, class in ipairs(ns.CLASSES) do
		if class[1] == classID then
			return class[2]
		end
	end
	return "any"
end

local function IsRaidClassSelected(classID)
	return (ns.GetRaidClass() or ANY_CLASS) == classID
end

local function SelectRaidClass(classID)
	if not ns.db then
		return
	end
	ns.db.raidClass = classID ~= ANY_CLASS and classID or nil
	ns.Pins.ResetCycle()
	ns.RefreshWindows()
end

local function ShowRaidClassMenu(button)
	GameTooltip:Hide()
	local _, _, playerClassID = UnitClass("player")
	MenuUtil.CreateContextMenu(button, function(_, root)
		root:CreateTitle("Show raid recipes for")
		root:CreateRadio("Any class", IsRaidClassSelected, SelectRaidClass, ANY_CLASS)
		for _, class in ipairs(ns.CLASSES) do
			local text = class[1] == playerClassID and (class[2] .. " (you)") or class[2]
			root:CreateRadio(text, IsRaidClassSelected, SelectRaidClass, class[1])
		end
	end)
end

-- Without the menu API: step to the next class, then back to any.
local function SelectNextRaidClass()
	local nextIndex = 1
	for i, class in ipairs(ns.CLASSES) do
		if class[1] == ns.GetRaidClass() then
			nextIndex = i + 1
		end
	end
	local class = ns.CLASSES[nextIndex]
	SelectRaidClass(class and class[1] or ANY_CLASS)
end

local function CreateRaidClassButton(parent)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(140, 20)
	button:SetScript("OnClick", function(self)
		-- MenuUtil is in the retail UI this client is built on, but wasn't checked in Forever.
		if MenuUtil and MenuUtil.CreateContextMenu then
			ShowRaidClassMenu(self)
		else
			SelectNextRaidClass()
		end
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:SetText("Raid class", 1, 0.82, 0)
		GameTooltip:AddLine("Only show raid recipes whose item suits this class: its own Tier 1 sets, the armor type "
			.. "it wears at level 60, or a weapon it can use. Enchants and recipes with another source always show.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	return button
end

local function UpdateRaidClassButton(button)
	button:SetText("Raid class: " .. UI.GetRaidClassName())
	button:SetEnabled(ns.IsFilterOn("raids"))
end

-- Shared with the zone window (ZoneUI.lua).
UI.CreateRaidClassButton = CreateRaidClassButton
UI.UpdateRaidClassButton = UpdateRaidClassButton
UI.FILTERS = FILTERS
UI.CreateFilterBar = CreateFilterBar
UI.UpdateFilterBar = UpdateFilterBar
UI.SetupRowWidgets = SetupRowWidgets
UI.UpdateToggleIcon = UpdateToggleIcon
UI.GetRecipeText = GetRecipeText

local function CreateWindow()
	if frame then
		return
	end
	frame = CreateFrame("Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
	frame:Hide()
	frame:SetSize(480, 542)
	frame:SetFrameStrata("MEDIUM")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		-- Position is kept in RecipeTrackerCharDB, not the client's layout cache.
		self:SetUserPlaced(false)
		SavePosition()
	end)
	if frame.TitleText then
		frame.TitleText:SetText("Sane Recipe Tracker")
	end
	ApplyPosition()
	table.insert(UISpecialFrames, FRAME_NAME)

	filterButtons = CreateFilterBar(frame, FILTERS, "Show:")

	raidClassButton = CreateRaidClassButton(frame)
	raidClassButton:SetPoint("TOPRIGHT", -12, -51)

	local zoneButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	zoneButton:SetSize(100, 20)
	zoneButton:SetPoint("TOPRIGHT", -12, -28)
	zoneButton:SetText("Zone window")
	zoneButton:SetScript("OnClick", function()
		ns.ZoneUI.Toggle()
	end)

	scrollBox = CreateFrame("Frame", nil, frame, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 10, -74)
	scrollBox:SetPoint("BOTTOMRIGHT", -26, 46)

	local scrollBar = CreateFrame("EventFrame", nil, frame, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)

	local view = CreateScrollBoxListTreeListView(INDENT, 2, 2, 2, 2, 1)
	view:SetElementExtent(ROW_HEIGHT)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

	emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	emptyText:SetPoint("CENTER", scrollBox, "CENTER")
	emptyText:SetWidth(380)
	emptyText:SetTextColor(0.7, 0.7, 0.7)
	emptyText:Hide()

	local legend = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	legend:SetPoint("BOTTOMLEFT", 12, 26)
	legend:SetPoint("BOTTOMRIGHT", -12, 26)
	legend:SetJustifyH("LEFT")
	legend:SetText(Color(C_GREY, "grey") .. ": can't use yet   "
		.. Color(C_RED, "red") .. ": reputation   "
		.. Color(C_DROP, "blue") .. ": drop   "
		.. Color(C_QUEST, "yellow") .. ": quest   "
		.. Color(C_ORANGE, "*") .. ": from Classic")

	local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("BOTTOMLEFT", 12, 12)
	hint:SetPoint("BOTTOMRIGHT", -12, 12)
	hint:SetJustifyH("LEFT")
	hint:SetTextColor(0.6, 0.6, 0.6)
	hint:SetText("Click a recipe to pin its nearest source. Shift-click for the next one.")

	frame:SetScript("OnShow", function()
		UI.Refresh()
	end)
	frame:SetScript("OnHide", function()
		local owner = GameTooltip:GetOwner()
		if owner and owner.rtData then
			GameTooltip:Hide()
		end
	end)
end

function UI.Refresh()
	if not (frame and frame:IsShown()) then
		return
	end
	UpdateFilterBar(filterButtons)
	UpdateRaidClassButton(raidClassButton)
	local dataProvider = CreateTreeDataProvider()
	local message

	if not ns.dataOK then
		message = "No recipe data loaded: Data.lua is missing or failed to load.\nReinstall the SaneRecipeTracker folder."
	else
		local profs = ns.GetPlayerProfessions()
		if #profs == 0 then
			message = "This character has no professions."
		end
		local collapsed = ns.db and ns.db.collapsed or {}
		local scanned = ns.db and ns.db.scanned or {}
		for _, prof in ipairs(profs) do
			local entries, available, total, hidden = ns.GetMissingRecipes(prof)
			local header = dataProvider:Insert({
				kind = "header",
				prof = prof,
				skillLine = prof.skillLine,
				collapsedStore = collapsed,
				count = #entries,
				available = available,
				total = total,
				hidden = hidden,
				scanned = scanned[prof.skillLine],
			})
			for _, entry in ipairs(entries) do
				entry.kind = "recipe"
				entry.prof = prof
				header:Insert(entry)
			end
			if #entries > 0 and collapsed[prof.skillLine] then
				header:SetCollapsed(true, false, true)
			end
		end
	end

	local retain = ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition
	scrollBox:SetDataProvider(dataProvider, retain)
	emptyText:SetText(message or "")
	emptyText:SetShown(message ~= nil)
end

function UI.Toggle()
	CreateWindow()
	frame:SetShown(not frame:IsShown())
end

function UI.ResetPosition()
	if ns.db then
		ns.db.window = nil
	end
	if frame then
		ApplyPosition()
	end
end
