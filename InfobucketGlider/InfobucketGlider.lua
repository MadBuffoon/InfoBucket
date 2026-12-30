-- Infobucket Glider
-- internal version 1.0.0 | 2026-12-26 | initial internal version stamp
-- internal version 1.0.1 | 2026-12-28 | 1-second check while the glider UI is showing: hides it if Player.GetPermissions().glider is false (crash-land)
-- internal version 1.0.2 | 2026-12-28 | 1-second check also shows the glider UI when gliding starts, then flips to the hide check
-- internal version 1.0.3 | 2026-12-29 | fallback shows the glider UI after a steady descent measured from player position
-- internal version 1.0.4 | 2026-12-29 | stat boxes in their own frames, movable one by one in HUD Edit, with a live edit preview and a reset; up/down arrows on climb/sink; fallback stays off while sprinting
-- internal version 1.0.5 | 2026-12-29 | removed old leftover readout backgrounds; scalable HUD Edit boxes without name labels; rounded backgrounds with show/hide and opacity options; fixed reset
-- internal version 1.0.6 | 2026-12-29 | stat box backgrounds resize to fit their text and arrows
-- internal version 1.0.7 | 2026-12-29 | minimum widths for each stat box; climb/sink always reserves room for its arrow
-- internal version 1.0.8 | 2026-12-29 | fixed a load crash (tonumber on an empty saved setting) that stopped HUD Edit dragging for some players
--   by: MadBuffoon
--   Built with assistance from Grok Bot AI.
--
-- A standalone Pitch Ladder gliding HUD. It shows only while you are gliding
-- (or while the options preview is on) and hides when the HUD is hidden.
-- Under the ladder it shows your speed, altimeter and climb/sink rate.

require "math"
require "string"
require "lib/lib_InterfaceOptions"
require "lib/lib_Callback2"


-- Firefall's tonumber() errors when it is given nothing (nil), so check first.
local function SafeNumber(value)
	if value == nil then
		return nil
	end
	return tonumber(value)
end

-- The flight display lives on IBGMain (locked to the centre of the screen; it cannot be moved).
-- The options preview lives on IBGPreview (off to the side, while options are open).
local FRAME = Component.GetFrame("IBGMain")
local PREVIEW_FRAME = Component.GetFrame("IBGPreview")

-- Stat boxes: degrees (above the ladder), speed, altitude and climb/sink (under the ladder).
-- Each box is its own frame. InterfaceOptions.AddMovableFrame gives each one the normal
-- HUD Edit drag box, which only shows while the Interface (HUD Edit) tab is open.
-- Scroll the mouse wheel over a drag box to make that box bigger or smaller.
local STAT_BOXES = {
	{name="IBGStatDeg", backName="StDegBack", minText="+8°", maxWidth=64, dims="center-x:50%; center-y:50%-187; width:64; height:22; relative:screen"},
	{name="IBGStatSpd", backName="StSpdBack", minText="SPD 0 m/s", maxWidth=128, dims="center-x:50%-108; center-y:50%+185; width:128; height:22; relative:screen"},
	{name="IBGStatAlt", backName="StAltBack", minText="ALT 0m", maxWidth=128, dims="center-x:50%; center-y:50%+185; width:128; height:22; relative:screen"},
	{name="IBGStatVs",  backName="StVsBack", minText="0.0 m/s", reservesArrow=true, maxWidth=128, dims="center-x:50%+108; center-y:50%+185; width:128; height:22; relative:screen"},
}
for _, box in ipairs(STAT_BOXES) do
	box.frame = Component.GetFrame(box.name)
	box.back = box.frame:GetChild(box.backName)
	box.text = box.frame:GetChild((string.gsub(box.backName, "Back", "Text")))
end

-- Fit each background to its content. Only the widgets inside the frame change,
-- so the HUD Edit frame, its position and its mouse-wheel scale stay untouched.
local BOX_PADDING = 8  -- pixels on the left and on the right
local BOX_SHRINK_STEP = 6 -- keep the current width for small shrinks to avoid flicker
local ARROW_WIDTH = 12
local ARROW_GAP = 3

local function CenteredX(offset)
	offset = math.floor(offset + 0.5)
	if offset < 0 then return "50%" .. tostring(offset) end
	if offset > 0 then return "50%+" .. tostring(offset) end
	return "50%"
end

local function MeasureStatText(box, text)
	local measured = box.text:GetTextDims(text, false)
	local textWidth = type(measured) == "table" and SafeNumber(measured.width) or nil
	if textWidth and textWidth > 0 then
		-- The game measures text in screen pixels (as in the stock Bleedout UI).
		-- Convert back to the frame's own pixels; the frame's scale sizes everything together.
		local scale = SafeNumber(box.frame:GetParam("ScaleX"))
		if not scale or scale <= 0 then scale = 1 end
		textWidth = textWidth / scale
	else
		-- Fallback if the game cannot measure the text yet. Count characters, not UTF-8 bytes.
		local _, continuation = string.gsub(text, "[\128-\191]", "")
		local chars = string.len(text) - continuation
		textWidth = chars * 8
	end
	return math.ceil(textWidth)
end

local function BoxWidthFor(textWidth, arrowSpace)
	local width = textWidth + arrowSpace + BOX_PADDING * 2
	if width % 2 ~= 0 then width = width + 1 end
	return width
end

local function FitStatBox(box, text)
	if box.fitText == text then return end
	box.fitText = text

	local textWidth = MeasureStatText(box, text)
	-- Climb/sink always keeps room for its arrow, even at 0.0 when the arrow is hidden.
	local arrowSpace = box.reservesArrow and (ARROW_WIDTH + ARROW_GAP) or 0
	if not box.minWidth then
		box.minWidth = math.min(box.maxWidth, BoxWidthFor(MeasureStatText(box, box.minText), arrowSpace))
	end
	local width = math.max(box.minWidth, math.min(box.maxWidth, BoxWidthFor(textWidth, arrowSpace)))

	-- Grow right away for longer text, but ignore very small shrinks.
	if box.fitWidth and width < box.fitWidth and box.fitWidth - width <= BOX_SHRINK_STEP then
		width = box.fitWidth
	end

	if box.fitWidth ~= width or (box.reservesArrow and box.fitTextWidth ~= textWidth) then
		if box.fitWidth ~= width then
			box.back:SetDims("center-x:50%; center-y:50%; width:" .. width .. "; height:22")
			box.fitWidth = width
		end
		if box.reservesArrow then
			local start = -(textWidth + arrowSpace) / 2
			local arrowDims = "center-x:" .. CenteredX(start + ARROW_WIDTH / 2) .. "; center-y:50%; width:12; height:12"
			box.up:SetDims(arrowDims)
			box.down:SetDims(arrowDims)
			box.text:SetDims("center-x:" .. CenteredX(start + arrowSpace + textWidth / 2) .. "; center-y:50%; width:" .. (textWidth + 2) .. "; height:22")
		else
			box.text:SetDims("center-x:50%; center-y:50%; width:" .. width .. "; height:22")
		end
		box.fitTextWidth = textWidth
	end
