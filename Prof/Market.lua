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

local format = string.format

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
		if P.OrderActive(o) and not o.ignored and P.OrderLive(o) then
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
		if P.OrderActive(o) and not o.ignored and P.OrderLive(o) then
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
-- Item mover: takes items from the bags (splitting stacks when needed) and drops them into the
-- slots of an open mail or trade window. The game needs a moment after each pick-up, so every
-- move is a small timed step.
--   dest = { IsOpen = function() -> bool, FreeSlot = function() -> slot or nil, Drop = function(slot) }
----------------------------------------------------------------------------------------------------

local PICKUP_DELAY, NEXT_DELAY, RETRY_DELAY, MAX_RETRIES = 0.15, 0.35, 0.3, 10
local moving = false

local function LastBag()
	return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

-- Empty slot of an ordinary bag (not a profession bag): bag, slot
local function EmptyBagSlot()
	for bag = 0, LastBag() do
		local _, family = C_Container.GetContainerNumFreeSlots(bag)
		if family == 0 then
			for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
				if not C_Container.GetContainerItemInfo(bag, slot) then
					return bag, slot
				end
			end
		end
	end
	return nil
end

-- First stack of the item in the bags that isn't locked: bag, slot, size
local function LocateStack(item)
	local lastBag = LastBag()
	for bag = 0, lastBag do
		local slots = C_Container.GetContainerNumSlots(bag) or 0
		for slot = 1, slots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and not info.isLocked and info.itemID == item then
				return bag, slot, info.stackCount or 1
			end
		end
	end
	return nil
end

-- Problem with the list before starting, or nil
local function CheckBags(items)
	for _, e in ipairs(items) do
		local have = P.BagCount(e[1])
		if have < e[2] then
			return format(L["You are missing %s in your bags (%d / %d)."], P.ItemName(e[1]), have, e[2])
		end
	end
	return nil
end

