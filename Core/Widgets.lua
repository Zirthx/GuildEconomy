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

-- Search field in the addon's style: dark box, thin border (teal while typing), line magnifier on
-- the left and a small cross to clear it. Same use as SearchBoxTemplate: .Instructions is the grey
-- placeholder, and OnTextChanged can be hooked.
local NAV = "Interface\\AddOns\\GuildEconomy\\Media\\Nav\\"

function W.SearchBox(parent)
	local D = { 0.62, 0.64, 0.68 }
	local e = CreateFrame("EditBox", nil, parent)
	e:SetHeight(24)
	e:SetAutoFocus(false)
	e:SetFontObject("GameFontHighlight")
	e:SetTextInsets(26, 22, 0, 0)
	W.Skin(e, { 0.035, 0.038, 0.045, 0.95 }, W.COLORS.border)
	e.glass = e:CreateTexture(nil, "ARTWORK")
	e.glass:SetSize(13, 13)
	e.glass:SetPoint("LEFT", 8, 0)
	e.glass:SetTexture(NAV .. "search")
	e.glass:SetVertexColor(D[1], D[2], D[3])
	e.Instructions = W.Text(e, "GameFontDisable")
	e.Instructions:SetPoint("LEFT", 26, 0)
	e.Instructions:SetPoint("RIGHT", -22, 0)
	e.Instructions:SetWordWrap(false)
	e.clear = CreateFrame("Button", nil, e)
	e.clear:SetSize(18, 18)
	e.clear:SetPoint("RIGHT", -3, 0)
	e.clear.icon = e.clear:CreateTexture(nil, "ARTWORK")
	e.clear.icon:SetSize(10, 10)
	e.clear.icon:SetPoint("CENTER")
	e.clear.icon:SetTexture(NAV .. "close")
	e.clear.icon:SetVertexColor(D[1], D[2], D[3])
	e.clear:SetScript("OnEnter", function(self) self.icon:SetVertexColor(1, 1, 1) end)
	e.clear:SetScript("OnLeave", function(self) self.icon:SetVertexColor(D[1], D[2], D[3]) end)
	e.clear:SetScript("OnClick", function()
		e:SetText("")
		e:ClearFocus()
	end)
	e.clear:Hide()

	local function Paint(self)
		local focus = self:HasFocus()
		local c = focus and { A[1], A[2], A[3], 0.8 } or W.COLORS.border
		for _, edge in ipairs(self.skinEdges) do
			edge:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
		end
		local g = (focus or self:GetText() ~= "") and A or D
		self.glass:SetVertexColor(g[1], g[2], g[3])
	end
	e:SetScript("OnEditFocusGained", Paint)
	e:SetScript("OnEditFocusLost", Paint)
	e:SetScript("OnEscapePressed", function(self)
		self:SetText("")
		self:ClearFocus()
	end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	e:SetScript("OnTextChanged", function(self)
		local empty = self:GetText() == ""
		self.Instructions:SetShown(empty)
		self.clear:SetShown(not empty)
		Paint(self)
	end)
	return e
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

-- Flat button with only a white line icon (Media\Nav): grey, lighter on hover. No box around it.
function W.GlyphButton(parent, texture, size, title, body)
	local D = W.COLORS.dim
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size + 8, size + 8)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(size, size)
	b.icon:SetPoint("CENTER")
	b.icon:SetTexture(texture)
	b.icon:SetVertexColor(D[1], D[2], D[3])
	local hover = Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.06 })
	hover:SetAllPoints()
	if title then
		W.Tooltip(b, title, body)
	end
	b:HookScript("OnEnter", function(self) self.icon:SetVertexColor(A[1], A[2], A[3]) end)
	b:HookScript("OnLeave", function(self) self.icon:SetVertexColor(D[1], D[2], D[3]) end)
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

