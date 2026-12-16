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
local LastHealthArgs = nil
local LastWeaponArgs = nil
local LastEnergyArgs = nil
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

--#### 1.2 look: colours copied from the stock HUD
COLORS.STOCK_BLUE = Colors.Create("70A6D0");   -- the blue of "/450" in the stock ammo display
COLORS.STOCK_GREEN = Colors.Create("5AE332");  -- the green of the stock health bar
COLORS.LOW_YELLOW = Colors.Create("FFE033");   -- health / ammo getting low
COLORS.LOW_ORANGE = Colors.Create("FF9A2E");   -- health / ammo low
COLORS.LOW_RED = Colors.Create("FF4040");      -- health / ammo very low (stock "damage" colour)
COLORS.GREY = Colors.Create("B8B8B8");         -- small title / level text

-- Warning levels from the options (percent). Defaults give the approved 1.2 look.
local Warn = {
	HealthYellow = 60,
	HealthOrange = 30,
	HealthRed = 15,
	AmmoOrange = 30,
	AmmoRed = 15,
}
local UseShortNumbers = true

-- Colour for a health value: white while healthy, then yellow, orange and red as it drops.
function HealthTextColor(ratio)
	local pct = ratio * 100
	if (pct >= Warn.HealthYellow) then
		return COLORS.WHITE;
	elseif (pct >= Warn.HealthOrange) then
		return COLORS.LOW_YELLOW;
	elseif (pct >= Warn.HealthRed) then
		return COLORS.LOW_ORANGE;
	end
	return COLORS.LOW_RED;
end

-- Colour for the target health bar: green, then yellow, orange and red.
function HealthBarColor(ratio)
	local pct = ratio * 100
	if (pct >= Warn.HealthYellow) then
		return COLORS.STOCK_GREEN;
	elseif (pct >= Warn.HealthOrange) then
		return COLORS.LOW_YELLOW;
	elseif (pct >= Warn.HealthRed) then
		return COLORS.LOW_ORANGE;
	end
	return COLORS.LOW_RED;
end

-- Colour for ammo: normal colour while there is plenty, then orange and red when low.
function AmmoTextColor(ratio, normal)
	local pct = ratio * 100
	if (pct > Warn.AmmoOrange) then
		return normal;
	elseif (pct > Warn.AmmoRed) then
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
	if (not UseShortNumbers) then
		return commaformat(num)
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

-- Rough width of one character, as a part of the font size.
-- Used to shorten long target names and titles with "..." so they are cut
-- at the end instead of being clipped on both sides.
local CHAR_WIDTH = {
	[" "] = 0.36, ["."] = 0.36, ["-"] = 0.30, ["'"] = 0.24, [","] = 0.30,
	i = 0.27, j = 0.25, l = 0.30, f = 0.40, t = 0.48, r = 0.50,
	m = 0.93, w = 0.84, I = 0.32, M = 1.05, W = 1.10, N = 0.87,
}
local function CharWidth(ch)
	if CHAR_WIDTH[ch] then
		return CHAR_WIDTH[ch]
	end
	if string.match(ch, "%u") then
		return 0.74   -- capital letters
	end
	if string.match(ch, "%d") then
		return 0.72
	end
	return 0.59       -- small letters and anything else
end

local FONT_SIZE = {
	Bold_17 = 17, Bold_19 = 19, Bold_26 = 26, Bold_15 = 15, Bold_13 = 13,
	Demi_17 = 17, Demi_12 = 12,
	UbuntuMedium_18 = 18, UbuntuMedium_14 = 14, UbuntuMedium_12 = 12,
	UbuntuBold_13 = 13,
}
function FontSize(font)
	return FONT_SIZE[font] or 19
end

function TextWidth(text, font)
	local size = FontSize(font)
	local width = 0
	for n = 1, unicode.len(text) do
		local ch = unicode.sub(text, n, n)
		width = width + CharWidth(ch)
	end
	return width * size
end

-- Cuts text at the end and adds "..." if it is wider than maxWidth.
function FitText(text, font, maxWidth)
	text = tostring(text or "")
	if TextWidth(text, font) <= maxWidth then
		return text
	end
	local len = unicode.len(text)
	while len > 1 do
		len = len - 1
		local short = unicode.sub(text, 1, len) .. "..."
		if TextWidth(short, font) <= maxWidth then
			return short
		end
	end
	return "..."
end

-- Widths (in pixels, at normal frame size) of the target name and title boxes.
TARGET_NAME_WIDTH = 320 * 0.92
TARGET_TITLE_WIDTH = 320 * 0.66
local LastTargetName = ""
local LastTargetTitle = ""

