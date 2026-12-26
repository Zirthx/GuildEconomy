-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Professions: guild data, my professions and recipes, search indexes.
--
--   G.db.prof.guilds[guild] = { members = {}, mine = {}, orders = {} }
--     member = { class, addon, ver, t, seen, alts = {}, cds = {}, profs = { [skillLine] = prof } }
--     prof   = { name, icon, rank, max, spec, hash, ts, link, recipes = { [recipe] = true } }
--   G.db.prof.out[recipe]  = crafted item (0 = none, e.g. enchants)
--   G.db.prof.rcat[recipe] = category; G.db.prof.cats[category] = name
--   G.db.prof.all[skill]   = { list = { [recipe] = category }, mine = read by my own game }
--   G.db.prof.vendors[item] = { [npc] = { p = price, n = vendor, z = zone, m = map, x, y, t, loc, mine } }
--                             (several vendors per material: see Prof\Vendors.lua)

local _, G = ...
local P = G.Prof
local ok = G.ok

P.STALE_DAYS = 30

local DB_TABLES = {
	"guilds", "out", "rcat", "cats",
	"cparent",     -- [category] = parent category (as in the profession window)
	"corder",      -- [category] = position in the profession window
	"rord",        -- [recipe] = position in the profession window
	"catSkill",    -- [skill] = true once the categories of that profession are known
	"catLoc",      -- [category] = game language of its saved name ("enUS", "esES"...)
	"catSkillLoc", -- [skill] = language its category names are known in
	"all", "vendors", "cdRecipes",
}

-- Called all the time: its tables are made once (none of them is ever removed afterwards)
local readyDB
function P.DB()
	local db = G.db and G.db.prof
	if db and db ~= readyDB then
		for _, name in ipairs(DB_TABLES) do
			if not db[name] then
				db[name] = {}
			end
		end
		readyDB = db
	end
	return db
end

-- My guild's data, kept at hand while it is the same guild
local guildName, guildData
function P.Guild()
	local db, name = P.DB(), G.GuildName()
	if not (db and name) then
		return nil
	end
	local g = db.guilds[name]
	if g and name == guildName and g == guildData then
		return g
	end
	g = g or {}
	db.guilds[name] = g
	g.members = g.members or {}
	g.mine = g.mine or {}
	g.orders = g.orders or {}
	guildName, guildData = name, g
	return g
end

function P.Member(key, create)
	local g = P.Guild()
	local m = g and key and g.members[key]
	if not m and create and g and key then
		m = {}
		g.members[key] = m
	end
	if m and not m.profs then
		m.profs = {}
	end
	return m or nil
end

function P.MyMember()
	local me = G.Me()
	return me and P.Member(me, true) or nil
end

function P.Colored(key)
	local m = P.Member(key)
	return G.Colored(key, m and m.class)
end

-- Fingerprint of a set of recipes: changes as soon as one is learnt or forgotten.
-- It travels between players, so it must never change: "<count>.<number>"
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
-- Alts
-- Mine are known for sure (the saved data belongs to the account). Another player's two characters
-- only count as the same player when each of them lists the other.
----------------------------------------------------------------------------------------------------

function P.IsMine(key)
	if key == nil then
		return false
	end
	if G.IsMe(key) then
		return true
	end
	local g = P.Guild()
	return g ~= nil and g.mine[key] == true
end

-- Still in the guild: listed in the guild roster (which lists offline members too). Members who
-- left are kept for a while (Prune) but no longer shown or counted. Until the roster has been read,
-- everyone counts.
function P.InGuild(key)
	if key == nil then
		return false
	end
	if G.IsMe(key) or next(G.roster) == nil then
		return true
	end
	return G.roster[key] ~= nil
end

-- An order with someone who left the guild is no longer shown, except to its customer while it is
-- open (so they can cancel it)
function P.OrderLive(o)
	if not P.InGuild(o.customer) then
		return false
	end
	if o.crafter ~= "" and not P.InGuild(o.crafter) then
		return P.IsMine(o.customer) and (o.status == "o" or o.status == "a")
	end
	return true
end

