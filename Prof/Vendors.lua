-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Vendedores de materiales. Al abrir la ventana de un vendedor se apuntan los materiales que vende
-- (precio, vendedor, zona y posicion en el mapa) y se comparten con la hermandad:
--   V~objeto=precio=mapa=x=y=vendedor=zona;...   (x, y de 0 a 10000)

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W
local H = P.handlers

local format, floor, tonumber = string.format, math.floor, tonumber

local function DB()
	local db = P.DB()
	return db and db.vendors
end

-- Material de artesania (clase "Mercancias") o componente de alguna receta conocida
local reagentSet
local function IsReagent(item)
	local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(item)
	if classID == 7 then
		return true
	end
	if not reagentSet then
		reagentSet = {}
		local db = P.DB()
		for rid in pairs(db and db.out or {}) do
			for _, r in ipairs(P.Reagents(rid)) do
				reagentSet[r.item] = true
			end
		end
	end
	return reagentSet[item] == true
end

local function Here()
	local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
	local pos = map and C_Map.GetPlayerMapPosition(map, "player")
	if not pos then
		return nil
	end
	local x, y = pos:GetXY()
	if not (x and y) or (x == 0 and y == 0) then
		return nil
	end
	return map, floor(x * 10000 + 0.5), floor(y * 10000 + 0.5)
end

local function ItemPrice(i)
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local info = C_MerchantFrame.GetItemInfo(i)
		if info then
			return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
		end
	elseif GetMerchantItemInfo then
		local _, _, price, qty, avail, _, _, ext = GetMerchantItemInfo(i)
		return price, qty, avail, ext
	end
end

local function ScanMerchant()
	local db = DB()
	if not (db and GetMerchantNumItems and GetMerchantItemID) then
		return
	end
	local npc = UnitName("npc") or "?"
	local zone = (GetZoneText and GetZoneText()) or ""
	local map, x, y = Here()
	local changed = {}
	for i = 1, GetMerchantNumItems() do
		local item = GetMerchantItemID(i)
		local price, stack, avail, ext = ItemPrice(i)
		-- solo con oro, sin limite de existencias
		if item and price and price > 0 and not ext and (avail or -1) == -1 and IsReagent(item) then
			local unit = math.max(1, floor(price / math.max(1, stack or 1) + 0.5))
			local cur = db[item]
			if not cur or cur.p ~= unit or cur.n ~= npc or cur.m ~= map then
				db[item] = { p = unit, n = npc, z = zone, m = map, x = x, y = y, mine = true }
				changed[#changed + 1] = item
			end
		end
	end
	if #changed > 0 and P.started then
		local parts = {}
		for _, item in ipairs(changed) do
			local v = db[item]
			parts[#parts + 1] = table.concat({ item, v.p, v.m or 0, v.x or 0, v.y or 0, G.Clean(v.n), G.Clean(v.z) }, "=")
		end
		-- un mensaje por grupo de entradas que quepa
		local msg, len = {}, 2
		for _, p in ipairs(parts) do
			if len + #p + 1 > 240 and #msg > 0 then
				P.Send("BULK", "V", table.concat(msg, ";"))
				msg, len = {}, 2
			end
			msg[#msg + 1] = p
			len = len + #p + 1
		end
		if #msg > 0 then
			P.Send("BULK", "V", table.concat(msg, ";"))
		end
	end
end

H.V = function(_, text)
	local db = DB()
	if not db then
		return
	end
	local n = 0
	for entry in (text or ""):gmatch("[^;]+") do
		n = n + 1
		if n > 20 then
			break
		end
		local item, price, map, x, y, npc, zone = strsplit("=", entry)
		item, price, map, x, y = tonumber(item), tonumber(price), tonumber(map), tonumber(x), tonumber(y)
		-- only sane values; names and zones without colour/texture codes
		local valid = item and item > 0 and price and price > 0 and price < 1e8
			and (not x or (x >= 0 and x <= 10000)) and (not y or (y >= 0 and y <= 10000))
		if valid and not (db[item] and db[item].mine) then
			db[item] = {
				p = price,
				n = G.Safe(npc, 40),
				z = G.Safe(zone, 40),
				m = (map and map > 0) and map or nil,
				x = x, y = y,
			}
		end
	end
end

function P.VendorInfo(item)
	local db = DB()
	return db and db[item]
end

-- Zone name in my game's language (from the map), or the one saved by whoever recorded the vendor
local function ZoneName(v)
	local info = v.m and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(v.m)
	if info and type(info.name) == "string" and info.name ~= "" then
		return info.name
	end
	return v.z or "?"
end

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
		return G.Print(L["That vendor's location is unknown: it is recorded when a guild member opens their window."])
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

----------------------------------------------------------------------------------------------------
-- Descripciones emergentes: quien lo fabrica y quien lo vende
----------------------------------------------------------------------------------------------------

local function AddLines(tooltip, item)
	if G.skipTooltip or not P.started then
		return
	end
	if G.opts.tooltipCrafters then
		local list = P.CraftersOfItem(item)
		if #list > 0 then
			local max, names = G.opts.tooltipMax or 6, {}
			for i = 1, math.min(#list, max) do
				local key = list[i]
				names[#names + 1] = (P.OnlineChar(key) and (G.ONLINE .. " ") or "") .. P.Colored(key)
			end
			local text = table.concat(names, ", ")
			if #list > max then
				text = text .. format(" %s(+%d)|r", G.GREY, #list - max)
			end
			tooltip:AddLine(G.ACCENT .. L["Crafted by:|r "] .. text, 1, 1, 1, true)
		end
	end
	if G.opts.tooltipVendor then
		local text = P.VendorText(item)
		if text then
			tooltip:AddLine(G.ACCENT .. L["Sold by:|r "] .. text, 1, 1, 1, true)
		end
	end
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
		if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then
			return
		end
		local id = data and data.id
		if G.ok(id) and type(id) == "number" and id > 0 then
			AddLines(tooltip, id)
		end
	end)
end

G.On("MERCHANT_SHOW", function()
	C_Timer.After(0.3, ScanMerchant)
end)
G.Listen("ProfDataChanged", function()
	reagentSet = nil
end)
