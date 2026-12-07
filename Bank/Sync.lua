-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Historial del banco compartido entre los miembros que usan Guild Economy (prefijo "GuildEconomyB").
--
--   D~diaInicial~n.n.n...        resumen: movimientos por dia de los ultimos 60 dias (base 36)
--   R~dia~registro;registro;...  movimientos de un dia
--      registro de oro:     m,hora,tipo,quien,cantidad
--      registro de objeto:  i,hora,tipo,quien,objeto,cantidad,pestana,destino
--   (hora = horas desde 1970, en base 36)
--
-- Quien tiene mas movimientos de un dia que otro se los envia, tras una espera al azar que se
-- cancela si otro miembro los envia antes. Lo que lees tu se envia al momento.

local _, G = ...
local B = G.Bank

local PREFIX = "GuildEconomyB"
local DAYS = 60
local B36, FromB36 = G.B36, G.FromB36

local MONEY_CODE = { deposit = "d", withdraw = "w", repair = "r", withdrawForTab = "f", buyTab = "b", depositSummary = "s" }
local ITEM_CODE = { deposit = "d", withdraw = "w", move = "m" }
local MONEY_KIND, ITEM_KIND = {}, {}
for k, v in pairs(MONEY_CODE) do MONEY_KIND[v] = k end
for k, v in pairs(ITEM_CODE) do ITEM_KIND[v] = k end

local function Day(t)
	return math.floor(t / 86400)
end

local function Enabled()
	return G.opts and G.opts.bankShare and IsInGuild() and G.Me() ~= nil
end

----------------------------------------------------------------------------------------------------
-- Codificacion
----------------------------------------------------------------------------------------------------

local function EncodeMoney(r)
	return table.concat({ "m", B36(math.floor(r.t / 3600)), MONEY_CODE[r.k] or G.Clean(r.k), G.Clean(r.w), B36(r.a) }, ",")
end

local function EncodeItem(r)
	return table.concat({ "i", B36(math.floor(r.t / 3600)), ITEM_CODE[r.k] or G.Clean(r.k), G.Clean(r.w),
		B36(r.i), B36(r.c), B36(r.s or 0), B36(r.d or 0) }, ",")
end

