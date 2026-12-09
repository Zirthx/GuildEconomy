-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Banco de la hermandad: lectura de los registros, historial sin duplicados y estadisticas.
--
-- El juego solo muestra los ultimos movimientos de cada registro y su antiguedad en horas
-- ("hace 3 dias y 5 horas"), asi que el historial se construye con cada lectura (tuya y de los
-- miembros que comparten la suya). Cada movimiento se guarda en su hora aproximada; al juntar
-- lecturas, un movimiento igual en una hora cercana se considera el mismo.
--
--   G.db.bank.guilds[hermandad] = {
--     money = { { t, k, w, a } },              hora, tipo, quien, cantidad (cobre)
--     items = { { t, k, w, i, c, s, d } },     hora, tipo, quien, objeto, cantidad, pestana, destino
--     balance, balanceT, mains = { [alter] = principal } }

local _, G = ...
local L = G.L
local B = G.Bank

local floor = math.floor

B.MONEY_KINDS = {
	deposit = L["deposited"],
	withdraw = L["withdrew"],
	repair = L["repaired for"],
	withdrawForTab = L["withdrew for a tab"],
	buyTab = L["bought a tab for"],
	depositSummary = L["guild income"],
}
B.ITEM_KINDS = { deposit = L["deposited"], withdraw = L["withdrew"], move = L["moved"] }

function B.Guild(create)
	local name = G.GuildName()
	local db = G.db and G.db.bank
	if not (name and db) then
		return nil
	end
	db.guilds = db.guilds or {}
	local g = db.guilds[name]
	if not g and create ~= false then
		g = { money = {}, items = {}, mains = {} }
		db.guilds[name] = g
	end
	if g then
		g.money = g.money or {}
		g.items = g.items or {}
		g.mains = g.mains or {}
	end
	return g
end

function B.Count(g)
	return #g.money + #g.items
end

function B.FirstTime(g)
	local first
	for _, list in ipairs({ g.money, g.items }) do
		for _, r in ipairs(list) do
			if not first or r.t < first then
				first = r.t
			end
		end
	end
	return first
end

----------------------------------------------------------------------------------------------------
-- Juntar movimientos sin duplicar
----------------------------------------------------------------------------------------------------

local function MoneySig(r)
	return r.k .. "|" .. r.w .. "|" .. r.a
end

local function ItemSig(r)
	return r.k .. "|" .. r.w .. "|" .. r.i .. "|" .. r.c .. "|" .. (r.s or 0) .. "|" .. (r.d or 0)
end

function B.Sig(kind, r)
	return kind == "money" and MoneySig(r) or ItemSig(r)
end

-- Margen para considerar iguales dos horas: una hora, y unos dias si es antiguo (los meses del
-- registro son aproximados)
local function Tolerance(t)
	if G.Now() - t > 30 * 86400 then
		return 3 * 86400
	end
	return 3600
end

