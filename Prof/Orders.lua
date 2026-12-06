-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Pedidos de fabricacion entre miembros de la hermandad.
--
--   pedido = { id, rid, skill, qty, mats, customer, crafter, status, t, u, note, ignored }
--     crafter = "" -> cualquier artesano que sepa la receta
--     status: o = esperando, a = aceptado, x = rechazado, d = hecho, c = cancelado
--     t = creado, u = ultima modificacion (hora del servidor)
--
--   O~id~receta~skill~cantidad~mats~cliente~artesano~estado~t~u~nota
--   OQ  volved a enviar vuestros pedidos activos

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W
local H = P.handlers

local format, random, tonumber = string.format, math.random, tonumber

P.STATUS = {
	o = { L["Waiting"], "|cffffd100" },
	a = { L["Accepted"], "|cff40c0ff" },
	x = { L["Declined"], "|cffff6060" },
	d = { L["Done"], "|cff40ff40" },
	c = { L["Cancelled"], "|cff9d9d9d" },
}

local function Active(o)
	return o.status == "o" or o.status == "a"
end
P.OrderActive = Active

function P.Orders()
	local g = P.Guild()
	return g and g.orders or {}
end

function P.IsCustomer(o)
	return P.IsMine(o.customer)
end

function P.IsCrafter(o)
	if o.crafter ~= "" then
		return P.IsMine(o.crafter)
	end
	return P.ICanCraft(o.rid)
end

function P.OrderLabel(o)
	return P.RecipeColored(o.rid) .. ((o.qty or 1) > 1 and (" x" .. o.qty) or "")
end

----------------------------------------------------------------------------------------------------
-- Envio
----------------------------------------------------------------------------------------------------

local function Encode(o)
	local head = table.concat({ "O", o.id, o.rid, o.skill or 0, o.qty or 1, o.mats and 1 or 0,
		G.Clean(o.customer), G.Clean(o.crafter or ""), o.status, o.t or 0, o.u or 0 }, "~")
	local room = 250 - #head - 1
	local note = G.Clean(o.note or "")
	if #note > room then
		-- corte sin partir un caracter UTF-8 por la mitad
		note = note:sub(1, room)
		while #note > 0 and note:byte(#note) >= 0x80 and note:byte(#note) < 0xC0 do
			note = note:sub(1, -2)
		end
		if #note > 0 and note:byte(#note) >= 0xC0 then
			note = note:sub(1, -2)
		end
	end
	return head .. "~" .. note
end

local function Broadcast(o)
	G.Send("GuildEconomyP", Encode(o), "ALERT")
end

----------------------------------------------------------------------------------------------------
-- Avisos
----------------------------------------------------------------------------------------------------

local function Alert(text)
	if not G.opts.orderAlerts then
		return
	end
	G.Print(text)
	G.PlaySound(G.opts.orderSound)
	G.Notify("OrderAlert")
end

local function NotifyChange(o, old)
	local who = P.Colored
	if not old then
		if o.status == "o" and not P.IsCustomer(o) and P.IsCrafter(o) and not o.ignored then
			Alert(format(L["%s placed an order with you: %s"], who(o.customer), P.OrderLabel(o)))
		end
		return
	end
	if old.status == o.status then
		return
	end
	if P.IsCustomer(o) then
		local by = o.crafter ~= "" and who(o.crafter) or L["A crafter"]
		if o.status == "a" then
			Alert(format(L["%s accepted your order: %s"], by, P.OrderLabel(o)))
		elseif o.status == "d" then
			Alert(format(L["%s finished your order: %s"], by, P.OrderLabel(o)))
		elseif o.status == "x" then
			Alert(format(L["%s declined your order: %s"], by, P.OrderLabel(o)))
		end
	elseif P.IsCrafter(o) and o.status == "c" and old.status ~= "c" then
		Alert(format(L["%s cancelled their order: %s"], who(o.customer), P.OrderLabel(o)))
	end
end

----------------------------------------------------------------------------------------------------
-- Recepcion
----------------------------------------------------------------------------------------------------

local MAX_ACTIVE_PER_CUSTOMER = 20
local CUSTOMER_STATUS = { o = true, c = true }
local CRAFTER_STATUS = { a = true, x = true, d = true }

