-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Estadisticas del banco de la hermandad. La misma vista se usa en una pestana del banco de la
-- hermandad y en la pagina "Bank" de la ventana de Guild Economy.
--   Oro · Objetos por miembro · Objetos · Actividad

local _, G = ...
local L = G.L
local B, W = G.Bank, G.W

local format = string.format

local PERIODS = {
	{ 7, L["Last 7 days"] },
	{ 30, L["Last 30 days"] },
	{ 90, L["Last 90 days"] },
	{ 0, L["All history"] },
}

local function ItemName(item)
	return (C_Item.GetItemNameByID(item)) or (L["item "] .. item)
end

local function ItemColored(item)
	local q = C_Item.GetItemQualityByID(item)
	local hex = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex or "|cffffffff"
	return hex .. ItemName(item) .. "|r"
end

local function Count(n)
	if n == 0 then
		return G.GREY .. "-|r"
	end
	return G.Thousands(n)
end

local function Net(n, money)
	if n == 0 then
		return G.GREY .. "0|r"
	end
	local text = money and G.Money(math.abs(n)) or G.Thousands(math.abs(n))
	return n > 0 and (G.GREEN .. "+" .. text .. "|r") or (G.RED .. "-" .. text .. "|r")
end

----------------------------------------------------------------------------------------------------
-- Vincular alters
----------------------------------------------------------------------------------------------------

StaticPopupDialogs["GUILDECONOMY_BANK_SET_MAIN"] = {
	text = L["Which main character is |cffffffff%s|r an alt of?\n(name of the main)"],
	button1 = ACCEPT or L["Accept"],
	button2 = CANCEL or L["Cancel"],
	hasEditBox = 1,
	maxLetters = 48,
	OnAccept = function(self, alt)
		local box = self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox())
		local main = box and G.Key(strtrim(box:GetText() or ""))
		local g = B.Guild()
		if g and main and main ~= "" then
			B.SetMain(g, alt, main)
			G.Print(format(L["%s is now linked to %s."], alt, main))
		end
	end,
	EditBoxOnEnterPressed = function(box)
		local parent = box:GetParent()
		if parent.button1 then
			parent.button1:Click()
		end
	end,
	EditBoxOnEscapePressed = function(box)
		box:GetParent():Hide()
	end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
}

----------------------------------------------------------------------------------------------------
-- Definicion de las vistas
--   cols = { { label, width (nil = ocupa el resto), justify, sort = function(e) -> valor, text = function(e) } }
----------------------------------------------------------------------------------------------------

local VIEWS = {}

