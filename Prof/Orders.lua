-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Pedidos de fabricacion entre miembros de la hermandad.
--
--   pedido = { id, rid, skill, qty, mats, customer, crafter, status, t, u, note, ignored }
--     crafter = "" -> cualquier artesano que sepa la receta
--     status: o = esperando, a = aceptado, x = rechazado, d = hecho, c = cancelado,
--             k = recibido (the customer confirms it: +1 rep for the crafter, see Rep.lua). After
--             "d" the customer can confirm (k) or say they didn't get it (back to a). k is final.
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
	k = { L["Received"], "|cff40ff40" },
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

-- Test orders from a development build (marked o.test) are never kept: removed on load, before
-- the active orders are sent to the guild again
G.Listen("Loaded", function()
	for _, gd in pairs(G.db.prof.guilds or {}) do
		for id, o in pairs(gd.orders or {}) do
			if o.test then
				gd.orders[id] = nil
			end
		end
	end
end)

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
			Alert(format(L["New order for you from %s: %s"], who(o.customer), P.OrderLabel(o)))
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
			Alert(format(L["%s finished your order: %s. Confirm it when you receive it."], by, P.OrderLabel(o)))
		elseif o.status == "x" then
			Alert(format(L["%s declined your order: %s"], by, P.OrderLabel(o)))
		end
	elseif P.IsCrafter(o) then
		if o.status == "c" then
			Alert(format(L["%s cancelled their order: %s"], who(o.customer), P.OrderLabel(o)))
		elseif o.status == "k" then
			Alert(format(L["%s confirmed they received %s: +1 rep."], who(o.customer), P.OrderLabel(o)))
		elseif o.status == "a" and old.status == "d" then
			Alert(format(L["%s says they haven't received %s."], who(o.customer), P.OrderLabel(o)))
		end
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

	-- a received order is final: nobody changes it any more
	if cur and cur.status == "k" and status ~= "k" then
		return
	end
	-- quien puede decir que
	if isCustomer then
		if cur and cur.status ~= status then
			if status == "k" then
				-- received: after the crafter accepted it (I may have missed their "done")
				if cur.status ~= "d" and cur.status ~= "a" then
					return
				end
			elseif status == "a" then
				-- not received: only once the crafter has marked it done
				if cur.status ~= "d" then
					return
				end
			elseif not CUSTOMER_STATUS[status] then
				return
			end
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

-- The customer, once the crafter has marked the order done: received (+1 rep for the crafter, once)
-- or not received (back to in progress)
function P.ConfirmOrder(o, received)
	if o.status ~= "d" or not P.IsCustomer(o) then
		return
	end
	o.status = received and "k" or "a"
	o.u = math.max(G.Now(), (o.u or 0) + 1)
	Broadcast(o)
	if received then
		P.GiveRep(o.crafter)
	end
	G.Notify("OrdersChanged")
end

-- A customer's order the crafter has marked done, still to be confirmed
local function ToConfirm(o)
	return o.status == "d" and P.IsCustomer(o)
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
		if not o.ignored and not P.IsCustomer(o) and P.IsCrafter(o) and Active(o) and P.OrderLive(o) then
			n = n + 1
		end
	end
	return n
end

-- "have / need" in green when there is enough, red otherwise
function P.HaveNeed(have, need)
	local color = have < need and G.RED or G.GREEN
	return color .. have .. "|r / " .. need
end

-- How many times the recipe has to be crafted for the ordered quantity
function P.CraftsFor(o)
	local qty = o.qty or 1
	return math.max(1, math.ceil(qty / P.RecipeYield(o.rid)))
end

-- The profession window's crafting page once it is on screen and loaded, or nil
local function CraftingPageReady()
	local frame = ProfessionsFrame
	if not (frame and frame:IsShown() and frame.CraftingPage) then
		return nil
	end
	local T = C_TradeSkillUI
	if not (T.IsTradeSkillReady and T.IsTradeSkillReady()) then
		return nil
	end
	return frame.CraftingPage
