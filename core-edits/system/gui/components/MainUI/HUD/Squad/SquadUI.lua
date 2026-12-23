-- ##########################################################################
-- Squad UI (core replacement)
--
-- This replaces the base game's Squad UI (components/MainUI/HUD/Squad/SquadUI)
-- with the InfoBucket Squads look and features:
--   * HUD squad rows with health bars, health text, leader star, voice icon,
--     direction arrows and distance
--   * Squad Menu (default key P) with a Squad tab and a Nearby tab
--   * Right-click menu on players (invite, kick, promote, friend request)
--   * Incoming invite rules for friends and for others (Ask / Accept / Decline)
--
-- The base game's Squad Manager (SquadManager.lua / SquadManager.xml) is kept
-- unchanged. It handles squad invites, the invite popups, slash commands
-- (/invite, /kick, ...) and the MY_SQUAD_HANDLER event that this file uses.
--
-- There is no option to switch back to the old squad frame, because this
-- component now IS the squad frame.
-- ##########################################################################

require "math"
require "string"
require "table"
require "clock"
require "lib/lib_Colors"
require "lib/lib_InterfaceOptions"
require "lib/lib_Callback2"
require "lib/lib_PopupWindow"
require "lib/lib_UserKeybinds"

local SQ_OptionsLoaded = false
OnMessageOption = {}

InterfaceOptions.NotifyOnDisplay(true)
InterfaceOptions.NotifyOnLoaded(true)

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

local function IBMaskPct(px, total)
	return string.format("%.3f", px / total * 100) .. "%"
end

local function IBSquads_RestoreFrameScale(frame, settingName)
	if frame == nil then return end
	local raw = Component.GetSetting(settingName)
	local scale = nil
	if raw ~= nil then scale = tonumber(raw) end
	if scale == nil then
		local v = Component.GetSetting(string.lower(settingName))
		if v ~= nil then scale = tonumber(v) end
	end
	if scale ~= nil and scale > 0 then
		local k = scale / 100
		frame:SetParam("ScaleX", k)
		frame:SetParam("ScaleY", k)
	end
end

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
	InviteFriends = "ask",   -- invites from friends: "ask", "accept" or "decline"
	InviteOthers = "ask",    -- invites from everyone else: "ask", "accept" or "decline"
	ShowBackground = true,   -- soft dark background
	MenuKey = "P",           -- key that opens the Squad Menu
}

