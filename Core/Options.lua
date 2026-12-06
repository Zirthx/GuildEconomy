-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Panel de opciones en Esc > Opciones > AddOns.

local _, G = ...
local L = G.L

local category

local function Register()
	if category or not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then
		return
	end
	local layout
	category, layout = Settings.RegisterVerticalLayoutCategory("Guild Economy")
	if not layout and SettingsPanel and SettingsPanel.GetLayout then
		layout = SettingsPanel:GetLayout(category)
	end
	local Checkbox = Settings.CreateCheckbox or Settings.CreateCheckBox
	local Dropdown = Settings.CreateDropdown or Settings.CreateDropDown

	local function Header(text)
		if layout and layout.AddInitializer and CreateSettingsListSectionHeaderInitializer then
			layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
		end
	end

	local function Setting(key, kind, label, onSet)
		return Settings.RegisterProxySetting(category, "GuildEconomy_" .. key, kind, label, G.DEFAULTS[key],
			function() return G.opts[key] end,
			function(v)
				G.opts[key] = v
				if onSet then
					onSet(v)
				end
			end)
	end

	local function Box(key, label, tip)
		local s = Setting(key, "boolean", label)
		if s and Checkbox then
			Checkbox(category, s, tip)
		end
	end

	local function Sound(key, label, tip)
		if not (Dropdown and Settings.CreateControlTextContainer) then
			return
		end
		local s = Setting(key, "string", label, function(v) G.PlaySound(v) end)
		Dropdown(category, s, function()
			local c = Settings.CreateControlTextContainer()
			for _, snd in ipairs(G.SOUNDS) do
				c:Add(snd[1], snd[2])
			end
			return c:GetData()
		end, tip)
	end

	Header(L["Orders"])
	Box("orderAlerts", L["Order alerts"],
		L["Chat message when someone places an order with you, or when your order is accepted, finished, declined or cancelled."])
	Box("loginAlerts", L["Login alerts"],
		L["Message when the crafter of your order, or the customer of an order you have to deliver, comes online."])
	Sound("orderSound", L["Order sound"], L["Sound for order and login alerts."])

	Header(L["Cooldowns"])
	Box("remind", L["Cooldown ready alert"],
		L["Message, on-screen text and sound when one of your cooldowns (transmute, cloth...) is ready again, also for your alts."])
	Sound("remindSound", L["Alert sound"], L["Sound when a cooldown is ready."])

	Header(L["Item tooltips"])
	Box("tooltipCrafters", L["Who crafts it"],
		L["In an item's tooltip (bags, loot, auction...), the guild members who can craft it."])
	Box("tooltipVendor", L["Who sells it"],
		L["In a material's tooltip, the price and location of the vendor that sells it."])
	Box("onlineFirst", L["Online first"], L["Lists online crafters before offline ones."])

	Header(L["Guild bank"])
	Box("bankAutoRead", L["Read the logs when opening the bank"],
		L["Every time you open the guild bank, its gold and item logs are read."])
	Box("bankShare", L["Share bank history"],
		L["Exchanges the bank history with members who use Guild Economy, to fill in what the game no longer shows."])
	Box("bankRepairsInNet", L["Subtract repairs from net"],
		L["Repairs paid by the guild count as withdrawals in each member's net balance."])
	Box("bankGroupAlts", L["Add alts to their main"],
		L["In the statistics, linked alts are added to their main character."])
	if Dropdown and Settings.CreateControlTextContainer then
		local s = Setting("bankTrustRank", "number", L["Accept shared history from"])
		Dropdown(category, s, function()
			local c = Settings.CreateControlTextContainer()
			c:Add(0, L["Guild master only"])
			c:Add(1, L["Guild master and officers (rank 2)"])
			c:Add(2, L["Ranks 1 to 3"])
			c:Add(3, L["Ranks 1 to 4"])
			c:Add(-1, L["Anyone in the guild"])
			return c:GetData()
		end, L["Bank history received from other members is only saved if they have at least this guild rank. Anyone can make up records, so keep it to people you trust. /gestatus shows who sent the records you have."])
	end

	Settings.RegisterAddOnCategory(category)
end

function G.OpenOptions()
	Register()
	if category and Settings.OpenToCategory then
		Settings.OpenToCategory(category:GetID())
	end
end

G.Listen("Loaded", function()
	local good, err = pcall(Register)
	if not good and G.debug then
		G.Print(L["Could not create the options panel: "] .. tostring(err))
	end
end)