end

-- Shows the recipe on the crafting page with the number of crafts filled in
local function FillCraftingPage(page, rid, crafts)
	local info = C_TradeSkillUI.GetRecipeInfo(rid)
	if info and page.SelectRecipe then
		pcall(page.SelectRecipe, page, info)
	end
	local amount = page.CreateMultipleInputBox
	if amount and amount.SetValue then
		pcall(amount.SetValue, amount, crafts)
	end
end

-- Opens my profession window on a recipe with the number of crafts filled in: the player only has
-- to press Create. The window takes a moment to load, so it is checked a few times.
function P.OpenRecipe(rid, skill, crafts, onReady)
	if InCombatLockdown() then
		return G.Print(L["Not possible in combat."])
	end
	local T = C_TradeSkillUI
	if not T then
		return
	end
	local wentToRecipe = T.OpenRecipe ~= nil and pcall(T.OpenRecipe, rid)
	if not wentToRecipe and T.OpenTradeSkill and (skill or 0) > 0 then
		pcall(T.OpenTradeSkill, skill)
	end
	local checks = 0
	local watcher
	watcher = C_Timer.NewTicker(0.25, function()
		checks = checks + 1
		local page = CraftingPageReady()
		if page then
			watcher:Cancel()
			FillCraftingPage(page, rid, crafts or 1)
			if onReady then
				onReady()
			end
		elseif checks >= 12 then
			watcher:Cancel()
		end
	end)
end