end

local showBoxBackgrounds = true
local boxBackgroundOpacity = 45 -- percent; 45 matches the original dark background

-- Only the dark backgrounds change. The text and the blue HUD Edit outlines stay as they are.
local function ApplyBoxBackgrounds()
	for _, box in ipairs(STAT_BOXES) do
		box.back:SetParam("alpha", boxBackgroundOpacity / 100)
		box.back:Show(showBoxBackgrounds)
	end
end
local stat = {
	degFrame = STAT_BOXES[1].frame, spdFrame = STAT_BOXES[2].frame,
	altFrame = STAT_BOXES[3].frame, vsFrame = STAT_BOXES[4].frame,
}
stat.degText = stat.degFrame:GetChild("StDegText")
stat.spdText = stat.spdFrame:GetChild("StSpdText")
stat.altText = stat.altFrame:GetChild("StAltText")
stat.vsText = stat.vsFrame:GetChild("StVsText")
stat.vsUp = stat.vsFrame:GetChild("StVsUp")
stat.vsDown = stat.vsFrame:GetChild("StVsDown")
STAT_BOXES[4].up = stat.vsUp
STAT_BOXES[4].down = stat.vsDown
local editPreview = false -- true while the Interface (HUD Edit) tab is open
local ResetStatBoxes -- defined further down
local sampleStats = false -- true while the edit preview shows sample numbers (not gliding)

-- Sample numbers shown in the edit preview while you are not gliding.
local SAMPLE_SPEED = 24    -- m/s
local SAMPLE_CLIMB = -3.2  -- m/s, sinking, so the down arrow shows

-- Arrow colours by glide level (same colours Glider Graphical used for its side markers).
local MARKER_COLORS = {
	STALL = {tint = "FF0000", alpha = 1},
	WARN  = {tint = "E1C800", alpha = 1},
	GLIDE = {tint = "0055ff", alpha = 1},
	GLIDEFASTER = {tint = "0055ff", alpha = 1},
	FALL  = {tint = "0055ff", alpha = 1},
	GLOW = {
		STALL = {tint = "FF0000", alpha = 1},
		WARN  = {tint = "E1C800", alpha = 1},
		GLIDE = {tint = "0055ff", alpha = 1},
		GLIDEFASTER = {tint = "0055ff", alpha = 1},
		FALL  = {tint = "0055ff", alpha = 1},
	},
}

-- Options (changed by the Interface Options panel).
local enabled, glow, preview, previewAngle = true, false, false, 0
local settingsVisible, gliding, hudVisible = false, false, true
local widgets, lastLevel
local displayShown = false -- true only after the display was actually shown
local MOVE_TIME = 0.05 -- seconds the ladder strip takes to slide to a new pitch

-- Pitch Ladder (scrolling): +90 (nose up) .. -90 (nose down), 4 px per degree.
-- The arrows stay fixed at the middle of a 340 px tall clipped window; the 800 px strip
-- (0 degree line at y=400) slides so the rung for the current pitch sits between the arrows.
local LADDER_RANGE = 90
local LADDER_PX_PER_DEG = 4.0
local LADDER_WINDOW_CENTER_Y = 170
local LADDER_STRIP_ZERO_Y = 400
local LADDER_STRIP_HEIGHT = 800
local LADDER_STRIP_WIDTH = 472
local LADDER_LEVEL_TINT = "#66FF99"
local DEGREE_SIGN = "°"
local lastPitch

