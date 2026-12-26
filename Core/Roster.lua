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

-- Asked for all the time: kept once known, and forgotten when I join or leave a guild
local guildName
function G.GuildName()
	if not IsInGuild() then
		guildName = nil
		return nil
	end
	if guildName then
		return guildName
	end
	local name = GetGuildInfo("player")
	if ok(name) and name and name ~= "" then
		guildName = name
		return name
	end
	return nil
end
G.On("PLAYER_GUILD_UPDATE", function()
	guildName = nil
end)

function G.RankOf(key)
	local r = G.roster[key]
	return r and r.rank
end

-- The game sends GUILD_ROSTER_UPDATE often (every minute, and whenever any addon asks for the
-- roster). The saved entries are updated in place and the rest of the addon is only told when
-- something it shows has changed: who is online, rank, class, members joining or leaving.
local seen, cameOnline = {}, {}
local FIELDS = { "online", "class", "rank", "rankName", "guid" }

local function Readable(v)
	if ok(v) then
		return v
	end
	return nil
end

-- Fills `row` with one roster row { key, online, class, rank, rankName, guid }; false if it has no
-- name. In combat the game may hide some values: those are left empty, never kept as they come.
local scratch = {}
local function RosterRow(i, row)
	local name, rankName, rank, _, _, _, _, _, online, _, class, _, _, _, _, _, guid = GetGuildRosterInfo(i)
	name = Readable(name)
	local key = name and G.Key(name)
	if not key then
		return false
	end
	row.key = key
	row.rankName = Readable(rankName)
	row.rank = Readable(rank)
	row.online = Readable(online) and true or false
	row.class = Readable(class)
	row.guid = Readable(guid)
	return true
end

local function Scan()
	local count = GetNumGuildMembers() or 0
	if count == 0 then
		return
	end
	local roster, byGuid = G.roster, G.byGuid
	local firstScan = next(roster) == nil
	local changed = false
	-- one reused table for every row: the roster is read every minute, and big guilds have hundreds
	local row = scratch
	local read = 0
	for i = 1, count do
		if RosterRow(i, row) then
			read = read + 1
			local key = row.key
			local entry = roster[key]
			if entry == nil then
				entry = {}
				roster[key] = entry
				changed = true
			elseif row.online and not entry.online and not firstScan and not G.IsMe(key) then
				cameOnline[#cameOnline + 1] = key -- for the order alerts
			end
			for f = 1, #FIELDS do
				local field = FIELDS[f]
				if entry[field] ~= row[field] then
					entry[field] = row[field]
					changed = true
				end
			end
			if row.guid then
				byGuid[row.guid] = key
			end
			seen[key] = true
		end
	end
	-- members who left the guild: only when every row could be read (in combat the game may hide
	-- names, and a member whose row was unreadable has not left)
	for key, r in pairs(read == count and roster or {}) do
		if not seen[key] then
			if r.guid and byGuid[r.guid] == key then
				byGuid[r.guid] = nil
			end
			roster[key] = nil
			changed = true
		end
	end
	wipe(seen)
	G.Me()

	for i = 1, #cameOnline do
		G.Notify("MemberOnline", cameOnline[i])
	end
	wipe(cameOnline)
	if changed then
		G.Notify("RosterChanged")
	end
end

-- several updates in a row (other addons asking for the roster) are read once
G.On("GUILD_ROSTER_UPDATE", G.Debounce(0.5, Scan))

-- Asks the server for the roster again (the answer arrives as GUILD_ROSTER_UPDATE)
local function RequestRoster()
	local request = C_GuildInfo and C_GuildInfo.GuildRoster
	if request then
		request()
	end
end

G.On("PLAYER_LOGIN", RequestRoster)
G.On("PLAYER_GUILD_UPDATE", RequestRoster)
-- asked again every minute, to know who is online
C_Timer.NewTicker(60, function()
	if IsInGuild() then
		RequestRoster()
	end
end)
