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
require "lib/lib_WebCache";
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


-- Cyrillic / unsupported-character font fallback for the target name (from Core Action Bar)
-- TargetName uses Eurostile Bold (Bold_19), which has no Cyrillic (same glyph
-- coverage as Eurostile Demi). When the target name has a character Bold cannot
-- draw, the whole TargetName widget switches to Ubuntu Medium 18 (there is no
-- Ubuntu Bold 19), and switches back to Bold_19 for a supported name.
-- Firefall sets the font per widget, not per letter. Self-contained: does not
-- depend on Core Chat. One table, so no extra top-level locals are used.
IB_FONTFB = {
	bold = "Bold_19",
	ubuntu = "UbuntuMedium_18",
	current = "Bold_19",
}
-- Extra characters Bold can draw, besides ASCII 0x20-0x7E and Latin-1 0xA0-0xFF.
IB_FONTFB.extra = {
	[0x131] = true, [0x141] = true, [0x142] = true, [0x152] = true, [0x153] = true,
	[0x160] = true, [0x161] = true, [0x178] = true, [0x17D] = true, [0x17E] = true,
	[0x192] = true, [0x2C6] = true, [0x2C7] = true, [0x2C9] = true,
	[0x2D8] = true, [0x2D9] = true, [0x2DA] = true, [0x2DB] = true, [0x2DC] = true, [0x2DD] = true,
	[0x3A9] = true, [0x3BC] = true, [0x3C0] = true,
	[0x2010] = true, [0x2013] = true, [0x2014] = true,
	[0x2018] = true, [0x2019] = true, [0x201A] = true,
	[0x201C] = true, [0x201D] = true, [0x201E] = true,
	[0x2020] = true, [0x2021] = true, [0x2022] = true, [0x2026] = true,
	[0x2030] = true, [0x2039] = true, [0x203A] = true, [0x2044] = true,
	[0x20AC] = true, [0x2113] = true, [0x2122] = true, [0x2126] = true, [0x212E] = true,
	[0x2202] = true, [0x2206] = true, [0x220F] = true, [0x2211] = true, [0x2212] = true,
	[0x2215] = true, [0x2219] = true, [0x221A] = true, [0x221E] = true, [0x222B] = true,
	[0x2248] = true, [0x2260] = true, [0x2264] = true, [0x2265] = true,
	[0x2460] = true, [0x25CA] = true, [0xFB01] = true, [0xFB02] = true,
}

function IB_FONTFB.Supported(cp)
	if cp == nil then return false; end
	if cp < 0x20 then return true; end
	if cp >= 0x20 and cp <= 0x7E then return true; end
	if cp >= 0xA0 and cp <= 0xFF then return true; end
	return IB_FONTFB.extra[cp] == true;
end

-- True when text has a character Eurostile Bold cannot draw.
function IB_FONTFB.Needs(text)
	if type(text) ~= "string" or text == "" then return false; end
	local i = 1;
	local n = string.len(text);
	while i <= n do
		local b1 = string.byte(text, i);
		if b1 < 0x80 then
			if b1 == 0x7F then return true; end
			i = i + 1;
		else
			local cp, len = nil, 1;
			local b2 = string.byte(text, i + 1);
			local b3 = string.byte(text, i + 2);
			local b4 = string.byte(text, i + 3);
			if b1 >= 0xC2 and b1 <= 0xDF and b2 ~= nil and b2 >= 0x80 and b2 <= 0xBF then
				cp = (b1 - 0xC0) * 64 + (b2 - 0x80);
				len = 2;
			elseif b1 >= 0xE0 and b1 <= 0xEF and b2 ~= nil and b3 ~= nil
				and b2 >= 0x80 and b2 <= 0xBF and b3 >= 0x80 and b3 <= 0xBF then
				cp = (b1 - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80);
				len = 3;
			elseif b1 >= 0xF0 and b1 <= 0xF4 and b2 ~= nil and b3 ~= nil and b4 ~= nil
				and b2 >= 0x80 and b2 <= 0xBF and b3 >= 0x80 and b3 <= 0xBF and b4 >= 0x80 and b4 <= 0xBF then
				cp = (b1 - 0xF0) * 262144 + (b2 - 0x80) * 4096 + (b3 - 0x80) * 64 + (b4 - 0x80);
				len = 4;
			end
			if cp == nil or not IB_FONTFB.Supported(cp) then return true; end
			i = i + len;
		end
	end
	return false;
end

-- Font TargetName should use for this name.
function IB_FONTFB.Pick(text)
	if IB_FONTFB.Needs(text) then return IB_FONTFB.ubuntu; end
	return IB_FONTFB.bold;
end

-- Switch TargetName's font only when it changes. SetFont can clear a widget's
-- text, so call this BEFORE setting the text. Returns the font now in use.
function IB_FONTFB.Apply(widget, text)
	local font = IB_FONTFB.Pick(text);
	if widget == nil or widget.SetFont == nil then return IB_FONTFB.current; end
	if IB_FONTFB.current ~= font then
		widget:SetFont(font);
		IB_FONTFB.current = font;
	end
	return font;
end

function RefreshTargetText()
	-- Dynamic fallback: Cyrillic/unsupported name -> UbuntuMedium_18, else Bold_19.
	-- Font is set before the text, and the width fit measures with that same font.
	local nameFont = IB_FONTFB.Apply(UI.Target.Name, LastTargetName)
	UI.Target.Name:SetText(FitText(LastTargetName, nameFont, TARGET_NAME_WIDTH))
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
-- "Enable Infobucket" master switch (Dec 25, 2026): off hides all 5 hub sections
-- (Health, Ammo, Energy, Target, Skill Slots) and pauses their updates. The old
-- "ENABLED" saved value is still ignored (see OnMessageOption.ENABLED).
-- Subsections follow the Core Action Bar settings layout (Dec 25, 2026).
InterfaceOptions.StartGroup({label = "Display", subtab = {"General"}})
InterfaceOptions.AddCheckBox({id="InfobucketEnabled", label="Enable Infobucket", default=true, subtab = {"General"},
	tooltip = "Turns all of Infobucket on or off: health, ammo, energy, target info and skill slots. Your other settings are kept while it is off."})
InterfaceOptions.AddCheckBox({id="ShortNumbers", label="Shorten big numbers (12.3K, 1.2M)", default=true, subtab = {"General"}})
InterfaceOptions.AddSlider({id="BackGroundOpacity", label="Background darkness", default=100, min = 10, max = 100, inc = 5, suffix = "%", subtab = {"General"}})
	InterfaceOptions.AddCheckBox({id="GeneralReloadUiButton", label="Show Reload UI button on ESC menu", default=true, subtab = {"General"},
		tooltip = "Shows a Reload UI button near the bottom center of the screen while the ESC / Dashboard menu is open. Clicking it reloads the UI, same as /reloadui."})
InterfaceOptions.StopGroup({subtab = {"General"}})
InterfaceOptions.StartGroup({label = "Stock HUD Bars", subtab = {"General"}})
	InterfaceOptions.AddCheckBox({id="HideStockHealth", label="Hide the stock health bar", default=false, subtab = {"General"},
		tooltip = "Hides the base game's health number on the bottom bar (and the stock Health Bar, if you turned that on). The bottom bar also holds the abilities, so they hide with it."})
	InterfaceOptions.AddCheckBox({id="HideStockEnergy", label="Hide the stock energy bar", default=false, subtab = {"General"},
		tooltip = "Hides the base game's energy bar (the arc beside your crosshair)."})
