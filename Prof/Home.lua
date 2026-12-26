-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- "Home" page: what is waiting for me (orders to accept, craft or hand over, cooldowns ready),
-- each with the button that does it, and next to it how the guild is doing right now.

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W

local format = string.format

local home = {}
local TASK_H, FEED_H = 56, 36

----------------------------------------------------------------------------------------------------
-- Member card: the tooltip of a class portrait (who it is and what professions they have)
----------------------------------------------------------------------------------------------------

function P.MemberCard(owner, key, hint)
	if not key then
		return
	end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(P.Colored(key))
	local r = G.roster[key]
	local cls = G.ClassOf(key)
	local className = cls and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[cls]
	if className or (r and r.rankName) then
		GameTooltip:AddLine(table.concat({ className or "", r and r.rankName or "" }, (className and r and r.rankName) and "  ·  " or ""), 0.75, 0.75, 0.75)
	end
	local online = P.OnlineChar(key)
	if online == key then
		GameTooltip:AddLine(L["online"], 0.25, 1, 0.25)
	elseif online then
		GameTooltip:AddLine(L["Online on "] .. P.Colored(online), 0.25, 1, 0.25)
	else
		GameTooltip:AddLine(L["Offline"], 0.6, 0.6, 0.6)
	end
	local m = P.Member(key)
	local profs = {}
	for skill, p in pairs(m and m.profs or {}) do
		profs[#profs + 1] = { name = P.ProfName(skill, p.name), p = p }
	end
	table.sort(profs, function(a, b) return a.name < b.name end)
	if #profs > 0 then
		GameTooltip:AddLine(" ")
		for _, e in ipairs(profs) do
			GameTooltip:AddDoubleLine(W.IconText(e.p.icon, e.name), format("%d / %d", e.p.rank or 0, e.p.max or 0), 1, 0.82, 0, 1, 1, 1)
			local spec = P.SpecText(e.p)
			if spec then
				GameTooltip:AddLine("    " .. spec, 0.7, 0.7, 0.7, true)
			end
		end
	else
		GameTooltip:AddLine(L["No professions known."], 0.6, 0.6, 0.6)
	end
	if m and not m.addon then
		GameTooltip:AddLine(L["Without Guild Economy we only see their skill level, not their recipes."], 1, 0.6, 0.2, true)
	end
	local alts = P.AltsOf(key)
	if #alts > 0 then
		GameTooltip:AddLine(L["Alts: "] .. table.concat(alts, ", "), 0.6, 0.6, 0.6, true)
	end
	if hint then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(hint, 0, 1, 0, true)
	end
	GameTooltip:Show()
end
W.MemberTooltip = P.MemberCard

----------------------------------------------------------------------------------------------------
-- Tasks
----------------------------------------------------------------------------------------------------

local function Short(key)
	return G.ClassHex(key) .. (key:match("^(%S+)") or key) .. "|r"
end

local function Go(page)
	return function()
		if P.UI and P.UI.ShowPage then
			P.UI.ShowPage(page)
		end
	end
end

local function MissingMaterials(o)
	local crafts, missing = P.CraftsFor(o), 0
	for _, r in ipairs(P.Reagents(o.rid)) do
		if (C_Item.GetItemCount(r.item, true) or 0) < r.qty * crafts then
			missing = missing + 1
		end
	end
	return missing
end

local function HasCrafted(o)
	local item = P.RecipeOutput(o.rid)
	return item > 0 and (C_Item.GetItemCount(item) or 0) >= (o.qty or 1)
end

-- Everything I have to do: { icon, item, title, sub, button, action, primary, order, t }
local function Tasks()
	local out = {}
	for _, o in pairs(P.Orders()) do
		if P.OrderActive(o) and not o.ignored and P.OrderLive(o) then
			local customer = P.IsCustomer(o)
			local crafter = not customer and P.IsCrafter(o)
			local task
			if crafter and o.status == "o" then
				task = {
					title = format(L["New order: %s"], P.OrderLabel(o)),
					sub = format(L["From %s"], Short(o.customer)) .. (o.note and (G.GREY .. "  ·  \"" .. o.note .. "\"|r") or ""),
					button = L["Accept"], primary = true, action = function() P.SetOrderStatus(o, "a") end,
				}
			elseif crafter and o.status == "a" and HasCrafted(o) then
				local online = P.OnlineChar(o.customer)
				task = {
					title = format(L["Hand over %s to %s"], P.OrderLabel(o), Short(o.customer)),
					sub = (online and (G.GREEN .. L["online now"] .. "|r") or (G.GREY .. L["offline"] .. "|r"))
						.. G.GREY .. "  ·  " .. L["by mail or in a trade"] .. "|r",
					button = online and L["Whisper"] or L["See order"], primary = online ~= nil,
					action = online and function() W.Whisper(online) end or Go("orders"),
				}
			elseif crafter and o.status == "a" then
				local ready = o.mats or MissingMaterials(o) == 0
				task = {
					title = format(L["Craft %s"], P.OrderLabel(o)),
					sub = format(L["Order from %s"], Short(o.customer)) .. G.GREY .. "  ·  |r"
						.. (o.mats and (G.GREY .. L["their materials"] .. "|r")
							or (ready and (G.GREEN .. L["you have the materials"] .. "|r") or (G.ORANGE .. L["you are missing materials"] .. "|r"))),
					button = L["Craft"], primary = true, action = function() P.CraftOrder(o) end,
				}
			elseif customer and o.status == "a" and o.mats then
				task = {
					title = format(L["Send the materials for %s"], P.OrderLabel(o)),
					sub = format(L["%s accepted it and is waiting for them"], Short(o.crafter)),
					button = L["See order"], action = Go("orders"),
				}
			end
			if task then
				task.icon, task.item, task.order, task.t = P.RecipeIcon(o.rid), P.RecipeOutput(o.rid), o, o.u or o.t or 0
				out[#out + 1] = task
			end
		end
	end
	for _, c in ipairs(P.ReadyCooldowns and P.ReadyCooldowns() or {}) do
		local here = G.IsMe(c.key)
		local name = c.kind == "transmute" and L["Transmute"] or P.CooldownName(c.id)
		out[#out + 1] = {
			icon = P.CooldownIcon(c.id), item = c.id < 0 and -c.id or nil, t = 0, cooldown = true,
			title = format(L["%s is ready"], name),
			sub = here and L["On this character"] or format(L["On your alt %s"], Short(c.key)),
			button = (here and c.id > 0) and L["Open recipe"] or nil,
			action = (here and c.id > 0) and function() P.OpenRecipe(c.id, nil, 1) end or nil,
		}
	end
	-- orders first (newest first), cooldowns after
	table.sort(out, function(a, b)
		if (a.cooldown == true) ~= (b.cooldown == true) then
			return not a.cooldown
		end
		return a.t > b.t
	end)
	return out
end

-- Same count as #Tasks(), without building the rows (texts, bag counts): the badge asks for it often
function P.HomeTaskCount()
	local n = 0
	for _, o in pairs(P.Orders()) do
		if P.OrderActive(o) and not o.ignored and P.OrderLive(o) then
			local customer = P.IsCustomer(o)
			local crafter = not customer and P.IsCrafter(o)
			if (crafter and (o.status == "o" or o.status == "a")) or (customer and o.status == "a" and o.mats) then
				n = n + 1
			end
		end
	end
	return n + (P.ReadyCooldownCount and P.ReadyCooldownCount() or 0)
end

local function SetupTask(b)
	if b.geTask then
		return
	end
	b.geTask = true
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnLeave", GameTooltip_Hide)
	local card = W.Solid(b, "BACKGROUND", { 1, 1, 1, 0.035 }, -7)
	card:SetPoint("TOPLEFT", 0, -3)
	card:SetPoint("BOTTOMRIGHT", 0, 3)
	local hl = W.Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.04 })
	hl:SetPoint("TOPLEFT", 0, -3)
	hl:SetPoint("BOTTOMRIGHT", 0, 3)
	b.slot = W.Slot(b, 32)
	b.slot:SetPoint("LEFT", 12, 0)
	b.main = W.Accent(W.Button(b, "", 120, 26))
	b.main:SetPoint("RIGHT", -12, 0)
	b.plain = W.Button(b, "", 120, 26)
	b.plain:SetPoint("RIGHT", -12, 0)
	b.title = W.Text(b, "GameFontHighlight")
	b.title:SetPoint("TOPLEFT", b.slot, "TOPRIGHT", 12, -1)
	b.title:SetPoint("RIGHT", b, "RIGHT", -144, 0)
	b.title:SetWordWrap(false)
	b.sub = W.Text(b, "GameFontDisableSmall")
	b.sub:SetPoint("BOTTOMLEFT", b.slot, "BOTTOMRIGHT", 12, 1)
	b.sub:SetPoint("RIGHT", b, "RIGHT", -144, 0)
	b.sub:SetWordWrap(false)
