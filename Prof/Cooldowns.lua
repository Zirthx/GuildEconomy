-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Crafting cooldowns of the whole guild (transmutes, mooncloth, salt shaker...).
-- Everyone reads their own and broadcasts the server time at which each one will be ready:
--   CD~id=readyAt,id=readyAt   (readyAt 0 = ready; a negative id is an item, e.g. the salt shaker)

local _, G = ...
local L = G.L
local P, W = G.Prof, G.W
local H = P.handlers

local format, floor, max, min = string.format, math.floor, math.max, math.min

local HOUR, DAY = 3600, 86400
local LONGEST = 5 * DAY            -- no crafting cooldown lasts longer: anything above is a bad reading
local CLOCK_SPAN = 2 ^ 32 / 1000   -- GetTime() starts again from 0 after this many seconds

-- Recipes tracked from the start. Any other one is learnt the first time the profession window
-- shows it on cooldown (saved in db.cdRecipes).
local TRANSMUTES = { 17187, 11479, 11480, 25146, 17559, 17560, 17561, 17562, 17563, 17564, 17565, 17566 }
local SEEDED = { [18560] = true } -- mooncloth
local transmute = {}
for _, rid in ipairs(TRANSMUTES) do
	SEEDED[rid] = true
	transmute[rid] = true
end

-- Items with a cooldown of their own, usable from a profession rank
local TOOLS = {
	{ item = 15846, skill = 165, rank = 250 }, -- salt shaker (leatherworking)
}

function P.IsTransmute(rid)
	return transmute[rid] == true
end

----------------------------------------------------------------------------------------------------
-- Reading the game
----------------------------------------------------------------------------------------------------

-- Seconds until a game cooldown ends. 0 = no cooldown; nil = the value can't be trusted right now
-- (hidden in combat, or nonsense).
local function SecondsLeft(start, duration)
	if start == nil or duration == nil then
		return 0
	end
	if not (G.ok(start) and G.ok(duration)) then
		return nil
	end
	if start == 0 or duration < 61 then
		return 0
	end
	if duration > LONGEST then
		return nil
	end
	-- a cooldown started before the computer was switched on comes with a start far in the future
	local elapsed = GetTime() - start
	if elapsed < -60 then
		elapsed = elapsed + CLOCK_SPAN
	end
	return min(duration, max(0, duration - elapsed))
end

local function WindowOpen()
	local T = C_TradeSkillUI
	return T and T.GetRecipeCooldown and T.IsTradeSkillReady and T.IsTradeSkillReady() or false
end

-- Cooldown of a recipe as the open profession window reports it, or nil
local function FromWindow(rid)
	if not WindowOpen() then
		return nil
	end
	local good, secs = pcall(C_TradeSkillUI.GetRecipeCooldown, rid)
	if good and G.ok(secs) and type(secs) == "number" and secs > 60 and secs <= LONGEST then
		return secs
	end
	return nil
end

local function RecipeLeft(rid)
	local secs = FromWindow(rid)
	if secs then
		return secs
	end
	local info = C_Spell.GetSpellCooldown and C_Spell.GetSpellCooldown(rid)
	if type(info) ~= "table" then
		return 0
	end
	return SecondsLeft(info.startTime, info.duration)
end

local function ItemLeft(item)
	local get = C_Container and C_Container.GetItemCooldown
	if not get then
		return 0
	end
	local start, duration = get(item)
	return SecondsLeft(start, duration)
end

----------------------------------------------------------------------------------------------------
-- My cooldowns
----------------------------------------------------------------------------------------------------

-- Every recipe of mine with a cooldown, as a set. Built again when my professions change.
local tracked
local function Tracked()
	if tracked then
		return tracked
	end
	tracked = {}
	local learnt = P.DB() and P.DB().cdRecipes or {}
	local me = P.MyMember()
	for _, prof in pairs(me and me.profs or {}) do
		for rid in pairs(prof.recipes or {}) do
			if SEEDED[rid] or learnt[rid] then
				tracked[rid] = true
			end
		end
	end
	return tracked
end

-- With my profession window open: remembers the recipes it shows on a long cooldown
local function LearnFromWindow()
	local db, me = P.DB(), P.MyMember()
	if not (db and me and WindowOpen()) then
		return
	end
	for _, prof in pairs(me.profs or {}) do
		for rid in pairs(prof.recipes or {}) do
			local good, secs = pcall(C_TradeSkillUI.GetRecipeCooldown, rid)
			if good and G.ok(secs) and type(secs) == "number" and secs > HOUR then
				db.cdRecipes[rid] = true
			end
		end
	end
