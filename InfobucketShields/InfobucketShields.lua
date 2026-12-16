do
require "unicode"
require "math";
require "string";
require "table"; 
require "clock";
require "lib/lib_Colors"
require "lib/lib_InterfaceOptions" --This one is nessassary if you addon is to have in-game options. There are several functions in here nessassary for the interface settings to interact with your addon.
require "lib/lib_StringMarkUp";
require "lib/lib_ToolTip";
require "lib/lib_MultiArt";
require "lib/lib_Callback2";
require "lib/lib_math";
end

local message;
local OnMessageOption = {}


local UI = {
	General = {
		Enabled,
		HudShow = true,
		InterfaceShow = false,
		Scope,
	},
	Player = {
		IsInVehicle = false,
		WeaponInfo,
	},
Shield = {
		Frame = Component.GetFrame("ShieldInfo"),
		HP = Component.GetWidget("ShieldLabelFrame"),
		HPmax = Component.GetWidget("ShieldLabelFrameSub"),
		Black8 = Component.GetWidget("Black8"),
		STime = Component.GetWidget("ShieldLabeltime"),
		Hide,
		Delay,
		Alt,
		Enabled,
		ShowInVehicle,
		Font,
	},
Shield2 = {
		Frame = Component.GetFrame("ShieldInfo2"),
		HPp = Component.GetWidget("Shieldp"),
		Black9 = Component.GetWidget("Black9"),
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,
		Font,
	},
DShield = {
		Frame = Component.GetFrame("DShieldInfo"),
		HP = Component.GetWidget("DShieldLabelFrame"),
		HPmax = Component.GetWidget("DShieldLabelFrameSub"),
		Black10 = Component.GetWidget("Black10"),
		SLabel = Component.GetWidget("DShieldLabel"),
		Hide,
		Delay,
		Alt,
		Enabled,
		ShowInVehicle,
		Font,
	},
DShield2 = {
		Frame = Component.GetFrame("DShieldInfo2"),
		HPp = Component.GetWidget("DShieldp"),
		Black11 = Component.GetWidget("Black11"),
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,
		Font,
	},


};
local g_thunderdome_deployable = nil
local g_thunderdome_deployable_hp = 0
local Deployable_Shield = {
	["Energy Wall"] 		= "Energy Wall",
	["Bulwark Shield"]	= "Bulwark Shield",
	["Energy Shield"]		= "Energy Shield",
	["Chosen Shield Deployable"]	= "Hacked Chosen Drone",
	["Craterdome Shield Deployable"]= "Shielded Crater",
}
local Deployable_Shield_short = {
	["Energy Wall"] 		= "Wall",
	["Bulwark Shield"]	= "Shield",
	["Energy Shield"]		= "Shield",
	["Chosen Shield Deployable"]	= "Drone",
	["Craterdome Shield Deployable"]= "Crater",
}
local settings = {
	max_shield_percent = 0.3,
	debug = false,
	show_bar = true,
	show_label = true,
	bar_color = "#FFFFFF",
	label_color = "#FFFFFF",
	auto_hide = true,
	
	show_bar_d = true,
	show_label_d = true,
	show_name_d = true,
	bar_color_d = "#FFFFFF",
	label_color_d = "#FFFFFF",
	name_color_d = "#FFFFFF",
	auto_hide_d = true,
	custom_prio = false,
	prio={
		"Thunderdome Deployable",
		"Energy Wall - Wall object",
		"Quick-Deploy Forcefield",
		"Chosen Shield Deployable",
		"Craterdome Shield Deployable",
	}
}