-- Pitch Ladder Gap slider: the XML is laid out with a 192 px centre gap (width 472 = 280 + 192).
-- The left half stays put; every right-half piece moves by (gap - 192), and the ladder,
-- window and strip grow to width = 280 + gap so the gap stays centred on the reticle.
local LADDER_BASE_GAP = 192
local LADDER_SIDE_SPAN = 280
local ladderGap = 384
local lastStripTop = -230
local LADDER_RIGHT_PARTS = {
	{"LdBackRP90", "strip", 331, "top:38; width:56; height:4"},
	{"LdRungRP90", "strip", 332, "top:39; width:54; height:2"},
	{"LdTextRP90", "strip", 390, "center-y:40; width:34; height:16"},
	{"LdBackRP85", "strip", 331, "top:58; width:34; height:4"},
	{"LdRungRP85", "strip", 332, "top:59; width:32; height:2"},
	{"LdBackRP80", "strip", 331, "top:78; width:56; height:4"},
	{"LdRungRP80", "strip", 332, "top:79; width:54; height:2"},
	{"LdTextRP80", "strip", 390, "center-y:80; width:34; height:16"},
	{"LdBackRP75", "strip", 331, "top:98; width:34; height:4"},
	{"LdRungRP75", "strip", 332, "top:99; width:32; height:2"},
	{"LdBackRP70", "strip", 331, "top:118; width:56; height:4"},
	{"LdRungRP70", "strip", 332, "top:119; width:54; height:2"},
	{"LdTextRP70", "strip", 390, "center-y:120; width:34; height:16"},
	{"LdBackRP65", "strip", 331, "top:138; width:34; height:4"},
	{"LdRungRP65", "strip", 332, "top:139; width:32; height:2"},
	{"LdBackRP60", "strip", 331, "top:158; width:56; height:4"},
	{"LdRungRP60", "strip", 332, "top:159; width:54; height:2"},
	{"LdTextRP60", "strip", 390, "center-y:160; width:34; height:16"},
	{"LdBackRP55", "strip", 331, "top:178; width:34; height:4"},
	{"LdRungRP55", "strip", 332, "top:179; width:32; height:2"},
	{"LdBackRP50", "strip", 331, "top:198; width:56; height:4"},
	{"LdRungRP50", "strip", 332, "top:199; width:54; height:2"},
	{"LdTextRP50", "strip", 390, "center-y:200; width:34; height:16"},
	{"LdBackRP45", "strip", 331, "top:218; width:34; height:4"},
	{"LdRungRP45", "strip", 332, "top:219; width:32; height:2"},
	{"LdBackRP40", "strip", 331, "top:238; width:56; height:4"},
	{"LdRungRP40", "strip", 332, "top:239; width:54; height:2"},
	{"LdTextRP40", "strip", 390, "center-y:240; width:34; height:16"},
	{"LdBackRP35", "strip", 331, "top:258; width:34; height:4"},
	{"LdRungRP35", "strip", 332, "top:259; width:32; height:2"},
	{"LdBackRP30", "strip", 331, "top:278; width:56; height:4"},
	{"LdRungRP30", "strip", 332, "top:279; width:54; height:2"},
	{"LdTextRP30", "strip", 390, "center-y:280; width:34; height:16"},
	{"LdBackRP25", "strip", 331, "top:298; width:34; height:4"},
	{"LdRungRP25", "strip", 332, "top:299; width:32; height:2"},
	{"LdBackRP20", "strip", 331, "top:318; width:56; height:4"},
	{"LdRungRP20", "strip", 332, "top:319; width:54; height:2"},
	{"LdTextRP20", "strip", 390, "center-y:320; width:34; height:16"},
	{"LdBackRP15", "strip", 331, "top:338; width:34; height:4"},
	{"LdRungRP15", "strip", 332, "top:339; width:32; height:2"},
	{"LdBackRP10", "strip", 331, "top:358; width:56; height:4"},
	{"LdRungRP10", "strip", 332, "top:359; width:54; height:2"},
	{"LdTextRP10", "strip", 390, "center-y:360; width:34; height:16"},
	{"LdBackRP5", "strip", 331, "top:378; width:34; height:4"},
	{"LdRungRP5", "strip", 332, "top:379; width:32; height:2"},
	{"LdBackRM5", "strip", 331, "top:418; width:34; height:4"},
	{"LdRungRM5", "strip", 332, "top:419; width:32; height:2"},
	{"LdBackRM10", "strip", 331, "top:438; width:56; height:4"},
	{"LdRungRM10", "strip", 332, "top:439; width:54; height:2"},
	{"LdTextRM10", "strip", 390, "center-y:440; width:34; height:16"},
	{"LdBackRM15", "strip", 331, "top:458; width:34; height:4"},
	{"LdRungRM15", "strip", 332, "top:459; width:32; height:2"},
	{"LdBackRM20", "strip", 331, "top:478; width:56; height:4"},
	{"LdRungRM20", "strip", 332, "top:479; width:54; height:2"},
	{"LdTextRM20", "strip", 390, "center-y:480; width:34; height:16"},
	{"LdBackRM25", "strip", 331, "top:498; width:34; height:4"},
	{"LdRungRM25", "strip", 332, "top:499; width:32; height:2"},
	{"LdBackRM30", "strip", 331, "top:518; width:56; height:4"},
	{"LdRungRM30", "strip", 332, "top:519; width:54; height:2"},
	{"LdTextRM30", "strip", 390, "center-y:520; width:34; height:16"},
	{"LdBackRM35", "strip", 331, "top:538; width:34; height:4"},
	{"LdRungRM35", "strip", 332, "top:539; width:32; height:2"},
	{"LdBackRM40", "strip", 331, "top:558; width:56; height:4"},
	{"LdRungRM40", "strip", 332, "top:559; width:54; height:2"},
	{"LdTextRM40", "strip", 390, "center-y:560; width:34; height:16"},
	{"LdBackRM45", "strip", 331, "top:578; width:34; height:4"},
	{"LdRungRM45", "strip", 332, "top:579; width:32; height:2"},
	{"LdBackRM50", "strip", 331, "top:598; width:56; height:4"},
	{"LdRungRM50", "strip", 332, "top:599; width:54; height:2"},
	{"LdTextRM50", "strip", 390, "center-y:600; width:34; height:16"},
	{"LdBackRM55", "strip", 331, "top:618; width:34; height:4"},
	{"LdRungRM55", "strip", 332, "top:619; width:32; height:2"},
	{"LdBackRM60", "strip", 331, "top:638; width:56; height:4"},
	{"LdRungRM60", "strip", 332, "top:639; width:54; height:2"},
	{"LdTextRM60", "strip", 390, "center-y:640; width:34; height:16"},
	{"LdBackRM65", "strip", 331, "top:658; width:34; height:4"},
	{"LdRungRM65", "strip", 332, "top:659; width:32; height:2"},
	{"LdBackRM70", "strip", 331, "top:678; width:56; height:4"},
	{"LdRungRM70", "strip", 332, "top:679; width:54; height:2"},
	{"LdTextRM70", "strip", 390, "center-y:680; width:34; height:16"},
	{"LdBackRM75", "strip", 331, "top:698; width:34; height:4"},
	{"LdRungRM75", "strip", 332, "top:699; width:32; height:2"},
	{"LdBackRM80", "strip", 331, "top:718; width:56; height:4"},
	{"LdRungRM80", "strip", 332, "top:719; width:54; height:2"},
	{"LdTextRM80", "strip", 390, "center-y:720; width:34; height:16"},
	{"LdBackRM85", "strip", 331, "top:738; width:34; height:4"},
	{"LdRungRM85", "strip", 332, "top:739; width:32; height:2"},
	{"LdBackRM90", "strip", 331, "top:758; width:56; height:4"},
	{"LdRungRM90", "strip", 332, "top:759; width:54; height:2"},
	{"LdTextRM90", "strip", 390, "center-y:760; width:34; height:16"},
	{"LdBackR0", "strip", 331, "top:397.5; width:82; height:5"},
	{"LdZeroR", "strip", 332, "top:398.5; width:80; height:3"},
	{"LdTextR0", "strip", 434, "center-y:400; width:20; height:16"},
	{"LdMarkerRight", "ladder", 454, "center-y:198; width:16; height:14"},
}

