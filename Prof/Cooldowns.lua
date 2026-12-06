-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Cooldowns de fabricacion (transmutaciones, telas, cueros...) de toda la hermandad.
-- Cada cliente lee los suyos y comparte la hora del servidor a la que estaran listos:
--   CD~id=listoA,id=listoA   (0 = listo; id negativo = objeto, p. ej. el salero)

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W
local H = P.handlers

local format, floor = string.format, math.floor

-- Fabricaciones con cooldown conocidas de antemano -> profesion (las demas se descubren solas)
local KNOWN = {
	[17187] = 171, [11479] = 171, [11480] = 171, [25146] = 171, -- transmutaciones
	[17559] = 171, [17560] = 171, [17561] = 171, [17562] = 171,
	[17563] = 171, [17564] = 171, [17565] = 171, [17566] = 171,
	[18560] = 197, -- tela lunar
	[19047] = 165, -- pellejo basto curado
}
local ITEMS = { [15846] = { skill = 165, rank = 250 } } -- salero (peleteria 250)

local MIN_CD = 3600      -- mas de una hora: cooldown de fabricacion (no el global)
local MAX_CD = 5 * 86400 -- ninguno dura mas; una lectura mayor es erronea
local WRAP = 4294967.296 -- GetTime() da la vuelta: inicios anteriores al arranque del PC

local function IsTransmute(rid)
	return KNOWN[rid] == 171
end
P.IsTransmute = IsTransmute

-- Segundos que faltan, o nil si no se puede leer (valor secreto o absurdo)
local function Remaining(start, duration)
	if start == nil or duration == nil then
		return 0
	end
	if not (G.ok(start) and G.ok(duration)) then
		return nil
	end
	if duration <= 60 or start == 0 then
		return 0
	end
	local now = GetTime()
	if start > now + 60 then
		start = start - WRAP
	end
	local left = start + duration - now
	if left > MAX_CD then
		return nil
	end
	return math.max(0, left)
end

local function SpellRemaining(rid)
	local T = C_TradeSkillUI
	if T and T.GetRecipeCooldown and T.IsTradeSkillReady and T.IsTradeSkillReady() then
		local good, cd = pcall(T.GetRecipeCooldown, rid)
		if good and G.ok(cd) and type(cd) == "number" and cd > 60 and cd <= MAX_CD then
			return cd
		end
	end
	local info = C_Spell.GetSpellCooldown and C_Spell.GetSpellCooldown(rid)
	if type(info) ~= "table" then
		return 0
	end
	return Remaining(info.startTime, info.duration)
end

local function ItemRemaining(item)
	if not (C_Container and C_Container.GetItemCooldown) then
		return 0
	end
	return Remaining(C_Container.GetItemCooldown(item))
end

local function MyRecipes()
	local me, out = P.MyMember(), {}
	for _, p in pairs(me and me.profs or {}) do
		for rid in pairs(p.recipes or {}) do
			out[rid] = true
		end
	end
	return out
end

-- Con la ventana de profesion abierta se descubren recetas con cooldown que no estaban en la lista
local function Discover()
	local T = C_TradeSkillUI
	local db = P.DB()
	if not (db and T and T.GetRecipeCooldown and T.IsTradeSkillReady and T.IsTradeSkillReady()) then
		return
	end
	for rid in pairs(MyRecipes()) do
		local good, cd = pcall(T.GetRecipeCooldown, rid)
		if good and G.ok(cd) and type(cd) == "number" and cd > MIN_CD then
			db.cdRecipes[rid] = true
		end
	end
end

-- My recipes with a cooldown: [spell] = true. Rebuilt when my professions change.
local mySpells
local function MyCooldownSpells()
	if not mySpells then
		mySpells = {}
		local db = P.DB()
		for rid in pairs(MyRecipes()) do
			if KNOWN[rid] or (db and db.cdRecipes[rid]) then
				mySpells[rid] = true
			end
		end
	end
	return mySpells
end

local function HasCooldownItem()
	for item in pairs(ITEMS) do
		if (C_Item.GetItemCount(item) or 0) > 0 then
			return true
		end
	end
	return false