-- Flat checkbox: a dark square with a thin border, filled with the accent colour when ticked
function W.Check(parent, label, tooltip)
	local c = CreateFrame("CheckButton", nil, parent)
	c:SetSize(16, 16)
	W.Skin(c, { 0.035, 0.038, 0.045, 0.95 }, { 1, 1, 1, 0.22 })
	local tick = Solid(c, "ARTWORK", { A[1], A[2], A[3], 1 })
	tick:SetPoint("TOPLEFT", 3, -3)
	tick:SetPoint("BOTTOMRIGHT", -3, 3)
	c:SetCheckedTexture(tick)
	local hover = Solid(c, "HIGHLIGHT", { 1, 1, 1, 0.12 })
	hover:SetAllPoints()
	c.label = W.Text(c, "GameFontHighlightSmall")
	c.label:SetPoint("LEFT", c, "RIGHT", 8, 0)
	c.label:SetText(label or "")
	-- the label is clickable too
	c:SetHitRectInsets(0, -math.max(40, c.label:GetStringWidth() + 10), -3, -3)
	if tooltip then
		W.Tooltip(c, label, tooltip, "ANCHOR_RIGHT")
	end
	return c
end

-- Flat text field, same look as the search field (without the magnifier)
function W.Input(parent, width, maxLetters, numeric)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetSize(width or 120, 24)
	e:SetAutoFocus(false)
	e:SetFontObject("GameFontHighlight")
	e:SetTextInsets(8, 8, 0, 0)
	e:SetMaxLetters(maxLetters or 0)
	e:SetNumeric(numeric == true)
	W.Skin(e, { 0.035, 0.038, 0.045, 0.95 }, W.COLORS.border)
	local function Paint(self)
		local c = self:HasFocus() and { A[1], A[2], A[3], 0.8 } or W.COLORS.border
		for _, edge in ipairs(self.skinEdges) do
			edge:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
		end
	end
	e:SetScript("OnEditFocusGained", Paint)
	e:SetScript("OnEditFocusLost", Paint)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	e:SetScript("OnEscapePressed", e.ClearFocus)
	return e
end

-- Dropdown in the addon's style: a flat field with the chosen option and a line arrow; clicking it
-- opens a dark list under it (scrolls past DROP_MAX_ROWS), the chosen option marked in teal.
--   dd = W.Dropdown(parent, width)
--   dd:SetDefaultText(text)        -- shown while nothing is chosen
--   dd:SetOptions(fn)              -- fn() -> { { text = , value = , depth = }, ... }, read on each open
--   dd:SetValue(value), dd.value   -- what is chosen (nil = nothing)
--   dd.onSelect = function(value)  -- called after the user picks one
-- Only one list is open at a time; it closes with a click outside, Esc, or when the dropdown hides.
local DROP_ROW, DROP_MAX_ROWS = 20, 14
local dropList -- the one shared open list

local function DropRowInit(b, o)
	if not b.geDrop then
		b.geDrop = true
		Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.07 }):SetAllPoints()
		b.sel = Solid(b, "BACKGROUND", { A[1], A[2], A[3], 0.14 })
		b.sel:SetAllPoints()
		b.mark = Solid(b, "ARTWORK", { A[1], A[2], A[3], 1 })
		b.mark:SetPoint("TOPLEFT", 0, -3)
		b.mark:SetPoint("BOTTOMLEFT", 0, 3)
		b.mark:SetWidth(2)
		b.text = W.Text(b, "GameFontHighlightSmall")
		b.text:SetPoint("RIGHT", -6, 0)
		b.text:SetWordWrap(false)
	end
	local chosen = dropList.owner and dropList.owner.value == o.value
	b.sel:SetShown(chosen)
	b.mark:SetShown(chosen)
	b.text:SetPoint("LEFT", 10 + ((o.depth or 1) - 1) * 12, 0)
	b.text:SetText(o.text or "")
	if chosen then
		b.text:SetTextColor(A[1], A[2], A[3])
	else
		local c = (o.depth or 1) > 1 and 0.82 or 1
		b.text:SetTextColor(c, c, c)
	end
	b:SetScript("OnClick", function()
		local owner = dropList.owner
		dropList:Hide()
		if owner then
			owner:SetValue(o.value)
			if owner.onSelect then
				owner.onSelect(o.value)
			end
		end
	end)
end