-- What is going on right now
SquadsState = {
	HudShow = true,          -- false while the game hides the HUD
	LayoutShown = false,     -- true while the interface options (layout mode) are open
	BarWidth = {},           -- current width of each health bar fill (so rows can be moved)
	RowLeader = {},          -- true if HUD row n shows the leader (name starts after the star)
	MyName = nil,
	MyId = nil,              -- my own entity id (Player.GetTargetId)
	Members = {},            -- squad members, in roster order (see SquadsReadSquad)
	Vitals = {},             -- name (lower case) -> vitals from Squad.GetVitals
	NearbyKey = nil,         -- who is in my squad right now (to notice squad changes)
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
	SquadsState.IsMine = nil
	local roster = Squad.GetRoster()
	if roster == nil or roster.members == nil then
		return
	end
	-- roster.is_mine is the stock way to know if you are the squad leader
	if roster.is_mine ~= nil then
		SquadsState.IsMine = (roster.is_mine == true)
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
	-- Prefer the game's own "this squad is mine" flag (stock Squad UI uses roster.is_mine)
	if SquadsState.IsMine ~= nil then
		return SquadsState.IsMine == true
	end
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

-- Distance and direction to a squadmate, or nil if the game does not show them
-- right now. Needs: the game still has the entity (IsTargetAvailable), its
-- current info is a real character with the same name as on the roster, and
-- its position (bounds) can be read.
function SquadsMemberDirection(m)
	local id = m.entityId
	if id == nil or Game.IsTargetAvailable == nil then
		return nil
	end
	local avail = Game.IsTargetAvailable(id)
	if not avail then
		return nil
	end
	local info = Game.GetTargetInfo(id)
	if type(info) ~= "table" or info.type ~= "character" or info.isNpc or info.deployableType ~= nil then
		return nil
	end
	if m.name ~= nil and info.name ~= nil and not SquadsSameName(info.name, m.name) then
		return nil
	end
	local at = SquadsGetMemberPosition(id)
	if at == nil then
		return nil
	end
	return SquadsDistanceTo(at), SquadsRelativeAngle(at)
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
			local distance, angle
			if m.preview ~= nil then
				distance = m.preview.distance
				angle = m.preview.angle
			else
				distance, angle = SquadsMemberDirection(m)
			end
			if distance ~= nil and angle ~= nil then
				arrow:Show(true)
				arrow:SetParam("alpha", 1)
				SquadsSetArrow(arrow, angle)
				dist:SetText(SquadsFormatDistance(distance))
			else
				-- Companion 1.1: the squadmate is not visible to the game right now
				-- (for example too far away). Keep their roster row, but hide the
				-- arrow and clear the distance. Never show an old or made-up arrow.
				arrow:Show(false)
				dist:SetText("")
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
	-- squad changed (joined, left, someone joined or left): forget the Nearby list
	local key = ""
	for _, m in ipairs(SquadsState.Members) do
		key = key .. tostring(m.entityId) .. ";"
	end
	if SquadsState.NearbyKey ~= nil and key ~= SquadsState.NearbyKey then
		SquadsNearbyReset()
	end
	SquadsState.NearbyKey = key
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
	SquadsNearbyRefresh(true)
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
	SquadsNearbyReset()                    -- menu closed: forget the Nearby list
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
		SquadsNearbyRefresh(false)
		SquadsDrawMenu()
		SquadsStartMenuTimer()
	end
end

-- ##########################################################################
-- Nearby tab (Companion 1.1 rules)
--
-- Only while the Squad Menu is open on the Nearby tab:
--   * start from Game.GetAvailableTargets() plus the ids the game reported
--     with ON_UI_ENTITY_AVAILABLE since the last refresh (a hint only lives
--     for one refresh and can never override ON_UI_ENTITY_LOST)
--   * check every id with Game.IsTargetAvailable and read its current info
--   * keep only real, friendly players within 150 m that are not you and not
--     in your squad, and drop names that two players share
--   * refresh at most every 0.5 s
-- Nothing is scanned or remembered while the tab is closed. A player who is
-- lost or no longer reported disappears from the list right away (there is
-- no "last seen" cache any more).
-- ##########################################################################
local NEARBY_RADIUS = 150        -- metres, the most we ever look
local NEARBY_REFRESH = 0.5       -- seconds between two refreshes
local NEARBY_MAX_TARGETS = 512   -- most ids read from GetAvailableTargets
local NEARBY_MAX_HINTS = 128     -- most availability events kept between refreshes
local NEARBY_MAX_LOST = 256      -- most lost events kept between refreshes
local NEARBY_MAX_CHECKS = 256    -- most ids checked in one refresh

local NearbyHints = {}           -- key -> id from ON_UI_ENTITY_AVAILABLE
local NearbyLost = {}            -- key -> true from ON_UI_ENTITY_LOST
local NearbyHintCount = 0
local NearbyLostCount = 0
local NearbyOverflow = false     -- too many events: skip this refresh
local NearbyRows = {}            -- the list shown right now
local NearbyPartial = false      -- last refresh was too large: list left empty
local NearbyNextAt = nil         -- clock time when the next refresh is allowed

-- Seconds clock for the 0.5 s limit (game clock, milliseconds)
local function SquadsNearbyClock()
	if System ~= nil and System.GetClientTime ~= nil then
		local v = tonumber(System.GetClientTime())
		if v ~= nil then
			return v / 1000
		end
	end
	return nil
end

-- True while the Nearby tab is really on screen
function SquadsNearbyTabOpen()
	return SquadsState.MenuOpen and SquadsState.MenuTab == "Nearby" and SquadsState.HudShow
end

-- Forget everything about Nearby (hints, lost ids and the shown list)
function SquadsNearbyReset()
	NearbyHints = {}
	NearbyLost = {}
	NearbyHintCount = 0
	NearbyLostCount = 0
	NearbyOverflow = false
	NearbyRows = {}
	NearbyPartial = false
	NearbyNextAt = nil
end

-- A finite number?
local function SquadsFinite(x)
	return type(x) == "number" and x == x and math.abs(x) < math.huge
end

-- A clean label: text, not empty, no control characters and no < >
local function SquadsCleanLabel(s)
	if type(s) ~= "string" or #s > 96 or string.find(s, "%S") == nil then
		return nil
	end
	if string.find(s, "[%c<>]") ~= nil then
		return nil
	end
	return s
end

-- A real player: a character that is not an NPC, not hostile, not a deployable,
-- with a proper pilot name and a battleframe.
-- (Wildlife reports isNpc=false but never has a battleframe.)
function SquadsIsPlayerInfo(info)
	if type(info) ~= "table" or info.type ~= "character" then
		return false
	end
	if info.isNpc or info.hostile or info.deployableType ~= nil then
		return false
	end
	local name = SquadsCleanLabel(info.name)
	if name == nil or string.find(name, "^%s") ~= nil or string.find(name, "%s$") ~= nil then
		return false
	end
	if string.sub(name, 1, 1) == "/" or string.find(name, "|", 1, true) ~= nil then
		return false
	end
	if SquadsCleanLabel(info.battleframe) == nil then
		return false
	end
	return true
end

-- Level shown in the Nearby tab: the effective level if the game gives one,
-- otherwise the normal level, otherwise the battleframe name.
function SquadsNearbyLevel(info)
	for _, k in ipairs({ "effective_level", "battleframelevel", "level" }) do
		local v = tonumber(info[k])
		if SquadsFinite(v) and v > 0 and v % 1 == 0 then
			return tostring(v)
		end
	end
	if info.battleframe ~= nil and info.battleframe ~= "" then
		return tostring(info.battleframe)
	end
	return "-"
end

-- Current squad members, read straight from the roster: by lower-case name
-- and by tostring(entityId). My own name and id are included too.
local function SquadsSquadLookup()
	local names, ids = {}, {}
	if SquadsState.MyName ~= nil then
		names[string.lower(tostring(SquadsState.MyName))] = true
	end
	if SquadsState.MyId ~= nil then
		ids[tostring(SquadsState.MyId)] = true
	end
	if Squad ~= nil and Squad.GetRoster ~= nil then
		local roster = Squad.GetRoster()
		if roster ~= nil and roster.members ~= nil then
			for _, m in pairs(roster.members) do
				if m.name ~= nil then
					names[string.lower(tostring(m.name))] = true
				end
				if m.entityId ~= nil then
					ids[tostring(m.entityId)] = true
				end
			end
		end
	end
	return names, ids
end

-- The game still knows this entity right now (and it was not reported lost)
local function SquadsTargetCurrent(id, key)
	if NearbyLost[key] then
		return false
	end
	if Game.IsTargetAvailable == nil then
		return false
	end
	local v = Game.IsTargetAvailable(id)
	return v ~= nil and v ~= false
end

-- One refresh of the Nearby list. Replaces NearbyRows completely.
function SquadsNearbySample()
	local hints, overflow = NearbyHints, NearbyOverflow
	NearbyHints = {}
	NearbyHintCount = 0
	NearbyOverflow = false
	NearbyRows = {}
	NearbyPartial = false
	local clock = SquadsNearbyClock()
	NearbyNextAt = clock and (clock + NEARBY_REFRESH) or nil

	if overflow then
		NearbyLost = {}
		NearbyLostCount = 0
		NearbyPartial = true
		return
	end

	local myId = Player.GetTargetId()
	local myName = Player.GetInfo()
	local me = Player.GetPosition()
	if myId == nil or type(myName) ~= "string" or me == nil or me.x == nil then
		NearbyLost = {}
		NearbyLostCount = 0
		return
	end
	local squadNames, squadIds = SquadsSquadLookup()

	-- collect ids: current targets first, then fresh availability hints
	local ids, handled = {}, {}
	local function AddId(id)
		if id == nil then
			return
		end
		local key = tostring(id)
		if not handled[key] and key ~= tostring(myId) and not squadIds[key] and not NearbyLost[key] then
			handled[key] = true
			table.insert(ids, id)
		end
	end
	local targets = Game.GetAvailableTargets()
	if type(targets) == "table" then
		local n = 0
		for _, id in pairs(targets) do
			n = n + 1
			if n > NEARBY_MAX_TARGETS then
				NearbyPartial = true
				break
			end
			AddId(id)
		end
	end
	for _, id in pairs(hints) do
		AddId(id)
	end
	-- lost ids were used for this refresh only
	NearbyLost = {}
	NearbyLostCount = 0

	local limit = math.min(NEARBY_RADIUS, NEARBY_RADIUS)
	local rows, nameCount = {}, {}
	for j, id in ipairs(ids) do
		if j > NEARBY_MAX_CHECKS then
			NearbyPartial = true
			break
		end
		local key = tostring(id)
		if SquadsTargetCurrent(id, key) then
			local info = Game.GetTargetInfo(id)
			if SquadsIsPlayerInfo(info) and not info.squad_member
				and string.lower(info.name) ~= string.lower(myName)
				and not squadNames[string.lower(info.name)] then
				local lower = string.lower(info.name)
				nameCount[lower] = (nameCount[lower] or 0) + 1
				local at = Game.GetTargetBounds(id)
				local d = (at ~= nil) and SquadsDistanceTo(at) or nil
				if SquadsFinite(d) and d <= limit then
					table.insert(rows, {
						id = id,
						name = info.name,
						battleframe = info.battleframe,
						level = SquadsNearbyLevel(info),
						distance = d,
						inSquad = false,
					})
				end
			end
		end
	end

	-- a cut-off refresh can't rule out a second player with the same name
	if NearbyPartial then
		return
	end
	for _, r in ipairs(rows) do
		if nameCount[string.lower(r.name)] == 1 then
			table.insert(NearbyRows, r)
		end
	end
	table.sort(NearbyRows, function(a, b)
		if a.distance == b.distance then
			return string.lower(a.name) < string.lower(b.name)
		end
		return a.distance < b.distance
	end)
end

-- Refresh if the 0.5 s limit allows it (force = true on open / tab change)
function SquadsNearbyRefresh(force)
	if not SquadsNearbyTabOpen() then
		SquadsNearbyReset()
		return
	end
	local clock = SquadsNearbyClock()
	if not force and clock ~= nil and NearbyNextAt ~= nil and clock < NearbyNextAt and clock > NearbyNextAt - 5 then
		return
	end
	SquadsNearbySample()
end

-- The Nearby list to draw (a copy, so sorting can't change the saved list)
function SquadsGetNearbyPlayers()
	local list = {}
	if not SquadsNearbyTabOpen() then
		return list
	end
	for _, r in ipairs(NearbyRows) do
		table.insert(list, { name = r.name, battleframe = r.battleframe, level = r.level,
			distance = r.distance, inSquad = r.inSquad })
	end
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
	Nearby = { [1] = true, [2] = true, [3] = true },
}
-- Column layout of the Squad Menu list. Both tabs use 3 columns:
-- Squad: NAME | HEALTH | STATE, Nearby: NAME | FRAME | DISTANCE.
-- (The old LAST SEEN column was removed with the 60 s Nearby cache.)
local SQUADS_MENU_LAYOUT = {
	Squad = {
		div = { 248, 420 },
		head = { { 58, 186 }, { 256, 160 }, { 428, 108 } },
		col2 = { 256, 160 }, col3 = { 428, 108 },
	},
	Nearby = {
		-- DISTANCE ends at 550, just left of the Invite buttons (they start at 558)
		div = { 248, 420 },
		head = { { 58, 186 }, { 256, 160 }, { 428, 122 } },
		col2 = { 256, 160 }, col3 = { 428, 122 },
	},
}
function SquadsApplyMenuLayout(tab)
	local L = SQUADS_MENU_LAYOUT[tab]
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
	Component.GetWidget("HeadCol4"):Show(false)
	-- click areas between the dividers
	Component.GetWidget("HeadHit1"):SetDims("left:0; width:" .. L.div[1] .. "; top:0; height:100%")
	Component.GetWidget("HeadHit2"):SetDims("left:" .. L.div[1] .. "; width:" .. (L.div[2] - L.div[1]) .. "; top:0; height:100%")
	Component.GetWidget("HeadHit3"):SetDims("left:" .. L.div[2] .. "; right:100%; top:0; height:100%")
	Component.GetWidget("HeadHit4"):Show(false)
	for i = 1, MENU_ROWS do
		Component.GetWidget("MenuRowCol2" .. i):SetDims("left:" .. L.col2[1] .. "; width:" .. L.col2[2] .. "; top:0; height:100%")
		Component.GetWidget("MenuRowCol3" .. i):SetDims("left:" .. L.col3[1] .. "; width:" .. L.col3[2] .. "; top:0; height:100%")
		Component.GetWidget("MenuRowCol4" .. i):Show(false)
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
		else
			-- distance: nearest first (or farthest first)
			r = SquadsCompareKnown(a.distance, b.distance, s.asc)
			if r ~= nil then return r end
		end
		return SquadsNameBefore(a, b)
	end)
