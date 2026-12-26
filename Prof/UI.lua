-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Main panel: a navigation rail on the left (Home, Crafting, Orders, Cooldowns, Bank) and the
-- chosen page on the right, in a window of its own, large and resizable. A coin on the side of the
-- Guild & Communities window opens it.

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W

local format = string.format

local UI = {}
P.UI = UI

local panel, window, guildTab
local pages, pageButtons, pageOrder = {}, {}, {}
local current = "home"

----------------------------------------------------------------------------------------------------
-- Crafting page: data
----------------------------------------------------------------------------------------------------

local craftPage, catalog, detail, caption, searchBox, modeSeg, catDrop, missingChip, onlineChip, memberChip, favChip
local chipBar, profChips = nil, {}
local state = {
	skill = nil, member = nil, search = "", onlyOnline = false, cat = nil, missing = false, recipe = nil,
	favs = false, collapsed = {}, view = "recipes",
}
local Refresh

-- Favorite recipes: marked with the star, kept for the whole account and never sent to anyone
local STAR, STAR_ON = "Interface\\AddOns\\GuildEconomy\\Media\\Nav\\star", "Interface\\AddOns\\GuildEconomy\\Media\\Nav\\starfill"
local FAV_RGB = { 1, 0.82, 0.25 }

local function IsFav(rid)
	return G.db.favs[rid] == true
end

local function ToggleFav(rid)
	G.db.favs[rid] = not IsFav(rid) or nil
	Refresh()
end

-- "Mira Ashvale" -> "Mira"
local function ShortName(key)
	return key and key:match("^(%S+)") or ""
end

-- Calls fn(key, member, prof, skill) for every profession of every guild member
local function EachProfession(fn)
	local g = P.Guild()
	if not g then
		return
	end
	for key, m in pairs(g.members) do
		if m.profs and P.InGuild(key) then
			for skill, p in pairs(m.profs) do
				fn(key, m, p, skill)
			end
		end
	end
end

-- Crafting professions first, then first aid and cooking, then gathering (as on the Home page)
local function ByName(a, b)
	return P.CompareProfessions(a.skill, a.name, b.skill, b.name)
end

