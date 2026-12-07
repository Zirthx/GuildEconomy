-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Vendedores de materiales. Al abrir la ventana de un vendedor se apuntan los materiales que vende
-- (precio, vendedor, zona y posicion en el mapa) y se comparten con la hermandad:
--   V~objeto=precio=mapa=x=y=vendedor=zona=pnj=idioma;...   (x, y de 0 a 10000)
-- (versions before 0.5.2 send and read only the first seven fields)
--
-- Several vendors are kept per material, one per NPC (by its number, so the same NPC seen by players
-- with the game in different languages is one vendor). Only one is shown, the closest to where I am:
-- same zone, then same continent, then the cheapest. An NPC's name in my game's language is kept
-- over one in another language, and the price I saw myself (reputation discounts) over someone else's.

local _, G = ...
local L = G.L
local P = G.Prof
local H = P.handlers

local format, floor, tonumber = string.format, math.floor, tonumber

-- Vendors kept per material, to pick the closest (only that one is shown). Enough for any material
-- of the game; past it, the one seen least recently goes.
local MAX_PER_ITEM = 40

-- G.db.prof.vendors[item] = { [npc] = { p = price, n = name, z = zone, m = map, x, y,
--   t = when seen, loc = language of the name, mine = I saw this price myself } }
-- npc is the NPC's number; vendors saved before 0.5.2 (one per material) are kept as "?name".
local migrated = false
local function DB()
	local db = P.DB()
	local vendors = db and db.vendors
	if vendors and not migrated then
		migrated = true
		for item, v in pairs(vendors) do
			if type(v) ~= "table" then
				vendors[item] = nil
			elseif v.p then
				vendors[item] = { ["?" .. (v.n or "?")] = {
					p = v.p, n = v.n, z = v.z, m = v.m, x = v.x, y = v.y, t = 0,
					loc = v.mine and G.LOCALE or nil, mine = v.mine,
				} }
			end
		end
	end
	return vendors
end

-- Number of the NPC whose window is open, or nil
local function NpcId()
	local guid = UnitGUID("npc")
	if not (G.ok(guid) and type(guid) == "string") then
		return nil
	end
	local kind, _, _, _, _, id = strsplit("-", guid)
	id = tonumber(id)
	return (kind == "Creature" and id and id > 0) and id or nil
end

-- Saves one vendor of a material. Returns true if it is news (new vendor, or another price or place).
local function Store(item, key, e, seenByMe)
	local db = DB()
	if not db then
		return false
	end
	local list = db[item]
	if not list then
		list = {}
		db[item] = list
	end
	-- the same NPC, saved before 0.5.2 under its name: this entry replaces it
	if type(key) == "number" and e.n and list["?" .. e.n] then
		list["?" .. e.n] = nil
	end
	local old = list[key]
	local news = not old or old.p ~= e.p or old.m ~= e.m
	if old and not seenByMe then
		if old.mine then
			e.p, e.mine = old.p, true -- the price I pay beats someone else's
		end
		if old.loc == G.LOCALE and e.loc ~= G.LOCALE then
			e.n, e.z, e.loc = old.n, old.z, old.loc -- the name in my language stays
		end
		e.m, e.x, e.y = e.m or old.m, e.x or old.x, e.y or old.y
	end
	if seenByMe then
		e.mine = true
	end
	e.t = G.Now()
	list[key] = e
	-- at most MAX_PER_ITEM vendors: the one seen longest ago goes
	local count, oldestKey, oldestT = 0, nil, nil
	for k, v in pairs(list) do
		count = count + 1
		if k ~= key and (not oldestT or (v.t or 0) < oldestT) then
			oldestKey, oldestT = k, v.t or 0
		end
	end
	if count > MAX_PER_ITEM and oldestKey then
		list[oldestKey] = nil
	end
	return news
end

local TRADE_GOODS = Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods or 7