end

-- Header text: arrow on the active column, brighter colour
local SQUADS_HEAD_TEXT = {
	Squad = { "NAME", "HEALTH", "STATE" },
	Nearby = { "NAME", "FRAME", "DISTANCE" },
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
	if col == nil or col < 1 or col > 3 then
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
	if NearbyPartial then
		note:SetText("Note: Too many things nearby to check right now. The list will try again.")
	else
		note:SetText("Note: Players the game shows as nearby (within 150 m). The list can be incomplete.")
	end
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
				entityId = m.entityId,   -- so a right-click can tell if this row is you
				isMe = m.isMe,           -- true on your own row (right-click menu stays closed there)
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

	-- Bottom buttons. Kick (bottom-right) is always shown on the Squad tab.
	-- It only works when you are the squad leader and another squad member is
	-- selected in the list; otherwise it stays visible but greyed out.
	local leader = SquadsIAmLeader()
	local selectedOther = SquadsSelectedOtherMember() ~= nil
	SquadsSetButton("Leave", "Leave Squad", true, SquadsInSquad())
	SquadsSetButton("JoinLeader", "Join Leader", true, SquadsInSquad() and not leader)
	SquadsSetButton("Kick", "Kick", true, SquadsInSquad() and leader and selectedOther)

	local hint = Component.GetWidget("MenuHint")
	if leader and SquadsInSquad() then
		hint:SetText("You are the squad leader. Select a member and click Kick, or right-click a member for Add Friend / Kick.")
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
			nameColor = COLORS.WHITE,
			-- FRAME: real battleframe name (bunker = Engineer, etc.)
			col2 = (p.battleframe ~= nil and p.battleframe ~= "") and SquadsFrameName(p.battleframe) or "-",
			-- DISTANCE: live distance in white
			col3 = p.distance and SquadsFormatDistance(p.distance) or "-",
			col3Color = COLORS.WHITE,
		}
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

