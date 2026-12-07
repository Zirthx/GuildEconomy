-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Guild bank page of the Guild Economy window: gold in and out day by day, who gives, items and
-- every movement. The guild bank window only gets a button that opens it.

local _, G = ...
local L = G.L
local B, W = G.Bank, G.W

local format = string.format

local function ItemName(item)
	return (C_Item.GetItemNameByID(item)) or (L["item "] .. item)
end

local function ItemColored(item)
	local q = C_Item.GetItemQualityByID(item)
	local hex = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex or "|cffffffff"
	return hex .. ItemName(item) .. "|r"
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
----------------------------------------------------------------------------------------------------
-- "Bank" page: the gold that came in and went out each day, and below it who gives, which items
-- move and every single movement
----------------------------------------------------------------------------------------------------

local SECTIONS = { { "people", L["Who gives"] }, { "items", L["Items"] }, { "log", L["Movements"] } }
local PERIOD_CHOICES = { { 7, L["7 days"] }, { 30, L["30 days"] }, { 90, L["90 days"] }, { 0, L["All"] } }
local CHART_ALL_DAYS = 90
local ROW_H, NET_W, HALF_BAR = 34, 110, 110
local GAIN_RGB, LOSS_RGB, GOLD_RGB = { 0.25, 0.8, 0.35 }, { 0.85, 0.28, 0.25 }, { 1, 0.82, 0.25 }
local CARD_H, PERSON_H, STAT_W = 64, 56, 96
local SUGGEST_H, SUGGEST_MAX = 24, 8
local NAV = "Interface\\AddOns\\GuildEconomy\\Media\\Nav\\"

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

