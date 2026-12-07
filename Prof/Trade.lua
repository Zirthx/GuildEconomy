-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Comercio con el cliente o el artesano de un pedido: un panel junto a la ventana de comercio pone
-- los materiales (cliente) o lo fabricado (artesano). Cuando el artesano completa el comercio con
-- lo fabricado, el pedido se marca como hecho.

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W

local format = string.format
local SLOTS = MAX_TRADABLE_ITEMS or 6 -- la septima ranura ("no se comerciara") no se usa

local panel, partner
local given = {} -- pedidos entregados en este comercio

-- Destination for the item mover (Market.lua): my side of the trade window
local tradeDest = {}
function tradeDest.IsOpen()
	return TradeFrame ~= nil and TradeFrame:IsShown()
end
function tradeDest.FreeSlot()
	local slot = 1
	while slot <= SLOTS and GetTradePlayerItemInfo(slot) do
		slot = slot + 1
	end
	return slot <= SLOTS and slot or nil
end
function tradeDest.Drop(slot)
	ClickTradeButton(slot)
end

-- Who is on the other side of the trade: their full name from the guild roster, or else the name
-- the game shows
local function TradingWith()
	local guid = UnitGUID("npc")
	local key = G.ok(guid) and guid and G.byGuid[guid]
	if key then
		return key
	end
	local shown = UnitName("npc")
	if G.ok(shown) and shown then
		return shown
	end
	return nil
end

local function Give(h)
	local slots = 0
	for _, e in ipairs(h.items) do
		local stack = select(8, C_Item.GetItemInfo(e[1])) or 1
		slots = slots + math.ceil(e[2] / math.max(1, stack))
	end
	if slots > SLOTS then
		G.Print(L["Six items per trade at most: the rest goes in another trade."])
	end
	P.PlaceItems(h.items, tradeDest, function(okay, msg)
		if okay then
			if h.kind == "deliver" then
				given[h.order.id] = h.order
			end
			G.Print(format(L["Trade ready with %s: check it and press Trade."], P.Colored(h.to)))
		else
			G.Print(G.RED .. msg .. "|r")
		end
	end)
end

local function InitRow(b, h)
	local btn = W.ActionRow(b, L["Put in trade"])
	b.slot:Set(P.RecipeIcon(h.order.rid))
	b.title:SetText(P.OrderLabel(h.order))
	b.line:SetText(P.HandoffLine(h))
	btn:SetScript("OnClick", function() Give(h) end)
	b:SetScript("OnClick", nil)
	b:SetScript("OnEnter", function(self)
		P.HandoffTooltip(self, h, h.kind == "deliver"
			and L["Put in trade: moves the crafted items into the trade window. Once the trade goes through, the order is done."]
			or L["Put in trade: moves the order's materials into the trade window. Accepting is up to you."])
	end)
end

local function Refresh()
	if not (panel and TradeFrame and TradeFrame:IsShown() and partner) then
		return
	end
	local list = P.Handoffs(partner)
	if #list == 0 then
		panel:Hide()
		return
	end
	W.SetWindowTitle(panel, format(L["Orders with %s"], P.Colored(partner)))
	panel:SetInfo(L["Put each order in the trade with one click."])
	panel:Fill(list)
	panel:Show()
end

G.On("TRADE_SHOW", function()
	given = {}
	partner = TradingWith()
	if not (P.started and partner and TradeFrame) then
		return
	end
	if not panel then
		panel = W.SidePanel(TradeFrame, L["Orders"], 310)
		panel.initRow = InitRow
	end
	Refresh()
end)

G.On("TRADE_CLOSED", function()
	if panel then
		panel:Hide()
	end
	partner = nil
end)

-- "Comercio completado"
G.On("UI_INFO_MESSAGE", function(_, msg)
	if msg ~= ERR_TRADE_COMPLETE then
		return
	end
	for _, o in pairs(given) do
		if P.OrderActive(o) then
			P.SetOrderStatus(o, "d")
			G.Print(format(L["Delivered to %s: the order is now done."], P.Colored(o.customer)))
		end
	end
	given = {}
end)

G.Listen("OrdersChanged", Refresh)
-- names of items the game didn't have yet: painted again once they arrive
local refreshSoon = G.Debounce(0.3, Refresh)
G.On("GET_ITEM_INFO_RECEIVED", function()
	if panel and panel:IsShown() then
		refreshSoon()
	end
end)