local function DropListBuild()
	local f = CreateFrame("Frame", "GuildEconomyDropdownList", UIParent)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:Hide()
	W.Skin(f, { 0.045, 0.048, 0.056, 0.98 }, { A[1], A[2], A[3], 0.45 })
	f.list = W.List(f, DROP_ROW, DropRowInit, -4)
	f.list:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 4)
	f.list:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4)
	tinsert(UISpecialFrames, "GuildEconomyDropdownList") -- Esc closes it
	-- a click anywhere outside the list (or on the dropdown itself) closes it
	f:SetScript("OnEvent", function(self)
		if not (self:IsMouseOver() or (self.owner and self.owner:IsMouseOver())) then
			self:Hide()
		end
	end)
	f:SetScript("OnShow", function(self) self:RegisterEvent("GLOBAL_MOUSE_DOWN") end)
	f:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		if self.owner then
			self.owner:Paint()
		end
		self.owner = nil
	end)
	return f
end

function W.Dropdown(parent, width)
	local D = W.COLORS.dim
	local d = CreateFrame("Button", nil, parent)
	d:SetSize(width or 140, 24)
	W.Skin(d, { 0.035, 0.038, 0.045, 0.95 }, W.COLORS.border)
	Solid(d, "HIGHLIGHT", { 1, 1, 1, 0.05 }):SetAllPoints()
	d.arrow = d:CreateTexture(nil, "ARTWORK")
	d.arrow:SetSize(10, 10)
	d.arrow:SetPoint("RIGHT", -8, 0)
	d.arrow:SetTexture(NAV .. "chevron")
	d.label = W.Text(d, "GameFontHighlightSmall")
	d.label:SetPoint("LEFT", 9, 0)
	d.label:SetPoint("RIGHT", d.arrow, "LEFT", -6, 0)
	d.label:SetWordWrap(false)

	function d:IsOpen()
		return dropList ~= nil and dropList:IsShown() and dropList.owner == self
	end
	-- teal border and arrow while open or under the mouse, grey otherwise
	function d:Paint()
		local lit = self:IsOpen() or self:IsMouseOver()
		local c = lit and { A[1], A[2], A[3], 0.8 } or W.COLORS.border
		for _, edge in ipairs(self.skinEdges) do
			edge:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
		end
		local a = lit and A or D
		self.arrow:SetVertexColor(a[1], a[2], a[3])
	end
	function d:SetDefaultText(text)
		self.defaultText = text
		self:SetValue(self.value)
	end
	function d:SetOptions(fn)
		self.options = fn
		self:SetValue(self.value)
	end
	function d:SetValue(value)
		self.value = value
		local text
		for _, o in ipairs(self.options and self.options() or {}) do
			if o.value == value then
				text = o.text
				break
			end
		end
		if text then
			self.label:SetText(text)
			self.label:SetTextColor(1, 1, 1)
		else
			self.label:SetText(self.defaultText or "")
			self.label:SetTextColor(D[1], D[2], D[3])
		end
	end
	function d:Close()
		if self:IsOpen() then
			dropList:Hide()
		end
	end
	function d:Open()
		dropList = dropList or DropListBuild()
		local items = self.options and self.options() or {}
		dropList.owner = self
		local rows = math.max(1, math.min(#items, DROP_MAX_ROWS))
		dropList:SetSize(math.max(self:GetWidth(), 160), rows * DROP_ROW + 8)
		dropList:ClearAllPoints()
		dropList:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
		-- the scroll bar only when it doesn't all fit
		dropList.list.bar:SetShown(#items > DROP_MAX_ROWS)
		dropList.list:SetPoint("BOTTOMRIGHT", dropList, "BOTTOMRIGHT", #items > DROP_MAX_ROWS and -20 or -4, 4)
		dropList.list:Fill(items)
		dropList:Show()
		dropList:Raise()
		-- the chosen option in view
		for i, o in ipairs(items) do
			if o.value == self.value and i > DROP_MAX_ROWS then
				dropList.list:ScrollToElementDataIndex(i, ScrollBoxConstants.AlignCenter)
				break
			end
		end
		self:Paint()
	end
	d:SetScript("OnClick", function(self)
		if self:IsOpen() then
			self:Close()
		else
			self:Open()
		end
	end)
	d:SetScript("OnEnter", function(self) self:Paint() end)
	d:SetScript("OnLeave", function(self) self:Paint() end)
	d:SetScript("OnHide", function(self) self:Close() end)
	d:Paint()
	return d
end

-- Title plus a wrapped white explanation; title and body may be functions, read on hover
local function Resolve(v)
	if type(v) == "function" then
		return v()
	end
	return v
end

function W.Tooltip(frame, title, body, anchor)
	frame:SetScript("OnLeave", GameTooltip_Hide)
	frame:SetScript("OnEnter", function(self)
		local tip = GameTooltip
		tip:SetOwner(self, anchor or "ANCHOR_BOTTOM")
		tip:SetText(Resolve(title) or "")
		local text = Resolve(body)
		if text then
			tip:AddLine(text, 1, 1, 1, true)
		end
		tip:Show()
	end)
end

-- Scrolling list (Blizzard's ScrollBox: only the visible rows exist and are reused).
--   rowHeight: a number, or function(data) -> height;  init(row, data) fills a row
--   list:Fill(items, emptyText, keepScroll)
function W.List(parent, rowHeight, init, top)
	local view = CreateScrollBoxListLinearView()
	view:SetElementInitializer("Button", init)
	if type(rowHeight) == "number" then
		view:SetElementExtent(rowHeight)
	else
		view:SetElementExtentCalculator(function(_, data) return rowHeight(data) end)
	end

	local list = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
	list:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, top or -30)
	list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -20, 6)
	local scrollBar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", list, "TOPRIGHT", 5, 0)
	scrollBar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 5, 0)
	ScrollUtil.InitScrollBoxListWithScrollBar(list, scrollBar, view)
	list.bar = scrollBar

	-- note shown in place of the rows when there are none
	local note = W.Text(parent, "GameFontDisable")
	note:SetPoint("TOPLEFT", list, "TOPLEFT", 6, -6)
	note:SetPoint("RIGHT", list, "RIGHT", -6, 0)
	note:SetSpacing(2)
	list.empty = note

	function list:Fill(items, emptyText, keepScroll)
		local scroll = ScrollBoxConstants.DiscardScrollPosition
		if keepScroll then
			scroll = ScrollBoxConstants.RetainScrollPosition
		end
		self:SetDataProvider(CreateDataProvider(items), scroll)
		note:SetText(#items > 0 and "" or (emptyText or ""))
	end
	return list
end

local function RowLeave()
	GameTooltip:Hide()
	G.skipTooltip = false
end

-- Turns a list button into a standard row: icon, main text, secondary text on the right, hover
-- shine and a selection glow (row.sel, hidden). Done once per button; rows are reused.
function W.Row(b, iconSize)
	if b.geRow then
		return
	end
	b.geRow = true
	local size = iconSize or 16
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("LEFT", b, "LEFT", 4, 0)
	b.icon:SetSize(size, size)

	b.sub = W.Text(b, "GameFontDisableSmall", "RIGHT")
	b.sub:SetPoint("RIGHT", b, "RIGHT", -4, 0)
	b.text = W.Text(b, "GameFontHighlightSmall")
	b.text:SetWordWrap(false)
	b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
	b.text:SetPoint("RIGHT", b.sub, "LEFT", -6, 0)

	Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.06 }):SetAllPoints()
	b.sel = b:CreateTexture(nil, "BACKGROUND")
	b.sel:SetAllPoints()
	W.Gradient(b.sel, A[1], A[2], A[3], 0.28, 0.04)
	b.sel:Hide()

	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnLeave", RowLeave)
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
-- Pieces of the main window: navigation rail, chips, cards, class portraits
----------------------------------------------------------------------------------------------------

W.COLORS.rail = { 0.03, 0.033, 0.04, 0.98 }
W.COLORS.card = { 0.075, 0.08, 0.092, 0.96 }
W.COLORS.cardBorder = { 1, 1, 1, 0.07 }
W.COLORS.dim = { 0.62, 0.64, 0.68 }

-- First texture of the list that the client has (icons can differ between game versions)
function W.SetTextureFrom(tex, list)
	if type(list) ~= "table" then
		list = { list }
	end
	for _, path in ipairs(list) do
		if tex:SetTexture(path) ~= false then
			return
		end
	end
end

-- Dark surface with a thin border
function W.Panel(parent)
	local f = CreateFrame("Frame", nil, parent)
	W.Skin(f, W.COLORS.card, W.COLORS.cardBorder)
	return f
end

-- Small grey caption, with an optional count in the accent colour after it
function W.Caption(parent)
	local t = W.Text(parent, "GameFontNormalSmall")
	t:SetTextColor(W.COLORS.dim[1], W.COLORS.dim[2], W.COLORS.dim[3])
	t:SetWordWrap(false)
	function t:Set(text, count)
		self:SetText((text or "") .. (count and ("  " .. G.ACCENT .. count .. "|r") or ""))
	end
	return t
end

-- Gives a button the accent look (main action of a card or a page)
function W.Accent(b)
	if b.accentBg then
		return b
	end
	b.accentBg = Solid(b, "BACKGROUND", { A[1], A[2], A[3], 0.32 }, -6)
	b.accentBg:SetAllPoints()
	for _, e in ipairs(b.skinEdges or {}) do
		e:SetColorTexture(A[1], A[2], A[3], 0.75)
	end
	b:SetNormalFontObject("GameFontHighlightSmall")
	return b
end

-- Toggle "chip": a pill with an optional icon. Compact chips only show the icon (name on hover).
--   chip:SetSelected(on)  chip:SetCompact(on)  chip:SetLabel(text)
local CHIP_OFF, CHIP_EDGE = { 1, 1, 1, 0.035 }, { 1, 1, 1, 0.12 }

function W.Chip(parent, text, icon, height)
	local b = CreateFrame("Button", nil, parent)
	height = height or 24
	b:SetHeight(height)
	W.Skin(b, CHIP_OFF, CHIP_EDGE)
	Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.06 }):SetAllPoints()
	-- taller chips get a bigger icon and text
	b.label = W.Text(b, height >= 28 and "GameFontHighlight" or "GameFontHighlightSmall")
	b.label:SetWordWrap(false)
	local iconSize = height - 8
	local pad = math.floor((height - iconSize) / 2) + 1
	if icon then
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(iconSize, iconSize)
		b.icon:SetPoint("LEFT", pad, 0)
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		W.SetTextureFrom(b.icon, icon)
		b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
	else
		b.label:SetPoint("LEFT", 10, 0)
	end
	function b:Fit()
		if self.compact and self.icon then
			self.label:Hide()
			self:SetWidth(iconSize + pad * 2)
			return
		end
		self.label:Show()
		self:SetWidth(math.ceil(self.label:GetStringWidth()) + (self.icon and (pad + iconSize + 6 + 10) or 20))
	end
	function b:SetLabel(t)
		self.label:SetText(t or "")
		self:Fit()
	end
	function b:SetCompact(on)
		self.compact = on and true or false
		self:Fit()
	end
	function b:SetSelected(on)
		self.selected = on and true or false
		if on then
			self.skinBg:SetColorTexture(A[1], A[2], A[3], 0.16)
		else
			self.skinBg:SetColorTexture(CHIP_OFF[1], CHIP_OFF[2], CHIP_OFF[3], CHIP_OFF[4])
		end
		for _, e in ipairs(self.skinEdges) do
			if on then
				e:SetColorTexture(A[1], A[2], A[3], 0.85)
			else
				e:SetColorTexture(CHIP_EDGE[1], CHIP_EDGE[2], CHIP_EDGE[3], CHIP_EDGE[4])
			end
		end
		local c = on and 1 or 0.75
		self.label:SetTextColor(c, c, c)
	end
	b:SetScript("OnEnter", function(self)
		if self.compact or self.hint then
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText(self.label:GetText() or "")
			if self.hint then
				GameTooltip:AddLine(self.hint, 1, 1, 1, true)
			end
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	b:SetLabel(text)
	b:SetSelected(false)
	return b
end

-- Row of chips that work as one choice. items = { { key, label }, ... }; onPick(key)
function W.Segmented(parent, items, onPick)
	local seg = { chips = {}, keys = {} }
	local prev
	for i, item in ipairs(items) do
		local chip = W.Chip(parent, item[2], nil, 24)
		if prev then
			chip:SetPoint("LEFT", prev, "RIGHT", 4, 0)
		end
		chip:SetScript("OnClick", function()
			seg:Select(item[1])
			onPick(item[1])
		end)
		seg.chips[i], seg.keys[i] = chip, item[1]
		prev = chip
	end
	seg.first = seg.chips[1]
	function seg:Select(key)
		self.value = key
		for i, chip in ipairs(self.chips) do
			chip:SetSelected(self.keys[i] == key)
		end
	end
	function seg:SetPoint(...)
		self.first:SetPoint(...)
	end
	function seg:Width()
		local w = 0
		for _, chip in ipairs(self.chips) do
			w = w + chip:GetWidth() + 4
		end
		return w - 4
	end
	return seg
end

-- Entry of the navigation rail: icon, name, red counter and a mark when selected.
-- In a compact rail only the icon is shown.
function W.NavButton(parent, text, icon)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(34)
	b.selBg = Solid(b, "BACKGROUND", { A[1], A[2], A[3], 0.13 })
	b.selBg:SetAllPoints()
	b.mark = Solid(b, "ARTWORK", { A[1], A[2], A[3], 1 })
	b.mark:SetPoint("TOPLEFT", 0, -7)
	b.mark:SetPoint("BOTTOMLEFT", 0, 7)
	b.mark:SetWidth(3)
	Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.05 }):SetAllPoints()
	-- white line icon (Media\Nav), tinted: grey, or the accent colour when selected
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetSize(18, 18)
	b.icon:SetPoint("LEFT", 15, 0)
	W.SetTextureFrom(b.icon, icon)
	b.label = W.Text(b, "GameFontHighlight")
	b.label:SetPoint("LEFT", b.icon, "RIGHT", 10, 0)
	b.label:SetText(text or "")
	b.badge = CreateFrame("Frame", nil, b)
	b.badge:SetSize(18, 15)
	Solid(b.badge, "ARTWORK", { 0.72, 0.19, 0.17, 1 }):SetAllPoints()
	b.badge.text = W.Text(b.badge, "GameFontHighlightSmall", "CENTER")
	b.badge.text:SetPoint("CENTER", 0, 0)
	b.badge:Hide()
	function b:SetCount(n)
		if not n or n <= 0 then
			self.badge:Hide()
			return
		end
		self.badge.text:SetText(n > 99 and "99+" or tostring(n))
		self.badge:SetWidth(math.max(15, math.ceil(self.badge.text:GetStringWidth()) + 7))
		self.badge:Show()
	end
	function b:SetCompact(on)
		self.label:SetShown(not on)
		self.badge:ClearAllPoints()
		if on then
			self.badge:SetPoint("CENTER", self.icon, "TOPRIGHT", 0, 0)
		else
			self.badge:SetPoint("RIGHT", -10, 0)
		end
	end
	local function Tint(self, hover)
		local D = W.COLORS.dim
		if self.selected then
			self.icon:SetVertexColor(A[1], A[2], A[3])
		elseif hover then
			self.icon:SetVertexColor(0.92, 0.93, 0.95)
		else
			self.icon:SetVertexColor(D[1], D[2], D[3])
		end
	end
	function b:SetSelected(on)
		self.selected = on and true or false
		self.selBg:SetShown(on)
		self.mark:SetShown(on)
		local c = on and 1 or 0.72
		self.label:SetTextColor(c, c, c)
		Tint(self, false)
	end
	b:SetScript("OnEnter", function(self)
		Tint(self, true)
		if not self.label:IsShown() then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(self.label:GetText() or "")
			GameTooltip:Show()
		end
	end)
	b:SetScript("OnLeave", function(self)
		Tint(self, false)
		GameTooltip:Hide()
	end)
	b:SetCompact(false)
	b:SetSelected(false)
	return b
