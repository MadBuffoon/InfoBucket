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
Health = {
		Frame = Component.GetFrame("HealthInfo"),
		HP = Component.GetWidget("HPLabelFrame"),
		HPmax = Component.GetWidget("HPLabelFrameSub"),
		Black1 = Component.GetWidget("Black1"),
		Hide,
		Delay,
		Alt,
		Enabled,
		ShowInVehicle,
		Font,
	},
Health2 = {
		Frame = Component.GetFrame("HealthInfo2"),
		HPp = Component.GetWidget("HPp"),
		Black6 = Component.GetWidget("Black6"),
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,
		Font,
	},
Ammo = {
		Frame = Component.GetFrame("AmmoInfo"),
		Clip = Component.GetWidget("AMMOLabelFrame"),
		Ammo = Component.GetWidget("AMMOLabelFrameSub"),
		ClipBar = Component.GetWidget("ClipBar"),
		AmmoBar = Component.GetWidget("AmmoBar"),
		Black2 = Component.GetWidget("Black2"),
		Black7 = Component.GetWidget("Black7"),
		Black8 = Component.GetWidget("Black8"),
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,
		UsesAmmo = true,
		Font,
	},
Energy = {
		Frame = Component.GetFrame("EnergyInfo"),
		Text = Component.GetWidget("EnergyLabelFrame"),
		Black5 = Component.GetWidget("Black5"),
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,
		Font,

	},
Target = {
		Frame = Component.GetFrame("TargetInfo"),
		Title = Component.GetWidget("TargetTitle"),
		Name = Component.GetWidget("TargetName"),
		Level = Component.GetWidget("TargetLevel"),
		HP = Component.GetWidget("Targethp"),
		HPmax = Component.GetWidget("TargethpMax"),
		HPp = Component.GetWidget("TargethpP"),
		HPbar = Component.GetWidget("TargethpPBar"),
		Black3 = Component.GetWidget("Black3"),
		Black4 = Component.GetWidget("Black4"),
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,
		Font,
	},



};


local Delay = 3;
local entityId
local Target
local Vitals
local Health
local Ammo
local Energy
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
	ELITELEVEL = Colors.Create("8000FF");
};
	GREEN = Colors.Create("33ff00");
	DGREEN = Colors.Create("00B71B");
	YELLOW = Colors.Create("ffff00");

--#### 1.2 look: colours copied from the stock HUD
COLORS.STOCK_BLUE = Colors.Create("70A6D0");   -- the blue of "/450" in the stock ammo display
COLORS.STOCK_GREEN = Colors.Create("5AE332");  -- the green of the stock health bar
COLORS.LOW_YELLOW = Colors.Create("FFE033");   -- health / ammo getting low
COLORS.LOW_ORANGE = Colors.Create("FF9A2E");   -- health / ammo low
COLORS.LOW_RED = Colors.Create("FF4040");      -- health / ammo very low (stock "damage" colour)
COLORS.GREY = Colors.Create("B8B8B8");         -- small title / level text

-- Colour for a health value: white while healthy, then yellow, orange and red as it drops.
function HealthTextColor(ratio)
	if (ratio >= 0.6) then
		return COLORS.WHITE;
	elseif (ratio >= 0.3) then
		return COLORS.LOW_YELLOW;
	elseif (ratio >= 0.15) then
		return COLORS.LOW_ORANGE;
	end
	return COLORS.LOW_RED;
end

-- Colour for the target health bar: green, then yellow, orange and red.
function HealthBarColor(ratio)
	if (ratio >= 0.6) then
		return COLORS.STOCK_GREEN;
	elseif (ratio >= 0.3) then
		return COLORS.LOW_YELLOW;
	elseif (ratio >= 0.15) then
		return COLORS.LOW_ORANGE;
	end
	return COLORS.LOW_RED;
end

-- Colour for ammo: normal colour while there is plenty, then orange and red when low.
function AmmoTextColor(ratio, normal)
	if (ratio > 0.3) then
		return normal;
	elseif (ratio > 0.15) then
		return COLORS.LOW_ORANGE;
	end
	return COLORS.LOW_RED;
end

-- Makes big numbers shorter so they fit: 12345 -> "12.3K", 1234567 -> "1.2M".
-- Smaller numbers keep their commas: 1100 -> "1,100".
function ShortNumber(num)
	num = tonumber(num)
	if (num == nil) then
		return ""
	end
	local n = math.abs(num)
	if (n >= 999950000) then
		return string.format("%.1fB", num / 1000000000)
	elseif (n >= 999950) then
		return string.format("%.1fM", num / 1000000)
	elseif (n >= 10000) then
		return string.format("%.1fK", num / 1000)
	end
	return commaformat(num)
end