function P.CraftOrder(o)
	local crafts = P.CraftsFor(o)
	P.OpenRecipe(o.rid, o.skill, crafts, function()
		G.Print(format(L["Recipe opened with %d craft(s): just press Create."], crafts))
	end)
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
				Alert(format(L["%s just logged in and still has your order %s to make."], P.Colored(key), P.OrderLabel(o)))
			elseif o.status == "a" and o.crafter ~= "" and P.IsMine(o.crafter) and P.SamePlayer(key, o.customer) then
				Alert(format(L["%s just logged in and is waiting for their order %s."], P.Colored(key), P.OrderLabel(o)))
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

	-- recipe icon and name on top
	dlg.slot = W.Slot(dlg, 36)
	dlg.slot:SetPoint("TOPLEFT", dlg, "TOPLEFT", 16, -38)
	dlg.name = W.Text(dlg, "GameFontNormalLarge")
	dlg.name:SetWordWrap(false)
	dlg.name:SetPoint("LEFT", dlg.slot, "RIGHT", 10, 0)
	dlg.name:SetPoint("RIGHT", dlg, "RIGHT", -14, 0)
	local rule = W.Solid(dlg, "ARTWORK", { 1, 1, 1, 0.07 })
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", dlg, "TOPLEFT", 14, -82)
	rule:SetPoint("TOPRIGHT", dlg, "TOPRIGHT", -14, -82)

	-- form: one line per field, label on the left, control at FIELD_X
	local LABEL_X, FIELD_X = 18, 116
	local cursor = -98
	-- grey labels, like the captions of the main window
	local function NextLine(label, height)
		local top = cursor
		cursor = cursor - height
		local caption = W.Caption(dlg)
		caption:SetPoint("TOPLEFT", dlg, "TOPLEFT", LABEL_X, top - 6)
		caption:Set(label)
		return top, caption
	end

	local top = NextLine(L["Crafter:"], 36)
	dlg.crafterDrop = W.Dropdown(dlg, 220)
	dlg.crafterDrop:SetPoint("TOPLEFT", dlg, "TOPLEFT", FIELD_X, top)
	dlg.crafterDrop:SetDefaultText(L["Any crafter"])
	dlg.crafterDrop.onSelect = function(key)
		dlg.crafter = key
	end

	top = NextLine(L["Quantity:"], 34)
	dlg.qty = W.Input(dlg, 60, 4, true)
	dlg.qty:SetPoint("TOPLEFT", dlg, "TOPLEFT", FIELD_X, top)
	dlg.qty:SetScript("OnTextChanged", function() dlg:UpdateReagents() end)

	top = NextLine(L["Note:"], 34)
	dlg.note = W.Input(dlg, 220, 120)
	dlg.note:SetPoint("TOPLEFT", dlg, "TOPLEFT", FIELD_X, top)

	dlg.mats = W.Check(dlg, L["I provide the materials"],
		L["Check this if you will give the materials to the crafter (by mail or in person)."])
	dlg.mats:SetPoint("TOPLEFT", dlg, "TOPLEFT", LABEL_X, cursor - 4)
	cursor = cursor - 34

	local _, materialsCaption = NextLine(L["Materials:"], 0)
	dlg.reagents = W.Text(dlg, "GameFontHighlightSmall")
	dlg.reagents:SetPoint("TOPLEFT", materialsCaption, "BOTTOMLEFT", 0, -8)
	dlg.reagents:SetPoint("RIGHT", -18, 0)
	dlg.reagents:SetSpacing(4)

	dlg.send = W.Accent(W.Button(dlg, L["Send order"], 160, 28))
	dlg.send:SetPoint("BOTTOM", 0, 14)
	dlg.send:SetNormalFontObject("GameFontHighlight")
	dlg.send:SetText(L["Send order"])
	dlg.send:SetScript("OnClick", function()
		local qty = tonumber(dlg.qty:GetText()) or 1
		P.PlaceOrder(dlg.rid, dlg.crafter, qty, strtrim(dlg.note:GetText() or ""), dlg.mats:GetChecked())
		dlg:Hide()
	end)

	function dlg:UpdateReagents()
		local crafts = P.CraftsFor({ rid = self.rid, qty = tonumber(self.qty:GetText()) or 1 })
		local lines = {}
		for _, r in ipairs(P.Reagents(self.rid)) do
			local have = C_Item.GetItemCount(r.item, true) or 0
			local label = W.IconText(C_Item.GetItemIconByID(r.item), P.ItemName(r.item))
			lines[#lines + 1] = label .. "  " .. P.HaveNeed(have, r.qty * crafts)
		end
		self.reagents:SetText(#lines > 0 and table.concat(lines, "\n") or (G.GREY .. L["No known materials.|r"]))
		-- grow with the materials list so the "Send order" button is never covered
		self:SetHeight(math.max(340, 256 + self.reagents:GetStringHeight() + 56))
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
	dlg.slot:Set(P.RecipeIcon(rid), P.RecipeOutput(rid))
	dlg.name:SetText(P.RecipeColored(rid))
	dlg.qty:SetText("1")
	dlg.note:SetText("")
	dlg.mats:SetChecked(false)
	-- crafter choice: anyone, or one of the guild members who know the recipe (not my own characters)
	dlg.crafterDrop:SetOptions(function()
		local out = { { text = L["Any crafter"], value = "" } }
		for _, key in ipairs(P.CraftersOfRecipe(rid)) do
			if not P.IsMine(key) then
				local label = P.Colored(key)
				local rep = P.Rep(key)
				if rep > 0 then
					label = label .. G.GREY .. "  ·  |r|cffffd100" .. format(L["%d rep"], rep) .. "|r"
				end
				if P.OnlineChar(key) then
					label = label .. G.GREEN .. L[" (online)|r"]
				end
				out[#out + 1] = { text = label, value = key }
			end
		end
		return out
	end)
	dlg.crafterDrop:SetValue(dlg.crafter)
	dlg:UpdateReagents()
	dlg:Show()
end

----------------------------------------------------------------------------------------------------
-- "Orders" page: a board with one column per stage (new, in progress, to hand over, finished)
----------------------------------------------------------------------------------------------------

local board = { columns = {}, scope = "mine" }

-- "Clear" on the Finished column: the finished orders shown there are marked o.cleared and no
-- longer listed. They are marked instead of deleted so that a member sending them again doesn't
-- bring them back; the usual cleanup (Prune) removes them after 14 days.
StaticPopupDialogs["GUILDECONOMY_CLEAR_FINISHED"] = {
	text = L["Clear the %d finished orders from your list?"],
	button1 = ACCEPT or L["Accept"],
	button2 = CANCEL or L["Cancel"],
	OnAccept = function()
		for _, o in ipairs(board.finished or {}) do
			if not Active(o) then
				o.cleared = true
			end
		end
		G.Notify("OrdersChanged")
	end,
	timeout = 0,
	whileDead = 1,
	hideOnEscape = 1,
	preferredIndex = 3,
}

local STAGES = {
	{ key = "new", label = L["New"], color = { 0.30, 0.86, 0.82 } },
	{ key = "doing", label = L["In progress"], color = { 1, 0.82, 0 } },
	{ key = "deliver", label = L["To hand over"], color = { 0.25, 0.86, 0.35 } },
	{ key = "done", label = L["Finished"], color = { 0.55, 0.57, 0.6 } },
}
local DONE_SHOWN = 40

-- "Mira Ashvale" -> "Mira", in the colour of their class
local function Short(key)
	return G.ClassHex(key) .. (key:match("^(%S+)") or key) .. "|r"
end

-- An accepted order of mine whose crafted items are already in my bags: it only has to be handed over
local function ReadyToHand(o)
	if o.status ~= "a" or o.crafter == "" or not P.IsMine(o.crafter) then
		return false
	end
	local item = P.RecipeOutput(o.rid)
	return item > 0 and (C_Item.GetItemCount(item) or 0) >= (o.qty or 1)
end

local function StageOf(o)
	if ToConfirm(o) then
		return "deliver" -- the customer still has to confirm it
	elseif not Active(o) then
		return "done"
	elseif o.status == "o" then
		return "new"
	elseif ReadyToHand(o) then
		return "deliver"
	end
	return "doing"
end

-- How many of the order's materials I don't have enough of
local function MissingMaterials(o)
	local crafts, missing = P.CraftsFor(o), 0
	for _, r in ipairs(P.Reagents(o.rid)) do
		if (C_Item.GetItemCount(r.item, true) or 0) < r.qty * crafts then
			missing = missing + 1
		end
	end
	return missing
end

-- What the card says about the next step, and its button: { text, button, action, plain }
local function CardPlan(o)
	local stage = StageOf(o)
	local customer = P.IsCustomer(o)
	local crafter = not customer and P.IsCrafter(o)
	if ToConfirm(o) then
		return { text = G.ACCENT .. L["Did you receive it?"] .. "|r",
			button = L["Received"], action = function() P.ConfirmOrder(o, true) end,
			button2 = L["Not received"], action2 = function() P.ConfirmOrder(o, false) end }
	end
	if stage == "done" then
		local st = P.STATUS[o.status]
		if o.status == "d" then
			-- done by the crafter, not confirmed by the customer yet
			return { text = st[2] .. st[1] .. "|r" .. G.GREY .. "  ·  " .. L["unconfirmed"] .. "|r" }
		end
		return { text = st[2] .. st[1] .. "|r" .. G.GREY .. "  ·  " .. G.Ago(o.u or o.t) .. "|r" }
	end
	if stage == "new" then
		if crafter then
			return { text = G.ACCENT .. L["They ask you for it"] .. "|r", button = L["Accept"],
				action = function() P.SetOrderStatus(o, "a") end }
		elseif customer then
			return { text = G.GREY .. L["Waiting for a crafter"] .. "|r", button = L["Cancel"], plain = true,
				action = function() P.SetOrderStatus(o, "c") end }
		end
		return { text = G.GREY .. L["Open order"] .. "|r" }
	end
	if stage == "deliver" then
		local online = P.OnlineChar(o.customer)
		return {
			text = G.GREEN .. L["In your bags"] .. "|r" .. G.GREY .. "  ·  " .. (online and L["customer online"] or L["customer offline"]) .. "|r",
			button = L["Mark as done"], action = function() P.SetOrderStatus(o, "d") end,
		}
	end
	if crafter then
		local text
		if o.mats then
			text = G.GREY .. L["The customer provides the materials"] .. "|r"
		elseif MissingMaterials(o) == 0 then
			text = G.GREEN .. L["You have the materials"] .. "|r"
		else
			text = G.ORANGE .. L["You are missing materials"] .. "|r"
		end
		return { text = text, button = L["Craft"], action = function() P.CraftOrder(o) end }
	elseif customer then
		if o.mats then
			return { text = G.ORANGE .. format(L["Send the materials to %s"], Short(o.crafter)) .. "|r" }
		end
		return { text = G.GREY .. format(L["%s is on it"], Short(o.crafter)) .. "|r" }
	end
	return { text = G.GREY .. P.STATUS[o.status][1] .. "|r" }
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
	local crafts = P.CraftsFor(o)
	local reagents = P.Reagents(o.rid)
	if #reagents > 0 then
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine(L["Materials"], L["you have / needed"], 1, 0.82, 0, 0.6, 0.6, 0.6)
		for _, r in ipairs(reagents) do
			local have = C_Item.GetItemCount(r.item, true) or 0
			GameTooltip:AddDoubleLine(W.IconText(C_Item.GetItemIconByID(r.item), P.ItemName(r.item)),
				P.HaveNeed(have, r.qty * crafts), 1, 1, 1, 1, 1, 1)
		end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(L["Shift-click: link. Right-click: more options."], 0, 1, 0)
	GameTooltip:Show()
end

-- Every action the order allows me, beyond the button on the card
local function OrderMenu(owner, o)
	W.Menu(owner, function(_, root)
		root:CreateTitle(P.RecipeName(o.rid))
		local customer = P.IsCustomer(o)
		local crafter = not customer and P.IsCrafter(o)
		local other = customer and o.crafter or o.customer
		local online = other ~= "" and P.OnlineChar(other)
		if online then
			root:CreateButton(L["Whisper "] .. online, function() W.Whisper(online) end)
		end
		root:CreateButton(L["Link in chat"], function() W.InsertLink(P.RecipeLink(o.rid)) end)
		if Active(o) and crafter then
			if o.status == "o" then
				root:CreateButton(L["Accept"], function() P.SetOrderStatus(o, "a") end)
			else
				root:CreateButton(L["Craft"], function() P.CraftOrder(o) end)
				root:CreateButton(L["Mark as done"], function() P.SetOrderStatus(o, "d") end)
			end
			root:CreateButton(L["Decline"], function() P.SetOrderStatus(o, "x") end)
			root:CreateButton(o.ignored and L["Stop ignoring"] or L["Ignore"], function()
				o.ignored = not o.ignored or nil
				G.Notify("OrdersChanged")
			end)
		elseif Active(o) and customer then
			root:CreateButton(L["Cancel the order"], function() P.SetOrderStatus(o, "c") end)
		end
		if ToConfirm(o) then
			root:CreateButton(L["Received"], function() P.ConfirmOrder(o, true) end)
			root:CreateButton(L["Not received"], function() P.ConfirmOrder(o, false) end)
		elseif not Active(o) then
			root:CreateButton(L["Remove from my list"], function() P.DeleteOrder(o) end)
		end
	end)
end

-- Cards
local CARD_H, CARD_H_BUTTON = 74, 104

local function CardHeight(e)
	return e.plan.button and CARD_H_BUTTON or CARD_H
end

local function SetupCard(b)
	if b.geCard then
		return
	end
	b.geCard = true
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnLeave", GameTooltip_Hide)
	local function Inset(tex)
		tex:SetPoint("TOPLEFT", 4, -3)
		tex:SetPoint("BOTTOMRIGHT", -4, 3)
		return tex
	end
	Inset(W.Solid(b, "BACKGROUND", { 1, 1, 1, 0.035 }, -7))
	Inset(W.Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.04 }))
	b.edge = W.Solid(b, "ARTWORK", { 1, 1, 1, 1 })
	b.edge:SetPoint("TOPLEFT", 4, -3)
	b.edge:SetPoint("BOTTOMLEFT", 4, 3)
	b.edge:SetWidth(3)
	b.slot = W.Slot(b, 28)
	b.slot:SetPoint("TOPLEFT", 15, -12)
	b.name = W.Text(b, "GameFontHighlightSmall")
	b.name:SetPoint("TOPLEFT", b.slot, "TOPRIGHT", 8, -1)
	b.name:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b.name:SetWordWrap(false)
	b.who = W.Text(b, "GameFontDisableSmall")
	b.who:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -4)
	b.who:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b.who:SetWordWrap(false)
	b.state = W.Text(b, "GameFontHighlightSmall")
	b.state:SetPoint("TOPLEFT", b.slot, "BOTTOMLEFT", 0, -10)
	b.state:SetPoint("RIGHT", b, "RIGHT", -10, 0)
	b.state:SetWordWrap(false)
	b.main = W.Accent(W.Button(b, "", 100, 22))
	b.plain = W.Button(b, "", 100, 22)
	for _, btn in ipairs({ b.main, b.plain }) do
		btn:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 15, 11)
		btn:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 11)
	end