local Delay = 3;
local MShield = 0;
local CShield = 0;
local COLORS = {
	GREEN = Colors.Create("33ff00");
	DGREEN = Colors.Create("00B71B");
	LBLUE = Colors.Create("009EFF");
	BLUE = Colors.Create("009EFF");
	DBLUE = Colors.Create("004DFF");
	RED = Colors.Create("ff0000");
	BROWN = Colors.Create("A15300");
	YELLOW = Colors.Create("ffff00");
	WHITE = Colors.Create("ffffff");
	HOSTILE = Colors.Create("ff0000");
	NONHOSTILE = Colors.Create("F5FF54");
	HMISSIONGIVER = Colors.Create("ff0000");
	SQUADMEMBER = Colors.Create("00FFFF");
	SQUADLEADER = Colors.Create("01A9DB");
	PLAYER = Colors.Create("A9FDFF");
	NPC = Colors.Create("FFFFFF");
	FMISSIONGIVER = Colors.Create("9EFFBB");
};
	GREEN = Colors.Create("33ff00");
	DGREEN = Colors.Create("00B71B");
	YELLOW = Colors.Create("ffff00");

--#### 1.2 look: colours copied from the stock HUD
COLORS.STOCK_BLUE = Colors.Create("70A6D0");    -- the blue of "/450" in the stock ammo display
COLORS.SHIELD_BLUE = Colors.Create("9CCBF0");   -- lighter blue for the current shield value
COLORS.GREY = Colors.Create("B8B8B8");          -- small labels

-- Makes big numbers shorter so they fit: 12345 -> "12.3K", 1234567 -> "1.2M".
-- Smaller numbers keep their commas: 1100 -> "1,100". Text like "---" is left as it is.
local UseShortNumbers = true

function ShortNumber(num)
	local value = tonumber(num)
	if (value == nil) then
		return tostring(num)
	end
	if (not UseShortNumbers) then
		return commaformat(value)
	end
	local n = math.abs(value)
	if (n >= 999950000) then
		return string.format("%.1fB", value / 1000000000)
	elseif (n >= 999950) then
		return string.format("%.1fM", value / 1000000)
	elseif (n >= 10000) then
		return string.format("%.1fK", value / 1000)
	end
	return commaformat(value)
end

-- The smaller font used for secondary numbers (max shield, deployable name).
-- It follows the font picked in the options, one or two sizes smaller.
local SMALL_FONT = {
	Bold_19 = "Bold_15",
	Bold_26 = "Bold_17",
	UbuntuMedium_18 = "UbuntuMedium_12",
	UbuntuMedium_50 = "UbuntuMedium_18",
}
function SmallFont(font)
	return SMALL_FONT[font] or font
end
	


do
--Frame Options
InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.Shield.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Shield Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})
InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.Shield2.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Shield2 Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})

InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.DShield.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Deployable Shield Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})
InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.DShield2.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Deployable Shield2 Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})

--Interface Options
--These can be found in Red 5 Studios\Firefall\system\gui\lib\lib_InterfaceOptions.lua
--Using these we tell the interface options menu what options to show when the player wants to change something about the addon.
InterfaceOptions.NotifyOnDisplay(true)
InterfaceOptions.NotifyOnLoaded(true)
 