local showMinorLines = true
local showAltimeter = true
local altimeterZero = 402
local lastAltText
local showSpeed = true
local showClimb = true
local lastSpdText, lastVsText, lastVsColor
-- Motion samples for speed and climb/sink (from Player.GetPosition over time).
local motionLast, motionTime, motionH, motionV
local MOTION_SMOOTH = 0.25
local MOTION_MAX_SPEED = 200
local MOTION_MAX_DT = 1.0

local ApplyLadderGap
local ApplyMinorLines

local function Tint(color)
	return "#" .. color.tint
end

local function GlowTint(color)
	return string.format("#%02X%s", math.floor(color.alpha * 255 + 0.5), color.tint)
end

-- Colours one arrow for the current glide level (and adds its glow if Enable Glow is on).
local function Paint(widget, colors, level)
	local color = colors[level]
	widget:SetParam("alpha", color.alpha)
	widget:SetParam("tint", Tint(color))
	widget:SetParam("glow", glow and GlowTint(colors.GLOW[level]) or 0)
end

-- Builds the ladder inside the flight frame, or inside the preview frame.
local function CreateWidgets(showingPreview)
	local root = Component.CreateWidget("IBGStatus", showingPreview and PREVIEW_FRAME or FRAME)
	local ladder = root:GetChild("IBGLadder")
	widgets = {
		root = root, preview = showingPreview, ladder = ladder,
		ladderLeft = ladder:GetChild("LdMarkerLeft"),
		ladderRight = ladder:GetChild("LdMarkerRight"),
		ladderReadout = stat.degText,
		altText = stat.altText,
		spdText = stat.spdText,
		vsText = stat.vsText,
	}
	local window = ladder:GetChild("LdWindow")
	local strip = window and window:GetChild("LdStrip")
	if strip then
		widgets.ladderStrip = strip
		widgets.ladderZeroL = strip:GetChild("LdZeroL")
		widgets.ladderZeroR = strip:GetChild("LdZeroR")
			-- Rung labels: also set their text from Lua (same SetText the readout uses), in case the key is not shown.
			for deg = -LADDER_RANGE, LADDER_RANGE, 10 do
				local tag = deg > 0 and ("P" .. deg) or (deg < 0 and ("M" .. -deg) or "0")
				local text = deg == 0 and ("0" .. DEGREE_SIGN) or ((deg > 0 and "+" or "-") .. math.abs(deg) .. DEGREE_SIGN)
				for _, side in ipairs({"L", "R"}) do
					local label = strip:GetChild("LdText" .. side .. tag)
					if label then label:SetText(text) end
				end
			end
	end
	ladder:Show(true)
	lastPitch = nil
	lastStripTop = -230
	ApplyLadderGap(ladderGap)
	ApplyMinorLines(showMinorLines)
end

local function FormatDegrees(pitchDeg)
	local whole = math.floor(math.abs(pitchDeg) + 0.5)
	if whole == 0 then return "0" .. DEGREE_SIGN end
	if pitchDeg > 0 then return "+" .. whole .. DEGREE_SIGN end
	return "-" .. whole .. DEGREE_SIGN
end

-- pitchDeg: positive = nose up (ladder scrolls down, 0 line drops below the arrows),
-- negative = nose down (ladder scrolls up, 0 line rises above the arrows).
local function UpdateLadder(pitchDeg, level, force)
	if not widgets or not widgets.ladder or not widgets.ladderStrip then return end
	local shown = math.max(-LADDER_RANGE, math.min(LADDER_RANGE, pitchDeg))
	local rounded = math.floor(pitchDeg * 10 + 0.5) / 10
	if not force and lastPitch == rounded and lastLevel == level then return end
	local stripTop = LADDER_WINDOW_CENTER_Y - LADDER_STRIP_ZERO_Y + shown * LADDER_PX_PER_DEG
	-- All four values are set, so left/width/height can never drift or collapse.
	local dims = string.format("left:0; top:%.2f; width:%d; height:%d", stripTop, LADDER_STRIP_WIDTH, LADDER_STRIP_HEIGHT)
	lastStripTop = stripTop
	widgets.ladderStrip:MoveTo(dims, MOVE_TIME)
	Paint(widgets.ladderLeft, MARKER_COLORS, level)
	Paint(widgets.ladderRight, MARKER_COLORS, level)
	-- The 0 degree horizon line is always green; it glows green whenever Enable Glow is on.
	widgets.ladderZeroL:SetParam("tint", LADDER_LEVEL_TINT)
	widgets.ladderZeroR:SetParam("tint", LADDER_LEVEL_TINT)
	widgets.ladderZeroL:SetParam("glow", glow and "#FF66FF99" or 0)
	widgets.ladderZeroR:SetParam("glow", glow and "#FF66FF99" or 0)
	local degrees = FormatDegrees(pitchDeg)
	widgets.ladderReadout:SetText(degrees)
	widgets.ladderReadout:SetTextColor("#FFFFFFFF")
	FitStatBox(STAT_BOXES[1], degrees)
	lastPitch = rounded
end

ApplyLadderGap = function(gap)
	gap = SafeNumber(gap) or 384
	gap = math.max(32, math.min(640, gap))
	ladderGap = gap
	if not widgets or not widgets.ladder or not widgets.ladderStrip then return end
	local delta = gap - LADDER_BASE_GAP
	local width = LADDER_SIDE_SPAN + gap
	LADDER_STRIP_WIDTH = width
	widgets.ladder:SetDims("center-x:50%; center-y:50%-14; width:" .. width .. "; height:368")
	local window = widgets.ladder:GetChild("LdWindow")
	if window then window:SetDims("left:0; top:28; width:" .. width .. "; height:340") end
	local strip = widgets.ladderStrip
	-- Keep the strip's current scroll position (top) while changing its width.
	local top = lastStripTop
	strip:SetDims(string.format("left:0; top:%.2f; width:%d; height:%d", top, width, LADDER_STRIP_HEIGHT))
	for _, part in ipairs(LADDER_RIGHT_PARTS) do
		local parent = part[2] == "ladder" and widgets.ladder or strip
		local w = parent:GetChild(part[1])
		if w then w:SetDims("left:" .. (part[3] + delta) .. "; " .. part[4]) end
	end