-- The selected squad member, but only if it is someone else (never yourself).
-- Uses the same "is this me?" check as the "Alive (you)" label: your entity id
-- first, then your name. Returns the member's name, or nil.
function SquadsSelectedOtherMember()
	local selected = SquadsState.Selected
	if selected == nil then
		return nil
	end
	for _, m in ipairs(SquadsState.Members) do
		if SquadsSameName(m.name, selected) then
			if m.isMe == true or SquadsIsMe(m) or SquadsSameName(m.name, SquadsState.MyName) then
				return nil      -- yourself: Kick stays greyed out
			end
			return m.name
		end
	end
	return nil                  -- selected player is no longer in the squad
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
	Component.GenerateEvent("MY_SYSTEM_MESSAGE", { text = "[Squad] " .. text })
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
		if type(f) == "table" and (SquadsSameName(f.player_name, name) or SquadsSameName(f.unique_name, name)) then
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
	local action = nil
	if rule == "accept" then
		if not SquadsInSquadNow() then
			action = "accept"
		end
	elseif rule == "decline" then
		action = "decline"
	end
	if action == nil then
		return      -- let the stock popup show
	end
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
			return
		end
		-- First ask the stock Squad Manager, so it accepts and removes its
		-- "Squad Invitation" notification. That path does nothing if the note
		-- is not stored yet. Then accept by name directly, which does not need the note.
		Component.GenerateEvent("MY_SQUAD_HANDLER", { action = "accept" })
		local ok = nil
		if Squad ~= nil and Squad.AcceptInvite ~= nil and not SquadsInSquadNow() then
			ok = Squad.AcceptInvite(name)
		end
		SquadsTellUser("Auto-accepted squad invite from " .. tostring(name))
	else
		if Squad ~= nil and Squad.DeclineInvite ~= nil then
			Squad.DeclineInvite(name, "SQUAD_DECLINE_AUTO")
		end
		-- Clear the stock "Squad Invitation" notification when it is still showing
		Component.GenerateEvent("MY_SQUAD_HANDLER", { action = "decline" })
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
			SquadsNearbyRefresh(true)      -- start fresh on the Nearby tab
		else
			SquadsNearbyReset()            -- left the Nearby tab: forget the list
		end
		SquadsDrawMenu()
	end