H.O = function(sender, id, rid, skill, qty, mats, customer, crafter, status, t, u, note)
	rid, skill, qty, t, u = tonumber(rid), tonumber(skill), tonumber(qty), tonumber(t), tonumber(u)
	if not (id and rid and qty and customer and status and P.STATUS[status] and u) then
		return
	end
	-- everything received is cleaned: no colour/texture/link codes, limited lengths
	customer = G.SafeName(customer)
	crafter = (crafter and crafter ~= "") and G.SafeName(crafter) or ""
	note = G.Safe(note, 120)
	id = G.Safe(id, 16)
	if not (customer and crafter) or not id:match("^[0-9a-z]+$") then
		return
	end
	local g = P.Guild()
	local cur = g.orders[id]
	-- a customer can't flood the list: at most MAX_ACTIVE_PER_CUSTOMER open orders each
	if not cur and P.STATUS[status] and (status == "o" or status == "a") then
		local open = 0
		for _, o in pairs(g.orders) do
			if o.customer == customer and (o.status == "o" or o.status == "a") then
				open = open + 1
			end
		end
		if open >= MAX_ACTIVE_PER_CUSTOMER then
			return
		end
	end
	local isCustomer = P.SamePlayer(sender, customer)
	local isCrafter = crafter ~= "" and P.SamePlayer(sender, crafter)

	-- quien puede decir que
	if isCustomer then
		if cur and not CUSTOMER_STATUS[status] and cur.status ~= status then
			return
		end
	elseif isCrafter then
		if cur and not (CRAFTER_STATUS[status] or cur.status == status) then
			return
		end
		if cur and cur.crafter ~= "" and not P.SamePlayer(cur.crafter, crafter) then
			-- dos artesanos aceptaron el mismo pedido abierto: gana quien acepto antes
			if cur.status == "a" and status == "a" and (cur.u < u or (cur.u == u and cur.crafter < crafter)) then
				return
			end
		end
	else
		return
	end
	if cur and cur.customer ~= customer then
		return
	end
	if cur and u < cur.u then
		return
	end
	if cur and u == cur.u and cur.status == status then
		return
	end

	local old = cur and { status = cur.status, crafter = cur.crafter }
	local o = cur or { id = id }
	o.rid, o.skill, o.qty, o.mats = rid, skill, math.max(1, math.min(qty, 1000)), mats == "1"
	o.customer, o.crafter, o.status, o.t, o.u = customer, crafter, status, t or u, u
	o.note = note ~= "" and note or nil
	g.orders[id] = o
	NotifyChange(o, old)
	G.Notify("OrdersChanged")
end

local lastResend = -1e9
function P.ResendOrders()
	local now = GetTime()
	if now - lastResend < 30 then
		return
	end
	lastResend = now
	local recent = G.Now() - 2 * 86400
	for _, o in pairs(P.Orders()) do
		if (P.IsMine(o.customer) or (o.crafter ~= "" and P.IsMine(o.crafter))) and (Active(o) or (o.u or 0) > recent) then
			Broadcast(o)
		end
	end
end

H.OQ = function()
	C_Timer.After(2 + random() * 6, P.ResendOrders)
end

----------------------------------------------------------------------------------------------------
-- Acciones
----------------------------------------------------------------------------------------------------

function P.PlaceOrder(rid, crafter, qty, note, mats)
	local g, me = P.Guild(), G.Me()
	if not (g and me) then
		return nil
	end
	local now = G.Now()
	local o = {
		id = G.B36(now) .. G.B36(random(1296, 46655)),
		rid = rid,
		skill = 0,
		qty = math.max(1, math.floor(qty or 1)),
		mats = mats and true or false,
		customer = me,
		crafter = crafter or "",
		status = "o",
		t = now,
		u = now,
		note = (note and note ~= "") and note or nil,
	}
	-- profesion del pedido: la del artesano que sabe la receta
	for _, k in ipairs(P.CraftersOfRecipe(rid)) do
		local m = P.Member(k)
		for skill, p in pairs(m and m.profs or {}) do
			if p.recipes and p.recipes[rid] then
				o.skill = skill
				break
			end
		end
		if o.skill ~= 0 then
			break
		end
	end
	g.orders[o.id] = o
	Broadcast(o)
	G.Print(format(L["Order sent: %s%s"], P.OrderLabel(o),
		o.crafter ~= "" and (L[" to "] .. P.Colored(o.crafter)) or L[" to any crafter"]))
	G.Notify("OrdersChanged")
	return o
end