end

ApplyMinorLines = function(show)
	showMinorLines = show ~= false
	if not widgets or not widgets.ladderStrip then return end
	local strip = widgets.ladderStrip
	for deg = 5, 85, 10 do
		for _, tag in ipairs({"P" .. deg, "M" .. deg}) do
			for _, prefix in ipairs({"LdBackL", "LdBackR", "LdRungL", "LdRungR"}) do
				local w = strip:GetChild(prefix .. tag)
				if w then w:Show(showMinorLines) end
			end
		end
	end
end

-- Altimeter: world height (Player.GetPosition().z, in meters). ARES-35 has no ground-height API,
-- so this is not height above the ground.
local function UpdateAltimeter()
	if not widgets or not widgets.altText then return end
	if not showAltimeter and not editPreview then return end
	local pos = Player.GetPosition()
	local z = type(pos) == "table" and SafeNumber(pos.z) or nil
	if not z then return end
	-- Subtract the Altimeter Zero height (sea level is about z = 402 in Coral Forest).
	z = z - altimeterZero
	local whole
	if z >= 0 then whole = math.floor(z + 0.5) else whole = -math.floor(-z + 0.5) end
	if whole == 0 then whole = 0 end
	local text = "ALT " .. whole .. "m"
	if text ~= lastAltText then
		widgets.altText:SetText(text)
		widgets.altText:SetTextColor("#FFFFFFFF")
		lastAltText = text
		FitStatBox(STAT_BOXES[3], text)
	end
end

local function RoundWhole(v)
	if v >= 0 then return math.floor(v + 0.5) end
	return -math.floor(-v + 0.5)
end

-- Samples position once per refresh and updates smoothed horizontal speed and vertical speed.
local function UpdateMotion()
	local pos = Player.GetPosition()
	if type(pos) ~= "table" then return end
	local px, py, pz = SafeNumber(pos.x), SafeNumber(pos.y), SafeNumber(pos.z)
	if not px or not py or not pz then return end
	local now = System.GetClientTime()
	if motionLast and motionTime then
		local dt = System.GetElapsedTime(motionTime)
		if dt and dt > 0 then
			local dx, dy, dz = px - motionLast.x, py - motionLast.y, pz - motionLast.z
			local h = math.sqrt(dx * dx + dy * dy) / dt
			local v = dz / dt
			local jump = math.sqrt(dx * dx + dy * dy + dz * dz) / dt
			if dt > MOTION_MAX_DT or jump > MOTION_MAX_SPEED then
				-- Long pause or teleport: start again from here, keep the last shown values.
				motionH, motionV = nil, nil
			elseif motionH then
				motionH = motionH + (h - motionH) * MOTION_SMOOTH
				motionV = motionV + (v - motionV) * MOTION_SMOOTH
			else
				motionH, motionV = h, v
			end
			motionLast, motionTime = {x=px, y=py, z=pz}, now
		end
	else
		motionLast, motionTime = {x=px, y=py, z=pz}, now
	end
end

local function UpdateSpeed()
	if not widgets or not widgets.spdText then return end
	local speed = motionH
	if sampleStats then speed = SAMPLE_SPEED end -- edit preview on the ground
	if (not showSpeed and not editPreview) or not speed then return end
	local text = "SPD " .. RoundWhole(speed) .. " m/s"
	if text ~= lastSpdText then
		widgets.spdText:SetText(text)
		widgets.spdText:SetTextColor("#FFFFFFFF")
		lastSpdText = text
		FitStatBox(STAT_BOXES[2], text)
	end
end

local function UpdateClimb()
	if not widgets or not widgets.vsText then return end
	local v = motionV
	if sampleStats then v = SAMPLE_CLIMB end -- edit preview on the ground
	if (not showClimb and not editPreview) or not v then return end
	if math.abs(v) < 0.05 then v = 0 end
	-- Up arrow while gaining height (green), down arrow while losing height (coral), no arrow at 0.
	local text, color, arrow
	if v > 0 then
		text, color, arrow = string.format("%.1f m/s", v), "#FF66FF99", "up"
	elseif v < 0 then
		text, color, arrow = string.format("%.1f m/s", -v), "#FFFF7A59", "down"
	else
		text, color, arrow = "0.0 m/s", "#FFFFFFFF", "none"
	end
	if stat.vsUp then
		stat.vsUp:Show(arrow == "up")
		if arrow == "up" then stat.vsUp:SetParam("tint", "#66FF99") end
	end
	if stat.vsDown then
		stat.vsDown:Show(arrow == "down")
		if arrow == "down" then stat.vsDown:SetParam("tint", "#FF7A59") end
	end
	if text ~= lastVsText then
		widgets.vsText:SetText(text)
		lastVsText = text
		FitStatBox(STAT_BOXES[4], text)
	end
	if color ~= lastVsColor then
		widgets.vsText:SetTextColor(color)
		lastVsColor = color
	end
end

-- Shows or hides the four stat box frames. A box that is turned off in the options
-- still shows in the edit preview, so it can be placed.
local function ShowStatBoxes(show)
	stat.degFrame:Show(show)
	stat.spdFrame:Show(show and (showSpeed or editPreview))
	stat.altFrame:Show(show and (showAltimeter or editPreview))
	stat.vsFrame:Show(show and (showClimb or editPreview))
	ApplyBoxBackgrounds()
end

local function HideDisplay()
	motionLast, motionTime, motionH, motionV = nil, nil, nil, nil
	if widgets then widgets.root:Show(false) end
	ShowStatBoxes(false)
	displayShown = false
	lastLevel = nil
end

-- Glide level from the old 0..100 glide angle (used only to colour the arrows).
local function GetLevel(angle)
	if angle <= 19 then return "STALL" end
	if angle <= 24 then return "WARN" end
	if angle <= 50 then return "GLIDE" end
	if angle <= 65 then return "GLIDEFASTER" end
	return "FALL"
end

