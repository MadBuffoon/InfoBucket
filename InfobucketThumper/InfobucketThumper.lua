-- ##########################################################################
-- InfoBucket Thumper (standalone addon component)
-- ##########################################################################

require "unicode"
require "math"
require "string"
require "table"
require "lib/lib_Colors"
require "lib/lib_InterfaceOptions"
require "lib/lib_Callback2"
require "lib/lib_MapMarker"

local TH_OptionsLoaded = false

UI = {
	General = { Enabled = true, HudShow = true, InterfaceShow = false, BackGroundOpacity = 100 },
	Player = { IsInVehicle = false },
}



local COLORS = {
	WHITE = Colors.Create("ffffff"),
	STOCK_GREEN = Colors.Create("5AE332"),
	STOCK_BLUE = Colors.Create("70A6D0"),
	LOW_YELLOW = Colors.Create("FFE033"),
	LOW_ORANGE = Colors.Create("FF9A2E"),
	LOW_RED = Colors.Create("FF4040"),
}

local Warn = { HealthYellow = 60, HealthOrange = 40, HealthRed = 25 }

function HealthTextColor(ratio)
	local pct = (tonumber(ratio) or 0) * 100
	if pct >= Warn.HealthYellow then
		return COLORS.WHITE
	elseif pct >= Warn.HealthOrange then
		return COLORS.LOW_YELLOW
	elseif pct >= Warn.HealthRed then
		return COLORS.LOW_ORANGE
	end
	return COLORS.LOW_RED
end

local function ApplyThumperBackgroundOpacity(percent)
	percent = tonumber(percent) or 100
	if percent < 10 then percent = 10 end
	if percent > 100 then percent = 100 end
	UI.General.BackGroundOpacity = percent
	if UI.Thumper ~= nil and UI.Thumper.Black12 ~= nil then
		UI.Thumper.Black12:SetParam("alpha", percent / 100)
	end
end

InterfaceOptions.NotifyOnDisplay(true)
InterfaceOptions.NotifyOnLoaded(true)

