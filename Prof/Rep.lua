-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Crafter reputation: +1 each time a customer confirms they received an order (Orders.lua).
--
-- Every member keeps how many orders they have confirmed to each crafter (m.given), and only they
-- can change it: a crafter's rep is the sum of what all their customers say. Nothing is polled; a
-- list only travels when it has changed:
--   KS~date                            the date of my list, with my hello (only if I have one)
--   KQ~owner                           send me your list (asked only when the date differs)
--   K~owner~date~i~n~crafter:n,...     a list: from its owner, or passed on for an offline one
--   KD~i~n~owner:date,...              what I have (when I log in): the members online pass me
--                                      the newer lists of the ones who are offline
-- A list passed on is only taken for members of the guild who are offline, never about my own
-- characters, and only if it is newer than mine. The owner's own list always replaces it.

local _, G = ...
local P = G.Prof
local H = P.handlers

local random, tonumber = math.random, tonumber

local MAX_ENTRIES = 300      -- crafters in one list
local MAX_COUNT = 1000000
local RELAY_MAX = 40         -- lists passed on per digest received

local lastSent = {}          -- [key] = GetTime()
local function SentRecently(key, seconds)
	local now = GetTime()
	if lastSent[key] and now - lastSent[key] < seconds then
		return true
	end
	lastSent[key] = now
	return false
end

----------------------------------------------------------------------------------------------------
-- Totals
----------------------------------------------------------------------------------------------------

local totals, totalsOf -- [crafter] = rep, for the guild totalsOf

local function Changed()
	totals = nil
	G.Notify("RepChanged")
end

-- Rep of a crafter's character
function P.Rep(key)
	local g = P.Guild()
	if not (g and key) then
		return 0
	end
	if not totals or totalsOf ~= g then
		totals, totalsOf = {}, g
		for _, m in pairs(g.members) do
			for crafter, n in pairs(m.given and m.given.c or {}) do
				totals[crafter] = (totals[crafter] or 0) + n
			end
		end
	end
	return totals[key] or 0
end

----------------------------------------------------------------------------------------------------
-- Sending
----------------------------------------------------------------------------------------------------

