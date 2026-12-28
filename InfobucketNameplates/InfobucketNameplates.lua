-- ##########################################################################
-- internal version 1.0.0 | 2026-12-26 | initial internal version stamp
-- InfoBucket Nameplates (standalone addon component)
-- ##########################################################################

require "unicode"
require "math"
require "string"
require "table"
require "lib/lib_InterfaceOptions"
require "./InfoBucketPlates"

local IBNP_DepOpts = {
	circles = true,
	style = "both",
	hideNames = true,
}

InterfaceOptions.NotifyOnLoaded(true)

	-- General
	InterfaceOptions.StartGroup({subtab = {"General"}, label="General"});
	InterfaceOptions.AddCheckBox({subtab = {"General"}, id="NP_ENABLED", label="Enable Nameplates", default=true, tooltip="Turns Infobucket Nameplates on or off"})
	InterfaceOptions.StopGroup({subtab = {"General"}});

	InterfaceOptions.StartGroup({subtab = {"General"}, label="Style & Layout"});
	InterfaceOptions.AddChoiceMenu({subtab = {"General"}, id="NP_PLATE_STYLE", label="Plate style", default="tenths", tooltip="Changes Healthbar Style"});
		InterfaceOptions.AddChoiceEntry({subtab = {"General"}, menuId="NP_PLATE_STYLE", label="SlimHP", val="slimhp"});
		InterfaceOptions.AddChoiceEntry({subtab = {"General"}, menuId="NP_PLATE_STYLE", label="Tenths", val="tenths"});
		InterfaceOptions.AddChoiceEntry({subtab = {"General"}, menuId="NP_PLATE_STYLE", label="Beta", val="beta"});
		InterfaceOptions.AddChoiceEntry({subtab = {"General"}, menuId="NP_PLATE_STYLE", label="Modern", val="modern"});
	InterfaceOptions.AddSlider({subtab = {"General"}, id="NP_PLATE_SCALE", label="Scale plates", default=1.5, min=.5, max=2, inc=0.01, format="%0.0f", multi=100, suffix="%"})
	InterfaceOptions.AddSlider({subtab = {"General"}, id="NP_PLATE_MOVE", label="Move plates up/down", default=160, min=160, max=320, inc=10, multi=1, suffix=""})
	InterfaceOptions.AddSlider({subtab = {"General"}, id="NP_PLATE_ALPHA", label="Plate transparency", default=1.0, min=0, max=1, inc=0.01, format="%0.0f", multi=100, suffix="%"})
	InterfaceOptions.AddSlider({subtab = {"General"}, id="NP_SHADOW_ALPHA", label="Shadow transparency", default=0.8, min=0, max=1, inc=0.01, format="%0.0f", multi=100, suffix="%"})
	-- Reset "button" (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({subtab = {"General"}, id="NP_ResetPos", label="Reset position and scale", default=false, tooltip="Tick this box to put the plate scale and the up/down position back to their defaults (150% and the original height). Click it again to untick it; every click resets."})
	InterfaceOptions.StopGroup({subtab = {"General"}});

	InterfaceOptions.StartGroup({subtab = {"Display & Text"}, label="Display & Text"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Display & Text"}, id="NP_NUMBERHP", label="HP numbers", default="enemyonly", tooltip="Adds HP numbers under the target's health bar"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_NUMBERHP", label="None", val="none"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_NUMBERHP", label="Enemy only", val="enemyonly"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_NUMBERHP", label="Everything", val="both"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Display & Text"}, id="NP_SHOW_TITLES", label="Show titles", default="sin_view_only", tooltip="Choose when to see a player's title"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_SHOW_TITLES", label="Always", val="always"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_SHOW_TITLES", label="SIN view only", val="sin_view_only"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_SHOW_TITLES", label="Never", val="never"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Display & Text"}, id="NP_SHOW_ARMYTAG", label="Show army tag", default="sin_view_only", tooltip="Choose when to see a player's army tag"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_SHOW_ARMYTAG", label="Always", val="always"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_SHOW_ARMYTAG", label="SIN view only", val="sin_view_only"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Display & Text"}, menuId="NP_SHOW_ARMYTAG", label="Never", val="never"});
	InterfaceOptions.AddCheckBox({subtab = {"Display & Text"}, id="NP_INTERESTED_PLAYERS", label="Always show player names", default=true})
	InterfaceOptions.AddCheckBox({subtab = {"Display & Text"}, id="NP_INTERESTED_SQUAD", label="Always show squad/army names", default=true})
	InterfaceOptions.AddCheckBox({subtab = {"Display & Text"}, id="NP_INTERESTED_VENDORS", label="Always show vendor names", default=false, tooltip="Show vendor names and the $ icon within the Vendors visibility range without aiming at them. Off: vendor names only show when aimed at or in SIN view."})
	InterfaceOptions.AddCheckBox({subtab = {"Display & Text"}, id="NP_HIDE_FULL_HEALTHBARS", label="Hide full health bars", default=true, tooltip="Hides the health bar of non-hostile NPCs when they are at full health"})
	InterfaceOptions.AddSlider({subtab = {"Display & Text"}, id="NP_CORPSE_FADE", label="Fade corpse delay", default=1000, min=0, max=5000, inc=1000, suffix="ms", tooltip="How long before a corpse fades, in milliseconds (1000 ms = 1 second)"})
	InterfaceOptions.StopGroup({subtab = {"Display & Text"}});

	-- Colors
	InterfaceOptions.StartGroup({subtab = {"Colors"}, label="Color modes"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Colors"}, id="NP_COLOR_SETTINGS_NAME", label="Name color mode", default="relationship", tooltip="Color to use for the Name"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Colors"}, menuId="NP_COLOR_SETTINGS_NAME", label="Use relationship color", val="relationship"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Colors"}, menuId="NP_COLOR_SETTINGS_NAME", label="Use difficulty color", val="stage"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Colors"}, id="NP_COLOR_SETTINGS_HEALTH_BAR", label="Health bar color mode", default="stage", tooltip="Color to use for the Health Bar"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Colors"}, menuId="NP_COLOR_SETTINGS_HEALTH_BAR", label="Use relationship color", val="relationship"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Colors"}, menuId="NP_COLOR_SETTINGS_HEALTH_BAR", label="Use difficulty color", val="stage"});
	InterfaceOptions.StopGroup({subtab = {"Colors"}});

	InterfaceOptions.StartGroup({subtab = {"Colors"}, label="Relationship Colors"});
	InterfaceOptions.AddColorPicker({subtab = {"Colors"}, id="NP_COLOR_PICKER_RELATIONSHIP_HOSTILE", label="Hostile", default={tint=Component.LookupColor("hostile").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Colors"}, id="NP_COLOR_PICKER_RELATIONSHIP_NEUTRAL", label="Neutral", default={tint=Component.LookupColor("neutral").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Colors"}, id="NP_COLOR_PICKER_RELATIONSHIP_NPC", label="Friendly NPC", default={tint=Component.LookupColor("npc").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Colors"}, id="NP_COLOR_PICKER_RELATIONSHIP_SQUAD", label="Squad", default={tint=Component.LookupColor("squad").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Colors"}, id="NP_COLOR_PICKER_RELATIONSHIP_FRIEND", label="Friend", default={tint=Component.LookupColor("me").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Colors"}, id="NP_COLOR_PICKER_RELATIONSHIP_ARMY", label="Army", default={tint="#FF00FF"}});
	InterfaceOptions.AddColorPicker({subtab = {"Colors"}, id="NP_COLOR_PICKER_RELATIONSHIP_STATION", label="Stations", default={tint=Component.LookupColor("me").rgb}});
	InterfaceOptions.StopGroup({subtab = {"Colors"}});

	-- Visibility & Loot
	InterfaceOptions.StartGroup({subtab = {"Visibility Range"}, label="Visibility Range"});
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_BATTLEFRAME_STATIONS", label="Battleframe Stations", default=100, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_VENDORS", label="Vendors", default=100, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_GLIDER_PADS", label="Glider Pads", default=100, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_ARES_ITEMS", label="ARES Mission Items", default=100, min=0, inc=10, max=200, suffix="m"});
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_LOOT", label="Loot", default=200, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_POWERUPS", label="Ammo/Health Stations", default=40, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_SIN_IMPRINTS", label="SIN Imprints", default=200, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_ARCPORT", label="Melding Fragment Arcfolders", default=100, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Visibility Range"}, id="NP_INC_VIS_GARAGE", label="Battleframe Garage", default=150, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.StopGroup({subtab = {"Visibility Range"}});

	InterfaceOptions.StartGroup({subtab = {"Powerups & Loot"}, label="Powerups & Loot"});
	InterfaceOptions.AddCheckBox({subtab = {"Powerups & Loot"}, id="NP_HIDE_POWERUPS", label="Hide powerups", default=false, tooltip="Hide nameplates for powerups (Ammo/Health Powerups, Damage Up!, Refresh!, Supercharge!) and Ammo/Health Stations"})

	InterfaceOptions.AddCheckBox({subtab = {"Powerups & Loot"}, id="NP_HIDE_SALVAGE", label="Hide salvage loot", default=false, tooltip="Don't show Salvage quality Loot"})
	InterfaceOptions.AddCheckBox({subtab = {"Powerups & Loot"}, id="NP_HIDE_COMMON", label="Hide common loot", default=false, tooltip="Don't show Common quality Loot"})
	InterfaceOptions.AddCheckBox({subtab = {"Powerups & Loot"}, id="NP_HIDE_UNCOMMON", label="Hide uncommon loot", default=false, tooltip="Don't show Uncommon quality Loot"})
	InterfaceOptions.AddCheckBox({subtab = {"Powerups & Loot"}, id="NP_HIDE_RARE", label="Hide rare loot", default=false, tooltip="Don't show Rare quality Loot"})
	InterfaceOptions.AddCheckBox({subtab = {"Powerups & Loot"}, id="NP_HIDE_EPIC", label="Hide epic loot", default=false, tooltip="Don't show Epic quality Loot"})
	InterfaceOptions.StopGroup({subtab = {"Powerups & Loot"}});

local NP_IDS = {
	"ENABLED", "PLATE_STYLE", "PLATE_SCALE", "PLATE_MOVE", "PLATE_ALPHA", "SHADOW_ALPHA",
	"NUMBERHP", "SHOW_TITLES", "SHOW_ARMYTAG", "INTERESTED_PLAYERS", "INTERESTED_SQUAD",
	"INTERESTED_VENDORS", "HIDE_FULL_HEALTHBARS", "CORPSE_FADE",
	"COLOR_SETTINGS_NAME", "COLOR_SETTINGS_HEALTH_BAR",
	"COLOR_PICKER_RELATIONSHIP_HOSTILE", "COLOR_PICKER_RELATIONSHIP_NEUTRAL", "COLOR_PICKER_RELATIONSHIP_NPC",
	"COLOR_PICKER_RELATIONSHIP_SQUAD", "COLOR_PICKER_RELATIONSHIP_FRIEND", "COLOR_PICKER_RELATIONSHIP_ARMY",
	"COLOR_PICKER_RELATIONSHIP_STATION",
	"INC_VIS_BATTLEFRAME_STATIONS", "INC_VIS_VENDORS", "INC_VIS_GLIDER_PADS", "INC_VIS_ARES_ITEMS",
	"INC_VIS_LOOT", "INC_VIS_POWERUPS", "INC_VIS_SIN_IMPRINTS", "INC_VIS_ARCPORT", "INC_VIS_GARAGE",
	"HIDE_POWERUPS", "HIDE_SALVAGE", "HIDE_COMMON", "HIDE_UNCOMMON", "HIDE_RARE", "HIDE_EPIC",
}
local NP_Values = {}       -- last value of each nameplate option (without the NP_ prefix)
local NP_Loaded = false    -- true after all saved options have been sent to us

local function NP_ToBool(v, default)
	if v == nil then return default end
	if v == true or v == "true" then return true end
	if v == false or v == "false" then return false end
	return default
end

-- Turns an option value into "type|value" text for the message
local function NP_Encode(id, v)
	if type(v) == "table" then
		-- colour picker: {tint = "RRGGBB", alpha = ...}; may arrive as JSON text
		return "c|" .. tostring(v.tint or "")
	end
	if type(v) == "boolean" then
		return "b|" .. tostring(v)
	end
	if type(v) == "number" then
		return "n|" .. tostring(v)
	end
	if type(v) == "string" and string.sub(id, 1, 13) == "COLOR_PICKER_" then
		local tint = v
		if jsontotable ~= nil and string.sub(v, 1, 1) == "{" then
			local t = jsontotable(v)
			if type(t) == "table" and t.tint ~= nil then
				tint = t.tint
			end
		end
		return "c|" .. tostring(tint)
	end
	return "s|" .. tostring(v)
end

local function NP_Send(id)
	local v = NP_Values[id]
	if v == nil then
		return
	end
	local msg = id .. "|" .. NP_Encode(id, v)
	IB_OnNameplateOption(msg)
end

-- Send every nameplate setting in ONE message: "SYNC|ID=type:value;ID=type:value;...".
-- InfobucketPlates applies them all and refreshes the plates only once.
-- (Before, each setting was its own message, sent twice for two name spellings,
-- and every message rebuilt all plates. That froze the game for seconds on /reloadui.)
local function NP_SendAll()
	local parts = {}
	for _, id in ipairs(NP_IDS) do
		local v = NP_Values[id]
		if v ~= nil then
			local enc = NP_Encode(id, v)
			enc = string.gsub(enc, "|", ":", 1)   -- "b|true" -> "b:true"
			table.insert(parts, id .. "=" .. enc)
		end
	end
	table.insert(parts, "DEP_CIRCLES=b:" .. tostring(IBNP_DepOpts.circles ~= false))
	table.insert(parts, "DEP_CIRCLE_STYLE=s:" .. tostring(IBNP_DepOpts.style or "both"))
	table.insert(parts, "DEP_HIDE_NAMES=b:" .. tostring(IBNP_DepOpts.hideNames ~= false))
	IB_OnNameplateOption("SYNC|" .. table.concat(parts, ";"))
end

-- Grey out nameplate options that do nothing right now (same rules PlayerPlates used)
local function NP_UpdateAvailability()
	if InterfaceOptions.DisableOption == nil then
		return
	end
	local enabled = NP_ToBool(NP_Values["ENABLED"], true)
	local hidePowerups = NP_ToBool(NP_Values["HIDE_POWERUPS"], false)
	local ids = { "PLATE_STYLE", "PLATE_ALPHA", "SHADOW_ALPHA", "SHOW_TITLES", "INTERESTED_PLAYERS",
		"INTERESTED_SQUAD", "INTERESTED_VENDORS", "INC_VIS_ARES_ITEMS", "INC_VIS_BATTLEFRAME_STATIONS",
		"INC_VIS_GLIDER_PADS", "INC_VIS_VENDORS", "INC_VIS_LOOT", "INC_VIS_ARCPORT", "INC_VIS_GARAGE", "HIDE_POWERUPS" }
	for _, id in ipairs(ids) do
		InterfaceOptions.DisableOption("NP_" .. id, not enabled)
	end
	InterfaceOptions.DisableOption("NP_INC_VIS_POWERUPS", not (enabled and not hidePowerups))
end

-- Called for every option message. Returns true if it was a nameplate option.
-- "Reset position and scale" (Style & Layout): plate scale back to 150%, up/down position back to 160.
local NP_RESET_DEFAULTS = { PLATE_SCALE = 1.5, PLATE_MOVE = 160 }
local function NP_ResetPositionAndScale()
	for key, value in pairs(NP_RESET_DEFAULTS) do
		NP_Values[key] = value
		NP_Send(key)
		-- tell the options screen, so the sliders show the defaults again (and save them)
		Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", '{"id":"NP_' .. key .. '","value":' .. tostring(value) .. '}')
	end
end

function NP_HandleOption(id, val)
	if id == "NP_ResetPos" then
		-- ignore the saved value the options send when they load
		if NP_Loaded then
			NP_ResetPositionAndScale()
		end
		return true
	end
	if id == "__LOADED" then
		NP_Loaded = true
		if IB_MarkPlatesLoaded ~= nil then IB_MarkPlatesLoaded() end
		NP_SendAll()
		NP_UpdateAvailability()
		return false
	end
	if type(id) ~= "string" or string.sub(id, 1, 3) ~= "NP_" then
		return false
	end
	local key = string.sub(id, 4)
	NP_Values[key] = val
	if NP_Loaded then
		NP_Send(key)
	end
	if key == "ENABLED" or key == "HIDE_POWERUPS" then
		NP_UpdateAvailability()
	end
	return true
end

function IB_PushNameplateSettings()
	NP_SendAll()
end

-- Receive deployable timer circles & options from InfoBucket Deployables
function IBNP_OnDepPlateTimer(args)
	if args == nil or args.id == nil then return end
	if IBPlates_SetDeployableTimer ~= nil then
		IBPlates_SetDeployableTimer(args.id, args.created, args.duration)
	end
end

function IBNP_OnDepPlateClear(args)
	if args == nil or args.id == nil then return end
	if IBPlates_ClearDeployableTimer ~= nil then
		IBPlates_ClearDeployableTimer(args.id)
	end
end

function IBNP_OnDepPlateOpt(args)
	if args == nil then return end
	if args.circles ~= nil then
		IBNP_DepOpts.circles = (args.circles == true or args.circles == "true")
		IB_OnNameplateOption("DEP_CIRCLES|b|" .. tostring(IBNP_DepOpts.circles))
	end
	if args.style ~= nil then
		local st = tostring(args.style)
		if st ~= "drain" and st ~= "solid" then st = "both" end
		IBNP_DepOpts.style = st
		IB_OnNameplateOption("DEP_CIRCLE_STYLE|s|" .. st)
	end
	WF_DepActive = true;
	if args.enabled ~= nil then
		WF_DepEnabled = (args.enabled == true or args.enabled == "true");
	end
	if args.hideNames ~= nil then
		IBNP_DepOpts.hideNames = (args.hideNames == true or args.hideNames == "true")
		IB_OnNameplateOption("DEP_HIDE_NAMES|b|" .. tostring(IBNP_DepOpts.hideNames))
	end
end

-- One-time settings migration from legacy core InfoBucket (infobucket.json)
local IBNP_MIGRATE_OPT_IDS = {
	["option-checkbox:np_enabled"] = "NP_ENABLED",
	["option-listmenu:np_plate_style"] = "NP_PLATE_STYLE",
	["option-slider:np_plate_scale"] = "NP_PLATE_SCALE",
	["option-slider:np_plate_move"] = "NP_PLATE_MOVE",
	["option-slider:np_plate_alpha"] = "NP_PLATE_ALPHA",
	["option-slider:np_shadow_alpha"] = "NP_SHADOW_ALPHA",
	["option-listmenu:np_numberhp"] = "NP_NUMBERHP",
	["option-listmenu:np_show_titles"] = "NP_SHOW_TITLES",
	["option-listmenu:np_show_armytag"] = "NP_SHOW_ARMYTAG",
	["option-checkbox:np_interested_players"] = "NP_INTERESTED_PLAYERS",
	["option-checkbox:np_interested_squad"] = "NP_INTERESTED_SQUAD",
	["option-checkbox:np_interested_vendors"] = "NP_INTERESTED_VENDORS",
	["option-checkbox:np_hide_full_healthbars"] = "NP_HIDE_FULL_HEALTHBARS",
	["option-slider:np_corpse_fade"] = "NP_CORPSE_FADE",
	["option-listmenu:np_color_settings_name"] = "NP_COLOR_SETTINGS_NAME",
	["option-listmenu:np_color_settings_health_bar"] = "NP_COLOR_SETTINGS_HEALTH_BAR",
	["option-colorpicker:np_color_picker_relationship_hostile"] = "NP_COLOR_PICKER_RELATIONSHIP_HOSTILE",
	["option-colorpicker:np_color_picker_relationship_neutral"] = "NP_COLOR_PICKER_RELATIONSHIP_NEUTRAL",
	["option-colorpicker:np_color_picker_relationship_npc"] = "NP_COLOR_PICKER_RELATIONSHIP_NPC",
	["option-colorpicker:np_color_picker_relationship_squad"] = "NP_COLOR_PICKER_RELATIONSHIP_SQUAD",
	["option-colorpicker:np_color_picker_relationship_friend"] = "NP_COLOR_PICKER_RELATIONSHIP_FRIEND",
	["option-colorpicker:np_color_picker_relationship_army"] = "NP_COLOR_PICKER_RELATIONSHIP_ARMY",
	["option-colorpicker:np_color_picker_relationship_station"] = "NP_COLOR_PICKER_RELATIONSHIP_STATION",
	["option-slider:np_inc_vis_battleframe_stations"] = "NP_INC_VIS_BATTLEFRAME_STATIONS",
	["option-slider:np_inc_vis_vendors"] = "NP_INC_VIS_VENDORS",
	["option-slider:np_inc_vis_glider_pads"] = "NP_INC_VIS_GLIDER_PADS",
	["option-slider:np_inc_vis_ares_items"] = "NP_INC_VIS_ARES_ITEMS",
	["option-slider:np_inc_vis_loot"] = "NP_INC_VIS_LOOT",
	["option-slider:np_inc_vis_powerups"] = "NP_INC_VIS_POWERUPS",
	["option-slider:np_inc_vis_sin_imprints"] = "NP_INC_VIS_SIN_IMPRINTS",
	["option-slider:np_inc_vis_arcport"] = "NP_INC_VIS_ARCPORT",
	["option-slider:np_inc_vis_garage"] = "NP_INC_VIS_GARAGE",
	["option-checkbox:np_hide_powerups"] = "NP_HIDE_POWERUPS",
	["option-checkbox:np_hide_salvage"] = "NP_HIDE_SALVAGE",
	["option-checkbox:np_hide_common"] = "NP_HIDE_COMMON",
	["option-checkbox:np_hide_uncommon"] = "NP_HIDE_UNCOMMON",
	["option-checkbox:np_hide_rare"] = "NP_HIDE_RARE",
	["option-checkbox:np_hide_epic"] = "NP_HIDE_EPIC",
}

local function IBNP_RequestMigration()
	if not Component.GetSetting("IB_MigratedFromCore") then
		Component.GenerateEvent("IB_MIGRATE_REQUEST", { section = "nameplates" })
	end
end

function IBNP_OnMigrateReady()
	IBNP_RequestMigration()
end

function IBNP_OnMigrateData(args)
	if args == nil or args.section ~= "nameplates" then return end
	if Component.GetSetting("IB_MigratedFromCore") then return end
	local data = nil
	if type(args.payload) == "string" and args.payload ~= "" and jsontotable ~= nil then
		data = jsontotable(args.payload)
	elseif type(args.payload) == "table" then
		data = args.payload
	end
	if type(data) == "table" then
		for key, val in pairs(data) do
			local lkey = string.lower(tostring(key))
			Component.SaveSetting(lkey, val)
			local optId = IBNP_MIGRATE_OPT_IDS[lkey]
			if optId ~= nil then
				Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", tostring({ id = optId, value = val }))
				NP_HandleOption(optId, val)
			end
		end
		NP_SendAll()
		NP_UpdateAvailability()
	end
	Component.SaveSetting("IB_MigratedFromCore", true)
end

function IBNP_OnComponentLoad()
	InterfaceOptions.SetCallbackFunc(function(id, val)
		NP_HandleOption(id, val)
	end, "Infobucket Nameplates")
	PP_OnComponentLoad()
	IBNP_RequestMigration()
	Component.GenerateEvent("IB_DEP_PLATE_SYNC_REQ", {})
end

function IBNP_OnPlayerReady()
	PP_OnPlayerReady()
	Component.GenerateEvent("IB_DEP_PLATE_SYNC_REQ", {})
end