end

-- ##########################################################################
-- Right-click menu on player rows in the Squad window (Squad and Nearby tabs)
--   Add Friend  - sends a friend request (not shown for players already friends)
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
	-- Also treat the row as you if your entity id or name matches (in case the
	-- saved MyName is out of date). Yourself: no menu at all.
	if SquadsIsMe(row) then
		return
	end
	if Player ~= nil and Player.GetInfo ~= nil and SquadsSameName(row.name, Player.GetInfo()) then
		return
	end
	local items = {}
	-- Already friends: leave Add Friend out completely (no "Already Friends" line)
	if SquadsIsFriend(row.name) ~= true then
		items[#items + 1] = { id = "friend", label = "Add Friend", enabled = true }
	end
	if SquadsState.MenuTab == "Squad" and SquadsInSquad() and SquadsIAmLeader() then
		items[#items + 1] = { id = "kick", label = "Kick", enabled = true }
	end
	if #items == 0 then
		SquadsCtxHide()     -- nothing to offer: don't open an empty menu
		return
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
	elseif name == "Kick" then
		-- same squad action as the right-click menu's Kick (through the stock Squad Manager)
		local target = SquadsSelectedOtherMember()
		if target ~= nil and SquadsIAmLeader() then
			SquadsSquadAction("kick", target)
			SquadsState.Selected = nil
		end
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
		Component.GenerateEvent("MY_SYSTEM_MESSAGE", { text = "[Squad] '" .. tostring(text) .. "' is not a key I can use. Use one letter, number or F1-F12. Keeping " .. SquadsSettings.MenuKey .. "." })
		key = SquadsSettings.MenuKey
	end
	SquadsSettings.MenuKey = key
	if SquadsKeys == nil then
		SquadsKeys = UserKeybinds.Create()
		SquadsKeys:RegisterAction("SquadUIMenu", SquadsToggleMenu, "press")
	end
	SquadsKeys:BindKey("SquadUIMenu", key)
end

-- ##########################################################################
-- Options
-- ##########################################################################

InterfaceOptions.AddMovableFrame({
	frame = Component.GetFrame("SquadFrames"),
	label = "Squad frames",
	scalable = true,
})

InterfaceOptions.StartGroup({ id = "SquadsShow", label = "Show squad", checkbox = true, default = true})
InterfaceOptions.AddCheckBox({ id = "SquadsEnabled", label = "Show squad frames on the HUD", default = true})
InterfaceOptions.AddCheckBox({ id = "SquadsShowNumbers", label = "Show health numbers", default = true})
InterfaceOptions.AddChoiceMenu({ id = "SquadsHealthText", label = "Health text", default = "curmax"})
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsHealthText", label = "Cur/Max (1313/1313)", val = "curmax" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsHealthText", label = "Cur (1313)", val = "cur" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsHealthText", label = "% (100%)", val = "pct" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsHealthText", label = "% Cur/Max (100% 1313/1313)", val = "pctcurmax" })
InterfaceOptions.AddCheckBox({ id = "SquadsShowArrows", label = "Show direction arrows and distance", default = true})
InterfaceOptions.AddCheckBox({ id = "SquadsShowBackground", label = "Show background", default = true})
InterfaceOptions.AddCheckBox({ id = "SquadsShowSelf", label = "Show yourself", default = false})
-- Base game option: squadmates' nameplates stick to the screen edge when they are off screen
InterfaceOptions.AddCheckBox({ id = "EDGETRACK", label_key = "SQUAD_EDGE_TRACK", default = true})
	-- Reset button (made from a tick box, because this client has no option buttons)
	InterfaceOptions.AddCheckBox({id="ResetSquadsPos", label="Reset position and scale", default=false, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({})
InterfaceOptions.AddChoiceMenu({ id = "SquadsInviteFriends", label = "Squad invites from friends", default = "ask"})
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteFriends", label = "Ask me (show the invite)", val = "ask" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteFriends", label = "Accept automatically", val = "accept" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteFriends", label = "Decline automatically", val = "decline" })
InterfaceOptions.AddChoiceMenu({ id = "SquadsInviteOthers", label = "Squad invites from others", default = "ask"})
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteOthers", label = "Ask me (show the invite)", val = "ask" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteOthers", label = "Accept automatically", val = "accept" })
InterfaceOptions.AddChoiceEntry({ menuId = "SquadsInviteOthers", label = "Decline automatically", val = "decline" })
InterfaceOptions.AddTextInput({ id = "SquadsMenuKey", label = "Squad Menu key (letter, number or F1-F12)", default = "P", maxlen = 3, whitespace = false})