end

local function InitCard(b, e)
	SetupCard(b)
	local o, plan, c = e.o, e.plan, e.color
	b.edge:SetColorTexture(c[1], c[2], c[3], 0.9)
	b.slot:Set(P.RecipeIcon(o.rid), P.RecipeOutput(o.rid), (o.qty or 1) > 1 and o.qty or nil)
	b.name:SetText(P.RecipeColored(o.rid))
	local from = P.IsCustomer(o) and L["you"] or Short(o.customer)
	local to = o.crafter == "" and L["anyone"] or (P.IsMine(o.crafter) and L["you"] or Short(o.crafter))
	b.who:SetText(from .. G.GREY .. "  >  |r" .. to .. (o.mats and (G.GREY .. L["  · their materials|r"]) or ""))
	b.state:SetText(plan.text)
	b.main:Hide()
	b.plain:Hide()
	-- one button across the card, or two side by side (received / not received)
	b.main:ClearAllPoints()
	b.plain:ClearAllPoints()
	b.main:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 15, 11)
	b.plain:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 11)
	if plan.button2 then
		b.main:SetPoint("BOTTOMRIGHT", b, "BOTTOM", -3, 11)
		b.plain:SetPoint("BOTTOMLEFT", b, "BOTTOM", 3, 11)
	else
		b.main:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -12, 11)
		b.plain:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 15, 11)
	end
	if plan.button then
		local btn = plan.plain and b.plain or b.main
		btn:SetText(plan.button)
		btn:SetScript("OnClick", plan.action)
		btn:Show()
	end
	if plan.button2 then
		b.plain:SetText(plan.button2)
		b.plain:SetScript("OnClick", plan.action2)
		b.plain:Show()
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

