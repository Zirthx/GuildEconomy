-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Profesiones: datos de la hermandad, mis profesiones y recetas, indices de busqueda.
--
--   G.db.prof.guilds[hermandad] = { members = {}, mine = {}, orders = {} }
--     miembro = { class, addon, ver, t, seen, alts = {}, cds = {}, profs = { [skillLine] = prof } }
--     prof    = { name, icon, rank, max, spec, hash, ts, link, recipes = { [receta] = true } }
--   G.db.prof.out[receta]  = objeto fabricado (0 = ninguno, p. ej. encantamientos)
--   G.db.prof.rcat[receta] = categoria; G.db.prof.cats[categoria] = nombre
--   G.db.prof.all[skill]   = { list = { [receta] = categoria }, mine = leida por mi cliente }
--   G.db.prof.vendors[objeto] = { p = precio, n = vendedor, z = zona, m = mapa, x, y, mine }

local _, G = ...
local P = G.Prof
local ok = G.ok

P.STALE_DAYS = 30

function P.DB()
	local db = G.db and G.db.prof
	if not db then
		return nil
	end
	db.guilds = db.guilds or {}
	db.out = db.out or {}
	db.rcat = db.rcat or {}
	db.cats = db.cats or {}
	db.cparent = db.cparent or {}   -- [category] = parent category (as in the profession window)
	db.corder = db.corder or {}     -- [category] = position in the profession window
	db.rord = db.rord or {}         -- [recipe] = position in the profession window
	db.catSkill = db.catSkill or {} -- [skill] = true once the categories of that profession are known
	db.catLoc = db.catLoc or {}     -- [category] = game language of its saved name ("enUS", "esES"...)
	db.catSkillLoc = db.catSkillLoc or {} -- [skill] = language its category names are known in
	db.all = db.all or {}
	db.vendors = db.vendors or {}
	db.cdRecipes = db.cdRecipes or {}
	return db
end

function P.Guild()
	local name, db = G.GuildName(), P.DB()
	if not (name and db) then
		return nil
	end
	local g = db.guilds[name]
	if not g then
		g = {}
		db.guilds[name] = g
	end
	g.members = g.members or {}
	g.mine = g.mine or {}
	g.orders = g.orders or {}
	return g
end

function P.Member(key, create)
	local g = P.Guild()
	if not (g and key) then
		return nil
	end
	local m = g.members[key]
	if not m and create then
		m = { profs = {} }
		g.members[key] = m
	end
	if m then
		m.profs = m.profs or {}
	end
	return m
end

function P.MyMember()
	return G.Me() and P.Member(G.Me(), true)
end

function P.Colored(key)
	local m = P.Member(key)
	return G.Colored(key, m and m.class)
end

-- Huella de un conjunto de recetas: cambia en cuanto se aprende o se olvida una
function P.Hash(recipes)
	local ids = {}
	for id in pairs(recipes or {}) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	local h = 7
	for i = 1, #ids do
		h = (h * 31 + ids[i]) % 2147483647
	end
	return #ids .. "." .. h
end

----------------------------------------------------------------------------------------------------
-- Alters
-- Los mios se conocen con seguridad (el archivo de datos es de la cuenta). Los de otro jugador solo
-- cuentan si los dos personajes se declaran mutuamente.
----------------------------------------------------------------------------------------------------

function P.IsMine(key)
	local g = P.Guild()
	return key ~= nil and (G.IsMe(key) or (g ~= nil and g.mine[key] == true))
end

