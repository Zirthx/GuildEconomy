-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Profesiones: intercambio de datos con los miembros de la hermandad que usan Guild Economy.
-- Prefijo "GuildEconomyP", campos separados por "~". Solo se acepta lo que cada miembro dice de si mismo
-- (salvo los vendedores, que son datos del mundo).
--
--   H~proto~version~clase~pide~skill,skill     hola (pide = 1: enviadme los vuestros)
--   P~skill~nivel~max~huella~fecha~icono~espec  una profesion mia
--   Q~dueno~skill~huella                        pido las recetas de un miembro
--   R~skill~huella~fecha~i~n~id,id,...          mis recetas en n trozos (ids en base 36)
--   L~skill~enlace                              enlace de mi profesion
--   A~alter,alter                               mis otros personajes en la hermandad
--   AQ~skill / AL~skill~i~n~id.cat,...          lista completa de recetas de una profesion
--   AC~skill~i~n~@lang,cat:parent:order:name,...  its categories, as the profession window shows them
--   CQ~skill~lang                               asks only for those categories, in a game language
--   (pedidos, cooldowns y vendedores: ver Orders.lua, Cooldowns.lua y Vendors.lua)

local _, G = ...
local L = G.L
local P = G.Prof

local PREFIX, SEP, PROTO = "GuildEconomyP", "~", "2"
local MAX_LEN = 250
local random, format, tonumber = math.random, string.format, tonumber

P.handlers = {}
local H = P.handlers

function P.Send(prio, ...)
	G.Send(PREFIX, table.concat({ ... }, SEP), prio)
end

local function Send(...)
	P.Send("NORMAL", ...)
end

local function SendBulk(...)
	P.Send("BULK", ...)
end