VIEWS.money = {
	label = L["Gold"],
	rows = function(A)
		local out = {}
		for _, p in pairs(A.people) do
			if p.nDep + p.nWd + p.nRep > 0 then
				out[#out + 1] = p
			end
		end
		return out
	end,
	match = function(p, s) return p.name:lower():find(s, 1, true) end,
	icon = function() return 133784 end,
	default = 5,
	bar = function(p) return p.dep end,
	cols = {
		{ L["Member"], nil, "LEFT", sort = function(p) return p.name end, text = function(p) return G.Colored(p.name) end },
		{ L["Deposited"], 100, "RIGHT", sort = function(p) return p.dep end, text = function(p) return G.Money(p.dep) end },
		{ L["Withdrawn"], 100, "RIGHT", sort = function(p) return p.wd end, text = function(p) return G.Money(p.wd) end },
		{ L["Repairs"], 100, "RIGHT", sort = function(p) return p.rep end, text = function(p) return G.Money(p.rep) end },
		{ L["Net"], 100, "RIGHT", sort = function(p) return p.net end, text = function(p) return Net(p.net, true) end },
		{ L["Last"], 80, "RIGHT", sort = function(p) return p.last end, text = function(p) return G.GREY .. G.Ago(p.last) .. "|r" end },
	},
	cards = function(A)
		return {
			{ L["Deposited"], G.Money(A.dep) },
			{ L["Withdrawn"], G.Money(A.wd) },
			{ L["Repairs"], G.Money(A.rep) },
			{ L["Net for the period"], Net(A.net, true) },
		}
	end,
}

VIEWS.members = {
	label = L["Items by member"],
	rows = function(A)
		local out = {}
		for _, p in pairs(A.people) do
			if p.itx > 0 then
				out[#out + 1] = p
			end
		end
		return out
	end,
	match = VIEWS.money.match,
	icon = function() return 133639 end,
	default = 4,
	bar = function(p) return p.iin end,
	cols = {
		{ L["Member"], nil, "LEFT", sort = function(p) return p.name end, text = function(p) return G.Colored(p.name) end },
		{ L["Deposited"], 90, "RIGHT", sort = function(p) return p.iin end, text = function(p) return Count(p.iin) end },
		{ L["Withdrawn"], 90, "RIGHT", sort = function(p) return p.iout end, text = function(p) return Count(p.iout) end },
		{ L["Net"], 90, "RIGHT", sort = function(p) return p.inet end, text = function(p) return Net(p.inet) end },
		{ L["Transactions"], 90, "RIGHT", sort = function(p) return p.itx end, text = function(p) return Count(p.itx) end },
		{ L["Last"], 80, "RIGHT", sort = function(p) return p.last end, text = function(p) return G.GREY .. G.Ago(p.last) .. "|r" end },
	},
	cards = function(A)
		local n = 0
		for _, p in pairs(A.people) do
			if p.itx > 0 then
				n = n + 1
			end
		end
		return {
			{ L["Items deposited"], G.Thousands(A.iin) },
			{ L["Items withdrawn"], G.Thousands(A.iout) },
			{ L["Net"], Net(A.iin - A.iout) },
			{ L["Members"], G.Thousands(n) },
		}
	end,
}

VIEWS.items = {
	label = L["Items"],
	rows = function(A)
		local out = {}
		for _, it in pairs(A.items) do
			out[#out + 1] = it
		end
		return out
	end,
	match = function(it, s) return ItemName(it.item):lower():find(s, 1, true) end,
	icon = function(it) return C_Item.GetItemIconByID(it.item) or 134400 end,
	default = 5,
	cols = {
		{ L["Item"], nil, "LEFT", sort = function(it) return ItemName(it.item) end, text = function(it) return ItemColored(it.item) end },
		{ L["In"], 90, "RIGHT", sort = function(it) return it.qin end, text = function(it) return Count(it.qin) end },
		{ L["Out"], 90, "RIGHT", sort = function(it) return it.qout end, text = function(it) return Count(it.qout) end },
		{ L["Net"], 90, "RIGHT", sort = function(it) return it.qnet end, text = function(it) return Net(it.qnet) end },
		{ L["Transactions"], 90, "RIGHT", sort = function(it) return it.tx end, text = function(it) return Count(it.tx) end },
		{ L["Last"], 80, "RIGHT", sort = function(it) return it.last end, text = function(it) return G.GREY .. G.Ago(it.last) .. "|r" end },
	},
	cards = function(A)
		local n = 0
		for _ in pairs(A.items) do
			n = n + 1
		end
		return {
			{ L["Different items"], G.Thousands(n) },
			{ L["In"], G.Thousands(A.iin) },
			{ L["Out"], G.Thousands(A.iout) },
			{ L["Net"], Net(A.iin - A.iout) },
		}
	end,
}

local function ActionText(e)
	local r = e.r
	if e.money then
		return (B.MONEY_KINDS[r.k] or r.k)
	end
	if r.k == "move" then
		return format(L["moved (tab %d to %d)"], r.s or 0, r.d or 0)
	end
	return (B.ITEM_KINDS[r.k] or r.k) .. G.GREY .. format(L[" (tab %d)"], r.s or 0) .. "|r"
end

local function ActivityDetail(e)
	local r = e.r
	if e.money then
		return G.Money(r.a, true)
	end
	return ItemColored(r.i) .. (r.c > 1 and (" x" .. r.c) or "")
end

VIEWS.activity = {
	label = L["Activity"],
	isActivity = true,
	match = function(e, s)
		if e.r.w:lower():find(s, 1, true) then
			return true
		end
		return not e.money and ItemName(e.r.i):lower():find(s, 1, true)
	end,
	icon = function(e) return e.money and 133784 or (C_Item.GetItemIconByID(e.r.i) or 134400) end,
	default = 1,
	cols = {
		{ L["Date"], 110, "LEFT", sort = function(e) return e.r.t end, text = function(e) return G.GREY .. date(L["%m/%d/%y %H:00"], e.r.t) .. "|r" end },
		{ L["Member"], 140, "LEFT", sort = function(e) return e.r.w end, text = function(e) return e.r.w ~= "" and G.Colored(e.r.w) or (G.GREY .. L["guild|r"]) end },
		{ L["Action"], 170, "LEFT", sort = function(e) return e.r.k end, text = ActionText },
		{ L["Detail"], nil, "RIGHT", sort = function(e) return e.money and e.r.a or e.r.c end, text = ActivityDetail },
	},
	cards = function(A, rows)
		return {
			{ L["Transactions"], G.Thousands(#rows) },
			{ L["Gold in"], G.Money(A.dep + A.income) },
			{ L["Gold out"], G.Money(A.wd + A.rep + A.costs) },
			{ L["Net"], Net(A.net, true) },
		}
	end,
}

local VIEW_ORDER = { "money", "members", "items", "activity" }

----------------------------------------------------------------------------------------------------
-- Construccion de una vista
----------------------------------------------------------------------------------------------------

local ROW_H = 20
local ICON_COL = 22

local function LayoutColumns(frame, cols, cells, xOffset)
	-- columnas de ancho fijo desde la derecha; la de ancho libre ocupa el resto
	local flexIndex
	for i, c in ipairs(cols) do
		if not c[2] then
			flexIndex = i
		end
	end
	local x = -6
	for i = #cols, (flexIndex or 0) + 1, -1 do
		local cell = cells[i]
		cell:ClearAllPoints()
		cell:SetPoint("RIGHT", frame, "RIGHT", x, 0)
		cell:SetWidth(cols[i][2])
		x = x - cols[i][2] - 6
	end
	local left = xOffset
	for i = 1, (flexIndex or #cols + 1) - 1 do
		local cell = cells[i]
		cell:ClearAllPoints()
		cell:SetPoint("LEFT", frame, "LEFT", left, 0)
		cell:SetWidth(cols[i][2])
		left = left + cols[i][2] + 6
	end
	if flexIndex then
		local cell = cells[flexIndex]
		cell:ClearAllPoints()
		cell:SetPoint("LEFT", frame, "LEFT", left, 0)
		cell:SetPoint("RIGHT", frame, "RIGHT", x, 0)
	end
	for i, cell in ipairs(cells) do
		cell:SetShown(i <= #cols)
		if cols[i] then
			local fs = cell.SetJustifyH and cell or cell.text
			fs:SetJustifyH(cols[i][3])
		end
	end
end

function B.BuildView(parent)
	local V = { view = "money", period = 30, search = "", sortCol = nil, sortDesc = true, who = nil, item = nil }

	-- top row: view tabs on the left, search and "read logs" on the right
	local tabs = {}
	for i, key in ipairs(VIEW_ORDER) do
		local b = W.Tab(parent, VIEWS[key].label, 80, 24)
		b:SetNormalFontObject("GameFontNormalSmall")
		b:SetHighlightFontObject("GameFontHighlightSmall")
		b:FitText(64)
		if i == 1 then
			b:SetPoint("TOPLEFT", 0, -2)
		else
			b:SetPoint("LEFT", tabs[VIEW_ORDER[i - 1]], "RIGHT", 2, 0)
		end
		b:SetScript("OnClick", function()
			V.view, V.sortCol, V.who, V.item = key, nil, nil, nil
			V.Refresh()
		end)
		tabs[key] = b
	end

	local read = W.IconButton(parent, { "Interface\\Icons\\INV_Scroll_03", "Interface\\Icons\\INV_Misc_Note_01" }, 24,
		L["Read the bank logs"], L["Reads the gold and item logs again. The guild bank must be open."])
	read:SetPoint("TOPRIGHT", 0, -2)
	read:SetScript("OnClick", function()
		if not B.QueryLogs() then
			G.Print(L["Open the guild bank to read its logs."])
		end
	end)

	local search = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate")
	search:SetSize(150, 20)
	search:SetPoint("RIGHT", read, "LEFT", -8, 0)
	search:SetAutoFocus(false)
	if search.Instructions then
		search.Instructions:SetText(L["Search..."])
	end
	local searchSoon = G.Debounce(0.3, function() V.Refresh() end)
	search:HookScript("OnTextChanged", function(self)
		V.search = (self:GetText() or ""):lower()
		searchSoon()
	end)

	-- summary cards
	local cards = {}
	for i = 1, 4 do
		local c = W.Card(parent)
		c:SetHeight(46)
		if i == 1 then
			c:SetPoint("TOPLEFT", 0, -32)
		else
			c:SetPoint("LEFT", cards[i - 1], "RIGHT", 6, 0)
		end
		cards[i] = c
	end
	parent:HookScript("OnSizeChanged", function(self, w)
		local width = ((w or self:GetWidth()) - 18) / 4
		for _, c in ipairs(cards) do
			c:SetWidth(math.max(60, width))
		end
	end)

	-- table
	local box = W.Box(parent, "")
	box:SetPoint("TOPLEFT", 0, -86)
	box:SetPoint("BOTTOMRIGHT", 0, 18)
	local filterText = box.title
	filterText:SetPoint("RIGHT", -260, 0)

	local period = CreateFrame("DropdownButton", nil, box, "WowStyle1DropdownTemplate")
	period:SetPoint("TOPRIGHT", -4, 0)
	period:SetWidth(140)
	period:SetupMenu(function(_, root)
		for _, p in ipairs(PERIODS) do
			root:CreateRadio(p[2], function(v) return V.period == v end, function(v)
				V.period = v
				V.Refresh()
			end, p[1])
		end
	end)

	local clearFilter = W.Button(box, L["Clear filter"], 90, 18)
	clearFilter:SetPoint("RIGHT", period, "LEFT", -6, 0)
	clearFilter:SetScript("OnClick", function()
		V.who, V.item = nil, nil
		V.Refresh()
	end)

	local header = CreateFrame("Frame", nil, box)
	header:SetHeight(20)
	header:SetPoint("TOPLEFT", 6, -28)
	header:SetPoint("RIGHT", -20, 0)
	local headLine = W.Solid(header, "ARTWORK", { 1, 1, 1, 0.08 })
	headLine:SetPoint("BOTTOMLEFT")
	headLine:SetPoint("BOTTOMRIGHT")
	headLine:SetHeight(1)
	local heads = {}
	for i = 1, 6 do
		local h = CreateFrame("Button", nil, header)
		h:SetHeight(20)
		h.text = W.Text(h, "GameFontNormalSmall")
		h.text:SetAllPoints()
		h.text:SetTextColor(0.75, 0.75, 0.75)
		local hl = W.Solid(h, "HIGHLIGHT", { 1, 1, 1, 0.06 })
		hl:SetAllPoints()
		h:SetScript("OnClick", function()
			if V.sortCol == i then
				V.sortDesc = not V.sortDesc
			else
				V.sortCol, V.sortDesc = i, i ~= 1
			end
			V.Refresh()
		end)
		heads[i] = h
	end

	local list
	local function InitRow(b, e)
		W.Row(b, 16)
		b.text:Hide()
		b.sub:Hide()
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		if not b.cells then
			b.cells = {}
			for i = 1, 6 do
				local t = W.Text(b, "GameFontHighlightSmall")
				t:SetWordWrap(false)
				b.cells[i] = t
			end
		end
		local def = VIEWS[V.view]
		LayoutColumns(b, def.cols, b.cells, ICON_COL + 4)
		for i, c in ipairs(def.cols) do
			b.cells[i]:SetText(c.text(e))
		end
		b.icon:SetTexture(def.icon(e))

		-- green bar behind the row: how much this member contributed, next to the top contributor
		if not b.bar then
			b.bar = b:CreateTexture(nil, "BACKGROUND", nil, -2)
			b.bar:SetPoint("TOPLEFT", 0, -1)
			b.bar:SetPoint("BOTTOMLEFT", 0, 1)
			W.Gradient(b.bar, 0.15, 0.85, 0.3, 0.45, 0.04)
			b:HookScript("OnSizeChanged", function(self, w)
				if self.barFrac and w and w > 0 then
					self.bar:SetWidth(math.max(1, w * self.barFrac))
				end
			end)
		end
		local value = def.bar and def.bar(e) or 0
		if value > 0 and (V.barMax or 0) > 0 then
			b.barFrac = math.min(1, value / V.barMax)
			local w = b:GetWidth()
			b.bar:SetWidth(math.max(1, (w > 0 and w or 400) * b.barFrac))
			b.bar:Show()
		else
			b.barFrac = nil
			b.bar:Hide()
		end

		b:SetScript("OnClick", function(_, button)
			if def.isActivity then
				if not e.money and IsModifiedClick("CHATLINK") then
					local _, link = C_Item.GetItemInfo(e.r.i)
					W.InsertLink(link)
				end
				return
			end
			if V.view == "items" then
				if IsModifiedClick("CHATLINK") then
					local _, link = C_Item.GetItemInfo(e.item)
					return W.InsertLink(link)
				end
				V.view, V.item, V.who, V.sortCol = "activity", e.item, nil, nil
				return V.Refresh()
			end
			-- miembro
			if button == "RightButton" then
				local g = B.Guild()
				return W.Menu(b, function(_, root)
					root:CreateTitle(e.name)
					root:CreateButton(L["See their activity"], function()
						V.view, V.who, V.item, V.sortCol = "activity", e.name, nil, nil
						V.Refresh()
					end)
					root:CreateButton(L["Is an alt of..."], function()
						StaticPopup_Show("GUILDECONOMY_BANK_SET_MAIN", e.name, nil, e.name)
					end)
					if g then
						for _, alt in ipairs(B.AltsOf(g, e.name)) do
							root:CreateButton(L["Unlink "] .. alt, function() B.SetMain(g, alt, nil) end)
						end
						if g.mains[e.name] then
							root:CreateButton(L["Unlink from "] .. g.mains[e.name], function() B.SetMain(g, e.name, nil) end)
						end
					end
				end)
			end
			V.view, V.who, V.item, V.sortCol = "activity", e.name, nil, nil
			V.Refresh()
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if def.isActivity then
				if not e.money then
					GameTooltip:SetItemByID(e.r.i)
					GameTooltip:AddLine(" ")
				end
				GameTooltip:AddDoubleLine(L["Approximate date"], G.DateTime(e.r.t), 0.8, 0.8, 0.8, 1, 1, 1)
				GameTooltip:Show()
				return
			end
			if V.view == "items" then
				GameTooltip:SetItemByID(e.item)
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(L["Click: see its transactions."], 0, 1, 0)
				GameTooltip:Show()
				return
			end
			GameTooltip:AddLine(G.Colored(e.name))
			GameTooltip:AddDoubleLine(L["Gold deposited"], G.Money(e.dep, true), 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:AddDoubleLine(L["Gold withdrawn"], G.Money(e.wd, true), 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:AddDoubleLine(L["Repairs"], G.Money(e.rep, true), 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:AddDoubleLine(L["Items deposited / withdrawn"], e.iin .. " / " .. e.iout, 0.8, 0.8, 0.8, 1, 1, 1)
			if e.first then
				GameTooltip:AddDoubleLine(L["First transaction"], G.DateShort(e.first), 0.8, 0.8, 0.8, 1, 1, 1)
			end
			local g = B.Guild()
			local alts = g and B.AltsOf(g, e.name) or {}
			if #alts > 0 then
				GameTooltip:AddLine(L["Alts: "] .. table.concat(alts, ", "), 0.6, 0.6, 0.6, true)
			end
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(L["Click: see their activity. Right-click: link alts."], 0, 1, 0, true)
			GameTooltip:Show()
		end)
	end
	list = W.List(box, ROW_H, InitRow, -50)

	local status = W.Text(parent, "GameFontDisableSmall")
	status:SetPoint("BOTTOMLEFT", 6, 2)
	status:SetPoint("RIGHT", -6, 0)

	function V.Refresh()
		if not parent:IsVisible() then
			return
		end
		local def = VIEWS[V.view]
		for key, b in pairs(tabs) do
			b:SetSelected(key == V.view)
		end
		period:GenerateMenu()
		local canRead = B.IsOpen() and not B.IsReading()
		read:SetEnabled(canRead)
		read.icon:SetDesaturated(not canRead)
		read.icon:SetAlpha(canRead and 1 or 0.4)

		local g = B.Guild(false)
		if not g then
			for _, c in ipairs(cards) do
				c.label:SetText("")
				c.value:SetText("")
			end
			filterText:SetText("")
			clearFilter:Hide()
			list:Fill({}, IsInGuild()
				and L["No history yet.\n\nOpen the guild bank to read its logs, or wait for another member with Guild Economy to share theirs."]
				or L["You are not in a guild."])
			status:SetText("")
			return
		end

		local A = B.Aggregate(g, V.period)
		local rows
		if def.isActivity then
			rows = B.Activity(g, V.period, V.who, V.item)
		else
			rows = def.rows(A)
		end
		if V.search ~= "" then
			local out = {}
			for _, e in ipairs(rows) do
				if def.match(e, V.search) then
					out[#out + 1] = e
				end
			end
			rows = out
		end

		local col = V.sortCol or def.default
		local key = def.cols[col].sort
		local desc = true
		if V.sortCol then
			desc = V.sortDesc
		end
		table.sort(rows, function(a, b)
			local x, y = key(a), key(b)
			if x == y then
				return tostring(a.name or (a.r and a.r.t) or a.item or "") < tostring(b.name or (b.r and b.r.t) or b.item or "")
			end
			if desc then
				return x > y
			end
			return x < y
		end)

		-- cabecera
		LayoutColumns(header, def.cols, heads, ICON_COL)
		for i, h in ipairs(heads) do
			local c = def.cols[i]
			if c then
				local arrow = (i == col) and (desc and " |TInterface\\Buttons\\Arrow-Down-Up:10:10|t" or " |TInterface\\Buttons\\Arrow-Up-Up:10:10|t") or ""
				h.text:SetText(c[1] .. arrow)
			end
		end

		-- tarjetas
		for i, c in ipairs(def.cards(A, rows)) do
			cards[i].label:SetText(c[1])
			cards[i].value:SetText(c[2])
		end

		local filter
		if V.who then
			filter = L["Activity of "] .. G.Colored(V.who)
		elseif V.item then
			filter = L["Transactions of "] .. ItemColored(V.item)
		end
		filterText:SetText(filter or def.label)
		clearFilter:SetShown(filter ~= nil)

		-- longest green bar = top contributor in the list
		V.barMax = 0
		if def.bar then
			for _, e in ipairs(rows) do
				V.barMax = math.max(V.barMax, def.bar(e))
			end
		end

		list:Fill(rows, L["No transactions in this period."], true)

		local first = B.FirstTime(g)
		local parts = { format(L["%s records saved"], G.Thousands(B.Count(g))) }
		if first then
			parts[#parts + 1] = L["since "] .. G.DateShort(first)
		end
		if g.balance then
			parts[#parts + 1] = L["balance "] .. G.Money(g.balance) .. " (" .. G.Ago(g.balanceT) .. ")"
		end
		if B.received and B.received > 0 then
			parts[#parts + 1] = format(L["%d received from the guild this session"], B.received)
		end
		status:SetText(table.concat(parts, " · "))
	end

	local refreshSoon = G.Debounce(0.3, V.Refresh)
	G.Listen("BankChanged", refreshSoon)
	G.Listen("BankScanState", refreshSoon)
	G.Listen("RosterChanged", function()
		if parent:IsVisible() then
			refreshSoon()
		end
	end)
	G.On("GET_ITEM_INFO_RECEIVED", function()
		if parent:IsVisible() then
			refreshSoon()
		end
	end)
	parent:HookScript("OnShow", function() V.Refresh() end)
	return V
end

----------------------------------------------------------------------------------------------------
-- Pestana en el banco de la hermandad
----------------------------------------------------------------------------------------------------

local bankPanel, bankTab, bankView

local function BlizzardTabs()
	local F = GuildBankFrame
	local out = {}
	if F.Tabs then
		for _, t in ipairs(F.Tabs) do
			out[#out + 1] = t
		end
	else
		local i = 1
		while _G["GuildBankFrameTab" .. i] do
			out[#out + 1] = _G["GuildBankFrameTab" .. i]
			i = i + 1
		end
	end
	return out
end

local function ShowBankPanel(show)
	if not bankPanel then
		return
	end
	bankPanel:SetShown(show)
	if bankTab then
		if show then
			if PanelTemplates_SelectTab then
				PanelTemplates_SelectTab(bankTab)
				for _, t in ipairs(BlizzardTabs()) do
					PanelTemplates_DeselectTab(t)
				end
			end
		elseif PanelTemplates_DeselectTab then
			PanelTemplates_DeselectTab(bankTab)
			if PanelTemplates_UpdateTabs then
				pcall(PanelTemplates_UpdateTabs, GuildBankFrame)
			end
		end
	end
end

local function SetupBankFrame()
	local F = GuildBankFrame
	if not F or bankPanel then
		return
	end
	bankPanel = CreateFrame("Frame", "GuildEconomyBankPanel", F)
	bankPanel:SetPoint("TOPLEFT", F, "TOPLEFT", 10, -26)
	bankPanel:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", -10, 30)
	bankPanel:SetFrameLevel(F:GetFrameLevel() + 50)
	bankPanel:EnableMouse(true)
	W.Skin(bankPanel, W.COLORS.bg, { 0, 0, 0, 0.6 })
	local content = CreateFrame("Frame", nil, bankPanel)
	content:SetPoint("TOPLEFT", 8, -6)
	content:SetPoint("BOTTOMRIGHT", -8, 4)
	bankPanel:Hide()
	bankView = B.BuildView(content)

	local blizz = BlizzardTabs()
	local last = blizz[#blizz]
	if last then
		local ok, tab = pcall(CreateFrame, "Button", "GuildEconomyGuildBankTab", F, "PanelTabButtonTemplate")
		if ok and tab then
			bankTab = tab
			tab:SetText(G.ACCENT .. "Guild Economy|r")
			if PanelTemplates_TabResize then
				PanelTemplates_TabResize(tab, 0)
			end
			tab:SetPoint("LEFT", last, "RIGHT", 3, 0)
			PanelTemplates_DeselectTab(tab)
		end
		for _, t in ipairs(blizz) do
			t:HookScript("OnClick", function() ShowBankPanel(false) end)
		end
	end
	if not bankTab then
		bankTab = W.Button(F, "Guild Economy", 120, 22)
		bankTab:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", -10, 4)
	end
	bankTab:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		ShowBankPanel(not bankPanel:IsShown())
	end)
	F:HookScript("OnHide", function() ShowBankPanel(false) end)
end

if C_AddOns.IsAddOnLoaded("Blizzard_GuildBankUI") then
	SetupBankFrame()
elseif EventUtil and EventUtil.ContinueOnAddOnLoaded then
	EventUtil.ContinueOnAddOnLoaded("Blizzard_GuildBankUI", SetupBankFrame)
else
	G.On("ADDON_LOADED", function(name)
		if name == "Blizzard_GuildBankUI" then
			SetupBankFrame()
		end
	end)
end
G.Listen("BankOpened", function()
	C_Timer.After(0, SetupBankFrame)
end)