local function Decode(text, money, items)
	local f = { strsplit(",", text) }
	local t = FromB36(f[2])
	if not t then
		return
	end
	t = t * 3600
	if t > G.Now() + 3600 then
		return
	end
	-- only known kinds, sane amounts, and names without colour/texture codes
	-- (bank log names may carry a "-Realm" part, so G.Safe is used rather than G.SafeName;
	-- "w" can be "" for gold moved by the guild itself)
	if f[1] == "m" and #f >= 5 then
		local a, k = FromB36(f[5]), MONEY_KIND[f[3]]
		if a and k and a <= 1e11 then
			money[#money + 1] = { t = t, k = k, w = G.Safe(f[4], 48), a = a }
		end
	elseif f[1] == "i" and #f >= 8 and f[4] ~= "" then
		local item, count, tab, dest = FromB36(f[5]), FromB36(f[6]), FromB36(f[7]), FromB36(f[8])
		local k, w = ITEM_KIND[f[3]], G.Safe(f[4], 48)
		if item and count and k and w ~= "" and count <= 10000 then
			items[#items + 1] = {
				t = t, k = k, w = w, i = item, c = count,
				s = tab or 0, d = (dest and dest > 0) and dest or nil,
			}
		end
	end
end

-- Envia movimientos agrupados por dia y troceados para que quepan en un mensaje
local function SendRecords(money, items)
	local byDay = {}
	local function Add(r, text)
		local d = Day(r.t)
		byDay[d] = byDay[d] or {}
		table.insert(byDay[d], text)
	end
	for _, r in ipairs(money or {}) do
		Add(r, EncodeMoney(r))
	end
	for _, r in ipairs(items or {}) do
		Add(r, EncodeItem(r))
	end
	for d, list in pairs(byDay) do
		local head = "R~" .. B36(d) .. "~"
		local chunk, len = {}, #head
		for _, text in ipairs(list) do
			if len + #text + 1 > 245 and #chunk > 0 then
				G.Send(PREFIX, head .. table.concat(chunk, ";"), "BULK")
				chunk, len = {}, #head
			end
			chunk[#chunk + 1] = text
			len = len + #text + 1
		end
		if #chunk > 0 then
			G.Send(PREFIX, head .. table.concat(chunk, ";"), "BULK")
		end
	end
end

----------------------------------------------------------------------------------------------------
-- Resumen por dias
----------------------------------------------------------------------------------------------------

-- Every member's digest is compared with mine, and counting means going through the whole history:
-- the counts are kept until the history grows or the day changes
local countsCache = {}
local function Counts(g)
	local first = Day(G.Now()) - DAYS + 1
	local stamp = tostring(g) .. ":" .. first .. ":" .. #g.money .. ":" .. #g.items
	if countsCache.stamp == stamp then
		return first, countsCache.counts
	end
	local counts = {}
	countsCache.stamp, countsCache.counts = stamp, counts
	for i = 1, DAYS do
		counts[i] = 0
	end
	for _, list in ipairs({ g.money, g.items }) do
		for _, r in ipairs(list) do
			local i = Day(r.t) - first + 1
			if i >= 1 and i <= DAYS then
				counts[i] = counts[i] + 1
			end
		end
	end
	return first, counts
end

local lastDigest = 0
function B.SendDigest(force)
	local g = B.Guild(false)
	if not (Enabled() and g) then
		return false
	end
	local now = GetTime()
	if not force and now - lastDigest < 30 then
		return false
	end
	lastDigest = now
	local first, counts = Counts(g)
	local parts = {}
	for i, n in ipairs(counts) do
		parts[i] = B36(n)
	end
	G.Send(PREFIX, "D~" .. B36(first) .. "~" .. table.concat(parts, "."), "BULK")
	return true
end

local pending = {}   -- [dia] = temporizador del envio programado
local lastPush = {}  -- [dia] = GetTime() del ultimo envio

local function RecordsOfDay(g, d)
	local money, items = {}, {}
	for _, r in ipairs(g.money) do
		if Day(r.t) == d then
			money[#money + 1] = r
		end
	end
	for _, r in ipairs(g.items) do
		if Day(r.t) == d then
			items[#items + 1] = r
		end
	end
	return money, items
end

local function SchedulePush(d)
	if pending[d] or (lastPush[d] and GetTime() - lastPush[d] < 120) then
		return
	end
	pending[d] = C_Timer.NewTimer(1 + math.random() * 6, function()
		pending[d] = nil
		local g = B.Guild(false)
		if not (g and Enabled()) then
			return
		end
		lastPush[d] = GetTime()
		SendRecords(RecordsOfDay(g, d))
	end)
end

-- Lowest rank whose history is accepted (-1 = anyone; 0 = guild master only; 1 = GM and officers...)
local function Trusted(sender)
	local limit = G.opts.bankTrustRank or -1
	if limit < 0 then
		return true
	end
	local rank = G.RankOf(sender)
	return rank ~= nil and rank <= limit
end

----------------------------------------------------------------------------------------------------
-- Recepcion
----------------------------------------------------------------------------------------------------

local function OnDigest(sender, startText, list)
	local g = B.Guild()
	local start = FromB36(startText or "")
	if not (g and start and list) then
		return
	end
	local first, mine = Counts(g)
	local theirs = { strsplit(".", list) }
	local iHaveLess = false
	for i = 1, DAYS do
		local d = start + i - 1
		local j = d - first + 1
		local their = FromB36(theirs[i] or "") or 0
		if j >= 1 and j <= DAYS then
			if mine[j] > their then
				SchedulePush(d)
			elseif mine[j] < their and Trusted(sender) then
				iHaveLess = true
			end
		end
	end
	if iHaveLess then
		-- digo lo que tengo para que me envien lo que me falta
		C_Timer.After(1 + math.random() * 3, function() B.SendDigest(false) end)
	end
end

-- Limits for history received from others: far above the real activity of a guild bank
local MAX_PER_DAY = 1500
local MAX_TOTAL = 60000

local function OnRecords(sender, dayText, data)
	local d = FromB36(dayText or "")
	if d and pending[d] then
		pending[d]:Cancel()
		pending[d] = nil
	end
	-- only the days the sync covers (the last DAYS days), and only from trusted members
	local today = Day(G.Now())
	if not (d and d > today - DAYS and d <= today) or not Trusted(sender) then
		return
	end
	local g = B.Guild()
	if not (g and data) then
		return
	end
	local money, items = {}, {}
	for text in data:gmatch("[^;]+") do
		Decode(text, money, items)
	end
	-- only records of the announced day; remember who sent them (shown in /gestatus)
	local function SameDay(list)
		local out = {}
		for _, r in ipairs(list) do
			if Day(r.t) == d then
				r.from = sender
				out[#out + 1] = r
			end
		end
		return out
	end
	money, items = SameDay(money), SameDay(items)

	local haveMoney, haveItems = RecordsOfDay(g, d)
	if #haveMoney + #haveItems + #money + #items > MAX_PER_DAY then
		return
	end
	if #g.money + #g.items + #money + #items > MAX_TOTAL then
		return
	end

	local added = #B.Merge(g.money, money, "money") + #B.Merge(g.items, items, "items")
	if added > 0 then
		B.received = (B.received or 0) + added
		G.Notify("BankChanged")
	end
end

-- Audit: how many saved bank records came from each member { { name, count }, ... }, most first
function B.ReceivedBy()
	local g = B.Guild(false)
	local counts, out = {}, {}
	for _, list in ipairs({ g and g.money or {}, g and g.items or {} }) do
		for _, r in ipairs(list) do
			if r.from then
				counts[r.from] = (counts[r.from] or 0) + 1
			end
		end
	end
	for name, n in pairs(counts) do
		out[#out + 1] = { name, n }
	end
	table.sort(out, function(a, b) return a[2] > b[2] end)
	return out
end

G.RegisterComm(PREFIX, function(sender, text)
	if not (G.opts and G.opts.bankShare) then
		return
	end
	local kind, a, b = strsplit("~", text, 3)
	if kind == "D" then
		OnDigest(sender, a, b)
	elseif kind == "R" then
		OnRecords(sender, a, b)
	end
end)

----------------------------------------------------------------------------------------------------
-- Cuando enviar
----------------------------------------------------------------------------------------------------

G.Listen("BankLocalRecords", function(money, items)
	if Enabled() then
		SendRecords(money, items)
	end
end)

G.On("PLAYER_LOGIN", function()
	C_Timer.After(25 + math.random() * 10, function() B.SendDigest(true) end)
end)

G.Listen("SyncRequested", function()
	B.SendDigest(true)
end)