-- Reparte una lista de cadenas en mensajes: head .. "~i~n~" .. elementos separados por coma
function P.SendChunks(prio, head, items)
	local room = MAX_LEN - #head - 12
	local chunks, cur, len = {}, {}, 0
	for _, s in ipairs(items) do
		if len + #s + 1 > room and #cur > 0 then
			chunks[#chunks + 1] = table.concat(cur, ",")
			cur, len = {}, 0
		end
		cur[#cur + 1] = s
		len = len + #s + 1
	end
	chunks[#chunks + 1] = table.concat(cur, ",")
	for i, c in ipairs(chunks) do
		G.Send(PREFIX, head .. SEP .. i .. SEP .. #chunks .. SEP .. c, prio)
	end
end

-- Reassembles chunked messages; returns the full list once every chunk has arrived.
-- Unfinished sets expire after 120 s and at most MAX_PARTIAL are kept, so stray chunks
-- (or a modified client sending them on purpose) can't make this grow without limit.
local partial, partialCount = {}, 0
local MAX_PARTIAL = 100

local function PurgePartial(now)
	for k, acc in pairs(partial) do
		if now - acc.t > 120 then
			partial[k] = nil
			partialCount = partialCount - 1
		end
	end
end

function P.Assemble(key, i, n, data)
	i, n = tonumber(i), tonumber(n)
	if not (i and n) or n < 1 or n > 300 or i < 1 or i > n then
		return nil
	end
	local now = GetTime()
	local acc = partial[key]
	if acc and (acc.n ~= n or now - acc.t > 120) then
		partial[key] = nil
		partialCount = partialCount - 1
		acc = nil
	end
	if not acc then
		if partialCount >= MAX_PARTIAL then
			PurgePartial(now)
			if partialCount >= MAX_PARTIAL then
				return nil
			end
		end
		acc = { n = n, got = 0, parts = {}, t = now }
		partial[key] = acc
		partialCount = partialCount + 1
	end
	if not acc.parts[i] then
		acc.parts[i] = data or ""
		acc.got = acc.got + 1
	end
	if acc.got < acc.n then
		return nil
	end
	partial[key] = nil
	partialCount = partialCount - 1
	local out = {}
	for j = 1, n do
		for s in (acc.parts[j] or ""):gmatch("[^,]+") do
			out[#out + 1] = s
		end
	end
	return out
end

----------------------------------------------------------------------------------------------------
-- Hola y profesiones
----------------------------------------------------------------------------------------------------

function P.SayHello(want)
	local me = P.MyMember()
	if not me then
		return
	end
	local skills = {}
	for skill in pairs(me.profs) do
		skills[#skills + 1] = skill
	end
	table.sort(skills)
	Send("H", PROTO, G.VERSION, me.class or "", want and "1" or "0", table.concat(skills, ","))
	for _, skill in ipairs(skills) do
		local p = me.profs[skill]
		Send("P", skill, p.rank or 0, p.max or 0, p.hash or "0.7", p.ts or 0, p.icon or 0, p.spec or "")
		if p.link and #p.link < MAX_LEN - 10 then
			SendBulk("L", skill, p.link)
		end
	end
	local g, alts = P.Guild(), {}
	for k in pairs(g and g.mine or {}) do
		if k ~= G.Me() then
			alts[#alts + 1] = G.Clean(k)
		end
	end
	if #alts > 0 then
		local text = table.concat(alts, ",")
		if #text < MAX_LEN - 4 then
			Send("A", text)
		end
	end
	G.Notify("HelloSent", want)
end

local helloQueued = false
local function HelloSoon()
	if helloQueued then
		return
	end
	helloQueued = true
	C_Timer.After(1 + random() * 5, function()
		helloQueued = false
		P.SayHello(false)
	end)
end

local helloAfterChange = G.Debounce(5, function()
	P.SayHello(false)
end)

----------------------------------------------------------------------------------------------------
-- Recetas
----------------------------------------------------------------------------------------------------

local lastSent = {}  -- [clave] = GetTime() del ultimo envio
local requested = {} -- [dueno|skill|huella] = GetTime()

local function SentRecently(key, seconds)
	local now = GetTime()
	if lastSent[key] and now - lastSent[key] < seconds then
		return true
	end
	lastSent[key] = now
	return false
end

local function SendMyRecipes(skill)
	local me = P.MyMember()
	local p = me and me.profs[skill]
	if not p or SentRecently("R" .. skill, 20) then
		return
	end
	local ids = {}
	for rid in pairs(p.recipes or {}) do
		ids[#ids + 1] = rid
	end
	table.sort(ids)
	for i, rid in ipairs(ids) do
		ids[i] = G.B36(rid)
	end
	P.SendChunks("BULK", table.concat({ "R", skill, p.hash or P.Hash(p.recipes), p.ts or 0 }, SEP), ids)
end

local function Request(owner, skill, hash)
	local k = owner .. "|" .. skill .. "|" .. hash
	local now = GetTime()
	if requested[k] and now - requested[k] < 60 then
		return
	end
	requested[k] = now
	-- espera al azar: si otro miembro la pide antes, no hace falta pedirla dos veces
	C_Timer.After(0.5 + random() * 3, function()
		if requested[k] == now and G.IsOnline(owner) then
			Send("Q", G.Clean(owner), skill, hash)
		end
	end)
end

-- Recipe-set fingerprint as made by P.Hash: "<count>.<number>"
local function ValidHash(hash)
	return type(hash) == "string" and #hash <= 24 and hash:match("^%d+%.%d+$") ~= nil
end

-- "A newer version" is only announced when two different members report it, so a single
-- modified client can't make a fake notice appear in everyone's chat
local newerSeenBy = {} -- [version] = { [sender] = true }

H.H = function(sender, proto, ver, class, want, skills)
	local m = P.Member(sender, true)
	if type(ver) ~= "string" or not ver:match("^%d+%.%d+%.%d+$") then
		ver = nil
	end
	m.addon, m.ver, m.t = true, ver, G.Now()
	-- the class is used as a key of RAID_CLASS_COLORS: only real class tokens
	if class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then
		m.class = class
	end
	if skills then
		local keep = {}
		for s in skills:gmatch("%d+") do
			keep[tonumber(s)] = true
		end
		for skill in pairs(m.profs) do
			if not keep[skill] then
				m.profs[skill] = nil
				P.InvalidateIndex()
			end
		end
	end
	if ver and P.IsNewer(ver, G.VERSION) and ver ~= P.newestSeen then
		local seen = newerSeenBy[ver] or {}
		newerSeenBy[ver] = seen
		seen[sender] = true
		local count = 0
		for _ in pairs(seen) do
			count = count + 1
		end
		if count >= 2 then
			P.newestSeen = ver
			G.Print(format(L["%sA newer version of Guild Economy is available (%s)|r; you have %s."], G.ORANGE, ver, G.VERSION))
		end
	end
	if want == "1" then
		HelloSoon()
	end
	G.Notify("ProfDataChanged")
end

H.P = function(sender, skill, rank, max, hash, ts, icon, spec)
	skill = tonumber(skill)
	if not (skill and ValidHash(hash)) then
		return
	end
	local m = P.Member(sender, true)
	m.addon, m.t = true, G.Now()
	local p = m.profs[skill]
	if not p then
		p = { recipes = {}, ts = 0 }
		m.profs[skill] = p
	end
	p.rank, p.max = tonumber(rank) or p.rank, tonumber(max) or p.max
	p.icon = tonumber(icon) or p.icon
	p.spec = P.CleanSpec(skill, spec)
	p.name = P.ProfName(skill, p.name)
	if p.hash ~= hash then
		Request(sender, skill, hash)
	end
	-- lista completa de la profesion: si aun no la tengo, se la pido a quien la tiene
	-- (it comes with its categories). If I have the list but not the category names in my game's
	-- language, only those are asked for: any member who has them in that language can answer.
	local db = P.DB()
	local mine = db and db.all[skill] and db.all[skill].mine
	if db and not db.all[skill] then
		if not SentRecently("AQ" .. skill, 300) then
			C_Timer.After(2 + random() * 4, function()
				if not db.all[skill] then
					Send("AQ", skill)
				end
			end)
		end
	elseif db and not mine and db.catSkillLoc[skill] ~= G.LOCALE then
		if not SentRecently("CQ" .. skill, db.catSkill[skill] and 300 or 120) then
			C_Timer.After(2 + random() * 4, function()
				if db.catSkillLoc[skill] ~= G.LOCALE then
					Send("CQ", skill, G.LOCALE)
				end
			end)
		end
		-- 0.3.2 doesn't know CQ: it sends the categories with the full list instead
		if not db.catSkill[skill] and not SentRecently("AQ" .. skill, 300) then
			C_Timer.After(10 + random() * 5, function()
				if not db.catSkill[skill] then
					Send("AQ", skill)
				end
			end)
		end
	end
	G.Notify("ProfDataChanged")
end

-- Someone asks for the category names of a profession in a language ("enUS", "esES"...):
-- answered by whoever has them in that language, after a random wait that is cancelled if
-- another member sends them first
H.CQ = function(_, skill, loc)
	skill = tonumber(skill)
	loc = (type(loc) == "string" and loc:match("^%a%a%a%a$")) and loc or G.LOCALE
	local db = P.DB()
	if not (skill and db and db.all[skill]) or #P.CategoryEntries(skill, loc) == 0 then
		return
	end
	local k = "AC" .. skill .. loc
	if lastSent[k] and GetTime() - lastSent[k] < 60 then
		return
	end
	local stamp = GetTime()
	lastSent[k .. "wait"] = stamp
	C_Timer.After(1 + random() * 6, function()
		if lastSent[k .. "wait"] ~= stamp or SentRecently(k, 60) then
			return
		end
		local cats = P.CategoryEntries(skill, loc)
		if #cats > 0 then
			P.SendChunks("BULK", "AC" .. SEP .. skill, cats)
		end
	end)
end

H.Q = function(_, owner, skill, hash)
	skill = tonumber(skill)
	owner = G.SafeName(owner)
	if not (owner and skill and ValidHash(hash)) then
		return
	end
	requested[owner .. "|" .. skill .. "|" .. hash] = GetTime()
	if G.IsMe(owner) then
		SendMyRecipes(skill)
	end
end

H.R = function(sender, skill, hash, ts, i, n, data)
	skill, ts = tonumber(skill), tonumber(ts)
	if not (skill and ValidHash(hash) and ts) then
		return
	end
	local list = P.Assemble("R|" .. sender .. "|" .. skill .. "|" .. hash, i, n, data)
	if not list then
		return
	end
	local recipes = {}
	for _, s in ipairs(list) do
		local rid = G.FromB36(s)
		if rid then
			recipes[rid] = true
		end
	end
	local m = P.Member(sender, true)
	local p = m.profs[skill]
	if not p then
		p = {}
		m.profs[skill] = p
	end
	p.recipes, p.hash, p.ts = recipes, hash, ts
	p.name = P.ProfName(skill, p.name)
	P.InvalidateIndex()
	P.QueueOutputs(recipes)
	G.Notify("ProfDataChanged")
end

-- A single, well-formed trade skill link and nothing else
local TRADE_LINK = "^|c%x%x%x%x%x%x%x%x|Htrade:[^|]+|h%[[^|%]]+%]|h|r$"
local TRADE_LINK_NEW = "^|cn[^|:]+:|Htrade:[^|]+|h%[[^|%]]+%]|h|r$" -- newer colour format

H.L = function(sender, skill, link)
	skill = tonumber(skill)
	if not (skill and type(link) == "string" and #link < 250
		and (link:match(TRADE_LINK) or link:match(TRADE_LINK_NEW))) then
		return
	end
	local m = P.Member(sender, true)
	if m.profs[skill] then
		m.profs[skill].link = link
	end
end

H.A = function(sender, list)
	local m = P.Member(sender, true)
	m.alts = {}
	local n = 0
	for raw in (list or ""):gmatch("[^,]+") do
		local name = G.SafeName(raw)
		if name and n < 20 then
			m.alts[name] = true
			n = n + 1
		end
	end
end

-- Lista completa de una profesion: la envia quien la tiene leida por su propio cliente
H.AQ = function(_, skill)
	skill = tonumber(skill)
	local db = P.DB()
	local all = skill and db and db.all[skill]
	if not (all and all.mine) then
		return
	end
	local k = "AL" .. skill
	if lastSent[k] and GetTime() - lastSent[k] < 120 then
		return
	end
	-- espera al azar: si otro la envia antes, no la repito
	local stamp = GetTime()
	lastSent[k .. "wait"] = stamp
	C_Timer.After(1 + random() * 6, function()
		if lastSent[k .. "wait"] ~= stamp or SentRecently(k, 120) then
			return
		end
		-- in the order of the profession window (the receiver takes the order from the list)
		local ids = {}
		for rid in pairs(all.list) do
			ids[#ids + 1] = rid
		end
		local ord = db.rord
		table.sort(ids, function(a, b)
			local x, y = ord[a] or 1e9, ord[b] or 1e9
			if x ~= y then
				return x < y
			end
			return a < b
		end)
		local items = {}
		for i, rid in ipairs(ids) do
			items[i] = G.B36(rid) .. "." .. G.B36(all.list[rid] or 0)
		end
		P.SendChunks("BULK", "AL" .. SEP .. skill, items)
		local cats = P.CategoryEntries(skill)
		if #cats > 0 then
			lastSent["AC" .. skill .. G.LOCALE] = GetTime()
			P.SendChunks("BULK", "AC" .. SEP .. skill, cats)
		end
	end)
end

-- Categories of a profession: "@language" then "cat:parent:order:name" (numbers in base 36).
-- (0.3.2 sends them without the language)
H.AC = function(sender, skill, i, n, data)
	skill = tonumber(skill)
	if not skill then
		return
	end
	local list = P.Assemble("AC|" .. sender .. "|" .. skill, i, n, data)
	local db = P.DB()
	if not (list and db) then
		return
	end
	local loc
	for _, s in ipairs(list) do
		loc = s:match("^@(%a%a%a%a)$")
		if loc then
			break
		end
	end
	local key = "AC" .. skill .. (loc or "?")
	lastSent[key .. "wait"] = nil -- someone else has already sent them in this language
	lastSent[key] = GetTime()
	if db.all[skill] and db.all[skill].mine then
		return -- my own client read this profession: its data wins
	end
	local same, count = loc == G.LOCALE, 0
	for _, s in ipairs(list) do
		local c, p, o, name = s:match("^([0-9a-z]+):([0-9a-z]+):([0-9a-z]+):(.+)$")
		c, p, o, name = G.FromB36(c), G.FromB36(p), G.FromB36(o), G.Safe(name, 48)
		if c and c > 0 and p and o and name ~= "" and count < 200 then
			count = count + 1
			-- a name in my language always wins; one in another language only fills a gap
			if same or not db.cats[c] or db.catLoc[c] ~= G.LOCALE then
				db.cats[c] = name
				db.catLoc[c] = loc
			end
			db.cparent[c] = (p > 0 and p ~= c) and p or nil
			db.corder[c] = o
		end
	end
	if count > 0 then
		db.catSkill[skill] = true
		if same then
			db.catSkillLoc[skill] = loc
		end
		G.Notify("ProfDataChanged")
	end
end

H.AL = function(sender, skill, i, n, data)
	skill = tonumber(skill)
	if not skill then
		return
	end
	lastSent["AL" .. skill .. "wait"] = nil -- otro ya la esta enviando
	local list = P.Assemble("AL|" .. sender .. "|" .. skill, i, n, data)
	if not list then
		return
	end
	local out = {}
	local db = P.DB()
	local mine = db and db.all[skill] and db.all[skill].mine
	for pos, s in ipairs(list) do
		local a, b = s:match("^([0-9a-z]+)%.([0-9a-z]+)$")
		local rid = G.FromB36(a)
		if rid then
			local cat = G.FromB36(b) or 0
			out[rid] = cat
			-- category and position in the profession window, unless my own client read them
			if db and not mine then
				if cat > 0 then
					db.rcat[rid] = cat
				end
				db.rord[rid] = pos
			end
		end
	end
	P.SetAllRecipes(skill, out, false)
	lastSent["AL" .. skill] = GetTime()
	G.Notify("ProfDataChanged")
end

----------------------------------------------------------------------------------------------------
-- Recepcion
----------------------------------------------------------------------------------------------------

G.RegisterComm(PREFIX, function(sender, text)
	if not P.started then
		return
	end
	local fields = { strsplit(SEP, text) }
	local fn = H[fields[1]]
	if fn then
		fn(sender, unpack(fields, 2))
	end
end)

function P.IsNewer(a, b)
	local x, y = {}, {}
	for n in tostring(a):gmatch("%d+") do
		x[#x + 1] = tonumber(n)
	end
	for n in tostring(b):gmatch("%d+") do
		y[#y + 1] = tonumber(n)
	end
	for i = 1, math.max(#x, #y) do
		local p, q = x[i] or 0, y[i] or 0
		if p ~= q then
			return p > q
		end
	end
	return false
end

function P.SyncNow()
	if not P.started then
		return false
	end
	-- a manual sync asks again right away for missing recipe lists and category names
	for k in pairs(lastSent) do
		if k:match("^AQ%d") or k:match("^CQ%d") then
			lastSent[k] = nil
		end
	end
	P.SayHello(true)
	G.Notify("SyncRequested")
	return true
end

G.Listen("ProfStarted", function()
	P.SayHello(true)
end)
G.Listen("MyProfsChanged", helloAfterChange)
G.Listen("MyLinkChanged", helloAfterChange)