-- One entry per profession in the guild: { skill, name, icon, crafters, online }
local function Professions()
	local out, index = {}, {}
	EachProfession(function(key, _, p, skill)
		local e = index[skill]
		if e == nil then
			e = { skill = skill, name = P.ProfName(skill, p.name), crafters = 0, online = 0 }
			index[skill] = e
			out[#out + 1] = e
		end
		e.icon = e.icon or p.icon
		e.crafters = e.crafters + 1
		e.online = e.online + (P.OnlineChar(key) and 1 or 0)
	end)
	table.sort(out, ByName)
	return out
end

local function CountKeys(t)
	local n = 0
	for _ in pairs(t or {}) do
		n = n + 1
	end
	return n
end

-- Online first, then the highest rank, then by name
local function MemberOrder(a, b)
	if a.online ~= b.online then
		return a.online
	end
	local ra, rb = a.p.rank or 0, b.p.rank or 0
	if ra == rb then
		return a.key < b.key
	end
	return ra > rb
end

-- Crafters of one profession: { key, m, p, recipes, online }
local function Members(skill)
	local out = {}
	EachProfession(function(key, m, p, s)
		if s ~= skill then
			return
		end
		local online = P.OnlineChar(key) ~= nil
		if online or not state.onlyOnline then
			out[#out + 1] = { key = key, m = m, p = p, recipes = CountKeys(p.recipes), online = online }
		end
	end)
	table.sort(out, MemberOrder)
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
			if P.InGuild(key) and (not state.onlyOnline or P.OnlineChar(key)) then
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
		if (not search or name:lower():find(search, 1, true)) and (not state.favs or IsFav(rid)) then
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
		out[#out + 1] = { kind = "note", text = L["No Guild Economy user in the guild has this recipe."] }
	end
	for _, k in ipairs(crafters) do
		out[#out + 1] = { kind = "crafter", key = k, rid = rid }
	end
	return out
end

-- First guild crafter of the recipe who is online (not one of my characters)
local function PreferredCrafter(rid)
	for _, key in ipairs(P.CraftersOfRecipe(rid)) do
		if P.OnlineChar(key) and not P.IsMine(key) then
			return key
		end
	end
	return nil
end

-- Who an order of this recipe goes to: the crafter picked in the recipe card, or else the first one
-- online. nil = any crafter.
local function ChosenCrafter(rid)
	if state.pickRid == rid then
		return state.pick or nil
	end
	return PreferredCrafter(rid)
end

local function PickCrafter(rid, key)
	if ChosenCrafter(rid) == key then
		key = false -- clicking the chosen one again: any crafter
	end
	state.pickRid, state.pick = rid, key
	Refresh()
end

-- Item data the game doesn't have yet (name, quality) is asked from the server and arrives a moment
-- later. Asking early (a profession's outputs when it is shown, a recipe's reagents on hover) means
-- it is usually there by the time a recipe is clicked; whatever is still missing repaints the
-- recipe card as soon as it arrives (onLoaded).
local function RecipeItems(rid)
	local items = { P.RecipeOutput(rid) }
	for _, r in ipairs(P.Reagents(rid)) do
		items[#items + 1] = r.item
	end
	return items
end

local function ItemCached(id)
	if C_Item.IsItemDataCachedByID then
		return C_Item.IsItemDataCachedByID(id)
	end
	return C_Item.GetItemNameByID(id) ~= nil
end

local function Preload(items, onLoaded)
	for _, id in ipairs(items) do
		if id and id > 0 and not ItemCached(id) then
			if onLoaded and Item and Item.CreateFromItemID then
				pcall(function() Item:CreateFromItemID(id):ContinueOnItemLoad(onLoaded) end)
			else
				C_Item.RequestLoadItemDataByID(id)
			end
		end
	end
end

local function PreloadReagents(rid)
	Preload(RecipeItems(rid))
end

-- only the first rows (what is on screen and a bit more): a search over every profession can list
-- thousands, and asking the server for all of them at once would flood it for nothing
local PRELOAD_MAX = 120
local function PreloadOutputs(rows)
	local items = {}
	for _, e in ipairs(rows) do
		if e.rid then
			items[#items + 1] = P.RecipeOutput(e.rid)
			if #items >= PRELOAD_MAX then
				break
			end
		end
	end
	Preload(items)
end

local function RecipeTooltip(owner, rid)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local item = P.RecipeOutput(rid)
	if item > 0 then
		GameTooltip:SetItemByID(item)
	else
		GameTooltip:SetSpellByID(rid)
	end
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

local function LinkProfession(key, skill)
	local m = P.Member(key)
	local p = m and m.profs[skill]
	if p and p.link then
		W.InsertLink(p.link)
	else
		G.Print(L["No link for that profession yet: it appears when the crafter opens their profession window with Guild Economy."])
	end
end

local function MemberTooltip(owner, e)
	local online = P.OnlineChar(e.key)
	local spec = P.SpecText(e.p)
	local stations = P.StationsOf(e.p)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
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
		GameTooltip:AddLine(L["Without Guild Economy we only see their skill level, not their recipes."], 1, 0.6, 0.2, true)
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
	GameTooltip:AddLine(L["Click: their recipes. Shift-click: link their profession. Right-click: more."], 0, 1, 0, true)
	GameTooltip:Show()
end

local function MemberMenu(owner, e)
	local online = P.OnlineChar(e.key)
	W.Menu(owner, function(_, root)
		root:CreateTitle(e.key)
		if online and not P.IsMine(e.key) then
			root:CreateButton(L["Whisper "] .. online, function() W.Whisper(online) end)
		end
		root:CreateButton(L["Link their profession"], function() LinkProfession(e.key, state.skill) end)
	end)
end

local function RecipeMenu(owner, rid)
	W.Menu(owner, function(_, root)
		root:CreateTitle(P.RecipeName(rid))
		root:CreateButton(L["Place an order..."], function() P.OpenOrderDialog(rid) end)
		root:CreateButton(L["Link in chat"], function() W.InsertLink(P.RecipeLink(rid)) end)
		root:CreateButton(IsFav(rid) and L["Remove from favorites"] or L["Add to favorites"], function() ToggleFav(rid) end)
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

-- Border colour of an item slot: the item's quality, grey while it is unknown
local function QualityColor(item)
	if not item or item <= 0 then
		return 0.6, 0.6, 0.6
	end
	local quality = C_Item.GetItemQualityByID(item)
	if quality and GetItemQualityColor then
		local r, g, b = GetItemQualityColor(quality)
		if r then
			return r, g, b
		end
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
	b.icon:SetDesaturated(false)
	b.icon:SetAlpha(1)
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
		-- name not known yet: a grey "Loading..." until it arrives (instead of the item number)
		local name = C_Item.GetItemNameByID(e.item)
		b.text:SetText(name and (P.QualityHex(e.item) .. name .. "|r") or (G.GREY .. L["Loading..."] .. "|r"))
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
		W.SetClassIcon(b.icon, e.key)
		b.icon:SetSize(20, 20)
		-- offline crafters dimmed, as everywhere else
		b.icon:SetDesaturated(not online)
		b.icon:SetAlpha(online and 1 or W.OFFLINE_ALPHA)
		-- rep: orders of theirs that customers confirmed (gold once they have some)
		local rep = P.Rep(e.key)
		b.text:SetText(P.Colored(e.key) .. (rep > 0 and "|cffffd100" or G.GREY) .. "  ·  " .. format(L["%d rep"], rep) .. "|r"
			.. (P.IsMine(e.key) and (G.GREY .. L["  (your character)|r"]) or ""))
		b.sub:SetText(online and (G.GREEN .. (online == e.key and L["online"] or (L["on "] .. online)) .. "|r") or (G.GREY .. L["offline|r"]))
		local mine = P.IsMine(e.key)
		-- the crafter the order goes to is marked; click another one to change it
		b.sel:SetShown(not mine and ChosenCrafter(e.rid) == e.key)
		b:SetScript("OnClick", function(_, button)
			if mine then
				return
			end
			if button == "RightButton" then
				return W.Menu(b, function(_, root)
					root:CreateTitle(e.key)
					if online then
						root:CreateButton(L["Whisper "] .. online, function() W.Whisper(online) end)
					end
					root:CreateButton(L["Place an order..."], function() P.OpenOrderDialog(e.rid, e.key) end)
				end)
			end
			PickCrafter(e.rid, e.key)
		end)
		b:SetScript("OnEnter", function(self)
			P.MemberCard(self, e.key, mine and L["This is one of your characters."]
				or L["Click: order from this crafter (click again: any crafter). Right-click: more."])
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
-- Crafting page: catalogue rows (recipes, or crafters in "By crafter")
----------------------------------------------------------------------------------------------------

local ACC = G.ACCENT_RGB
local CATALOG_ROW, HEADER_ROW, MAX_FACES, FACE_STEP = 36, 24, 4, 22

local function CatalogRowHeight(e)
	return e.header and HEADER_ROW or CATALOG_ROW
end

local function CatalogLeave()
	GameTooltip:Hide()
end

-- Every part a catalogue row may need, made once per button (buttons are reused for every kind)
local function SetupCatalogRow(b)
	if b.geCatalog then
		return
	end
	b.geCatalog = true
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnLeave", CatalogLeave)
	local function Inset(tex)
		tex:SetPoint("TOPLEFT", 2, -2)
		tex:SetPoint("BOTTOMRIGHT", -2, 2)
		return tex
	end
	b.card = Inset(W.Solid(b, "BACKGROUND", { 1, 1, 1, 0.028 }, -7))
	b.sel = Inset(b:CreateTexture(nil, "BACKGROUND", nil, -6))
	W.Gradient(b.sel, ACC[1], ACC[2], ACC[3], 0.26, 0.04)
	b.mark = W.Solid(b, "ARTWORK", { ACC[1], ACC[2], ACC[3], 1 })
	b.mark:SetPoint("TOPLEFT", 2, -2)
	b.mark:SetPoint("BOTTOMLEFT", 2, 2)
	b.mark:SetWidth(2)
	Inset(W.Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.05 }))
	b.slot = W.Slot(b, 26)
	b.slot:SetPoint("LEFT", 8, 0)
	b.face = W.Avatar(b, 26)
	b.face:SetPoint("LEFT", 9, 0)
	b.fold = b:CreateTexture(nil, "ARTWORK")
	b.fold:SetSize(12, 12)
	b.name = W.Text(b, "GameFontHighlight")
	b.name:SetWordWrap(false)
	b.info = W.Text(b, "GameFontDisableSmall")
	b.info:SetWordWrap(false)
	b.more = W.Text(b, "GameFontDisableSmall", "RIGHT")
	b.more:SetPoint("RIGHT", -10, 0)
	b.faces = {}
	for i = 1, MAX_FACES do
		b.faces[i] = W.Avatar(b, 19, true)
	end
	b.rank = W.Text(b, "GameFontHighlightSmall", "RIGHT")
	b.rank:SetPoint("TOPRIGHT", -12, -7)
	b.barBg = W.Solid(b, "ARTWORK", { 1, 1, 1, 0.08 })
	b.barBg:SetSize(70, 4)
	b.barBg:SetPoint("TOPRIGHT", b.rank, "BOTTOMRIGHT", 0, -5)
	b.bar = W.Solid(b, "OVERLAY", { ACC[1], ACC[2], ACC[3], 0.9 })
	b.bar:SetPoint("TOPLEFT", b.barBg, "TOPLEFT")
	b.bar:SetHeight(4)
	-- favorite star of a recipe card: its own button, so clicking it doesn't pick the recipe
	local star = CreateFrame("Button", nil, b)
	star:SetSize(18, 18)
	star.icon = star:CreateTexture(nil, "ARTWORK")
	star.icon:SetSize(14, 14)
	star.icon:SetPoint("CENTER")
	function star:Paint(hover)
		local on = IsFav(self.rid)
		self.icon:SetTexture(on and STAR_ON or STAR)
		if on then
			self.icon:SetVertexColor(FAV_RGB[1], FAV_RGB[2], FAV_RGB[3], 1)
		elseif hover then
			self.icon:SetVertexColor(FAV_RGB[1], FAV_RGB[2], FAV_RGB[3], 0.9)
		else
			self.icon:SetVertexColor(0.62, 0.64, 0.68, 0.45)
		end
	end
	star:SetScript("OnClick", function(self)
		ToggleFav(self.rid)
	end)
	star:SetScript("OnEnter", function(self)
		self:Paint(true)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(IsFav(self.rid) and L["Remove from favorites"] or L["Add to favorites"])
		GameTooltip:Show()
	end)
	star:SetScript("OnLeave", function(self)
		self:Paint(false)
		GameTooltip:Hide()
	end)
	b.star = star
end

local function ResetCatalogRow(b)
	for _, part in ipairs({ b.card, b.sel, b.mark, b.slot, b.face, b.fold, b.info, b.more, b.rank, b.barBg, b.bar, b.star }) do
		part:Hide()
	end
	for _, face in ipairs(b.faces) do
		face:Hide()
	end
	b.name:ClearAllPoints()
	b.info:ClearAllPoints()
	b:SetScript("OnEnter", nil)
	b:SetScript("OnClick", nil)
end

-- Who can craft it, as small class portraits on the right of the row; returns the width used
local function ShowFaces(b, keys)
	local extra = #keys - MAX_FACES
	local right = -10
	if extra > 0 then
		b.more:SetText("+" .. extra)
		b.more:Show()
		right = right - 24
	end
	local shown = math.min(#keys, MAX_FACES)
	for i = 1, shown do
		local face = b.faces[i]
		face:ClearAllPoints()
		face:SetPoint("RIGHT", b, "RIGHT", right - (shown - i) * FACE_STEP, 0)
		face:SetMember(keys[i], P.OnlineChar(keys[i]) ~= nil)
		face:Show()
	end
	return shown * FACE_STEP - right
end

local function Selected(b, on)
	b.sel:SetShown(on)
	b.mark:SetShown(on)
end

local function InitHeaderRow(b, e)
	local depth = e.depth or 1
	b.fold:SetTexture(e.collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
	b.fold:ClearAllPoints()
	b.fold:SetPoint("LEFT", 8 + (depth - 1) * 14, -1)
	b.fold:Show()
	b.name:SetFontObject(depth > 1 and "GameFontHighlightSmall" or "GameFontNormal")
	b.name:SetPoint("LEFT", b.fold, "RIGHT", 6, 0)
	b.name:SetPoint("RIGHT", b, "RIGHT", -8, 0)
	b.name:SetText(e.header .. (e.count and ("  " .. G.GREY .. e.count .. "|r") or ""))
	b:SetScript("OnClick", function()
		state.collapsed[e.cat] = not state.collapsed[e.cat] or nil
		Refresh()
	end)
end

local function InitMemberCard(b, e)
	b.card:Show()
	b.face:SetMember(e.key, e.online)
	b.face:Show()
	b.name:SetFontObject("GameFontHighlight")
	b.name:SetPoint("TOPLEFT", b.face, "TOPRIGHT", 10, -1)
	b.name:SetPoint("RIGHT", b, "RIGHT", -100, 0)
	b.name:SetText(P.Colored(e.key) .. (e.m.addon and "" or (G.GREY .. " *|r")))
	local parts = {}
	local spec = P.SpecText(e.p)
	if spec then
		parts[#parts + 1] = spec
	end
	local icons = ""
	for _, rid in ipairs(P.StationsOf(e.p)) do
		icons = icons .. format("|T%s:12:12:0:0:64:64:5:59:5:59|t", P.RecipeIcon(rid))
	end
	if icons ~= "" then
		parts[#parts + 1] = icons
	end
	if e.m.addon then
		parts[#parts + 1] = format(L["%d recipes"], e.recipes)
	end
	b.info:SetPoint("BOTTOMLEFT", b.face, "BOTTOMRIGHT", 10, 1)
	b.info:SetPoint("RIGHT", b, "RIGHT", -100, 0)
	b.info:SetText(table.concat(parts, "  ·  "))
	b.info:Show()
	local rank, top = e.p.rank or 0, e.p.max or 0
	b.rank:SetText(format("%d / %d", rank, top))
	b.rank:Show()
	b.barBg:Show()
	b.bar:SetWidth(math.max(1, 70 * ((top > 0) and math.min(1, rank / top) or 0)))
	b.bar:Show()
	Selected(b, state.member == e.key)
	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			return MemberMenu(b, e)
		end
		if IsModifiedClick("CHATLINK") then
			return LinkProfession(e.key, state.skill)
		end
		state.member, state.view = e.key, "recipes"
		state.recipe, state.missing, state.cat = nil, false, nil
		Refresh()
	end)
	b:SetScript("OnEnter", function(self) MemberTooltip(self, e) end)
end

local function CraftersLine(keys)
	local online = 0
	for _, k in ipairs(keys) do
		if P.OnlineChar(k) then
			online = online + 1
		end
	end
	local text = #keys == 1 and L["1 crafter"] or format(L["%d crafters"], #keys)
	if online > 0 then
		text = text .. "  ·  " .. G.GREEN .. format(L["%d online"], online) .. "|r"
	end
	return text
end

local function InitRecipeCard(b, e)
	local rid = e.rid
	b.card:Show()
	local yield = P.RecipeYield(rid)
	b.slot:Set(P.RecipeIcon(rid), P.RecipeOutput(rid), yield > 1 and yield or nil)
	b.slot:Show()
	local keys = state.missing and {} or P.CraftersOfRecipe(rid)
	local used = 16
	if not state.member then
		used = ShowFaces(b, keys) + 8
	end
	-- the star goes just left of the crafters' faces, and the texts end before it
	b.star.rid = rid
	b.star:ClearAllPoints()
	b.star:SetPoint("RIGHT", b, "RIGHT", -used, 0)
	b.star:Paint(b.star:IsMouseOver())
	b.star:Show()
	used = used + 20
	b.name:SetFontObject("GameFontHighlight")
	b.name:SetPoint("TOPLEFT", b.slot, "TOPRIGHT", 10, -2)
	b.name:SetPoint("RIGHT", b, "RIGHT", -used, 0)
	b.name:SetText(P.RecipeColored(rid))
	local info
	if state.missing then
		info = L["Nobody in the guild has it yet."]
	elseif state.member then
		info = P.RecipeCategory(rid) or ""
	else
		info = CraftersLine(keys)
	end
	b.info:SetPoint("BOTTOMLEFT", b.slot, "BOTTOMRIGHT", 10, 2)
	b.info:SetPoint("RIGHT", b, "RIGHT", -used, 0)
	b.info:SetText(info)
	b.info:Show()
	Selected(b, state.recipe == rid)
	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			return RecipeMenu(b, rid)
		end
		if IsModifiedClick("CHATLINK") then
			return W.InsertLink(P.RecipeLink(rid))
		end
		state.recipe = rid
		Refresh()
	end)
	b:SetScript("OnEnter", function(self)
		RecipeTooltip(self, rid)
		PreloadReagents(rid) -- likely to be clicked next
	end)
end

local function InitCatalogRow(b, e)
	SetupCatalogRow(b)
	ResetCatalogRow(b)
	if e.header then
		InitHeaderRow(b, e)
	elseif e.kind == "member" then
		InitMemberCard(b, e)
	else
		InitRecipeCard(b, e)
	end
end

----------------------------------------------------------------------------------------------------
-- Crafting page: recipe card on the right
----------------------------------------------------------------------------------------------------

local RefreshDetail
-- several items of one recipe arrive together: one repaint for all of them
local detailPending = false
local function DetailSoon()
	if detailPending then
		return
	end
	detailPending = true
	C_Timer.After(0.05, function()
		detailPending = false
		if detail and detail:IsVisible() and detail.rid then
			RefreshDetail()
		end
	end)
end

function RefreshDetail()
	if not detail then
		return
	end
	local rid = state.view == "recipes" and state.recipe or nil
	if not rid then
		detail.rid = nil
		detail.list:Fill({}, "")
		detail.hint:SetText(state.view == "crafters" and L["Pick a crafter to see their recipes."]
			or L["Pick a recipe to see who makes it and what it takes."])
		detail.hint:Show()
		detail.order:Hide()
		detail.whisper:Hide()
		return
	end
	detail.hint:Hide()
	Preload(RecipeItems(rid), DetailSoon)
	detail.list:Fill(DetailRows(rid), "", detail.rid == rid)
	detail.rid = rid
	local key = ChosenCrafter(rid)
	local online = key and P.OnlineChar(key)
	detail.order:SetText(key and format(L["Order from %s"], ShortName(key)) or L["Place order"])
	detail.order:SetScript("OnClick", function() P.OpenOrderDialog(rid, key) end)
	detail.order:Show()
	detail.whisper:SetEnabled(online ~= nil)
	detail.whisper:SetScript("OnClick", function()
		if online then
			W.Whisper(online)
		end
	end)
	detail.whisper:Show()
end

----------------------------------------------------------------------------------------------------
-- Crafting page: profession chips, refresh and construction
----------------------------------------------------------------------------------------------------

-- Profession tiles: a big icon with the name under it, in their own row. The selected one gets the
-- accent border and a tinted background; the names go away only if the row is too narrow.
local TILE_ICON, TILE_W, TILE_MIN = 38, 84, 50
-- rows of the Crafting page: search (0), professions, then the list title with the filters, then the lists
local PROF_ROW_Y, PROF_ROW_H = 34, TILE_ICON + 26
local LIST_Y = PROF_ROW_Y + PROF_ROW_H + 40

local function ProfTile(parent)
	local A = G.ACCENT_RGB
	local t = CreateFrame("Button", nil, parent)
	t:SetSize(TILE_W, TILE_ICON + 26)
	t.selBg = W.Solid(t, "BACKGROUND", { A[1], A[2], A[3], 0.10 })
	t.selBg:SetAllPoints()
	t.selLine = W.Solid(t, "ARTWORK", { A[1], A[2], A[3], 1 })
	t.selLine:SetHeight(2)
	t.selLine:SetPoint("BOTTOMLEFT")
	t.selLine:SetPoint("BOTTOMRIGHT")
	W.Solid(t, "HIGHLIGHT", { 1, 1, 1, 0.05 }):SetAllPoints()
	t.slot = W.Slot(t, TILE_ICON)
	t.slot:SetPoint("TOP", 0, -4)
	t.slot:EnableMouse(false)
	-- green dot when someone with it is online, as in Home (on the icon's own frame, to be drawn over it)
	t.dot = t.slot:CreateTexture(nil, "OVERLAY", nil, 7)
	t.dot:SetSize(13, 13)
	t.dot:SetPoint("TOPRIGHT", t.slot, "TOPRIGHT", 5, 5)
	t.dot:SetTexture("Interface\\Common\\Indicator-Green")
	t.name = W.Text(t, "GameFontHighlightSmall", "CENTER")
	t.name:SetPoint("TOP", t.slot, "BOTTOM", 0, -4)
	t.name:SetPoint("LEFT", 2, 0)
	t.name:SetPoint("RIGHT", -2, 0)
	t.name:SetWordWrap(false)
	function t:SetSelected(on)
		self.selBg:SetShown(on)
		self.selLine:SetShown(on)
		local c = on and 1 or 0.72
		self.name:SetTextColor(c, c, c)
		self:Paint()
	end
	-- lit with a green dot when someone with it is online; grey and faded when nobody is
	function t:SetOnline(n)
		self.online = n > 0
		self.dot:SetShown(self.online)
		self.slot.icon:SetDesaturated(not self.online)
		self:Paint()
	end
	function t:Paint()
		local sel = self.selBg:IsShown()
		if self.online == false then
			self.slot.icon:SetAlpha(sel and 0.75 or W.OFFLINE_ALPHA)
		else
			self.slot.icon:SetAlpha(sel and 1 or 0.9)
		end
	end
	function t:SetCompact(on)
		self.name:SetShown(not on)
		self:SetSize(on and TILE_MIN or TILE_W, on and (TILE_ICON + 10) or (TILE_ICON + 26))
	end
	t:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(self.label or "")
		if self.hint then
			GameTooltip:AddLine(self.hint, 0.8, 0.8, 0.8)
		end
		GameTooltip:Show()
	end)
	t:SetScript("OnLeave", GameTooltip_Hide)
	return t
end

local function LayoutChips()
	if not chipBar then
		return
	end
	local width = chipBar:GetWidth() or 0
	local shown = 0
	for _, tile in ipairs(profChips) do
		if tile:IsShown() then
			shown = shown + 1
		end
	end
	local compact = width > 0 and shown * (TILE_W + 4) - 4 > width
	local x = 0
	for _, tile in ipairs(profChips) do
		if tile:IsShown() then
			tile:SetCompact(compact)
			tile:ClearAllPoints()
			tile:SetPoint("TOPLEFT", chipBar, "TOPLEFT", x, 0)
			x = x + tile:GetWidth() + 4
		end
	end
end

local function ShowChips(profs)
	for i, e in ipairs(profs) do
		local chip = profChips[i]
		if not chip then
			chip = ProfTile(chipBar)
			profChips[i] = chip
		end
		chip.slot:Set(e.icon or 134400)
		chip.label = e.name
		chip.name:SetText(e.name)
		chip.hint = format(L["%d crafters, %d online"], e.crafters, e.online)
		chip:SetOnline(e.online)
		chip:SetSelected(state.skill == e.skill and state.search == "")
		chip:SetScript("OnClick", function()
			state.skill, state.member, state.cat, state.recipe, state.missing = e.skill, nil, nil, nil, false
			if state.search ~= "" then
				state.search = ""
				searchBox:SetText("")
			end
			Refresh()
		end)
		chip:Show()
	end
	for i = #profs + 1, #profChips do
		profChips[i]:Hide()
	end
	LayoutChips()
end

local function EmptyText(searching)
	if state.favs then
		return L["No favorite recipes here yet. Click the star of a recipe to add it."]
	elseif searching then
		return L["Nobody knows a recipe with that name."]
	elseif state.missing then
		return P.DB().all[state.skill] and L["Someone in the guild already has every recipe on record for this profession."]
			or L["Still waiting for the complete recipe list. It is being asked from members with this profession; opening yours also works."]
	elseif state.member then
		return L["No known recipes: they may not use Guild Economy or haven't opened their profession yet."]
	end
	return L["No known recipes for this profession."]
end

function Refresh()
	if not (panel and panel:IsVisible() and current == "profs") then
		return
	end
	if not P.Guild() then
		ShowChips({})
		caption:Set("")
		catalog:Fill({}, L["You are not in a guild."])
		RefreshDetail()
		return
	end
	local profs = Professions()
	if not state.skill and profs[1] then
		state.skill = profs[1].skill
	end
	ShowChips(profs)
	onlineChip:SetSelected(state.onlyOnline)
	favChip:SetSelected(state.favs)
	local searching = state.search ~= ""
	if searching then
		state.view = "recipes"
	end
	modeSeg:Select(state.view)

	local info = ""
	for _, e in ipairs(profs) do
		if e.skill == state.skill then
			info = format(L["%s · %d crafters, %d online"], e.name, e.crafters, e.online)
		end
	end
	craftPage:SetInfo(searching and L["Searching every profession of the guild"] or info)

	if state.view == "crafters" then
		missingChip:Hide()
		catDrop:Hide()
		memberChip:Hide()
		favChip:Hide()
		local members = state.skill and Members(state.skill) or {}
		for _, e in ipairs(members) do
			e.kind = "member"
		end
		caption:Set(L["Crafters"], #members)
		catalog:Fill(members, L["Nobody has this profession."], true)
		RefreshDetail()
		return
	end

	catDrop:SetShown(not searching and not state.missing)
	favChip:Show()
	missingChip:SetShown(not searching and not state.member and state.skill ~= nil)
	missingChip:SetSelected(state.missing)
	if state.member and not searching then
		memberChip:SetLabel(format(L["Recipes of %s"], ShortName(state.member)) .. "   " .. G.RED .. "x|r")
		memberChip:Show()
	else
		memberChip:Hide()
	end

	local rows, n, cats = Recipes()
	catDrop.cats = cats
	catDrop:SetValue(state.cat or -1)
	PreloadOutputs(rows)
	if searching then
		caption:Set(format(L["Results (%d)"], n))
	elseif state.missing then
		local _, unknown = P.MissingRecipes(state.skill)
		caption:Set(format(L["Missing in the guild (%d)"], n) .. ((unknown or 0) > 0 and (G.GREY .. " *|r") or ""))
	elseif state.favs then
		caption:Set(format(L["Favorites (%d)"], n))
	else
		caption:Set(format(L["Recipes (%d)"], n))
	end
	catalog:Fill(rows, EmptyText(searching), true)
	RefreshDetail()
end

-- Crafting page on one profession (from the Home page's profession icons)
function UI.OpenProfession(skill)
	state.skill, state.member, state.cat, state.recipe, state.missing = skill, nil, nil, nil, false
	state.view = "recipes"
	if state.search ~= "" then
		state.search = ""
		if searchBox then
			searchBox:SetText("")
		end
	end
	UI.ShowPage("profs")
end

local function BuildCraftPage(page)
	craftPage = page

	-- first row: search, and how to browse (by recipe or by crafter)
	modeSeg = W.Segmented(page, { { "recipes", L["By recipe"] }, { "crafters", L["By crafter"] } }, function(key)
		state.view = key
		Refresh()
	end)
	modeSeg:SetPoint("TOPLEFT", page, "TOPRIGHT", -modeSeg:Width(), 0)

	searchBox = W.SearchBox(page)
		searchBox:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	searchBox:SetPoint("RIGHT", modeSeg.first, "LEFT", -14, 0)
	searchBox:SetAutoFocus(false)
	if searchBox.Instructions then
		searchBox.Instructions:SetText(L["What do you need? Type an item or a recipe..."])
	end
	local searchSoon = G.Debounce(0.3, function() Refresh() end)
	searchBox:HookScript("OnTextChanged", function(self)
		local text = self:GetText() or ""
		state.search = #text >= 2 and text or ""
		state.recipe = nil
		searchSoon()
	end)

	-- second row: profession chips; filters on the right
	catDrop = W.Dropdown(page, 150)
	catDrop:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -(PROF_ROW_Y + PROF_ROW_H + 6))
	catDrop:SetDefaultText(L["Category"])
	-- -1 = all categories; the game's categories, nested as in the profession window
	catDrop:SetOptions(function()
		local out = { { text = L["All"], value = -1 } }
		for _, node in ipairs(catDrop.cats or {}) do
			out[#out + 1] = { text = node.name, value = node.id, depth = node.depth }
		end
		return out
	end)
	catDrop.onSelect = function(id)
		state.cat = id ~= -1 and id or nil
		Refresh()
	end

	missingChip = W.Chip(page, L["Missing"])
	missingChip:SetPoint("RIGHT", catDrop, "LEFT", -6, 0)
	missingChip.hint = L["Lists the recipes of this profession that no Guild Economy user knows yet, so the guild can go after them."]
	missingChip:SetScript("OnClick", function()
		state.missing = not state.missing
		state.cat, state.recipe = nil, nil
		Refresh()
	end)

	onlineChip = W.Chip(page, L["Online only"])
	onlineChip:SetPoint("RIGHT", missingChip, "LEFT", -6, 0)
	onlineChip:SetScript("OnClick", function()
		state.onlyOnline = not state.onlyOnline
		Refresh()
	end)

	favChip = W.Chip(page, L["Favorites"])
	favChip:SetPoint("RIGHT", onlineChip, "LEFT", -6, 0)
	favChip.hint = L["Shows only the recipes you marked with the star."]
	favChip:SetScript("OnClick", function()
		state.favs = not state.favs
		state.cat, state.recipe = nil, nil
		Refresh()
	end)

	chipBar = CreateFrame("Frame", nil, page)
	chipBar:SetHeight(PROF_ROW_H)
	chipBar:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -PROF_ROW_Y)
	chipBar:SetPoint("RIGHT", page, "RIGHT", 0, 0)
	chipBar:SetScript("OnSizeChanged", LayoutChips)

	-- third row: what the list shows, and the crafter filter (click to remove it)
	caption = W.Caption(page)
	-- level with the filters on the right
	caption:SetPoint("TOPLEFT", page, "TOPLEFT", 2, -(PROF_ROW_Y + PROF_ROW_H + 14))
	memberChip = W.Chip(page, "", nil, 20)
	memberChip:SetPoint("LEFT", caption, "RIGHT", 10, 0)
	memberChip:SetScript("OnClick", function()
		state.member, state.recipe = nil, nil
		Refresh()
	end)
	memberChip:Hide()

	-- the list, and the recipe card next to it
	detail = W.Panel(page)
	detail:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -LIST_Y)
	detail:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	detail:SetWidth(300)
	local listBox = W.Panel(page)
	listBox:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -LIST_Y)
	listBox:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0)
	listBox:SetPoint("RIGHT", detail, "LEFT", -10, 0)
	catalog = W.List(listBox, CatalogRowHeight, InitCatalogRow, -4)

	detail.list = W.List(detail, RecipeRowHeight, InitRecipeRow, -6)
	detail.list:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -20, 46)
	detail.hint = W.Text(detail, "GameFontDisable", "CENTER")
	detail.hint:SetPoint("LEFT", detail, "LEFT", 20, 20)
	detail.hint:SetPoint("RIGHT", detail, "RIGHT", -20, 20)
	detail.hint:SetSpacing(3)
	detail.order = W.Accent(W.Button(detail, L["Place order"], 150, 28))
	detail.order:SetPoint("BOTTOMLEFT", detail, "BOTTOMLEFT", 10, 10)
	detail.order:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -108, 10)
	detail.whisper = W.Button(detail, L["Whisper"], 92, 28)
	detail.whisper:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -10, 10)

	page:HookScript("OnSizeChanged", function(_, w)
		if w and w > 0 then
			detail:SetWidth(math.max(240, math.min(340, math.floor(w * 0.37))))
		end
	end)
	page.OnShowPage = Refresh
end

----------------------------------------------------------------------------------------------------
-- Main panel: navigation rail on the left, the page and its title on the right
----------------------------------------------------------------------------------------------------

local RAIL_WIDTH, EMBLEM = 172, 34
local rail, titleText, infoText

-- Paints the guild's emblem as the game's guild window does; a guild without a tabard gets the
-- game's grey circle with a helmet
local GUILD_ART = "Interface\\GuildFrame\\GuildFrame"

local function PaintCrest(crest)
	crest.circle:SetTexture(GUILD_ART)
	crest.circle:SetTexCoord(0.63183594, 0.69238281, 0.61914063, 0.74023438)
	crest.ring:SetTexture(GUILD_ART)
	crest.ring:SetTexCoord(0.63183594, 0.69238281, 0.74414063, 0.86523438)
	crest.emblem:SetSize(EMBLEM * 0.93, EMBLEM * 1.07)
	local info
	if C_GuildInfo and C_GuildInfo.GetGuildTabardInfo then
		local ok, result = pcall(C_GuildInfo.GetGuildTabardInfo, "player")
		info = ok and type(result) == "table" and result or nil
	end
	if info and info.emblemFileID and SetLargeGuildTabardTextures
		and pcall(SetLargeGuildTabardTextures, "player", crest.emblem, crest.circle, crest.ring, info) then
		return
	end
	crest.circle:SetVertexColor(0.22, 0.21, 0.18)
	crest.ring:SetVertexColor(0.2, 0.2, 0.2)
	crest.emblem:SetTexture("Interface\\GuildFrame\\GuildLogo-NoLogo")
	crest.emblem:SetTexCoord(0, 1, 0, 1)
	crest.emblem:SetVertexColor(1, 1, 1)
	crest.emblem:SetSize(EMBLEM * 0.77, EMBLEM * 0.77)
end

-- the addon's own line icons (Media\Nav), tinted by the code
local NAV = "Interface\\AddOns\\GuildEconomy\\Media\\Nav\\"

local ICONS = {
	sync = NAV .. "sync",
	options = NAV .. "options",
	github = NAV .. "github",
	home = NAV .. "home",
	profs = NAV .. "profs",
	orders = NAV .. "orders",
	cds = NAV .. "cds",
	bank = NAV .. "bank",
}

local function ShowPage(key)
	if not pages[key] then
		key = pages.home and "home" or pageOrder[1]
		if not key then
			return
		end
	end
	current = key
	for k, page in pairs(pages) do
		page:SetShown(k == key)
		pageButtons[k]:SetSelected(k == key)
	end
	local page = pages[key]
	titleText:SetText(page.title)
	infoText:SetText(page.info or "")
	if page.OnShowPage then
		page.OnShowPage()
	end
end
UI.ShowPage = ShowPage

local function AddPage(key, label, build)
	local page = CreateFrame("Frame", nil, panel.content)
	page:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -48)
	page:SetPoint("BOTTOMRIGHT", panel.content, "BOTTOMRIGHT", 0, 0)
	page:Hide()
	page.title = label
	function page:SetInfo(text)
		self.info = text
		if current == key then
			infoText:SetText(text or "")
		end
	end
	build(page)
	pages[key] = page
	local b = W.NavButton(rail, label, ICONS[key])
	b:SetPoint("TOPLEFT", rail, "TOPLEFT", 0, -72 - #pageOrder * 38)
	b:SetPoint("RIGHT", rail, "RIGHT", 0, 0)
	b:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		ShowPage(key)
	end)
	pageButtons[key] = b
	pageOrder[#pageOrder + 1] = key
end

-- People in the guild with professions, and how many of them use Guild Economy
local function UpdateRailStatus()
	local g = P.Guild()
	local withAddon, total = 0, 0
	for key, m in pairs(g and g.members or {}) do
		if P.InGuild(key) then
			if next(m.profs or {}) then
				total = total + 1
			end
			if m.addon and not P.IsMine(key) then
				withAddon = withAddon + 1
			end
		end
	end
	rail.status:SetText(G.ONLINE .. " " .. format(L["%d with Guild Economy"], withAddon))
	rail.crafters:SetText(format(L["%d crafters in the guild"], total))
	rail.guild:SetText(G.GuildName() or "")
end

-- The addon's web page. The game can't open a browser, so it is shown selected in a small window,
-- ready to copy with Ctrl+C.
local WEBSITE = "https://github.com/Zirthx/GuildEconomy"
local linkWindow

function UI.ShowLink()
	if not linkWindow then
		local f = W.Window("GuildEconomyLinkWindow", UIParent, 400, 150, "GitHub")
		f:SetPoint("CENTER", 0, 120)
		f:SetFrameStrata("DIALOG")
		f:SetToplevel(true)
		f:SetMovable(true)
		f:SetClampedToScreen(true)
		tinsert(UISpecialFrames, "GuildEconomyLinkWindow")
		local text = W.Text(f, "GameFontHighlight")
		text:SetPoint("TOPLEFT", 16, -42)
		text:SetPoint("RIGHT", -16, 0)
		text:SetText(L["Code, updates and where to report a problem:"])
		local box = W.Input(f, 368, 0)
		box:SetPoint("TOPLEFT", 16, -66)
		-- read-only: anything typed goes back to the link, and it is always fully selected
		box:SetScript("OnTextChanged", function(self, typed)
			if typed then
				self:SetText(WEBSITE)
				self:HighlightText()
			end
		end)
		box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
		box:SetScript("OnEscapePressed", function() f:Hide() end)
		box:SetScript("OnEnterPressed", function() f:Hide() end)
		f.box = box
		local hint = W.Text(f, "GameFontDisableSmall")
		hint:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -10)
		hint:SetPoint("RIGHT", -16, 0)
		hint:SetText(L["Press Ctrl+C to copy it, then paste it in your browser."])
		linkWindow = f
	end
	linkWindow.box:SetText(WEBSITE)
	linkWindow:Show()
	linkWindow.box:SetFocus()
	linkWindow.box:HighlightText()
end

local function BuildRail()
	rail = CreateFrame("Frame", nil, panel)
	rail:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -1)
	rail:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 1, 1)
	rail:SetWidth(RAIL_WIDTH)
	W.Solid(rail, "BACKGROUND", W.COLORS.rail):SetAllPoints()
	local edge = W.Solid(rail, "BORDER", { 1, 1, 1, 0.07 })
	edge:SetPoint("TOPRIGHT")
	edge:SetPoint("BOTTOMRIGHT")
	edge:SetWidth(1)

	-- the guild's emblem (circle, ring and emblem in the tabard's colours) and its name
	local crest = CreateFrame("Frame", nil, rail)
	crest:SetSize(EMBLEM, EMBLEM)
	crest:SetPoint("TOPLEFT", rail, "TOPLEFT", 7, -16)
	crest.circle = crest:CreateTexture(nil, "BACKGROUND")
	crest.circle:SetAllPoints()
	crest.emblem = crest:CreateTexture(nil, "ARTWORK")
	crest.emblem:SetPoint("CENTER", 0, -0.5)
	crest.ring = crest:CreateTexture(nil, "OVERLAY")
	crest.ring:SetSize(EMBLEM, EMBLEM - 0.5)
	crest.ring:SetPoint("TOP", 0, -0.5)
	rail.crest = crest
	rail.guild = W.Text(rail, "GameFontNormal")
	rail.guild:SetPoint("LEFT", crest, "RIGHT", 7, 0)
	rail.guild:SetPoint("RIGHT", rail, "RIGHT", -8, 0)
	rail.guild:SetSpacing(1)
	if rail.guild.SetMaxLines then
		rail.guild:SetMaxLines(2)
	end

	rail.status = W.Text(rail, "GameFontHighlightSmall")
	rail.status:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 13, 64)
	rail.status:SetPoint("RIGHT", rail, "RIGHT", -8, 0)
	rail.status:SetWordWrap(false)
	rail.crafters = W.Text(rail, "GameFontDisableSmall")
	rail.crafters:SetPoint("TOPLEFT", rail.status, "BOTTOMLEFT", 0, -5)
	rail.crafters:SetPoint("RIGHT", rail, "RIGHT", -8, 0)
	rail.crafters:SetWordWrap(false)

	rail.sync = W.GlyphButton(rail, ICONS.sync, 18, L["Sync with the guild"],
		L["Requests fresh data from everyone online: professions, recipes, orders, cooldowns and bank history."])
	rail.sync:SetScript("OnClick", function()
		G.Print(P.SyncNow() and L["Requesting data from the guild..."] or L["Your guild is not known yet."])
	end)
	rail.options = W.GlyphButton(rail, ICONS.options, 18, L["Options"], L["Guild Economy options."])
	rail.options:SetScript("OnClick", function() G.OpenOptions() end)
	rail.github = W.GlyphButton(rail, ICONS.github, 18, "GitHub",
		L["The addon's page: code, updates and where to report a problem."])
	rail.github:SetScript("OnClick", function() UI.ShowLink() end)
	-- bottom corner: sync, options and GitHub in a row, the version small under them
	for i, b in ipairs({ rail.sync, rail.options, rail.github }) do
		b:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 10 + (i - 1) * 30, 22)
	end
	rail.version = W.Text(rail, "GameFontDisableSmall")
	rail.version:SetPoint("BOTTOMLEFT", rail, "BOTTOMLEFT", 15, 8)
	rail.version:SetText("v" .. G.VERSION)
	rail.version:SetAlpha(0.8)
