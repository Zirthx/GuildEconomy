-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Identidad de los personajes y lista de la hermandad.
-- En WoW Forever un personaje se llama "Nombre Apellido" y hay un solo reino: la clave de un
-- personaje es su nombre completo sin reino. UnitName("player") solo da el nombre de pila, asi
-- que el nombre completo se busca en la lista de la hermandad por GUID.

local _, G = ...
local ok = G.ok

G.roster = {}  -- [clave] = { online, class, rank, rankName, guid }
G.byGuid = {}  -- [guid] = clave

local myKey

function G.Key(name)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return name:match("^[^%-]+")
end

function G.Me()
	if myKey then
		return myKey
	end
	local guid = UnitGUID("player")
	if ok(guid) and G.byGuid[guid] then
		myKey = G.byGuid[guid]
	end
	return myKey
end

function G.IsMe(key)
	return key ~= nil and key == G.Me()
end

function G.IsOnline(key)
	if G.IsMe(key) then
		return true
	end
	local r = G.roster[key]
	return r ~= nil and r.online == true
end

function G.ClassOf(key)
	local r = G.roster[key]
	return r and r.class
end

function G.ClassHex(key, fallbackClass)
	local cls = G.ClassOf(key) or fallbackClass
	local c = cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
	if c and c.colorStr then
		return "|c" .. c.colorStr
	end
	return "|cffffffff"
end

function G.Colored(key, fallbackClass)
	return G.ClassHex(key, fallbackClass) .. (key or "?") .. "|r"
end

function G.GuildName()
	if not IsInGuild() then
		return nil
	end
	local name = GetGuildInfo("player")
	if ok(name) and name and name ~= "" then
		return name
	end
	return nil
end

function G.RankOf(key)
	local r = G.roster[key]
	return r and r.rank
end

local wasOnline = {}

local function Scan()
	local n = GetNumGuildMembers()
	if not n or n == 0 then
		return
	end
	local roster, byGuid = {}, {}
	for i = 1, n do
		local name, rankName, rankIndex, _, _, _, _, _, online, _, cls, _, _, _, _, _, guid = GetGuildRosterInfo(i)
		if ok(name) and name then
			local key = G.Key(name)
			roster[key] = {
				online = (ok(online) and online) and true or false,
				class = ok(cls) and cls or nil,
				rank = ok(rankIndex) and rankIndex or nil,
				rankName = ok(rankName) and rankName or nil,
				guid = ok(guid) and guid or nil,
			}
			if ok(guid) and guid then
				byGuid[guid] = key
			end
		end
	end
	G.roster, G.byGuid = roster, byGuid
	G.Me()

	-- quien acaba de conectarse (para los avisos de pedidos)
	local first = next(wasOnline) == nil
	for key, r in pairs(roster) do
		if r.online and not wasOnline[key] and not first and not G.IsMe(key) then
			G.Notify("MemberOnline", key)
		end
	end
	wasOnline = {}
	for key, r in pairs(roster) do
		if r.online then
			wasOnline[key] = true
		end
	end
	G.Notify("RosterChanged")
end

G.On("GUILD_ROSTER_UPDATE", Scan)

G.On("PLAYER_LOGIN", function()
	if C_GuildInfo and C_GuildInfo.GuildRoster then
		C_GuildInfo.GuildRoster()
	end
end)

G.On("PLAYER_GUILD_UPDATE", function()
	if C_GuildInfo and C_GuildInfo.GuildRoster then
		C_GuildInfo.GuildRoster()
	end
end)

-- La lista se pide de nuevo cada cierto tiempo para saber quien esta conectado
C_Timer.NewTicker(60, function()
	if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
		C_GuildInfo.GuildRoster()
	end
end)