-- Every reagent of the recipes known in the guild: built when first needed, and again only once
-- more recipes are known (P.outVersion), not on every message from the guild
local reagentSet, reagentVersion
local function KnownReagents()
	if reagentSet and reagentVersion == P.outVersion then
		return reagentSet
	end
	reagentSet, reagentVersion = {}, P.outVersion
	local db = P.DB()
	for rid in pairs(db and db.out or {}) do
		P.AddReagentItems(rid, reagentSet)
	end
	return reagentSet
end

-- A crafting material ("Trade Goods") or a reagent of some known recipe
local function IsReagent(item)
	return select(6, C_Item.GetItemInfoInstant(item)) == TRADE_GOODS or KnownReagents()[item] == true
end

-- Where I am standing (in front of the vendor): map and x, y from 0 to 10000, or nil (instances...)
local function StandingAt()
	if not (C_Map and C_Map.GetBestMapForUnit) then
		return nil
	end
	local map = C_Map.GetBestMapForUnit("player")
	local spot = map and C_Map.GetPlayerMapPosition(map, "player")
	local x, y
	if spot then
		x, y = spot:GetXY()
	end
	if not (x and y) or x + y == 0 then
		return nil
	end
	return map, floor(x * 10000 + 0.5), floor(y * 10000 + 0.5)
end

-- What the vendor sells in slot i: { item, price, stack, limited, special }, or nil
local function Offer(i)
	local item = GetMerchantItemID(i)
	if not item then
		return nil
	end
	local offer = { item = item }
	local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(i)
	if info then
		offer.price, offer.stack = info.price, info.stackCount
		offer.limited, offer.special = (info.numAvailable or -1) ~= -1, info.hasExtendedCost
	elseif GetMerchantItemInfo then
		local values = { GetMerchantItemInfo(i) }
		offer.price, offer.stack = values[3], values[4]
		offer.limited, offer.special = (values[5] or -1) ~= -1, values[8]
	else
		return nil
	end
	return offer
end

-- Price of one unit, when it is a reagent sold for gold in unlimited quantity
local function UnitPrice(offer)
	if offer.special or offer.limited or not offer.price or offer.price <= 0 then
		return nil
	end
	if not IsReagent(offer.item) then
		return nil
	end
	local each = offer.price / math.max(1, offer.stack or 1)
	return math.max(1, floor(each + 0.5))
end

-- Sends the entries in as few messages as fit, separated by ";"
local function SendEntries(entries)
	local batch = ""
	for _, entry in ipairs(entries) do
		if batch ~= "" and #batch + 1 + #entry > 238 then
			P.Send("BULK", "V", batch)
			batch = ""
		end
		batch = batch == "" and entry or (batch .. ";" .. entry)
	end
	if batch ~= "" then
		P.Send("BULK", "V", batch)
	end
end

local function ScanMerchant()
	local db = DB()
	if not (db and GetMerchantNumItems and GetMerchantItemID) then
		return
	end
	local name = UnitName("npc")
	name = (G.ok(name) and type(name) == "string" and name ~= "") and name or "?"
	local npc = NpcId()
	local key = npc or ("?" .. name)
	local zone = (GetZoneText and GetZoneText()) or ""
	local map, x, y = StandingAt()
	local news = {}
	for i = 1, GetMerchantNumItems() do
		local offer = Offer(i)
		local price = offer and UnitPrice(offer)
		if price then
			local e = { p = price, n = name, z = zone, m = map, x = x, y = y, loc = G.LOCALE }
			if Store(offer.item, key, e, true) then
				news[#news + 1] = table.concat({ offer.item, price, map or 0, x or 0, y or 0,
					G.Clean(name), G.Clean(zone), npc or 0, G.LOCALE }, "=")
			end
		end
	end
	if #news > 0 and P.started then
		SendEntries(news)
	end
end

