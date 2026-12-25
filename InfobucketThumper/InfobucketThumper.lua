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
require "lib/lib_Slash"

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

InterfaceOptions.StartGroup({ id = "ThumperEnabled", label = "Enable Thumper Monitor", checkbox = true, default = true, subtab = {"General"} })
InterfaceOptions.AddCheckBox({ id = "ThumperBackGround", label = "Show background", default = true, subtab = {"General"} })
InterfaceOptions.AddSlider({ id = "BackGroundOpacity", label = "Background darkness", default = 100, min = 10, max = 100, inc = 5, suffix = "%", subtab = {"General"} })
InterfaceOptions.AddCheckBox({ id = "ThumperDistance", label = "Show distance", default = true, subtab = {"General"} })
InterfaceOptions.AddCheckBox({ id = "ThumperOthers", label = "Show other players' thumpers", default = true, subtab = {"General"} })
InterfaceOptions.AddCheckBox({ id = "ThumperVehicle", label = "Show while in a vehicle", default = true, subtab = {"General"} })
InterfaceOptions.AddSlider({ id = "ThumperMax", label = "Most thumpers to show", default = 3, min = 1, max = 3, inc = 1, subtab = {"General"} })
InterfaceOptions.AddCheckBox({ id = "ResetThumperPos", label = "Reset position and scale", default = false, subtab = {"General"}, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets." })
InterfaceOptions.StopGroup({ subtab = {"General"} })

InterfaceOptions.StartGroup({ label = "Map", subtab = {"Map"} })
InterfaceOptions.AddCheckBox({ id = "ThumperMapMarkers", label = "Show map markers", default = true, subtab = {"Map"}, tooltip = "Show a live thumper marker on the world map and mini-map for each thumper in the Thumper Monitor." })
InterfaceOptions.AddCheckBox({ id = "ThumperMapRing", label = "Show 100 m spacing ring", default = true, subtab = {"Map"}, tooltip = "Draw a ring on the world map around each thumper in the Thumper Monitor. The ring is 100 m from the thumper in every direction: the closest another thumper can be placed. On by default. You can also switch it with /ibthumper ring." })
InterfaceOptions.StopGroup({ subtab = {"Map"} })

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
	ShowMapRing = true,      -- 100 m spacing ring on the world map (on by default)
	Rings = {},              -- tostring(thumper id) -> { frame, anchor, art, x, y, colour }
	MapRingRadius = 100,     -- metres from the thumper to the ring (100 m spacing limit)
	MapRingPxPerM = 64,      -- the game draws 64 pixels of a TrackingFrame as 1 metre at scale 1
	MapRingFramePx = 64,     -- ring frame is 64 x 64 pixels = 1 x 1 metre at scale 1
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

-- Dynamic font fallback for owner player names (same check as Core Chat's IBCHAT_FONTFB).
-- Eurostile Demi has no Cyrillic. An owner line switches to Ubuntu Medium when its
-- text has a character Demi cannot draw, and switches back to Demi when the slot
-- shows a supported name again. Self-contained: does not need Core Chat loaded.
UI.Thumper.FontFB = {}
-- Extra characters Demi can draw, besides ASCII 0x20-0x7E and Latin-1 0xA0-0xFF.
UI.Thumper.FontFB.extra = {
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

function UI.Thumper.FontFB.Supported(cp)
	if cp == nil then return false end
	if cp < 0x20 then return true end
	if cp >= 0x20 and cp <= 0x7E then return true end
	if cp >= 0xA0 and cp <= 0xFF then return true end
	return UI.Thumper.FontFB.extra[cp] == true
end

-- True when text has a character Eurostile Demi cannot draw.
function UI.Thumper.FontFB.Needs(text)
	if type(text) ~= "string" or text == "" then return false end
	local i = 1
	local n = string.len(text)
	while i <= n do
		local b1 = string.byte(text, i)
		if b1 < 0x80 then
			if b1 == 0x7F then return true end
			i = i + 1
		else
			local cp, len = nil, 1
			local b2 = string.byte(text, i + 1)
			local b3 = string.byte(text, i + 2)
			local b4 = string.byte(text, i + 3)
			if b1 >= 0xC2 and b1 <= 0xDF and b2 ~= nil and b2 >= 0x80 and b2 <= 0xBF then
				cp = (b1 - 0xC0) * 64 + (b2 - 0x80)
				len = 2
			elseif b1 >= 0xE0 and b1 <= 0xEF and b2 ~= nil and b3 ~= nil
				and b2 >= 0x80 and b2 <= 0xBF and b3 >= 0x80 and b3 <= 0xBF then
				cp = (b1 - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80)
				len = 3
			elseif b1 >= 0xF0 and b1 <= 0xF4 and b2 ~= nil and b3 ~= nil and b4 ~= nil
				and b2 >= 0x80 and b2 <= 0xBF and b3 >= 0x80 and b3 <= 0xBF and b4 >= 0x80 and b4 <= 0xBF then
				cp = (b1 - 0xF0) * 262144 + (b2 - 0x80) * 4096 + (b3 - 0x80) * 64 + (b4 - 0x80)
				len = 4
			end
			if cp == nil or not UI.Thumper.FontFB.Supported(cp) then return true end
			i = i + len
		end
	end
	return false
end

-- Owner lines use Demi_11 (XML). SetFont can clear a widget's text, so call this
-- before SetText. Always sets the font, so a reused slot goes back to Demi_11.
function UI.Thumper.FontFB.ApplyOwner(widget, text)
	if widget == nil or widget.SetFont == nil then return end
	if UI.Thumper.FontFB.Needs(text) then
		widget:SetFont("UbuntuMedium_11")
	else
		widget:SetFont("Demi_11")
	end
end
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
		-- Cyrillic / unsupported owner names fall back to Ubuntu Medium (before SetText)
		UI.Thumper.FontFB.ApplyOwner(ownerLabel, ownerText)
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
	-- 100 m spacing rings for the same thumpers (only while the ring option is on)
	UI.Thumper.UpdateRings(realRows)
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


--------------------------------------------------------------------------------
-- 100 m spacing rings (world map)
-- A ring around each thumper the Thumper Monitor shows, 100 m from the thumper
-- in every direction (200 m across). That is the closest another thumper can be
-- placed, so the ring shows where the next thumper may go.
-- On by default. Switch: Interface Options "Show 100m spacing ring", or /ibthumper ring.
--
-- How it is drawn (fix: same setup as the stock Heatmap spots, which are drawn
-- on the world map by a separate component): a TrackingFrame left in its default
-- scene, its own anchor bound to the world and placed at the thumper's world
-- position, facing the map camera (LookAt "screen"). The world map shows these
-- frames and they grow and shrink with the map zoom, so the ring always covers
-- the same patch of ground.
-- (The first version put the frame in the "map" scene, like the stock resource
-- scan circles. Those are made by the WorldMap component itself; a frame made by
-- an addon in the "map" scene never showed up on the map.)
-- Size: the frame is 64 x 64 pixels, which the game draws as 1 x 1 metre at
-- scale 1 (measured earlier for the Deployables ground ring). Scaling the
-- frame's anchor by the diameter (200) makes it 200 m across.
-- The ring is only shown while the world map is open (ON_WORLD_MAP_TOGGLED),
-- so it never floats in the 3D world view.
-- It is not a MapMarker, so it has no icon, no tooltip and takes no map clicks,
-- and the normal thumper map markers stay exactly as they are.
--------------------------------------------------------------------------------

-- Diagnostic line in console.log (Firefall's log()). Always written, so the
-- next reload shows exactly what the ring code did.
function UI.Thumper.RingLog(msg)
	if type(log) == "function" then
		log("[IBThumperRing] " .. tostring(msg))
	end
end

-- Short text of an event's args, for the log
function UI.Thumper.RingLogArgs(args)
	if type(args) ~= "table" then
		return tostring(args)
	end
	local parts = {}
	for k, v in pairs(args) do
		parts[#parts + 1] = tostring(k) .. "=" .. tostring(v)
	end
	table.sort(parts)
	return "{" .. table.concat(parts, ", ") .. "}"
end

-- true / "true" / 1 all count as on
function UI.Thumper.RingTruthy(v)
	return v == true or v == "true" or v == 1
end

-- Read the saved "Show 100m spacing ring" checkbox ourselves.
-- The Interface Options callback normally sets it, but reading the saved value
-- directly means the ring is on after /reloadui even if that callback is late.
function UI.Thumper.ReadSavedMapRing(where)
	local saved = nil
	if Component.GetSetting ~= nil then
		saved = Component.GetSetting("option-checkbox:thumpermapring")
	end
	if saved ~= nil then
		-- the user chose on or off before: keep that choice (false / "false" stays off)
		UI.Thumper.ShowMapRing = UI.Thumper.RingTruthy(saved)
	else
		-- never saved: on by default
		UI.Thumper.ShowMapRing = true
	end
	UI.Thumper.RingLog("load (" .. tostring(where) .. "): saved option-checkbox:thumpermapring="
		.. tostring(saved) .. ", mapRingEnabled=" .. tostring(UI.Thumper.ShowMapRing))
end

-- Is the world map open right now?
-- Game.IsWorldMapVisible() is used as a yes/no value (stock Heatmap.lua line 174
-- does the same), not compared with == true, so a 1 from the game still counts.
-- The ON_WORLD_MAP_TOGGLED event (args.active, see stock Radar.lua line 248)
-- is also remembered, and either one saying "open" counts as open.
function UI.Thumper.IsMapOpen()
	-- after ON_WORLD_MAP_TOGGLED, trust what the event said (args.active)
	if UI.Thumper.MapOpen ~= nil then
		return UI.Thumper.RingTruthy(UI.Thumper.MapOpen)
	end
	if Game.IsWorldMapVisible ~= nil then
		return UI.Thumper.RingTruthy(Game.IsWorldMapVisible())
	end
	return false
end

function UI.Thumper.DestroyRing(key)
	local r = UI.Thumper.Rings[key]
	if r == nil then
		return
	end
	UI.Thumper.Rings[key] = nil
	if r.frame ~= nil then
		Component.RemoveFrame(r.frame)   -- also removes the frame's own anchor
	end
end

function UI.Thumper.DestroyAllRings()
	for key in pairs(UI.Thumper.Rings) do
		UI.Thumper.DestroyRing(key)
	end
end

-- Makes the ring for one thumper. Returns nil if the game cannot create it.
function UI.Thumper.CreateRing(key)
	if Component.CreateFrame == nil then
		return nil
	end
	local frame = Component.CreateFrame("TrackingFrame")
	if frame == nil then
		return nil
	end
	local px = UI.Thumper.MapRingFramePx
	frame:SetBounds(-px / 2, -px / 2, px, px)
	-- "map" scene: the scene the full world map draws. Stock map circles use it:
	-- WorldMap_ResourceScans.lua lines 87 and 94 (FRAME:SetScene("map"),
	-- RAD_FRAME:SetScene("map")) and map markers, MapMarker_Handler.lua line 417
	-- (RMARKER.TFRAME:SetScene("map")). The "world" scene drew the ring in the 3D
	-- view, but not on the full world map.
	if frame.SetScene ~= nil then
		frame:SetScene("map")
	end
	frame:SetParam("cullalpha", 1)
	-- (no frame:SetEatsMice here: no stock or addon code uses that method, and the
	-- ring art already has eatsmice:false, so the ring never takes map clicks)
	local fa = frame:GetAnchor()
	-- A default world frame stands upright. Lay it flat on the ground with a
	-- 90 degree turn around X, the same way the flat ground ring and the stock
	-- resource scan radius (WorldMap_ResourceScans.lua line 97) do it.
	-- No LookAt("screen"): that would turn the ring to face the camera again.
	if fa.SetParam ~= nil then
		fa:SetParam("rotation", { axis = { x = 1, y = 0, z = 0 }, angle = 90 })
	end
	-- 1 m frame x diameter = ring diameter in metres (2 x 100 m radius)
	local scale = UI.Thumper.MapRingRadius * 2 * UI.Thumper.MapRingPxPerM / px
	fa:SetParam("scale", { x = scale, y = scale, z = scale })
	local art = Component.CreateWidget('<StillArt name="IBThumperRing" dimensions="dock:fill" style="texture:ThumperMapRing; eatsmice:false"/>', frame)
	local r = { frame = frame, anchor = fa, art = art, scale = scale }
	UI.Thumper.Rings[key] = r
	frame:Show(false)   -- shown by ShowRingFrame only while the world map is open
	r.shown = false
	UI.Thumper.RingLog("ring frame created: id=" .. tostring(key) .. ", scale=" .. tostring(scale)
		.. " (radius " .. tostring(UI.Thumper.MapRingRadius) .. " m), texture=ThumperMapRing, art="
		.. tostring(art ~= nil) .. ", scene=" .. tostring(frame.scene or "map") .. ", flat=rotation X 90"
		.. ", mapOpen=" .. tostring(UI.Thumper.IsMapOpen()))
	return r
end

-- Rings are only shown while the world map is open (MadBuffoon: "I only want
-- to see it on the map").
function UI.Thumper.ShowRingFrame(r)
	if r == nil or r.frame == nil then
		return
	end
	local show = (r.placed == true) and UI.Thumper.IsMapOpen()
	if r.shown ~= show then
		r.frame:Show(show)
		r.shown = show
		local id = "?"
		for key, rr in pairs(UI.Thumper.Rings) do
			if rr == r then
				id = key
			end
		end
		UI.Thumper.RingLog("ring shown changed: id=" .. tostring(id) .. ", show=" .. tostring(show)
			.. ", scene=" .. tostring(r.frame.scene or "map") .. ", mapOpen=" .. tostring(UI.Thumper.IsMapOpen())
			.. ", placed=" .. tostring(r.placed == true) .. ", x,y,z=" .. tostring(r.x) .. "," .. tostring(r.y)
			.. "," .. tostring(r.z) .. ", scale=" .. tostring(r.scale))
	end
end

function UI.Thumper.ShowAllRingFrames()
	for key, r in pairs(UI.Thumper.Rings) do
		UI.Thumper.ShowRingFrame(r)
	end
end

-- World map opened or closed
function IBThumper_OnWorldMapToggled(args)
	local T = UI.Thumper
	if args ~= nil and args.active ~= nil then
		T.MapOpen = T.RingTruthy(args.active)
	elseif args ~= nil and args.open ~= nil then
		T.MapOpen = T.RingTruthy(args.open)
	elseif args ~= nil and args.show ~= nil then
		T.MapOpen = T.RingTruthy(args.show)
	elseif args ~= nil and args.visible ~= nil then
		T.MapOpen = T.RingTruthy(args.visible)
	end
	local gameVis = nil
	if Game.IsWorldMapVisible ~= nil then
		gameVis = Game.IsWorldMapVisible()
	end
	local n = 0
	for key in pairs(T.Rings) do
		n = n + 1
	end
	T.RingLog("world map toggled: args=" .. T.RingLogArgs(args) .. ", Game.IsWorldMapVisible()="
		.. tostring(gameVis) .. ", mapOpen=" .. tostring(T.IsMapOpen()) .. ", mapRingEnabled="
		.. tostring(T.ShowMapRing) .. ", rings=" .. tostring(n))
	T.ShowAllRingFrames()
end

-- Creates or updates the ring for one shown thumper
function UI.Thumper.UpdateRing(d)
	local key = tostring(d.id)
	local r = UI.Thumper.Rings[key]
	if r == nil then
		r = UI.Thumper.CreateRing(key)
	end
	if r == nil then
		return
	end
	-- position: the thumper's own position (same as the thumper map markers)
	local at = nil
	if Game.GetTargetBounds ~= nil then
		at = Game.GetTargetBounds(d.id)
	end
	-- Attach the ring straight to the thumper, like the working Deployables ground
	-- ring. Bound to the entity, translation is an offset from the thumper, so the
	-- ring sits 1 m above the thumper's base and follows it.
	if r.placed ~= true and r.anchor.BindToEntity ~= nil and d.id ~= nil then
		r.anchor:BindToEntity(d.id)
		r.anchor:SetParam("translation", { x = 0, y = 0, z = 1 })
		r.boundEntity = true
		r.placed = true
		if at ~= nil and at.x ~= nil then
			r.x, r.y, r.z = at.x, at.y, at.z or 0
		end
		UI.Thumper.RingLog("ring attached to thumper: id=" .. tostring(key) .. ", thumper x,y,z="
			.. tostring(at and at.x) .. "," .. tostring(at and at.y) .. "," .. tostring(at and at.z))
	elseif r.placed ~= true and at ~= nil and at.x ~= nil and at.y ~= nil then
		-- cannot attach: put the ring at the thumper's world position instead
		r.anchor:SetParam("translation", { x = at.x, y = at.y, z = (at.z or 0) + 1 })
		r.x, r.y, r.z = at.x, at.y, at.z or 0
		r.placed = true
	end
	UI.Thumper.ShowRingFrame(r)
	-- colour: same as the thumper's map marker and row (green / blue / white)
	local colour = UI.Thumper.MarkerColour[d.kind] or "#FFFFFF"
	if r.art ~= nil and r.colour ~= colour then
		r.art:SetParam("tint", colour)
		r.colour = colour
	end
end

-- shown = the thumper rows the panel is showing right now
function UI.Thumper.UpdateRings(shown)
	local want = {}
	if UI.Thumper.ShowMapRing and UI.Thumper.Info.Enabled then
		for _, d in ipairs(shown) do
			if d.id ~= nil then
				want[tostring(d.id)] = d
			end
		end
	end
	for key in pairs(UI.Thumper.Rings) do
		if want[key] == nil then
			UI.Thumper.DestroyRing(key)
		end
	end
	for key, d in pairs(want) do
		UI.Thumper.UpdateRing(d)
	end
	local keys = {}
	for key in pairs(want) do
		keys[#keys + 1] = key
	end
	table.sort(keys)
	local sig = tostring(UI.Thumper.ShowMapRing) .. "|" .. table.concat(keys, ",")
	if sig ~= UI.Thumper.RingWantSig then
		UI.Thumper.RingWantSig = sig
		local n = 0
		for key in pairs(UI.Thumper.Rings) do
			n = n + 1
		end
		UI.Thumper.RingLog("rings update: mapRingEnabled=" .. tostring(UI.Thumper.ShowMapRing)
			.. ", monitorEnabled=" .. tostring(UI.Thumper.Info.Enabled) .. ", thumpers shown="
			.. tostring(#keys) .. " [" .. table.concat(keys, ",") .. "], rings=" .. tostring(n))
	end
end

-- Switch the rings on or off (saved, so it stays the same after /reloadui)
function UI.Thumper.SetMapRing(on, fromSlash)
	UI.Thumper.ShowMapRing = (on == true)
	if fromSlash then
		-- keep the Interface Options checkbox and its saved value in step
		Component.SaveSetting("option-checkbox:thumpermapring", UI.Thumper.ShowMapRing)
		Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", tostring({ id = "ThumperMapRing", value = UI.Thumper.ShowMapRing }))
	end
	if not UI.Thumper.ShowMapRing then
		UI.Thumper.DestroyAllRings()
	end
	UI.Thumper.Refresh()
end

-- Show a short line in the chat box
function UI.Thumper.Chat(msg)
	if Component.GenerateEvent ~= nil then
		Component.GenerateEvent("MY_SYSTEM_MESSAGE", { text = "[InfoBucket Thumper] " .. tostring(msg) })
	end
end

-- Status lines for /ibthumper ring status (and after switching the ring)
function UI.Thumper.RingStatusLines()
	local lines = {}
	local shown = 0
	for id, entry in pairs(UI.Thumper.List) do
		local d = UI.Thumper.Read(entry)
		if d ~= nil and not UI.Thumper.IsTooFar(entry, d) then
			shown = shown + 1
		end
	end
	local n = 0
	for key in pairs(UI.Thumper.Rings) do
		n = n + 1
	end
	table.insert(lines, "100m spacing ring is " .. (UI.Thumper.ShowMapRing and "on" or "off")
		.. ". Thumpers tracked: " .. tostring(shown)
		.. ". Rings created: " .. tostring(n)
		.. ". World map open: " .. (UI.Thumper.IsMapOpen() and "yes" or "no") .. ".")
	for key, r in pairs(UI.Thumper.Rings) do
		local pos = "?"
		if r.x ~= nil then
			pos = string.format("%.0f, %.0f, %.0f", r.x, r.y or 0, r.z or 0)
		elseif r.boundEntity then
			pos = "attached to the thumper"
		end
		table.insert(lines, "Ring " .. tostring(key) .. ": position " .. pos
			.. ", scale " .. tostring(r.scale) .. " (radius " .. tostring(UI.Thumper.MapRingRadius) .. " m)"
			.. ", drawn: " .. (r.shown and "yes" or "no") .. ".")
	end
	return lines
end

function UI.Thumper.ChatRingStatus()
	for _, line in ipairs(UI.Thumper.RingStatusLines()) do
		UI.Thumper.Chat(line)
	end
end

-- Slash command: /ibthumper ring  (switches the rings on or off)
--                /ibthumper ring on | off
function IBThumper_HandleSlash(args)
	local cmd = ""
	local val = ""
	if type(args) == "table" then
		cmd = string.lower(tostring(args[1] or ""))
		val = string.lower(tostring(args[2] or ""))
		if cmd == "" and type(args.text) == "string" then
			local a, b = string.match(args.text, "^%s*(%S*)%s*(%S*)")
			cmd = string.lower(a or "")
			val = string.lower(b or "")
		end
	elseif type(args) == "string" then
		local a, b = string.match(args, "^%s*(%S*)%s*(%S*)")
		cmd = string.lower(a or "")
		val = string.lower(b or "")
	end
	if cmd == "ring" or cmd == "rings" then
		if val == "status" then
			UI.Thumper.Refresh()
			UI.Thumper.ChatRingStatus()
			return
		end
		local on
		if val == "on" then
			on = true
		elseif val == "off" then
			on = false
		else
			on = not UI.Thumper.ShowMapRing
		end
		UI.Thumper.SetMapRing(on, true)
		UI.Thumper.Chat(on and "100m spacing ring on." or "100m spacing ring off.")
		UI.Thumper.ChatRingStatus()
		return
	end
	UI.Thumper.Chat("Commands: /ibthumper ring (switch the 100m spacing ring on or off) | /ibthumper ring on | /ibthumper ring off. The ring is "
		.. (UI.Thumper.ShowMapRing and "on" or "off") .. " now.")
end

if type(LIB_SLASH) == "table" and type(LIB_SLASH.BindCallback) == "function" then
	LIB_SLASH.BindCallback({
		slash_list = "ibthumper",
		description = "InfoBucket Thumper: /ibthumper ring (switch the 100m spacing ring on or off), /ibthumper ring status",
		func = function(args) IBThumper_HandleSlash(args) end,
	})
end

-- Before /reloadui: remove all markers and rings so none are left behind
function OnPreReloadUI(args)
	UI.Thumper.DestroyAllMarkers()
	UI.Thumper.DestroyAllRings()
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
	local at = nil
	if Game.GetTargetBounds ~= nil then
		at = Game.GetTargetBounds(id)
	end
	UI.Thumper.RingLog("thumper added: id=" .. tostring(id) .. ", name=" .. tostring(info.thumper_name)
		.. ", x,y,z=" .. tostring(at and at.x) .. "," .. tostring(at and at.y) .. "," .. tostring(at and at.z)
		.. ", mapRingEnabled=" .. tostring(UI.Thumper.ShowMapRing))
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
		UI.Thumper.DestroyRing(tostring(args.entityId))
		UI.Thumper.RingLog("thumper removed: id=" .. tostring(args.entityId))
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
	elseif id == "ThumperMapRing" then
		UI.Thumper.RingLog("option ThumperMapRing from Interface Options: " .. tostring(val))
		UI.Thumper.SetMapRing(val == true or val == "true" or val == 1, false)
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
	end, "Infobucket Thumper")
	IBRestoreFrameScale(f, "FrameScale:ThumperInfo")
	IBThumper_RequestMigration()
	UI.Thumper.ReadSavedMapRing("component load")
end

function IBThumper_OnPlayerReady()
	UI.Thumper.ReadSavedMapRing("player ready")
	UI.Thumper.Scan()
	UI.Thumper.Refresh()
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
