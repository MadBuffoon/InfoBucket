-- ##########################################################################
-- InfoBucket Squads (standalone addon component)
-- ##########################################################################

require "unicode"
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
		-- First ask the stock Squad Manager, so it accepts and removes its
		-- "Squad Invitation" notification. That path does nothing if the note
		-- is not stored yet. Then accept by name directly, which does not need the note.
		Component.GenerateEvent("MY_SQUAD_HANDLER", { action = "accept" })
		local ok = nil
		if Squad ~= nil and Squad.AcceptInvite ~= nil and not SquadsInSquadNow() then
			ok = Squad.AcceptInvite(name)
		end
		if SquadsSettings.Debug then log("[InfoBucket Squads] auto accept " .. tostring(name) .. ": " .. tostring(ok)) end
		SquadsTellUser("Auto-accepted squad invite from " .. tostring(name))
	else
		if Squad ~= nil and Squad.DeclineInvite ~= nil then
			Squad.DeclineInvite(name, "SQUAD_DECLINE_AUTO")
		end
		-- Clear the stock "Squad Invitation" notification when it is still showing
		Component.GenerateEvent("MY_SQUAD_HANDLER", { action = "decline" })
		if SquadsSettings.Debug then log("[InfoBucket Squads] auto decline " .. tostring(name)) end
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
InterfaceOptions.AddCheckBox({ id = "SquadsHideStock", label = "Hide stock squad frame", default = true})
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
InterfaceOptions.AddCheckBox({ id = "SquadsDebug", label = "Squads debug log (temporary)", default = false})
InterfaceOptions.AddTextInput({ id = "SquadsMenuKey", label = "Squad Menu key (letter, number or F1-F12)", default = "P", maxlen = 3, whitespace = false})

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
end
-- SquadsSettings is local to this block; share it with the code below
IB_SquadsSettings = SquadsSettings
end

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

-- One-time settings migration from legacy core InfoBucket (infobucket.json)
local SQ_MIGRATE_OPT_IDS = {
	["option-checkbox:squadsshow"] = "SquadsShow",
	["option-checkbox:squadsenabled"] = "SquadsEnabled",
	["option-checkbox:squadsshownumbers"] = "SquadsShowNumbers",
	["option-listmenu:squadshealthtext"] = "SquadsHealthText",
	["option-checkbox:squadsshowarrows"] = "SquadsShowArrows",
	["option-checkbox:squadsshowbackground"] = "SquadsShowBackground",
	["option-checkbox:squadsshowself"] = "SquadsShowSelf",
	["option-checkbox:squadshidestock"] = "SquadsHideStock",
	["option-listmenu:squadsinvitefriends"] = "SquadsInviteFriends",
	["option-listmenu:squadsinviteothers"] = "SquadsInviteOthers",
	["option-checkbox:squadsdebug"] = "SquadsDebug",
	["option-textinput:squadsmenukey"] = "SquadsMenuKey",
}

local function IBSquads_RequestMigration()
	if not Component.GetSetting("IB_MigratedFromCore") then
		Component.GenerateEvent("IB_MIGRATE_REQUEST", { section = "squads" })
	end
end

function IBSquads_OnMigrateReady()
	IBSquads_RequestMigration()
end

function IBSquads_OnMigrateData(args)
	if args == nil or args.section ~= "squads" then return end
	if Component.GetSetting("IB_MigratedFromCore") then return end
	local data = nil
	if type(args.payload) == "string" and args.payload ~= "" and jsontotable ~= nil then
		data = jsontotable(args.payload)
	elseif type(args.payload) == "table" then
		data = args.payload
	end
	if type(data) == "table" then
		local frame = Component.GetFrame("SquadFrames")
		for key, val in pairs(data) do
			local lkey = string.lower(tostring(key))
			Component.SaveSetting(lkey, val)
			local optId = SQ_MIGRATE_OPT_IDS[lkey]
			if optId ~= nil then
				Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", tostring({ id = optId, value = val }))
				IBSquads_HandleOption(optId, val)
			elseif lkey == "framedims:squadframes" and frame ~= nil and type(val) == "table" and val.Xbound ~= nil and val.Ybound ~= nil then
				frame:SetDims(val.Xbound .. ":" .. val.Xpct .. "%; " .. val.Ybound .. ":" .. val.Ypct .. "%; height:_; width:_;")
			elseif lkey == "framescale:squadframes" and frame ~= nil then
				local sc = tonumber(val)
				if sc ~= nil and sc > 0 then
					frame:SetParam("ScaleX", sc / 100)
					frame:SetParam("ScaleY", sc / 100)
				end
			end
		end
		SquadsRefreshAll()
		SquadsApplyStockFrame()
	end
	Component.SaveSetting("IB_MigratedFromCore", true)
end

function IBSquads_OnComponentLoad()
	InterfaceOptions.SetCallbackFunc(function(id, val)
		IBSquads_HandleOption(id, val)
	end, "InfoBucket Squads")
	SquadsInit()
	IBSquads_RestoreFrameScale(Component.GetFrame("SquadFrames"), "FrameScale:SquadFrames")
	IBSquads_RequestMigration()
end