-- Base game invite options. The Squad Manager does the actual auto accept /
-- auto decline, so these two choices are simply passed on to it, exactly like
-- the old Squad UI did.
InterfaceOptions.AddChoiceMenu({id="AUTOACCEPT", default="none", label_key="AUTO_ACCEPT_INVITES"})
InterfaceOptions.AddChoiceEntry({menuId="AUTOACCEPT", val="none", label_key="NONE"})
InterfaceOptions.AddChoiceEntry({menuId="AUTOACCEPT", val="team", label_key="TEAM"})
InterfaceOptions.AddChoiceEntry({menuId="AUTOACCEPT", val="everyone", label_key="EVERYONE"})
InterfaceOptions.AddChoiceMenu({id="AUTODECLINE", default="none", label_key="AUTO_DECLINE_INVITES"})
InterfaceOptions.AddChoiceEntry({menuId="AUTODECLINE", val="none", label_key="NONE"})
InterfaceOptions.AddChoiceEntry({menuId="AUTODECLINE", val="everyone", label_key="EVERYONE"})

OnMessageOption.SquadsShow = function(value)
	SquadsSettings.Show = (value == true)
	if not SquadsSettings.Show then
		SquadsCloseMenu()
	end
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
OnMessageOption.SquadsMenuKey = function(value)
	SquadsBindMenuKey(value)
