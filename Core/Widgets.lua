-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Shared interface pieces. Flat dark style with a teal accent.

local _, G = ...

local W = {}
G.W = W

local A = G.ACCENT_RGB

-- Palette
W.COLORS = {
	bg = { 0.055, 0.058, 0.066, 0.97 },     -- panel background
	box = { 0.085, 0.09, 0.1, 0.92 },       -- boxes and cards
	header = { 1, 1, 1, 0.035 },            -- box title strip
	border = { 1, 1, 1, 0.09 },
	button = { 1, 1, 1, 0.06 },
	buttonHover = { 1, 1, 1, 0.13 },
}

function W.Text(parent, font, justify)
	local t = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	t:SetJustifyH(justify or "LEFT")
	return t
end

local function Solid(frame, layer, color, sub)
	local t = frame:CreateTexture(nil, layer, nil, sub)
	t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
	return t
end
W.Solid = Solid

-- Background and 1 px border
function W.Skin(frame, bg, border)
	if frame.skinBg then
		return frame
	end
	frame.skinBg = Solid(frame, "BACKGROUND", bg or W.COLORS.bg, -8)
	frame.skinBg:SetAllPoints()
	local c = border or W.COLORS.border
	local edges = {}
	for i = 1, 4 do
		edges[i] = Solid(frame, "BORDER", c, 7)
	end
	edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(1)
	edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(1)
	edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(1)
	edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(1)
	frame.skinEdges = edges
	return frame
end

-- Horizontal gradient (left -> right). Works with the old and the new texture API.
function W.Gradient(tex, r, g, b, a1, a2)
	tex:SetColorTexture(1, 1, 1, 1)
	if CreateColor and tex.SetGradient then
		local ok = pcall(tex.SetGradient, tex, "HORIZONTAL", CreateColor(r, g, b, a1), CreateColor(r, g, b, a2))
		if ok then
			return
		end
	end
	if tex.SetGradientAlpha then
		tex:SetGradientAlpha("HORIZONTAL", r, g, b, a1, r, g, b, a2)
	else
		tex:SetColorTexture(r, g, b, (a1 + a2) / 2)
	end
end

-- Box with a title strip
function W.Box(parent, title)
	local f = CreateFrame("Frame", nil, parent)
	W.Skin(f, W.COLORS.box)
	local strip = Solid(f, "BACKGROUND", W.COLORS.header, -7)
	strip:SetPoint("TOPLEFT", 1, -1)
	strip:SetPoint("TOPRIGHT", -1, -1)
	strip:SetHeight(25)
	f.title = W.Text(f, "GameFontNormal")
	f.title:SetTextColor(A[1], A[2], A[3])
	f.title:SetPoint("TOPLEFT", 10, -7)
	f.title:SetPoint("RIGHT", -10, 0)
	f.title:SetWordWrap(false)
	f.title:SetText(title or "")
	return f
end

-- Small card: label on top, big value below
function W.Card(parent)
	local c = CreateFrame("Frame", nil, parent)
	W.Skin(c, W.COLORS.box)
	local bar = Solid(c, "ARTWORK", { A[1], A[2], A[3], 0.8 })
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("BOTTOMLEFT", 1, 1)
	bar:SetWidth(2)
	c.label = W.Text(c, "GameFontDisableSmall")
	c.label:SetPoint("TOPLEFT", 10, -6)
	c.value = W.Text(c, "GameFontHighlightLarge")
	c.value:SetPoint("BOTTOMLEFT", 10, 6)
	c.value:SetPoint("RIGHT", -6, 0)
	c.value:SetWordWrap(false)
	return c
end

-- Flat button
function W.Button(parent, text, width, height)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width or 100, height or 22)
	W.Skin(b, W.COLORS.button)
	local hover = Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.07 })
	hover:SetAllPoints()
	b:SetNormalFontObject("GameFontHighlightSmall")
	b:SetHighlightFontObject("GameFontHighlightSmall")
	b:SetDisabledFontObject("GameFontDisableSmall")
	b:SetText(text or "")
	b:SetPushedTextOffset(0, -1)
	return b
end