-- Columns side by side; in a narrow panel, two rows of two
local function LayoutBoard()
	local page = board.page
	local w, h = page:GetWidth(), page:GetHeight()
	if not (w and h and w > 0 and h > 0) then
		return
	end
	local top, gap = 36, 10
	local perRow = w < 700 and 2 or 4
	local rows = #board.columns / perRow
	local cw = (w - gap * (perRow - 1)) / perRow
	local ch = (h - top - gap * (rows - 1)) / rows
	for i, col in ipairs(board.columns) do
		local x, y = (i - 1) % perRow, math.floor((i - 1) / perRow)
		col:ClearAllPoints()
		col:SetPoint("TOPLEFT", page, "TOPLEFT", x * (cw + gap), -top - y * (ch + gap))
		col:SetSize(cw, ch)
	end
end

local EMPTY = {
	new = L["Nothing new.\nTo order something, open Crafting and pick a recipe."],
	doing = L["Nothing in progress."],
	deliver = L["Nothing to hand over."],
	done = L["No finished orders yet."],
}

local function RefreshOrders()
	local page = board.page
	if not (page and page:IsVisible()) then
		return
	end
	LayoutBoard()
	local byStage = { new = {}, doing = {}, deliver = {}, done = {} }
	for _, o in pairs(P.Orders()) do
		local mine = P.IsCustomer(o) or P.IsCrafter(o)
		if (board.scope == "all" or mine) and not (o.ignored and Active(o)) and not (o.cleared and not Active(o)) and P.OrderLive(o) then
			local list = byStage[StageOf(o)]
			list[#list + 1] = o
		end
	end
	board.finished = byStage.done
	if board.clearBtn then
		board.clearBtn:SetEnabled(#byStage.done > 0)
	end
	local open = 0
	for _, col in ipairs(board.columns) do
		local stage = col.stage
		local list = byStage[stage.key]
		table.sort(list, function(a, b) return (a.u or 0) > (b.u or 0) end)
		local entries = {}
		for i, o in ipairs(list) do
			if stage.key == "done" and i > DONE_SHOWN then
				break
			end
			entries[#entries + 1] = { o = o, plan = CardPlan(o), color = stage.color }
		end
		col.count:SetText(#list)
		col.list:Fill(entries, EMPTY[stage.key], true)
		if stage.key ~= "done" then
			open = open + #list
		end
	end
	page:SetInfo(board.scope == "all" and format(L["%d open orders in the guild"], open)
		or format(L["%d of your orders are open"], open))
end
P.RefreshOrders = RefreshOrders

function P.BuildOrdersPage(page)
	board.page = page
	local scope = W.Segmented(page, { { "mine", L["Mine"] }, { "all", L["Whole guild"] } }, function(key)
		board.scope = key
		RefreshOrders()
	end)
	scope:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	scope:Select(board.scope)

	local newBtn = W.Accent(W.Button(page, L["New order"], 120, 24))
	newBtn:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
	W.Tooltip(newBtn, L["New order"], L["Pick the recipe in Crafting: its card has the button to order it."])
	newBtn:SetScript("OnClick", function()
		if P.UI and P.UI.ShowPage then
			P.UI.ShowPage("profs")
		end
	end)

	for i, stage in ipairs(STAGES) do
		local col = W.Panel(page)
		local dot = W.Solid(col, "ARTWORK", { stage.color[1], stage.color[2], stage.color[3], 1 })
		dot:SetSize(8, 8)
		dot:SetPoint("TOPLEFT", 12, -13)
		local title = W.Text(col, "GameFontHighlight")
		title:SetPoint("LEFT", dot, "RIGHT", 7, 0)
		title:SetText(stage.label)
		col.count = W.Text(col, "GameFontDisableSmall", "RIGHT")
		col.count:SetPoint("TOPRIGHT", -12, -11)
		col.list = W.List(col, CardHeight, InitCard, -30)
		col.stage = stage
		if stage.key == "done" then
			local clear = W.Button(col, L["Clear"], 50, 18)
			clear:SetPoint("RIGHT", col.count, "LEFT", -8, 0)
			W.Tooltip(clear, L["Clear"], L["Clears the finished orders from your list. Only your list: the other members keep theirs."])
			clear:SetScript("OnClick", function()
				local n = #(board.finished or {})
				if n > 0 then
					StaticPopup_Show("GUILDECONOMY_CLEAR_FINISHED", n)
				end
			end)
			board.clearBtn = clear
		end
		board.columns[i] = col
	end
	page:HookScript("OnSizeChanged", LayoutBoard)
	page.OnShowPage = RefreshOrders
end

G.Listen("OrdersChanged", function()
	if board.page and board.page:IsVisible() then
		RefreshOrders()
	end
end)
-- bags change in bursts (looting, crafting several): one repaint after they settle
local ordersSoon = G.Debounce(0.4, function()
	if board.page and board.page:IsVisible() then
		RefreshOrders()
	end
end)
G.On("BAG_UPDATE_DELAYED", function()
	if board.page and board.page:IsVisible() then
		ordersSoon()
	end
end)
