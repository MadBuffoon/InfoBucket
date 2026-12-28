-- Infobucket Glider
-- internal version 1.0.0 | 2026-12-26 | initial internal version stamp
-- internal version 1.0.1 | 2026-12-28 | 1-second check while the glider UI is showing: hides it if Player.GetPermissions().glider is false (crash-land)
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

-- The flight display lives on IBGMain (locked to the centre of the screen; it cannot be moved).
-- The options preview lives on IBGPreview (off to the side, while options are open).
local FRAME = Component.GetFrame("IBGMain")
local PREVIEW_FRAME = Component.GetFrame("IBGPreview")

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
		ladderReadout = ladder:GetChild("LdReadout"),
		altText = ladder:GetChild("LdAlt"),
		altBack = ladder:GetChild("LdAltBack"),
		spdText = ladder:GetChild("LdSpd"),
		spdBack = ladder:GetChild("LdSpdBack"),
		vsText = ladder:GetChild("LdVs"),
		vsBack = ladder:GetChild("LdVsBack"),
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
	widgets.ladderReadout:SetText(FormatDegrees(pitchDeg))
	widgets.ladderReadout:SetTextColor("#FFFFFFFF")
	lastPitch = rounded
end

ApplyLadderGap = function(gap)
	gap = tonumber(gap) or 384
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
	local show = showAltimeter and widgets.ladder ~= nil
	widgets.altText:Show(show)
	if widgets.altBack then widgets.altBack:Show(show) end
	if not show then return end
	local pos = Player.GetPosition()
	local z = type(pos) == "table" and tonumber(pos.z) or nil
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
	local px, py, pz = tonumber(pos.x), tonumber(pos.y), tonumber(pos.z)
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
	widgets.spdText:Show(showSpeed)
	if widgets.spdBack then widgets.spdBack:Show(showSpeed) end
	if not showSpeed or not motionH then return end
	local text = "SPD " .. RoundWhole(motionH) .. " m/s"
	if text ~= lastSpdText then
		widgets.spdText:SetText(text)
		widgets.spdText:SetTextColor("#FFFFFFFF")
		lastSpdText = text
	end
end

local function UpdateClimb()
	if not widgets or not widgets.vsText then return end
	widgets.vsText:Show(showClimb)
	if widgets.vsBack then widgets.vsBack:Show(showClimb) end
	if not showClimb or not motionV then return end
	local v = motionV
	if math.abs(v) < 0.05 then v = 0 end
	local text, color
	if v > 0 then
		text, color = string.format("+%.1f m/s", v), "#FF66FF99"
	elseif v < 0 then
		text, color = string.format("-%.1f m/s", -v), "#FFFF7A59"
	else
		text, color = "0.0 m/s", "#FFFFFFFF"
	end
	if text ~= lastVsText then
		widgets.vsText:SetText(text)
		lastVsText = text
	end
	if color ~= lastVsColor then
		widgets.vsText:SetTextColor(color)
		lastVsColor = color
	end
end

local function HideDisplay()
	motionLast, motionTime, motionH, motionV = nil, nil, nil, nil
	if widgets then widgets.root:Show(false) end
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
	local showingPreview = settingsVisible and preview
	-- Hidden when turned off, or (outside the preview) when not gliding or the HUD is hidden.
	if not enabled or (not showingPreview and (not gliding or not hudVisible)) then
		HideDisplay()
		return
	end

	local angle = previewAngle
	local pitchDeg
	if not showingPreview then
		local pitch = tonumber((Player.GetAim()))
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

-- 1-second auto-check while the glider UI is showing. A crash-land can skip the
-- ON_PLAYER_GLIDE "stopped" event, which left the UI stuck on screen.
-- Player.GetPermissions().glider is true while gliding (same check the stock glider HUD
-- and GliderGraphical used). The check only runs while the flight display is showing.
local watch = Callback2.Create()
watch:Bind(function()
	if not (enabled and gliding and hudVisible) then return end
	local perms = Player.GetPermissions()
	if type(perms) == "table" and (perms.glider == false or perms.glider == 0) then
		gliding = false
		update:Cancel()
		RefreshDisplay(true) -- hides the flight display (the options preview is not affected)
		return
	end
	watch:Schedule(1)
end)

local function RefreshTracking()
	update:Cancel()
	watch:Cancel()
	RefreshDisplay(true)
	if enabled and gliding and hudVisible then
		update:Schedule(1/30)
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
		previewAngle = tonumber(value) or 0
	elseif id == "IBG_GAP" then
		ApplyLadderGap(value)
	elseif id == "IBG_MINOR" then
		ApplyMinorLines(value)
	elseif id == "IBG_ALT" then
		showAltimeter = value ~= false
	elseif id == "IBG_ALT_ZERO" then
		altimeterZero = tonumber(value) or 402
		lastAltText = nil
	elseif id == "IBG_SPEED" then
		showSpeed = value ~= false
	elseif id == "IBG_VS" then
		showClimb = value ~= false
	elseif id == "__DISPLAY" then
		settingsVisible = value
	end
	RefreshTracking()
end

function OnComponentLoad()
	-- Version 2: Preview angle changed from 0..100 to -90..+90 degrees, so old saved values are dropped once.
	InterfaceOptions.SaveVersion(2)
	InterfaceOptions.NotifyOnDisplay(true)
	InterfaceOptions.SetCallbackFunc(ApplyOption, "Infobucket Glider")
	log("Infobucket Glider: loaded")
end

function OnShow(args)
	hudVisible = args.show == true or tonumber(args.show) == 1
	RefreshTracking()
end

function OnPlayerGlide(args)
	local state = args.gliding
	gliding = state == true or tonumber(state) == 1
	RefreshTracking()
end

function OnExitZone()
	gliding = false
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
InterfaceOptions.AddCheckBox({id="IBG_VS", label="Show climb/sink rate", tooltip="Shows how fast you are gaining (+) or losing (-) height, in meters per second, next to the altimeter.", default=true, subtab={"General"}})
InterfaceOptions.StopGroup({subtab={"General"}})