end

-- Class portrait (round) of a guild member on a texture; a question mark if the class is unknown
local CIRCLES = "Interface\\TargetingFrame\\UI-Classes-Circles"

function W.SetClassIcon(tex, key)
	local cls = key and G.ClassOf(key)
	local coords = cls and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[cls]
	if coords then
		tex:SetTexture(CIRCLES)
		tex:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
	else
		tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
end

-- How faded an icon is when nobody behind it is online (members, professions): the same everywhere
W.OFFLINE_ALPHA = 0.45

-- Class portrait with a green dot when the member is online. avatar:SetMember(key, online)
-- With hover, pointing at it shows who it is (W.MemberTooltip, set by the professions module);
-- clicks still reach the row underneath.
local function AvatarEnter(self)
	if self.key and W.MemberTooltip then
		W.MemberTooltip(self, self.key)
	end
end

local function AvatarClick(self, button)
	local parent = self:GetParent()
	local onClick = parent and parent:HasScript("OnClick") and parent:GetScript("OnClick")
	if onClick then
		onClick(parent, button)
	end
end

function W.Avatar(parent, size, hover)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(size, size)
	f.tex = f:CreateTexture(nil, "ARTWORK")
	f.tex:SetAllPoints()
	f.dot = f:CreateTexture(nil, "OVERLAY")
	local dot = math.max(7, math.floor(size * 0.4))
	f.dot:SetSize(dot, dot)
	f.dot:SetPoint("BOTTOMRIGHT", 2, -2)
	f.dot:SetTexture("Interface\\Common\\Indicator-Green")
	if hover then
		f:EnableMouse(true)
		f:SetScript("OnEnter", AvatarEnter)
		f:SetScript("OnLeave", GameTooltip_Hide)
		f:SetScript("OnMouseUp", AvatarClick)
	end
	function f:SetMember(key, online)
		self.key = key
		W.SetClassIcon(self.tex, key)
		online = online and true or false
		self.dot:SetShown(online)
		-- offline: grey and faded, as the professions of Home
		self.tex:SetDesaturated(not online)
		self.tex:SetAlpha(online and 1 or W.OFFLINE_ALPHA)
	end
	return f
