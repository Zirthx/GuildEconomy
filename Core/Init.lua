-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Nucleo: espacio de nombres, eventos, avisos entre modulos, formato y datos guardados.

local ADDON, G = ...
local L = G.L

G.ADDON = ADDON
G.Prof = {}
G.Bank = {}

local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
G.VERSION = (getMeta and getMeta(ADDON, "Version")) or "0"

G.ACCENT = "|cff4ddbd1"
G.ACCENT_RGB = { 0.30, 0.86, 0.82 }
G.GREY, G.GREEN, G.RED, G.GOLD, G.ORANGE = "|cff9d9d9d", "|cff40ff40", "|cffff6060", "|cffffd100", "|cffff9933"
G.ONLINE = "|TInterface\\Common\\Indicator-Green:10:10|t" -- marca de conectado

local floor, format = math.floor, string.format

function G.Print(msg)
	print(G.ACCENT .. "Guild Economy|r: " .. tostring(msg))
end

-- En combate el cliente puede devolver "valores secretos" que no se pueden leer ni comparar.
function G.ok(v)
	return v ~= nil and not (issecretvalue and issecretvalue(v))
end

function G.Now()
	return GetServerTime()
end

----------------------------------------------------------------------------------------------------
-- Eventos del juego
----------------------------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local eventLists = {}

function G.On(event, fn)
	local list = eventLists[event]
	if not list then
		list = {}
		eventLists[event] = list
		eventFrame:RegisterEvent(event)
	end
	list[#list + 1] = fn
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
	local list = eventLists[event]
	for i = 1, #list do
		local good, err = pcall(list[i], ...)
		if not good then
			geterrorhandler()(err)
		end
	end
end)

-- Event of one unit only (e.g. "player"): the game doesn't call it for anyone else
function G.OnUnit(event, unit, fn)
	local f = CreateFrame("Frame")
	f:RegisterUnitEvent(event, unit)
	f:SetScript("OnEvent", function(_, _, ...)
		local good, err = pcall(fn, ...)
		if not good then
			geterrorhandler()(err)
		end
	end)
end

----------------------------------------------------------------------------------------------------
-- Avisos entre modulos
----------------------------------------------------------------------------------------------------

local listeners = {}

function G.Listen(name, fn)
	listeners[name] = listeners[name] or {}
	table.insert(listeners[name], fn)
end

function G.Notify(name, ...)
	local list = listeners[name]
	if not list then
		return
	end
	for i = 1, #list do
		list[i](...)
	end
end

-- Ejecuta fn una sola vez, `delay` segundos despues de la ultima llamada.
function G.Debounce(delay, fn)
	local armed, due = false, 0
	local function Fire()
		local left = due - GetTime()
		if left > 0.05 then
			C_Timer.After(left, Fire)
		else
			armed = false
			fn()
		end
	end
	return function()
		due = GetTime() + delay
		if not armed then
			armed = true
			C_Timer.After(delay, Fire)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Formato
----------------------------------------------------------------------------------------------------

