-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Ayudas para los pedidos en la casa de subastas y en el buzon:
--   - Subasta: materiales que te faltan para tus pedidos, con boton para buscarlos.
--   - Buzon: preparar el correo con los materiales (cliente) o con lo fabricado (artesano).
-- Tambien el colocador de objetos que usan el correo y el comercio.

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W

local format, floor = string.format, math.floor

----------------------------------------------------------------------------------------------------
-- Necesidades de mis pedidos
----------------------------------------------------------------------------------------------------

local function Crafts(o)
	return math.max(1, math.ceil((o.qty or 1) / P.RecipeYield(o.rid)))
end

-- Materiales que tengo que conseguir: { [objeto] = { need, orders = { pedido, ... } } }
function P.MaterialNeeds()
	local out = {}
	for _, o in pairs(P.Orders()) do
		local mine = false
		if P.OrderActive(o) and not o.ignored then
			if P.IsCustomer(o) and o.mats then
				mine = true -- yo pongo los materiales
			elseif o.status == "a" and not o.mats and o.crafter ~= "" and P.IsMine(o.crafter) then
				mine = true -- los pongo yo como artesano
			end
		end
		if mine then
			for _, r in ipairs(P.Reagents(o.rid)) do
				local e = out[r.item]
				if not e then
					e = { need = 0, orders = {} }
					out[r.item] = e
				end
				e.need = e.need + r.qty * Crafts(o)
				e.orders[#e.orders + 1] = o
			end
		end
	end
	return out
end

-- Que puedo enviar o entregar: { { order, kind = "mats" | "deliver", to, items = { {item, count} } } }
function P.Handoffs(partner)
	local out = {}
	for _, o in pairs(P.Orders()) do
		if P.OrderActive(o) and not o.ignored then
			if P.IsCustomer(o) and o.mats and o.crafter ~= "" and not P.IsMine(o.crafter)
				and (not partner or P.SamePlayer(partner, o.crafter)) then
				local items = {}
				for _, r in ipairs(P.Reagents(o.rid)) do
					items[#items + 1] = { r.item, r.qty * Crafts(o) }
				end
				out[#out + 1] = { order = o, kind = "mats", to = o.crafter, items = items }
			elseif o.status == "a" and o.crafter ~= "" and P.IsMine(o.crafter) and not P.IsMine(o.customer)
				and (not partner or P.SamePlayer(partner, o.customer)) then
				local item = P.RecipeOutput(o.rid)
				if item > 0 then
					out[#out + 1] = { order = o, kind = "deliver", to = o.customer, items = { { item, o.qty or 1 } } }
				end
			end
		end
	end
	return out
end

function P.BagCount(item)
	return C_Item.GetItemCount(item, false) or 0
end

----------------------------------------------------------------------------------------------------
-- Colocador de objetos: los coge de las bolsas (dividiendo montones) y los pone en las ranuras de
-- un correo o un comercio, uno cada poco, porque el juego necesita un momento entre acciones.
--   target = { free = function() -> ranura libre o nil, put = function(ranura), alive = function() }
----------------------------------------------------------------------------------------------------

local busy = false

local function BagRange()
	return 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4)
end

local function FindStack(item)
	local first, last = BagRange()
	for bag = first, last do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID == item and not info.isLocked then
				return bag, slot, info.stackCount or 1
			end
		end
	end
	return nil
end

function P.PlaceItems(items, target, done)
	if busy then
		return done(false, L["Items are already being placed, wait a moment."])
	end
	if InCombatLockdown() then
		return done(false, L["Not possible in combat."])
	end
	local queue = {}
	for _, e in ipairs(items) do
		if P.BagCount(e[1]) < e[2] then
			return done(false, format(L["You are missing %s in your bags (%d / %d)."], P.ItemName(e[1]), P.BagCount(e[1]), e[2]))
		end
		queue[#queue + 1] = { item = e[1], left = e[2] }
	end
	busy = true
	ClearCursor()
	local function Finish(okay, msg)
		busy = false
		ClearCursor()
		done(okay, msg)
	end
	local Step
	Step = function()
		if not target.alive() then
			return Finish(false, L["The window was closed."])
		end
		local e = queue[1]
		if not e then
			return Finish(true)
		end
		local slotIdx = target.free()
		if not slotIdx then
			return Finish(false, L["No free slots left: send this and press the button again for the rest."])
		end
		local bag, slot, count = FindStack(e.item)
		if not bag then
			-- los montones pueden estar bloqueados un instante tras la accion anterior
			e.waits = (e.waits or 0) + 1
			if e.waits > 10 then
				return Finish(false, L["Can't find "] .. P.ItemName(e.item) .. L[" in your bags."])
			end
			return C_Timer.After(0.3, Step)
		end
		e.waits = 0
		local take = math.min(count, e.left)
		if take < count then
			C_Container.SplitContainerItem(bag, slot, take)
		else
			C_Container.PickupContainerItem(bag, slot)
		end
		C_Timer.After(0.15, function()
			if not CursorHasItem() then
				return Finish(false, L["The game did not pick up the item in time: press the button again."])
			end
			target.put(slotIdx)
			e.left = e.left - take
			if e.left <= 0 then
				table.remove(queue, 1)
			end
			C_Timer.After(0.35, Step)
		end)
	end
	Step()
end

----------------------------------------------------------------------------------------------------
-- Casa de subastas
----------------------------------------------------------------------------------------------------

local ahPanel

local function SearchAH(item)
	local AH = AuctionHouseFrame
	if not (AH and AH:IsShown()) then
		return
	end
	local name = P.ItemName(item)
	if AH.SearchBar and AH.SearchBar.SetSearchText then
		AH.SearchBar:SetSearchText(name)
		if AH.SearchBar.StartSearch then
			AH.SearchBar:StartSearch()
		end
	end
end

local function RefreshAH()
	if not (ahPanel and AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
		return
	end
	local rows = {}
	for item, e in pairs(P.MaterialNeeds()) do
		local have = C_Item.GetItemCount(item, true) or 0
		if have < e.need then
			rows[#rows + 1] = { item = item, missing = e.need - have, need = e.need, have = have, orders = e.orders }
		end
	end
	table.sort(rows, function(a, b) return P.ItemName(a.item) < P.ItemName(b.item) end)
	ahPanel.list:Fill(rows, L["You are not missing any materials for your orders.\n\nCustomer: check 'I provide the materials' when ordering.\nCrafter: accept orders without the customer's materials."])
	ahPanel:Show()
end

local function InitAHRow(b, e)
	W.Row(b, 26)
	W.HideRowButtons(b)
	b.icon:SetTexture(C_Item.GetItemIconByID(e.item) or 134400)
	b.text:SetText(P.QualityHex(e.item) .. P.ItemName(e.item) .. "|r")
	local vendor = P.VendorInfo(e.item)
	b.sub:SetText(format(L["%sMissing %d|r%s"], G.RED, e.missing, vendor and (G.GREY .. L["\nvendor|r"]) or ""))
	local btn = W.RowButton(b, "buy", L["Search"], 60)
	btn:SetPoint("RIGHT", b.sub, "LEFT", -6, 0)
	btn:SetScript("OnClick", function() SearchAH(e.item) end)
	b.text:SetPoint("RIGHT", btn, "LEFT", -4, 0)
	b:SetScript("OnClick", nil)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		G.skipTooltip = false
		GameTooltip:SetItemByID(e.item)
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine(L["You have (bags + bank)"], e.have .. " / " .. e.need, 1, 0.82, 0, 1, 1, 1)
		GameTooltip:AddLine(L["For your orders:"], 1, 0.82, 0)
		for _, o in ipairs(e.orders) do
			GameTooltip:AddLine("  " .. P.OrderLabel(o))
		end
		if vendor then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(L["Sold by vendors: usually much cheaper than at the auction house."], 1, 0.6, 0.2, true)
		end
		GameTooltip:Show()
	end)
end

G.On("AUCTION_HOUSE_SHOW", function()
	if not P.started then
		return
	end
	C_Timer.After(0.2, function()
		if not AuctionHouseFrame then
			return
		end
		if not ahPanel then
			ahPanel = W.SidePanel(AuctionHouseFrame, L["For your orders"], 290)
			ahPanel.initRow = InitAHRow
		end
		RefreshAH()
	end)
end)
G.On("AUCTION_HOUSE_CLOSED", function()
	if ahPanel then
		ahPanel:Hide()
	end
end)

----------------------------------------------------------------------------------------------------
-- Buzon
----------------------------------------------------------------------------------------------------

local mailPanel
local pendingDelivery -- pedido que se marca como hecho al enviar el correo

local mailTarget = {
	alive = function() return SendMailFrame and SendMailFrame:IsShown() end,
	free = function()
		for i = 1, ATTACHMENTS_MAX_SEND or 12 do
			if not GetSendMailItem(i) then
				return i
			end
		end
	end,
	put = function(i) ClickSendMailItemButton(i) end,
}

local function PrepareMail(h)
	if not (MailFrame and MailFrame:IsShown()) then
		return
	end
	if not (SendMailFrame and SendMailFrame:IsShown()) and MailFrameTab_OnClick then
		pcall(MailFrameTab_OnClick, nil, 2)
	end
	if SendMailFrame_Reset then
		pcall(SendMailFrame_Reset)
	end
	SendMailNameEditBox:SetText(h.to)
	SendMailSubjectEditBox:SetText(format(h.kind == "deliver" and L["Order: %s"] or L["Materials: %s"],
		P.RecipeName(h.order.rid) .. ((h.order.qty or 1) > 1 and (" x" .. h.order.qty) or "")))
	P.PlaceItems(h.items, mailTarget, function(okay, msg)
		if okay then
			pendingDelivery = h.kind == "deliver" and h.order or nil
			G.Print(format(L["Mail ready for %s: check it and press Send."], P.Colored(h.to)))
		else
			G.Print(G.RED .. msg .. "|r")
		end
	end)
end

local function RefreshMail()
	if not (mailPanel and MailFrame and MailFrame:IsShown()) then
		return
	end
	mailPanel.list:Fill(P.Handoffs(), L["Nothing to send.\n\nThe materials of your orders (if you provide them) and what you crafted for others appear here."])
	mailPanel:Show()
end

local function InitMailRow(b, h)
	W.Row(b, 26)
	W.HideRowButtons(b)
	b.icon:SetTexture(P.RecipeIcon(h.order.rid))
	local verb = h.kind == "deliver" and L["Deliver to "] or L["Materials to "]
	b.text:SetText(P.OrderLabel(h.order) .. "\n" .. G.GREY .. verb .. "|r" .. P.Colored(h.to))
	local missing = false
	for _, e in ipairs(h.items) do
		if P.BagCount(e[1]) < e[2] then
			missing = true
		end
	end
	b.sub:SetText(missing and (G.RED .. L["incomplete|r"]) or "")
	local btn = W.RowButton(b, "prep", L["Prepare"], 70)
	btn:SetPoint("BOTTOMRIGHT", -4, 3)
	btn:SetScript("OnClick", function() PrepareMail(h) end)
	b:SetScript("OnClick", nil)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(P.OrderLabel(h.order))
		GameTooltip:AddLine(h.kind == "deliver"
			and L["Prepare: fills in the mail to the customer with the crafted items. When sent, the order is marked as done."]
			or L["Prepare: fills in the mail to the crafter with the materials from your bags. You send it."], 1, 1, 1, true)
		GameTooltip:AddLine(" ")
		for _, e in ipairs(h.items) do
			local have = P.BagCount(e[1])
			GameTooltip:AddDoubleLine(W.IconText(C_Item.GetItemIconByID(e[1]), P.ItemName(e[1])),
				(have >= e[2] and G.GREEN or G.RED) .. have .. "|r / " .. e[2], 1, 1, 1, 1, 1, 1)
		end
		GameTooltip:Show()
	end)
end

G.On("MAIL_SHOW", function()
	if not P.started then
		return
	end
	C_Timer.After(0.2, function()
		if not MailFrame then
			return
		end
		if not mailPanel then
			mailPanel = W.SidePanel(MailFrame, L["Orders"], 290)
			mailPanel.initRow = InitMailRow
		end
		RefreshMail()
	end)
end)
G.On("MAIL_CLOSED", function()
	pendingDelivery = nil
	if mailPanel then
		mailPanel:Hide()
	end
end)
G.On("MAIL_SEND_SUCCESS", function()
	if pendingDelivery then
		local o = pendingDelivery
		pendingDelivery = nil
		P.SetOrderStatus(o, "d")
		G.Print(format(L["Order delivered to %s and marked as done."], P.Colored(o.customer)))
	end
	C_Timer.After(0.5, RefreshMail)
end)
G.On("MAIL_FAILED", function()
	pendingDelivery = nil
end)

local refreshPanels = G.Debounce(0.5, function()
	RefreshAH()
	RefreshMail()
end)
-- bags change all the time (loot...): only matters with the auction house or the mailbox open
G.On("BAG_UPDATE_DELAYED", function()
	if (ahPanel and AuctionHouseFrame and AuctionHouseFrame:IsShown()) or (mailPanel and MailFrame and MailFrame:IsShown()) then
		refreshPanels()
	end
end)
G.Listen("OrdersChanged", refreshPanels)
