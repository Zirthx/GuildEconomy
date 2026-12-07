-- Guild Economy
-- Copyright (c) 2026 Zirthx. MIT License (see LICENSE).
--
-- Options panel in Esc > Options > AddOns. The panel is described by the SECTIONS table below and
-- built from it; every value lives in G.opts (defaults in G.DEFAULTS, Core\Init.lua).

local _, G = ...
local L = G.L

local TRUST_CHOICES = {
	{ 0, "Guild master only" },
	{ 1, "Guild master and officers (rank 2)" },
	{ 2, "Ranks 1 to 3" },
	{ 3, "Ranks 1 to 4" },
	{ -1, "Anyone in the guild" },
}

local function SoundChoices()
	local out = {}
	for _, snd in ipairs(G.SOUNDS) do
		out[#out + 1] = { snd[1], snd[2], translated = true }
	end
	return out
end

-- { title, { key, label, help, [choices = function|table, kind = "string"|"number", preview = true] } }
local SECTIONS = {
	{ "General", {
		{ "minimapButton", "Minimap button", "Shows the Guild Economy button on the edge of the minimap. Drag it to move it around." },
	} },
	{ "Orders", {
		{ "orderAlerts", "Order alerts", "Tells you in the chat about your orders: one placed with you, and yours being accepted, crafted, declined or cancelled." },
		{ "loginAlerts", "Login alerts", "Lets you know when someone you have an order with logs in: the crafter making yours, or the customer waiting for one." },
		{ "orderSound", "Order sound", "Played with the order and login alerts.", choices = SoundChoices, kind = "string", preview = true },
	} },
	{ "Cooldowns", {
		{ "remind", "Cooldown ready alert", "When a crafting cooldown of this character or of your alts ends, you get a chat line, a warning in the middle of the screen and a sound." },
		{ "remindSound", "Alert sound", "Played when a cooldown ends.", choices = SoundChoices, kind = "string", preview = true },
	} },
	{ "Item tooltips", {
		{ "tooltipCrafters", "Who crafts it", "Adds to an item's tooltip the guild members able to make it, wherever you see the item." },
		{ "tooltipVendor", "Who sells it", "Adds the vendor, zone and unit price to the tooltip of materials sold by NPCs." },
		{ "onlineFirst", "Online first", "Lists online crafters before offline ones." },
	} },
	{ "Guild bank", {
		{ "bankAutoRead", "Read the logs at every bank visit", "Every time you open the guild bank, its gold and item logs are read." },
		{ "bankShare", "Share bank history", "Exchanges the bank history with members who use Guild Economy, to fill in what the game no longer shows." },
		{ "bankRepairsInNet", "Subtract repairs from net", "Repairs paid by the guild count as withdrawals in each member's net balance." },
		{ "bankGroupAlts", "Add alts to their main", "In the statistics, linked alts are added to their main character." },
		{ "bankTrustRank", "Take bank history from", "Bank history received from other members is only saved if they have at least this guild rank. Anyone can make up records, so keep it to people you trust. /gestatus shows who sent the records you have.",
			choices = TRUST_CHOICES, kind = "number" },
	} },
}

local category

local function AddOption(api, layout, opt)
	local key = opt[1]
	local kind = opt.kind or "boolean"
	local setting = api.RegisterProxySetting(category, "GuildEconomy_" .. key, kind, L[opt[2]], G.DEFAULTS[key],
		function() return G.opts[key] end,
		function(value)
			G.opts[key] = value
			G.Notify("OptionChanged", key)
			if opt.preview then
				G.PlaySound(value) -- choosing a sound plays it
			end
		end)
	if not setting then
		return
	end
	if kind == "boolean" then
		local makeCheckbox = api.CreateCheckbox or api.CreateCheckBox
		if makeCheckbox then
			makeCheckbox(category, setting, L[opt[3]])
		end
		return
	end
	local makeDropdown = api.CreateDropdown or api.CreateDropDown
	if not (makeDropdown and api.CreateControlTextContainer) then
		return
	end
	makeDropdown(category, setting, function()
		local container = api.CreateControlTextContainer()
		local choices = type(opt.choices) == "function" and opt.choices() or opt.choices
		for _, choice in ipairs(choices) do
			container:Add(choice[1], choice.translated and choice[2] or L[choice[2]])
		end
		return container:GetData()
	end, L[opt[3]])
end

local function Register()
	local api = Settings
	if category or not (api and api.RegisterVerticalLayoutCategory and api.RegisterProxySetting) then
		return
	end
	local layout
	category, layout = api.RegisterVerticalLayoutCategory("Guild Economy")
	layout = layout or (SettingsPanel and SettingsPanel.GetLayout and SettingsPanel:GetLayout(category))
	for _, section in ipairs(SECTIONS) do
		if layout and layout.AddInitializer and CreateSettingsListSectionHeaderInitializer then
			layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L[section[1]]))
		end
		for _, opt in ipairs(section[2]) do
			AddOption(api, layout, opt)
		end
	end
	api.RegisterAddOnCategory(category)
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