local function Thousands(n)
	local s = tostring(floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end
G.Thousands = Thousands

local COIN = {
	g = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t",
	s = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:1:0|t",
	c = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:1:0|t",
}

-- Dinero con iconos; sin cobre cuando hay oro, para columnas estrechas
function G.Money(copper, exact)
	if not copper or copper == 0 then
		return exact and ("0" .. COIN.c) or "-"
	end
	local sign = copper < 0 and "-" or ""
	copper = math.abs(copper)
	local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
	local parts = {}
	if g > 0 then
		parts[#parts + 1] = Thousands(g) .. COIN.g
	end
	if s > 0 and (exact or g < 100000) then
		parts[#parts + 1] = s .. COIN.s
	end
	if c > 0 and (exact or g == 0) then
		parts[#parts + 1] = c .. COIN.c
	end
	return sign .. table.concat(parts, " ")
end

function G.MoneyPlain(copper)
	local sign = copper < 0 and "-" or ""
	copper = math.abs(copper)
	local g, s = floor(copper / 10000), floor(copper / 100) % 100
	if g > 0 then
		return format(L["%s%sg %ds"], sign, Thousands(g), s)
	end
	return format(L["%s%ds %dc"], sign, s, copper % 100)
end

function G.Ago(t)
	local d = G.Now() - (t or 0)
	if d < 3600 then
		return format(L["%d min ago"], math.max(1, floor(d / 60)))
	elseif d < 86400 then
		return format(L["%d h ago"], floor(d / 3600))
	elseif d < 86400 * 60 then
		return format(L["%d d ago"], floor(d / 86400))
	elseif d < 86400 * 730 then
		return format(L["%d months ago"], floor(d / (86400 * 30)))
	end
	return format(L["%d years ago"], floor(d / (86400 * 365)))
end

-- "2 d 4 h", "3 h 10 min", "12 min"
function G.Duration(sec)
	sec = math.max(0, floor(sec))
	local d, h, m = floor(sec / 86400), floor(sec / 3600) % 24, floor(sec / 60) % 60
	if d > 0 then
		return format("%d d %d h", d, h)
	elseif h > 0 then
		return format("%d h %d min", h, m)
	end
	return format("%d min", math.max(1, m))
end

function G.DateTime(t)
	return date(L["%m/%d/%Y %H:%M"], t)
end

function G.DateShort(t)
	return date(L["%m/%d/%Y"], t)
end

----------------------------------------------------------------------------------------------------
-- Sonidos elegibles en las opciones
----------------------------------------------------------------------------------------------------

G.SOUNDS = {
	{ "ready", L["Ready check"], "READY_CHECK" },
	{ "raid", L["Raid warning"], "RAID_WARNING" },
	{ "quest", L["Quest complete"], "IG_QUEST_LIST_COMPLETE" },
	{ "ping", L["Map ping"], "MAP_PING" },
	{ "ah", L["Auction house"], "AUCTION_WINDOW_OPEN" },
	{ "none", L["No sound"] },
}

function G.PlaySound(key)
	for _, s in ipairs(G.SOUNDS) do
		if s[1] == key and s[3] then
			local id = SOUNDKIT and SOUNDKIT[s[3]]
			if id then
				PlaySound(id, "Master")
			end
			return
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Datos guardados (GuildEconomyDB, por cuenta)
--   opts  opciones
--   prof  profesiones, recetas, pedidos, vendedores (ver Prof\Data.lua)
--   bank  historial del banco por hermandad (ver Bank\Data.lua)
----------------------------------------------------------------------------------------------------

G.DEFAULTS = {
	-- descripciones emergentes
	tooltipCrafters = true,
	tooltipVendor = true,
	tooltipMax = 6,
	onlineFirst = true,
	-- pedidos
	orderAlerts = true,
	loginAlerts = true,
	orderSound = "ready",
	-- cooldowns
	remind = true,
	remindSound = "raid",
	-- banco
	bankAutoRead = true,
	bankShare = true,
	bankRepairsInNet = true,
	bankGroupAlts = true,
	bankTrustRank = -1, -- accept shared bank history from anyone in the guild (can be limited in the options)
	-- ventana
	scale = 1,
}

local function InitDB()
	local db = GuildEconomyDB
	if type(db) ~= "table" then
		db = {}
	end
	if db.v == 1 then
		-- primera version: los datos de profesiones estaban en la raiz
		db = { v = 2, prof = { guilds = db.guilds, out = db.out, rcat = db.rcat, cats = db.cats } }
	elseif db.v ~= 2 then
		db = { v = 2 }
	end
	db.opts = db.opts or {}
	db.prof = db.prof or {}
	db.bank = db.bank or {}
	for k, v in pairs(G.DEFAULTS) do
		if db.opts[k] == nil then
			db.opts[k] = v
		end
	end
	-- options version 3: undoes the change of an early 0.3.1 build, which moved "anyone" to "officers"
	if db.opts.optsVersion == 2 and db.opts.bankTrustRank == 1 then
		db.opts.bankTrustRank = -1
	end
	db.opts.optsVersion = 3
	GuildEconomyDB = db
	G.db, G.opts = db, db.opts
end

G.On("ADDON_LOADED", function(name)
	if name == ADDON then
		InitDB()
		G.Notify("Loaded")
	end
end)
