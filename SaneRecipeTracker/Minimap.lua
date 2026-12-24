-- Sane Recipe Tracker minimap button (no libraries) and addon compartment entry.
--
-- Forever's minimap is round (Camelot Blizzard_Minimap/Minimap.lua masks it with
-- "ui-hud-minimap-frame-generic-mask"). Blizzard's UI never defines GetMinimapShape;
-- it's a convention some minimap addons define, so it's honoured only if present.

local addonName, ns = ...

local Minimap_ = {}
ns.Minimap = Minimap_

-- Used by the Forever (Camelot) profession book, so it exists in this client.
local ICON = "Interface\\Icons\\INV_Scroll_04"
local RADIUS_PADDING = 5

local button

local function GetAngle()
	return ns.db and ns.db.minimap.angle or 225
end

local function UpdatePosition()
	-- A button collector (EllesmereUI, MinimapButtonButton) reparents the button
	-- and places it itself; don't pull it back to the minimap edge then.
	if not button or button:GetParent() ~= Minimap then
		return
	end
	local angle = math.rad(GetAngle())
	local x, y = math.cos(angle), math.sin(angle)
	local w = Minimap:GetWidth() / 2 + RADIUS_PADDING
	local h = Minimap:GetHeight() / 2 + RADIUS_PADDING
	local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
	if shape == "SQUARE" then
		-- Push the point out to the square's edge instead of the inscribed circle.
		local diagW = math.sqrt(2 * w * w) - 10
		local diagH = math.sqrt(2 * h * h) - 10
		x = math.max(-w, math.min(x * diagW, w))
		y = math.max(-h, math.min(y * diagH, h))
	else
		x, y = x * w, y * h
	end
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function OnDragUpdate()
	local mx, my = Minimap:GetCenter()
	if not mx then
		return
	end
	local scale = Minimap:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	cx, cy = cx / scale, cy / scale
	if ns.db then
		ns.db.minimap.angle = math.deg(math.atan2(cy - my, cx - mx)) % 360
	end
	UpdatePosition()
end

local function ShowTooltip(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
	GameTooltip:SetText("Sane Recipe Tracker", 1, 1, 1)
	GameTooltip:AddLine("Left-click: open or close the window", 0.8, 0.8, 0.8)
	GameTooltip:AddLine("Right-click: open or close the zone window", 0.8, 0.8, 0.8)
	GameTooltip:AddLine("Drag: move this button", 0.8, 0.8, 0.8)
	GameTooltip:Show()
end

local function CreateButton()
	if button or not Minimap then
		return
	end
	-- Named, because collectors such as EllesmereUI ignore unnamed minimap children.
	button = CreateFrame("Button", "SaneRecipeTrackerMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFixedFrameStrata(true)
	button:SetFrameLevel(8)
	button:SetFixedFrameLevel(true)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	-- Round dark backing and round icon, masked with a mask texture the Forever UI uses.
	local mask = button:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetSize(22, 22)
	mask:SetPoint("CENTER")

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(22, 22)
	background:SetPoint("CENTER")
	background:SetColorTexture(0, 0, 0, 0.7)
	background:AddMaskTexture(mask)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetPoint("CENTER")
	icon:SetTexture(ICON)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	button.icon = icon

	local iconMask = button:CreateMaskTexture()
	iconMask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	iconMask:SetAllPoints(icon)
	icon:AddMaskTexture(iconMask)

	-- The tracking-border ring art sits in the top-left of its texture file.
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(50, 50)
	border:SetPoint("TOPLEFT")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	button:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			ns.ZoneUI.Toggle()
		else
			ns.UI.Toggle()
		end
	end)
	button:SetScript("OnDragStart", function(self)
		if self:GetParent() ~= Minimap then
			return
		end
		self:LockHighlight()
		self.isDragging = true
		GameTooltip:Hide()
		self:SetScript("OnUpdate", OnDragUpdate)
	end)
	button:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
		self:UnlockHighlight()
		self.isDragging = nil
		UpdatePosition()
	end)
	button:SetScript("OnEnter", function(self)
		if not self.isDragging then
			ShowTooltip(self)
		end
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	UpdatePosition()
end

-- AddonCompartmentFrame and its RegisterAddon method are in the Forever UI
-- (Blizzard_Minimap: Mainline/AddonCompartment.lua plus Camelot/AddonCompartment.xml).
-- Runtime registration avoids the global function a TOC AddonCompartmentFunc needs.
local function RegisterCompartment()
	if not (AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon) then
		return
	end
	AddonCompartmentFrame:RegisterAddon({
		text = "Sane Recipe Tracker",
		icon = ICON,
		notCheckable = true,
		func = function()
			if ns.UI then
				ns.UI.Toggle()
			end
		end,
	})
end

function Minimap_.Init()
	if not (ns.db and ns.db.minimap.hide) then
		CreateButton()
	end
	RegisterCompartment()
end

function Minimap_.Toggle()
	if not ns.db then
		return
	end
	ns.db.minimap.hide = not ns.db.minimap.hide
	if ns.db.minimap.hide then
		if button then
			button:Hide()
		end
		ns.Print("minimap button hidden. Type /rtrack minimap to show it again.")
	else
		CreateButton()
		if button then
			button:Show()
			UpdatePosition()
		end
		ns.Print("minimap button shown.")
	end
end