function P.SetOrderStatus(o, status)
	if status == "a" and o.crafter == "" then
		o.crafter = G.Me()
	end
	if (status == "a" or status == "x" or status == "d") and o.crafter ~= "" and not G.IsMe(o.crafter) and P.IsMine(o.crafter) then
		-- lo acepto con este personaje aunque el pedido fuera para un alter mio
		o.crafter = G.Me()
	end
	o.status = status
	o.u = math.max(G.Now(), (o.u or 0) + 1)
	Broadcast(o)
	G.Notify("OrdersChanged")
end

function P.IgnoreOrder(o)
	o.ignored = true
	G.Notify("OrdersChanged")
end

function P.DeleteOrder(o)
	local g = P.Guild()
	if g then
		g.orders[o.id] = nil
	end
	G.Notify("OrdersChanged")
end

function P.OrdersForMeCount()
	local n = 0
	for _, o in pairs(P.Orders()) do
		if not o.ignored and not P.IsCustomer(o) and P.IsCrafter(o) and Active(o) then
			n = n + 1
		end
	end
	return n
end

-- Abre la receta en mi ventana de profesion con la cantidad puesta
function P.CraftOrder(o)
	if InCombatLockdown() then
		return G.Print(L["Not possible in combat."])
	end
	local T = C_TradeSkillUI
	if not T then
		return
	end
	local opened = T.OpenRecipe and pcall(T.OpenRecipe, o.rid)
	if not opened and T.OpenTradeSkill and o.skill and o.skill > 0 then
		pcall(T.OpenTradeSkill, o.skill)
	end
	local tries = 0
	local function Select()
		tries = tries + 1
		local page = ProfessionsFrame and ProfessionsFrame:IsShown() and ProfessionsFrame.CraftingPage
		if not (page and T.IsTradeSkillReady and T.IsTradeSkillReady()) then
			if tries < 12 then
				C_Timer.After(0.25, Select)
			end
			return
		end
		local info = T.GetRecipeInfo(o.rid)
		if info and page.SelectRecipe then
			pcall(page.SelectRecipe, page, info)
		end
		local crafts = math.max(1, math.ceil((o.qty or 1) / P.RecipeYield(o.rid)))
		local box = page.CreateMultipleInputBox
		if box and box.SetValue then
			pcall(box.SetValue, box, crafts)
		end
		G.Print(format(L["Recipe opened with %d craft(s): just press Create."], crafts))
	end
	C_Timer.After(0.2, Select)
end

-- Limpieza: terminados hace mas de 14 dias, o cualquiera de mas de 30
local function Prune()
	local g = P.Guild()
	if not g then
		return
	end
	local now = G.Now()
	for id, o in pairs(g.orders) do
		local age = now - (o.u or o.t or 0)
		if (not Active(o) and age > 14 * 86400) or age > 30 * 86400 then
			g.orders[id] = nil
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Avisos al conectarse un miembro
----------------------------------------------------------------------------------------------------

G.Listen("MemberOnline", function(key)
	if not (P.started and G.opts.loginAlerts) or GetTime() - (P.startedAt or 0) < 60 then
		return
	end
	for _, o in pairs(P.Orders()) do
		if Active(o) and not o.ignored then
			if P.IsCustomer(o) and o.crafter ~= "" and P.SamePlayer(key, o.crafter) then
				Alert(format(L["%s came online: your order %s is waiting for them."], P.Colored(key), P.OrderLabel(o)))
			elseif o.status == "a" and o.crafter ~= "" and P.IsMine(o.crafter) and P.SamePlayer(key, o.customer) then
				Alert(format(L["%s came online: you have their order %s to deliver."], P.Colored(key), P.OrderLabel(o)))
			end
		end
	end
end)

G.Listen("ProfStarted", function()
	Prune()
	P.Send("NORMAL", "OQ")
	C_Timer.After(10, P.ResendOrders)
end)

G.Listen("SyncRequested", function()
	P.Send("NORMAL", "OQ")
	P.ResendOrders()
end)

----------------------------------------------------------------------------------------------------
-- Ventana "Hacer un pedido"
----------------------------------------------------------------------------------------------------

local dlg