-- Rows of each section: { label, key (member) or item, gain, loss, net, sub, ref }
local function PeopleRows(A, search)
	local out = {}
	for _, p in pairs(A.people) do
		if p.nDep + p.nWd + p.nRep > 0 and (search == "" or p.name:lower():find(search, 1, true)) then
			out[#out + 1] = { key = p.name, gain = p.dep, loss = p.wd + p.rep, net = p.net, money = true, ref = p }
		end
	end
	table.sort(out, function(a, b)
		if a.net == b.net then
			return a.key < b.key
		end
		return a.net > b.net
	end)
	return out
end

local function ItemRows(A, search, byMember)
	local out = {}
	if byMember then
		for _, p in pairs(A.people) do
			if p.itx > 0 and (search == "" or p.name:lower():find(search, 1, true)) then
				out[#out + 1] = { key = p.name, gain = p.iin, loss = p.iout, net = p.inet, ref = p }
			end
		end
	else
		for _, it in pairs(A.items) do
			if search == "" or ItemName(it.item):lower():find(search, 1, true) then
				out[#out + 1] = { item = it.item, gain = it.qin, loss = it.qout, net = it.qnet, ref = it }
			end
		end
	end
	table.sort(out, function(a, b)
		local x, y = a.gain + a.loss, b.gain + b.loss
		if x == y then
			return tostring(a.key or a.item) < tostring(b.key or b.item)
		end
		return x > y
	end)
	return out
end

local function LogRows(g, V)
	local out = {}
	for _, e in ipairs(B.Activity(g, V.period, V.who, V.item)) do
		local r = e.r
		if V.search == "" or r.w:lower():find(V.search, 1, true)
			or (not e.money and ItemName(r.i):lower():find(V.search, 1, true)) then
			out[#out + 1] = { log = e }
		end
	end
	return out
end

local function MainMenu(owner, name)
	local g = B.Guild()
	W.Menu(owner, function(_, root)
		root:CreateTitle(name)
		root:CreateButton(L["Is an alt of..."], function()
			StaticPopup_Show("GUILDECONOMY_BANK_SET_MAIN", name, nil, name)
		end)
		if g then
			for _, alt in ipairs(B.AltsOf(g, name)) do
				root:CreateButton(L["Unlink "] .. alt, function() B.SetMain(g, alt, nil) end)
			end
			if g.mains[name] then
				root:CreateButton(L["Unlink from "] .. g.mains[name], function() B.SetMain(g, name, nil) end)
			end
		end
	end)
end

local function PersonTooltip(owner, p)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(G.Colored(p.name))
	GameTooltip:AddDoubleLine(L["Gold deposited"], G.Money(p.dep, true), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine(L["Gold withdrawn"], G.Money(p.wd, true), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine(L["Repairs"], G.Money(p.rep, true), 0.8, 0.8, 0.8, 1, 1, 1)
	GameTooltip:AddDoubleLine(L["Items deposited / withdrawn"], p.iin .. " / " .. p.iout, 0.8, 0.8, 0.8, 1, 1, 1)
	if p.first then
		GameTooltip:AddDoubleLine(L["First transaction"], G.DateShort(p.first), 0.8, 0.8, 0.8, 1, 1, 1)
	end
	local g = B.Guild()
	local alts = g and B.AltsOf(g, p.name) or {}
	if #alts > 0 then
		GameTooltip:AddLine(L["Alts: "] .. table.concat(alts, ", "), 0.6, 0.6, 0.6, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Click: their activity. Right-click: set their main character."], 0, 1, 0, true)
	GameTooltip:Show()
end

function B.BuildView(parent)
	local V = { section = "people", period = 30, search = "", who = nil, item = nil, itemsBy = "item" }

	------------------------------------------------------------------ top row: period, search, read
	local periodSeg = W.Segmented(parent, PERIOD_CHOICES, function(days)
		V.period = days
		V.Refresh()
	end)
	periodSeg:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
	periodSeg:Select(V.period)

	local read = W.GlyphButton(parent, NAV .. "ledger", 18, L["Scan the bank logs"],
		L["Reads the gold and item logs again. The guild bank must be open."])
	read:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
	read:SetScript("OnClick", function()
		if not B.QueryLogs() then
			G.Print(L["Open the guild bank to read its logs."])
		end
	end)

	local search = W.SearchBox(parent)
	search:SetWidth(190)
	search:SetPoint("RIGHT", read, "LEFT", -10, 0)
	search:SetAutoFocus(false)
	if search.Instructions then
		search.Instructions:SetText(L["Search..."])
	end
	local searchSoon = G.Debounce(0.3, function() V.Refresh() end)
	search:HookScript("OnTextChanged", function(self)
		V.search = (self:GetText() or ""):lower()
		searchSoon()
	end)

	------------------------------------------------------------------ summary cards
	-- the balance gets the wide card with a big gold figure; then what came in, went out, and the net
	local cards = {}
	local function Card(icon, rgb, wide)
		local c = CreateFrame("Frame", nil, parent)
		c:SetHeight(CARD_H)
		c:EnableMouse(true)
		W.Skin(c, W.COLORS.card, W.COLORS.cardBorder)
		c.iconBg = c:CreateTexture(nil, "BORDER")
		c.iconBg:SetSize(38, 38)
		c.iconBg:SetPoint("LEFT", 12, 0)
		c.iconBg:SetTexture(NAV .. "round")
		c.iconBg:SetVertexColor(rgb[1], rgb[2], rgb[3], 0.14)
		c.icon = c:CreateTexture(nil, "ARTWORK")
		c.icon:SetSize(20, 20)
		c.icon:SetPoint("CENTER", c.iconBg)
		c.icon:SetTexture(NAV .. icon)
		c.icon:SetVertexColor(rgb[1], rgb[2], rgb[3])
		c.value = W.Text(c, "GameFontHighlightLarge")
		c.value:SetPoint("TOPLEFT", c.iconBg, "TOPRIGHT", 10, wide and 4 or 1)
		c.value:SetPoint("RIGHT", c, "RIGHT", -10, 0)
		c.value:SetWordWrap(false)
		if wide then
			local font = GameFontHighlightLarge:GetFont()
			if font then
				c.value:SetFont(font, 22, "")
			end
		end
		c.label = W.Text(c, "GameFontDisableSmall")
		c.label:SetPoint("BOTTOMLEFT", c.iconBg, "BOTTOMRIGHT", 10, wide and -3 or 1)
		c.label:SetPoint("RIGHT", c, "RIGHT", -10, 0)
		c.label:SetWordWrap(false)
		c.wide = wide
		cards[#cards + 1] = c
		return c
	end
	local balanceCard = Card("bank", GOLD_RGB, true)
	local inCard = Card("inbox", GAIN_RGB)
	local outCard = Card("outbox", LOSS_RGB)
	local netCard = Card("trend", G.ACCENT_RGB)
	balanceCard:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(L["Bank balance"])
		local g = B.Guild(false)
		if g and g.balance then
			GameTooltip:AddLine(G.Money(g.balance, true), 1, 1, 1)
			GameTooltip:AddLine(format(L["Read %s, the last time the bank was opened."], G.Ago(g.balanceT)), 0.7, 0.7, 0.7, true)
		else
			GameTooltip:AddLine(L["Open the guild bank once to read it."], 0.7, 0.7, 0.7, true)
		end
		GameTooltip:Show()
	end)
	balanceCard:SetScript("OnLeave", GameTooltip_Hide)

	------------------------------------------------------------------ chart
	local chart = W.Panel(parent)
	chart:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(34 + CARD_H + 10))
	chart:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
	chart:SetHeight(150)
	chart.caption = W.Caption(chart)
	chart.caption:SetPoint("TOPLEFT", 14, -12)
	-- legend: two small squares, top right
	local function Legend(rgb, text, anchor)
		local label = W.Text(chart, "GameFontDisableSmall", "RIGHT")
		if anchor then
			label:SetPoint("RIGHT", anchor, "LEFT", -14, 0)
		else
			label:SetPoint("TOPRIGHT", -14, -13)
		end
		label:SetText(text)
		local sq = W.Solid(chart, "ARTWORK", { rgb[1], rgb[2], rgb[3], 0.85 })
		sq:SetSize(8, 8)
		sq:SetPoint("RIGHT", label, "LEFT", -5, 0)
		return sq
	end
	Legend(GAIN_RGB, L["Came in"], Legend(LOSS_RGB, L["Went out"]))
	chart.area = CreateFrame("Frame", nil, chart)
	chart.area:SetPoint("TOPLEFT", chart, "TOPLEFT", 14, -36)
	chart.area:SetPoint("BOTTOMRIGHT", chart, "BOTTOMRIGHT", -14, 24)
	-- faint guide lines at the top and bottom of the bars, and the zero line
	chart.guides = {}
	for i = 1, 2 do
		local line = W.Solid(chart.area, "BACKGROUND", { 1, 1, 1, 0.04 })
		line:SetHeight(1)
		line:SetPoint("LEFT")
		line:SetPoint("RIGHT")
		chart.guides[i] = line
	end
	chart.guides[1]:SetPoint("TOP")
	chart.guides[2]:SetPoint("BOTTOM")
	chart.base = W.Solid(chart.area, "ARTWORK", { 1, 1, 1, 0.18 })
	chart.base:SetHeight(1)
	chart.from = W.Text(chart, "GameFontDisableSmall")
	chart.from:SetPoint("BOTTOMLEFT", 14, 8)
	chart.to = W.Text(chart, "GameFontDisableSmall", "RIGHT")
	chart.to:SetPoint("BOTTOMRIGHT", -14, 8)
	chart.bars = {}

	-- cards share the width (the balance one is wider); the chart shrinks a bit on short windows
	local function Layout()
		local w = parent:GetWidth() or 0
		if w <= 0 then
			return
		end
		local gap, units = 10, 0
		for _, c in ipairs(cards) do
			units = units + (c.wide and 1.5 or 1)
		end
		local unit = (w - gap * (#cards - 1)) / units
		local x = 0
		for _, c in ipairs(cards) do
			local cw = unit * (c.wide and 1.5 or 1)
			c:ClearAllPoints()
			c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -34)
			c:SetWidth(cw)
			x = x + cw + gap
		end
		local h = parent:GetHeight() or 0
		chart:SetHeight(math.max(110, math.min(170, (h - 34 - CARD_H) * 0.36)))
	end
	parent:HookScript("OnSizeChanged", Layout)

	local function DayBar(i)
		local bar = chart.bars[i]
		if bar then
			return bar
		end
		bar = CreateFrame("Frame", nil, chart.area)
		bar:EnableMouse(true)
		bar.gain = W.Solid(bar, "ARTWORK", { GAIN_RGB[1], GAIN_RGB[2], GAIN_RGB[3], 0.85 })
		bar.loss = W.Solid(bar, "ARTWORK", { LOSS_RGB[1], LOSS_RGB[2], LOSS_RGB[3], 0.85 })
		bar.hl = W.Solid(bar, "BACKGROUND", { 1, 1, 1, 0.05 })
		bar.hl:SetAllPoints()
		bar.hl:Hide()
		bar:SetScript("OnEnter", function(self)
			self.hl:Show()
			local d = self.day
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(date(L["%m/%d/%Y"], d.day))
			GameTooltip:AddDoubleLine(L["Came in"], G.Money(d.gain), 0.8, 0.8, 0.8, 0.4, 1, 0.4)
			GameTooltip:AddDoubleLine(L["Went out"], G.Money(d.loss), 0.8, 0.8, 0.8, 1, 0.45, 0.4)
			GameTooltip:AddDoubleLine(L["Movements"], tostring(d.n), 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:Show()
		end)
		bar:SetScript("OnLeave", function(self)
			self.hl:Hide()
			GameTooltip:Hide()
		end)
		chart.bars[i] = bar
		return bar
	end

	local function DrawChart(g)
		local days = V.period > 0 and V.period or CHART_ALL_DAYS
		local flow = B.DailyFlow(g, days, V.who)
		local w, h = chart.area:GetWidth() or 0, chart.area:GetHeight() or 0
		if w <= 0 or h <= 0 then
			return
		end
		local top = 1
		local gain, loss = 0, 0
		for _, d in ipairs(flow) do
			top = math.max(top, d.gain, d.loss)
			gain, loss = gain + d.gain, loss + d.loss
		end
		-- the line sits a bit below the middle: usually more comes in than goes out
		local upH, downH = h * 0.58, h * 0.42
		chart.base:ClearAllPoints()
		chart.base:SetPoint("TOPLEFT", chart.area, "TOPLEFT", 0, -upH)
		chart.base:SetPoint("TOPRIGHT", chart.area, "TOPRIGHT", 0, -upH)
		local step = w / days
		local gap = step > 6 and 2 or (step > 3 and 1 or 0)
		for i, d in ipairs(flow) do
			local bar = DayBar(i)
			bar.day = d
			bar:ClearAllPoints()
			bar:SetPoint("TOPLEFT", chart.area, "TOPLEFT", (i - 1) * step, 0)
			bar:SetSize(math.max(1, step), h)
			local gh, lh = upH * d.gain / top, downH * d.loss / top
			bar.gain:ClearAllPoints()
			bar.gain:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", gap / 2, -upH)
			bar.gain:SetSize(math.max(1, step - gap), math.max(1, gh))
			bar.gain:SetShown(d.gain > 0)
			bar.loss:ClearAllPoints()
			bar.loss:SetPoint("TOPLEFT", bar, "TOPLEFT", gap / 2, -upH - 1)
			bar.loss:SetSize(math.max(1, step - gap), math.max(1, lh))
			bar.loss:SetShown(d.loss > 0)
			bar:Show()
		end
		for i = #flow + 1, #chart.bars do
			chart.bars[i]:Hide()
		end
		chart.caption:Set(V.period > 0 and L["Gold in and out, day by day"]
			or format(L["Gold in and out, day by day (last %d days)"], CHART_ALL_DAYS))
		if V.who then
			-- following one member: their name after the title
			chart.caption:Set(chart.caption:GetText() .. G.GREY .. "  ·  |r" .. G.Colored(V.who))
		end
		if flow[1] then
			chart.from:SetText(date(L["%m/%d"], flow[1].day))
			chart.to:SetText(L["today"])
		end
	end
	chart.area:SetScript("OnSizeChanged", function()
		local g = B.Guild(false)
		if g and parent:IsVisible() then
			DrawChart(g)
		end
	end)

	------------------------------------------------------------------ member card
	-- Shown while the page follows one member (picked in the list or in the search): who they are
	-- and what they did with the bank in the period
	local person = W.Panel(parent)
	person:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -10)
	person:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
	person:SetHeight(PERSON_H)
	person:Hide()
	person.face = W.Avatar(person, 34, true)
	person.face:SetPoint("LEFT", 14, 0)
	person.name = W.Text(person, "GameFontHighlightLarge")
	person.name:SetPoint("TOPLEFT", person.face, "TOPRIGHT", 10, 0)
	person.name:SetWordWrap(false)
	person.sub = W.Text(person, "GameFontDisableSmall")
	person.sub:SetPoint("BOTTOMLEFT", person.face, "BOTTOMRIGHT", 10, 0)
	person.sub:SetWordWrap(false)
	person.close = W.GlyphButton(person, NAV .. "close", 10, L["Back to the whole guild"])
	person.close:SetPoint("TOPRIGHT", -4, -4)
	person.close:SetScript("OnClick", function()
		V.who = nil
		V.Refresh()
	end)
	-- figures from right to left: value on top, what it is under it
	person.stats = {}
	local prevStat
	for i, label in ipairs({ L["Last movement"], L["Items in / out"], L["Repairs"], L["Gold withdrawn"], L["Gold deposited"] }) do
		local s = CreateFrame("Frame", nil, person)
		s:SetSize(STAT_W, 34)
		if prevStat then
			s:SetPoint("RIGHT", prevStat, "LEFT", -8, 0)
		else
			s:SetPoint("RIGHT", person, "RIGHT", -28, 0)
		end
		s.value = W.Text(s, "GameFontHighlight", "RIGHT")
		s.value:SetPoint("TOPRIGHT")
		s.value:SetPoint("LEFT")
		s.value:SetWordWrap(false)
		s.label = W.Text(s, "GameFontDisableSmall", "RIGHT")
		s.label:SetPoint("BOTTOMRIGHT")
		s.label:SetPoint("LEFT")
		s.label:SetWordWrap(false)
		s.label:SetText(label)
		person.stats[i] = s
		prevStat = s
	end
	person.name:SetPoint("RIGHT", prevStat, "LEFT", -10, 0)
	person.sub:SetPoint("RIGHT", prevStat, "LEFT", -10, 0)

	local function PaintPerson(g, A)
		local who = V.who
		person:SetShown(who ~= nil)
		if not who then
			return
		end
		local p = A and A.people[who]
		local r = G.roster[who]
		person.face:SetMember(who, G.IsOnline(who))
		person.name:SetText(G.Colored(who))
		local parts = {}
		if r and r.rankName then
			parts[#parts + 1] = r.rankName
		end
		parts[#parts + 1] = G.IsOnline(who) and (G.GREEN .. L["online"] .. "|r") or L["offline"]
		local alts = B.AltsOf(g, who)
		if #alts > 0 then
			parts[#parts + 1] = L["Alts: "] .. table.concat(alts, ", ")
		end
		person.sub:SetText(table.concat(parts, "  ·  "))
		local S = person.stats
		S[5].value:SetText(p and p.dep > 0 and (G.GREEN .. G.Money(p.dep) .. "|r") or (G.GREY .. "0|r"))
		S[4].value:SetText(p and p.wd > 0 and (G.RED .. G.Money(p.wd) .. "|r") or (G.GREY .. "0|r"))
		S[3].value:SetText(p and p.rep > 0 and (G.ORANGE .. G.Money(p.rep) .. "|r") or (G.GREY .. "0|r"))
		S[2].value:SetText(p and (p.iin .. G.GREY .. " / |r" .. p.iout) or (G.GREY .. "0 / 0|r"))
		S[1].value:SetText(p and p.last > 0 and G.Ago(p.last) or (G.GREY .. "-|r"))
	end

	-- whatever goes under the chart (or under the member card) hangs from here
	local sectionsTop = CreateFrame("Frame", nil, parent)
	sectionsTop:SetHeight(1)
	local function PlaceSections()
		sectionsTop:ClearAllPoints()
		local above = person:IsShown() and person or chart
		sectionsTop:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, 0)
		sectionsTop:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
	end

	------------------------------------------------------------------ member search suggestions
	-- Typing in the search lists the members with bank history whose name matches; clicking one
	-- follows them (chart, cards, member card and their movements)
	local suggest = CreateFrame("Frame", nil, parent)
	suggest:SetFrameStrata("DIALOG")
	W.Skin(suggest, { 0.06, 0.065, 0.075, 0.98 }, W.COLORS.border)
	suggest:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -2)
	suggest:SetPoint("TOPRIGHT", search, "BOTTOMRIGHT", 0, -2)
	suggest:Hide()
	suggest.rows = {}

	local function Follow(name)
		V.who, V.item, V.section = name, nil, "log"
		suggest:Hide()
		search:SetText("")
		search:ClearFocus()
		V.Refresh()
	end

	local function SuggestRow(i)
		local b = suggest.rows[i]
		if b then
			return b
		end
		b = CreateFrame("Button", nil, suggest)
		b:SetHeight(SUGGEST_H)
		b:SetPoint("TOPLEFT", 1, -1 - (i - 1) * SUGGEST_H)
		b:SetPoint("RIGHT", -1, 0)
		W.Solid(b, "HIGHLIGHT", { G.ACCENT_RGB[1], G.ACCENT_RGB[2], G.ACCENT_RGB[3], 0.15 }):SetAllPoints()
		b.face = W.Avatar(b, 18)
		b.face:SetPoint("LEFT", 6, 0)
		b.name = W.Text(b, "GameFontHighlightSmall")
		b.name:SetPoint("LEFT", b.face, "RIGHT", 6, 0)
		b.net = W.Text(b, "GameFontDisableSmall", "RIGHT")
		b.net:SetPoint("RIGHT", -6, 0)
		b:SetScript("OnClick", function(self) Follow(self.key) end)
		suggest.rows[i] = b
		return b
	end

	local function RefreshSuggest()
		local text = strtrim(search:GetText() or ""):lower()
		local g = B.Guild(false)
		if #text < 2 or not g or not search:HasFocus() then
			suggest:Hide()
			return
		end
		local found = {}
		for _, p in pairs(B.Aggregate(g, 0).people) do
			if p.name ~= "" and p.name:lower():find(text, 1, true) then
				found[#found + 1] = p
			end
		end
		-- names that start with the text first, then the biggest givers
		table.sort(found, function(a, b)
			local sa, sb = a.name:lower():sub(1, #text) == text, b.name:lower():sub(1, #text) == text
			if sa ~= sb then
				return sa
			end
			return a.dep > b.dep
		end)
		local n = math.min(#found, SUGGEST_MAX)
		for i = 1, n do
			local b, p = SuggestRow(i), found[i]
			b.key = p.name
			b.face:SetMember(p.name, G.IsOnline(p.name))
			b.name:SetText(G.Colored(p.name))
			b.net:SetText(Net(p.net, true))
			b:Show()
		end
		for i = n + 1, #suggest.rows do
			suggest.rows[i]:Hide()
		end
		if n == 0 then
			local b = SuggestRow(1)
			b.key = nil
			b.face:Hide()
			b.name:SetText(G.GREY .. L["No member with that name in the bank history."] .. "|r")
			b.net:SetText("")
			b:Show()
			b:SetScript("OnClick", nil)
			n = 1
		else
			local b = suggest.rows[1]
			b.face:Show()
			b:SetScript("OnClick", function(self) Follow(self.key) end)
		end
		suggest:SetHeight(n * SUGGEST_H + 2)
		suggest:Show()
	end
	search:HookScript("OnTextChanged", RefreshSuggest)
	search:HookScript("OnEditFocusGained", RefreshSuggest)
	-- after a short moment, so a click on a suggestion still lands
	search:HookScript("OnEditFocusLost", function()
		C_Timer.After(0.2, function()
			if not search:HasFocus() then
				suggest:Hide()
			end
		end)
	end)
	search:HookScript("OnEnterPressed", function()
		local first = suggest:IsShown() and suggest.rows[1]
		if first and first.key then
			Follow(first.key)
		end
	end)
	parent:HookScript("OnHide", function() suggest:Hide() end)

	------------------------------------------------------------------ sections and list
	local sectionSeg = W.Segmented(parent, SECTIONS, function(key)
		V.section, V.who, V.item = key, nil, nil
		V.Refresh()
	end)
	sectionSeg:SetPoint("TOPLEFT", sectionsTop, "BOTTOMLEFT", 0, -12)

	local filterChip = W.Chip(parent, "", nil, 24)
	filterChip:SetPoint("LEFT", sectionSeg.chips[#sectionSeg.chips], "RIGHT", 14, 0)
	filterChip:SetScript("OnClick", function()
		V.who, V.item = nil, nil
		V.Refresh()
	end)
	filterChip:Hide()

	local bySeg = W.Segmented(parent, { { "item", L["By item"] }, { "member", L["By member"] } }, function(key)
		V.itemsBy = key
		V.Refresh()
	end)
	bySeg:SetPoint("TOPLEFT", sectionsTop, "BOTTOMRIGHT", -bySeg:Width(), -12)

	local box = W.Panel(parent)
	box:SetPoint("TOPLEFT", sectionsTop, "BOTTOMLEFT", 0, -46)
	box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 18)

	local function SetupRow(b)
		if b.geBank then
			return
		end
		b.geBank = true
		b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		b:SetScript("OnLeave", GameTooltip_Hide)
		W.Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.05 }):SetAllPoints()
		b.rank = W.Text(b, "GameFontNormal", "CENTER")
		b.rank:SetPoint("LEFT", 4, 0)
		b.rank:SetWidth(24)
		b.face = W.Avatar(b, 22)
		b.face:SetPoint("LEFT", 32, 0)
		b.slot = W.Slot(b, 24)
		b.slot:SetPoint("LEFT", 32, 0)
		b.name = W.Text(b, "GameFontHighlight")
		b.name:SetWordWrap(false)
		b.sub = W.Text(b, "GameFontDisableSmall")
		b.sub:SetWordWrap(false)
		b.right = W.Text(b, "GameFontHighlight", "RIGHT")
		b.right:SetPoint("RIGHT", -10, 0)
		b.right:SetWidth(NET_W + 60)
		b.mid = W.Solid(b, "ARTWORK", { 1, 1, 1, 0.2 })
		b.mid:SetSize(1, 22)
		b.mid:SetPoint("CENTER", b, "RIGHT", -(NET_W + 16 + HALF_BAR), 0)
		b.gain = W.Solid(b, "ARTWORK", { GAIN_RGB[1], GAIN_RGB[2], GAIN_RGB[3], 0.8 })
		b.gain:SetHeight(12)
		b.gain:SetPoint("LEFT", b.mid, "CENTER", 0, 0)
		b.loss = W.Solid(b, "ARTWORK", { LOSS_RGB[1], LOSS_RGB[2], LOSS_RGB[3], 0.8 })
		b.loss:SetHeight(12)
		b.loss:SetPoint("RIGHT", b.mid, "CENTER", 0, 0)
	end

	local function InitFlowRow(b, e)
		local isPerson = e.key ~= nil
		b.rank:SetText(e.rank and ((e.rank <= 3 and G.GOLD or G.GREY) .. e.rank .. "|r") or "")
		b.face:SetShown(isPerson)
		b.slot:SetShown(not isPerson)
		if isPerson then
			b.face:SetMember(e.key, G.IsOnline(e.key))
		else
			b.slot:Set(C_Item.GetItemIconByID(e.item) or 134400, e.item)
		end
		local anchor = isPerson and b.face or b.slot
		b.name:ClearAllPoints()
		b.name:SetPoint("LEFT", anchor, "RIGHT", 10, 0)
		b.name:SetPoint("RIGHT", b.mid, "LEFT", -HALF_BAR - 10, 0)
		local label = isPerson and G.Colored(e.key) or ItemColored(e.item)
		if isPerson then
			local g = B.Guild()
			local alts = g and B.AltsOf(g, e.key) or {}
			if #alts > 0 then
				label = label .. "  " .. G.GREY .. format(#alts == 1 and L["+%d alt"] or L["+%d alts"], #alts) .. "|r"
			end
		end
		b.name:SetText(label)
		b.sub:Hide()
		b.mid:Show()
		local top = math.max(1, V.flowMax or 1)
		b.gain:SetWidth(math.max(1, HALF_BAR * e.gain / top))
		b.gain:SetShown(e.gain > 0)
		b.loss:SetWidth(math.max(1, HALF_BAR * e.loss / top))
		b.loss:SetShown(e.loss > 0)
		b.right:SetText(Net(e.net, e.money))
		b:SetScript("OnClick", function(_, button)
			if not isPerson then
				if IsModifiedClick("CHATLINK") then
					local _, link = C_Item.GetItemInfo(e.item)
					return W.InsertLink(link)
				end
				V.section, V.item, V.who = "log", e.item, nil
				return V.Refresh()
			end
			if button == "RightButton" then
				return MainMenu(b, e.key)
			end
			V.section, V.who, V.item = "log", e.key, nil
			V.Refresh()
		end)
		b:SetScript("OnEnter", function(self)
			if isPerson then
				return PersonTooltip(self, e.ref)
			end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(e.item)
			GameTooltip:AddLine(" ")
			GameTooltip:AddDoubleLine(L["In"], G.Thousands(e.gain), 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:AddDoubleLine(L["Out"], G.Thousands(e.loss), 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:AddLine(L["Click: see its transactions."], 0, 1, 0)
			GameTooltip:Show()
		end)
	end

	local function InitLogRow(b, e)
		local r = e.log.r
		b.rank:SetText("")
		b.mid:Hide()
		b.gain:Hide()
		b.loss:Hide()
		-- who did it, with their class face (as in "Who gives"); the item goes with its icon on the right
		local person = r.w ~= ""
		b.face:SetShown(person)
		b.slot:SetShown(not person)
		if person then
			b.face:SetMember(r.w, G.IsOnline(r.w))
		else
			b.slot:Set(133784)
		end
		local anchor = person and b.face or b.slot
		b.name:ClearAllPoints()
		b.name:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 10, 3)
		b.name:SetPoint("RIGHT", b.right, "LEFT", -10, 0)
		b.name:SetText((person and G.Colored(r.w) or (G.GREY .. L["guild|r"])) .. "  " .. ActionText(e.log))
		b.sub:ClearAllPoints()
		b.sub:SetPoint("BOTTOMLEFT", anchor, "BOTTOMRIGHT", 10, -3)
		b.sub:SetText(date(L["%m/%d/%y %H:00"], r.t) .. "  ·  " .. G.Ago(r.t))
		b.sub:Show()
		b.right:SetText(e.log.money and ActivityDetail(e.log)
			or W.IconText(C_Item.GetItemIconByID(r.i), ActivityDetail(e.log), 16))
		b:SetScript("OnClick", function()
			if not e.log.money and IsModifiedClick("CHATLINK") then
				local _, link = C_Item.GetItemInfo(r.i)
				W.InsertLink(link)
			end
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if not e.log.money then
				GameTooltip:SetItemByID(r.i)
				GameTooltip:AddLine(" ")
			end
			GameTooltip:AddDoubleLine(L["Approximate date"], G.DateTime(r.t), 0.8, 0.8, 0.8, 1, 1, 1)
			GameTooltip:Show()
		end)
	end

	local list = W.List(box, ROW_H, function(b, e)
		SetupRow(b)
		if e.log then
			InitLogRow(b, e)
		else
			InitFlowRow(b, e)
		end
	end, -4)

	local status = W.Text(parent, "GameFontDisableSmall")
	status:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 2, 2)
	status:SetPoint("RIGHT", parent, "RIGHT", -2, 0)
	status:SetWordWrap(false)

	------------------------------------------------------------------ refresh
	local function PaintCards(g, A)
		local span = V.period > 0 and format(L["last %d days"], V.period) or L["all the history"]
		if g and g.balance then
			balanceCard.value:SetText(G.GOLD .. G.MoneyBig(g.balance) .. "|r")
			balanceCard.label:SetText(L["Bank balance"] .. G.GREY .. "  ·  " .. G.Ago(g.balanceT) .. "|r")
		else
			balanceCard.value:SetText(G.GREY .. "-|r")
			balanceCard.label:SetText(L["Bank balance"] .. G.GREY .. "  ·  " .. L["not read yet"] .. "|r")
		end
		-- the whole guild, or only the member picked in the list (V.who)
		local gain, loss = 0, 0
		if A and V.who then
			local p = A.people[V.who]
			if p then
				gain, loss = p.dep, p.wd + p.rep
			end
			span = G.Colored(V.who) .. G.GREY .. "  ·  " .. span
		elseif A then
			gain, loss = A.dep + A.income, A.wd + A.rep + A.costs
		end
		inCard.value:SetText(gain > 0 and (G.GREEN .. "+" .. G.Money(gain) .. "|r") or (G.GREY .. "0|r"))
		inCard.label:SetText(L["Came in"] .. G.GREY .. "  ·  " .. span .. "|r")
		outCard.value:SetText(loss > 0 and (G.RED .. "-" .. G.Money(loss) .. "|r") or (G.GREY .. "0|r"))
		outCard.label:SetText(L["Went out"] .. G.GREY .. "  ·  " .. span .. "|r")
		netCard.value:SetText(Net(gain - loss, true))
		netCard.label:SetText(L["Net"] .. G.GREY .. "  ·  " .. span .. "|r")
		-- a tinted edge says the cards follow one member
		for _, c in ipairs({ inCard, outCard, netCard }) do
			local col = V.who and { G.ACCENT_RGB[1], G.ACCENT_RGB[2], G.ACCENT_RGB[3], 0.45 } or W.COLORS.cardBorder
			for _, edge in ipairs(c.skinEdges) do
				edge:SetColorTexture(col[1], col[2], col[3], col[4] or 1)
			end
		end
	end

	function V.Refresh()
		if not parent:IsVisible() then
			return
		end
		Layout()
		periodSeg:Select(V.period)
		sectionSeg:Select(V.section)
		bySeg:Select(V.itemsBy)
		local canRead = B.IsOpen() and not B.IsReading()
		read:SetEnabled(canRead)
		read.icon:SetDesaturated(not canRead)
		read.icon:SetAlpha(canRead and 1 or 0.4)

		local g = B.Guild(false)
		if not g then
			chart:Hide()
			PaintCards(nil)
			person:Hide()
			PlaceSections()
			bySeg.first:Hide()
			filterChip:Hide()
			list:Fill({}, IsInGuild()
				and L["No history yet.\n\nOpen the guild bank to read its logs, or wait for another member with Guild Economy to share theirs."]
				or L["You are not in a guild."])
			status:SetText("")
			if parent.SetInfo then
				parent:SetInfo("")
			end
			return
		end
		chart:Show()
		DrawChart(g)
		local A = B.Aggregate(g, V.period)
		PaintCards(g, A)
		PaintPerson(g, A)
		PlaceSections()
		local rows
		if V.section == "people" then
			rows = PeopleRows(A, V.search)
		elseif V.section == "items" then
			rows = ItemRows(A, V.search, V.itemsBy == "member")
		else
			rows = LogRows(g, V)
		end
		V.flowMax = 1
		for i, e in ipairs(rows) do
			if not e.log then
				e.rank = (V.section == "people") and i or nil
				V.flowMax = math.max(V.flowMax, e.gain, e.loss)
			end
		end
		for _, chip in ipairs(bySeg.chips) do
			chip:SetShown(V.section == "items")
		end
		local filter
		if V.who then
			filter = format(L["Movements of %s"], G.Colored(V.who))
		elseif V.item then
			filter = format(L["Movements of %s"], ItemColored(V.item))
		end
		if filter then
			filterChip:SetLabel(filter .. "   " .. G.RED .. "x|r")
			filterChip:Show()
		else
			filterChip:Hide()
		end
		list:Fill(rows, L["No transactions in this period."], true)

		local first = B.FirstTime(g)
		local parts = { format(L["%s records saved"], G.Thousands(B.Count(g))) }
		if first then
			parts[#parts + 1] = L["since "] .. G.DateShort(first)
		end
		if B.received and B.received > 0 then
			parts[#parts + 1] = format(L["%d received from the guild this session"], B.received)
		end
		status:SetText(table.concat(parts, " · "))
		if parent.SetInfo then
			parent:SetInfo(g.balance and (L["Balance "] .. G.Money(g.balance)) or L["Gold and items of the guild bank"])
		end
	end

	local refreshSoon = G.Debounce(0.3, V.Refresh)
	G.Listen("BankChanged", refreshSoon)
	G.Listen("BankScanState", refreshSoon)
	G.Listen("RosterChanged", function()
		if parent:IsVisible() then
			refreshSoon()
		end
	end)
	parent:HookScript("OnShow", function() V.Refresh() end)
	return V
end

----------------------------------------------------------------------------------------------------
-- Button on the guild bank window: opens the Bank page of Guild Economy
----------------------------------------------------------------------------------------------------

local bankButton

local function SetupBankFrame()
	local F = GuildBankFrame
	if not F or bankButton then
		return
	end
	bankButton = W.IconButton(F, { W.LOGO }, 34, "Guild Economy",
		L["Gold and items that came in and went out of the bank, day by day, and who gives the most."])
	bankButton.icon:SetTexCoord(0, 1, 0, 1)
	bankButton:SetPoint("TOPLEFT", F, "TOPRIGHT", 4, -50)
	bankButton:SetFrameLevel(F:GetFrameLevel() + 10)
	bankButton:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		if G.Prof.UI and G.Prof.UI.OpenLarge then
			G.Prof.UI.OpenLarge("bank")
		end
	end)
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
