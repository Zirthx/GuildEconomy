-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Comandos (/ge, en ingles y sin espacios) y boton del compartimento de addons (junto al minimapa).
-- Cada comando existe de dos formas equivalentes: /georders y /ge orders.

local _, G = ...
local P, B = G.Prof, G.Bank

local COMMANDS -- se rellena abajo

local function Help()
	G.Print("v" .. G.VERSION .. " · commands:")
	for _, c in ipairs(COMMANDS) do
		print(format("%s/ge%s|r  -  %s", G.ACCENT, c.name, c.help))
	end
end

local function Status()
	local g = P.Guild()
	local members, withAddon, orders = 0, 0, 0
	for key, m in pairs(g and g.members or {}) do
		members = members + 1
		if m.addon and not P.IsMine(key) then
			withAddon = withAddon + 1
		end
	end
	for _, o in pairs(g and g.orders or {}) do
		if P.OrderActive(o) then
			orders = orders + 1
		end
	end
	local bank = B.Guild(false)
	G.Print(format("v%s · guild: %s · character: %s", G.VERSION, G.GuildName() or "none", G.Me() or "?"))
	print(format("  Professions: %d members with data, %d with Guild Economy · %d active orders", members, withAddon, orders))
	print(format("  Bank: %s records saved", bank and G.Thousands(B.Count(bank)) or "0"))
	local from = B.ReceivedBy and B.ReceivedBy() or {}
	if #from > 0 then
		local parts = {}
		for i = 1, math.min(#from, 8) do
			parts[i] = format("%s (%s)", from[i][1], G.Thousands(from[i][2]))
		end
		print("  Bank records received from: " .. table.concat(parts, ", ") .. (#from > 8 and ", ..." or ""))
	end
	print(format("  Messages: %d sent, %d received, %d queued%s", G.commStats.sent, G.commStats.received,
		G.QueuedCount(), G.MessagingLocked() and " (on hold: combat or encounter)" or ""))
end

COMMANDS = {
	{ name = "", help = "opens or closes Guild Economy", run = function() P.UI.Toggle() end },
	{ name = "large", help = "opens Guild Economy in a large window", run = function() P.UI.OpenLarge() end },
	{ name = "profs", help = "Professions page", run = function() P.UI.Toggle("profs") end },
	{ name = "orders", help = "Orders page", run = function() P.UI.Toggle("orders") end },
	{ name = "cd", help = "Cooldowns page", run = function() P.UI.Toggle("cds") end },
	{ name = "bank", help = "Bank page", run = function() P.UI.Toggle("bank") end },
	{ name = "bankread", help = "reads the bank logs (with the bank open)", run = function()
		if not B.QueryLogs() then
			G.Print("Open the guild bank to read its logs.")
		end
	end },
	{ name = "banksync", help = "compares the bank history with the guild", run = function()
		G.Print(B.SendDigest(true) and "Comparing the bank history with the guild..."
			or "Enable 'Share bank history' in the options.")
	end },
	{ name = "bankreset", help = "deletes the saved bank history of this guild", run = function()
		B.Reset()
		G.Print("Bank history of this guild deleted.")
	end },
	{ name = "sync", help = "asks the guild for its data again", run = function()
		G.Print(P.SyncNow() and "Requesting data from the guild..." or "Your guild is not known yet.")
	end },
	{ name = "status", help = "data and messages", run = Status },
	{ name = "options", help = "options", run = function() G.OpenOptions() end },
	{ name = "debug", help = "toggles debug messages", run = function()
		G.debug = not G.debug
		G.Print("Debug " .. (G.debug and "on" or "off") .. ".")
	end },
	{ name = "help", help = "this list", run = Help },
}

local byName = {}
for _, c in ipairs(COMMANDS) do
	byName[c.name] = c
	-- /ge, /gelarge, /georders...
	local id = "GUILDECONOMY" .. c.name:upper()
	_G["SLASH_" .. id .. "1"] = "/ge" .. c.name
	SlashCmdList[id] = function(msg)
		local sub = strtrim((msg or ""):lower())
		if c.name == "" and sub ~= "" then
			-- /ge orders = /georders
			local other = byName[sub]
			if other then
				return other.run()
			end
			return Help()
		end
		c.run()
	end
end

-- Compartimento de addons
function GuildEconomy_OnAddonCompartmentClick(_, button)
	if button == "RightButton" then
		G.OpenOptions()
	else
		P.UI.Toggle()
	end
end

function GuildEconomy_OnAddonCompartmentEnter(_, frame)
	GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
	GameTooltip:AddLine(G.ACCENT .. "Guild Economy|r")
	local n = P.OrdersForMeCount and P.OrdersForMeCount() or 0
	if n > 0 then
		GameTooltip:AddLine(format("%d orders waiting for your answer", n), 1, 0.4, 0.4)
	end
	GameTooltip:AddLine("Click: open. Right-click: options.", 0, 1, 0)
	GameTooltip:Show()
end

function GuildEconomy_OnAddonCompartmentLeave()
	GameTooltip:Hide()
end
