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

local tradeTarget = {
	alive = function() return TradeFrame and TradeFrame:IsShown() end,
	free = function()
		for i = 1, SLOTS do
			if not GetTradePlayerItemInfo(i) then
				return i
			end
		end
	end,
	put = function(i) ClickTradeButton(i) end,
}

local function Partner()
	local guid = UnitGUID("npc")
	if G.ok(guid) and guid and G.byGuid[guid] then
		return G.byGuid[guid]
	end
	local name = UnitName("npc")
	return G.ok(name) and name or nil
end

local function Give(h)
	local slots = 0
	for _, e in ipairs(h.items) do
		local stack = select(8, C_Item.GetItemInfo(e[1])) or 1
		slots = slots + math.ceil(e[2] / math.max(1, stack))
	end
	if slots > SLOTS then
		G.Print(L["Trade only has 6 slots: do a second trade for the rest."])
	end
	P.PlaceItems(h.items, tradeTarget, function(okay, msg)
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
	W.Row(b, 26)
	W.HideRowButtons(b)
	b.icon:SetTexture(P.RecipeIcon(h.order.rid))
	b.text:SetText(P.OrderLabel(h.order) .. "\n" .. G.GREY
		.. (h.kind == "deliver" and L["Deliver the crafted items"] or L["Give the materials"]) .. "|r")
	b.sub:SetText("")
	local btn = W.RowButton(b, "give", L["Give"], 60)
	btn:SetPoint("BOTTOMRIGHT", -4, 3)
	btn:SetScript("OnClick", function() Give(h) end)
	b:SetScript("OnClick", nil)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(P.OrderLabel(h.order))
		GameTooltip:AddLine(h.kind == "deliver"
			and L["Give: puts the crafted items in the trade. When it completes, the order is marked as done."]
			or L["Give: puts the order's materials in the trade. You accept it."], 1, 1, 1, true)
		GameTooltip:AddLine(" ")
		for _, e in ipairs(h.items) do
			local have = P.BagCount(e[1])
			GameTooltip:AddDoubleLine(W.IconText(C_Item.GetItemIconByID(e[1]), P.ItemName(e[1])),
				(have >= e[2] and G.GREEN or G.RED) .. have .. "|r / " .. e[2], 1, 1, 1, 1, 1, 1)
		end
		GameTooltip:Show()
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
	panel.list:Fill(list)
	panel:Show()
end

G.On("TRADE_SHOW", function()
	given = {}
	partner = Partner()
	if not (P.started and partner and TradeFrame) then
		return
	end
	if not panel then
		panel = W.SidePanel(TradeFrame, L["Orders"], 280)
		panel:SetHeight(220)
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
			G.Print(format(L["Order delivered to %s and marked as done."], P.Colored(o.customer)))
		end
	end
	given = {}
end)

G.Listen("OrdersChanged", Refresh)
