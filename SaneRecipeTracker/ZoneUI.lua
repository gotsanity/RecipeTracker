-- Sane Recipe Tracker zone window: a small window listing the missing recipes with a source
-- where the player is now. It follows the player from zone to zone and can be locked
-- in place. Zone.lua does the lookup; the row behaviour is shared with UI.lua.

local addonName, ns = ...

local ZoneUI = {}
ns.ZoneUI = ZoneUI

local FRAME_NAME = "SaneRecipeTrackerZoneFrame"
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 350, 340
local MIN_WIDTH, MIN_HEIGHT = 340, 200 -- the filter bar needs the width
local MAX_WIDTH, MAX_HEIGHT = 700, 900
local HEADER_HEIGHT = 18
local RECIPE_HEIGHT = 32
local PLACE_CHECK_SECONDS = 1

local LOCKED_TEXTURE = "Interface\\Buttons\\LockButton-Locked-Up"
local UNLOCKED_TEXTURE = "Interface\\Buttons\\LockButton-Unlocked-Up"

local C_WHITE = "|cffffffff"
local C_ORANGE = "|cffff9900"
local C_GREY = "|cff9d9d9d"
local C_QUEST = "|cffffe066"
local C_DROP = "|cff66bbff"

local frame, scrollBox, emptyText, filterButtons, raidClassButton, lockButton, resizeGrip
local currentPlace -- the place the list shows; see Zone.GetCurrentPlace

-- The shared filters, plus one only this window has at the end of the first line.
local FILTERS = {}
for _, def in ipairs(ns.UI.FILTERS) do
	if def.newLine then
		FILTERS[#FILTERS + 1] = {
			key = "usable",
			label = "Usable now",
			tip = "Hide recipes above your skill, ones that need a reputation, level or earlier quest "
				.. "you don't have yet, and holiday recipes out of season.",
		}
	end
	FILTERS[#FILTERS + 1] = def
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

-- The second line: where to get it here, in click order (vendors, quests, drops).
local function GetSourceText(data)
	local place = data.place
	local function NPCText(npcID)
		-- Inside the dungeon there's no need to repeat its name on every row.
		return place.instance and ns.GetNPCName(npcID) or ns.GetNPCLabel(npcID)
	end

	local text
	local count = #data.vendors + #data.quests + #data.droppers
	if data.offSeason then
		text = C_GREY .. "Not now: " .. data.offSeason .. "|r"
	elseif #data.vendors > 0 then
		text = C_WHITE .. "Sold by " .. NPCText(data.vendors[1]) .. "|r, " .. ns.FormatCost(data.recipe.cost, 10)
	elseif data.topQuest then
		local quest = ns.GetQuest(data.topQuest)
		text = C_QUEST .. "Quest: " .. quest.name .. (quest.item and ", turn in to " or " from ")
			.. NPCText(ns.GetQuestGivers(quest)[1]) .. "|r"
	elseif #data.droppers > 0 then
		text = C_DROP .. "Drops from " .. NPCText(data.droppers[1]) .. "|r"
	end

	local seen = {} -- a dungeon with two entrances here counts once
	for _, point in ipairs(data.zoneDrops) do
		local instance = type(point[4]) == "string" and point[4] ~= "" and point[4]
		local key = instance or "zone"
		if not seen[key] then
			seen[key] = true
			count = count + 1
			if not text then
				if instance then
					text = C_DROP .. "Dungeon drop (" .. instance .. ")|r"
				else
					text = C_DROP .. "Zone drop (many monsters)|r"
				end
			end
		end
	end

	if count > 1 then
		text = text .. C_GREY .. (" +%d more|r"):format(count - 1)
	end
	return text or ""
end

local function InitRow(button, node)
	ns.UI.SetupRowWidgets(button)
	if not button.Source then
		button.Source = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		button.Source:SetPoint("BOTTOMLEFT", 14, 3)
		button.Source:SetPoint("BOTTOMRIGHT", -4, 3)
		button.Source:SetJustifyH("LEFT")
		button.Source:SetWordWrap(false)
	end

	local data = node:GetData()
	button.rtData = data
	button.rtNode = node
	button.Left:ClearAllPoints()

	if data.kind == "header" then
		button:SetHeight(HEADER_HEIGHT)
		button.Bg:Show()
		button.Toggle:Show()
		ns.UI.UpdateToggleIcon(button, node:IsCollapsed())
		button.Source:Hide()
		button.Right:SetText(data.scanned and "" or (C_ORANGE .. "not scanned yet|r"))
		button.Left:SetFontObject(GameFontNormalLeft)
		button.Left:SetPoint("LEFT", 20, 0)
		button.Left:SetPoint("RIGHT", button.Right, "LEFT", -6, 0)
		button.Left:SetText(("%s (%d)%s - %d here|r"):format(data.prof.name, data.prof.rank, C_WHITE, data.count))
	else
		button:SetHeight(RECIPE_HEIGHT)
		button.Bg:Hide()
		button.Toggle:Hide()
		button.Right:SetText("")
		button.Left:SetFontObject(GameFontHighlightLeft)
		button.Left:SetPoint("TOPLEFT", 4, -2)
		button.Left:SetPoint("TOPRIGHT", -4, -2)
		button.Left:SetText(ns.UI.GetRecipeText(data))
		button.Source:SetText(GetSourceText(data))
		button.Source:Show()
	end
end

-------------------------------------------------------------------------------
-- Position, size and lock
-------------------------------------------------------------------------------

local function SaveWindow()
	if not ns.db then
		return
	end
	local point, _, relPoint, x, y = frame:GetPoint(1)
	if point then
		ns.db.zone.window = {
			point = point, relPoint = relPoint, x = x, y = y,
			width = frame:GetWidth(), height = frame:GetHeight(),
		}
	end
end

local function ApplyWindow()
	local saved = ns.db and ns.db.zone.window
	frame:ClearAllPoints()
	if type(saved) == "table" and type(saved.point) == "string" and type(saved.x) == "number"
		and type(saved.y) == "number" then
		frame:SetSize(math.max(tonumber(saved.width) or DEFAULT_WIDTH, MIN_WIDTH),
			math.max(tonumber(saved.height) or DEFAULT_HEIGHT, MIN_HEIGHT))
		frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x, saved.y)
	else
		frame:SetSize(DEFAULT_WIDTH, DEFAULT_HEIGHT)
		frame:SetPoint("RIGHT", UIParent, "RIGHT", -60, 0)
	end
