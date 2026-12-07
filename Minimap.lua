-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Button on the edge of the minimap: click opens the window, right-click the options. It can be
-- dragged around the minimap (the place is saved) and hidden in the options.

local _, G = ...
local L = G.L
local P = G.Prof

local format = string.format
local button

-- Point on the minimap's edge for an angle (degrees); square minimaps put it on the square's edge
local function Place()
	local angle = math.rad(G.opts.minimapAngle or 200)
	local x, y = math.cos(angle), math.sin(angle)
	local half = (Minimap:GetWidth() or 140) / 2 + 5
	local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
	if shape ~= "ROUND" then
		-- out to the side of the square the direction points at
		local scale = 1 / math.max(math.abs(x), math.abs(y))
		x, y = x * scale, y * scale
	end
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", x * half, y * half)
end

local function Dragging(self)
	local mx, my = Minimap:GetCenter()
	local cx, cy = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	cx, cy = cx / scale, cy / scale
	G.opts.minimapAngle = math.floor(math.deg(math.atan2(cy - my, cx - mx)) + 0.5) % 360
	Place()
end

local function UpdateCount()
	if not button then
		return
	end
	local n = P.OrdersForMeCount and P.OrdersForMeCount() or 0
	button.count:SetText(n > 0 and n or "")
	button.countBg:SetShown(n > 0)
end

local function ShowTooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine(G.ACCENT .. "Guild Economy|r")
	local name = G.GuildName and G.GuildName()
	if name then
		GameTooltip:AddLine(name, 1, 1, 1)
	end
	local orders = P.OrdersForMeCount and P.OrdersForMeCount() or 0
	if orders > 0 then
		GameTooltip:AddLine(format(L["%d orders waiting for your answer"], orders), 1, 0.4, 0.4)
	end
	local ready = P.ReadyCooldownCount and P.ReadyCooldownCount() or 0
	if ready > 0 then
		GameTooltip:AddLine(format(L["%d of your cooldowns are ready"], ready), 0.25, 1, 0.25)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Click: open. Right-click: options. Drag: move."], 0, 1, 0, true)
	GameTooltip:Show()
end

local function Build()
	button = CreateFrame("Button", "GuildEconomyMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local back = button:CreateTexture(nil, "BACKGROUND")
	back:SetSize(20, 20)
	back:SetPoint("TOPLEFT", 7, -5)
	back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(18, 18)
	button.icon:SetPoint("TOPLEFT", 7, -6)
	button.icon:SetTexture(G.W.COIN)
	button.icon:SetTexCoord(0, 1, 0, 1)
	local ring = button:CreateTexture(nil, "OVERLAY")
	ring:SetSize(53, 53)
	ring:SetPoint("TOPLEFT")
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	-- red counter: orders waiting for my answer
	button.countBg = button:CreateTexture(nil, "OVERLAY", nil, 2)
	button.countBg:SetSize(14, 14)
	button.countBg:SetPoint("TOPRIGHT", 2, 1)
	button.countBg:SetColorTexture(0.72, 0.19, 0.17, 1)
	button.countBg:Hide()
	button.count = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	button.count:SetDrawLayer("OVERLAY", 3)
	button.count:SetPoint("CENTER", button.countBg, "CENTER", 0, 0)

	-- the icon darkens while pressed. It is never moved or resized: minimap addons (EllesmereUI,
	-- button bags...) restyle the buttons and place the icon themselves. A click that turns into a
	-- drag never gets its mouse-up, so every way out of the press puts it back.
	local function Press(on)
		local c = on and 0.6 or 1
		button.icon:SetVertexColor(c, c, c)
	end
	button:SetScript("OnMouseDown", function() Press(true) end)
	button:SetScript("OnMouseUp", function() Press(false) end)
	button:SetScript("OnHide", function() Press(false) end)

	button:SetScript("OnClick", function(_, which)
		Press(false)
		GameTooltip:Hide()
		if which == "RightButton" then
			G.OpenOptions()
		elseif P.UI and P.UI.Toggle then
			P.UI.Toggle()
		end
	end)
	button:SetScript("OnDragStart", function(self)
		Press(false)
		GameTooltip:Hide()
		self:SetScript("OnUpdate", Dragging)
	end)
	button:SetScript("OnDragStop", function(self)
		Press(false)
		self:SetScript("OnUpdate", nil)
	end)
	button:SetScript("OnEnter", ShowTooltip)
	button:SetScript("OnLeave", function()
		Press(false)
		GameTooltip:Hide()
	end)
end

local function Apply()
	if not G.opts.minimapButton then
		if button then
			button:Hide()
		end
		return
	end
	if not button then
		Build()
	end
	Place()
	UpdateCount()
	button:Show()
end

G.Listen("Loaded", Apply)
G.Listen("OptionChanged", function(key)
	if key == "minimapButton" then
		Apply()
	end
end)
local countSoon = G.Debounce(0.5, UpdateCount)
G.Listen("OrdersChanged", countSoon)
G.Listen("RosterChanged", countSoon)
