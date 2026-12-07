-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Mensajes de addon por el canal de la hermandad.
-- Cola propia con tres prioridades y limite de ritmo (el juego descarta los mensajes que superan
-- su limite). En combate, encuentros y algunas instancias el juego bloquea los mensajes de addon:
-- la cola espera y los envia despues, sin perder nada.

local _, G = ...
local L = G.L
local ok = G.ok

local RATE = 1.0     -- mensajes por segundo sostenidos
local BURST = 5      -- rafaga permitida
local MAX_LEN = 255

local queues = { ALERT = {}, NORMAL = {}, BULK = {} }
local ORDER = { "ALERT", "NORMAL", "BULK" }
local tokens, lastRefill = BURST, GetTime()
local pausedUntil = 0
local ticker

G.commStats = { sent = 0, received = 0 }

-- The game refuses addon messages in combat and, through the chat lockdown, in encounters and some
-- instances. In those moments the queue just waits.
local lockdownCheck = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown

function G.MessagingLocked()
	if InCombatLockdown() then
		return true
	end
	if not lockdownCheck then
		return false
	end
	local good, locked = pcall(lockdownCheck)
	return (good and locked) and true or false
end

function G.QueuedCount()
	local n = 0
	for _, q in pairs(queues) do
		n = n + #q
	end
	return n
end

local function Pop()
	for _, prio in ipairs(ORDER) do
		local q = queues[prio]
		if #q > 0 then
			return table.remove(q, 1), prio
		end
	end
end

local function Pump()
	if G.QueuedCount() == 0 then
		if ticker then
			ticker:Cancel()
			ticker = nil
		end
		return
	end
	if not IsInGuild() then
		for _, q in pairs(queues) do
			wipe(q)
		end
		return
	end
	local now = GetTime()
	if now < pausedUntil or G.MessagingLocked() then
		return
	end
	tokens = math.min(BURST, tokens + (now - lastRefill) * RATE)
	lastRefill = now
	while tokens >= 1 do
		local item, prio = Pop()
		if not item then
			return
		end
		local result = C_ChatInfo.SendAddonMessage(item[1], item[2], "GUILD")
		local R = Enum.SendAddonMessageResult
		if R and (result == R.AddonMessageThrottle or result == R.ChannelThrottle or result == R.GeneralError) then
			-- el juego no lo acepta ahora: vuelve al principio de su cola y esperamos
			table.insert(queues[prio], 1, item)
			pausedUntil = now + 3
			tokens = 0
			return
		end
		G.commStats.sent = G.commStats.sent + 1
		tokens = tokens - 1
	end
end

-- prio: "ALERT" (pedidos), "NORMAL" o "BULK" (listas largas)
function G.Send(prefix, msg, prio)
	if not IsInGuild() or not msg then
		return
	end
	if #msg > MAX_LEN then
		msg = msg:sub(1, MAX_LEN)
	end
	local q = queues[prio or "NORMAL"] or queues.NORMAL
	-- cap on bulk data waiting to be sent, so a large guild never ends up with an endless queue
	-- (it is requested again on the next sync)
	if q == queues.BULK and #q >= 300 then
		return
	end
	q[#q + 1] = { prefix, msg }
	if not ticker then
		ticker = C_Timer.NewTicker(0.2, Pump)
	end
end

-- Recepcion: handler(remitente, texto). Se ignoran los mensajes propios y los ilegibles.
local handlers = {}

-- Per-sender rate limit: Guild Economy itself sends about 1 message per second at most, so a
-- member going over FLOOD_MAX messages in FLOOD_WINDOW seconds is ignored for the rest of the window.
local FLOOD_MAX, FLOOD_WINDOW = 30, 10
local floodCount, floodStart = {}, {}

local function Flooding(key)
	local now = GetTime()
	if not floodStart[key] or now - floodStart[key] > FLOOD_WINDOW then
		floodStart[key], floodCount[key] = now, 0
	end
	floodCount[key] = floodCount[key] + 1
	if floodCount[key] == FLOOD_MAX + 1 and G.debug then
		G.Print(L["Too many messages from "] .. key .. L[": ignoring them for a few seconds."])
	end
	return floodCount[key] > FLOOD_MAX
end

function G.RegisterComm(prefix, handler)
	handlers[prefix] = handler
	C_ChatInfo.RegisterAddonMessagePrefix(prefix)
end

G.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
	local handler = handlers[prefix]
	if not handler or channel ~= "GUILD" then
		return
	end
	if not (ok(text) and ok(sender)) then
		return
	end
	local key = G.Key(sender)
	if not key or not G.Me() or G.IsMe(key) then
		return
	end
	if Flooding(key) then
		return
	end
	G.commStats.received = G.commStats.received + 1
	local good, err = pcall(handler, key, text)
	if not good and G.debug then
		G.Print(L["Error reading a message from "] .. key .. ": " .. tostring(err))
	end
end)

----------------------------------------------------------------------------------------------------
-- Utilidades de codificacion
----------------------------------------------------------------------------------------------------

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

function G.B36(n)
	n = math.floor(n)
	if n <= 0 then
		return "0"
	end
	local s = ""
	while n > 0 do
		local d = n % 36
		s = DIGITS:sub(d + 1, d + 1) .. s
		n = (n - d) / 36
	end
	return s
end

function G.FromB36(s)
	return s and tonumber(s, 36)
end

-- Texto libre que viaja en un campo: sin caracteres separadores
local FIELD_BREAKERS = "[~^;,=|\n\r]"

function G.Clean(s)
	local text = tostring(s or "")
	return (text:gsub(FIELD_BREAKERS, " "))
end

-- Text received from another player: no WoW escape sequences ("|" colours, textures, links), no
-- control characters or separators, and a maximum length (without cutting a UTF-8 character)
function G.Safe(s, maxLen)
	if type(s) ~= "string" then
		return ""
	end
	s = s:gsub("[%z\1-\31\127]", ""):gsub("[|~^;,=]", "")
	s = strtrim(s)
	maxLen = maxLen or 64
	if #s > maxLen then
		s = s:sub(1, maxLen)
		-- drop a trailing incomplete UTF-8 sequence
		while #s > 0 and s:byte(#s) >= 0x80 and s:byte(#s) < 0xC0 do
			s = s:sub(1, -2)
		end
		if #s > 0 and s:byte(#s) >= 0xC0 then
			s = s:sub(1, -2)
		end
	end
	return s
end

-- Character name received from another player ("First Last" in WoW Forever): letters (also
-- accented), spaces and apostrophes only. Returns nil for anything else.
function G.SafeName(s)
	s = G.Safe(s, 48)
	if s == "" or s:find("[^%a '\128-\255]") then
		return nil
	end
	return s
end