end

local function InitTask(b, t)
	SetupTask(b)
	b.slot:Set(t.icon, t.item)
	b.title:SetText(t.title)
	b.sub:SetText(t.sub or "")
	b.main:Hide()
	b.plain:Hide()
	if t.button and t.action then
		local btn = t.primary and b.main or b.plain
		btn:SetText(t.button)
		btn:SetScript("OnClick", t.action)
		btn:Show()
	end
	b:SetScript("OnClick", function()
		Go(t.cooldown and "cds" or "orders")()
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(t.title, 1, 1, 1, true)
		if t.order and t.order.note then
			GameTooltip:AddLine("\"" .. t.order.note .. "\"", 0.8, 0.8, 0.8, true)
		end
		GameTooltip:AddLine(t.cooldown and L["Click: see every cooldown."] or L["Click: see it on the order board."], 0, 1, 0)
		GameTooltip:Show()
	end)
end

----------------------------------------------------------------------------------------------------
-- The guild right now: who is online, the bank this week, recent activity
----------------------------------------------------------------------------------------------------

-- Order of the icons: the crafting professions, then first aid and cooking, then gathering.
-- Any other profession goes after them, by name.
local PROF_ORDER = {
	[171] = 1, -- alchemy
	[164] = 2, -- blacksmithing
	[333] = 3, -- enchanting
	[202] = 4, -- engineering
	[165] = 5, -- leatherworking
	[197] = 6, -- tailoring
	[129] = 7, -- first aid
	[185] = 8, -- cooking
	[182] = 9, -- herbalism
	[186] = 10, -- mining
	[393] = 11, -- skinning
	[356] = 12, -- fishing
}