end

local function UsableTools(me)
	local out = {}
	for _, tool in ipairs(TOOLS) do
		local prof = me.profs and me.profs[tool.skill]
		if prof and (prof.rank or 0) >= tool.rank and (C_Item.GetItemCount(tool.item) or 0) > 0 then
			out[#out + 1] = tool.item
		end
	end
	return out
end

-- Server time at which it will be ready (0 = ready), from the seconds left now and what was known
local function ReadyAt(known, left, now)
	if left == nil then
		return known -- unreadable right now: keep what we had
	end
	if left > 0 then
		return floor(now + left)
	end
	-- the game says "ready" while we still expected it running: usually data not loaded yet
	if known and known > now + 60 then
		return known
	end
	return 0
end

-- { [id] = readyAt } for this character, or nil without data
local function ReadMine()
	local me = P.MyMember()
	if not me then
		return nil
	end
	local now, known, out = G.Now(), me.cds or {}, {}
	for rid in pairs(Tracked()) do
		out[rid] = ReadyAt(known[rid], RecipeLeft(rid), now)
	end
	for _, item in ipairs(UsableTools(me)) do
		out[-item] = ReadyAt(known[-item], ItemLeft(item), now)
	end
	return out
end

local function HoldsTool()
	for _, tool in ipairs(TOOLS) do
		if (C_Item.GetItemCount(tool.item) or 0) > 0 then
			return true
		end
	end
	return false
end

-- "id=readyAt,..." sorted, whole entries only, within one message
local function Encode(cds)
	local ids = {}
	for id in pairs(cds) do
		ids[#ids + 1] = id
	end
	table.sort(ids)
	local text = ""
	for _, id in ipairs(ids) do
		local entry = id .. "=" .. cds[id]
		local joined = text == "" and entry or (text .. "," .. entry)
		if #joined > 236 then
			break
		end
		text = joined
	end
	return text
end

local sentText = ""
local function Broadcast(always)
	local me, cds = P.MyMember(), ReadMine()
	if not (me and cds) then
		return
	end
	me.cds = cds
	local text = Encode(cds)
	local changed = text ~= sentText
	sentText = text
	if text ~= "" and (always or changed) then
		P.Send("NORMAL", "CD", text)
	end
	if changed then
		G.Notify("CooldownsChanged")
	end
end

local broadcastSoon = G.Debounce(3, function() Broadcast(false) end)

-- From another member: their whole list replaces the one we had
H.CD = function(sender, text)
	local now, cds, count = G.Now(), {}, 0
	for a, b in (text or ""):gmatch("(%-?%d+)=(%d+)") do
		local id, at = tonumber(a), tonumber(b)
		if count >= 30 then
			break
		end
		if id and at and at <= now + LONGEST then
			cds[id] = at
			count = count + 1
		end
	end
	P.Member(sender, true).cds = cds
	G.Notify("CooldownsChanged")
end

----------------------------------------------------------------------------------------------------
-- Names, icons and reminders
----------------------------------------------------------------------------------------------------

function P.CooldownName(id)
	return id < 0 and P.ItemName(-id) or P.RecipeName(id)
end

function P.CooldownIcon(id)
	if id < 0 then
		return C_Item.GetItemIconByID(-id) or 134400
	end
	return P.RecipeIcon(id)
end

-- { { key, id, at } } for the whole guild
function P.GuildCooldowns()
	local g, out = P.Guild(), {}
	if not g then
		return out
	end
	for key, m in pairs(g.members) do
		if m.cds then
			for id, at in pairs(m.cds) do
				out[#out + 1] = { key = key, id = id, at = at }
			end
		end
	end
	return out
end

local announced = {} -- [character|id] = readyAt already announced

local function Announce(key, id)
	local text = format(L["Cooldown ready: %s (%s)"], P.CooldownName(id), key)
	G.Print(text)
	if RaidWarningFrame and RaidNotice_AddMessage then
		local color = ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.5, b = 0 }
		RaidNotice_AddMessage(RaidWarningFrame, text, color)
	end
	G.PlaySound(G.opts.remindSound)
end

local function Remind()
	local g = P.Guild()
	if not (P.started and G.opts.remind and g) then
		return
	end
	local now = G.Now()
	for key in pairs(g.mine or {}) do
		local m = g.members[key]
		for id, at in pairs(m and m.cds or {}) do
			local tag = key .. "|" .. id
			if at > now then
				announced[tag] = nil
			elseif at > 0 and announced[tag] ~= at then
				announced[tag] = at
				Announce(key, id)
			end
		end
	end
end

----------------------------------------------------------------------------------------------------
-- "Cooldowns" page: one row per character, one column per kind of cooldown
----------------------------------------------------------------------------------------------------

-- All transmutes share one cooldown, so they make one column; any other recipe or item is its own
local function KindOf(id)
	return transmute[id] and "transmute" or id
end

-- Ready cooldowns of my own characters, one per kind and character: { { key, id, kind } }
function P.ReadyCooldowns()
	local g, now, out = P.Guild(), G.Now(), {}
	if not g then
		return out
	end
	for key in pairs(g.mine or {}) do
		local m = g.members[key]
		local seen = {}
		for id, at in pairs(m and m.cds or {}) do
			local kind = KindOf(id)
			if at <= now and not seen[kind] then
				seen[kind] = true
				out[#out + 1] = { key = key, id = id, kind = kind }
			end
		end
	end
	table.sort(out, function(a, b)
		if a.key ~= b.key then
			return a.key < b.key
		end
		return tostring(a.kind) < tostring(b.kind)
	end)
	return out
end

function P.ReadyCooldownCount()
	return #P.ReadyCooldowns()
end

local cdl = { search = "", readyOnly = false, transmutesOnly = false }
local ROW_H = 46

-- One row per character and cooldown; all the transmutes of a character share one cooldown, so
-- they make a single row (with the names of the ones they know, so a search finds them too)
local function Rows()
	local now, byKey, out = G.Now(), {}, {}
	for _, e in ipairs(P.GuildCooldowns()) do
		local kind = KindOf(e.id)
		local id = e.key .. "\1" .. tostring(kind)
		local row = byKey[id]
		if not row then
			row = { key = e.key, id = e.id, kind = kind, at = e.at, names = {} }
			byKey[id] = row
			out[#out + 1] = row
		elseif e.at < row.at then
			row.at, row.id = e.at, e.id
		end
		row.names[#row.names + 1] = P.CooldownName(e.id)
	end
	local search = cdl.search
	local shown = {}
	for _, row in ipairs(out) do
		row.left = math.max(0, row.at - now)
		row.mine = P.IsMine(row.key)
		row.online = P.OnlineChar(row.key)
		row.title = row.kind == "transmute" and L["Transmute"] or row.names[1]
		local keep = (not cdl.readyOnly or row.left == 0) and (not cdl.transmutesOnly or row.kind == "transmute")
		if keep and search ~= "" then
			local text = (row.key .. " " .. row.title .. " " .. table.concat(row.names, " ")):lower()
			keep = text:find(search, 1, true) ~= nil
		end
		if keep then
			shown[#shown + 1] = row
		end
	end
	-- ready first; then my characters; then the soonest
	table.sort(shown, function(a, b)
		local ar, br = a.left == 0, b.left == 0
		if ar ~= br then
			return ar
		end
		if a.mine ~= b.mine then
			return a.mine
		end
		if a.left ~= b.left then
			return a.left < b.left
		end
		return a.key < b.key
	end)
	return shown
end

local function RowMenu(owner, e)
	W.Menu(owner, function(_, root)
		root:CreateTitle(e.title)
		if G.IsMe(e.key) and e.id > 0 then
			root:CreateButton(L["Open recipe"], function() P.OpenRecipe(e.id, nil, 1) end)
		end
		if P.IsMine(e.key) then
			return
		end
		if e.online then
			root:CreateButton(L["Whisper "] .. e.online, function() W.Whisper(e.online) end)
		end
		if e.id > 0 then
			root:CreateButton(L["Order it..."], function() P.OpenOrderDialog(e.id, e.key) end)
		end
	end)
end

local function RowTooltip(self, e)
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(e.title)
	if e.kind == "transmute" then
		table.sort(e.names)
		GameTooltip:AddLine(table.concat(e.names, ", "), 0.75, 0.75, 0.75, true)
	end
	GameTooltip:AddDoubleLine(L["Crafter"], P.Colored(e.key), 0.8, 0.8, 0.8)
	if e.left > 0 then
		GameTooltip:AddDoubleLine(L["Ready on"], G.DateTime(e.at), 0.8, 0.8, 0.8, 1, 1, 1)
	else
		GameTooltip:AddLine(L["Ready to use"], 0.25, 1, 0.25)
	end
	GameTooltip:AddLine(" ")
	if G.IsMe(e.key) then
		GameTooltip:AddLine(L["Click: open the recipe."], 0, 1, 0)
	elseif not e.mine then
		GameTooltip:AddLine(L["Click: whisper. Right-click: order it."], 0, 1, 0)
	end
	GameTooltip:Show()
end

local function SetupRow(b)
	if b.geCd then
		return
	end
	b.geCd = true
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnLeave", GameTooltip_Hide)
	local card = W.Solid(b, "BACKGROUND", { 1, 1, 1, 0.03 }, -7)
	card:SetPoint("TOPLEFT", 0, -2)
	card:SetPoint("BOTTOMRIGHT", 0, 2)
	b.mineBg = W.Solid(b, "BACKGROUND", { G.ACCENT_RGB[1], G.ACCENT_RGB[2], G.ACCENT_RGB[3], 0.06 }, -6)
	b.mineBg:SetPoint("TOPLEFT", 0, -2)
	b.mineBg:SetPoint("BOTTOMRIGHT", 0, 2)
	local hl = W.Solid(b, "HIGHLIGHT", { 1, 1, 1, 0.05 })
	hl:SetPoint("TOPLEFT", 0, -2)
	hl:SetPoint("BOTTOMRIGHT", 0, 2)
	b.slot = W.Slot(b, 30)
	b.slot:SetPoint("LEFT", 10, 0)
	-- state on the right: a green pill when ready, the time left otherwise
	b.pill = CreateFrame("Frame", nil, b)
	b.pill:SetSize(96, 22)
	b.pill:SetPoint("RIGHT", -12, 0)
	b.pill.bg = W.Solid(b.pill, "BACKGROUND", { 1, 1, 1, 0.06 })
	b.pill.bg:SetAllPoints()
	b.pill.text = W.Text(b.pill, "GameFontHighlightSmall", "CENTER")
	b.pill.text:SetPoint("CENTER", 0, 0)
	b.when = W.Text(b, "GameFontDisableSmall", "RIGHT")
	b.when:SetPoint("RIGHT", b.pill, "LEFT", -12, 0)
	b.face = W.Avatar(b, 24, true)
	b.face:SetPoint("RIGHT", b.pill, "LEFT", -150, 0)
	b.name = W.Text(b, "GameFontHighlight")
	b.name:SetPoint("TOPLEFT", b.slot, "TOPRIGHT", 10, -1)
	b.name:SetPoint("RIGHT", b.face, "LEFT", -10, 0)
	b.name:SetWordWrap(false)
	b.sub = W.Text(b, "GameFontDisableSmall")
	b.sub:SetPoint("BOTTOMLEFT", b.slot, "BOTTOMRIGHT", 10, 1)
	b.sub:SetPoint("RIGHT", b.face, "LEFT", -10, 0)
	b.sub:SetWordWrap(false)
end

local function InitRow(b, e)
	SetupRow(b)
	b.slot:Set(P.CooldownIcon(e.id), e.id < 0 and -e.id or nil)
	b.name:SetText(e.title)
	local who
	if G.IsMe(e.key) then
		who = G.ACCENT .. L["you"] .. "|r"
	elseif e.mine then
		who = G.ACCENT .. L["your alt"] .. "|r"
	elseif e.online == e.key then
		who = G.GREEN .. L["online"] .. "|r"
	elseif e.online then
		who = G.GREEN .. L["on "] .. e.online .. "|r"
	else
		who = L["offline"]
	end
	b.sub:SetText(P.Colored(e.key) .. G.GREY .. "  ·  |r" .. who)
	b.mineBg:SetShown(e.mine)
	b.face:SetMember(e.key, e.online ~= nil)
	if e.left == 0 then
		b.pill.bg:SetColorTexture(0.25, 0.86, 0.35, 0.2)
		b.pill.text:SetText(G.GREEN .. L["Ready|r"])
		b.when:SetText("")
	else
		b.pill.bg:SetColorTexture(1, 1, 1, 0.06)
		b.pill.text:SetText(G.Duration(e.left))
		b.when:SetText(date(L["%m/%d %H:%M"], e.at))
	end
	b:SetScript("OnClick", function(_, button)
		if button == "RightButton" then
			return RowMenu(b, e)
		end
		if G.IsMe(e.key) then
			if e.id > 0 then
				P.OpenRecipe(e.id, nil, 1)
			end
		elseif e.online and not e.mine then
			W.Whisper(e.online)
		end
	end)
	b:SetScript("OnEnter", function(self) RowTooltip(self, e) end)
end

local function Refresh()
	if P.UI and P.UI.UpdateBadge then
		P.UI.UpdateBadge()
	end
	if not (cdl.list and cdl.list:IsVisible()) then
		return
	end
	cdl.readyChip:SetSelected(cdl.readyOnly)
	cdl.transChip:SetSelected(cdl.transmutesOnly)
	local rows = Rows()
	local ready = 0
	for _, e in ipairs(P.GuildCooldowns()) do
		if e.at <= G.Now() then
			ready = ready + 1
		end
	end
	cdl.caption:Set(L["Cooldowns"], #rows)
	cdl.page:SetInfo(format(L["%d ready right now in the guild"], ready))
	local empty = (cdl.search ~= "" or cdl.readyOnly or cdl.transmutesOnly) and L["Nothing matches."]
		or L["Nothing tracked yet.\nCooldowns show up once members with Guild Economy open their professions."]
	cdl.list:Fill(rows, empty, true)
end
P.RefreshCooldowns = Refresh

function P.BuildCooldownsPage(page)
	cdl.page = page
	cdl.transChip = W.Chip(page, L["Transmutes only"])
	cdl.transChip:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
	cdl.transChip:SetScript("OnClick", function()
		cdl.transmutesOnly = not cdl.transmutesOnly
		Refresh()
	end)
	cdl.readyChip = W.Chip(page, L["Ready only"])
	cdl.readyChip:SetPoint("RIGHT", cdl.transChip, "LEFT", -6, 0)
	cdl.readyChip:SetScript("OnClick", function()
		cdl.readyOnly = not cdl.readyOnly
		Refresh()
	end)

	local search = W.SearchBox(page)
		search:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
	search:SetPoint("RIGHT", cdl.readyChip, "LEFT", -14, 0)
	search:SetAutoFocus(false)
	if search.Instructions then
		search.Instructions:SetText(L["Search a person or a recipe..."])
	end
	local searchSoon = G.Debounce(0.3, Refresh)
	search:HookScript("OnTextChanged", function(self)
		cdl.search = strtrim(self:GetText() or ""):lower()
		searchSoon()
	end)

	cdl.caption = W.Caption(page)
	cdl.caption:SetPoint("TOPLEFT", page, "TOPLEFT", 2, -36)
	local box = W.Panel(page)
	box:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -54)
	box:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 18)
	cdl.list = W.List(box, ROW_H, InitRow, -4)
	local hint = W.Text(page, "GameFontDisableSmall")
	hint:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 2, 2)
	hint:SetPoint("RIGHT", page, "RIGHT", -2, 0)
	hint:SetWordWrap(false)
	hint:SetText(L["Click someone online to whisper them; on your own character it opens the recipe. Right-click: more."])
	page.OnShowPage = Refresh
end

----------------------------------------------------------------------------------------------------
-- Wiring
----------------------------------------------------------------------------------------------------

G.Listen("TradeSkillScanned", function()
	LearnFromWindow()
	tracked = nil
	broadcastSoon()
end)
G.Listen("MyProfsChanged", function()
	tracked = nil
end)
G.Listen("ProfStarted", function()
	C_Timer.After(8, function() Broadcast(true) end)
end)
G.Listen("HelloSent", function(want)
	if want == false then
		C_Timer.After(2, function() Broadcast(true) end)
	end
end)
G.Listen("CooldownsChanged", Refresh)

-- Only my own casts of my own cooldown recipes: any other spell, and all of combat, costs nothing
G.OnUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(_, _, spell)
	if P.started and spell and Tracked()[spell] then
		broadcastSoon()
	end
end)
-- item cooldowns (salt shaker): only if I carry one, and never in combat
G.On("BAG_UPDATE_COOLDOWN", function()
	if P.started and not InCombatLockdown() and HoldsTool() then
		broadcastSoon()
	end
end)

C_Timer.NewTicker(30, function()
	Remind()
	Refresh()
end)