local function BuildDialog()
	dlg = W.Window("GuildEconomyOrderDialog", UIParent, 360, 400, L["Place an order"])
	dlg:SetPoint("CENTER", 0, 60)
	dlg:SetFrameStrata("DIALOG")
	dlg:SetToplevel(true)
	dlg:SetMovable(true)
	dlg:SetClampedToScreen(true)
	dlg:Hide()
	tinsert(UISpecialFrames, "GuildEconomyOrderDialog")

	dlg.icon = dlg:CreateTexture(nil, "ARTWORK")
	dlg.icon:SetSize(36, 36)
	dlg.icon:SetPoint("TOPLEFT", 16, -36)
	dlg.name = W.Text(dlg, "GameFontNormalLarge")
	dlg.name:SetPoint("LEFT", dlg.icon, "RIGHT", 10, 0)
	dlg.name:SetPoint("RIGHT", -14, 0)
	dlg.name:SetWordWrap(false)

	local y = -86
	local function Label(text)
		local l = W.Text(dlg, "GameFontNormal")
		l:SetPoint("TOPLEFT", 18, y)
		l:SetText(text)
		return l
	end

	Label(L["Crafter:"])
	dlg.crafterDrop = CreateFrame("DropdownButton", nil, dlg, "WowStyle1DropdownTemplate")
	dlg.crafterDrop:SetPoint("TOPLEFT", 110, y + 4)
	dlg.crafterDrop:SetWidth(220)
	y = y - 34

	Label(L["Quantity:"])
	dlg.qty = CreateFrame("EditBox", nil, dlg, "InputBoxTemplate")
	dlg.qty:SetSize(60, 20)
	dlg.qty:SetPoint("TOPLEFT", 116, y + 3)
	dlg.qty:SetAutoFocus(false)
	dlg.qty:SetNumeric(true)
	dlg.qty:SetMaxLetters(4)
	dlg.qty:SetScript("OnTextChanged", function() dlg:UpdateReagents() end)
	dlg.qty:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	y = y - 30

	Label(L["Note:"])
	dlg.note = CreateFrame("EditBox", nil, dlg, "InputBoxTemplate")
	dlg.note:SetSize(210, 20)
	dlg.note:SetPoint("TOPLEFT", 116, y + 3)
	dlg.note:SetAutoFocus(false)
	dlg.note:SetMaxLetters(120)
	dlg.note:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	y = y - 30

	dlg.mats = W.Check(dlg, L["I provide the materials"],
		L["Check this if you will give the materials to the crafter (by mail or in person)."])
	dlg.mats:SetPoint("TOPLEFT", 14, y)
	y = y - 34

	local rl = Label(L["Materials:"])
	dlg.reagents = W.Text(dlg, "GameFontHighlightSmall")
	dlg.reagents:SetPoint("TOPLEFT", rl, "BOTTOMLEFT", 4, -6)
	dlg.reagents:SetPoint("RIGHT", -18, 0)
	dlg.reagents:SetSpacing(3)

	dlg.send = W.Button(dlg, L["Send order"], 160, 26)
	dlg.send:SetPoint("BOTTOM", 0, 14)
	local accent = W.Solid(dlg.send, "BACKGROUND", { G.ACCENT_RGB[1], G.ACCENT_RGB[2], G.ACCENT_RGB[3], 0.4 }, -6)
	accent:SetAllPoints()
	dlg.send:SetNormalFontObject("GameFontHighlight")
	dlg.send:SetText(L["Send order"])
	dlg.send:SetScript("OnClick", function()
		local qty = tonumber(dlg.qty:GetText()) or 1
		P.PlaceOrder(dlg.rid, dlg.crafter, qty, strtrim(dlg.note:GetText() or ""), dlg.mats:GetChecked())
		dlg:Hide()
	end)

	function dlg:UpdateReagents()
		local qty = tonumber(self.qty:GetText()) or 1
		local crafts = math.max(1, math.ceil(qty / P.RecipeYield(self.rid)))
		local lines = {}
		for _, r in ipairs(P.Reagents(self.rid)) do
			local need, have = r.qty * crafts, C_Item.GetItemCount(r.item, true) or 0
			lines[#lines + 1] = W.IconText(C_Item.GetItemIconByID(r.item), P.ItemName(r.item)) .. "  "
				.. (have >= need and G.GREEN or G.RED) .. have .. "|r / " .. need
		end
		self.reagents:SetText(#lines > 0 and table.concat(lines, "\n") or (G.GREY .. L["No known materials.|r"]))
		-- grow with the materials list so the "Send order" button is never covered
		self:SetHeight(math.max(330, 214 + 20 + self.reagents:GetStringHeight() + 60))
	end
end

function P.OpenOrderDialog(rid, crafter)
	if not P.started then
		return G.Print(L["Your guild is not known yet."])
	end
	if not dlg then
		BuildDialog()
	end
	dlg.rid, dlg.crafter = rid, crafter or ""
	dlg.icon:SetTexture(P.RecipeIcon(rid))
	dlg.name:SetText(P.RecipeColored(rid))
	dlg.qty:SetText("1")
	dlg.note:SetText("")
	dlg.mats:SetChecked(false)
	dlg.crafterDrop:SetupMenu(function(_, root)
		local function IsSel(k) return dlg.crafter == k end
		local function SetSel(k) dlg.crafter = k end
		root:CreateRadio(L["Any crafter"], IsSel, SetSel, "")
		for _, k in ipairs(P.CraftersOfRecipe(rid)) do
			if not P.IsMine(k) then
				local online = P.OnlineChar(k)
				root:CreateRadio(P.Colored(k) .. (online and (G.GREEN .. L[" (online)|r"]) or ""), IsSel, SetSel, k)
			end
		end
	end)
	dlg:UpdateReagents()
	dlg:Show()
end

----------------------------------------------------------------------------------------------------
-- Pagina "Orders"
----------------------------------------------------------------------------------------------------

local list, filter = nil, "active"

local function SortedOrders()
	local out = {}
	for _, o in pairs(P.Orders()) do
		local mine = P.IsCustomer(o) or P.IsCrafter(o)
		local show
		if filter == "active" then
			show = Active(o) and mine and not o.ignored
		elseif filter == "history" then
			show = not Active(o) and mine
		else
			show = true
		end
		if show then
			out[#out + 1] = o
		end
	end
	table.sort(out, function(a, b) return (a.u or 0) > (b.u or 0) end)
	return out
end

local function OrderTooltip(owner, o)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(P.OrderLabel(o))
	local st = P.STATUS[o.status]
	GameTooltip:AddDoubleLine(L["Status"], st[2] .. st[1] .. "|r", 0.8, 0.8, 0.8)
	GameTooltip:AddDoubleLine(L["Customer"], P.Colored(o.customer), 0.8, 0.8, 0.8)
	GameTooltip:AddDoubleLine(L["Crafter"], o.crafter ~= "" and P.Colored(o.crafter) or L["anyone"], 0.8, 0.8, 0.8)
	GameTooltip:AddDoubleLine(L["Created"], G.DateTime(o.t or 0), 0.8, 0.8, 0.8, 1, 1, 1)
	if o.mats then
		GameTooltip:AddLine(L["The customer provides the materials."], 0.4, 0.8, 1)
	end
	if o.note then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("\"" .. o.note .. "\"", 1, 1, 1, true)
	end
	local crafts = math.max(1, math.ceil((o.qty or 1) / P.RecipeYield(o.rid)))
	local reagents = P.Reagents(o.rid)
	if #reagents > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine(L["Materials"], L["you have / needed"], 1, 0.82, 0, 0.6, 0.6, 0.6)
		for _, r in ipairs(reagents) do
			local need, have = r.qty * crafts, C_Item.GetItemCount(r.item, true) or 0
			GameTooltip:AddDoubleLine(W.IconText(C_Item.GetItemIconByID(r.item), P.ItemName(r.item)),
				(have >= need and G.GREEN or G.RED) .. have .. "|r / " .. need, 1, 1, 1, 1, 1, 1)
		end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Shift-click: link. Right-click: more options."], 0, 1, 0)
	GameTooltip:Show()
end

local function OrderMenu(owner, o)
	W.Menu(owner, function(_, root)
		root:CreateTitle(P.RecipeName(o.rid))
		local other = P.IsCustomer(o) and o.crafter or o.customer
		local online = other ~= "" and P.OnlineChar(other)
		if online then
			root:CreateButton(L["Whisper "] .. online, function() W.Whisper(online) end)
		end
		root:CreateButton(L["Link in chat"], function() W.InsertLink(P.RecipeLink(o.rid)) end)
		if Active(o) and not P.IsCustomer(o) then
			root:CreateButton(o.ignored and L["Stop ignoring"] or L["Ignore"], function()
				o.ignored = not o.ignored or nil
				G.Notify("OrdersChanged")
			end)
		end
		if not Active(o) then
			root:CreateButton(L["Remove from my list"], function() P.DeleteOrder(o) end)
		end
	end)
end

local function InitOrderRow(b, o)
	W.Row(b, 28)
	W.HideRowButtons(b)
	if not b.line2 then
		b.text:ClearAllPoints()
		b.text:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, -1)
		b.text:SetPoint("RIGHT", -150, 0)
		b.line2 = W.Text(b, "GameFontDisableSmall")
		b.line2:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 8, 1)
		b.line2:SetPoint("RIGHT", -150, 0)
		b.line2:SetWordWrap(false)
		b.sub:ClearAllPoints()
		b.sub:SetPoint("TOPRIGHT", -6, -4)
	end
	b.icon:SetTexture(P.RecipeIcon(o.rid))
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local st = P.STATUS[o.status]
	b.text:SetText(P.OrderLabel(o) .. (o.mats and (G.GREY .. L["  · customer's materials|r"]) or ""))
	local from = P.IsCustomer(o) and L["you"] or P.Colored(o.customer)
	local to = o.crafter == "" and L["anyone"] or (P.IsMine(o.crafter) and L["you"] or P.Colored(o.crafter))
	b.line2:SetText(format("%s %s»|r %s   %s%s|r%s", from, G.GREY, to, G.GREY, G.Ago(o.u or o.t),
		o.note and (G.GREY .. " · \"" .. o.note .. "\"|r") or ""))
	b.sub:SetText(st[2] .. st[1] .. "|r")

	-- botones segun mi papel
	local buttons = {}
	if Active(o) and not P.IsCustomer(o) and P.IsCrafter(o) then
		if o.status == "o" then
			buttons[#buttons + 1] = { "accept", L["Accept"], function() P.SetOrderStatus(o, "a") end }
			buttons[#buttons + 1] = { "decline", L["Decline"], function() P.SetOrderStatus(o, "x") end }
		elseif o.status == "a" then
			buttons[#buttons + 1] = { "craft", L["Craft"], function() P.CraftOrder(o) end }
			buttons[#buttons + 1] = { "done", L["Done"], function() P.SetOrderStatus(o, "d") end }
		end
	elseif Active(o) and P.IsCustomer(o) then
		buttons[#buttons + 1] = { "cancel", L["Cancel"], function() P.SetOrderStatus(o, "c") end }
	end
	local prev
	for i = #buttons, 1, -1 do
		local def = buttons[i]
		local btn = W.RowButton(b, def[1], def[2], 66)
		if prev then
			btn:SetPoint("RIGHT", prev, "LEFT", -2, 0)
		else
			btn:SetPoint("BOTTOMRIGHT", -4, 3)
		end
		btn:SetScript("OnClick", def[3])
		prev = btn
	end

	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			return OrderMenu(b, o)
		end
		if IsModifiedClick("CHATLINK") then
			W.InsertLink(P.RecipeLink(o.rid))
		end
	end)
	b:SetScript("OnEnter", function(self) OrderTooltip(self, o) end)
end

local function RefreshOrders()
	if not (list and list:IsVisible()) then
		return
	end
	local empty = filter == "active"
		and L["You have no active orders.\nPick a recipe in the Professions tab (right-click) to place an order."]
		or L["No finished or cancelled orders."]
	list:Fill(SortedOrders(), empty, true)
end
P.RefreshOrders = RefreshOrders

function P.BuildOrdersPage(page)
	local box = W.Box(page, L["Guild orders"])
	box:SetPoint("TOPLEFT", 0, -30)
	box:SetPoint("BOTTOMRIGHT")

	local drop = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
	drop:SetPoint("TOPLEFT", 6, -2)
	drop:SetWidth(180)
	drop:SetupMenu(function(_, root)
		local function IsSel(v) return filter == v end
		local function SetSel(v)
			filter = v
			RefreshOrders()
		end
		root:CreateRadio(L["My active orders"], IsSel, SetSel, "active")
		root:CreateRadio(L["My history"], IsSel, SetSel, "history")
		root:CreateRadio(L["Everyone in the guild"], IsSel, SetSel, "all")
	end)

	local newBtn = W.Button(page, L["New order..."], 120, 22)
	newBtn:SetPoint("LEFT", drop, "RIGHT", 10, 0)
	W.Tooltip(newBtn, L["New order"], L["Find the recipe in the Professions tab and right-click it: 'Place an order'."])
	newBtn:SetScript("OnClick", function()
		if P.UI and P.UI.ShowPage then
			P.UI.ShowPage("profs")
		end
	end)

	list = W.List(box, 40, InitOrderRow)
	page.OnShowPage = RefreshOrders
end

G.Listen("OrdersChanged", function()
	if list and list:IsVisible() then
		RefreshOrders()
	end
end)