end

local function BuildPanel()
	panel = CreateFrame("Frame", "GuildEconomyPanel", UIParent)
	panel:EnableMouse(true)
	panel:Hide()
	W.Skin(panel, W.COLORS.bg, { 0, 0, 0, 0.6 })

	BuildRail()
	local content = CreateFrame("Frame", nil, panel)
	content:SetPoint("TOPLEFT", rail, "TOPRIGHT", 16, -12)
	content:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 10)
	panel.content = content
	titleText = W.Text(content, "GameFontHighlightLarge")
	titleText:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -2)
	infoText = W.Text(content, "GameFontDisableSmall")
	infoText:SetPoint("TOPLEFT", titleText, "BOTTOMLEFT", 0, -6)
	infoText:SetPoint("RIGHT", content, "RIGHT", 0, 0)
	infoText:SetWordWrap(false)

	AddPage("home", L["Home"], P.BuildHomePage)
	AddPage("profs", L["Crafting"], BuildCraftPage)
	AddPage("orders", L["Orders"], P.BuildOrdersPage)
	AddPage("cds", L["Cooldowns"], P.BuildCooldownsPage)
	if G.Bank.BuildView then
		AddPage("bank", L["Bank"], function(page)
			local view = G.Bank.BuildView(page)
			page.OnShowPage = view.Refresh
		end)
	end

	-- the emblem may not be known yet when the panel is built, or the guild may change it
	G.On("PLAYER_GUILD_UPDATE", function()
		if panel:IsShown() then
			PaintCrest(rail.crest)
			UpdateRailStatus()
		end
	end)
	panel:SetScript("OnShow", function()
		PaintCrest(rail.crest)
		UpdateRailStatus()
		ShowPage(current)
		UI.UpdateBadge()
	end)