end

-- { [id] = listoA } de este personaje
local function ReadMine()
	local me = P.MyMember()
	if not me then
		return nil
	end
	local now = G.Now()
	local prev = me.cds or {}
	local out = {}
	local function Put(id, left)
		local last = prev[id]
		if left == nil then
			out[id] = last
		elseif left > 0 then
			out[id] = floor(now + left)
		else
			-- un "listo" leido antes de hora suele ser un dato aun no cargado: se mantiene el conocido
			out[id] = (last and last > now + 60) and last or 0
		end
	end
	for rid in pairs(MyCooldownSpells()) do
		Put(rid, SpellRemaining(rid))
	end
	for item, req in pairs(ITEMS) do
		local p = me.profs[req.skill]
		if p and (p.rank or 0) >= req.rank and (C_Item.GetItemCount(item) or 0) > 0 then
			Put(-item, ItemRemaining(item))
		end
	end
	return out
end

local lastMsg = ""
local function Share(force)
	local me = P.MyMember()
	local cds = ReadMine()
	if not (me and cds) then
		return
	end
	me.cds = cds
	local parts = {}
	for id, at in pairs(cds) do
		parts[#parts + 1] = id .. "=" .. at
	end
	table.sort(parts)
	-- sin cortar una entrada por la mitad
	local msg, len = {}, 3
	for _, p in ipairs(parts) do
		if len + #p + 1 > 240 then
			break
		end
		msg[#msg + 1] = p
		len = len + #p + 1
	end
	local text = table.concat(msg, ",")
	local changed = text ~= lastMsg
	if #msg > 0 and (force or changed) then
		P.Send("NORMAL", "CD", text)
	end
	lastMsg = text
	if changed then
		G.Notify("CooldownsChanged")
	end
end

local shareSoon = G.Debounce(3, function() Share(false) end)

H.CD = function(sender, text)
	local m = P.Member(sender, true)
	local cds, now, n = {}, G.Now(), 0
	for id, at in (text or ""):gmatch("(%-?%d+)=(%d+)") do
		id, at = tonumber(id), tonumber(at)
		if id and at and at <= now + MAX_CD and n < 30 then
			cds[id] = at
			n = n + 1
		end
	end
	m.cds = cds
	G.Notify("CooldownsChanged")
end

----------------------------------------------------------------------------------------------------
-- Datos para la pagina y recordatorios
----------------------------------------------------------------------------------------------------

function P.CooldownName(id)
	if id < 0 then
		return P.ItemName(-id)
	end
	return P.RecipeName(id)
end

function P.CooldownIcon(id)
	if id < 0 then
		return C_Item.GetItemIconByID(-id) or 134400
	end
	return P.RecipeIcon(id)
end

-- Lista { key, id, at } de toda la hermandad
function P.GuildCooldowns()
	local g, out = P.Guild(), {}
	for key, m in pairs(g and g.members or {}) do
		for id, at in pairs(m.cds or {}) do
			out[#out + 1] = { key = key, id = id, at = at }
		end
	end
	return out
end

local reminded = {}
local function CheckReminders()
	if not (P.started and G.opts.remind) then
		return
	end
	local g, now = P.Guild(), G.Now()
	for key in pairs(g and g.mine or {}) do
		local m = g.members[key]
		for id, at in pairs(m and m.cds or {}) do
			local k = key .. "|" .. id
			if at > 0 and at <= now and reminded[k] ~= at then
				reminded[k] = at
				local text = format(L["Cooldown ready: %s (%s)"], P.CooldownName(id), key)
				G.Print(text)
				if RaidNotice_AddMessage and RaidWarningFrame then
					RaidNotice_AddMessage(RaidWarningFrame, text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.5, b = 0 })
				end
				G.PlaySound(G.opts.remindSound)
			elseif at > now then
				reminded[k] = nil
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Pagina "Cooldowns"
----------------------------------------------------------------------------------------------------

local list, onlyTransmutes = nil, false

local function Rows()
	local now, out = G.Now(), {}
	for _, e in ipairs(P.GuildCooldowns()) do
		if not onlyTransmutes or IsTransmute(e.id) then
			e.left = math.max(0, e.at - now)
			out[#out + 1] = e
		end
	end
	table.sort(out, function(a, b)
		if (a.left == 0) ~= (b.left == 0) then
			return a.left == 0
		end
		if a.left ~= b.left then
			return a.left < b.left
		end
		return a.key < b.key
	end)
	return out
end

local function InitRow(b, e)
	W.Row(b, 18)
	b.icon:SetTexture(P.CooldownIcon(e.id))
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local online = P.OnlineChar(e.key)
	b.text:SetText(format("%s  %s%s|r  %s", P.Colored(e.key), G.GREY, P.CooldownName(e.id),
		online and G.ONLINE or ""))
	if e.left == 0 then
		b.sub:SetText(G.GREEN .. L["Ready|r"])
	else
		b.sub:SetText(G.Duration(e.left) .. G.GREY .. "  (" .. date(L["%m/%d %H:%M"], e.at) .. ")|r")
	end
	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			return W.Menu(b, function(_, root)
				root:CreateTitle(P.CooldownName(e.id))
				if online and not P.IsMine(e.key) then
					root:CreateButton(L["Whisper "] .. online, function() W.Whisper(online) end)
				end
				if e.id > 0 and not P.IsMine(e.key) then
					root:CreateButton(L["Order it..."], function() P.OpenOrderDialog(e.id, e.key) end)
				end
			end)
		end
		if online and not P.IsMine(e.key) then
			W.Whisper(online)
		end
	end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(P.CooldownName(e.id))
		GameTooltip:AddDoubleLine(L["Crafter"], P.Colored(e.key), 0.8, 0.8, 0.8)
		if e.left == 0 then
			GameTooltip:AddLine(L["Ready to use"], 0.25, 1, 0.25)
		else
			GameTooltip:AddDoubleLine(L["Ready on"], G.DateTime(e.at), 0.8, 0.8, 0.8, 1, 1, 1)
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L["Click: whisper. Right-click: order it."], 0, 1, 0)
		GameTooltip:Show()
	end)
end

local function Refresh()
	if list and list:IsVisible() then
		list:Fill(Rows(), L["No cooldowns known.\nEach member needs Guild Economy and to open their professions once."], true)
	end
end
P.RefreshCooldowns = Refresh

function P.BuildCooldownsPage(page)
	local box = W.Box(page, L["Guild crafting cooldowns"])
	box:SetPoint("TOPLEFT", 0, -30)
	box:SetPoint("BOTTOMRIGHT")
	local check = W.Check(page, L["Transmutes only"])
	check:SetPoint("TOPLEFT", 4, -2)
	check:SetScript("OnClick", function(self)
		onlyTransmutes = self:GetChecked() and true or false
		Refresh()
	end)
	list = W.List(box, 22, InitRow)
	page.OnShowPage = Refresh
end

----------------------------------------------------------------------------------------------------
-- Cableado
----------------------------------------------------------------------------------------------------

G.Listen("TradeSkillScanned", function()
	Discover()
	mySpells = nil
	shareSoon()
end)
G.Listen("MyProfsChanged", function()
	mySpells = nil
end)
G.Listen("ProfStarted", function()
	C_Timer.After(8, function() Share(true) end)
end)
G.Listen("HelloSent", function(want)
	if want == false then
		C_Timer.After(2, function() Share(true) end)
	end
end)
G.Listen("CooldownsChanged", Refresh)
-- Only my own casts, and only those of my recipes with a cooldown: every other spell (and all
-- of combat) costs nothing
G.OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(_, _, spell)
	if P.started and spell and MyCooldownSpells()[spell] then
		shareSoon()
	end
end)
-- item cooldowns (salt shaker): only if I carry one, and never in combat
G.On("BAG_UPDATE_COOLDOWN", function()
	if P.started and not InCombatLockdown() and HasCooldownItem() then
		shareSoon()
	end
end)

C_Timer.NewTicker(30, function()
	CheckReminders()
	Refresh()
end)