-- Tab with an accent underline when selected
function W.Tab(parent, text, width, height)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width or 100, height or 26)
	b:SetNormalFontObject("GameFontNormal")
	b:SetHighlightFontObject("GameFontHighlight")
	b:SetText(text or "")
	b:GetFontString():SetTextColor(0.7, 0.7, 0.7)
	local hover = Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.05 })
	hover:SetAllPoints()
	b.selBg = Solid(b, "BACKGROUND", { A[1], A[2], A[3], 0.10 })
	b.selBg:SetAllPoints()
	b.line = Solid(b, "ARTWORK", { A[1], A[2], A[3], 1 })
	b.line:SetPoint("BOTTOMLEFT")
	b.line:SetPoint("BOTTOMRIGHT")
	b.line:SetHeight(2)
	b.badge = W.Text(b, "GameFontNormalSmall")
	b.badge:SetPoint("TOPRIGHT", -3, -2)
	function b:SetSelected(on)
		self.selBg:SetShown(on)
		self.line:SetShown(on)
		if on then
			self:GetFontString():SetTextColor(1, 1, 1)
		else
			self:GetFontString():SetTextColor(0.7, 0.7, 0.7)
		end
	end
	-- fit the width to the text
	function b:FitText(min)
		self:SetWidth(math.max(min or 60, self:GetFontString():GetStringWidth() + 24))
	end
	b:SetSelected(false)
	return b
end

-- Square button with an icon. textures: one path or a list of paths (first that loads)
function W.IconButton(parent, textures, size, title, body)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size or 24, size or 24)
	W.Skin(b, W.COLORS.button)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 3, -3)
	b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
	function b:SetIcon(list)
		if type(list) ~= "table" then
			list = { list }
		end
		for _, path in ipairs(list) do
			if self.icon:SetTexture(path) ~= false then
				break
			end
		end
	end
	b:SetIcon(textures)
	local hover = Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.12 })
	hover:SetAllPoints()
	b:SetScript("OnMouseDown", function(self) self.icon:SetPoint("TOPLEFT", 4, -4) end)
	b:SetScript("OnMouseUp", function(self) self.icon:SetPoint("TOPLEFT", 3, -3) end)
	if title then
		W.Tooltip(b, title, body)
	end
	return b
end

function W.Check(parent, label, tooltip)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	c:SetSize(22, 22)
	c.label = W.Text(c, "GameFontHighlightSmall")
	c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
	c.label:SetText(label or "")
	if tooltip then
		c:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(label)
			GameTooltip:AddLine(tooltip, 1, 1, 1, true)
			GameTooltip:Show()
		end)
		c:SetScript("OnLeave", GameTooltip_Hide)
	end
	return c
end

function W.Tooltip(frame, title, body)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(type(title) == "function" and title() or title)
		local text = type(body) == "function" and body() or body
		if text then
			GameTooltip:AddLine(text, 1, 1, 1, true)
		end
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", GameTooltip_Hide)
end

-- Scrolling list: only the visible rows are created. init(row, data)
-- rowHeight: a number, or function(data) -> height
function W.List(parent, rowHeight, init, top)
	local box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
	box:SetPoint("TOPLEFT", 6, top or -30)
	box:SetPoint("BOTTOMRIGHT", -20, 6)
	local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 5, 0)
	bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 5, 0)
	local view = CreateScrollBoxListLinearView()
	if type(rowHeight) == "function" then
		view:SetElementExtentCalculator(function(_, data) return rowHeight(data) end)
	else
		view:SetElementExtent(rowHeight)
	end
	view:SetElementInitializer("Button", init)
	ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
	box.bar = bar
	box.empty = W.Text(parent, "GameFontDisable")
	box.empty:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -6)
	box.empty:SetPoint("RIGHT", box, "RIGHT", -6, 0)
	box.empty:SetSpacing(2)
	function box:Fill(items, emptyText, keepScroll)
		self:SetDataProvider(CreateDataProvider(items),
			keepScroll and ScrollBoxConstants.RetainScrollPosition or ScrollBoxConstants.DiscardScrollPosition)
		self.empty:SetText(#items == 0 and (emptyText or "") or "")
	end
	return box
end

-- Standard row: highlight, selection, icon, text and a right-aligned secondary text
function W.Row(b, iconSize)
	if b.text then
		return
	end
	local hl = b:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.06)
	b.sel = b:CreateTexture(nil, "BACKGROUND")
	b.sel:SetAllPoints()
	W.Gradient(b.sel, A[1], A[2], A[3], 0.28, 0.04)
	b.sel:Hide()
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(iconSize or 16, iconSize or 16)
	b.icon:SetPoint("LEFT", 4, 0)
	b.sub = W.Text(b, "GameFontDisableSmall", "RIGHT")
	b.sub:SetPoint("RIGHT", -4, 0)
	b.text = W.Text(b, "GameFontHighlightSmall")
	b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
	b.text:SetPoint("RIGHT", b.sub, "LEFT", -6, 0)
	b.text:SetWordWrap(false)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnLeave", function()
		GameTooltip:Hide()
		G.skipTooltip = false
	end)