function P.PlaceItems(items, dest, done)
	if moving then
		return done(false, L["Items are already being placed, wait a moment."])
	end
	if InCombatLockdown() then
		return done(false, L["Not possible in combat."])
	end
	local problem = CheckBags(items)
	if problem then
		return done(false, problem)
	end
	local jobs = {}
	for _, e in ipairs(items) do
		jobs[#jobs + 1] = { item = e[1], left = e[2], retries = 0 }
	end
	moving = true
	ClearCursor()

	local function Stop(success, why)
		moving = false
		ClearCursor()
		done(success, why)
	end

	local Advance
	local function Release(slot, job, amount)
		if not CursorHasItem() then
			return Stop(false, L["The item did not move in time. Press the button once more."])
		end
		dest.Drop(slot)
		job.left = job.left - amount
		if job.left <= 0 then
			table.remove(jobs, 1)
		end
		C_Timer.After(NEXT_DELAY, Advance)
	end

	Advance = function()
		if not dest.IsOpen() then
			return Stop(false, L["The window was closed."])
		end
		local job = jobs[1]
		if job == nil then
			return Stop(true)
		end
		local slot = dest.FreeSlot()
		if slot == nil then
			return Stop(false, L["No free slots left: send this and press the button again for the rest."])
		end
		local bag, bagSlot, size
		if job.split then
			-- the part split off a bigger stack, left in its own bag slot: wait until it is there
			local info = C_Container.GetContainerItemInfo(job.split[1], job.split[2])
			if info and not info.isLocked and info.itemID == job.item then
				bag, bagSlot, size = job.split[1], job.split[2], info.stackCount or 1
				job.split = nil
			end
		else
			bag, bagSlot, size = LocateStack(job.item)
		end
		if bag == nil then
			-- stacks stay locked for a moment after the previous move
			job.retries = job.retries + 1
			if job.retries > MAX_RETRIES then
				return Stop(false, L["Can't find "] .. P.ItemName(job.item) .. L[" in your bags."])
			end
			return C_Timer.After(RETRY_DELAY, Advance)
		end
		job.retries = 0
		local amount = math.min(size, job.left)
		if amount == size then
			C_Container.PickupContainerItem(bag, bagSlot)
			return C_Timer.After(PICKUP_DELAY, function() Release(slot, job, amount) end)
		end
		-- A split part can't go straight into a mail or a trade: the game would attach the whole
		-- stack it came from. It is put down in an empty bag slot first, then moved as a stack.
		local freeBag, freeSlot = EmptyBagSlot()
		if freeBag == nil then
			return Stop(false, L["Leave one bag slot free so the stack can be split, then press the button again."])
		end
		C_Container.SplitContainerItem(bag, bagSlot, amount)
		C_Timer.After(PICKUP_DELAY, function()
			if not CursorHasItem() then
				return Stop(false, L["The item did not move in time. Press the button once more."])
			end
			C_Container.PickupContainerItem(freeBag, freeSlot)
			job.split = { freeBag, freeSlot }
			C_Timer.After(NEXT_DELAY, Advance)
		end)
	end

	Advance()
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
	-- the name may not be known yet: ask for it and search as soon as it arrives
	local name = C_Item.GetItemNameByID(item)
	if not name then
		if Item and Item.CreateFromItemID then
			pcall(function() Item:CreateFromItemID(item):ContinueOnItemLoad(function() SearchAH(item) end) end)
		else
			C_Item.RequestLoadItemDataByID(item)
		end
		return
	end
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
	-- only shown when there is something to buy for an active order
	if #rows == 0 then
		ahPanel:Hide()
		return
	end
	table.sort(rows, function(a, b) return P.ItemName(a.item) < P.ItemName(b.item) end)
	ahPanel:SetInfo(format(#rows == 1 and L["%d material is missing for your orders."]
		or L["%d materials are missing for your orders."], #rows))
	ahPanel:Fill(rows)
	ahPanel:Show()
end

local function InitAHRow(b, e)
	local btn = W.ActionRow(b, L["Search"])
	b.slot:Set(C_Item.GetItemIconByID(e.item) or 134400, e.item)
	-- "Loading..." until the game has the name (never the item number)
	local name = C_Item.GetItemNameByID(e.item)
	if not name then
		C_Item.RequestLoadItemDataByID(e.item)
	end
	b.title:SetText(name and (P.QualityHex(e.item) .. name .. "|r") or (G.GREY .. L["Loading..."] .. "|r"))
	local vendor = P.VendorInfo(e.item)
	b.line:SetText(G.RED .. format(L["%d missing"], e.missing) .. "|r" .. G.GREY .. "  ·  "
		.. format(L["you have %d / %d"], e.have, e.need) .. "|r"
		.. (vendor and (G.GREY .. "  ·  |r" .. G.ORANGE .. L["vendor"] .. "|r") or ""))
	btn:SetScript("OnClick", function() SearchAH(e.item) end)
	b:SetScript("OnClick", nil)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(e.item)
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine(L["You have (bags + bank)"], e.have .. " / " .. e.need, 1, 0.82, 0, 1, 1, 1)
		GameTooltip:AddLine(L["For your orders:"], 1, 0.82, 0)
		for _, o in ipairs(e.orders) do
			GameTooltip:AddLine("  " .. P.OrderLabel(o))
		end
		if vendor then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(L["An NPC sells this, often for far less than the auction house."], 1, 0.6, 0.2, true)
			local where = P.VendorText(e.item)
			if where then
				GameTooltip:AddLine(where, 0.8, 0.8, 0.8, true)
			end
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L["Search: looks it up in the auction house."], 0.3, 0.86, 0.82, true)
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
			ahPanel = W.SidePanel(AuctionHouseFrame, L["Materials for your orders"], 310)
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

-- Destination for the item mover: the attachments of the mail being written
local mailDest = {}
function mailDest.IsOpen()
	return SendMailFrame ~= nil and SendMailFrame:IsShown()
end
function mailDest.FreeSlot()
	local slots = ATTACHMENTS_MAX_SEND or 12
	local slot = 1
	while slot <= slots and GetSendMailItem(slot) do
		slot = slot + 1
	end
	return slot <= slots and slot or nil
end
function mailDest.Drop(slot)
	ClickSendMailItemButton(slot)
end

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
	P.PlaceItems(h.items, mailDest, function(okay, msg)
		if okay then
			pendingDelivery = h.kind == "deliver" and h.order or nil
			G.Print(format(L["The mail to %s is ready. Review it, then send it."], P.Colored(h.to)))
		else
			G.Print(G.RED .. msg .. "|r")
		end
	end)
end

local function RefreshMail()
	if not (mailPanel and MailFrame and MailFrame:IsShown()) then
		return
	end
	-- only shown when there is something to send for an active order
	local list = P.Handoffs()
	if #list == 0 then
		mailPanel:Hide()
		return
	end
	mailPanel:SetInfo(L["Attach what each order needs with one click."])
	mailPanel:Fill(list)
	mailPanel:Show()
end

-- Shared by the mail and trade panels: what a handoff is, who it goes to, and whether my bags
-- hold all of it
function P.HandoffLine(h)
	local missing = false
	for _, e in ipairs(h.items) do
		if P.BagCount(e[1]) < e[2] then
			missing = true
		end
	end
	local what = h.kind == "deliver" and L["Crafted items for %s"] or L["Materials for %s"]
	return G.GREY .. format(what, "|r" .. P.Colored(h.to) .. G.GREY) .. "|r"
		.. (missing and (G.GREY .. "  ·  |r" .. G.RED .. L["not all in your bags"] .. "|r") or "")
end

function P.HandoffTooltip(owner, h, how)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(P.OrderLabel(h.order))
	GameTooltip:AddLine(how, 1, 1, 1, true)
	GameTooltip:AddLine(" ")
	for _, e in ipairs(h.items) do
		local have = P.BagCount(e[1])
		GameTooltip:AddDoubleLine(W.IconText(C_Item.GetItemIconByID(e[1]), P.ItemName(e[1])),
			(have >= e[2] and G.GREEN or G.RED) .. have .. "|r / " .. e[2], 1, 1, 1, 1, 1, 1)
	end
	GameTooltip:Show()
end

local function InitMailRow(b, h)
	local btn = W.ActionRow(b, L["Prepare mail"])
	b.slot:Set(P.RecipeIcon(h.order.rid))
	b.title:SetText(P.OrderLabel(h.order))
	b.line:SetText(P.HandoffLine(h))
	btn:SetScript("OnClick", function() PrepareMail(h) end)
	b:SetScript("OnClick", nil)
	b:SetScript("OnEnter", function(self)
		P.HandoffTooltip(self, h, h.kind == "deliver"
			and L["Prepare mail: attaches the crafted items to a mail for the customer. Once you send it, the order is done."]
			or L["Prepare mail: attaches the materials from your bags to a mail for the crafter. Sending it is up to you."])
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
			mailPanel = W.SidePanel(MailFrame, L["Orders to send"], 310)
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
		G.Print(format(L["Delivered to %s: the order is now done."], P.Colored(o.customer)))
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
-- item names the game didn't have yet arrive a moment later: the open panels are painted again
G.On("GET_ITEM_INFO_RECEIVED", function()
	if (ahPanel and ahPanel:IsShown()) or (mailPanel and mailPanel:IsShown()) then
		refreshPanels()
	end
end)
