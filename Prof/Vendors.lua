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

local TRADE_GOODS = Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods or 7

-- Every reagent of the recipes known in the guild (built when first needed)
local reagentSet
local function KnownReagents()
	if reagentSet then
		return reagentSet
	end
	reagentSet = {}
	local db = P.DB()
	for rid in pairs(db and db.out or {}) do
		for _, r in ipairs(P.Reagents(rid)) do
			reagentSet[r.item] = true
		end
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
	local here = { n = UnitName("npc") or "?", z = (GetZoneText and GetZoneText()) or "" }
	here.m, here.x, here.y = StandingAt()
	local news = {}
	for i = 1, GetMerchantNumItems() do
		local offer = Offer(i)
		local price = offer and UnitPrice(offer)
		local saved = price and db[offer.item]
		if price and not (saved and saved.p == price and saved.n == here.n and saved.m == here.m) then
			db[offer.item] = { p = price, n = here.n, z = here.z, m = here.m, x = here.x, y = here.y, mine = true }
			news[#news + 1] = table.concat({ offer.item, price, here.m or 0, here.x or 0, here.y or 0,
				G.Clean(here.n), G.Clean(here.z) }, "=")
		end
	end
	if #news > 0 and P.started then
		SendEntries(news)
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