local function RefreshDisplay(force)
	-- The old side preview frame is no longer used: while the Interface (HUD Edit) tab is open,
	-- the real glider UI is shown in the middle of the screen instead, with live numbers while
	-- gliding or sample numbers on the ground.
	local showingPreview = false
	editPreview = settingsVisible and enabled
	sampleStats = editPreview and not gliding
	-- Hidden when turned off, or (outside the edit preview) when not gliding or the HUD is hidden.
	if not enabled or (not editPreview and (not gliding or not hudVisible)) then
		HideDisplay()
		return
	end

	local angle = previewAngle
	local pitchDeg
	if not sampleStats then
		local pitch = SafeNumber((Player.GetAim()))
		if not pitch then return end
		pitchDeg = math.deg(pitch)
		angle = math.max(0, math.min(100, -pitchDeg * 6.25))
	else
		-- Preview angle is now real pitch degrees: -90 (nose down) .. 0 (level) .. +90 (nose up).
		pitchDeg = previewAngle
		angle = math.max(0, math.min(100, -pitchDeg * 6.25))
	end
	local level = GetLevel(angle)

	-- Rebuild if we switched between the flight frame and the preview frame.
	if widgets and widgets.preview ~= showingPreview then
		Component.RemoveWidget(widgets.root)
		widgets = nil
	end
	if not widgets then
		CreateWidgets(showingPreview)
		log("Infobucket Glider: " .. (showingPreview and "preview" or "flight display"))
	end
	widgets.root:Show(true)
	ShowStatBoxes(true)
	displayShown = true

	UpdateLadder(pitchDeg, level, force)
	UpdateAltimeter()
	UpdateMotion()
	UpdateSpeed()
	UpdateClimb()
	lastLevel = level
end

-- Refreshes 30 times a second while gliding.
local update = Callback2.Create()
update:Bind(function()
	RefreshDisplay()
	if enabled and gliding and hudVisible then update:Reschedule(1/30) end
end)

-- 1-second auto-check. A single timer switches between two states:
--   "wait" = the flight display is not showing; keep checking until the player is gliding
--            and the display is actually on.
--   "show" = the flight display is showing; keep checking and hide it when the player stops
--            gliding (a crash-land can skip the ON_PLAYER_GLIDE "stopped" event).
-- Both states use Player.GetPermissions().glider, which is true while gliding (same check
-- the stock glider HUD and GliderGraphical used).
local watch = Callback2.Create()
local watchState = "wait"

local function UpdateWatchState()
	-- The options preview also counts while gliding, so the hide check still runs during preview.
	if enabled and gliding and hudVisible and displayShown then
		watchState = "show"
	else
		watchState = "wait"
	end
end

-- Fallback when the normal gliding check does not report a glide.
-- ARES-35 has no velocity API, so measure the change in Player.GetPosition() once a second.
-- These thresholds are estimates; normal glide events and the permission check still take priority.
local glideSource = nil -- "event", "permission" or "fallback": what showed the flight display
local fb = {count=0, misses=0, jumpWait=0, cooldown=0}
local FB_MIN_SINK = 1.0       -- m/s: ignore level ground and very gentle downhill movement
local FB_MAX_SINK = 25.0      -- m/s: faster descent is treated as freefall
local FB_MIN_FORWARD = 8.0    -- m/s: a glider keeps moving forward
local FB_MAX_ACCEL = 6.0      -- m/s gained per second: freefall speeds up by about 9.8
local FB_SHOW_SAMPLES = 3     -- consecutive glide-like seconds needed to show
local FB_HIDE_SAMPLES = 2     -- consecutive non-gliding seconds needed to hide
local sprinting = false       -- true while the sprint key is active (ON_MOVEMENT_MODIFIER)

local function ResetFallback()
	fb.last, fb.time, fb.prevSink = nil, nil, nil
	fb.count, fb.misses, fb.jumpWait = 0, 0, 0
end

-- Saves the current position as the starting point for the next measurement.
local function ReadFallbackPosition()
	local pos = Player.GetPosition()
	if type(pos) ~= "table" then return nil end
	if type(pos.x) ~= "number" or type(pos.y) ~= "number" or type(pos.z) ~= "number" then return nil end
	return {x=pos.x, y=pos.y, z=pos.z}
end

local function SaveFallbackPosition(pos)
	if pos then
		fb.last, fb.time = pos, System.GetClientTime()
	else
		fb.last, fb.time = nil, nil
	end
end

-- Returns true if this sample can start a fallback glide, and true if it can keep one showing.
local function CheckFallback()
	local pos = ReadFallbackPosition()
	local last, lastTime = fb.last, fb.time
	SaveFallbackPosition(pos)
	if not pos or not last or not lastTime then
		fb.prevSink = nil
		return false, false
	end
	local dt = System.GetElapsedTime(lastTime)
	if not dt or dt <= 0 then
		fb.prevSink = nil
		return false, false
	end
	local dx, dy, dz = pos.x-last.x, pos.y-last.y, pos.z-last.z
	local forward = math.sqrt(dx*dx + dy*dy) / dt
	local speed = math.sqrt(dx*dx + dy*dy + dz*dz) / dt
	if dt > 2.5 or speed > 200 then
		-- A long pause or a teleport: start measuring again.
		ResetFallback()
		SaveFallbackPosition(pos)
		return false, false
	end

	local sink = -dz / dt
	local previous = fb.prevSink
	fb.prevSink = sink
	local speedingUp = previous ~= nil and (sink - math.max(previous, 0)) / dt > FB_MAX_ACCEL

	-- Rising usually means a jump, jump jets or a glider pad launch. Do not start the
	-- fallback during the rise or on the following sample.
	local justJumped = false
	if dz / dt > 1.0 then
		fb.jumpWait = 1
		justJumped = true
	elseif fb.jumpWait > 0 then
		fb.jumpWait = fb.jumpWait - 1
		justJumped = true
	end

	if Player.IsInVehicle and Player.IsInVehicle() then return false, false end

	-- On foot: sprinting means the player is running on the ground, not gliding.
	-- The descent fallback must not turn the glider UI on (or keep it on) while sprinting.
	-- Walking is not blocked here: the fallback already needs at least 8 m/s forward.
	if sprinting then return false, false end

	local canStart = sink >= FB_MIN_SINK and sink <= FB_MAX_SINK
		and forward >= FB_MIN_FORWARD and forward >= sink
		and not speedingUp and not justJumped
	-- Once showing, allow a slightly wider range so small changes do not make the HUD flicker.
	local canKeep = sink >= 0.5 and sink <= 30.0 and forward >= 5.0
		and forward >= sink * 0.5 and not speedingUp
	return canStart, canKeep