end

-- Square item slot: icon over a dark square, border in the item's quality colour, count in the corner
function W.Slot(parent, size)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(size, size)
	local back = Solid(f, "BACKGROUND", { 0, 0, 0, 0.6 })
	back:SetPoint("TOPLEFT", -1, 1)
	back:SetPoint("BOTTOMRIGHT", 1, -1)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetAllPoints()
	f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	f.border = f:CreateTexture(nil, "OVERLAY")
	f.border:SetAllPoints()
	f.hasBorder = f.border:SetTexture("Interface\\Common\\WhiteIconFrame") ~= false
	f.count = f:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	f.count:SetPoint("BOTTOMRIGHT", -2, 2)
	f.count:SetJustifyH("RIGHT")
	function f:Set(texture, item, count)
		self.icon:SetTexture(texture or 134400)
		local quality = item and item > 0 and C_Item.GetItemQualityByID(item)
		if self.hasBorder and quality and quality > 1 and GetItemQualityColor then
			self.border:SetVertexColor(GetItemQualityColor(quality))
			self.border:Show()
		else
			self.border:Hide()
		end
		self.count:SetText(count or "")
	end
	return f
end

----------------------------------------------------------------------------------------------------
-- Window with a title bar, coin icon and close button
----------------------------------------------------------------------------------------------------