function P.AltsOf(key)
	local g, out = P.Guild(), {}
	if not (g and key) then
		return out
	end
	if P.IsMine(key) then
		for k in pairs(g.mine) do
			if k ~= key then
				out[#out + 1] = k
			end
		end
		return out
	end
	local m = g.members[key]
	for k in pairs(m and m.alts or {}) do
		local other = g.members[k]
		if k ~= key and other and other.alts and other.alts[key] then
			out[#out + 1] = k
		end
	end
	return out
end

-- El mismo jugador (personaje o alter)
function P.SamePlayer(a, b)
	if not (a and b) then
		return false
	end
	if a == b then
		return true
	end
	for _, k in ipairs(P.AltsOf(a)) do
		if k == b then
			return true
		end
	end
	return false
end

-- Personaje conectado de ese jugador (el mismo o un alter), o nil
function P.OnlineChar(key)
	if not key then
		return nil
	end
	if G.IsOnline(key) then
		return key
	end
	for _, k in ipairs(P.AltsOf(key)) do
		if G.IsOnline(k) then
			return k
		end
	end
	return nil
end

----------------------------------------------------------------------------------------------------
-- Especializaciones (hechizos aprendidos de cada profesion)
----------------------------------------------------------------------------------------------------

P.SPECS = {
	[164] = { 9788, 9787, 17039, 17040, 17041 }, -- herreria: armero, forjador de armas y maestros
	[165] = { 10656, 10658, 10660 },             -- peleteria: escamas de dragon, elemental, tribal
	[202] = { 20219, 20222 },                    -- ingenieria: gnomica, goblin
	[171] = { 28672, 28675, 28677 },             -- alquimia (si el servidor la ofrece)
	[197] = { 26797, 26798, 26801 },             -- sastreria (si el servidor la ofrece)
}

local function SpellKnown(id)
	for _, fn in ipairs({ C_SpellBook and C_SpellBook.IsSpellKnown or false, IsPlayerSpell or false, IsSpellKnown or false }) do
		if fn then
			local good, known = pcall(fn, id)
			if good and ok(known) and known == true then
				return true
			end
		end
	end
	return false
end

local function MySpec(skill)
	local out = {}
	for _, id in ipairs(P.SPECS[skill] or {}) do
		if SpellKnown(id) then
			out[#out + 1] = id
		end
	end
	return #out > 0 and table.concat(out, ".") or nil
end

function P.CleanSpec(skill, text)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	local valid, out = {}, {}
	for _, id in ipairs(P.SPECS[skill] or {}) do
		valid[id] = true
	end
	for id in text:gmatch("%d+") do
		if valid[tonumber(id)] and #out < 3 then
			out[#out + 1] = id
		end
	end
	return #out > 0 and table.concat(out, ".") or nil
end

function P.SpecText(p)
	if not (p and p.spec) then
		return nil
	end
	local names = {}
	for id in p.spec:gmatch("%d+") do
		local n = C_Spell.GetSpellName(tonumber(id))
		if n and n ~= "" then
			names[#names + 1] = n
		end
	end
	return #names > 0 and table.concat(names, ", ") or nil
end

----------------------------------------------------------------------------------------------------
-- Nombres en el idioma de mi cliente
----------------------------------------------------------------------------------------------------

local profNames = {}
function P.ProfName(skill, fallback)
	if not skill then
		return fallback or "?"
	end
	if profNames[skill] == nil then
		local T, name = C_TradeSkillUI, nil
		if T and T.GetTradeSkillDisplayName then
			local good, n = pcall(T.GetTradeSkillDisplayName, skill)
			if good and type(n) == "string" and n ~= "" then
				name = n
			end
		end
		if not name and T and T.GetProfessionInfoBySkillLineID then
			local good, info = pcall(T.GetProfessionInfoBySkillLineID, skill)
			if good and info and type(info.professionName) == "string" and info.professionName ~= "" then
				name = info.professionName
			end
		end
		profNames[skill] = name or false
	end
	return profNames[skill] or fallback or ("#" .. skill)
end

----------------------------------------------------------------------------------------------------
-- Mis profesiones
----------------------------------------------------------------------------------------------------

function P.UpdateMyProfs()
	local me = P.MyMember()
	if not me then
		return false
	end
	me.addon, me.ver, me.class = true, G.VERSION, select(2, UnitClass("player"))
	local changed, seen = false, {}
	local list = { GetProfessions() }
	for i = 1, 6 do
		local idx = list[i]
		if idx then
			local name, icon, rank, max, _, _, skill = GetProfessionInfo(idx)
			if ok(skill) and skill and ok(rank) and ok(max) and ok(name) then
				local p = me.profs[skill]
				if not p then
					p = { recipes = {}, ts = 0 }
					me.profs[skill] = p
					changed = true
				end
				local spec = MySpec(skill)
				if p.rank ~= rank or p.max ~= max or p.spec ~= spec or p.name ~= name then
					changed = true
				end
				p.name, p.icon, p.rank, p.max, p.spec = name, icon, rank, max, spec
				p.hash = p.hash or P.Hash(p.recipes)
				seen[skill] = true
			end
		end
	end
	for skill in pairs(me.profs) do
		if not seen[skill] then
			me.profs[skill] = nil
			changed = true
		end
	end
	return changed
end

-- Sé hacer esta receta (este personaje)
function P.KnowsRecipe(key, rid)
	local m = P.Member(key)
	for _, p in pairs(m and m.profs or {}) do
		if p.recipes and p.recipes[rid] then
			return true
		end
	end
	return false
end

-- Algun personaje mio sabe hacerla
function P.ICanCraft(rid)
	local g = P.Guild()
	for k in pairs(g and g.mine or {}) do
		if P.KnowsRecipe(k, rid) then
			return true
		end
	end
	return G.Me() ~= nil and P.KnowsRecipe(G.Me(), rid)
end

----------------------------------------------------------------------------------------------------
-- Recetas: datos del juego (validos tambien para las recetas de otros miembros)
----------------------------------------------------------------------------------------------------

function P.RecipeOutput(rid)
	local db = P.DB()
	local cached = db and db.out[rid]
	if cached then
		return cached
	end
	local item = 0
	local T = C_TradeSkillUI
	if T and T.GetRecipeSchematic then
		local good, s = pcall(T.GetRecipeSchematic, rid, false)
		if good and s and s.outputItemID then
			item = s.outputItemID
		end
	end
	if db and (item > 0 or C_Spell.GetSpellName(rid)) then
		db.out[rid] = item
	end
	return item
end

function P.RecipeExists(rid)
	local n = C_Spell.GetSpellName(rid)
	return type(n) == "string" and n ~= ""
end

function P.RecipeName(rid)
	local name = C_Spell.GetSpellName(rid)
	if not name or name == "" then
		local item = P.RecipeOutput(rid)
		name = item > 0 and C_Item.GetItemNameByID(item) or nil
	end
	return name or ("#" .. rid)
end

function P.RecipeIcon(rid)
	local item = P.RecipeOutput(rid)
	return (item > 0 and C_Item.GetItemIconByID(item)) or C_Spell.GetSpellTexture(rid) or 134400
end

function P.QualityHex(item)
	if item and item > 0 then
		local q = C_Item.GetItemQualityByID(item)
		if q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] then
			return ITEM_QUALITY_COLORS[q].hex
		end
		C_Item.RequestLoadItemDataByID(item)
	end
	return "|cffffffff"
end

function P.RecipeColored(rid)
	return P.QualityHex(P.RecipeOutput(rid)) .. P.RecipeName(rid) .. "|r"
end

function P.RecipeLink(rid)
	local item = P.RecipeOutput(rid)
	if item > 0 then
		local _, link = C_Item.GetItemInfo(item)
		if link then
			return link
		end
	end
	return (C_Spell.GetSpellLink and C_Spell.GetSpellLink(rid)) or P.RecipeName(rid)
end

function P.ItemName(item)
	local name = C_Item.GetItemNameByID(item)
	if not name then
		C_Item.RequestLoadItemDataByID(item)
	end
	return name or ("#" .. item)
end

function P.RecipeCategory(rid)
	local db = P.DB()
	local cat = db and db.rcat[rid]
	return cat and db.cats[cat] or nil
end

----------------------------------------------------------------------------------------------------
-- Camp workshops of WoW Forever (sharpening wheel, anvil, master forge...): recipes of the
-- profession's "Camping" category. Value: profession skill needed to learn it.
----------------------------------------------------------------------------------------------------

P.STATIONS = {
	[1230564] = 20, [1263005] = 140, [1263078] = 300, -- alchemy
	[1230171] = 20, [1263041] = 140, [1263073] = 300, -- blacksmithing
	[1230643] = 20, [1263056] = 140, [1263082] = 300, -- enchanting
	[1230656] = 20, [1263034] = 140, [1263083] = 300, -- engineering
	[1229705] = 20, [1262980] = 140, [1263070] = 300, -- herbalism
	[1229432] = 20, [1263031] = 140, [1263079] = 300, -- leatherworking
	[1230161] = 20, [1262975] = 140, [1263071] = 300, -- mining
	[1229517] = 20, [1262985] = 140, [1262982] = 300, -- skinning
	[1229504] = 20, [1263425] = 20, [1263032] = 140, [1263080] = 300, -- tailoring (banner: Horde, Alliance)
	[1229737] = 1, [1283400] = 90, [1262978] = 140, [1291341] = 200, [1263067] = 300, -- cooking
	[1230117] = 20, [1262996] = 140, [1263001] = 300, -- first aid
}
-- "Camping" categories seen in the game (any language), for workshops missing from the list above
local CAMP_CATS = { [2489] = true, [2529] = true, [2535] = true, [2591] = true, [2714] = true, [2717] = true }

local function IsCampCategory(db, cat)
	local depth = 0
	while cat and cat ~= 0 and depth < 6 do
		if CAMP_CATS[cat] then
			return true
		end
		local name = db.cats[cat]
		if name and (name:lower():find("camp", 1, true) or name:find("Лагер", 1, true) or name:find("лагер", 1, true)) then
			return true
		end
		cat = db.cparent[cat]
		depth = depth + 1
	end
	return false
end

function P.IsStation(rid)
	if P.STATIONS[rid] then
		return true
	end
	local db = P.DB()
	return db ~= nil and IsCampCategory(db, db.rcat[rid])
end

-- Skill needed to learn a workshop (nil if unknown)
function P.StationLevel(rid)
	return P.STATIONS[rid]
end

local function ByLevel(a, b)
	local x, y = P.StationLevel(a) or 0, P.StationLevel(b) or 0
	if x ~= y then
		return x < y
	end
	return a < b
end

-- Workshops among a profession's learned recipes, from the basic one to the best
function P.StationsOf(p)
	local out = {}
	for rid in pairs(p and p.recipes or {}) do
		if P.IsStation(rid) then
			out[#out + 1] = rid
		end
	end
	table.sort(out, ByLevel)
	return out
end

-- Workshops of a profession in the guild: { { rid, crafters = { key, ... } }, ... }
function P.GuildStations(skill)
	local g, byRid, out = P.Guild(), {}, {}
	for key, m in pairs(g and g.members or {}) do
		local p = m.profs and m.profs[skill]
		for _, rid in ipairs(P.StationsOf(p)) do
			if not byRid[rid] then
				byRid[rid] = { rid = rid, crafters = {} }
				out[#out + 1] = byRid[rid]
			end
			table.insert(byRid[rid].crafters, key)
		end
	end
	table.sort(out, function(a, b) return ByLevel(a.rid, b.rid) end)
	for _, e in ipairs(out) do
		P.SortCrafters(e.crafters)
	end
	return out
end

-- Categories of a recipe from the top one down to its own: { { id, name, order }, ... }
-- (empty when unknown)
function P.CategoryPath(rid)
	local db = P.DB()
	local path = {}
	local cat, depth = db and db.rcat[rid], 0
	while cat and cat ~= 0 and depth < 6 do
		-- a name in another language: try to get it in mine from my own game first
		if db.catLoc[cat] ~= G.LOCALE then
			P.LocalCategoryName(cat)
		end
		local name = db.cats[cat]
		if not name then
			break
		end
		table.insert(path, 1, { id = cat, name = name, order = db.corder[cat] or 9999 })
		cat = db.cparent[cat]
		depth = depth + 1
	end
	return path
end

-- Language of a saved category name. Names saved before languages were recorded came from my
-- own game when the profession is mine; otherwise their language is unknown.
function P.CategoryLocale(cat, skill)
	local db = P.DB()
	local loc = db and db.catLoc[cat]
	if loc then
		return loc
	end
	local all = db and skill and db.all[skill]
	return (all and all.mine) and G.LOCALE or nil
end

-- Categories used by a profession's full recipe list, to share them, with their names in the
-- language `loc` (default: my game's): { "@loc", "cat:parent:order:name", ... } (numbers in base 36).
-- Returns an empty list when no name is known in that language.
function P.CategoryEntries(skill, loc)
	loc = loc or G.LOCALE
	local db = P.DB()
	local all = db and db.all[skill]
	local seen, out = {}, {}
	for _, cat in pairs(all and all.list or {}) do
		local depth = 0
		while cat and cat ~= 0 and not seen[cat] and depth < 6 do
			seen[cat] = true
			if db.cats[cat] and P.CategoryLocale(cat, skill) == loc then
				out[#out + 1] = table.concat({ G.B36(cat), G.B36(db.cparent[cat] or 0), G.B36(db.corder[cat] or 9999),
					G.Clean(db.cats[cat]) }, ":")
			end
			cat = db.cparent[cat]
			depth = depth + 1
		end
	end
	if #out > 0 then
		table.insert(out, 1, "@" .. loc)
	end
	return out
end

local reagentCache = {}
-- Componentes obligatorios: { { item = id, qty = n }, ... }
function P.Reagents(rid)
	if reagentCache[rid] then
		return reagentCache[rid]
	end
	local out = {}
	local T = C_TradeSkillUI
	local good, s = false, nil
	if T and T.GetRecipeSchematic then
		good, s = pcall(T.GetRecipeSchematic, rid, false)
	end
	if good and s then
		for _, slot in ipairs(s.reagentSlotSchematics or {}) do
			local r = slot.reagents and slot.reagents[1]
			if r and r.itemID and slot.required ~= false and (slot.quantityRequired or 0) > 0 then
				out[#out + 1] = { item = r.itemID, qty = slot.quantityRequired }
			end
		end
		reagentCache[rid] = out
	end
	return out
end

-- Cuantos objetos fabrica una vez la receta (minimo 1)
function P.RecipeYield(rid)
	local T = C_TradeSkillUI
	if T and T.GetRecipeSchematic then
		local good, s = pcall(T.GetRecipeSchematic, rid, false)
		if good and s and s.quantityMin and s.quantityMin > 0 then
			return s.quantityMin
		end
	end
	return 1
end

----------------------------------------------------------------------------------------------------
-- Indices: objeto -> quien lo fabrica, receta -> quien la sabe, objeto -> es componente
----------------------------------------------------------------------------------------------------

local index

function P.InvalidateIndex()
	index = nil
end

local function BuildIndex()
	index = { byItem = {}, byRecipe = {} }
	local g, db = P.Guild(), P.DB()
	if not (g and db) then
		return index
	end
	for key, m in pairs(g.members) do
		for _, p in pairs(m.profs or {}) do
			for rid in pairs(p.recipes or {}) do
				local list = index.byRecipe[rid]
				if not list then
					list = {}
					index.byRecipe[rid] = list
				end
				list[#list + 1] = key
				local item = db.out[rid]
				if item and item > 0 then
					index.byItem[item] = index.byItem[item] or {}
					index.byItem[item][key] = rid
				end
			end
		end
	end
	return index
end

local function Index()
	return index or BuildIndex()
end

function P.SortCrafters(list)
	table.sort(list, function(a, b)
		if G.opts.onlineFirst then
			local oa, ob = P.OnlineChar(a) ~= nil, P.OnlineChar(b) ~= nil
			if oa ~= ob then
				return oa
			end
		end
		return a < b
	end)
	return list
end

function P.CraftersOfRecipe(rid)
	local out = {}
	for _, k in ipairs(Index().byRecipe[rid] or {}) do
		out[#out + 1] = k
	end
	return P.SortCrafters(out)
end

function P.CraftersOfItem(item)
	local byItem = Index().byItem[item]
	if not byItem then
		return {} -- most items: nobody crafts them
	end
	local out = {}
	for k in pairs(byItem) do
		out[#out + 1] = k
	end
	return P.SortCrafters(out)
end

-- Completa en segundo plano los objetos fabricados que aun no estan en cache
local outputQueue, outputRunning = {}, false
local function PumpOutputs()
	local db = P.DB()
	local n = 0
	-- a few per frame, so reading a long list (first sync) never causes a hitch
	while #outputQueue > 0 and n < 20 do
		local rid = table.remove(outputQueue)
		if db.out[rid] == nil then
			P.RecipeOutput(rid)
		end
		n = n + 1
	end
	if #outputQueue > 0 then
		C_Timer.After(0.05, PumpOutputs)
	else
		outputRunning = false
		P.InvalidateIndex()
		G.Notify("ProfDataChanged")
	end
end

function P.QueueOutputs(recipes)
	local db = P.DB()
	for rid in pairs(recipes or {}) do
		if db.out[rid] == nil then
			outputQueue[#outputQueue + 1] = rid
		end
	end
	if #outputQueue > 0 and not outputRunning then
		outputRunning = true
		C_Timer.After(0.1, PumpOutputs)
	end
end

----------------------------------------------------------------------------------------------------
-- Recetas que nadie de la hermandad (con Guild Economy) ha aprendido
----------------------------------------------------------------------------------------------------

-- mine = true: la lista leida por mi cliente sustituye a la que hubiera; si no, solo se anade
function P.SetAllRecipes(skill, list, mine)
	local db = P.DB()
	if not (db and skill) then
		return
	end
	local cur = db.all[skill]
	if mine then
		db.all[skill] = { list = list, mine = true }
		return
	end
	if cur and cur.mine then
		return
	end
	cur = cur or { list = {} }
	for rid, cat in pairs(list) do
		if cur.list[rid] == nil then
			cur.list[rid] = cat
		end
	end
	db.all[skill] = cur
end

-- Devuelve las recetas que faltan y cuantos artesanos de esa profesion no tienen recetas conocidas
function P.MissingRecipes(skill)
	local db, g = P.DB(), P.Guild()
	local all = db and db.all[skill]
	if not (all and g) then
		return nil, 0
	end
	local known, unknown = {}, 0
	for _, m in pairs(g.members) do
		local p = m.profs and m.profs[skill]
		if p then
			if m.addon and p.recipes and next(p.recipes) then
				for rid in pairs(p.recipes) do
					known[rid] = true
				end
			else
				unknown = unknown + 1
			end
		end
	end
	local out = {}
	for rid in pairs(all.list) do
		if not known[rid] and P.RecipeExists(rid) then
			out[#out + 1] = rid
		end
	end
	return out, unknown
end

----------------------------------------------------------------------------------------------------
-- Lectura de mis recetas al abrir mi ventana de profesion
----------------------------------------------------------------------------------------------------

local function CategoryInfo(cat)
	local T = C_TradeSkillUI
	if not (T and T.GetCategoryInfo) then
		return nil
	end
	local good, info = pcall(T.GetCategoryInfo, cat)
	if good and info and type(info.name) == "string" and info.name ~= "" then
		return info
	end
	return nil
end

-- Asks my own game for a category's name, so it is shown in my language. The game may only know
-- the categories of a profession that has been open in this session: each one is tried once.
local localTried = {}
function P.LocalCategoryName(cat)
	if localTried[cat] then
		return nil
	end
	localTried[cat] = true
	local info = CategoryInfo(cat)
	local db = P.DB()
	if not (info and db) then
		return nil
	end
	db.cats[cat] = info.name
	db.catLoc[cat] = G.LOCALE
	return info.name
end

-- Saves a category and its parents as the profession window shows them (name, parent, order).
-- nextOrder() gives a position by first appearance when the client has no uiOrder.
local function RecordCategory(db, cat, seen, nextOrder)
	local depth = 0
	while cat and cat ~= 0 and not seen[cat] and depth < 6 do
		seen[cat] = true
		local info = CategoryInfo(cat)
		if not info then
			return
		end
		local parent = tonumber(info.parentCategoryID)
		db.cats[cat] = info.name
		db.catLoc[cat] = G.LOCALE
		db.cparent[cat] = (parent and parent ~= 0 and parent ~= cat) and parent or nil
		db.corder[cat] = tonumber(info.uiOrder) or nextOrder()
		cat = db.cparent[cat]
		depth = depth + 1
	end
end

function P.ScanTradeSkill()
	local T = C_TradeSkillUI
	if not (T and T.IsTradeSkillReady and T.IsTradeSkillReady()) then
		return
	end
	if (T.IsTradeSkillGuild and T.IsTradeSkillGuild()) or (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) then
		return
	end
	if T.IsNPCCrafting and T.IsNPCCrafting() then
		return
	end
	local db = P.DB()
	if not (db and G.Me()) then
		return
	end
	P.UpdateMyProfs()
	local me = P.MyMember()

	local base = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
	local function SkillOf(rid)
		local line, lineName, parent
		if T.GetTradeSkillLineForRecipe then
			line, lineName, parent = T.GetTradeSkillLineForRecipe(rid)
		end
		if not line and base then
			line, lineName, parent = base.professionID, base.professionName, base.parentProfessionID
		end
		if parent and me.profs[parent] then
			return parent
		end
		if line and me.profs[line] then
			return line
		end
		for skill, p in pairs(me.profs) do
			if lineName and p.name == lineName then
				return skill
			end
		end
		return nil
	end

	local found, all = {}, {}
	local seenCats, order = {}, 0
	local function NextOrder()
		order = order + 1
		return order
	end
	for i, rid in ipairs(T.GetAllRecipeIDs() or {}) do
		local info = T.GetRecipeInfo(rid)
		if info and not info.isDummyRecipe and not info.isRecraft then
			local skill = SkillOf(rid)
			db.rord[rid] = i
			if info.categoryID then
				db.rcat[rid] = info.categoryID
				RecordCategory(db, info.categoryID, seenCats, NextOrder)
			end
			if skill and P.RecipeExists(rid) then
				all[skill] = all[skill] or {}
				all[skill][rid] = info.categoryID or 0
			end
			if skill and info.learned then
				found[skill] = found[skill] or {}
				found[skill][rid] = true
				if db.out[rid] == nil then
					P.RecipeOutput(rid)
				end
			end
		end
	end
	for skill, list in pairs(all) do
		P.SetAllRecipes(skill, list, true)
		db.catSkill[skill] = true
		db.catSkillLoc[skill] = G.LOCALE
	end

	local changed, opened, n = false, nil, 0
	for skill, recipes in pairs(found) do
		local p = me.profs[skill]
		local hash = P.Hash(recipes)
		if p and hash ~= p.hash then
			p.recipes, p.hash, p.ts = recipes, hash, G.Now()
			changed = true
		end
		opened, n = skill, n + 1
	end
	-- enlace de la profesion abierta, para que cualquiera pueda enlazarla aunque yo no este
	if n == 1 and T.GetTradeSkillListLink then
		local good, link = pcall(T.GetTradeSkillListLink)
		if good and ok(link) and type(link) == "string" and link:find("Htrade:", 1, true) then
			local p = me.profs[opened]
			if p and p.link ~= link then
				p.link = link
				G.Notify("MyLinkChanged", opened)
			end
		end
	end
	G.Notify("TradeSkillScanned")
	if changed then
		P.InvalidateIndex()
		G.Notify("MyProfsChanged")
		G.Notify("ProfDataChanged")
	end
end

----------------------------------------------------------------------------------------------------
-- Lista de la hermandad: limpieza y profesiones conocidas por el servidor
----------------------------------------------------------------------------------------------------

local function Prune()
	local g, now = P.Guild(), G.Now()
	if not g then
		return
	end
	for key, m in pairs(g.members) do
		local r = G.roster[key]
		if r then
			m.seen = now
			m.class = m.class or r.class
		else
			m.seen = m.seen or now
			if now - math.max(m.seen, m.t or 0) > P.STALE_DAYS * 86400 then
				g.members[key] = nil
				g.mine[key] = nil
				P.InvalidateIndex()
			end
		end
	end
end

-- Profesiones que el servidor conoce de todos los miembros (aunque no usen Guild Economy): solo nivel
function P.ReadGuildTradeSkills()
	if not (GetNumGuildTradeSkill and GetGuildTradeSkillInfo) then
		return
	end
	local g = P.Guild()
	if not g then
		return
	end
	local good, count = pcall(GetNumGuildTradeSkill)
	if not good or not count then
		return
	end
	local skill, sname, sicon
	for i = 1, count do
		local okCall, id, collapsed, icon, header, _, _, _, pname, full, _, _, _, rank, cls = pcall(GetGuildTradeSkillInfo, i)
		if not okCall then
			return
		end
		if header then
			skill, sname, sicon = id, header, icon
			if collapsed and ExpandGuildTradeSkillHeader then
				ExpandGuildTradeSkillHeader(id)
			end
		elseif skill and (full or pname) then
			local m = P.Member(G.Key(full or pname), true)
			m.class = m.class or cls
			local p = m.profs[skill]
			if not p then
				p = { recipes = {}, ts = 0 }
				m.profs[skill] = p
			end
			p.name, p.icon = p.name or sname, p.icon or sicon
			if not m.addon then
				p.rank = rank
			end
		end
	end
	G.Notify("ProfDataChanged")
end

----------------------------------------------------------------------------------------------------
-- Arranque
----------------------------------------------------------------------------------------------------

local profsAfterCombat = false

-- Se intenta en cada actualizacion de la lista hasta conocer la hermandad y mi nombre completo
function P.TryStart()
	if P.started or not G.db or not P.Guild() or not G.Me() then
		return
	end
	P.started = true
	P.startedAt = GetTime()
	P.Guild().mine[G.Me()] = true
	P.UpdateMyProfs()
	Prune()
	G.Notify("ProfStarted")
	if QueryGuildRecipes then
		pcall(QueryGuildRecipes)
	end
end

local scanSoon = G.Debounce(1, P.ScanTradeSkill)

G.Listen("RosterChanged", function()
	if P.started then
		Prune()
	end
	P.TryStart()
end)

G.On("SKILL_LINES_CHANGED", function()
	if not P.started then
		return
	end
	if InCombatLockdown() then
		profsAfterCombat = true
	elseif P.UpdateMyProfs() then
		G.Notify("MyProfsChanged")
		G.Notify("ProfDataChanged")
	end
end)

G.On("PLAYER_REGEN_ENABLED", function()
	if profsAfterCombat then
		profsAfterCombat = false
		if P.UpdateMyProfs() then
			G.Notify("MyProfsChanged")
			G.Notify("ProfDataChanged")
		end
	end
end)

G.On("TRADE_SKILL_SHOW", scanSoon)
G.On("TRADE_SKILL_LIST_UPDATE", scanSoon)
G.On("GUILD_TRADESKILL_UPDATE", P.ReadGuildTradeSkills)
G.On("PLAYER_LOGIN", function()
	C_Timer.After(5, P.TryStart)
end)