-- Title font chosen for each target font (same as the font option does).
local TITLE_FONT = {
	Bold_19 = "UbuntuBold_13",
	UbuntuMedium_18 = "UbuntuMedium_14",
	Bold_26 = "Bold_15",
	Bold_17 = "UbuntuBold_13",
	Demi_17 = "UbuntuBold_13",
}
function TitleFont(font)
	return TITLE_FONT[font] or "UbuntuBold_13"
end

function RefreshTargetText()
	UI.Target.Name:SetText(FitText(LastTargetName, UI.Target.Font or "Bold_19", TARGET_NAME_WIDTH))
	UI.Target.Title:SetText(FitText(LastTargetTitle, TitleFont(UI.Target.Font or "Bold_19"), TARGET_TITLE_WIDTH))
end

-- Background darkness from the options (100 = the approved 1.2 look).
function ApplyBackgroundOpacity(percent)
	local alpha = (tonumber(percent) or 100) / 100
	UI.Health.Black1:SetParam("alpha", alpha)
	UI.Health2.Black6:SetParam("alpha", alpha)
	UI.Ammo.Black2:SetParam("alpha", alpha)
	UI.Ammo.Black7:SetParam("alpha", alpha)
	UI.Ammo.Black8:SetParam("alpha", alpha)
	UI.Energy.Black5:SetParam("alpha", alpha)
	UI.Target.Black3:SetParam("alpha", alpha)
	UI.Target.Black4:SetParam("alpha", alpha)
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
InterfaceOptions.StartGroup({id="HealthEnabled", label="Show health", checkbox = true, default=true, subtab = {"Health"}})
InterfaceOptions.AddChoiceMenu({id="HealthAltEnabled", label="Show", default="HP", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="HealthAltEnabled", val="HP", label="Numbers", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="HealthAltEnabled", val="HPp", label="Percentage", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="HealthAltEnabled", val="HPHPp", label="Numbers and percentage", subtab = {"Health"}})
InterfaceOptions.AddChoiceMenu({id="Health_Font", label="Font", default="Bold_19", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="Health_Font", val="Bold_19", label="Eurostile Bold 19", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="Health_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Health"}})
InterfaceOptions.AddChoiceEntry({menuId="Health_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthBackGround", label="Show background", default=true, subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthHided", label="Fade out when health is full", default=true, subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthVehicle", label="Show while in a vehicle", default=true, subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnYellow", label="Turn yellow below", default=60, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnOrange", label="Turn orange below", default=30, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnRed", label="Turn red below", default=15, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
InterfaceOptions.StopGroup()
--## Ammo
InterfaceOptions.StartGroup({id="AmmoEnabled", label="Show ammo", checkbox = true, default=true, subtab = {"Ammo"}})
InterfaceOptions.AddChoiceMenu({id="Ammo_Font", label="Font", default="Bold_17", subtab = {"Ammo"}})
InterfaceOptions.AddChoiceEntry({menuId="Ammo_Font", val="Bold_17", label="Eurostile Bold 17", subtab = {"Ammo"}})
InterfaceOptions.AddChoiceEntry({menuId="Ammo_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Ammo"}})
InterfaceOptions.AddChoiceEntry({menuId="Ammo_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoBackGround", label="Show background", default=true, subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoHide", label="Fade out when ammo is full", default=true, subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="DelayTimeAmmo", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoVehicle", label="Show while in a vehicle", default=true, subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="AmmoWarnOrange", label="Turn orange below", default=30, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="AmmoWarnRed", label="Turn red below", default=15, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Ammo"}})
InterfaceOptions.StopGroup()
--## Energy
InterfaceOptions.StartGroup({id="EnergyEnabled", label="Show energy", checkbox = true, default=true, subtab = {"Energy"}})
InterfaceOptions.AddChoiceMenu({id="Energy_Font", label="Font", default="Bold_19", subtab = {"Energy"}})
InterfaceOptions.AddChoiceEntry({menuId="Energy_Font", val="Bold_19", label="Eurostile Bold 19", subtab = {"Energy"}})
InterfaceOptions.AddChoiceEntry({menuId="Energy_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Energy"}})
InterfaceOptions.AddChoiceEntry({menuId="Energy_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyBackGround", label="Show background", default=true, subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyHide", label="Fade out when energy is full", default=true, subtab = {"Energy"}})
InterfaceOptions.AddSlider({id="EnergyDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyVehicle", label="Show while in a vehicle", default=true, subtab = {"Energy"}})
InterfaceOptions.StopGroup()
--## Target
InterfaceOptions.StartGroup({id="TargetEnabled", label="Show target info", checkbox = true, default=true, subtab = {"Target"}})
InterfaceOptions.AddChoiceMenu({id="Target_Font", label="Font", default="Bold_19", subtab = {"Target"}})
InterfaceOptions.AddChoiceEntry({menuId="Target_Font", val="Bold_19", label="Eurostile Bold 19", subtab = {"Target"}})
InterfaceOptions.AddChoiceEntry({menuId="Target_Font", val="UbuntuMedium_18", label="Ubuntu Medium 18", subtab = {"Target"}})
InterfaceOptions.AddChoiceEntry({menuId="Target_Font", val="Bold_26", label="Eurostile Bold 26", subtab = {"Target"}})
-- Old saved value from before 1.2 (the entry used to be labelled "Eurostile Bold 26" but used Bold_17).
-- Kept so that saved choice still loads; it looks the same as Eurostile Bold 19.
InterfaceOptions.AddChoiceEntry({menuId="Target_Font", val="Bold_17", label="Eurostile Bold 17", subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetBackGround", label="Show background", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetHide", label="Fade out when there is no target", default=true, subtab = {"Target"}})
InterfaceOptions.AddSlider({id="TargetDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Target"}})
InterfaceOptions.AddSlider({id="TargetHold", label="Keep last target (seconds)", default=3, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetVehicle", label="Show while in a vehicle", default=false, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetHostile", label="Show hostile targets", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetNonHostile", label="Show hostile targets you can't damage", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetMissionGiver", label="Show hostile mission givers", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetSquad", label="Show squad members", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetPLAYER", label="Show other players", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetFriendlyNPC", label="Show friendly NPCs", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetFriendlyMissionGiver", label="Show friendly mission givers", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetOther", label="Show other targets", default=true, subtab = {"Target"}})
InterfaceOptions.StopGroup()
--## General
InterfaceOptions.StartGroup({id="ENABLED", label="Enable InfoBucket", checkbox = true, default=true, subtab = {"General"}})
InterfaceOptions.AddCheckBox({id="ShortNumbers", label="Shorten big numbers (12.3K, 1.2M)", default=true, subtab = {"General"}})
InterfaceOptions.AddSlider({id="BackGroundOpacity", label="Background darkness", default=100, min = 10, max = 100, inc = 5, suffix = "%", subtab = {"General"}})
InterfaceOptions.StopGroup()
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
-- The ammo delay slider is registered as "DelayTimeAmmo" (old id kept so saved settings still load).
OnMessageOption.DelayTimeAmmo = OnMessageOption.AmmoDelay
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
OnMessageOption.TargetHold =
	function (message)
		TargetHoldSeconds = tonumber(message) or 3
	end
OnMessageOption.Target_Font =
	function (message)
		UI.Target.Font = message
		UI.Target.Name:SetFont(message)
		UI.Target.Level:SetFont(SmallFont(message))
		UI.Target.HP:SetFont(message)
		UI.Target.HPmax:SetFont(SmallFont(message))
		UI.Target.HPp:SetFont(message)
		
		UI.Target.Title:SetFont(TitleFont(message))
		RefreshTargetText()
		UI.Target.UpdateVisibility()
	end

--## New options (settings round)
local function RefreshAll()
	if LastHealthArgs ~= nil then OnHealthChange(LastHealthArgs) end
	if LastWeaponArgs ~= nil then OnWeaponChange(LastWeaponArgs) end
	if LastEnergyArgs ~= nil then OnEnergyChange(LastEnergyArgs) end
	if TentityId ~= nil then TargetMain({entityId = TentityId}) end
end
OnMessageOption.HealthWarnYellow =
	function (message)
		Warn.HealthYellow = tonumber(message) or 60
		RefreshAll()
	end
OnMessageOption.HealthWarnOrange =
	function (message)
		Warn.HealthOrange = tonumber(message) or 30
		RefreshAll()
	end
OnMessageOption.HealthWarnRed =
	function (message)
		Warn.HealthRed = tonumber(message) or 15
		RefreshAll()
	end
OnMessageOption.AmmoWarnOrange =
	function (message)
		Warn.AmmoOrange = tonumber(message) or 30
		RefreshAll()
	end
OnMessageOption.AmmoWarnRed =
	function (message)
		Warn.AmmoRed = tonumber(message) or 15
		RefreshAll()
	end
OnMessageOption.ShortNumbers =
	function (message)
		UseShortNumbers = (message == true)
		RefreshAll()
	end
OnMessageOption.BackGroundOpacity =
	function (message)
		ApplyBackgroundOpacity(message)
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
			UI.Ammo.Clip:SetText(ShortNumber(weaponState.Clip));


			local ammoText = "";
			local ammoRatio = 1.0;
			local clipRatio = weaponState.Clip/weaponInfo.ClipSize;
			if (weaponState.Ammo == math.huge) then 
				ammoText = Component.LookupText("INFINITY_SYMBOL");
				ammoRatio = 0;
				UI.Ammo.Ammo:SetTextColor(COLORS.STOCK_BLUE);
			else
				ammoText = ShortNumber(weaponState.Ammo);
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

-- Hides the whole target frame (backing, bar and text).
-- With "Fade out when there is no target" on, it fades out over the delay,
-- otherwise it hides straight away. It never fades in an empty panel.
local TargetFrameShown = false
-- "Keep last target (seconds)" option. 0 = hide right away.
local TargetHoldSeconds = 3
-- While holding the last target, the timer below is running.
local TargetHolding = false
-- Goes up every time the hold starts or is cancelled, so an old timer can't
-- hide a target that was picked after it started.
local TargetHoldToken = 0
local TargetHoldTimer = nil

function CancelTargetHold()
	TargetHoldToken = TargetHoldToken + 1
	TargetHolding = false
	if TargetHoldTimer ~= nil then
		TargetHoldTimer:Cancel()
	end
end

function HideTargetFrame()
	CancelTargetHold()
	LastTargetName = ""
	LastTargetTitle = ""
	UI.Target.Name:SetText("")
	UI.Target.Title:SetText("")
	UI.Target.Level:SetText("")
	UI.Target.HP:SetText("")
	UI.Target.HPmax:SetText("")
	UI.Target.HPp:SetText("")
	UI.Target.HPbar:MaskMoveTo("left:_; width:0%", 0, 0, "ease-in")
	if (UI.Target.Hide == true and TargetFrameShown) then
		UI.Target.Frame:ParamTo("alpha", 1, 0, tonumber(UI.Target.Delay) or 1)
	else
		UI.Target.Frame:SetParam("alpha", 0)
	end
	TargetFrameShown = false
	TentityId = nil
end

-- Called when the hold time is over.
function OnTargetHoldDone(token)
	if token ~= TargetHoldToken or not TargetHolding then
		return -- an old timer: a new target came in or the hold was cancelled
	end
	TargetHolding = false
	HideTargetFrame()
end

-- The target was lost (or has no name). Keep showing the last valid target
-- for the hold time, then hide it. If nothing is showing, stay hidden.
function LoseTarget()
	if TargetHolding then
		return -- already holding: don't restart or extend the hold
	end
	if (TargetFrameShown and TargetHoldSeconds > 0) then
		TargetHoldToken = TargetHoldToken + 1
		TargetHolding = true
		if TargetHoldTimer == nil then
			TargetHoldTimer = Callback2.Create()
		end
		local token = TargetHoldToken
		TargetHoldTimer:Bind(function () OnTargetHoldDone(token) end)
		TargetHoldTimer:Schedule(TargetHoldSeconds)
		-- The held target is no longer the live target.
		TentityId = nil
	else
		HideTargetFrame()
	end
end

-- True if the name is missing, empty or only spaces.
function IsBlankName(name)
	if name == nil then
		return true
	end
	local text = tostring(name)
	return string.match(text, "^%s*$") ~= nil
end

-- Shows a target's health numbers and bar.
function ShowTargetHealth(Vitals)
	local ratioT = 0
	if (Vitals.MaxHealth and Vitals.MaxHealth > 0) then
		ratioT = Vitals.Health / Vitals.MaxHealth
	end
	if ratioT < 0 then ratioT = 0 end
	UI.Target.HP:SetTextColor(HealthTextColor(ratioT))
	UI.Target.HPmax:SetTextColor(COLORS.STOCK_BLUE)
	UI.Target.HP:SetText(ShortNumber(Vitals.Health))
	UI.Target.HPmax:SetText("/"..ShortNumber(Vitals.MaxHealth))
	local hpammountp = math.floor(ratioT*100)
	UI.Target.HPp:SetText((hpammountp).."%")
	UI.Target.HPp:SetTextColor(HealthTextColor(ratioT))
	local thpbarcolor = (HealthBarColor(ratioT):toRGB())
	UI.Target.HPbar:ParamTo("tint", thpbarcolor, 0.5, 0)
	local fill_pct = math.min(92, math.floor(ratioT*92))
	UI.Target.HPbar:MaskMoveTo("left:_; width:"..fill_pct.."%", dur or 0, 0, "ease-in")
end

function OnEntityVitalsChanged(args)
	if args ~= nil and TentityId ~= nil and (args.entityId) == TentityId then
		TargetMain(args)
	end
end

function TargetMain(args)
	if not (UI.General.Enabled and UI.Target.Enabled) then
		return
	end
	-- The options screen and some events call this with no target data.
	local Temp_TentityId
	if (args == nil) then
		-- Called with no data (options screen): re-check the current target, if any.
		args = {}
		if TargetHolding then
			return -- keep showing the held last target
		end
		Temp_TentityId = TentityId
	else
		Temp_TentityId = args.entityId
	end
	local Temp_Target = nil
	if Temp_TentityId then
		Temp_Target = Game.GetTargetInfo(Temp_TentityId)
	end
	local hasValidTarget = Temp_Target and Temp_Target.type and not args.no_focus and not IsBlankName(Temp_Target.name)
	if not hasValidTarget then
		-- No target / lost focus / target gone / target has no name
		LoseTarget()
		return
	end

	local target = Temp_Target
	local Vitals = Game.GetTargetVitals(Temp_TentityId)

	-- Work out the name colour and whether this kind of target is filtered out.
	local filtered = false
	if (target.damageable == true and target.hostile == true) then --Hostile Damageable Target
		UI.Target.Name:SetTextColor(COLORS.HOSTILE)
		filtered = (TargetHostile == false)
	elseif (target.damageable == false and target.hostile == true) then --Hostile Non-Damageable Target
		UI.Target.Name:SetTextColor(COLORS.NONHOSTILE)
		filtered = (TargetNonHostile == false)
	elseif (target.hostile == true and target.missionGiver == true) then --Hostile MissionGiver
		UI.Target.Name:SetTextColor(COLORS.HMISSIONGIVER)
		filtered = (UI.Target.TargetMissionGiver == false)
	elseif (target.hostile == false and target.squad_member == true) then --Squad Member
		UI.Target.Name:SetTextColor(COLORS.SQUADMEMBER)
		filtered = (TargetSquad == false)
	elseif (target.hostile == false and target.squad_leader == true) then --Squad Leader
		UI.Target.Name:SetTextColor(COLORS.SQUADLEADER)
		filtered = (TargetSquad == false)
	elseif (target.hostile == false and target.squad_member == false and target.squad_leader == false and target.isNpc == false) then --Friendly Non-Squad Member/Leader Non-NPC
		UI.Target.Name:SetTextColor(COLORS.PLAYER)
		filtered = (TargetPLAYER == false)
	elseif (target.hostile == false and target.isNpc == true) then --Friendly NPC
		UI.Target.Name:SetTextColor(COLORS.NPC)
		filtered = (TargetFriendlyNPC == false)
	elseif (target.hostile == false and target.missionGiver == true) then --Friendly MissionGiver
		UI.Target.Name:SetTextColor(COLORS.FMISSIONGIVER)
		filtered = (TargetFriendlyMissionGiver == false)
	else --Everything Else Not Included Above
		UI.Target.Name:SetTextColor(COLORS.WHITE)
		filtered = (TargetOther == false)
	end
	if filtered then
		-- Filtered-out target types hide as before (no hold).
		HideTargetFrame()
		return
	end

	if (Vitals == nil or Vitals.Health == nil or Vitals.Health <= 0) then
		-- Target has no health (dead or despawned).
		if (TargetHolding) then
			return -- already holding the last target
		end
		if (TargetFrameShown and TentityId == Temp_TentityId and Vitals ~= nil and Vitals.Health ~= nil) then
			-- The target we were showing died: show it at 0 while it is held.
			ShowTargetHealth(Vitals)
		end
		LoseTarget()
		return
	end

	-- Valid target with vitals -- show and update
	CancelTargetHold()
	TentityId = Temp_TentityId
	TargetFrameShown = true
	UI.Target.Frame:SetParam("alpha", 1)
	local target_level
	if target.battleframeMaxLevel then
		target_level = target.elite_level
		UI.Target.Level:SetTextColor(COLORS.ELITELEVEL)
	else
		target_level = target.level
		UI.Target.Level:SetTextColor(COLORS.GREY)
	end
	LastTargetName = tostring(target.name)
	if (target.title ~= nil) then
		LastTargetTitle = tostring(target.title)
	else
		LastTargetTitle = ""
	end
	RefreshTargetText()
	if target_level ~= nil then
		UI.Target.Level:SetText(tostring(target_level))
	else
		UI.Target.Level:SetText("")
	end
	ShowTargetHealth(Vitals)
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