-- the addon's own art (Media folder): the logo, and its coin without the background
W.LOGO = "Interface\\AddOns\\GuildEconomy\\Media\\Logo"
W.COIN = "Interface\\AddOns\\GuildEconomy\\Media\\Coin"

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
	icon:SetTexture(W.LOGO)
	icon:SetTexCoord(0, 1, 0, 1)
	f.title = W.Text(bar, "GameFontHighlight")
	f.title:SetPoint("LEFT", icon, "RIGHT", 6, 0)
	f.title:SetPoint("RIGHT", -30, 0)
	f.title:SetWordWrap(false)
	f.title:SetText(G.ACCENT .. "Guild Economy|r" .. (title and (G.GREY .. "  ·  |r" .. title) or ""))
	-- flat line cross (Media\Nav), like the rest of the addon's icons
	f.close = W.GlyphButton(bar, NAV .. "close", 11)
	f.close:SetSize(26, 26)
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

-- Corner handle to resize a window (the window must be resizable)
local GRIP_ART = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"

function W.ResizeGrip(window)
	local grip = CreateFrame("Button", nil, window)
	grip:SetFrameLevel(window:GetFrameLevel() + 20)
	grip:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -2, 2)
	grip:SetSize(16, 16)
	grip:SetNormalTexture(GRIP_ART .. "Up")
	grip:SetPushedTexture(GRIP_ART .. "Down")
	grip:SetHighlightTexture(GRIP_ART .. "Highlight")
	grip:SetScript("OnMouseDown", function()
		window:StartSizing("BOTTOMRIGHT")
	end)
	grip:SetScript("OnMouseUp", function()
		window:StopMovingOrSizing()
	end)
	return grip