-- Same order everywhere a list of professions is shown (Home icons, Crafting chips)
function P.CompareProfessions(skillA, nameA, skillB, nameB)
	local x, y = PROF_ORDER[skillA] or 99, PROF_ORDER[skillB] or 99
	if x ~= y then
		return x < y
	end
	return (nameA or "") < (nameB or "")
end

-- Icons for professions whose data came without one (members seen only through the guild roster)
local SKILL_ICONS = {
	[171] = "Interface\\Icons\\Trade_Alchemy",
	[164] = "Interface\\Icons\\Trade_BlackSmithing",
	[333] = "Interface\\Icons\\Trade_Engraving",
	[202] = "Interface\\Icons\\Trade_Engineering",
	[182] = "Interface\\Icons\\Trade_Herbalism",
	[165] = "Interface\\Icons\\Trade_LeatherWorking",
	[186] = "Interface\\Icons\\Trade_Mining",
	[393] = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
	[197] = "Interface\\Icons\\Trade_Tailoring",
	[185] = "Interface\\Icons\\INV_Misc_Food_15",
	[129] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
	[356] = "Interface\\Icons\\Trade_Fishing",
}

-- Professions of the guild: { skill, name, icon, total, online = { { key, char, rank, max } } },
-- plus how many members with a profession are online and how many there are
local function GuildProfessions()
	local g, bySkill, out = P.Guild(), {}, {}
	local people, onlinePeople = 0, 0
	for key, m in pairs(g and g.members or {}) do
		if next(m.profs or {}) and P.InGuild(key) then
			people = people + 1
			local char = P.OnlineChar(key)
			if char then
				onlinePeople = onlinePeople + 1
			end
			for skill, p in pairs(m.profs) do
				local e = bySkill[skill]
				if not e then
					e = { skill = skill, name = P.ProfName(skill, p.name), total = 0, online = {} }
					bySkill[skill] = e
					out[#out + 1] = e
				end
				e.icon = e.icon or p.icon
				e.total = e.total + 1
				if char then
					e.online[#e.online + 1] = { key = key, char = char, rank = p.rank or 0, max = p.max or 0 }
				end
			end
		end
	end
	table.sort(out, function(a, b) return P.CompareProfessions(a.skill, a.name, b.skill, b.name) end)
	for _, e in ipairs(out) do
		table.sort(e.online, function(a, b)
			if a.rank ~= b.rank then
				return a.rank > b.rank
			end
			return a.key < b.key
		end)
	end
	return out, onlinePeople, people
end

local function ProfTooltip(self)
	local e = self.prof
	if not e then
		return
	end
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine(W.IconText(e.icon or SKILL_ICONS[e.skill], e.name, 16))
	GameTooltip:AddLine(format(L["%d of %d online"], #e.online, e.total), 0.75, 0.75, 0.75)
	if #e.online > 0 then
		GameTooltip:AddLine(" ")
		for _, c in ipairs(e.online) do
			local name = P.Colored(c.key)
			if c.char ~= c.key then
				name = name .. G.GREY .. "  (" .. L["on "] .. c.char .. ")|r"
			end
			GameTooltip:AddDoubleLine(name, format("%d / %d", c.rank, c.max), 1, 1, 1, 1, 0.82, 0)
		end
	else
		GameTooltip:AddLine(L["Nobody with it is online right now."], 0.6, 0.6, 0.6)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Click: see its recipes in Crafting."], 0, 1, 0)
	GameTooltip:Show()
end


local VERBS = {
	o = L["%s ordered %s"],
	a = L["%s accepted %s"],
	d = L["%s finished %s"],
	x = L["%s declined %s"],
	c = L["%s cancelled %s"],
	k = L["%s received %s"],
}

-- Last week's orders and bank movements, newest first: { text, t }
local function Feed()
	local since, out = G.Now() - 7 * 86400, {}
	for _, o in pairs(P.Orders()) do
		local t = o.u or o.t or 0
		if t >= since and VERBS[o.status] then
			local who = (o.status == "o" or o.status == "c" or o.status == "k") and o.customer or o.crafter
			if who and who ~= "" then
				out[#out + 1] = { text = format(VERBS[o.status], Short(who), P.OrderLabel(o)), t = t, icon = P.RecipeIcon(o.rid) }
			end
		end
	end
	local B = G.Bank
	local g = B.Guild and B.Guild(false)
	if g then
		for i, e in ipairs(B.Activity(g, 7)) do
			if i > 30 then
				break
			end
			local r = e.r
			if r.w ~= "" then
				local what
				if e.money then
					what = G.Money(r.a)
				else
					what = (C_Item.GetItemNameByID(r.i) or "?") .. ((r.c or 1) > 1 and (" x" .. r.c) or "")
				end
				local verb = (e.money and B.MONEY_KINDS[r.k]) or B.ITEM_KINDS[r.k] or r.k
				out[#out + 1] = {
					text = Short(r.w) .. " " .. verb .. " " .. what, t = r.t,
					icon = e.money and 133784 or (C_Item.GetItemIconByID(r.i) or 134400),
				}
			end
		end
	end
	table.sort(out, function(a, b) return a.t > b.t end)
	for i = #out, 21, -1 do
		out[i] = nil
	end
	return out
end

local function InitFeedRow(b, e)
	if not b.geFeed then
		b.geFeed = true
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(18, 18)
		b.icon:SetPoint("TOPLEFT", 6, -3)
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.text = W.Text(b, "GameFontHighlightSmall")
		b.text:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, 0)
		b.text:SetPoint("RIGHT", b, "RIGHT", -4, 0)
		b.text:SetWordWrap(false)
		b.when = W.Text(b, "GameFontDisableSmall")
		b.when:SetPoint("TOPLEFT", b.text, "BOTTOMLEFT", 0, -3)
		b:SetScript("OnEnter", function(self)
			if self.full then
				GameTooltip:SetOwner(self, "ANCHOR_LEFT")
				GameTooltip:AddLine(self.full, 1, 1, 1, true)
				GameTooltip:Show()
			end
		end)
		b:SetScript("OnLeave", GameTooltip_Hide)
	end
	b.icon:SetTexture(e.icon or 134400)
	b.text:SetText(e.text)
	b.full = e.text
	b.when:SetText(G.Ago(e.t))
end

----------------------------------------------------------------------------------------------------
-- Page: four summary tiles on top, the guild's professions under them, and below the to-do list
-- with the recent activity next to it
----------------------------------------------------------------------------------------------------

local TILE_H, STRIP_ICON, STRIP_CELL, GROUP_GAP, FEED_W = 64, 36, 54, 16, 300

-- Which group a profession belongs to in the strip: crafting, then first aid and cooking, then gathering
local function GroupOf(skill)
	local n = PROF_ORDER[skill] or 99
	return n <= 6 and 1 or (n <= 8 and 2 or (n <= 12 and 3 or 4))
end

local function ProfCell(parent)
	local f = CreateFrame("Button", nil, parent)
	f:SetSize(STRIP_CELL, STRIP_ICON + 20)
	local hl = W.Solid(f, "HIGHLIGHT", { 1, 1, 1, 0.06 })
	hl:SetAllPoints()
	f.slot = W.Slot(f, STRIP_ICON)
	f.slot:SetPoint("TOP", 0, -2)
	-- on the icon's own frame: a texture of the cell would be drawn under it (children draw on top)
	f.dot = f.slot:CreateTexture(nil, "OVERLAY", nil, 7)
	f.dot:SetSize(13, 13)
	f.dot:SetPoint("TOPRIGHT", f.slot, "TOPRIGHT", 5, 5)
	f.dot:SetTexture("Interface\\Common\\Indicator-Green")
	f.count = W.Text(f, "GameFontHighlightSmall", "CENTER")
	f.count:SetPoint("TOP", f.slot, "BOTTOM", 0, -4)
	f:SetScript("OnEnter", ProfTooltip)
	f:SetScript("OnLeave", GameTooltip_Hide)
	f:SetScript("OnClick", function(self)
		if self.prof and P.UI and P.UI.OpenProfession then
			P.UI.OpenProfession(self.prof.skill)
		end
	end)
	return f
end

-- The professions in one line (two if they don't fit), a small gap between the groups
local function RefreshStrip()
	local strip = home.strip
	local profs, onlinePeople, people = GuildProfessions()
	local width = strip.area:GetWidth() or 0
	if width <= 0 then
		width = 640
	end
	local x, y, lastGroup = 0, 0, nil
	for i, e in ipairs(profs) do
		local cell = strip.cells[i] or ProfCell(strip.area)
		strip.cells[i] = cell
		local group = GroupOf(e.skill)
		if lastGroup and group ~= lastGroup then
			x = x + GROUP_GAP
		end
		if x > 0 and x + STRIP_CELL > width then
			x, y = 0, y + STRIP_ICON + 26
		end
		lastGroup = group
		cell.prof = e
		cell:ClearAllPoints()
		cell:SetPoint("TOPLEFT", strip.area, "TOPLEFT", x, -y)
		x = x + STRIP_CELL
		cell.slot:Set(e.icon or SKILL_ICONS[e.skill] or 134400)
		local on = #e.online > 0
		cell.slot.icon:SetDesaturated(not on)
		cell.slot.icon:SetAlpha(on and 1 or W.OFFLINE_ALPHA)
		cell.dot:SetShown(on)
		cell.count:SetText((on and G.GREEN or G.GREY) .. #e.online .. "|r" .. G.GREY .. "/" .. e.total .. "|r")
		cell:Show()
	end
	for i = #profs + 1, #strip.cells do
		strip.cells[i]:Hide()
	end
	local height = y + STRIP_ICON + 22
	strip.area:SetHeight(height)
	strip:SetHeight(height + 44)
	strip.none:SetShown(#profs == 0)
	strip.count:SetText(format(L["%d of %d crafters online"], onlinePeople, people))
end

-- Summary tiles: { key, icon, label, page, hint }
local TILES = {
	{ key = "forMe", icon = "inbox", label = L["Waiting for you"], page = "orders",
		hint = L["Orders placed with you that you haven't accepted yet."] },
	{ key = "doing", icon = "hourglass", label = L["Orders in progress"], page = "orders",
		hint = L["Accepted orders you are crafting or waiting for."] },
	{ key = "cds", icon = "cds", label = L["Your cooldowns ready"], page = "cds",
		hint = L["Crafting cooldowns of your characters that can be used now."] },
	{ key = "bank", icon = "bank", label = L["Your net contribution"], page = "bank",
		hint = L["Gold your characters have put into the guild bank minus what they have taken out, over the whole history."] },
}

local function TileValues()
	local doing = 0
	for _, o in pairs(P.Orders()) do
		if o.status == "a" and not o.ignored and P.OrderLive(o) and (P.IsCustomer(o) or P.IsCrafter(o)) then
			doing = doing + 1
		end
	end
	local values = {
		forMe = P.OrdersForMeCount and P.OrdersForMeCount() or 0,
		doing = doing,
		cds = P.ReadyCooldownCount and P.ReadyCooldownCount() or 0,
	}
	local B = G.Bank
	local g = B.Guild and B.Guild(false)
	if g then
		-- mine: what my characters (and the alts linked to them in the bank page) gave minus what they took
		local net = 0
		for _, p in pairs(B.Aggregate(g, 0).people) do
			if P.IsMine(p.name) then
				net = net + p.net
			end
		end
		values.bank = net == 0 and (G.GREY .. "0|r")
			or ((net > 0 and (G.GREEN .. "+") or (G.RED .. "-")) .. G.MoneyBig(math.abs(net)) .. "|r")
	else
		values.bank = G.GREY .. "-|r"
	end
	return values
end

local function BuildTile(parent, def)
	local t = CreateFrame("Button", nil, parent)
	t:SetHeight(TILE_H)
	W.Skin(t, W.COLORS.card, W.COLORS.cardBorder)
	local hl = W.Solid(t, "HIGHLIGHT", { 1, 1, 1, 0.04 })
	hl:SetAllPoints()
	-- the addon's own line icon (Media\Nav) in the accent colour, on a faint rounded square
	local A = G.ACCENT_RGB
	t.iconBg = t:CreateTexture(nil, "BORDER")
	t.iconBg:SetSize(38, 38)
	t.iconBg:SetPoint("LEFT", 12, 0)
	t.iconBg:SetTexture("Interface\\AddOns\\GuildEconomy\\Media\\Nav\\round")
	t.iconBg:SetVertexColor(A[1], A[2], A[3], 0.14)
	t.icon = t:CreateTexture(nil, "ARTWORK")
	t.icon:SetSize(20, 20)
	t.icon:SetPoint("CENTER", t.iconBg)
	t.icon:SetTexture("Interface\\AddOns\\GuildEconomy\\Media\\Nav\\" .. def.icon)
	t.icon:SetVertexColor(A[1], A[2], A[3])
	t.value = W.Text(t, "GameFontHighlightLarge")
	t.value:SetPoint("TOPLEFT", t.iconBg, "TOPRIGHT", 10, 1)
	t.value:SetPoint("RIGHT", t, "RIGHT", -8, 0)
	t.value:SetWordWrap(false)
	t.label = W.Text(t, "GameFontDisableSmall")
	t.label:SetPoint("BOTTOMLEFT", t.iconBg, "BOTTOMRIGHT", 10, 1)
	t.label:SetPoint("RIGHT", t, "RIGHT", -8, 0)
	t.label:SetWordWrap(false)
	t.label:SetText(def.label)
	t:SetScript("OnClick", Go(def.page))
	W.Tooltip(t, def.label, def.hint .. "\n\n" .. G.GREEN .. L["Click: open the page."] .. "|r")
	return t
end

local function RefreshTiles()
	local values = TileValues()
	for _, t in ipairs(home.tiles) do
		local v = values[t.key]
		if type(v) == "number" then
			t.value:SetText(v > 0 and (G.ACCENT .. v .. "|r") or (G.GREY .. "0|r"))
		else
			t.value:SetText(v)
		end
	end
end

-- Tiles share the width; the activity column goes away when the page is narrow
local function Layout()
	local page = home.page
	local w = page:GetWidth() or 0
	if w <= 0 then
		return
	end
	local gap = 10
	local tw = (w - gap * (#home.tiles - 1)) / #home.tiles
	for i, t in ipairs(home.tiles) do
		t:ClearAllPoints()
		t:SetPoint("TOPLEFT", page, "TOPLEFT", (i - 1) * (tw + gap), 0)
		t:SetWidth(tw)
	end
	local wide = w >= 760
	home.feedBox:SetShown(wide)
	home.feedCaption:SetShown(wide)
	home.tasksBox:ClearAllPoints()
	home.tasksBox:SetPoint("TOPLEFT", home.tasksCaption, "BOTTOMLEFT", -2, -6)
	home.tasksBox:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
	if wide then
		home.tasksBox:SetPoint("RIGHT", home.feedBox, "LEFT", -12, 0)
	else
		home.tasksBox:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	end
end

-- Update notice: an amber "!" up by the page title, glowing softly, only while a newer version of
-- the addon is known (reported by guild members who already have it)
local ALERT_ART = "Interface\\AddOns\\GuildEconomy\\Media\\Alert"
local ALERT_GLOW = "Interface\\AddOns\\GuildEconomy\\Media\\AlertGlow"

local function BuildAlert(page)
	local a = CreateFrame("Button", nil, page)
	a:SetSize(24, 24)
	-- above the page, level with the "Home" title
	a:SetPoint("TOPRIGHT", page, "TOPRIGHT", -2, 42)
	a.glow = a:CreateTexture(nil, "BACKGROUND")
	a.glow:SetSize(42, 42)
	a.glow:SetPoint("CENTER")
	a.glow:SetTexture(ALERT_GLOW)
	a.glow:SetVertexColor(G.ACCENT_RGB[1], G.ACCENT_RGB[2], G.ACCENT_RGB[3])
	a.glow:SetBlendMode("ADD")
	a.icon = a:CreateTexture(nil, "ARTWORK")
	a.icon:SetAllPoints()
	a.icon:SetTexture(ALERT_ART)
	local hl = a:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetTexture(ALERT_ART)
	hl:SetBlendMode("ADD")
	hl:SetAlpha(0.25)
	-- a slow, faint breathing glow behind it
	local pulse = a.glow:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(0)
	fade:SetToAlpha(0.45)
	fade:SetDuration(1.8)
	fade:SetSmoothing("IN_OUT")
	a.pulse = pulse
	a:SetScript("OnEnter", function(self)
		local v = P.UpdateAvailable()
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
		GameTooltip:AddLine(L["Update available"], G.ACCENT_RGB[1], G.ACCENT_RGB[2], G.ACCENT_RGB[3])
		if v then
			GameTooltip:AddLine(format(L["Guild Economy %s is out; you have %s."], v, G.VERSION), 1, 1, 1, true)
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L["Update it with CurseForge, Wago or WowUp, then restart the game."], 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	a:SetScript("OnLeave", GameTooltip_Hide)
	a:SetScript("OnHide", function(self) self.pulse:Stop() end)
	a:Hide()
	home.alert = a
end

local function RefreshAlert()
	local a = home.alert
	if not a then
		return
	end
	local show = P.UpdateAvailable and P.UpdateAvailable() ~= nil
	a:SetShown(show)
	if show and not a.pulse:IsPlaying() then
		a.pulse:Play()
	end
end

local function Refresh()
	local page = home.page
	if not (page and page:IsVisible()) then
		return
	end
	Layout()
	RefreshAlert()
	RefreshTiles()
	RefreshStrip()
	if not P.Guild() then
		home.tasksCaption:Set(L["To do"])
		home.tasks:Fill({}, L["You are not in a guild."])
		return
	end
	local tasks = Tasks()
	home.tasksCaption:Set(L["To do"], #tasks)
	home.tasks:Fill(tasks, L["Nothing waiting for you. When someone orders something from you, or a cooldown of yours is ready, it shows up here."], true)
	page:SetInfo(#tasks > 0 and format(L["%d things waiting for you"], #tasks) or L["All caught up"])
	if home.feedBox:IsShown() then
		home.feed:Fill(Feed(), L["Nothing has happened this week."], true)
	end
end
P.RefreshHome = Refresh

function P.BuildHomePage(page)
	home.page = page
	BuildAlert(page)

	-- summary tiles
	home.tiles = {}
	for i, def in ipairs(TILES) do
		local t = BuildTile(page, def)
		t.key = def.key
		home.tiles[i] = t
	end

	-- the guild's professions
	local strip = W.Panel(page)
	strip:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -(TILE_H + 12))
	strip:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	strip:SetHeight(STRIP_ICON + 66)
	local title = W.Caption(strip)
	title:SetPoint("TOPLEFT", 14, -11)
	title:Set(L["Professions in the guild"])
	strip.count = W.Text(strip, "GameFontDisableSmall", "RIGHT")
	strip.count:SetPoint("TOPRIGHT", -14, -11)
	strip.area = CreateFrame("Frame", nil, strip)
	strip.area:SetPoint("TOPLEFT", strip, "TOPLEFT", 12, -30)
	strip.area:SetPoint("RIGHT", strip, "RIGHT", -12, 0)
	strip.area:SetHeight(STRIP_ICON + 22)
	strip.area:SetScript("OnSizeChanged", function()
		if page:IsVisible() then
			RefreshStrip()
		end
	end)
	strip.cells = {}
	strip.none = W.Text(strip.area, "GameFontDisableSmall")
	strip.none:SetPoint("LEFT", 2, 0)
	strip.none:SetText(L["No professions known yet."])
	home.strip = strip

	-- to-do list and recent activity
	home.tasksCaption = W.Caption(page)
	home.tasksCaption:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 2, -14)
	home.feedBox = W.Panel(page)
	home.feedBox:SetWidth(FEED_W)
	home.feedBox:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT", 0, -30)
	home.feedBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	home.feedCaption = W.Caption(page)
	home.feedCaption:SetPoint("BOTTOMLEFT", home.feedBox, "TOPLEFT", 2, 6)
	home.feedCaption:Set(L["Recent activity"])
	home.feed = W.List(home.feedBox, FEED_H, InitFeedRow, -6)

	home.tasksBox = CreateFrame("Frame", nil, page)
	home.tasks = W.List(home.tasksBox, TASK_H, InitTask, 0)
	home.tasks:SetPoint("TOPLEFT", home.tasksBox, "TOPLEFT", 0, 0)

	page:HookScript("OnSizeChanged", function()
		if page:IsVisible() then
			Refresh()
		end
	end)
	page.OnShowPage = Refresh
end

local refreshSoon = G.Debounce(0.5, function()
	if home.page and home.page:IsVisible() then
		Refresh()
	end
	if P.UI and P.UI.UpdateBadge then
		P.UI.UpdateBadge()
	end
end)
-- with the page closed nothing is done (the menu counters are kept by the window itself); it is
-- built fresh when it is shown
local function IfShown()
	if home.page and home.page:IsVisible() then
		refreshSoon()
	end
end
G.Listen("OrdersChanged", IfShown)
G.Listen("CooldownsChanged", IfShown)
G.Listen("RosterChanged", IfShown)
G.Listen("BankChanged", IfShown)
G.Listen("UpdateAvailable", IfShown)
G.On("BAG_UPDATE_DELAYED", IfShown)