H.V = function(_, text)
	if not DB() then
		return
	end
	local n = 0
	for entry in (text or ""):gmatch("[^;]+") do
		n = n + 1
		if n > 20 then
			break
		end
		local item, price, map, x, y, npcName, zone, npc, loc = strsplit("=", entry)
		item, price, map, x, y, npc = tonumber(item), tonumber(price), tonumber(map), tonumber(x), tonumber(y), tonumber(npc)
		-- only sane values; names and zones without colour/texture codes
		local valid = item and item > 0 and price and price > 0 and price < 1e8
			and (not x or (x >= 0 and x <= 10000)) and (not y or (y >= 0 and y <= 10000))
		if valid then
			local name = G.Safe(npcName, 40)
			name = name ~= "" and name or "?"
			npc = (npc and npc > 0 and npc < 1e8) and floor(npc) or nil
			loc = (type(loc) == "string" and loc:match("^%a%a%a%a$")) and loc or nil
			Store(item, npc or ("?" .. name), {
				p = price, n = name, z = G.Safe(zone, 40), loc = loc,
				m = (map and map > 0) and map or nil,
				x = (map and map > 0) and x or nil, y = (map and map > 0) and y or nil,
			}, false)
		end
	end
end

-- Zone and continent a map belongs to (going up the map tree), remembered once worked out
local places = {}
local ZONE_TYPE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
local CONTINENT_TYPE = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2

local function Place(map)
	if not (map and C_Map and C_Map.GetMapInfo) then
		return nil, nil
	end
	local known = places[map]
	if not known then
		local zone, continent
		local id, depth = map, 0
		while id and id > 0 and depth < 10 do
			local info = C_Map.GetMapInfo(id)
			if not info then
				break
			end
			if not zone and info.mapType and info.mapType <= ZONE_TYPE then
				zone = id
			end
			if info.mapType == CONTINENT_TYPE then
				continent = id
				break
			end
			id, depth = info.parentMapID, depth + 1
		end
		known = { zone = zone or map, continent = continent or zone or map }
		places[map] = known
	end
	return known.zone, known.continent
end

-- The vendor of a material closest to me (same zone, then same continent, then the cheapest, then
-- the one seen most recently), and how many vendors are known for it
function P.VendorInfo(item)
	local db = DB()
	local list = db and db[item]
	if not list then
		return nil, 0
	end
	local myZone, myContinent = Place(C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
	local best, bestRank, count = nil, nil, 0
	for _, v in pairs(list) do
		count = count + 1
		local zone, continent = Place(v.m)
		local rank = (zone and zone == myZone) and 0 or (continent and continent == myContinent) and 1 or 2
		if not best or rank < bestRank
			or (rank == bestRank and ((v.p or 0) < (best.p or 0)
				or ((v.p or 0) == (best.p or 0) and (v.t or 0) > (best.t or 0)))) then
			best, bestRank = v, rank
		end
	end
	return best, count
end

-- Zone name in my game's language (from the map), or the one saved by whoever recorded the vendor
local function ZoneName(v)
	local info = v.m and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(v.m)
	if info and type(info.name) == "string" and info.name ~= "" then
		return info.name
	end
	return v.z ~= "" and v.z or "?"
end

-- "Vendor (Zone) · price each": only the closest one
function P.VendorText(item)
	local v = P.VendorInfo(item)
	if not v then
		return nil
	end
	return format(L["%s (%s) · %s each"], v.n or "?", ZoneName(v), G.Money(v.p, true))
end

-- Pone una marca en el mapa en la posicion del vendedor
function P.GuideToVendor(item)
	local v = P.VendorInfo(item)
	if not (v and v.m and v.x and v.y) then
		return G.Print(L["No position saved for that vendor yet. It gets saved the first time someone in the guild talks to them."])
	end
	if not (C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(v.m)) then
		return G.Print(L["A waypoint can't be set on that map."])
	end
	C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(v.m, v.x / 10000, v.y / 10000))
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
		C_SuperTrack.SetSuperTrackedUserWaypoint(true)
	end
	G.Print(format(L["Waypoint set: %s (%s)."], v.n or "?", ZoneName(v)))
end

-- (Nothing is added to the game's item tooltips: the vendors are shown in the recipe details and
-- in the auction house list of the addon)

G.On("MERCHANT_SHOW", function()
	C_Timer.After(0.3, ScanMerchant)
end)