end

function UI.UpdateBadge()
	local forMe = P.OrdersForMeCount and P.OrdersForMeCount() or 0
	-- the coin on the guild window shows it even when our window was never opened
	if guildTab and guildTab.badge then
		guildTab.badge:SetText(forMe > 0 and (G.RED .. forMe .. "|r") or "")
	end
	if not panel then
		return
	end
	-- the menu counters are only seen with the window open: counted again every time it opens
	if not panel.geBadgeHook then
		panel.geBadgeHook = true
		panel:HookScript("OnShow", function() UI.UpdateBadge() end)
	end
	if not panel:IsShown() then
		return
	end
	if pageButtons.orders then
		pageButtons.orders:SetCount(forMe)
	end
	if pageButtons.cds then
		pageButtons.cds:SetCount(P.ReadyCooldownCount and P.ReadyCooldownCount() or 0)
	end
	if pageButtons.home then
		pageButtons.home:SetCount(P.HomeTaskCount and P.HomeTaskCount() or 0)
	end
	if rail then
		UpdateRailStatus()
	end
end

----------------------------------------------------------------------------------------------------
-- The window (built the first time it is opened)
----------------------------------------------------------------------------------------------------

local function BuildWindow()
	window = W.Window("GuildEconomyFrame", UIParent, 1100, 660)
	window:SetPoint("CENTER")
	window:SetFrameStrata("HIGH")
	window:SetToplevel(true)
	window:SetMovable(true)
	window:SetResizable(true)
	if window.SetResizeBounds then
		window:SetResizeBounds(900, 500, 1800, 1200)
	end
	window:SetClampedToScreen(true)
	window:Hide()
	tinsert(UISpecialFrames, "GuildEconomyFrame")

	W.ResizeGrip(window)

	if not panel then
		BuildPanel()
	end
	panel:SetParent(window)
	panel:ClearAllPoints()
	panel:SetPoint("TOPLEFT", window, "TOPLEFT", 1, -27)
	panel:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -1, 1)
	panel:SetFrameStrata(window:GetFrameStrata())
	panel:SetFrameLevel(window:GetFrameLevel() + 5)

	window:SetScript("OnShow", function()
		W.SetWindowTitle(window, G.GuildName())
		panel:Show()
	end)
	window:SetScript("OnHide", function()
		panel:Hide()
	end)