local function ListEachOther(g, a, b)
	local ma, mb = g.members[a], g.members[b]
	return ma ~= nil and mb ~= nil and ma.alts ~= nil and mb.alts ~= nil
		and ma.alts[b] ~= nil and mb.alts[a] ~= nil
end

function P.AltsOf(key)
	local out = {}
	local g = P.Guild()
	if not (g and key) then
		return out
	end
	local mine = P.IsMine(key)
	local candidates = mine and g.mine or (g.members[key] and g.members[key].alts) or {}
	for other in pairs(candidates) do
		if other ~= key and (mine or ListEachOther(g, key, other)) then
			out[#out + 1] = other
		end
	end
	return out
end

-- The same player (that character or one of their alts)
function P.SamePlayer(a, b)
	if a == nil or b == nil then
		return false
	end
	if a == b then
		return true
	end
	for _, alt in ipairs(P.AltsOf(a)) do
		if alt == b then
			return true
		end
	end
	return false
end

-- The character of that player who is online now (that one or an alt), or nil
function P.OnlineChar(key)
	if key == nil then
		return nil
	end
	if G.IsOnline(key) then
		return key
	end
	for _, alt in ipairs(P.AltsOf(key)) do
		if G.IsOnline(alt) then
			return alt
		end
	end
	return nil
end

----------------------------------------------------------------------------------------------------
-- Specialisations: spells learnt within a profession. Shared as "id.id".
----------------------------------------------------------------------------------------------------

local SPEC_OF = {} -- [spell] = profession
for skill, spells in pairs({
	[164] = { 9787, 9788, 17039, 17040, 17041 }, -- blacksmithing: weaponsmith, armorsmith, master smiths
	[165] = { 10656, 10658, 10660 },             -- leatherworking: dragonscale, elemental, tribal
	[202] = { 20219, 20222 },                    -- engineering: gnomish, goblin
	[171] = { 28672, 28675, 28677 },             -- alchemy (if the server offers it)
	[197] = { 26797, 26798, 26801 },             -- tailoring (if the server offers it)
}) do
	for _, spell in ipairs(spells) do
		SPEC_OF[spell] = skill
	end
end

local function KnowsSpell(spell)
	local good, known = pcall(function()
		if C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spell) then
			return true
		end
		if IsPlayerSpell and IsPlayerSpell(spell) then
			return true
		end
		return IsSpellKnown ~= nil and IsSpellKnown(spell) or false
	end)
	return good and ok(known) and known == true
end