end

local function IsLocked()
	return ns.db ~= nil and ns.db.zone.locked == true
end

local function UpdateLock()
	lockButton:SetNormalTexture(IsLocked() and LOCKED_TEXTURE or UNLOCKED_TEXTURE)
	resizeGrip:SetShown(not IsLocked())
end

local function StopMoving()
	frame:StopMovingOrSizing()
	-- Position is kept in RecipeTrackerCharDB, not the client's layout cache.
	frame:SetUserPlaced(false)
	SaveWindow()
end

local function ShowLockTooltip(button)
	GameTooltip:SetOwner(button, "ANCHOR_TOPLEFT")
	if IsLocked() then
		GameTooltip:SetText("Locked in place", 1, 0.82, 0)
		GameTooltip:AddLine("Click to unlock, so you can move and resize the window.", 1, 1, 1, true)
	else
		GameTooltip:SetText("Unlocked", 1, 0.82, 0)
		GameTooltip:AddLine("Click to lock the window in place. Recipes stay clickable.", 1, 1, 1, true)
	end
	GameTooltip:Show()
end

local function CreateLockButton()
	lockButton = CreateFrame("Button", nil, frame)
	lockButton:SetSize(24, 24)
	lockButton:SetPoint("TOPRIGHT", -24, 1)
	lockButton:SetFrameLevel(frame:GetFrameLevel() + 10)
	lockButton:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	lockButton:SetScript("OnClick", function(self)
		if ns.db then
			ns.db.zone.locked = not IsLocked()
		end
		UpdateLock()
		ShowLockTooltip(self)
	end)
	lockButton:SetScript("OnEnter", ShowLockTooltip)
	lockButton:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
end

local function CreateResizeGrip()
	resizeGrip = CreateFrame("Button", nil, frame)
	resizeGrip:SetSize(16, 16)
	resizeGrip:SetPoint("BOTTOMRIGHT", -4, 4)
	resizeGrip:SetFrameLevel(frame:GetFrameLevel() + 10)
	resizeGrip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	resizeGrip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	resizeGrip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	resizeGrip:SetScript("OnMouseDown", function(_, mouseButton)
		if mouseButton == "LeftButton" and not IsLocked() then
			frame:StartSizing("BOTTOMRIGHT")
		end
	end)
	resizeGrip:SetScript("OnMouseUp", StopMoving)
end

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------

-- Polling rather than zone-change events: the best map can change a moment after the
-- event, is nil during loading screens, and changes at dungeon doors. OnUpdate only
-- runs while the window is visible.
local elapsedSinceCheck = 0
local function OnUpdate(_, elapsed)
	elapsedSinceCheck = elapsedSinceCheck + elapsed
	if elapsedSinceCheck < PLACE_CHECK_SECONDS then
		return
	end
	elapsedSinceCheck = 0
	local place = ns.Zone.GetCurrentPlace()
	if place and not (currentPlace and currentPlace.key == place.key) then
		ZoneUI.Refresh()
	end
end

local function SetOpen(open)
	if ns.db then
		ns.db.zone.shown = open
	end
	frame:SetShown(open)
end