--## Shield
InterfaceOptions.StartGroup({id="ShieldEnabled", label="Show shield", checkbox = true, default=true, subtab = {"Shield"}})
InterfaceOptions.AddChoiceMenu({id="ShieldAltEnabled", label="Show", default="HPHPp", subtab = {"Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="ShieldAltEnabled", val="HP", label="Numbers", subtab = {"Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="ShieldAltEnabled", val="HPp", label="Percentage", subtab = {"Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="ShieldAltEnabled", val="HPHPp", label="Numbers and percentage", subtab = {"Shield"}})
InterfaceOptions.AddChoiceMenu({id="Shield_Font", label="Font", default="Bold_19", subtab = {"Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="Shield_Font", val="Bold_19", label="Eurostile Bold 19", subtab = {"Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="Shield_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="Shield_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Shield"}})
InterfaceOptions.AddCheckBox({id="ShieldBackGround", label="Show background", default=true, subtab = {"Shield"}})
InterfaceOptions.AddCheckBox({id="ShieldVehicle", label="Show while in a vehicle", default=true, subtab = {"Shield"}})
InterfaceOptions.StopGroup()
--## Deployable shield
InterfaceOptions.StartGroup({id="DShieldEnabled", label="Show deployable shield", checkbox = true, default=true, subtab = {"Deployable Shield"}})
InterfaceOptions.AddChoiceMenu({id="DShieldAltEnabled", label="Show", default="HPHPp", subtab = {"Deployable Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="DShieldAltEnabled", val="HP", label="Numbers", subtab = {"Deployable Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="DShieldAltEnabled", val="HPp", label="Percentage", subtab = {"Deployable Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="DShieldAltEnabled", val="HPHPp", label="Numbers and percentage", subtab = {"Deployable Shield"}})
InterfaceOptions.AddChoiceMenu({id="DShield_Font", label="Font", default="Bold_19", subtab = {"Deployable Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="DShield_Font", val="Bold_19", label="Eurostile Bold 19", subtab = {"Deployable Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="DShield_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Deployable Shield"}})
InterfaceOptions.AddChoiceEntry({menuId="DShield_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Deployable Shield"}})
InterfaceOptions.AddCheckBox({id="DShieldBackGround", label="Show background", default=true, subtab = {"Deployable Shield"}})
InterfaceOptions.AddCheckBox({id="DShieldVehicle", label="Show while in a vehicle", default=true, subtab = {"Deployable Shield"}})
InterfaceOptions.StopGroup()
--## General
InterfaceOptions.StartGroup({id="ENABLED", label="Enable InfoBucket shields", checkbox = true, default=true, subtab = {"General"}})
InterfaceOptions.AddCheckBox({id="ShortNumbers", label="Shorten big numbers (12.3K, 1.2M)", default=true, subtab = {"General"}})
InterfaceOptions.AddSlider({id="BackGroundOpacity", label="Background darkness", default=100, min = 10, max = 100, inc = 5, suffix = "%", subtab = {"General"}})
InterfaceOptions.StopGroup()
end
--#######################################
do
function OnComponentLoad() --Starter
InterfaceOptions.SetCallbackFunc(function(id, val)--These three lines are part of the in-game options. Basically any time a setting is changed it will pass those changes to the lua file, rather than make the changes itself (cause it wouldn't know wnat to do with them). So we tell it to run "OnMessage" whenever it tries to message the lua, which lets us see the args and react to them.
		OnMessage({type=id, data=val})
		end)
end
function OnMessage(args)
	local option, message = args.type, args.data
	if not ( OnMessageOption[option] ) then log("["..option.."] Not Found") return nil end
	OnMessageOption[option](message)
end
UI.Shield.UpdateVisibility =
	function (message)
		if ((not UI.General.Enabled))
		or (not UI.Shield.Enabled)
		or (UI.Player.IsInVehicle and not UI.Shield.ShowInVehicle)
		or (not UI.General.HudShow)
		or (UI.General.InterfaceShow)then
			UI.Shield2.Frame:Hide()
			UI.Shield.Frame:Hide()
		elseif (CShield == 0)then
			UI.Shield2.Frame:Hide()
			UI.Shield.Frame:Hide()
		else
			if (UI.Shield.AltEnabled == "HP" )then
				UI.Shield2.Frame:Hide()
				UI.Shield.Frame:Show()
				if (UI.Shield.ShieldBackGround == true)then
					UI.Shield.Black8:Show()
					UI.Shield2.Black9:Show()
				else
					UI.Shield.Black8:Hide()
					UI.Shield2.Black9:Hide()
				end
			elseif (UI.Shield.AltEnabled == "HPp" )then
				UI.Shield2.Frame:Show()
				UI.Shield.Frame:Hide()
				if (UI.Shield.ShieldBackGround == true)then
					UI.Shield.Black8:Show()
					UI.Shield2.Black9:Show()
				else
					UI.Shield.Black8:Hide()
					UI.Shield2.Black9:Hide()
				end
			elseif (UI.Shield.AltEnabled == "HPHPp" )then
				UI.Shield2.Frame:Show()
				UI.Shield.Frame:Show()
				if (UI.Shield.ShieldBackGround == true)then
					UI.Shield.Black8:Show()
					UI.Shield2.Black9:Show()
				else
					UI.Shield.Black8:Hide()
					UI.Shield2.Black9:Hide()
				end
			end
	end
end
UI.DShield.UpdateVisibility =
	function (message)
		if ((not UI.General.Enabled))
		or (not UI.DShield.Enabled)
		or (UI.Player.IsInVehicle and not UI.DShield.ShowInVehicle)
		or (not UI.General.HudShow)
		or (UI.General.InterfaceShow)then
			UI.DShield2.Frame:Hide()
			UI.DShield.Frame:Hide()
		elseif (g_thunderdome_deployable_hp == 0)then
			UI.DShield2.Frame:Hide()
			UI.DShield.Frame:Hide()
		else
			if (UI.DShield.AltEnabled == "HP" )then
				UI.DShield2.Frame:Hide()
				UI.DShield.Frame:Show()
				if (UI.DShield.DShieldBackGround == true)then
					UI.DShield.Black10:Show()
					UI.DShield2.Black11:Show()
				else
					UI.DShield.Black10:Hide()
					UI.DShield2.Black11:Hide()
				end
			elseif (UI.DShield.AltEnabled == "HPp" )then
				UI.DShield2.Frame:Show()
				UI.DShield.Frame:Hide()
				if (UI.DShield.DShieldBackGround == true)then
					UI.DShield.Black10:Show()
					UI.DShield2.Black11:Show()
				else
					UI.DShield.Black10:Hide()
					UI.DShield2.Black11:Hide()
				end
			
			elseif (UI.DShield.AltEnabled == "HPHPp" )then
				UI.DShield2.Frame:Show()
				UI.DShield.Frame:Show()
				if (UI.DShield.DShieldBackGround == true)then
					UI.DShield.Black10:Show()
					UI.DShield2.Black11:Show()
				else
					UI.DShield.Black10:Hide()
					UI.DShield2.Black11:Hide()
				end
			end
	end
end

	
	
UI.General.UpdateVisibility =
	function (message)
		UI.Shield.UpdateVisibility()
		UI.DShield.UpdateVisibility()
	end

--############ Inputs ####################################################


--## Enabled
OnMessageOption.ENABLED =
	function (message)
		UI.General.Enabled = (message == true)
		UI.General.UpdateVisibility()
	end	
--## Shield
OnMessageOption.ShieldEnabled =
	function (message)
		UI.Shield.Enabled = (message)
		UI.Shield.UpdateVisibility()
	end
OnMessageOption.ShieldAltEnabled =
	function (message)
		UI.Shield.AltEnabled = (message)
		UI.Shield.UpdateVisibility()
	end

OnMessageOption.ShieldVehicle =
	function (message)
		UI.Shield.ShowInVehicle = (message)
		UI.Shield.UpdateVisibility()
	end

	
OnMessageOption.ShieldHided =
	function (message)
		UI.Shield.Hide = message
		UI.Shield.UpdateVisibility()
	end

OnMessageOption.ShieldDelay =
	function (message)
		UI.Shield.Delay = message
	end
	
OnMessageOption.Shield_Font =
	function (message)
		UI.Shield.Font = message
		UI.Shield.HP:SetFont(message)
		UI.Shield.HPmax:SetFont(SmallFont(message))
		UI.Shield2.HPp:SetFont(message)
	end	
	
OnMessageOption.ShieldBackGround =
	function (message)
		UI.Shield.ShieldBackGround = message
		UI.Shield.UpdateVisibility()
	end		
	
--## Shield
OnMessageOption.DShieldEnabled =
	function (message)
		UI.DShield.Enabled = (message)
		UI.DShield.UpdateVisibility()
	end
OnMessageOption.DShieldAltEnabled =
	function (message)
		UI.DShield.AltEnabled = (message)
		UI.DShield.UpdateVisibility()
	end

OnMessageOption.DShieldVehicle =
	function (message)
		UI.DShield.ShowInVehicle = (message)
		UI.DShield.UpdateVisibility()
	end

	
OnMessageOption.DShieldHided =
	function (message)
		UI.DShield.Hide = message
		UI.DShield.UpdateVisibility()
	end

OnMessageOption.DShieldDelay =
	function (message)
		UI.DShield.Delay = message
		UI.DShield.UpdateVisibility()
	end
	
OnMessageOption.DShield_Font =
	function (message)
		UI.DShield.Font = message
		UI.DShield.HP:SetFont(message)
		UI.DShield.HPmax:SetFont(SmallFont(message))
		UI.DShield2.HPp:SetFont(message)
		UI.DShield.SLabel:SetFont(SmallFont(message))
	end	
OnMessageOption.DShieldBackGround =
	function (message)
		UI.DShield.DShieldBackGround = message
		UI.DShield.UpdateVisibility()
	end		

--## New options (settings round)
OnMessageOption.ShortNumbers =
	function (message)
		UseShortNumbers = (message == true)
		UpdateShield()
		UpdateDomeBar()
	end
OnMessageOption.BackGroundOpacity =
	function (message)
		local alpha = (tonumber(message) or 100) / 100
		UI.Shield.Black8:SetParam("alpha", alpha)
		UI.Shield2.Black9:SetParam("alpha", alpha)
		UI.DShield.Black10:SetParam("alpha", alpha)
		UI.DShield2.Black11:SetParam("alpha", alpha)
	end
		
	
--## Other
OnMessageOption.__DISPLAY =
	function (message)
		OnTookHit()
		UpdateShield()
	end

OnMessageOption.__LOADED =
	function (message)
		--Component.GenerateEvent("MY_CHAT_MESSAGE", {channel="system", text="miniBAR loaded."})
		UpdateShield()
		UpdateDomeBar()
	end
--####################################################################

--Add Comma
function commaformat(num)
   return string.format("%d", num):reverse():gsub( "(%d%d%d)" , "%1," ):reverse():gsub("^,","")
end
--end Comma
-- EVENTS

function OnPlayerReady(args)
	UI.Player.WeaponInfo = Player.GetWeaponInfo()
	if (UI.General.Enabled) then
		UI.General.HudShow = true
		UI.General.InterfaceShow = false
		UI.General.UpdateVisibility()
	end
	ClearShield();
end

function MyHudShow(args)
	if(args.reticle_scope == nil) then
		UI.General.HudShow = args.show
	end
	UI.General.UpdateVisibility()
end
--[[## Shield ##########################################################
Shield Base Code Is from 
afterfriday
http://forums.firefallthegame.com/community/threads/addon-shield-bar.4879521/


]]
function CacheGears()
		local snap = ""
		local current_loadout = Player.GetCurrentLoadout()
		for i,v in ipairs(current_loadout.modules.backpack) do
			if v.item_guid then
				snap = snap .. tostring(v.item_guid)
			end
		end
		for i,v in ipairs(current_loadout.modules.chassis) do
			if v.item_guid then
				snap = snap .. tostring(v.item_guid)
			end
		end
		if current_loadout.items.primary_weapon.item_guid then
			snap = snap .. tostring(current_loadout.items.primary_weapon.item_guid)
		end
		if current_loadout.items.secondary_weapon.item_guid then
			snap = snap .. tostring(current_loadout.items.secondary_weapon.item_guid)
		end
		return snap

end
function IsGearsChanged()
	if Player and Player.GetCurrentLoadout() then
		if not g_current_gears_snap then
			g_current_gears_snap = CacheGears()
			return true
		else
			local snap = CacheGears()
			if g_current_gears_snap == snap then
				return false
			else
				g_current_gears_snap = snap
				return true
			end
		end
	end
end	

function ClearShield()
	CShield = 0
	UI.Shield.HP:SetText("---")
	UI.Shield.HPmax:SetText("---")
	UI.Shield2.HPp:SetText("---")
end
function UpdateShieldBar_Visibility()
	if CShield == 0 then
		UI.Shield.Frame:Show(false)
		UI.Shield2.Frame:Show(false)
	else
		UI.Shield.Frame:Show(true)
		UI.Shield2.Frame:Show(true)
	end
end

function UpdateShield()
if (UI.General.Enabled and UI.Shield.Enabled) then
	local NVitals = Player.GetLifeInfo()
	local MaxH = NVitals.MaxHealth

	CShield = math.max(CShield,0);
	MShield = math.max(MShield,0);

		ratioS1 = CShield/MShield;--
		ShieldP = ratioS1*100;

	if CShield == 0 then
		str1 = "---";
		str2 = "---";
		str3 = "---";
	else
		str1 = (CShield);
		str2 = (MShield);
		str3 = math.floor(ShieldP);
		--str3 = "---";
	end
	

	UI.Shield.HP:SetText(ShortNumber(str1));
	UI.Shield.HPmax:SetText(ShortNumber(str2));
	UI.Shield2.HPp:SetText(str3.."%");
	UI.Shield.HP:SetTextColor(COLORS.SHIELD_BLUE);
	UI.Shield2.HPp:SetTextColor(COLORS.SHIELD_BLUE);
	UI.Shield.HPmax:SetTextColor(COLORS.STOCK_BLUE);
end
UpdateShieldBar_Visibility()
end
function OnTookHit(args)
if args.damage then
		if  args.type == "shield_buff" then --shield on or off
			CShield = CShield - args.damage
			MShield = MShield - args.damage
			UpdateShield();
		elseif not args.is_overheal and args.damage > 0 and CShield > 0 then --took damage
			CShield = CShield - args.damage
			UpdateShield();
		end
		
	end
	UI.General.UpdateVisibility()
end
function OnEnterZone()
	ClearShield()
end
function OnAbilitiesChanged()
	if IsGearsChanged() then
		ClearShield()
	end
end
--## Shield End
--## Shield Deploy

function OnDeployableVitalsChanged()
	if g_thunderdome_deployable then
		UpdateDomeBar()
	end
end
function OnDeployableStatusChanged()
	if g_thunderdome_deployable then
		UpdateDomeBar()
	end
end
function OnDeployableInfoChanged()
	if g_thunderdome_deployable then
		UpdateDomeBar()
	end
end

function OnRosterUpdate()
	local deployables = Player.GetActiveDeployables()
	for pr,v in ipairs(settings.prio) do
		for i=#deployables,1,-1 do
		--for i,deployable_id in ipairs(deployables) do
			local deployable = Game.GetTargetInfo(deployables[i])	
			if deployable and deployable.type == "deployable" and (
				( not settings.custom_prio and Deployable_Shield[deployable.deployableType] ) or
				( settings.custom_prio and deployable.deployableType == settings.prio[pr] )
			) then
				g_thunderdome_deployable = deployables[i]
				UpdateDomeBar()
				return
			end
		end
	end
	g_thunderdome_deployable = nil
	g_thunderdome_deployable_hp = 0
	UpdateDomeBar()
end


function UpdateDomeBar()
	if not g_thunderdome_deployable then
		g_thunderdome_deployable_hp = 0
		UI.DShield.HP:SetText("---")
		UI.DShield.HPmax:SetText("---");
		UI.DShield2.HPp:SetText("---");
		UI.DShield.SLabel:SetText("---");
		UI.DShield.HP:SetTextColor(COLORS.SHIELD_BLUE);
		UI.DShield2.HPp:SetTextColor(COLORS.SHIELD_BLUE);
		UI.DShield.HPmax:SetTextColor(COLORS.STOCK_BLUE);
		UI.DShield.SLabel:SetTextColor(COLORS.GREY);
		UI.DShield.UpdateVisibility()
		return
	end
	thunderdome_vitals = Game.GetTargetVitals(g_thunderdome_deployable)
	if (thunderdome_vitals == nil or thunderdome_vitals.Health == nil) then
		-- Deployable is gone or has no vitals: hide the deployable shield panel.
		g_thunderdome_deployable_hp = 0
		UI.DShield.UpdateVisibility()
		return
	end
	g_thunderdome_deployable_hp = thunderdome_vitals.Health
	g_thunderdome_deployable_hp_max = thunderdome_vitals.MaxHealth
	Deployable_HPp = ((g_thunderdome_deployable_hp/g_thunderdome_deployable_hp_max)*100)
	local str1,str2,str3

	if thunderdome_vitals.Health == 0 then
		str1 = "---"
		str2 = "---"
		str3 = "---"
		str4 = "---"
	else
		str1 = tostring(thunderdome_vitals.Health)
		str2 = tostring(thunderdome_vitals.MaxHealth)
		str3 = math.floor(Deployable_HPp)
		local deployable = Game.GetTargetInfo(g_thunderdome_deployable)
		if deployable ~= nil then
			str4 = Deployable_Shield_short[deployable.deployableType] or ""
		else
			str4 = ""
		end
	end


	UI.DShield.HP:SetText(ShortNumber(str1));
	UI.DShield.HPmax:SetText(ShortNumber(str2));
	UI.DShield2.HPp:SetText(str3.."%");
	UI.DShield.SLabel:SetText(str4);
	
	UI.DShield.HP:SetTextColor(COLORS.SHIELD_BLUE);
	UI.DShield2.HPp:SetTextColor(COLORS.SHIELD_BLUE);
	UI.DShield.HPmax:SetTextColor(COLORS.STOCK_BLUE);
	UI.DShield.SLabel:SetTextColor(COLORS.GREY);
	UI.DShield.UpdateVisibility()
end


--## Shield Deploy ## End





end -- end of options block


function FormatDuration(secs)
	local t = math.floor(secs)
	local str = tostring(t%60) ..'s'
	if t/60 >= 1 then
		t = math.floor(t/60)
		str = tostring(t%60)..'m'..str
		
		if t/60 >= 1 then
			t = math.floor(t/60)
			str = tostring(t%60)..'h'..str
		end
	end
	
	return str
end

--####################################################################################
function SetOptionsAvailability() --This is used for a sort of main override.
	--If in your settings you have an option to disable the entire addon then you need to have a variable for that (in this case addon_Enabled).
	--When you set the addon to be disabled the variable needs to reflect that.
	--Then, when this function is run, the UI will disable the frame itself and set each option to the opposite of addon_Enabled, which will be true if addon_Enabled is set to false (addon is disabled).
	--Then each of these functions will check if they should disable the part they are given, if they are given "true" (the opposite of what addon_Enabled would be if disabled) they will disable each part. (This will grey out that option on the interface options, not remove it from the screen, you need to do tell the system to do what yourself)
	--It works the same way for re-enabling the parts, only addon_Enabled will be true meaning each disable function will be handed false and keep or re-enable it's part.
	
	--=-- Be sure not to "disable" your Enable/Disable addon option, otherwise you'd never be able to re-enable it! --=--

	InterfaceOptions.DisableFrameMobility(UI.Shield.Frame, not UI.Shield.Enabled)

	InterfaceOptions.DisableFrameMobility(UI.Shield2.Frame, not UI.Shield2.Enabled)
	
	InterfaceOptions.DisableFrameMobility(UI.DShield.Frame, not UI.DShield.Enabled)

	InterfaceOptions.DisableFrameMobility(UI.DShield2.Frame, not UI.DShield2.Enabled)


end