end
-- Base game options (same ids as the old Squad UI)
OnMessageOption.EDGETRACK = function(value)
	Liaison.SendMessage("EntityPlates", "dock_squadmates", tostring(value == true or value == "true"))
end
OnMessageOption.AUTOACCEPT = function(value)
	Component.PostMessage("SquadManager:Main", "AUTOACCEPT", value)
end
OnMessageOption.AUTODECLINE = function(value)
	Component.PostMessage("SquadManager:Main", "AUTODECLINE", value)
end
-- interface options opened/closed: show example rows so the frame can be moved
local SquadsOldDisplay = OnMessageOption.__DISPLAY
OnMessageOption.__DISPLAY = function(value)
	if SquadsOldDisplay ~= nil then SquadsOldDisplay(value) end
	SquadsState.LayoutShown = (value == true)
	SquadsDrawHud()
	if SquadsState.LayoutShown then
		SquadsStartTimer()
	end
end
local SquadsOldLoaded = OnMessageOption.__LOADED
OnMessageOption.__LOADED = function(value)
	if SquadsOldLoaded ~= nil then SquadsOldLoaded(value) end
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
end

function SquadsOnPlayerReady()
	SquadsNearbyReset()
	SquadsRefreshAll()
end

function SquadsMyHudShow(args)
	if args.reticle_scope == nil then
		SquadsState.HudShow = (args.show == true)
		if not SquadsState.HudShow then
			SquadsNearbyReset()        -- HUD hidden: forget the Nearby list
		end
	end
	SquadsUpdateHudVisibility()
end

function OnSquadsChanged(args)
	SquadsRefreshAll()
end