-- The smaller font used for secondary numbers (max health, reserve ammo).
-- It follows the font picked in the options, one or two sizes smaller.
local SMALL_FONT = {
	Bold_17 = "Bold_13",
	Bold_19 = "Bold_15",
	Bold_26 = "Bold_17",
	Demi_17 = "Demi_12",
	UbuntuMedium_18 = "UbuntuMedium_12",
	UbuntuMedium_50 = "UbuntuMedium_18",
}
function SmallFont(font)
	return SMALL_FONT[font] or font
end
	


do
--Frame Options

InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.Health.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Health Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})
InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.Health2.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Health2 Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})
InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.Ammo.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Ammo Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})
InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.Target.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Target Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})
InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.Energy.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Energy Info", --Should be fairly obvious.
	scalable = true, --So we want to let players make the frame bigger/smaller?
})


--Interface Options
--These can be found in Red 5 Studios\Firefall\system\gui\lib\lib_InterfaceOptions.lua
--Using these we tell the interface options menu what options to show when the player wants to change something about the addon.
InterfaceOptions.NotifyOnDisplay(true)
InterfaceOptions.NotifyOnLoaded(true)
 
--## Health
InterfaceOptions.StartGroup({id="HealthEnabled", label="Enable Health Display", checkbox = true, default=true, subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthHided", label="Enable Fade When Full", default=true , subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthDelay", label="Delay before Fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthVehicle", label="Enable When In Vehicle", default=true , subtab = {"Health"}})
InterfaceOptions.AddChoiceMenu({id="Health_Font", label="Font Options", default="Bold_19", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="Health_Font", val="Bold_19", label="Eurostile Bold 19", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="Health_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="Health_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="Health_Font", val="UbuntuMedium_50", label="Ubuntu Medium 50 (Huge)", subtab = {"Health"}})
InterfaceOptions.AddChoiceMenu({id="HealthAltEnabled", label="Health display format", default="Health", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="HealthAltEnabled", val="HP", label="Numbers", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="HealthAltEnabled", val="HPp", label="Percentage", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="HealthAltEnabled", val="HPHPp", label="Both", subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthBackGround", label="Enable Back Ground", default=true , subtab = {"Health"}})
InterfaceOptions.StopGroup()
--## Ammo
InterfaceOptions.StartGroup({id="AmmoEnabled", label="Enable Ammo Display", checkbox = true, default=true, subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoHide", label="Enable Fade When Full", default=true, subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="DelayTimeAmmo", label="Delay before Fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoVehicle", label="Enable When In Vehicle", default=true , subtab = {"Ammo"}})
InterfaceOptions.AddChoiceMenu({id="Ammo_Font", label="Font Options", default="Bold_17", subtab = {"Ammo"}})
InterfaceOptions.AddChoiceEntry({menuId="Ammo_Font", val="Bold_17", label="Eurostile Bold 17", subtab = {"Ammo"}})
InterfaceOptions.AddChoiceEntry({menuId="Ammo_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Ammo"}})
InterfaceOptions.AddChoiceEntry({menuId="Ammo_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Ammo"}})
InterfaceOptions.AddChoiceEntry({menuId="Ammo_Font", val="UbuntuMedium_50", label="Ubuntu Medium 50 (Huge)", subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoBackGround", label="Enable Back Ground", default=true , subtab = {"Ammo"}})
InterfaceOptions.StopGroup()
--## Energy
InterfaceOptions.StartGroup({id="EnergyEnabled", label="Enable Energy Display", checkbox = true, default=true, subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyHide", label="Enable Fade When Full", default=true, subtab = {"Energy"}})
InterfaceOptions.AddSlider({id="EnergyDelay", label="Delay before Fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyVehicle", label="Enable When In Vehicle", default=true, subtab = {"Energy"}})
InterfaceOptions.AddChoiceMenu({id="Energy_Font", label="Font Options", default="Bold_19", subtab = {"Energy"}})
InterfaceOptions.AddChoiceEntry({menuId="Energy_Font", val="Bold_19", label="Eurostile Bold 19", subtab = {"Energy"}})
InterfaceOptions.AddChoiceEntry({menuId="Energy_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Energy"}})
InterfaceOptions.AddChoiceEntry({menuId="Energy_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Energy"}})
InterfaceOptions.AddChoiceEntry({menuId="Energy_Font", val="UbuntuMedium_50", label="Ubuntu Medium 50 (Huge)", subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyBackGround", label="Enable Back Ground", default=true , subtab = {"Energy"}})
InterfaceOptions.StopGroup()
--## Target
InterfaceOptions.StartGroup({id="TargetEnabled", label="Enable Target Display", checkbox = true, default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetHide", label="Enable Fade When Lost Target", default=true, subtab = {"Target"}})
InterfaceOptions.AddSlider({id="TargetDelay", label="Delay before Fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetVehicle", label="Enable When In Vehicle", default=false, subtab = {"Target"}})
InterfaceOptions.AddChoiceMenu({id="Target_Font", label="Font Options", default="Bold_19", subtab = {"Target"}})
InterfaceOptions.AddChoiceEntry({menuId="Target_Font", val="Bold_19", label="Eurostile Bold 19", subtab = {"Target"}})-- Bold_19 
InterfaceOptions.AddChoiceEntry({menuId="Target_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Target"}})-- UbuntuMedium_18 
InterfaceOptions.AddChoiceEntry({menuId="Target_Font", val="Bold_17", label="Eurostile Bold 26", subtab = {"Target"}})-- Bold_26 
InterfaceOptions.AddChoiceEntry({menuId="Target_Font", val="Demi_17", label="Ubuntu Medium 50 (Huge)", subtab = {"Target"}})-- UbuntuMedium_50 
InterfaceOptions.AddCheckBox({id="TargetBackGround", label="Enable Back Ground", default=true , subtab = {"Target"}})

InterfaceOptions.AddCheckBox({id="TargetHostile", label="Enable Target Hostile", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetNonHostile", label="Enable Target Hostile Non-Damageable Target", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetMissionGiver", label="Enable Target Hostile MissionGiver", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetSquad", label="Enable Target Squad", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetPLAYER", label="Enable Target Players", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetFriendlyNPC", label="Enable Target Friendly NPC", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetFriendlyMissionGiver", label="Enable Target Friendly MissionGiver", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetOther", label="Enable Target Other", default=true, subtab = {"Target"}})

InterfaceOptions.StopGroup()


InterfaceOptions.AddCheckBox({id="ENABLED", label="ENABLED addon", default=true, subtab = {"Disable Addon"}})
end
--#######################################
do
function OnComponentLoad() --Starter
	-- Start with target window hidden (no target yet)
	if UI.Target and UI.Target.Frame then
		UI.Target.Frame:SetParam("alpha", 0)
	end
InterfaceOptions.SetCallbackFunc(function(id, val)--These three lines are part of the in-game options. Basically any time a setting is changed it will pass those changes to the lua file, rather than make the changes itself (cause it wouldn't know wnat to do with them). So we tell it to run "OnMessage" whenever it tries to message the lua, which lets us see the args and react to them.
		OnMessage({type=id, data=val})
		end)
end
function OnMessage(args)
	local option, message = args.type, args.data
	if not ( OnMessageOption[option] ) then log("["..option.."] Not Found") return nil end
	OnMessageOption[option](message)
end
UI.Health.UpdateVisibility =
	function (message)
		if ((not UI.General.Enabled))
		or (not UI.Health.Enabled)
		or (UI.Player.IsInVehicle and not UI.Health.ShowInVehicle)
		or (not UI.General.HudShow)
		or (UI.General.InterfaceShow) then
			UI.Health2.Frame:Hide()
			UI.Health.Frame:Hide()
		else
			if (UI.Health.AltEnabled == "HP" )then
				UI.Health2.Frame:Hide()
				UI.Health.Frame:Show()
				if (UI.Health.HealthBackGround == true)then
					UI.Health.Black1:Show()
					UI.Health2.Black6:Show()
				else
					UI.Health.Black1:Hide()
					UI.Health2.Black6:Hide()
				end
			elseif (UI.Health.AltEnabled == "HPp" )then
				UI.Health2.Frame:Show()
				UI.Health.Frame:Hide()
				if (UI.Health.HealthBackGround == true)then
					UI.Health.Black1:Show()
					UI.Health2.Black6:Show()
				else
					UI.Health.Black1:Hide()
					UI.Health2.Black6:Hide()
				end
			elseif (UI.Health.AltEnabled == "HPHPp" )then
				UI.Health2.Frame:Show()
				UI.Health.Frame:Show()
				if (UI.Health.HealthBackGround == true)then
					UI.Health.Black1:Show()
					UI.Health2.Black6:Show()
				else
					UI.Health.Black1:Hide()
					UI.Health2.Black6:Hide()
				end
			end
	end
end

UI.Ammo.UpdateVisibility = 
	function (message)
		if ((not UI.General.Enabled))
		or (not UI.Ammo.Enabled)
		or (UI.Player.IsInVehicle and not UI.Ammo.ShowInVehicle)
		or (not UI.General.HudShow)
		or (UI.General.InterfaceShow) then
			UI.Ammo.Frame:Hide()
		else
			UI.Ammo.Frame:Show()
			if (UI.Ammo.AmmoBackGround == true)then
					UI.Ammo.Black2:Show()
					UI.Ammo.Black7:Show()
					UI.Ammo.Black8:Show()
				else
					UI.Ammo.Black2:Hide()
					UI.Ammo.Black7:Hide()
					UI.Ammo.Black8:Hide()
				end
		end
	end

UI.Energy.UpdateVisibility =
	function (message)
		if ((not UI.General.Enabled))
		or (not UI.Energy.Enabled)
		or (UI.Player.IsInVehicle and not UI.Energy.ShowInVehicle)
		or (not UI.General.HudShow)
		or (UI.General.InterfaceShow) then
			UI.Energy.Frame:Hide()
		else
			UI.Energy.Frame:Show()
			if (UI.Energy.EnergyBackGround == true)then
					UI.Energy.Black5:Show()
				else
					UI.Energy.Black5:Hide()
				end
		end
	end

UI.Target.UpdateVisibility =
	function (message)
		if ((not UI.General.Enabled))
		or (not UI.Target.Enabled)
		or (UI.Player.IsInVehicle and not UI.Target.ShowInVehicle)
		or (not UI.General.HudShow)
		or (UI.General.InterfaceShow) then
			UI.Target.Frame:Hide()
		else
			UI.Target.Frame:Show()
				if (UI.Target.TargetBackGround == true)then
					UI.Target.Black3:Show()
					UI.Target.Black4:Show()
				else
					UI.Target.Black3:Hide()
					UI.Target.Black4:Hide()
				end
		end
	end

	
	
UI.General.UpdateVisibility =
	function (message)
		UI.Ammo.UpdateVisibility()
		UI.Health.UpdateVisibility()
		UI.Energy.UpdateVisibility()
		UI.Target.UpdateVisibility()
	end

--############ Inputs ####################################################


--## Enabled
OnMessageOption.ENABLED =
	function (message)
		UI.General.Enabled = (message == true)
		UI.General.UpdateVisibility()
	end	
	
	
--## Health
OnMessageOption.HealthEnabled =
	function (message)
		UI.Health.Enabled = (message)
		UI.Health.UpdateVisibility()
	end
OnMessageOption.HealthAltEnabled =
	function (message)
		UI.Health.AltEnabled = (message)
		UI.Health.UpdateVisibility()
	end

OnMessageOption.HealthVehicle =
	function (message)
		UI.Health.ShowInVehicle = (message)
		UI.Health.UpdateVisibility()
	end

	
OnMessageOption.HealthHided =
	function (message)
		UI.Health.Hide = message
		UI.Health.UpdateVisibility()
	end

OnMessageOption.HealthDelay =
	function (message)
		UI.Health.Delay = message
	end
	
OnMessageOption.Health_Font =
	function (message)
		UI.Health.Font = message
		UI.Health.HP:SetFont(message)
		UI.Health.HPmax:SetFont(SmallFont(message))
		UI.Health2.HPp:SetFont(message)
	end	
OnMessageOption.HealthBackGround =
	function (message)
		UI.Health.HealthBackGround = message
		UI.Health.UpdateVisibility()
	end	
	
	
--## Ammo	
OnMessageOption.AmmoEnabled =
	function (message)
		UI.Ammo.Enabled = (message)
		UI.Ammo.UpdateVisibility()
	end

OnMessageOption.AmmoVehicle =
	function (message)
		UI.Ammo.ShowInVehicle = (message)
		UI.Ammo.UpdateVisibility()
	end

OnMessageOption.AmmoHide =
	function (message)
		UI.Ammo.Hide = message
		UI.Ammo.UpdateVisibility()
	end

OnMessageOption.AmmoDelay =
	function (message)
		UI.Ammo.Delay = message
		UI.Ammo.UpdateVisibility()
	end
OnMessageOption.Ammo_Font =
	function (message)
		UI.Ammo.Font = message
		UI.Ammo.Clip:SetFont(message)
		UI.Ammo.Ammo:SetFont(SmallFont(message))
		UI.Ammo.UpdateVisibility()
	end
OnMessageOption.AmmoBackGround =
	function (message)
		UI.Ammo.AmmoBackGround = message
		UI.Ammo.UpdateVisibility()
	end		
	
	
--## Energy
OnMessageOption.EnergyEnabled =
	function (message)
		UI.Energy.Enabled = (message)
		UI.Energy.UpdateVisibility()
	end

OnMessageOption.EnergyVehicle =
	function (message)
		UI.Energy.ShowInVehicle = (message)
		UI.Energy.UpdateVisibility()
	end
	
OnMessageOption.EnergyHide =
	function (message)
		UI.Energy.Hide = message
		UI.Energy.UpdateVisibility()
	end

OnMessageOption.EnergyDelay =
	function (message)
		UI.Energy.Delay = message
		UI.Energy.UpdateVisibility()
	end
OnMessageOption.Energy_Font =
	function (message)
		UI.Energy.Font = message
		UI.Energy.Text:SetFont(message)
	UI.Energy.UpdateVisibility()
	end
	
OnMessageOption.EnergyBackGround =
	function (message)
		UI.Energy.EnergyBackGround = message
		UI.Energy.UpdateVisibility()
	end
--## Target
OnMessageOption.TargetEnabled =
	function (message)
		UI.Target.Enabled = (message)
		UI.Target.UpdateVisibility()
	end

OnMessageOption.TargetVehicle =
	function (message)
		UI.Target.ShowInVehicle = (message)
		UI.Target.UpdateVisibility()
	end
	
OnMessageOption.TargetHide =
	function (message)
		UI.Target.Hide = message
		UI.Target.UpdateVisibility()
	end

OnMessageOption.TargetDelay =
	function (message)
		UI.Target.Delay = message
		UI.Target.UpdateVisibility()
end
OnMessageOption.Target_Font =
	function (message)
		UI.Target.Font = message
		UI.Target.Name:SetFont(message)
		UI.Target.Level:SetFont(SmallFont(message))
		UI.Target.HP:SetFont(message)
		UI.Target.HPmax:SetFont(SmallFont(message))
		UI.Target.HPp:SetFont(message)
		
		if message == "Bold_19" then
			UI.Target.Title:SetFont("UbuntuBold_13")
		elseif message == "UbuntuMedium_18" then
			UI.Target.Title:SetFont("UbuntuMedium_14")
		elseif message == "Bold_26" then
			UI.Target.Title:SetFont("Bold_15")
		elseif message == "UbuntuMedium_50" then
			UI.Target.Title:SetFont("UbuntuMedium_18")
		end
		UI.Target.UpdateVisibility()
	end

OnMessageOption.TargetBackGround =
	function (message)
		UI.Target.TargetBackGround = message
		UI.Target.UpdateVisibility()
	end

OnMessageOption.TargetHostile =
	function (message)
		TargetHostile = message
	end
OnMessageOption.TargetNonHostile =
	function (message)
		TargetNonHostile = message
	end
OnMessageOption.TargetMissionGiver =
	function (message)
		UI.Target.TargetMissionGiver = message  
	end
OnMessageOption.TargetSquad =
	function (message)
		TargetSquad = message  
	end
OnMessageOption.TargetPLAYER =
	function (message)
		TargetPLAYER = message
	end
OnMessageOption.TargetFriendlyNPC =
	function (message)
		TargetFriendlyNPC = message
	end
OnMessageOption.TargetFriendlyMissionGiver =
	function (message)
		TargetFriendlyMissionGiver = message
	end
OnMessageOption.TargetOther =
	function (message)
		TargetOther = message
	end
	
--## Other
OnMessageOption.__DISPLAY =
	function (message)
		OnWeaponChange()
		OnHealthChange()
		OnEnergyChange()
		OnUIEntityFocus()
		TargetMain()
	end

OnMessageOption.__LOADED =
	function (message)
		--Component.GenerateEvent("MY_CHAT_MESSAGE", {channel="system", text="miniBAR loaded."})
		OnWeaponChange()
		OnHealthChange()
		OnEnergyChange()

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
end

function MyHudShow(args)
	if(args.reticle_scope == nil) then
		UI.General.HudShow = args.show
	end
	UI.General.UpdateVisibility()
end

function OnWeaponChange()
	if (UI.General.Enabled and UI.Ammo.Enabled) then
		UI.Player.WeaponInfo = Player.GetWeaponInfo()
		if (UI.Player.WeaponInfo == nil) then
			UI.Ammo.UsesAmmo = false
			return
		else
			UI.Ammo.UsesAmmo = true
		end
		if (UI.Player.WeaponInfo.AmmoPerBurst > 0) then
			OnWeaponStateChange()
		end
	end
end
--########## Weapon Stuff ##########
function OnWeaponStateChange(args)
	if (UI.General.Enabled and UI.Ammo.Enabled and UI.Ammo.UsesAmmo) then
		local weaponState = Player.GetWeaponState();
		local weaponInfo = Player.GetWeaponInfo();

	
	if (weaponInfo and weaponInfo.MaxAmmo and weaponInfo.ClipSize and weaponState) then
		if (weaponInfo.AmmoPerBurst < 1) then
			UI.Ammo.Clip:SetTextColor(COLORS.WHITE);
			UI.Ammo.Clip:SetText(commaformat(""));
			UI.Ammo.Ammo:SetText(commaformat(""));
			UI.Ammo.Ammo:SetTextColor(COLORS.STOCK_BLUE);
			
		else
			UI.Ammo.Clip:SetText(commaformat(unicode.format("%03d", weaponState.Clip)));


			local ammoText = "";
			local ammoRatio = 1.0;
			local clipRatio = weaponState.Clip/weaponInfo.ClipSize;
			if (weaponState.Ammo == math.huge) then 
				ammoText = Component.LookupText("INFINITY_SYMBOL");
				ammoRatio = 0;
				UI.Ammo.Ammo:SetTextColor(COLORS.STOCK_BLUE);
			else
				ammoText = unicode.format("%03d", weaponState.Ammo);
				ammoRatio = weaponState.Ammo/weaponInfo.MaxAmmo;
				UI.Ammo.Ammo:SetTextColor(AmmoTextColor(ammoRatio, COLORS.STOCK_BLUE));
			end
			UI.Ammo.Clip:SetTextColor(AmmoTextColor(clipRatio, COLORS.WHITE));
			
			
			UI.Ammo.Ammo:SetText(ammoText);
			
			--local AmmoBar = (UI.Ammo.Frame:GetChild("AmmoBar"));
			--local ClipBar = (UI.Ammo.Frame:GetChild("ClipBar"));
			
			
			clipbarcolor = AmmoTextColor(clipRatio, COLORS.WHITE):toRGB();
			ammobar3 = math.floor(clipRatio*76);
			fill_bar = math.min(76, (ammobar3));
			UI.Ammo.ClipBar:MaskMoveTo("bottom:_; height:"..fill_bar.."%", dur, 0, "ease-in");
			UI.Ammo.ClipBar:ParamTo("tint",clipbarcolor,0.5,0);
			
			
			if (weaponState.Ammo == math.huge) then
				ammobarcolor = COLORS.STOCK_BLUE:toRGB();
			else
				ammobarcolor = AmmoTextColor(ammoRatio, COLORS.STOCK_BLUE):toRGB();
			end
			ammobar2 = math.floor(ammoRatio*76);
			fill_bar = math.min(76, (ammobar2));
			UI.Ammo.AmmoBar:MaskMoveTo("bottom:_; height:"..fill_bar.."%", dur, 0, "ease-in");
			UI.Ammo.AmmoBar:ParamTo("tint",ammobarcolor,0.5,0);
		
		
		end
	end	
	if (UI.Ammo.Hide == true) then
		amount2 = (weaponState.Clip/weaponInfo.ClipSize)*100;
		if (weaponState.Ammo == math.huge) then
			amount3 = 100
		else
			amount3 = (weaponState.Ammo/weaponInfo.MaxAmmo)*100;
		end

		if amount2 >= 99.9 then
			UI.Ammo.Frame:ParamTo("alpha", 0, 1, UI.Ammo.Delay)
		else
			UI.Ammo.Frame:ParamTo("alpha", 1, 0.01, 0)
		end
		if amount3 <= 15.0 then
			UI.Ammo.Frame:ParamTo("alpha", 1, 0.01, 0)
		end
	else
		UI.Ammo.Frame:ParamTo("alpha", 1, 0.01, 0)
	end
end
end
function ColorFromamoPercent(ratio)
	return Colors.Mix(COLORS.RED, COLORS.YELLOW, ratio);
end
function ColorFromClipPercent(ratio)
	return Colors.Mix(COLORS.RED, COLORS.YELLOW, ratio);
end
--########## Weapon Stuff ### END #######
function OnSeatChange(args)
	if (Player.GetAttachmentId()) then
		UI.Player.IsInVehicle = true
	else 
		UI.Player.IsInVehicle = false
	end
	UI.General.UpdateVisibility()
end
--##### Health
function OnHealthChange(args)
	if (UI.General.Enabled and UI.Health.Enabled) then
	
		player_health = Player.GetLifeInfo();
		local ratio = 0;


		if (player_health.MaxHealth) then
			ratio = player_health.Health / player_health.MaxHealth;
		end
		
		hpp = math.floor(ratio*100)
		UI.Health2.HPp:SetTextColor(HealthTextColor(ratio):toRGB());
		UI.Health2.HPp:SetText(tostring(hpp.."%"));

		-- shade hp text
		UI.Health.HP:SetText(ShortNumber(player_health.Health));
		UI.Health.HP:SetTextColor(HealthTextColor(ratio):toRGB());
		--Max Health
		UI.Health.HPmax:SetText(ShortNumber(player_health.MaxHealth));
		UI.Health.HPmax:SetTextColor(COLORS.STOCK_BLUE);

	if (UI.Health.Hide == true) then
		amount1 = (player_health.Health/player_health.MaxHealth)*100;
		if amount1 >= 99.9 then
			UI.Health.Frame:ParamTo("alpha", 0, 1, UI.Health.Delay)
			UI.Health2.Frame:ParamTo("alpha", 0, 1, UI.Health.Delay)
		else
			UI.Health.Frame:ParamTo("alpha", 1, 0.01, 0)
			UI.Health2.Frame:ParamTo("alpha", 1, 0.01, 0)

		end
	else
		UI.Health.Frame:ParamTo("alpha", 1, 0.01, 0)
		UI.Health2.Frame:ParamTo("alpha", 1, 0.01, 0)
	end
end
end
--Color Health
local HP_LERP_BEGIN = -0.01;
local HP_LERP_END = .7;

function ColorFromHealthPercent(ratio)
	if (ratio <= HP_LERP_BEGIN) then
		return COLORS.GREEN;
	elseif (ratio >= HP_LERP_END) then
		return COLORS.GREEN;
	else
		-- lerp between GREEN and RED when HP_LERP_BEGIN < ratio < HP_LERP_END
		local lerpRatio = (((ratio - HP_LERP_END) / (HP_LERP_BEGIN -  HP_LERP_END))+0.3);
		return Colors.Mix(COLORS.GREEN, COLORS.RED, lerpRatio); -- poopy red->green lerp
	end
end
--Color Health End
--#### Health End
--#### Energy
function ColorFromEnergyPercent(ratio)
	return Colors.Mix(COLORS.RED, COLORS.BLUE, ratio);
end
function OnEnergyChange(args)
	if (UI.General.Enabled and UI.Energy.Enabled) then
	local CurrentEnergy, MaxEnergy, RateEnergy = Player.GetEnergy();
	energyp = math.floor((CurrentEnergy/MaxEnergy)*100)
	ratio = CurrentEnergy/MaxEnergy
	UI.Energy.Text:SetText((energyp).."%");
	if (energyp <= 0) then
		UI.Energy.Text:SetTextColor(COLORS.LOW_RED);
	else
		UI.Energy.Text:SetTextColor(COLORS.WHITE);
	end
	if (UI.Energy.Hide == true) then
		if (energyp >= 99) then
			UI.Energy.Frame:ParamTo("alpha", 0, 1, UI.Energy.Delay)
		else	
			UI.Energy.Frame:ParamTo("alpha", 1, 0.01, 0)
		end
	else
		UI.Energy.Frame:ParamTo("alpha", 1, 0.01, 0)
	end
end
end
--#### Energy end
--#### Target

	
		


function OnUIEntityFocus(args)
	TargetMain(args)
end

function OnEntityVitalsChanged(args)
	if (args.entityId) == TentityId then
		TargetMain(args)
	end
end

function TargetMain(args)
	if (UI.General.Enabled and UI.Target.Enabled) then
	    local Temp_TentityId = args.entityId
		local Temp_Target = nil
		if Temp_TentityId then
			Temp_Target = Game.GetTargetInfo(Temp_TentityId)
		end
		local hasValidTarget = Temp_Target and Temp_Target.name and Temp_Target.type and not args.no_focus
		if hasValidTarget then
			local target = Temp_Target
			TentityId = Temp_TentityId
			Vitals = Game.GetTargetVitals(TentityId)

			if (Vitals == nil or Vitals.Health == 0) then
				-- No valid vitals / target has no health -- hide the window
				UI.Target.Title:SetText("")
				UI.Target.Level:SetText("")
				UI.Target.HP:SetText("")
				UI.Target.HPmax:SetText("")
				UI.Target.Name:SetText("")
				UI.Target.HPp:SetText("")
				UI.Target.HPbar:MaskMoveTo("left:_; width:0%", 0, 0, "ease-in")
				if (UI.Target.Hide == true) then
					UI.Target.Frame:ParamTo("alpha", 0, 1, UI.Target.Delay)
				else
					UI.Target.Frame:SetParam("alpha", 0)
				end
			else
				-- Valid target with vitals -- show and update
				UI.Target.Frame:SetParam("alpha", 1)
				if (target.damageable == true and target.hostile == true) then --Hostile Damageable Target
					UI.Target.Name:SetTextColor(COLORS.HOSTILE)
					if (TargetHostile == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				elseif (target.damageable == false and target.hostile == true) then --Hostile Non-Damageable Target
					UI.Target.Name:SetTextColor(COLORS.NONHOSTILE)
					if (TargetNonHostile == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				elseif (target.hostile == true and target.missionGiver == true) then --Hostile MissionGiver
					UI.Target.Name:SetTextColor(COLORS.HMISSIONGIVER)
					if (TargetMissionGiver == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				elseif (target.hostile == false and target.squad_member == true) then --Squad Member
					UI.Target.Name:SetTextColor(COLORS.SQUADMEMBER)
					if (TargetSquad == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				elseif (target.hostile == false and target.squad_leader == true) then --Squad Leader
					UI.Target.Name:SetTextColor(COLORS.SQUADLEADER)
					if (TargetSquad == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				elseif (target.hostile == false and target.squad_member == false and target.squad_leader == false and target.isNpc == false) then --Friendly Non-Squad Member/Leader Non-NPC
					UI.Target.Name:SetTextColor(COLORS.PLAYER)
					if (TargetPLAYER == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				elseif (target.hostile == false and target.isNpc == true) then --Friendly NPC
					UI.Target.Name:SetTextColor(COLORS.NPC)
					if (TargetFriendlyNPC == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				elseif (target.hostile == false and target.missionGiver == true) then --Friendly MissionGiver
					UI.Target.Name:SetTextColor(COLORS.FMISSIONGIVER)
					if (TargetFriendlyMissionGiver == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				else --Everything Else Not Included Above
					UI.Target.Name:SetTextColor(COLORS.WHITE)
					if (TargetOther == false) then
						UI.Target.Frame:SetParam("alpha", 0)
					end
				end
				local ratioT = 0
				if (Vitals.MaxHealth) then
					ratioT = Vitals.Health / Vitals.MaxHealth
				end
				local target_level
				if target.battleframeMaxLevel then
					target_level = target.elite_level
					UI.Target.Level:SetTextColor(COLORS.ELITELEVEL)
				else
					target_level = target.level
					UI.Target.Level:SetTextColor(COLORS.GREY)
				end
				UI.Target.Name:SetText(target.name)
				UI.Target.Level:SetText(target_level)
				UI.Target.HP:SetTextColor(HealthTextColor(ratioT))
				UI.Target.HPmax:SetTextColor(COLORS.STOCK_BLUE)
				UI.Target.HP:SetText(ShortNumber(Vitals.Health))
				UI.Target.HPmax:SetText("/"..ShortNumber(Vitals.MaxHealth))
				local hpammountp = math.floor(ratioT*100)
				UI.Target.HPp:SetText((hpammountp).."%")
				UI.Target.HPp:SetTextColor(HealthTextColor(ratioT))
				local thpbarcolor = (HealthBarColor(ratioT):toRGB())
				UI.Target.HPbar:ParamTo("tint", thpbarcolor, 0.5, 0)
				local hpammountpbar = math.floor(ratioT*92)
				local fill_pct = math.min(92, (hpammountpbar))
				UI.Target.HPbar:MaskMoveTo("left:_; width:"..fill_pct.."%", dur or 0, 0, "ease-in")
				if (target.title ~= nil) then
					UI.Target.Title:SetText(tostring(target.title))
				else
					UI.Target.Title:SetText("")
				end
			end
		else
			-- No target / lost focus -- hide the window
			if (UI.Target.Hide == true) then
				UI.Target.Frame:ParamTo("alpha", 0, 1, UI.Target.Delay)
			else
				UI.Target.Frame:SetParam("alpha", 0)
			end
		end
	end
end
HP_LERP_BEGIN_BAR = 0.0
HP_LERP_END_BAR = 0.9
function TbarColorFromHealthPercent(ratioT)
	if (ratioT <= HP_LERP_BEGIN_BAR) then
		return COLORS.GREEN;
	elseif (ratioT >= HP_LERP_END_BAR) then
		return COLORS.GREEN;
	else
		-- lerp between GREEN and RED when HP_LERP_BEGIN < ratio < HP_LERP_END
		local lerpRatio = (((ratioT - HP_LERP_END) / (HP_LERP_BEGIN -  HP_LERP_END))+0.3);
		return Colors.Mix(COLORS.GREEN, COLORS.RED, lerpRatio); -- poopy red->green lerp
	end
end
function TColorFromHealthPercent(ratioT)
	if (ratioT <= HP_LERP_BEGIN) then
		return COLORS.GREEN;
	elseif (ratioT >= HP_LERP_END) then
		return COLORS.GREEN;
	else
		-- lerp between GREEN and RED when HP_LERP_BEGIN < ratio < HP_LERP_END
		local lerpRatio = (((ratioT - HP_LERP_END) / (HP_LERP_BEGIN -  HP_LERP_END))+0.3);
		return Colors.Mix(COLORS.GREEN, COLORS.RED, lerpRatio); -- poopy red->green lerp
	end
end
--#### Target end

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
	InterfaceOptions.DisableFrameMobility(UI.Health.Frame, not UI.Health.Enabled)

	InterfaceOptions.DisableFrameMobility(UI.Health2.Frame, not UI.Health2.Enabled)

	InterfaceOptions.DisableFrameMobility(UI.Ammo.Frame, not UI.Ammo.Enabled)

	InterfaceOptions.DisableFrameMobility(UI.Energy.Frame, not UI.Energy.Enabled)

	InterfaceOptions.DisableFrameMobility(UI.Target.Frame, not UI.Target.Enabled)

end



