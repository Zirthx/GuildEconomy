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
--   S~diaInicial~h.h.h...        huella del contenido de cada dia (base 36): with the same number of
--                                records but different ones, each side has something the other lacks
--
-- Quien tiene mas movimientos de un dia que otro se los envia, tras una espera al azar que se
-- cancela si otro miembro los envia antes. Lo que lees tu se envia al momento.
-- After receiving a day, if I have records of it the sender didn't send, I announce what I have
-- again, so they (and whoever else lacks them) get them too: the history spreads from member to
-- member until everyone has the same.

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

-- Only records that another member can take are counted and fingerprinted (the same rules as
-- Decode): otherwise a record nobody can receive would make two members differ forever
local function Shareable(kind, r)
	if kind == "money" then
		return MONEY_CODE[r.k] ~= nil and (r.a or 0) <= 1e11
	end
	return ITEM_CODE[r.k] ~= nil and (r.w or "") ~= "" and (r.c or 0) <= 10000
end

-- Fingerprint of one record, without its time: two members may have read the same record with an
-- hour of difference (B.Merge takes them as the same)
local HASH_MOD = 1296 -- two base-36 digits
local function RecordHash(kind, r)
	local s = B.Sig(kind, r)
	local h = 0
	for c = 1, #s do
		h = (h * 31 + s:byte(c)) % 65521
	end
	return h
end

-- Every member's digest is compared with mine, and counting means going through the whole history:
-- the counts (and the fingerprint of each day: the sum of its records', so the order doesn't
-- matter) are kept until the history grows or the day changes
local countsCache = {}
local function Counts(g)
	local first = Day(G.Now()) - DAYS + 1
	local stamp = tostring(g) .. ":" .. first .. ":" .. #g.money .. ":" .. #g.items
	if countsCache.stamp == stamp then
		return first, countsCache.counts, countsCache.hashes
	end
	local counts, hashes = {}, {}
	countsCache.stamp, countsCache.counts, countsCache.hashes = stamp, counts, hashes
	for i = 1, DAYS do
		counts[i], hashes[i] = 0, 0
	end
	for kind, list in pairs({ money = g.money, items = g.items }) do
		for _, r in ipairs(list) do
			local i = Day(r.t) - first + 1
			if i >= 1 and i <= DAYS and Shareable(kind, r) then
				counts[i] = counts[i] + 1
				hashes[i] = (hashes[i] + RecordHash(kind, r)) % HASH_MOD
			end
		end
	end
	return first, counts, hashes
end

local lastDigest = 0
local digestLater -- timer: a digest asked for during the 30 s pause is sent when it ends
function B.SendDigest(force)
	local g = B.Guild(false)
	if not (Enabled() and g) then
		return false
	end
	local now = GetTime()
	if not force and now - lastDigest < 30 then
		if not digestLater then
			digestLater = C_Timer.NewTimer(30 - (now - lastDigest) + math.random() * 3, function()
				digestLater = nil
				B.SendDigest(false)
			end)
		end
		return false
	end
	if digestLater then
		digestLater:Cancel()
		digestLater = nil
	end
	lastDigest = now
	local first, counts, hashes = Counts(g)
	local parts, marks = {}, {}
	for i = 1, DAYS do
		parts[i] = B36(counts[i])
		marks[i] = B36(hashes[i])
	end
	G.Send(PREFIX, "D~" .. B36(first) .. "~" .. table.concat(parts, "."), "BULK")
	-- right after it, so whoever reads it already has my counts (older versions ignore it)
	G.Send(PREFIX, "S~" .. B36(first) .. "~" .. table.concat(marks, "."), "BULK")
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

-- The last digest of each member, for their day fingerprints that come right after it
local digests = {} -- [sender] = { start = day, counts = { n, ... }, at = GetTime() }

local function OnDigest(sender, startText, list)
	local g = B.Guild()
	local start = FromB36(startText or "")
	if not (g and start and list) then
		return
	end
	local first, mine = Counts(g)
	local theirs = { strsplit(".", list) }
	local seen = { start = start, counts = {}, at = GetTime() }
	digests[sender] = seen
	local iHaveLess = false
	for i = 1, DAYS do
		local d = start + i - 1
		local j = d - first + 1
		local their = FromB36(theirs[i] or "") or 0
		seen.counts[i] = their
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

-- Day fingerprints, after the digest: on a day with the same number of records on both sides but a
-- different fingerprint, the records differ. I send mine of that day; they will have more then,
-- and say so (see OnRecords), so I get theirs too.
local function OnHashes(sender, startText, list)
	local g = B.Guild()
	local start = FromB36(startText or "")
	local seen = digests[sender]
	if not (g and start and list and seen and seen.start == start and GetTime() - seen.at < 120) then
		return
	end
	local first, mine, myHashes = Counts(g)
	local theirs = { strsplit(".", list) }
	for i = 1, DAYS do
		local d = start + i - 1
		local j = d - first + 1
		local their = FromB36(theirs[i] or "")
		if their and j >= 1 and j <= DAYS and mine[j] > 0 and mine[j] == seen.counts[i]
			and their ~= myHashes[j] then
			SchedulePush(d)
		end
	end
end

-- Limits for history received from others: far above the real activity of a guild bank
local MAX_PER_DAY = 1500
local MAX_TOTAL = 60000

-- What each member has sent me of each day, to know whether I have records of it they lack.
-- Looked at once the messages stop arriving (a day may come in several), then forgotten.
local received = {} -- [sender .. "|" .. day] = { sender, day, count, added }
local CheckReceived = G.Debounce(8, function()
	local g = B.Guild(false)
	if not (g and Enabled()) then
		wipe(received)
		return
	end
	local first, mine = Counts(g)
	local tell = false
	for _, e in pairs(received) do
		local j = e.day - first + 1
		-- only when they gave me something new: if they hadn't, my extra records of that day are
		-- ones read with a different date, which B.Merge already takes as the same
		if e.added > 0 and j >= 1 and j <= DAYS and mine[j] > e.count then
			tell = true
		end
	end
	wipe(received)
	if tell then
		B.SendDigest(false)
	end
end)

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
	local key = sender .. "|" .. d
	local e = received[key] or { sender = sender, day = d, count = 0, added = 0 }
	received[key] = e
	e.count = e.count + #money + #items
	e.added = e.added + added
	CheckReceived()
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
	elseif kind == "S" then
		OnHashes(sender, a, b)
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
