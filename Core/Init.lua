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
local isSecret = issecretvalue or function() return false end

function G.ok(v)
	if v == nil then
		return false
	end
	return not isSecret(v)
end

function G.Now()
	return GetServerTime()
end

----------------------------------------------------------------------------------------------------
-- Eventos del juego
----------------------------------------------------------------------------------------------------

-- One error in a handler must not stop the others: report it and go on
local function SafeCall(fn, ...)
	local good, err = pcall(fn, ...)
	if not good then
		geterrorhandler()(err)
	end
end

-- Every game event gets its own small frame the first time someone asks for it
local eventFrames = {}

function G.On(event, fn)
	local frame = eventFrames[event]
	if frame == nil then
		frame = CreateFrame("Frame")
		frame.handlers = {}
		frame:SetScript("OnEvent", function(self, _, ...)
			for _, handler in ipairs(self.handlers) do
				SafeCall(handler, ...)
			end
		end)
		frame:RegisterEvent(event)
		eventFrames[event] = frame
	end
	table.insert(frame.handlers, fn)
end

-- Event of one unit only (e.g. "player"): the game doesn't call it for anyone else
function G.OnUnit(event, unit, fn)
	local frame = CreateFrame("Frame")
	frame:SetScript("OnEvent", function(_, _, ...)
		SafeCall(fn, ...)
	end)
	frame:RegisterUnitEvent(event, unit)
end

----------------------------------------------------------------------------------------------------
-- Avisos entre modulos
----------------------------------------------------------------------------------------------------

local channels = setmetatable({}, {
	__index = function(t, name)
		local list = {}
		rawset(t, name, list)
		return list
	end,
})

function G.Listen(name, fn)
	local list = channels[name]
	list[#list + 1] = fn
end

function G.Notify(name, ...)
	for _, fn in ipairs(rawget(channels, name) or {}) do
		fn(...)
	end
end

-- Returns a trigger: calling it (re)starts a countdown of `delay` seconds, and fn runs once when
-- the countdown ends without new calls. A ticker checks the deadline instead of stacking timers.
function G.Debounce(delay, fn)
	local deadline, watcher
	local function Check()
		if GetTime() < deadline then
			return
		end
		watcher:Cancel()
		watcher = nil
		fn()
	end
	return function()
		deadline = GetTime() + delay
		if watcher == nil then
			watcher = C_Timer.NewTicker(math.min(delay, 0.25), Check)
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Formato
----------------------------------------------------------------------------------------------------

-- 1234567 -> "1,234,567": peel off groups of three digits from the right
local function Thousands(n)
	local rest = floor(math.abs(n))
	local groups = {}
	while rest >= 1000 do
		table.insert(groups, 1, format("%03d", rest % 1000))
		rest = floor(rest / 1000)
	end
	table.insert(groups, 1, tostring(rest))
	return (n < 0 and "-" or "") .. table.concat(groups, ",")
end
G.Thousands = Thousands

local COIN = {
	g = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:1:0|t",
	s = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:1:0|t",
	c = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:1:0|t",
}

-- Money with coin icons: gold, silver and copper, always the exact amount (only the coins that are
-- 0 are left out: "12g 5c"). exact = true writes "0c" for nothing instead of "-".
function G.Money(copper, exact)
	if not copper or copper == 0 then
		return exact and ("0" .. COIN.c) or "-"
	end
	local sign = copper < 0 and "-" or ""
	copper = math.abs(copper)
	local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, floor(copper % 100)
	local parts = {}
	if g > 0 then
		parts[#parts + 1] = Thousands(g) .. COIN.g
	end
	if s > 0 then
		parts[#parts + 1] = s .. COIN.s
	end
	if c > 0 then
		parts[#parts + 1] = c .. COIN.c
	end
	return sign .. table.concat(parts, " ")
end

-- The same with bigger coins, for the large figures of the summary cards
local BIG_COIN = {
	g = "|TInterface\\MoneyFrame\\UI-GoldIcon:16:16:2:0|t",
	s = "|TInterface\\MoneyFrame\\UI-SilverIcon:16:16:2:0|t",
	c = "|TInterface\\MoneyFrame\\UI-CopperIcon:16:16:2:0|t",
}
function G.MoneyBig(copper)
	if not copper or copper == 0 then
		return "0" .. BIG_COIN.c
	end
	local sign = copper < 0 and "-" or ""
	copper = math.abs(copper)
	local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, floor(copper % 100)
	local parts = {}
	if g > 0 then
		parts[#parts + 1] = Thousands(g) .. BIG_COIN.g
	end
	if s > 0 then
		parts[#parts + 1] = s .. BIG_COIN.s
	end
	if c > 0 then
		parts[#parts + 1] = c .. BIG_COIN.c
	end
	return sign .. table.concat(parts, " ")
end

local MINUTE, HOUR, DAY = 60, 3600, 86400

-- "5 min ago", "3 h ago"... : the largest unit that fits, below the next step
local AGO_STEPS = {
	{ below = HOUR, unit = MINUTE, text = "%d min ago" },
	{ below = DAY, unit = HOUR, text = "%d h ago" },
	{ below = 60 * DAY, unit = DAY, text = "%d d ago" },
	{ below = 730 * DAY, unit = 30 * DAY, text = "%d months ago" },
	{ below = math.huge, unit = 365 * DAY, text = "%d years ago" },
}

function G.Ago(t)
	local elapsed = G.Now() - (t or 0)
	for _, step in ipairs(AGO_STEPS) do
		if elapsed < step.below then
			return format(L[step.text], math.max(1, floor(elapsed / step.unit)))
		end
	end
end

-- "2 d 4 h", "3 h 10 min", "12 min": the two largest units
function G.Duration(sec)
	local total = math.max(0, floor(sec))
	local days = floor(total / DAY)
	local hours = floor((total - days * DAY) / HOUR)
	local minutes = floor((total % HOUR) / MINUTE)
	if days > 0 then
		return days .. " d " .. hours .. " h"
	end
	if hours > 0 then
		return hours .. " h " .. minutes .. " min"
	end
	return math.max(1, minutes) .. " min"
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

local soundKitOf = {} -- [key] = SOUNDKIT name
for _, s in ipairs(G.SOUNDS) do
	soundKitOf[s[1]] = s[3]
end

function G.PlaySound(key)
	local kit = soundKitOf[key]
	local id = kit and SOUNDKIT and SOUNDKIT[kit]
	if id then
		PlaySound(id, "Master")
	end
end

----------------------------------------------------------------------------------------------------
-- Datos guardados (GuildEconomyDB, por cuenta)
--   opts  opciones
--   prof  profesiones, recetas, pedidos, vendedores (ver Prof\Data.lua)
--   bank  historial del banco por hermandad (ver Bank\Data.lua)
----------------------------------------------------------------------------------------------------

G.DEFAULTS = {
	-- listas de artesanos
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
	minimapButton = true,
	minimapAngle = 200,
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
	for _, part in ipairs({ "opts", "prof", "bank" }) do
		if type(db[part]) ~= "table" then
			db[part] = {}
		end
	end
	-- options the player never changed take the default (also new options after an update)
	local opts = db.opts
	-- options that no longer exist (the additions to the game's item tooltips were removed)
	opts.tooltipCrafters, opts.tooltipMax, opts.tooltipVendor = nil, nil, nil
	for key, default in pairs(G.DEFAULTS) do
		if opts[key] == nil then
			opts[key] = default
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