local function CreateWindow()
	if frame then
		return
	end
	frame = CreateFrame("Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
	frame:Hide()
	frame:SetFrameStrata("MEDIUM")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:SetResizable(true)
	if frame.SetResizeBounds then
		frame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
	end
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if not IsLocked() then
			self:StartMoving()
		end
	end)
	frame:SetScript("OnDragStop", StopMoving)
	-- Not in UISpecialFrames: Escape must not close this window.
	if frame.CloseButton then
		frame.CloseButton:SetScript("OnClick", function()
			SetOpen(false)
		end)
	end
	ApplyWindow()
	CreateLockButton()
	CreateResizeGrip()
	UpdateLock()

	filterButtons = ns.UI.CreateFilterBar(frame, FILTERS)
	raidClassButton = ns.UI.CreateRaidClassButton(frame)
	raidClassButton:SetPoint("TOPLEFT", 12, -74)

	scrollBox = CreateFrame("Frame", nil, frame, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 10, -98)
	scrollBox:SetPoint("BOTTOMRIGHT", -26, 20)

	local scrollBar = CreateFrame("EventFrame", nil, frame, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)

	local view = CreateScrollBoxListTreeListView(8, 2, 2, 2, 2, 1)
	view:SetElementExtentCalculator(function(_, node)
		return node:GetData().kind == "header" and HEADER_HEIGHT or RECIPE_HEIGHT
	end)
	view:SetElementInitializer("Button", InitRow)
	ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

	emptyText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	emptyText:SetPoint("LEFT", scrollBox, "LEFT", 10, 0)
	emptyText:SetPoint("RIGHT", scrollBox, "RIGHT", -10, 0)
	emptyText:SetTextColor(0.7, 0.7, 0.7)
	emptyText:Hide()

	frame:SetScript("OnShow", ZoneUI.Refresh)
	frame:SetScript("OnUpdate", OnUpdate)
	frame:SetScript("OnHide", function()
		local owner = GameTooltip:GetOwner()
		if owner and owner.rtData then
			GameTooltip:Hide()
		end
	end)
end

-- Adds a header and its rows per profession. Returns rows added and recipes hidden.
local function FillList(dataProvider, profs, place)
	local collapsed = ns.db and ns.db.zone.collapsed or {}
	local scanned = ns.db and ns.db.scanned or {}
	local totalCount, totalHidden = 0, 0
	for _, prof in ipairs(profs) do
		local entries, hidden = ns.Zone.GetMissingRecipes(prof, place)
		totalCount = totalCount + #entries
		totalHidden = totalHidden + hidden
		if #entries > 0 then
			local header = dataProvider:Insert({
				kind = "header",
				prof = prof,
				place = place,
				skillLine = prof.skillLine,
				collapsedStore = collapsed,
				count = #entries,
				hidden = hidden,
				scanned = scanned[prof.skillLine],
			})
			for _, entry in ipairs(entries) do
				entry.kind = "recipe"
				entry.prof = prof
				entry.place = place
				header:Insert(entry)
			end
			if collapsed[prof.skillLine] then
				header:SetCollapsed(true, false, true)
			end
		end
	end
	return totalCount, totalHidden
end

function ZoneUI.Refresh()
	if not (frame and frame:IsShown()) then
		return
	end
	ns.UI.UpdateFilterBar(filterButtons)
	ns.UI.UpdateRaidClassButton(raidClassButton)

	-- Keep showing the last place while the game doesn't know the new one.
	local place = ns.Zone.GetCurrentPlace() or currentPlace
	local samePlace = place and currentPlace and place.key == currentPlace.key
	currentPlace = place
	if frame.TitleText then
		frame.TitleText:SetText(place and place.name or "Sane Recipe Tracker")
	end

	local dataProvider = CreateTreeDataProvider()
	local message
	if not ns.dataOK then
		message = "No recipe data loaded. Reinstall the SaneRecipeTracker folder."
	elseif not place then
		message = "Waiting for the game to report your zone."
	else
		local profs = ns.GetPlayerProfessions()
		local count, hidden = FillList(dataProvider, profs, place)
		if #profs == 0 then
			message = "This character has no professions."
		elseif count == 0 and hidden > 0 then
			message = ("Nothing to show here. The filters hide %d recipes."):format(hidden)
		elseif count == 0 then
			message = "Nothing to find here for your professions."
		end
	end

	-- A new zone starts at the top of its list.
	local retain = samePlace and ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil
	scrollBox:SetDataProvider(dataProvider, retain)
	emptyText:SetText(message or "")
	emptyText:SetShown(message ~= nil)
end

function ZoneUI.Toggle()
	CreateWindow()
	SetOpen(not frame:IsShown())
end

function ZoneUI.ResetPosition()
	if ns.db then
		ns.db.zone.window = nil
	end
	if frame then
		ApplyWindow()
	end
end

-- Reopen the window if it was open at logout.
function ZoneUI.Init()
	if ns.db and ns.db.zone.shown then
		CreateWindow()
		SetOpen(true)
	end
end