end

function W.SetWindowTitle(f, text)
	f.title:SetText(G.ACCENT .. "Guild Economy|r" .. (text and (G.GREY .. "  ·  |r" .. text) or ""))
end

----------------------------------------------------------------------------------------------------
-- Side panel attached to a game window (auction house, mail, trade)
----------------------------------------------------------------------------------------------------

-- A title bar, one grey line saying what is listed (p:SetInfo), and card rows with an action
-- button (see W.ActionRow). Its height follows the rows: p:Fill(rows) instead of p.list:Fill.
local SIDE_ROW, SIDE_TOP, SIDE_MAX_ROWS = 54, 54, 6

function W.SidePanel(host, title, width)
	local p = W.Window(nil, host, width or 300, 200, title)
	p:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, -2)
	p:SetFrameStrata(host:GetFrameStrata())
	p:SetFrameLevel(host:GetFrameLevel() + 20)
	p.info = W.Text(p, "GameFontDisableSmall")
	p.info:SetPoint("TOPLEFT", 12, -34)
	p.info:SetPoint("RIGHT", -12, 0)
	p.info:SetWordWrap(false)
	p.list = W.List(p, SIDE_ROW, function(b, e) p.initRow(b, e) end, -SIDE_TOP)
	p.list:SetPoint("BOTTOMRIGHT", -22, 8)
	function p:SetInfo(text)
		self.info:SetText(text or "")
	end
	function p:Fill(rows)
		self.list:Fill(rows, "", true)
		local shown = math.max(1, math.min(#rows, SIDE_MAX_ROWS))
		self:SetHeight(SIDE_TOP + shown * SIDE_ROW + 10)
		-- the scroll bar only when there are more rows than fit
		self.list.bar:SetShown(#rows > SIDE_MAX_ROWS)
	end
	p:Hide()
	return p
end

-- Row of a side panel: icon, title, a grey line under it and an accent button on the right.
-- Built once per row button; returns the action button, with its text and width set.
function W.ActionRow(b, actionText, actionWidth)
	if not b.geAction then
		b.geAction = true
		local card = Solid(b, "BACKGROUND", { 1, 1, 1, 0.035 }, -7)
		card:SetPoint("TOPLEFT", 0, -3)
		card:SetPoint("BOTTOMRIGHT", 0, 3)
		local hl = Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.04 })
		hl:SetPoint("TOPLEFT", 0, -3)
		hl:SetPoint("BOTTOMRIGHT", 0, 3)
		b.slot = W.Slot(b, 32)
		b.slot:SetPoint("LEFT", 8, 0)
		b.action = W.Accent(W.Button(b, "", 80, 22))
		b.action:SetPoint("RIGHT", -8, 0)
		b.title = W.Text(b, "GameFontHighlightSmall")
		b.title:SetPoint("TOPLEFT", b.slot, "TOPRIGHT", 8, -1)
		b.title:SetPoint("RIGHT", b.action, "LEFT", -8, 0)
		b.title:SetWordWrap(false)
		b.line = W.Text(b, "GameFontDisableSmall")
		b.line:SetPoint("BOTTOMLEFT", b.slot, "BOTTOMRIGHT", 8, 1)
		b.line:SetPoint("RIGHT", b.action, "LEFT", -8, 0)
		b.line:SetWordWrap(false)
		b:SetScript("OnLeave", GameTooltip_Hide)
	end
	b.action:SetText(actionText or "")
	b.action:SetWidth(actionWidth or math.max(64, b.action:GetFontString():GetStringWidth() + 20))
	return b.action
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