InterfaceOptions.StartGroup({ id = "ThumperEnabled", label = "Show Thumper Monitor", checkbox = true, default = true })
InterfaceOptions.AddCheckBox({ id = "ThumperBackGround", label = "Show background", default = true })
InterfaceOptions.AddSlider({ id = "BackGroundOpacity", label = "Background darkness", default = 100, min = 10, max = 100, inc = 5, suffix = "%" })
InterfaceOptions.AddCheckBox({ id = "ThumperDistance", label = "Show distance", default = true })
InterfaceOptions.AddCheckBox({ id = "ThumperOthers", label = "Show other players' thumpers", default = true })
InterfaceOptions.AddCheckBox({ id = "ThumperVehicle", label = "Show while in a vehicle", default = true })
InterfaceOptions.AddSlider({ id = "ThumperMax", label = "Most thumpers to show", default = 3, min = 1, max = 3, inc = 1 })
InterfaceOptions.AddCheckBox({ id = "ThumperMapMarkers", label = "Show Map Markers", default = true, tooltip = "Show a live thumper marker on the world map and mini-map for each thumper in the Thumper Monitor." })
InterfaceOptions.AddCheckBox({ id = "ResetThumperPos", label = "Reset position and scale", default = false, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets." })
InterfaceOptions.StopGroup({})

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
	FrameHeight = 270,       -- full height of the ThumperInfo frame in the XML (16px top pad + 3*80px rows + 14px bottom pad)
	RowHeight = 80,          -- height of one thumper row in the XML (owner line + thumper line + bars)
	TopPad = 16,             -- top padding so row 1 owner name sits inside SoftPanel's solid dark area
	BottomPad = 14,          -- bottom padding so the last row's progress bar sits inside SoftPanel's solid dark area
	BarWidth = 132,          -- width of the capacity (progress) bar in pixels
	HpBarWidth = 176,        -- width of the health bar in pixels (reaches close to the 100% text)
	ArrowSign = 1,           -- 1 = arrow turns clockwise when the thumper is to the right; flip to -1 if it turns the wrong way
	LayoutShown = false,     -- true while layout mode is on
	List = {},               -- thumper id -> { id = ..., seen = ... } for every thumper in range
	Timer = nil,             -- refreshes the panel about once a second
	MissingLimit = 10        -- drop a thumper after its health/time info was missing this many refreshes in a row (10 = about 1 second)
}
local NextThumperNumber = 0

-- Which kind of thumper is this?
-- "mine", "squad", "hostile" or "other" (another player's thumper)
-- Also returns the owner's name for a squadmate's or another player's thumper,
-- but only when the game can confirm who the owner is right now (see below).
-- Follows Node's Companion 1.1 rules: never guess an owner from the nearest
-- character, an old label, the tier or an unchecked name, and never remember
-- an owner from an earlier refresh.
function UI.Thumper.GetKind(info, thumperId)
	if info.hostile or info.damageable then
		return "hostile", nil
	end
	local ownerId = info.ownerId
	-- no owner, or the thumper pointing at itself: owner unknown
	if ownerId == nil or UI.Thumper.SameId(ownerId, thumperId) then
		return "other", nil
	end
	if UI.Thumper.SameId(ownerId, Player.GetTargetId()) then
		return "mine", UI.Thumper.CleanName(Player.GetInfo())
	end

	-- is the owner one of my squadmates? (the squad list gives their name)
	local squadName = nil
	local roster = Squad.GetRoster()
	if roster ~= nil and roster.members ~= nil then
		for _, member in pairs(roster.members) do
			if member ~= nil and UI.Thumper.SameId(member.entityId, ownerId) then
				squadName = member.name
				break
			end
		end
	end

	-- look the owner up, but only if the game says that player is available now.
	-- (called directly: the game's UI Lua has no pcall)
	local ownerInfo = nil
	if Game.IsTargetAvailable ~= nil then
		local av = Game.IsTargetAvailable(ownerId)
		if av ~= nil and av ~= false then
			ownerInfo = Game.GetTargetInfo(ownerId)
		end
	end
	local ownerName = UI.Thumper.VerifiedPlayerName(ownerInfo)

	if squadName ~= nil then
		-- if the game also shows the owner right now, the names must match
		if ownerInfo ~= nil and (ownerName == nil or type(squadName) ~= "string"
			or string.lower(ownerName) ~= string.lower(squadName)) then
			return "other", nil
		end
		return "squad", UI.Thumper.CleanName(squadName)
	end

	-- another player: only show the name if the game confirmed it is a real,
	-- friendly player who is here right now, and it is not me
	if ownerName ~= nil then
		local myName = Player.GetInfo()
		if type(myName) ~= "string" or string.lower(myName) ~= string.lower(ownerName) then
			return "other", ownerName
		end
	end
	return "other", nil
end

-- A usable player name, or nil (must be text with something in it, no spaces
-- at the start or end, not a slash command, no odd characters)
function UI.Thumper.CleanName(s)
	if type(s) ~= "string" or #s == 0 or #s > 96 then
		return nil
	end
	if string.find(s, "^%s") or string.find(s, "%s$") or string.sub(s, 1, 1) == "/" then
		return nil
	end
	if string.find(s, "%c") or string.find(s, "<", 1, true) or string.find(s, ">", 1, true) then
		return nil
	end
	return s
end

-- Checks the info the game gives for a thumper's owner.
-- Returns the player's name only if it is a real player character that is
-- here now: not an NPC, not hostile, not a deployable, with a name and a battleframe.
function UI.Thumper.VerifiedPlayerName(u)
	if type(u) ~= "table" or u.type ~= "character" then
		return nil
	end
	if u.isNpc or u.hostile or u.deployableType ~= nil then
		return nil
	end
	if type(u.battleframe) ~= "string" or string.find(u.battleframe, "%S") == nil then
		return nil
	end
	return UI.Thumper.CleanName(u.name)
end

-- Top line of a row: "MOOM" becomes "MOOM's". A name that already ends in
-- 's or 'S is left as it is. No name gives "" (never just "'s").
function UI.Thumper.Possessive(ownerName)
	if type(ownerName) ~= "string" or ownerName == "" then
		return ""
	end
	local ending = string.sub(ownerName, -2)
	if ending == "'s" or ending == "'S" then
		return ownerName
	end
	return ownerName .. "'s"
end

-- Map markers are one line, so they show "Bob's Thumper" when the owner is known
function UI.Thumper.OwnerLabel(ownerName)
	return ownerName .. "'s Thumper"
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
	elseif string.find(w, " iii ", 1, true) or string.find(w, " large ", 1, true)
		or string.find(w, " heavy ", 1, true) or string.find(w, " t3 ", 1, true)
		or string.find(w, " tier 3 ", 1, true) or string.find(w, " 3 ", 1, true) then
		return "T3"
	elseif string.find(w, " ii ", 1, true) or string.find(w, " medium ", 1, true)
		or string.find(w, " improved ", 1, true) or string.find(w, " advanced ", 1, true)
		or string.find(w, " t2 ", 1, true) or string.find(w, " tier 2 ", 1, true)
		or string.find(w, " 2 ", 1, true) then
		return "T2"
	elseif string.find(w, " i ", 1, true) or string.find(w, " small ", 1, true)
		or string.find(w, " light ", 1, true) or string.find(w, " t1 ", 1, true)
		or string.find(w, " tier 1 ", 1, true) or string.find(w, " 1 ", 1, true) then
		return "T1"
	end
	return nil
end

-- Short name for a thumper, like "Personal T2" or "Squad Stock".
-- The game's thumper names look like "Stock Squad Thumper", "Squad Thumper II",
-- "Personal Thumper III" or (on this server) "MEDIUM Squad Thumper".
-- Tier: Stock = the free default thumper. I / Small / Light = T1, II / Medium / Improved = T2, III / Large / Heavy = T3.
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

	-- Names of thumpers I put down: P0-P3 personal, S0-S3 squad. 0 = Stock.
	-- An untiered Personal or Squad thumper counts as Stock.
	if kind == "mine" then
		local letter = "P"
		if who == "Squad" then
			letter = "S"
		end
		local digit = "0"
		if tier == "T1" then
			digit = "1"
		elseif tier == "T2" then
			digit = "2"
		elseif tier == "T3" then
			digit = "3"
		end
		return letter .. digit
	end

	if tier == nil then
		return who .. " Thumper"   -- tier not in the name: do not guess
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
	-- Only what the game tells us right now: no remembered owner or tier
	local kind, ownerName = UI.Thumper.GetKind(info, entry.id)
	if kind == "other" and not UI.Thumper.ShowOthers then
		return nil
	end

	local data = { id = entry.id, seen = entry.seen, kind = kind }

	-- Top line of the row: the owner's player name with 's ("MOOM's"), only
	-- when the owner is known. My own thumper shows "Your".
	-- Empty ("") when the owner is unknown or not confirmed.
	if kind == "mine" then
		data.owner = "Your"
	else
		data.owner = UI.Thumper.Possessive(ownerName)
	end

	-- Second line of the row: the thumper name itself.
	-- Short name for my own thumpers, like "P2" or "S1".
	-- A squadmate's or another player's thumper is just called "Thumper".
	if kind == "mine" then
		data.name = UI.Thumper.ShortName(info.thumper_name, kind, nil)
	else
		data.name = "Thumper"
	end

	-- Map marker title (one line): "Bob's Thumper" when the owner is known,
	-- otherwise the thumper name
	if ownerName ~= nil then
		data.markerName = UI.Thumper.OwnerLabel(ownerName)
	else
		data.markerName = data.name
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
	local ids = { "ThumperOwner", "ThumperName", "ThumperDist", "ThumperArrow", "ThumperHpText", "ThumperCapText" }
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

	-- Owner's player name on the line above, in the same colour as the thumper name
	local ownerLabel = Component.GetWidget("ThumperOwner" .. n)
	if ownerLabel ~= nil then
		local ownerText = d.owner or ""
		if d.kind == "mine" then
			ownerText = "Your"
		else
			ownerText = UI.Thumper.Possessive(ownerText)
		end
		ownerLabel:SetText(ownerText)
		ownerLabel:SetTextColor(nameColour:toRGB())
	end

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
	UI.Thumper.HpFill[n] = math.floor(hp * UI.Thumper.HpBarWidth + 0.5)
	UI.Thumper.SetMaskFill("ThumperHpBar" .. n, UI.Thumper.HpFill[n], 63 + (n - 1) * UI.Thumper.RowHeight)
	Component.GetWidget("ThumperHpBar" .. n):SetParam("tint", hpColour:toRGB())
	local hpText = Component.GetWidget("ThumperHpText" .. n)
	hpText:SetText(math.floor(hp * 100 + 0.5) .. "%")
	hpText:SetTextColor(hpColour:toRGB())

	-- Capacity bar and % (or the state, if it is not thumping yet / any more)
	local cap = math.max(0, math.min(1, d.capacity or 0))
	UI.Thumper.CapFill[n] = math.floor(cap * UI.Thumper.BarWidth + 0.5)
	UI.Thumper.SetMaskFill("ThumperCapBar" .. n, UI.Thumper.CapFill[n], 82 + (n - 1) * UI.Thumper.RowHeight)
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
		{ name = "P2", owner = "You", kind = "mine", health = 1.0, capacity = 0.40, state = "thumping", seconds = 179, distance = 5, angle = 0 },
		{ name = "Thumper", owner = "Squadmate", kind = "squad", health = 0.85, capacity = 0.65, state = "thumping", seconds = 95, distance = 120, angle = 90 },
		{ name = "Thumper", owner = "Player", kind = "other", health = 0.6, capacity = 0.3, state = "thumping", seconds = 60, distance = 200, angle = 200 },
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
				-- (too far for MissingLimit refreshes in a row: stop showing it)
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
		height = UI.Thumper.TopPad + count * UI.Thumper.RowHeight + UI.Thumper.BottomPad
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
	mk:SetTitle(d.markerName or d.name or "Thumper")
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
	local raw = Component.GetSetting(settingName)
	local scale = nil
	if raw ~= nil then scale = tonumber(raw) end
	if scale == nil then
		local v = Component.GetSetting(string.lower(settingName))
		if type(v) == "string" then
			v = string.match(v, "[%d%.]+")
		end
		if v ~= nil then scale = tonumber(v) end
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
		UI.Thumper.SetMaskFill("ThumperHpBar" .. n, UI.Thumper.HpFill[n] or 0, 63 + (n - 1) * UI.Thumper.RowHeight)
		UI.Thumper.SetMaskFill("ThumperCapBar" .. n, UI.Thumper.CapFill[n] or 0, 82 + (n - 1) * UI.Thumper.RowHeight)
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
end

function OnThumperLost(args)
	if args ~= nil and args.type == "resourcenode" then
		UI.Thumper.List[tostring(args.entityId)] = nil
		UI.Thumper.DestroyMarker(tostring(args.entityId))
		UI.Thumper.Refresh()
	end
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
end

-- The Thumper Monitor panel can be moved and resized in layout mode
InterfaceOptions.AddMovableFrame({
	frame = Component.GetFrame("ThumperInfo"),
	label = "Thumper Monitor",
	scalable = true,
})

local function IBThumper_UpdateMobility()
	if InterfaceOptions.DisableFrameMobility ~= nil then
		local f = Component.GetFrame("ThumperInfo")
		if f ~= nil then
			InterfaceOptions.DisableFrameMobility(f, not UI.Thumper.Info.Enabled)
		end
	end
end

local function IBThumper_HandleOption(id, val)
	if id == "__LOADED" then
		TH_OptionsLoaded = true
		UI.Thumper.Black12 = Component.GetWidget("Black12")
		IBThumper_UpdateMobility()
		UI.Thumper.Refresh()
	elseif id == "__DISPLAY" then
		UI.Thumper.LayoutShown = (val == true)
		UI.Thumper.Refresh()
	elseif id == "ThumperEnabled" then
		UI.Thumper.Info.Enabled = (val == true or val == "true")
		IBThumper_UpdateMobility()
		UI.Thumper.Refresh()
	elseif id == "ThumperBackGround" then
		UI.Thumper.ShowBackground = (val == true or val == "true")
		UI.Thumper.UpdateVisibility()
	elseif id == "BackGroundOpacity" then
		ApplyThumperBackgroundOpacity(val)
	elseif id == "ThumperDistance" then
		UI.Thumper.ShowDistance = (val == true or val == "true")
		UI.Thumper.Refresh()
	elseif id == "ThumperOthers" then
		UI.Thumper.ShowOthers = (val == true or val == "true")
		UI.Thumper.Refresh()
	elseif id == "ThumperVehicle" then
		UI.Thumper.Info.ShowInVehicle = (val == true or val == "true")
		UI.Thumper.UpdateVisibility()
	elseif id == "ThumperMax" then
		UI.Thumper.MaxShown = math.max(1, math.min(3, tonumber(val) or 3))
		UI.Thumper.Refresh()
	elseif id == "ThumperMapMarkers" then
		UI.Thumper.ShowMapMarkers = (val == true or val == "true")
		UI.Thumper.Refresh()
	elseif id == "ResetThumperPos" then
		if TH_OptionsLoaded then
			Component.PostMessage(Component.GetInfo() .. ":_Liaison", "ApplyDefaults", "")
		end
	end
end

-- One-time settings migration from legacy core InfoBucket (infobucket.json)
local TH_MIGRATE_OPT_IDS = {
	["option-checkbox:thumperenabled"] = "ThumperEnabled",
	["option-checkbox:thumperbackground"] = "ThumperBackGround",
	["option-slider:backgroundopacity"] = "BackGroundOpacity",
	["option-checkbox:thumperdistance"] = "ThumperDistance",
	["option-checkbox:thumperothers"] = "ThumperOthers",
	["option-checkbox:thumpervehicle"] = "ThumperVehicle",
	["option-slider:thumpermax"] = "ThumperMax",
	["option-checkbox:thumpermapmarkers"] = "ThumperMapMarkers",
}

local function IBThumper_RequestMigration()
	if not Component.GetSetting("IB_MigratedFromCore") then
		Component.GenerateEvent("IB_MIGRATE_REQUEST", { section = "thumper" })
	end
end

function IBThumper_OnMigrateReady()
	IBThumper_RequestMigration()
end

function IBThumper_OnMigrateData(args)
	if args == nil or args.section ~= "thumper" then return end
	if Component.GetSetting("IB_MigratedFromCore") then return end
	local data = nil
	if type(args.payload) == "string" and args.payload ~= "" and jsontotable ~= nil then
		data = jsontotable(args.payload)
	elseif type(args.payload) == "table" then
		data = args.payload
	end
	if type(data) == "table" then
		local frame = Component.GetFrame("ThumperInfo")
		for key, val in pairs(data) do
			local lkey = string.lower(tostring(key))
			Component.SaveSetting(lkey, val)
			local optId = TH_MIGRATE_OPT_IDS[lkey]
			if optId ~= nil then
				Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", tostring({ id = optId, value = val }))
				IBThumper_HandleOption(optId, val)
			elseif lkey == "framedims:thumperinfo" and frame ~= nil and type(val) == "table" and val.Xbound ~= nil and val.Ybound ~= nil then
				frame:SetDims(val.Xbound .. ":" .. val.Xpct .. "%; " .. val.Ybound .. ":" .. val.Ypct .. "%; height:_; width:_;")
			elseif lkey == "framescale:thumperinfo" and frame ~= nil then
				local sc = tonumber(val)
				if sc ~= nil and sc > 0 then
					frame:SetParam("ScaleX", sc / 100)
					frame:SetParam("ScaleY", sc / 100)
				end
			end
		end
		UI.Thumper.UpdateMaskScale()
		UI.Thumper.Refresh()
	end
	Component.SaveSetting("IB_MigratedFromCore", true)
end

function IBThumper_OnComponentLoad()
	local f = Component.GetFrame("ThumperInfo")
	if f ~= nil then f:Hide() end
	InterfaceOptions.SetCallbackFunc(function(id, val)
		IBThumper_HandleOption(id, val)
	end, "InfoBucket Thumper")
	IBRestoreFrameScale(f, "FrameScale:ThumperInfo")
	IBThumper_RequestMigration()
end

function IBThumper_OnPlayerReady()
	UI.Thumper.Scan()
end

function IBThumper_OnHudShow(args)
	if args ~= nil and args.reticle_scope == nil then
		UI.General.HudShow = (args.show == true)
	end
	UI.Thumper.UpdateVisibility()
end

function IBThumper_OnEnterVehicle()
	UI.Player.IsInVehicle = true
	UI.Thumper.UpdateVisibility()
end

function IBThumper_OnExitVehicle()
	UI.Player.IsInVehicle = false
	UI.Thumper.UpdateVisibility()
end

function IBThumper_OnEnterTurret()
	UI.Player.IsInVehicle = true
	UI.Thumper.UpdateVisibility()
end

function IBThumper_OnExitTurret()
	UI.Player.IsInVehicle = false
	UI.Thumper.UpdateVisibility()
end

function IBThumper_OnSeatChange(args)
	if args ~= nil and args.isDriver ~= nil then
		UI.Player.IsInVehicle = true
	end
	UI.Thumper.UpdateVisibility()
end