end

-- Group header inside a list
function W.HeaderRow(b)
	W.Row(b, 1)
	b.icon:SetTexture(nil)
	b.text:SetFontObject("GameFontNormalSmall")
end

function W.Menu(owner, build)
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(owner, build)
	end
end

function W.Whisper(name)
	if ChatFrame_SendTell then
		ChatFrame_SendTell(name)
	elseif ChatFrameUtil and ChatFrameUtil.SendTell then
		ChatFrameUtil.SendTell(name)
	end
end

function W.InsertLink(link)
	if not link then
		return
	end
	if ChatEdit_InsertLink then
		ChatEdit_InsertLink(link)
	elseif ChatFrameUtil and ChatFrameUtil.InsertLink then
		ChatFrameUtil.InsertLink(link)
	end
end

-- Icon + text for a tooltip line
function W.IconText(icon, text, size)
	return "|T" .. (icon or 134400) .. ":" .. (size or 14) .. ":" .. (size or 14) .. "|t " .. (text or "")
end

----------------------------------------------------------------------------------------------------
-- Window with a title bar, coin icon and close button
----------------------------------------------------------------------------------------------------

W.COIN = "Interface\\Icons\\INV_Misc_Coin_01"

function W.Window(name, parent, width, height, title)
	local f = CreateFrame("Frame", name, parent or UIParent)
	f:SetSize(width, height)
	W.Skin(f, W.COLORS.bg, { 0, 0, 0, 0.9 })
	f:EnableMouse(true)
	local bar = CreateFrame("Frame", nil, f)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", -1, -1)
	bar:SetHeight(26)
	local barBg = Solid(bar, "BACKGROUND", { 1, 1, 1, 1 })
	barBg:SetAllPoints()
	W.Gradient(barBg, A[1], A[2], A[3], 0.22, 0.03)
	local line = Solid(bar, "ARTWORK", { A[1], A[2], A[3], 0.6 })
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetHeight(1)
	local icon = bar:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetPoint("LEFT", 6, 0)
	icon:SetTexture(W.COIN)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.title = W.Text(bar, "GameFontHighlight")
	f.title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	f.title:SetPoint("RIGHT", -30, 0)
	f.title:SetWordWrap(false)
	f.title:SetText(G.ACCENT .. "Guild Economy|r" .. (title and (G.GREY .. "  ·  |r" .. title) or ""))
	f.close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
	f.close:SetSize(24, 24)
	f.close:SetPoint("RIGHT", 0, 0)
	f.close:SetScript("OnClick", function() f:Hide() end)
	f.bar = bar
	-- drag by the title bar
	bar:EnableMouse(true)
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() if f:IsMovable() then f:StartMoving() end end)
	bar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
	return f
end

function W.SetWindowTitle(f, text)
	f.title:SetText(G.ACCENT .. "Guild Economy|r" .. (text and (G.GREY .. "  ·  |r" .. text) or ""))
end

----------------------------------------------------------------------------------------------------
-- Side panel attached to a game window (auction house, mail, trade)
----------------------------------------------------------------------------------------------------

function W.SidePanel(host, title, width)
	local p = W.Window(nil, host, width or 270, 360, title)
	p:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, -2)
	p:SetFrameStrata(host:GetFrameStrata())
	p:SetFrameLevel(host:GetFrameLevel() + 20)
	p.list = W.List(p, 44, function(b, e) p.initRow(b, e) end, -32)
	p.list:SetPoint("BOTTOMRIGHT", -22, 8)
	p:Hide()
	return p
end

-- Small button inside a row
function W.RowButton(row, key, text, width)
	row.buttons = row.buttons or {}
	local b = row.buttons[key]
	if not b then
		b = W.Button(row, "", width or 64, 18)
		row.buttons[key] = b
	end
	b:SetWidth(width or 64)
	b:SetText(text)
	b:Show()
	return b
end

function W.HideRowButtons(row)
	for _, b in pairs(row.buttons or {}) do
		b:Hide()
		b:ClearAllPoints()
		b:SetScript("OnClick", nil)
	end
end