end

function UI.OpenLarge(page)
	if not IsInGuild() then
		return G.Print(L["You are not in a guild."])
	end
	if page then
		current = page
	end
	if not window then
		BuildWindow()
	end
	-- opening it paints the page; already open, only the page changes
	if window:IsShown() then
		ShowPage(current)
	else
		window:Show()
	end
end

function UI.Toggle(page)
	if window and window:IsShown() and (not page or page == current) then
		window:Hide()
		return
	end
	UI.OpenLarge(page)
end

----------------------------------------------------------------------------------------------------
-- Coin on the side of the Guild & Communities window: opens or closes the window
----------------------------------------------------------------------------------------------------

local CF

-- Under the last side tab of the guild window (Blizzard's and any the server adds)
local function PlaceGuildTab()
	local right = CF:GetRight()
	local last
	if right then
		for _, child in ipairs({ CF:GetChildren() }) do
			if child ~= guildTab and child:GetObjectType() == "CheckButton" and child:IsShown() then
				local left, w = child:GetLeft(), child:GetWidth() or 0
				if left and left >= right - 10 and w >= 24 and w <= 48
					and (not last or (child:GetTop() or 0) < (last:GetTop() or 0)) then
					last = child
				end
			end
		end
	end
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
end

local function SetupGuildFrame()
	CF = CommunitiesFrame
	if not CF or guildTab then
		return
	end
	guildTab = CreateFrame("Button", "GuildEconomyGuildTab", CF)
	guildTab:SetSize(32, 32)
	local tabBg = guildTab:CreateTexture(nil, "BACKGROUND")
	tabBg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
	tabBg:SetSize(64, 64)
	tabBg:SetPoint("TOPLEFT", -3, 11)
	guildTab.icon = guildTab:CreateTexture(nil, "ARTWORK")
	guildTab.icon:SetAllPoints()
	guildTab.icon:SetTexture(W.LOGO)
	local hl = guildTab:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	hl:SetBlendMode("ADD")
	guildTab.badge = W.Text(guildTab, "GameFontNormal")
	guildTab.badge:SetPoint("TOPRIGHT", 4, 4)
	guildTab:Hide()
	guildTab:SetScript("OnClick", function() UI.Toggle() end)
	guildTab:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(G.ACCENT .. "Guild Economy|r")
		GameTooltip:Show()
	end)
	guildTab:SetScript("OnLeave", GameTooltip_Hide)

	-- the side tabs move when the window changes size or mode: the coin follows them
	local function Relayout()
		C_Timer.After(0, function()
			if CF:IsShown() then
				PlaceGuildTab()
			end
		end)
	end
	CF:HookScript("OnShow", Relayout)
	CF:HookScript("OnSizeChanged", Relayout)
	if CF.SetDisplayMode then
		hooksecurefunc(CF, "SetDisplayMode", Relayout)
	end
	if CF.CommunitiesList then
		CF.CommunitiesList:HookScript("OnShow", Relayout)
		CF.CommunitiesList:HookScript("OnHide", Relayout)
	end
	Relayout()
	UI.UpdateBadge()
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
G.Listen("RepChanged", refreshSoon)
-- Item data arrives in bursts (a whole profession at once): at most one repaint every 0.2 s, and
-- on the Crafting page only the rows on screen are repainted, without building the lists again
local function RepaintCraftRows()
	local ok = true
	if catalog and catalog.ForEachFrame then
		ok = pcall(catalog.ForEachFrame, catalog, function(frame, e) InitCatalogRow(frame, e or frame:GetElementData()) end) and ok
	end
	if detail and detail.list.ForEachFrame then
		ok = pcall(detail.list.ForEachFrame, detail.list, function(frame, e) InitRecipeRow(frame, e or frame:GetElementData()) end) and ok
	end
	return ok
end

local itemsPending = false
G.On("GET_ITEM_INFO_RECEIVED", function()
	if itemsPending or not (panel and panel:IsVisible()) then
		return
	end
	itemsPending = true
	C_Timer.After(0.2, function()
		itemsPending = false
		if not (panel and panel:IsVisible()) then
			return
		end
		if current ~= "profs" or not RepaintCraftRows() then
			refreshSoon()
		end
	end)
end)

G.Listen("Loaded", function()
	G.opts.window = nil -- left over from the old docked mode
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