-- "id.id" from the spells that pass `keep`, sorted, at most 3, or nil
local function SpecString(skill, ids, keep)
	local picked = {}
	for _, id in ipairs(ids) do
		if SPEC_OF[id] == skill and keep(id) then
			picked[#picked + 1] = id
		end
	end
	table.sort(picked)
	while #picked > 3 do
		table.remove(picked)
	end
	return #picked > 0 and table.concat(picked, ".") or nil
end

local allSpecSpells = {}
for spell in pairs(SPEC_OF) do
	allSpecSpells[#allSpecSpells + 1] = spell
end

local function MySpec(skill)
	return SpecString(skill, allSpecSpells, KnowsSpell)
end

-- Specialisation received from another player: only real ones of that profession
function P.CleanSpec(skill, text)
	if type(text) ~= "string" then
		return nil
	end
	local ids, seen = {}, {}
	for digits in text:gmatch("%d+") do
		local id = tonumber(digits)
		if id and not seen[id] then
			seen[id] = true
			ids[#ids + 1] = id
		end
	end
	return SpecString(skill, ids, function() return true end)
end

-- Names of a profession's specialisations, in my game's language
function P.SpecText(p)
	local spec = p and p.spec
	if not spec then
		return nil
	end
	local names = {}
	for digits in spec:gmatch("%d+") do
		local name = C_Spell.GetSpellName(tonumber(digits))
		if type(name) == "string" and name ~= "" then
			names[#names + 1] = name
		end
	end
	if #names == 0 then
		return nil
	end
	return table.concat(names, ", ")
end

----------------------------------------------------------------------------------------------------
-- Names in my game's language
----------------------------------------------------------------------------------------------------

local function NonEmpty(s)
	return type(s) == "string" and s ~= "" and s or nil
end

local function LookUpProfName(skill)
	local T = C_TradeSkillUI
	if not T then
		return nil
	end
	local name
	if T.GetTradeSkillDisplayName then
		local good, value = pcall(T.GetTradeSkillDisplayName, skill)
		name = good and NonEmpty(value)
	end
	if not name and T.GetProfessionInfoBySkillLineID then
		local good, info = pcall(T.GetProfessionInfoBySkillLineID, skill)
		name = good and type(info) == "table" and NonEmpty(info.professionName)
	end
	return name or nil
end

local profNames = {} -- [skill] = name, or false when the game doesn't know it
function P.ProfName(skill, fallback)
	if skill == nil then
		return fallback or "?"
	end
	local name = profNames[skill]
	if name == nil then
		name = LookUpProfName(skill) or false
		profNames[skill] = name
	end
	return name or fallback or ("#" .. skill)
end

----------------------------------------------------------------------------------------------------
-- My professions
----------------------------------------------------------------------------------------------------

-- My professions as the game reports them now: { [skill] = { name, icon, rank, max } }.
-- Values hidden in combat are left out (they are read again on the next change).
local function CurrentProfessions()
	local now = {}
	local slots = { GetProfessions() }
	for i = 1, 6 do
		if slots[i] then
			local name, icon, rank, maxRank, _, _, skill = GetProfessionInfo(slots[i])
			if skill and ok(skill) and ok(rank) and ok(maxRank) and ok(name) then
				now[skill] = { name = name, icon = icon, rank = rank, max = maxRank }
			end
		end
	end
	return now
end

-- Updates my professions; true when something visible to others changed
function P.UpdateMyProfs()
	local me = P.MyMember()
	if not me then
		return false
	end
	me.addon, me.ver = true, G.VERSION
	me.class = select(2, UnitClass("player"))
	local current = CurrentProfessions()
	local changed = false
	for skill in pairs(me.profs) do
		if not current[skill] then
			me.profs[skill] = nil -- unlearnt
			changed = true
		end
	end
	for skill, info in pairs(current) do
		local p = me.profs[skill]
		if not p then
			p = { recipes = {}, ts = 0 }
			me.profs[skill] = p
			changed = true
		end
		info.spec = MySpec(skill)
		for _, field in ipairs({ "name", "rank", "max", "spec" }) do
			if p[field] ~= info[field] then
				p[field] = info[field]
				changed = true
			end
		end
		p.icon = info.icon
		p.hash = p.hash or P.Hash(p.recipes)
	end
	return changed
end

-- That character knows the recipe
function P.KnowsRecipe(key, rid)
	local m = P.Member(key)
	if not m then
		return false
	end
	for _, p in pairs(m.profs) do
		if p.recipes and p.recipes[rid] then
			return true
		end
	end
	return false
end

-- One of my characters knows it
function P.ICanCraft(rid)
	if G.Me() and P.KnowsRecipe(G.Me(), rid) then
		return true
	end
	local g = P.Guild()
	for key in pairs(g and g.mine or {}) do
		if P.KnowsRecipe(key, rid) then
			return true
		end
	end
	return false
end

----------------------------------------------------------------------------------------------------
-- Recipes: game data (also valid for other members' recipes)
----------------------------------------------------------------------------------------------------

-- The game's full description of a recipe: a big nested table, never kept as it is
local function ReadSchematic(rid)
	local T = C_TradeSkillUI
	if not (T and T.GetRecipeSchematic) then
		return nil
	end
	local good, result = pcall(T.GetRecipeSchematic, rid, false)
	if good and type(result) == "table" then
		return result
	end
	return nil
end

local NONE = {}

-- Only what the addon uses of it: { yield, reagents = { { item, qty }, ... } } (optional slots
-- left out). Kept once complete; only asked for recipes shown in detail or ordered.
local described = {}
local function Describe(rid)
	local d = described[rid]
	if d then
		return d
	end
	local s = ReadSchematic(rid)
	if not s then
		return nil
	end
	local reagents = {}
	for _, slot in ipairs(s.reagentSlotSchematics or {}) do
		local first = slot.reagents and slot.reagents[1]
		local qty = slot.quantityRequired or 0
		if first and first.itemID and qty > 0 and slot.required ~= false then
			reagents[#reagents + 1] = { item = first.itemID, qty = qty }
		end
	end
	local n = s.quantityMin
	d = { yield = (n and n > 0) and n or 1, reagents = reagents }
	if s.outputItemID or s.reagentSlotSchematics then
		described[rid] = d
	end
	return d
end

function P.RecipeExists(rid)
	return NonEmpty(C_Spell.GetSpellName(rid)) ~= nil
end

function P.RecipeOutput(rid)
	local db = P.DB()
	local known = db and db.out[rid]
	if known then
		return known
	end
	-- the answer is saved in db.out, so the game's description itself is not kept
	local s = ReadSchematic(rid)
	local item = s and s.outputItemID or 0
	-- only remembered once the game knows the recipe (otherwise it is asked again later)
	if db and (item > 0 or P.RecipeExists(rid)) then
		db.out[rid] = item
		P.outVersion = P.outVersion + 1 -- a recipe more is known (see Vendors.lua)
	end
	return item
end
P.outVersion = 0

function P.RecipeName(rid)
	local name = NonEmpty(C_Spell.GetSpellName(rid))
	if not name then
		local item = P.RecipeOutput(rid)
		name = item > 0 and C_Item.GetItemNameByID(item) or nil
	end
	return name or ("#" .. rid)
end

function P.RecipeIcon(rid)
	local item = P.RecipeOutput(rid)
	local icon = item > 0 and C_Item.GetItemIconByID(item)
	return icon or C_Spell.GetSpellTexture(rid) or 134400
end

function P.QualityHex(item)
	if not item or item <= 0 then
		return "|cffffffff"
	end
	local quality = C_Item.GetItemQualityByID(item)
	local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	if color then
		return color.hex
	end
	C_Item.RequestLoadItemDataByID(item)
	return "|cffffffff"
end

function P.RecipeColored(rid)
	return P.QualityHex(P.RecipeOutput(rid)) .. P.RecipeName(rid) .. "|r"
end

-- Item link of what it crafts, or else the spell link, or else its name
function P.RecipeLink(rid)
	local item = P.RecipeOutput(rid)
	local link = item > 0 and select(2, C_Item.GetItemInfo(item))
	if not link and C_Spell.GetSpellLink then
		link = C_Spell.GetSpellLink(rid)
	end
	return link or P.RecipeName(rid)
end

function P.ItemName(item)
	local name = C_Item.GetItemNameByID(item)
	if name then
		return name
	end
	C_Item.RequestLoadItemDataByID(item)
	return "#" .. item
end

function P.RecipeCategory(rid)
	local db = P.DB()
	local cat = db and db.rcat[rid]
	return cat and db.cats[cat] or nil
end

-- Required reagents: { { item = id, qty = n }, ... } (optional slots are left out)
-- Adds a recipe's reagent items to set[item] = true, without keeping anything per recipe
-- (used to go over every known recipe at once)
function P.AddReagentItems(rid, set)
	local d = described[rid]
	if d then
		for _, r in ipairs(d.reagents) do
			set[r.item] = true
		end
		return
	end
	local s = ReadSchematic(rid)
	for _, slot in ipairs(s and s.reagentSlotSchematics or NONE) do
		local first = slot.reagents and slot.reagents[1]
		if first and first.itemID and (slot.quantityRequired or 0) > 0 and slot.required ~= false then
			set[first.itemID] = true
		end
	end
end

function P.Reagents(rid)
	local d = Describe(rid)
	return d and d.reagents or NONE
end

-- How many items one craft makes (at least 1)
function P.RecipeYield(rid)
	local d = Describe(rid)
	return d and d.yield or 1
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

----------------------------------------------------------------------------------------------------
-- Categories (as in the profession window)
----------------------------------------------------------------------------------------------------

-- Categories of a recipe from the top one down to its own: { { id, name, order }, ... }
-- (empty when unknown). Built once per category and shared by its recipes: read only. Built
-- again when the professions' data changes (names, parents, order).
local pathOfCat = {}
local function ForgetPaths()
	wipe(pathOfCat)
end
G.Listen("ProfDataChanged", ForgetPaths)
G.Listen("TradeSkillScanned", ForgetPaths) -- reading my own window saves categories too

function P.CategoryPath(rid)
	local db = P.DB()
	local first = db and db.rcat[rid] or 0
	local path = pathOfCat[first]
	if path then
		return path
	end
	path = {}
	pathOfCat[first] = path
	local cat, depth = first, 0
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

local function CategoryInfo(cat)
	local T = C_TradeSkillUI
	if not (T and T.GetCategoryInfo) then
		return nil
	end
	local good, info = pcall(T.GetCategoryInfo, cat)
	if good and type(info) == "table" and NonEmpty(info.name) then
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

----------------------------------------------------------------------------------------------------
-- Index: recipe -> who knows it
----------------------------------------------------------------------------------------------------

local index

function P.InvalidateIndex()
	index = nil
end

local function BuildIndex()
	index = { byRecipe = {} }
	local g = P.Guild()
	if not g then
		return index
	end
	for key, m in pairs(g.members) do
		-- members who left the guild don't count as crafters
		local profs = P.InGuild(key) and m.profs or {}
		for _, p in pairs(profs) do
			for rid in pairs(p.recipes or {}) do
				local list = index.byRecipe[rid]
				if not list then
					list = {}
					index.byRecipe[rid] = list
				end
				list[#list + 1] = key
			end
		end
	end
	return index
end

local function Index()
	return index or BuildIndex()
end

function P.SortCrafters(list)
	if not G.opts.onlineFirst then
		table.sort(list)
		return list
	end
	-- who is online is looked up once per crafter, not on every comparison
	local online = {}
	for _, key in ipairs(list) do
		online[key] = P.OnlineChar(key) ~= nil
	end
	table.sort(list, function(a, b)
		if online[a] ~= online[b] then
			return online[a]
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

-- Fills in, in the background, the crafted items not cached yet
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
-- Every recipe of a profession, learnt or not, for the "Missing" list
----------------------------------------------------------------------------------------------------

-- Saves a profession's recipe list. My own reading replaces what was there; a list received from
-- someone else only adds recipes, and never touches one read by my game.
function P.SetAllRecipes(skill, list, fromMyGame)
	local db = P.DB()
	if not (db and skill) then
		return
	end
	if fromMyGame then
		db.all[skill] = { list = list, mine = true }
		return
	end
	local saved = db.all[skill]
	if saved and saved.mine then
		return
	end
	saved = saved or { list = {} }
	for rid, cat in pairs(list) do
		if saved.list[rid] == nil then
			saved.list[rid] = cat
		end
	end
	db.all[skill] = saved
end

-- Recipes known by any member whose recipes we have, plus how many crafters of the profession
-- have no recipes known yet (without Guild Economy, or not received)
local function HasRecipeList(m, p)
	return m.addon and p.recipes ~= nil and next(p.recipes) ~= nil
end

local function KnownInGuild(g, skill)
	local known, pending = {}, 0
	for key, m in pairs(g.members) do
		local p = m.profs and P.InGuild(key) and m.profs[skill]
		if not p then
			-- not a crafter of this profession
		elseif not HasRecipeList(m, p) then
			pending = pending + 1
		else
			for rid in pairs(p.recipes) do
				known[rid] = true
			end
		end
	end
	return known, pending
end

-- Recipes nobody in the guild has learnt, and how many crafters are not counted
function P.MissingRecipes(skill)
	local db, g = P.DB(), P.Guild()
	local all = db and db.all[skill]
	if not (g and all) then
		return nil, 0
	end
	local known, pending = KnownInGuild(g, skill)
	local missing = {}
	for rid in pairs(all.list) do
		if not known[rid] and P.RecipeExists(rid) then
			missing[#missing + 1] = rid
		end
	end
	return missing, pending
end

----------------------------------------------------------------------------------------------------
-- Reading my recipes when I open my own profession window
----------------------------------------------------------------------------------------------------

-- Gives the profession (one of mine) a recipe belongs to. The game can still describe the
-- previously opened profession as the base one, so each recipe is asked for its own line first.
local function ProfessionFinder(T, me)
	local base = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo() or nil
	local byName = {}
	for skill, p in pairs(me.profs) do
		if p.name then
			byName[p.name] = skill
		end
	end
	local function Mine(skill)
		return skill and me.profs[skill] and skill or nil
	end
	return function(rid)
		local line, lineName, parent
		if T.GetTradeSkillLineForRecipe then
			line, lineName, parent = T.GetTradeSkillLineForRecipe(rid)
		end
		if line == nil and base then
			line, lineName, parent = base.professionID, base.professionName, base.parentProfessionID
		end
		return Mine(parent) or Mine(line) or (lineName and byName[lineName]) or nil
	end
end

local function MyOwnWindowOpen(T)
	if not (T and T.IsTradeSkillReady and T.IsTradeSkillReady()) then
		return false
	end
	for _, other in ipairs({ "IsTradeSkillGuild", "IsTradeSkillLinked", "IsNPCCrafting" }) do
		if T[other] and T[other]() then
			return false -- someone else's profession, or an NPC's
		end
	end
	return true
end

-- Walks every recipe of the open window: saves categories and order, and returns
-- learnt[skill] = { [recipe] = true } and every[skill] = { [recipe] = category }
local function WalkRecipes(T, db, professionOf)
	local learnt, every = {}, {}
	local seenCats, position = {}, 0
	local function NextPosition()
		position = position + 1
		return position
	end
	for i, rid in ipairs(T.GetAllRecipeIDs() or {}) do
		local info = T.GetRecipeInfo(rid)
		local real = info and not info.isDummyRecipe and not info.isRecraft
		if real then
			db.rord[rid] = i
			local cat = info.categoryID
			if cat then
				db.rcat[rid] = cat
				RecordCategory(db, cat, seenCats, NextPosition)
			end
			local skill = professionOf(rid)
			if skill then
				if P.RecipeExists(rid) then
					every[skill] = every[skill] or {}
					every[skill][rid] = cat or 0
				end
				if info.learned then
					learnt[skill] = learnt[skill] or {}
					learnt[skill][rid] = true
					if db.out[rid] == nil then
						P.RecipeOutput(rid)
					end
				end
			end
		end
	end
	return learnt, every
end

-- Keeps the link of the open profession, so anyone can link it even when I'm offline
local function SaveLink(T, p, skill)
	local getLink = T.GetTradeSkillListLink
	if not (p and getLink) then
		return
	end
	local good, link = pcall(getLink)
	if not (good and ok(link)) or type(link) ~= "string" then
		return
	end
	-- only a real profession link, and only when it changed
	if link ~= p.link and link:find("Htrade:", 1, true) then
		p.link = link
		G.Notify("MyLinkChanged", skill)
	end
end

function P.ScanTradeSkill()
	local T = C_TradeSkillUI
	local db = P.DB()
	if not (db and G.Me() and MyOwnWindowOpen(T)) then
		return
	end
	P.UpdateMyProfs()
	local me = P.MyMember()
	local learnt, every = WalkRecipes(T, db, ProfessionFinder(T, me))
	for skill, list in pairs(every) do
		P.SetAllRecipes(skill, list, true)
		db.catSkill[skill] = true
		db.catSkillLoc[skill] = G.LOCALE
	end
	local changed, opened, count = false, nil, 0
	for skill, recipes in pairs(learnt) do
		local p = me.profs[skill]
		local hash = P.Hash(recipes)
		if p and p.hash ~= hash then
			p.recipes, p.hash, p.ts = recipes, hash, G.Now()
			changed = true
		end
		opened, count = skill, count + 1
	end
	-- the game only gives the link of the profession on screen
	if count == 1 then
		SaveLink(T, me.profs[opened], opened)
	end
	G.Notify("TradeSkillScanned")
	if changed then
		P.InvalidateIndex()
		G.Notify("MyProfsChanged")
		G.Notify("ProfDataChanged")
	end
end

----------------------------------------------------------------------------------------------------
-- Guild list: cleaning, and professions the server knows about
----------------------------------------------------------------------------------------------------

-- Forgets members who left the guild STALE_DAYS ago (the roster doesn't always list everyone, so
-- a member who is missing from it is only forgotten after that long without news)
local function Prune()
	local g = P.Guild()
	if not g then
		return
	end
	local now = G.Now()
	local oldest = now - P.STALE_DAYS * 86400
	local gone = {}
	for key, m in pairs(g.members) do
		local listed = G.roster[key]
		if listed then
			m.seen = now
			if not m.class then
				m.class = listed.class
			end
		else
			if not m.seen then
				m.seen = now -- first time we notice it missing
			end
			-- last news: seen in the roster, or a message from them
			if m.seen < oldest and (m.t or 0) < oldest then
				gone[#gone + 1] = key
			end
		end
	end
	for _, key in ipairs(gone) do
		g.members[key] = nil
		g.mine[key] = nil
	end
	if #gone > 0 then
		P.InvalidateIndex()
	end
end

-- One row of the server's guild profession list
local function GuildSkillRow(i)
	local good, id, collapsed, icon, header, _, _, _, shortName, fullName, _, _, _, rank, class = pcall(GetGuildTradeSkillInfo, i)
	if not good then
		return nil
	end
	return { id = id, collapsed = collapsed, icon = icon, header = header, who = fullName or shortName, rank = rank, class = class }
end

-- Professions the server knows for every member, with or without Guild Economy: rank only
function P.ReadGuildTradeSkills()
	local g = P.Guild()
	if not (g and GetNumGuildTradeSkill and GetGuildTradeSkillInfo) then
		return
	end
	local good, rows = pcall(GetNumGuildTradeSkill)
	if not (good and rows) then
		return
	end
	local current -- profession header the following rows belong to
	for i = 1, rows do
		local row = GuildSkillRow(i)
		if not row then
			break
		end
		if row.header then
			current = row
			if row.collapsed and ExpandGuildTradeSkillHeader then
				ExpandGuildTradeSkillHeader(row.id)
			end
		-- the server's list may still name members who have left: only those in the roster
		elseif current and row.who and P.InGuild(G.Key(row.who)) then
			local m = P.Member(G.Key(row.who), true)
			m.class = m.class or row.class
			local p = m.profs[current.id] or { recipes = {}, ts = 0 }
			m.profs[current.id] = p
			p.name = p.name or current.header
			p.icon = p.icon or current.icon
			-- members with Guild Economy send their own, more recent, rank
			if not m.addon then
				p.rank = row.rank
			end
		end
	end
	G.Notify("ProfDataChanged")
end

----------------------------------------------------------------------------------------------------
-- Start
----------------------------------------------------------------------------------------------------

local profsAfterCombat = false

-- Tried on every roster update until the guild and my full name are known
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

local function ProfsMayHaveChanged()
	if P.UpdateMyProfs() then
		G.Notify("MyProfsChanged")
		G.Notify("ProfDataChanged")
	end
end

G.Listen("RosterChanged", function()
	if P.started then
		Prune()
	end
	-- someone may have joined or left: the crafter lists are made again when needed
	P.InvalidateIndex()
	P.TryStart()
end)

G.On("SKILL_LINES_CHANGED", function()
	if not P.started then
		return
	end
	if InCombatLockdown() then
		profsAfterCombat = true
	else
		ProfsMayHaveChanged()
	end
end)

G.On("PLAYER_REGEN_ENABLED", function()
	if profsAfterCombat then
		profsAfterCombat = false
		ProfsMayHaveChanged()
	end
end)

G.On("TRADE_SKILL_SHOW", scanSoon)
G.On("TRADE_SKILL_LIST_UPDATE", scanSoon)
G.On("GUILD_TRADESKILL_UPDATE", P.ReadGuildTradeSkills)
G.On("PLAYER_LOGIN", function()
	C_Timer.After(5, P.TryStart)
end)