end

local function StopGlideDisplay()
	gliding = false
	glideSource = nil
	fb.count, fb.misses = 0, 0
	update:Cancel()
	RefreshDisplay(true) -- hides the flight display (the options preview is not affected)
end

watch:Bind(function()
	-- No checks while the addon is disabled or the game HUD is hidden.
	if not (enabled and hudVisible) then return end
	UpdateWatchState()
	local perms = Player.GetPermissions()
	local state = nil
	if type(perms) == "table" then state = perms.glider end
	local permissionGliding = state == true or state == 1
	local permissionStopped = state == false or state == 0

	-- If the normal check catches up, hand a fallback display over to the normal rules.
	if glideSource == "fallback" and permissionGliding then
		glideSource = "permission"
		ResetFallback()
	end
	local coolingDown = fb.cooldown > 0
	if coolingDown then fb.cooldown = fb.cooldown - 1 end

	if glideSource == "fallback" then
		-- The permission check already did not report this glide, so use movement to decide when to hide.
		local _, canKeep = CheckFallback()
		if canKeep then
			fb.misses = 0
		else
			fb.misses = fb.misses + 1
		end
		if fb.misses >= FB_HIDE_SAMPLES then
			StopGlideDisplay()
		elseif not displayShown and canKeep then
			RefreshDisplay(true) -- retry if the display could not be shown yet
		end
	elseif watchState == "show" then
		if permissionStopped then
			StopGlideDisplay()
			-- Start a fresh movement measurement in case the fallback is needed later.
			ResetFallback()
			SaveFallbackPosition(ReadFallbackPosition())
		end
	else
		if permissionGliding then
			gliding = true
			glideSource = "permission"
			ResetFallback()
			RefreshDisplay(true) -- normal show path
			if not update:Pending() then update:Schedule(1/30) end
		else
			if gliding and permissionStopped then
				-- A glide event arrived but the display never appeared, and gliding has already ended.
				StopGlideDisplay()
			end
			local canStart = CheckFallback()
			if canStart and not coolingDown and not gliding then
				fb.count = fb.count + 1
			else
				fb.count = 0
			end
			if fb.count >= FB_SHOW_SAMPLES then
				gliding = true
				glideSource = "fallback"
				fb.misses = 0
				RefreshDisplay(true) -- normal show path
				if not update:Pending() then update:Schedule(1/30) end
			end
		end
	end

	-- Keep the edit preview up to date (for example the live altitude) while HUD Edit is open.
	if settingsVisible then RefreshDisplay() end

	-- Stay in "wait" until the display is on; once it is on, check for the end of gliding.
	UpdateWatchState()
	watch:Cancel()
	watch:Schedule(1)
end)

local function RefreshTracking()
	update:Cancel()
	watch:Cancel()
	if not (enabled and hudVisible) then
		ResetFallback()
		if glideSource == "fallback" then
			-- Measure again when the addon or HUD comes back.
			gliding = false
			glideSource = nil
		end
	end
	RefreshDisplay(true)
	UpdateWatchState()
	if enabled and gliding and hudVisible then
		update:Schedule(1/30)
	end
	if enabled and hudVisible then
		if not fb.last then SaveFallbackPosition(ReadFallbackPosition()) end
		watch:Schedule(1)
	end
end

local function ApplyOption(id, value)
	if id == "IBG_ENABLED" then
		enabled = value ~= false
	elseif id == "IBG_GLOW" then
		glow = value == true
	elseif id == "IBG_PREVIEW" then
		preview = value == true
	elseif id == "IBG_PREVIEW_ANGLE" then
		previewAngle = SafeNumber(value) or 0
	elseif id == "IBG_GAP" then
		ApplyLadderGap(value)
	elseif id == "IBG_MINOR" then
		ApplyMinorLines(value)
	elseif id == "IBG_ALT" then
		showAltimeter = value ~= false
	elseif id == "IBG_ALT_ZERO" then
		altimeterZero = SafeNumber(value) or 402
		lastAltText = nil
	elseif id == "IBG_SPEED" then
		showSpeed = value ~= false
	elseif id == "IBG_VS" then
		showClimb = value ~= false
	elseif id == "IBG_BOX_BACKGROUNDS" then
		showBoxBackgrounds = value ~= false
		ApplyBoxBackgrounds()
	elseif id == "IBG_BOX_OPACITY" then
		boxBackgroundOpacity = math.max(0, math.min(100, SafeNumber(value) or 45))
		ApplyBoxBackgrounds()
	elseif id == "__DISPLAY" then
		settingsVisible = value
	elseif id == "IBG_RESET_STATS" then
		if value == true then
			ResetStatBoxes()
			-- Changing a frame's dimensions can put its size back to 100%. Keep the size chosen in HUD Edit.
			for _, box in ipairs(STAT_BOXES) do
				local saved = SafeNumber(Component.GetSetting("FrameScale:" .. box.name))
				local scale = (saved and saved > 0) and (saved / 100) or 1
				box.frame:SetParam("ScaleX", scale)
				box.frame:SetParam("ScaleY", scale)
			end
		end
	elseif id == "__DEFAULT" then
		-- The Default button in the Interface tab resets movable frames; do the same here.
		ResetStatBoxes()
	end
	RefreshTracking()
end