-- Push-to-talk on/off beep, kept from the base game's Squad UI
function OnVoipPtt(args)
	if args ~= nil and args.enabled then
		System.PlaySound("Play_UI_Beep_42")
	else
		System.PlaySound("Play_UI_Beep_41")
	end
	SquadsRefreshAll()
end

-- The game reports an entity became available. Only a hint for the Nearby tab,
-- and only while that tab is open. It is checked again on the next refresh.
function SquadsOnEntityAvailable(args)
	if args == nil or args.entityId == nil or not SquadsNearbyTabOpen() then
		return
	end
	local key = tostring(args.entityId)
	if NearbyHints[key] == nil and not NearbyLost[key] then
		if NearbyHintCount >= NEARBY_MAX_HINTS then
			NearbyOverflow = true
			return
		end
		NearbyHints[key] = args.entityId
		NearbyHintCount = NearbyHintCount + 1
	end
end

-- The game reports an entity is gone: remove it from the Nearby list right away
-- and hide that squadmate's arrow right away.
function SquadsOnEntityLost(args)
	if args == nil or args.entityId == nil then
		return
	end
	local key = tostring(args.entityId)
	if SquadsNearbyTabOpen() then
		if not NearbyLost[key] then
			if NearbyLostCount >= NEARBY_MAX_LOST then
				NearbyOverflow = true
			else
				NearbyLost[key] = true
				NearbyLostCount = NearbyLostCount + 1
			end
		end
		if NearbyHints[key] ~= nil then
			NearbyHints[key] = nil
			NearbyHintCount = NearbyHintCount - 1
		end
		local kept = {}
		for _, r in ipairs(NearbyRows) do
			if tostring(r.id) ~= key then
				table.insert(kept, r)
			end
		end
		NearbyRows = kept
		SquadsDrawMenu()
	end
	SquadsUpdateArrows()
end

-- Info changed (name, frame, level). The Nearby list reads fresh info on its
-- next refresh, so nothing is stored here.
function SquadsOnEntityInfoChanged(args)
end

-- Zone change: forget nearby players from the old zone
function OnSquadsEnterZone(args)
	SquadsNearbyReset()
	SquadsState.SentInvites = {}
	SquadsRefreshAll()
end
-- SquadsSettings is local to this block; share it with the code below
IB_SquadsSettings = SquadsSettings
end

-- Looking at an entity. Nearby no longer remembers looked-at players
-- (Companion 1.1: only current targets and availability events, only while
-- the Nearby tab is open), so there is nothing to do here.
function SquadsOnLookAt(args)
end

local function IBSquads_UpdateMobility()
	if InterfaceOptions.DisableFrameMobility ~= nil then
		local f = Component.GetFrame("SquadFrames")
		if f ~= nil then
			InterfaceOptions.DisableFrameMobility(f, not IB_SquadsSettings.Show)
		end
	end
end

local SQ_OldShow = OnMessageOption.SquadsShow
OnMessageOption.SquadsShow = function(value)
	if SQ_OldShow ~= nil then SQ_OldShow(value) end
	IBSquads_UpdateMobility()
end

OnMessageOption.ResetSquadsPos = function(value)
	if SQ_OptionsLoaded then
		Component.PostMessage(Component.GetInfo() .. ":_Liaison", "ApplyDefaults", "")
	end
end

local SQ_OldLoaded = OnMessageOption.__LOADED
OnMessageOption.__LOADED = function(value)
	if SQ_OldLoaded ~= nil then SQ_OldLoaded(value) end
	SQ_OptionsLoaded = true
	IBSquads_UpdateMobility()
end

local function IBSquads_HandleOption(id, val)
	local fn = OnMessageOption[id]
	if fn ~= nil then
		fn(val)
	end
end

function SquadUI_OnComponentLoad()
	-- Options page title: "Squad", the same name the base game used
	InterfaceOptions.SetCallbackFunc(function(id, val)
		IBSquads_HandleOption(id, val)
	end, Component.LookupText("Squad"))
	SquadsInit()
	IBSquads_RestoreFrameScale(Component.GetFrame("SquadFrames"), "FrameScale:SquadFrames")
end

-- The HUD frame in SquadUI.xml declares <OnMessage bind="OnMessage"/>.
-- Nothing sends messages to this frame, but a handler is defined so the
-- binding always points at a real function.
function OnMessage(args)
end