-- Anade a list los registros de recs que no esten ya. Devuelve los anadidos.
function B.Merge(list, recs, kind)
	if #recs == 0 then
		return {}
	end
	local sig = kind == "money" and MoneySig or ItemSig
	-- only saved records near the new ones can be the same: the rest of the history is skipped
	-- without building its signatures (it may hold many thousands)
	local lo, hi = math.huge, -math.huge
	for _, r in ipairs(recs) do
		lo, hi = math.min(lo, r.t), math.max(hi, r.t)
	end
	lo, hi = lo - 3 * 86400, hi + 3 * 86400
	local bySig = {}
	for i, r in ipairs(list) do
		if r.t >= lo and r.t <= hi then
			local s = sig(r)
			bySig[s] = bySig[s] or {}
			table.insert(bySig[s], i)
		end
	end
	-- grupos de movimientos identicos en la misma hora (puede haber varios iguales)
	local groups, orderKeys = {}, {}
	for _, r in ipairs(recs) do
		local key = sig(r) .. "@" .. r.t
		if not groups[key] then
			groups[key] = { rec = r, n = 0 }
			orderKeys[#orderKeys + 1] = key
		end
		groups[key].n = groups[key].n + 1
	end
	local used, added = {}, {}
	for _, key in ipairs(orderKeys) do
		local grp = groups[key]
		local r = grp.rec
		local tol = Tolerance(r.t)
		local found = 0
		for _, idx in ipairs(bySig[sig(r)] or {}) do
			if found >= grp.n then
				break
			end
			if not used[idx] and math.abs(list[idx].t - r.t) <= tol then
				used[idx] = true
				found = found + 1
			end
		end
		for _ = found + 1, grp.n do
			local copy = {}
			for k, v in pairs(r) do
				copy[k] = v
			end
			list[#list + 1] = copy
			added[#added + 1] = copy
		end
	end
	return added
end

----------------------------------------------------------------------------------------------------
-- Lectura de los registros del banco
----------------------------------------------------------------------------------------------------

local isOpen = false
local reading = false
local tries = 0
local moneyPending = false -- the balance changed and the money log was asked for (see GUILDBANK_UPDATE_MONEY)

function B.IsOpen()
	return isOpen
end

function B.IsReading()
	return reading
end

local function HourOf(y, mo, d, h)
	local hours = (((y or 0) * 365 + (mo or 0) * 30 + (d or 0)) * 24) + (h or 0)
	return floor((G.Now() - hours * 3600) / 3600) * 3600
end

local function MoneyLogId()
	return (MAX_GUILDBANK_TABS or 8) + 1
end

local function ViewableTabs()
	local out = {}
	for tab = 1, GetNumGuildBankTabs() or 0 do
		local _, _, viewable = GetGuildBankTabInfo(tab)
		if viewable then
			out[#out + 1] = tab
		end
	end
	return out
end

function B.QueryLogs()
	if not isOpen then
		return false
	end
	reading = true
	G.Notify("BankScanState")
	local ids = ViewableTabs()
	ids[#ids + 1] = MoneyLogId()
	for i, id in ipairs(ids) do
		C_Timer.After((i - 1) * 0.2, function()
			if isOpen then
				QueryGuildBankLog(id)
			end
		end)
	end
	tries = 0
	-- por si el juego no responde
	C_Timer.After(#ids * 0.2 + 4, function()
		if reading then
			B.ReadLogs()
		end
	end)
	return true
end

function B.ReadLogs()
	local g = B.Guild()
	if not (g and isOpen) then
		reading = false
		return
	end
	local money, items, missingNames = {}, {}, false
	for i = 1, GetNumGuildBankMoneyTransactions() or 0 do
		local kind, name, amount, y, mo, d, h = GetGuildBankMoneyTransaction(i)
		if kind and amount then
			if not name and kind ~= "depositSummary" then
				missingNames = true
			else
				money[#money + 1] = { t = HourOf(y, mo, d, h), k = kind, w = G.Key(name) or "", a = amount }
			end
		end
	end
	for _, tab in ipairs(ViewableTabs()) do
		for i = 1, GetNumGuildBankTransactions(tab) or 0 do
			local kind, name, link, count, tab1, tab2, y, mo, d, h = GetGuildBankTransaction(tab, i)
			local item = link and tonumber(link:match("item:(%d+)"))
			if kind and item then
				if not name then
					missingNames = true
				else
					items[#items + 1] = {
						t = HourOf(y, mo, d, h), k = kind, w = G.Key(name), i = item, c = count or 1,
						s = tab1 or tab, d = (kind == "move") and tab2 or nil,
					}
				end
			end
		end
	end
	-- los nombres llegan un poco despues: se vuelve a leer
	if missingNames and tries < 5 then
		tries = tries + 1
		C_Timer.After(1, B.ReadLogs)
		return
	end
	local addedMoney = B.Merge(g.money, money, "money")
	local addedItems = B.Merge(g.items, items, "items")
	reading = false
	G.Notify("BankScanState")
	local balanceWaiting = moneyPending
	moneyPending = false
	if #addedMoney + #addedItems > 0 then
		G.Notify("BankChanged")
		G.Notify("BankLocalRecords", addedMoney, addedItems)
	elseif balanceWaiting then
		G.Notify("BankChanged") -- the new balance, held back until the log was read
	end
end

local readSoon = G.Debounce(0.6, B.ReadLogs)

local function NoteBalance()
	local g = B.Guild()
	if g and isOpen then
		g.balance, g.balanceT = GetGuildBankMoney(), G.Now()
	end
end

local function Opened()
	if isOpen then
		return
	end
	isOpen = true
	NoteBalance()
	if G.opts.bankAutoRead then
		C_Timer.After(0.5, B.QueryLogs)
	end
end

local function Closed()
	isOpen = false
	reading = false
	G.Notify("BankScanState")
end

-- The bank window opening/closing arrives as its own events and, on newer clients, as an
-- "interaction" with the guild banker: both lead to the same place.
local BANKER = Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
local function OnlyForBanker(action)
	return function(interaction)
		if BANKER ~= nil and interaction == BANKER then
			action()
		end
	end
end

for event, action in pairs({
	GUILDBANKFRAME_OPENED = Opened,
	GUILDBANKFRAME_CLOSED = Closed,
	PLAYER_INTERACTION_MANAGER_FRAME_SHOW = OnlyForBanker(Opened),
	PLAYER_INTERACTION_MANAGER_FRAME_HIDE = OnlyForBanker(Closed),
}) do
	G.On(event, action)
end
G.On("GUILDBANKLOG_UPDATE", function()
	if isOpen then
		readSoon()
	end
end)
-- Gold put in or taken out with the bank open: the balance changes at once, but the movement only
-- shows in the money log once it is asked for again. The log is asked for right away and the page
-- is told once it has been read, so the balance, the totals and the chart change together (after
-- 3 s it is told anyway, in case the log doesn't answer).
G.On("GUILDBANK_UPDATE_MONEY", function()
	NoteBalance()
	if not isOpen then
		return G.Notify("BankChanged")
	end
	moneyPending = true
	QueryGuildBankLog(MoneyLogId())
	C_Timer.After(3, function()
		if moneyPending then
			moneyPending = false
			G.Notify("BankChanged")
		end
	end)
end)

----------------------------------------------------------------------------------------------------
-- Alters
----------------------------------------------------------------------------------------------------

function B.MainOf(g, name)
	local main = g.mains[name]
	return main or name
end

function B.SetMain(g, alt, main)
	if main and main ~= alt then
		g.mains[alt] = main
	else
		g.mains[alt] = nil
	end
	G.Notify("BankChanged")
end

function B.AltsOf(g, main)
	local out = {}
	for alt, m in pairs(g.mains) do
		if m == main then
			out[#out + 1] = alt
		end
	end
	table.sort(out)
	return out
end

----------------------------------------------------------------------------------------------------
-- Estadisticas
----------------------------------------------------------------------------------------------------

-- Totals go through the whole history, and the Home and Bank pages (and the member search, on every
-- key) ask for them often: the result is kept until the history changes, an option changes, or a
-- minute passes (the period window moves with time)
local aggCache, aggVersion = {}, 0
G.Listen("BankChanged", function() aggVersion = aggVersion + 1 end)
G.Listen("OptionChanged", function() aggVersion = aggVersion + 1 end)

local Compute
-- days = 0: todo el historial
function B.Aggregate(g, days)
	local stamp = table.concat({ tostring(g), aggVersion, #g.money, #g.items, floor(G.Now() / 60) }, ":")
	local hit = aggCache[days or 0]
	if hit and hit.stamp == stamp then
		return hit.A
	end
	local A = Compute(g, days)
	aggCache[days or 0] = { stamp = stamp, A = A }
	return A
end

function Compute(g, days)
	local since = (days and days > 0) and (G.Now() - days * 86400) or 0
	local group = G.opts.bankGroupAlts
	local A = {
		people = {}, items = {},
		dep = 0, wd = 0, rep = 0, income = 0, costs = 0, iin = 0, iout = 0,
	}
	local function Person(name)
		local key = group and B.MainOf(g, name) or name
		local p = A.people[key]
		if not p then
			p = { name = key, dep = 0, wd = 0, rep = 0, nDep = 0, nWd = 0, nRep = 0, iin = 0, iout = 0, itx = 0, last = 0, first = nil }
			A.people[key] = p
		end
		return p
	end
	for _, r in ipairs(g.money) do
		if r.t >= since then
			if r.k == "depositSummary" then
				A.income = A.income + r.a
			elseif r.k == "withdrawForTab" then
				A.costs = A.costs + r.a
			elseif r.k == "buyTab" then
				-- the purchase itself: the gold left the bank in its "withdrew … to purchase a tab"
				-- line (or came from the buyer's own pocket), so counting it again would double it
			else
				local p = Person(r.w)
				if r.k == "deposit" then
					p.dep, p.nDep = p.dep + r.a, p.nDep + 1
					A.dep = A.dep + r.a
				elseif r.k == "withdraw" then
					p.wd, p.nWd = p.wd + r.a, p.nWd + 1
					A.wd = A.wd + r.a
				elseif r.k == "repair" then
					p.rep, p.nRep = p.rep + r.a, p.nRep + 1
					A.rep = A.rep + r.a
				end
				p.last = math.max(p.last, r.t)
				p.first = math.min(p.first or r.t, r.t)
			end
		end
	end
	for _, r in ipairs(g.items) do
		if r.t >= since and r.k ~= "move" then
			local p = Person(r.w)
			local it = A.items[r.i]
			if not it then
				it = { item = r.i, qin = 0, qout = 0, tx = 0, last = 0 }
				A.items[r.i] = it
			end
			if r.k == "deposit" then
				p.iin, it.qin, A.iin = p.iin + r.c, it.qin + r.c, A.iin + r.c
			else
				p.iout, it.qout, A.iout = p.iout + r.c, it.qout + r.c, A.iout + r.c
			end
			p.itx, it.tx = p.itx + 1, it.tx + 1
			p.last, it.last = math.max(p.last, r.t), math.max(it.last, r.t)
			p.first = math.min(p.first or r.t, r.t)
		end
	end
	for _, p in pairs(A.people) do
		p.net = p.dep - p.wd - (G.opts.bankRepairsInNet and p.rep or 0)
		p.inet = p.iin - p.iout
	end
	for _, it in pairs(A.items) do
		it.qnet = it.qin - it.qout
	end
	A.net = A.dep + A.income - A.wd - A.rep - A.costs
	return A
end

-- Movimientos (oro y objetos) mas recientes primero; filtro opcional por persona u objeto
function B.Activity(g, days, who, item)
	local since = (days and days > 0) and (G.Now() - days * 86400) or 0
	local group = G.opts.bankGroupAlts
	local out = {}
	local function Match(name)
		if not who then
			return true
		end
		return name == who or (group and B.MainOf(g, name) == who)
	end
	if not item then
		for _, r in ipairs(g.money) do
			if r.t >= since and Match(r.w) then
				out[#out + 1] = { money = true, r = r }
			end
		end
	end
	for _, r in ipairs(g.items) do
		if r.t >= since and Match(r.w) and (not item or r.i == item) then
			out[#out + 1] = { r = r }
		end
	end
	table.sort(out, function(a, b) return a.r.t > b.r.t end)
	return out
end

-- Gold that came in and went out on each of the last `days` days, oldest first:
--   { { day = start of the day, gain, loss, n } }
local GAIN = { deposit = true, depositSummary = true }
-- buyTab is left out: the gold of a tab already went out in its withdrawForTab line
local LOSS = { withdraw = true, repair = true, withdrawForTab = true }

-- who (optional): only that member (and their alts when alts are grouped)
function B.DailyFlow(g, days, who)
	local midnight = date("*t", G.Now())
	midnight.hour, midnight.min, midnight.sec = 0, 0, 0
	local first = time(midnight) - (days - 1) * 86400
	local group = G.opts.bankGroupAlts
	local out = {}
	for i = 1, days do
		out[i] = { day = first + (i - 1) * 86400, gain = 0, loss = 0, n = 0 }
	end
	for _, r in ipairs(g.money) do
		local mine = not who or r.w == who or (group and B.MainOf(g, r.w) == who)
		local slot = mine and r.t >= first and out[floor((r.t - first) / 86400) + 1]
		if slot then
			if GAIN[r.k] then
				slot.gain = slot.gain + r.a
			elseif LOSS[r.k] then
				slot.loss = slot.loss + r.a
			end
			slot.n = slot.n + 1
		end
	end
	return out
end

function B.Reset()
	local name = G.GuildName()
	if name and G.db and G.db.bank and G.db.bank.guilds then
		G.db.bank.guilds[name] = nil
	end
	G.Notify("BankChanged")
end
