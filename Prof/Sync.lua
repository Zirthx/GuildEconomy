-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Profesiones: intercambio de datos con los miembros de la hermandad que usan Guild Economy.
-- Prefijo "GuildEconomyP", campos separados por "~". Solo se acepta lo que cada miembro dice de si mismo
-- (salvo los vendedores, que son datos del mundo, y las recetas de miembros desconectados que otro
-- reenvia: ver "Relay" abajo, con sus limites).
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
--   XD~i~n~member:skill:date,...                what I have of everyone (sent when I log in)
--   XR~member~skill~hash~date~rank~max~icon~i~n~ids  recipes of an offline member, passed on
--   XQ~i~n~member:skill:date,...                send me what you have newer than these dates
--   XP~member~skill~date~spec~link              specialisation and link of a list passed on
--   XA~member~alt,alt                           alts of an offline member, passed on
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
	local chunks = { "" }
	for _, s in ipairs(items) do
		local last = chunks[#chunks]
		if last == "" then
			chunks[#chunks] = s
		elseif #last + 1 + #s > room then
			chunks[#chunks + 1] = s
		else
			chunks[#chunks] = last .. "," .. s
		end
	end
	local total = #chunks
	for i = 1, total do
		G.Send(PREFIX, head .. SEP .. i .. SEP .. total .. SEP .. chunks[i], prio)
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
	-- my other characters in this guild
	local alts = P.AltsOf(G.Me())
	table.sort(alts)
	for i, alt in ipairs(alts) do
		alts[i] = G.Clean(alt)
	end
	local text = table.concat(alts, ",")
	if text ~= "" and #text < MAX_LEN - 4 then
		Send("A", text)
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
			G.db.newestVersion = ver -- remembered, so the Home page notice stays until I update
			G.Print(format(L["%sA newer version of Guild Economy is available (%s)|r; you have %s."], G.ORANGE, ver, G.VERSION))
			G.Notify("UpdateAvailable", ver)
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
	P.AskProfessionData(skill)
	G.Notify("ProfDataChanged")
end

-- Full recipe list of a profession: if I don't have it yet, I ask whoever has it (it comes with
-- its categories). If I have the list but not the category names in my game's language, only those
-- are asked for: any member who has them in that language can answer. Used when a member tells me
-- about a profession, and when someone passes on the recipes of an offline member.
function P.AskProfessionData(skill)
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
	p.via = nil -- straight from the owner: replaces anything passed on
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
	m.altsVia = nil -- straight from the owner: a list passed on never replaces it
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
-- Relay: recipes of members who are offline, passed on by whoever has them
--
-- Recipes normally come from their owner, so someone who learnt a recipe and logged off before I
-- logged in would stay unknown to me until we were both online. Now, when I log in, I send a short
-- digest of what I have ("XD": member, profession and date of each recipe list), and the members
-- online pass me the lists they have that are newer ("XR"), but only for members who are offline:
-- an online member answers for themselves, as before.
--
-- It works both ways: when the digest shows that the one logging in has lists newer than mine, I
-- ask for them ("XQ"). Several members may need the same ones: each waits a random moment and
-- leaves out what someone else has already asked for, since the answers reach everyone. Along with
-- each list go its specialisation and profession link ("XP") and the owner's alts ("XA"), so a
-- member who logs in later sees the same as one who was there when the owner was online.
--
-- What is passed on is never trusted more than the owner: it is only taken for members of the guild
-- who are offline, never about my own characters, only if it is newer than what I have, and only if
-- the list matches its fingerprint. A link is only taken if it carries the owner's own character id.
-- Anything the owner sends later replaces it.
----------------------------------------------------------------------------------------------------

local RELAY_MAX = 40          -- lists one member passes on (or asks for) per digest received
local RELAY_MAX_RECIPES = 1500
local relayWait = {}          -- [owner|skill] = { ts, timer }: my pending relays
local askWait = {}            -- [owner|skill] = date of mine: lists I am about to ask for
local askTimer

local function RelayKey(owner, skill)
	return owner .. "|" .. skill
end

-- Lists are passed on only for members of the guild who are offline
local function OfflineInGuild(owner)
	return owner ~= nil and G.roster[owner] ~= nil and not G.IsOnline(owner)
end

-- ...and taken (or asked for) only if they are not about my own characters
local function RelayableOwner(owner)
	return OfflineInGuild(owner) and not P.IsMine(owner)
end

-- Date of the recipe list I have for that member's profession (0 = none)
local function MyListDate(owner, skill)
	local m = P.Member(owner)
	local p = m and m.profs[skill]
	return (p and p.recipes and next(p.recipes)) and (p.ts or 0) or 0
end

-- A trade link of that member's profession: well-formed, and carrying their own character id
-- (the roster gives it), so nobody can pass on someone else's link as theirs
local function OwnersLink(owner, skill, link)
	if not (type(link) == "string" and #link < 250
		and (link:match(TRADE_LINK) or link:match(TRADE_LINK_NEW))) then
		return false
	end
	local guid, linkSkill = link:match("Htrade:(Player%-[%x%-]+):%d+:(%d+)|h")
	local r = G.roster[owner]
	return guid ~= nil and r ~= nil and r.guid == guid and tonumber(linkSkill) == skill
end

function P.SendRelayDigest()
	local g = P.Guild()
	if not (P.started and g) or SentRecently("XD", 60) then
		return
	end
	-- my other characters are included (not the one I'm playing: it answers for itself), so the
	-- members who have older lists of them can ask me for the new ones
	local items = {}
	for key, m in pairs(g.members) do
		if not G.IsMe(key) then
			for skill, p in pairs(m.profs or {}) do
				if (p.ts or 0) > 0 and p.recipes and next(p.recipes) then
					items[#items + 1] = G.Clean(key) .. ":" .. skill .. ":" .. G.B36(p.ts)
				end
			end
		end
	end
	-- an empty digest is sent too: it means "I have nothing, send me what you have"
	if #items == 0 then
		items[1] = "-"
	end
	P.SendChunks("BULK", "XD", items)
end

local function SendRelay(owner, skill)
	local m = P.Member(owner)
	local p = m and m.profs[skill]
	if not (p and p.recipes) or G.IsOnline(owner) then
		return
	end
	local ids = {}
	for rid in pairs(p.recipes) do
		ids[#ids + 1] = rid
	end
	table.sort(ids)
	for i, rid in ipairs(ids) do
		ids[i] = G.B36(rid)
	end
	local name = G.Clean(owner)
	local head = table.concat({ "XR", name, skill, P.Hash(p.recipes), G.B36(p.ts or 0),
		p.rank or 0, p.max or 0, p.icon or 0 }, SEP)
	P.SendChunks("BULK", head, ids)
	-- its specialisation and link, when I know them (the link only if it fits in one message)
	local link = (p.link and #p.link < MAX_LEN - #name - 40) and p.link or ""
	if (p.spec or "") ~= "" or link ~= "" then
		SendBulk("XP", name, skill, G.B36(p.ts or 0), p.spec or "", link)
	end
	-- and the owner's alts, once per member
	if not SentRecently("XA" .. owner, 120) then
		local alts = P.IsMine(owner) and P.AltsOf(owner) or {}
		if not P.IsMine(owner) then
			for alt in pairs(m.alts or {}) do
				alts[#alts + 1] = alt
			end
		end
		table.sort(alts)
		for a, alt in ipairs(alts) do
			alts[a] = G.Clean(alt)
		end
		local text = table.concat(alts, ",")
		if text ~= "" and #text < MAX_LEN - #name - 8 then
			SendBulk("XA", name, text)
		end
	end
end

-- Pass on that list after a random wait, unless another member sends it first (see H.XR)
local function ScheduleRelay(owner, skill, ts, order)
	local k = RelayKey(owner, skill)
	if relayWait[k] or SentRecently("XR" .. k, 120) then
		return
	end
	local wait = { ts = ts }
	wait.timer = C_Timer.NewTimer(2 + random() * 10 + order * 0.2, function()
		relayWait[k] = nil
		SendRelay(owner, skill)
	end)
	relayWait[k] = wait
end

-- Ask for the lists in askWait after a random wait: what someone else asks for in the meantime is
-- left out (H.XQ), and what has already arrived too (H.XR)
local function AskSoon()
	if askTimer then
		return
	end
	askTimer = C_Timer.NewTimer(2 + random() * 6, function()
		askTimer = nil
		local items = {}
		for k, ts in pairs(askWait) do
			local owner, skill = k:match("^(.+)|(%d+)$")
			if owner and RelayableOwner(owner) and #items < RELAY_MAX then
				items[#items + 1] = G.Clean(owner) .. ":" .. skill .. ":" .. G.B36(ts)
			end
		end
		wipe(askWait)
		if #items > 0 then
			P.SendChunks("BULK", "XQ", items)
		end
	end)
end

-- Someone logged in and says what they have: I pass on what I have that is newer, about members
-- who are offline. Each list waits a random moment and is dropped if another member sends it first.
-- And if they have lists newer than mine, I ask for them.
H.XD = function(sender, i, n, data)
	local list = P.Assemble("XD|" .. sender, i, n, data)
	local g = P.Guild()
	if not (list and g) or SentRecently("XDfrom" .. sender, 60) then
		return
	end
	local theirs = {}
	local wanted = 0
	for _, s in ipairs(list) do
		local owner, skill, ts = s:match("^(.+):(%d+):([0-9a-z]+)$")
		if owner then
			ts = G.FromB36(ts) or 0
			theirs[RelayKey(owner, skill)] = ts
			-- newer than mine: I ask for it (never about the one who sent the digest: they are online)
			owner, skill = G.SafeName(owner), tonumber(skill)
			if owner and skill and owner ~= sender and RelayableOwner(owner) and wanted < RELAY_MAX then
				local mine = MyListDate(owner, skill)
				if ts > mine and ts <= G.Now() + 300 then
					local k = RelayKey(owner, skill)
					askWait[k] = math.min(askWait[k] or mine, mine)
					wanted = wanted + 1
				end
			end
		end
	end
	if wanted > 0 then
		AskSoon()
	end
	local candidates = {}
	for key, m in pairs(g.members) do
		-- never about the one asking, and only members who are offline now
		if key ~= sender and G.roster[key] and not G.IsOnline(key) then
			for skill, p in pairs(m.profs or {}) do
				local ts = p.ts or 0
				if ts > 0 and p.recipes and next(p.recipes) and ts > (theirs[RelayKey(key, skill)] or 0) then
					candidates[#candidates + 1] = { owner = key, skill = skill, ts = ts }
				end
			end
		end
	end
	-- the newest first: those are the ones most likely to be missing
	table.sort(candidates, function(a, b) return a.ts > b.ts end)
	for c = 1, math.min(#candidates, RELAY_MAX) do
		local e = candidates[c]
		ScheduleRelay(e.owner, e.skill, e.ts, c)
	end
end

-- Someone asks for the lists newer than the dates they give: I pass on those I have. If I was about
-- to ask for the same ones (as old as theirs, or older), the answer will reach me too: I leave them out.
H.XQ = function(sender, i, n, data)
	local list = P.Assemble("XQ|" .. sender, i, n, data)
	if not list or SentRecently("XQfrom" .. sender, 20) then
		return
	end
	local order = 0
	for _, s in ipairs(list) do
		local owner, skill, ts = s:match("^(.+):(%d+):([0-9a-z]+)$")
		owner, skill, ts = G.SafeName(owner), tonumber(skill), G.FromB36(ts or "")
		if owner and skill and ts and owner ~= sender then
			local k = RelayKey(owner, skill)
			if askWait[k] and ts <= askWait[k] then
				askWait[k] = nil
			end
			-- my own offline characters too: nobody knows their lists better than me
			local mine = MyListDate(owner, skill)
			if mine > ts and OfflineInGuild(owner) and order < RELAY_MAX then
				order = order + 1
				ScheduleRelay(owner, skill, mine, order)
			end
		end
	end
end

H.XR = function(sender, owner, skill, hash, tsText, rank, max, icon, i, n, data)
	owner, skill = G.SafeName(owner), tonumber(skill)
	local ts = G.FromB36(tsText or "")
	if not (owner and skill and ts and ValidHash(hash)) then
		return
	end
	local k = RelayKey(owner, skill)
	-- it is on its way: no need to ask for it
	if askWait[k] and ts > askWait[k] then
		askWait[k] = nil
	end
	-- someone else is passing on this list (as new as mine, or newer): mine is not needed
	local wait = relayWait[k]
	if wait and ts >= wait.ts then
		wait.timer:Cancel()
		relayWait[k] = nil
		lastSent["XR" .. k] = GetTime()
	end
	local list = P.Assemble("XR|" .. sender .. "|" .. k .. "|" .. hash, i, n, data)
	if not list then
		return
	end
	-- only about guild members who are offline, never about my own characters, never from the future
	if P.IsMine(owner) or not G.roster[owner] or G.IsOnline(owner) or ts > G.Now() + 300
		or #list > RELAY_MAX_RECIPES then
		return
	end
	local m = P.Member(owner, true)
	local p = m.profs[skill]
	if p and (p.ts or 0) >= ts then
		return -- what I have is as new (or it came from the owner)
	end
	local recipes = {}
	for _, s in ipairs(list) do
		local rid = G.FromB36(s)
		if rid then
			recipes[rid] = true
		end
	end
	if P.Hash(recipes) ~= hash then
		return -- the list doesn't match its fingerprint
	end
	if not p then
		p = {}
		m.profs[skill] = p
	end
	p.recipes, p.hash, p.ts = recipes, hash, ts
	p.rank = tonumber(rank) or p.rank
	p.max = tonumber(max) or p.max
	p.icon = tonumber(icon) or p.icon
	p.name = P.ProfName(skill, p.name)
	p.via = sender -- passed on, not from the owner (/gestatus could show it)
	m.addon = true
	P.InvalidateIndex()
	P.QueueOutputs(recipes)
	-- the profession's full list and categories, if I don't have them (nobody online may have it)
	P.AskProfessionData(skill)
	G.Notify("ProfDataChanged")
end

-- Specialisation and link of a list passed on: taken for the same list I have (or a newer one, which
-- would replace it anyway), and never over what the owner told me in person
H.XP = function(_, owner, skill, tsText, spec, link)
	owner, skill = G.SafeName(owner), tonumber(skill)
	local ts = G.FromB36(tsText or "")
	if not (owner and skill and ts and RelayableOwner(owner)) then
		return
	end
	local m = P.Member(owner)
	local p = m and m.profs[skill]
	if not p or (p.ts or 0) > ts then
		return
	end
	local direct = p.via == nil and (p.ts or 0) == ts -- the owner sent me this very list
	local changed = false
	local cleanSpec = P.CleanSpec(skill, spec)
	if cleanSpec and cleanSpec ~= p.spec and not (direct and p.spec) then
		p.spec, changed = cleanSpec, true
	end
	if link and link ~= "" and link ~= p.link and not (direct and p.link) and OwnersLink(owner, skill, link) then
		p.link, changed = link, true
	end
	if changed then
		G.Notify("ProfDataChanged")
	end
end

-- Alts of an offline member, passed on: only when the owner hasn't told me in person. They only
-- count when both characters list each other (P.AltsOf), as before.
H.XA = function(_, owner, list)
	owner = G.SafeName(owner)
	if not (RelayableOwner(owner) and type(list) == "string") then
		return
	end
	local m = P.Member(owner)
	if not m or (m.alts and not m.altsVia) then
		return
	end
	local alts, n = {}, 0
	for raw in list:gmatch("[^,]+") do
		local name = G.SafeName(raw)
		if name and name ~= owner and n < 20 then
			alts[name] = true
			n = n + 1
		end
	end
	if n > 0 then
		m.alts, m.altsVia = alts, true
		G.Notify("ProfDataChanged")
	end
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

-- Version a is newer than b ("0.4.10" > "0.4.9"): numbers compared one by one, missing ones are 0
function P.IsNewer(a, b)
	local partsA, partsB = tostring(a):gmatch("%d+"), tostring(b):gmatch("%d+")
	repeat
		local x, y = partsA(), partsB()
		if x == nil and y == nil then
			return false
		end
		x, y = tonumber(x) or 0, tonumber(y) or 0
		if x ~= y then
			return x > y
		end
	until false
end

-- A newer version seen in an earlier session is still news, unless this one is already that new
function P.UpdateAvailable()
	local v = P.newestSeen
	return v and P.IsNewer(v, G.VERSION) and v or nil
end

G.Listen("Loaded", function()
	local v = G.db.newestVersion
	if v and P.IsNewer(v, G.VERSION) then
		P.newestSeen = v
	else
		G.db.newestVersion = nil
	end
end)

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

-- after logging in (once the roster is known), and on a manual sync: what I have, so the members
-- online can pass me the recipes of the ones who are offline
G.Listen("ProfStarted", function()
	C_Timer.After(15 + random() * 10, P.SendRelayDigest)
end)
G.Listen("SyncRequested", function()
	C_Timer.After(3, P.SendRelayDigest)
end)
