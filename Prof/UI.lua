-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Panel principal con paginas (Profesiones, Pedidos, Cooldowns, Banco). Vive en una pestana lateral
-- de la ventana de Hermandad y comunidades, o en una ventana propia, grande y redimensionable.

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W

local format = string.format

local UI = {}
P.UI = UI

local panel, window, guildTab
local pages, pageButtons, pageOrder = {}, {}, {}
local current = "profs"
local docked = true

----------------------------------------------------------------------------------------------------
-- Pagina Profesiones
----------------------------------------------------------------------------------------------------

local profList, memberList, recipeList
local colMembers, colRecipes, searchBox, statusText, catDrop, missingBtn, backBtn
local state = { skill = nil, member = nil, search = "", onlyOnline = false, cat = nil, missing = false, recipe = nil, collapsed = {} }
local Refresh

local function Professions()
	local g = P.Guild()
	local bySkill = {}
	for key, m in pairs(g and g.members or {}) do
		for skill, p in pairs(m.profs or {}) do
			local e = bySkill[skill]
			if not e then
				e = { skill = skill, name = P.ProfName(skill, p.name), icon = p.icon, crafters = 0, online = 0 }
				bySkill[skill] = e
			end
			e.icon = e.icon or p.icon
			e.crafters = e.crafters + 1
			if P.OnlineChar(key) then
				e.online = e.online + 1
			end
		end
	end
	local out = {}
	for _, e in pairs(bySkill) do
		out[#out + 1] = e
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

local function Members(skill)
	local g, out = P.Guild(), {}
	for key, m in pairs(g and g.members or {}) do
		local p = m.profs and m.profs[skill]
		if p and (not state.onlyOnline or P.OnlineChar(key)) then
			local n = 0
			for _ in pairs(p.recipes or {}) do
				n = n + 1
			end
			out[#out + 1] = { key = key, m = m, p = p, recipes = n }
		end
	end
	table.sort(out, function(a, b)
		local oa, ob = P.OnlineChar(a.key) ~= nil, P.OnlineChar(b.key) ~= nil
		if oa ~= ob then
			return oa
		end
		if (a.p.rank or 0) ~= (b.p.rank or 0) then
			return (a.p.rank or 0) > (b.p.rank or 0)
		end
		return a.key < b.key
	end)
	return out
end

-- Recipes without a known category go last, under "Other"
local OTHER = { id = 0, name = L["Other"], order = 1e9 }

-- Compares two category paths: -1, 0 or 1 (a parent goes before its subcategories)
local function ComparePaths(a, b)
	for i = 1, math.max(#a, #b) do
		local x, y = a[i], b[i]
		if not x then
			return -1
		elseif not y then
			return 1
		end
		if x.id ~= y.id then
			if x.order ~= y.order then
				return x.order < y.order and -1 or 1
			end
			if x.name ~= y.name then
				return x.name < y.name and -1 or 1
			end
			return x.id < y.id and -1 or 1
		end
	end
	return 0
end

-- Recetas de la vista actual, agrupadas por categoria
local function Recipes()
	local g = P.Guild()
	local counts = {}
	local search = state.search ~= "" and state.search:lower() or nil
	if state.missing and not search then
		local list = P.MissingRecipes(state.skill) or {}
		for _, rid in ipairs(list) do
			counts[rid] = 0
		end
	else
		for key, m in pairs(g and g.members or {}) do
			if not state.onlyOnline or P.OnlineChar(key) then
				for skill, p in pairs(m.profs or {}) do
					local wanted
					if search then
						wanted = true
					elseif state.member then
						wanted = key == state.member and skill == state.skill
					else
						wanted = skill == state.skill
					end
					if wanted then
						for rid in pairs(p.recipes or {}) do
							counts[rid] = (counts[rid] or 0) + 1
						end
					end
				end
			end
		end
	end
	local db = P.DB()
	local all = {}
	for rid, n in pairs(counts) do
		local name = P.RecipeName(rid)
		if not search or name:lower():find(search, 1, true) then
			local path = P.CategoryPath(rid)
			if #path == 0 then
				path = { OTHER }
			end
			all[#all + 1] = { rid = rid, name = name, n = n, path = path, ord = db and db.rord[rid] }
		end
	end

	-- category levels shared by every recipe (e.g. the profession itself) are not shown
	local common = 0
	if #all > 0 then
		local minLen = math.huge
		for _, r in ipairs(all) do
			minLen = math.min(minLen, #r.path)
		end
		common = minLen - 1
		for _, r in ipairs(all) do
			for i = 1, common do
				if r.path[i].id ~= all[1].path[i].id then
					common = i - 1
					break
				end
			end
		end
	end
	local nodes = {}
	for _, r in ipairs(all) do
		if common > 0 then
			local p = {}
			for i = common + 1, #r.path do
				p[#p + 1] = r.path[i]
			end
			r.path = p
		end
		for i, node in ipairs(r.path) do
			if not nodes[node.id] then
				local sub = {}
				for j = 1, i do
					sub[j] = r.path[j]
				end
				nodes[node.id] = { id = node.id, name = node.name, depth = i, path = sub }
			end
		end
	end

	-- category filter: the chosen category and everything under it
	local rows, perNode = {}, {}
	for _, r in ipairs(all) do
		local keep = search or not state.cat
		if not keep then
			for _, node in ipairs(r.path) do
				if node.id == state.cat then
					keep = true
					break
				end
			end
		end
		if keep then
			rows[#rows + 1] = r
			for _, node in ipairs(r.path) do
				perNode[node.id] = (perNode[node.id] or 0) + 1
			end
		end
	end
	-- as in the profession window: categories in the game's order, then the recipes in its order
	table.sort(rows, function(a, b)
		if not search then
			local c = ComparePaths(a.path, b.path)
			if c ~= 0 then
				return c < 0
			end
			local x, y = a.ord or 1e9, b.ord or 1e9
			if x ~= y then
				return x < y
			end
		end
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.rid < b.rid
	end)

	-- category headers (collapsible) and recipes
	local out, last = {}, {}
	for _, r in ipairs(rows) do
		local hidden = false
		if not search then
			for i, node in ipairs(r.path) do
				if last[i] ~= node.id then
					if not hidden then
						out[#out + 1] = { header = node.name, cat = node.id, depth = i, count = perNode[node.id],
							collapsed = state.collapsed[node.id] }
					end
					last[i] = node.id
					for j = i + 1, 8 do
						last[j] = nil
					end
				end
				if state.collapsed[node.id] then
					hidden = true
				end
			end
		end
		if not hidden then
			out[#out + 1] = r
		end
	end

	local catList = {}
	for _, node in pairs(nodes) do
		catList[#catList + 1] = node
	end
	table.sort(catList, function(a, b)
		local c = ComparePaths(a.path, b.path)
		if c ~= 0 then
			return c < 0
		end
		return a.id < b.id
	end)
	return out, #rows, catList
end

-- Ficha de una receta: componentes y artesanos, como filas de la misma lista
local function DetailRows(rid)
	local out = {}
	out[#out + 1] = { kind = "title", rid = rid }
	local reagents = P.Reagents(rid)
	if #reagents > 0 then
		out[#out + 1] = { header = L["Reagents "] .. G.GREY .. L["(in bags + bank / needed)|r"] }
		for _, r in ipairs(reagents) do
			out[#out + 1] = { kind = "reagent", item = r.item, qty = r.qty }
		end
	end
	local crafters = P.CraftersOfRecipe(rid)
	out[#out + 1] = { header = format(L["Crafted by (%d)"], #crafters) }
	if #crafters == 0 then
		out[#out + 1] = { kind = "note", text = L["Nobody in the guild (with Guild Economy) knows this recipe."] }
	end
	for _, k in ipairs(crafters) do
		out[#out + 1] = { kind = "crafter", key = k, rid = rid }
	end
	return out
end

local function RecipeTooltip(owner, rid)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	G.skipTooltip = true
	local item = P.RecipeOutput(rid)
	if item > 0 then
		GameTooltip:SetItemByID(item)
	else
		GameTooltip:SetSpellByID(rid)
	end
	G.skipTooltip = false
	local crafters = P.CraftersOfRecipe(rid)
	if #crafters > 0 then
		GameTooltip:AddLine(" ")
		local names = {}
		for i = 1, math.min(#crafters, 8) do
			names[#names + 1] = (P.OnlineChar(crafters[i]) and (G.ONLINE .. " ") or "") .. P.Colored(crafters[i])
		end
		GameTooltip:AddLine(G.ACCENT .. L["Crafted by:|r "] .. table.concat(names, ", ")
			.. (#crafters > 8 and format(" %s(+%d)|r", G.GREY, #crafters - 8) or ""), 1, 1, 1, true)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Click: details. Shift-click: link. Right-click: order."], 0, 1, 0, true)
	GameTooltip:Show()
end

----------------------------------------------------------------------------------------------------
-- Filas
----------------------------------------------------------------------------------------------------

-- "|Ticon|t Master Forge (300)": a camp workshop with the skill needed to learn it
local function StationLabel(rid)
	local level = P.StationLevel(rid)
	return format("|T%s:14:14:0:0:64:64:5:59:5:59|t %s%s", P.RecipeIcon(rid), P.RecipeName(rid),
		level and format(" %s(%d)|r", G.GREY, level) or "")
end

local function InitProfRow(b, e)
	W.Row(b, 20)
	b.icon:SetTexture(e.icon or 134400)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.text:SetText(e.name)
	b.sub:SetText(e.online > 0 and format("%s%d|r/%d", G.GREEN, e.online, e.crafters) or tostring(e.crafters))
	b.sel:SetShown(state.skill == e.skill and state.search == "")
	b:SetScript("OnClick", function()
		state.skill, state.member, state.cat, state.recipe, state.missing = e.skill, nil, nil, nil, false
		if state.search ~= "" then
			searchBox:SetText("")
		end
		Refresh()
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(e.name)
		GameTooltip:AddLine(format(L["%d crafters, %d online"], e.crafters, e.online), 1, 1, 1)
		local stations = P.GuildStations(e.skill)
		if #stations > 0 then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(L["Camp workshops in the guild"], 1, 0.82, 0)
			for _, s in ipairs(stations) do
				local names = {}
				for i = 1, math.min(#s.crafters, 4) do
					local k = s.crafters[i]
					names[#names + 1] = (P.OnlineChar(k) and (G.ONLINE .. " ") or "") .. P.Colored(k)
				end
				if #s.crafters > 4 then
					names[#names + 1] = format("%s(+%d)|r", G.GREY, #s.crafters - 4)
				end
				GameTooltip:AddDoubleLine(StationLabel(s.rid), table.concat(names, ", "), 1, 1, 1, 1, 1, 1)
			end
		end
		GameTooltip:Show()
	end)
end

local function LinkProfession(key, skill)
	local m = P.Member(key)
	local p = m and m.profs[skill]
	if p and p.link then
		W.InsertLink(p.link)
	else
		G.Print(L["No link for that profession yet: it appears when the crafter opens their profession window with Guild Economy."])
	end
end

local function InitMemberRow(b, e)
	W.Row(b, 10)
	local online = P.OnlineChar(e.key)
	b.icon:SetTexture("Interface\\Common\\Indicator-" .. (online and "Green" or "Gray"))
	b.icon:SetTexCoord(0, 1, 0, 1)
	local spec = P.SpecText(e.p)
	-- icons of their camp workshops, after the name
	local stations, icons = P.StationsOf(e.p), ""
	for _, rid in ipairs(stations) do
		icons = icons .. format("|T%s:12:12:0:0:64:64:5:59:5:59|t", P.RecipeIcon(rid))
	end
	b.text:SetText(P.Colored(e.key) .. (e.m.addon and "" or (G.GREY .. " *|r")) .. (icons ~= "" and (" " .. icons) or "")
		.. (spec and (G.GREY .. "  " .. spec .. "|r") or ""))
	b.sub:SetText(format("%d/%d", e.p.rank or 0, e.p.max or 0))
	b.sel:SetShown(state.member == e.key)
	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			return W.Menu(b, function(_, root)
				root:CreateTitle(e.key)
				if online and not P.IsMine(e.key) then
					root:CreateButton(L["Whisper "] .. online, function() W.Whisper(online) end)
				end
				root:CreateButton(L["Link their profession"], function() LinkProfession(e.key, state.skill) end)
			end)
		end
		if IsModifiedClick("CHATLINK") then
			return LinkProfession(e.key, state.skill)
		end
		state.member = (state.member ~= e.key) and e.key or nil
		state.recipe, state.missing, state.cat = nil, false, nil
		Refresh()
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(P.Colored(e.key))
		GameTooltip:AddDoubleLine(P.ProfName(state.skill, e.p.name), format("%d / %d", e.p.rank or 0, e.p.max or 0), 1, 0.82, 0, 1, 1, 1)
		if spec then
			GameTooltip:AddLine(spec, 0.8, 0.8, 0.8, true)
		end
		if e.m.addon then
			GameTooltip:AddDoubleLine(L["Known recipes"], tostring(e.recipes), 0.8, 0.8, 0.8, 1, 1, 1)
			if e.p.ts and e.p.ts > 0 then
				GameTooltip:AddDoubleLine(L["Updated"], G.Ago(e.p.ts), 0.8, 0.8, 0.8, 1, 1, 1)
			end
			if #stations > 0 then
				GameTooltip:AddLine(L["Camp workshops:"], 1, 0.82, 0)
				for _, rid in ipairs(stations) do
					GameTooltip:AddLine("  " .. StationLabel(rid), 1, 1, 1)
				end
			end
		else
			GameTooltip:AddLine(L["Doesn't use Guild Economy: only their skill level is known."], 1, 0.6, 0.2, true)
		end
		if online and online ~= e.key then
			GameTooltip:AddLine(L["Online on "] .. P.Colored(online), 0.25, 1, 0.25)
		elseif not online then
			GameTooltip:AddLine(L["Offline"], 0.6, 0.6, 0.6)
		end
		local alts = P.AltsOf(e.key)
		if #alts > 0 then
			GameTooltip:AddLine(L["Alts: "] .. table.concat(alts, ", "), 0.6, 0.6, 0.6, true)
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L["Click: see their recipes. Shift-click: link their profession."], 0, 1, 0, true)
		GameTooltip:Show()
	end)
end

local function RecipeMenu(owner, rid)
	W.Menu(owner, function(_, root)
		root:CreateTitle(P.RecipeName(rid))
		root:CreateButton(L["Place an order..."], function() P.OpenOrderDialog(rid) end)
		root:CreateButton(L["Link in chat"], function() W.InsertLink(P.RecipeLink(rid)) end)
		local any = false
		for _, k in ipairs(P.CraftersOfRecipe(rid)) do
			local online = P.OnlineChar(k)
			if online and not P.IsMine(online) then
				if not any then
					root:CreateDivider()
					any = true
				end
				root:CreateButton(L["Whisper "] .. online, function() W.Whisper(online) end)
			end
		end
	end)
end

-- Row heights of the recipe column: the recipe details use big icons, as in the profession window
local TITLE_ICON, REAGENT_ICON = 40, 32
local function RecipeRowHeight(e)
	if e.kind == "title" then
		return TITLE_ICON + 12
	elseif e.kind == "reagent" then
		return REAGENT_ICON + 6
	end
	return 20
end

local function QualityColor(item)
	local q = item and item > 0 and C_Item.GetItemQualityByID(item)
	local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
	if c then
		return c.r, c.g, c.b
	end
	return 0.6, 0.6, 0.6
end

-- Rows are reused for every kind of entry: big-icon parts are created once and reset each time
local function ResetRecipeRow(b)
	if not b.slot then
		-- dark square behind the icon, border in the item's quality colour, count over the icon
		b.slot = b:CreateTexture(nil, "BACKGROUND", nil, 1)
		b.slot:SetColorTexture(0, 0, 0, 0.55)
		b.border = b:CreateTexture(nil, "OVERLAY")
		if not b.border:SetTexture("Interface\\Common\\WhiteIconFrame") then
			b.border.missing = true
		end
		b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
		b.count:SetJustifyH("RIGHT")
		b.line2 = W.Text(b, "GameFontDisableSmall")
		b.line2:SetWordWrap(false)
	end
	b.slot:Hide()
	b.border:Hide()
	b.count:SetText("")
	b.count:Hide()
	b.line2:SetText("")
	b.line2:Hide()
	b.icon:SetSize(16, 16)
	b.icon:ClearAllPoints()
	b.icon:SetPoint("LEFT", 4, 0)
	b.text:ClearAllPoints()
	b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
	b.text:SetPoint("RIGHT", b.sub, "LEFT", -6, 0)
	b.sub:SetText("")
end

-- Big icon in its slot, with the text in two lines next to it
local function BigIcon(b, size, texture, item)
	b.icon:SetSize(size, size)
	b.icon:ClearAllPoints()
	b.icon:SetPoint("LEFT", 6, 0)
	b.icon:SetTexture(texture)
	b.slot:ClearAllPoints()
	b.slot:SetPoint("TOPLEFT", b.icon, -1, 1)
	b.slot:SetPoint("BOTTOMRIGHT", b.icon, 1, -1)
	b.slot:Show()
	if not b.border.missing then
		b.border:ClearAllPoints()
		b.border:SetAllPoints(b.icon)
		b.border:SetVertexColor(QualityColor(item))
		b.border:Show()
	end
	b.count:ClearAllPoints()
	b.count:SetPoint("BOTTOMRIGHT", b.icon, -2, 2)
	b.text:ClearAllPoints()
	b.text:SetPoint("BOTTOMLEFT", b.icon, "RIGHT", 8, 1)
	b.text:SetPoint("RIGHT", b.sub, "LEFT", -6, 0)
	b.line2:ClearAllPoints()
	b.line2:SetPoint("TOPLEFT", b.icon, "RIGHT", 8, -2)
	b.line2:SetPoint("RIGHT", b, "RIGHT", -6, 0)
	b.line2:Show()
end

local function InitRecipeRow(b, e)
	W.Row(b, 16)
	ResetRecipeRow(b)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.sel:Hide()
	b.text:SetFontObject("GameFontHighlightSmall")
	b:SetScript("OnEnter", nil)
	b:SetScript("OnClick", nil)

	if e.header then
		local depth = e.depth or 1
		if e.cat then
			-- category header: click to fold or unfold, as in the profession window
			b.icon:SetTexture(e.collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
			b.icon:SetTexCoord(0, 1, 0, 1)
			b:SetScript("OnClick", function()
				state.collapsed[e.cat] = not state.collapsed[e.cat] or nil
				Refresh()
			end)
		else
			b.icon:SetTexture(nil)
		end
		b.text:SetFontObject(depth > 1 and "GameFontHighlightSmall" or "GameFontNormalSmall")
		b.text:SetText(string.rep("    ", depth - 1) .. e.header)
		b.sub:SetText(e.count and (G.GREY .. e.count .. "|r") or "")
		return
	end

	if e.kind == "title" then
		local item = P.RecipeOutput(e.rid)
		BigIcon(b, TITLE_ICON, P.RecipeIcon(e.rid), item)
		b.text:SetFontObject("GameFontNormalLarge")
		b.text:SetText(P.RecipeColored(e.rid))
		b.line2:SetText(P.RecipeCategory(e.rid) or "")
		local yield = P.RecipeYield(e.rid)
		if yield > 1 then
			b.count:SetText(yield)
			b.count:Show()
		end
		b:SetScript("OnEnter", function(self) RecipeTooltip(self, e.rid) end)
		b:SetScript("OnClick", function()
			if IsModifiedClick("CHATLINK") then
				W.InsertLink(P.RecipeLink(e.rid))
			end
		end)
		return
	end

	if e.kind == "note" then
		b.icon:SetTexture(nil)
		b.text:SetText(G.GREY .. e.text .. "|r")
		b.sub:SetText("")
		return
	end

	if e.kind == "reagent" then
		local have = C_Item.GetItemCount(e.item, true) or 0
		local vendor = P.VendorInfo(e.item)
		BigIcon(b, REAGENT_ICON, C_Item.GetItemIconByID(e.item) or 134400, e.item)
		b.text:SetText(P.QualityHex(e.item) .. P.ItemName(e.item) .. "|r")
		-- as in the profession window: what I have / what is needed, over the icon
		b.count:SetText((have >= e.qty and "|cffffffff" or G.RED) .. have .. "/" .. e.qty .. "|r")
		b.count:Show()
		b.line2:SetText(vendor and P.VendorText(e.item) or "")
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(e.item)
			if vendor and vendor.m then
				GameTooltip:AddLine(" ")
				GameTooltip:AddLine(L["Click: take me to the vendor."], 0, 1, 0)
			end
			GameTooltip:Show()
		end)
		b:SetScript("OnClick", function()
			if IsModifiedClick("CHATLINK") then
				local _, link = C_Item.GetItemInfo(e.item)
				return W.InsertLink(link)
			end
			if vendor then
				P.GuideToVendor(e.item)
			end
		end)
		return
	end

	if e.kind == "crafter" then
		local online = P.OnlineChar(e.key)
		b.icon:SetTexture("Interface\\Common\\Indicator-" .. (online and "Green" or "Gray"))
		b.icon:SetTexCoord(0, 1, 0, 1)
		b.text:SetText(P.Colored(e.key) .. (P.IsMine(e.key) and (G.GREY .. L["  (your character)|r"]) or ""))
		b.sub:SetText(online and (G.GREEN .. (online == e.key and L["online"] or (L["on "] .. online)) .. "|r") or (G.GREY .. L["offline|r"]))
		b:SetScript("OnClick", function(_, button)
			if P.IsMine(e.key) then
				return
			end
			if button == "RightButton" then
				return P.OpenOrderDialog(e.rid, e.key)
			end
			if online then
				W.Whisper(online)
			end
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(P.Colored(e.key))
			GameTooltip:AddLine(L["Click: whisper. Right-click: place an order."], 0, 1, 0)
			GameTooltip:Show()
		end)
		return
	end

	-- receta normal
	b.icon:SetTexture(P.RecipeIcon(e.rid))
	b.text:SetText(P.RecipeColored(e.rid))
	b.sub:SetText((state.member or state.missing) and "" or tostring(e.n))
	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			return RecipeMenu(b, e.rid)
		end
		if IsModifiedClick("CHATLINK") then
			return W.InsertLink(P.RecipeLink(e.rid))
		end
		state.recipe = e.rid
		Refresh()
	end)
	b:SetScript("OnEnter", function(self) RecipeTooltip(self, e.rid) end)
end

----------------------------------------------------------------------------------------------------
-- Refresco de la pagina Profesiones
----------------------------------------------------------------------------------------------------

local function UpdateStatus()
	local g = P.Guild()
	local withAddon, total = 0, 0
	for key, m in pairs(g and g.members or {}) do
		if next(m.profs or {}) then
			total = total + 1
		end
		if m.addon and not P.IsMine(key) then
			withAddon = withAddon + 1
		end
	end
	statusText:SetText(format(L["%d crafters · %d with Guild Economy"], total, withAddon))
end

function Refresh()
	if not (panel and panel:IsVisible() and current == "profs") then
		return
	end
	if not P.Guild() then
		profList:Fill({}, L["You are not in a guild."])
		memberList:Fill({})
		recipeList:Fill({})
		return
	end
	UpdateStatus()
	local profs = Professions()
	if not state.skill and profs[1] then
		state.skill = profs[1].skill
	end
	profList:Fill(profs, L["No data yet.\nOpen your profession window to record your professions."], true)

	local searching = state.search ~= ""
	if searching then
		colMembers.title:SetText(L["Crafters"])
		memberList:Fill({}, L["Searching all professions."])
	else
		local name = state.skill and P.ProfName(state.skill) or ""
		colMembers.title:SetText(L["Crafters"] .. (name ~= "" and (G.GREY .. " · " .. name .. "|r") or ""))
		memberList:Fill(state.skill and Members(state.skill) or {}, L["Nobody has this profession."], true)
	end

	if state.recipe and not searching then
		backBtn:Show()
		colRecipes.orderBtn:Show()
		catDrop:Hide()
		missingBtn:Hide()
		colRecipes.title:SetText(L["Recipe details"])
		recipeList:Fill(DetailRows(state.recipe), "")
		return
	end
	backBtn:Hide()
	colRecipes.orderBtn:Hide()
	catDrop:SetShown(not searching and not state.missing)
	missingBtn:SetShown(not searching and not state.member and state.skill ~= nil)

	local rows, n, cats = Recipes()
	colRecipes.cats = cats
	if searching then
		colRecipes.title:SetText(format(L["Results (%d)"], n))
	elseif state.missing then
		local _, unknown = P.MissingRecipes(state.skill)
		colRecipes.title:SetText(format(L["Missing in the guild (%d)"], n) .. ((unknown or 0) > 0 and (G.GREY .. " *|r") or ""))
	elseif state.member then
		colRecipes.title:SetText(P.Colored(state.member) .. format(" (%d)", n))
	else
		colRecipes.title:SetText(format(L["Recipes (%d)"], n))
	end
	missingBtn:SetText(state.missing and L["Show all"] or L["Missing"])
	local empty
	if searching then
		empty = L["Nobody knows a recipe with that name."]
	elseif state.missing then
		empty = P.DB().all[state.skill] and L["Every known recipe of this profession is known by someone."]
			or L["The full list is not known yet: it is requested from members with this profession (or open yours)."]
	elseif state.member then
		empty = L["No known recipes: they may not use Guild Economy or haven't opened their profession yet."]
	else
		empty = L["No known recipes for this profession."]
	end
	recipeList:Fill(rows, empty, true)
end

local function BuildProfsPage(page)
	searchBox = CreateFrame("EditBox", nil, page, "SearchBoxTemplate")
	searchBox:SetSize(220, 20)
	searchBox:SetPoint("TOPLEFT", 8, -4)
	searchBox:SetAutoFocus(false)
	if searchBox.Instructions then
		searchBox.Instructions:SetText(L["Search recipe..."])
	end
	local searchSoon = G.Debounce(0.3, function() Refresh() end)
	searchBox:HookScript("OnTextChanged", function(self)
		local text = self:GetText() or ""
		state.search = #text >= 2 and text or ""
		state.recipe = nil
		searchSoon()
	end)

	local online = W.Check(page, L["Online only"])
	online:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
	online:SetScript("OnClick", function(self)
		state.onlyOnline = self:GetChecked() and true or false
		Refresh()
	end)

	statusText = W.Text(page, "GameFontDisableSmall", "RIGHT")
	statusText:SetPoint("TOPRIGHT", -6, -8)

	local colProfs = W.Box(page, L["Professions"])
	colProfs:SetPoint("TOPLEFT", 0, -30)
	colProfs:SetPoint("BOTTOMLEFT", 0, 0)
	colProfs:SetWidth(180)
	profList = W.List(colProfs, 24, InitProfRow)

	colMembers = W.Box(page, L["Crafters"])
	colMembers:SetPoint("TOPLEFT", colProfs, "TOPRIGHT", 4, 0)
	colMembers:SetPoint("BOTTOMLEFT", colProfs, "BOTTOMRIGHT", 4, 0)
	colMembers:SetWidth(230)
	memberList = W.List(colMembers, 20, InitMemberRow)

	-- the columns share the width (the guild window is narrower than the large window)
	page:HookScript("OnSizeChanged", function(_, w)
		if w and w > 0 then
			colProfs:SetWidth(math.max(150, math.floor(w * 0.22)))
			colMembers:SetWidth(math.max(190, math.floor(w * 0.28)))
		end
	end)

	colRecipes = W.Box(page, L["Recipes"])
	colRecipes:SetPoint("TOPLEFT", colMembers, "TOPRIGHT", 4, 0)
	colRecipes:SetPoint("BOTTOMRIGHT", 0, 0)
	colRecipes.title:SetPoint("RIGHT", -190, 0)
	recipeList = W.List(colRecipes, RecipeRowHeight, InitRecipeRow)

	missingBtn = W.Button(colRecipes, L["Missing"], 70, 20)
	missingBtn:SetPoint("TOPRIGHT", -6, -4)
	missingBtn:SetScript("OnClick", function()
		state.missing = not state.missing
		state.cat, state.recipe = nil, nil
		Refresh()
	end)
	W.Tooltip(missingBtn, L["Recipes missing in the guild"],
		L["Recipes of this profession that nobody with Guild Economy has learned: patterns to buy, find or learn."])

	catDrop = CreateFrame("DropdownButton", nil, colRecipes, "WowStyle1DropdownTemplate")
	catDrop:SetPoint("RIGHT", missingBtn, "LEFT", -4, 0)
	catDrop:SetWidth(110)
	catDrop:SetDefaultText(L["Category"])
	catDrop:SetupMenu(function(_, root)
		-- -1 = all categories
		local function IsSel(id) return (state.cat or -1) == id end
		local function SetSel(id)
			state.cat = id ~= -1 and id or nil
			Refresh()
		end
		root:CreateRadio(L["All"], IsSel, SetSel, -1)
		for _, node in ipairs(colRecipes.cats or {}) do
			root:CreateRadio(string.rep("   ", node.depth - 1) .. node.name, IsSel, SetSel, node.id)
		end
	end)

	backBtn = W.Button(colRecipes, L["Back"], 70, 20)
	backBtn:SetPoint("TOPRIGHT", -6, -4)
	backBtn:SetScript("OnClick", function()
		state.recipe = nil
		Refresh()
	end)
	backBtn:Hide()

	-- "Place order" in the recipe details (the crafter can still be picked in the order window)
	local orderBtn = W.Button(colRecipes, L["Place order"], 100, 20)
	orderBtn:SetPoint("RIGHT", backBtn, "LEFT", -4, 0)
	local accent = W.Solid(orderBtn, "BACKGROUND", { G.ACCENT_RGB[1], G.ACCENT_RGB[2], G.ACCENT_RGB[3], 0.35 }, -6)
	accent:SetAllPoints()
	orderBtn:SetScript("OnClick", function()
		if state.recipe then
			P.OpenOrderDialog(state.recipe)
		end
	end)
	W.Tooltip(orderBtn, L["Place an order"], L["Order this recipe from a guild crafter: choose the crafter, the quantity and whether you provide the materials."])
	orderBtn:Hide()
	colRecipes.orderBtn = orderBtn

	page.OnShowPage = Refresh
end

----------------------------------------------------------------------------------------------------
-- Panel and pages
----------------------------------------------------------------------------------------------------

local ICONS = {
	large = { "Interface\\Buttons\\UI-Panel-BiggerButton-Up", "Interface\\Icons\\INV_Misc_Spyglass_02" },
	dock = { "Interface\\Buttons\\UI-Panel-SmallerButton-Up", "Interface\\Icons\\INV_Misc_Spyglass_02" },
	sync = { "Interface\\Buttons\\UI-RefreshButton", "Interface\\Icons\\Spell_Holy_Renew" },
	options = { "Interface\\Buttons\\UI-OptionsButton", "Interface\\Icons\\INV_Misc_Gear_01" },
}

local function ShowPage(key)
	if not pages[key] then
		return
	end
	current = key
	for k, p in pairs(pages) do
		p:SetShown(k == key)
		pageButtons[k]:SetSelected(k == key)
	end
	if pages[key].OnShowPage then
		pages[key].OnShowPage()
	end
end
UI.ShowPage = ShowPage

local function AddPage(key, label, build)
	local page = CreateFrame("Frame", nil, panel)
	page:SetPoint("TOPLEFT", 8, -42)
	page:SetPoint("BOTTOMRIGHT", -8, 8)
	page:Hide()
	build(page)
	pages[key] = page
	local b = W.Tab(panel.header, label)
	b:FitText(90)
	local prev = pageButtons[pageOrder[#pageOrder]]
	if prev then
		b:SetPoint("LEFT", prev, "RIGHT", 2, 0)
	else
		b:SetPoint("BOTTOMLEFT", 6, 0)
	end
	b:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		ShowPage(key)
	end)
	pageButtons[key] = b
	pageOrder[#pageOrder + 1] = key
end

local Dock, Undock

local function UpdateLargeButton()
	if not panel then
		return
	end
	if docked then
		panel.big:SetIcon(ICONS.large)
	else
		panel.big:SetIcon(ICONS.dock)
	end
	panel.big.icon:SetTexCoord(0.2, 0.8, 0.2, 0.8)
end

local function BuildPanel()
	panel = CreateFrame("Frame", "GuildEconomyPanel", UIParent)
	panel:EnableMouse(true)
	panel:Hide()
	W.Skin(panel, W.COLORS.bg, { 0, 0, 0, 0.6 })

	-- header: page tabs on the left, icon buttons on the right
	local header = CreateFrame("Frame", nil, panel)
	header:SetPoint("TOPLEFT", 1, -1)
	header:SetPoint("TOPRIGHT", -1, -1)
	header:SetHeight(34)
	local hbg = W.Solid(header, "BACKGROUND", { 1, 1, 1, 1 })
	hbg:SetAllPoints()
	W.Gradient(hbg, 0.3, 0.86, 0.82, 0.07, 0.015)
	local line = W.Solid(header, "ARTWORK", { 1, 1, 1, 0.08 })
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetHeight(1)
	panel.header = header

	AddPage("profs", L["Professions"], BuildProfsPage)
	AddPage("orders", L["Orders"], P.BuildOrdersPage)
	AddPage("cds", L["Cooldowns"], P.BuildCooldownsPage)
	if G.Bank.BuildView then
		AddPage("bank", L["Bank"], function(page)
			local view = G.Bank.BuildView(page)
			page.OnShowPage = view.Refresh
		end)
	end

	local options = W.IconButton(header, ICONS.options, 24, L["Options"], L["Guild Economy options."])
	options:SetPoint("RIGHT", -6, 0)
	options:SetScript("OnClick", function() G.OpenOptions() end)

	local sync = W.IconButton(header, ICONS.sync, 24, L["Sync with the guild"],
		L["Asks online members again for their professions, recipes, orders, cooldowns and bank history."])
	sync:SetPoint("RIGHT", options, "LEFT", -4, 0)
	sync:SetScript("OnClick", function()
		G.Print(P.SyncNow() and L["Requesting data from the guild..."] or L["Your guild is not known yet."])
	end)

	panel.big = W.IconButton(header, ICONS.large, 24,
		function() return docked and L["Large window"] or L["Back to the guild window"] end,
		function() return docked and L["Opens Guild Economy in its own large, resizable window."] or L["Puts Guild Economy back in the guild window."] end)
	panel.big:SetPoint("RIGHT", sync, "LEFT", -4, 0)
	panel.big:SetScript("OnClick", function()
		if docked then
			Undock()
		else
			Dock(true)
		end
	end)
	UpdateLargeButton()

	panel:SetScript("OnShow", function()
		ShowPage(current)
		UI.UpdateBadge()
	end)
end

function UI.UpdateBadge()
	if not (panel and pageButtons.orders) then
		return
	end
	local n = P.OrdersForMeCount and P.OrdersForMeCount() or 0
	pageButtons.orders.badge:SetText(n > 0 and (G.RED .. n .. "|r") or "")
	if guildTab and guildTab.badge then
		guildTab.badge:SetText(n > 0 and (G.RED .. n .. "|r") or "")
	end
end

----------------------------------------------------------------------------------------------------
-- Large window
----------------------------------------------------------------------------------------------------

local function BuildWindow()
	window = W.Window("GuildEconomyFrame", UIParent, 1000, 600)
	window:SetPoint("CENTER")
	window:SetFrameStrata("HIGH")
	window:SetToplevel(true)
	window:SetMovable(true)
	window:SetResizable(true)
	if window.SetResizeBounds then
		window:SetResizeBounds(860, 440, 1700, 1100)
	end
	window:SetClampedToScreen(true)
	window:Hide()
	tinsert(UISpecialFrames, "GuildEconomyFrame")

	local grip = CreateFrame("Button", nil, window)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetFrameLevel(window:GetFrameLevel() + 20)
	grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
	grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
	grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
	grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function() window:StopMovingOrSizing() end)

	window:SetScript("OnShow", function()
		W.SetWindowTitle(window, G.GuildName())
	end)
	window:SetScript("OnHide", function()
		if not docked then
			panel:Hide()
		end
	end)
end

----------------------------------------------------------------------------------------------------
-- Side tab in the Guild & Communities window
----------------------------------------------------------------------------------------------------

local CF
local sideTabs, savedChecks = {}, {}
local hiddenByUs = {} -- guild window frames hidden while our panel covers them

-- Side tabs of the window (Blizzard's and any the server adds)
local function FindSideTabs()
	local list, right = {}, CF:GetRight()
	if not right then
		return list
	end
	for _, child in ipairs({ CF:GetChildren() }) do
		if child ~= guildTab and child ~= panel and child:GetObjectType() == "CheckButton" and child:IsShown() then
			local left = child:GetLeft()
			local w = child:GetWidth() or 0
			if left and left >= right - 10 and w >= 24 and w <= 48 then
				list[#list + 1] = child
			end
		end
	end
	table.sort(list, function(a, b) return (a:GetTop() or 0) > (b:GetTop() or 0) end)
	return list
end

-- The guild window's own content (chat, roster, edit box...) under our panel is made invisible
-- (alpha 0) and restored when the panel closes; otherwise parts of it show through or on top.
-- Only the alpha is touched: showing and hiding stays with the guild window, so changing its
-- mode while our panel is open never leaves anything in the wrong state.
local function KeepVisible(child)
	return child == panel or child == guildTab or sideTabs[child]
		or child == CF.CommunitiesList or child == CF.CloseButton or child == CF.MaximizeMinimizeFrame
		or child == CF.PortraitContainer or child == CF.TitleContainer or child == CF.NineSlice
end

local function CoverGuildContent()
	local pl, pr, pt, pb = panel:GetLeft(), panel:GetRight(), panel:GetTop(), panel:GetBottom()
	if not (pl and pr and pt and pb) then
		return
	end
	for _, child in ipairs({ CF:GetChildren() }) do
		if child:IsShown() and not KeepVisible(child) and not hiddenByUs[child] then
			local cx, cy = child:GetCenter()
			if cx and cy and cx > pl and cx < pr and cy > pb and cy < pt then
				hiddenByUs[child] = child:GetAlpha()
				child:SetAlpha(0)
			end
		end
	end
end

local function UncoverGuildContent()
	for child, alpha in pairs(hiddenByUs) do
		child:SetAlpha(alpha > 0 and alpha or 1)
	end
	hiddenByUs = {}
end

local function HideDocked()
	if docked and panel and panel:IsShown() then
		panel:Hide()
	end
end

local function PlaceGuildTab()
	if not guildTab then
		return
	end
	local tabs = FindSideTabs()
	local last = tabs[#tabs]
	if last then
		local size = last:GetWidth()
		guildTab:SetSize(size, size)
		guildTab:ClearAllPoints()
		guildTab:SetPoint("TOP", last, "BOTTOM", 0, -18)
		guildTab.placed = true
	end
	guildTab:SetShown(guildTab.placed == true)
	guildTab:SetFrameStrata(CF:GetFrameStrata())
	guildTab:SetFrameLevel(CF:GetFrameLevel() + 400)
	-- clicking another side tab closes our panel
	for _, t in ipairs(tabs) do
		if not sideTabs[t] then
			sideTabs[t] = true
			t:HookScript("OnClick", HideDocked)
		end
	end
end

local function PlacePanelInGuildFrame()
	panel:SetParent(CF)
	panel:ClearAllPoints()
	local left = 4
	local list = CF.CommunitiesList
	if list and list:IsVisible() and list:GetRight() and CF:GetLeft() then
		left = list:GetRight() - CF:GetLeft() + 2
	end
	panel:SetPoint("TOPLEFT", CF, "TOPLEFT", left, -22)
	panel:SetPoint("BOTTOMRIGHT", CF, "BOTTOMRIGHT", -4, 4)
	panel:SetFrameStrata(CF:GetFrameStrata())
	panel:SetFrameLevel(CF:GetFrameLevel() + 300)
end

local function ShowDocked()
	if not (CF and CF:IsShown()) then
		return
	end
	docked = true
	G.opts.window = false
	if window then
		window:Hide()
	end
	PlacePanelInGuildFrame()
	UpdateLargeButton()
	for t in pairs(sideTabs) do
		savedChecks[t] = t:GetChecked()
		t:SetChecked(false)
	end
	PlaceGuildTab()
	guildTab:SetChecked(true)
	panel:Show()
	-- after the layout pass, so the panel has its final size
	C_Timer.After(0, function()
		if docked and panel:IsShown() then
			CoverGuildContent()
		end
	end)
end

function Dock(reopen)
	docked = true
	if window then
		window:Hide()
	end
	panel:Hide()
	UpdateLargeButton()
	if reopen then
		UI.OpenGuildTab()
	end
end

function Undock()
	if not window then
		BuildWindow()
	end
	docked = false
	G.opts.window = true
	UncoverGuildContent()
	if CF and CF:IsShown() then
		HideUIPanel(CF)
	end
	panel:SetParent(window)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", window, "TOPLEFT", 1, -27)
	panel:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -1, 1)
	panel:SetFrameStrata(window:GetFrameStrata())
	panel:SetFrameLevel(window:GetFrameLevel() + 5)
	UpdateLargeButton()
	window:Show()
	panel:Show()
end

local function SetupGuildFrame()
	CF = CommunitiesFrame
	if not CF or guildTab then
		return
	end
	if not panel then
		BuildPanel()
	end
	guildTab = CreateFrame("CheckButton", "GuildEconomyGuildTab", CF)
	guildTab:SetSize(32, 32)
	local tabBg = guildTab:CreateTexture(nil, "BACKGROUND")
	tabBg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
	tabBg:SetSize(64, 64)
	tabBg:SetPoint("TOPLEFT", -3, 11)
	guildTab.icon = guildTab:CreateTexture(nil, "ARTWORK")
	guildTab.icon:SetAllPoints()
	guildTab.icon:SetTexture(W.COIN)
	local hl = guildTab:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	hl:SetBlendMode("ADD")
	-- selected: a soft glow over the coin, never a texture that covers it
	local checked = guildTab:CreateTexture(nil, "OVERLAY")
	checked:SetAllPoints()
	checked:SetTexture("Interface\\Buttons\\CheckButtonHilight")
	checked:SetBlendMode("ADD")
	guildTab:SetCheckedTexture(checked)
	guildTab.badge = W.Text(guildTab, "GameFontNormal")
	guildTab.badge:SetPoint("TOPRIGHT", 4, 4)
	guildTab:Hide()
	guildTab:SetScript("OnClick", function()
		if docked and panel:IsShown() then
			panel:Hide()
		elseif CF:GetWidth() < 600 then
			-- minimized guild window: too small for the panel
			UI.OpenLarge()
		else
			ShowDocked()
		end
	end)
	guildTab:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(G.ACCENT .. "Guild Economy|r")
		GameTooltip:AddLine(L["Guild professions, orders, cooldowns and bank."], 1, 1, 1, true)
		GameTooltip:Show()
	end)
	guildTab:SetScript("OnLeave", GameTooltip_Hide)

	panel:HookScript("OnHide", function()
		if not docked then
			return
		end
		UncoverGuildContent()
		guildTab:SetChecked(false)
		for t, v in pairs(savedChecks) do
			t:SetChecked(v)
		end
		savedChecks = {}
	end)

	local function Relayout()
		C_Timer.After(0, function()
			if CF:IsShown() then
				PlaceGuildTab()
				if docked and panel:IsShown() then
					PlacePanelInGuildFrame()
					CoverGuildContent()
				end
			end
		end)
	end
	CF:HookScript("OnShow", Relayout)
	CF:HookScript("OnHide", HideDocked)
	CF:HookScript("OnSizeChanged", Relayout)
	if CF.SetDisplayMode then
		hooksecurefunc(CF, "SetDisplayMode", function()
			HideDocked()
			Relayout()
		end)
	end
	if CF.CommunitiesList then
		CF.CommunitiesList:HookScript("OnShow", Relayout)
		CF.CommunitiesList:HookScript("OnHide", Relayout)
	end
	Relayout()
	UI.UpdateBadge()
end

function UI.OpenGuildTab(page)
	if not IsInGuild() then
		return G.Print(L["You are not in a guild."])
	end
	if page then
		current = page
	end
	if not docked and window then
		window:Show()
		panel:Show()
		ShowPage(current)
		return
	end
	if InCombatLockdown() then
		return G.Print(L["Available out of combat."])
	end
	if not (CommunitiesFrame and CommunitiesFrame:IsShown()) then
		ToggleGuildFrame()
	end
	C_Timer.After(0.05, function()
		if not guildTab then
			SetupGuildFrame()
		end
		PlaceGuildTab()
		if guildTab and guildTab:IsShown() and CF:GetWidth() >= 600 then
			ShowDocked()
			ShowPage(current)
		else
			-- the guild window shows no side tabs here (or is minimized): open the large window
			UI.OpenLarge(page)
		end
	end)
end

function UI.OpenLarge(page)
	if not IsInGuild() then
		return G.Print(L["You are not in a guild."])
	end
	if page then
		current = page
	end
	if not panel then
		BuildPanel()
	end
	Undock()
	ShowPage(current)
end

function UI.Toggle(page)
	if panel and panel:IsShown() and (not page or page == current) then
		panel:Hide()
		if window then
			window:Hide()
		end
		return
	end
	if G.opts.window then
		UI.OpenLarge(page)
	else
		UI.OpenGuildTab(page)
	end
end

----------------------------------------------------------------------------------------------------
-- Wiring
----------------------------------------------------------------------------------------------------

local refreshSoon = G.Debounce(0.3, function()
	if panel and panel:IsVisible() and pages[current] and pages[current].OnShowPage then
		pages[current].OnShowPage()
	end
	UI.UpdateBadge()
end)
UI.RefreshSoon = refreshSoon

G.Listen("ProfDataChanged", refreshSoon)
G.Listen("RosterChanged", refreshSoon)
G.Listen("OrdersChanged", refreshSoon)
G.On("GET_ITEM_INFO_RECEIVED", function()
	if panel and panel:IsVisible() then
		refreshSoon()
	end
end)

G.Listen("Loaded", function()
	if C_AddOns.IsAddOnLoaded("Blizzard_Communities") then
		SetupGuildFrame()
	elseif EventUtil and EventUtil.ContinueOnAddOnLoaded then
		EventUtil.ContinueOnAddOnLoaded("Blizzard_Communities", SetupGuildFrame)
	else
		G.On("ADDON_LOADED", function(name)
			if name == "Blizzard_Communities" then
				SetupGuildFrame()
			end
		end)
	end
end)
