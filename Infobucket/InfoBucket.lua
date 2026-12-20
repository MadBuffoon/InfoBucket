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
require "lib/lib_PopupWindow";   -- Squads (1.4): the Squad Menu window
require "lib/lib_MapMarker";    -- Thumper map markers
require "./InfoBucketPlates";     -- Nameplates (folded in from the InfobucketPlates folder)
require "lib/lib_UserKeybinds";  -- Squads (1.4): the Squad Menu key
end

local message;
local OnMessageOption = {}


local UI = {
	General = {
		Enabled = true,   -- always on (the Enable InfoBucket option was removed)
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
		HealthBackGround = true,
		Hide,
		Delay,
		Alt,
		Enabled,
		ShowInVehicle,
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
		AmmoBackGround = true,
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,
		UsesAmmo = true,
	},
Energy = {
		Frame = Component.GetFrame("EnergyInfo"),
		Text = Component.GetWidget("EnergyLabelFrame"),
		Black5 = Component.GetWidget("Black5"),
		EnergyBackGround = true,
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,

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
		TargetBackGround = true,
		Hide,
		Delay,
		Enabled,
		ShowInVehicle,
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
	SQUADMEMBER = Colors.Create("00FFFF");
	SQUADLEADER = Colors.Create("01A9DB");
	PLAYER = Colors.Create("A9FDFF");
	NPC = Colors.Create("FFFFFF");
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
TARGET_NAME_WIDTH = 420 * 0.92
TARGET_TITLE_WIDTH = 420 * 0.66
local LastTargetName = ""
local LastTargetTitle = ""


function RefreshTargetText()
	UI.Target.Name:SetText(FitText(LastTargetName, "Bold_19", TARGET_NAME_WIDTH))
	UI.Target.Title:SetText(FitText(LastTargetTitle, "UbuntuBold_13", TARGET_TITLE_WIDTH))
end

-- Background darkness from the options (100 = the approved 1.2 look).
function ApplyBackgroundOpacity(percent)
	local alpha = (tonumber(percent) or 100) / 100
	UI.Health.Black1:SetParam("alpha", alpha)
	UI.Ammo.Black2:SetParam("alpha", alpha)
	UI.Ammo.Black7:SetParam("alpha", alpha)
	UI.Ammo.Black8:SetParam("alpha", alpha)
	UI.Energy.Black5:SetParam("alpha", alpha)
	UI.Target.Black3:SetParam("alpha", alpha)
	UI.Target.Black4:SetParam("alpha", alpha)
	if UI.Thumper ~= nil and UI.Thumper.Black12 ~= nil then
		UI.Thumper.Black12:SetParam("alpha", alpha)
	end
end
	


do
--Frame Options

InterfaceOptions.AddMovableFrame({ --Teling the interface system that we want to let players move the frame themselfs, rather than always have it in the same spot (like the normal XP display).
	frame = UI.Health.Frame, --Which frame are we making movable? (I believe you can add more than one frame in a lua, but I haven't really bothered trying this)
	label = "Health Info", --Should be fairly obvious.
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
 
--## General
-- The Enable InfoBucket master switch was removed: sections are turned on/off
-- with the Show / Hide Sections tick boxes below. InfoBucket itself is always on.
InterfaceOptions.StartGroup({label = "General", subtab = {"General"}})
InterfaceOptions.AddCheckBox({id="ShortNumbers", label="Shorten big numbers (12.3K, 1.2M)", default=true, subtab = {"General"}})
InterfaceOptions.AddSlider({id="BackGroundOpacity", label="Background darkness", default=100, min = 10, max = 100, inc = 5, suffix = "%", subtab = {"General"}})
	-- Stock HUD: hide the base game's own health and energy displays (both off by default)
	InterfaceOptions.AddCheckBox({id="HideStockHealth", label="Hide the stock health bar", default=false, subtab = {"General"},
		tooltip = "Hides the base game's health number on the bottom bar (and the stock Health Bar, if you turned that on). The bottom bar also holds the abilities, so they hide with it."})
	InterfaceOptions.AddCheckBox({id="HideStockEnergy", label="Hide the stock energy bar", default=false, subtab = {"General"},
		tooltip = "Hides the base game's energy bar (the arc beside your crosshair)."})
	-- Reset button (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({id="ResetAllPos", label="Reset all positions and scales", default=false, subtab = {"General"},
		tooltip = "Tick this box to put every InfoBucket frame back where it started, at 100% size. Click it again to untick it; every click resets."})
	InterfaceOptions.AddCheckBox({id="GeneralReloadUiButton", label="Show Reload UI button on ESC menu", default=true, subtab = {"General"},
		tooltip = "Shows a Reload UI button near the bottom center of the screen while the ESC / Dashboard menu is open. Clicking it reloads the UI, same as /reloadui."})
InterfaceOptions.StopGroup({subtab = {"General"}})
-- The group is left OPEN here. It is closed during ON_COMPONENT_LOAD
-- (IB_FinishAddonOptions), after installed addons had the chance to add their
-- own tick box (for example "Show chat").
InterfaceOptions.StartGroup({label = "Show / Hide Sections", subtab = {"General"}})
	InterfaceOptions.AddCheckBox({id="GeneralToggleHealth", label="Show health", default=true, subtab = {"General"},
		tooltip = "Turns the Health section on or off. Same as \"Show health\" in the Health tab."})
	InterfaceOptions.AddCheckBox({id="GeneralToggleAmmo", label="Show ammo", default=true, subtab = {"General"},
		tooltip = "Turns the Ammo section on or off. Same as \"Show ammo\" in the Ammo tab."})
	InterfaceOptions.AddCheckBox({id="GeneralToggleEnergy", label="Show energy", default=true, subtab = {"General"},
		tooltip = "Turns the Energy section on or off. Same as \"Show energy\" in the Energy tab."})
	InterfaceOptions.AddCheckBox({id="GeneralToggleTarget", label="Show target info", default=true, subtab = {"General"},
		tooltip = "Turns the Target section on or off. Same as \"Show target info\" in the Target tab."})
	InterfaceOptions.AddCheckBox({id="GeneralToggleThumper", label="Show Thumper Monitor", default=true, subtab = {"General"},
		tooltip = "Turns the Thumper Monitor on or off. Same as \"Show Thumper Monitor\" in the Thumper tab."})
	InterfaceOptions.AddCheckBox({id="GeneralToggleSquads", label="Show squad", default=true, subtab = {"General"},
		tooltip = "Turns the Squads section on or off. Same as \"Show squad\" in the Squads tab."})
	InterfaceOptions.AddCheckBox({id="GeneralToggleSkillSlots", label="Show skill slots", default=true, subtab = {"General"},
		tooltip = "Turns the Skill Slots on or off. Same as \"Show skill slots\" in the Skill Slots tab."})
	InterfaceOptions.AddCheckBox({id="GeneralToggleDeployables", label="Show deployables", default=true, subtab = {"General"},
		tooltip = "Turns the Deployables section on or off. Same as \"Enable Deployables\" in the Deployables tab."})
	InterfaceOptions.AddCheckBox({id="GeneralToggleNameplates", label="Show nameplates", default=true, subtab = {"General"},
		tooltip = "Turns the nameplates on or off. Same as \"Enable Nameplates\" in the Nameplates tab."})

--## Health
InterfaceOptions.StartGroup({id="HealthEnabled", label="Show health", checkbox = true, default=true, subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthBackGround", label="Show background", default=true, subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthHided", label="Fade out when health is full", default=false, subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthVehicle", label="Show while in a vehicle", default=true, subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnYellow", label="Turn yellow below", default=60, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnOrange", label="Turn orange below", default=30, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnRed", label="Turn red below", default=15, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
	-- Reset button (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({id="ResetHealthPos", label="Reset position and scale", default=false, subtab = {"Health"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Health"}})
--## Ammo
InterfaceOptions.StartGroup({id="AmmoEnabled", label="Show ammo", checkbox = true, default=true, subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoBackGround", label="Show background", default=true, subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoHide", label="Fade out when ammo is full", default=false, subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="DelayTimeAmmo", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoVehicle", label="Show while in a vehicle", default=true, subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="AmmoWarnOrange", label="Turn orange below", default=30, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="AmmoWarnRed", label="Turn red below", default=15, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Ammo"}})
	-- Reset button (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({id="ResetAmmoPos", label="Reset position and scale", default=false, subtab = {"Ammo"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Ammo"}})
--## Energy
InterfaceOptions.StartGroup({id="EnergyEnabled", label="Show energy", checkbox = true, default=true, subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyBackGround", label="Show background", default=true, subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyHide", label="Fade out when energy is full", default=true, subtab = {"Energy"}})
InterfaceOptions.AddSlider({id="EnergyDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyVehicle", label="Show while in a vehicle", default=true, subtab = {"Energy"}})
	-- Reset button (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({id="ResetEnergyPos", label="Reset position and scale", default=false, subtab = {"Energy"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Energy"}})
--## Target
InterfaceOptions.StartGroup({id="TargetEnabled", label="Show target info", checkbox = true, default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetBackGround", label="Show background", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetHide", label="Fade out when there is no target", default=true, subtab = {"Target"}})
InterfaceOptions.AddSlider({id="TargetDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Target"}})
InterfaceOptions.AddSlider({id="TargetHold", label="Keep last target (seconds)", default=3, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetVehicle", label="Show while in a vehicle", default=false, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetHostile", label="Show hostile targets", default=true, subtab = {"Target"}, tooltip = "Enemies: hostile creatures, hostile NPCs and hostile deployables."})
InterfaceOptions.AddCheckBox({id="TargetSquad", label="Show squad members", default=true, subtab = {"Target"}, tooltip = "Players in your squad."})
InterfaceOptions.AddCheckBox({id="TargetPLAYER", label="Show other players", default=true, subtab = {"Target"}, tooltip = "Friendly players who are not in your squad."})
InterfaceOptions.AddCheckBox({id="TargetFriendlyNPC", label="Show friendly NPCs", default=true, subtab = {"Target"}, tooltip = "Town NPCs, vendors and mission givers."})
InterfaceOptions.AddCheckBox({id="TargetOther", label="Show deployables and other targets", default=true, subtab = {"Target"}, tooltip = "Everything else: friendly deployables, thumpers, vehicles, turrets and neutral wildlife."})
InterfaceOptions.AddCheckBox({id="TargetShowBattleframe", label="Show target battleframe", default=false, subtab = {"Target"}, tooltip = "Shows a player's battleframe type, for example Engineer or Biotech."})
InterfaceOptions.AddCheckBox({id="TargetShowTitle", label="Show target title", default=true, subtab = {"Target"}, tooltip = "Shows the target's title, for example Master Chef or Classified Tech Vendor. Titles were always shown before, so this starts on."})
InterfaceOptions.AddCheckBox({id="TargetShowDistance", label="Show target distance", default=false, subtab = {"Target"}, tooltip = "Shows how far away the target is, for example 33m."})
InterfaceOptions.AddSlider({id="TargetMaxDistance", label="Max target distance", default=100, min = 0, max = 300, inc = 5, suffix = "m", subtab = {"Target"}, tooltip = "Hides targets farther away than this distance. Set it to 0 for no limit."})
	-- Reset button (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({id="TargetDebug", label="Debug mode (write target info to console.log)", default=false, subtab = {"Target"}, tooltip = "When on, every new target writes all the info the game gives about it to console.log, marked [IB-TARGET-DEBUG]."})
InterfaceOptions.AddCheckBox({id="ResetTargetPos", label="Reset position and scale", default=false, subtab = {"Target"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Target"}})

-- Thumper Monitor (1.3)
InterfaceOptions.StartGroup({id="ThumperEnabled", label="Show Thumper Monitor", checkbox = true, default=true, subtab = {"Thumper"}})
InterfaceOptions.AddCheckBox({id="ThumperBackGround", label="Show background", default=true, subtab = {"Thumper"}})
InterfaceOptions.AddCheckBox({id="ThumperDistance", label="Show distance", default=true, subtab = {"Thumper"}})
InterfaceOptions.AddCheckBox({id="ThumperOthers", label="Show other players' thumpers", default=true, subtab = {"Thumper"}})
InterfaceOptions.AddCheckBox({id="ThumperVehicle", label="Show while in a vehicle", default=true, subtab = {"Thumper"}})
InterfaceOptions.AddSlider({id="ThumperMax", label="Most thumpers to show", default=3, min = 1, max = 3, inc = 1, subtab = {"Thumper"}})
InterfaceOptions.AddCheckBox({id="ThumperMapMarkers", label="Show Map Markers", default=true, subtab = {"Thumper"}, tooltip = "Puts a thumper icon on the world map and radar for each thumper the Thumper Monitor shows, coloured like its row. This is a plain map marker, not a waypoint."})
	-- Reset button (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({id="ResetThumperPos", label="Reset position and scale", default=false, subtab = {"Thumper"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Thumper"}})
end
--#######################################
do
function OnComponentLoad() --Starter
	-- InfoBucket Chat registration can arrive too late on /reloadui (timers may run
	-- before the other addons load). When chat registers, InfoBucket saves
	-- "IBChatInstalled". Read that here (after the component is loaded, never while
	-- the file is loading): if it was seen last time, treat chat as installed.
	IB_ChatSeenLastTime = false
	if Component.GetSetting ~= nil then
		local v = Component.GetSetting("IBChatInstalled")
		if v == nil then v = Component.GetSetting("ibchatinstalled") end
		IB_ChatSeenLastTime = (v == "1" or v == 1 or v == true or v == "true")
		IB_ChatSeenRaw = v
	end
	-- Also look for InfoBucket Chat itself: its own saved settings exist once it has run.
	-- (System.GetSettings reads another component's settings; nil if there are none.)
	IB_ChatSettingsFound = false
	if System ~= nil and System.GetSettings ~= nil then
		local t = System.GetSettings("infobucketchat")
		IB_ChatSettingsFound = (type(t) == "table" and next(t) ~= nil)
	end
	log("[IBOptionsDBG] InfoBucket OnComponentLoad, chat seen last time=" .. tostring(IB_ChatSeenLastTime) .. " raw=" .. tostring(IB_ChatSeenRaw) .. " type=" .. type(IB_ChatSeenRaw) .. " chatSettings=" .. tostring(IB_ChatSettingsFound) .. " t=" .. tostring(System ~= nil and System.GetClientTime ~= nil and System.GetClientTime() or "?"))
	-- Start with target window hidden (no target yet)
	-- Thumper Monitor starts hidden until a thumper is nearby
	if Component.GetFrame("ThumperInfo") then
		Component.GetFrame("ThumperInfo"):Hide()
	end
	if UI.Target and UI.Target.Frame then
		UI.Target.Frame:SetParam("alpha", 0)
	end
InterfaceOptions.SetCallbackFunc(function(id, val)--These three lines are part of the in-game options. Basically any time a setting is changed it will pass those changes to the lua file, rather than make the changes itself (cause it wouldn't know wnat to do with them). So we tell it to run "OnMessage" whenever it tries to message the lua, which lets us see the args and react to them.
		OnMessage({type=id, data=val})
		NP_HandleOption(id, val)
		if IB_ChatOptChanged ~= nil then IB_ChatOptChanged(id, val) end
		end)
	Component.GenerateEvent("IB_DISCOVER_COMPONENTS", {})
	-- Do NOT finish now: Infobucket loads before InfobucketChat, and events can
	-- arrive a moment later. Finish 0.03 s later, still before the options list
	-- is sent 0.05 s after SetCallbackFunc (above).
	callback(IB_FinishAddonOptions, nil, 0.03)
	SquadsInit()
	ActionBarOnComponentLoad()   -- Skill slots
	ReloadUiInit()
end
function OnMessage(args)
	local option, message = args.type, args.data
	if not ( OnMessageOption[option] ) then
		if NP_HandleOption ~= nil and NP_HandleOption(option, message) then
			return nil   -- nameplate option: handled above, sent on to InfobucketPlates
		end
		if IB_Deployables_HandleOption ~= nil and IB_Deployables_HandleOption(option, message) then
			return nil   -- Deployables option
		end
		log("["..option.."] Not Found") return nil end
	OnMessageOption[option](message)
end
UI.Health.UpdateVisibility =
	function (message)
		if ((not UI.General.Enabled))
		or (not UI.Health.Enabled)
		or (UI.Player.IsInVehicle and not UI.Health.ShowInVehicle)
		or (not UI.General.HudShow)
		or (UI.General.InterfaceShow) then
			UI.Health.Frame:Hide()
		else
			UI.Health.Frame:Show()
			if (UI.Health.HealthBackGround == true)then
				UI.Health.Black1:Show()
			else
				UI.Health.Black1:Hide()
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
		if UI.Thumper ~= nil then
			UI.Thumper.UpdateVisibility()
		end
	end

--############ Inputs ####################################################


--## Enabled
OnMessageOption.ENABLED =
	function (message)
		-- Enable InfoBucket was removed: ignore any old saved value, always stay on
		UI.General.Enabled = true
		UI.General.UpdateVisibility()
	end	
	
	
--## Health
OnMessageOption.HealthEnabled =
	function (message)
		UI.Health.Enabled = (message)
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

-- Target filters: one setting per target kind (see TargetMain)
local TargetShow = { hostile = true, squad = true, player = true, npc = true, other = true }

local function TargetFilterChanged()
	-- re-check the current target so the change shows right away
	if TentityId ~= nil then
		TargetMain({entityId = TentityId})
	end
end

-- ##########################################################################
-- Optional extra target info: battleframe, title and distance
-- ##########################################################################
TargetExtra = { Battleframe = false, Title = true, Distance = false }

-- Friendly battleframe names, the same names the Squad window uses
local TARGET_FRAME_NAMES = { berzerker = "Assault", bunker = "Engineer", guardian = "Dreadnaught", medic = "Biotech", recon = "Recon", prototype = "Prototype" }
local function TargetFrameName(frame)
	if frame == nil or tostring(frame) == "" then
		return ""
	end
	local key = string.lower(tostring(frame))
	if TARGET_FRAME_NAMES[key] ~= nil then
		return TARGET_FRAME_NAMES[key]
	end
	return string.upper(string.sub(key, 1, 1)) .. string.sub(key, 2)
end

-- Max target distance in metres (0 = no limit)
local TargetMaxDistance = 100

-- Distance from you to the target, in metres (nil if unknown).
-- Same calculation as the Squad frames: Game.GetTargetBounds vs Player.GetPosition.
local function TargetDistanceMetres(id)
	if id == nil or Game.GetTargetBounds == nil or Player == nil or Player.GetPosition == nil then
		return ""
	end
	local at = Game.GetTargetBounds(id)
	local me = Player.GetPosition()
	if at == nil or at.x == nil or at.y == nil or me == nil or me.x == nil then
		return nil   -- unknown distance (was "", which broke the max distance check)
	end
	local dx = at.x - me.x
	local dy = at.y - me.y
	local dz = (at.z or 0) - (me.z or 0)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Distance from you to the target, as text like "33m" ("" if unknown).
local function TargetDistanceText(id)
	local d = TargetDistanceMetres(id)
	if d == nil then
		return ""
	end
	if d >= 999.95 then
		return string.format("%.1fkm", d / 1000)
	end
	return math.floor(d) .. "m"
end

-- Builds the line under the name: title (left), then battleframe and distance.
-- With only the title on, this is exactly the title, as before.
function TargetExtraLine(id, target)
	local title = ""
	if TargetExtra.Title and target ~= nil and target.title ~= nil then
		title = tostring(target.title)
	end
	local extras = {}
	if TargetExtra.Battleframe and target ~= nil then
		local frame = TargetFrameName(target.battleframe)
		if frame ~= "" then
			extras[#extras + 1] = frame
		end
	end
	if TargetExtra.Distance then
		local dist = TargetDistanceText(id)
		if dist ~= "" then
			extras[#extras + 1] = dist
		end
	end
	if #extras == 0 then
		return title
	end
	local extra = extras[1]
	for i = 2, #extras do
		extra = extra .. "  " .. extras[i]
	end
	if title ~= "" then
		return title .. "  -  " .. extra
	end
	return extra
end

-- Called after one of the extra info boxes changes (set up later, near the preview)
TargetExtraRefreshPreview = nil
local function TargetExtraChanged()
	if TentityId ~= nil then
		TargetMain({entityId = TentityId})
	elseif TargetExtraRefreshPreview ~= nil then
		TargetExtraRefreshPreview()
	end
end
OnMessageOption.TargetShowBattleframe = function (message)
	TargetExtra.Battleframe = (message == true)
	TargetExtraChanged()
end
OnMessageOption.TargetShowTitle = function (message)
	TargetExtra.Title = (message ~= false)
	TargetExtraChanged()
end
OnMessageOption.TargetShowDistance = function (message)
	TargetExtra.Distance = (message == true)
	TargetExtraChanged()
end
OnMessageOption.TargetMaxDistance = function (message)
	TargetMaxDistance = tonumber(message) or 100
	-- re-check the current target so the change shows right away
	if TentityId ~= nil then
		TargetMain({entityId = TentityId})
	end
end

OnMessageOption.TargetHostile = function (message)
	TargetShow.hostile = (message ~= false)
	TargetFilterChanged()
end
OnMessageOption.TargetSquad = function (message)
	TargetShow.squad = (message ~= false)
	TargetFilterChanged()
end
OnMessageOption.TargetPLAYER = function (message)
	TargetShow.player = (message ~= false)
	TargetFilterChanged()
end
OnMessageOption.TargetFriendlyNPC = function (message)
	TargetShow.npc = (message ~= false)
	TargetFilterChanged()
end
OnMessageOption.TargetOther = function (message)
	TargetShow.other = (message ~= false)
	TargetFilterChanged()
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

-- Thumper Monitor (1.3) options
OnMessageOption.ThumperEnabled =
	function (message)
		UI.Thumper.Info.Enabled = (message == true)
		UI.Thumper.Refresh()
	end

OnMessageOption.ThumperBackGround =
	function (message)
		UI.Thumper.ShowBackground = (message == true)
		UI.Thumper.UpdateVisibility()
	end

OnMessageOption.ThumperDistance =
	function (message)
		UI.Thumper.ShowDistance = (message == true)
		UI.Thumper.Refresh()
	end

OnMessageOption.ThumperOthers =
	function (message)
		UI.Thumper.ShowOthers = (message == true)
		UI.Thumper.Refresh()
	end

OnMessageOption.ThumperVehicle =
	function (message)
		UI.Thumper.Info.ShowInVehicle = (message == true)
		UI.Thumper.UpdateVisibility()
	end

OnMessageOption.ThumperMax =
	function (message)
		UI.Thumper.MaxShown = math.max(1, math.min(3, tonumber(message) or 3))
		UI.Thumper.Refresh()
	end

OnMessageOption.ThumperMapMarkers =
	function (message)
		UI.Thumper.ShowMapMarkers = (message == true)
		UI.Thumper.Refresh()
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
	UI.Thumper.Scan()
	SquadsOnPlayerReady()
	ActionBarOnPlayerReady()   -- Skill slots
end

function MyHudShow(args)
	if(args.reticle_scope == nil) then
		UI.General.HudShow = args.show
	end
	UI.General.UpdateVisibility()
	SquadsMyHudShow(args)
	ActionBarOnHudShow(args)   -- Skill slots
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
-- The XML listens for entering/leaving a vehicle or turret. The seat change
-- handler already knows if we are in a vehicle, so just run it again.
function OnEnterVehicle(args)
	OnSeatChange(args)
end
function OnExitVehicle(args)
	OnSeatChange(args)
end
function OnEnterTurret(args)
	OnSeatChange(args)
end
function OnExitTurret(args)
	OnSeatChange(args)
end
--##### Health
function OnHealthChange(args)
	if (UI.General.Enabled and UI.Health.Enabled) then
	
		player_health = Player.GetLifeInfo();
		local ratio = 0;


		if (player_health.MaxHealth) then
			ratio = player_health.Health / player_health.MaxHealth;
		end
		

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
		else
			UI.Health.Frame:ParamTo("alpha", 1, 0.01, 0)

		end
	else
		UI.Health.Frame:ParamTo("alpha", 1, 0.01, 0)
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
	if TargetRefreshEnsure ~= nil then
		TargetRefreshEnsure()   -- starts the 0.25 s target refresh once (safe now: System exists)
	end
	TargetMain(args)
	SquadsOnLookAt(args)   -- Squads: looking at a player refreshes them in the Nearby list
end

-- Looking at / aiming at a player: refresh their Nearby entry (timer back to 0, live, top of the list)
function SquadsOnLookAt(args)
	local key = nil
	if args ~= nil and args.entityId ~= nil and not args.no_focus then
		key = tostring(args.entityId)
	end
	local old = SquadsState.LookedKey
	if old ~= nil and old ~= key then
		-- looked away: the 60 s cache starts again from now if they are still lost
		local ok = SquadsState.Known[old]
		if ok ~= nil then
			SquadsMarkSeen(ok)
		end
	end
	SquadsState.LookedKey = nil
	if key == nil then
		return
	end
	local info = Game.GetTargetInfo(args.entityId)
	if info ~= nil and SquadsIsPlayerInfo(info) then
		SquadsRemember(key, args.entityId, info)
	end
	local k = SquadsState.Known[key]
	if k == nil and info ~= nil and info.name ~= nil then
		-- same player remembered under another id
		for kk, v in pairs(SquadsState.Known) do
			if v.name ~= nil and string.lower(v.name) == string.lower(info.name) then
				k = v
				key = kk
				break
			end
		end
	end
	if k == nil then
		return
	end
	if tostring(args.entityId) == tostring(Player.GetTargetId()) then
		return
	end
	SquadsState.LookedKey = key
	k.goneAt = nil
	k.goneTicks = nil
	local now = SquadsNow()
	if now ~= nil then
		k.lastSeen = now
		k.seenTick = nil
	else
		k.seenTick = SquadsMenuTicks
	end
	local d = SquadsDistanceTo(SquadsGetMemberPosition(args.entityId))
	if d ~= nil then
		k.lastDistance = d
	end
	SquadsDebug("look: " .. key .. " " .. tostring(k.name) .. " refreshed")
	if SquadsState.MenuOpen then
		SquadsDrawMenu()
	end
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

local TargetDebugLastId = nil   -- declared early so HideTargetFrame can clear it

-- Delayed fade-out of the Target frame ("Wait before fading").
-- The old code used ParamTo("alpha", 1, ...), which kept the frame at alpha 1,
-- so after the text was cleared the empty backdrop stayed on screen.
local TargetFadeToken = 0
local TargetFadeTimer = nil
local TargetFading = false

function CancelTargetFade()   -- global: the HUD Editor preview (later in the file) calls it
	TargetFadeToken = TargetFadeToken + 1
	TargetFading = false
	if TargetFadeTimer ~= nil then
		TargetFadeTimer:Cancel()
	end
end

-- Clears all Target text and the bar fill, then hides the whole frame.
function ClearAndHideTargetFrame()   -- global: the HUD Editor preview (later in the file) calls it
	LastTargetName = ""
	LastTargetTitle = ""
	UI.Target.Name:SetText("")
	UI.Target.Title:SetText("")
	UI.Target.Level:SetText("")
	UI.Target.HP:SetText("")
	UI.Target.HPmax:SetText("")
	UI.Target.HPp:SetText("")
	UI.Target.HPbar:MaskMoveTo("left:_; width:0%", 0, 0, "ease-in")
	UI.Target.Frame:SetParam("alpha", 0)
end

local function OnTargetFadeDone(token)
	if token ~= TargetFadeToken or not TargetFading then
		return   -- a new target showed up, or the fade was cancelled
	end
	TargetFading = false
	ClearAndHideTargetFrame()
end

function HideTargetFrame()
	CancelTargetHold()
	CancelTargetFade()
	TargetFrameShown = false
	TentityId = nil
	TargetDebugLastId = nil   -- aiming at the same target again logs it again
	local delay = tonumber(UI.Target.Delay) or 1
	if UI.Target.Hide == true and delay > 0 and UI.Target.Name ~= nil then
		-- keep showing the last target during the wait, then hide everything together
		local shown = LastTargetName ~= nil and LastTargetName ~= ""
		if shown then
			TargetFading = true
			if TargetFadeTimer == nil then
				TargetFadeTimer = Callback2.Create()
			end
			local token = TargetFadeToken
			TargetFadeTimer:Bind(function () OnTargetFadeDone(token) end)
			TargetFadeTimer:Schedule(delay)
			return
		end
	end
	ClearAndHideTargetFrame()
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


-- ##########################################################################
-- Target debug mode: dumps everything the game gives about a target to console.log
-- ##########################################################################
local TargetDebugOn = false

local function TargetDebugValue(v)
	if type(v) == "string" then
		return "\"" .. v .. "\""
	end
	return tostring(v)
end

-- Adds "key = value" lines for a table, following nested tables up to 3 levels deep
local function TargetDebugDumpTable(lines, label, value, depth)
	if type(value) ~= "table" then
		lines[#lines + 1] = label .. " = " .. TargetDebugValue(value) .. " (" .. type(value) .. ")"
		return
	end
	local count = 0
	for k, v in pairs(value) do
		count = count + 1
		local name = label .. "." .. tostring(k)
		if type(v) == "table" and depth < 3 then
			TargetDebugDumpTable(lines, name, v, depth + 1)
		else
			lines[#lines + 1] = name .. " = " .. TargetDebugValue(v) .. " (" .. type(v) .. ")"
		end
	end
	if count == 0 then
		lines[#lines + 1] = label .. " = {} (empty table)"
	end
end

local function TargetDebugCall(fn, id)
	if fn == nil then
		return "missing"
	end
	return fn(id)
end

local function TargetDebugLog(id, target, category, colour, filtered, distance, reason)
	if not TargetDebugOn or id == nil then
		return
	end
	local key = tostring(id)
	if TargetDebugLastId == key then
		return   -- already dumped this target
	end
	TargetDebugLastId = key
	local lines = {}
	lines[#lines + 1] = "===== target ====="
	lines[#lines + 1] = "entityId = " .. key .. " (" .. type(id) .. ")"
	if Game ~= nil then
		if Game.GetTargetInfo ~= nil then
			TargetDebugDumpTable(lines, "GetTargetInfo", Game.GetTargetInfo(id), 1)
		else
			lines[#lines + 1] = "GetTargetInfo: not available"
		end
		if Game.GetTargetVitals ~= nil then
			TargetDebugDumpTable(lines, "GetTargetVitals", Game.GetTargetVitals(id), 1)
		else
			lines[#lines + 1] = "GetTargetVitals: not available"
		end
		if Game.GetTargetStatus ~= nil then
			TargetDebugDumpTable(lines, "GetTargetStatus", Game.GetTargetStatus(id), 1)
		else
			lines[#lines + 1] = "GetTargetStatus: not available"
		end
		if Game.GetTargetBounds ~= nil then
			TargetDebugDumpTable(lines, "GetTargetBounds", Game.GetTargetBounds(id), 1)
		else
			lines[#lines + 1] = "GetTargetBounds: not available"
		end
		if Game.GetTargetRespawnTime ~= nil then
			TargetDebugDumpTable(lines, "GetTargetRespawnTime", Game.GetTargetRespawnTime(id), 1)
		else
			lines[#lines + 1] = "GetTargetRespawnTime: not available"
		end
	end
	lines[#lines + 1] = "InfoBucket decision: category = " .. tostring(category)
		.. ", hostile = " .. tostring(target and target.hostile)
		.. ", colour = " .. tostring(colour)
		.. ", filtered out = " .. tostring(filtered == true)
		.. ", distance = " .. (distance ~= nil and (math.floor(distance) .. "m") or "unknown")
		.. ", max distance = " .. (TargetMaxDistance > 0 and (tostring(TargetMaxDistance) .. "m") or "no limit")
		.. ", reason = " .. tostring(reason or "shown")
	lines[#lines + 1] = "===== end target ====="
	for i = 1, #lines do
		log("[IB-TARGET-DEBUG] " .. lines[i])
	end
end

OnMessageOption.TargetDebug = function(value)
	TargetDebugOn = (value == true)
	TargetDebugLastId = nil
	if TargetDebugOn then
		log("[IB-TARGET-DEBUG] debug mode on")
	end
end

local TargetKnownColour = nil     -- last name colour we worked out
local TargetKnownColourId = nil   -- ...and the target id it belongs to
local TargetKnownFiltered = false -- ...and whether that target was filtered out

-- Name, name colour and colour name for each target kind
local TARGET_KIND_NAME = { hostile = "hostile", squad = "squad member", player = "other player", npc = "friendly NPC", other = "deployable / other" }
local TARGET_KIND_COLOUR = { hostile = COLORS.HOSTILE, squad = COLORS.SQUADMEMBER, player = COLORS.PLAYER, npc = COLORS.NPC, other = COLORS.WHITE }
local TARGET_KIND_COLOUR_NAME = { hostile = "HOSTILE", squad = "SQUADMEMBER", player = "PLAYER", npc = "NPC", other = "WHITE" }

-- Returns "leader" or "squad" if this target is another member of my squad
-- (checked by entity id, then by name), otherwise nil. Uses the squad roster the
-- Squads module keeps, which stays correct when the target info leaves out the
-- squad_member / squad_leader flags.
function TargetRosterSquad(id, name)
	if SquadsState == nil or SquadsState.Members == nil then
		return nil
	end
	for _, mem in ipairs(SquadsState.Members) do
		if not mem.isMe then
			local sameId = (id ~= nil and mem.entityId ~= nil and tostring(mem.entityId) == tostring(id))
			if sameId or SquadsSameName(mem.name, name) then
				if mem.isLeader then
					return "leader"
				end
				return "squad"
			end
		end
	end
	return nil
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
		if TargetFading then
			return -- the last target is waiting to fade out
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

	-- Sort the target into one of the five kinds (rules checked in console.log):
	--   hostile : info.hostile == true
	--   squad   : not hostile, info.squad_member or info.squad_leader
	--   npc     : not hostile, info.isNpc == true
	--   player  : not hostile, not squad, not NPC, and has a battleframe
	--             (or type "character" with no characterTypeId)
	--   other   : everything else (deployables, thumpers, vehicles, neutral wildlife)
	local kind = nil
	if target.hostile == true then
		kind = "hostile"
	elseif target.hostile == false then
		if target.squad_member == true or target.squad_leader == true then
			kind = "squad"
		elseif TargetRosterSquad(Temp_TentityId, target.name) then
			-- Squad roster says this is a squad mate, even if the target info
			-- stopped saying squad_member (that made the name turn white/other colour).
			kind = "squad"
		elseif target.isNpc == true then
			kind = "npc"
		elseif target.battleframe ~= nil or (target.type == "character" and target.characterTypeId == nil) then
			kind = "player"
		else
			kind = "other"
		end
	end

	local filtered = false
	local colourKnown = true
	local nameColour = COLORS.WHITE
	local chosenColour = "WHITE"
	local category = "other"
	if kind == nil then
		-- The game left out the hostility info for a moment: not a real kind.
		-- Keep the colour and filter result this target already had.
		colourKnown = false
		category = "unknown (info incomplete)"
		if TargetKnownColourId ~= nil and tostring(TargetKnownColourId) == tostring(Temp_TentityId) then
			filtered = (TargetKnownFiltered == true)
			if TargetKnownColour ~= nil then
				nameColour = TargetKnownColour
				chosenColour = "kept earlier colour"
			end
		end
	else
		category = TARGET_KIND_NAME[kind]
		nameColour = TARGET_KIND_COLOUR[kind]
		chosenColour = TARGET_KIND_COLOUR_NAME[kind]
		if kind == "squad" and (target.squad_leader == true or TargetRosterSquad(Temp_TentityId, target.name) == "leader") then
			nameColour = COLORS.SQUADLEADER
			chosenColour = "SQUADLEADER"
		end
		filtered = (TargetShow[kind] == false)
		-- Same target that already had a colour: if it now looks like a plain player,
		-- NPC or "other" target, its info is incomplete (the 0.25 s refresh can get
		-- target info without the squad flags). Keep the colour and filter result it had.
			if (kind == "other" or kind == "player" or kind == "npc") and TargetKnownColour ~= nil and TargetKnownColour ~= COLORS.WHITE
			and TargetKnownColourId ~= nil and tostring(TargetKnownColourId) == tostring(Temp_TentityId) then
			nameColour = TargetKnownColour
			chosenColour = "kept earlier colour (looked like other)"
			category = "other (kept earlier colour)"
			filtered = (TargetKnownFiltered == true)
		else
			TargetKnownColour = nameColour
			TargetKnownColourId = Temp_TentityId
			TargetKnownFiltered = filtered
		end
	end
	UI.Target.Name:SetTextColor(nameColour)

	-- Max target distance: hide targets farther away than the slider.
	-- If the distance can't be worked out, keep showing the target.
	local distance = TargetDistanceMetres(Temp_TentityId)
	local reason = nil
	if filtered then
		reason = "hidden by the " .. tostring(category) .. " filter"
	elseif TargetMaxDistance > 0 and type(distance) == "number" and distance > TargetMaxDistance then
		filtered = true
		reason = "farther than max distance"
	end
	TargetDebugLog(Temp_TentityId, target, category, chosenColour, filtered, distance, reason)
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
	CancelTargetFade()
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
	LastTargetTitle = TargetExtraLine(Temp_TentityId, target)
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

-- Target refresh: ON_UI_ENTITY_FOCUS only fires when the reticle moves to a
-- different entity, so while you keep looking at the same target and walk away
-- the distance (and health) stayed old. Re-read the current target every 0.25 s.
local TargetRefreshTimer = nil
local function TargetRefreshTick()
	if TargetRefreshTimer ~= nil then
		TargetRefreshTimer:Schedule(0.25)
	end
	if TentityId == nil or not TargetFrameShown or TargetHolding or TargetFading then
		return
	end
	if TargetPreviewShown then
		return   -- the HUD Editor sample is showing
	end
	TargetMain({entityId = TentityId})
end
local function TargetRefreshStart()
	if TargetRefreshTimer == nil then
		TargetRefreshTimer = Callback2.Create()
		TargetRefreshTimer:Bind(TargetRefreshTick)
		TargetRefreshTimer:Schedule(0.25)
	end
end
-- Do NOT start the timer here: while the addon file is loading, System does not
-- exist yet, and Callback2 Schedule needs System.GetClientTime. Start it the first
-- time you look at a target instead (see OnUIEntityFocus).
TargetRefreshEnsure = TargetRefreshStart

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


	InterfaceOptions.DisableFrameMobility(UI.Ammo.Frame, not UI.Ammo.Enabled)

	InterfaceOptions.DisableFrameMobility(UI.Energy.Frame, not UI.Energy.Enabled)

	InterfaceOptions.DisableFrameMobility(UI.Target.Frame, not UI.Target.Enabled)

	InterfaceOptions.DisableFrameMobility(Component.GetFrame("ThumperInfo"), not UI.Thumper.Info.Enabled)

end





--------------------------------------------------------------------------------
-- Thumper Monitor (added in 1.3)
-- Shows a small panel for the thumpers that are near you.
-- For each thumper it shows: name (and who owns it), distance, health %,
-- capacity % and what it is doing (landing, thumping, packing up, leaving).
-- The panel is hidden when there is no thumper nearby.
--
-- How the game tells us about thumpers (same way the stock Activity Tracker
-- and the stock thumper SIN card do it):
--   * Thumpers are entities of type "resourcenode".
--   * ON_UI_ENTITY_AVAILABLE / ON_UI_ENTITY_LOST tell us when one comes into
--     range or goes out of range.
--   * ON_RESOURCENODE_VITALS_CHANGED / _STATUS_CHANGED / _INFO_CHANGED tell us
--     when a thumper's health, progress or name/owner changed.
--   * Game.GetTargetInfo(id)   -> thumper_name, ownerId, hostile, damageable
--   * Game.GetTargetVitals(id) -> health_pct (0 to 1)
--   * Game.GetTargetStatus(id) -> state, progress (0 to 1), durationSec
--   * Game.GetTargetBounds(id) and Player.GetPosition() -> distance
--------------------------------------------------------------------------------

UI.Thumper =
{
	Info = { Enabled = true, Movable = true },
	ShowBackground = true,   -- soft black panel behind the text
	ShowDistance = true,     -- show how far away each thumper is
	ShowOthers = true,       -- also show other players' thumpers (not just yours and your squad's)
	MaxShown = 3,
	ShowMapMarkers = true,   -- plain map markers (world map + radar) for the thumpers shown
	Markers = {},            -- tostring(thumper id) -> { mk = map marker, bound = "pos"/"entity", x, y }
	MarkerSerial = 0,        -- makes every marker id unique, even after /reloadui
	FrameHeight = 198,       -- full height of the ThumperInfo frame in the XML
	RowHeight = 64,          -- height of one thumper row in the XML
	BarWidth = 148,          -- width of the health and capacity bars in pixels
	ArrowSign = 1,           -- 1 = arrow turns clockwise when the thumper is to the right; flip to -1 if it turns the wrong way
	LayoutShown = false,     -- true while layout mode is on
	List = {},               -- thumper id -> { id = ..., seen = ... } for every thumper in range
	Timer = nil,             -- refreshes the panel about once a second
	MissingLimit = 10        -- drop a thumper after its health/time info was missing this many refreshes in a row (10 = about 1 second)
}
local NextThumperNumber = 0

-- Which kind of thumper is this?
-- "mine", "squad", "hostile" or "other" (another player's thumper)
function UI.Thumper.GetKind(info)
	if info.hostile or info.damageable then
		return "hostile"
	end
	if info.ownerId ~= nil then
		if UI.Thumper.SameId(info.ownerId, Player.GetTargetId()) then
			return "mine"
		end
		local roster = Squad.GetRoster()
		if roster ~= nil and roster.members ~= nil then
			for _, member in pairs(roster.members) do
				if UI.Thumper.SameId(member.entityId, info.ownerId) then
					return "squad"
				end
			end
		end
	end
	return "other"
end

-- Are two entity ids the same? (the game sometimes gives ids as numbers and
-- sometimes as text, so compare them as text)
function UI.Thumper.SameId(a, b)
	if a == nil or b == nil then
		return false
	end
	return tostring(a) == tostring(b)
end

-- Distance from you to the thumper, in metres (nil if it cannot be worked out)
function UI.Thumper.GetDistance(id)
	-- Both of these give a position table with x, y and z (same as the stock EntityPlates)
	local me = Player.GetPosition()
	local at = Game.GetTargetBounds(id)
	if me == nil or at == nil or me.x == nil or at.x == nil then
		return nil
	end
	local dx, dy, dz = me.x - at.x, me.y - at.y, me.z - at.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- The tier from the game's thumper name: "Stock", "T1", "T2" or "T3".
-- Returns nil if the name does not say which tier it is.
function UI.Thumper.GetTier(raw)
	local s = string.lower(raw or "")
	local w = " " .. string.gsub(s, "[^%a%d]", " ") .. " "
	if string.find(w, " stock ", 1, true) then
		return "Stock"
	elseif string.find(w, " iii ", 1, true) or string.find(w, " large ", 1, true) then
		return "T3"
	elseif string.find(w, " ii ", 1, true) or string.find(w, " medium ", 1, true) then
		return "T2"
	elseif string.find(w, " i ", 1, true) or string.find(w, " small ", 1, true) then
		return "T1"
	end
	return nil
end

-- Short name for a thumper, like "Personal T2" or "Squad Stock".
-- The game's thumper names look like "Stock Squad Thumper", "Squad Thumper II",
-- "Personal Thumper III" or (on this server) "MEDIUM Squad Thumper".
-- Tier: Stock = the free default thumper. I / Small = T1, II / Medium = T2, III / Large = T3.
-- Who:  "Squad" if the name says squad, or if it belongs to a squadmate.
--       "Personal" if it is my own (personal) thumper.
--       "Other" for another player's thumper, "Hostile" for one we can attack.
function UI.Thumper.ShortName(raw, kind, knownTier)
	local s = string.lower(raw or "")
	-- pad with spaces so we can look for whole words
	local w = " " .. string.gsub(s, "[^%a%d]", " ") .. " "

	local tier = UI.Thumper.GetTier(raw) or knownTier

	local who
	if kind == "hostile" then
		who = "Hostile"
	elseif kind == "other" then
		who = "Other"
	elseif kind == "squad" or string.find(w, " squad ", 1, true) then
		who = "Squad"
	else
		who = "Personal"
	end

	if tier == nil then
		return who .. " Thumper"   -- tier not in the name (other players' thumpers): do not guess
	end
	return who .. " " .. tier
end

-- Heading we are looking at, in radians (same convention as Player.GetAim: 0 = +Y).
-- On foot, Player.GetAim() matches the camera. In a vehicle the aim follows the mouse
-- even when the camera is locked behind the vehicle, so there we use the direction
-- from the camera (Game.GetCameraPos) to the player instead. If the camera is too
-- close to the player (first person) or the camera position can't be read, fall back to the aim.
function GetViewYaw()
	local pitch, yaw = Player.GetAim()
	if Player.IsInVehicle ~= nil and Player.IsInVehicle() and Game.GetCameraPos ~= nil then
		local cam = Game.GetCameraPos()
		local me = Player.GetPosition()
		if cam ~= nil and me ~= nil and cam.x ~= nil and cam.y ~= nil and me.x ~= nil and me.y ~= nil then
			local dx = me.x - cam.x
			local dy = me.y - cam.y
			if (dx * dx + dy * dy) > 0.25 then
				return math.atan2(dx, dy)
			end
		end
	end
	return yaw
end

-- Which way is the thumper, compared with where we are looking?
-- Returns degrees: 0 = straight ahead, 90 = to the right, 180 = behind, -90 = to the left.
-- Player.GetAim() gives the aim direction (yaw) in radians, the same value the stock
-- resource scan and world map use. Yaw 0 looks along +Y, and turning right increases it.
function UI.Thumper.GetRelativeAngle(id)
	local me = Player.GetPosition()
	local at = Game.GetTargetBounds(id)
	if me == nil or at == nil or me.x == nil or at.x == nil then
		return nil
	end
	local yaw = GetViewYaw()
	if yaw == nil then
		return nil
	end
	local bearing = math.atan2(at.x - me.x, at.y - me.y)
	local rel = bearing - yaw
	local deg = rel * 180 / math.pi
	-- bring it into -180 .. 180
	deg = math.fmod(deg + 180, 360)
	if deg < 0 then
		deg = deg + 360
	end
	return deg - 180
end

-- Seconds left -> "3:05"
function UI.Thumper.FormatTime(seconds)
	seconds = math.max(0, math.floor(seconds + 0.5))
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- True if this thumper's health/time info has been missing long enough
-- that we treat it as too far away and stop showing it
function UI.Thumper.IsTooFar(entry, d)
	return d.tooFar == true and (entry.missing or 0) >= UI.Thumper.MissingLimit
end

-- Looks at one thumper and collects everything the panel needs.
-- Returns nil if the thumper is gone or is not one we want to show.
function UI.Thumper.Read(entry)
	local info = Game.GetTargetInfo(entry.id)
	if info == nil then
		return nil
	end
	local kind = UI.Thumper.GetKind(info)
	-- Keep the owner label stable. Once we know it is mine, a squadmate's or
	-- hostile, keep that if the game later stops telling us the owner
	-- (kind becomes "other"), for example while the thumper is packing.
	if kind == "other" and entry.kind ~= nil then
		kind = entry.kind
	elseif kind == "squad" and entry.kind == "mine" then
		-- a thumper that was mine stays mine
		kind = "mine"
	elseif kind ~= "other" then
		entry.kind = kind
	end
	-- Keep the tier stable: remember the last tier the name told us
	local tier = UI.Thumper.GetTier(info.thumper_name)
	if tier ~= nil then
		entry.tier = tier
	end
	if kind == "other" and not UI.Thumper.ShowOthers then
		return nil
	end

	local data = { id = entry.id, seen = entry.seen, kind = kind }

	-- Short name, like "Personal Stock" or "Squad T2".
	-- Other players' thumpers are just called "Thumper".
	if kind == "mine" then
		data.name = UI.Thumper.ShortName(info.thumper_name, kind, entry.tier)
	else
		data.name = "Thumper"
	end

	-- Health (a percentage, the game does not give the real numbers)
	local vitals = Game.GetTargetVitals(entry.id)
	if vitals ~= nil then
		data.health = vitals.health_pct
	end

	-- State, capacity and time left
	local status = Game.GetTargetStatus(entry.id)
	if status ~= nil then
		data.state = status.state
		data.capacity = status.progress
		data.seconds = status.durationSec
	end

	-- If the health or the time/state info is missing, the thumper is most
	-- likely too far away. Count how many refreshes in a row it was missing.
	-- (Refresh counts how many refreshes in a row this happens)
	if data.health == nil or data.state == nil or data.seconds == nil then
		data.tooFar = true
	end

	data.distance = UI.Thumper.GetDistance(entry.id)
	data.angle = UI.Thumper.GetRelativeAngle(entry.id)
	return data
end

-- Shows or hides the bits of one row
function UI.Thumper.ShowRow(comp, n, show, showBars)
	local ids = { "ThumperName", "ThumperDist", "ThumperArrow", "ThumperHpText", "ThumperCapText" }
	for _, base in ipairs(ids) do
		Component.GetWidget(base .. n):Show(show)
	end
	local bars = { "ThumperHpTrack", "ThumperHpBar", "ThumperCapTrack", "ThumperCapBar" }
	for _, base in ipairs(bars) do
		Component.GetWidget(base .. n):Show(show and showBars)
	end
end

-- Fills in one row with the data of one thumper
function UI.Thumper.FillRow(comp, n, d)
	-- Name colour shows whose thumper it is
	local nameColour = COLORS.STOCK_GREEN
	if d.kind == "squad" then
		nameColour = COLORS.STOCK_BLUE
	elseif d.kind == "other" or d.kind == "hostile" then
		-- other players' thumpers from outside the squad: white
		nameColour = COLORS.WHITE
	end
	local nameLabel = Component.GetWidget("ThumperName" .. n)
	nameLabel:SetText(d.name)
	nameLabel:SetTextColor(nameColour:toRGB())

	-- Distance on the right of the name
	local distLabel = Component.GetWidget("ThumperDist" .. n)
	if UI.Thumper.ShowDistance and d.distance ~= nil then
		distLabel:SetText(math.floor(d.distance + 0.5) .. "m")
	else
		distLabel:SetText("")
	end

	-- Health bar and %
	local hp = math.max(0, math.min(1, d.health or 0))
	local hpColour = HealthTextColor(hp)
	UI.Thumper.HpFill[n] = math.floor(hp * UI.Thumper.BarWidth + 0.5)
	UI.Thumper.SetMaskFill("ThumperHpBar" .. n, UI.Thumper.HpFill[n], 32 + (n - 1) * UI.Thumper.RowHeight)
	Component.GetWidget("ThumperHpBar" .. n):SetParam("tint", hpColour:toRGB())
	local hpText = Component.GetWidget("ThumperHpText" .. n)
	hpText:SetText(math.floor(hp * 100 + 0.5) .. "%")
	hpText:SetTextColor(hpColour:toRGB())

	-- Capacity bar and % (or the state, if it is not thumping yet / any more)
	local cap = math.max(0, math.min(1, d.capacity or 0))
	UI.Thumper.CapFill[n] = math.floor(cap * UI.Thumper.BarWidth + 0.5)
	UI.Thumper.SetMaskFill("ThumperCapBar" .. n, UI.Thumper.CapFill[n], 51 + (n - 1) * UI.Thumper.RowHeight)
	local capText = Component.GetWidget("ThumperCapText" .. n)
	-- While landing, packing or leaving, hide the capacity bar (and its backing)
	-- so the status text is easy to read. Show it again while thumping.
	local showCapBar = not (d.state == "incoming" or d.state == "closing" or d.state == "leaving")
	Component.GetWidget("ThumperCapTrack" .. n):Show(showCapBar)
	Component.GetWidget("ThumperCapBar" .. n):Show(showCapBar)
	if showCapBar then
		capText:SetDims("right:248; width:76")
	else
		-- use the space where the bar was, so a long status text fits
		capText:SetDims("right:248; width:240")
	end
	local time = ""
	if d.seconds ~= nil and d.seconds > 0 then
		time = " " .. UI.Thumper.FormatTime(d.seconds)
	end
	if d.state == "incoming" then
		capText:SetText("Landing" .. time)
	elseif d.state == "closing" then
		capText:SetText("Packing" .. time)
	elseif d.state == "leaving" then
		capText:SetText("Leaving" .. time)
	else
		capText:SetText(math.floor(cap * 100 + 0.5) .. "%" .. time)
	end

	-- Direction circle: turn it so the arrow points toward the thumper
	UI.Thumper.SetArrow(n, d.angle)
end

-- Turns the circle of row n so its arrow points at the thumper
function UI.Thumper.SetArrow(n, angle)
	local arrow = Component.GetWidget("ThumperArrow" .. n)
	if arrow == nil then
		return
	end
	if angle == nil then
		angle = 0   -- unknown direction: point straight ahead
	end
	-- The circle is an "Animation" widget with the stock "rotater" mesh (the same
	-- kind the stock world map uses for the player arrow). SetPercent turns it:
	-- 1 = one full turn. Plain pictures cannot be turned, which caused an error.
	arrow:SetPercent(((UI.Thumper.ArrowSign * angle / 360) % 1), 0)
end

-- In layout mode, show example thumpers so the panel can be found and moved
function UI.Thumper.PreviewRows()
	local all = {
		{ name = "Personal T2", kind = "mine", health = 1.0, capacity = 0.40, state = "thumping", seconds = 179, distance = 5, angle = 0 },
		{ name = "Thumper", kind = "squad", health = 0.85, capacity = 0.65, state = "thumping", seconds = 95, distance = 120, angle = 90 },
		{ name = "Thumper", kind = "other", health = 0.6, capacity = 0.3, state = "thumping", seconds = 60, distance = 200, angle = 200 },
	}
	local rows = {}
	for n = 1, math.max(1, math.min(3, UI.Thumper.MaxShown or 3)) do
		rows[n] = all[n]
	end
	return rows
end

-- Redraws the whole panel and hides it when there is nothing to show
function UI.Thumper.Refresh()
	local comp = Component.GetFrame("ThumperInfo")
	if comp == nil then
		return
	end

	-- Build the list of thumpers to show, closest first
	local rows = {}
	do
		for id, entry in pairs(UI.Thumper.List) do
			local d = UI.Thumper.Read(entry)
			if d ~= nil and d.tooFar then
				entry.missing = (entry.missing or 0) + 1
				if entry.missing >= UI.Thumper.MissingLimit then
					-- forget the remembered tier and owner too
					entry.tier = nil
					entry.kind = nil
				end
			elseif d ~= nil then
				entry.missing = 0
			end
			if d ~= nil and not UI.Thumper.IsTooFar(entry, d) then
				table.insert(rows, d)
			elseif Game.GetTargetInfo(entry.id) == nil then
				UI.Thumper.List[id] = nil   -- it is gone
			end
			-- too far away: not shown, but kept in the list so it comes back
			-- by itself as soon as the game reports its health and time again
		end
		table.sort(rows, function (a, b)
			if a.distance ~= nil and b.distance ~= nil and a.distance ~= b.distance then
				return a.distance < b.distance
			end
			return a.seen < b.seen
		end)
	end

	-- real thumpers shown (used for the map markers)
	local realRows = {}
	for n = 1, math.min(#rows, UI.Thumper.MaxShown) do
		realRows[n] = rows[n]
	end
	if UI.Thumper.LayoutShown then
		-- HUD Editor open: always show all example rows (even while thumping)
		rows = UI.Thumper.PreviewRows()
	end
	local count = math.min(#rows, UI.Thumper.MaxShown)
	for n = 1, 3 do   -- always clear the rows that are not used
		if n <= count then
			-- Show the row first, so it is visible even if filling it in hits a problem
			UI.Thumper.ShowRow(comp, n, true, true)
			UI.Thumper.FillRow(comp, n, rows[n])
		else
			UI.Thumper.ShowRow(comp, n, false, false)
		end
	end

	-- Make the panel only as tall as the rows it shows.
	-- In the HUD Editor keep the full height, the same as the editor box.
	local height = UI.Thumper.FrameHeight
	if count > 0 and not UI.Thumper.LayoutShown then
		height = count * UI.Thumper.RowHeight + 6
	end
	UI.Thumper.SetHeightKeepTop(comp, height)
	UI.Thumper.UpdateMaskScale()

	UI.Thumper.UpdateVisibility()

	-- map markers for the thumpers actually shown (not the HUD Editor sample rows)
	UI.Thumper.UpdateMarkers(realRows)
end

--------------------------------------------------------------------------------
-- Thumper map markers: a plain marker on the world map and radar for each
-- thumper the Thumper Monitor shows. Not a nav waypoint: never shown on the
-- HUD, no trail, never selected on the map.
--------------------------------------------------------------------------------

UI.Thumper.MarkerColour = {
	mine = "#5AE332",     -- same green as your thumper row
	squad = "#70A6D0",    -- same blue as a squad thumper row
	other = "#FFFFFF",    -- other players' thumpers: white
	hostile = "#FFFFFF",
}

function UI.Thumper.DestroyMarker(key)
	local m = UI.Thumper.Markers[key]
	if m ~= nil then
		UI.Thumper.Markers[key] = nil
		m.mk:Destroy()
	end
end

function UI.Thumper.DestroyAllMarkers()
	for key, m in pairs(UI.Thumper.Markers) do
		UI.Thumper.Markers[key] = nil
		m.mk:Destroy()
	end
end

-- Puts the marker on the thumper. Like Surveyor, it is placed at the
-- thumper's position (Game.GetTargetBounds). Only if the game gives no
-- position is it bound to the entity itself.
function UI.Thumper.PlaceMarker(m, id)
	local at = nil
	if Game.GetTargetBounds ~= nil then
		at = Game.GetTargetBounds(id)
	end
	if at ~= nil and at.x ~= nil and at.y ~= nil then
		if m.bound ~= "pos" or m.x ~= at.x or m.y ~= at.y then
			m.mk:BindToPosition({ x = at.x, y = at.y, z = at.z or 0 })
			m.bound = "pos"
			m.x = at.x
			m.y = at.y
		end
	elseif m.bound == nil then
		m.mk:BindToEntity(id)
		m.bound = "entity"
	end
end

-- Creates or updates the marker for one shown thumper row
function UI.Thumper.UpdateMarker(d)
	local key = tostring(d.id)
	local m = UI.Thumper.Markers[key]
	local mk = (m ~= nil) and m.mk or nil
	if mk == nil then
		UI.Thumper.MarkerSerial = UI.Thumper.MarkerSerial + 1
		-- unique id: thumper id + a counter + the game clock, so a marker left
		-- over from before /reloadui can never cause a duplicate id
		local stamp = ""
		if System ~= nil and System.GetClientTime ~= nil then
			stamp = "_" .. tostring(System ~= nil and System.GetClientTime ~= nil and System.GetClientTime() or "?")
		end
		mk = MapMarker.Create("InfoBucket_thumper_" .. key .. "_" .. UI.Thumper.MarkerSerial .. stamp)
		mk:GetIcon():SetTexture("icons", "thumper")
		mk:GetIcon():SetDims("width:98%; height:98%")
		mk:ShowOnWorldMap(true)
		mk:ShowOnRadar(true)
		mk:ShowOnHud(false)
		m = { mk = mk }
		UI.Thumper.Markers[key] = m
	end
	UI.Thumper.PlaceMarker(m, d.id)
	mk:GetIcon():SetParam("tint", UI.Thumper.MarkerColour[d.kind] or "#FFFFFF")
	mk:SetTitle(d.name or "Thumper")
	-- subtitle: capacity % (or Landing / Packing / Leaving), plus health %,
	-- for example "58% | HP 100%" or "Landing | HP 100%"
	local sub = ""
	if d.state == "incoming" then
		sub = "Landing"
	elseif d.state == "closing" then
		sub = "Packing"
	elseif d.state == "leaving" then
		sub = "Leaving"
	elseif d.capacity ~= nil then
		sub = math.floor(math.max(0, math.min(1, d.capacity)) * 100 + 0.5) .. "%"
	end
	if d.health ~= nil then
		local hp = "HP " .. math.floor(math.max(0, math.min(1, d.health)) * 100 + 0.5) .. "%"
		if sub ~= "" then
			sub = sub .. " | " .. hp
		else
			sub = hp
		end
	end
	mk:SetSubtitle(sub)
end

-- shown = the thumper rows the panel is showing right now ({ id, name, kind, ... })
function UI.Thumper.UpdateMarkers(shown)
	local want = {}
	if UI.Thumper.ShowMapMarkers and UI.Thumper.Info.Enabled then
		for _, d in ipairs(shown) do
			if d.id ~= nil then
				want[tostring(d.id)] = d
			end
		end
	end
	for key in pairs(UI.Thumper.Markers) do
		if want[key] == nil then
			UI.Thumper.DestroyMarker(key)
		end
	end
	for key, d in pairs(want) do
		UI.Thumper.UpdateMarker(d)
	end
end

-- Before /reloadui: remove all markers so none are left behind
function OnPreReloadUI(args)
	UI.Thumper.DestroyAllMarkers()
end

-- Changes the panel height without moving its top edge.
-- (If the panel is placed by its middle or bottom, a new height would move the top,
-- so we read where the top is now and place the panel by its top edge.)
-- Changing a frame's size with SetDims puts its scale back to 100%, so put the
-- scale chosen in the HUD Editor back after the height change.
function IBRestoreFrameScale(frame, settingName)
	if frame == nil then
		return
	end
	local scale = tonumber(Component.GetSetting(settingName))
	if scale == nil then
		local v = Component.GetSetting(string.lower(settingName))
		if type(v) == "string" then
			v = string.match(v, "[%d%.]+")
		end
		scale = tonumber(v)
	end
	if scale ~= nil and scale > 0 and scale ~= 100 then
		frame:SetParam("ScaleX", scale / 100)
		frame:SetParam("ScaleY", scale / 100)
	end
end

-- Mask (bar fill) positions in percent of the frame, so the fills scale with the
-- frame in the HUD Editor. Pixel values in SetMaskDims stay at 100% size.
local function IBMaskPct(px, total)
	return string.format("%.3f", px / total * 100) .. "%"
end

-- Re-place the bar fills of every thumper row for the current frame height
function UI.Thumper.UpdateMaskScale()
	for n = 1, 3 do
		UI.Thumper.SetMaskFill("ThumperHpBar" .. n, UI.Thumper.HpFill[n] or 0, 32 + (n - 1) * UI.Thumper.RowHeight)
		UI.Thumper.SetMaskFill("ThumperCapBar" .. n, UI.Thumper.CapFill[n] or 0, 51 + (n - 1) * UI.Thumper.RowHeight)
	end
end

UI.Thumper.HpFill = {}
UI.Thumper.CapFill = {}

function UI.Thumper.SetMaskFill(name, fillPx, top)
	local h = UI.Thumper.CurrentHeight or UI.Thumper.FrameHeight
	Component.GetWidget(name):SetMaskDims("left:" .. IBMaskPct(8, 320) .. "; width:" .. IBMaskPct(fillPx, 320)
		.. "; top:" .. IBMaskPct(top, h) .. "; height:" .. IBMaskPct(6, h))
end

-- Never change the size of the movable HUDFrame itself: SetDims on it drops
-- the place and anchor the HUD Editor saved (the frame can jump sideways when
-- dragged, and it no longer lines up with the blue editor box when scaled).
-- The frame always keeps its full XML height. Only the background behind the
-- rows is made shorter when fewer rows are shown (and full height in the HUD Editor).
function UI.Thumper.SetHeightKeepTop(comp, height)
	UI.Thumper.CurrentHeight = UI.Thumper.FrameHeight
	local back = Component.GetWidget("Black12")
	if back ~= nil then
		if UI.Thumper.LayoutShown or height >= UI.Thumper.FrameHeight then
			back:SetDims("left:0%; width:100%; top:0%; height:100%")
		else
			back:SetDims("left:0%; width:100%; top:0; height:" .. height)
		end
	end
end

-- Same rules as the other InfoBucket panels, plus: hidden when no thumper is nearby
function UI.Thumper.UpdateVisibility()
	local comp = Component.GetFrame("ThumperInfo")
	if comp == nil then
		return
	end
	local anyNearby = false
	for id, entry in pairs(UI.Thumper.List) do
		local d = UI.Thumper.Read(entry)
		if d ~= nil and not UI.Thumper.IsTooFar(entry, d) then
			anyNearby = true
		end
	end
	local show = UI.General.Enabled
		
			and UI.Thumper.Info.Enabled
		and not (UI.Player.IsInVehicle and not UI.Thumper.Info.ShowInVehicle)
		and UI.General.HudShow
		and not UI.General.InterfaceShow
	Component.GetWidget("Black12"):Show(UI.Thumper.ShowBackground and (show or UI.Thumper.LayoutShown))
	if UI.Thumper.LayoutShown then
		comp:Show(UI.Thumper.Info.Enabled)   -- show it so it can be moved
		return
	end
	comp:Show(show and anyNearby)
end

-- Refreshes the panel 10 times a second while there are thumpers around,
-- so the direction arrows turn smoothly. Only a few rows, so this is cheap.
function UI.Thumper.StartTimer()
	if UI.Thumper.Timer == nil then
		UI.Thumper.Timer = Callback2.Create()
	end
	UI.Thumper.Timer:Cancel()
	UI.Thumper.Timer:Bind(UI.Thumper.Tick)
	UI.Thumper.Timer:Schedule(0.1)
end

function UI.Thumper.Tick()
	UI.Thumper.Refresh()
	if next(UI.Thumper.List) ~= nil then
		UI.Thumper.StartTimer()
	end
end

-- Remember a thumper if it really is one
function UI.Thumper.Add(id)
	-- key by tostring(id): the same entity can come as different userdata
	-- from the startup scan and from ON_ENTITY_AVAILABLE, which would add it twice
	if id == nil or UI.Thumper.List[tostring(id)] ~= nil then
		return
	end
	local info = Game.GetTargetInfo(id)
	if info == nil then
		return
	end
	NextThumperNumber = NextThumperNumber + 1
	UI.Thumper.List[tostring(id)] = { id = id, seen = NextThumperNumber }
	UI.Thumper.Refresh()
	UI.Thumper.StartTimer()
end

-- Look through everything around us for thumpers (used on login and /reloadui)
function UI.Thumper.Scan()
	local targets = Game.GetAvailableTargets()
	if targets == nil then
		return
	end
	for _, id in pairs(targets) do
		local info = Game.GetTargetInfo(id)
		if info ~= nil and info.thumper_name ~= nil then
			UI.Thumper.Add(id)
		end
	end
	UI.Thumper.Refresh()
end

--------------------------------------------------------------------------------
-- Thumper events (bound in InfoBucket.xml)
--------------------------------------------------------------------------------

function OnThumperAvailable(args)
	if args ~= nil and args.type == "resourcenode" then
		UI.Thumper.Add(args.entityId)
	end
	SquadsOnEntityAvailable(args)   -- Squads (1.4): remember nearby characters for the Nearby tab
	ActionBarOnDeployEntityAvailable(args)   -- Skill slots
end

function OnThumperLost(args)
	if args ~= nil and args.type == "resourcenode" then
		UI.Thumper.List[tostring(args.entityId)] = nil
		UI.Thumper.DestroyMarker(tostring(args.entityId))
		UI.Thumper.Refresh()
	end
	SquadsOnEntityLost(args)   -- Squads (1.4)
end

function OnThumperVitalsChanged(args)
	UI.Thumper.Refresh()
end

function OnThumperStatusChanged(args)
	UI.Thumper.Refresh()
end

function OnThumperInfoChanged(args)
	UI.Thumper.Refresh()
end

-- Squad changed: a thumper may now count as a squad thumper
function OnThumperSquadUpdate(args)
	UI.Thumper.Refresh()
	OnSquadsChanged(args)   -- Squads (1.4)
end

-- The Thumper Monitor panel can be moved and resized in layout mode
InterfaceOptions.AddMovableFrame({
	frame = Component.GetFrame("ThumperInfo"),
	label = "Thumper Monitor",
	scalable = true,
})

-- While the interface options are open, show an example thumper so the panel
-- can be found and moved even when no thumper is nearby.
local ThumperOldDisplay = OnMessageOption.__DISPLAY
OnMessageOption.__DISPLAY =
	function (message)
		ThumperOldDisplay(message)
		UI.Thumper.LayoutShown = (message == true)
		UI.Thumper.Refresh()
	end

local ThumperOldLoaded = OnMessageOption.__LOADED
OnMessageOption.__LOADED =
	function (message)
		ThumperOldLoaded(message)
		UI.Thumper.Black12 = Component.GetWidget("Black12")
		UI.Thumper.Refresh()
	end

-- ##########################################################################
-- ##########################################################################
-- Squads module (InfoBucket 1.4, merged from InfoSquads 1.0)
-- HUD squad rows with direction arrows, the Squad Menu window (default key P),
-- Auto Accept / Auto Decline invites, and hiding the stock squad frame.
-- Kept in its own block so its local names cannot clash with the rest of InfoBucket.
-- ##########################################################################
do
-- ##########################################################################
-- SquadsSettings and constants
-- ##########################################################################

-- InfoBucket 1.2 palette
local COLORS = {
	WHITE      = Colors.Create("FFFFFF"),
	STOCK_GREEN = Colors.Create("5AE332"),   -- you / healthy
	STOCK_BLUE = Colors.Create("70A6D0"),    -- squadmates
	LOW_YELLOW = Colors.Create("FFE033"),
	LOW_ORANGE = Colors.Create("FF9A2E"),    -- downed
	LOW_RED    = Colors.Create("FF4040"),    -- dead
	GREY       = Colors.Create("B8B8B8"),
	DIM        = Colors.Create("6E6E6E"),    -- greyed out Nearby rows (player lost for a while)
}

local ROW_HEIGHT = 62        -- height of one squad row in the HUD frame (matches the XML)
local HEADER_HEIGHT = 30     -- height of the "You are leader" line at the top
local MAX_ROWS = 5           -- HUD rows in the XML
local BAR_WIDTH = 314        -- width of the health bar (matches the XML)
local ARROW_SIGN = 1         -- 1 = arrow turns clockwise when the squadmate is to your right (same as InfoBucket)
local MENU_ROWS = 10         -- list rows in the Squad Menu (matches the XML)
local TICK = 0.1             -- how often (seconds) the arrows are turned

-- Things the player can change in the options
local SquadsSettings = {
	Show = true,             -- master switch for all squad features (Show squad)
	Enabled = true,          -- show the HUD squad frames
	ShowNumbers = true,      -- show the health text under each bar
	HealthText = "curmax",   -- health text: curmax, cur, pct or pctcurmax
	ShowArrows = true,       -- show direction arrows and distance
	ShowSelf = false,        -- show your own row in the HUD rows
	HideStock = true,        -- hide the base game's squad frame
	InviteFriends = "ask",   -- invites from friends: "ask", "accept" or "decline"
	InviteOthers = "ask",    -- invites from everyone else: "ask", "accept" or "decline"
	ShowBackground = true,   -- soft dark background
	MenuKey = "P",           -- key that opens the Squad Menu
	Debug = false,           -- temporary: write Nearby tab debug lines to console.log
}

-- What is going on right now
SquadsState = {   -- global on purpose: OnUIEntityFocus (earlier in the file) uses it through SquadsOnLookAt
	HudShow = true,          -- false while the game hides the HUD
	LayoutShown = false,     -- true while the interface options (layout mode) are open
	BarWidth = {},           -- current width of each health bar fill (so rows can be moved)
	RowLeader = {},          -- true if HUD row n shows the leader (name starts after the star)
	MyName = nil,
	MyId = nil,              -- my own entity id (Player.GetTargetId)
	Members = {},            -- squad members, in roster order (see SquadsReadSquad)
	Vitals = {},             -- name (lower case) -> vitals from Squad.GetVitals
	Nearby = {},             -- entityId -> true, for entities the game told us about
	Known = {},              -- entityId -> last info of a player we saw (kept when the game stops giving info)
	SentInvites = {},        -- lower-case name -> true if we sent an invite (keeps "Sent" across refreshes)
	MenuOpen = false,
	MenuTab = "Squad",       -- "Squad" or "Nearby"
	Selected = nil,          -- name of the selected squad member in the menu
	MenuRows = {},           -- what each menu row shows right now (for clicks)
	Buttons = {},            -- button name -> true if it can be clicked
}

local SquadsTimer = nil            -- Callback2 that turns the arrows
local SquadsMenuTimer = nil        -- Callback2 that refreshes the menu while it is open
local SquadsWindow = nil           -- the lib_PopupWindow frame
local SquadsKeys = nil             -- lib_UserKeybinds key set


-- ##########################################################################
-- Small helpers
-- ##########################################################################

-- Makes a player name easy to compare: text, lower case, no [army tag], no spaces at the ends
function SquadsCleanName(name)
	if name == nil then
		return nil
	end
	local s = tostring(name)
	s = string.gsub(s, "^%s*%b[]%s*", "")   -- remove a leading [tag]
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return string.lower(s)
end

-- Compare two player names, ignoring upper/lower case and [tags]
function SquadsSameName(a, b)
	local ca = SquadsCleanName(a)
	local cb = SquadsCleanName(b)
	if ca == nil or cb == nil or ca == "" or cb == "" then
		return false
	end
	return ca == cb
end

-- True if this roster member is me. Uses the entity id first (most reliable), then the name.
function SquadsIsMe(m)
	if m.entityId ~= nil and SquadsState.MyId ~= nil and tostring(m.entityId) == tostring(SquadsState.MyId) then
		return true
	end
	return SquadsSameName(m.name, SquadsState.MyName)
end

-- Health text in the chosen style: "1313/1313", "1313", "100%" or "100% 1313/1313"
function SquadsFormatHealth(cur, max, ratio)
	local c = cur and tostring(math.floor(cur + 0.5)) or nil
	local mx = max and tostring(math.floor(max + 0.5)) or nil
	local pct = tostring(math.floor(SquadsClamp01(ratio) * 100 + 0.5)) .. "%"
	local curmax = (c and mx) and (c .. "/" .. mx) or (c or "-")
	if SquadsSettings.HealthText == "cur" then
		return c or "-"
	elseif SquadsSettings.HealthText == "pct" then
		return pct
	elseif SquadsSettings.HealthText == "pctcurmax" then
		return pct .. " " .. curmax
	end
	return curmax
end

-- Health colour: green, then yellow, orange and red (same steps as InfoBucket)
function SquadsHealthColor(ratio)
	local pct = ratio * 100
	if pct >= 60 then
		return COLORS.STOCK_GREEN
	elseif pct >= 30 then
		return COLORS.LOW_YELLOW
	elseif pct >= 15 then
		return COLORS.LOW_ORANGE
	end
	return COLORS.LOW_RED
end

-- 0..1, never outside
function SquadsClamp01(v)
	v = tonumber(v) or 0
	if v < 0 then return 0 end
	if v > 1 then return 1 end
	return v
end

-- Squad position of a member, or nil if the game has not loaded them near you
function SquadsGetMemberPosition(entityId)
	if entityId == nil then
		return nil
	end
	local at = Game.GetTargetBounds(entityId)
	if at == nil or at.x == nil or at.y == nil then
		return nil
	end
	return at
end

-- Distance in metres from you to a position (nil if unknown)
function SquadsDistanceTo(at)
	local me = Player.GetPosition()
	if me == nil or me.x == nil or at == nil then
		return nil
	end
	local dx = at.x - me.x
	local dy = at.y - me.y
	local dz = (at.z or 0) - (me.z or 0)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- Distance text: metres up to 999 m ("99m", "152m", "999m"), then km with one decimal
-- ("1.0km", "1.5km", "12.3km"). Metres are rounded down so 999.6 shows "999m".
function SquadsFormatDistance(distance)
	if distance >= 999.95 then
		return string.format("%.1fkm", distance / 1000)
	end
	return math.floor(distance) .. "m"
end

-- Direction to a position compared to where you look, in degrees:
-- 0 = straight ahead, 90 = to the right, 180 = behind, -90 = to the left.
-- (The same maths as the InfoBucket Thumper Monitor.)
function SquadsRelativeAngle(at)
	local me = Player.GetPosition()
	if me == nil or me.x == nil or at == nil then
		return nil
	end
	local yaw = GetViewYaw()
	if yaw == nil then
		return nil
	end
	local bearing = math.atan2(at.x - me.x, at.y - me.y)
	local deg = (bearing - yaw) * 180 / math.pi
	deg = math.fmod(deg + 180, 360)
	if deg < 0 then
		deg = deg + 360
	end
	return deg - 180
end

-- Turn an arrow circle (an Animation with the "rotater" mesh) to an angle
function SquadsSetArrow(widget, angle)
	if angle == nil then
		angle = 0
	end
	widget:SetPercent(((ARROW_SIGN * angle / 360) % 1), 0)
end

-- Battleframe region for the icon textures; unknown names fall back to "unknown"
local KNOWN_FRAMES = { berzerker = true, bunker = true, guardian = true, medic = true, recon = true, prototype = true }
function SquadsFrameRegion(frame)
	if frame ~= nil and KNOWN_FRAMES[string.lower(tostring(frame))] then
		return string.lower(tostring(frame))
	end
	return "unknown"
end

-- Nice names for the frame column
local FRAME_NAMES = { berzerker = "Assault", bunker = "Engineer", guardian = "Dreadnaught", medic = "Biotech", recon = "Recon", prototype = "Prototype" }
function SquadsFrameName(frame)
	if frame == nil then
		return ""
	end
	return FRAME_NAMES[string.lower(tostring(frame))] or tostring(frame)
end

-- ##########################################################################
-- Reading the squad
-- ##########################################################################

-- Reads Squad.GetRoster() and Squad.GetVitals() into SquadsState.Members.
-- Each member: { name, entityId, battleframe, voip, isTalking, isLeader, isMe,
--                health, maxHealth, pct, bleed, state }
function SquadsReadSquad()
	SquadsState.Members = {}
	local roster = Squad.GetRoster()
	if roster == nil or roster.members == nil then
		return
	end
	-- vitals by lower-case name
	SquadsState.Vitals = {}
	local vitals = Squad.GetVitals()
	if vitals ~= nil and vitals.members ~= nil then
		for _, v in ipairs(vitals.members) do
			if v.name ~= nil then
				SquadsState.Vitals[string.lower(v.name)] = v
			end
		end
	end
	for _, m in ipairs(roster.members) do
		local entry = {
			name = m.name or "?",
			entityId = m.entityId,
			battleframe = m.battleframe,
			voip = (m.voip == true),
			isTalking = (m.isTalking == true),
			isLeader = SquadsSameName(m.name, roster.leader),
			isMe = false,
			state = "living",
		}
		local v = SquadsState.Vitals[string.lower(entry.name)]
		if v ~= nil then
			entry.health = tonumber(v.Health)
			entry.maxHealth = tonumber(v.MaxHealth)
			entry.pct = tonumber(v.health_pct)
			entry.bleed = tonumber(v.blood_pct)
			entry.state = v.state or "living"
		end
		entry.isMe = SquadsIsMe(entry)
		table.insert(SquadsState.Members, entry)
	end
end

-- True if I am the squad leader
function SquadsIAmLeader()
	for _, m in ipairs(SquadsState.Members) do
		if m.isMe then
			return m.isLeader
		end
	end
	return false
end

-- True if I am in a squad with at least one other person
function SquadsInSquad()
	return #SquadsState.Members > 1
end

-- ##########################################################################
-- HUD squad frames
-- ##########################################################################

-- Example rows for layout mode, so the frame can be found and moved
function SquadsPreviewMembers()
	return {
		{ name = "You", battleframe = "medic", isMe = true, isLeader = true, health = 1500, maxHealth = 1500, pct = 1, state = "living" },
		{ name = "Squadmate 1", battleframe = "berzerker", health = 620, maxHealth = 1400, pct = 0.44, state = "living", voip = true, isTalking = true, preview = { distance = 42, angle = 45 } },
		{ name = "Squadmate 2", battleframe = "guardian", health = 0, maxHealth = 1800, pct = 0, bleed = 0.6, state = "incapacitated", preview = { distance = 120, angle = -100 } },
		{ name = "Squadmate 3", battleframe = "recon", health = 900, maxHealth = 1100, pct = 0.82, state = "living", preview = { distance = 75, angle = 160 } },
		{ name = "Squadmate 4", battleframe = "bunker", health = 1300, maxHealth = 1600, pct = 0.81, state = "living", preview = { distance = 30, angle = -30 } },
	}
end

-- Shows or hides the whole HUD frame
function SquadsUpdateHudVisibility()
	local frame = Component.GetFrame("SquadFrames")
	if frame == nil then
		return
	end
	local rows = 0
	if SquadsState.HudList ~= nil then
		rows = #SquadsState.HudList
	end
	local show = SquadsSettings.Show and SquadsSettings.Enabled and SquadsState.HudShow and SquadsInSquad() and rows > 0
	if SquadsState.LayoutShown then
		show = SquadsSettings.Show and SquadsSettings.Enabled
	end
	SquadsApplyStockFrame()
	Component.GetWidget("SquadBack"):Show(SquadsSettings.ShowBackground)
	frame:Show(show)
end

-- Changes the frame height without moving its top edge (grows downward)

-- Squad health bar fill in percent of the frame, so it scales with the frame
function SquadsSetBarMask(n, w, top)
	local h = SquadsState.CurrentHeight
	if h == nil or h <= 0 then
		h = 314
	end
	Component.GetWidget("HpBar" .. n):SetMaskDims("left:" .. IBMaskPct(8, 392) .. "; width:" .. IBMaskPct(w, 392)
		.. "; top:" .. IBMaskPct(top, h) .. "; height:" .. IBMaskPct(6, h))
end

-- Same as the Thumper Monitor: the movable HUDFrame keeps its full XML height
-- (314). Only the background behind the rows gets shorter.
function SquadsSetHeightKeepTop(frame, height)
	local full = MAX_ROWS * ROW_HEIGHT + 4
	SquadsState.CurrentHeight = full
	local back = Component.GetWidget("SquadBack")
	if back ~= nil then
		if SquadsState.LayoutShown or height >= full then
			back:SetDims("left:0%; width:100%; top:0%; height:100%")
		else
			back:SetDims("left:0%; width:100%; top:0; height:" .. height)
		end
	end
end

-- Draws all rows (names, icons, health). Arrows are done in SquadsUpdateArrows.
function SquadsDrawHud()
	local frame = Component.GetFrame("SquadFrames")
	if frame == nil then
		return
	end
	local list = SquadsState.Members
	local squadPreview = false
	if SquadsState.LayoutShown then
		-- HUD Editor open: always show all example rows (even while in a squad)
		list = SquadsPreviewMembers()
		squadPreview = true
	end
	-- "Show yourself" off: leave your own row out, the others move up
	if not SquadsSettings.ShowSelf and not squadPreview then
		local others = {}
		for _, m in ipairs(list) do
			if not m.isMe then
				table.insert(others, m)
			end
		end
		list = others
	end
	SquadsState.HudList = list
	local count = math.min(#list, MAX_ROWS)
	-- leader header: only while you are in a squad and you are the leader
	local header = SquadsInSquad() and SquadsIAmLeader()
	if squadPreview then
		header = false    -- example rows fill all 5 slots of the frame
	end
	SquadsState.HeaderOffset = header and HEADER_HEIGHT or 0
	Component.GetWidget("HeaderStar"):Show(header)
	local headerText = Component.GetWidget("HeaderText")
	headerText:Show(header)
	headerText:SetText(header and "You are leader" or "")
	for n = 1, MAX_ROWS do
		SquadsPlaceRow(n, SquadsState.HeaderOffset)
		SquadsDrawRow(n, list[n])
	end
	if SquadsState.LayoutShown then
		-- HUD Editor: full height, the same as the editor box
		SquadsSetHeightKeepTop(frame, MAX_ROWS * ROW_HEIGHT + 4)   -- XML height 314
	else
		SquadsSetHeightKeepTop(frame, math.max(1, count) * ROW_HEIGHT + 4 + SquadsState.HeaderOffset)
	end
	for n = 1, MAX_ROWS do
		SquadsSetBarMask(n, SquadsState.BarWidth[n] or 0, (n - 1) * ROW_HEIGHT + (SquadsState.HeaderOffset or 0) + 29)
	end
	SquadsUpdateArrows()
	SquadsUpdateHudVisibility()
end

-- Draws one row; m = nil hides the row
-- Moves row n up or down. offset = 0 normally, HEADER_HEIGHT when the leader header is shown.
-- Positions match the XML (which is laid out with no header).
-- Name position in HUD row n: after the star on the leader's row (left 58, width 198),
-- otherwise right after the frame icon (left 32, width 224).
function SquadsPlaceName(n, offset)
	local t = (n - 1) * ROW_HEIGHT + (offset or 0)
	if SquadsState.RowLeader[n] then
		Component.GetWidget("Name" .. n):SetDims("left:58; width:182; top:" .. (t + 3) .. "; height:22")
	else
		Component.GetWidget("Name" .. n):SetDims("left:32; width:208; top:" .. (t + 3) .. "; height:22")
	end
end

function SquadsPlaceRow(n, offset)
	local t = (n - 1) * ROW_HEIGHT + offset
	Component.GetWidget("FrameIcon" .. n):SetDims("left:6; width:22; top:" .. (t + 4) .. "; height:22")
	SquadsPlaceName(n, offset)
	Component.GetWidget("Leader" .. n):SetDims("left:32; width:22; top:" .. (t + 4) .. "; height:22")
	Component.GetWidget("Voice" .. n):SetDims("left:244; width:16; top:" .. (t + 6) .. "; height:16")
	Component.GetWidget("Dist" .. n):SetDims("left:262; width:64; top:" .. (t + 3) .. "; height:22")
	Component.GetWidget("HpTrack" .. n):SetDims("left:8; width:314; top:" .. (t + 29) .. "; height:6")
	Component.GetWidget("HpText" .. n):SetDims("left:8; width:314; top:" .. (t + 38) .. "; height:20")
	Component.GetWidget("Arrow" .. n):SetDims("left:330; width:56; top:" .. (t + 3) .. "; height:56")
	-- the health bar fill is a mask; keep its current width and move it down with the row
	local bar = Component.GetWidget("HpBar" .. n)
	local w = SquadsState.BarWidth[n] or 0
	SquadsSetBarMask(n, w, t + 29)
end

function SquadsDrawRow(n, m)
	local icon = Component.GetWidget("FrameIcon" .. n)
	local leader = Component.GetWidget("Leader" .. n)
	local name = Component.GetWidget("Name" .. n)
	local voice = Component.GetWidget("Voice" .. n)
	local dist = Component.GetWidget("Dist" .. n)
	local track = Component.GetWidget("HpTrack" .. n)
	local bar = Component.GetWidget("HpBar" .. n)
	local hpText = Component.GetWidget("HpText" .. n)
	local arrow = Component.GetWidget("Arrow" .. n)

	if m == nil then
		icon:Show(false)
		leader:Show(false)
		name:SetText("")
		voice:Show(false)
		dist:SetText("")
		track:Show(false)
		bar:Show(false)
		hpText:SetText("")
		arrow:Show(false)
		return
	end

	-- frame icon, leader star, voice icon
	icon:SetRegion(SquadsFrameRegion(m.battleframe))
	icon:Show(true)
	leader:Show(m.isLeader == true)
	voice:Show(m.voip == true)
	if m.isTalking then
		voice:SetParam("alpha", 1)
	else
		voice:SetParam("alpha", 0.35)
	end

	-- name colour: green for you, blue for squadmates, orange when downed, red when dead
	local nameColor = COLORS.STOCK_BLUE
	if m.isMe then
		nameColor = COLORS.STOCK_GREEN
	end
	if m.state == "incapacitated" then
		nameColor = COLORS.LOW_ORANGE
	elseif m.state == "dead" or m.state == "ghost" then
		nameColor = COLORS.LOW_RED
	end
	name:SetText(m.name)
	name:SetTextColor(nameColor:toRGB())
	SquadsState.RowLeader[n] = (m.isLeader == true)
	SquadsPlaceName(n, SquadsState.HeaderOffset)

	-- health bar
	track:Show(true)
	bar:Show(true)
	local ratio = 0
	local barColor
	local text = ""
	if m.state == "incapacitated" then
		-- downed: the bar shows how much bleed-out time is left
		ratio = SquadsClamp01(m.bleed or 0)
		barColor = COLORS.LOW_ORANGE
		text = "DOWNED"
	elseif m.state == "dead" or m.state == "ghost" then
		ratio = 0
		barColor = COLORS.LOW_RED
		text = "DEAD"
	else
		if m.pct ~= nil then
			ratio = SquadsClamp01(m.pct)
		elseif m.health ~= nil and m.maxHealth ~= nil and m.maxHealth > 0 then
			ratio = SquadsClamp01(m.health / m.maxHealth)
		end
		barColor = SquadsHealthColor(ratio)
		if SquadsSettings.ShowNumbers and (m.health ~= nil or m.pct ~= nil) then
			text = SquadsFormatHealth(m.health, m.maxHealth, ratio)
		end
	end
	SquadsState.BarWidth[n] = math.floor(ratio * BAR_WIDTH + 0.5)
	SquadsSetBarMask(n, SquadsState.BarWidth[n], (n - 1) * ROW_HEIGHT + (SquadsState.HeaderOffset or 0) + 29)
	bar:SetParam("tint", barColor:toRGB())
	hpText:SetText(text)
	if m.state == "living" or m.state == nil then
		hpText:SetTextColor(COLORS.WHITE:toRGB())
	else
		hpText:SetTextColor(barColor:toRGB())
	end
end

-- Turns the arrows and updates the distances (runs 10 times a second while in a squad)
function SquadsUpdateArrows()
	local list = SquadsState.HudList or {}
	for n = 1, MAX_ROWS do
		local m = list[n]
		local arrow = Component.GetWidget("Arrow" .. n)
		local dist = Component.GetWidget("Dist" .. n)
		if m == nil or m.isMe or not SquadsSettings.ShowArrows then
			-- no arrow for yourself, or when arrows are turned off
			arrow:Show(false)
			dist:SetText("")
		else
			arrow:Show(true)
			local distance, angle
			if m.preview ~= nil then
				distance = m.preview.distance
				angle = m.preview.angle
			else
				local at = SquadsGetMemberPosition(m.entityId)
				if at ~= nil then
					distance = SquadsDistanceTo(at)
					angle = SquadsRelativeAngle(at)
				end
			end
			if distance ~= nil then
				arrow:SetParam("alpha", 1)
				SquadsSetArrow(arrow, angle)
				dist:SetText(SquadsFormatDistance(distance))
			else
				-- not loaded near you: dim arrow pointing up, distance "-"
				arrow:SetParam("alpha", 0.3)
				SquadsSetArrow(arrow, 0)
				dist:SetText("-")
			end
		end
	end
end

-- Keeps the arrows turning while we are in a squad (or in layout mode)
function SquadsStartTimer()
	if SquadsTimer == nil then
		SquadsTimer = Callback2.Create()
		SquadsTimer:Bind(SquadsTick)
	end
	SquadsTimer:Cancel()
	SquadsTimer:Schedule(TICK)
end

function SquadsTick()
	if SquadsInSquad() or SquadsState.LayoutShown then
		SquadsUpdateArrows()
		SquadsStartTimer()
	end
end

-- Reads the squad again and redraws everything
function SquadsRefreshAll()
	SquadsState.MyName = Player.GetInfo()
	SquadsState.MyId = Player.GetTargetId()
	SquadsReadSquad()
	SquadsDropSquadmatesFromNearby()
	-- forget the menu selection if that person left
	if SquadsState.Selected ~= nil then
		local found = false
		for _, m in ipairs(SquadsState.Members) do
			if SquadsSameName(m.name, SquadsState.Selected) then
				found = true
			end
		end
		if not found then
			SquadsState.Selected = nil
		end
	end
	SquadsDrawHud()
	if SquadsInSquad() then
		SquadsStartTimer()
	end
	if SquadsState.MenuOpen then
		SquadsDrawMenu()
	end
end

-- ##########################################################################
-- Hiding the base game's squad frame
-- ##########################################################################

-- The stock squad frame (component "SquadUI") has its own "Show squad frame" option.
-- When that option changes, the game sends the message "ENABLED" to the SquadUI frame.
-- We send the same message ourselves, so the stock frame hides or shows without
-- changing the saved game setting. After /reloadui the stock frame starts from its
-- saved setting again, and we hide it again.
-- true = we hid it, false = we showed it again, nil = we never touched it
SquadsStockState = { hidden = nil }

function SquadsApplyStockFrame()
	if SquadsSettings.Show and SquadsSettings.HideStock then
		Component.PostMessage("SquadUI:Main", "ENABLED", "false")
		SquadsStockState.hidden = true
	elseif SquadsStockState.hidden then
		-- only switch it back on if we were the ones who hid it
		Component.PostMessage("SquadUI:Main", "ENABLED", "true")
		SquadsStockState.hidden = false
	end
end

-- ##########################################################################
-- Squad Menu window
-- ##########################################################################

-- Opens or closes the menu
function SquadsToggleMenu()
	if SquadsState.MenuOpen then
		SquadsCloseMenu()
	else
		SquadsOpenMenu()
	end
end

function SquadsOpenMenu()
	if SquadsState.MenuOpen or not SquadsSettings.Show then
		return
	end
	SquadsState.MenuOpen = true
	Component.SetInputMode("cursor")       -- show the mouse cursor
	Component.GetFrame("SquadMenu"):Show(true)
	if SquadsWindow ~= nil then
		SquadsWindow:Open()
	end
	SquadsRefreshAll()
	SquadsScanNearby()
	SquadsDrawMenu()
	SquadsStartMenuTimer()
end

function SquadsCloseMenu()
	if not SquadsState.MenuOpen then
		return
	end
	SquadsCtxHide()
	SquadsState.MenuOpen = false
	Component.GetFrame("SquadMenu"):Show(false)
	Component.SetInputMode("default")      -- back to normal mouse look
	if SquadsMenuTimer ~= nil then
		SquadsMenuTimer:Cancel()
	end
end

-- While the menu is open, refresh it every half second (distances change)
function SquadsStartMenuTimer()
	if SquadsMenuTimer == nil then
		SquadsMenuTimer = Callback2.Create()
		SquadsMenuTimer:Bind(SquadsMenuTick)
	end
	SquadsMenuTimer:Cancel()
	SquadsMenuTimer:Schedule(0.5)
end

SquadsMenuTicks = 0

function SquadsMenuTick()
	SquadsMenuTicks = SquadsMenuTicks + 1
	if SquadsState.MenuOpen then
		SquadsScanNearby()
		SquadsDrawMenu()
		SquadsStartMenuTimer()
	end
end

-- Looks at every target the game currently knows about, to fill the Nearby list
-- Temporary debug log (option "Squads debug log")
function SquadsDebug(text)
	if SquadsSettings.Debug then
		log("[InfoBucket Squads] " .. text)
	end
end

local function SquadsDescribe(info)
	if info == nil then
		return "info=nil"
	end
	return "type=" .. tostring(info.type) .. " name=" .. tostring(info.name) .. " isNpc=" .. tostring(info.isNpc)
		.. " deployable=" .. tostring(info.deployableType) .. " level=" .. tostring(info.level)
		.. " effLevel=" .. tostring(info.effective_level) .. " frame=" .. tostring(info.battleframe)
end

function SquadsScanNearby()
	local targets = Game.GetAvailableTargets()
	if targets == nil then
		return
	end
	for _, id in pairs(targets) do
		if SquadsState.Nearby[tostring(id)] == nil then
			SquadsDebug("scan: available target " .. tostring(id) .. " " .. SquadsDescribe(Game.GetTargetInfo(id)))
		end
		SquadsState.Nearby[tostring(id)] = id
		if SquadsState.Known[tostring(id)] == nil then
			SquadsCheckEntity(tostring(id), id)
		end
	end
end

-- Nearby players, nearest first. Each: { name, battleframe, level, distance, inSquad }
-- A real player: a character that is not an NPC, not a deployable, and whose
-- name has no "|" (objects like "3|Sunken Harbor|A45 ~" use that).
-- Wildlife (Aranha, Culex, Hisser, Chosen Drone, Skiver...) report isNpc=false,
-- but they never have a battleframe, while every real player has one.
-- So a player must also have a battleframe.
function SquadsIsPlayerInfo(info)
	if info == nil or info.type ~= "character" or info.name == nil then
		return false
	end
	if info.isNpc == true or info.deployableType ~= nil then
		return false
	end
	if string.find(info.name, "|", 1, true) ~= nil then
		return false
	end
	if info.battleframe == nil or info.battleframe == "" then
		return false
	end
	return true
end

-- Same check for a remembered player, used when the game no longer gives its info
local function SquadsKnownIsPlayer(k)
	return k ~= nil and k.battleframe ~= nil and k.battleframe ~= ""
end

-- Level shown in the Nearby tab: the effective level if the game gives one,
-- otherwise the normal level, otherwise the battleframe name.
function SquadsNearbyLevel(info)
	if info.effective_level ~= nil and tonumber(info.effective_level) ~= nil and tonumber(info.effective_level) > 0 then
		return tostring(math.floor(tonumber(info.effective_level)))
	end
	if info.level ~= nil and tonumber(info.level) ~= nil and tonumber(info.level) > 0 then
		return tostring(math.floor(tonumber(info.level)))
	end
	if info.battleframe ~= nil and info.battleframe ~= "" then
		return tostring(info.battleframe)
	end
	return "-"
end

-- Nearby should not list people who are in my squad (they are on the Squad tab).
-- Current squad members, read straight from the roster: by cleaned lower-case
-- name and by tostring(entityId). My own name and id are included too.
local function SquadsSquadLookup()
	local names, ids = {}, {}
	if SquadsState.MyName ~= nil then
		names[SquadsCleanName(SquadsState.MyName)] = true
	end
	if SquadsState.MyId ~= nil then
		ids[tostring(SquadsState.MyId)] = true
	end
	if Squad ~= nil and Squad.GetRoster ~= nil then
		local roster = Squad.GetRoster()
		if roster ~= nil and roster.members ~= nil then
			for _, m in ipairs(roster.members) do
				if m.name ~= nil then
					names[SquadsCleanName(m.name)] = true
				end
				if m.entityId ~= nil then
					ids[tostring(m.entityId)] = true
				end
			end
		end
	end
	return names, ids
end

-- True if this player (id / name / info) is in my squad right now
function SquadsIsInMySquad(key, id, name, info)
	if info ~= nil and (info.squad_member == true or info.squad_leader == true) then
		return true
	end
	local names, ids = SquadsSquadLookup()
	if id ~= nil and ids[tostring(id)] then
		return true
	end
	if key ~= nil and ids[tostring(key)] then
		return true
	end
	if name ~= nil and names[SquadsCleanName(name)] then
		return true
	end
	if name ~= nil and Squad.GetIndexOf ~= nil and Squad.GetIndexOf(name) ~= nil then
		return true
	end
	return false
end

-- Removes everyone who is in my squad from the Nearby cache
-- (for example someone who just accepted an invite).
function SquadsDropSquadmatesFromNearby()
	for key, k in pairs(SquadsState.Known) do
		if SquadsIsInMySquad(key, k.id, k.name, nil) or k.squadMember == true or k.squadLeader == true then
			SquadsDebug("nearby: removed squad mate " .. key .. " " .. tostring(k.name))
			SquadsState.Known[key] = nil
		end
	end
	for key, id in pairs(SquadsState.Nearby) do
		local info = Game.GetTargetInfo(id)
		local name = (info ~= nil) and info.name or nil
		if SquadsIsInMySquad(key, id, name, info) then
			SquadsState.Nearby[key] = nil
		end
	end
end

-- Remembers a player we could read, so they stay listed while the game
-- stops giving their info (for example while they are not targeted).
-- Squad mates are never remembered for Nearby.
function SquadsRemember(key, id, info)   -- global on purpose: SquadsOnLookAt is defined earlier in the file
	if SquadsIsInMySquad(key, id, info.name, info) then
		SquadsState.Known[key] = nil
		return
	end
	local k = SquadsState.Known[key]
	if k == nil then
		k = { id = id }
		SquadsState.Known[key] = k
	end
	k.name = info.name
	k.battleframe = info.battleframe
	k.level = SquadsNearbyLevel(info)
	k.squadMember = (info.squad_member == true)
	k.squadLeader = (info.squad_leader == true)
	k.hostile = (info.hostile == true)
end

-- Seconds clock (the stock EntityRecycler uses System.GetLocalUnixTime)
function SquadsNow()
	if System ~= nil and System.GetLocalUnixTime ~= nil then
		local t = tonumber(System.GetLocalUnixTime())
		if t ~= nil then
			return t
		end
	end
	return nil
end

local KEEP_SECONDS = 60      -- keep a lost player on the Nearby list this long

-- A player was seen right now (available, looked at, or a live position): timer back to 0
function SquadsMarkSeen(k)
	if k == nil then
		return
	end
	local now = SquadsNow()
	if now ~= nil then
		k.lastSeen = now
		k.seenTick = nil
	else
		k.seenTick = SquadsMenuTicks
	end
	k.goneAt = nil
	k.goneTicks = nil
end

-- Seconds since this player was last seen (works while the menu is closed)
function SquadsSecondsSinceSeen(k, now)
	if now ~= nil and k.lastSeen ~= nil then
		return now - k.lastSeen
	end
	if k.seenTick ~= nil then
		return (SquadsMenuTicks - k.seenTick) * 0.5
	end
	return 0
end

function SquadsIsSquadmate(k)
	if k == nil then
		return false
	end
	return k.squadMember == true or (k.name ~= nil and Squad.GetIndexOf(k.name) ~= nil)
end

-- Runs every 0.5 s, also while the menu is closed, so the 60 s countdown keeps running
function SquadsTrackNearby()
	SquadsScanNearby()
	local now = SquadsNow()
	for key, k in pairs(SquadsState.Known) do
		local id = k.id
		local at = SquadsGetMemberPosition(id)
		if at ~= nil or SquadsState.LookedKey == key then
			-- live position (or being looked at): seen now
			SquadsMarkSeen(k)
			local d = SquadsDistanceTo(at)
			if d ~= nil then
				k.lastDistance = d
			end
		elseif k.lastSeen == nil and k.seenTick == nil then
			SquadsMarkSeen(k)
		end
		if SquadsIsSquadmate(k) or SquadsIsInMySquad(key, id, k.name, nil) then
			-- squad mates are not shown on Nearby: forget them
			SquadsState.Known[key] = nil
			SquadsState.Nearby[key] = nil
		elseif SquadsSecondsSinceSeen(k, now) > KEEP_SECONDS then
			SquadsDebug("drop: " .. key .. " " .. tostring(k.name) .. " not seen for " .. KEEP_SECONDS .. "s")
			SquadsState.Known[key] = nil
			SquadsState.Nearby[key] = nil
		end
	end
end

function SquadsTrackTick()
	SquadsMenuTicks = SquadsMenuTicks + 1
	SquadsTrackNearby()
	if SquadsState.MenuOpen then
		SquadsDrawMenu()
	end
	SquadsTrackTimer:Schedule(0.5)
end

function SquadsStartTrackTimer()
	if SquadsTrackTimer == nil then
		SquadsTrackTimer = Callback2.Create()
		SquadsTrackTimer:Bind(SquadsTrackTick)
	end
	SquadsTrackTimer:Cancel()
	SquadsTrackTimer:Schedule(0.5)
end

function SquadsGetNearbyPlayers()
	local list = {}
	local myId = Player.GetTargetId()
	local seen = {}
	local now = SquadsNow()
	local function AddPlayer(id, name, battleframe, level, squadFlag, hostile, stale, lastDistance, seenAgo, lastSeen, seenTick)
		if seen[string.lower(name)] then
			return
		end
		if SquadsSameName(name, SquadsState.MyName) or tostring(id) == tostring(myId) then
			return
		end
		seen[string.lower(name)] = true
		local distance = lastDistance
		if not stale then
			distance = SquadsDistanceTo(SquadsGetMemberPosition(id)) or lastDistance
		end
		table.insert(list, {
			name = name,
			battleframe = battleframe,
			level = level,
			distance = distance,
			hostile = hostile,
			inSquad = (Squad.GetIndexOf(name) ~= nil) or squadFlag,
			stale = stale == true,
			seenAgo = seenAgo,
			lastSeen = lastSeen,
			seenTick = seenTick,
		})
	end

	-- nearby entities, plus known players the game reported as "lost"
	local candidates = {}
	for key, id in pairs(SquadsState.Nearby) do
		candidates[key] = id
	end
	for key, k in pairs(SquadsState.Known) do
		if candidates[key] == nil then
			candidates[key] = k.id
		end
	end

	for key, id in pairs(candidates) do
		local info = Game.GetTargetInfo(id)
		local k = SquadsState.Known[key]
		local lost = (SquadsState.Nearby[key] == nil)
		local available = not lost
		if info ~= nil then
			-- info can be read (also for some "lost" entities): trust it
			if SquadsIsPlayerInfo(info) then
				SquadsRemember(key, id, info)
				k = SquadsState.Known[key]
			else
				-- readable, but not a player (NPC, wildlife, deployable, object)
				if k ~= nil then
					SquadsDebug("filter: " .. key .. " no longer a player: " .. SquadsDescribe(info))
				end
				SquadsState.Known[key] = nil
				k = nil
			end
		elseif not SquadsKnownIsPlayer(k) then
			-- info can't be read and the saved entry is not a known player: drop it
			if k ~= nil then
				SquadsDebug("filter: " .. key .. " remembered without a battleframe: " .. tostring(k.name))
			end
			SquadsState.Known[key] = nil
			k = nil
		end

		if k ~= nil and (SquadsIsSquadmate(k) or SquadsIsInMySquad(key, id, k.name, info)) then
			-- in my squad: not listed on Nearby, and not kept in the cache
			SquadsState.Known[key] = nil
			k = nil
		end

		if k ~= nil then
			local at = SquadsGetMemberPosition(id)
			local looked = (SquadsState.LookedKey == key)
			do
				-- live only with a readable position or while looked at;
				-- otherwise count down from the last time they were seen
				if at ~= nil or looked then
					SquadsMarkSeen(k)
					local d = SquadsDistanceTo(at)
					if d ~= nil then
						k.lastDistance = d
					end
					AddPlayer(id, k.name, k.battleframe, k.level, k.squadMember, k.hostile, false, k.lastDistance, nil, k.lastSeen, k.seenTick)
				else
					if k.lastSeen == nil and k.seenTick == nil then
						SquadsMarkSeen(k)
					end
					local age = SquadsSecondsSinceSeen(k, now)
					if age > KEEP_SECONDS then
						SquadsDebug("drop: " .. key .. " " .. tostring(k.name) .. " not seen for " .. math.floor(age) .. "s")
						SquadsState.Known[key] = nil
						SquadsState.Nearby[key] = nil
					elseif age < 1 and available then
						-- just seen (for example just became available): still show as live
						AddPlayer(id, k.name, k.battleframe, k.level, k.squadMember, k.hostile, false, k.lastDistance, nil, k.lastSeen, k.seenTick)
					else
						AddPlayer(id, k.name, k.battleframe, k.level, k.squadMember, k.hostile, true, k.lastDistance, age, k.lastSeen, k.seenTick)
					end
				end
			end
		end
		-- info nil and never seen as a player: keep the id and check again later
	end

	-- live rows first, then the cached rows; inside each group the most recently seen player on top
	local function seenKey(p)
		if p.lastSeen ~= nil then
			return p.lastSeen
		end
		if p.seenTick ~= nil then
			return p.seenTick
		end
		return -1
	end
	table.sort(list, function(a, b)
		if a.stale ~= b.stale then
			return not a.stale
		end
		if a.stale then
			-- cached rows: shortest "ago" on top, longest "ago" at the bottom
			local aa = a.seenAgo or 999999
			local ab = b.seenAgo or 999999
			if aa ~= ab then
				return aa < ab
			end
		end
		local sa = seenKey(a)
		local sb = seenKey(b)
		if sa ~= sb then
			return sa > sb
		end
		local da = a.distance or 999999
		local db = b.distance or 999999
		if da == db then
			return string.lower(a.name) < string.lower(b.name)
		end
		return da < db
	end)
	return list
end

-- Fills one list row in the menu
function SquadsSetMenuRow(i, row)
	SquadsState.MenuRows[i] = row
	local group = Component.GetWidget("MenuRow" .. i)
	local btn = Component.GetWidget("MenuRowBtn" .. i)
	if row == nil then
		Component.GetWidget("MenuRowSel" .. i):Show(false)
		Component.GetWidget("MenuRowFrame" .. i):Show(false)
		Component.GetWidget("MenuRowLeader" .. i):Show(false)
		Component.GetWidget("MenuRowName" .. i):SetText("")
		Component.GetWidget("MenuRowCol2" .. i):SetText("")
		Component.GetWidget("MenuRowCol3" .. i):SetText("")
		Component.GetWidget("MenuRowCol4" .. i):SetText("")
		btn:Show(false)
		return
	end
	Component.GetWidget("MenuRowSel" .. i):Show(row.selected == true)
	local frame = Component.GetWidget("MenuRowFrame" .. i)
	frame:SetRegion(SquadsFrameRegion(row.battleframe))
	frame:Show(true)
	Component.GetWidget("MenuRowLeader" .. i):Show(row.isLeader == true)
	local name = Component.GetWidget("MenuRowName" .. i)
	-- leader row: name after the star (left 68); other rows: right after the frame icon (left 40)
	if row.isLeader then
		name:SetDims("left:68; width:176; top:0; height:100%")
	else
		name:SetDims("left:40; width:204; top:0; height:100%")
	end
	name:SetText(row.name)
	name:SetTextColor((row.nameColor or COLORS.WHITE):toRGB())
	local c2 = Component.GetWidget("MenuRowCol2" .. i)
	c2:SetText(row.col2 or "")
	c2:SetTextColor((row.col2Color or COLORS.WHITE):toRGB())
	local c3 = Component.GetWidget("MenuRowCol3" .. i)
	c3:SetText(row.col3 or "")
	c3:SetTextColor((row.col3Color or COLORS.WHITE):toRGB())
	local c4 = Component.GetWidget("MenuRowCol4" .. i)
	c4:SetText(row.col4 or "")
	c4:SetTextColor((row.col4Color or COLORS.WHITE):toRGB())
	-- Invite button (Nearby tab only)
	if row.invite ~= nil then
		btn:Show(true)
		local text = Component.GetWidget("MenuRowBtnText" .. i)
		text:SetText(row.inviteLabel or "Invite")
		if row.invite then
			Component.GetWidget("MenuRowBtnBg" .. i):SetParam("tint", "#2D5F86")
			text:SetTextColor(COLORS.WHITE:toRGB())
		else
			Component.GetWidget("MenuRowBtnBg" .. i):SetParam("tint", "#3A3A3A")
			text:SetTextColor(COLORS.GREY:toRGB())
		end
	else
		btn:Show(false)
	end
end

-- Sets up a bottom button: shown or not, clickable or greyed out
function SquadsSetButton(name, label, shown, enabled)
	Component.GetWidget("Btn" .. name):Show(shown)
	Component.GetWidget("Btn" .. name .. "Text"):SetText(label)
	SquadsState.Buttons[name] = (shown and enabled)
	if enabled then
		Component.GetWidget("Btn" .. name .. "Bg"):SetParam("tint", "#2D5F86")
		Component.GetWidget("Btn" .. name .. "Text"):SetTextColor(COLORS.WHITE:toRGB())
	else
		Component.GetWidget("Btn" .. name .. "Bg"):SetParam("tint", "#3A3A3A")
		Component.GetWidget("Btn" .. name .. "Text"):SetTextColor(COLORS.GREY:toRGB())
	end
end

-- ##########################################################################
-- Sorting by clicking the column headers (Squad and Nearby tabs)
-- Each tab remembers its own sort. col = nil means the default order.
-- Clicks on a column: 1st = first direction, 2nd = opposite, 3rd = default.
-- ##########################################################################
local SquadsSort = {
	Squad = { col = nil, asc = true },
	Nearby = { col = nil, asc = true },
}
-- first direction for each column: Health (Squad col 2) starts highest first
local SQUADS_SORT_FIRST_ASC = {
	Squad = { [1] = true, [2] = false, [3] = true },
	Nearby = { [1] = true, [2] = true, [3] = true, [4] = true },
}
-- Column layout of the Squad Menu list. Squad keeps its 3 columns;
-- Nearby has 4: NAME | FRAME | DISTANCE | LAST SEEN.
local SQUADS_MENU_LAYOUT = {
	Squad = {
		div = { 248, 420 },
		head = { { 58, 186 }, { 256, 160 }, { 428, 108 } },
		col2 = { 256, 160 }, col3 = { 428, 108 },
	},
	Nearby = {
		div = { 236, 346, 454 },
		head = { { 58, 174 }, { 244, 98 }, { 354, 96 }, { 462, 90 } },
		col2 = { 244, 98 }, col3 = { 354, 96 }, col4 = { 462, 90 },
	},
}
function SquadsApplyMenuLayout(tab)
	local L = SQUADS_MENU_LAYOUT[tab]
	local nearby = (tab == "Nearby")
	for d = 1, 3 do
		local div = Component.GetWidget("HeadDiv" .. d)
		if L.div[d] ~= nil then
			div:SetDims("left:" .. L.div[d] .. "; bottom:100%; width:5; height:33")
			div:Show(true)
		else
			div:Show(false)
		end
	end
	for c = 1, 4 do
		local h = L.head[c]
		if h ~= nil then
			Component.GetWidget("HeadCol" .. c):SetDims("left:" .. h[1] .. "; width:" .. h[2] .. "; top:0; height:100%")
		end
	end
	Component.GetWidget("HeadCol4"):Show(nearby)
	-- click areas between the dividers
	Component.GetWidget("HeadHit1"):SetDims("left:0; width:" .. L.div[1] .. "; top:0; height:100%")
	Component.GetWidget("HeadHit2"):SetDims("left:" .. L.div[1] .. "; width:" .. (L.div[2] - L.div[1]) .. "; top:0; height:100%")
	if nearby then
		Component.GetWidget("HeadHit3"):SetDims("left:" .. L.div[2] .. "; width:" .. (L.div[3] - L.div[2]) .. "; top:0; height:100%")
	else
		Component.GetWidget("HeadHit3"):SetDims("left:" .. L.div[2] .. "; right:100%; top:0; height:100%")
	end
	Component.GetWidget("HeadHit4"):Show(nearby)
	for i = 1, MENU_ROWS do
		Component.GetWidget("MenuRowCol2" .. i):SetDims("left:" .. L.col2[1] .. "; width:" .. L.col2[2] .. "; top:0; height:100%")
		Component.GetWidget("MenuRowCol3" .. i):SetDims("left:" .. L.col3[1] .. "; width:" .. L.col3[2] .. "; top:0; height:100%")
		local c4 = Component.GetWidget("MenuRowCol4" .. i)
		if nearby then
			c4:SetDims("left:" .. L.col4[1] .. "; width:" .. L.col4[2] .. "; top:0; height:100%")
		end
		c4:Show(nearby)
	end
end

-- Stable insertion sort (does not use the global table library)
local function SquadsSortList(list, before)
	for i = 2, #list do
		local item = list[i]
		local j = i - 1
		while j >= 1 and before(item, list[j]) do
			list[j + 1] = list[j]
			j = j - 1
		end
		list[j + 1] = item
	end
end

local function SquadsLowerName(p)
	return string.lower(tostring(p.name or ""))
end

local function SquadsNameBefore(a, b)
	return SquadsLowerName(a) < SquadsLowerName(b)
end

-- Squad STATE column: Alive, Downed, Dead, then anything else
local function SquadsStateRank(m)
	if m.state == nil or m.state == "living" then
		return 1
	elseif m.state == "incapacitated" then
		return 2
	elseif m.state == "dead" or m.state == "ghost" then
		return 3
	end
	return 4
end

local function SquadsHealthPct(m)
	if m.pct ~= nil then
		return m.pct
	end
	if m.health ~= nil and m.maxHealth ~= nil and m.maxHealth > 0 then
		return m.health / m.maxHealth
	end
	return nil
end

-- Compares two values where nil means "unknown" (always at the bottom).
-- Returns true / false if the order is decided, nil if they tie.
local function SquadsCompareKnown(a, b, asc)
	if a == nil and b == nil then
		return nil
	elseif a == nil then
		return false
	elseif b == nil then
		return true
	elseif a == b then
		return nil
	elseif asc then
		return a < b
	end
	return a > b
end

function SquadsSortSquadMembers(list)
	local s = SquadsSort.Squad
	if s.col == nil then
		return
	end
	SquadsSortList(list, function(a, b)
		local r
		if s.col == 1 then
			if SquadsLowerName(a) ~= SquadsLowerName(b) then
				r = SquadsLowerName(a) < SquadsLowerName(b)
				if s.asc then return r end
				return not r
			end
			return false
		elseif s.col == 2 then
			r = SquadsCompareKnown(SquadsHealthPct(a), SquadsHealthPct(b), s.asc)
			if r ~= nil then return r end
			r = SquadsCompareKnown(a.health, b.health, s.asc)
			if r ~= nil then return r end
		else
			r = SquadsCompareKnown(SquadsStateRank(a), SquadsStateRank(b), s.asc)
			if r ~= nil then return r end
		end
		return SquadsNameBefore(a, b)
	end)
end

function SquadsSortNearbyPlayers(list)
	local s = SquadsSort.Nearby
	if s.col == nil then
		return
	end
	SquadsSortList(list, function(a, b)
		local r
		if s.col == 1 then
			if SquadsLowerName(a) ~= SquadsLowerName(b) then
				r = SquadsLowerName(a) < SquadsLowerName(b)
				if s.asc then return r end
				return not r
			end
			return false
		elseif s.col == 2 then
			local fa = SquadsFrameName(a.battleframe)
			local fb = SquadsFrameName(b.battleframe)
			if fa == "" or fa == "-" then fa = nil else fa = string.lower(fa) end
			if fb == "" or fb == "-" then fb = nil else fb = string.lower(fb) end
			r = SquadsCompareKnown(fa, fb, s.asc)
			if r ~= nil then return r end
		elseif s.col == 3 then
			-- distance: live players with a known distance; cached or unknown at the bottom
			local da = (not a.stale) and a.distance or nil
			local db = (not b.stale) and b.distance or nil
			r = SquadsCompareKnown(da, db, s.asc)
			if r ~= nil then return r end
			if da == nil and db == nil then
				-- both unknown: most recently seen first
				local aa = a.seenAgo or 0
				local ab = b.seenAgo or 0
				if aa ~= ab then
					return aa < ab
				end
			end
		else
			-- last seen: seconds since last seen (live players = 0)
			local aa = a.stale and (a.seenAgo or 999999) or 0
			local ab = b.stale and (b.seenAgo or 999999) or 0
			if aa ~= ab then
				if s.asc then return aa < ab end
				return aa > ab
			end
		end
		return SquadsNameBefore(a, b)
	end)
end

-- Header text: arrow on the active column, brighter colour
local SQUADS_HEAD_TEXT = {
	Squad = { "NAME", "HEALTH", "STATE" },
	Nearby = { "NAME", "FRAME", "DISTANCE", "LAST SEEN" },
}
function SquadsUpdateHeaders(tab)
	local s = SquadsSort[tab]
	SquadsApplyMenuLayout(tab)
	for i = 1, 4 do
	  if SQUADS_HEAD_TEXT[tab][i] ~= nil then
		local text = SQUADS_HEAD_TEXT[tab][i]
		local w = Component.GetWidget("HeadCol" .. i)
		if s.col == i then
			w:SetText(text .. (s.asc and " ^" or " v"))
			w:SetTextColor(COLORS.WHITE:toRGB())
		else
			w:SetText(text)
			w:SetTextColor("#B8B8B8")
		end
	  end
	end
end

function SquadsOnHeaderClick(args)
	local col = tonumber(args.widget:GetTag())
	if col == nil then
		return
	end
	local tab = (SquadsState.MenuTab == "Squad") and "Squad" or "Nearby"
	local s = SquadsSort[tab]
	if s.col ~= col then
		s.col = col
		s.asc = SQUADS_SORT_FIRST_ASC[tab][col]
	elseif s.asc == SQUADS_SORT_FIRST_ASC[tab][col] then
		s.asc = not s.asc
	else
		s.col = nil
		s.asc = true
	end
	SquadsDrawMenu()
end

-- Draws the menu for the current tab
function SquadsDrawMenu()
	if SquadsWindow ~= nil then
		SquadsWindow:SetTitle("Squad")
	end
	-- tab look: the open tab uses the bright stock tab art
	local onSquad = (SquadsState.MenuTab == "Squad")
	Component.GetWidget("TabSquadBg"):SetRegion(onSquad and "btn_bg_on" or "btn_bg_off")
	Component.GetWidget("TabNearbyBg"):SetRegion(onSquad and "btn_bg_off" or "btn_bg_on")
	Component.GetWidget("TabSquadText"):SetText("Squad")
	Component.GetWidget("TabNearbyText"):SetText("Nearby")
	SquadsUpdateAutoButtons()
	Component.GetWidget("AutoInviteLabel"):SetText("Incoming Invites")
	Component.GetWidget("AutoInviteHint"):SetText("Ask / Accept / Decline")
	-- Incoming Invites controls only on the Squad tab (Nearby uses all 10 rows)
	Component.GetWidget("AutoInviteLabel"):Show(onSquad)
	Component.GetWidget("AutoInviteHint"):Show(onSquad)
	Component.GetWidget("BtnInviteFriends"):Show(onSquad)
	Component.GetWidget("BtnInviteOthers"):Show(onSquad)
	-- Nearby tab only: footnote under the list
	local note = Component.GetWidget("NearbyFootnote")
	note:SetText("Note: Look at a player once to add them to the list (held for 60s).")
	note:Show(not onSquad)
	if onSquad then
		SquadsDrawSquadTab()
	else
		SquadsDrawNearbyTab()
	end
end

-- Squad tab: members with frame, name, leader star, health and state
function SquadsDrawSquadTab()
	SquadsUpdateHeaders("Squad")
	local rows = {}
	if SquadsInSquad() then
		local members = {}
		for _, m in ipairs(SquadsState.Members) do
			members[#members + 1] = m
		end
		SquadsSortSquadMembers(members)
		for _, m in ipairs(members) do
			local row = {
				name = m.name,
				battleframe = m.battleframe,
				isLeader = m.isLeader,
				selected = SquadsSameName(m.name, SquadsState.Selected),
				nameColor = m.isMe and COLORS.STOCK_GREEN or COLORS.STOCK_BLUE,
			}
			if m.health ~= nil or m.pct ~= nil then
				local r = m.pct
				if r == nil and m.health ~= nil and m.maxHealth ~= nil and m.maxHealth > 0 then
					r = m.health / m.maxHealth
				end
				row.col2 = SquadsFormatHealth(m.health, m.maxHealth, r or 0)
			else
				row.col2 = "-"
			end
			if m.state == "incapacitated" then
				row.col3 = "Downed"
				row.col3Color = COLORS.LOW_ORANGE
			elseif m.state == "dead" or m.state == "ghost" then
				row.col3 = "Dead"
				row.col3Color = COLORS.LOW_RED
			else
				row.col3 = "Alive"
				row.col3Color = COLORS.STOCK_GREEN
			end
			if m.isMe then
				row.col3 = row.col3 .. " (you)"
			end
			table.insert(rows, row)
		end
	end
	for i = 1, MENU_ROWS do
		SquadsSetMenuRow(i, rows[i])
	end

	local empty = Component.GetWidget("MenuEmpty")
	if SquadsInSquad() then
		empty:SetText("")
	else
		empty:SetText("You are not in a squad.\nOpen the Nearby tab to invite someone.")
	end

	-- Buttons. Kick is in the right-click menu on member rows now, so the Kick button stays hidden.
	local leader = SquadsIAmLeader()
	local selectedOther = (SquadsState.Selected ~= nil) and not SquadsSameName(SquadsState.Selected, SquadsState.MyName)
	SquadsSetButton("Leave", "Leave Squad", true, SquadsInSquad())
	SquadsSetButton("JoinLeader", "Join Leader", true, SquadsInSquad() and not leader)
	SquadsSetButton("Kick", "Kick", false, false)      -- moved to the right-click menu

	local hint = Component.GetWidget("MenuHint")
	if leader and SquadsInSquad() then
		hint:SetText("You are the squad leader. Right-click a member for Add Friend / Kick.")
	elseif SquadsInSquad() then
		hint:SetText("Join Leader takes you to your squad leader's instance (when the game allows it).")
	else
		hint:SetText("")
	end
end

-- Nearby tab: players near you, nearest first, with Invite buttons
function SquadsDrawNearbyTab()
	SquadsUpdateHeaders("Nearby")
	local players = SquadsGetNearbyPlayers()
	SquadsSortNearbyPlayers(players)
	local full = #SquadsState.Members >= (Squad.GetMaxSquadSize() or 5)
	local rows = {}
	for i = 1, math.min(#players, MENU_ROWS) do
		local p = players[i]
		local row = {
			name = p.name,
			battleframe = p.battleframe,
			nameColor = p.inSquad and COLORS.STOCK_BLUE or COLORS.WHITE,
			-- FRAME: real battleframe name (bunker = Engineer, etc.)
			col2 = (p.battleframe ~= nil and p.battleframe ~= "") and SquadsFrameName(p.battleframe) or "-",
			-- DISTANCE: live distance in white
			col3 = p.distance and SquadsFormatDistance(p.distance) or "-",
			col3Color = COLORS.WHITE,
			-- LAST SEEN: "Now" while live
			col4 = "Now",
			col4Color = COLORS.WHITE,
		}
		if p.stale then
			-- lost: greyed out but still readable, last known distance with "~",
			-- and seconds since last seen in LAST SEEN
			row.nameColor = COLORS.GREY
			row.col2Color = COLORS.GREY
			row.col3Color = COLORS.GREY
			if p.distance ~= nil then
				row.col3 = "~" .. row.col3
			else
				row.col3 = "-"
			end
			row.col4Color = COLORS.GREY
			if p.seenAgo ~= nil then
				row.col4 = math.floor(p.seenAgo) .. "s"
			else
				row.col4 = "-"
			end
		end
		if p.inSquad then
			row.invite = false
			row.inviteLabel = "In squad"
		elseif full then
			row.invite = false
			row.inviteLabel = "Squad full"
		elseif SquadsInviteStillSent(p.name) then
			row.invite = false
			row.inviteLabel = "Sent"
		else
			row.invite = true
			row.inviteLabel = "Invite"
		end
		table.insert(rows, row)
	end
	for i = 1, MENU_ROWS do
		SquadsSetMenuRow(i, rows[i])
	end
	local empty = Component.GetWidget("MenuEmpty")
	if #players == 0 then
		empty:SetText("Nobody is near you right now.")
	else
		empty:SetText("")
	end
	SquadsSetButton("Leave", "Leave Squad", false, false)
	SquadsSetButton("JoinLeader", "Join Leader", false, false)
	SquadsSetButton("Kick", "Kick", false, false)
	if #players > MENU_ROWS then
		Component.GetWidget("MenuHint"):SetText("Showing the " .. MENU_ROWS .. " nearest of " .. #players .. " players.")
	else
		Component.GetWidget("MenuHint"):SetText("")
	end
end

-- Sends a squad action through the stock squad manager, so its normal checks
-- and chat messages apply (for example "only the leader can kick").
function SquadsSquadAction(action, name)
	Component.GenerateEvent("MY_SQUAD_HANDLER", { action = action, text = name or "" })
end

-- ##########################################################################
-- Squad invite rules: "Friends: ..." and "Others: ..." cycling buttons
-- ##########################################################################

local SQUADS_INVITE_NEXT = { ask = "accept", accept = "decline", decline = "ask" }
local SQUADS_INVITE_LABEL = { ask = "Ask", accept = "Accept", decline = "Decline" }
-- grey for Ask, green for Accept, red for Decline
local SQUADS_INVITE_TINT = { ask = "#3A3A3A", accept = "#2E8B3A", decline = "#8B2E2E" }

function SquadsCleanInviteRule(value)
	if value == "accept" or value == "decline" then
		return value
	end
	return "ask"
end

-- Shows both buttons with the current rule and its colour
function SquadsUpdateAutoButtons()
	local list = { { "BtnInviteFriends", "Friends", SquadsSettings.InviteFriends }, { "BtnInviteOthers", "Others", SquadsSettings.InviteOthers } }
	for _, b in ipairs(list) do
		local rule = SquadsCleanInviteRule(b[3])
		Component.GetWidget(b[1] .. "Bg"):SetParam("tint", SQUADS_INVITE_TINT[rule])
		local text = Component.GetWidget(b[1] .. "Text")
		text:SetText(b[2] .. ": " .. SQUADS_INVITE_LABEL[rule])
		if rule == "ask" then
			text:SetTextColor(COLORS.GREY:toRGB())
		else
			text:SetTextColor(COLORS.WHITE:toRGB())
		end
	end
end

-- Changes an option through our own options Liaison, so the options screen
-- shows the same value and it is saved (same way the General tick boxes work).
function SquadsSetOption(id, value)
	Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption",
		'{"id":"' .. id .. '","value":"' .. tostring(value) .. '"}')
end

-- A click moves to the next choice: Ask -> Accept -> Decline -> Ask
function SquadsOnInviteRuleButton(args)
	local tag = args.widget:GetTag()
	if tag == "InviteFriends" then
		SquadsSetOption("SquadsInviteFriends", SQUADS_INVITE_NEXT[SquadsCleanInviteRule(SquadsSettings.InviteFriends)])
	elseif tag == "InviteOthers" then
		SquadsSetOption("SquadsInviteOthers", SQUADS_INVITE_NEXT[SquadsCleanInviteRule(SquadsSettings.InviteOthers)])
	end
end

function SquadsTellUser(text)
	Component.GenerateEvent("MY_SYSTEM_MESSAGE", { text = "[InfoBucket Squads] " .. text })
end

-- A squad invite arrived. The stock Squad Manager also gets this event and shows its
-- invite popup. We wait a moment, then answer through the stock squad handler, which
-- accepts/declines and closes the popup the normal way.
SquadsAutoInvite = { SquadsTimer = nil, Leader = nil, Action = nil }

-- Is this name on your friends list? Returns true, false, or nil if the list can't be read.
-- Uses Friends.GetList(), the same call the stock Friends List uses. Each entry has player_name.
function SquadsIsFriend(name)
	if Friends == nil or Friends.GetList == nil then
		return nil
	end
	local list = Friends.GetList()
	if list == nil then
		return false     -- the stock Friends List treats "nil" as an empty list
	end
	if type(list) ~= "table" then
		return nil
	end
	for _, f in pairs(list) do
		if type(f) == "table" and SquadsSameName(f.player_name, name) then
			return true
		end
	end
	return false
end

-- True if we are in a squad with someone else (the game has no Squad.IsInSquad)
function SquadsInSquadNow()
	if Squad == nil or Squad.GetRoster == nil then
		return false
	end
	local roster = Squad.GetRoster()
	if roster == nil or roster.members == nil then
		return false
	end
	local count = 0
	for _ in pairs(roster.members) do
		count = count + 1
	end
	return count > 1
end

function OnSquadsInviteReceived(args)
	if SquadsSettings.Debug then log("[InfoBucket Squads] invite received from " .. tostring(args and args.leader)
		.. " (Friends: " .. tostring(SquadsSettings.InviteFriends) .. ", Others: " .. tostring(SquadsSettings.InviteOthers)
		.. ", Show squad " .. tostring(SquadsSettings.Show) .. ")") end
	if args == nil or args.leader == nil or not SquadsSettings.Show then
		return
	end
	local friend = SquadsIsFriend(args.leader)
	local rule, which
	if friend == true then
		rule = SquadsCleanInviteRule(SquadsSettings.InviteFriends)
		which = "Friends"
	else
		-- not a friend, or the friends list can't be read: use the Others rule
		rule = SquadsCleanInviteRule(SquadsSettings.InviteOthers)
		which = "Others"
	end
	if SquadsSettings.Debug then log("[InfoBucket Squads] invite from " .. tostring(args.leader) .. ": isFriend = " .. tostring(friend)
		.. ", rule " .. which .. " = " .. rule) end
	local action = nil
	if rule == "accept" then
		if SquadsInSquadNow() then
			if SquadsSettings.Debug then log("[InfoBucket Squads] auto accept skipped: already in a squad") end
		else
			action = "accept"
		end
	elseif rule == "decline" then
		action = "decline"
	end
	if action == nil then
		if SquadsSettings.Debug then log("[InfoBucket Squads] invite left for the stock popup") end
		return      -- let the stock popup show
	end
	if SquadsSettings.Debug then log("[InfoBucket Squads] invite: will " .. action) end
	SquadsAutoInvite.Leader = args.leader
	SquadsAutoInvite.Action = action
	if SquadsAutoInvite.Timer == nil then
		SquadsAutoInvite.Timer = Callback2.Create()
		SquadsAutoInvite.Timer:Bind(SquadsAnswerInvite)
	end
	SquadsAutoInvite.Timer:Cancel()
	SquadsAutoInvite.Timer:Schedule(0.3)
end

function SquadsAnswerInvite()
	local name = SquadsAutoInvite.Leader
	if name == nil then
		return
	end
	SquadsAutoInvite.Leader = nil
	if SquadsAutoInvite.Action == "accept" then
		if SquadsInSquadNow() then
			if SquadsSettings.Debug then log("[InfoBucket Squads] auto accept skipped: already in a squad") end
			return
		end
		-- Let the stock SquadManager accept: it accepts the last invite it showed
		-- (Squad.AcceptInvite) AND removes its "Squad Invitation" notification.
		Component.GenerateEvent("MY_SQUAD_HANDLER", { action = "accept" })
		if SquadsSettings.Debug then log("[InfoBucket Squads] auto accept " .. tostring(name) .. " (via stock SquadManager)") end
		SquadsTellUser("Auto-accepted squad invite from " .. tostring(name))
	else
		-- Let the stock SquadManager decline, so it also removes its notification
		Component.GenerateEvent("MY_SQUAD_HANDLER", { action = "decline" })
		if SquadsSettings.Debug then log("[InfoBucket Squads] auto decline " .. tostring(name) .. " (via stock SquadManager)") end
		SquadsTellUser("Auto-declined squad invite from " .. tostring(name))
	end
end

-- ##########################################################################
-- Menu clicks
-- ##########################################################################

function SquadsOnTabClick(args)
	local tag = args.widget:GetTag()
	SquadsCtxHide()
	if tag == "Squad" or tag == "Nearby" then
		SquadsState.MenuTab = tag
		if tag == "Nearby" then
			SquadsScanNearby()
		end
		SquadsDrawMenu()
	end
end

-- ##########################################################################
-- Right-click menu on player rows in the Squad window (Squad and Nearby tabs)
--   Add Friend  - sends a friend request (hidden for players already friends)
--   Kick        - squad leader only, on another squad member (Squad tab)
-- Never opens on your own row. Closes when you click anywhere else, right-click
-- again, switch tabs, or close the Squad window (Esc also closes the window).
-- ##########################################################################
local SquadsCtx = { Open = false, Name = nil, Items = {} }
local SQUADS_CTX_WIDTH = 160
local SQUADS_CTX_ITEM = 26

function SquadsCtxHide()
	SquadsCtx.Open = false
	SquadsCtx.Name = nil
	SquadsCtx.Items = {}
	local frame = Component.GetFrame("SquadContextMenu")
	if frame ~= nil then
		frame:Show(false)
	end
end

-- Small message in the system chat
local function SquadsCtxMessage(text)
	Component.GenerateEvent("MY_CHAT_MESSAGE", { channel = "system", author = "", text = text })
end

-- Shows the menu at the mouse cursor with the given items
local function SquadsCtxShow(name, items)
	local count = #items
	if count == 0 then
		return
	end
	SquadsCtx.Name = name
	SquadsCtx.Items = items
	local height = 6 + count * SQUADS_CTX_ITEM
	local x, y = 100, 100
	if Component.GetCursorPos ~= nil then
		local cx, cy = Component.GetCursorPos()
		if tonumber(cx) ~= nil and tonumber(cy) ~= nil then
			x, y = tonumber(cx), tonumber(cy)
		end
	end
	-- keep the menu on the screen
	if Component.GetScreenSize ~= nil then
		local sw, sh = Component.GetScreenSize()
		sw, sh = tonumber(sw), tonumber(sh)
		if sw ~= nil and x + SQUADS_CTX_WIDTH > sw then
			x = sw - SQUADS_CTX_WIDTH
		end
		if sh ~= nil and y + height > sh then
			y = sh - height
		end
	end
	x = math.max(0, math.floor(x))
	y = math.max(0, math.floor(y))
	Component.GetWidget("CtxBox"):SetDims("left:" .. x .. "; top:" .. y .. "; width:" .. SQUADS_CTX_WIDTH .. "; height:" .. height .. "; relative:screen")
	for k = 1, 2 do
		local item = items[k]
		local group = Component.GetWidget("CtxItem" .. k)
		group:Show(item ~= nil)
		Component.GetWidget("CtxItemBg" .. k):SetParam("alpha", 0)
		if item ~= nil then
			local text = Component.GetWidget("CtxItemText" .. k)
			text:SetText(item.label)
			if item.enabled then
				text:SetTextColor(COLORS.WHITE:toRGB())
			else
				text:SetTextColor(COLORS.GREY:toRGB())
			end
		end
	end
	SquadsCtx.Open = true
	Component.GetFrame("SquadContextMenu"):Show(true)
end

-- Right-click on a player row (or on the Invite button of a Nearby row)
function SquadsOnMenuRowRightClick(args)
	local i = tonumber(args.widget:GetTag())
	local row = i and SquadsState.MenuRows[i] or nil
	if row == nil or row.name == nil then
		return
	end
	if row.isMe == true or SquadsSameName(row.name, SquadsState.MyName) then
		return      -- never on your own row
	end
	local items = {}
	local friend = SquadsIsFriend(row.name)
	if friend == true then
		items[#items + 1] = { id = "already", label = "Already Friends", enabled = false }
	else
		items[#items + 1] = { id = "friend", label = "Add Friend", enabled = true }
	end
	if SquadsState.MenuTab == "Squad" and SquadsInSquad() and SquadsIAmLeader() then
		items[#items + 1] = { id = "kick", label = "Kick", enabled = true }
	end
	SquadsCtxShow(row.name, items)
end

function SquadsOnCtxItemClick(args)
	local k = tonumber(args.widget:GetTag())
	local item = k and SquadsCtx.Items[k] or nil
	local name = SquadsCtx.Name
	if item == nil or not item.enabled or name == nil then
		return
	end
	SquadsCtxHide()
	if item.id == "friend" then
		-- same call the stock Friends List uses to send a friend request
		if Friends ~= nil and Friends.Add ~= nil then
			Friends.Add(name)
			SquadsCtxMessage("Friend request sent to " .. name .. ".")
		end
	elseif item.id == "kick" then
		SquadsSquadAction("kick", name)
	end
	SquadsDrawMenu()
end

function SquadsOnCtxItemEnter(args)
	local k = tonumber(args.widget:GetTag())
	local item = k and SquadsCtx.Items[k] or nil
	if item ~= nil and item.enabled then
		Component.GetWidget("CtxItemBg" .. k):SetParam("alpha", 0.3)
	end
end

function SquadsOnCtxItemLeave(args)
	local k = tonumber(args.widget:GetTag())
	if k ~= nil then
		Component.GetWidget("CtxItemBg" .. k):SetParam("alpha", 0)
	end
end

-- Click anywhere outside the menu closes it
function SquadsOnCtxOutside(args)
	SquadsCtxHide()
end

function SquadsOnMenuRowClick(args)
	if SquadsState.MenuTab ~= "Squad" then
		return
	end
	local i = tonumber(args.widget:GetTag())
	local row = SquadsState.MenuRows[i]
	if row == nil then
		return
	end
	if SquadsSameName(SquadsState.Selected, row.name) then
		SquadsState.Selected = nil      -- click again to unselect
	else
		SquadsState.Selected = row.name
	end
	SquadsDrawMenu()
end

-- "Sent" stays on the Invite button for 3 seconds, then it goes back to "Invite".
-- The time is measured with the game clock System.GetClientTime (milliseconds).
-- (The old check used System.GetLocalUnixTime, which can stay still, so
-- "Sent" never ended.)
local SENT_COOLDOWN = 3
local SENT_TICKS = SENT_COOLDOWN * 2      -- 6 redraws of 0.5 s

-- Seconds from the game clock (milliseconds), used only as an extra check
local function SquadsClientSeconds()
	if System ~= nil and System.GetClientTime ~= nil then
		local v = tonumber(System.GetClientTime())
		if v ~= nil then
			return v / 1000
		end
	end
	return nil
end

local SquadsSentTimer = nil

-- 3 seconds after an invite, redraw the menu so "Sent" turns back into "Invite"
-- even if nothing else changed.
function SquadsSentTimerTick()
	if SquadsState.MenuOpen then
		SquadsDrawMenu()
	end
end

local function SquadsScheduleSentReset()
	if SquadsSentTimer == nil then
		SquadsSentTimer = Callback2.Create()
		SquadsSentTimer:Bind(SquadsSentTimerTick)
	end
	SquadsSentTimer:Cancel()
	SquadsSentTimer:Schedule(SENT_COOLDOWN + 0.05)
end

function SquadsInviteStillSent(name)
	if name == nil then
		return false
	end
	local key = string.lower(name)
	local sent = SquadsState.SentInvites[key]
	if sent == nil then
		return false
	end
	if type(sent) ~= "table" or sent.tick == nil then
		-- old value from before: let it be clicked again
		SquadsState.SentInvites[key] = nil
		return false
	end
	-- game clock (seconds): the normal check
	local now = SquadsClientSeconds()
	if now ~= nil and sent.client ~= nil then
		if now - sent.client >= SENT_COOLDOWN or now < sent.client then
			SquadsState.SentInvites[key] = nil
			return false
		end
		return true
	end
	-- no game clock: count redraws instead (about 0.5 s each)
	local ticks = SquadsMenuTicks - sent.tick
	if ticks >= SENT_TICKS or ticks < 0 then
		SquadsState.SentInvites[key] = nil
		return false
	end
	return true
end

function SquadsOnInviteClick(args)
	local i = tonumber(args.widget:GetTag())
	local row = SquadsState.MenuRows[i]
	if row ~= nil and row.invite ~= true and row.inviteLabel == "Sent" and not SquadsInviteStillSent(row.name) then
		row.invite = true      -- the 3 seconds are over
	end
	if row == nil or row.invite ~= true then
		return
	end
	SquadsSquadAction("invite", row.name)
	-- show it was sent, so it is not clicked twice
	if row.name ~= nil then
		SquadsState.SentInvites[string.lower(row.name)] = { tick = SquadsMenuTicks, client = SquadsClientSeconds() }
	end
	row.invite = false
	row.inviteLabel = "Sent"
	SquadsSetMenuRow(i, row)
	SquadsScheduleSentReset()
end

function SquadsOnInviteEnter(args)
	local i = tonumber(args.widget:GetTag())
	local row = SquadsState.MenuRows[i]
	if row ~= nil and row.invite == true then
		Component.GetWidget("MenuRowBtnBg" .. i):SetParam("tint", "#3F86BD")
	end
end

function SquadsOnInviteLeave(args)
	local i = tonumber(args.widget:GetTag())
	local row = SquadsState.MenuRows[i]
	if row ~= nil and row.invite == true then
		Component.GetWidget("MenuRowBtnBg" .. i):SetParam("tint", "#2D5F86")
	end
end

function SquadsOnMenuButton(args)
	local name = args.widget:GetTag()
	if not SquadsState.Buttons[name] then
		return      -- greyed out
	end
	if name == "Leave" then
		SquadsSquadAction("leave")
	elseif name == "JoinLeader" then
		SquadsSquadAction("joinleader")
	end
	SquadsDrawMenu()
end

function SquadsOnMenuButtonEnter(args)
	local name = args.widget:GetTag()
	if SquadsState.Buttons[name] then
		Component.GetWidget("Btn" .. name .. "Bg"):SetParam("tint", "#3F86BD")
	end
end

function SquadsOnMenuButtonLeave(args)
	local name = args.widget:GetTag()
	if SquadsState.Buttons[name] then
		Component.GetWidget("Btn" .. name .. "Bg"):SetParam("tint", "#2D5F86")
	end
end

function SquadsOnCloseClick()
	SquadsCloseMenu()
end

function SquadsOnCloseEnter()
	Component.GetWidget("MenuClose"):ParamTo("alpha", 1, 0.1)
end

function SquadsOnCloseLeave()
	Component.GetWidget("MenuClose"):ParamTo("alpha", 0.6, 0.1)
end

-- Friends button: closes the Squad Menu, then opens the stock Friends List the same way
-- the wheel menu's "View Friends List" option does.
function SquadsOnFriendsClick()
	SquadsCloseMenu()
	Component.GenerateEvent("MY_FRIENDS_LIST_HANDLER", { action = "show", panel = "friend_list" })
end

function SquadsOnFriendsEnter()
	Component.GetWidget("BtnFriendsBg"):SetParam("tint", "#3F86BD")
end

function SquadsOnFriendsLeave()
	Component.GetWidget("BtnFriendsBg"):SetParam("tint", "#2D5F86")
end

-- Esc (and the panel's own close) closes the menu
function OnSquadsEscape()
	SquadsCloseMenu()
end

-- ##########################################################################
-- Menu key
-- ##########################################################################

-- Only allow simple key names: one letter or number, or F1..F12
function SquadsCleanKeyName(text)
	if text == nil then
		return nil
	end
	local key = string.upper(string.gsub(tostring(text), "%s", ""))
	if string.find(key, "^[A-Z0-9]$") then
		return key
	end
	if string.find(key, "^F%d%d?$") then
		local num = tonumber(string.sub(key, 2))
		if num ~= nil and num >= 1 and num <= 12 then
			return key
		end
	end
	return nil
end

function SquadsBindMenuKey(text)
	local key = SquadsCleanKeyName(text)
	if key == nil then
		Component.GenerateEvent("MY_SYSTEM_MESSAGE", { text = "[InfoBucket Squads] '" .. tostring(text) .. "' is not a key I can use. Use one letter, number or F1-F12. Keeping " .. SquadsSettings.MenuKey .. "." })
		key = SquadsSettings.MenuKey
	end
	SquadsSettings.MenuKey = key
	if SquadsKeys == nil then
		SquadsKeys = UserKeybinds.Create()
		SquadsKeys:RegisterAction("InfoBucketSquadsMenu", SquadsToggleMenu, "press")
	end
	SquadsKeys:BindKey("InfoBucketSquadsMenu", key)
end

-- ##########################################################################
-- Options
-- ##########################################################################


InterfaceOptions.AddMovableFrame({
	frame = Component.GetFrame("SquadFrames"),
	label = "Squad frames",
	scalable = true,
})

InterfaceOptions.StartGroup({ id = "SquadsShow", label = "Show squad", checkbox = true, default = true, subtab = {"Squads"}})
InterfaceOptions.AddCheckBox({ id = "SquadsEnabled", label = "Show squad frames on the HUD", default = true, subtab = {"Squads"}})
InterfaceOptions.AddCheckBox({ id = "SquadsShowNumbers", label = "Show health numbers", default = true, subtab = {"Squads"}})
InterfaceOptions.AddChoiceMenu({ id = "SquadsHealthText", label = "Health text", default = "curmax", subtab = {"Squads"}})
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsHealthText", label = "Cur/Max (1313/1313)", val = "curmax" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsHealthText", label = "Cur (1313)", val = "cur" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsHealthText", label = "% (100%)", val = "pct" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsHealthText", label = "% Cur/Max (100% 1313/1313)", val = "pctcurmax" })
InterfaceOptions.AddCheckBox({ id = "SquadsShowArrows", label = "Show direction arrows and distance", default = true, subtab = {"Squads"}})
InterfaceOptions.AddCheckBox({ id = "SquadsShowBackground", label = "Show background", default = true, subtab = {"Squads"}})
InterfaceOptions.AddCheckBox({ id = "SquadsShowSelf", label = "Show yourself", default = false, subtab = {"Squads"}})
InterfaceOptions.AddCheckBox({ id = "SquadsHideStock", label = "Hide stock squad frame", default = true, subtab = {"Squads"}})
	-- Reset button (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({id="ResetSquadsPos", label="Reset position and scale", default=false, subtab = {"Squads"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Squads"}})
InterfaceOptions.AddChoiceMenu({ id = "SquadsInviteFriends", label = "Squad invites from friends", default = "ask", subtab = {"Squads"}})
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteFriends", label = "Ask me (show the invite)", val = "ask" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteFriends", label = "Accept automatically", val = "accept" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteFriends", label = "Decline automatically", val = "decline" })
InterfaceOptions.AddChoiceMenu({ id = "SquadsInviteOthers", label = "Squad invites from others", default = "ask", subtab = {"Squads"}})
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteOthers", label = "Ask me (show the invite)", val = "ask" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteOthers", label = "Accept automatically", val = "accept" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteOthers", label = "Decline automatically", val = "decline" })
InterfaceOptions.AddCheckBox({ id = "SquadsDebug", label = "Squads debug log (temporary)", default = false, subtab = {"Squads"}})
InterfaceOptions.AddTextInput({ id = "SquadsMenuKey", label = "Squad Menu key (letter, number or F1-F12)", default = "P", maxlen = 3, whitespace = false, subtab = {"Squads"}})

OnMessageOption.SquadsShow = function(value)
	SquadsSettings.Show = (value == true)
	if not SquadsSettings.Show then
		SquadsCloseMenu()
	end
	SquadsApplyStockFrame()
	SquadsDrawHud()
end
OnMessageOption.SquadsEnabled = function(value)
	SquadsSettings.Enabled = (value == true)
	SquadsDrawHud()
end
OnMessageOption.SquadsShowNumbers = function(value)
	SquadsSettings.ShowNumbers = (value == true)
	SquadsDrawHud()
end
OnMessageOption.SquadsHealthText = function(value)
	if value == "cur" or value == "pct" or value == "pctcurmax" then
		SquadsSettings.HealthText = value
	else
		SquadsSettings.HealthText = "curmax"
	end
	SquadsDrawHud()
	if SquadsState.MenuOpen then
		SquadsDrawMenu()
	end
end
OnMessageOption.SquadsShowArrows = function(value)
	SquadsSettings.ShowArrows = (value == true)
	SquadsDrawHud()
end
OnMessageOption.SquadsShowSelf = function(value)
	SquadsSettings.ShowSelf = (value == true)
	SquadsDrawHud()
end
OnMessageOption.SquadsHideStock = function(value)
	SquadsSettings.HideStock = (value == true)
	SquadsApplyStockFrame()
end
OnMessageOption.SquadsInviteFriends = function(value)
	SquadsSettings.InviteFriends = SquadsCleanInviteRule(value)
	SquadsUpdateAutoButtons()
end
OnMessageOption.SquadsInviteOthers = function(value)
	SquadsSettings.InviteOthers = SquadsCleanInviteRule(value)
	SquadsUpdateAutoButtons()
end
OnMessageOption.SquadsShowBackground = function(value)
	SquadsSettings.ShowBackground = (value == true)
	SquadsUpdateHudVisibility()
end
OnMessageOption.SquadsDebug = function(value)
	SquadsSettings.Debug = (value == true)
	if SquadsSettings.Debug then
		log("[InfoBucket Squads] debug log on")
	end
end
OnMessageOption.SquadsMenuKey = function(value)
	SquadsBindMenuKey(value)
end
-- interface options opened/closed: show example rows so the frame can be moved
local SquadsOldDisplay = OnMessageOption.__DISPLAY
OnMessageOption.__DISPLAY = function(value)
	SquadsOldDisplay(value)
	SquadsState.LayoutShown = (value == true)
	SquadsDrawHud()
	if SquadsState.LayoutShown then
		SquadsStartTimer()
	end
end
local SquadsOldLoaded = OnMessageOption.__LOADED
OnMessageOption.__LOADED = function(value)
	SquadsOldLoaded(value)
	SquadsUpdateAutoButtons()
	SquadsRefreshAll()
end

-- ##########################################################################
-- Game events
-- ##########################################################################

function SquadsInit()
	-- The Squad Menu window: stock popup frame (blue border + title), our content inside it
	SquadsWindow = PopupWindow.Create(Component.GetWidget("MenuPopup"))
	SquadsWindow:SetTitle("Squad")
	SquadsWindow.GROUP:EatMice(false)
	Component.FosterWidget(Component.GetWidget("MenuDisplay"), SquadsWindow:GetBody(), "full")

	Component.GetWidget("BtnFriendsText"):SetText("Friends")
	SquadsBindMenuKey(SquadsSettings.MenuKey)
	SquadsRefreshAll()
	SquadsStartTrackTimer()
end

function SquadsOnPlayerReady()
	SquadsRefreshAll()
	SquadsApplyStockFrame()
	SquadsScanNearby()
end

function SquadsMyHudShow(args)
	if args.reticle_scope == nil then
		SquadsState.HudShow = (args.show == true)
	end
	SquadsUpdateHudVisibility()
end

function OnSquadsChanged(args)
	SquadsRefreshAll()
end

function SquadsOnEntityAvailable(args)
	-- keep every entity; the Nearby tab checks later whether it is a real player
	if args ~= nil and args.entityId ~= nil then
		SquadsState.Nearby[tostring(args.entityId)] = args.entityId
		-- Same as the stock nameplates: read the info right when the entity becomes available
		SquadsCheckEntity(tostring(args.entityId), args.entityId)
		SquadsMarkSeen(SquadsState.Known[tostring(args.entityId)])
		SquadsDebug("available: " .. tostring(args.entityId) .. " eventType=" .. tostring(args.type) .. " " .. SquadsDescribe(Game.GetTargetInfo(args.entityId)))
	end
end
-- Reads an entity's info now and remembers it if it is a player (like the stock nameplates do on available)
function SquadsCheckEntity(key, id)
	local info = Game.GetTargetInfo(id)
	if info ~= nil and SquadsIsPlayerInfo(info) then
		SquadsRemember(key, id, info)
		SquadsDebug("remember: " .. key .. " " .. tostring(info.name))
	end
end

-- Info changed (name, frame, level): update the saved info, like the nameplates update their plate
function SquadsOnEntityInfoChanged(args)
	if args ~= nil and args.entityId ~= nil then
		local key = tostring(args.entityId)
		if SquadsState.Nearby[key] == nil and SquadsState.Known[key] == nil then
			SquadsState.Nearby[key] = args.entityId
		end
		SquadsCheckEntity(key, args.entityId)
		SquadsDebug("info changed: " .. key .. " " .. SquadsDescribe(Game.GetTargetInfo(args.entityId)))
	end
end

function SquadsOnEntityLost(args)
	if args ~= nil and args.entityId ~= nil then
		local key = tostring(args.entityId)
		SquadsDebug("lost: " .. key .. " eventType=" .. tostring(args.type) .. " " .. SquadsDescribe(Game.GetTargetInfo(args.entityId))
			.. " known=" .. tostring(SquadsState.Known[key] ~= nil and SquadsState.Known[key].name))
		SquadsState.Nearby[key] = nil
		-- a known player is not forgotten right away: the draw keeps them while
		-- their position can still be read (see SquadsGetNearbyPlayers)
		-- lost = last seen now, so the 60 s countdown starts right away (menu open or not)
		local k = SquadsState.Known[key]
		if k ~= nil and SquadsGetMemberPosition(args.entityId) == nil and SquadsState.LookedKey ~= key then
			SquadsMarkSeen(k)
		end
	end
end

-- Zone change: hide the stock frame again in case it came back
function OnSquadsEnterZone(args)
	SquadsState.Nearby = {}
	SquadsState.Known = {}
	SquadsState.SentInvites = {}
	SquadsRefreshAll()
	SquadsApplyStockFrame()
	ActionBarOnEnterZone()   -- Skill slots
end
end

BottomBarWant = BottomBarWant or { health = false, actionbar = false }

-- ##########################################################################
-- Stock health/energy hiding and "Reset position and scale" (added after 1.4)
-- ##########################################################################
do

local HideStockHealth = false   -- option "Hide the stock health bar"
local HideStockEnergy = false   -- option "Hide the stock energy bar"
local OptionsLoaded = false     -- true after the saved options have been sent

local function IsTrue(v)
	return v == true or v == "true"
end

-- Read another addon/component's saved option from the game's UI settings, e.g.
-- System.GetSettings("healthbar")["option-checkbox:enabled"].
-- Returns true/false, or nil if it was never saved (then the default applies).
local function StockOptionSaved(component)
	if System == nil or System.GetSettings == nil then
		return nil
	end
	local t = System.GetSettings(component)
	if type(t) ~= "table" then
		return nil
	end
	local v = t["option-checkbox:enabled"]
	if v == nil then
		return nil
	end
	return IsTrue(v)
end

local function InVehicle()
	return Player.IsInVehicle ~= nil and Player.IsInVehicle() == true
end

-- ---------------------------------------------------------------------------
-- Stock health. On this client the health number is on the bottom bar (UBar).
-- UBar hides itself in vehicle mode, so we send it a fake "vehicle mode" event,
-- the same way InfoActionBar and MiniHUD do. Always pass show, because UBar
-- toggles itself when show is missing.
-- The stock Health Bar (the arc beside the crosshair, off by default) listens
-- for the ENABLED message, like its own "Show Health Bar" option.
-- ---------------------------------------------------------------------------

local function ApplyStockHealth(turnOff)
	BottomBarWant.health = HideStockHealth
	if HideStockHealth then
		if not InVehicle() then
			Component.GenerateEvent("MY_VEHICLE_MODE_SHOW", {show = true, fake = true})
		end
		Component.PostMessage("HealthBar:Main", "ENABLED", "false")
	elseif turnOff then
		-- our option was just turned off: show the bottom bar again,
		-- unless we are in a vehicle (then the game keeps it hidden)
		if not InVehicle() and not BottomBarWant.actionbar then
			-- show again, unless the skill slots still want the bottom bar hidden
			Component.GenerateEvent("MY_VEHICLE_MODE_SHOW", {show = false, fake = true})
		end
		-- The Health Bar arc goes back to its own saved "Show Health Bar" setting.
		-- That setting is off by default, so only turn the arc back on if it was saved on.
		if StockOptionSaved("healthbar") == true then
			Component.PostMessage("HealthBar:Main", "ENABLED", "true")
		end
	end
end

-- ---------------------------------------------------------------------------
-- Stock energy: the Energy Bar arc beside the crosshair. It listens for the
-- ENABLED message, like its own "Show Energy Bar" option. Nothing is saved in
-- the stock settings, so after /reloadui it starts from its own option again.
-- ---------------------------------------------------------------------------
local function ApplyStockEnergy(turnOff)
	if HideStockEnergy then
		Component.PostMessage("EnergyBar:Main", "ENABLED", "false")
	elseif turnOff then
		-- back to its own saved "Show Energy Bar" setting (on by default)
		if StockOptionSaved("energybar") ~= false then
			Component.PostMessage("EnergyBar:Main", "ENABLED", "true")
		end
	end
end

-- Hide again, even if we already hid it. The game or the layout mode can show
-- the stock bars again without telling us.
local function RehideStock()
	if not OptionsLoaded then
		return
	end
	if HideStockHealth then
		ApplyStockHealth(false)
	end
	if HideStockEnergy then
		ApplyStockEnergy(false)
	end
end

-- Re-hide now and again half a second later (the game may show the stock bars
-- just after a screen closes).
local RehideTimer = Callback2.Create()
RehideTimer:Bind(RehideStock)
local function RehideStockSoon()
	RehideStock()
	RehideTimer:Reschedule(0.5)
end

OnMessageOption.HideStockHealth = function(message)
	local on = IsTrue(message)
	local wasOn = HideStockHealth
	HideStockHealth = on
	if not OptionsLoaded then
		return
	end
	if on then
		RehideStockSoon()
	elseif wasOn then
		ApplyStockHealth(true)
	end
end

OnMessageOption.HideStockEnergy = function(message)
	local on = IsTrue(message)
	local wasOn = HideStockEnergy
	HideStockEnergy = on
	if not OptionsLoaded then
		return
	end
	if on then
		RehideStockSoon()
	elseif wasOn then
		ApplyStockEnergy(true)
	end
end

local ResetChargeRingColor   -- set further down (puts the slot 4 charge ring color back to green)

-- ---------------------------------------------------------------------------
-- Reset position and scale.
-- The options library keeps each movable frame's position and scale in its own
-- tables. We find those tables through the library functions (debug.getupvalue)
-- and reset one frame the same way the options screen's "Defaults" button does.
-- ---------------------------------------------------------------------------
local function GetUpvalue(func, wanted)
	-- In this client "debug" is not the Lua debug table (it is a function),
	-- so check the type before using debug.getupvalue.
	if type(debug) ~= "table" or type(debug.getupvalue) ~= "function" or type(func) ~= "function" then
		return nil
	end
	local i = 1
	while true do
		local name, value = debug.getupvalue(func, i)
		if name == nil then
			return nil
		end
		if name == wanted then
			return value
		end
		i = i + 1
	end
end

-- Find the library's frame list and helper functions once
local LibFrames = GetUpvalue(InterfaceOptions.AddMovableFrame, "w_FRAMES")
local Lib = GetUpvalue(InterfaceOptions.AddMovableFrame, "lf")

-- Our movable frames, by frame name
local FrameList = {
	{name = "HealthInfo", frame = UI.Health.Frame},
	{name = "AmmoInfo", frame = UI.Ammo.Frame},
	{name = "EnergyInfo", frame = UI.Energy.Frame},
	{name = "TargetInfo", frame = UI.Target.Frame},
	{name = "ThumperInfo", frame = Component.GetFrame("ThumperInfo")},
	{name = "SquadFrames", frame = Component.GetFrame("SquadFrames")},
	{name = "ActionBarSlot1", frame = Component.GetFrame("ActionBarSlot1")},
	{name = "ActionBarSlot2", frame = Component.GetFrame("ActionBarSlot2")},
	{name = "ActionBarSlot3", frame = Component.GetFrame("ActionBarSlot3")},
	{name = "ActionBarSlot4", frame = Component.GetFrame("ActionBarSlot4")},
	{name = "ActionBarSlot5", frame = Component.GetFrame("ActionBarSlot5")},
	{name = "DeployablesInfo", frame = Component.GetFrame("DeployablesInfo")},
}


-- Read a saved setting. It may come back as text (JSON) or as a table/number.
local function ReadSaved(key)
	local v = Component.GetSetting(key)
	if v == nil then
		v = Component.GetSetting(string.lower(key))
	end
	if type(v) == "string" and jsontotable ~= nil then
		local t = jsontotable(v)
		if t ~= nil then
			return t
		end
	end
	return v
end

-- Ask the options library to put ALL our frames back to default, the same
-- message the options screen's "Defaults" button sends to our Liaison frame.
local function ApplyDefaultsAll()
	Component.PostMessage(Component.GetInfo() .. ":_Liaison", "ApplyDefaults", "")
end

-- Put one frame back where it was, using its saved position and scale
-- (the same way the library places a saved frame when it loads).
local function PutBack(entry, dims, scale)
	local f = entry.frame
	if f == nil then
		return
	end
	if type(dims) == "table" and dims.Xbound ~= nil and dims.Ybound ~= nil then
		f:SetDims(dims.Xbound .. ":" .. dims.Xpct .. "%; " .. dims.Ybound .. ":" .. dims.Ypct .. "%; height:_; width:_;")
		Component.SaveSetting("FrameDims:" .. entry.name, dims)
	end
	scale = tonumber(scale)
	if scale ~= nil then
		local k = scale / 100
		f:SetParam("ScaleX", k)
		f:SetParam("ScaleY", k)
		Component.SaveSetting("FrameScale:" .. entry.name, scale)
	end
end

-- Put one movable frame back to its start position and 100% scale.
-- Way 1: use the library's own tables (only if debug.getupvalue exists).
-- Way 2: let the library reset all frames, then put the other frames back
--        where they were. The library forgets the old scale of those other
--        frames until /reloadui, so scrolling one of them before that can
--        make it jump back to 100%.
local function ResetOneFrame(frameName)
	-- frameName can be one frame name, or a list of frame names (the skill slots)
	local wantedSet = {}
	if type(frameName) == "table" then
		for _, n in ipairs(frameName) do wantedSet[string.lower(n)] = true end
	else
		wantedSet[string.lower(frameName)] = true
	end
	if LibFrames ~= nil and Lib ~= nil then
		for name, frame in pairs(LibFrames) do
			if wantedSet[string.lower(name)] then
				if frame.scalable then
					frame.currentScale = 100
					frame.savedScale = 100
				end
				Lib.ApplyScale(name)
				Lib.MoveToDims(name, frame.FRAME:GetInitialDims())
				Lib.MoveToDims(name, Lib.GetBindings(name) .. Lib.GetHeightWidth(name))
				frame.savedDims = frame.currentDims
				Component.SaveSetting("FrameScale:" .. name, nil)
				Component.SaveSetting("FrameDims:" .. name, nil)
			end
		end
		return true
	end

	-- Way 2
	local others = {}
	for _, entry in ipairs(FrameList) do
		if not wantedSet[string.lower(entry.name)] then
			table.insert(others, {
				entry = entry,
				dims = ReadSaved("FrameDims:" .. entry.name),
				scale = ReadSaved("FrameScale:" .. entry.name),
			})
		end
	end
	ApplyDefaultsAll()
	for _, o in ipairs(others) do
		PutBack(o.entry, o.dims, o.scale)
	end
	return true
end

local function ResetAllFrames()
	if LibFrames ~= nil then
		local names = {}
		for name in pairs(LibFrames) do
			table.insert(names, name)
		end
		for _, name in ipairs(names) do
			ResetOneFrame(name)
		end
	else
		ApplyDefaultsAll()
	end
end

-- Which frame each section's reset box belongs to
local ResetBoxes = {
	ResetHealthPos = "HealthInfo",
	ResetAmmoPos = "AmmoInfo",
	ResetEnergyPos = "EnergyInfo",
	ResetTargetPos = "TargetInfo",
	ResetThumperPos = "ThumperInfo",
	ResetSquadsPos = "SquadFrames",
	ResetAllPos = "*",
	-- the Skill slots section: all 5 slot frames together
	ResetActionBarPos = { "ActionBarSlot1", "ActionBarSlot2", "ActionBarSlot3", "ActionBarSlot4", "ActionBarSlot5" },
}

for id, frameName in pairs(ResetBoxes) do
	OnMessageOption[id] = function(message)
		-- ignore the saved value the options send when they load
		if not OptionsLoaded then
			return
		end
		if frameName == "*" then
			ResetAllFrames()
		else
			ResetOneFrame(frameName)
		end
		-- Skill Slots reset and General "Reset all" also put the charge ring color back to default
		if (id == "ResetActionBarPos" or id == "ResetAllPos") and ResetChargeRingColor then
			ResetChargeRingColor()
		end
	end
end

-- ---------------------------------------------------------------------------
-- Hook into the existing option callbacks and events
-- ---------------------------------------------------------------------------
local OldLoaded = OnMessageOption.__LOADED
OnMessageOption.__LOADED = function(message)
	if OldLoaded ~= nil then
		OldLoaded(message)
	end
	OptionsLoaded = true
	RehideStockSoon()
end

local OldDisplay = OnMessageOption.__DISPLAY
OnMessageOption.__DISPLAY = function(message)
	if OldDisplay ~= nil then
		OldDisplay(message)
	end
	-- layout mode can show the stock bars again: hide them again when it closes
	if not IsTrue(message) then
		RehideStockSoon()
	end
end

local OldPlayerReady = OnPlayerReady
OnPlayerReady = function(args)
	OldPlayerReady(args)
	RehideStockSoon()
end

local OldHudShow = MyHudShow
MyHudShow = function(args)
	OldHudShow(args)
	if args == nil or args.reticle_scope == nil then
		if args == nil or IsTrue(args.show) or args.show == nil then
			RehideStockSoon()
		end
	end
end

local OldSeatChange = OnSeatChange
OnSeatChange = function(args)
	OldSeatChange(args)
	-- leaving a vehicle shows the bottom bar again
	RehideStockSoon()
end

-- Shared with the Deployables module at the end of this file (this reset code
-- sits inside its own do...end block, so its local names are not visible there).
IB_ResetOneFrame = ResetOneFrame
IB_OptionsLoaded = function() return OptionsLoaded end

end

-- ##########################################################################
-- Skill slots module (merged from InfoActionBar 0.1, commit 91c65db)
-- 5 Steam-style action slots: abilities 1-4 plus the display-only calldown slot 5.
-- Kept in its own block so its local names cannot clash with the rest of InfoBucket.
-- ##########################################################################
do
require "lib/lib_Slash"            -- the /iab chat command (debug only)

-- Steam calls it "Tooltip", ARES calls it "ToolTip". Same thing.
Tooltip = Tooltip or ToolTip

-- Who wants the stock bottom bar (UBar) hidden? Shared with InfoBucket's
-- "Hide the stock health bar" option, so one of them showing the bar again
-- does not undo the other one's hiding.
BottomBarWant = BottomBarWant or { health = false, actionbar = false }
-- ----------------------------------------------------------------------------
-- Settings you can change in the options tab (these are the defaults)
-- ----------------------------------------------------------------------------
local Settings = {
	Enabled = true,          -- master switch
	HideStock = true,        -- hide the stock bottom bar (UBar) and the stock Charge Bar
	Debug = false,           -- write "[InfoActionBar]" lines to console.log
	ChargeDisplay = "both",  -- slot 4 charge: "ring", "percent" or "both"
	ChargeRingColor = {tint = "5AE332", alpha = 1},  -- slot 4 charge ring color (alpha = Color Picker Alpha slider)
	ChargeRingBrightness = 100,  -- slot 4 charge ring brightness, 25..200%
	ChargesMultiDeployTurret = 0,   -- Skill Charges: 0 = Auto, 1 = Off, 2-6 = custom max charges
}

local KEY_LABELS = {[187] = "=", [189] = "-", [220] = "\\"}
local SLOTS = 5
local SLOT_SIZE = 60     -- one slot circle (the slot frame is bigger, see InfoActionBar.xml)

-- ----------------------------------------------------------------------------
-- Widgets and state
-- ----------------------------------------------------------------------------
local frames = {}         -- the 5 slot frames (each one is movable on its own)
for i = 1, SLOTS do frames[i] = Component.GetFrame("ActionBarSlot" .. i) end

local slots = {}          -- the 5 slot widgets (1-4 abilities, 5 calldown)
local inZone, hudVisible, ready = false, true, false
local inVehicle, spectating = false, false
local stockHidden = false    -- true while WE keep the stock UBar hidden

local refreshTimer = Callback2.Create()
local tickTimer = Callback2.Create()

-- ----------------------------------------------------------------------------
-- Small helpers
-- ----------------------------------------------------------------------------
local function debugLog(text)
	if Settings.Debug then log("[InfoActionBar] " .. tostring(text)) end
end

-- Options can hand us true/false or the text "true"/"false". Text "false" counts as yes in Lua,
-- so turn it into a real true/false.
local function toBool(v)
	return not (v == false or v == nil or v == "false" or v == 0 or v == "0")
end

local function tell(text)
	Component.GenerateEvent("MY_SYSTEM_MESSAGE", {text = "[InfoActionBar] " .. text})
end

-- Turns a key code into the text shown on the slot.
local function keyLabel(code)
	code = tonumber(code) or 0
	if KEY_LABELS[code] then return KEY_LABELS[code] end
	if code >= 48 and code <= 57 then return tostring(code - 48) end       -- 0-9
	if code >= 65 and code <= 90 then return string.char(code) end         -- A-Z
	if code >= 96 and code <= 105 then return "N" .. (code - 96) end       -- numpad 0-9
	if code >= 112 and code <= 123 then return "F" .. (code - 111) end     -- F1-F12
	if System and System.GetKeycodeString then
		return System.GetKeycodeString(code) or ("#" .. code)
	end
	return "#" .. code
end

-- Text for a key code: the game's own name if we can get it, else our table.
local function bindLabel(code)
	code = tonumber(code)
	if not code or code <= 0 then return nil end
	if System and System.GetKeycodeString and not KEY_LABELS[code] then
		local name = System.GetKeycodeString(code)
		if type(name) == "string" and name ~= "" then return name end
	end
	return keyLabel(code)
end

local function spectatingNow()
	if spectating then return true end
	return Player.IsSpectating ~= nil and Player.IsSpectating() == true
end

local function playable()
	return Settings.Enabled and ready and inZone and hudVisible and not inVehicle
		and not spectatingNow() and Player.IsReady()
end

-- ----------------------------------------------------------------------------
-- Options tab. Each slot frame is movable and remembers where you put it.
-- ----------------------------------------------------------------------------
InterfaceOptions.NotifyOnLoaded(true)
InterfaceOptions.NotifyOnDisplay(true)   -- tell us when the Interface options tab opens/closes
for i = 1, SLOTS do
	local label = "Skill slot " .. i
	if i == 5 then label = "Skill slot 5 (calldown)" end
	InterfaceOptions.AddMovableFrame({frame = frames[i], label = label, scalable = true})
end

-- Skill slots section in InfoBucket's Interface options (ActionBar prefix keeps the ids unique)
InterfaceOptions.StartGroup({id = "ActionBarEnabled", label = "Show skill slots", checkbox = true, default = Settings.Enabled, subtab = {"Skill Slots"}})
InterfaceOptions.AddCheckBox({id = "ActionBarHideStock", label = "Hide the stock bottom bar and charge bar", default = Settings.HideStock, subtab = {"Skill Slots"},
	tooltip = "Also hides the other widgets on the stock bottom bar: health, ammo and energy. Turn this off to bring them back."})
InterfaceOptions.AddCheckBox({id = "ActionBarDebug", label = "Debug log (console.log)", default = Settings.Debug, subtab = {"Skill Slots"}})
-- slot 4 (H.K.M.) charge: show the green ring, the percent, or both
InterfaceOptions.AddChoiceMenu({id = "ActionBarChargeDisplay", label = "Slot 4 charge display", default = Settings.ChargeDisplay, subtab = {"Skill Slots"}})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeDisplay", val = "ring", label = "Charge Ring", subtab = {"Skill Slots"}})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeDisplay", val = "percent", label = "Percent", subtab = {"Skill Slots"}})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeDisplay", val = "both", label = "Both", subtab = {"Skill Slots"}})
-- color of the slot 4 charge ring (green by default)
if InterfaceOptions.AddColorPicker then
	InterfaceOptions.AddColorPicker({id = "ActionBarChargeRingColor", label = "Charge ring color", default = {tint = "5AE332", alpha = 1}, subtab = {"Skill Slots"},
		tooltip = "Color of the slot 4 charge ring while it is charging. When the H.K.M. is full the ring uses a brighter version of this color. The Alpha slider in the color picker makes the ring see-through."})
end
-- brightness of the slot 4 charge ring: below 100% fades it, above 100% makes it glow brighter
InterfaceOptions.AddSlider({id = "ActionBarChargeRingBrightness", label = "Charge ring brightness", default = Settings.ChargeRingBrightness, min = 25, max = 200, inc = 5, suffix = "%", subtab = {"Skill Slots"},
	tooltip = "Below 100% the charge ring fades. Above 100% extra copies of the ring are drawn on top so it glows brighter."})
-- Reset button (made from a tick box, because this client has no option buttons)
InterfaceOptions.AddCheckBox({id = "ResetActionBarPos", label = "Reset position and scale", default = false, subtab = {"Skill Slots"},
	tooltip = "Tick this box to put all 5 skill slots back where they started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

-- Skill Charges: max charges for each skill (all tiers of the skill together)
InterfaceOptions.StartGroup({label = "Skill Charges", subtab = {"Skill Slots"}})
InterfaceOptions.AddSlider({id = "ActionBarChargesMultiDeployTurret", label = "Multi Deploy Turret", default = 0, min = 0, max = 6, inc = 1, subtab = {"Skill Slots"},
	tooltip = "How many charges Multi Deploy Turret has (all tiers: base, I, II, III...). 0 = Auto (3 for base/I/II, 4 for III+), 1 = Off, 2-6 = Custom max charges."})
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

-- Option ids in InfoBucket -> the names the InfoActionBar code uses
local OPTION_NAMES = {
	ActionBarEnabled = "Enabled",
	ActionBarHideStock = "HideStock",
	ActionBarDebug = "Debug",
	ActionBarChargeDisplay = "ChargeDisplay",
	ActionBarChargeRingColor = "ChargeRingColor",
	ActionBarChargeRingBrightness = "ChargeRingBrightness",
	ActionBarChargesMultiDeployTurret = "ChargesMultiDeployTurret",
}

-- ----------------------------------------------------------------------------
-- Slot drawing
-- ----------------------------------------------------------------------------
local function makeSlot(index)
	-- the slot circle sits in the middle of its frame, with room around it for the rings
	local root = Component.CreateWidget("IABSlot", frames[index])
	-- slot 4's frame is 26 px taller at the top (room for the percent above the circle),
	-- so its circle starts 26 px lower inside the frame and stays in the same place on screen
	local top = 12
	-- slots 1-4 have 26 px extra room at the top for the percent or charge number
	if index <= 4 then top = 38 end
	root:SetDims("center-x:50%; top:" .. top .. "; width:" .. SLOT_SIZE .. "; height:" .. SLOT_SIZE)
	local focus = root:GetChild("focus") or root
	local SLOT = {
		index = index,
		isCalldown = index > 4,
		ROOT = root,
		FOCUS = focus,
		PLATE = focus:GetChild("plate"),
		INNER = focus:GetChild("inner"),
		ICON = focus:GetChild("icon"),
		WEB = focus:GetChild("web"),
		CD_BACK = focus:GetChild("cd_back"),
		CD_ARC = focus:GetChild("cd_arc"),
		RING = focus:GetChild("ring"),
		CHROME = focus:GetChild("chrome"),
		-- the selection ring is drawn 3 times on top of itself to look brighter
		CHOSEN = { focus:GetChild("chosen"), focus:GetChild("chosen2"), focus:GetChild("chosen3") },
		CD_TEXT = focus:GetChild("cd_text"),
		CD_OUTLINE = {                         -- black copies behind the cooldown countdown
			focus:GetChild("cd_o1"), focus:GetChild("cd_o2"), focus:GetChild("cd_o3"), focus:GetChild("cd_o4"),
		},
		COUNT = focus:GetChild("count"),
		KEY = focus:GetChild("keybox"):GetChild("key"),
		CHARGE_RING_BG = focus:GetChild("charge_ring_bg"),   -- dark track behind the slot 4 charge ring
		CHARGE_RING = focus:GetChild("charge_ring"),   -- slot 4 charge: sprite sheet ring (frames c1..c100)
		CHARGE_BOOST = {focus:GetChild("charge_ring_boost"), focus:GetChild("charge_ring_boost2")},   -- extra copies for brightness above normal
		NUM = focus:GetChild("charge_num"),    -- charges left, big, in the middle
		NUM_OUTLINE = {                        -- black copies behind the charge number
			focus:GetChild("charge_num_o1"), focus:GetChild("charge_num_o2"),
			focus:GetChild("charge_num_o3"), focus:GetChild("charge_num_o4"),
		},
		PCT = focus:GetChild("charge_pct"),    -- slot 4 charge percent
		PCT_BG = focus:GetChild("charge_pct_bg"),
		PCT_OUTLINE = {                        -- black copies behind the percent (dark outline)
			focus:GetChild("charge_pct_o1"),
			focus:GetChild("charge_pct_o2"),
			focus:GetChild("charge_pct_o3"),
			focus:GetChild("charge_pct_o4"),
		},
	}
	-- The calldown slot uses the chrome ring from the Steam mission icons,
	-- ability slots use the Steam action bar ring.
	SLOT.CHROME:Show(SLOT.isCalldown)
	SLOT.INNER:Show(SLOT.isCalldown)
	SLOT.RING:Show(not SLOT.isCalldown)
	return SLOT
end

-- Show or hide the cooldown countdown together with its black outline
local function showCooldownText(SLOT, alpha)
	SLOT.CD_TEXT:SetParam("alpha", alpha)
	for _, w in ipairs(SLOT.CD_OUTLINE) do w:SetParam("alpha", alpha) end
end

-- Show or hide the charge number together with its black outline
local function showChargeNumber(SLOT, show)
	SLOT.NUM:Show(show)
	for _, w in ipairs(SLOT.NUM_OUTLINE) do w:Show(show) end
end

-- Start or stop the cooldown circle on a slot
local function setCooldown(SLOT, remaining, total)
	remaining, total = tonumber(remaining) or 0, tonumber(total) or 0
	if remaining > 0.05 and total > 0 then
		-- Only restart the animation when the cooldown really changed
		if SLOT.cdTotal ~= total or not SLOT.inCooldown or math.abs((SLOT.cdRemaining or 0) - remaining) > 1 then
			local pct = 1 - remaining / total
			SLOT.CD_ARC:Show(true)
			SLOT.CD_BACK:Show(true)
			SLOT.CD_ARC:SetParam("end-angle", -180 + pct * 360)
			SLOT.CD_ARC:ParamTo("end-angle", 180, remaining)
			SLOT.CD_TEXT:StartTimer(remaining, true)
			for _, w in ipairs(SLOT.CD_OUTLINE) do w:StartTimer(remaining, true) end
			showCooldownText(SLOT, 1)
			SLOT.ICON:SetParam("saturation", 0.2)
			SLOT.WEB:SetParam("alpha", 0.45)
		end
		SLOT.inCooldown, SLOT.cdTotal, SLOT.cdRemaining = true, total, remaining
	elseif SLOT.inCooldown then
		SLOT.inCooldown, SLOT.cdTotal, SLOT.cdRemaining = false, nil, nil
		SLOT.CD_ARC:Show(false)
		SLOT.CD_BACK:Show(false)
		showCooldownText(SLOT, 0)
		SLOT.ICON:SetParam("saturation", 1)
		SLOT.WEB:SetParam("alpha", 1)
	end
end

local function cooldownFor(abilityId)
	if not abilityId then return 0, 0 end
	local state = Player.GetAbilityState(abilityId)
	if type(state) ~= "table" or type(state.requirements) ~= "table" then return 0, 0 end
	return state.requirements.remainingCooldown, state.requirements.totalCooldown
end

local function setWebIcon(SLOT, url)
	if SLOT.url == url then return end
	SLOT.url = url
	if url then
		SLOT.WEB:SetUrl(url)
		SLOT.WEB:Show(true)
	else
		SLOT.WEB:ClearUrl()
		SLOT.WEB:Show(false)
	end
end

-- ----------------------------------------------------------------------------
-- Ability charges. Some abilities (like the Multi Turret) have more than one charge.
-- The charges left are in Player.GetAbilityState(abilityId).requirements.chargeCount
-- (the same field the Steam 3dActionBar shows as a number). The game does not give
-- the maximum, so we remember the highest count seen for each ability. An ability
-- is treated as multi-charge once its count has been above 1 at least once.
-- The charges left are shown as a big number in the middle of the slot. When all
-- charges are used (0), the cooldown countdown stays in the middle instead.
-- ----------------------------------------------------------------------------
local multiCharge = {}    -- [abilityId] = true once the ability had more than 1 charge
local lastChargeLog = {}  -- [slot] = last debug text, so the log is not spammed

local function chargesLeft(abilityId)
	if not abilityId then return nil end
	local state = Player.GetAbilityState(abilityId)
	if type(state) ~= "table" or type(state.requirements) ~= "table" then return nil end
	return tonumber(state.requirements.chargeCount)
end

-- Debug: write the whole Player.GetAbilityState table (one level deep) once per ability,
-- so we can see which field holds the charges on this client.
local dumpedState = {}
local function dumpAbilityState(SLOT, abilityId)
	abilityId = tonumber(abilityId) or abilityId
	if not Settings.Debug or not abilityId or dumpedState[abilityId] then return end
	dumpedState[abilityId] = true
	local state = Player.GetAbilityState(abilityId)
	local parts = {}
	if type(state) == "table" then
		for k, v in pairs(state) do
			if type(v) == "table" then
				local inner = {}
				for k2, v2 in pairs(v) do inner[#inner + 1] = tostring(k2) .. "=" .. tostring(v2) end
				table.sort(inner)
				parts[#parts + 1] = tostring(k) .. "={" .. table.concat(inner, ", ") .. "}"
			else
				parts[#parts + 1] = tostring(k) .. "=" .. tostring(v)
			end
		end
	else
		parts[#parts + 1] = "state is " .. type(state)
	end
	table.sort(parts)
	debugLog("dump slot " .. SLOT.index .. " ability " .. tostring(abilityId) .. ": " .. table.concat(parts, " "))
	local info = Player.GetAbilityInfo(abilityId)
	if type(info) == "table" then
		local ip = {}
		for k, v in pairs(info) do ip[#ip + 1] = tostring(k) .. "=" .. tostring(v) end
		table.sort(ip)
		debugLog("dump info " .. tostring(abilityId) .. ": " .. table.concat(ip, ", "))
	end
end

-- Debug log: what the game says about this ability (only when the value changes)
local function logChargeState(SLOT, abilityId)
	if not Settings.Debug then return end
	dumpAbilityState(SLOT, abilityId)
	local state = abilityId and Player.GetAbilityState(abilityId) or nil
	local req = type(state) == "table" and state.requirements or nil
	local text = "slot " .. SLOT.index .. " ability " .. tostring(abilityId) .. " chargeCount=" .. tostring(type(req) == "table" and req.chargeCount or nil)
	if type(req) == "table" then
		local keys = {}
		for k, v in pairs(req) do keys[#keys + 1] = tostring(k) .. "=" .. tostring(v) end
		table.sort(keys)
		text = text .. " requirements{" .. table.concat(keys, ", ") .. "}"
	else
		text = text .. " (no requirements)"
	end
	if lastChargeLog[SLOT.index] ~= text then
		lastChargeLog[SLOT.index] = text
		debugLog(text)
	end
end

-- ----------------------------------------------------------------------------
-- Self-counted charges.
-- ARES never reports requirements.chargeCount, so we count charges ourselves for
-- abilities listed here. Add more lines to give other abilities charges.
-- What the log shows for the Multi Deploy Turret (3 charges):
--   * each use sends ON_ABILITY_USED; the first uses have cooldown 0,
--     the use that spends the last charge has a cooldown of about 28 s
--   * recharges run one after another: the next charge starts recharging when the previous one is back
--   * a short 0.3 s cooldown on all slots is a global cooldown, not a use
-- ----------------------------------------------------------------------------
local MULTI_CHARGE_IDS = {
	[34629] = 3,                 -- Multi Deploy Turret
}
local MULTI_CHARGE_NAMES = {
	["Multi Deploy Turret"] = 3, -- same ability, matched by name
}

-- Skill name without its tier: "Multi Deploy Turret III" -> "Multi Deploy Turret"
-- (removes a trailing roman numeral I, II, III, IV, V ... after a space)
local ROMAN = { I = 1, II = 2, III = 3, IV = 4, V = 5, VI = 6 }
local function skillBaseName(name)
	if name == nil then return nil end
	local s = tostring(name):gsub("%s+$", "")
	local head, tier = string.match(s, "^(.-)%s+(%a+)$")
	if head ~= nil and ROMAN[string.upper(tier)] ~= nil and head ~= "" then
		return head
	end
	return s
end

-- Tier number from the name: no numeral = 0, I = 1, II = 2, III = 3 ...
local function skillTier(name)
	if name == nil then return 0 end
	local tier = string.match(tostring(name):gsub("%s+$", ""), "%s+(%a+)$")
	return (tier and ROMAN[string.upper(tier)]) or 0
end

-- Auto max charges for known multi-charge skills (by base name and tier)
local function autoCharges(name)
	if name == nil then return nil end
	if string.lower(skillBaseName(name)) == "multi deploy turret" then
		if skillTier(name) >= 3 then return 4 end   -- III, IV ...
		return 3                                   -- base, I, II
	end
	return nil
end

-- If the game ever reports a max charge count, use it (ARES-35 does not seem to)
local function apiMaxCharges(abilityId)
	local info = Player.GetAbilityInfo(abilityId)
	if type(info) == "table" then
		for _, k in ipairs({ "maxCharges", "max_charges", "charges" }) do
			local v = tonumber(info[k])
			if v and v > 1 then return v end
		end
	end
	local state = Player.GetAbilityState(abilityId)
	local req = type(state) == "table" and state.requirements or nil
	if type(req) == "table" then
		local v = tonumber(req.maxCharges or req.maxChargeCount)
		if v and v > 1 then return v end
	end
	return nil
end


-- Skill Charges: read the equipped item too (Game.GetItemInfoByType), like the
-- Battleframe Garage does. The Garage shows item names such as "Multi Turret II",
-- while the ability name can be "Multi Deploy Turret" without the tier.
local function slottedInfoForAbility(abilityId, slot)
	local abilities = Player.GetAbilities()
	local slotted = type(abilities) == "table" and abilities.slotted or nil
	if type(slotted) ~= "table" then return nil, nil end
	slot = tonumber(slot)
	if slot and slot >= 1 and slot <= 4 then
		local s = slotted[slot]
		if type(s) == "table" then return s, slot end
	end
	local want = tonumber(abilityId) or abilityId
	for i = 1, 4 do
		local s = slotted[i]
		if type(s) == "table" and s.abilityId and (tonumber(s.abilityId) or s.abilityId) == want then
			return s, i
		end
	end
	return nil, nil
end

local function itemInfoForSlotInfo(slotInfo)
	if type(slotInfo) ~= "table" or not slotInfo.itemTypeId then return nil end
	if not Game or not Game.GetItemInfoByType then return nil end
	local info = Game.GetItemInfoByType(slotInfo.itemTypeId)
	if type(info) == "table" then return info end
	return nil
end

-- Base names (lower case, tier removed) that are the Multi Deploy Turret skill.
local MULTI_BASE_NAMES = {
	["multi deploy turret"] = true,
	["multi turret"] = true,
}

local function isMultiDeployName(name)
	if name == nil then return false end
	local base = skillBaseName(name)
	return base ~= nil and MULTI_BASE_NAMES[string.lower(base)] == true
end

-- Only exact, safe attribute labels are read as a charge/turret cap.
-- Duration, damage, cooldown, range and the like are never used.
local SAFE_CAP_LABELS = {
	["max charges"] = true,
	["charges"] = true,
	["max turrets"] = true,
	["max deployables"] = true,
	["turret limit"] = true,
	["deployable limit"] = true,
}

local function attributeCap(itemInfo)
	if type(itemInfo) ~= "table" or type(itemInfo.attributes) ~= "table" then return nil end
	for _, attr in pairs(itemInfo.attributes) do
		if type(attr) == "table" then
			local label = attr.display_name or attr.name
			if type(label) == "string" and SAFE_CAP_LABELS[string.lower(label)] then
				local v = tonumber(attr.value)
				if v and v >= 2 and v <= 6 and v == math.floor(v) then return v end
			end
		end
	end
	return nil
end

local function attributeText(itemInfo)
	if type(itemInfo) ~= "table" or type(itemInfo.attributes) ~= "table" then return "(none)" end
	local parts = {}
	for k, attr in pairs(itemInfo.attributes) do
		if type(attr) == "table" then
			local label = attr.display_name or attr.name or k
			parts[#parts + 1] = tostring(label) .. "=" .. tostring(attr.value)
		else
			parts[#parts + 1] = tostring(k) .. "=" .. tostring(attr)
		end
	end
	if #parts == 0 then return "(none)" end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function tierLevelText(itemInfo)
	if type(itemInfo) == "table" and type(itemInfo.tier) == "table" and itemInfo.tier.level ~= nil then
		return tostring(itemInfo.tier.level)
	end
	return "nil"
end

-- Debug: log the slotted skills and their equipped items once per loadout change.
local lastSkillDumpSig = nil
local BACKPACK_SLOT_TO_ABILITY = { [7] = 1, [8] = 2, [9] = 3, [6] = 4 }
local function dumpSlottedItems()
	if not Settings.Debug then return end
	local abilities = Player.GetAbilities()
	local slotted = type(abilities) == "table" and abilities.slotted or nil
	if type(slotted) ~= "table" then return end
	local sigParts = {}
	for i = 1, 4 do
		local s = slotted[i]
		if type(s) == "table" then
			sigParts[#sigParts + 1] = tostring(s.abilityId) .. "/" .. tostring(s.itemTypeId)
		else
			sigParts[#sigParts + 1] = "-"
		end
	end
	local loadout = Player.GetCurrentLoadout and Player.GetCurrentLoadout() or nil
	local backpack = type(loadout) == "table" and type(loadout.modules) == "table" and loadout.modules.backpack or nil
	local byAbility = {}
	if type(backpack) == "table" then
		for _, gear in pairs(backpack) do
			if type(gear) == "table" then
				local ab = BACKPACK_SLOT_TO_ABILITY[tonumber(gear.slot_type_id) or -1]
				if ab then
					byAbility[ab] = gear
					sigParts[#sigParts + 1] = "b" .. ab .. "=" .. tostring(gear.item_guid)
				end
			end
		end
	end
	local sig = table.concat(sigParts, "|")
	if sig == lastSkillDumpSig then return end
	lastSkillDumpSig = sig

	debugLog("skill items dump: loadout " .. tostring(type(loadout) == "table" and loadout.name or nil))
	for i = 1, 4 do
		local s = slotted[i]
		if type(s) == "table" and s.abilityId then
			local abInfo = Player.GetAbilityInfo(s.abilityId)
			local itemInfo = itemInfoForSlotInfo(s)
			debugLog("skill items slot " .. i
				.. ": abilityId=" .. tostring(s.abilityId)
				.. " itemTypeId=" .. tostring(s.itemTypeId)
				.. " abilityName=" .. tostring(type(abInfo) == "table" and abInfo.name or nil)
				.. " itemName=" .. tostring(type(itemInfo) == "table" and itemInfo.name or nil)
				.. " tier.level=" .. tierLevelText(itemInfo)
				.. " attributes: " .. attributeText(itemInfo))
		else
			debugLog("skill items slot " .. i .. ": empty")
		end
		local gear = byAbility[i]
		if gear and gear.item_guid and Player.GetItemInfo then
			local owned = Player.GetItemInfo(gear.item_guid)
			debugLog("skill items slot " .. i .. " backpack slot_type_id=" .. tostring(gear.slot_type_id)
				.. " item_guid=" .. tostring(gear.item_guid)
				.. " name=" .. tostring(type(owned) == "table" and owned.name or nil)
				.. " tier.level=" .. tierLevelText(owned)
				.. " attributes: " .. attributeText(owned))
		end
	end
end
-- Max charges for an ability, by the skill name (all tiers share one setting).
-- Setting: 0 = Auto (game value if reported, else tier default), 1 = Off, 2-6 = custom.
local function maxCharges(abilityId, name, slot)
	if not abilityId then return nil end
	local abInfo = Player.GetAbilityInfo(abilityId)
	local abilityName = type(abInfo) == "table" and abInfo.name or nil
	if name == nil then name = abilityName end
	-- Equipped item, same source the Battleframe Garage uses for its gear names.
	local slotInfo = slottedInfoForAbility(abilityId, slot)
	local itemInfo = itemInfoForSlotInfo(slotInfo)
	local itemName = type(itemInfo) == "table" and itemInfo.name or nil

	local isMulti = isMultiDeployName(itemName) or isMultiDeployName(abilityName) or isMultiDeployName(name)
		or MULTI_CHARGE_IDS[tonumber(abilityId) or abilityId] ~= nil
	local setting = 0
	if isMulti then
		setting = tonumber(Settings.ChargesMultiDeployTurret) or 0
	end
	if setting == 1 then
		return nil
	elseif setting >= 2 then
		return math.min(6, math.floor(setting))
	end
	if not isMulti then return nil end
	local api = apiMaxCharges(abilityId)
	if api then return api end
	local cap = attributeCap(itemInfo)
	if cap then return cap end
	-- Auto tier: Roman numeral on the item name first, then the ability name.
	local tier = skillTier(itemName)
	if tier == 0 then tier = skillTier(abilityName or name) end
	if tier >= 3 then return 4 end   -- III, IV ...
	return 3                         -- base, I, II
end

-- Seconds. System.GetClientTime() is the game clock in milliseconds and keeps moving.
local function now()
	if System and System.GetClientTime then
		local t = tonumber(System.GetClientTime())
		if t then return t / 1000 end
	end
	return 0
end

-- Per ability, created once when the ability is first seen and kept in this table.
-- missing: how many charges are used up and waiting to come back.
-- endTime: when the ONE running recharge ends (nil = none running).
-- Recharges run one after another (sequential): the next starts when the current one ends.
local chargeData = {}
local seenDeployables = {}
local deploySeeded = false

local function getChargeData(abilityId, name)
	abilityId = tonumber(abilityId) or abilityId
	local d = chargeData[abilityId]
	if not d then
		local info = Player.GetAbilityInfo(abilityId)
		local cd = type(info) == "table" and tonumber(info.cooldown) or nil
		d = { missing = 0, endTime = nil, duration = (cd and cd > 1) and cd or 30, lastSignal = -100, forceZero = false }
		chargeData[abilityId] = d
	end
	return d
end

local function resetCharges(reason)
	for _, d in pairs(chargeData) do
		d.missing = 0
		d.endTime = nil
		d.lastSignal = -100
		d.forceZero = false
		d.lastShown = nil
	end
	for k in pairs(seenDeployables) do seenDeployables[k] = nil end
	deploySeeded = false
	debugLog("charges reset (" .. tostring(reason) .. ")")
end

-- Sequential recharge: when the running recharge ends, one charge comes back.
-- If more charges are missing, the next recharge starts from that moment.
local function advanceRecharge(d, t)
	while d.endTime and t >= d.endTime and d.missing > 0 do
		d.missing = d.missing - 1
		debugLog("charges: one charge recharged, missing " .. d.missing)
		if d.missing > 0 then
			d.endTime = d.endTime + d.duration
		else
			d.endTime = nil
		end
	end
	if d.missing == 0 then d.endTime = nil end
end

-- One charge was used: one more charge is missing.
-- If no recharge is running, one starts now. If one is running, it is NOT restarted.
-- Deploy event is the main signal. ON_ABILITY_USED is the backup.
-- One placement can be reported by both, so a second signal within 2 s is ignored.
local function countAbilityUse(abilityId, cooldown, source)
	abilityId = tonumber(abilityId) or abilityId
	local max = maxCharges(abilityId, nil)
	if not max then return end
	local d = getChargeData(abilityId)
	local t = now()
	advanceRecharge(d, t)
	if source ~= "deploy event" then
		-- backup signal: if a deploy was counted in the last 2 s, this is the same placement
		if d.lastDeploy and t - d.lastDeploy < 2 then
			debugLog("charges: ability " .. tostring(abilityId) .. " use seen again (" .. source .. "), ignored")
			return
		end
		if t - (d.lastSignal or -100) < 0.4 then return end
	else
		-- the backup signal may have counted this placement already
		if d.lastFallback and t - d.lastFallback < 2 then
			d.lastFallback = nil
			d.lastDeploy = t
			debugLog("charges: ability " .. tostring(abilityId) .. " deploy matches earlier use, ignored")
			return
		end
		d.lastDeploy = t
	end
	if source ~= "deploy event" then d.lastFallback = t end
	d.lastSignal = t
	cooldown = tonumber(cooldown) or 0
	if cooldown > 1 then d.duration = cooldown end
	if d.missing < max then
		d.missing = d.missing + 1
	end
	if not d.endTime then d.endTime = t + d.duration end
	d.forceZero = false
	debugLog("charges: ability " .. tostring(abilityId) .. " used (" .. source .. "), left "
		.. (max - d.missing) .. "/" .. max .. ", recharge " .. string.format("%.1f", d.duration) .. " s")
end

local function multiTurretAbilityId()
	local abilities = Player.GetAbilities() or {}
	local slotted = type(abilities.slotted) == "table" and abilities.slotted or abilities
	for i = 1, 4 do
		local a = slotted[i]
		local id = type(a) == "table" and a.abilityId or a
		id = tonumber(id)
		if id and id > 0 then
			if MULTI_CHARGE_IDS[id] then return id end
			local info = Player.GetAbilityInfo(id)
			if type(info) == "table" and isMultiDeployName(info.name) then return id end
			local slotInfo = slotted[i]
			local itemInfo = itemInfoForSlotInfo(slotInfo)
			if type(itemInfo) == "table" and isMultiDeployName(itemInfo.name) then return id end
		end
	end
	return 34629
end

-- Same check DeployableHelper uses: a new deployable/turret whose owner is the player.
local function noteDeployable(entityId, isNew)
	if not entityId or not Game or not Game.GetTargetInfo then return end
	local key = tostring(entityId)
	local info = Game.GetTargetInfo(entityId)
	if type(info) ~= "table" then return end
	local isDeploy = info.type == "deployable" or info.type == "turret" or info.deployableTypeId
		or tonumber(info.sourceAbilityId) == 34629 or tostring(info.typeId) == "606"
	if not isDeploy then return end
	if seenDeployables[key] then return end
	seenDeployables[key] = true
	if not isNew then return end
	local playerId = Player.GetTargetId and Player.GetTargetId() or nil
	if not info.ownerId or not playerId then return end
	if tostring(info.ownerId) ~= tostring(playerId) and info.ownerId ~= playerId then return end
	local name = tostring(info.name or info.deployable or "")
	local multi = tonumber(info.sourceAbilityId) == 34629 or tostring(info.typeId) == "606"
		or string.find(name, "Multi", 1, true) ~= nil
	if not multi then return end
	countAbilityUse(multiTurretAbilityId(), 0, "deploy event")
end

local function seedDeployables()
	if deploySeeded or not Game then return end
	deploySeeded = true
	if Player.GetActiveDeployables then
		for _, entityId in pairs(Player.GetActiveDeployables() or {}) do
			seenDeployables[tostring(entityId)] = true
		end
	end
	if Game.GetAvailableTargets then
		for _, entityId in ipairs(Game.GetAvailableTargets() or {}) do
			noteDeployable(entityId, false)
		end
	end
end

function ActionBarOnDeployEntityAvailable(args)
	if type(args) ~= "table" or not args.entityId then return end
	if args.type and args.type ~= "deployable" and args.type ~= "turret" then return end
	seedDeployables()
	noteDeployable(args.entityId, true)
	-- the bar redraws on its own refresh timer
end

-- Move the charge number above the circle. If the percent is also shown on this
-- slot, put the charge number one line higher so they do not overlap.
local NUM_OFFSETS = { {1, 1}, {-1, 1}, {1, -1}, {-1, -1} }
local function placeChargeNumber(SLOT, abovePercent)
	local base = abovePercent and -54 or -32
	local function dims(dl, dt)
		local shift = (dl < 0) and ("-" .. -dl) or ("+" .. dl)
		return "left:" .. dl .. "; right:100%" .. shift .. "; top:" .. (base + dt) .. "; height:22"
	end
	SLOT.NUM:SetDims(dims(0, 0))
	for i, w in ipairs(SLOT.NUM_OUTLINE) do
		w:SetDims(dims(NUM_OFFSETS[i][1], NUM_OFFSETS[i][2]))
	end
end

-- Returns true if the charge number is shown (above the slot)
local function drawChargeNumber(SLOT, abilityId)
	logChargeState(SLOT, abilityId)
	local max = maxCharges(abilityId, SLOT.name, SLOT.index <= 4 and SLOT.index or nil)
	if not max then
		showChargeNumber(SLOT, false)
		SLOT.chargeTimers = nil
		return false
	end
	seedDeployables()
	local d = getChargeData(abilityId, SLOT.name)
	local t = now()
	advanceRecharge(d, t)

	local remaining, total = cooldownFor(abilityId)
	remaining, total = tonumber(remaining) or 0, tonumber(total) or 0
	local gameRecharge = remaining > 0.05 and total > 1
	local state = Player.GetAbilityState(abilityId)
	local isReady = type(state) == "table" and state.isReady == true

	-- Where the game shows its own long cooldown, the skill has 0 charges.
	-- Set the tracker itself to 0 (all charges missing), so after /reloadui
	-- (when earlier uses were not counted) it does not think charges are left.
	-- The first charge comes back when the game cooldown ends; the next
	-- recharges follow one duration apart.
	if gameRecharge then
		d.missing = max
		d.endTime = t + remaining
		d.duration = total
	end

	local left = max - d.missing

	-- Safety net only. The timers themselves are never changed here.
	-- While the game shows its cooldown countdown for this skill, no charges are left,
	-- even if the game still says the ability is ready.
	if gameRecharge then
		d.forceZero = true
	elseif isReady or not SLOT.inCooldown then
		-- countdown finished: show the counted charges again
		d.forceZero = false
	end
	if d.forceZero and left > 0 then left = 0 end
	-- If the ability is ready (and no cooldown countdown is running), at least one charge is left.
	if isReady and not gameRecharge and not d.forceZero and left == 0 then left = 1 end

	if left ~= d.lastShown then
		d.lastShown = left
		debugLog("charges: ability " .. tostring(abilityId) .. " showing " .. left .. "/" .. max
			.. " (missing " .. d.missing .. ", ready " .. tostring(isReady) .. ", long cooldown " .. tostring(gameRecharge) .. ")")
	end

	local soonest = d.endTime
	SLOT.chargeTimers = { soonest = soonest and (soonest - t) or nil, duration = d.duration, left = left }

	if left > 0 then
		local text = tostring(left)
		SLOT.NUM:SetText(text)
		for _, w in ipairs(SLOT.NUM_OUTLINE) do w:SetText(text) end
		placeChargeNumber(SLOT, SLOT.pctShown == true)
		showChargeNumber(SLOT, true)
		-- the charge number is above the slot; hide the countdown in the middle
		showCooldownText(SLOT, 0)
		return true
	end
	showChargeNumber(SLOT, false)
	if SLOT.inCooldown then
		-- no charges left: countdown stays in the middle of the icon
		showCooldownText(SLOT, 1)
	end
	return false
end

-- While charges are recharging, the orange arc follows the soonest recharge timer.
-- At 0 charges the countdown in the middle is the time until that timer ends.
local function applyChargeArc(SLOT)
	local c = SLOT.chargeTimers
	if not c then return end
	if c.soonest and c.soonest > 0.05 then
		setCooldown(SLOT, c.soonest, c.duration)
		if c.left > 0 then
			showCooldownText(SLOT, 0)
		else
			showCooldownText(SLOT, 1)
		end
	elseif c.left > 0 then
		setCooldown(SLOT, 0, 0)
	end
end

-- The keys for abilities 1-5. Without System we just label them 1 2 3 4 5.
local function abilityKeyLabel(i)
	if System and System.GetKeyBindings then
		local binds = System.GetKeyBindings("Combat", false) or {}
		local bind = binds["SelectAbility" .. i] and binds["SelectAbility" .. i][1]
		if bind and bindLabel(bind.keycode) then return bindLabel(bind.keycode) end
	end
	return tostring(i)
end

-- Slots 1-4: copy the battleframe abilities
local function drawAbilities()
	local abilities = Player.GetAbilities() or {}
	local slotted = abilities.slotted or {}
	dumpSlottedItems()
	for i = 1, 4 do
		local SLOT = slots[i]
		local slotInfo = slotted[i]

		SLOT.KEY:SetText(abilityKeyLabel(i))
		if slotInfo and slotInfo.abilityId then
			if SLOT.abilityId ~= slotInfo.abilityId then
				SLOT.abilityId = slotInfo.abilityId
				local info = Player.GetAbilityInfo(slotInfo.abilityId) or {}
				SLOT.name = info.name
				if info.iconId then SLOT.ICON:SetIcon(info.iconId) end
				SLOT.ICON:Show(info.iconId ~= nil)
			end
			local state = Player.GetAbilityState(slotInfo.abilityId)
			local charges = type(state) == "table" and type(state.requirements) == "table" and tonumber(state.requirements.chargeCount)
			-- the charges are shown as a big number in the middle, not in the corner
			SLOT.COUNT:SetText("")
			setCooldown(SLOT, cooldownFor(slotInfo.abilityId))
			SLOT.chargeShown = drawChargeNumber(SLOT, slotInfo.abilityId)
			applyChargeArc(SLOT)
			SLOT.ROOT:SetParam("alpha", 1)
		else
			SLOT.abilityId = nil
			SLOT.ICON:Show(false)
			SLOT.COUNT:SetText("")
			setCooldown(SLOT, 0, 0)
			SLOT.chargeShown = drawChargeNumber(SLOT, nil)
		end
	end
end

-- How the calldown slot looks: "full" (normal), "empty" (no calldown: dim ring)
-- or "out" (none left: grey icon, dimmed).
local function setSlotLook(SLOT, look)
	local empty = look == "empty"
	local out = look == "out"
	SLOT.CHROME:SetParam("alpha", empty and 0.35 or (out and 0.55 or 0.9))
	SLOT.INNER:SetParam("alpha", empty and 0.3 or 0.85)
	SLOT.PLATE:SetParam("alpha", empty and 0.35 or 0.7)
	SLOT.WEB:SetParam("saturation", out and 0 or 1)
	if not SLOT.inCooldown then
		SLOT.WEB:SetParam("alpha", out and 0.45 or 1)
	end
end

-- Slot 5: the calldown the game currently has in its calldown slot (display only)
local function drawCalldown()
	local SLOT = slots[5]
	local abilities = Player.GetAbilities() or {}
	local action = abilities.action
	SLOT.KEY:SetText(abilityKeyLabel(5))
	if type(action) == "table" and (action.itemTypeId or action.abilityId) then
		local info = action.itemTypeId and (Game.GetItemInfoByType(action.itemTypeId) or {}) or {}
		if not info.name and action.abilityId then info = Player.GetAbilityInfo(action.abilityId) or info end
		local url = info.web_icon
		setWebIcon(SLOT, type(url) == "string" and url ~= "" and url or false)
		local count = action.itemTypeId and tonumber((Player.GetItemCount(action.itemTypeId))) or nil
		-- like the stock bar: show the count (also 1), never a 0
		SLOT.COUNT:SetText(count and count > 0 and tostring(count) or "")
		SLOT.name = info.name
		setCooldown(SLOT, cooldownFor(action.abilityId))
		drawChargeNumber(SLOT, nil)   -- slot 5 shows the calldown count in the corner instead
		setSlotLook(SLOT, (count and count <= 0) and "out" or "full")
	else
		setWebIcon(SLOT, false)
		SLOT.COUNT:SetText("")
		SLOT.name = nil
		setCooldown(SLOT, 0, 0)
		drawChargeNumber(SLOT, nil)
		setSlotLook(SLOT, "empty")
	end
	SLOT.ROOT:SetParam("alpha", 1)
end

-- Light cyan ring on the "selected" slot (1-4 abilities, 5 the calldown).
local function drawSelected()
	local selected = Player.GetSelectedAbility and tonumber(Player.GetSelectedAbility()) or nil
	for index = 1, SLOTS do
		for _, ring in ipairs(slots[index].CHOSEN) do
			ring:SetParam("alpha", index == selected and 1 or 0)
		end
	end
end

-- ----------------------------------------------------------------------------
-- Slot 4 charge ring. The stock Charge Bar reads Player.GetWeaponCharge() and
-- updates on ON_WEAPON_CHARGEUP_CHANGED. We read the same thing and draw it as a
-- green ring on our slot 4 that fills clockwise from the top.
-- ----------------------------------------------------------------------------
local PCT_OFFSETS = { {1, 1}, {-1, 1}, {1, -1}, {-1, -1} }

-- Show or hide the slot 4 percent together with its dark backing and outline
local function showPercent(SLOT, show)
	SLOT.PCT:Show(show)
	SLOT.PCT_BG:Show(false)   -- no dark backing any more: the percent is outside the icon
	for _, w in ipairs(SLOT.PCT_OUTLINE) do w:Show(show) end
end

-- Place the percent (and its outline) fully above the slot circle, outside the outer ring.
-- The outer ring reaches about 7 px above the 60 px circle; the text band ends at -10 px,
-- a small gap above the ring. Negative "top" puts it above the slot widget, still inside
-- slot 4's taller frame, so it moves and scales with the slot.
local function placePercent(SLOT)
	local function dims(dl, dt)
		-- write "+n" or "-n"; "100%+-1" cannot be read by the game ("Unparsable dimensions")
		local shift = (dl < 0) and ("-" .. -dl) or ("+" .. dl)
		return "left:" .. dl .. "; right:100%" .. shift .. "; top:" .. (-32 + dt) .. "; height:22"
	end
	SLOT.PCT:SetDims(dims(0, 0))
	for i, w in ipairs(SLOT.PCT_OUTLINE) do
		w:SetDims(dims(PCT_OFFSETS[i][1], PCT_OFFSETS[i][2]))
	end
end
-- HKM (super) charge, 0-100. The stock 3dActionBar gets it from the ON_SUPERCHARGE_CHANGED
-- event (args.amount, args.duration) and treats 99.999 or more as ready.
-- nil = no event received yet; then we fall back to requirements.super of the slot 4 ability.
local superCharge = nil
local lastSuperLog = nil


-- Slot 4 charge ring: a StillArt showing one frame of chargeCircleSheet.
-- Frame n (region "c<n>") shows the white chromeCircle ring filled n% clockwise from the top.
local function hideChargeRing(SLOT)
	if SLOT.CHARGE_RING then SLOT.CHARGE_RING:Show(false) end
	for _, b in ipairs(SLOT.CHARGE_BOOST or {}) do if b then b:Show(false) end end
end

-- Brightness of the slot 4 charge ring.
-- alpha: the Color Picker's Alpha slider (0..1), times the brightness slider when it is below 100%.
-- boost: 0 at brightness 100% or less, up to 1 at 200%. Copy 1 fades in from 100% to 150%,
-- copy 2 from 150% to 200%.
local function chargeRingBrightness()
	local c = Settings.ChargeRingColor
	local alpha = 1
	if type(c) == "table" then alpha = tonumber(c.alpha) or 1 end
	if alpha < 0 then alpha = 0 end
	if alpha > 1 then alpha = 1 end
	local bright = tonumber(Settings.ChargeRingBrightness) or 100
	if bright < 25 then bright = 25 end
	if bright > 200 then bright = 200 end
	if bright < 100 then alpha = alpha * bright / 100 end
	local boost = 0
	if bright > 100 then boost = (bright - 100) / 100 end
	return alpha, boost
end

-- Charge ring colors. The chosen color is used while charging; when full the ring
-- uses a brighter version (35% closer to white), or the old #A6FF6B for the default green.
local CHARGE_DEFAULT_TINT = "5AE332"

-- Turn a number 0-255 into two hex digits (no string.format, so it works the same everywhere)
local HEX_DIGITS = "0123456789ABCDEF"
local function hexByte(v)
	v = math.floor(tonumber(v) or 0)
	if v < 0 then v = 0 end
	if v > 255 then v = 255 end
	local hi = math.floor(v / 16)
	local lo = v - hi * 16
	return string.sub(HEX_DIGITS, hi + 1, hi + 1) .. string.sub(HEX_DIGITS, lo + 1, lo + 1)
end

-- Read the chosen color as "RRGGBB". Accepts every form the color picker or saved
-- settings can give: a table {tint=...}, a JSON text, "RRGGBB", "#RRGGBB", "AARRGGBB".
local function chargeRingTint()
	local c = Settings.ChargeRingColor
	if type(c) == "string" and string.find(c, "tint") then
		-- saved color as JSON text: pull out the "tint" value
		local t = nil
		if jsontotable ~= nil then
			local parsed = jsontotable(c)
			if type(parsed) == "table" then t = parsed.tint end
		end
		if type(t) ~= "string" then
			t = string.match(c, '"tint"%s*:%s*"#?(%x+)"')
		end
		c = t or c
	end
	local tint = c
	if type(c) == "table" then tint = c.tint or c.Tint or c.color end
	if type(tint) ~= "string" then return CHARGE_DEFAULT_TINT end
	tint = string.upper(tint)
	tint = string.gsub(tint, "[^0-9A-F]", "")
	if string.len(tint) == 8 then tint = string.sub(tint, 3) end   -- AARRGGBB
	if string.len(tint) ~= 6 then return CHARGE_DEFAULT_TINT end
	return tint
end

-- "RRGGBB" -> "#RRGGBB" (the form SetParam tint and SetTextColor expect)
local function hashColor(tint)
	return "#" .. tint
end

-- Value 0-255 of the two hex digits starting at position i.
-- Uses a character map instead of tonumber(x, 16), because in Firefall's Lua
-- tonumber(x, 16) does not read hex, so every channel became 0 and the full color
-- was black brightened 35% = #595959.
local HEX_VALUE = {
	["0"] = 0, ["1"] = 1, ["2"] = 2, ["3"] = 3, ["4"] = 4, ["5"] = 5, ["6"] = 6, ["7"] = 7,
	["8"] = 8, ["9"] = 9, ["A"] = 10, ["B"] = 11, ["C"] = 12, ["D"] = 13, ["E"] = 14, ["F"] = 15,
	["a"] = 10, ["b"] = 11, ["c"] = 12, ["d"] = 13, ["e"] = 14, ["f"] = 15,
}
local function hexPairValue(text, i)
	local hi = HEX_VALUE[string.sub(text, i, i)]
	local lo = HEX_VALUE[string.sub(text, i + 1, i + 1)]
	if hi == nil or lo == nil then return nil end
	return hi * 16 + lo
end

local function chargeRingColors()
	local tint = chargeRingTint()
	if tint == CHARGE_DEFAULT_TINT then return "#5AE332", "#A6FF6B" end
	local full = "#"
	for i = 1, 5, 2 do
		local v = hexPairValue(tint, i)
		if v == nil then
			-- could not read the color: use the charging color instead of grey/black
			return hashColor(tint), hashColor(tint)
		end
		v = math.floor(v + (255 - v) * 0.35 + 0.5)
		full = full .. hexByte(v)
	end
	return hashColor(tint), full
end

local function drawChargeRingFrame(SLOT, pct, showRing, full)
	local ring = SLOT.CHARGE_RING
	if not ring then return end
	local frame = math.floor(pct * 100 + 0.5)
	if not showRing or frame < 1 then
		hideChargeRing(SLOT)   -- 0% or ring turned off: nothing to show
		return
	end
	if frame > 100 then frame = 100 end
	ring:SetRegion("c" .. frame)
	local chargingColor, fullColor = chargeRingColors()
	local tint = full and fullColor or chargingColor
	ring:SetParam("tint", tint)
	local alpha, boost = chargeRingBrightness()
	-- only dim the ring when the brightness/alpha is below normal; at normal keep the
	-- widget's own alpha (1), the same way it was drawn when the green ring worked
	if alpha < 0.999 then
		ring:SetParam("alpha", alpha)
	else
		ring:SetParam("alpha", 1)
	end
	ring:Show(true)
	-- brighter: stack extra copies. Copy 1 fades in from brightness 100% to 150%, copy 2 from 150% to 200%.
	local boosts = SLOT.CHARGE_BOOST or {}
	for i, b in ipairs(boosts) do
		if b then
			local a = boost * 2 - (i - 1)
			if a > 1 then a = 1 end
			if a > 0 then
				b:SetRegion("c" .. frame)
				b:SetParam("tint", tint)
				b:SetParam("alpha", a * alpha)
				b:Show(true)
			else
				b:Show(false)
			end
		end
	end
end

-- Is slot 4's ability usable right now? (the game's isReady, and no cooldown running)
local function slot4AbilityReady()
	local slotted = (Player.GetAbilities() or {}).slotted
	local info4 = type(slotted) == "table" and slotted[4] or nil
	if not info4 or not info4.abilityId then return false end
	local st = Player.GetAbilityState(info4.abilityId)
	if type(st) ~= "table" or st.isReady ~= true then return false end
	local cd = type(st.requirements) == "table" and tonumber(st.requirements.remainingCooldown) or 0
	return not (cd and cd > 0.05)
end

-- The HKM charge often never reports 100: the last ON_SUPERCHARGE_CHANGED amount
-- before the H.K.M. becomes ready is often 85-97 (for example 93), and no further
-- amount is sent. The game's own isReady for slot 4 is false while it charges
-- (requirements{super=100}) and true once the H.K.M. can be used.
-- So whenever slot 4 is ready (and not on cooldown) show 100%.
local function fullChargePct(pct)
	if slot4AbilityReady() then return 1 end
	return pct
end

local function drawChargeRing()
	local SLOT = slots[4]
	if not SLOT or not SLOT.CHARGE_RING then return end
	local charge = nil
	if Player.GetWeaponCharge then
		charge = Player.GetWeaponCharge(Player.GetWeaponMode() == 1)
	end
	local pct, active = 0, false
	-- HKM charge: the last ON_SUPERCHARGE_CHANGED amount, or requirements.super until
	-- the first event arrives (the log showed requirements{super=100} for slot 4).
	local super = superCharge
	if super == nil then
		-- No ON_SUPERCHARGE_CHANGED yet. requirements.super is the charge the H.K.M.
		-- NEEDS (always 100), not the current charge, so only use it to know slot 4 is an H.K.M.
		local slot4 = Player.GetAbilities() or {}
		local info4 = type(slot4.slotted) == "table" and slot4.slotted[4] or nil
		local st4 = info4 and info4.abilityId and Player.GetAbilityState(info4.abilityId) or nil
		local needs = type(st4) == "table" and type(st4.requirements) == "table" and tonumber(st4.requirements.super) or nil
		if needs or slot4AbilityReady() then super = 0 end
	end
	if super then
		active = true
		pct = math.max(0, math.min(1, super / 100))
	elseif type(charge) == "table" and charge.ChargeType ~= nil then
		local amt = tonumber(charge.ChargeAmt) or 0
		local rate = tonumber(charge.ChargeRate) or 0
		local time = tonumber(charge.ChargeTime) or 0
		local over = tonumber(charge.OverChargeAmt) or 0
		-- same test the stock Charge Bar uses to decide if it shows
		if (rate ~= 0 and time ~= 0) or amt ~= 0 or over ~= 0 then
			active = true
			pct = math.max(0, math.min(1, amt))
			if over > 0 then pct = 1 end
		end
	end
	if not active then
		hideChargeRing(SLOT)
		if SLOT.CHARGE_RING_BG then SLOT.CHARGE_RING_BG:Show(false) end   -- no H.K.M. in slot 4
		showPercent(SLOT, false)
		return
	end
	if super then
		pct = fullChargePct(pct)
	end
	-- the percent always sits at the top of the slot
	local showPct = Settings.ChargeDisplay ~= "ring"
	local showRing = Settings.ChargeDisplay ~= "percent"
	local pctText = tostring(math.floor(pct * 100 + 0.5)) .. "%"
	SLOT.PCT:SetText(pctText)
	for _, w in ipairs(SLOT.PCT_OUTLINE) do w:SetText(pctText) end
	showPercent(SLOT, showPct)
	SLOT.pctShown = showPct
	placePercent(SLOT)
	local _, fullTextColor = chargeRingColors()
	SLOT.PCT:SetTextColor(pct >= 0.999 and fullTextColor or "#FFFFFF")
	local full = pct >= 0.999
	-- dark track: shown whenever the ring is enabled and slot 4 is an H.K.M., even at 0%
	if SLOT.CHARGE_RING_BG then SLOT.CHARGE_RING_BG:Show(showRing and super ~= nil) end
	drawChargeRingFrame(SLOT, pct, showRing, full)
end

local function drawBar()
	if not ready then return end
	drawAbilities()
	drawCalldown()
	drawChargeRing()
	drawSelected()
end

-- Many game events arrive together; redraw once a moment later.
refreshTimer:Bind(function() if playable() then drawBar() end end)
local function requestRedraw() refreshTimer:Reschedule(0.1) end

-- Tick every 0.15 s (like MiniHUD) so the selected ability and cooldowns
-- stay up to date even when no event arrives.
tickTimer:Bind(function()
	if playable() then drawBar() end
	tickTimer:Schedule(0.15)
end)

-- Hide or show the stock bottom bar (UBar), the same way MiniHUD does:
-- UBar hides itself in vehicle mode, so we send it a fake "vehicle mode" event.
-- Our own marker (iab=true) lets us ignore that fake event ourselves.
local function setStockHidden(hide)
	hide = hide and true or false
	if hide == stockHidden then return end
	stockHidden = hide
	BottomBarWant.actionbar = hide   -- tell InfoBucket whether the skill slots want it hidden
	if not inVehicle then
		-- always pass show explicitly: UBar toggles itself when show is missing
		-- keep it hidden if InfoBucket's "Hide the stock health bar" wants it hidden
		local wantHide = hide or BottomBarWant.health
		Component.GenerateEvent("MY_VEHICLE_MODE_SHOW", {show = wantHide, iab = true, fake = true})
	end
	debugLog("stock bottom bar " .. (hide and "hidden" or "shown"))
end

-- The stock Charge Bar (green dashed bar near the bottom centre) has its own
-- "Show Charge Bar" option. Its frame listens for option messages, so we send it
-- the same ENABLED message the options screen sends. Nothing is saved in the
-- stock settings; after /reloadui the Charge Bar starts from its own option again,
-- and we hide it again at the same moments as the stock bottom bar.
local chargeBarHidden = false
local function setChargeBarHidden(hide)
	hide = hide and true or false
	if hide == chargeBarHidden then return end
	chargeBarHidden = hide
	Component.PostMessage("ChargeBar:Main", "ENABLED", hide and "false" or "true")
	debugLog("stock charge bar " .. (hide and "hidden" or "shown"))
end

local function rehideChargeBar()
	if not chargeBarHidden then return end
	Component.PostMessage("ChargeBar:Main", "ENABLED", "false")
end

-- Send the hide again, even if we already think the stock bar is hidden.
-- The Interface options layout mode (and maybe other screens) can show the stock
-- bar again without telling us, so our remembered state can be wrong.
local rehideTimer = Callback2.Create()
local function rehideStock(reason)
	if not ready or inVehicle then return end
	if not (Settings.HideStock and playable()) then
		-- the skill slots do not want it hidden now; hide it again if the health option does
		BottomBarWant.actionbar = false
		if BottomBarWant.health and ready and not inVehicle then
			Component.GenerateEvent("MY_VEHICLE_MODE_SHOW", {show = true, iab = true, fake = true})
		end
		return
	end
	stockHidden = true
	BottomBarWant.actionbar = true
	Component.GenerateEvent("MY_VEHICLE_MODE_SHOW", {show = true, iab = true, fake = true})
	rehideChargeBar()
	debugLog("stock bottom bar hidden again (" .. tostring(reason) .. ")")
end

-- Re-hide now and again a moment later (the game may show the stock bar
-- just after the screen closes).
local rehideReason = ""
rehideTimer:Bind(function() rehideStock(rehideReason .. ", delayed") end)
local function rehideStockSoon(reason)
	rehideStock(reason)
	rehideReason = reason
	rehideTimer:Reschedule(0.5)
end

local function updateVisibility()
	local show = playable()
	for i = 1, SLOTS do frames[i]:Show(show) end
	-- hide the stock bar only while ours is showing and you are not really driving
	setStockHidden(Settings.HideStock and show and not inVehicle)
	-- the stock Charge Bar follows the same option
	setChargeBarHidden(Settings.HideStock and show and not inVehicle)
end

-- ----------------------------------------------------------------------------
-- Option changes
-- ----------------------------------------------------------------------------
local function onOption(id, value)
	if OPTION_NAMES[id] then id = OPTION_NAMES[id] end
	if id == "__LOADED" then
		debugLog("options loaded")
		updateVisibility()
		rehideStockSoon("options loaded")
		requestRedraw()
		return
	end
	if id == "__DISPLAY" then
		-- value is true when the Interface options (layout/move mode) tab is shown
		local shown = toBool(value)
		debugLog("interface options shown: " .. tostring(shown))
		if not shown then rehideStockSoon("interface options closed") end
		return
	end
	if Settings[id] == nil then return end
	if type(Settings[id]) == "boolean" then value = toBool(value) end
	if id == "ChargeRingColor" and type(value) == "string" and jsontotable ~= nil then
		value = jsontotable(value) or value
	end
	Settings[id] = value
	debugLog("option " .. tostring(id) .. " = " .. tostring(value))
	if id == "Enabled" then updateVisibility() end
	if id == "HideStock" then updateVisibility() end
	if id == "Debug" and value then debugLog("debug log on") end
	if id == "ChargeDisplay" then requestRedraw() end   -- apply the new choice right away
	if id == "ChargeRingColor" then
		if ready and slots[4] then drawChargeRing() end   -- recolor the ring right away
	end
	if id == "ChargeRingBrightness" then
		Settings.ChargeRingBrightness = tonumber(value) or 100
		if ready and slots[4] then drawChargeRing() end   -- apply brightness right away
	end
	if id == "ChargesMultiDeployTurret" then
		Settings[id] = math.max(0, math.min(6, math.floor(tonumber(value) or 0)))
		-- keep the counted charges within the new maximum, and redraw right away
		for i = 1, 4 do
			local SLOT = slots[i]
			if SLOT and SLOT.abilityId then
				local d = chargeData[tonumber(SLOT.abilityId) or SLOT.abilityId]
				local max = maxCharges(SLOT.abilityId, SLOT.name, i)
				if d then
					if not max then
						d.missing, d.endTime, d.forceZero = 0, nil, false
					elseif d.missing > max then
						d.missing = max
					end
					d.lastShown = nil
				end
			end
		end
		if ready then drawBar() end
	end
end

function ActionBarOnComponentLoad()
	-- build the 5 slots
	for index = 1, SLOTS do
		local SLOT = makeSlot(index)
		slots[index] = SLOT
		SLOT.FOCUS:BindEvent("OnMouseEnter", function()
			if SLOT.name then Tooltip.Show(SLOT.name) end
		end)
		SLOT.FOCUS:BindEvent("OnMouseLeave", function() Tooltip.Show(false) end)
	end


-- Debug tools, only while the Debug log option is on: /iab cmd, /iab cvar, /iab sys
	LIB_SLASH.BindCallback({slash_list = "iab,infoactionbar", description = "InfoActionBar debug: /iab cmd <text> | cvar <name> [value] | sys", func = function(args)
		local action = string.lower(tostring(args[1] or ""))
		if not Settings.Debug then tell("Turn on the Debug log option to use /iab"); return end
		local rest = {}
		for n = 2, #args do rest[#rest + 1] = tostring(args[n]) end
		if action == "sys" then
			-- show which System/Game functions this client has
			local names = {"BufferCommand", "SetCvar", "GetCvar", "GetKeyBindings", "GetKeycodeString"}
			log("[InfoActionBar] sys: System = " .. type(System) .. ", Game.SlashCommand = " .. type(Game and Game.SlashCommand)
				.. ", Game.CallMenuAction = " .. type(Game and Game.CallMenuAction))
			for _, n in ipairs(names) do
				log("[InfoActionBar] sys: System." .. n .. " = " .. type(System and System[n]))
			end
			tell("System functions written to console.log.")
		elseif action == "cmd" then
			local text = table.concat(rest, " ")
			if text == "" then tell("Usage: /iab cmd <console command>"); return end
			if System and System.BufferCommand then
				System.BufferCommand(text)
				log('[InfoActionBar] cmd: System.BufferCommand("' .. text .. '") ran')
				tell("Console command sent: " .. text)
			else
				log("[InfoActionBar] cmd: System.BufferCommand is " .. type(System and System.BufferCommand) .. " in this client, cannot run: " .. text)
				tell("This client has no System.BufferCommand, so console commands can't be run from an addon. See console.log.")
			end
		elseif action == "cvar" then
			local name, value = rest[1], rest[2]
			if not name then tell("Usage: /iab cvar <name> [value]"); return end
			if not (System and System.GetCvar) then
				log("[InfoActionBar] cvar: System.GetCvar is " .. type(System and System.GetCvar))
				tell("System.GetCvar is not available. See console.log.")
				return
			end
			local before = System.GetCvar(name)
			if value ~= nil and System.SetCvar then
				System.SetCvar(name, tonumber(value) or value)
				log("[InfoActionBar] cvar: " .. name .. " was " .. tostring(before) .. ", set to " .. tostring(value) .. ", now " .. tostring(System.GetCvar(name)))
			else
				log("[InfoActionBar] cvar: " .. name .. " = " .. tostring(before))
			end
			tell(name .. " = " .. tostring(System.GetCvar(name)) .. " (details in console.log)")
		else
			tell("/iab cmd <text>  |  /iab cvar <name> [value]  |  /iab sys  (debug only)")
		end
	end})

	ready = true
	if Player.IsReady() then ActionBarOnPlayerReady() else updateVisibility() end
	rehideStockSoon("reloadui / load")
	tickTimer:Schedule(1)
end

function ActionBarOnPlayerReady()
	if not ready then return end
	resetCharges("player ready")
	inZone = true
	drawBar()
	updateVisibility()
	rehideStockSoon("player ready")
end

function ActionBarOnEnterZone()
	if ready and Player.IsReady() then ActionBarOnPlayerReady() end
end

function ActionBarOnExitZone()
	if not ready then return end
	inZone = false
	updateVisibility()
end

function ActionBarOnHudShow(args)
	-- Like InfoBucket: ignore the sniper scope, which hides parts of the HUD only.
	if args and args.reticle_scope ~= nil then return end
	hudVisible = not args or (args.show ~= false and args.show ~= 0)
	if ready then
		updateVisibility()
		if hudVisible then rehideStockSoon("HUD shown") end
	end
end

-- Vehicle mode. Ignore fake events sent by addons (ours, or MiniHUD's).
function ActionBarOnVehicleModeShow(args)
	if args and (args.iab or args.mini35 or args.fake) then return end
	local was = inVehicle
	if args and args.show ~= nil then
		inVehicle = args.show == true or args.show == 1
	else
		inVehicle = not inVehicle
	end
	if was ~= inVehicle then
		-- the game changed the stock bar itself; forget our hidden state and re-apply
		stockHidden = false
		if ready then
			updateVisibility()
			if not inVehicle then rehideStockSoon("left vehicle") end
		end
	end
end

function ActionBarOnSpectatorMode(args)
	if args and args.spectating ~= nil then
		spectating = args.spectating == true or args.spectating == 1
	elseif Player.IsSpectating then
		spectating = Player.IsSpectating() == true
	end
	if ready then updateVisibility() end
end

function ActionBarOnAbilitiesChanged()
	-- no reset here: the game sends this often (e.g. when a turret is placed).
	-- A changed ability simply gets its own fresh count.
	requestRedraw()
end

function ActionBarOnAbilityEvent()
	requestRedraw()
end

-- An ability was used (args.id = ability id). Count charges for multi-charge abilities.
function ActionBarOnAbilityUsed(args)
	if type(args) == "table" and args.id then countAbilityUse(args.id, args.cooldown, "used event") end
	requestRedraw()
end

function ActionBarOnInventoryChanged()
	requestRedraw()
end

function ActionBarOnKeybindingsChanged()
	requestRedraw()
end

-- Input mode changes when menus, options or chat open and close.
-- When the cursor goes away, a menu was probably closed: re-hide the stock bar.
function ActionBarOnInputModeChanged(args)
	if not ready then return end
	local mode = args and args.mode
	if mode ~= "cursor" then rehideStockSoon("input mode " .. tostring(mode)) end
end

-- The game tells us when the weapon/skill charge changes
function ActionBarOnWeaponChargeChanged()
	if ready and slots[4] then drawChargeRing() end
end

-- The HKM / super charge changed (same event the stock action bar uses for its HKM arc)
function ActionBarOnSuperChargeChanged(args)
	if type(args) == "table" and tonumber(args.amount) then
		superCharge = tonumber(args.amount)
		if Settings.Debug then
			local text = "supercharge amount=" .. tostring(args.amount) .. " duration=" .. tostring(args.duration)
			if text ~= lastSuperLog then
				lastSuperLog = text
				debugLog(text)
			end
		end
	end
	if ready and slots[4] then drawChargeRing() end
end
-- Put the slot 4 charge ring color back to the default green (used by the
-- Skill Slots reset box and General "Reset all positions and scales").
ResetChargeRingColor = function()
	Settings.ChargeRingColor = {tint = "5AE332", alpha = 1}
	Settings.ChargeRingBrightness = 100
	-- forget the saved color, so it stays green after /reloadui
	Component.SaveSetting("Option-colorpicker:ActionBarChargeRingColor", nil)
	Component.SaveSetting("option-colorpicker:ActionBarChargeRingColor", nil)
	-- brightness back to 100%
	Component.SaveSetting("Option-slider:ActionBarChargeRingBrightness", nil)
	Component.SaveSetting("option-slider:ActionBarChargeRingBrightness", nil)
	Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", '{"id":"ActionBarChargeRingBrightness","value":100}')
	-- tell the options screen, so the color picker shows green again too
	Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption",
		'{"id":"ActionBarChargeRingColor","value":{"tint":"5AE332","alpha":1}}')
	if ready and slots[4] then drawChargeRing() end
end

	-- InfoBucket sends every option change to OnMessageOption. Pass ours on.
for optionId in pairs(OPTION_NAMES) do
	OnMessageOption[optionId] = function(message)
		onOption(optionId, message)
	end
end
local ActionBarOldLoaded = OnMessageOption.__LOADED
OnMessageOption.__LOADED = function(message)
	if ActionBarOldLoaded ~= nil then ActionBarOldLoaded(message) end
	onOption("__LOADED", message)
end
local ActionBarOldDisplay = OnMessageOption.__DISPLAY
OnMessageOption.__DISPLAY = function(message)
	if ActionBarOldDisplay ~= nil then ActionBarOldDisplay(message) end
	onOption("__DISPLAY", message)
end
end

-- ##########################################################################
-- Show / Hide Sections in the General tab, and HUD Editor boxes
-- ##########################################################################
do
	-- section id (the section's own "Show ..." tick box) -> tick box in General
	local SECTION_TOGGLES = {
		{section = "HealthEnabled", general = "GeneralToggleHealth", frames = {UI.Health.Frame}},
		{section = "AmmoEnabled", general = "GeneralToggleAmmo", frames = {UI.Ammo.Frame}},
		{section = "EnergyEnabled", general = "GeneralToggleEnergy", frames = {UI.Energy.Frame}},
		{section = "TargetEnabled", general = "GeneralToggleTarget", frames = {UI.Target.Frame}},
		{section = "ThumperEnabled", general = "GeneralToggleThumper", frames = {Component.GetFrame("ThumperInfo")}},
		{section = "SquadsShow", general = "GeneralToggleSquads", frames = {Component.GetFrame("SquadFrames")}},
		{section = "ActionBarEnabled", general = "GeneralToggleSkillSlots",
			frames = {Component.GetFrame("ActionBarSlot1"), Component.GetFrame("ActionBarSlot2"),
				Component.GetFrame("ActionBarSlot3"), Component.GetFrame("ActionBarSlot4"),
				Component.GetFrame("ActionBarSlot5")}},
		{section = "DEP_Enabled", general = "GeneralToggleDeployables", frames = {Component.GetFrame("DeployablesInfo")},
			apply = function(message) IB_Deployables_HandleOption("DEP_Enabled", message) end},
		{section = "NP_ENABLED", general = "GeneralToggleNameplates", frames = {},
			apply = function(message) NP_HandleOption("NP_ENABLED", message) end},
	}
		local sectionState = {}     -- last known on/off value of each section
	local togglesLoaded = false -- true after all saved options have been sent

	local function toOnOff(value)
		return value == true or value == "true" or value == 1
	end

	-- Change another tick box through our own options Liaison. The library only
	-- acts when the value is different, saves it, and tells us about the change.
	local function setOptionValue(id, value)
		local text = "false"
		if value then text = "true" end
		Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption",
			'{"id":"' .. id .. '","value":' .. text .. '}')
	end

	-- Hide a section's box in the HUD Editor while the section is off.
	-- This only hides the outline box; the saved position and scale stay as they are.
	local function updateEditorBoxes(item)
		local off = not sectionState[item.section]
		for _, frame in ipairs(item.frames) do
			-- pass the frame itself (not its name): the library looks the box up
			-- by the frame, the same way it was added
			if frame ~= nil then
				InterfaceOptions.DisableFrameMobility(frame, off)
			end
		end
	end

	-- the section handlers, so a General tick box can run them directly
	local sectionHandler = {}

	-- A section's own tick box changed (or was loaded)
	for _, item in ipairs(SECTION_TOGGLES) do
		local old = OnMessageOption[item.section]
		local handler = function(message)
			if old ~= nil then old(message) end
			-- sections handled outside OnMessageOption (Deployables, Nameplates)
			if item.apply ~= nil then item.apply(message) end
			sectionState[item.section] = toOnOff(message)
			updateEditorBoxes(item)
			-- Deployables: the HUD Editor box also stays hidden while "Show Deployables List" is off
			if item.section == "DEP_Enabled" and DEP_UpdateListEditorBox ~= nil then DEP_UpdateListEditorBox() end
			if togglesLoaded then
				setOptionValue(item.general, sectionState[item.section])
			end
		end
		sectionHandler[item.section] = handler
		OnMessageOption[item.section] = handler
	end

	-- A tick box in General -> Show / Hide Sections changed
	for _, item in ipairs(SECTION_TOGGLES) do
		OnMessageOption[item.general] = function(message)
			-- while loading, the section's own saved value decides, not this copy
			if not togglesLoaded then return end
			local want = toOnOff(message)
			if sectionState[item.section] ~= want then
				-- turn the section on/off right away (show/hide + HUD Editor box)
				sectionHandler[item.section](want)
				-- and save it as the section's own setting, so it stays after /reloadui
				setOptionValue(item.section, want)
			end
		end
	end

	local TogglesOldLoaded = OnMessageOption.__LOADED
	OnMessageOption.__LOADED = function(message)
		if TogglesOldLoaded ~= nil then TogglesOldLoaded(message) end
		togglesLoaded = true
		-- the section's own saved value is the real one: copy it to the General tick box
		for _, item in ipairs(SECTION_TOGGLES) do
			if sectionState[item.section] == nil then sectionState[item.section] = true end
			updateEditorBoxes(item)
			if item.section == "DEP_Enabled" and DEP_UpdateListEditorBox ~= nil then DEP_UpdateListEditorBox() end
			setOptionValue(item.general, sectionState[item.section])
		end
	end
end


-- ##########################################################################
-- Target preview while the HUD Editor (Interface options) is open
-- ##########################################################################
local TargetPreviewShown = false

local function TargetShowPreview()
	if not (UI.General.Enabled and UI.Target.Enabled) then
		return
	end
	CancelTargetFade()
	TargetPreviewShown = true
	UI.Target.Frame:SetParam("alpha", 1)
	UI.Target.Name:SetText("Sample Target")
	UI.Target.Name:SetTextColor(COLORS.WHITE)
	-- sample extra info, so the enabled boxes can be seen while positioning
	local sample = ""
	if TargetExtra.Title then sample = "Thunderstruck" end
	local extras = {}
	if TargetExtra.Battleframe then extras[#extras + 1] = "Engineer" end
	if TargetExtra.Distance then extras[#extras + 1] = "24m" end
	for i = 1, #extras do
		if sample ~= "" then sample = sample .. "  -  " end
		sample = sample .. extras[i]
	end
	UI.Target.Title:SetText(FitText(sample, "UbuntuBold_13", TARGET_TITLE_WIDTH))
	UI.Target.Level:SetText("")
	ShowTargetHealth({ Health = 750, MaxHealth = 1000 })
end

TargetExtraRefreshPreview = function()
	if TargetPreviewShown then
		TargetShowPreview()
	end
end

local function TargetHidePreview()
	if not TargetPreviewShown then
		return
	end
	TargetPreviewShown = false
	CancelTargetFade()
	if TargetFrameShown and TentityId ~= nil then
		-- a real target is showing: draw it again
		TargetMain({entityId = TentityId})
		return
	end
	if TargetFrameShown or TargetHolding then
		return   -- a held target stays as it is
	end
	ClearAndHideTargetFrame()
end

-- while the sample is showing, real target updates must not replace it
local TargetPreviewOldMain = TargetMain
TargetMain = function(args)
	TargetPreviewOldMain(args)
	if TargetPreviewShown then
		TargetShowPreview()
	end
end

local TargetPreviewOldDisplay = OnMessageOption.__DISPLAY
OnMessageOption.__DISPLAY = function(message)
	if TargetPreviewOldDisplay ~= nil then
		TargetPreviewOldDisplay(message)
	end
	if message == true then
		TargetShowPreview()
	else
		TargetHidePreview()
	end
end
-- ##########################################################################
-- Health, Ammo and Energy examples while the HUD Editor (Interface options) is open
-- ##########################################################################
local HudPreviewShown = false

local function ShowHealthPreview()
	if not (UI.General.Enabled and UI.Health.Enabled) then return end
	local ratio = 1200 / 1600
	UI.Health.HP:SetText(ShortNumber(1200))
	UI.Health.HP:SetTextColor(HealthTextColor(ratio):toRGB())
	UI.Health.HPmax:SetText(ShortNumber(1600))
	UI.Health.HPmax:SetTextColor(COLORS.STOCK_BLUE)
	UI.Health.Frame:ParamTo("alpha", 1, 0.01, 0)
end

local function ShowAmmoPreview()
	if not (UI.General.Enabled and UI.Ammo.Enabled) then return end
	local clipRatio = 24 / 30
	local ammoRatio = 90 / 150
	UI.Ammo.Clip:SetText(ShortNumber(24))
	UI.Ammo.Clip:SetTextColor(AmmoTextColor(clipRatio, COLORS.WHITE):toRGB())
	UI.Ammo.Ammo:SetText(ShortNumber(90))
	UI.Ammo.Ammo:SetTextColor(AmmoTextColor(ammoRatio, COLORS.STOCK_BLUE):toRGB())
	UI.Ammo.ClipBar:MaskMoveTo("bottom:_; height:" .. math.floor(clipRatio * 76) .. "%", 0, 0, "ease-in")
	UI.Ammo.ClipBar:ParamTo("tint", AmmoTextColor(clipRatio, COLORS.WHITE):toRGB(), 0.01, 0)
	UI.Ammo.AmmoBar:MaskMoveTo("bottom:_; height:" .. math.floor(ammoRatio * 76) .. "%", 0, 0, "ease-in")
	UI.Ammo.AmmoBar:ParamTo("tint", AmmoTextColor(ammoRatio, COLORS.STOCK_BLUE):toRGB(), 0.01, 0)
	UI.Ammo.Frame:ParamTo("alpha", 1, 0.01, 0)
end

local function ShowEnergyPreview()
	if not (UI.General.Enabled and UI.Energy.Enabled) then return end
	UI.Energy.Text:SetText("65%")
	UI.Energy.Text:SetTextColor(COLORS.WHITE)
	UI.Energy.Frame:ParamTo("alpha", 1, 0.01, 0)
end

local function ShowHudPreviews()
	HudPreviewShown = true
	ShowHealthPreview()
	ShowAmmoPreview()
	ShowEnergyPreview()
end

local function HideHudPreviews()
	if not HudPreviewShown then return end
	HudPreviewShown = false
	-- back to the real values (auto-hide when full is applied again)
	OnHealthChange()
	OnWeaponChange()
	OnEnergyChange()
end

-- live updates while the HUD Editor is open must not replace the examples
local HudPreviewOldHealth = OnHealthChange
OnHealthChange = function(args)
	HudPreviewOldHealth(args)
	if HudPreviewShown then ShowHealthPreview() end
end
local HudPreviewOldWeaponState = OnWeaponStateChange
OnWeaponStateChange = function(args)
	HudPreviewOldWeaponState(args)
	if HudPreviewShown then ShowAmmoPreview() end
end
local HudPreviewOldWeapon = OnWeaponChange
OnWeaponChange = function(...)
	HudPreviewOldWeapon(...)
	if HudPreviewShown then ShowAmmoPreview() end
end
local HudPreviewOldEnergy = OnEnergyChange
OnEnergyChange = function(args)
	HudPreviewOldEnergy(args)
	if HudPreviewShown then ShowEnergyPreview() end
end

local HudPreviewOldDisplay = OnMessageOption.__DISPLAY
OnMessageOption.__DISPLAY = function(message)
	if HudPreviewOldDisplay ~= nil then
		HudPreviewOldDisplay(message)
	end
	if message == true then
		ShowHudPreviews()
	else
		HideHudPreviews()
	end
end


-- ----------------------------------------------------------------------------
-- Reload UI button on the ESC / Dashboard menu
-- The stock EscMenu hides the HUD with MY_HIDE_HUD_REQUEST {reason="dashboard"}.
-- HudManager then sends MY_HUD_SHOW with show=false and dashboard=true, and
-- show=true when the HUD comes back (ESC closed, or Options opened from ESC).
-- ----------------------------------------------------------------------------
local ReloadUiOpen = false
local ReloadUiWanted = true

local function ReloadUiToBool(v, default)
	if v == nil then return default end
	if v == false or v == "false" or v == 0 or v == "0" then return false end
	return true
end

local function ReloadUiUpdate()
	local frame = Component.GetFrame("ReloadUiButton")
	if not frame then return end
	local enabled = not (UI and UI.General and UI.General.Enabled == false)
	if ReloadUiOpen and ReloadUiWanted and enabled then
		frame:Show()
	else
		frame:Hide()
	end
end

function ReloadUiInit()
	local text = Component.GetWidget("ReloadUiText")
	if text then text:SetText("Reload UI") end
	ReloadUiOpen = false
	ReloadUiUpdate()
end

function ReloadUiOnClick()
	if System and System.ReloadUI then
		System.ReloadUI()
	end
end

function ReloadUiOnEnter()
	local hover = Component.GetWidget("ReloadUiHover")
	if hover then hover:SetParam("alpha", 0.35) end
end

function ReloadUiOnLeave()
	local hover = Component.GetWidget("ReloadUiHover")
	if hover then hover:SetParam("alpha", 0) end
end

local ReloadUiOldHudShow = MyHudShow
function MyHudShow(args)
	if ReloadUiOldHudShow ~= nil then ReloadUiOldHudShow(args) end
	if type(args) == "table" then
		if args.dashboard then
			ReloadUiOpen = true
		elseif args.show == true or args.show == false then
			ReloadUiOpen = false
		end
	end
	ReloadUiUpdate()
end

OnMessageOption.GeneralReloadUiButton = function(message)
	ReloadUiWanted = ReloadUiToBool(message, true)
	ReloadUiUpdate()
end

local ReloadUiOldEnabled = OnMessageOption.ENABLED
OnMessageOption.ENABLED = function(message)
	if ReloadUiOldEnabled ~= nil then ReloadUiOldEnabled(message) end
	ReloadUiUpdate()
end


-- ##########################################################################
-- Nameplates (PlayerPlates merged in as the companion component InfobucketPlates)
-- All nameplate settings are on the "Nameplates" tab here. Each change is sent
-- to InfobucketPlates as "ID|type|value". InfobucketPlates asks for all settings
-- with NP_SYNC when it loads, so the load order does not matter.
-- ##########################################################################
	-- General
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_ENABLED", label="Enable Nameplates", default=true, tooltip="Enable or Disable PlayerPlates"})

	InterfaceOptions.StartGroup({subtab = {"Nameplates"}, label="Style & Layout"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Nameplates"}, id="NP_PLATE_STYLE", label="Plate Style", default="tenths", tooltip="Changes Healthbar Style"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_PLATE_STYLE", label="SlimHP", val="slimhp"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_PLATE_STYLE", label="Tenths", val="tenths"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_PLATE_STYLE", label="Beta", val="beta"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_PLATE_STYLE", label="Modern", val="modern"});
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_PLATE_SCALE", label="Scale Plates", default=1.5, min=.5, max=2, inc=0.01, format="%0.0f", multi=100, suffix="%"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_PLATE_MOVE", label="Move Plates Up/Down", default=160, min=160, max=320, inc=10, multi=1, suffix=""})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_PLATE_ALPHA", label="Plate Transparency", default=1.0, min=0, max=1, inc=0.01, format="%0.0f", multi=100, suffix="%"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_SHADOW_ALPHA", label="Shadow Transparency", default=0.8, min=0, max=1, inc=0.01, format="%0.0f", multi=100, suffix="%"})
	InterfaceOptions.StopGroup({subtab = {"Nameplates"}});

	InterfaceOptions.StartGroup({subtab = {"Nameplates"}, label="Display & Text"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Nameplates"}, id="NP_NUMBERHP", label="HP Numbers of target", default="enemyonly", tooltip="Adds HP numbers under the targets health bar"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_NUMBERHP", label="None", val="none"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_NUMBERHP", label="Enemy only", val="enemyonly"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_NUMBERHP", label="Everything", val="both"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Nameplates"}, id="NP_SHOW_TITLES", label="Show Titles", default="sin_view_only", tooltip="Chose when to see a Players title"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_SHOW_TITLES", label="Always", val="always"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_SHOW_TITLES", label="SIN View Only", val="sin_view_only"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_SHOW_TITLES", label="Never", val="never"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Nameplates"}, id="NP_SHOW_ARMYTAG", label="Show Army Tag", default="sin_view_only", tooltip="Chose when to see a Players Army tag"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_SHOW_ARMYTAG", label="Always", val="always"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_SHOW_ARMYTAG", label="SIN View Only", val="sin_view_only"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_SHOW_ARMYTAG", label="Never", val="never"});
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_INTERESTED_PLAYERS", label="Always Show Players Names", default=true})
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_INTERESTED_SQUAD", label="Always Show Squad/Army Names", default=true})
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_INTERESTED_VENDORS", label="Always Show Vendor Names", default=false, tooltip="Show vendor names and the $ icon within the Vendors visibility range without aiming at them. Off: vendor names only show when aimed at or in SIN view."})
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_HIDE_FULL_HEALTHBARS", label="Hide Full Health Bars", default=true, tooltip="Hides Healthbar of non-hostile NPC's when they are at full Health"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_CORPSE_FADE", label="Fade Corpse Delay", default=1000, min=0, max=5000, inc=1000, suffix="ms", tooltip="How long before a corpse fades (1000ms = 1second)"})
	InterfaceOptions.StopGroup({subtab = {"Nameplates"}});

	-- Colors
	InterfaceOptions.StartGroup({subtab = {"Nameplates"}, label="Color Modes"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Nameplates"}, id="NP_COLOR_SETTINGS_NAME", label="Name Color Mode", default="relationship", tooltip="Color to use for the Name"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_COLOR_SETTINGS_NAME", label="Use Relationship Color", val="relationship"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_COLOR_SETTINGS_NAME", label="Use Difficulty Color", val="stage"});
	InterfaceOptions.AddChoiceMenu({subtab = {"Nameplates"}, id="NP_COLOR_SETTINGS_HEALTH_BAR", label="Health Bar Color Mode", default="stage", tooltip="Color to use for the Health Bar"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_COLOR_SETTINGS_HEALTH_BAR", label="Use Relationship Color", val="relationship"});
		InterfaceOptions.AddChoiceEntry({subtab = {"Nameplates"}, menuId="NP_COLOR_SETTINGS_HEALTH_BAR", label="Use Difficulty Color", val="stage"});
	InterfaceOptions.StopGroup({subtab = {"Nameplates"}});

	InterfaceOptions.StartGroup({subtab = {"Nameplates"}, label="Relationship Colors"});
	InterfaceOptions.AddColorPicker({subtab = {"Nameplates"}, id="NP_COLOR_PICKER_RELATIONSHIP_HOSTILE", label="Hostile", default={tint=Component.LookupColor("hostile").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Nameplates"}, id="NP_COLOR_PICKER_RELATIONSHIP_NEUTRAL", label="Neutral", default={tint=Component.LookupColor("neutral").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Nameplates"}, id="NP_COLOR_PICKER_RELATIONSHIP_NPC", label="Friendly NPC", default={tint=Component.LookupColor("npc").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Nameplates"}, id="NP_COLOR_PICKER_RELATIONSHIP_SQUAD", label="Squad", default={tint=Component.LookupColor("squad").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Nameplates"}, id="NP_COLOR_PICKER_RELATIONSHIP_FRIEND", label="Friend", default={tint=Component.LookupColor("me").rgb}});
	InterfaceOptions.AddColorPicker({subtab = {"Nameplates"}, id="NP_COLOR_PICKER_RELATIONSHIP_ARMY", label="Army", default={tint="#FF00FF"}});
	InterfaceOptions.AddColorPicker({subtab = {"Nameplates"}, id="NP_COLOR_PICKER_RELATIONSHIP_STATION", label="Stations", default={tint=Component.LookupColor("me").rgb}});
	InterfaceOptions.StopGroup({subtab = {"Nameplates"}});

	-- Visibility & Loot
	InterfaceOptions.StartGroup({subtab = {"Nameplates"}, label="Visibility Range"});
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_BATTLEFRAME_STATIONS", label="Battleframe Stations", default=100, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_VENDORS", label="Vendors", default=100, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_GLIDER_PADS", label="Glider Pads", default=100, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_ARES_ITEMS", label="ARES Mission Items", default=100, min=0, inc=10, max=200, suffix="m"});
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_LOOT", label="Loot", default=200, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_POWERUPS", label="Ammo/Health Stations", default=40, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_SIN_IMPRINTS", label="SIN Imprints", default=200, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_ARCPORT", label="Melding Fragment Arcfolders", default=100, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.AddSlider({subtab = {"Nameplates"}, id="NP_INC_VIS_GARAGE", label="Battleframe Garage", default=150, min=0, inc=10, max=200, suffix="m"})
	InterfaceOptions.StopGroup({subtab = {"Nameplates"}});

	InterfaceOptions.StartGroup({subtab = {"Nameplates"}, label="Powerups & Loot"});
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_HIDE_POWERUPS", label="Hide Powerups", default=false, tooltip="Hide nameplates for powerups (Ammo/Health Powerups, Damage Up!, Refresh!, Supercharge!) and Ammo/Health Stations"})

	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_HIDE_SALVAGE", label="Hide Salvage Loot", default=false, tooltip="Don't show Salvage quality Loot"})
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_HIDE_COMMON", label="Hide Common Loot", default=false, tooltip="Don't show Common quality Loot"})
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_HIDE_UNCOMMON", label="Hide Uncommon Loot", default=false, tooltip="Don't show Uncommon quality Loot"})
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_HIDE_RARE", label="Hide Rare Loot", default=false, tooltip="Don't show Rare quality Loot"})
	InterfaceOptions.AddCheckBox({subtab = {"Nameplates"}, id="NP_HIDE_EPIC", label="Hide Epic Loot", default=false, tooltip="Don't show Epic quality Loot"})
	InterfaceOptions.StopGroup({subtab = {"Nameplates"}});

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
	table.insert(parts, "DEP_CIRCLES=b:" .. tostring(DEPLOYABLES == nil or DEPLOYABLES.Circles ~= false))
	table.insert(parts, "DEP_CIRCLE_STYLE=s:" .. tostring((DEPLOYABLES and DEPLOYABLES.CircleStyle) or "both"))
	table.insert(parts, "DEP_HIDE_NAMES=b:" .. tostring(DEPLOYABLES == nil or DEPLOYABLES.HideNames ~= false))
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
function NP_HandleOption(id, val)
	if id == "__LOADED" then
		NP_Loaded = true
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

-- InfobucketPlates asks for all settings (sent to our Liaison frame)
require "lib/lib_Liaison"
-- (The nameplates code is in this component now and asks directly through IB_PushNameplateSettings.)
function IB_PushNameplateSettings()
	NP_SendAll()
	if DEP_SendAllPlateTimers ~= nil then
		DEP_SendAllPlateTimers()
	end
end

-- ##########################################################################
-- Deployables: your own deployables (turrets, stations, shields...) with
-- name, timer, a health bar and a remaining-time bar of the same thickness.
-- Same simple look as the Target, Thumper and Squad bars.
-- Based on the idea of DeployableHelper, written fresh for InfoBucket.
-- ##########################################################################
DEPLOYABLES = {
	Enabled = true,
	ShowList = true,  -- Show Deployables List (HUD list only; the 3D circles keep working when off)
	ShowHealth = true,
	ShowTimer = true,
	ShowTimerBar = true,
	TimeBarColor = {tint = "B8B8B8", alpha = 1},     -- Time Bar Color (normal, more than 50% time left)
	TimeBarWarnColor = {tint = "FFDD00", alpha = 1}, -- Time Bar Warning Color (20% to 50% left)
	TimeBarLowColor = {tint = "FF3333", alpha = 1},  -- Time Bar Low Color (less than 20% left)
	GrowUp = false,
	Width = 260,
	MaxRows = 8,
	List = {},        -- key -> deployable record
	Pending = {},     -- key -> {id, created} waiting for the game to give info
	Seen = {},        -- key -> client time (ms) when the entity first appeared
	SeenIds = {},     -- key -> entity id
	Casts = {},       -- recent deployable ability uses {time, ability, name, typeId, multi}
	PlayerId = nil,
	Ready = false,
	Preview = false,
	HudShown = true,
	Timer = nil,
	Circles = true,   -- Show Nameplate Timer Circles (sent to InfobucketPlates)
	CircleStyle = "both", -- Timer Circle Style: "both", "drain" or "solid"
	HideNames = true,    -- Hide Deployable Names (sent to InfobucketPlates)
	SentTimers = {}, -- key -> "created|duration" last sent to InfobucketPlates
}

local DEP_MAX_ROWS = 12
local DEP_ROW_HEIGHT = 42
local DEP_FRAME_WIDTH = 360
local DEP_CAST_WINDOW = 3000

-- Deployable abilities (ARES-35 ids seen by DeployableHelper)
local DEP_ABILITIES = {
	["34629"] = { typeId = "606", multi = true },
	["34651"] = { typeId = "612" },
	["34744"] = { typeId = "658", name = "Restock Station" },
	["35542"] = { typeId = "946" },
	["35569"] = { typeId = "983", name = "Engineer Anti-Personnel Turret" },
}

-- Fallback lifetimes in seconds, matched by part of the name (lower case).
-- Heavy Turret lasts 10 minutes. If the game gives a live duration for it, that is used instead.
local DEP_DURATIONS = {
	{ "heavy turret", 600 },
	{ "multi turret", 180 },
	{ "multi deploy turret", 180 },
	{ "restock station", 45 },
	{ "supply station", 45 },
	{ "anti-personnel", 20 },
	{ "forcefield", 8 },
	{ "sin beacon", 30 },
}

local function DEP_Now()
	if System ~= nil and System.GetClientTime ~= nil then
		local t = tonumber(System.GetClientTime())
		if t ~= nil then
			return t
		end
	end
	return 0
end

local function DEP_Lower(s)
	if s == nil then return "" end
	return string.lower(tostring(s))
end

local function DEP_Contains(text, part)
	return string.find(DEP_Lower(text), part, 1, true) ~= nil
end

local function DEP_SameId(a, b)
	if a == nil or b == nil then return false end
	if isequal ~= nil then
		return isequal(a, b) or tostring(a) == tostring(b)
	end
	return tostring(a) == tostring(b)
end

local function DEP_IsRestock(name)
	return DEP_Contains(name, "restock station")
end

local function DEP_FallbackDuration(name, typeName)
	for _, d in ipairs(DEP_DURATIONS) do
		if DEP_Contains(name, d[1]) or DEP_Contains(typeName, d[1]) then
			return d[2]
		end
	end
	return nil
end

-- "Heavy Turret - Rank I" -> "Heavy Turret" (drop the rank at the end of the name)
local function DEP_DisplayName(name)
	if name == nil then return nil end
	return (string.gsub(name, "%s*%-%s*[Rr]ank%s+[%w]+$", ""))
end

local function DEP_FormatTime(seconds, plus)
	seconds = math.max(0, math.floor(seconds + 0.5))
	local m = math.floor(seconds / 60)
	local s = seconds % 60
	local text = string.format("%02d:%02d", m, s)
	if plus then
		text = "+" .. text
	end
	return text
end

-- ---------------------------------------------------------------- tracking

local function DEP_Queue(entityId, created, ability)
	local key = tostring(entityId)
	if DEPLOYABLES.List[key] == nil then
		local p = DEPLOYABLES.Pending[key] or { id = entityId }
		p.created = p.created or created
		p.ability = p.ability or ability
		DEPLOYABLES.Pending[key] = p
	end
end

-- Looks at one entity and queues it if it is one of our deployables
local function DEP_Check(entityId, created)
	if entityId == nil or Game.GetTargetInfo == nil then return nil end
	local info = Game.GetTargetInfo(entityId)
	if info == nil then return nil end
	if not (info.type == "deployable" or info.type == "turret" or info.deployableTypeId ~= nil
		or DEP_ABILITIES[tostring(info.sourceAbilityId)] ~= nil) then
		return nil
	end
	local key = tostring(entityId)
	DEPLOYABLES.SeenIds[key] = entityId
	if DEPLOYABLES.Seen[key] == nil then
		DEPLOYABLES.Seen[key] = created or false
	end
	if info.ownerId ~= nil and DEP_SameId(info.ownerId, DEPLOYABLES.PlayerId) then
		DEP_Queue(entityId, DEPLOYABLES.Seen[key] or nil)
	end
	return info
end

local function DEP_ReadRoster()
	if Player.GetActiveDeployables ~= nil then
		for _, id in pairs(Player.GetActiveDeployables() or {}) do
			DEP_Queue(id)
		end
	end
	if Game.GetAvailableTargets ~= nil then
		for _, id in ipairs(Game.GetAvailableTargets() or {}) do
			DEP_Check(id)
		end
	end
end

-- Restock Station: ARES-35 can confirm the cast without giving an entity.
-- Show an estimated row until the real entity shows up.
local function DEP_StartStation(now)
	for _, row in pairs(DEPLOYABLES.List) do
		if row.restock and row.created ~= nil and math.abs(now - row.created) < 500 then
			return
		end
	end
	local key = "station:" .. tostring(now)
	DEPLOYABLES.List[key] = { key = key, id = nil, name = "Restock Station", created = now, estimated = true, restock = true, health = 1 }
end

local function DEP_AdoptStation(info, entry)
	if not (DEP_IsRestock(info.name) or DEP_IsRestock(info.deployableType) or tostring(entry.ability) == "34744") then
		return
	end
	local now = DEP_Now()
	for key, row in pairs(DEPLOYABLES.List) do
		if row.estimated and now - row.created <= DEP_CAST_WINDOW + 1000 then
			entry.created = row.created
			entry.ability = "34744"
			DEPLOYABLES.List[key] = nil
			return
		end
	end
end

local function DEP_MatchesCast(cast, info)
	local source = tonumber(info.sourceAbilityId)
	if source ~= nil and source > 0 then
		return tostring(source) == cast.ability
	end
	if cast.typeId ~= nil and tostring(info.deployableTypeId) == cast.typeId then return true end
	if cast.name ~= nil and (info.name == cast.name or info.deployableType == cast.name) then return true end
	if cast.multi then
		return tostring(info.deployableTypeId) == "606" or DEP_Contains(info.name, "multi turret") or DEP_Contains(info.deployableType, "multi turret")
	end
	if cast.ability == "35542" then
		return tonumber(info.deployableTypeId) == 947 or DEP_Contains(info.name, "heavy turret")
	end
	if cast.ability == "34744" then
		return DEP_IsRestock(info.name) or DEP_IsRestock(info.deployableType)
	end
	return false
end

-- Match deployables that have no owner info to our recent ability uses
local function DEP_MatchCasts()
	if #DEPLOYABLES.Casts == 0 then return end
	local now = DEP_Now()
	local ids = {}
	if Game.GetAvailableTargets ~= nil then
		for _, id in pairs(Game.GetAvailableTargets() or {}) do ids[tostring(id)] = id end
	end
	for key, created in pairs(DEPLOYABLES.Seen) do
		if created and now - created <= DEP_CAST_WINDOW and ids[key] == nil then
			ids[key] = DEPLOYABLES.SeenIds[key]
		end
	end
	local targets = {}
	for _, id in pairs(ids) do
		local info = DEP_Check(id)
		local key = tostring(id)
		local created = DEPLOYABLES.Seen[key]
		if info ~= nil and created and not info.hostile and (info.ownerId == nil or tostring(info.ownerId) == "0") then
			table.insert(targets, { id = id, info = info, created = created })
		end
	end
	local waiting = {}
	for _, cast in ipairs(DEPLOYABLES.Casts) do
		if now - cast.time <= DEP_CAST_WINDOW then
			local best = nil
			for _, t in ipairs(targets) do
				local key = tostring(t.id)
				if t.created - cast.time >= -500 and DEPLOYABLES.Pending[key] == nil and DEPLOYABLES.List[key] == nil
					and DEP_MatchesCast(cast, t.info) then
					best = t
					if not cast.multi then break end
				end
			end
			if best ~= nil then
				DEP_Queue(best.id, cast.time, cast.ability)
				best.used = true
			else
				table.insert(waiting, cast)
			end
		end
	end
	DEPLOYABLES.Casts = waiting
end

-- Update one tracked deployable. Returns false if it is gone.
local function DEP_UpdateRow(row)
	local now = DEP_Now()
	if row.estimated then
		local duration = DEP_FallbackDuration(row.name) or 45
		row.duration = duration
		row.remaining = math.max(0, duration - (now - row.created) / 1000)
		return row.remaining > 0
	end
	local info = Game.GetTargetInfo(row.id)
	local status = Game.GetTargetStatus and Game.GetTargetStatus(row.id) or nil
	if (status ~= nil and status.state == "dead") or (info == nil and Game.IsTargetAvailable ~= nil and not Game.IsTargetAvailable(row.id)) then
		return false
	end
	if info ~= nil then
		if info.name ~= nil and info.name ~= "" then row.name = info.name end
		row.typeName = info.deployableType or row.typeName
		if tonumber(info.sourceAbilityId) ~= nil and tonumber(info.sourceAbilityId) > 0 then
			row.ability = tostring(info.sourceAbilityId)
		end
	end
	row.restock = row.restock or DEP_IsRestock(row.name) or DEP_IsRestock(row.typeName)
	local vitals = Game.GetTargetVitals and Game.GetTargetVitals(row.id) or nil
	local pct = vitals ~= nil and tonumber(vitals.health_pct) or nil
	if pct == nil and vitals ~= nil and tonumber(vitals.Health) ~= nil and tonumber(vitals.MaxHealth) ~= nil and tonumber(vitals.MaxHealth) > 0 then
		pct = tonumber(vitals.Health) / tonumber(vitals.MaxHealth)
	end
	if pct ~= nil then row.health = math.max(0, math.min(1, pct)) end
	if row.created == nil then row.created = row.firstSeen end
	row.elapsed = math.max(0, (now - (row.created or row.firstSeen)) / 1000)

	local duration = DEP_FallbackDuration(row.name, row.typeName)
	local remaining = nil
	local liveTotal = status ~= nil and tonumber(status.state_dur_total) or nil
	local liveRemaining = status ~= nil and tonumber(status.state_dur_remaining) or nil
	if liveTotal ~= nil and liveTotal > 0 and liveRemaining ~= nil and liveRemaining >= 0 then
		row.liveDuration = liveTotal
		row.liveExpiry = now + liveRemaining * 1000
	end
	if row.liveExpiry ~= nil and (row.restock or duration == nil or row.created == nil or DEP_Contains(row.name, "turret")) then
		duration = row.liveDuration
		remaining = (row.liveExpiry - now) / 1000
	elseif duration ~= nil and row.created ~= nil then
		remaining = duration - (now - row.created) / 1000
	end
	row.duration = duration
	row.remaining = remaining ~= nil and math.max(0, remaining) or nil
	return true
end

-- Time bar colours from the Deployables colour pickers.
-- Reads a colour picker value as tint "#RRGGBB" and alpha 0..1. Accepts a table {tint=..., alpha=...},
-- saved JSON text, "RRGGBB", "#RRGGBB" or "AARRGGBB".
function DEP_ReadColor(c, defaultTint)
	local tint, alpha = nil, 1
	if type(c) == "string" and string.find(c, "tint", 1, true) then
		local t = string.match(c, '"tint"%s*:%s*"#?(%x+)"')
		local a = string.match(c, '"alpha"%s*:%s*([%d%.]+)')
		if a ~= nil then alpha = tonumber(a) or 1 end
		c = t or c
	end
	if type(c) == "table" then
		tint = c.tint or c.Tint or c.color
		if c.alpha ~= nil then alpha = tonumber(c.alpha) or 1 end
	else
		tint = c
	end
	if type(tint) ~= "string" then tint = defaultTint end
	tint = string.gsub(tint, "#", "")
	if string.len(tint) == 8 then tint = string.sub(tint, 3) end
	if string.len(tint) ~= 6 or string.match(tint, "^%x+$") == nil then tint = defaultTint end
	if alpha < 0 then alpha = 0 end
	if alpha > 1 then alpha = 1 end
	return "#" .. string.upper(tint), alpha
end

-- Same steps as the 3D timer circle: normal while more than 50% of the time is left,
-- warning from 20% to 50%, low below 20%.
function DEP_TimeBarColor(ratio)
	if ratio ~= nil and ratio < 0.2 then
		return DEP_ReadColor(DEPLOYABLES.TimeBarLowColor, "FF3333")
	elseif ratio ~= nil and ratio <= 0.5 then
		return DEP_ReadColor(DEPLOYABLES.TimeBarWarnColor, "FFDD00")
	end
	return DEP_ReadColor(DEPLOYABLES.TimeBarColor, "B8B8B8")
end

-- ---------------------------------------------------------------- drawing

-- Top of row number index (1 = first). Grow Down: from the top. Grow Up: stacked upward from the bottom.
local function DEP_RowTop(index, count)
	if DEPLOYABLES.GrowUp then
		return (DEP_MAX_ROWS - (count - index + 1)) * DEP_ROW_HEIGHT + 2
	end
	return (index - 1) * DEP_ROW_HEIGHT + 2
end

local DEP_WIDGETS = { "DepName", "DepTimer", "DepHpTrack", "DepHpBar", "DepTimeTrack", "DepTimeBar" }

local function DEP_HideRow(i)
	for _, w in ipairs(DEP_WIDGETS) do
		Component.GetWidget(w .. i):Show(false)
	end
end

local function DEP_SetRow(i, top, name, timer, health, timeRatio)
	local w = DEPLOYABLES.Width
	local barW = w - 16
	local nameW = Component.GetWidget("DepName" .. i)
	-- name ends 12 px before the timer starts (timer box is 66 px, 8 px from the right edge)
	nameW:SetDims("left:8; width:" .. (w - 16 - 66 - 12) .. "; top:" .. (top + 3) .. "; height:22")
	nameW:SetText(name or "")
	nameW:Show(true)
	local timerW = Component.GetWidget("DepTimer" .. i)
	timerW:SetDims("left:" .. (w - 8 - 66) .. "; width:66; top:" .. (top + 3) .. "; height:22")
	timerW:SetText(timer or "")
	timerW:Show(DEPLOYABLES.ShowTimer)

	local hpTrack = Component.GetWidget("DepHpTrack" .. i)
	local hpBar = Component.GetWidget("DepHpBar" .. i)
	hpTrack:SetDims("left:8; width:" .. barW .. "; top:" .. (top + 28) .. "; height:4")
	hpTrack:Show(DEPLOYABLES.ShowHealth)
	if DEPLOYABLES.ShowHealth and health ~= nil then
		hpBar:SetDims("left:8; width:" .. math.floor(barW * health + 0.5) .. "; top:" .. (top + 28) .. "; height:4")
		hpBar:SetParam("tint", HealthBarColor(health):toRGB())
		hpBar:Show(true)
	else
		hpBar:Show(false)
	end

	local tTrack = Component.GetWidget("DepTimeTrack" .. i)
	local tBar = Component.GetWidget("DepTimeBar" .. i)
	local showTime = DEPLOYABLES.ShowTimerBar and timeRatio ~= nil
	tTrack:SetDims("left:8; width:" .. barW .. "; top:" .. (top + 34) .. "; height:4")
	tTrack:Show(showTime)
	if showTime then
		tBar:SetDims("left:8; width:" .. math.floor(barW * timeRatio + 0.5) .. "; top:" .. (top + 34) .. "; height:4")
		local timeTint, timeAlpha = DEP_TimeBarColor(timeRatio)
		tBar:SetParam("tint", timeTint)
		tBar:SetParam("alpha", timeAlpha)
	end
	tBar:Show(showTime)
end

local DEP_PREVIEW = {
	{ name = "Heavy Turret - Rank I", timer = "09:42", health = 1.0, time = 0.97 },
	{ name = "Multi Turret", timer = "02:51", health = 0.8, time = 0.95 },
	{ name = "Multi Turret", timer = "02:51", health = 0.55, time = 0.95 },
	{ name = "Multi Turret", timer = "02:52", health = 1.0, time = 0.96 },
	{ name = "Restock Station", timer = "00:36", health = 1.0, time = 0.8 },
}

function IB_Deployables_Draw()
	local frame = Component.GetFrame("DeployablesInfo")
	if frame == nil then return end
	local show = DEPLOYABLES.Enabled and DEPLOYABLES.HudShown and DEPLOYABLES.ShowList ~= false
	if UI.General ~= nil and UI.General.Enabled == false then show = false end
	if not show and not (DEPLOYABLES.Preview and DEPLOYABLES.ShowList ~= false) then
		frame:Show(false)
		return
	end
	local back = Component.GetWidget("DepBack")
	local count = 0
	if DEPLOYABLES.Preview then
		count = math.min(#DEP_PREVIEW, DEPLOYABLES.MaxRows)
		for i = 1, count do
			local p = DEP_PREVIEW[i]
			DEP_SetRow(i, DEP_RowTop(i, count), DEP_DisplayName(p.name), p.timer, p.health, p.time)
		end
	else
		local rows = {}
		for _, row in pairs(DEPLOYABLES.List) do
			table.insert(rows, row)
		end
		table.sort(rows, function(a, b) return (a.created or a.firstSeen or 0) < (b.created or b.firstSeen or 0) end)
		count = math.min(#rows, DEPLOYABLES.MaxRows)
		for i = 1, count do
			local row = rows[i]
			local timer, ratio
			if row.remaining ~= nil and row.duration ~= nil and row.duration > 0 then
				timer = DEP_FormatTime(row.remaining, false)
				ratio = math.max(0, math.min(1, row.remaining / row.duration))
			else
				timer = DEP_FormatTime(row.elapsed or 0, true)
			end
			local name = DEP_DisplayName(row.name) or "Deployable"
			if row.estimated then name = "~" .. name end
			DEP_SetRow(i, DEP_RowTop(i, count), name, timer, row.health or 1, ratio)
		end
	end
	for i = count + 1, DEP_MAX_ROWS do
		DEP_HideRow(i)
	end
	local rowsShown = math.max(count, DEPLOYABLES.Preview and 1 or 0)
	local backTop = 0
	if DEPLOYABLES.GrowUp then
		backTop = (DEP_MAX_ROWS - rowsShown) * DEP_ROW_HEIGHT
	end
	back:SetDims("left:0; width:" .. DEPLOYABLES.Width .. "; top:" .. backTop .. "; height:" .. (rowsShown * DEP_ROW_HEIGHT + 4))
	back:Show(rowsShown > 0)
	frame:Show(count > 0 or DEPLOYABLES.Preview)
end

-- ---------------------------------------------------------------- update loop

local function DEP_Tick()
	if DEPLOYABLES.Timer ~= nil then
		DEPLOYABLES.Timer:Schedule(0.25)
	end
	if not DEPLOYABLES.Ready or not DEPLOYABLES.Enabled then
		if DEP_SendPlateTimers ~= nil then
			DEP_SendPlateTimers()   -- tell the nameplates about deployables that went away
		end
		return
	end
	DEP_MatchCasts()
	for key, entry in pairs(DEPLOYABLES.Pending) do
		local info = Game.GetTargetInfo(entry.id)
		if info ~= nil and ((info.name ~= nil and info.name ~= "") or info.deployableType ~= nil) then
			DEP_AdoptStation(info, entry)
			DEPLOYABLES.List[key] = {
				key = key, id = entry.id, name = info.name or info.deployableType,
				typeName = info.deployableType, created = entry.created, firstSeen = DEP_Now(),
				ability = entry.ability, health = 1,
			}
			DEPLOYABLES.Pending[key] = nil
		elseif DEP_Now() - (entry.firstSeen or DEP_Now()) > 10000 then
			DEPLOYABLES.Pending[key] = nil
		end
		if DEPLOYABLES.Pending[key] ~= nil and entry.firstSeen == nil then
			entry.firstSeen = DEP_Now()
		end
	end
	for key, row in pairs(DEPLOYABLES.List) do
		if not DEP_UpdateRow(row) then
			DEPLOYABLES.List[key] = nil
		end
	end
	DEP_SendPlateTimers()
	IB_Deployables_Draw()
end

-- ---------------------------------------------------------------- nameplate timer circles
-- InfobucketPlates draws a small timer circle on our own deployables' nameplates.
-- We tell it once when a deployable appears or its timing changes, and once when it goes away:
--   DEP_TIMER|<entityId>|<created ms>|<duration s>   (duration 0 = unknown, counts up)
--   DEP_CLEAR|<entityId>
-- InfobucketPlates counts the seconds itself, so nothing is sent every second.

function DEP_SendPlateTimer(key, row)
	local created = row.created or row.firstSeen or 0
	local duration = row.duration or 0
	-- live timers: send the moment it ends, so the circle matches the panel even if the clock differs
	if row.liveExpiry ~= nil and row.duration ~= nil and duration > 0 then
		created = row.liveExpiry - duration * 1000
	end
	created = math.floor(created)
	duration = math.floor(duration * 10 + 0.5) / 10
	local sig = tostring(created) .. "|" .. tostring(duration)
	if DEPLOYABLES.SentTimers[key] ~= sig then
		DEPLOYABLES.SentTimers[key] = sig
		IBPlates_SetDeployableTimer(key, created, duration)
	end
end

function DEP_SendPlateTimers()
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil then
			DEP_SendPlateTimer(key, row)
		end
	end
	for key in pairs(DEPLOYABLES.SentTimers) do
		local row = DEPLOYABLES.List[key]
		if row == nil or row.id == nil then
			DEPLOYABLES.SentTimers[key] = nil
			IBPlates_ClearDeployableTimer(key)
		end
	end
end

function DEP_SendAllPlateTimers()
	DEPLOYABLES.SentTimers = {}
	DEP_SendPlateTimers()
end

local function DEP_StartTimer()
	if DEPLOYABLES.Timer == nil then
		DEPLOYABLES.Timer = Callback2.Create()
		DEPLOYABLES.Timer:Bind(DEP_Tick)
	end
	DEPLOYABLES.Timer:Cancel()
	DEPLOYABLES.Timer:Schedule(0.25)
end

local function DEP_Clear()
	DEPLOYABLES.List = {}
	DEPLOYABLES.Pending = {}
	DEPLOYABLES.Casts = {}
	DEPLOYABLES.Seen = {}
	DEPLOYABLES.SeenIds = {}
end

-- ---------------------------------------------------------------- events (called from InfoBucket handlers)

function IB_Deployables_OnLoad()
	InterfaceOptions.AddMovableFrame({ frame = Component.GetFrame("DeployablesInfo"), label = "Deployables", scalable = true })
	local f = Component.GetFrame("DeployablesInfo")
	if f ~= nil then f:Show(false) end
	DEP_StartTimer()
end

function IB_Deployables_OnPlayerReady()
	if Player.IsReady ~= nil and not Player.IsReady() then return end
	DEPLOYABLES.Ready = true
	DEPLOYABLES.PlayerId = Player.GetTargetId()
	DEP_ReadRoster()
	DEP_StartTimer()
end

function IB_Deployables_OnRoster(args)
	if args == nil or args.entityId == nil then return end
	local key = tostring(args.entityId)
	if args.tracking then
		if DEPLOYABLES.Ready then
			DEP_Queue(args.entityId, DEP_Now())
		end
	else
		DEPLOYABLES.Pending[key] = nil
		DEPLOYABLES.List[key] = nil
	end
end

function IB_Deployables_OnAvailable(args)
	if DEPLOYABLES.Ready and args ~= nil and args.entityId ~= nil
		and (args.type == "deployable" or args.type == "turret" or args.type == nil) then
		local key = tostring(args.entityId)
		DEPLOYABLES.SeenIds[key] = args.entityId
		if DEPLOYABLES.Seen[key] == nil then
			DEPLOYABLES.Seen[key] = DEP_Now()
		end
		DEP_Check(args.entityId, DEPLOYABLES.Seen[key] or nil)
	end
end

function IB_Deployables_OnLost(args)
	if args ~= nil and args.entityId ~= nil then
		local key = tostring(args.entityId)
		DEPLOYABLES.Seen[key] = nil
		DEPLOYABLES.SeenIds[key] = nil
	end
end

function IB_Deployables_OnAbilityUsed(args)
	if not DEPLOYABLES.Ready or args == nil or args.id == nil or not DEPLOYABLES.Enabled then return end
	local ability = tostring(args.id)
	local now = DEP_Now()
	if ability == "34744" then
		DEP_StartStation(now)
	end
	local expected = DEP_ABILITIES[ability]
	local name = nil
	if Player.GetAbilityInfo ~= nil then
		local info = Player.GetAbilityInfo(args.id)
		name = info ~= nil and info.name or nil
	end
	local multi = (expected ~= nil and expected.multi) or DEP_Contains(name, "multi turret") or DEP_Contains(name, "multi deploy turret")
	if expected == nil and (name == nil or name == "") then return end
	if expected == nil and not (DEP_Contains(name, "turret") or DEP_Contains(name, "station") or DEP_Contains(name, "deploy") or DEP_Contains(name, "shield") or DEP_Contains(name, "wall")) then
		return
	end
	table.insert(DEPLOYABLES.Casts, {
		time = now, ability = ability, typeId = expected ~= nil and expected.typeId or nil,
		name = (expected ~= nil and expected.name) or name, multi = multi,
	})
end

function IB_Deployables_OnZoneChange()
	DEP_Clear()
	if Player.IsReady ~= nil and Player.IsReady() then
		DEPLOYABLES.PlayerId = Player.GetTargetId()
		DEPLOYABLES.Ready = true
		DEP_ReadRoster()
	end
end

function IB_Deployables_OnHudShow(args)
	if type(args) == "table" and args.show ~= nil then
		DEPLOYABLES.HudShown = args.show ~= false
		IB_Deployables_Draw()
	end
end

function IB_Deployables_SetPreview(on)
	DEPLOYABLES.Preview = on and true or false
	IB_Deployables_Draw()
end

-- ---------------------------------------------------------------- options

InterfaceOptions.StartGroup({id = "DEP_Enabled", label = "Enable Deployables", checkbox = true, default = true, subtab = {"Deployables"}})
InterfaceOptions.AddCheckBox({id = "DEP_ShowList", label = "Show Deployables List", default = true, subtab = {"Deployables"}, tooltip = "Shows the Deployables list on the HUD. When off, the list is hidden, but the timer and health circles above your deployables keep working."})
InterfaceOptions.AddCheckBox({id = "DEP_ShowHealth", label = "Show Health Bar", default = true, subtab = {"Deployables"}})
InterfaceOptions.AddCheckBox({id = "DEP_ShowTimer", label = "Show Timer", default = true, subtab = {"Deployables"}})
InterfaceOptions.AddCheckBox({id = "DEP_ShowTimerBar", label = "Show Timer Bar", default = true, subtab = {"Deployables"}})
if InterfaceOptions.AddColorPicker then
	InterfaceOptions.AddColorPicker({id = "DEP_TimeBarColor", label = "Time Bar Color", default = {tint = "B8B8B8", alpha = 1}, subtab = {"Deployables"},
		tooltip = "Colour of the time bar under the health bar while more than 50% of the deployable's time is left. The Alpha slider makes it see-through."})
	InterfaceOptions.AddColorPicker({id = "DEP_TimeBarWarnColor", label = "Time Bar Warning Color", default = {tint = "FFDD00", alpha = 1}, subtab = {"Deployables"},
		tooltip = "Colour of the time bar when 20% to 50% of the deployable's time is left."})
	InterfaceOptions.AddColorPicker({id = "DEP_TimeBarLowColor", label = "Time Bar Low Color", default = {tint = "FF3333", alpha = 1}, subtab = {"Deployables"},
		tooltip = "Colour of the time bar when less than 20% of the deployable's time is left."})
end
InterfaceOptions.AddCheckBox({id = "DEP_Circles", label = "Show Nameplate Timer Circles", default = true, subtab = {"Deployables"}, tooltip = "Show a small circle with the time left above your deployables' nameplates in the world."})
InterfaceOptions.AddChoiceMenu({id = "DEP_CircleStyle", label = "Timer Circle Style", default = "both", subtab = {"Deployables"}, tooltip = "Both: the outer ring drains during the first half of the time, then the inner ring drains during the second half. Draining Ring: only the ring that empties as time runs out. Solid Ring: only the full ring, which changes colour."})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "both", label = "Both", subtab = {"Deployables"}})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "drain", label = "Draining Ring", subtab = {"Deployables"}})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "solid", label = "Solid Ring", subtab = {"Deployables"}})
InterfaceOptions.AddCheckBox({id = "DEP_HideNames", label = "Hide Deployable Names", default = true, subtab = {"Deployables"}, tooltip = "Hide the normal nameplate (name and health bar) of deployables that show a 3D timer circle or Restock + in the world, so the name does not overlap it."})
InterfaceOptions.AddChoiceMenu({id = "DEP_GrowDirection", label = "Grow Direction", default = "down", subtab = {"Deployables"}})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GrowDirection", val = "down", label = "Down", subtab = {"Deployables"}})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GrowDirection", val = "up", label = "Up", subtab = {"Deployables"}})
InterfaceOptions.AddSlider({id = "DEP_Width", label = "Width", default = 260, min = 180, max = 360, inc = 10, subtab = {"Deployables"}})
InterfaceOptions.AddSlider({id = "DEP_MaxRows", label = "Max Rows", default = 8, min = 3, max = 12, inc = 1, subtab = {"Deployables"}})
InterfaceOptions.AddCheckBox({id = "DEP_ResetPos", label = "Reset position and scale", default = false, subtab = {"Deployables"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Deployables"}})

local function DEP_Bool(v, default)
	if v == true or v == "true" then return true end
	if v == false or v == "false" then return false end
	return default
end

-- Hide the Deployables box in the HUD Editor while the list is hidden.
function DEP_UpdateListEditorBox()
	if InterfaceOptions.DisableFrameMobility == nil then return end
	local frame = Component.GetFrame("DeployablesInfo")
	if frame == nil then return end
	InterfaceOptions.DisableFrameMobility(frame, DEPLOYABLES.Enabled == false or DEPLOYABLES.ShowList == false)
end

function IB_Deployables_HandleOption(id, val)
	if id == "DEP_Enabled" then
		DEPLOYABLES.Enabled = DEP_Bool(val, true)
		DEP_UpdateListEditorBox()
	elseif id == "DEP_ShowList" then
		DEPLOYABLES.ShowList = DEP_Bool(val, true)
		DEP_UpdateListEditorBox()
	elseif id == "DEP_ShowHealth" then
		DEPLOYABLES.ShowHealth = DEP_Bool(val, true)
	elseif id == "DEP_ShowTimer" then
		DEPLOYABLES.ShowTimer = DEP_Bool(val, true)
	elseif id == "DEP_ShowTimerBar" then
		DEPLOYABLES.ShowTimerBar = DEP_Bool(val, true)
	elseif id == "DEP_TimeBarColor" then
		DEPLOYABLES.TimeBarColor = val
	elseif id == "DEP_TimeBarWarnColor" then
		DEPLOYABLES.TimeBarWarnColor = val
	elseif id == "DEP_TimeBarLowColor" then
		DEPLOYABLES.TimeBarLowColor = val
	elseif id == "DEP_Circles" then
		DEPLOYABLES.Circles = DEP_Bool(val, true)
		IB_OnNameplateOption("DEP_CIRCLES|b|" .. tostring(DEPLOYABLES.Circles))
	elseif id == "DEP_CircleStyle" then
		if val ~= "drain" and val ~= "solid" then val = "both" end
		DEPLOYABLES.CircleStyle = val
		IB_OnNameplateOption("DEP_CIRCLE_STYLE|s|" .. val)
	elseif id == "DEP_HideNames" then
		DEPLOYABLES.HideNames = DEP_Bool(val, true)
		IB_OnNameplateOption("DEP_HIDE_NAMES|b|" .. tostring(DEPLOYABLES.HideNames))
	elseif id == "DEP_GrowDirection" then
		DEPLOYABLES.GrowUp = (val == "up")
	elseif id == "DEP_Width" then
		DEPLOYABLES.Width = math.max(180, math.min(360, tonumber(val) or 260))
	elseif id == "DEP_MaxRows" then
		DEPLOYABLES.MaxRows = math.max(3, math.min(12, math.floor(tonumber(val) or 8)))
	elseif id == "DEP_ResetPos" then
		-- ignore the saved value the options send when they load
		if IB_OptionsLoaded ~= nil and IB_OptionsLoaded() and IB_ResetOneFrame ~= nil then
			IB_ResetOneFrame("DeployablesInfo")
		end
	else
		return false
	end
	IB_Deployables_Draw()
	return true
end

-- ---------------------------------------------------------------- hook into InfoBucket's existing handlers

local DEP_OldLoad = OnComponentLoad
OnComponentLoad = function(...)
	DEP_OldLoad(...)
	IB_Deployables_OnLoad()
end

local DEP_OldReady = OnPlayerReady
OnPlayerReady = function(args)
	DEP_OldReady(args)
	IB_Deployables_OnPlayerReady()
end

local DEP_OldAvailable = OnThumperAvailable
OnThumperAvailable = function(args)
	DEP_OldAvailable(args)
	IB_Deployables_OnAvailable(args)
end

local DEP_OldLost = OnThumperLost
OnThumperLost = function(args)
	DEP_OldLost(args)
	IB_Deployables_OnLost(args)
end

local DEP_OldAbility = ActionBarOnAbilityUsed
ActionBarOnAbilityUsed = function(args)
	DEP_OldAbility(args)
	IB_Deployables_OnAbilityUsed(args)
end

local DEP_OldEnterZone = OnSquadsEnterZone
OnSquadsEnterZone = function(args)
	DEP_OldEnterZone(args)
	IB_Deployables_OnZoneChange()
end

local DEP_OldExitZone = ActionBarOnExitZone
ActionBarOnExitZone = function(...)
	DEP_OldExitZone(...)
	DEP_Clear()
end

local DEP_OldHud = MyHudShow
MyHudShow = function(args)
	DEP_OldHud(args)
	IB_Deployables_OnHudShow(args)
end

local DEP_OldDisplay = OnMessageOption.__DISPLAY
OnMessageOption.__DISPLAY = function(message)
	if DEP_OldDisplay ~= nil then
		DEP_OldDisplay(message)
	end
	IB_Deployables_SetPreview(message == true)
end


-- ##########################################################################
-- Nameplates events (nameplates code is in InfoBucketPlates.lua, same component)
-- Events that both InfoBucket and the nameplates listen to are bound once in
-- InfoBucket.xml to one of these dispatchers, which calls both handlers.
-- Handlers are looked up by name when the event happens, so later wrappers
-- (Thumper, Squads, Skill Slots, Deployables) are still used.
-- ##########################################################################
local function IBPlates_Call(fn, ...)
	if fn ~= nil then
		return fn(...)
	end
end

function IBPlates_OnComponentLoad(...)
	OnComponentLoad(...)
	IBPlates_Call(PP_OnComponentLoad, ...)
end

function IBPlates_OnPlayerReady(...)
	OnPlayerReady(...)
	IBPlates_Call(PP_OnPlayerReady, ...)
end

function IBPlates_OnSpectatorMode(...)
	ActionBarOnSpectatorMode(...)
	IBPlates_Call(OnSpectatorMode, ...)
end

function IBPlates_OnSpectatePlayer(...)
	ActionBarOnSpectatorMode(...)
	IBPlates_Call(OnSpectatePlayer, ...)
end

function IBPlates_OnHudShow(...)
	MyHudShow(...)
	IBPlates_Call(OnHudShowEvent, ...)
end

function IBPlates_OnEnterZone(...)
	OnSquadsEnterZone(...)
	IBPlates_Call(OnEnterZone, ...)
end

function IBPlates_OnEntityAvailable(...)
	OnThumperAvailable(...)
	IBPlates_Call(OnEntityAvailable, ...)
end

function IBPlates_OnEntityLost(...)
	OnThumperLost(...)
	IBPlates_Call(OnEntityLost, ...)
end

function IBPlates_OnEntityFocus(...)
	OnUIEntityFocus(...)
	IBPlates_Call(OnEntityFocus, ...)
end

function IBPlates_OnEntityVitalsChanged(...)
	OnEntityVitalsChanged(...)
	IBPlates_Call(PP_OnEntityVitalsChanged, ...)
end

function IBPlates_OnCharacterInfoChanged(...)
	SquadsOnEntityInfoChanged(...)
	IBPlates_Call(OnEntityInfoChanged, ...)
end


-- ##########################################################################
-- Chat settings: shown in the Chat tab of this InfoBucket options entry.
-- The Chat addon (InfobucketChat) is its own component, so every change is
-- sent to it with the IBCHAT_OPTION_CHANGED event. When the Chat addon asks
-- (IBCHAT_REQUEST_OPTIONS), all current Chat values are sent again.
-- ##########################################################################
IB_ChatOptValues = {}
IB_ChatOptIds = {
	GeneralToggleChat = true,
	IBChatOptEnabled = true, IBChatOptStock = true, IBChatOptUnread = true, IBChatOptTime = true,
	IBChatOptFont = true, IBChatOptOpacity = true, IBChatOptFadeDelay = true, IBChatOptFadeTo = true,
	IBChatOptLocSlash = true, IBChatOptLocTag = true, IBChatOptHistory = true,
}

IB_ChatTabOptions = function()
	InterfaceOptions.StartGroup({ id = "IBChatOptHeader", label = "Chat", checkbox = false, default = true, subtab = { "Chat" } })
	InterfaceOptions.AddCheckBox({ id = "IBChatOptEnabled", label = "Show InfoBucket Chat", default = true, subtab = { "Chat" },
		tooltip = "Turns the InfoBucket Chat window on or off. When it is off, the stock chat works as usual." })
	InterfaceOptions.AddCheckBox({ id = "IBChatOptStock", label = "Show Base Game Chat (Compare Mode)", default = false, subtab = { "Chat" },
		tooltip = "Shows the base game chat window next to InfoBucket Chat. Same as /ibchat stock." })
	InterfaceOptions.AddCheckBox({ id = "IBChatOptUnread", label = "Tab Unread Highlights", default = true, subtab = { "Chat" },
		tooltip = "Turns tabs gold when new messages arrive on them." })
	InterfaceOptions.AddCheckBox({ id = "IBChatOptTime", label = "Show Timestamps", default = true, subtab = { "Chat" } })
	InterfaceOptions.AddSlider({ id = "IBChatOptFont", label = "Font Size", default = 11, min = 10, max = 18, inc = 1, subtab = { "Chat" } })
	InterfaceOptions.AddSlider({ id = "IBChatOptOpacity", label = "Background Opacity", default = 70, min = 0, max = 100, inc = 1, suffix = "%", subtab = { "Chat" } })
	InterfaceOptions.AddSlider({ id = "IBChatOptFadeDelay", label = "Fade Delay", default = 10, min = 0, max = 60, inc = 1, suffix = " sec", subtab = { "Chat" },
		tooltip = "Seconds without activity before the whole chat window fades. 0 = never fade." })
	InterfaceOptions.AddSlider({ id = "IBChatOptFadeTo", label = "Fade To Opacity", default = 50, min = 0, max = 100, inc = 5, suffix = "%", subtab = { "Chat" },
		tooltip = "How visible the whole chat window is after it fades. 100 = no fade." })
	InterfaceOptions.AddTextInput({ id = "IBChatOptLocSlash", label = "Location Slash Command (blank = off)", default = "/loc", maxlen = 24, subtab = { "Chat" } })
	InterfaceOptions.AddTextInput({ id = "IBChatOptLocTag", label = "Inline Location Tag (blank = off)", default = ";loc", maxlen = 24, subtab = { "Chat" } })
	InterfaceOptions.AddCheckBox({ id = "IBChatOptHistory", label = "Save Chat History Across /reloadui", default = true, subtab = { "Chat" },
		tooltip = "Keeps the last 60 messages after /reloadui." })
	InterfaceOptions.StopGroup({ subtab = { "Chat" } })
end

function IB_ChatOptChanged(id, val)
	if not IB_ChatOptIds[id] then return end
	if id == "GeneralToggleChat" then id = "IBChatOptEnabled" end
	if id == "IBChatOptEnabled" then IB_ChatOptValues.GeneralToggleChat = val end
	IB_ChatOptValues[id] = val
	Component.GenerateEvent("IBCHAT_OPTION_CHANGED", { id = id, val = val })
end

function IB_ChatOptRequest(args)
	for id, _ in pairs(IB_ChatOptIds) do
		if IB_ChatOptValues[id] ~= nil then
			Component.GenerateEvent("IBCHAT_OPTION_CHANGED", { id = id, val = IB_ChatOptValues[id] })
		end
	end
end

-- ##########################################################################
-- Addon registration (plugin style).
-- An addon that wants settings inside InfoBucket announces itself with
-- IB_REGISTER_COMPONENT { id = "chat" }, on its own load and whenever
-- InfoBucket asks with IB_DISCOVER_COMPONENTS.
-- The options list is sent to the options screen once, 0.05 s after
-- SetCallbackFunc, and anything that arrives later is refused by the game
-- ("Data came in to late"). Timers are not safe here: on /reloadui a timer can
-- run before the other addons have loaded. So the addon tick boxes and tabs
-- are added during ON_COMPONENT_LOAD, with no timer.
-- ##########################################################################
IB_RegisteredComponents = {}
IB_OptionsBuilt = false
IB_ChatSeenLastTime = false

function IB_OnRegisterComponent(args)
	if type(args) ~= "table" or type(args.id) ~= "string" then return end
	IB_RegisteredComponents[args.id] = true
	if args.id == "chat" and Component.SaveSetting ~= nil then
		-- remember for the next load / reloadui (see IB_ChatSeenLastTime)
		Component.SaveSetting("IBChatInstalled", "1")
	end
	log("[IBOptionsDBG] InfoBucket got IB_REGISTER_COMPONENT id=" .. args.id .. " t=" .. tostring(System ~= nil and System.GetClientTime ~= nil and System.GetClientTime() or "?") .. " optionsBuilt=" .. tostring(IB_OptionsBuilt) .. " late=" .. tostring(IB_OptionsBuilt == true))
end

-- Called once, 0.03 s after ON_COMPONENT_LOAD (before the options are sent at
-- 0.05 s). Addons that loaded before InfoBucket answer
-- IB_DISCOVER_COMPONENTS; addons that load after InfoBucket announce themselves
-- while their own file loads (see InfobucketChat).
function IB_FinishAddonOptions()
	if IB_OptionsBuilt then return end
	IB_OptionsBuilt = true
	local chatNow = IB_RegisteredComponents.chat == true
	-- Do NOT clear the remembered flag here: a late announcement is not the same as
	-- an uninstall, and clearing it made "Show chat" and the Chat tab disappear again.
	local chatHere = chatNow or IB_ChatSeenLastTime == true or IB_ChatSettingsFound == true
	log("[IBOptionsDBG] InfoBucket IB_FinishAddonOptions t=" .. tostring(System ~= nil and System.GetClientTime ~= nil and System.GetClientTime() or "?") .. " chat=" .. tostring(IB_RegisteredComponents.chat == true) .. " seenLastTime=" .. tostring(IB_ChatSeenLastTime == true) .. " chatSettings=" .. tostring(IB_ChatSettingsFound == true) .. " chatHere=" .. tostring(chatHere))
	if chatHere then
		InterfaceOptions.AddCheckBox({id="GeneralToggleChat", label="Show chat", default=true, subtab = {"General"},
			tooltip = "Turns the InfoBucket Chat window on or off. Same as Show InfoBucket Chat in the Chat tab."})
	end
	InterfaceOptions.StopGroup({subtab = {"General"}})	-- closes Show / Hide Sections
	if chatHere then
		IB_ChatTabOptions()
	end
end