InterfaceOptions.StopGroup({subtab = {"General"}})
InterfaceOptions.StartGroup({label = "Reset", subtab = {"General"}})
	InterfaceOptions.AddCheckBox({id="ResetAllPos", label="Reset all positions and scales", default=false, subtab = {"General"},
		tooltip = "Tick this box to put every InfoBucket frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"General"}})
-- Chat settings are not added here: InfoBucket Chat has its own options entry.
-- The "Show / Hide Sections" group was removed (Dec 25, 2026): each section's own
-- subtab already has its "Show ..." tick box.

--## Health
InterfaceOptions.StartGroup({id="HealthEnabled", label="Show health", checkbox = true, default=true, subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthBackGround", label="Show background", default=true, subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthVehicle", label="Show while in a vehicle", default=true, subtab = {"Health"}})
	InterfaceOptions.AddCheckBox({id="ResetHealthPos", label="Reset position and scale", default=false, subtab = {"Health"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Health"}})
InterfaceOptions.StartGroup({label="Fade", subtab = {"Health"}})
InterfaceOptions.AddCheckBox({id="HealthHided", label="Fade out when health is full", default=false, subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Health"}})
InterfaceOptions.StopGroup({subtab = {"Health"}})
InterfaceOptions.StartGroup({label="Low Health Colors", subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnYellow", label="Turn yellow below", default=60, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnOrange", label="Turn orange below", default=30, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
InterfaceOptions.AddSlider({id="HealthWarnRed", label="Turn red below", default=15, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Health"}})
InterfaceOptions.StopGroup({subtab = {"Health"}})
--## Ammo
InterfaceOptions.StartGroup({id="AmmoEnabled", label="Show ammo", checkbox = true, default=true, subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoBackGround", label="Show background", default=true, subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoVehicle", label="Show while in a vehicle", default=true, subtab = {"Ammo"}})
	InterfaceOptions.AddCheckBox({id="ResetAmmoPos", label="Reset position and scale", default=false, subtab = {"Ammo"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Ammo"}})
InterfaceOptions.StartGroup({label="Fade", subtab = {"Ammo"}})
InterfaceOptions.AddCheckBox({id="AmmoHide", label="Fade out when ammo is full", default=false, subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="DelayTimeAmmo", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Ammo"}})
InterfaceOptions.StopGroup({subtab = {"Ammo"}})
InterfaceOptions.StartGroup({label="Low Ammo Colors", subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="AmmoWarnOrange", label="Turn orange below", default=30, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Ammo"}})
InterfaceOptions.AddSlider({id="AmmoWarnRed", label="Turn red below", default=15, min = 0, max = 100, inc = 5, suffix = "%", subtab = {"Ammo"}})
InterfaceOptions.StopGroup({subtab = {"Ammo"}})
--## Energy
InterfaceOptions.StartGroup({id="EnergyEnabled", label="Show energy", checkbox = true, default=true, subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyBackGround", label="Show background", default=true, subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyVehicle", label="Show while in a vehicle", default=true, subtab = {"Energy"}})
	InterfaceOptions.AddCheckBox({id="ResetEnergyPos", label="Reset position and scale", default=false, subtab = {"Energy"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Energy"}})
InterfaceOptions.StartGroup({label="Fade", subtab = {"Energy"}})
InterfaceOptions.AddCheckBox({id="EnergyHide", label="Fade out when energy is full", default=true, subtab = {"Energy"}})
InterfaceOptions.AddSlider({id="EnergyDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Energy"}})
InterfaceOptions.StopGroup({subtab = {"Energy"}})
--## Target
InterfaceOptions.StartGroup({id="TargetEnabled", label="Show target info", checkbox = true, default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetBackGround", label="Show background", default=true, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetVehicle", label="Show while in a vehicle", default=false, subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="ResetTargetPos", label="Reset position and scale", default=false, subtab = {"Target"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Target"}})
InterfaceOptions.StartGroup({label="Fade", subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetHide", label="Fade out when there is no target", default=true, subtab = {"Target"}})
InterfaceOptions.AddSlider({id="TargetDelay", label="Wait before fading", default=1, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Target"}})
InterfaceOptions.AddSlider({id="TargetHold", label="Keep last target", default=3, min = 0, max = 10, inc = 0.5, suffix = "s", subtab = {"Target"}})
InterfaceOptions.StopGroup({subtab = {"Target"}})
InterfaceOptions.StartGroup({label="Which Targets", subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetHostile", label="Show hostile targets", default=true, subtab = {"Target"}, tooltip = "Enemies: hostile creatures, hostile NPCs and hostile deployables."})
InterfaceOptions.AddCheckBox({id="TargetSquad", label="Show squad members", default=true, subtab = {"Target"}, tooltip = "Players in your squad."})
InterfaceOptions.AddCheckBox({id="TargetPLAYER", label="Show other players", default=true, subtab = {"Target"}, tooltip = "Friendly players who are not in your squad."})
InterfaceOptions.AddCheckBox({id="TargetFriendlyNPC", label="Show friendly NPCs", default=true, subtab = {"Target"}, tooltip = "Town NPCs, vendors and mission givers."})
InterfaceOptions.AddCheckBox({id="TargetOther", label="Show deployables and other targets", default=true, subtab = {"Target"}, tooltip = "Everything else: friendly deployables, thumpers, vehicles, turrets and neutral wildlife."})
InterfaceOptions.StopGroup({subtab = {"Target"}})
InterfaceOptions.StartGroup({label="Extra Info", subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetShowBattleframe", label="Show target battleframe", default=false, subtab = {"Target"}, tooltip = "Shows a player's battleframe type, for example Engineer or Biotech."})
InterfaceOptions.AddCheckBox({id="TargetShowTitle", label="Show target title", default=true, subtab = {"Target"}, tooltip = "Shows the target's title, for example Master Chef or Classified Tech Vendor."})
InterfaceOptions.AddCheckBox({id="TargetShowDistance", label="Show target distance", default=false, subtab = {"Target"}, tooltip = "Shows how far away the target is, for example 33m."})
InterfaceOptions.AddSlider({id="TargetMaxDistance", label="Max target distance", default=100, min = 0, max = 300, inc = 5, suffix = "m", subtab = {"Target"}, tooltip = "Hides targets farther away than this distance. Set it to 0 for no limit."})
InterfaceOptions.StopGroup({subtab = {"Target"}})

InterfaceOptions.StartGroup({label="Debug", subtab = {"Target"}})
InterfaceOptions.AddCheckBox({id="TargetDebug", label="Debug log", default=false, subtab = {"Target"}, tooltip = "When on, every new target writes all the info the game gives about it to console.log, marked [IB-TARGET-DEBUG]."})
InterfaceOptions.StopGroup({subtab = {"Target"}})

end
--#######################################
do
function OnComponentLoad() --Starter
	-- Start with target window hidden (no target yet)
	-- Thumper Monitor starts hidden until a thumper is nearby
	if UI.Target and UI.Target.Frame then
		UI.Target.Frame:SetParam("alpha", 0)
	end
InterfaceOptions.SetCallbackFunc(function(id, val)--These three lines are part of the in-game options. Basically any time a setting is changed it will pass those changes to the lua file, rather than make the changes itself (cause it wouldn't know wnat to do with them). So we tell it to run "OnMessage" whenever it tries to message the lua, which lets us see the args and react to them.
		OnMessage({type=id, data=val})
		end)
	ActionBarOnComponentLoad()   -- Skill slots
	ReloadUiInit()
	Component.GenerateEvent("IB_MIGRATE_READY", {})
end
function OnMessage(args)
	local option, message = args.type, args.data
	if not ( OnMessageOption[option] ) then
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
	end

--############ Inputs ####################################################


--## Enabled
OnMessageOption.ENABLED =
	function (message)
		-- The old "ENABLED" saved value is ignored: the master switch is "InfobucketEnabled"
		-- (a new id, so an old saved "off" can never turn Infobucket off by surprise).
	end	

--## Enable Infobucket (master switch, General tab, Dec 25, 2026)
local function IBHubToBool(v)
	return not (v == false or v == "false" or v == 0 or v == "0")
end
OnMessageOption.InfobucketEnabled =
	function (message)
		UI.General.Enabled = IBHubToBool(message)
		-- Health, Ammo, Energy and Target: each section still follows its own "Show ..." tick box
		UI.General.UpdateVisibility()
		-- Skill Slots
		if IBHubUpdateSkillSlots ~= nil then IBHubUpdateSkillSlots() end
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
	ActionBarOnPlayerReady()   -- Skill slots
end

function MyHudShow(args)
	if(args.reticle_scope == nil) then
		UI.General.HudShow = args.show
	end
	UI.General.UpdateVisibility()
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
end

-- Looking at / aiming at a player: refresh their Nearby entry (timer back to 0, live, top of the list)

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
	IB_FONTFB.Apply(UI.Target.Name, "")   -- back to Bold_19 for the next target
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
	if Squad == nil or Squad.GetRoster == nil then return nil end
	local roster = Squad.GetRoster()
	if type(roster) ~= "table" or type(roster.members) ~= "table" then return nil end
	local myId = Player ~= nil and Player.GetTargetId ~= nil and Player.GetTargetId() or nil
	local cleanName = name and string.lower(string.gsub(tostring(name), "^%[.-%]%s*", "")) or nil
	for _, mem in ipairs(roster.members) do
		local mid = mem.entityId or mem.id
		local isMe = (myId ~= nil and mid ~= nil and tostring(mid) == tostring(myId))
		if not isMe then
			local sameId = (id ~= nil and mid ~= nil and tostring(mid) == tostring(id))
			local mname = mem.name and string.lower(string.gsub(tostring(mem.name), "^%[.-%]%s*", "")) or nil
			if sameId or (cleanName ~= nil and mname ~= nil and cleanName == mname) then
				if (roster.leader ~= nil and tostring(roster.leader) == tostring(mid)) or mem.is_leader then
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
	{name = "ActionBarSlot1", frame = Component.GetFrame("ActionBarSlot1")},
	{name = "ActionBarSlot2", frame = Component.GetFrame("ActionBarSlot2")},
	{name = "ActionBarSlot3", frame = Component.GetFrame("ActionBarSlot3")},
	{name = "ActionBarSlot4", frame = Component.GetFrame("ActionBarSlot4")},
	{name = "ActionBarSlot5", frame = Component.GetFrame("ActionBarSlot5")},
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
	ChargeReadySound = "none",   -- sound when the slot 4 H.K.M. becomes fully charged ("none" = off)
	ChargeReadyRepeatInCombat = false,  -- repeat the charge ready sound while in combat and slot 4 is full
	ChargeReadyRepeatDelay = 10,        -- seconds between repeats, 5..60
	ChargesMultiDeployTurret = 0,   -- Skill Charges: 0 = Auto, 1 = Off, 2-6 = custom max charges
	HkmReadyRed = true,             -- slot 4 H.K.M. ring + percent turn red at 100% ready
	BuffTimerFortify = true,        -- Fortify countdown in the Fortify slot
	BuffTimerColor = {tint = "00C9FF", alpha = 1},          -- Fortify countdown color
	BuffTimerNecrosis = true,       -- Necrosis countdown in the Necrosis slot
	NecrosisTimerColor = {tint = "CAFF00", alpha = 1},      -- Necrosis countdown color
	BuffTimerPoisonTrail = true,    -- Poison Trail countdown in the Poison Trail slot
	PoisonTrailTimerColor = {tint = "CAFF00", alpha = 1},   -- Poison Trail countdown color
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
-- Labels the game returns for a key that is not bound (compared trimmed + uppercase)
local UNBOUND_KEY_LABELS = {
	["NONE"] = true, ["UNBOUND"] = true, ["UNASSIGNED"] = true, ["UNKNOWN"] = true, ["N/A"] = true,
}

local function bindLabel(code)
	code = tonumber(code)
	if not code or code <= 0 then return nil end
	if System and System.GetKeycodeString and not KEY_LABELS[code] then
		local name = System.GetKeycodeString(code)
		if type(name) == "string" then
			local trimmed = string.upper((string.gsub(name, "^%s*(.-)%s*$", "%1")))
			-- Unbound keys come back as "None"; treat them as unbound so the slot number shows
			if trimmed ~= "" and not UNBOUND_KEY_LABELS[trimmed] then return name end
			return nil
		end
	end
	return keyLabel(code)
end

local function spectatingNow()
	if spectating then return true end
	return Player.IsSpectating ~= nil and Player.IsSpectating() == true
end

local function playable()
	-- "Enable Infobucket" master switch (General tab): off hides the skill slots too
	if UI and UI.General and UI.General.Enabled == false then return false end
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
	tooltip = "Hides the base game's bottom bar (abilities, health and ammo) and the stock charge bar while the skill slots are shown. Turn this off to bring them back. The General tab also has separate 'Hide the stock health bar' and 'Hide the stock energy bar' options."})
-- Reset button (made from a tick box, because this client has no option buttons)
InterfaceOptions.AddCheckBox({id = "ResetActionBarPos", label = "Reset position and scale", default = false, subtab = {"Skill Slots"},
	tooltip = "Tick this box to put all 5 skill slots back where they started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

-- Slot 4 Charge Ring (Core Action Bar layout)
InterfaceOptions.StartGroup({label = "Slot 4 Charge Ring", subtab = {"Skill Slots"}})
InterfaceOptions.AddCheckBox({id = "ActionBarHkmReadyRed", label = "Red H.K.M. ring at 100%", default = Settings.HkmReadyRed, subtab = {"Skill Slots"},
	tooltip = "When on, slot 4 turns red at 100% ready. When off, it uses the brightened ring color."})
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
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

-- Charge ready sounds (slot 4 H.K.M.)
InterfaceOptions.StartGroup({label = "Charge Ready Sound", subtab = {"Skill Slots"}})
-- sound played once when the slot 4 H.K.M. charge reaches 100% (same sounds as the chat notifications)
InterfaceOptions.AddChoiceMenu({id = "ActionBarChargeReadySound", label = "Charge ready sound", default = Settings.ChargeReadySound, subtab = {"Skill Slots"},
	tooltip = "Plays a sound once when the slot 4 H.K.M. charge becomes full (100%). None = no sound. Picking a sound plays it once so you can hear it."})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "none", label = "None", subtab = {"Skill Slots"}})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_WhisperTickle", label = "Whisper Tickle", subtab = {"Skill Slots"}})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_GeneralAnnouncement", label = "General Announcement", subtab = {"Skill Slots"}})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_Login_Click", label = "Login Click", subtab = {"Skill Slots"}})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_Loot_Abilities", label = "Loot Abilities", subtab = {"Skill Slots"}})
InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_AbilitySelect03_v4", label = "Ability Select", subtab = {"Skill Slots"}})
	-- more built-in chimes, ability, SIN, reward and alert sounds (all used by the ARES-35 UI)
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_ui_abilities_cooldown_complete", label = "Ability Cooldown Complete", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_Ability_Selection", label = "Ability Selection", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_Ability_Trigger", label = "Ability Trigger", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_AbilitySelect01_v4", label = "Ability Select 1", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_Ding", label = "Ding", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_AchievementEarned", label = "Achievement Earned", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_MissionComplete", label = "Mission Complete", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_SIN_Acquired", label = "SIN Acquired", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_Release02", label = "SIN Alert Cleared", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_FriendOnline", label = "Friend Online", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_RewardNotification", label = "Reward Notification", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_RewardsAward", label = "Reward Award", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_DailyRewardsScreen_RewardGranted", label = "Daily Reward", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_XPReward", label = "XP Reward", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_Loot_PowerUp", label = "Loot Power Up", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_SFX_UI_TipPopUp", label = "Tip Pop Up", subtab = {"Skill Slots"}})
	InterfaceOptions.AddChoiceEntry({menuId = "ActionBarChargeReadySound", val = "Play_UI_NavWheel_Countdown_Finish", label = "Countdown Finished", subtab = {"Skill Slots"}})
-- repeat the charge ready sound while in combat (off by default) and how often
InterfaceOptions.AddCheckBox({id = "ActionBarChargeReadyRepeatInCombat", label = "Repeat charge sound in combat", default = Settings.ChargeReadyRepeatInCombat, subtab = {"Skill Slots"},
	tooltip = "While you are in combat and the slot 4 H.K.M. is full (100%), play the Charge ready sound again every few seconds. Needs a Charge ready sound other than None. Combat means you dealt or took damage in the last 15 seconds."})
InterfaceOptions.AddSlider({id = "ActionBarChargeReadyRepeatDelay", label = "Charge sound repeat delay (s)", default = Settings.ChargeReadyRepeatDelay, min = 5, max = 60, inc = 1, suffix = " s", subtab = {"Skill Slots"},
	tooltip = "Seconds between repeats of the charge ready sound while in combat with the H.K.M. full. Only used when Repeat charge sound in combat is on."})
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

-- Skill Charges: max charges for each skill (all tiers of the skill together)
InterfaceOptions.StartGroup({label = "Skill Charges", subtab = {"Skill Slots"}})
InterfaceOptions.AddSlider({id = "ActionBarChargesMultiDeployTurret", label = "Multi Deploy Turret", default = 0, min = 0, max = 6, inc = 1, subtab = {"Skill Slots"},
	tooltip = "How many charges Multi Deploy Turret has (all tiers: base, I, II, III...). 0 = Auto (3 on every tier), 1 = Off, 2-6 = Custom max charges."})
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

-- One subsection per timed skill (Core Action Bar layout). Each has its own on/off toggle and countdown color.
InterfaceOptions.StartGroup({label = "Fortify", subtab = {"Skill Slots"}})
InterfaceOptions.AddCheckBox({id = "ActionBarBuffTimerFortify", label = "Show Fortify countdown", default = Settings.BuffTimerFortify, subtab = {"Skill Slots"},
	tooltip = "Shows the Fortify buff countdown in the middle of the Fortify skill slot."})
if InterfaceOptions.AddColorPicker then
	InterfaceOptions.AddColorPicker({id = "ActionBarBuffTimerColor", label = "Fortify countdown color", default = {tint = "00C9FF", alpha = 1}, subtab = {"Skill Slots"},
		tooltip = "Color of the Fortify buff countdown shown in the middle of the Fortify skill slot."})
end
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

InterfaceOptions.StartGroup({label = "Necrosis", subtab = {"Skill Slots"}})
InterfaceOptions.AddCheckBox({id = "ActionBarBuffTimerNecrosis", label = "Show Necrosis countdown", default = Settings.BuffTimerNecrosis, subtab = {"Skill Slots"},
	tooltip = "Shows the Necrosis duration countdown in the middle of the Necrosis skill slot."})
if InterfaceOptions.AddColorPicker then
	InterfaceOptions.AddColorPicker({id = "ActionBarNecrosisTimerColor", label = "Necrosis countdown color", default = {tint = "CAFF00", alpha = 1}, subtab = {"Skill Slots"},
		tooltip = "Color of the Necrosis duration countdown shown in the middle of the Necrosis skill slot."})
end
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

InterfaceOptions.StartGroup({label = "Poison Trail", subtab = {"Skill Slots"}})
InterfaceOptions.AddCheckBox({id = "ActionBarBuffTimerPoisonTrail", label = "Show Poison Trail countdown", default = Settings.BuffTimerPoisonTrail, subtab = {"Skill Slots"},
	tooltip = "Shows the Poison Trail duration countdown in the middle of the Poison Trail skill slot."})
if InterfaceOptions.AddColorPicker then
	InterfaceOptions.AddColorPicker({id = "ActionBarPoisonTrailTimerColor", label = "Poison Trail countdown color", default = {tint = "CAFF00", alpha = 1}, subtab = {"Skill Slots"},
		tooltip = "Color of the Poison Trail duration countdown shown in the middle of the Poison Trail skill slot."})
end
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

-- Debug log, kept at the bottom of the Skill Slots tab
InterfaceOptions.StartGroup({label = "Debug", subtab = {"Skill Slots"}})
InterfaceOptions.AddCheckBox({id = "ActionBarDebug", label = "Debug log", default = Settings.Debug, subtab = {"Skill Slots"}})
InterfaceOptions.StopGroup({subtab = {"Skill Slots"}})

-- Option ids in InfoBucket -> the names the InfoActionBar code uses
local OPTION_NAMES = {
	ActionBarEnabled = "Enabled",
	ActionBarHideStock = "HideStock",
	ActionBarDebug = "Debug",
	ActionBarChargeDisplay = "ChargeDisplay",
	ActionBarChargeRingColor = "ChargeRingColor",
	ActionBarChargeRingBrightness = "ChargeRingBrightness",
	ActionBarChargeReadySound = "ChargeReadySound",
	ActionBarChargeReadyRepeatInCombat = "ChargeReadyRepeatInCombat",
	ActionBarChargeReadyRepeatDelay = "ChargeReadyRepeatDelay",
	ActionBarChargesMultiDeployTurret = "ChargesMultiDeployTurret",
	ActionBarHkmReadyRed = "HkmReadyRed",
	ActionBarBuffTimerFortify = "BuffTimerFortify",
	ActionBarBuffTimerColor = "BuffTimerColor",
	ActionBarBuffTimerNecrosis = "BuffTimerNecrosis",
	ActionBarNecrosisTimerColor = "NecrosisTimerColor",
	ActionBarBuffTimerPoisonTrail = "BuffTimerPoisonTrail",
	ActionBarPoisonTrailTimerColor = "PoisonTrailTimerColor",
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
		BUFF_TEXT = focus:GetChild("buff_text"),   -- Fortify / Necrosis / Poison Trail countdown
		BUFF_OUTLINE = {
			focus:GetChild("buff_o1"), focus:GetChild("buff_o2"), focus:GetChild("buff_o3"), focus:GetChild("buff_o4"),
		},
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
-- Item/ability names can carry quality or colour markers such as "^Q" / "^CY"
-- (e.g. "Multi Turret IV^Q"); strip them before matching the name (Core Action Bar).
local function cleanSkillName(name)
	if name == nil then return nil end
	local s = tostring(name):gsub("%^%a%a?", "")
	return (s:gsub("%s+$", ""))
end

local function skillBaseName(name)
	if name == nil then return nil end
	local s = cleanSkillName(name)
	local numHead = string.match(s, "^(.-)%s+%d+$")
	local head, tier = string.match(s, "^(.-)%s+(%a+)$")
	if head ~= nil and ROMAN[string.upper(tier)] ~= nil and head ~= "" then
		return head
	end
	if numHead ~= nil and numHead ~= "" then
		return numHead
	end
	return s
end

-- Tier number from the name: no numeral = 0, I = 1, II = 2, III = 3 ...
local function skillTier(name)
	if name == nil then return 0 end
	local tier = string.match(cleanSkillName(name), "%s+(%a+)$")
	return (tier and ROMAN[string.upper(tier)]) or 0
end

-- Auto max charges for known multi-charge skills (by base name and tier)
local function autoCharges(name)
	if name == nil then return nil end
	if string.lower(skillBaseName(name)) == "multi deploy turret" then
		-- Live test (Dec 24, 2026): Multi Deploy Turret holds 3 charges on every tier, even Tier IV.
		return 3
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
	-- Item attribute caps are no longer used for Auto: Core Action Bar settled on
	-- 3 charges for Multi Deploy Turret on every tier (live test Dec 24, 2026).
	-- Auto tier: Roman numeral on the item name first, then the ability name.
	local tier = skillTier(itemName)
	if tier == 0 then tier = skillTier(abilityName or name) end
	-- Auto is always 3 charges on every tier (Core Action Bar, live test Dec 24, 2026).
	return 3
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
local HKM_READY_RED = "#FF4040"   -- slot 4 ring + percent at 100% ready (Core Action Bar)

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
	-- Red H.K.M. ring at 100% ready (Core Action Bar), unless turned off in Skill Slots
	if Settings.HkmReadyRed then fullColor = HKM_READY_RED end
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

-- Charge ready sound: play the chosen sound once when the slot 4 H.K.M. charge goes
-- from not full to full (100%). chargeReady = { sounds = known sounds, wasFull = last
-- known state (nil = not known yet), synced = the saved option has been received }.
-- The first reading after loading (or after slot 4 stops being an H.K.M.) only
-- remembers the state, so /reloadui with a full charge never plays the sound.
local chargeReady = {
	sounds = {
		Play_SFX_UI_WhisperTickle = true, Play_SFX_UI_GeneralAnnouncement = true,
		Play_UI_Login_Click = true, Play_SFX_UI_Loot_Abilities = true,
		Play_SFX_UI_AbilitySelect03_v4 = true,
		Play_ui_abilities_cooldown_complete = true,
		Play_UI_Ability_Selection = true,
		Play_UI_Ability_Trigger = true,
		Play_SFX_UI_AbilitySelect01_v4 = true,
		Play_SFX_UI_Ding = true,
		Play_SFX_UI_AchievementEarned = true,
		Play_SFX_UI_MissionComplete = true,
		Play_UI_SIN_Acquired = true,
		Play_Release02 = true,
		Play_SFX_UI_FriendOnline = true,
		Play_UI_RewardNotification = true,
		Play_UI_RewardsAward = true,
		Play_UI_DailyRewardsScreen_RewardGranted = true,
		Play_UI_XPReward = true,
		Play_SFX_UI_Loot_PowerUp = true,
		Play_SFX_UI_TipPopUp = true,
		Play_UI_NavWheel_Countdown_Finish = true,
	},
	wasFull = nil,
	settleUntil = nil,   -- no sound until this client time (lets the charge state settle after loading)
	synced = false,
	gotValue = false,
	lastPlay = nil,        -- client time when the charge ready sound last played (ready ping or repeat)
	repeatFrom = nil,      -- when no ping played yet: time the repeat conditions became true
	lastCombat = nil,      -- client time of the last damage dealt or taken
	loadedAt = nil,        -- client time of the first H.K.M. reading (start of the reload grace)
	isFull = false,        -- slot 4 is an H.K.M. and its charge is shown as 100%
	armed = true,          -- ready ping allowed; disarmed after it fires until the H.K.M. is used
	lastAnySound = nil,    -- client time (s) when the charge sound last played for any reason
	repeatDue = nil,       -- client time (s) when the independent repeat timer may play next
}

local playChargeReadySound   -- set below
-- Hard minimum gap between two charge sounds (ready ping or repeat), in seconds.
local CHARGE_SOUND_MIN_GAP = 2
-- The ready ping is armed again only when the H.K.M. was really used: the game reports
-- the super charge near 0 (about 0.05) right after use. Small dips while full never re-arm it.
local CHARGE_REARM_BELOW = 50

-- Play the charge sound, unless another charge sound played less than CHARGE_SOUND_MIN_GAP ago.
local function playChargeSoundGuarded(sound, t)
	if chargeReady.lastAnySound ~= nil and t ~= nil and t - chargeReady.lastAnySound < CHARGE_SOUND_MIN_GAP then
		return false
	end
	if not playChargeReadySound(sound) then return false end
	chargeReady.lastAnySound = t
	return true
end

local CHARGE_READY_SETTLE = 2   -- seconds after the first H.K.M. reading with no sound
-- Seconds. System.GetClientTime() is the game clock in MILLISECONDS in ARES-35, so
-- divide by 1000 (the old version compared milliseconds with seconds, which made the
-- 2 s settle window, the 15 s combat window and the repeat delay 1000x too short).
local function chargeReadyNow()
	if System ~= nil and System.GetClientTime ~= nil then
		local t = tonumber(System.GetClientTime())
		if t ~= nil then return t / 1000 end
	end
	return nil
end

-- Combat tracker (ARES-35 has no Player.IsInCombat). Like the stock ActivityDirector,
-- combat is "damage dealt or taken in the last 15 seconds".
local CHARGE_COMBAT_SECONDS = 15

local function noteCombat()
	local t = chargeReadyNow()
	if t ~= nil then chargeReady.lastCombat = t end
end

local function inCombatNow(t)
	if t == nil or chargeReady.lastCombat == nil then return false end
	-- not during the first 2 seconds after loading
	if chargeReady.loadedAt ~= nil and t - chargeReady.loadedAt <= CHARGE_READY_SETTLE then return false end
	local since = t - chargeReady.lastCombat
	return since >= 0 and since <= CHARGE_COMBAT_SECONDS
end

-- Repeat the charge ready sound while: repeat is on, a sound is chosen, slot 4 is full,
-- and the player is in combat. Repeats are counted from the last time the sound played.
local function checkChargeRepeat()
	local t = chargeReadyNow()
	if t == nil then return end
	local sound = Settings.ChargeReadySound
	local on = Settings.ChargeReadyRepeatInCombat == true and type(sound) == "string" and chargeReady.sounds[sound] == true
	if not on or not chargeReady.isFull or not inCombatNow(t) then
		chargeReady.repeatFrom = nil
		chargeReady.repeatDue = nil
		return
	end
	if chargeReady.settleUntil ~= nil and t < chargeReady.settleUntil then return end
	local delay = tonumber(Settings.ChargeReadyRepeatDelay) or 10
	if delay < 5 then delay = 5 end
	if delay > 60 then delay = 60 end
	-- own schedule: the next repeat is due "delay" seconds after the last charge sound.
	-- Combat hits never touch this schedule; they only refresh the combat timestamp.
	if chargeReady.repeatDue == nil then
		local base = chargeReady.lastPlay
		if base == nil then
			-- no ready ping played (for example reloaded while full): count from now
			if chargeReady.repeatFrom == nil then chargeReady.repeatFrom = t end
			base = chargeReady.repeatFrom
		end
		chargeReady.repeatDue = base + delay
	end
	if t < chargeReady.repeatDue then return end
	-- hard timestamp check: never sooner than "delay" seconds after the last sound
	if chargeReady.lastAnySound ~= nil and t - chargeReady.lastAnySound < delay then return end
	if playChargeSoundGuarded(sound, t) then
		chargeReady.lastPlay = t
		chargeReady.repeatFrom = nil
		chargeReady.repeatDue = t + delay
	end
end

playChargeReadySound = function(sound)
	if type(sound) ~= "string" or not chargeReady.sounds[sound] then return false end
	if System == nil or System.PlaySound == nil then return false end
	System.PlaySound(sound)
	debugLog("charge ready sound: " .. sound)
	return true
end

-- full = true/false for the H.K.M. charge shown on slot 4, or nil when slot 4 is not an H.K.M.
-- raw = the last super charge amount the game reported (0-100), used for the re-arm check.
local function checkChargeReady(full, raw)
	if full == nil then
		chargeReady.wasFull = nil
		chargeReady.isFull = false
		return
	end
	full = full == true
	chargeReady.isFull = full
	-- the H.K.M. was used (charge fell near 0): allow the ready ping again
	if raw ~= nil and raw < CHARGE_REARM_BELOW and not full then chargeReady.armed = true end
	local was = chargeReady.wasFull
	chargeReady.wasFull = full
	-- right after loading (or after slot 4 becomes an H.K.M. again) the game can report
	-- the charge as not full for a moment before the real state arrives. Keep following
	-- the state during this short settle time, but never play the sound.
	local now = chargeReadyNow()
	if now ~= nil then
		if chargeReady.loadedAt == nil then chargeReady.loadedAt = now end
		if was == nil or chargeReady.settleUntil == nil then
			chargeReady.settleUntil = now + CHARGE_READY_SETTLE
			checkChargeRepeat()
			return
		end
		if now < chargeReady.settleUntil then checkChargeRepeat() return end
	end
	if was == false and full then
		if chargeReady.armed then
			chargeReady.armed = false
			if playChargeSoundGuarded(Settings.ChargeReadySound, chargeReadyNow()) then
				chargeReady.lastPlay = chargeReadyNow()
				chargeReady.repeatDue = nil
			end
		end
	end
	if full and was ~= false then chargeReady.armed = false end
	checkChargeRepeat()
end

-- Combat events (bound in InfoBucket.xml)
-- Took damage: ignore heals (negative damage or type "health_buff"), like stock IncomingHitFeedback
function ActionBarOnTookHit(args)
	if type(args) == "table" then
		local dmg = tonumber(args.damage)
		if (dmg ~= nil and dmg <= 0) or args.type == "health_buff" then return end
	end
	noteCombat()
end

-- Hit a target (ON_HIT_TARGET_PREDICT, the event the stock ActivityDirector uses, and ON_HIT_TARGET_CONFIRM)
function ActionBarOnHitTarget(args)
	noteCombat()
end

function ActionBarOnVehicleTookHit(args)
	noteCombat()
end

local function drawChargeRing()
	local SLOT = slots[4]
	if not SLOT or not SLOT.CHARGE_RING then checkChargeReady(nil) return end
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
		checkChargeReady(nil)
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
	if Settings.HkmReadyRed then fullTextColor = HKM_READY_RED end
	SLOT.PCT:SetTextColor(pct >= 0.999 and fullTextColor or "#FFFFFF")
	local full = pct >= 0.999
	if super then checkChargeReady(full, superCharge) else checkChargeReady(nil) end
	-- dark track: shown whenever the ring is enabled and slot 4 is an H.K.M., even at 0%
	if SLOT.CHARGE_RING_BG then SLOT.CHARGE_RING_BG:Show(showRing and super ~= nil) end
	drawChargeRingFrame(SLOT, pct, showRing, full)
end


-- ----------------------------------------------------------------------------
-- BUFF / EFFECT DURATION COUNTDOWNS (ported from Core Action Bar, pre-3D-HUD, Dec 25, 2026)
-- Fortify, Necrosis and Poison Trail: centered countdown in their skill slot.
-- Real scaled duration from garage_slot + gear_items (GarageScaled); the server
-- state_dur_total wins for Poison Trail. Each skill has its own toggle + color.
-- ----------------------------------------------------------------------------
local B = {}

local function setBuffOutlineText(textWidget, outlineList, text, show, colorHex)
	if textWidget then
		textWidget:SetText(text or "")
		if colorHex then textWidget:SetTextColor(colorHex) end
		textWidget:Show(show)
	end
	if outlineList then
		for _, w in ipairs(outlineList) do
			w:SetText(text or "")
			w:Show(show)
		end
	end
end

-- /iab buff output: chat message plus console.log (same as Core Action Bar)
local function Tell(text)
	Component.GenerateEvent("MY_SYSTEM_MESSAGE", {text = "[InfoActionBar] " .. tostring(text)})
	log("[InfoActionBar] " .. tostring(text))
end
-- ------------------------------------------
-- BUFF / EFFECT DURATION COUNTDOWNS (cast-time, centered in the skill slot)
-- Fortify, Necrosis and Poison Trail each show a countdown (whole seconds, rounded
-- up, like the game's cooldown numbers) in the middle of their slot from the moment
-- ON_ABILITY_USED fires until the effect runs out. The length is read from that
-- copy's own rolled stat, so every tier / quality uses its real value.
-- All three share one data-driven table (B.BUFF_TIMER_SPECS) and the same code; to add
-- another timed skill, add one line to B.BUFF_TIMER_SPECS.
-- Each skill has its own on/off toggle and color (Skill Slots > Fortify / Necrosis /
-- Poison Trail). Fortify keeps its original option id ActionBarBuffTimerColor.
-- If the duration stat cannot be found, nothing is shown and a console.log line
-- lists the keys that were found, so the real field can be identified in one go.
-- ------------------------------------------
B.buffTimers = {};        -- [slot] = { abilityId, itemId, endTime, duration, spec, startedAt }
B.buffLastLookup = {};
B.buffLastState = {};
B.buffServerDuration = {}; -- [abilityId] = last server state_dur_total for that skill      -- [slot] = last ON_ABILITY_STATE duration seen
B.buffColorCache = nil;

-- base = skill name without tier, lower case. label = normalized stat label (letters only).
B.BUFF_TIMER_SPECS = {
	{ key = "fortify",     base = "fortify",      label = "buffduration", statName = "Buff Duration",
	  title = "Fortify",      toggle = "BuffTimerFortify",     color = "BuffTimerColor" },
	{ key = "necrosis",    base = "necrosis",     label = "duration",     statName = "Duration",
	  title = "Necrosis",     toggle = "BuffTimerNecrosis",    color = "NecrosisTimerColor" },
	{ key = "poisontrail", base = "poison trail", label = "duration",     statName = "Duration",
	  title = "Poison Trail", toggle = "BuffTimerPoisonTrail", color = "PoisonTrailTimerColor" },
};

-- Which timed skill is this name? "Necrosis", "Necrosis IV", "Poison Trail II^Q",
-- "^CYFortify III" ... The tier is stripped first, so the base name must match exactly
-- ("Fortifier" or "Snare Duration" style extras never match).
function B.BuffSpecForName(name)
	local s = skillBaseName(name);
	if s == nil then return nil; end
	s = string.lower(s);
	s = string.gsub(s, "^%s+", "");
	s = string.gsub(s, "%s+", " ");
	for _, spec in ipairs(B.BUFF_TIMER_SPECS) do
		if s == spec.base then return spec; end
	end
	return nil;
end

function B.IsFortifyName(name)
	local spec = B.BuffSpecForName(name);
	return spec ~= nil and spec.key == "fortify";
end

function B.NormalizeStatLabel(label)
	if label == nil then return nil; end
	local s = string.lower(tostring(label));
	s = string.gsub(s, "%^%a%a?", "");
	s = string.gsub(s, "[^%a]", "");
	return s;
end

function B.IsBuffDurationLabel(label)
	return B.NormalizeStatLabel(label) == "buffduration";
end

-- Turn a stat value into seconds. Values above 600 are treated as milliseconds.
function B.BuffSecondsFromValue(v)
	if type(v) == "table" then
		v = v.value or v.Value or v.val or v.amount;
	end
	local n = tonumber(v);
	if n == nil and type(v) == "string" then
		n = tonumber(string.match(v, "[%d%.]+"));
	end
	if n == nil or n <= 0 then return nil; end
	if n > 600 then n = n / 1000; end
	return n;
end

B.BUFF_CONTAINER_KEYS = { "stats", "attributes", "attribute_modifiers", "attributeModifiers", "modifiers", "requirements" };
B.BUFF_DIRECT_KEYS = { "buffDuration", "buff_duration", "buffduration", "BuffDuration" };
B.BUFF_ENTRY_LABEL_KEYS = { "display_name", "name", "label", "displayName", "stat", "attribute", "key" };

-- Search one table (and its stat containers) for the spec's stat label.
-- Labels are compared whole after normalizing ("Snare Duration" -> "snareduration"),
-- so a plain "Duration" lookup never picks up "Snare Duration" or "Buff Duration".
function B.FindBuffDurationIn(t, depth, spec)
	if type(t) ~= "table" then return nil, nil; end
	depth = depth or 0;
	local want = (spec and spec.label) or "buffduration";
	if want == "buffduration" then
		for _, k in ipairs(B.BUFF_DIRECT_KEYS) do
			local n = B.BuffSecondsFromValue(t[k]);
			if n then return n, k; end
		end
	end
	-- dictionary keyed by label, or array of {name/display_name/label, value}
	for k, v in pairs(t) do
		if type(k) == "string" and B.NormalizeStatLabel(k) == want then
			local n = B.BuffSecondsFromValue(v);
			if n then return n, k; end
		end
		if type(v) == "table" then
			for _, lk in ipairs(B.BUFF_ENTRY_LABEL_KEYS) do
				if v[lk] ~= nil and B.NormalizeStatLabel(v[lk]) == want then
					local n = B.BuffSecondsFromValue(v.value or v.Value or v.val or v.amount);
					if n then return n, tostring(v[lk]); end
				end
			end
		end
	end
	if depth < 2 then
		for _, ck in ipairs(B.BUFF_CONTAINER_KEYS) do
			local sub = t[ck];
			if type(sub) == "table" then
				local n, where = B.FindBuffDurationIn(sub, depth + 1, spec);
				if n then return n, ck .. "." .. tostring(where); end
			end
		end
	end
	return nil, nil;
end

function B.TableKeysText(t)
	if type(t) ~= "table" then return tostring(t); end
	local keys = {};
	for k, v in pairs(t) do
		local s = tostring(k);
		if type(v) == "table" then
			local sub = {};
			for sk in pairs(v) do
				sub[#sub + 1] = tostring(sk);
				if #sub >= 12 then break; end
			end
			table.sort(sub);
			s = s .. "{" .. table.concat(sub, ",") .. "}";
		end
		keys[#keys + 1] = s;
		if #keys >= 30 then break; end
	end
	table.sort(keys);
	return table.concat(keys, ",");
end

-- Returns slotInfo, slot index for a skill slot holding abilityId
function B.FindSkillSlotForAbility(abilityId, hintIndex)
	if not Player or not Player.GetAbilities then return nil, nil; end
	local all = Player.GetAbilities();
	local slotted = type(all) == "table" and all.slotted or nil;
	if type(slotted) ~= "table" then return nil, nil; end
	local want = tonumber(abilityId) or abilityId;
	hintIndex = tonumber(hintIndex);
	if hintIndex and hintIndex >= 1 and hintIndex <= 4 then
		local s = slotted[hintIndex];
		if type(s) == "table" and s.abilityId and (tonumber(s.abilityId) or s.abilityId) == want then
			return s, hintIndex;
		end
	end
	for i = 1, 4 do
		local s = slotted[i];
		if type(s) == "table" and s.abilityId and (tonumber(s.abilityId) or s.abilityId) == want then
			return s, i;
		end
	end
	return nil, nil;
end

function B.SafeCall1(fn, arg)
	if type(fn) ~= "function" or arg == nil then return nil; end
	local r = fn(arg);
	if type(r) == "table" then return r; end
	return nil;
end

-- Find the equipped ability module copy for this slot in Player.GetCurrentLoadout().
-- Returns itemInfo, scaledInfoFromModifiers, item_guid, quality.
function B.FindEquippedAbilityItem(itemTypeId, abilityId)
	local wantType = tonumber(itemTypeId);
	local function consider(mod)
		if type(mod) ~= "table" then return nil; end
		local sdb = tonumber(mod.item_sdb_id or mod.itemTypeId or mod.sdb_id or mod.item_type_id);
		local guid = mod.item_guid or mod.item_id or mod.itemId or mod.guid;
		local match = (wantType ~= nil and sdb == wantType);
		if not match and abilityId ~= nil and mod.abilityId ~= nil and (tonumber(mod.abilityId) or mod.abilityId) == (tonumber(abilityId) or abilityId) then
			match = true;
		end
		if not match then return nil; end
		local info = nil;
		if guid ~= nil and guid ~= 0 then info = B.SafeCall1(Player and Player.GetItemInfo, guid); end
		if info == nil and type(mod.itemInfo) == "table" then info = mod.itemInfo; end
		local scaled = nil;
		local attrMods = mod.attribute_modifiers or mod.attributeModifiers or mod.modifiers;
		if (type(attrMods) ~= "table" or next(attrMods) == nil) and info then
			attrMods = info.attribute_modifiers or info.attributeModifiers or info.modifiers;
		end
		if type(attrMods) == "table" and next(attrMods) ~= nil and Game and type(Game.GetItemInfoByType) == "function" and sdb then
			local r = Game.GetItemInfoByType(sdb, attrMods);
			if type(r) == "table" then scaled = r; end
		end
		if info == nil and scaled == nil then return nil; end
		local quality = mod.quality or (info and info.quality) or nil;
		return info, scaled, guid, quality;
	end

	-- Equipped ability modules live in loadout.modules.backpack (stock RemotePaperdoll),
	-- other modules in loadout.modules.chassis. Check every group; do not stop at a missing one.
	if Player and type(Player.GetCurrentLoadout) == "function" then
		local loadout = Player.GetCurrentLoadout();
		if type(loadout) == "table" then
			local groups = {};
			if type(loadout.modules) == "table" then
				for _, g in pairs(loadout.modules) do
					if type(g) == "table" then groups[#groups + 1] = g; end
				end
			end
			if type(loadout.items) == "table" then groups[#groups + 1] = loadout.items; end
			for _, mods in ipairs(groups) do
				for _, mod in pairs(mods) do
					local info, scaled, guid, quality = consider(mod);
					if info or scaled then return info, scaled, guid, quality; end
				end
			end
		end
	end
	-- Fallback: the player's item cache (Player.GetItems), matching the item type.
	if Player and type(Player.GetItems) == "function" then
		local items = Player.GetItems();
		if type(items) == "table" then
			for _, mod in pairs(items) do
				local info, scaled, guid, quality = consider(mod);
				if info or scaled then return info, scaled, guid, quality; end
			end
		end
	end
	return nil, nil, nil, nil;
end

-- The player's computed stats (Player.GetAllStats().item_attributes) carry the real
-- equipped values, e.g. designer_name "Poison Trail duration" / "Fortify buff duration"
-- with current_value (same source the AbilityDurationTimer addon uses). Returns a
-- table shaped like item attributes so the normal duration search can read it.
function B.AllStatsDurationTable(spec)
	if not spec or not Player or type(Player.GetAllStats) ~= "function" then return nil; end
	local stats = Player.GetAllStats();
	if type(stats) ~= "table" or type(stats.item_attributes) ~= "table" then return nil; end
	local base = spec.base;
	for _, st in pairs(stats.item_attributes) do
		if type(st) == "table" and st.designer_name ~= nil then
			local dn = string.lower(tostring(st.designer_name));
			local head = string.match(dn, "^(.-)%s+duration%s*$") or "";
				head = string.gsub(head, "%s+buff$", "");
				head = string.gsub(head, "%s+ability$", "");
			if head == base and not string.find(dn, "snare", 1, true) then
				local v = tonumber(st.current_value);
				if v and v > 0 then
					return { attributes = { { display_name = spec.statName, value = v } } }, dn;
				end
			end
		end
	end
	return nil;
end

-- Garage-style scaled stats, the same way Core Inventory / the Battleframe Garage get them:
-- the equipped ability module's gear guid is in the "garage_slot" feed (equipped_slots:
-- ability slots 1-3 = slot_type_id 7-9, HKM slot 4 = 6). Its attribute_modifiers are in
-- the "gear_items" feed. Game.GetItemInfoByType(sdb, { {id=, value=}, ... }) then returns
-- this copy's real scaled stats (Necrosis IV CY-1000 Duration 22.50 instead of base 13.80).
B.garageFeed = { loadouts = nil, gear = {}, subscribed = false };
B.SKILL_SLOT_TO_GARAGE_TYPE = { [1] = "7", [2] = "8", [3] = "9", [4] = "6" };

function B.OnGarageSlotFeed(resp, err)
	if err or type(resp) ~= "table" then return; end
	B.garageFeed.loadouts = resp;
end

function B.OnGearItemsFeed(resp, err)
	if err or type(resp) ~= "table" then return; end
	local map = {};
	for _, itm in pairs(resp) do
		if type(itm) == "table" then
			local g = itm.item_id or itm.item_guid;
			if g ~= nil then map[tostring(g)] = itm; end
		end
	end
	B.garageFeed.gear = map;
end

function B.SubscribeGarageFeeds()
	if B.garageFeed.subscribed then return; end
	if not WebCache or type(WebCache.MakeUrl) ~= "function" or type(WebCache.Subscribe) ~= "function" then return; end
	if not Player or type(Player.GetCharacterId) ~= "function" then return; end
	local charId = Player.GetCharacterId();
	if not charId or tostring(charId) == "" then return; end
	local gUrl = WebCache.MakeUrl("garage_slot", charId);
	local iUrl = WebCache.MakeUrl("gear_items", charId);
	if gUrl then
		WebCache.Subscribe(gUrl, B.OnGarageSlotFeed, false);
		if type(WebCache.QuickUpdate) == "function" then WebCache.QuickUpdate(gUrl); end
	end
	if iUrl then
		WebCache.Subscribe(iUrl, B.OnGearItemsFeed, false);
		if type(WebCache.QuickUpdate) == "function" then WebCache.QuickUpdate(iUrl); end
	end
	B.garageFeed.subscribed = (gUrl ~= nil);
end

function B.FormatAttrMods(mods)
	if type(mods) ~= "table" then return nil; end
	local attr = {};
	for k, v in pairs(mods) do
		if type(v) == "table" then
			local id = v.id or v.stat_id or v.attribute_id;
			if id ~= nil and v.value ~= nil then attr[#attr + 1] = { id = id, value = v.value }; end
		elseif v ~= nil then
			attr[#attr + 1] = { id = k, value = v };
		end
	end
	if #attr == 0 then return nil; end
	return attr;
end

function B.CurrentGarageLoadout()
	local list = B.garageFeed.loadouts;
	if type(list) ~= "table" then return nil; end
	local curId = nil;
	if Player and type(Player.GetCurrentLoadoutId) == "function" then curId = Player.GetCurrentLoadoutId(); end
	local first = nil;
	for _, raw in pairs(list) do
		if type(raw) == "table" and type(raw.equipped_slots) == "table" then
			if curId ~= nil and raw.id ~= nil and tostring(raw.id) == tostring(curId) then return raw; end
			if first == nil and (raw.garage_type == nil or raw.garage_type == "battleframe") then first = raw; end
		end
	end
	return first;
end

-- Returns scaled item info, guid, quality for the skill in slot (1-4), or nil.
function B.GarageScaledSkillInfo(slot, itemTypeId)
	B.SubscribeGarageFeeds();
	local st = B.SKILL_SLOT_TO_GARAGE_TYPE[tonumber(slot) or -1];
	if not st then return nil; end
	local gl = B.CurrentGarageLoadout();
	if not gl then return nil; end
	local guid, sdb = nil, nil;
	for _, es in pairs(gl.equipped_slots) do
		if type(es) == "table" and tostring(es.slot_type_id) == st then
			guid = es.item_guid;
			sdb = es.item_sdb_id or es.sdb_id or es.item_type_id;
			break;
		end
	end
	if guid == nil or tostring(guid) == "" or tostring(guid) == "0" then return nil; end
	local rec = B.garageFeed.gear[tostring(guid)];
	if type(rec) == "table" and (rec.item_sdb_id or rec.sdb_id) then sdb = rec.item_sdb_id or rec.sdb_id; end
	sdb = tonumber(sdb or itemTypeId);
	if not sdb or not Game or type(Game.GetItemInfoByType) ~= "function" then return nil, guid; end
	local attr = type(rec) == "table" and B.FormatAttrMods(rec.attribute_modifiers or rec.attributeModifiers) or nil;
	if not attr then return nil, guid, type(rec) == "table" and rec.quality or nil; end
	local info = Game.GetItemInfoByType(sdb, attr);
	if type(info) ~= "table" then return nil, guid; end
	return info, guid, rec.quality;
end

-- Collect every table that could carry this copy's rolled stats, in lookup order.
function B.GatherFortifySources(slotInfo, abilityId, slot)
	local list = {};
	local itemId = type(slotInfo) == "table" and (slotInfo.itemId or slotInfo.item_id) or nil;
	local itemTypeId = type(slotInfo) == "table" and (slotInfo.itemTypeId or slotInfo.sdbId or slotInfo.item_sdb_id) or nil;
	local abInfo = B.SafeCall1(Player and Player.GetAbilityInfo, abilityId);
	local st = B.SafeCall1(Player and Player.GetAbilityState, abilityId);
	if itemId == nil and abInfo then itemId = abInfo.itemId or abInfo.item_id; end
	if itemTypeId == nil and abInfo then itemTypeId = abInfo.itemTypeId or abInfo.item_sdb_id; end
	local itemInfo = B.SafeCall1(Player and Player.GetItemInfo, itemId);
	if itemTypeId == nil and itemInfo then itemTypeId = itemInfo.item_sdb_id or itemInfo.sdb_id or itemInfo.itemTypeId; end
	local typeInfo = B.SafeCall1(Game and Game.GetItemInfoByType, itemTypeId);

	-- ARES-35 reports the abilityId as slotInfo.itemId, so Player.GetItemInfo(itemId)
	-- finds nothing and the lookup used to fall through to the BASE item template from
	-- Game.GetItemInfoByType (unscaled: Poison Trail IV 8.28 instead of 13.50, Necrosis IV
	-- 13.80 instead of 22.50). The real equipped copy is in the current loadout's chassis
	-- modules (item_guid + item_sdb_id), the same place the Garage paperdoll reads it.
	local equippedInfo, equippedMods, equippedGuid, equippedQuality = B.FindEquippedAbilityItem(itemTypeId, abilityId);

	local garageInfo, garageGuid, garageQuality = B.GarageScaledSkillInfo(slot, itemTypeId);
	if garageInfo then list[#list + 1] = { name = "GarageScaled", t = garageInfo }; end
	if type(slotInfo) == "table" then list[#list + 1] = { name = "slot", t = slotInfo }; end
	if equippedInfo then list[#list + 1] = { name = "EquippedItem", t = equippedInfo }; end
	if equippedMods then list[#list + 1] = { name = "EquippedItemMods", t = equippedMods }; end
	if itemInfo then list[#list + 1] = { name = "GetItemInfo", t = itemInfo }; end
	if abInfo then
		list[#list + 1] = { name = "GetAbilityInfo", t = abInfo };
		if type(abInfo.itemInfo) == "table" then list[#list + 1] = { name = "GetAbilityInfo.itemInfo", t = abInfo.itemInfo }; end
	end
	if st then list[#list + 1] = { name = "GetAbilityState", t = st }; end
	if typeInfo then list[#list + 1] = { name = "GetItemInfoByType", t = typeInfo }; end
	return list, itemId, itemTypeId, abInfo, itemInfo, typeInfo, garageGuid, garageQuality;
end

-- Which timed skill sits in this slot? Returns the B.BUFF_TIMER_SPECS entry or nil.
function B.BuffSpecForSlot(slotInfo, abilityId)
	local list, _, _, abInfo, itemInfo, typeInfo = B.GatherFortifySources(slotInfo, abilityId);
	local spec = nil;
	if abInfo then spec = B.BuffSpecForName(abInfo.name); end
	if not spec and itemInfo then spec = B.BuffSpecForName(itemInfo.name); end
	if not spec and typeInfo then spec = B.BuffSpecForName(typeInfo.name); end
	if not spec and type(slotInfo) == "table" then spec = B.BuffSpecForName(slotInfo.name); end
	if not spec then
		for i = 1, 4 do
			if slots[i] and slots[i].abilityId == abilityId then
				spec = B.BuffSpecForName(slots[i].name);
				if spec then break; end
			end
		end
	end
	return spec;
end

function B.IsFortifySlot(slotInfo, abilityId)
	local spec = B.BuffSpecForSlot(slotInfo, abilityId);
	return spec ~= nil and spec.key == "fortify";
end

-- Look up the rolled duration stat for the timed skill in this slot. Returns seconds or nil.
function B.ResolveBuffDuration(slot, slotInfo, abilityId, spec)
	spec = spec or B.BuffSpecForSlot(slotInfo, abilityId) or B.BUFF_TIMER_SPECS[1];
	local list, itemId, itemTypeId, _, _, _, garageGuid, garageQuality = B.GatherFortifySources(slotInfo, abilityId, slot);
	-- Player stats first: they already include tier, quality, perks and modules.
	local allStatsT, allStatsName = B.AllStatsDurationTable(spec);
	if allStatsT then table.insert(list, 1, { name = "GetAllStats." .. tostring(allStatsName), t = allStatsT }); end
	local diag = { slot = slot, abilityId = abilityId, itemId = itemId, itemTypeId = itemTypeId, sources = list, spec = spec };
	local _, _, eqGuid, eqQuality = B.FindEquippedAbilityItem(itemTypeId, abilityId);
	diag.equippedGuid = eqGuid or garageGuid;
	diag.equippedQuality = eqQuality or garageQuality;
	diag.garageGuid = garageGuid;
	B.buffLastLookup[slot] = diag;
	for _, src in ipairs(list) do
		local n, where = B.FindBuffDurationIn(src.t, 0, spec);
		if n then
			diag.duration = n;
			diag.foundIn = src.name .. "." .. tostring(where);
			return n;
		end
	end
	diag.duration = nil;
	diag.foundIn = nil;
	return nil;
end

function B.BuffLog(text)
	if log then log("[InfoActionBar] " .. tostring(text)); end
end

function B.BuffSpecEnabled(spec)
	if not spec then return false; end
	return Settings[spec.toggle] ~= false;
end

-- Turn a color option value (hex string, "#RRGGBB", JSON-ish text or table) into "#RRGGBB".
function B.BuffColorFromValue(c)
	if type(c) == "string" and string.find(c, "tint") then
		local t = string.match(c, '"tint"%s*:%s*"#?(%x+)"');
		if t then c = t; end
	end
	local tint = c;
	if type(c) == "table" then
		tint = c.tint or c.Tint or c.color;
		if tint == nil and tonumber(c.r) and tonumber(c.g) and tonumber(c.b) then
			local k = (tonumber(c.r) <= 1 and tonumber(c.g) <= 1 and tonumber(c.b) <= 1) and 255 or 1;
			return "#" .. hexByte(tonumber(c.r) * k) .. hexByte(tonumber(c.g) * k) .. hexByte(tonumber(c.b) * k);
		end
	end
	if type(tint) ~= "string" then return "#FFFFFF"; end
	tint = string.upper(string.gsub(tint, "[^0-9A-Fa-f]", ""));
	if string.len(tint) == 8 then tint = string.sub(tint, 3); end
	if string.len(tint) ~= 6 then return "#FFFFFF"; end
	local rr = hexPairValue(tint, 1);
	local gg = hexPairValue(tint, 3);
	local bb = hexPairValue(tint, 5);
	if rr == nil or gg == nil or bb == nil then return "#FFFFFF"; end
	-- Plain <Text> color is a hex string ("#RRGGBB"), the same form the charge
	-- percent / charge number text uses through setBuffOutlineText.
	return "#" .. tint;
end

function B.BuffTimerColor()
	return B.BuffColorFromValue(Settings.BuffTimerColor);
end

function B.BuffSpecColor(spec)
	if not spec then return B.BuffTimerColor(); end
	return B.BuffColorFromValue(Settings[spec.color]);
end

function B.BuffTimerColorHex()
	local c = B.BuffTimerColor();
	if type(c) == "string" then return c; end
	return "#" .. hexByte(c.r * 255 + 0.5) .. hexByte(c.g * 255 + 0.5) .. hexByte(c.b * 255 + 0.5);
end

function B.HideBuffText(SLOT)
	if not SLOT then return; end
	if SLOT.BUFF_TEXT then SLOT.BUFF_TEXT:Show(false); end
	for _, w in ipairs(SLOT.BUFF_OUTLINE or {}) do
		if w then w:Show(false); end
	end
end

-- Poison Trail (and any timed skill with a recharge) shows the normal cooldown number
-- in the same centered spot. While its countdown runs, the cooldown NUMBER is hidden
-- but the cooldown sweep / arc keeps going; the number comes back when the countdown ends.
function B.HideCooldownNumberForBuff(SLOT)
	if not SLOT then return; end
	showCooldownText(SLOT, 0);
	SLOT.buffHidCdText = true;
end

function B.RestoreCooldownNumberAfterBuff(SLOT)
	if not SLOT or not SLOT.buffHidCdText then return; end
	SLOT.buffHidCdText = nil;
	if SLOT.inCooldown then showCooldownText(SLOT, 1); end
end

-- Called from ON_ABILITY_USED (args.id = abilityId, args.index = slot)
function B.OnBuffAbilityUsed(args)
	if type(args) ~= "table" then return; end
	local abilityId = args.id or args.abilityId;
	if abilityId == nil then return; end
	local slotInfo, slot = B.FindSkillSlotForAbility(abilityId, args.index or args.slot);
	if not slot then return; end
	local spec = B.BuffSpecForSlot(slotInfo, abilityId);
	if not spec then return; end
	if not B.BuffSpecEnabled(spec) then
		B.buffTimers[slot] = nil;
		return;
	end
	local duration = B.ResolveBuffDuration(slot, slotInfo, abilityId, spec);
	-- If the server already sent this skill's real duration just before the use event, keep it.
	-- A server duration seen on an earlier cast of this skill stays valid for later casts.
	local ls = B.buffServerDuration[tonumber(abilityId) or abilityId] or B.buffLastState[slot];
	if ls and (tonumber(ls.abilityId) or ls.abilityId) == (tonumber(abilityId) or abilityId)
		and ls.duration and ls.duration > 0 then
		duration = ls.duration;
	end
	if not duration then
		B.buffTimers[slot] = nil;
		local d = B.buffLastLookup[slot] or {};
		local parts = {};
		for _, src in ipairs(d.sources or {}) do
			parts[#parts + 1] = src.name .. "=[" .. B.TableKeysText(src.t) .. "]";
		end
		B.BuffLog(spec.title .. " used in slot " .. tostring(slot) .. " but no " .. spec.statName .. " stat was found. "
			.. "abilityId=" .. tostring(abilityId) .. " itemId=" .. tostring(d.itemId)
			.. " itemTypeId=" .. tostring(d.itemTypeId) .. " " .. table.concat(parts, " "));
		return;
	end
	B.buffTimers[slot] = {
		abilityId = abilityId,
		itemId = slotInfo and slotInfo.itemId or nil,
		duration = duration,
		endTime = now() + duration,
		startedAt = now(),
		spec = spec,
	};
	debugLog(spec.title .. " buff started in slot " .. tostring(slot) .. " for " .. string.format("%.2f", duration) .. " s");
	-- Draw right away so the countdown appears on the same frame as the cast
	if ready then B.DrawBuffTimers((Player and Player.GetAbilities and Player.GetAbilities()) or {}); end
end

function B.ClearBuffTimers(reason)
	for i = 1, 4 do
		B.buffTimers[i] = nil;
		B.HideBuffText(slots[i]);
		B.RestoreCooldownNumberAfterBuff(slots[i]);
	end
end

-- Draw / refresh the centered countdown for every skill slot (1-4, slot 4 included)
function B.DrawBuffTimers(allAbilities)
	local slotted = (type(allAbilities) == "table" and type(allAbilities.slotted) == "table") and allAbilities.slotted or {};
	local now = now();
	for i = 1, 4 do
		local SLOT = slots[i];
		local bt = B.buffTimers[i];
		if SLOT then
			local entry = slotted[i];
			-- slot emptied or swapped to a different skill: drop the timer
			if bt and (type(entry) ~= "table" or not entry.abilityId
				or (tonumber(entry.abilityId) or entry.abilityId) ~= (tonumber(bt.abilityId) or bt.abilityId)) then
				bt = nil;
				B.buffTimers[i] = nil;
			end
			local left = bt and (bt.endTime - now) or 0;
			if bt and left <= 0 then
				bt = nil;
				B.buffTimers[i] = nil;
			end
			-- switched off in options while running
			if bt and not B.BuffSpecEnabled(bt.spec or B.BUFF_TIMER_SPECS[1]) then
				bt = nil;
				B.buffTimers[i] = nil;
			end
			if bt then
				local text = tostring(math.ceil(left - 0.001));
				-- the cooldown sweep / arc keeps running; only its centered number steps aside
				if SLOT.inCooldown then B.HideCooldownNumberForBuff(SLOT); end
				setBuffOutlineText(SLOT.BUFF_TEXT, SLOT.BUFF_OUTLINE, text, true, B.BuffSpecColor(bt.spec or B.BUFF_TIMER_SPECS[1]));
			else
				B.HideBuffText(SLOT);
				B.RestoreCooldownNumberAfterBuff(SLOT);
			end
		end
	end
end

-- /iab buff : read-only diagnostics
function B.TellBuffDiagnostics()
	local now = now();
	for _, spec in ipairs(B.BUFF_TIMER_SPECS) do
		Tell(spec.title .. " timer " .. (B.BuffSpecEnabled(spec) and "ON" or "OFF") .. " color=" .. B.BuffSpecColor(spec));
	end
	local found = false;
	local all = (Player and Player.GetAbilities and Player.GetAbilities()) or {};
	local slotted = type(all) == "table" and type(all.slotted) == "table" and all.slotted or {};
	for i = 1, 4 do
		local entry = slotted[i];
		local spec = (type(entry) == "table" and entry.abilityId) and B.BuffSpecForSlot(entry, entry.abilityId) or nil;
		if spec then
			found = true;
			local dur = B.ResolveBuffDuration(i, entry, entry.abilityId, spec);
			local d = B.buffLastLookup[i] or {};
			local bt = B.buffTimers[i];
			local left = bt and math.max(0, bt.endTime - now) or 0;
			Tell(spec.title .. " slot " .. tostring(i) .. " abilityId=" .. tostring(entry.abilityId)
				.. " itemId=" .. tostring(d.itemId) .. " itemTypeId=" .. tostring(d.itemTypeId)
				.. " " .. spec.statName .. "=" .. (dur and string.format("%.2f", dur) or "NOT FOUND")
				.. " foundIn=" .. tostring(d.foundIn)
				.. " equippedGuid=" .. tostring(d.equippedGuid) .. " quality=" .. tostring(d.equippedQuality)
				.. " active=" .. tostring(bt ~= nil) .. " left=" .. string.format("%.1f", left));
			for _, src in ipairs(d.sources or {}) do
				Tell("  " .. src.name .. " keys: " .. B.TableKeysText(src.t));
				for _, ck in ipairs(B.BUFF_CONTAINER_KEYS) do
					if type(src.t[ck]) == "table" then
						Tell("    " .. src.name .. "." .. ck .. ": " .. B.TableKeysText(src.t[ck]));
						for ek, ev in pairs(src.t[ck]) do
							if type(ev) == "table" then
								Tell("      [" .. tostring(ek) .. "] " .. tostring(ev.display_name or ev.name or ev.label or "?")
									.. " value=" .. tostring(ev.value) .. " format=" .. tostring(ev.format));
							else
								Tell("      [" .. tostring(ek) .. "] = " .. tostring(ev));
							end
						end
					end
				end
				if src.t.duration ~= nil or src.t.cooldown ~= nil then
					Tell("    " .. src.name .. " duration=" .. tostring(src.t.duration) .. " cooldown=" .. tostring(src.t.cooldown));
				end
			end
		end
	end
	if not found then Tell("No Fortify / Necrosis / Poison Trail skill found in slots 1-4."); end
	for i = 1, 4 do
		local ls = B.buffLastState[i];
		if ls then
			Tell("  last ON_ABILITY_STATE slot " .. tostring(i) .. " abilityId=" .. tostring(ls.abilityId)
				.. " state=" .. tostring(ls.state) .. " state_dur_total=" .. string.format("%.2f", ls.duration));
		end
	end
	if Player and type(Player.GetAllStats) == "function" then
		local stats = Player.GetAllStats();
		if type(stats) == "table" then
			Tell("GetAllStats keys: " .. B.TableKeysText(stats));
			if type(stats.item_attributes) == "table" then
				for _, st in pairs(stats.item_attributes) do
					if type(st) == "table" and st.designer_name and string.find(string.lower(tostring(st.designer_name)), "duration", 1, true) then
						Tell("  item_attributes: " .. tostring(st.designer_name) .. " = " .. tostring(st.current_value));
					end
				end
			end
		else
			Tell("Player.GetAllStats returned " .. type(stats));
		end
	else
		Tell("Player.GetAllStats not available.");
	end
	if Player and type(Player.GetCurrentLoadout) == "function" then
		local lo = Player.GetCurrentLoadout();
		Tell("GetCurrentLoadout keys: " .. B.TableKeysText(lo));
		if type(lo) == "table" then
			if type(lo.modules) == "table" then
				Tell("  loadout.modules: " .. B.TableKeysText(lo.modules));
				for gk, g in pairs(lo.modules) do
					if type(g) == "table" then
						for mk, mod in pairs(g) do
							if type(mod) == "table" then
								Tell("    " .. tostring(gk) .. "[" .. tostring(mk) .. "] sdb=" .. tostring(mod.item_sdb_id or mod.itemTypeId)
									.. " guid=" .. tostring(mod.item_guid or mod.item_id or mod.itemId) .. " slot_idx=" .. tostring(mod.slot_idx)
									.. " keys=" .. B.TableKeysText(mod));
							end
						end
					end
				end
			end
			if type(lo.items) == "table" then Tell("  loadout.items: " .. B.TableKeysText(lo.items)); end
		end
	else
		Tell("Player.GetCurrentLoadout not available.");
	end
	if Player and type(Player.GetStatusEffects) == "function" then
		local fx = Player.GetStatusEffects();
		Tell("GetStatusEffects: " .. B.TableKeysText(fx));
		if type(fx) == "table" then
			local n = 0;
			for k, v in pairs(fx) do
				n = n + 1;
				if n > 8 then break; end
				Tell("  effect " .. tostring(k) .. ": " .. B.TableKeysText(v));
			end
		end
	else
		Tell("Player.GetStatusEffects not available.");
	end
end

-- ------------------------------------------

function B.OnBuffAbilityState(args)
	if type(args) ~= "table" then return; end
	local dur = tonumber(args.state_dur_total);
	if dur == nil or dur <= 0 then return; end
	local abilityId = args.id or args.abilityId;
	if abilityId == nil then return; end
	local slotInfo, slot = B.FindSkillSlotForAbility(abilityId, args.index or args.slot);
	if not slot then return; end
	local spec = B.BuffSpecForSlot(slotInfo, abilityId);
	if not spec or not B.BuffSpecEnabled(spec) then return; end
	local now = now();
	local bt = B.buffTimers[slot];
	local same = bt and (tonumber(bt.abilityId) or bt.abilityId) == (tonumber(abilityId) or abilityId);
	-- only correct a timer that just started (or start one if the stat lookup found nothing)
	if same and (now - (bt.startedAt or now)) > 3 then return; end
	if same and bt.fromState then return; end
	B.buffTimers[slot] = {
		abilityId = abilityId,
		itemId = slotInfo and slotInfo.itemId or nil,
		duration = dur,
		endTime = now + dur,
		startedAt = now,
		spec = spec,
		fromState = true,
	};
	B.buffLastState[slot] = { abilityId = abilityId, duration = dur, state = args.state, at = now };
	B.buffServerDuration[tonumber(abilityId) or abilityId] = { abilityId = abilityId, duration = dur, at = now };
	debugLog(spec.title .. " state duration " .. string.format("%.2f", dur) .. " s in slot " .. tostring(slot));
end

local function drawBar()
	if not ready then return end
	drawAbilities()
	drawCalldown()
	drawChargeRing()
	B.DrawBuffTimers(Player.GetAbilities() or {})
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
	-- Preview tab: "Preview Foot Bar" keeps the skill slots visible even when hidden
	if IBPreviewFootWanted ~= nil and IBPreviewFootWanted() then show = true end
	for i = 1, SLOTS do frames[i]:Show(show) end
	-- hide the stock bar only while ours is showing and you are not really driving
	setStockHidden(Settings.HideStock and show and not inVehicle)
	-- the stock Charge Bar follows the same option
	setChargeBarHidden(Settings.HideStock and show and not inVehicle)
end
-- used by the "Enable Infobucket" master switch to show/hide the skill slots
IBHubUpdateSkillSlots = updateVisibility

-- ----------------------------------------------------------------------------
-- Option changes
-- ----------------------------------------------------------------------------
local function onOption(id, value)
	if OPTION_NAMES[id] then id = OPTION_NAMES[id] end
	if id == "__LOADED" then
		chargeReady.synced = true   -- saved options (incl. the charge ready sound) have been sent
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
	if id == "ChargeReadyRepeatInCombat" then
		Settings.ChargeReadyRepeatInCombat = toBool(value)
		checkChargeRepeat()
		return
	end
	if id == "ChargeReadyRepeatDelay" then
		Settings.ChargeReadyRepeatDelay = math.max(5, math.min(60, math.floor((tonumber(value) or 10) + 0.5)))
		return
	end
	if id == "ChargeReadySound" then
		if type(value) ~= "string" or (value ~= "none" and not chargeReady.sounds[value]) then
			value = "none"
		end
		local changed = Settings.ChargeReadySound ~= value
		local firstTime = not chargeReady.gotValue   -- the saved value sent while loading
		chargeReady.gotValue = true
		Settings.ChargeReadySound = value
		-- preview the picked sound once, but not for the saved value sent while loading
		if chargeReady.synced and not firstTime and changed then playChargeReadySound(value) end
		return
	end
	if Settings[id] == nil then return end
	if type(Settings[id]) == "boolean" then value = toBool(value) end
	if id == "ChargeRingColor" and type(value) == "string" and jsontotable ~= nil then
		value = jsontotable(value) or value
	end
	if (id == "BuffTimerColor" or id == "NecrosisTimerColor" or id == "PoisonTrailTimerColor")
		and type(value) == "string" and jsontotable ~= nil and string.find(value, "tint") then
		value = jsontotable(value) or value
	end
	Settings[id] = value
	debugLog("option " .. tostring(id) .. " = " .. tostring(value))
	if id == "Enabled" then updateVisibility() end
	if id == "HideStock" then updateVisibility() end
	if id == "Debug" and value then debugLog("debug log on") end
	if id == "ChargeDisplay" then requestRedraw() end   -- apply the new choice right away
	if id == "HkmReadyRed" and ready and slots[4] then drawChargeRing() end
	if id == "BuffTimerFortify" or id == "BuffTimerNecrosis" or id == "BuffTimerPoisonTrail"
		or id == "BuffTimerColor" or id == "NecrosisTimerColor" or id == "PoisonTrailTimerColor" then
		if ready then drawBar() end   -- apply countdown toggles / colors right away
	end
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
	LIB_SLASH.BindCallback({slash_list = "iab,infoactionbar", description = "InfoActionBar: /iab buff | debug: /iab cmd <text> | cvar <name> [value] | sys", func = function(args)
		local action = string.lower(tostring(args[1] or ""))
		-- /iab buff: read-only Fortify / Necrosis / Poison Trail duration diagnostics (Core Action Bar)
		if action == "buff" then B.TellBuffDiagnostics(); return end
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
	B.SubscribeGarageFeeds()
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
	B.ClearBuffTimers("exit zone")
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
	B.OnBuffAbilityUsed(args)
	requestRedraw()
end

-- ON_ABILITY_STATE: the server's own effect duration (Poison Trail state_dur_total = 14)
function ActionBarOnAbilityState(args)
	B.OnBuffAbilityState(args)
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
-- HUD Editor boxes (hide a section's outline box while its tab is off)
-- ##########################################################################
do
	-- The old General -> Show / Hide Sections duplicate checkboxes were removed
	-- during the settings audit, so we only keep HUD Editor box visibility in
	-- sync with each section's own "Show ..." checkbox.
	local SECTION_TOGGLES = {
		{section = "HealthEnabled", frames = {UI.Health.Frame}},
		{section = "AmmoEnabled", frames = {UI.Ammo.Frame}},
		{section = "EnergyEnabled", frames = {UI.Energy.Frame}},
		{section = "TargetEnabled", frames = {UI.Target.Frame}},
		{section = "ActionBarEnabled",
			frames = {Component.GetFrame("ActionBarSlot1"), Component.GetFrame("ActionBarSlot2"),
				Component.GetFrame("ActionBarSlot3"), Component.GetFrame("ActionBarSlot4"),
				Component.GetFrame("ActionBarSlot5")}},
	}
	local sectionState = {}     -- last known on/off value of each section

	local function toOnOff(value)
		return value == true or value == "true" or value == 1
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

	-- A section's own tick box changed (or was loaded)
	for _, item in ipairs(SECTION_TOGGLES) do
		local old = OnMessageOption[item.section]
		OnMessageOption[item.section] = function(message)
			if old ~= nil then old(message) end
			if item.apply ~= nil then item.apply(message) end
			sectionState[item.section] = toOnOff(message)
			updateEditorBoxes(item)
		end
	end

	local TogglesOldLoaded = OnMessageOption.__LOADED
	OnMessageOption.__LOADED = function(message)
		if TogglesOldLoaded ~= nil then TogglesOldLoaded(message) end
		for _, item in ipairs(SECTION_TOGGLES) do
			if sectionState[item.section] == nil then sectionState[item.section] = true end
			updateEditorBoxes(item)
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
	IB_FONTFB.Apply(UI.Target.Name, "Sample Target")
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

-- the Reload UI button hides while "Enable Infobucket" is off
local ReloadUiOldEnabled = OnMessageOption.InfobucketEnabled
OnMessageOption.InfobucketEnabled = function(message)
	if ReloadUiOldEnabled ~= nil then ReloadUiOldEnabled(message) end
	ReloadUiUpdate()
end




-- ##########################################################################
-- One-time settings migration responder for split InfoBucket addons
-- Reads old saved settings from infobucket.json via Component.GetSetting
-- (never deleting anything from infobucket.json) and sends them to the
-- requesting split addon via IB_MIGRATE_DATA.
-- ##########################################################################
local IB_MIGRATION_KEYS = {
	nameplates = {
		"option-checkbox:np_enabled",
		"option-listmenu:np_plate_style",
		"option-slider:np_plate_scale",
		"option-slider:np_plate_move",
		"option-slider:np_plate_alpha",
		"option-slider:np_shadow_alpha",
		"option-listmenu:np_numberhp",
		"option-listmenu:np_show_titles",
		"option-listmenu:np_show_armytag",
		"option-checkbox:np_interested_players",
		"option-checkbox:np_interested_squad",
		"option-checkbox:np_interested_vendors",
		"option-checkbox:np_hide_full_healthbars",
		"option-slider:np_corpse_fade",
		"option-listmenu:np_color_settings_name",
		"option-listmenu:np_color_settings_health_bar",
		"option-colorpicker:np_color_picker_relationship_hostile",
		"option-colorpicker:np_color_picker_relationship_neutral",
		"option-colorpicker:np_color_picker_relationship_npc",
		"option-colorpicker:np_color_picker_relationship_squad",
		"option-colorpicker:np_color_picker_relationship_friend",
		"option-colorpicker:np_color_picker_relationship_army",
		"option-colorpicker:np_color_picker_relationship_station",
		"option-slider:np_inc_vis_battleframe_stations",
		"option-slider:np_inc_vis_vendors",
		"option-slider:np_inc_vis_glider_pads",
		"option-slider:np_inc_vis_ares_items",
		"option-slider:np_inc_vis_loot",
		"option-slider:np_inc_vis_powerups",
		"option-slider:np_inc_vis_sin_imprints",
		"option-slider:np_inc_vis_arcport",
		"option-slider:np_inc_vis_garage",
		"option-checkbox:np_hide_powerups",
		"option-checkbox:np_hide_salvage",
		"option-checkbox:np_hide_common",
		"option-checkbox:np_hide_uncommon",
		"option-checkbox:np_hide_rare",
		"option-checkbox:np_hide_epic",
	},
	deployables = {
		"option-checkbox:dep_enabled",
		"option-checkbox:dep_showlist",
		"option-checkbox:dep_showhealth",
		"option-checkbox:dep_showtimer",
		"option-checkbox:dep_showtimerbar",
		"option-colorpicker:dep_timebarcolor",
		"option-colorpicker:dep_timebarwarncolor",
		"option-colorpicker:dep_timebarlowcolor",
		"option-checkbox:dep_circles",
		"option-listmenu:dep_circlestyle",
		"option-checkbox:dep_hidenames",
		"option-listmenu:dep_growdirection",
		"option-slider:dep_width",
		"option-slider:dep_maxrows",
		"framedims:deployablesinfo",
		"framescale:deployablesinfo",
	},
	thumper = {
		"option-checkbox:thumperenabled",
		"option-checkbox:thumperbackground",
		"option-slider:backgroundopacity",
		"option-checkbox:thumperdistance",
		"option-checkbox:thumperothers",
		"option-checkbox:thumpervehicle",
		"option-slider:thumpermax",
		"option-checkbox:thumpermapmarkers",
		"framedims:thumperinfo",
		"framescale:thumperinfo",
	},
	squads = {
		"option-checkbox:squadsshow",
		"option-checkbox:squadsenabled",
		"option-checkbox:squadsshownumbers",
		"option-listmenu:squadshealthtext",
		"option-checkbox:squadsshowarrows",
		"option-checkbox:squadsshowbackground",
		"option-checkbox:squadsshowself",
		"option-checkbox:squadshidestock",
		"option-listmenu:squadsinvitefriends",
		"option-listmenu:squadsinviteothers",
		"option-checkbox:squadsdebug",
		"option-textinput:squadsmenukey",
		"framedims:squadframes",
		"framescale:squadframes",
	},
}

function IB_OnMigrateRequest(args)
	if args == nil or args.section == nil then return end
	local section = tostring(args.section)
	local keys = IB_MIGRATION_KEYS[section]
	if keys == nil then return end
	local out = {}
	for _, key in ipairs(keys) do
		local v = Component.GetSetting(key)
		if v ~= nil then
			if type(v) == "string" and jsontotable ~= nil and (string.sub(key, 1, 10) == "framedims:" or string.sub(key, 1, 19) == "option-colorpicker:") then
				local parsed = jsontotable(v)
				if parsed ~= nil then v = parsed end
			end
			out[key] = v
		end
	end
	Component.GenerateEvent("IB_MIGRATE_DATA", {
		section = section,
		payload = tostring(out),
	})
end

-- ##########################################################################
-- Preview tab (ported from Core Action Bar, Dec 25, 2026)
-- Shows the foot bar, the vanilla vehicle dashboard and the vanilla turret
-- reticle while on foot. Vehicle / turret previews are drawn by the game's
-- Vehicle and Turret reticle components, which listen for MY_ABPREVIEW.
-- ##########################################################################
do
local ABP = { all = false, foot = false, vehicle = false, turret = false }
local statusFrame = Component.GetFrame("ABPreviewStatusFrame")
local statusText = Component.GetWidget("ABPreviewStatus")

local function footWanted()
	return ABP.all or ABP.foot
end
IBPreviewFootWanted = footWanted

local function applyPreview()
	local showVeh = ABP.all or ABP.vehicle
	local showTurret = ABP.all or ABP.turret
	local showFoot = footWanted()
	if IBHubUpdateSkillSlots ~= nil then IBHubUpdateSkillSlots() end
	if showFoot then
		if UI and UI.Health and UI.Health.Frame then UI.Health.Frame:Show(true) end
		if UI and UI.Ammo and UI.Ammo.Frame then UI.Ammo.Frame:Show(true) end
	elseif UI and UI.General and UI.General.UpdateVisibility then
		UI.General.UpdateVisibility()
	end
	Component.GenerateEvent("MY_ABPREVIEW", { vehicle = showVeh, turret = showTurret, foot = showFoot })
	if statusFrame and statusText then
		local parts = {}
		if showFoot then parts[#parts + 1] = "FOOT" end
		if showVeh then parts[#parts + 1] = "VEHICLE" end
		if showTurret then parts[#parts + 1] = "TURRET" end
		if #parts > 0 then
			statusText:SetText("ACTION BAR PREVIEW: " .. table.concat(parts, " + ") .. "   (/abpreview off)")
			statusFrame:Show(true)
		else
			statusFrame:Show(false)
		end
	end
end

local function toOn(v)
	return not (v == false or v == nil or v == "false" or v == 0 or v == "0")
end

InterfaceOptions.StartGroup({label = "Action Bar Previews", subtab = {"Preview"}})
InterfaceOptions.AddCheckBox({id = "ABP_ALL", label = "Preview All Action Bar Modes", default = false, subtab = {"Preview"}, tooltip = "Shows foot, Vehicle dashboard, and Turret reticle together while on foot."})
InterfaceOptions.AddCheckBox({id = "ABP_FOOT", label = "Preview Foot Bar (keep visible)", default = false, subtab = {"Preview"}, tooltip = "Keeps the skill slots visible even when hidden."})
InterfaceOptions.AddCheckBox({id = "ABP_VEHICLE", label = "Preview Vehicle Dashboard", default = false, subtab = {"Preview"}, tooltip = "Shows the vanilla ground vehicle dashboard with sample numbers while on foot."})
InterfaceOptions.AddCheckBox({id = "ABP_TURRET", label = "Preview Turret Reticle", default = false, subtab = {"Preview"}, tooltip = "Shows the vanilla turret reticle overlay while on foot."})
InterfaceOptions.StopGroup({subtab = {"Preview"}})

OnMessageOption.ABP_ALL = function(message) ABP.all = toOn(message); applyPreview() end
OnMessageOption.ABP_FOOT = function(message) ABP.foot = toOn(message); applyPreview() end
OnMessageOption.ABP_VEHICLE = function(message) ABP.vehicle = toOn(message); applyPreview() end
OnMessageOption.ABP_TURRET = function(message) ABP.turret = toOn(message); applyPreview() end

if LIB_SLASH and LIB_SLASH.BindCallback then
	LIB_SLASH.BindCallback({slash_list = "abpreview", description = "Action Bar preview: /abpreview [all|off|foot|vehicle|turret]", func = function(arg)
		local cmd = ""
		if arg ~= nil and arg[1] ~= nil then cmd = string.lower(tostring(arg[1])) end
		if cmd == "" then
			ABP.all = not ABP.all
		elseif cmd == "all" or cmd == "on" then
			ABP.all = true
		elseif cmd == "off" then
			ABP.all, ABP.foot, ABP.vehicle, ABP.turret = false, false, false, false
		elseif cmd == "vehicle" then
			ABP.vehicle = not ABP.vehicle
		elseif cmd == "turret" then
			ABP.turret = not ABP.turret
		elseif cmd == "foot" then
			ABP.foot = not ABP.foot
		end
		applyPreview()
	end})
end
end