local function SendLedger(owner)
	local m = P.Member(owner)
	local l = m and m.given
	if not (l and l.c) then
		return
	end
	local items = {}
	for crafter, n in pairs(l.c) do
		items[#items + 1] = G.Clean(crafter) .. ":" .. G.B36(n)
	end
	table.sort(items)
	if #items == 0 then
		items[1] = "-"
	end
	P.SendChunks("BULK", table.concat({ "K", G.Clean(owner), G.B36(l.s or 0) }, "~"), items)
end

-- I (the customer) confirmed an order of that crafter: +1, and my list goes out once
function P.GiveRep(crafter)
	local m = P.MyMember()
	if not (m and crafter and crafter ~= "") then
		return
	end
	local l = m.given or { s = 0, c = {} }
	m.given = l
	l.c[crafter] = (l.c[crafter] or 0) + 1
	l.s = math.max(G.Now(), (l.s or 0) + 1)
	Changed()
	SendLedger(G.Me())
end

-- the date of my list goes with my hello: the others only ask for it when theirs is different
G.Listen("HelloSent", function()
	local m = P.MyMember()
	if m and m.given then
		P.Send("NORMAL", "KS", G.B36(m.given.s or 0))
	end
end)

----------------------------------------------------------------------------------------------------
-- Asking for a list
----------------------------------------------------------------------------------------------------

local asking = {} -- [owner] = { t, done }

-- after a random wait: if another member asks first (or the list arrives), the answer reaches me too
local function Ask(owner)
	local now = GetTime()
	local a = asking[owner]
	if a and now - a.t < 60 then
		return
	end
	a = { t = now }
	asking[owner] = a
	C_Timer.After(0.5 + random() * 3, function()
		if asking[owner] == a and not a.done and G.IsOnline(owner) then
			P.Send("NORMAL", "KQ", G.Clean(owner))
		end
	end)
end

H.KS = function(sender, date)
	date = G.FromB36(date or "")
	if not date or P.IsMine(sender) then
		return
	end
	local m = P.Member(sender)
	local l = m and m.given
	if l and not l.via and l.s == date then
		return -- I already have this very list, from its owner
	end
	Ask(sender)
end

H.KQ = function(_, owner)
	owner = G.SafeName(owner)
	if not owner then
		return
	end
	if G.IsMe(owner) then
		if not SentRecently("K", 20) then
			SendLedger(owner)
		end
	elseif asking[owner] then
		asking[owner].done = true -- someone else asked: the answer reaches me too
	end
end

----------------------------------------------------------------------------------------------------
-- Passing on the lists of members who are offline
----------------------------------------------------------------------------------------------------

local relayWait = {} -- [owner] = { s, timer }

local function ScheduleRelay(owner, date, order)
	if relayWait[owner] or SentRecently("KR" .. owner, 120) then
		return
	end
	local wait = { s = date }
	wait.timer = C_Timer.NewTimer(2 + random() * 10 + order * 0.2, function()
		relayWait[owner] = nil
		if not G.IsOnline(owner) then
			SendLedger(owner)
		end
	end)
	relayWait[owner] = wait
end

local function SendDigest()
	local g = P.Guild()
	if not (P.started and g) or SentRecently("KD", 60) then
		return
	end
	local items = {}
	for key, m in pairs(g.members) do
		if m.given and not G.IsMe(key) then
			items[#items + 1] = G.Clean(key) .. ":" .. G.B36(m.given.s or 0)
		end
	end
	-- an empty digest is sent too: it means "I have nothing, send me what you have"
	if #items == 0 then
		items[1] = "-"
	end
	P.SendChunks("BULK", "KD", items)
end

H.KD = function(sender, i, n, data)
	local list = P.Assemble("KD|" .. sender, i, n, data)
	local g = P.Guild()
	if not (list and g) or SentRecently("KDfrom" .. sender, 60) then
		return
	end
	local theirs = {}
	for _, s in ipairs(list) do
		local owner, date = s:match("^(.+):([0-9a-z]+)$")
		if owner then
			theirs[owner] = G.FromB36(date) or 0
		end
	end
	local candidates = {}
	for key, m in pairs(g.members) do
		local l = m.given
		-- never about the one asking, and only members who are offline now
		if l and key ~= sender and G.roster[key] and not G.IsOnline(key) and (l.s or 0) > (theirs[key] or 0) then
			candidates[#candidates + 1] = { owner = key, s = l.s }
		end
	end
	table.sort(candidates, function(a, b) return a.s > b.s end)
	for c = 1, math.min(#candidates, RELAY_MAX) do
		ScheduleRelay(candidates[c].owner, candidates[c].s, c)
	end
end

----------------------------------------------------------------------------------------------------
-- Receiving a list
----------------------------------------------------------------------------------------------------

H.K = function(sender, owner, dateText, i, n, data)
	owner = G.SafeName(owner)
	local date = G.FromB36(dateText or "")
	if not (owner and date) then
		return
	end
	-- someone else is passing on this list (as new as mine, or newer): mine is not needed
	local wait = relayWait[owner]
	if wait and date >= wait.s then
		wait.timer:Cancel()
		relayWait[owner] = nil
		lastSent["KR" .. owner] = GetTime()
	end
	local list = P.Assemble("K|" .. sender .. "|" .. owner .. "|" .. dateText, i, n, data)
	-- my own characters: my copy is the right one. Never from the future.
	if not list or P.IsMine(owner) or date > G.Now() + 300 then
		return
	end
	local direct = sender == owner
	if not direct and (not G.roster[owner] or G.IsOnline(owner)) then
		return
	end
	local m = P.Member(owner, true)
	local l = m.given
	if l and date <= (l.s or 0) and not (direct and l.via) then
		return -- what I have is as new (or it came from the owner)
	end
	local c, count = {}, 0
	for _, s in ipairs(list) do
		local crafter, num = s:match("^(.+):([0-9a-z]+)$")
		crafter, num = G.SafeName(crafter), G.FromB36(num)
		if crafter and num and num > 0 and num <= MAX_COUNT and count < MAX_ENTRIES then
			c[crafter] = num
			count = count + 1
		end
	end
	m.given = { s = date, c = c, via = (not direct) and sender or nil }
	if direct and asking[owner] then
		asking[owner].done = true
	end
	Changed()
end

-- after logging in (once the roster is known), and on a manual sync
G.Listen("ProfStarted", function()
	C_Timer.After(20 + random() * 10, SendDigest)
end)
G.Listen("SyncRequested", function()
	C_Timer.After(4, SendDigest)
end)