function OnComponentLoad()
	-- One-time update: the three lower HUD Edit frames are wider now.
	-- Boxes saved against the left or right side keep the same centre.
	if not Component.GetSetting("IBG_FitWidthLayout") then
		local previousWidths = {IBGStatSpd=104, IBGStatAlt=96, IBGStatVs=104}
		local screenWidth = Component.GetScreenSize(true)
		if screenWidth and screenWidth > 0 then
			for _, box in ipairs(STAT_BOXES) do
				local previous = previousWidths[box.name]
				local key = "FrameDims:" .. box.name
				local saved = Component.GetSetting(key)
				if previous and type(saved) == "table" and SafeNumber(saved.Xpct) and (saved.Xbound == "left" or saved.Xbound == "right") then
					local scale = SafeNumber(Component.GetSetting("FrameScale:" .. box.name)) or 100
					local shift = (box.maxWidth - previous) * (scale / 100) / 2
					Component.SaveSetting(key, {
						Xbound=saved.Xbound, Xpct=SafeNumber(saved.Xpct) - shift / screenWidth * 100,
						Ybound=saved.Ybound, Ypct=saved.Ypct,
					})
				end
			end
			Component.SaveSetting("IBG_FitWidthLayout", true)
		end
	end
	-- Version 2: Preview angle changed from 0..100 to -90..+90 degrees, so old saved values are dropped once.
	InterfaceOptions.SaveVersion(2)
	InterfaceOptions.NotifyOnDisplay(true) -- __DISPLAY is true while the Interface (HUD Edit) tab is open
	InterfaceOptions.NotifyOnDefaults(true)
	-- Each stat box can be dragged and scaled on its own in HUD Edit.
	-- The standard library saves each box's position and scale separately.
	-- An empty label keeps the name from covering the readout inside the box.
	for _, box in ipairs(STAT_BOXES) do
		InterfaceOptions.AddMovableFrame({frame=box.name, label="", scalable=true})
	end
	InterfaceOptions.SetCallbackFunc(ApplyOption, "Infobucket Glider")
	RefreshTracking() -- start checking even if no glide event has arrived yet
	log("Infobucket Glider: loaded")
end

function OnShow(args)
	hudVisible = args.show == true or SafeNumber(args.show) == 1
	RefreshTracking()
end

function OnPlayerGlide(args)
	local state = args.gliding
	gliding = state == true or SafeNumber(state) == 1
	ResetFallback()
	if gliding then
		glideSource = "event"
		fb.cooldown = 0
	else
		glideSource = nil
		fb.cooldown = 2 -- do not let the fallback immediately undo an explicit stop
	end
	RefreshTracking()
end

-- Stock Reticle.lua uses this event for sprinting (g_moveMod = arg.mod, "ie - sprinting").
function OnMovementModifier(args)
	local mod = type(args) == "table" and args.mod or false
	sprinting = mod == true or mod == "true" or mod == 1
end

-- Puts the four stat boxes back to their default spots and forgets the saved spots.
ResetStatBoxes = function()
	for _, box in ipairs(STAT_BOXES) do
		box.frame:SetDims(box.dims)
		Component.SaveSetting("FrameDims:" .. box.name, nil)
	end
end

function OnExitZone()
	gliding = false
	glideSource = nil
	ResetFallback()
	RefreshTracking()
end

-- INTERFACE OPTIONS

-- General: master switch on top, then Preview, Display and Readouts groups.
InterfaceOptions.StartGroup({id="IBG_ENABLED", label="Enable Infobucket Glider", checkbox=true, default=true, subtab={"General"}})
InterfaceOptions.StopGroup({subtab={"General"}})

InterfaceOptions.StartGroup({label="Preview", subtab={"General"}})
InterfaceOptions.AddCheckBox({id="IBG_PREVIEW", label="Preview on the ground", default=false, subtab={"General"}})
InterfaceOptions.AddSlider({id="IBG_PREVIEW_ANGLE", label="Preview angle", tooltip="Pitch shown in the preview, in degrees. 0 is level (middle), left goes down to -90, right goes up to +90.", default=0, min=-90, max=90, inc=1, format="%0.0f", suffix="°", subtab={"General"}})
InterfaceOptions.StopGroup({subtab={"General"}})

InterfaceOptions.StartGroup({label="Display", subtab={"General"}})
InterfaceOptions.AddSlider({id="IBG_GAP", label="Center gap", tooltip="Gap between the left and right sides of the ladder, in pixels.", default=384, min=32, max=640, inc=8, format="%0.0f", suffix=" px", subtab={"General"}})
InterfaceOptions.AddCheckBox({id="IBG_MINOR", label="Show minor lines", tooltip="Shows the smaller 5 degree lines (+/-5, +/-15, ... +/-85). The labelled 10 degree lines and the green horizon line always stay.", default=true, subtab={"General"}})
InterfaceOptions.AddCheckBox({id="IBG_GLOW", label="Enable glow", tooltip="Adds a glow to the side arrows and the green horizon line.", default=false, subtab={"General"}})
InterfaceOptions.StopGroup({subtab={"General"}})

InterfaceOptions.StartGroup({label="Readouts", subtab={"General"}})
InterfaceOptions.AddCheckBox({id="IBG_SPEED", label="Show speed", tooltip="Shows your horizontal speed in meters per second under the ladder, worked out from how far you move.", default=true, subtab={"General"}})
InterfaceOptions.AddCheckBox({id="IBG_ALT", label="Show altimeter", tooltip="Shows your height in meters under the ladder. This is the world height, not the height above the ground.", default=true, subtab={"General"}})
InterfaceOptions.AddSlider({id="IBG_ALT_ZERO", label="Altimeter zero", tooltip="World Z height treated as 0 m. The altimeter shows world Z minus this value. Default 402 m.", default=402, min=-500, max=1000, inc=1, format="%0.0f", suffix=" m", subtab={"General"}})
InterfaceOptions.AddCheckBox({id="IBG_VS", label="Show climb/sink rate", tooltip="Shows how fast you are gaining or losing height, in meters per second, next to the altimeter. An up arrow means gaining, a down arrow means losing.", default=true, subtab={"General"}})
InterfaceOptions.AddCheckBox({id="IBG_BOX_BACKGROUNDS", label="Show box backgrounds", tooltip="Shows or hides the dark backgrounds behind the degrees, speed, altitude and climb/sink boxes. The text and the HUD Edit outlines stay visible.", default=true, subtab={"General"}})
InterfaceOptions.AddSlider({id="IBG_BOX_OPACITY", label="Box background opacity", tooltip="How dark the backgrounds behind the glider boxes are. 0% is fully transparent and 100% is solid black. Untick Show box backgrounds to hide them completely.", default=45, min=0, max=100, inc=5, format="%0.0f", suffix=" %", subtab={"General"}})
InterfaceOptions.AddCheckBox({id="IBG_RESET_STATS", label="Reset stat box positions", tooltip="Puts the degrees, speed, altitude and climb/sink boxes back to their default spots. Tick it again after unticking to reset once more.", default=false, subtab={"General"}})
InterfaceOptions.StopGroup({subtab={"General"}})
