-- Infobucket Missions v0.5.0
-- internal version 1.0.2 | 2026-12-28 | Default Daily Missions option to on
-- Standalone addon. The stock Current Activities bar is hidden by this addon's own
-- "Hide Current Activities bar" option (MY_ACTIVITY_TRACKER_CLEAR), not by a core edit.
-- Standalone Firefall UI addon for ARES-35 (no dependency on World Event Cache).
--
-- What it does (in plain English):
--   1. Watches map markers for ARES missions and world events.
--   2. Skips clutter markers (sub-objects, unnamed encounters, deposits, terminals, SIN towers).
--   3. Shows the nearest mission by default (1 row), expandable downward up to 10 rows
--      via Interface Options or /ibm count <1-10>.
--   4. Pins any event mentioning "world boss" to the very top of the list and shows
--      a live countdown timer to the left of it (parsed from text like "about 5 min").
--   5. Shows a compact starting target badge parsed from the description
--      (for example "2 pods", "3 burrows", "5 parts", "150s", or "3 datapads").
--
-- New in v0.2.0:
--   6. Each row has the same direction arrow circle as the Thumper Monitor and the
--      Squad panel (same texture, same turning math, updated 10 times a second).
--   7. The window uses the same faded SoftPanel background and the same fonts
--      (Bold_15 titles, Bold_13 numbers, drop shadows) as those two panels.
--   8. Live sub-objective progress, shown as what is LEFT, e.g. 6/6 -> 5/6 -> 4/6.
--      It uses the game's own objective text (Game.GetEncounterUiFields, the same
--      text the Activities tracker shows) when the game has it, and otherwise counts
--      the small sub-objective markers (Objective Container, Thumper Part,
--      Melding Shard) inside a radius around the mission.
--
-- Zero core game file edits. Written in Lua 5.1 with no pcall, xpcall, io., or os.

require "string"
require "math"
require "table"
require "lib/lib_Slash"
require "lib/lib_InterfaceOptions"
require "lib/lib_MapMarker"   -- v0.4.0: cyan waypoint rings on the world map + radar
require "lib/lib_TextFormat"  -- v1.0.4: two colors in the "N active" header count (stock library)

-- One single top-level local table holds all addon state, settings, and helper functions.
local IBM = {
	VERSION = "0.5.0",

	-- Row limits (default 1 row, expandable downward up to 10)
	MIN_ROWS = 1,
	MAX_ROWS_LIMIT = 10,
	DEFAULT_MAX_ROWS = 3,       -- v0.5.0: show 3 missions by default

	-- Timing settings (all counted in plain integer seconds from our single 1-second timer;
	-- we never do math on System.GetClientTime() because it returns a handle in ARES-35).
	SCAN_INTERVAL_SECS = 5,     -- background rescan every 5 seconds
	RETRY_INTERVAL_SECS = 10,   -- retry missing encounter info every 10 seconds
	MAX_INFO_RETRIES = 6,       -- after 6 tries per encounter, keep asking slowly
	INFO_SLOW_RETRY_SECS = 30,  -- slow retry spacing for missing descriptions
	MISS_REMOVE_COUNT = 2,      -- drop an active marker after missing 2 polls in a row

	-- Layout dimensions (must match InfobucketMissions.xml)
	FRAME_PAD_HEIGHT = 50,      -- top area with header (34) + bottom SoftPanel fade padding (16)
	ROW_STEP = 50,              -- 48px row + 2px gap
	SUB_LINE_PX = 20,           -- v0.2.5: measured Demi_11 line pitch in game is 20 px (was 16)
	MAX_DESC_LINES = 3,         -- v0.2.4: wrapped descriptions use at most 3 lines
	BODY_LEFT_NORMAL = 74,      -- v0.2.6: card starts at x=60, text 14 px inside it       -- row text left edge when no boss timer badge is shown
	BODY_LEFT_BOSS = 132,       -- v0.2.6: text left edge when the 64 px left timer box is shown        -- row text left edge when the 56px boss timer sits on the left
	-- Right edge of the text area. Leaves room for the 34px arrow ring (4px from the
	-- list's right edge) plus an 8px gap, so distance text never touches the ring.
	BODY_RIGHT = "100%-14",     -- v0.2.6: text ends 14 px inside the card right edge (x=526)

	-- v0.2.0 arrow settings (same as Thumper Monitor / Squad)
	ARROW_SIGN = 1,             -- 1 = arrow turns clockwise when the mission is to the right
	ARROW_TICK_SECS = 0.1,      -- arrows turn 10 times a second

	-- v0.2.0 sub-objective progress settings
	-- Real data: burrow "Objective Container" markers were 12-30 m from their mission,
	-- crashed thumper "Thumper Part" markers 30-75 m. 80 m covers both.
	DEFAULT_RADIUS = 80,
	MIN_RADIUS = 20,
	MAX_RADIUS = 200,
	-- Small sub markers were first seen when the player was up to about 121 m away.
	-- Farther than this we keep the last known count instead of dropping to 0.
	SUB_VIEW_RANGE = 130,

	-- Saved setting keys (separate from World Event Cache)
	SETTING_MAX_ROWS = "ibm_max_rows",
	SETTING_HIDDEN = "ibm_hidden",
	SETTING_ENABLED = "ibm_enabled",   -- v0.5.0: master Enable Infobucket Missions switch
	OPT_SLIDER_MAX = "Option-slider:MaxMissions",
	OPT_CHECK_SHOW = "Option-checkbox:ShowTracker",
	SETTING_RADIUS = "ibm_radius",
	SETTING_HIDE_ACTIVITIES = "ibm_hide_activities",   -- Hide Current Activities bar (default on)
	SETTING_DESC = "ibm_descriptions",   -- v0.2.2: saved descriptions by encounter id
	MAX_SAVED_DESC = 60,
	OPT_SLIDER_RADIUS = "Option-slider:SubRadius",

	-- Colors: text uses 6-digit hex (no #); StillArt tints use #RRGGBB
	COLOR_WHITE = "FFFFFF",
	COLOR_BOSS_TITLE = "FFE082",
	COLOR_WARBRINGER_TITLE = "FF8585",
	COLOR_TORNADO_TITLE = "C89EFF",      -- v0.2.6: light purple for Melding Tornado rows   -- v0.2.4: light red for Chosen Warbringer rows
	COLOR_SUB = "C8D8E8",
	COLOR_DIST = "B8D4E8",
	COLOR_BADGE = "38E8FF",
	COLOR_TIMER_NORMAL = "FFCC33",
	COLOR_TIMER_URGENT = "FF6644",
	COLOR_TIMER_LIVE = "66FF88",
	TINT_ROW_NORMAL = "#FFFFFF",
	TINT_ROW_BOSS = "#FFAA22",
	TINT_ROW_WARBRINGER = "#FF6A6A",
	TINT_ROW_TORNADO = "#A66BFF",        -- v0.2.6: subtle purple row stripe
	TINT_BORDER_NORMAL = "#FFCC33",
	TINT_BORDER_URGENT = "#FF6644",
	TINT_BORDER_LIVE = "#66FF88",

	-- Clutter filter config table: edit here to skip or allow marker types.
	-- Note: any marker mentioning "world boss" ALWAYS bypasses this filter.
	SKIP_TYPES = {
		["58"] = true,  -- unnamed "Encounter <id>" markers
		["66"] = true,  -- sub-objects (Thumper Part, Objective Container)
		["67"] = true,  -- Surface Deposit
		["70"] = true,  -- terminals (e.g. Copacabana Manufacturing Terminal)
	},

	-- Title words that should be skipped (lowercase substring match).
	-- Note: any marker mentioning "world boss" ALWAYS bypasses this filter.
	SKIP_TITLES = {
		"sin tower",
		"surface deposit",
		"manufacturing terminal",
	},

	-- v0.4.3: markers hidden by their EXACT title (lowercase, spaces trimmed).
	-- "Recovery Payload" (markerType 64) is the payload pickup/delivery marker, not a mission.
	-- Exact match only, so a real mission that merely mentions a payload is never hidden.
	HIDDEN_EXACT_TITLES = {
		["recovery payload"] = true,
		["recover payload"] = true,
	},

	-- Words that mean a marker without an encounter id is still probably an event.
	EVENT_WORDS = {
		"ares", "world boss", "world event", "threat level", "encounter",
		"invasion", "incursion", "tornado", "chosen", "drop pod",
		"watchtower", "outpost", "bandit", "hisser", "aranha",
		"boss", "event", "mission", "lgv", "race",
	},

	-- Stopwords after a number (for sentences like "Bring all 3 to the pylon").
	STOPWORDS = {
		to = true, of = true, back = true, ["in"] = true, at = true,
		on = true, from = true, ["for"] = true, ["and"] = true, the = true,
		into = true, onto = true, before = true, after = true, near = true,
		with = true, by = true, ["or"] = true, is = true, are = true,
		["then"] = true, ["until"] = true,
	},

	-- Known objective nouns used when a stopword follows "all <N>".
	KNOWN_NOUNS = {
		"datapads", "parts", "cocoons", "burrows", "pods", "crates",
		"nodes", "cells", "beacons", "relays", "towers", "supplies", "samples",
	},

	-- Runtime state
	maxRows = 3,
	hidden = false,
	enabled = true,     -- v0.5.0: master switch (Interface Options "Enable Infobucket Missions")
	inPvP = false,      -- core: hide in PvP, like the stock ActivityTracker
	tracker = {},       -- core: activities from the ActivityTracker events, key -> entry
	trackerOrder = {},  -- core: tracker keys in priority order
	-- v0.4.10: hide the tracker while the Escape menu is open or while the player is down.
	-- hudEscOpen  = the Escape (dashboard) menu is open. Set by the MY_HUD_SHOW event.
	-- hudDowned   = the HUD is hidden because the player is down (downed / dead / ghost). Set by MY_HUD_SHOW.
	-- hudReasonsKnown = true after the first MY_HUD_SHOW message, so we then trust its downed flag
	--                   (for example when the player is revived but the body stays a ghost).
	hudEscOpen = false,
	hudDowned = false,
	-- v0.4.11: hudSinvironment = a Sinvironment screen is open: Battleframe Garage, New You or the
	-- Molecular Printer / Manufacturing (crafting). The Sinvironment hub hides the HUD with the
	-- reason "sinvironment" for all three (stock Hub/Sinvironment.lua, OnToggled).
	hudSinvironment = false,
	-- F9 fix: hudHidden = the game HUD is hidden for any other reason, for example the
	-- player pressed F9 (Hide HUD). Set by the MY_HUD_SHOW event from args.show.
	hudHidden = false,
	hudReasonsKnown = false,
	radius = 80,

	-- Hide stock Current Activities bar (standalone clear trick)
	hideActivities = true,    -- "Hide Current Activities bar" option (default on)
	actCache = {},            -- key (typeName_id) -> { event = original event name, json = raw JSON }
	actOrder = {},            -- keys in the order they were first seen (replay order)
	actSelfClears = 0,        -- how many MY_ACTIVITY_TRACKER_CLEAR events we sent ourselves and still expect back
	actSelfClearTick = 0,     -- tick when we last sent our own clear
	actReplaying = false,     -- true while we send cached updates back (ignore them in our listener)
	actClearPending = false,  -- true while a delayed re-clear is waiting
	actClearGen = 0,          -- bumped to cancel a waiting re-clear
	actStartApplied = false,  -- startup clear done once

	-- v0.2.0 runtime state
	descCache = {},     -- encounterId string -> description (kept even if the info arrived early)
	pool = {},          -- markerId string -> raw marker { title, markerType, encounterId, x, y, subKind }
	shownRows = {},     -- row number -> mission shown there (used by the arrow updater)
	shownRowCount = 0,  -- how many rows are actually shown right now
	arrowScheduled = false,
	arrowGen = 0,
	loaded = false,
	started = false,
	uiReady = false,
	optionsRegistered = false,
	optionsLoaded = false,      -- true after Interface Options says "__LOADED" (saved frame position known)
	movableRegistered = false,
	lastFrameHeight = 0,

	-- Timer and retry state (pure integer counters)
	tickScheduled = false,
	tickGen = 0,
	tickCount = 0,
	pollCountdown = 5,
	seq = 0,

	-- Event storage (only lives for this session; keeps fresh live state)
	events = {},        -- key ("e:<encId>" or "m:<markerId>") -> event table
	markerToKey = {},   -- markerId string -> event key
	missingStreak = {}, -- markerId string -> consecutive missed poll count
	infoRequests = {},  -- encId string -> { attempts = N, lastTick = T, received = bool }

	-- Cached widget handles from InfobucketMissions.xml
	widgets = {
		frame = nil,
		headerTitle = nil,
		headerCount = nil,
		rows = {},
	},
}

-- ---------------------------------------------------------------------------
-- Small text, number, and ID helpers
-- ---------------------------------------------------------------------------

-- Turn any text into a clean single line with trimmed spaces.
function IBM.OneLine(s)
	if s == nil then return "" end
	s = tostring(s)
	s = string.gsub(s, "[\r\n\t]+", " ")
	s = string.gsub(s, "%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

-- First line of a tooltip (used as the event title).
function IBM.FirstLine(text)
	if type(text) ~= "string" then return nil end
	local s = string.gsub(text, "\r", "\n")
	local nl = string.find(s, "\n", 1, true)
	if nl then s = string.sub(s, 1, nl - 1) end
	s = IBM.OneLine(s)
	if s == "" then return nil end
	return s
end

-- Shorten text to n characters so lines do not clip awkwardly.
function IBM.Trunc(s, n)
	s = IBM.OneLine(s)
	if string.len(s) > n then
		if n <= 2 then return string.sub(s, 1, n) end
		return string.sub(s, 1, n - 3) .. "..."
	end
	return s
end

-- Round a number to 1 decimal place.
function IBM.Round1(n)
	if type(n) ~= "number" then return nil end
	return math.floor(n * 10 + 0.5) / 10
end

-- Clamp maxRows safely into 1..10.
function IBM.ClampMaxRows(n)
	local v = tonumber(n)
	if v == nil then return IBM.DEFAULT_MAX_ROWS end
	v = math.floor(v + 0.5)
	if v < IBM.MIN_ROWS then return IBM.MIN_ROWS end
	if v > IBM.MAX_ROWS_LIMIT then return IBM.MAX_ROWS_LIMIT end
	return v
end

-- Convert an ID (string, number, or Firefall's {entity} userdata) into a clean string.
-- This avoids table-key mismatches when Firefall hands back {entity} objects.
function IBM.IdStr(v)
	if v == nil then return nil end
	local t = type(v)
	if t == "boolean" or t == "table" or t == "function" or t == "thread" then return nil end
	local s = tostring(v)
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	if s == "" then return nil end
	return s
end

-- True only for encounter IDs that Encounter.RequestPublicInfo will accept.
function IBM.ValidEnc(v)
	local s = IBM.IdStr(v)
	if s == nil then return false end
	if string.lower(s) == "nil" then return false end
	local n = tonumber(s)
	if n ~= nil and n == 0 then return false end
	return true
end

-- Print a short line to the Firefall console log.
function IBM.Log(msg)
	local line = "[IBM] " .. tostring(msg)
	if type(log) == "function" then log(line) end
end

-- Show a short line in the player's chat box (used by slash commands).
function IBM.Chat(msg)
	local line = "[IBM] " .. tostring(msg)
	if type(Component) == "table" and type(Component.GenerateEvent) == "function" then
		Component.GenerateEvent("MY_SYSTEM_MESSAGE", { text = line })
	else
		IBM.Log(msg)
	end
end

-- Format a distance in meters cleanly ("383m", or "1.4km" for >= 1000m).
function IBM.FormatDistance(distM)
	if type(distM) ~= "number" then return "--" end
	if distM >= 1000 then
		local km = math.floor((distM / 1000) * 10 + 0.5) / 10
		return string.format("%.1fkm", km)
	end
	return tostring(math.floor(distM + 0.5)) .. "m"
end

-- Format a boss countdown in seconds ("5:00", "0:42", "LIVE", or "BOSS" if unknown).
function IBM.FormatCountdown(secs)
	if type(secs) ~= "number" then return "BOSS" end
	local s = math.floor(secs + 0.5)
	if s <= 0 then return "LIVE" end
	local m = math.floor(s / 60)
	local r = s - (m * 60)
	return tostring(m) .. ":" .. string.format("%02d", r)
end

-- ---------------------------------------------------------------------------
-- Boss detection, clutter filtering, and description parser
-- ---------------------------------------------------------------------------

-- True if text mentions "world boss" (case-insensitive).
function IBM.IsBossText(text)
	if type(text) ~= "string" then return false end
	return string.find(string.lower(text), "world boss", 1, true) ~= nil
end

-- True if a title matches one of our skipped clutter phrases.
function IBM.IsSkippedTitle(text)
	if type(text) ~= "string" then return false end
	local lower = string.lower(text)
	for _, bad in ipairs(IBM.SKIP_TITLES) do
		if string.find(lower, bad, 1, true) then return true end
	end
	return false
end

-- v0.4.3: True if a title is exactly one of the hidden titles above (any letter case).
function IBM.IsHiddenExactTitle(text)
	if type(text) ~= "string" then return false end
	return IBM.HIDDEN_EXACT_TITLES[IBM.TitleKey(text)] == true
end

-- True if text without an encounter ID still looks like an event/mission.
function IBM.LooksLikeMission(text)
	if type(text) ~= "string" then return false end
	if IBM.IsBossText(text) then return true end
	if IBM.IsSkippedTitle(text) then return false end
	local lower = string.lower(text)
	for _, w in ipairs(IBM.EVENT_WORDS) do
		if string.find(lower, w, 1, true) then return true end
	end
	return false
end

-- Convert a time word ("min", "minutes", "sec", "seconds", "hr") to seconds per unit.
function IBM.UnitToSeconds(unit)
	if type(unit) ~= "string" then return nil end
	local u = string.lower(unit)
	if u == "s" or u == "sec" or u == "secs" or u == "second" or u == "seconds" then
		return 1
	elseif u == "m" or u == "min" or u == "mins" or u == "minute" or u == "minutes" then
		return 60
	elseif u == "h" or u == "hr" or u == "hrs" or u == "hour" or u == "hours" then
		return 3600
	end
	return nil
end

-- Try to extract a friendly boss name from text like:
-- "World boss: a Hisser Queen is starting a colony at Hisser Burrows."
function IBM.ExtractBossName(desc)
	if type(desc) ~= "string" then return nil end
	local patterns = {
		"[Ww]orld [Bb]oss:%s*[Aa]n?%s+([%a][%a%s%-]-)%s+is%s+",
		"[Ww]orld [Bb]oss:%s*[Tt]he%s+([%a][%a%s%-]-)%s+is%s+",
		"[Ww]orld [Bb]oss:%s*([%a][%a%s%-]-)%s+is%s+",
		"[Ww]orld [Bb]oss:%s*[Aa]n?%s+([%a][%a%s%-]-)%s+has%s+",
		"[Ww]orld [Bb]oss:%s*([%a][%a%s%-]-)%s+has%s+",
		"[Ww]orld [Bb]oss:%s*([^%.%-]+)",
	}
	for _, pat in ipairs(patterns) do
		local name = string.match(desc, pat)
		if name ~= nil then
			name = IBM.OneLine(name)
			if string.len(name) >= 3 and string.len(name) <= 36 then
				return name
			end
		end
	end
	return nil
end

-- Parse an event's description (and optional title for boss detection).
-- Returns: { isBoss = bool, bossName = str|nil, startSecs = num|nil, badge = str|nil }
function IBM.ParseDescription(desc, title)
	local result = {
		isBoss = IBM.IsBossText(title) or IBM.IsBossText(desc),
		bossName = nil,
		startSecs = nil,
		badge = nil,
	}
	if type(desc) ~= "string" or desc == "" then
		return result
	end

	if result.isBoss then
		result.bossName = IBM.ExtractBossName(desc)
	end

	local lower = string.lower(desc)

	-- 1. Look for a start-time phrase (e.g. "begins in about 5 min", "starts in 3 minutes").
	local startPatterns = {
		"begins%s+in%s+about%s+(%d+)%s+(%a+)",
		"begins%s+in%s+(%d+)%s+(%a+)",
		"starts%s+in%s+about%s+(%d+)%s+(%a+)",
		"starts%s+in%s+(%d+)%s+(%a+)",
		"spawns%s+in%s+about%s+(%d+)%s+(%a+)",
		"spawns%s+in%s+(%d+)%s+(%a+)",
		"arrives%s+in%s+about%s+(%d+)%s+(%a+)",
		"arrives%s+in%s+(%d+)%s+(%a+)",
		"opens%s+in%s+about%s+(%d+)%s+(%a+)",
		"opens%s+in%s+(%d+)%s+(%a+)",
		"in%s+about%s+(%d+)%s+(%a+)",
	}
	local cleanLower = lower
	for _, pat in ipairs(startPatterns) do
		local s1, s2, numStr, unit = string.find(lower, pat)
		if s1 ~= nil then
			local mult = IBM.UnitToSeconds(unit)
			local num = tonumber(numStr)
			if mult ~= nil and num ~= nil and num > 0 then
				result.startSecs = math.floor(num * mult)
				-- Strip the start-timer phrase so the badge parser does not repeat "5m".
				cleanLower = string.sub(lower, 1, s1 - 1) .. " " .. string.sub(lower, s2 + 1)
				break
			end
		end
	end

	-- 2. Look for an objective count or hold duration (e.g. "2 pods", "150 seconds").
	local numStr, noun = string.match(cleanLower, "(%d+)%s+([%a%-]+)")
	if numStr ~= nil and noun ~= nil then
		local num = tonumber(numStr)
		local mult = IBM.UnitToSeconds(noun)
		if mult == 1 then
			result.badge = tostring(num) .. "s"
		elseif mult == 60 then
			result.badge = tostring(num) .. "m"
		elseif mult == 3600 then
			result.badge = tostring(num) .. "h"
		elseif IBM.STOPWORDS[noun] then
			-- Edge case like "Bring all 3 to the Arcporter Pylon"
			local allNum = string.match(cleanLower, "all%s+(%d+)")
			local targetNum = allNum or numStr
			local foundNoun = nil
			for _, candidate in ipairs(IBM.KNOWN_NOUNS) do
				if string.find(cleanLower, candidate, 1, true) then
					foundNoun = candidate
					break
				end
			end
			result.badge = tostring(targetNum) .. " " .. (foundNoun or "objs")
		else
			-- v0.2.4: "4 floating shards" -> the word right after the number is an
			-- adjective ("floating"), so use the known target noun that follows it.
			if IBM.NOUN_FAMILY[noun] == nil then
				local tail = string.match(cleanLower, "%d+%s+" .. noun .. "%s+(.*)$")
				if tail ~= nil then
					for word in string.gmatch(tail, "%a+") do
						if IBM.NOUN_FAMILY[word] ~= nil then
							noun = word
							break
						end
						if IBM.STOPWORDS[word] then break end
					end
				end
			end
			result.badge = tostring(num) .. " " .. noun
		end
	end

	return result
end

-- Decide whether an event entry should appear in the tracker list.
function IBM.ShouldTrack(e)
	if type(e) ~= "table" or e.removedAt ~= nil then return false end
	-- World boss events ALWAYS show, even if they use an unusual markerType.
	if e.isBoss or IBM.IsBossText(e.title) or IBM.IsBossText(e.description) then
		return true
	end
	if e.markerType ~= nil and IBM.SKIP_TYPES[tostring(e.markerType)] then
		return false
	end
	if e.title ~= nil and IBM.IsSkippedTitle(e.title) then
		return false
	end
	-- v0.4.3: hide "Recovery Payload" from the tracker cards (and, through
	-- ShouldHaveRing, from the cyan waypoint rings too).
	if IBM.IsHiddenExactTitle(e.title) then
		return false
	end
	if e.encounterId ~= nil then
		return true
	end
	return IBM.LooksLikeMission(e.title)
end

-- Re-parse boss/badge fields on an entry and start the boss countdown ONCE.
function IBM.ApplyParsedInfo(e)
	local parsed = IBM.ParseDescription(e.description, e.title)
	if parsed.isBoss then e.isBoss = true end
	if parsed.bossName ~= nil then e.bossName = parsed.bossName end
	-- Only replace badge when we actually parsed one (keeps previous value if desc is unchanged)
	e.badge = parsed.badge
	-- Start the boss countdown only the FIRST time we learn startSecs for this encounter.
	-- That way duplicate ON_ENCOUNTER_INFO or UPDATE packets never reset the clock.
	if parsed.isBoss and parsed.startSecs ~= nil and not e.bossTimerInitialized then
		e.bossTimerInitialized = true
		e.bossStartRemaining = parsed.startSecs
		IBM.RestoreOrSaveBossTimer(e)   -- v0.4.7: continue a saved countdown after /reloadui
	end
end

-- ---------------------------------------------------------------------------
-- v0.4.7: World Boss countdowns survive /reloadui.
--
-- The boss countdown starts from the description text ("begins in about 5 min")
-- the first time we see it, then counts down 1 per second. After /reloadui the
-- addon starts fresh, so before v0.4.7 it started again from that same text.
--
-- Now we save, for each boss encounter, the wall-clock time when its countdown
-- ends (setting "ibm_boss_timers"). After a reload the time left is
-- "end time minus now", so the minutes spent reloading are taken off.
--
-- Clock: System.GetDate("*t") gives the real date and time (year, month, day,
-- hour, min, sec) and keeps going across /reloadui. System.GetClientTime() is a
-- handle in ARES-35, and System.GetLocalUnixTime can stay still (see SquadUI.lua),
-- so neither is used here. os.* is blocked in the UI.
-- ---------------------------------------------------------------------------
IBM.SETTING_BOSS_TIMERS = "ibm_boss_timers"
IBM.BOSS_TIMER_KEEP_AFTER_END = 1800   -- keep an ended boss timer 30 min (shows LIVE), then forget it
IBM.bossTimers = {}                   -- encounter id -> { endsAt, duration, savedAt }
IBM.bossTimersLoaded = false

-- Days from 1970-01-01 to y-m-d (works for any date after 1970).
function IBM.DaysFromCivil(y, m, d)
	if m <= 2 then y = y - 1 end
	local era = math.floor(y / 400)
	local yoe = y - era * 400
	local mp = m + (m > 2 and -3 or 9)
	local doy = math.floor((153 * mp + 2) / 5) + d - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	return era * 146097 + doe - 719468
end

-- Current wall-clock time in seconds, or nil if the game does not give it.
function IBM.WallClock()
	if type(System) ~= "table" or type(System.GetDate) ~= "function" then return nil end
	local dt = System.GetDate("*t")
	if type(dt) ~= "table" then return nil end
	local y, mo, d = tonumber(dt.year), tonumber(dt.month), tonumber(dt.day)
	local h, mi, s = tonumber(dt.hour), tonumber(dt.min), tonumber(dt.sec)
	if y == nil or mo == nil or d == nil or h == nil or mi == nil or s == nil then return nil end
	if mo < 1 or mo > 12 or d < 1 or d > 31 then return nil end
	return IBM.DaysFromCivil(y, mo, d) * 86400 + h * 3600 + mi * 60 + s
end

function IBM.SaveBossTimers()
	if type(Component) ~= "table" or type(Component.SaveSetting) ~= "function" then return end
	local copy = {}
	for id, r in pairs(IBM.bossTimers) do
		copy[id] = { endsAt = r.endsAt, duration = r.duration, savedAt = r.savedAt }
	end
	Component.SaveSetting(IBM.SETTING_BOSS_TIMERS, copy)
end

-- Forget saved boss timers that ended more than 30 minutes ago, or that were
-- saved in the future (clock moved backwards). Returns true if anything was removed.
function IBM.PruneBossTimers(now)
	if now == nil then return false end
	local changed = false
	for id, r in pairs(IBM.bossTimers) do
		if now > r.endsAt + IBM.BOSS_TIMER_KEEP_AFTER_END then
			IBM.bossTimers[id] = nil
			changed = true
		elseif r.savedAt ~= nil and r.savedAt > now + 120 then
			IBM.bossTimers[id] = nil
			changed = true
		end
	end
	return changed
end

function IBM.LoadBossTimers()
	if IBM.bossTimersLoaded then return end
	IBM.bossTimersLoaded = true
	if type(Component) ~= "table" or type(Component.GetSetting) ~= "function" then return end
	local saved = Component.GetSetting(IBM.SETTING_BOSS_TIMERS)
	if type(saved) ~= "table" then return end
	for id, r in pairs(saved) do
		if type(r) == "table" and tonumber(r.endsAt) ~= nil then
			IBM.bossTimers[tostring(id)] = {
				endsAt = tonumber(r.endsAt),
				duration = tonumber(r.duration),
				savedAt = tonumber(r.savedAt),
			}
		end
	end
	-- Prune old entries on load only. Nothing is wiped on unload or /reloadui.
	if IBM.PruneBossTimers(IBM.WallClock()) then IBM.SaveBossTimers() end
end

-- Seconds left for a saved boss timer, kept between 0 and its full duration.
function IBM.BossTimerLeft(r, now)
	local left = r.endsAt - now
	if left < 0 then left = 0 end
	if type(r.duration) == "number" and left > r.duration then left = r.duration end
	return left
end

-- Called when a boss countdown starts for the first time this session.
function IBM.RestoreOrSaveBossTimer(e)
	if e.encounterId == nil then return end
	IBM.LoadBossTimers()
	local now = IBM.WallClock()
	if now == nil then return end   -- no clock: behave like before, nothing saved
	local id = tostring(e.encounterId)
	local r = IBM.bossTimers[id]
	if r ~= nil then
		-- Seen before a reload: continue from the saved end time.
		e.bossStartRemaining = IBM.BossTimerLeft(r, now)
		return
	end
	local remaining = tonumber(e.bossStartRemaining)
	if remaining == nil then return end
	IBM.bossTimers[id] = { endsAt = now + remaining, duration = remaining, savedAt = now }
	IBM.SaveBossTimers()
end

-- The boss encounter really ended (its marker went away): forget its saved timer.
-- Not called on /reloadui, because markers are not "removed" there; the addon just restarts.
function IBM.ForgetBossTimer(encId)
	if encId == nil then return end
	IBM.LoadBossTimers()
	local id = tostring(encId)
	if IBM.bossTimers[id] ~= nil then
		IBM.bossTimers[id] = nil
		IBM.SaveBossTimers()
	end
end

-- ---------------------------------------------------------------------------
-- Saving and loading settings
-- ---------------------------------------------------------------------------

function IBM.SaveMaxRows(n)
	local clamped = IBM.ClampMaxRows(n)
	IBM.maxRows = clamped
	if type(Component) == "table" and type(Component.SaveSetting) == "function" then
		Component.SaveSetting(IBM.SETTING_MAX_ROWS, clamped)
		-- Keep the Interface Options slider saved value in sync when set via slash command.
		Component.SaveSetting(IBM.OPT_SLIDER_MAX, clamped)
	end
end

function IBM.SaveHidden(flag)
	IBM.hidden = flag and true or false
	if type(Component) == "table" and type(Component.SaveSetting) == "function" then
		Component.SaveSetting(IBM.SETTING_HIDDEN, IBM.hidden)
		Component.SaveSetting(IBM.OPT_CHECK_SHOW, not IBM.hidden)
	end
end

function IBM.LoadSettings()
	if IBM.loaded then return end
	IBM.loaded = true
	if type(Component) ~= "table" or type(Component.GetSetting) ~= "function" then return end
	local savedMax = Component.GetSetting(IBM.SETTING_MAX_ROWS)
	if savedMax ~= nil then
		IBM.maxRows = IBM.ClampMaxRows(savedMax)
	end
	local savedHidden = Component.GetSetting(IBM.SETTING_HIDDEN)
	-- v0.5.0: the "Show mission panel" option is gone, so an old saved hidden flag
	-- (ibm_hidden or Option-checkbox:ShowTracker) is ignored. Only "Enable Infobucket Missions" decides.
	IBM.hidden = false
	-- v0.5.0: master switch, default on.
	local savedEnabled = Component.GetSetting(IBM.SETTING_ENABLED)
	if savedEnabled == false or savedEnabled == "false" or savedEnabled == 0 then
		IBM.enabled = false
	else
		IBM.enabled = true
	end
	local savedRadius = Component.GetSetting(IBM.SETTING_RADIUS)
	if savedRadius ~= nil and tonumber(savedRadius) ~= nil then
		IBM.radius = IBM.ClampRadius(savedRadius)
	end
	-- Hide Current Activities bar, default ON. Only an explicit saved "off" turns it off.
	local savedHideAct = Component.GetSetting(IBM.SETTING_HIDE_ACTIVITIES)
	if savedHideAct == false or savedHideAct == "false" or savedHideAct == 0 then
		IBM.hideActivities = false
	else
		IBM.hideActivities = true
	end

	-- v0.2.2: descriptions saved before the last /reloadui come straight back.
	IBM.LoadLook()
	local savedDesc = Component.GetSetting(IBM.SETTING_DESC)
	if type(savedDesc) == "table" then
		for id, d in pairs(savedDesc) do
			if type(d) == "string" and d ~= "" then
				IBM.descCache[tostring(id)] = d
			end
		end
	end
end

-- v0.2.2: save known descriptions in this addon's own settings, so they survive /reloadui.
function IBM.SaveDescCache()
	if type(Component) ~= "table" or type(Component.SaveSetting) ~= "function" then return end
	-- keep the saved list small: if it grows past the limit, drop entries that are
	-- not active missions right now
	local count = 0
	for _ in pairs(IBM.descCache) do count = count + 1 end
	if count > IBM.MAX_SAVED_DESC then
		local active = {}
		for _, e in pairs(IBM.events) do
			if e.removedAt == nil and e.encounterId ~= nil then active[e.encounterId] = true end
		end
		for id in pairs(IBM.descCache) do
			if count <= IBM.MAX_SAVED_DESC then break end
			if not active[id] then
				IBM.descCache[id] = nil
				count = count - 1
			end
		end
	end
	local copy = {}
	for id, d in pairs(IBM.descCache) do copy[id] = d end
	Component.SaveSetting(IBM.SETTING_DESC, copy)
end

-- ---------------------------------------------------------------------------
-- Distance helper
-- ---------------------------------------------------------------------------

function IBM.CalcDistance2D(x, y)
	if type(x) ~= "number" or type(y) ~= "number" then return nil end
	if type(Player) ~= "table" or type(Player.GetPosition) ~= "function" then return nil end
	local p = Player.GetPosition()
	if type(p) ~= "table" then return nil end
	local px, py = tonumber(p.x), tonumber(p.y)
	if not px or not py then return nil end
	local dx, dy = x - px, y - py
	return IBM.Round1(math.sqrt(dx * dx + dy * dy))
end

function IBM.UpdateAllDistances()
	for _, e in pairs(IBM.events) do
		if e.removedAt == nil and type(e.x) == "number" and type(e.y) == "number" then
			local d2 = IBM.CalcDistance2D(e.x, e.y)
			if d2 ~= nil then e.latestDistM = d2 end
		end
	end
	for _, e in pairs(IBM.tracker) do
		if type(e.x) == "number" and type(e.y) == "number" then
			local d2 = IBM.CalcDistance2D(e.x, e.y)
			if d2 ~= nil then e.latestDistM = d2 end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Encounter public info requests (integer-tick retry loop, zero clock bugs)
-- ---------------------------------------------------------------------------

function IBM.RequestInfo(encId, force)
	if not IBM.ValidEnc(encId) then return false end
	if type(Encounter) ~= "table" or type(Encounter.RequestPublicInfo) ~= "function" then return false end
	local id = IBM.IdStr(encId)
	local rec = IBM.infoRequests[id]
	if rec == nil then
		rec = { attempts = 0, lastTick = -9999, received = false }
		IBM.infoRequests[id] = rec
	end
	if not force then
		if rec.received then return false end
		-- First tries are 10 seconds apart. After MAX_INFO_RETRIES we keep asking,
		-- but only every INFO_SLOW_RETRY_SECS, so a missed answer cannot leave
		-- "info pending" forever.
		local wait = IBM.RETRY_INTERVAL_SECS
		if rec.attempts >= IBM.MAX_INFO_RETRIES then wait = IBM.INFO_SLOW_RETRY_SECS end
		if (IBM.tickCount - rec.lastTick) < wait then return false end
	end
	rec.attempts = rec.attempts + 1
	rec.lastTick = IBM.tickCount
	Encounter.RequestPublicInfo(id)
	return true
end

function IBM.RetryPendingRequests()
	for _, e in pairs(IBM.events) do
		if e.removedAt == nil and e.encounterId ~= nil and e.description == nil then
			IBM.RequestInfo(e.encounterId, false)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Map marker scanning and tracking
-- ---------------------------------------------------------------------------

function IBM.GetMarkerInfo(markerId)
	if markerId == nil then return nil end
	if type(Game) ~= "table" or type(Game.GetMapMarkerInfo) ~= "function" then return nil end
	local info = Game.GetMapMarkerInfo(markerId)
	if type(info) ~= "table" then return nil end
	return info
end

function IBM.SeeMarker(markerId, encHint, mtype, source)
	local mid = IBM.IdStr(markerId)
	if mid == nil then return nil end

	local info = IBM.GetMarkerInfo(markerId)
	local encId = nil
	if IBM.ValidEnc(encHint) then encId = IBM.IdStr(encHint) end
	if encId == nil and info and IBM.ValidEnc(info.encounter) then encId = IBM.IdStr(info.encounter) end
	if encId == nil and info and IBM.ValidEnc(info.encounterId) then encId = IBM.IdStr(info.encounterId) end

	local tooltip = info and (info.ToolTip or info.tooltip) or nil
	if type(tooltip) ~= "string" then tooltip = nil end
	local title = IBM.FirstLine(tooltip)

	local mtypeStr = nil
	if mtype ~= nil then
		mtypeStr = tostring(mtype)
	elseif info and info.markerType ~= nil then
		mtypeStr = tostring(info.markerType)
	end

	local knownKey = IBM.markerToKey[mid]
	local existingByEnc = encId and IBM.events["e:" .. encId] or nil
	local isBossMarker = IBM.IsBossText(title)
		or (existingByEnc ~= nil and existingByEnc.isBoss == true)

	-- Filter clutter early unless it's a world boss or already tracked by encounter info.
	if not isBossMarker and existingByEnc == nil then
		if mtypeStr ~= nil and IBM.SKIP_TYPES[mtypeStr] then return nil end
		if title ~= nil and IBM.IsSkippedTitle(title) then return nil end
		if IBM.IsHiddenExactTitle(title) then return nil end   -- v0.4.3: Recovery Payload
		if encId == nil and not IBM.LooksLikeMission(title) and knownKey == nil then
			return nil
		end
	end

	local key
	if encId ~= nil then
		key = "e:" .. encId
	elseif knownKey ~= nil then
		key = knownKey
	else
		key = "m:" .. mid
	end

	-- If this marker was first stored without an encounter ID and now has one, move it.
	if knownKey ~= nil and knownKey ~= key and IBM.events[knownKey] and not IBM.events[key] then
		IBM.events[key] = IBM.events[knownKey]
		IBM.events[knownKey] = nil
		IBM.events[key].key = key
	end
	IBM.markerToKey[mid] = key

	local e = IBM.events[key]
	local isNew = false
	if e == nil then
		isNew = true
		IBM.seq = IBM.seq + 1
		e = {
			key = key,
			seq = IBM.seq,
			firstSeenSource = source,
			isBoss = isBossMarker,
			bossTimerInitialized = false,
		}
		IBM.events[key] = e
	elseif e.removedAt ~= nil then
		e.removedAt = nil
		IBM.seq = IBM.seq + 1
		e.seq = IBM.seq
		isNew = true
	end

	e.markerId = mid
	if encId ~= nil then e.encounterId = encId end
	if mtypeStr ~= nil then e.markerType = mtypeStr end
	if title ~= nil then e.title = title end
	if info then
		local mx, my, mz = tonumber(info.x), tonumber(info.y), tonumber(info.z)
		if mx then e.x = IBM.Round1(mx) end
		if my then e.y = IBM.Round1(my) end
		if mz then e.z = IBM.Round1(mz) end
	end
	if e.title == nil then
		e.title = encId and ("Encounter " .. encId) or ("Marker " .. mid)
	end

	-- v0.2.1: if the description arrived before this entry existed, use the saved copy.
	if e.description == nil and e.encounterId ~= nil and IBM.descCache[e.encounterId] ~= nil then
		e.description = IBM.descCache[e.encounterId]
		IBM.ApplyParsedInfo(e)
	end

	local d2 = IBM.CalcDistance2D(e.x, e.y)
	if d2 ~= nil then e.latestDistM = d2 end

	IBM.ApplyParsedInfo(e)

	if e.encounterId ~= nil and e.description == nil then
		IBM.RequestInfo(e.encounterId, false)
	end

	return e
end

function IBM.MarkRemovedIfUnlinked(key)
	for _, k in pairs(IBM.markerToKey) do
		if k == key then return false end
	end
	local e = IBM.events[key]
	if type(e) == "table" and e.removedAt == nil then
		e.removedAt = true
		if e.encounterId ~= nil then
			IBM.infoRequests[e.encounterId] = nil
			-- v0.2.2: the mission ended, so drop its saved description.
			if IBM.descCache[e.encounterId] ~= nil then
				IBM.descCache[e.encounterId] = nil
				IBM.SaveDescCache()
			end
			-- v0.4.7: a boss that really ended loses its saved countdown.
			if e.isBoss then IBM.ForgetBossTimer(e.encounterId) end
		end
		return true
	end
	return false
end

function IBM.ScanMarkers(source)
	source = source or "scan"
	if type(Game) ~= "table" or type(Game.GetMapMarkerList) ~= "function" then
		return 0, 0
	end
	local markers = Game.GetMapMarkerList()
	if type(markers) ~= "table" then
		return 0, 0
	end

	local total, kept = 0, 0
	local seenMids = {}
	for _, pair in pairs(markers) do
		total = total + 1
		if type(pair) == "table" and pair.markerId ~= nil then
			local pMid = IBM.IdStr(pair.markerId)
			if pMid ~= nil then seenMids[pMid] = true end
			IBM.SeePoolMarker(pair.markerId, pair.encounterId, pair.markerType, source)
			local entry = IBM.SeeMarker(pair.markerId, pair.encounterId, pair.markerType, source)
			if entry ~= nil and IBM.ShouldTrack(entry) then
				kept = kept + 1
			end
		end
	end

	-- Clear missing counters for markers present in this scan.
	for mid in pairs(seenMids) do
		IBM.missingStreak[mid] = nil
	end

	-- On non-empty background polls, remove markers that vanished for 2 consecutive polls.
	if total > 0 and source == "poll" then
		local toRemove = {}
		for mid, key in pairs(IBM.markerToKey) do
			if not seenMids[mid] then
				local count = (IBM.missingStreak[mid] or 0) + 1
				IBM.missingStreak[mid] = count
				if count >= IBM.MISS_REMOVE_COUNT then
					toRemove[#toRemove + 1] = { mid = mid, key = key }
				end
			end
		end
		for _, item in ipairs(toRemove) do
			IBM.missingStreak[item.mid] = nil
			IBM.markerToKey[item.mid] = nil
			IBM.MarkRemovedIfUnlinked(item.key)
		end

		-- v0.2.0: also drop raw pool markers that vanished for 2 polls in a row.
		local poolGone = {}
		for mid, p in pairs(IBM.pool) do
			if not seenMids[mid] then
				p.miss = (p.miss or 0) + 1
				if p.miss >= IBM.MISS_REMOVE_COUNT then poolGone[#poolGone + 1] = mid end
			end
		end
		for _, mid in ipairs(poolGone) do IBM.pool[mid] = nil end
	end

	return kept, total
end


-- ---------------------------------------------------------------------------
-- v0.2.0: direction arrows (same method as the Thumper Monitor and Squad panel)
-- ---------------------------------------------------------------------------

-- Which way are we looking, in radians (same convention as Player.GetAim: 0 = +Y)?
-- Copied from the Thumper Monitor / Squad code:
--   * On foot, Player.GetAim() matches the camera.
--   * In a vehicle the aim follows the mouse even when the camera sits behind the
--     vehicle, so there we use the direction from the camera (Game.GetCameraPos)
--     to the player. If the camera is too close (first person) or can't be read,
--     fall back to the aim.
function IBM.GetViewYaw()
	if type(Player) ~= "table" or type(Player.GetAim) ~= "function" then return nil end
	local pitch, yaw = Player.GetAim()
	if Player.IsInVehicle ~= nil and Player.IsInVehicle() and type(Game) == "table" and Game.GetCameraPos ~= nil then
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

-- Direction from the player to (x, y), compared with where we are looking.
-- Returns degrees: 0 = straight ahead, 90 = to the right, 180 = behind, -90 = to the left.
-- (Same math as UI.Thumper.GetRelativeAngle and SquadsRelativeAngle.)
function IBM.RelativeAngle(x, y, yaw)
	if type(x) ~= "number" or type(y) ~= "number" then return nil end
	if type(Player) ~= "table" or type(Player.GetPosition) ~= "function" then return nil end
	local me = Player.GetPosition()
	if type(me) ~= "table" or me.x == nil or me.y == nil then return nil end
	if yaw == nil then yaw = IBM.GetViewYaw() end
	if type(yaw) ~= "number" then return nil end
	local bearing = math.atan2(x - me.x, y - me.y)
	local deg = (bearing - yaw) * 180 / math.pi
	-- bring it into -180 .. 180
	deg = math.fmod(deg + 180, 360)
	if deg < 0 then deg = deg + 360 end
	return deg - 180
end

-- Show or hide one arrow ring. In the game an <Animation> kept drawing even when
-- its parent row was hidden, so every arrow is shown/hidden and faded explicitly.
function IBM.ShowArrow(widget, flag)
	if widget == nil then return end
	IBM.SetVisible(widget, flag)
	if type(widget.SetParam) == "function" then
		widget:SetParam("alpha", flag and 1 or 0)
	end
end

-- Turn one arrow circle (an Animation with the "rotater" mesh).
-- SetPercent turns it: 1 = one full turn. Same as the Thumper Monitor and Squad panel.
function IBM.SetArrow(widget, angle)
	if widget == nil or type(widget.SetPercent) ~= "function" then return end
	if type(angle) ~= "number" then angle = 0 end   -- unknown direction: point straight ahead
	widget:SetPercent(((IBM.ARROW_SIGN * angle / 360) % 1), 0)
end

-- Runs 10 times a second so the arrows turn smoothly while you look around.
function IBM.UpdateArrows()
	if not IBM.uiReady then return end
	local yaw = IBM.GetViewYaw()
	for i = 1, IBM.MAX_ROWS_LIMIT do
		local row = IBM.widgets.rows[i]
		local e = IBM.shownRows[i]
		if row ~= nil and row.arrow ~= nil then
			local angle = nil
			if e ~= nil and type(e.x) == "number" and type(e.y) == "number" then
				angle = IBM.RelativeAngle(e.x, e.y, yaw)
			end
			if angle ~= nil and i <= IBM.shownRowCount then
				IBM.ShowArrow(row.arrow, true)
				IBM.SetArrow(row.arrow, angle)
			else
				-- No mission in this row, row not shown (beyond maxRows), or no position yet.
				IBM.ShowArrow(row.arrow, false)
			end
		end
	end
end

function IBM.ScheduleArrowTick()
	if IBM.arrowScheduled then return end
	if type(callback) ~= "function" then return end
	IBM.arrowScheduled = true
	IBM.arrowGen = IBM.arrowGen + 1
	local gen = IBM.arrowGen
	callback(function()
		if gen ~= IBM.arrowGen then return end
		IBM.arrowScheduled = false
		if IBM.enabled then IBM.UpdateArrows() end   -- v0.5.0
		IBM.ScheduleArrowTick()
	end, nil, IBM.ARROW_TICK_SECS)
end

-- ---------------------------------------------------------------------------
-- v0.2.0: sub-objective pool (kept even when a marker is hidden from the list)
-- ---------------------------------------------------------------------------

-- Lowercase title with trimmed spaces.
function IBM.TitleKey(title)
	local s = string.lower(tostring(title or ""))
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

-- What kind of small sub-objective marker is this (if any)?
--   "container" = "Objective Container" (burrows, and possibly other hold-E objectives)
--   "part"      = "Thumper Part" (crashed thumper parts)
--   "shard"     = "Melding Shard" (floating shards around a melding tornado)
--   nil         = not a sub-objective (missions, unnamed "Encounter <id>" markers,
--                 Surface Deposit, terminals, ...)
function IBM.SubKind(title, mtype)
	local t = IBM.TitleKey(title)
	if t == "objective container" then return "container" end
	if t == "thumper part" then return "part" end
	if t == "melding shard" then return "shard" end
	return nil
end

-- Remember every map marker in the raw pool, including markers the list hides.
function IBM.SeePoolMarker(markerId, encHint, mtype, source)
	local mid = IBM.IdStr(markerId)
	if mid == nil then return end
	local info = IBM.GetMarkerInfo(markerId)
	local encId = nil
	if IBM.ValidEnc(encHint) then encId = IBM.IdStr(encHint) end
	if encId == nil and info and IBM.ValidEnc(info.encounter) then encId = IBM.IdStr(info.encounter) end
	if encId == nil and info and IBM.ValidEnc(info.encounterId) then encId = IBM.IdStr(info.encounterId) end

	local p = IBM.pool[mid]
	if p == nil then
		p = { markerId = mid }
		IBM.pool[mid] = p
	end
	p.miss = 0
	if encId ~= nil then p.encounterId = encId end
	if mtype ~= nil then
		p.markerType = tostring(mtype)
	elseif info and info.markerType ~= nil then
		p.markerType = tostring(info.markerType)
	end
	local tooltip = info and (info.ToolTip or info.tooltip) or nil
	local title = IBM.FirstLine(tooltip)
	if title ~= nil then p.title = title end
	if info then
		local mx, my = tonumber(info.x), tonumber(info.y)
		if mx then p.x = mx end
		if my then p.y = my end
	end
	p.subKind = IBM.SubKind(p.title, p.markerType)
end

function IBM.ForgetPoolMarker(markerId)
	local mid = IBM.IdStr(markerId)
	if mid ~= nil then IBM.pool[mid] = nil end
end

-- ---------------------------------------------------------------------------
-- v0.2.0: read the mission text and the game's own objective text
-- ---------------------------------------------------------------------------

-- Nouns that describe countable sub-objectives, mapped to a simple family name.
IBM.NOUN_FAMILY = {
	burrow = "burrow", burrows = "burrow",
	cocoon = "cocoon", cocoons = "cocoon",
	datapad = "datapad", datapads = "datapad",
	part = "part", parts = "part",
	pod = "pod", pods = "pod",
	shard = "shard", shards = "shard",
	crate = "crate", crates = "crate",
}

-- Which kind of sub-objective marker belongs to each noun family.
-- (Only families we have actually seen as map markers are listed.)
IBM.FAMILY_SUBKIND = {
	burrow = "container",
	part = "part",
	shard = "shard",
}

-- Find "<number> <noun>" in a mission description, e.g. "the 6 burrows",
-- "Bring all 3 to the Arcporter" + "datapads", "its 5 parts", "the 4 floating shards".
-- Returns count, family (family can be nil when the noun is unknown).
function IBM.ParseTarget(desc)
	if type(desc) ~= "string" or desc == "" then return nil, nil end
	local lower = string.lower(desc)
	-- remove "begins in about 5 min" style start times so "5 min" is not read as a target
	lower = string.gsub(lower, "in%s+about%s+%d+%s+%a+", " ")
	lower = string.gsub(lower, "begins%s+in%s+%d+%s+%a+", " ")
	lower = string.gsub(lower, "(%d+)%-(%a+)", "%1 %2")   -- "data-pads" -> "data pads"
	lower = string.gsub(lower, "data%s+pads", "datapads")
	lower = string.gsub(lower, "data%s+pad", "datapad")

	local fallbackNum = nil
	for numStr, noun in string.gmatch(lower, "(%d+)%s+(%a+)") do
		local num = tonumber(numStr)
		if num ~= nil and num > 0 and num <= 50 then
			local fam = IBM.NOUN_FAMILY[noun]
			if fam ~= nil then
				return num, fam
			end
			if fallbackNum == nil and IBM.UnitToSeconds(noun) == nil and not IBM.STOPWORDS[noun] then
				fallbackNum = num
			end
		end
	end

	-- "Bring all 3 to the Arcporter Pylon" : the number has no noun right after it,
	-- so look for a known noun anywhere in the text.
	local allNum = tonumber(string.match(lower, "all%s+(%d+)"))
	if allNum ~= nil or fallbackNum ~= nil then
		for word, fam in pairs(IBM.NOUN_FAMILY) do
			if string.find(lower, "%f[%a]" .. word .. "%f[%A]") then
				return allNum or fallbackNum, fam
			end
		end
	end
	return fallbackNum, nil
end

-- Parse the game's own objective text (the same text the Activities tracker shows), e.g.
--   "Collapse the burrows (0/6)"  -> done 0, total 6
--   "Collapse the colony burrows (2/3)"
--   "0/5 Parts Collected"         -> done 0, total 5
--   "Bring To Arcporter (0/4)"    -> done 0, total 4
-- Returns done, total, family. The game counts UP (done), we show what is LEFT.
function IBM.ParseObjectiveText(text)
	if type(text) ~= "string" then return nil end
	local done, total = string.match(text, "(%d+)%s*/%s*(%d+)")
	done, total = tonumber(done), tonumber(total)
	if done == nil or total == nil or total <= 0 then return nil end
	local lower = string.lower(text)
	local fam = nil
	for word, f in pairs(IBM.NOUN_FAMILY) do
		if string.find(lower, "%f[%a]" .. word .. "%f[%A]") then fam = f break end
	end
	if fam == nil and string.find(lower, "arcporter", 1, true) then fam = "datapad" end
	if done > total then done = total end
	return done, total, fam
end

-- v0.2.2: percent and countdown from the encounter UI fields (only filled while you
-- are inside that encounter, same as the stock top-center Encounter HUD).
function IBM.PercentIn(text)
	if type(text) == "table" then text = text[1] end
	if type(text) ~= "string" then return nil end
	-- v0.3.3: read the number together with an optional minus sign, so "-1%"
	-- (the game's "no percentage yet" placeholder) is rejected instead of read as 1%.
	local sign, digits = string.match(text, "(%-?)(%d+)%s*%%")
	local n = tonumber(digits)
	if n == nil then return nil end
	if sign == "-" then return nil end
	if n < 0 or n > 100 then return nil end
	return n
end

function IBM.ReadHudTimerFields(e, f)
	if type(f) ~= "table" then
		e.uiPercent = nil
		e.uiObjective = nil
		e.uiTimerSecs = nil
		return
	end
	local pct = IBM.PercentIn(f.hudtimer_label)
	if pct == nil then pct = IBM.PercentIn(f.objective) end
	e.uiPercent = pct
	local obj = f.objective
	if type(obj) == "table" then obj = obj[1] end
	if type(obj) == "string" then e.uiObjective = obj else e.uiObjective = nil end
	local t = f.hudtimer_timer
	if type(t) == "table" and tonumber(t.remaining_secs) ~= nil then
		local secs = tonumber(t.remaining_secs)
		-- Only restart the local countdown when the game sends a NEW value,
		-- so the seconds keep ticking between game updates.
		if e.uiTimerRaw ~= secs then
			e.uiTimerRaw = secs
			e.uiTimerSecs = secs
			e.uiTimerTick = IBM.tickCount
		end
	else
		e.uiTimerSecs = nil
		e.uiTimerRaw = nil
	end
end

-- Seconds left on the mission countdown right now (counts down between game updates).
function IBM.MissionTimerLeft(e)
	if type(e.uiTimerSecs) ~= "number" then return nil end
	local left = e.uiTimerSecs - (IBM.tickCount - (e.uiTimerTick or IBM.tickCount))
	if left < 0 then left = 0 end
	return left
end

function IBM.FormatMissionTimer(secs)
	local s = math.floor(secs + 0.5)
	local m = math.floor(s / 60)
	local r = s - (m * 60)
	return string.format("%02d:%02d", m, r)
end

-- Read Game.GetEncounterUiFields(encounterId) for one mission, if the game has it.
-- NOTE: in the logs this only had data while the player was inside that encounter.
function IBM.ReadGameObjective(e)
	if type(e) ~= "table" or e.encounterId == nil then return end
	if type(Game) ~= "table" or type(Game.GetEncounterUiFields) ~= "function" then return end
	local f = Game.GetEncounterUiFields(IBM.IdStr(e.encounterId))
	-- v0.2.2: the top-center Encounter HUD reads hudtimer_label ("Melding Tornado 56%")
	-- and hudtimer_timer.remaining_secs (the 06:40 ring). Same fields here.
	IBM.ReadHudTimerFields(e, f)
	if type(f) ~= "table" or f.objective == nil then
		-- Outside the encounter the game gives no objective text, so forget the old
		-- game counter and let the nearby marker count take over again.
		e.gameDone = nil
		e.gameTotal = nil
		e.gameComplete = nil
		return
	end
	local obj = f.objective
	if type(obj) == "table" then obj = obj[1] end
	-- v0.4.12: a World Boss fight has started once the game's objective is no longer
	-- a countable pre-spawn step, e.g. "Kill the Hisser Queen", "Kill the Hisser Queen - 65%",
	-- "The Queen is ENRAGED - finish her!" or "Hisser Queen killed". Remember it, because
	-- outside the encounter the game sends no objective text at all.
	if e.isBoss and type(obj) == "string" and obj ~= "" then
		local doneNow = IBM.ParseObjectiveText(obj)
		local low = string.lower(obj)
		if doneNow == nil and string.find(low, "burrow", 1, true) == nil and string.find(low, "collapse", 1, true) == nil then
			e.bossFightStarted = true
		end
	end
	local done, total, fam = IBM.ParseObjectiveText(obj)
	if done ~= nil then
		e.gameDone = done
		e.gameTotal = total
		e.gameFamily = fam or e.gameFamily
		e.gameComplete = (f.objectiveComplete == true) or (done >= total)
	elseif f.objectiveComplete == true and e.gameTotal ~= nil then
		e.gameDone = e.gameTotal
		e.gameComplete = true
	end
end

-- ---------------------------------------------------------------------------
-- v0.2.0: live sub-objective progress (remaining / total)
-- ---------------------------------------------------------------------------

-- All active main missions (the rows that can appear in the list).
function IBM.MainMissions()
	local list = {}
	for _, e in pairs(IBM.events) do
		if IBM.ShouldTrack(e) then list[#list + 1] = e end
	end
	return list
end

-- Distance between two map positions (meters, 2D).
function IBM.DistBetween(ax, ay, bx, by)
	if type(ax) ~= "number" or type(ay) ~= "number" or type(bx) ~= "number" or type(by) ~= "number" then
		return nil
	end
	local dx, dy = ax - bx, ay - by
	return math.sqrt(dx * dx + dy * dy)
end

-- Is this pool marker really another main mission (not a sub-objective)?
function IBM.PoolIsMainMission(p, mains)
	for _, m in ipairs(mains) do
		if m.markerId ~= nil and m.markerId == p.markerId then return true end
		if m.encounterId ~= nil and p.encounterId ~= nil and m.encounterId == p.encounterId then return true end
	end
	return false
end

-- Work out the progress text for every main mission.
-- Stored on each mission as e.progressText (nil = show the old starting badge instead).
function IBM.UpdateProgress()
	local mains = IBM.MainMissions()
	local radius = IBM.radius

	-- 1. Collect live sub-objective markers and give each one to its NEAREST main mission
	--    within the radius, so two missions close together never share the same burrow.
	local owned = {}   -- mission key -> { container = n, part = n, shard = n }
	for _, p in pairs(IBM.pool) do
		if p.subKind ~= nil and type(p.x) == "number" and type(p.y) == "number" and not IBM.PoolIsMainMission(p, mains) then
			local best, bestD = nil, nil
			for _, m in ipairs(mains) do
				local d = IBM.DistBetween(p.x, p.y, m.x, m.y)
				if d ~= nil and d <= radius and (bestD == nil or d < bestD) then
					best, bestD = m, d
				end
			end
			if best ~= nil then
				local o = owned[best.key]
				if o == nil then o = { container = 0, part = 0, shard = 0 } owned[best.key] = o end
				o[p.subKind] = (o[p.subKind] or 0) + 1
			end
		end
	end

	for _, m in ipairs(mains) do
		IBM.ComputeMissionProgress(m, owned[m.key])
	end
end

function IBM.ComputeMissionProgress(m, own)
	-- Ask the game for its own objective text (works while you are inside the encounter).
	IBM.ReadGameObjective(m)

	local parsedCount, family = IBM.ParseTarget(m.description)
	if family == nil and m.gameFamily ~= nil then family = m.gameFamily end
	-- v0.4.12: the early Hisser Queen text ("... is starting a colony at Hisser Burrows.")
	-- has no number, so name the colony burrows anyway ("3/3 Burrows", like normal burrow missions).
	if family == nil and m.isBoss and type(m.description) == "string" then
		local low = string.lower(m.description)
		if string.find(low, "burrow", 1, true) or string.find(low, "colony", 1, true) then family = "burrow" end
	end
	m.targetFamily = family

	local total = parsedCount
	if m.gameTotal ~= nil then total = m.gameTotal end

	-- How many matching sub-objective markers are alive near this mission right now?
	local live = nil
	if own ~= nil then
		local wantKind = family and IBM.FAMILY_SUBKIND[family] or nil
		if wantKind ~= nil then
			live = own[wantKind] or 0
		elseif family == nil then
			-- No known noun: count containers, parts and shards together.
			live = (own.container or 0) + (own.part or 0) + (own.shard or 0)
		else
			-- A noun we have never seen as a marker (datapads, cocoons, pods):
			-- only use containers if some are really there.
			live = own.container or 0
		end
	else
		live = 0
	end

	-- Remember the most sub-objectives we ever saw at once for this mission.
	if live > 0 then
		m.seenSubs = true
		if live > (m.peakSubs or 0) then m.peakSubs = live end
	end

	local remaining = nil
	local playerDist = IBM.CalcDistance2D(m.x, m.y)

	if m.gameDone ~= nil and m.gameTotal ~= nil then
		-- Best source: the game's own counter. It counts UP, so remaining = total - done.
		remaining = m.gameTotal - m.gameDone
		m.lastRemaining = remaining
		m.progressSource = "game"
	elseif m.seenSubs then
		if total == nil then total = m.peakSubs end
		local near = (playerDist ~= nil and playerDist <= IBM.SUB_VIEW_RANGE)
		if live > 0 or near then
			-- We can see the area: trust the live marker count.
			remaining = live
			-- Never let the count jump back up after it went down (for example if a
			-- marker flickers), unless we are still seeing more than before.
			if m.lastRemaining ~= nil and remaining > m.lastRemaining and live <= (m.peakSubs or 0) and not near then
				remaining = m.lastRemaining
			end
			m.lastRemaining = remaining
		else
			-- Too far away to see the small markers: keep the last known number.
			remaining = m.lastRemaining
		end
		m.progressSource = "markers"
	end

	if remaining ~= nil and total ~= nil and total > 0 then
		if remaining > total then remaining = total end
		if remaining < 0 then remaining = 0 end
		m.progressText = tostring(remaining) .. "/" .. tostring(total)
		m.progressRemaining = remaining
		m.progressTotal = total
	else
		m.progressText = nil
	end

	-- v0.2.2: Melding Tornado shows a percent once the shards are gone
	-- ("Destroy the core: 55%", label "Melding Tornado 56%"). Show that percent
	-- instead of 0/4. While shards are still left, keep the shard count.
	m.progressIsPercent = nil
	if m.uiPercent ~= nil then
		local corePhase = type(m.uiObjective) == "string" and string.find(string.lower(m.uiObjective), "core", 1, true) ~= nil
		if IBM.IsTornado(m) then
			-- v0.2.6: the top-center label "Melding Tornado 80%" shows the whole time,
			-- even while shards are still up. For a tornado the percent only wins in the
			-- core phase, or once we KNOW no shards are left.
			local liveShards = (own ~= nil and own.shard) or 0
			local shardsLeft = nil
			if m.gameDone ~= nil and m.gameTotal ~= nil then
				shardsLeft = m.gameTotal - m.gameDone
			elseif liveShards > 0 then
				shardsLeft = liveShards
			elseif m.seenSubs and m.lastRemaining ~= nil then
				shardsLeft = m.lastRemaining
			end
			if corePhase or (liveShards == 0 and shardsLeft ~= nil and shardsLeft <= 0) then
				m.progressText = tostring(m.uiPercent) .. "%"
				m.progressRemaining = nil
				m.progressIsPercent = true
			elseif shardsLeft ~= nil and shardsLeft > 0 then
				local total = m.progressTotal or m.gameTotal or parsedCount or m.peakSubs or shardsLeft
				if total < shardsLeft then total = shardsLeft end
				m.progressText = tostring(shardsLeft) .. "/" .. tostring(total)
				m.progressRemaining = shardsLeft
				m.progressTotal = total
			end
			-- otherwise shard state unknown: keep the starting badge (e.g. "4 shards"), not the percent
		elseif m.progressText == nil or m.progressRemaining == 0 or corePhase then
			m.progressText = tostring(m.uiPercent) .. "%"
			m.progressRemaining = nil
			m.progressIsPercent = true
		end
	end
end

-- Change the radius (meters) used to match sub-objectives to a mission.
function IBM.ClampRadius(n)
	local v = tonumber(n)
	if v == nil then return IBM.DEFAULT_RADIUS end
	v = math.floor(v + 0.5)
	if v < IBM.MIN_RADIUS then v = IBM.MIN_RADIUS end
	if v > IBM.MAX_RADIUS then v = IBM.MAX_RADIUS end
	return v
end

function IBM.SetRadius(n, save)
	IBM.radius = IBM.ClampRadius(n)
	if save and type(Component) == "table" and type(Component.SaveSetting) == "function" then
		Component.SaveSetting(IBM.SETTING_RADIUS, IBM.radius)
		Component.SaveSetting(IBM.OPT_SLIDER_RADIUS, IBM.radius)
	end
	IBM.UpdateProgress()
	IBM.RefreshUI()
	return IBM.radius
end

-- ---------------------------------------------------------------------------
-- Sorting
-- ---------------------------------------------------------------------------

-- Returns active tracked events sorted:
--   1. World Boss events ALWAYS first (soonest countdown, then nearest distance)
--   2. All other missions by nearest 2D distance first
-- v1.0.1: the 9 activity types, each with its own 1-10 priority dropdown
-- (1 = top, 10 = lowest). Used by the Priority subtab, saving and /missions reset.
IBM.PRIO_TYPES = {
	{ id = "PrioBoss",         key = "prioBoss",         label = "World Bosses",             default = "3" },
	{ id = "PrioTornado",      key = "prioTornado",      label = "Melding Tornadoes",        default = "4" },
	{ id = "PrioWarbringer",   key = "prioWarbringer",   label = "Chosen Warbringers",       default = "5" },
	{ id = "PrioInstanceStep", key = "prioInstanceStep", label = "Instance Steps",           default = "2" },
	{ id = "PrioEncounter",    key = "prioEncounter",    label = "Dynamic Events",           default = "8" },
	{ id = "PrioOutpost",      key = "prioOutpost",      label = "Watchtowers",              default = "6" },
	{ id = "PrioResourceNode", key = "prioResourceNode", label = "Tornado & Crystite Spots", default = "7" },
	{ id = "PrioMission",      key = "prioMission",      label = "Missions",                 default = "1" },
	{ id = "PrioAchievement",  key = "prioAchievement",  label = "Achievements",             default = "10" },
}
IBM.PRIO_CHOICES = {
	{ val = "1", label = "1 (Top)" },
	{ val = "2", label = "2" },
	{ val = "3", label = "3" },
	{ val = "4", label = "4" },
	{ val = "5", label = "5" },
	{ val = "6", label = "6" },
	{ val = "7", label = "7" },
	{ val = "8", label = "8" },
	{ val = "9", label = "9" },
	{ val = "10", label = "10 (Lowest)" },
}
-- ActivityTracker typeName -> look key (the 3 custom types are detected by name first).
IBM.PRIO_TRACKER_KEYS = {
	InstanceStep = "prioInstanceStep",
	Encounter = "prioEncounter",
	Outpost = "prioOutpost",
	ResourceNode = "prioResourceNode",
	Mission = "prioMission",
	Achievement = "prioAchievement",
}

-- Turn a dropdown value ("1".."10", or a number) into a whole number 1-10, or nil.
function IBM.NormalizePrio(v)
	local n = tonumber(v)
	if n == nil then return nil end
	n = math.floor(n + 0.5)
	if n < 1 or n > 10 then return nil end
	return tostring(n)
end

-- v1.0.1: World Boss check that works for nearby map-marker rows and tracker rows.
function IBM.IsWorldBoss(e)
	if type(e) ~= "table" then return false end
	if e.isBoss == true then return true end
	return IBM.IsBossText(e.title) or IBM.IsBossText(e.description)
end

-- v1.0.1: which of the 9 priority types an entry belongs to (returns the look key).
-- The 3 custom types are checked FIRST, so they work for map-marker rows and
-- ActivityTracker rows alike. Then the tracker typeName. Nearby map-marker rows
-- have no typeName: a row with an encounter id is a dynamic event, anything else
-- counts as a mission.
function IBM.PriorityTypeKey(e)
	if type(e) ~= "table" then return "prioMission" end
	if IBM.IsWorldBoss(e) then return "prioBoss" end
	if IBM.IsTornado(e) then return "prioTornado" end
	if IBM.IsWarbringer(e) then return "prioWarbringer" end
	if e.fromTracker then
		local k = IBM.PRIO_TRACKER_KEYS[tostring(e.typeName)]
		if k ~= nil then return k end
		return "prioMission"
	end
	local title = string.lower(tostring(e.title or ""))
	if string.find(title, "watchtower", 1, true) ~= nil then return "prioOutpost" end
	if e.encounterId ~= nil then return "prioEncounter" end
	return "prioMission"
end


-- v1.0.6: Priority tab is 10 slots. Each slot picks a mission type, or None.
IBM.PRIO_SLOTS = {
	{ id = "PrioSlot1",  key = "prioSlot1",  label = "1 (Top)",     default = "prioMission" },
	{ id = "PrioSlot2",  key = "prioSlot2",  label = "2",           default = "prioInstanceStep" },
	{ id = "PrioSlot3",  key = "prioSlot3",  label = "3",           default = "prioBoss" },
	{ id = "PrioSlot4",  key = "prioSlot4",  label = "4",           default = "prioTornado" },
	{ id = "PrioSlot5",  key = "prioSlot5",  label = "5",           default = "prioWarbringer" },
	{ id = "PrioSlot6",  key = "prioSlot6",  label = "6",           default = "prioOutpost" },
	{ id = "PrioSlot7",  key = "prioSlot7",  label = "7",           default = "prioResourceNode" },
	{ id = "PrioSlot8",  key = "prioSlot8",  label = "8",           default = "prioEncounter" },
	{ id = "PrioSlot9",  key = "prioSlot9",  label = "9",           default = "none" },
	{ id = "PrioSlot10", key = "prioSlot10", label = "10 (Lowest)", default = "prioAchievement" },
}
IBM.PRIO_TYPE_CHOICES = {
	{ val = "none", label = "None" },
	{ val = "prioMission", label = "Missions" },
	{ val = "prioInstanceStep", label = "Instance Steps" },
	{ val = "prioBoss", label = "World Bosses" },
	{ val = "prioTornado", label = "Melding Tornadoes" },
	{ val = "prioWarbringer", label = "Chosen Warbringers" },
	{ val = "prioOutpost", label = "Watchtowers" },
	{ val = "prioResourceNode", label = "Tornado & Crystite Spots" },
	{ val = "prioEncounter", label = "Dynamic Events" },
	{ val = "prioAchievement", label = "Achievements" },
}

function IBM.IsPrioSlotValue(v)
	if v == "none" then return true end
	for _, t in ipairs(IBM.PRIO_TYPES) do
		if t.key == v then return true end
	end
	return false
end

-- Copy the slot order into the per-type ranks used by sorting.
-- A type that is not in any slot gets hidden priority 11, below slot 10.
function IBM.SyncPrioRanksFromSlots()
	local seen = {}
	for _, t in ipairs(IBM.PRIO_TYPES) do
		IBM.look[t.key] = "11"
	end
	for i = 1, 10 do
		local key = IBM.look["prioSlot" .. i]
		if key ~= nil and key ~= "none" and IBM.IsPrioSlotValue(key) and not seen[key] then
			seen[key] = true
			IBM.look[key] = tostring(i)
		end
	end
end

-- Drop a repeated type from later slots so each type has one rank.
function IBM.DedupePrioSlots()
	local seen = {}
	for i = 1, 10 do
		local key = "prioSlot" .. i
		local v = IBM.look[key]
		if not IBM.IsPrioSlotValue(v) then
			IBM.look[key] = IBM.LOOK_DEFAULTS[key]
			v = IBM.look[key]
		end
		if v ~= "none" then
			if seen[v] then
				IBM.look[key] = "none"
			else
				seen[v] = true
			end
		end
	end
	IBM.SyncPrioRanksFromSlots()
end

function IBM.SavePrioSlotOption(slot, value)
	if type(Component) ~= "table" or type(Component.SaveSetting) ~= "function" then return end
	Component.SaveSetting("Option-listmenu:PrioSlot" .. tostring(slot), value)
end

-- swap=true when the player changes a slot. If the chosen type is already in
-- another slot, the two slots trade places. None just clears this slot.
function IBM.SetPrioSlot(slot, value, swap)
	slot = tonumber(slot)
	if slot == nil or slot < 1 or slot > 10 then return end
	if not IBM.IsPrioSlotValue(value) then return end
	local slotKey = "prioSlot" .. slot
	local previous = IBM.look[slotKey]
	if previous == nil or not IBM.IsPrioSlotValue(previous) then previous = "none" end
	if swap and value ~= "none" and previous ~= value then
		for i = 1, 10 do
			if i ~= slot and IBM.look["prioSlot" .. i] == value then
				IBM.look["prioSlot" .. i] = previous
				IBM.SavePrioSlotOption(i, previous)
				break
			end
		end
	end
	IBM.look[slotKey] = value
	IBM.SyncPrioRanksFromSlots()
end

-- v1.0.1: priority number of one entry (1 = top ... 10 = lowest).
-- v1.0.6: 11 means the type is not in any priority slot.
function IBM.PriorityRank(e)
	local key = IBM.PriorityTypeKey(e)
	local n = tonumber(IBM.look and IBM.look[key])
	if n == nil then n = tonumber(IBM.LOOK_DEFAULTS[key]) or 10 end
	return n
end

function IBM.SortedEntries()
	local list = {}
	for _, e in pairs(IBM.events) do
		if IBM.ShouldTrack(e) then
			list[#list + 1] = e
		end
	end
	IBM.AppendTrackerEntries(list)
	-- v1.0.2: with both "Use this mission list" and "Use this daily list" on,
	-- daily missions move to the Daily Missions window.
	if IBM.DailySplitActive() then
		IBM.LoadDailyChallenges()
		local kept = {}
		for _, e in ipairs(list) do
			if not IBM.IsDailyEntry(e) then kept[#kept + 1] = e end
		end
		list = kept
	elseif IBM.enabled == true then
		-- v1.0.5: "Use this daily list" off: dailies stay in the Missions list,
		-- but completed dailies are hidden there too.
		IBM.LoadDailyChallenges()
		local kept = {}
		for _, e in ipairs(list) do
			if not (IBM.IsDailyEntry(e) and IBM.IsDailyCompleted(e)) then kept[#kept + 1] = e end
		end
		list = kept
	end
	-- v1.0.1: one list for nearby rows and tracker rows, sorted by the per-type
	-- priority (1 at the top ... 10 at the bottom).
	table.sort(list, function(a, b)
		local ra, rb = IBM.PriorityRank(a), IBM.PriorityRank(b)
		if ra ~= rb then return ra < rb end
		-- Same priority: World Bosses keep the soonest countdown first.
		-- (Bosses use their countdown, every other row counts as "no countdown",
		-- so this step never changes the order between non-boss rows.)
		local function bossTime(e)
			if IBM.IsWorldBoss(e) and type(e.bossStartRemaining) == "number" then return e.bossStartRemaining end
			return math.huge
		end
		local ta, tb = bossTime(a), bossTime(b)
		if ta ~= tb then return ta < tb end
		-- Then nearest distance (rows without a distance go after rows with one).
		local da = (type(a.latestDistM) == "number") and a.latestDistM or math.huge
		local db = (type(b.latestDistM) == "number") and b.latestDistM or math.huge
		if da ~= db then return da < db end
		-- Tracker rows without a distance: the game's own priorityOrder, then title.
		local pa = tonumber(a.priorityOrder) or math.huge
		local pb = tonumber(b.priorityOrder) or math.huge
		if pa ~= pb then return pa < pb end
		local na = string.lower(tostring(a.title or ""))
		local nb = string.lower(tostring(b.title or ""))
		if na ~= nb then return na < nb end
		local sa = tonumber(a.seq) or 0
		local sb = tonumber(b.seq) or 0
		if sa ~= sb then return sa < sb end
		return tostring(a.key) < tostring(b.key)
	end)
	return list
end

-- ---------------------------------------------------------------------------
-- Single 1-second timer (countdown ticks + 5s poll + 10s info retries)
-- ---------------------------------------------------------------------------

function IBM.ScheduleTick()
	if IBM.tickScheduled then return end
	if type(callback) ~= "function" then return end
	IBM.tickScheduled = true
	IBM.tickGen = IBM.tickGen + 1
	local gen = IBM.tickGen
	callback(function()
		if gen ~= IBM.tickGen then return end
		IBM.tickScheduled = false
		IBM.OnTick()
		IBM.ScheduleTick()
	end, nil, 1)
end

function IBM.OnTick()
	IBM.tickCount = IBM.tickCount + 1
	-- v0.5.0: master switch off: no scanning, info requests, progress or redraws.
	if not IBM.enabled then return end

	-- Tick down every active world boss countdown by 1 second (stops at 0 = LIVE).
	-- v0.4.7: if the boss has a saved end time and the clock is available, use
	-- "end time minus now" instead, so slow ticks do not make the countdown drift.
	local wallNow = nil
	if next(IBM.bossTimers) ~= nil then wallNow = IBM.WallClock() end
	for _, e in pairs(IBM.events) do
		if e.removedAt == nil and e.isBoss and e.bossTimerInitialized then
			local r = (wallNow ~= nil and e.encounterId ~= nil) and IBM.bossTimers[tostring(e.encounterId)] or nil
			if r ~= nil then
				e.bossStartRemaining = IBM.BossTimerLeft(r, wallNow)
			elseif type(e.bossStartRemaining) == "number" and e.bossStartRemaining > 0 then
				e.bossStartRemaining = e.bossStartRemaining - 1
			end
		end
	end

	-- Keep distances fresh as the player moves.
	IBM.UpdateAllDistances()

	-- Background map marker scan every 5 seconds.
	IBM.pollCountdown = IBM.pollCountdown - 1
	if IBM.pollCountdown <= 0 then
		IBM.ScanMarkers("poll")
		IBM.pollCountdown = IBM.SCAN_INTERVAL_SECS
	end

	-- Retry pending encounter public info every 10 ticks (capped).
	IBM.RetryPendingRequests()

	IBM.UpdateProgress()
	IBM.RefreshUI()
	-- v0.4.10: until the first MY_HUD_SHOW message arrives, re-check once a second whether the
	-- player is down, so the tracker still hides/returns even if no HUD message was heard.
	-- v0.4.11: the same check also covers the garage / New You / printer (Sinvironment).
	if not IBM.hudReasonsKnown then IBM.ApplyVisibility() end
end

-- ---------------------------------------------------------------------------
-- UI helpers and rendering
-- ---------------------------------------------------------------------------

function IBM.GetWidget(id)
	if type(Component) ~= "table" or type(Component.GetWidget) ~= "function" then return nil end
	return Component.GetWidget(id)
end

function IBM.SetText(widget, text)
	if widget ~= nil and type(widget.SetText) == "function" then
		widget:SetText(tostring(text or ""))
	end
end

function IBM.SetTextColor(widget, hex)
	if widget ~= nil and type(widget.SetTextColor) == "function" then
		widget:SetTextColor(hex)
	end
end

function IBM.SetTint(widget, tint)
	if widget ~= nil and type(widget.SetParam) == "function" then
		widget:SetParam("tint", tint)
	end
end

function IBM.SetVisible(widget, flag)
	if widget ~= nil and type(widget.Show) == "function" then
		widget:Show(flag and true or false)
	end
end

function IBM.SetOutlinedText(row, text, colorHex, borderTint)
	IBM.SetText(row.timerO1, text)
	IBM.SetText(row.timerO2, text)
	IBM.SetText(row.timerO3, text)
	IBM.SetText(row.timerO4, text)
	IBM.SetText(row.timerText, text)
	IBM.SetTextColor(row.timerText, colorHex)
	IBM.SetTint(row.timerBorder, borderTint)
end

-- v0.2.4: resize to an exact height (rows can be taller when descriptions wrap).
function IBM.ResizeFrameToHeight(h)
	local frame = IBM.widgets.frame
	if frame == nil then return end
	if h == IBM.lastFrameHeight then return end
	IBM.lastFrameHeight = h
	if IBM.movableRegistered and IBM.optionsLoaded and type(InterfaceOptions) == "table" and type(InterfaceOptions.ChangeFrameHeight) == "function" then
		InterfaceOptions.ChangeFrameHeight(frame, h)
	elseif type(frame.SetDims) == "function" then
		frame:SetDims("height:" .. tostring(h))
	end
end

function IBM.ResizeFrameForRows(rowCount)
	local frame = IBM.widgets.frame
	if frame == nil then return end
	local visibleRows = math.max(1, math.min(IBM.MAX_ROWS_LIMIT, rowCount))
	local h = IBM.FRAME_PAD_HEIGHT + visibleRows * IBM.ROW_STEP
	if h == IBM.lastFrameHeight then return end
	IBM.lastFrameHeight = h
	-- v0.2.1: InterfaceOptions.ChangeFrameHeight crashes while the saved frame
	-- position is not loaded yet (currentDims is nil, "attempt to index local 'd'").
	-- That stopped RefreshUI and left the window at its 1-row XML height, while the
	-- arrow rings of the other rows kept drawing below it.
	-- Before "__LOADED" we only change the height. ChangeFrameHeight keeps the
	-- window's width and position once the saved position is known.
	if IBM.movableRegistered and IBM.optionsLoaded and type(InterfaceOptions) == "table" and type(InterfaceOptions.ChangeFrameHeight) == "function" then
		InterfaceOptions.ChangeFrameHeight(frame, h)
	elseif type(frame.SetDims) == "function" then
		frame:SetDims("height:" .. tostring(h))
	end
end

-- v0.4.10: is the player down (incapacitated, dead or a ghost)?
-- Same check the stock HUD Manager uses: Player.GetCharacterState() is "living" while alive
-- (stock HudManager.lua: local downed = (Player.GetCharacterState() ~= "living")).
-- Used at startup, so a /reloadui while dead still starts with the tracker hidden.
function IBM.PlayerIsDown()
	if type(Player) ~= "table" or type(Player.GetCharacterState) ~= "function" then return false end
	local st = Player.GetCharacterState()
	if st == nil then return false end
	return st ~= "living"
end

-- v0.4.11: is a Sinvironment screen (Battleframe Garage, New You, Molecular Printer) open?
-- The stock hub uses the same call (Hub/Sinvironment.lua: Sinvironment.IsActive()).
-- Used at startup, so a /reloadui inside the garage still starts with the tracker hidden.
function IBM.SinvironmentOpen()
	if type(Sinvironment) ~= "table" or type(Sinvironment.IsActive) ~= "function" then return false end
	local a = Sinvironment.IsActive()
	return (a == true or a == 1)
end

-- v0.4.10: should the tracker stay hidden because of the Escape menu or being down?
-- v0.4.11: or because the Battleframe Garage, New You or the Molecular Printer is open?
function IBM.HiddenByGameState()
	-- F9 fix: plain F9 (or any other HUD hide) keeps the tracker hidden too.
	if IBM.hudHidden then return true end
	if IBM.hudEscOpen then return true end
	-- v0.4.11: checked before the downed flag, so an overlap keeps the tracker hidden
	-- until every reason has cleared.
	if IBM.hudSinvironment then return true end
	if IBM.hudReasonsKnown then
		-- After the first MY_HUD_SHOW message, follow the HUD Manager's own "downed" reason.
		return IBM.hudDowned
	end
	-- Before any MY_HUD_SHOW message (right after loading), ask the game directly.
	if IBM.PlayerIsDown() then return true end
	return IBM.SinvironmentOpen()   -- v0.4.11
end

function IBM.ApplyVisibility()
	local frame = IBM.widgets.frame
	if frame ~= nil and type(frame.Show) == "function" then
		-- v0.4.10: shown only if the player did not hide it (/ibm or options) AND the Escape menu
		-- is closed AND the player is alive.
		-- v0.4.11: AND no Sinvironment screen (garage, New You, printer) is open.
		-- v0.5.0: AND the master "Enable Infobucket Missions" switch is on.
		-- core: AND not in PvP (the stock ActivityTracker hides its whole frame in PvP).
		frame:Show(IBM.enabled and (not IBM.hidden) and (not IBM.HiddenByGameState()) and (not IBM.inPvP))
	end
end

function IBM.SetMaxRows(n, save)
	local clamped = IBM.ClampMaxRows(n)
	if save then
		IBM.SaveMaxRows(clamped)
	else
		IBM.maxRows = clamped
	end
	IBM.RefreshUI()
	return clamped
end


-- ---------------------------------------------------------------------------
-- v0.2.3: fit text to pixel widths so lines never run into the badge or distance.
-- Widths per character are a little MORE than measured in the game screenshot
-- (Demi_11 about 7.6 px, Bold_13 about 9.8-12.5 px, Bold_15 about 11.9 px),
-- so the estimate always leaves enough room.
-- ---------------------------------------------------------------------------
IBM.PX_DEMI_11 = 8.0
IBM.PX_BOLD_13 = 13.0
IBM.PX_BOLD_15 = 13.0
IBM.TEXT_GAP = 10
IBM.BODY_RIGHT_PX = 446     -- v0.3.4: card 400 px wide (x 60..460), text ends at 446
IBM.TIMER_LEFT_PX = 382     -- v0.3.4: 64 px timer box at x 382..446     -- v0.3.1: 64 px timer box at x 462..526
IBM.TIMER_BOX_H = 22     -- v0.2.6: card right edge 540 - 14     -- right edge of the row text area, in window pixels
IBM.LIST_LEFT_PX = 0        -- v0.2.6: rows span the whole 540 px window

function IBM.TextPx(s, perChar)
	if s == nil then return 0 end
	return string.len(tostring(s)) * perChar
end

-- Shorten text so it fits in maxPx pixels, ending with "..." when cut.
function IBM.FitPx(s, maxPx, perChar)
	s = IBM.OneLine(s)
	if maxPx <= 0 then return "" end
	if IBM.TextPx(s, perChar) <= maxPx then return s end
	local keep = math.floor(maxPx / perChar) - 3
	if keep < 1 then return "..." end
	local cut = string.sub(s, 1, keep)
	cut = string.gsub(cut, "%s+$", "")
	return cut .. "..."
end

-- "ARES Mission: Threat Level 2" -> "ARES Mission", "Threat Level 2".
-- Only used for display; the stored title stays unchanged.
function IBM.SplitAresTitle(title)
	if type(title) ~= "string" then return title, nil end
	local _, _, rest = string.find(title, "^%s*[Aa][Rr][Ee][Ss] [Mm]ission%s*[:%-]?%s*(.+)$")
	if rest == nil or rest == "" then return title, nil end
	return "ARES Mission", rest
end


-- v0.2.4: boss name for the second line of a world boss row.
function IBM.BossDisplayName(e)
	if e.bossName ~= nil and e.bossName ~= "" then return e.bossName end
	local t = e.title
	if type(t) == "string" then
		local rest = string.match(t, "^%s*[Ww][Oo][Rr][Ll][Dd] [Bb][Oo][Ss][Ss]%s*[:%-]?%s*(.+)$")
		if rest ~= nil and rest ~= "" and not IBM.IsBossText(rest) then return IBM.OneLine(rest) end
	end
	return "World boss event"
end

-- v0.2.4: Chosen Drop Pod that is really a Chosen Warbringer.
function IBM.IsWarbringer(e)
	if type(e) ~= "table" or e.isBoss then return false end
	local title = string.lower(tostring(e.title or ""))
	local desc = string.lower(tostring(e.description or ""))
	if string.find(title, "warbringer", 1, true) then return true end
	if string.find(title, "chosen drop pod", 1, true) and string.find(desc, "warbringer", 1, true) then return true end
	return false
end

-- v0.2.6: Melding Tornado rows get a light-purple accent.
function IBM.IsTornado(e)
	if type(e) ~= "table" or e.isBoss then return false end
	return string.find(string.lower(tostring(e.title or "")), "melding tornado", 1, true) ~= nil
end

-- v0.2.4: word-wrap text into at most maxLines lines that each fit maxPx.
-- firstPx can be smaller (first line shares the row with the badge).
-- If the text needs more lines, the last line ends with "...".
function IBM.WrapPx(s, firstPx, otherPx, maxLines, perChar)
	s = IBM.OneLine(s)
	local words = {}
	for w in string.gmatch(s, "%S+") do words[#words + 1] = w end
	local lines = {}
	local cur = ""
	local function limit()
		if #lines == 0 then return firstPx end
		return otherPx
	end
	local i = 1
	while i <= #words do
		local w = words[i]
		local cand = (cur == "") and w or (cur .. " " .. w)
		if IBM.TextPx(cand, perChar) <= limit() or cur == "" and IBM.TextPx(w, perChar) <= limit() then
			cur = cand
			i = i + 1
		elseif cur == "" then
			-- single word longer than the line: cut it
			cur = w
			i = i + 1
		else
			lines[#lines + 1] = cur
			cur = ""
			if #lines >= maxLines then break end
		end
	end
	local overflow = false
	if cur ~= "" then
		if #lines < maxLines then
			lines[#lines + 1] = cur
		else
			overflow = true
		end
	end
	if i <= #words then overflow = true end
	if #lines == 0 then lines[1] = "" end
	if overflow then
		local last = lines[#lines]
		local lim = (#lines == 1) and firstPx or otherPx
		-- drop words from the end until last + "..." fits
		while #last > 0 and IBM.TextPx(last .. "...", perChar) > lim do
			local shorter = string.match(last, "^(.*)%s+%S+$")
			if shorter == nil then
				last = string.sub(last, 1, math.max(0, #last - 1))
			else
				last = shorter
			end
		end
		lines[#lines] = last .. "..."
	end
	return lines
end

-- v0.3.2: plural labels for live fraction counters ("1/4 shards", "3/5 parts").
IBM.FAMILY_PLURAL = {
	burrow = "burrows", cocoon = "cocoons", datapad = "datapads", part = "parts",
	pod = "pods", shard = "shards", crate = "crates",
}
function IBM.FractionNoun(e)
	if IBM.IsTornado(e) then return "shards" end
	local fam = e.targetFamily or e.gameFamily
	if fam ~= nil and IBM.FAMILY_PLURAL[fam] ~= nil then return IBM.FAMILY_PLURAL[fam] end
	if type(e.badge) == "string" then
		local noun = string.match(e.badge, "^%d+%s+(%a+)$")
		if noun ~= nil then
			local f = IBM.NOUN_FAMILY[string.lower(noun)]
			if f ~= nil and IBM.FAMILY_PLURAL[f] ~= nil then return IBM.FAMILY_PLURAL[f] end
		end
	end
	return nil
end

-- v0.4.2: short subtype for a generic "ARES Mission" title, from its description.
-- Only real subtypes seen in the saved world event cache are used.
IBM.ARES_SUBTYPES = {
	{ "lgv", "LGV" }, { "data-worm", "LGV" },
	{ "cocoon", "Cocoons" },
	{ "burrow", "Burrows" },
	-- v0.4.5: datapad missions. "Datapad" (singular) is used because the plural
	-- "ARES Mission - Datapads" is 299 px in Bold_15 and the space beside the
	-- gold timer box is 298 px, so the plural would be cut to "ARES Mission - Data...".
	{ "datapad", "Datapad" },
}
function IBM.AresSubtype(e)
	if type(e) ~= "table" then return nil end
	local text = string.lower(tostring(e.description or "") .. " " .. tostring(e.gameObjective or "") .. " " .. tostring(e.tooltip or ""))
	for _, pair in ipairs(IBM.ARES_SUBTYPES) do
		if string.find(text, pair[1], 1, true) then return pair[2] end
	end
	return nil
end

-- v0.4.2: capitalize the first letter of an objective noun ("3 pods" -> "3 Pods").
function IBM.CapitalizeNoun(s)
	if type(s) ~= "string" then return s end
	local prefix, word = string.match(s, "^(.-%s)(%a.*)$")
	if prefix == nil then
		if string.match(s, "^%a") then return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2) end
		return s
	end
	return prefix .. string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)
end

function IBM.BuildRowStrings(e)
	local titleText
	local subText
	if e.isBoss then
		-- v0.2.4: line 1 "WORLD BOSS", line 2 the boss name (no description).
		titleText = "WORLD BOSS"
		subText = IBM.BossDisplayName(e)
	else
		titleText = e.title or "Mission"
		if IBM.IsWarbringer(e) then titleText = "Chosen Warbringer" end
		if e.description ~= nil and e.description ~= "" then
			subText = IBM.OneLine(e.description)
		elseif e.fromTracker then
			subText = ""   -- core: tracker activities have no encounter description
		else
			subText = "info pending"
		end
		-- v0.2.3: "ARES Mission: Threat Level 2" -> title "ARES Mission",
		-- second line "Threat Level 2" + description.
		local shortTitle, rest = IBM.SplitAresTitle(titleText)
		if rest ~= nil then
			titleText = shortTitle
			if e.description ~= nil and e.description ~= "" then
				subText = rest .. " - " .. subText
			else
				subText = rest
			end
		end
			-- v0.4.2: plain "ARES Mission" gets a short subtype, e.g. "ARES Mission - LGV".
			-- v0.4.6: "ARES Mission: Threat Level 2" also shows as "ARES Mission" on the card,
			-- so it gets the subtype too (datapad missions use this title).
			-- Only Threat Level 2: Threat Level 5 world bosses and named titles stay as they are.
			local taggable = (rest == nil and string.lower(IBM.OneLine(titleText)) == "ares mission")
				or (rest ~= nil and string.lower(IBM.OneLine(rest)) == "threat level 2"
					and string.lower(IBM.OneLine(titleText)) == "ares mission")
			if taggable then
				local sub = IBM.AresSubtype(e)
				if sub ~= nil then titleText = "ARES Mission - " .. sub end
			end
		end
	local distText = IBM.FormatDistance(e.latestDistM)
	-- v0.2.0: live progress (remaining/total) replaces the starting badge when we have it.
	local badgeText = e.progressText or e.badge or ""
	-- v0.3.3: never show a negative percentage; fall back to the starting badge or blank.
	if e.progressText ~= nil and string.match(badgeText, "^%-%d") then
		badgeText = e.badge or ""
	end
	-- v0.3.2: live "remaining/total" counters say what is being counted, e.g. "1/4 shards".
	if e.progressText ~= nil and not e.progressIsPercent and string.match(badgeText, "^%d+/%d+$") then
		local noun = IBM.FractionNoun(e)
		if noun ~= nil then
			if tonumber(e.progressTotal) == 1 and string.sub(noun, -1) == "s" then noun = string.sub(noun, 1, -2) end
			badgeText = badgeText .. " " .. noun
		end
	end
	-- v0.3.2: a Melding Tornado percentage is the core, e.g. "80% core".
	if e.progressIsPercent and IBM.IsTornado(e) and string.match(badgeText, "^%d+%%$") then
		badgeText = badgeText .. " core"
	end
	-- v0.2.3: full strings; RefreshUI cuts them to the pixel space actually free.
	-- v0.4.2: objective nouns start with a capital letter ("3 Pods", "2/3 Pods", "80% Core").
	-- Time badges like "150s" have no noun and stay unchanged.
	if string.match(badgeText, "^%d+/%d+%s+%a") or string.match(badgeText, "^%d+%s+%a") or string.match(badgeText, "^%d+%%%s+%a") then
		badgeText = IBM.CapitalizeNoun(badgeText)
	end
	return titleText, subText, distText, badgeText
end

-- v0.2.3: work out pixel limits for one row and cut title/subline to fit.
-- leftShifted = true when the left timer box is shown (boss or mission countdown).
function IBM.FitRowTexts(titleText, subText, distText, badgeText, leftShifted)
	local bodyLeft = IBM.LIST_LEFT_PX + IBM.BODY_LEFT_NORMAL   -- v0.3.1: timer moved to the top right, text always starts at x=74
	local bodyWidth = IBM.BODY_RIGHT_PX - bodyLeft

	-- badge: box wide enough for its text, right edge at 526
	local badgeBox = 0
	if badgeText ~= nil and badgeText ~= "" then
		badgeBox = math.ceil(IBM.TextPx(badgeText, IBM.PX_BOLD_13)) + 6
	end
	-- v0.3.1: title gets the full card width, unless the timer box is shown at the top right
	local titleMax = bodyWidth
	if leftShifted then titleMax = (IBM.TIMER_LEFT_PX - IBM.TEXT_GAP) - bodyLeft end
	local title = IBM.FitPx(titleText, titleMax, IBM.Metrics().titleChar)

	-- v0.2.6: the description uses the full card width
	local subMax = bodyWidth
	local sub = IBM.FitPx(subText, subMax, IBM.Metrics().descChar)
	return title, sub, bodyWidth, badgeBox, titleMax, subMax
end


-- ---------------------------------------------------------------------------
-- v0.3.0: customization (colors, font sizes, show descriptions)
-- Everything lives on the IBM table so no new top-level locals are needed.
-- ---------------------------------------------------------------------------
IBM.LOOK_DEFAULTS = {
	showDesc = false,   -- v0.5.0: descriptions off by default
	arrow = "FFFFFF",
	distance = "B8B8B8",
	title = "FFFFFF",
	objective = "38E8FF",
	desc = "C8D8E8",
	boss = "FFE082",
	warbringer = "FF8585",
	tornado = "C89EFF",
	-- v1.0.4: header colors and daily mission title color
	headerMissions = "FFBF00",   -- dark orange saved on Core Missions header
	headerDaily = "FFBA00",      -- dark orange saved on Core Daily Missions header
	headerCountNum = "B8B8B8",
	headerCountWord = "B8B8B8",
	dailyTitle = "FFFFFF",
	fontTitle = "Bold_15",
	fontObjective = "Bold_13",
	fontDesc = "Demi_11",
	fontDistance = "Bold_13",
	-- v1.0.1: per-type priority 1-10 (replaces the old Pin checkboxes)
	-- v1.0.6: ranks come from the 10 priority slots. Unassigned types use 11.
	prioMission = "1",
	prioInstanceStep = "2",
	prioBoss = "3",
	prioTornado = "4",
	prioWarbringer = "5",
	prioOutpost = "6",
	prioResourceNode = "7",
	prioEncounter = "8",
	prioAchievement = "10",
	prioSlot1 = "prioMission",
	prioSlot2 = "prioInstanceStep",
	prioSlot3 = "prioBoss",
	prioSlot4 = "prioTornado",
	prioSlot5 = "prioWarbringer",
	prioSlot6 = "prioOutpost",
	prioSlot7 = "prioResourceNode",
	prioSlot8 = "prioEncounter",
	prioSlot9 = "none",
	prioSlot10 = "prioAchievement",
	showRings = false,   -- "Enable map markers": off by default (kept off, Dec 25 2:59 AM CT)
	ringSize = 190,
	-- v0.5.0: per-type map ring toggles
	ringBoss = true,
	ringTornado = true,
	ringWarbringer = false,
	ringDefault = false,
}
-- Stripe tints used while the matching color is still the default (pixel-identical to v0.2.8).
IBM.LOOK_DEFAULT_STRIPE = { boss = "#FFAA22", warbringer = "#FF6A6A", tornado = "#A66BFF" }
-- Font choices: every name is a real Eurostile font in ARES-35 skins/human_skin.xml.
IBM.FONT_CHOICES = {
	fontTitle = { "Bold_13", "Bold_15", "Bold_17" },
	fontObjective = { "Bold_11", "Bold_13", "Bold_15" },
	fontDesc = { "Demi_9", "Demi_10", "Demi_11", "Demi_12", "Demi_13" },
	fontDistance = { "Bold_11", "Bold_13", "Bold_15" },
}
IBM.LOOK_KEYS = {
	"showDesc", "arrow", "distance", "title", "objective", "desc", "boss", "warbringer", "tornado",
	"headerMissions", "headerDaily", "headerCountNum", "headerCountWord", "dailyTitle",
	"fontTitle", "fontObjective", "fontDesc", "fontDistance",
	"prioBoss", "prioTornado", "prioWarbringer", "prioInstanceStep", "prioEncounter",
	"prioOutpost", "prioResourceNode", "prioMission", "prioAchievement",
	"prioSlot1", "prioSlot2", "prioSlot3", "prioSlot4", "prioSlot5",
	"prioSlot6", "prioSlot7", "prioSlot8", "prioSlot9", "prioSlot10",
	"showRings",
	"ringSize",
	"ringBoss", "ringTornado", "ringWarbringer", "ringDefault",
}
IBM.SETTING_LOOK = "ibm_look"
IBM.look = {}
for _, k in ipairs(IBM.LOOK_KEYS) do IBM.look[k] = IBM.LOOK_DEFAULTS[k] end

-- Read a color from any form the color picker or saved settings can give:
-- {tint="RRGGBB"}, JSON text with "tint", "RRGGBB", "#RRGGBB", "AARRGGBB". Returns "RRGGBB" or nil.
function IBM.NormalizeColor(v)
	if type(v) == "table" then v = v.tint or v.Tint or v.color end
	if type(v) ~= "string" then return nil end
	local t = string.match(v, '"tint"%s*:%s*"#?(%x+)"')
	if t ~= nil then v = t end
	v = string.gsub(v, "#", "")
	if string.len(v) == 8 then v = string.sub(v, 3) end
	if string.len(v) ~= 6 or string.match(v, "^%x+$") == nil then return nil end
	return string.upper(v)
end

function IBM.ValidFont(key, name)
	for _, f in ipairs(IBM.FONT_CHOICES[key] or {}) do
		if f == name then return true end
	end
	return false
end

function IBM.FontPx(name, fallback)
	return tonumber(string.match(tostring(name or ""), "_(%d+)")) or fallback
end

local function ibmRound(x) return math.floor(x + 0.5) end

-- Layout numbers for the current font choices, scaled from the measured defaults
-- (Bold_15 title box 21, Bold_13 objective box 18, Demi_11 pitch 20, Bold_13 distance box 16).
function IBM.Metrics()
	local ts = IBM.FontPx(IBM.look.fontTitle, 15)
	local os_ = IBM.FontPx(IBM.look.fontObjective, 13)
	local ds = IBM.FontPx(IBM.look.fontDesc, 11)
	local xs = IBM.FontPx(IBM.look.fontDistance, 13)
	local m = {}
	m.titleH = ibmRound(21 * ts / 15)
	m.titleBottom = 6 + m.titleH   -- v0.3.0: title top 6 (+3 px padding)
	m.objH = ibmRound(18 * os_ / 13)
	m.pitch = ibmRound(20 * ds / 11)
	m.distH = ibmRound(16 * xs / 13)
	m.gutterH = 36 + m.distH          -- arrow 34 + gap 2 + distance
	m.minRow = math.max(56, m.gutterH + 4)
	m.titleChar = 13.0 * ts / 15
	m.descChar = 7.5 * ds / 11   -- v0.3.4: measured Demi_11 is about 7.4 px/char (was 8.0)
	m.objChar = 13.0 * os_ / 13
	return m
end

function IBM.SetFont(widget, font)
	if widget ~= nil and type(widget.SetFont) == "function" then widget:SetFont(font) end
end

function IBM.SaveLook()
	if type(Component) ~= "table" or type(Component.SaveSetting) ~= "function" then return end
	local copy = {}
	for _, k in ipairs(IBM.LOOK_KEYS) do copy[k] = IBM.look[k] end
	Component.SaveSetting(IBM.SETTING_LOOK, copy)
end

function IBM.LoadLook()
	if type(Component) ~= "table" or type(Component.GetSetting) ~= "function" then return end
	local saved = Component.GetSetting(IBM.SETTING_LOOK)
	if type(saved) ~= "table" then
		IBM.SyncPrioRanksFromSlots()
		return
	end
	local savedSlots = false
	for _, k in ipairs(IBM.LOOK_KEYS) do
		local v = saved[k]
		if v ~= nil then
			if k == "showDesc" or k == "showRings" or string.sub(k, 1, 3) == "pin" or string.sub(k, 1, 4) == "ring" and k ~= "ringSize" then
				if type(v) == "boolean" then IBM.look[k] = v end
			elseif k == "ringSize" then
				if tonumber(v) ~= nil then IBM.look[k] = IBM.ClampRingSize(v) end
			elseif string.sub(k, 1, 8) == "prioSlot" then
				if IBM.IsPrioSlotValue(v) then IBM.look[k] = v end
				savedSlots = true
			elseif string.sub(k, 1, 4) == "prio" then
				local pv = IBM.NormalizePrio(v)
				if pv ~= nil then IBM.look[k] = pv end
			elseif string.sub(k, 1, 4) == "font" then
				if IBM.ValidFont(k, v) then IBM.look[k] = v end
			else
				local c = IBM.NormalizeColor(v)
				if c ~= nil then IBM.look[k] = c end
			end
		end
	end
	-- v1.0.6: old saves have per-type numbers, not slots. Use the new slot defaults
	-- until the player saves the new Priority slots.
	if not savedSlots then
		for i = 1, 10 do
			local key = "prioSlot" .. i
			IBM.look[key] = IBM.LOOK_DEFAULTS[key]
		end
	end
	IBM.DedupePrioSlots()
end

function IBM.ResetLook()
	for _, k in ipairs(IBM.LOOK_KEYS) do IBM.look[k] = IBM.LOOK_DEFAULTS[k] end
	IBM.SaveLook()
	IBM.ApplyRingSize()
	-- Also clear the Interface Options saved values so the options window shows the defaults after /reloadui.
	if type(Component) == "table" and type(Component.SaveSetting) == "function" then
		for _, id in ipairs({ "ShowDescriptions", "ShowWaypointRings", "RingBoss", "RingTornado", "RingWarbringer", "RingDefault" }) do
			Component.SaveSetting("Option-checkbox:" .. id, nil)
		end
		for _, id in ipairs(IBM.COLOR_OPTION_IDS) do
			Component.SaveSetting("Option-colorpicker:" .. id, nil)
		end
		Component.SaveSetting("Option-slider:RingSize", nil)
		for _, id in ipairs({ "FontTitle", "FontObjective", "FontDesc", "FontDistance" }) do
			Component.SaveSetting("Option-listmenu:" .. id, nil)
		end
		-- v1.0.1: the old priority dropdowns, and v1.0.6 priority slots
		for _, t in ipairs(IBM.PRIO_TYPES) do
			Component.SaveSetting("Option-listmenu:" .. t.id, nil)
		end
		for _, t in ipairs(IBM.PRIO_SLOTS) do
			Component.SaveSetting("Option-listmenu:" .. t.id, nil)
		end
		-- Daily list default is on. Clear the saved choice so a reset goes back to on.
		Component.SaveSetting("Option-checkbox:UseDailyList", nil)
		Component.SaveSetting(IBM.SETTING_DAILY_USE, nil)
	end
	IBM.useDailyList = true
	IBM.RefreshUI()
end

-- v1.0.4: all 13 color picker ids (8 old + 5 new), used by resets.
IBM.COLOR_OPTION_IDS = {
	"ColorHeaderMissions", "ColorHeaderDaily", "ColorHeaderCountNum", "ColorHeaderCountWord",
	"ColorTitle", "ColorObjective", "ColorDesc",
	"ColorArrow", "ColorDistance",
	"ColorBoss", "ColorTornado", "ColorWarbringer", "ColorDailyTitle",
}

-- v1.0.4: "Reset colors to defaults" in the Colors subtab. Only the 13 colors go back
-- to their defaults; font sizes, priority and the other look settings stay as they are.
function IBM.ResetColors()
	for _, id in ipairs(IBM.COLOR_OPTION_IDS) do
		local key = IBM.COLOR_OPTION_KEYS[id]
		if key ~= nil then IBM.look[key] = IBM.LOOK_DEFAULTS[key] end
	end
	IBM.SaveLook()
	if type(Component) == "table" and type(Component.SaveSetting) == "function" then
		for _, id in ipairs(IBM.COLOR_OPTION_IDS) do
			Component.SaveSetting("Option-colorpicker:" .. id, nil)
		end
	end
	IBM.RefreshUI()   -- also refreshes the Daily Missions window (v1.0.2 hook)
end

-- v0.3.0: blend a special mission color into the dark row base (#0C1016) so the card
-- gets one uniform subtle hue, instead of a bright tint over the old SoftPanel.
IBM.ROW_BASE = { 0x0C, 0x10, 0x16 }
IBM.ROW_BLEND = 0.16
function IBM.RowTint(hex)
	local r = tonumber(string.sub(hex, 1, 2), 16) or 255
	local g = tonumber(string.sub(hex, 3, 4), 16) or 255
	local b = tonumber(string.sub(hex, 5, 6), 16) or 255
	local function mix(base, c) return math.floor(base + (c - base) * IBM.ROW_BLEND + 0.5) end
	return string.format("#%02X%02X%02X", mix(IBM.ROW_BASE[1], r), mix(IBM.ROW_BASE[2], g), mix(IBM.ROW_BASE[3], b))
end

-- v1.0.4: header colors. Text colors are plain 6-digit hex (no #), like the row text.
function IBM.ApplyHeaderColors()
	local look = IBM.look or {}
	local d = IBM.LOOK_DEFAULTS
	IBM.SetTextColor(IBM.widgets and IBM.widgets.headerTitle, look.headerMissions or d.headerMissions)
	local dw = IBM.dailyWidgets
	if type(dw) == "table" then
		IBM.SetTextColor(dw.headerTitle, look.headerDaily or d.headerDaily)
	end
end

-- v1.0.4: write the header count ("3 active", "2 of 5 active", "0 active") with the
-- digits in the "Active count number" color and the words in the "Active count label" color.
-- Uses the stock TextFormat library (same as EncounterManager), which colors parts of one
-- <Text> widget, so no XML change is needed. Falls back to one plain color if missing.
function IBM.SetHeaderCount(widget, text)
	if widget == nil then return end
	text = tostring(text or "")
	IBM.SetText(widget, text)
	local look = IBM.look or {}
	local d = IBM.LOOK_DEFAULTS
	local numHex = "#" .. (look.headerCountNum or d.headerCountNum)
	local wordHex = "#" .. (look.headerCountWord or d.headerCountWord)
	if type(TextFormat) == "table" and type(TextFormat.Create) == "function" and type(widget.GetType) == "function" then
		local tf = TextFormat.Create()
		local pos = 1
		local len = string.len(text)
		while pos <= len do
			local s, e = string.find(text, "%d+", pos)
			if s == nil then
				tf:AppendColor(wordHex)
				tf:AppendText(string.sub(text, pos))
				break
			end
			if s > pos then
				tf:AppendColor(wordHex)
				tf:AppendText(string.sub(text, pos, s - 1))
			end
			tf:AppendColor(numHex)
			tf:AppendText(string.sub(text, s, e))
			pos = e + 1
		end
		tf:ApplyTo(widget)
	else
		IBM.SetTextColor(widget, look.headerCountWord or d.headerCountWord)
	end
end

function IBM.RefreshUI()
	if not IBM.uiReady then return end
	local list = IBM.SortedEntries()
	local totalActive = #list
	local showCount = math.min(totalActive, IBM.maxRows)

	-- Header text stays compact and clear.
	IBM.SetText(IBM.widgets.headerTitle, "Missions")   -- v0.5.0: was "Nearby Mission(s)"
	IBM.ApplyHeaderColors()   -- v1.0.4
	if totalActive == 0 then
		IBM.SetHeaderCount(IBM.widgets.headerCount, "0 active")
	elseif showCount < totalActive then
		IBM.SetHeaderCount(IBM.widgets.headerCount, showCount .. " of " .. totalActive .. " active")
	else
		IBM.SetHeaderCount(IBM.widgets.headerCount, totalActive .. " active")
	end

	IBM.shownRows = {}
	IBM.shownRowCount = 0
	if totalActive == 0 then
		-- Keep 1 clean status row so the user knows the tracker is running.
		local row = IBM.widgets.rows[1]
		IBM.SetVisible(row.group, true)
		IBM.ShowArrow(row.arrow, false)
		IBM.SetVisible(row.timer, false)
		IBM.SetTint(row.bg, "#0C1016")
		if row.body ~= nil and type(row.body.SetDims) == "function" then
			row.body:SetDims("left:" .. IBM.BODY_LEFT_NORMAL .. "; right:" .. IBM.BODY_RIGHT .. "; top:0; bottom:100%")
		end
		IBM.SetText(row.title, "No nearby missions")
		IBM.SetTextColor(row.title, IBM.COLOR_SUB)
		IBM.SetText(row.dist, "")
		IBM.SetText(row.distO1, "")
		IBM.SetText(row.distO2, "")
		IBM.SetText(row.distO3, "")
		IBM.SetText(row.distO4, "")
		IBM.SetText(row.sub, "Scanning map markers...")
		IBM.SetText(row.badge, "")
		for i = 2, IBM.MAX_ROWS_LIMIT do
			IBM.SetVisible(IBM.widgets.rows[i].group, false)
			IBM.ShowArrow(IBM.widgets.rows[i].arrow, false)
		end
		IBM.ResizeFrameForRows(1)
		-- v0.4.11: resizing can go through InterfaceOptions.ChangeFrameHeight; re-apply the
		-- hide rules so mission updates never bring the window back in the garage etc.
		IBM.ApplyVisibility()
		return
	end

	local rowTop = 0
	local rowsHeightSum = 0
	for i = 1, IBM.MAX_ROWS_LIMIT do
		local row = IBM.widgets.rows[i]
		local e = (i <= showCount) and list[i] or nil
		if e ~= nil then
			IBM.SetVisible(row.group, true)
			IBM.shownRows[i] = e
			local titleText, subText, distText, badgeText = IBM.BuildRowStrings(e)
			-- progress turns green when nothing is left (0/6)
			if e.progressText ~= nil and e.progressRemaining == 0 and not e.progressIsPercent then
				IBM.SetTextColor(row.badge, IBM.COLOR_TIMER_LIVE)
			else
				IBM.SetTextColor(row.badge, IBM.look.objective)
			end

			if e.isBoss then
				if IBM.look.boss == IBM.LOOK_DEFAULTS.boss then
					IBM.SetTint(row.bg, IBM.RowTint(IBM.look.boss))
				else
					IBM.SetTint(row.bg, IBM.RowTint(IBM.look.boss))
				end
				IBM.SetVisible(row.timer, true)
				if row.body ~= nil and type(row.body.SetDims) == "function" then
					row.body:SetDims("left:" .. IBM.BODY_LEFT_NORMAL .. "; right:" .. IBM.BODY_RIGHT .. "; top:0; bottom:100%")
				end
				local cdText = IBM.FormatCountdown(e.bossStartRemaining)
				local textHex = IBM.COLOR_TIMER_NORMAL
				local borderTint = IBM.TINT_BORDER_NORMAL
				-- v0.5.0: the top-of-screen mission timer (EncounterHUD hudtimer_timer, read with
				-- Game.GetEncounterUiFields) goes into this SAME timer box on a World Boss card,
				-- but only after the boss spawn countdown has finished (0 / LIVE / BOSS), so the
				-- more specific spawn countdown is never overwritten. One timer box per card.
				local hudLeft = IBM.MissionTimerLeft(e)
				local spawnCounting = type(e.bossStartRemaining) == "number" and e.bossStartRemaining > 0
				if hudLeft ~= nil and not spawnCounting then
					cdText = IBM.FormatMissionTimer(hudLeft)
					if hudLeft <= 60 then
						textHex = IBM.COLOR_TIMER_URGENT
						borderTint = IBM.TINT_BORDER_URGENT
					end
				elseif type(e.bossStartRemaining) == "number" then
					if e.bossStartRemaining <= 0 then
						textHex = IBM.COLOR_TIMER_LIVE
						borderTint = IBM.TINT_BORDER_LIVE
					elseif e.bossStartRemaining <= 60 then
						textHex = IBM.COLOR_TIMER_URGENT
						borderTint = IBM.TINT_BORDER_URGENT
					end
				end
				IBM.SetOutlinedText(row, cdText, textHex, borderTint)
				IBM.SetTextColor(row.title, IBM.look.boss)
			else
				IBM.SetTint(row.bg, "#0C1016")
				local left = IBM.MissionTimerLeft(e)
				if left ~= nil then
					-- v0.2.2: mission countdown (e.g. 06:40) in the same left timer box as world bosses.
					IBM.SetVisible(row.timer, true)
					if row.body ~= nil and type(row.body.SetDims) == "function" then
						row.body:SetDims("left:" .. IBM.BODY_LEFT_NORMAL .. "; right:" .. IBM.BODY_RIGHT .. "; top:0; bottom:100%")
					end
					local textHex = IBM.COLOR_TIMER_NORMAL
					local borderTint = IBM.TINT_BORDER_NORMAL
					if left <= 60 then
						textHex = IBM.COLOR_TIMER_URGENT
						borderTint = IBM.TINT_BORDER_URGENT
					end
					IBM.SetOutlinedText(row, IBM.FormatMissionTimer(left), textHex, borderTint)
				else
					IBM.SetVisible(row.timer, false)
					if row.body ~= nil and type(row.body.SetDims) == "function" then
						row.body:SetDims("left:" .. IBM.BODY_LEFT_NORMAL .. "; right:" .. IBM.BODY_RIGHT .. "; top:0; bottom:100%")
					end
				end
				if IBM.IsWarbringer(e) then
					-- v0.2.4: Chosen Warbringer gets a light-red accent, like the boss gold.
					IBM.SetTextColor(row.title, IBM.look.warbringer)
					if IBM.look.warbringer == IBM.LOOK_DEFAULTS.warbringer then
						IBM.SetTint(row.bg, IBM.RowTint(IBM.look.warbringer))
					else
						IBM.SetTint(row.bg, IBM.RowTint(IBM.look.warbringer))
					end
				elseif IBM.IsTornado(e) then
					-- v0.2.6: Melding Tornado gets a light-purple accent.
					IBM.SetTextColor(row.title, IBM.look.tornado)
					if IBM.look.tornado == IBM.LOOK_DEFAULTS.tornado then
						IBM.SetTint(row.bg, IBM.RowTint(IBM.look.tornado))
					else
						IBM.SetTint(row.bg, IBM.RowTint(IBM.look.tornado))
					end
				elseif IBM.IsDailyEntry ~= nil and IBM.IsDailyEntry(e) then
					-- v1.0.4: daily rows shown in the Missions window (daily list off) use the daily title color
					IBM.SetTextColor(row.title, IBM.look.dailyTitle or IBM.LOOK_DEFAULTS.dailyTitle)
				else
					IBM.SetTextColor(row.title, IBM.look.title)
				end
			end

			-- v0.2.3: cut title/subline to the free pixel space and size the badge box.
			local leftShifted = e.isBoss or ((not e.isBoss) and IBM.MissionTimerLeft(e) ~= nil)
			local fitTitle, fitSub, bodyWidth, badgeBox = IBM.FitRowTexts(titleText, subText, distText, badgeText, leftShifted)
			-- v0.2.4: descriptions word-wrap (max 3 lines) instead of being cut.
			-- Line 1 stops before the badge; later lines use the full width,
			-- because the badge only sits beside the first description line.
			local subLines = 1
			if not e.isBoss then
				local bodyLeft = IBM.LIST_LEFT_PX + IBM.BODY_LEFT_NORMAL   -- v0.3.1: timer moved to the top right, text always starts at x=74
				-- v0.2.6: every description line uses the full card width
				local lines = IBM.WrapPx(subText, bodyWidth, bodyWidth, IBM.MAX_DESC_LINES, IBM.Metrics().descChar)
				subLines = #lines
				fitSub = table.concat(lines, "\n")
			end
			-- v0.2.8: objective line under the title (only when the row has an objective),
			-- description below that. Rows without an objective keep the v0.2.7 layout.
			local m = IBM.Metrics()
			-- v0.4.12: World Boss rows show their pre-spawn objective too (e.g. "1/3 Burrows"),
			-- on a third line under the boss name. Once the boss fight has started, or when the
			-- boss has no countable objective, the card looks exactly as before.
			local bossObj = false
			if e.isBoss and badgeText ~= nil and badgeText ~= "" and not e.bossFightStarted and not e.progressIsPercent then
				bossObj = true
			end
			local hasObj = ((not e.isBoss) or bossObj) and badgeText ~= nil and badgeText ~= ""
			-- v0.3.1: with the small Bold_13 title the 22 px timer box reaches 2 px below the title line,
			-- so on timer rows push the objective/description down to stay clear of it.
			local lineTop = m.titleBottom
			if leftShifted then
				local tb = 6 + math.floor((m.titleH - IBM.TIMER_BOX_H) / 2) + IBM.TIMER_BOX_H
				if tb > lineTop then lineTop = tb end
			end
			local objTop = lineTop
			local subTop = lineTop
			if hasObj then subTop = objTop + m.objH + 2 end
			local bossNameH = math.max(20, m.pitch)
			if bossObj then
				-- v0.4.12: line 2 stays the boss name, the objective goes on line 3 below it
				subTop = lineTop
				objTop = lineTop + bossNameH + 2
			end
			IBM.SetVisible(row.badge, hasObj)
			-- v0.3.0: "Show descriptions" off hides the description (boss name on boss rows stays)
			local showSub = e.isBoss or IBM.look.showDesc
			IBM.SetVisible(row.sub, showSub)
			if not showSub then subLines = 0 end
			-- v0.2.6: rows are at least 56 px so arrow + distance fit in the left gutter
			local rowHeight = m.minRow
			if not showSub then
				local bottom = hasObj and (objTop + m.objH) or m.titleBottom
				if bottom + 8 > rowHeight then rowHeight = bottom + 8 end
			elseif subLines > 1 or hasObj then
				rowHeight = subTop + subLines * m.pitch + 8
			end
			if bossObj then
				-- v0.4.12: room for the boss name line plus the objective line under it
				local bottom = objTop + m.objH + 8
				if bottom > rowHeight then rowHeight = bottom end
			end
			if rowHeight < m.minRow then rowHeight = m.minRow end
			-- v0.3.1: timer box at the top right, vertically centered on the title line
			if row.timer ~= nil and type(row.timer.SetDims) == "function" then
				local timerTop = 6 + math.floor((m.titleH - IBM.TIMER_BOX_H) / 2)
				row.timer:SetDims("left:" .. tostring(IBM.TIMER_LEFT_PX) .. "; width:64; top:" .. tostring(timerTop) .. "; height:" .. tostring(IBM.TIMER_BOX_H))
			end
			-- fonts and colors that can be customized
			IBM.SetFont(row.title, IBM.look.fontTitle)
			IBM.SetFont(row.badge, IBM.look.fontObjective)
			IBM.SetFont(row.sub, IBM.look.fontDesc)
			IBM.SetTextColor(row.sub, e.isBoss and IBM.COLOR_SUB or IBM.look.desc)
			IBM.SetFont(row.dist, IBM.look.fontDistance)
			IBM.SetTextColor(row.dist, IBM.look.distance)
			for k = 1, 4 do IBM.SetFont(row["distO" .. k], IBM.look.fontDistance) end
			if row.arrow ~= nil and type(row.arrow.SetParam) == "function" then row.arrow:SetParam("tint", "#" .. IBM.look.arrow) end
			if row.group ~= nil and type(row.group.SetDims) == "function" then
				row.group:SetDims("left:0; right:100%; top:" .. tostring(rowTop) .. "; height:" .. tostring(rowHeight))
			end
			if row.arrow ~= nil and type(row.arrow.SetDims) == "function" then
				-- v0.2.6: arrow + distance group (52 px) centered in the transparent left gutter
				local gutTop = math.floor((rowHeight - m.gutterH) / 2)
				row.arrow:SetDims("left:11; width:34; top:" .. tostring(gutTop) .. "; height:34")
				local dt = gutTop + 36
				local dh = m.distH
				if row.dist ~= nil and type(row.dist.SetDims) == "function" then row.dist:SetDims(string.format("left:1; width:56; top:%d; height:" .. tostring(dh) .. "", dt)) end
				if row.distO1 ~= nil and type(row.distO1.SetDims) == "function" then row.distO1:SetDims(string.format("left:0; width:56; top:%d; height:" .. tostring(dh) .. "", dt)) end
				if row.distO2 ~= nil and type(row.distO2.SetDims) == "function" then row.distO2:SetDims(string.format("left:2; width:56; top:%d; height:" .. tostring(dh) .. "", dt)) end
				if row.distO3 ~= nil and type(row.distO3.SetDims) == "function" then row.distO3:SetDims(string.format("left:0; width:56; top:%d; height:" .. tostring(dh) .. "", dt - 1)) end
				if row.distO4 ~= nil and type(row.distO4.SetDims) == "function" then row.distO4:SetDims(string.format("left:0; width:56; top:%d; height:" .. tostring(dh) .. "", dt + 1)) end
			end
			rowTop = rowTop + rowHeight + 2
			rowsHeightSum = rowsHeightSum + rowHeight + 2

			if row.sub ~= nil and type(row.sub.SetDims) == "function" then
				-- the box is the full width; the Lua wrap already keeps line 1 clear of the badge
				local subRightEdge = bodyWidth
				if subRightEdge < 1 then subRightEdge = 1 end
				local subH = (subLines > 1) and (subLines * m.pitch + 2) or math.max(20, m.pitch)
				row.sub:SetDims("left:0; width:" .. tostring(subRightEdge) .. "; top:" .. tostring(subTop) .. "; height:" .. tostring(subH))
				if row.badge ~= nil and type(row.badge.SetDims) == "function" then
					-- v0.2.8: left-aligned objective line right below the title
					row.badge:SetDims("left:0; width:" .. tostring(subRightEdge) .. "; top:" .. tostring(objTop) .. "; height:" .. tostring(m.objH))
				end
			end
			if row.title ~= nil and type(row.title.SetDims) == "function" then
				local titleRightEdge = bodyWidth
				if leftShifted then titleRightEdge = (IBM.TIMER_LEFT_PX - IBM.TEXT_GAP) - IBM.BODY_LEFT_NORMAL end
				if titleRightEdge < 1 then titleRightEdge = 1 end
				row.title:SetDims("left:0; width:" .. tostring(math.floor(titleRightEdge)) .. "; top:6; height:" .. tostring(m.titleH))
			end
			IBM.SetText(row.title, fitTitle)
			IBM.SetText(row.dist, distText)
			IBM.SetText(row.distO1, distText)
			IBM.SetText(row.distO2, distText)
			IBM.SetText(row.distO3, distText)
			IBM.SetText(row.distO4, distText)
			IBM.SetText(row.sub, fitSub)
			IBM.SetText(row.badge, badgeText)
		else
			-- Hidden row (no mission, or beyond maxRows): hide the row AND its arrow ring.
			IBM.SetVisible(row.group, false)
			IBM.ShowArrow(row.arrow, false)
			IBM.SetVisible(row.timer, false)
		end
	end
	IBM.shownRowCount = showCount
	IBM.SyncRings()

	IBM.ResizeFrameToHeight(IBM.FRAME_PAD_HEIGHT + rowsHeightSum)
	IBM.UpdateArrows()
	IBM.ApplyVisibility()   -- v0.4.11: keep the window hidden while a hide reason is active
end

-- ---------------------------------------------------------------------------
-- Interface Options setup (called once during ON_COMPONENT_LOAD)
-- ---------------------------------------------------------------------------

IBM.COLOR_OPTION_KEYS = {
	ColorArrow = "arrow", ColorDistance = "distance", ColorTitle = "title", ColorObjective = "objective",
	ColorDesc = "desc", ColorBoss = "boss", ColorWarbringer = "warbringer", ColorTornado = "tornado",
	-- v1.0.4: header colors and daily mission title color
	ColorHeaderMissions = "headerMissions", ColorHeaderDaily = "headerDaily",
	ColorHeaderCountNum = "headerCountNum", ColorHeaderCountWord = "headerCountWord",
	ColorDailyTitle = "dailyTitle",
}
IBM.FONT_OPTION_KEYS = {
	FontTitle = "fontTitle", FontObjective = "fontObjective", FontDesc = "fontDesc", FontDistance = "fontDistance",
}

IBM.RING_OPTION_KEYS = { RingBoss = "ringBoss", RingTornado = "ringTornado", RingWarbringer = "ringWarbringer", RingDefault = "ringDefault" }
IBM.PRIO_OPTION_KEYS = {}
for _, t in ipairs(IBM.PRIO_TYPES) do IBM.PRIO_OPTION_KEYS[t.id] = t.key end
IBM.PRIO_SLOT_IDS = {}
for i, t in ipairs(IBM.PRIO_SLOTS) do IBM.PRIO_SLOT_IDS[t.id] = i end

function IBM.OnOptionChanged(id, val)
	if id == "IBMResetColors" then
		-- v1.0.4: reset only the colors. Ignore the saved value sent while options load.
		if IBM.optionsLoaded then IBM.ResetColors() end
	elseif id == "IBMResetPos" or id == "DailyResetFrame" then
		-- v0.5.0: same reset as the other Infobucket addons. Ignore the saved value sent while options load.
		if IBM.optionsLoaded then
			-- ARES-35 has no pcall, so check the functions exist first, then call directly (same as Deployables/Glider/Thumper).
			if type(Component) == "table" and type(Component.PostMessage) == "function" and type(Component.GetInfo) == "function" then
				Component.PostMessage(Component.GetInfo() .. ":_Liaison", "ApplyDefaults", "")
			end
		end
	elseif id == "IBMHideActivities" then
		IBM.SetHideActivities(val == true or val == "true" or val == 1, true)
	elseif id == "IBMEnabled" then
		IBM.SetEnabled(val == true or val == "true" or val == 1, true)
	elseif id == "UseDailyList" then
		IBM.SetDailyUse(IBDTruthyOpt(val), true)
	elseif id == "DailyMaxRows" then
		if tonumber(val) ~= nil then
			IBM.dailyMaxRows = IBM.ClampMaxRows(val)
			if type(Component) == "table" and type(Component.SaveSetting) == "function" then
				Component.SaveSetting(IBM.SETTING_DAILY_MAX, IBM.dailyMaxRows)
			end
			IBM.RefreshUI()
		end
	elseif id == "DailyShowDesc" then
		IBM.dailyShowDesc = (val == true or val == "true")
		IBM.dailyDescSaved = true
		if type(Component) == "table" and type(Component.SaveSetting) == "function" then
			Component.SaveSetting(IBM.SETTING_DAILY_DESC, IBM.dailyShowDesc)
		end
		IBM.RefreshUI()
	elseif id == "MaxMissions" then
		local clamped = IBM.ClampMaxRows(val)
		IBM.maxRows = clamped
		if type(Component) == "table" and type(Component.SaveSetting) == "function" then
			Component.SaveSetting(IBM.SETTING_MAX_ROWS, clamped)
		end
		IBM.RefreshUI()
	elseif id == "ShowTracker" then
		-- v0.5.0: option removed; ignore any old saved value.
	elseif id == "SubRadius" then
		if tonumber(val) ~= nil then
			IBM.radius = IBM.ClampRadius(val)
			if type(Component) == "table" and type(Component.SaveSetting) == "function" then
				Component.SaveSetting(IBM.SETTING_RADIUS, IBM.radius)
			end
			IBM.UpdateProgress()
			IBM.RefreshUI()
		end
	elseif IBM.PRIO_SLOT_IDS[id] ~= nil then
		-- v1.0.6: a priority slot picked a mission type, or None.
		local slot = IBM.PRIO_SLOT_IDS[id]
		local value = val
		if type(value) ~= "string" then value = tostring(value or "") end
		if IBM.IsPrioSlotValue(value) then
			IBM.SetPrioSlot(slot, value, IBM.optionsLoaded == true)
			if IBM.optionsLoaded then
				IBM.SaveLook()
				IBM.RefreshUI()
			end
		end
	elseif id == "RingSize" then
		if tonumber(val) ~= nil then IBM.SetRingSize(val) end
	elseif id == "ShowWaypointRings" then
		IBM.SetRings(val == true or val == "true")
	elseif IBM.RING_OPTION_KEYS[id] ~= nil then
		IBM.look[IBM.RING_OPTION_KEYS[id]] = (val == true or val == "true")
		IBM.SaveLook()
		IBM.SyncRings()
	elseif id == "ShowDescriptions" then
		IBM.look.showDesc = (val == true or val == "true")
		IBM.SaveLook()
		IBM.RefreshUI()
	elseif IBM.COLOR_OPTION_KEYS[id] ~= nil then
		local c = IBM.NormalizeColor(val)
		if c ~= nil then
			IBM.look[IBM.COLOR_OPTION_KEYS[id]] = c
			IBM.SaveLook()
			IBM.RefreshUI()
		end
	elseif IBM.FONT_OPTION_KEYS[id] ~= nil then
		local key = IBM.FONT_OPTION_KEYS[id]
		if IBM.ValidFont(key, val) then
			IBM.look[key] = val
			IBM.SaveLook()
			IBM.RefreshUI()
		end
	elseif id == "__DEFAULT" then
		IBM.ResetLook()
	elseif id == "__LOADED" then
		IBM.optionsLoaded = true
		IBM.DedupePrioSlots()   -- v1.0.6
		IBM.SaveLook()
		IBM.ApplyVisibility()
		-- Re-apply the height now that ChangeFrameHeight is safe to use.
		IBM.lastFrameHeight = 0
		IBM.RefreshUI()
	end
end

function IBM.RegisterOptions()
	if IBM.optionsRegistered then return end
	if type(InterfaceOptions) ~= "table" then return end
	IBM.optionsRegistered = true

	if type(InterfaceOptions.NotifyOnLoaded) == "function" then
		InterfaceOptions.NotifyOnLoaded(true)
	end

	-- v0.5.0: settings menu subtabs: General, Map, Colors, Priority, Font sizes.
	-- Option ids are unchanged, so saved values carry over.
	local GENERAL = { subtab = { "General" } }
	local MAP = { subtab = { "Map" } }
	local COLORS = { subtab = { "Colors" } }
	local PRIORITY = { subtab = { "Priority" } }
	local FONTS = { subtab = { "Font sizes" } }
	local function withTab(tab, t)
		local o = { subtab = tab.subtab }
		for k, v in pairs(t) do o[k] = v end
		return o
	end

	-- General
	if type(InterfaceOptions.StartGroup) == "function" then
		InterfaceOptions.StartGroup(withTab(GENERAL, { label = "Infobucket Missions" }))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(GENERAL, {
			id = "IBMEnabled",
			label = "Enable Infobucket Missions",
			tooltip = "Master switch. Off hides the mission panel and the cyan waypoint rings and pauses mission updates. On by default.",
			default = true,
		}))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(GENERAL, {
			id = "IBMHideActivities",
			label = "Hide Current Activities bar",
			tooltip = "Hides the stock Current Activities bar on the right side of the screen by clearing it (no core edit). While on, the bar's own waypoint arrows are hidden too. Turning it off brings back activities seen since the UI loaded; older ones come back after /reloadui. Same as /ibm activities. On by default.",
			default = true,
		}))
	end
	if type(InterfaceOptions.AddSlider) == "function" then
		InterfaceOptions.AddSlider(withTab(GENERAL, {
			id = "MaxMissions",
			label = "Max missions to show",
			tooltip = "How many missions to show. Default 3, from 1 up to 10. The order follows the Priority tab.",
			default = IBM.DEFAULT_MAX_ROWS,
			min = IBM.MIN_ROWS,
			max = IBM.MAX_ROWS_LIMIT,
			inc = 1,
		}))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(GENERAL, {
			id = "ShowDescriptions",
			label = "Show descriptions",
			tooltip = "Show the mission description under each row. World Boss rows always show the boss name. Off by default.",
			default = false,
		}))
	end
	if type(InterfaceOptions.AddSlider) == "function" then
		InterfaceOptions.AddSlider(withTab(GENERAL, {
			id = "SubRadius",
			label = "Sub-objective radius",
			tooltip = "How far from a mission to look for its small objectives (burrows, parts, shards) when counting progress like 5/6. Default 80 m.",
			default = IBM.DEFAULT_RADIUS,
			min = IBM.MIN_RADIUS,
			max = IBM.MAX_RADIUS,
			inc = 5,
			suffix = " m",
		}))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(GENERAL, {
			id = "IBMResetPos",
			label = "Reset position and scale",
			default = false,
			tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets.",
		}))
	end
	if type(InterfaceOptions.StopGroup) == "function" then
		InterfaceOptions.StopGroup(GENERAL)
	end

	-- v1.0.2: Dailies subsection in the General tab
	if type(InterfaceOptions.StartGroup) == "function" then
		InterfaceOptions.StartGroup(withTab(GENERAL, { label = "Dailies" }))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(GENERAL, {
			id = "UseDailyList",
			label = "Use this daily list",
			tooltip = "Show daily missions in their own movable window below Missions, and take them out of the main Missions list. Works while the mission list is on. On by default.",
			default = true,
		}))
	end
	if type(InterfaceOptions.AddSlider) == "function" then
		InterfaceOptions.AddSlider(withTab(GENERAL, {
			id = "DailyMaxRows",
			label = "Max dailies to show",
			tooltip = "How many daily missions to show in the Daily Missions window. Default 3, from 1 up to 10.",
			default = 3,
			min = IBM.MIN_ROWS,
			max = IBM.MAX_ROWS_LIMIT,
			inc = 1,
		}))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(GENERAL, {
			id = "DailyShowDesc",
			label = "Show daily descriptions",
			tooltip = "Show the description under each daily mission in the Daily Missions window. Follows 'Show descriptions' until you change it.",
			default = false,
		}))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(GENERAL, {
			id = "DailyResetFrame",
			label = "Reset daily position & scale",
			default = false,
			tooltip = "Tick this box to put the Daily Missions window back where it started, at 100% size. Click it again to untick it; every click resets. The game resets every movable window of this page together, so the Missions window goes back too.",
		}))
	end
	if type(InterfaceOptions.StopGroup) == "function" then
		InterfaceOptions.StopGroup(GENERAL)
	end

	-- Map
	if type(InterfaceOptions.StartGroup) == "function" then
		InterfaceOptions.StartGroup(withTab(MAP, { label = "Map" }))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(MAP, {
			id = "ShowWaypointRings",
			label = "Enable map markers",
			tooltip = "Draw a colored ring around nearby missions on the world map and radar (same as /ibm rings). Off by default.",
			default = false,
		}))
		InterfaceOptions.AddCheckBox(withTab(MAP, {
			id = "RingBoss",
			label = "World boss",
			tooltip = "Show map rings for World Boss events, in the World Boss color. On by default.",
			default = true,
		}))
		InterfaceOptions.AddCheckBox(withTab(MAP, {
			id = "RingTornado",
			label = "Melding tornado",
			tooltip = "Show map rings for Melding Tornadoes, in the Melding Tornado color. On by default.",
			default = true,
		}))
		InterfaceOptions.AddCheckBox(withTab(MAP, {
			id = "RingWarbringer",
			label = "Chosen warbringer",
			tooltip = "Show map rings for Chosen Warbringers, in the Chosen Warbringer color. Off by default.",
			default = false,
		}))
		InterfaceOptions.AddCheckBox(withTab(MAP, {
			id = "RingDefault",
			label = "Default missions",
			tooltip = "Show white map rings for all other missions. Off by default.",
			default = false,
		}))
	end
	if type(InterfaceOptions.AddSlider) == "function" then
		InterfaceOptions.AddSlider(withTab(MAP, {
			id = "RingSize",
			label = "Waypoint ring size",
			tooltip = "Size of the map rings on the world map and radar, as a percent of the stock marker size. Default 190%.",
			default = IBM.LOOK_DEFAULTS.ringSize,
			min = IBM.RING_SIZE_MIN,
			max = IBM.RING_SIZE_MAX,
			inc = IBM.RING_SIZE_STEP,
			suffix = "%",
		}))
	end
	if type(InterfaceOptions.StopGroup) == "function" then
		InterfaceOptions.StopGroup(MAP)
	end

	-- v1.0.4: Colors subtab split into clear groups: Headers, Mission rows,
	-- Compass & distance, Special event titles, then a Reset colors box.
	-- Option ids of the 8 old pickers are unchanged, so saved colors carry over.
	if type(InterfaceOptions.AddColorPicker) == "function" then
		local colorGroups = {
			{ label = "Headers", items = {
				{ id = "ColorHeaderMissions", label = "Missions header title" },
				{ id = "ColorHeaderDaily", label = "Daily Missions header title" },
				{ id = "ColorHeaderCountNum", label = "Active count number" },
				{ id = "ColorHeaderCountWord", label = "Active count label" },
			} },
			{ label = "Mission rows", items = {
				{ id = "ColorTitle", label = "Mission title" },
				{ id = "ColorObjective", label = "Objective line" },
				{ id = "ColorDesc", label = "Description text" },
			} },
			{ label = "Compass & distance", items = {
				{ id = "ColorArrow", label = "Direction arrow & ring" },
				{ id = "ColorDistance", label = "Distance text" },
			} },
			{ label = "Special event titles", items = {
				{ id = "ColorBoss", label = "World Boss title" },
				{ id = "ColorTornado", label = "Melding Tornado title" },
				{ id = "ColorWarbringer", label = "Chosen Warbringer title" },
				{ id = "ColorDailyTitle", label = "Daily mission title" },
			} },
		}
		for _, g in ipairs(colorGroups) do
			if type(InterfaceOptions.StartGroup) == "function" then
				InterfaceOptions.StartGroup(withTab(COLORS, { label = g.label }))
			end
			for _, it in ipairs(g.items) do
				local key = IBM.COLOR_OPTION_KEYS[it.id]
				InterfaceOptions.AddColorPicker(withTab(COLORS, { id = it.id, label = it.label, default = { tint = IBM.LOOK_DEFAULTS[key] } }))
			end
			if type(InterfaceOptions.StopGroup) == "function" then
				InterfaceOptions.StopGroup(COLORS)
			end
		end
	end
	if type(InterfaceOptions.StartGroup) == "function" then
		InterfaceOptions.StartGroup(withTab(COLORS, { label = "Reset" }))
	end
	if type(InterfaceOptions.AddCheckBox) == "function" then
		InterfaceOptions.AddCheckBox(withTab(COLORS, {
			id = "IBMResetColors",
			label = "Reset colors to defaults",
			default = false,
			tooltip = "Tick this box to put all 13 colors back to their defaults. Click it again to untick it; every click resets.",
		}))
	end
	if type(InterfaceOptions.StopGroup) == "function" then
		InterfaceOptions.StopGroup(COLORS)
	end

	-- Priority
	if type(InterfaceOptions.StartGroup) == "function" then
		InterfaceOptions.StartGroup(withTab(PRIORITY, { label = "Priority" }))
	end
	-- v1.0.6: 10 priority slots on the left, mission type (or None) on the right.
	if type(InterfaceOptions.AddChoiceMenu) == "function" and type(InterfaceOptions.AddChoiceEntry) == "function" then
		for _, t in ipairs(IBM.PRIO_SLOTS) do
			InterfaceOptions.AddChoiceMenu(withTab(PRIORITY, {
				id = t.id,
				label = t.label,
				tooltip = "Pick which mission type sits at priority " .. t.label .. ". Choose None to leave this slot empty. A type that is not in any slot goes to the bottom. Picking a type that is already in another slot swaps the two slots.",
				default = t.default,
			}))
			for _, c in ipairs(IBM.PRIO_TYPE_CHOICES) do
				InterfaceOptions.AddChoiceEntry({ menuId = t.id, label = c.label, val = c.val })
			end
		end
	end
	if type(InterfaceOptions.StopGroup) == "function" then
		InterfaceOptions.StopGroup(PRIORITY)
	end

	-- Font sizes
	if type(InterfaceOptions.StartGroup) == "function" then
		InterfaceOptions.StartGroup(withTab(FONTS, { label = "Font sizes" }))
	end
	if type(InterfaceOptions.AddChoiceMenu) == "function" and type(InterfaceOptions.AddChoiceEntry) == "function" then
		local menus = {
			{ id = "FontTitle", label = "Title font size", key = "fontTitle" },
			{ id = "FontObjective", label = "Objective font size", key = "fontObjective" },
			{ id = "FontDesc", label = "Description font size", key = "fontDesc" },
			{ id = "FontDistance", label = "Distance font size", key = "fontDistance" },
		}
		for _, menu in ipairs(menus) do
			InterfaceOptions.AddChoiceMenu(withTab(FONTS, { id = menu.id, label = menu.label, default = IBM.LOOK_DEFAULTS[menu.key] }))
			for _, f in ipairs(IBM.FONT_CHOICES[menu.key]) do
				local px = IBM.FontPx(f, 0)
				local label = tostring(px)
				if f == IBM.LOOK_DEFAULTS[menu.key] then label = label .. " (default)" end
				InterfaceOptions.AddChoiceEntry({ menuId = menu.id, label = label, val = f })
			end
		end
	end
	if type(InterfaceOptions.StopGroup) == "function" then
		InterfaceOptions.StopGroup(FONTS)
	end
	if type(InterfaceOptions.NotifyOnDefaults) == "function" then InterfaceOptions.NotifyOnDefaults(true) end
	if type(InterfaceOptions.SetCallbackFunc) == "function" then
		InterfaceOptions.SetCallbackFunc(IBM.OnOptionChanged, "Infobucket Missions")
	end
end

function IBM.InitUI()
	if IBM.uiReady then return end
	if type(Component) ~= "table" or type(Component.GetFrame) ~= "function" then return end
	local frame = Component.GetFrame("IBM_Window")
	if frame == nil then return end

	IBM.widgets.frame = frame
	IBM.widgets.headerTitle = IBM.GetWidget("IBM_HeaderTitle")
	IBM.widgets.headerCount = IBM.GetWidget("IBM_HeaderCount")
	IBM.widgets.rows = {}
	for i = 1, IBM.MAX_ROWS_LIMIT do
		local p = "IBM_Row" .. tostring(i)
		IBM.widgets.rows[i] = {
			group = IBM.GetWidget(p),
			bg = IBM.GetWidget(p .. "Bg"),
			timer = IBM.GetWidget(p .. "Timer"),
			timerBorder = IBM.GetWidget(p .. "TimerBorder"),
			timerO1 = IBM.GetWidget(p .. "TimerO1"),
			timerO2 = IBM.GetWidget(p .. "TimerO2"),
			timerO3 = IBM.GetWidget(p .. "TimerO3"),
			timerO4 = IBM.GetWidget(p .. "TimerO4"),
			timerText = IBM.GetWidget(p .. "TimerText"),
			body = IBM.GetWidget(p .. "Body"),
			title = IBM.GetWidget(p .. "Title"),
			dist = IBM.GetWidget(p .. "Dist"),
			distO1 = IBM.GetWidget(p .. "DistO1"),
			distO2 = IBM.GetWidget(p .. "DistO2"),
			distO3 = IBM.GetWidget(p .. "DistO3"),
			distO4 = IBM.GetWidget(p .. "DistO4"),
			sub = IBM.GetWidget(p .. "Sub"),
			badge = IBM.GetWidget(p .. "Badge"),
			arrow = IBM.GetWidget(p .. "Arrow"),
		}
	end
	IBM.uiReady = true

	if type(InterfaceOptions) == "table" and type(InterfaceOptions.AddMovableFrame) == "function" then
		InterfaceOptions.AddMovableFrame({ frame = frame, label = "Infobucket Missions", scalable = true })
		IBM.movableRegistered = true
	end
	IBM.InitDailyUI()   -- v1.0.2: Daily Missions window, its own movable and scalable frame
	IBM.RegisterOptions()
	IBM.ApplyVisibility()
end

-- ---------------------------------------------------------------------------
-- Startup and event handlers
-- ---------------------------------------------------------------------------

function IBM.Start(where)
	IBM.LoadSettings()
	IBM.LoadDailySettings()   -- v1.0.2
	IBM.LoadDailyChallenges()
	IBM.InitUI()
	if not IBM.started then
		IBM.started = true
		IBM.Log("Loaded Infobucket Missions v" .. IBM.VERSION .. " (maxRows=" .. tostring(IBM.maxRows) .. ")")
	end
	local kept, total = 0, 0
	if IBM.enabled then
		kept, total = IBM.ScanMarkers("scan")
		IBM.Log("Scan (" .. tostring(where) .. "): " .. total .. " map markers, " .. kept .. " tracked missions")
	else
		IBM.Log("Infobucket Missions is disabled (Enable Infobucket Missions is off)")
	end
	-- v0.2.2: ask again right away for any active mission that still has no description.
	if IBM.enabled then   -- v0.5.0
		for _, e in pairs(IBM.events) do
			if e.removedAt == nil and e.encounterId ~= nil and (e.description == nil or e.description == "") then
				IBM.RequestInfo(e.encounterId, true)
			end
		end
	end
	IBM.pollCountdown = IBM.SCAN_INTERVAL_SECS
	IBM.ScheduleTick()
	IBM.ScheduleArrowTick()
	IBM.ApplyHideActivitiesAtStart()
	if IBM.enabled then
		IBM.UpdateProgress()
		IBM.RefreshUI()
	else
		IBM.DestroyAllRings()
		IBM.ApplyVisibility()
	end
end

-- v0.5.0: master Enable/Disable switch.
function IBM.SetEnabled(on, save)
	IBM.enabled = on and true or false
	if save and type(Component) == "table" and type(Component.SaveSetting) == "function" then
		Component.SaveSetting(IBM.SETTING_ENABLED, IBM.enabled)
	end
	if save and type(Component) == "table" then
		-- v0.5.0: keep the "Enable Infobucket Missions" checkbox in step when /ibm changed it.
		if type(Component.SaveSetting) == "function" then
			Component.SaveSetting("Option-checkbox:IBMEnabled", IBM.enabled)
		end
		if type(Component.PostMessage) == "function" and type(Component.GetInfo) == "function" then
			-- ARES-35 has no pcall; the checks just above already make sure PostMessage and GetInfo exist.
			Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", tostring({ id = "IBMEnabled", value = IBM.enabled }))
		end
	end
	if IBM.enabled then
		-- back on: rescan right away so the list and rings are current again
		IBM.ScanMarkers("enabled")
		IBM.pollCountdown = IBM.SCAN_INTERVAL_SECS
		IBM.UpdateProgress()
		IBM.RefreshUI()
	else
		IBM.DestroyAllRings()
	end
	IBM.ApplyVisibility()
end

-- ---------------------------------------------------------------------------
-- v0.4.0: cyan double-ring waypoints on the world map + radar (ported from
-- WorldEventCache). OFF by default. One ring per tracked mission, keyed by the
-- mission key, so repeated refreshes never create duplicates.
-- The icon is textures/IBMRing.png (80x80, declared as "IBMRing" in the XML),
-- tinted the same cyan as WorldEventCache (#38E8FF). WorldEventCache draws its
-- 64x64 ring at 150% of the stock marker box; we draw ours at 187.5%, which is
-- 25% bigger, so the stock mission icon inside the ring is easier to see.
-- ---------------------------------------------------------------------------
IBM.RING_COLOR = "#38E8FF"
-- v0.4.1: ring size is a percent of the stock marker box, adjustable 100..350 in steps of 5.
IBM.RING_SIZE_MIN = 100
IBM.RING_SIZE_MAX = 350
IBM.RING_SIZE_STEP = 5
IBM.rings = {}      -- event key -> { mk = marker, id, x, y, z, title }   (declared early so size helpers can use it)

function IBM.ClampRingSize(v)
	local n = tonumber(v)
	if n == nil then return IBM.LOOK_DEFAULTS.ringSize end
	n = math.floor(n / IBM.RING_SIZE_STEP + 0.5) * IBM.RING_SIZE_STEP
	if n < IBM.RING_SIZE_MIN then n = IBM.RING_SIZE_MIN end
	if n > IBM.RING_SIZE_MAX then n = IBM.RING_SIZE_MAX end
	return n
end

function IBM.RingDims()
	local p = tostring(IBM.ClampRingSize(IBM.look.ringSize))
	return "center-x:50%; center-y:50%; width:" .. p .. "%; height:" .. p .. "%"
end

-- Resize every live ring in place (no destroy/recreate).
function IBM.ApplyRingSize()
	local dims = IBM.RingDims()
	for _, w in pairs(IBM.rings) do
		local icon = nil
		if w.mk ~= nil and type(w.mk.GetIcon) == "function" then icon = w.mk:GetIcon() end
		if icon ~= nil and type(icon.SetDims) == "function" then icon:SetDims(dims) end
	end
end

function IBM.SetRingSize(v)
	IBM.look.ringSize = IBM.ClampRingSize(v)
	IBM.SaveLook()
	IBM.ApplyRingSize()
	return IBM.look.ringSize
end
IBM.ringSerial = 0
IBM.RING_SKIP_TYPES = { ["67"] = true, ["70"] = true }
IBM.RING_SKIP_TITLES = { "surface deposit", "manufacturing terminal" }
IBM.RING_SKIP_EXACT_TITLES = { ["objective container"] = true, ["thumper part"] = true }

-- v0.5.0: ring color by mission type, same detection as the card colors:
-- World Boss (e.isBoss) -> World Boss color, Chosen Warbringer -> its color,
-- Melding Tornado -> its color, everything else -> white.
IBM.RING_DEFAULT_COLOR = "FFFFFF"
function IBM.RingType(e)
	if type(e) == "table" then
		if e.isBoss then return "boss" end
		if IBM.IsWarbringer(e) then return "warbringer" end
		if IBM.IsTornado(e) then return "tornado" end
	end
	return "default"
end

function IBM.RingColor(e)
	local t = IBM.RingType(e)
	local hex = IBM.RING_DEFAULT_COLOR
	if t == "boss" then hex = IBM.look.boss
	elseif t == "warbringer" then hex = IBM.look.warbringer
	elseif t == "tornado" then hex = IBM.look.tornado end
	hex = IBM.NormalizeColor(hex) or IBM.RING_DEFAULT_COLOR
	return "#" .. hex
end

IBM.RING_TYPE_KEYS = { boss = "ringBoss", tornado = "ringTornado", warbringer = "ringWarbringer", default = "ringDefault" }
-- Is this mission type allowed to show a ring (per-type Map toggles)?
function IBM.RingTypeEnabled(e)
	local key = IBM.RING_TYPE_KEYS[IBM.RingType(e)]
	return IBM.look[key] == true
end

function IBM.ApplyRingTint(w, e)
	if w == nil or w.mk == nil then return end
	local color = IBM.RingColor(e)
	if w.color == color then return end
	local icon = nil
	if type(w.mk.GetIcon) == "function" then icon = w.mk:GetIcon() end
	if icon ~= nil and type(icon.SetParam) == "function" then
		icon:SetParam("tint", color)
		w.color = color
	end
end

-- Should this mission get a ring at all? (the on/off switch is checked separately)
function IBM.ShouldHaveRing(e)
	if type(e) ~= "table" or e.removedAt ~= nil then return false end
	if not IBM.ShouldTrack(e) then return false end
	local exact = IBM.TitleKey(e.title)
	if IBM.RING_SKIP_EXACT_TITLES[exact] then return false end
	if e.markerType ~= nil then
		local t = tostring(e.markerType)
		local n = tonumber(t)
		if n ~= nil then t = tostring(math.floor(n)) end
		if IBM.RING_SKIP_TYPES[t] then return false end
	else
		local title = string.lower(tostring(e.title or ""))
		for _, word in ipairs(IBM.RING_SKIP_TITLES) do
			if string.find(title, word, 1, true) then return false end
		end
	end
	return tonumber(e.x) ~= nil and tonumber(e.y) ~= nil
end

-- Is this mission still linked to a live game marker this session?
function IBM.RingLinked(key)
	for _, k in pairs(IBM.markerToKey) do
		if k == key then return true end
	end
	return false
end

function IBM.DestroyRing(key)
	local w = IBM.rings[key]
	if w == nil then return end
	IBM.rings[key] = nil
	if w.mk ~= nil and type(w.mk.Destroy) == "function" then w.mk:Destroy() end
end

function IBM.DestroyAllRings()
	for key in pairs(IBM.rings) do IBM.DestroyRing(key) end
end

function IBM.CreateRing(key)
	if type(MapMarker) ~= "table" or type(MapMarker.Create) ~= "function" then return nil end
	IBM.ringSerial = IBM.ringSerial + 1
	if IBM.ringToken == nil then
		IBM.ringToken = string.gsub(tostring({}), "[^%w]", "")
	end
	local safeKey = string.gsub(tostring(key), "[^%w]", "_")
	local id = "IBM_" .. safeKey .. "_" .. tostring(IBM.ringSerial) .. "_" .. IBM.ringToken
	local mk = MapMarker.Create(id)
	if mk == nil then return nil end
	local icon = nil
	if type(mk.GetIcon) == "function" then icon = mk:GetIcon() end
	if icon ~= nil then
		if type(icon.SetTexture) == "function" then icon:SetTexture("IBMRing") end
		if type(icon.SetDims) == "function" then icon:SetDims(IBM.RingDims()) end
		if type(icon.SetParam) == "function" then icon:SetParam("tint", "#" .. IBM.RING_DEFAULT_COLOR) end
	end
	if type(mk.ShowOnWorldMap) == "function" then mk:ShowOnWorldMap(true) end
	if type(mk.ShowOnRadar) == "function" then mk:ShowOnRadar(true) end
	if type(mk.ShowOnHud) == "function" then mk:ShowOnHud(false) end
	local w = { mk = mk, id = id }
	IBM.rings[key] = w
	return w
end

function IBM.UpdateRing(key, e)
	local w = IBM.rings[key]
	if w == nil then w = IBM.CreateRing(key) end
	if w == nil then return end
	local mk = w.mk
	local x, y, z = tonumber(e.x), tonumber(e.y), tonumber(e.z) or 0
	if w.x ~= x or w.y ~= y or w.z ~= z then
		if type(mk.BindToPosition) == "function" then mk:BindToPosition({ x = x, y = y, z = z }) end
		w.x, w.y, w.z = x, y, z
	end
	local title = "[IBM] " .. tostring(e.title or "Mission")
	if w.title ~= title then
		if type(mk.SetTitle) == "function" then mk:SetTitle(title) end
		w.title = title
	end
	IBM.ApplyRingTint(w, e)   -- v0.5.0: color by mission type (also follows color picker changes)
end

-- Bring the rings in line with the tracked missions: remove rings that are no
-- longer wanted, then create or update the rest (reusing existing markers).
function IBM.SyncRings()
	local want = {}
	if IBM.look.showRings and IBM.enabled then   -- v0.5.0: master switch off removes every ring
		for key, e in pairs(IBM.events) do
			if type(key) == "string" and IBM.ShouldHaveRing(e) and IBM.RingLinked(key) and IBM.RingTypeEnabled(e) then
				want[key] = e
			end
		end
	end
	for key in pairs(IBM.rings) do
		if want[key] == nil then IBM.DestroyRing(key) end
	end
	for key, e in pairs(want) do
		IBM.UpdateRing(key, e)
	end
end

function IBM.SetRings(on)
	IBM.look.showRings = on and true or false
	IBM.SaveLook()
	IBM.SyncRings()
end

-- ---------------------------------------------------------------------------
-- Hide the stock right-side "CURRENT ACTIVITIES" bar (no core edit)
-- ---------------------------------------------------------------------------
-- The stock ActivityTracker (right side of the screen) has no hide switch.
-- The one event only it listens to is MY_ACTIVITY_TRACKER_CLEAR, which empties
-- its list and hides the bar. So while "Hide Current Activities bar" is on we:
--   1. send MY_ACTIVITY_TRACKER_CLEAR once to hide the bar,
--   2. remember (cache) every activity update the game sends, and
--   3. shortly after any new update (which makes the bar show again) send
--      MY_ACTIVITY_TRACKER_CLEAR again.
-- When the option is turned off we send the cached updates back, so the bar
-- shows those activities again.
-- Limits: activities that were already on the bar before this addon loaded are
-- not in the cache, so they only come back after /reloadui or a new update.
-- Clearing the bar also removes the tracker's own waypoint arrows.

IBM.ACT_CLEAR_DELAY = 0.08          -- seconds to wait before re-clearing after an update
IBM.ACT_SELF_CLEAR_WINDOW = 2       -- our own clear must come back within this many 1-second ticks

-- Read an activity table out of a JSON string (the game provides jsontotable).
function IBM.ActivityFromJson(json)
	if type(json) == "table" then return json end
	if type(json) ~= "string" or json == "" then return nil end
	if type(jsontotable) ~= "function" then return nil end
	local t = jsontotable(json)
	if type(t) == "table" then return t end
	return nil
end

-- Same key the stock ActivityTracker uses: typeName .. "_" .. id
function IBM.ActivityKey(activity)
	if type(activity) ~= "table" then return nil end
	if activity.typeName == nil or activity.id == nil then return nil end
	return tostring(activity.typeName) .. "_" .. tostring(activity.id)
end

-- Remember one update. eventName is the event it came from, so we can replay it later.
function IBM.CacheActivity(eventName, json)
	local key = IBM.ActivityKey(IBM.ActivityFromJson(json))
	if key == nil or type(json) ~= "string" then return end
	if IBM.actCache[key] == nil then
		table.insert(IBM.actOrder, key)
	end
	IBM.actCache[key] = { event = eventName, json = json }
end

function IBM.ForgetActivity(activity)
	local key = IBM.ActivityKey(activity)
	if key == nil or IBM.actCache[key] == nil then return end
	IBM.actCache[key] = nil
	for i, k in ipairs(IBM.actOrder) do
		if k == key then
			table.remove(IBM.actOrder, i)
			break
		end
	end
end

function IBM.ClearActivityCache()
	IBM.actCache = {}
	IBM.actOrder = {}
end

-- Send MY_ACTIVITY_TRACKER_CLEAR. Our own listener also hears this event, so we
-- count it first; when it comes back we know it was ours and keep the cache.
function IBM.SendActivityClear()
	if type(Component) ~= "table" or type(Component.GenerateEvent) ~= "function" then return end
	IBM.actSelfClears = IBM.actSelfClears + 1
	IBM.actSelfClearTick = IBM.tickCount
	Component.GenerateEvent("MY_ACTIVITY_TRACKER_CLEAR", {})
end

-- Wait a moment, then clear once. Several updates in a row share one clear.
function IBM.ScheduleActivityClear()
	if IBM.actClearPending then return end
	if type(callback) ~= "function" then
		IBM.SendActivityClear()
		return
	end
	IBM.actClearPending = true
	IBM.actClearGen = IBM.actClearGen + 1
	local gen = IBM.actClearGen
	callback(function()
		if gen ~= IBM.actClearGen then return end
		IBM.actClearPending = false
		if IBM.hideActivities then IBM.SendActivityClear() end
	end, nil, IBM.ACT_CLEAR_DELAY)
end

function IBM.CancelActivityClear()
	IBM.actClearGen = IBM.actClearGen + 1
	IBM.actClearPending = false
end

-- Send every cached update back with its original event name.
function IBM.ReplayActivities()
	if type(Component) ~= "table" or type(Component.GenerateEvent) ~= "function" then return end
	IBM.actReplaying = true
	for _, key in ipairs(IBM.actOrder) do
		local entry = IBM.actCache[key]
		if entry ~= nil then
			Component.GenerateEvent(entry.event, { json = entry.json })
		end
	end
	IBM.actReplaying = false
end

-- Turn the hide option on or off (from the checkbox or /ibm activities).
function IBM.SetHideActivities(on, save)
	on = on and true or false
	local changed = (on ~= IBM.hideActivities)
	IBM.hideActivities = on
	if save and type(Component) == "table" and type(Component.SaveSetting) == "function" then
		Component.SaveSetting(IBM.SETTING_HIDE_ACTIVITIES, on)
		-- keep the options checkbox in step when /ibm activities changed it
		Component.SaveSetting("Option-checkbox:IBMHideActivities", on)
		if changed and type(Component.PostMessage) == "function" and type(Component.GetInfo) == "function" then
			Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", tostring({ id = "IBMHideActivities", value = on }))
		end
	end
	if not changed then return end
	if on then
		IBM.SendActivityClear()
	else
		IBM.CancelActivityClear()
		IBM.ReplayActivities()
	end
end

-- Called once at startup. If the saved option is on, hide the bar.
function IBM.ApplyHideActivitiesAtStart()
	if IBM.actStartApplied then return end
	IBM.actStartApplied = true
	if IBM.hideActivities then IBM.SendActivityClear() end
end

-- MY_MISSION_ACTIVITY_TRACKER_UPDATE / MY_ACTIVITY_TRACKER_UPDATE
function IBM.OnActivityUpdate(eventName, args)
	if IBM.actReplaying then return end
	if type(args) ~= "table" then return end
	IBM.CacheActivity(eventName, args.json)
	IBM.StoreTrackerActivity(IBM.ActivityFromJson(args.json))
	-- addon: a new activity update shows the stock bar again, so clear it again shortly after.
	if IBM.hideActivities then IBM.ScheduleActivityClear() end
	if IBM.uiReady then IBM.RefreshUI() end
end

-- MY_MISSION_ACTIVITY_TRACKER_DELETE sends typeName/id directly;
-- MY_ACTIVITY_TRACKER_DELETE sends them inside args.json.
function IBM.OnActivityDelete(args, usesJson)
	if type(args) ~= "table" then return end
	local activity = args
	if usesJson then activity = IBM.ActivityFromJson(args.json) end
	IBM.ForgetActivity(activity)
	IBM.ForgetTrackerActivity(activity)
	if IBM.uiReady then IBM.RefreshUI() end
end

-- MY_ACTIVITY_TRACKER_CLEAR (for example a zone change). Ignore our own clears.
function IBM.OnActivityClear(args)
	if IBM.actSelfClears > 0 then
		-- If our clear never came back, do not keep swallowing real clears forever.
		if (IBM.tickCount - IBM.actSelfClearTick) <= IBM.ACT_SELF_CLEAR_WINDOW then
			IBM.actSelfClears = IBM.actSelfClears - 1
			return
		end
		IBM.actSelfClears = 0
	end
	IBM.ClearActivityCache()
	IBM.tracker = {}
	IBM.trackerOrder = {}
	if IBM.uiReady then IBM.RefreshUI() end
end

function IBM_OnComponentLoad(args)
	IBM.Start("component load")
	IBM.CheckPvP()
end

function IBM_OnPlayerReady(args)
	IBM.Start("player ready")
	IBM.CheckPvP()
end

function IBM_OnEnterZone(args)
	IBM.CheckPvP()
end

-- v0.4.10: the stock HUD Manager sends MY_HUD_SHOW to every HUD piece whenever something
-- hides or shows the HUD (stock HudManager.lua, UpdateShowHud). The message has:
--   show = false while the HUD is hidden, show = true when it is back,
--   and, while hidden, one field set to true for each reason, for example
--   sinvironment = true (Battleframe Garage, New You or Molecular Printer open, see stock
--   Sinvironment/Hub/Sinvironment.lua OnToggled),   -- v0.4.11
--   dashboard = true (Escape menu, see stock EscMenu.lua) or downed = true (player down,
--   see HudManager.lua OnPlayerStateChange, which runs on ON_DEATH, ON_INCAPACITATE,
--   ON_GHOST, ON_REVIVE and ON_SPAWN).
-- Several reasons can be active at the same time, so we remember each one separately and
-- only show the tracker again when none of them is left.
function IBM_OnHudShow(args)
	if type(args) ~= "table" then return end
	local shown = (args.show == true or args.show == 1)
	IBM.hudReasonsKnown = true
	if shown then
		IBM.hudEscOpen = false
		IBM.hudDowned = false
		IBM.hudSinvironment = false   -- v0.4.11
	else
		IBM.hudEscOpen = (args.dashboard == true or args.dashboard == 1)
		IBM.hudDowned = (args.downed == true or args.downed == 1)
		IBM.hudSinvironment = (args.sinvironment == true or args.sinvironment == 1)   -- v0.4.11
	end
	-- F9 fix: a plain F9 hide sends show = false with no dashboard / downed /
	-- sinvironment reason, so the tracker used to stay on screen. Follow args.show
	-- itself: hidden whenever the HUD is hidden, shown again when it comes back.
	-- The sniper scope (reticle_scope) hides only part of the HUD, so a hide whose
	-- only reason is the scope is ignored, same as Infobucket and InfobucketThumper.
	if shown then
		IBM.hudHidden = false
	else
		local scopeOnly = (args.reticle_scope == true or args.reticle_scope == 1)
		if scopeOnly then
			for reason, value in pairs(args) do
				if reason ~= "show" and reason ~= "requests" and reason ~= "dur" and reason ~= "reticle_scope" then
					if value == true or value == 1 then scopeOnly = false end
				end
			end
			-- F9 sends no reason name, so also check the hide count: more than one
			-- hide request while scoped means something else (like F9) hides too.
			local requests = tonumber(args.requests)
			if requests ~= nil and requests > 1 then scopeOnly = false end
		end
		IBM.hudHidden = not scopeOnly
	end
	IBM.ApplyVisibility()
end

function IBM_OnPreReloadUI(args)
	IBM.CancelActivityClear()   -- no leftover re-clear fires during reload
	-- Bump generation so no leftover 1-second callback fires during reload.
	IBM.tickGen = IBM.tickGen + 1
	IBM.tickScheduled = false
	IBM.arrowGen = IBM.arrowGen + 1
	IBM.arrowScheduled = false
	IBM.DestroyAllRings()   -- v0.4.0: no rings leak across /reloadui
end

function IBM_OnMapMarkerAdd(args)
	if type(args) ~= "table" then return end
	if not IBM.enabled then return end   -- v0.5.0: master switch off
	IBM.SeePoolMarker(args.markerId, args.encounterId, args.markerType, "add")
	local e = IBM.SeeMarker(args.markerId, args.encounterId, args.markerType, "add")
	IBM.UpdateProgress()
	IBM.RefreshUI()
end

function IBM_OnMapMarkerUpdate(args)
	if type(args) ~= "table" then return end
	if not IBM.enabled then return end   -- v0.5.0: master switch off
	local mid = IBM.IdStr(args.markerId)
	if mid == nil then return end
	local key = IBM.markerToKey[mid]
	local enc = args.encounterId
	if enc == nil and key and IBM.events[key] then enc = IBM.events[key].encounterId end
	IBM.SeePoolMarker(args.markerId, enc, args.markerType, "update")
	local e = IBM.SeeMarker(args.markerId, enc, args.markerType, "update")
	IBM.UpdateProgress()
	IBM.RefreshUI()
end

function IBM.HandleMarkerRemove(markerId)
	local mid = IBM.IdStr(markerId)
	if mid == nil then return end
	-- v0.2.0: a removed sub-objective marker leaves the raw pool right away,
	-- so the progress count (e.g. 6/6 -> 5/6) updates immediately.
	IBM.ForgetPoolMarker(mid)
	local key = IBM.markerToKey[mid]
	if key ~= nil then
		IBM.markerToKey[mid] = nil
		IBM.missingStreak[mid] = nil
		IBM.MarkRemovedIfUnlinked(key)
	end
	IBM.UpdateProgress()
	IBM.RefreshUI()
end

function IBM_OnMapMarkerRemove(args)
	if type(args) ~= "table" then return end
	if not IBM.enabled then return end   -- v0.5.0: master switch off
	IBM.HandleMarkerRemove(args.markerId)
end

function IBM_OnEncounterInfo(args)
	if type(args) ~= "table" then return end
	if not IBM.enabled then return end   -- v0.5.0: master switch off
	local encId = nil
	if IBM.ValidEnc(args.encounter) then encId = IBM.IdStr(args.encounter) end
	if encId == nil and IBM.ValidEnc(args.encounterId) then encId = IBM.IdStr(args.encounterId) end
	if encId == nil then return end

	-- Mark this encounter as answered so our retry loop stops asking for it.
	local rec = IBM.infoRequests[encId]
	if rec == nil then
		rec = { attempts = 0, lastTick = IBM.tickCount, received = true }
		IBM.infoRequests[encId] = rec
	else
		rec.received = true
	end

	local data = args.data
	if type(data) ~= "table" then data = {} end
	local desc = data.description
	if type(desc) ~= "string" then desc = nil end

	-- v0.2.1: remember every description by encounter id, even if its marker is not
	-- stored yet. SeeMarker uses this copy when the entry is created later.
	if desc ~= nil and desc ~= "" then
		if IBM.descCache[encId] ~= desc then
			IBM.descCache[encId] = desc
			IBM.SaveDescCache()
		end
		IBM.Log("INFO enc=" .. encId .. " desc=" .. desc)
	end

	local key = "e:" .. encId
	local e = IBM.events[key]
	if e == nil then
		-- Not seen as a marker yet (and not a world boss): the description is cached above.
		if not IBM.IsBossText(desc) then return end
		IBM.seq = IBM.seq + 1
		e = {
			key = key,
			seq = IBM.seq,
			encounterId = encId,
			title = "World Boss",
			firstSeenSource = "info",
			isBoss = true,
			bossTimerInitialized = false,
		}
		IBM.events[key] = e
	end

	e.description = desc
	IBM.ApplyParsedInfo(e)
	IBM.UpdateProgress()
	IBM.RefreshUI()
end

-- Stock Current Activities bar events (see the hide section above).
function IBM_OnMissionActivityUpdate(args)
	IBM.OnActivityUpdate("MY_MISSION_ACTIVITY_TRACKER_UPDATE", args)
end

function IBM_OnActivityUpdate(args)
	IBM.OnActivityUpdate("MY_ACTIVITY_TRACKER_UPDATE", args)
end

function IBM_OnMissionActivityDelete(args)
	IBM.OnActivityDelete(args, false)
end

function IBM_OnActivityDelete(args)
	IBM.OnActivityDelete(args, true)
end

function IBM_OnActivityClear(args)
	IBM.OnActivityClear(args)
end

function IBM_OnEncounterUiUpdated(args)
	-- Keep distances and UI fresh when scoped encounter state updates.
	if type(args) ~= "table" then return end
	if not IBM.enabled then return end   -- v0.5.0: master switch off
	IBM.UpdateAllDistances()
	IBM.UpdateProgress()
	IBM.RefreshUI()
end

-- ---------------------------------------------------------------------------
-- Slash commands: /ibm, /ibm count <1-10>, /ibm max <1-10>, /ibm scan
-- ---------------------------------------------------------------------------

function IBM.HandleSlash(args)
	local cmd = ""
	local val = nil
	if type(args) == "table" then
		cmd = string.lower(IBM.OneLine(args[1] or ""))
		val = args[2]
		if cmd == "" and type(args.text) == "string" then
			local t = IBM.OneLine(args.text)
			local a, b = string.match(t, "^(%S+)%s*(.*)$")
			cmd = string.lower(a or "")
			if b ~= "" then val = b end
		end
	elseif type(args) == "string" then
		local t = IBM.OneLine(args)
		local a, b = string.match(t, "^(%S+)%s*(.*)$")
		cmd = string.lower(a or "")
		if b ~= "" then val = b end
	end

	if cmd == "" or cmd == "on" or cmd == "off" then
		-- v0.5.0: /ibm toggles the master "Enable Infobucket Missions" switch (saved).
		local on = (cmd == "on") or (cmd == "" and not IBM.enabled)
		IBM.SetEnabled(on, true)
		IBM.Chat(IBM.enabled and "Infobucket Missions enabled." or "Infobucket Missions disabled.")
		return
	end

	if cmd == "count" or cmd == "max" then
		if val == nil or tonumber(val) == nil then
			IBM.Chat("Usage: /ibm count <1-10> (currently " .. tostring(IBM.maxRows) .. ")")
			return
		end
		local clamped = IBM.SetMaxRows(val, true)
		IBM.Chat("Showing up to " .. tostring(clamped) .. " mission" .. (clamped == 1 and "" or "s") .. ".")
		return
	end

	if cmd == "radius" then
		if val == nil or tonumber(val) == nil then
			IBM.Chat("Usage: /ibm radius <20-200> (currently " .. tostring(IBM.radius) .. " m)")
			return
		end
		IBM.SetRadius(val, true)
		IBM.Chat("Sub-objective radius set to " .. tostring(IBM.radius) .. " m.")
		return
	end

	if cmd == "ringsize" then
		if val == nil or tonumber(val) == nil then
			IBM.Chat("Usage: /ibm ringsize <100-350> (currently " .. tostring(IBM.look.ringSize) .. "%)")
			return
		end
		local sz = IBM.SetRingSize(val)
		IBM.Chat("Waypoint ring size set to " .. tostring(sz) .. "%.")
		return
	end

	if cmd == "rings" or cmd == "wp" then
		IBM.SetRings(not IBM.look.showRings)
		IBM.Chat(IBM.look.showRings and "Waypoint rings on." or "Waypoint rings off.")
		return
	end

	if cmd == "activities" or cmd == "activity" then
		local v = nil
		if type(val) == "string" then v = string.lower(IBM.OneLine(val)) end
		if v == "on" or v == "hide" then
			IBM.SetHideActivities(true, true)
		elseif v == "off" or v == "show" then
			IBM.SetHideActivities(false, true)
		elseif v == nil or v == "" then
			IBM.SetHideActivities(not IBM.hideActivities, true)
		else
			IBM.Chat("Usage: /ibm activities [on|off] (currently " .. (IBM.hideActivities and "hidden" or "shown") .. ")")
			return
		end
		IBM.Chat(IBM.hideActivities and "Current Activities bar hidden." or "Current Activities bar shown.")
		return
	end

	if cmd == "reset" then
		IBM.ResetLook()
		IBM.Chat("Colors, font sizes, Show descriptions, Show waypoint rings and Priority reset to defaults.")
		return
	end

	if cmd == "scan" then
		local kept, total = IBM.ScanMarkers("manual")
		IBM.pollCountdown = IBM.SCAN_INTERVAL_SECS
		IBM.UpdateProgress()
		IBM.RefreshUI()
		IBM.Chat("Scan complete: " .. tostring(kept) .. " tracked mission" .. (kept == 1 and "" or "s") .. " out of " .. tostring(total) .. " map markers.")
		return
	end

	IBM.Chat("Commands: /ibm (toggle) | /ibm on | /ibm off | /ibm count <1-10> | /ibm radius <20-200> | /ibm scan | /ibm rings | /ibm ringsize <100-350> | /ibm activities [on|off] | /ibm reset")
end

if type(LIB_SLASH) == "table" and type(LIB_SLASH.BindCallback) == "function" then
	LIB_SLASH.BindCallback({
		slash_list = "ibm",
		description = "Infobucket Missions: /ibm | /ibm count <1-10> | /ibm radius <20-200> | /ibm scan",
		func = function(args) IBM.HandleSlash(args) end,
	})
end

-- ---------------------------------------------------------------------------
-- addon: the stock Current Activities bar is hidden by the addon's own clear
-- trick (IBM.SendActivityClear / "Hide Current Activities bar"), not by the
-- core MY_A35_MISSIONS_HUD event.
-- ---------------------------------------------------------------------------

function IBM.CheckPvP()
	local pvp = false
	if type(Game) == "table" and type(Game.IsInPvP) == "function" then
		local v = Game.IsInPvP()
		pvp = (v == true or v == 1)
	end
	IBM.inPvP = pvp
	IBM.ApplyVisibility()
end

-- ---------------------------------------------------------------------------
-- core: activities from the ActivityTracker events
--   MY_MISSION_ACTIVITY_TRACKER_UPDATE / DELETE, MY_ACTIVITY_TRACKER_UPDATE / DELETE / CLEAR
-- Types: Mission, Encounter (dynamic events), Outpost (watchtowers),
--        ResourceNode (tornado shards a35_orbit / a35_core and crystite a35_surface),
--        InstanceStep, Achievement.
-- They are shown as extra rows in the same card list, unless the same thing is
-- already on the nearby-mission list.
-- ---------------------------------------------------------------------------

local function A35Truthy(v)
	return v == true or v == 1 or v == "true"
end

-- Same rule as ActivityTracker.IsActiveObjective, except an objective that has no
-- "active" field at all (instance steps) counts as active.
local function A35ActiveObjective(obj)
	if type(obj) ~= "table" then return false end
	if obj.description == nil or obj.description == "" then return false end
	if A35Truthy(obj.completed) then return false end
	if obj.active == nil then return true end
	return A35Truthy(obj.active)
end

local function A35ShownByTracker(activity)
	local objs = activity.objectives
	if type(objs) ~= "table" or #objs == 0 then return true end
	for _, obj in ipairs(objs) do
		if A35ActiveObjective(obj) then return true end
	end
	return false
end

local function A35Waypoint(activity)
	if type(activity.waypoint) == "table" and tonumber(activity.waypoint.x) ~= nil then
		return activity.waypoint
	end
	if type(activity.objectives) == "table" then
		for _, obj in ipairs(activity.objectives) do
			if A35ActiveObjective(obj) and type(obj.waypoint) == "table" and tonumber(obj.waypoint.x) ~= nil then
				return obj.waypoint
			end
		end
	end
	return nil
end

function IBM.StoreTrackerActivity(activity)
	if type(activity) ~= "table" then return end
	local key = IBM.ActivityKey(activity)
	if key == nil then return end
	if not A35ShownByTracker(activity) then
		IBM.tracker[key] = nil
		return
	end
	local lines = {}
	if type(activity.objectives) == "table" then
		for _, obj in ipairs(activity.objectives) do
			if A35ActiveObjective(obj) then
				lines[#lines + 1] = IBM.OneLine(tostring(obj.description))
			end
		end
	end
	local e = IBM.tracker[key]
	if e == nil then
		IBM.seq = IBM.seq + 1
		e = { key = "a:" .. key, seq = IBM.seq, fromTracker = true }
		IBM.tracker[key] = e
	end
	e.trackerKey = key
	e.trackerId = tostring(activity.id)
	e.isDaily = activity.isDaily   -- v1.0.2: daily flag, only if the tracker sends one
	e.objectives = activity.objectives   -- v1.0.5: full list (with completed objectives) for the daily completion check
	e.status = activity.status
	e.completion_count = activity.completion_count
	e.completed = activity.completed
	e.daily = activity.daily
	e.typeName = tostring(activity.typeName)
	e.title = (activity.title ~= nil and tostring(activity.title) ~= "") and tostring(activity.title) or tostring(activity.typeName)
	e.priorityOrder = tonumber(activity.priorityOrder) or 9999
	e.objectiveLines = lines
	-- The card shows the first active objective on the objective line, the rest as description.
	e.badge = lines[1]
	e.progressText = nil
	if #lines > 1 then
		e.description = table.concat(lines, " ", 2)
	else
		e.description = nil
	end
	e.isBoss = IBM.IsBossText(e.title)
	local wp = A35Waypoint(activity)
	if wp ~= nil then
		e.x = tonumber(wp.x)
		e.y = tonumber(wp.y)
		e.z = tonumber(wp.z)
		e.latestDistM = IBM.CalcDistance2D(e.x, e.y)
	else
		e.x, e.y, e.z, e.latestDistM = nil, nil, nil, nil
	end
end

function IBM.ForgetTrackerActivity(activity)
	local key = IBM.ActivityKey(activity)
	if key ~= nil then IBM.tracker[key] = nil end
end

local function A35TitleKey(t)
	return string.lower(IBM.OneLine(tostring(t or "")))
end

-- Add tracker activities that are not already shown as a nearby mission.
function IBM.AppendTrackerEntries(list)
	local markerIds, titles = {}, {}
	for _, e in ipairs(list) do
		if e.markerId ~= nil then markerIds[tostring(e.markerId)] = true end
		titles[A35TitleKey(e.title)] = true
	end
	local extra = {}
	for key, e in pairs(IBM.tracker) do
		local dup = markerIds[e.trackerId] == true
		if not dup and e.typeName == "Mission" then
			dup = titles[A35TitleKey(e.title)] == true
		end
		if not dup then extra[#extra + 1] = e end
	end
	table.sort(extra, function(a, b)
		if a.priorityOrder ~= b.priorityOrder then return a.priorityOrder < b.priorityOrder end
		return tostring(a.key) < tostring(b.key)
	end)
	for _, e in ipairs(extra) do list[#list + 1] = e end
end

-- ---------------------------------------------------------------------------
-- v1.0.2: separate Daily Missions window (IBD_Window), right below Missions by default.
-- Dailies come from the client Daily Challenge API:
--   Player.GetDailyChallengeIds()            -> list of daily ids (plain ids or {id=...})
--   Player.GetDailyChallengeInfo(id)         -> {name, description, status, objectives[] =
--                                               {name, description, active, completed, waypoint={name,x,y,z}}}
-- A tracker row counts as a daily only when it carries a daily flag (isDaily / daily),
-- or its id or title matches one of today's daily challenges.
-- When "Use this mission list" AND "Use this daily list" are both on, dailies are taken
-- out of the main Missions list and shown in the Daily Missions window instead.
-- ---------------------------------------------------------------------------
IBM.useDailyList = true    -- default on
IBM.dailyMaxRows = 3
IBM.dailyShowDesc = nil          -- nil = follow the main "Show descriptions" setting until changed
IBM.dailyDescSaved = false
IBM.SETTING_DAILY_USE = "ibm_daily_use"
IBM.SETTING_DAILY_MAX = "ibm_daily_max"
IBM.SETTING_DAILY_DESC = "ibm_daily_desc"
IBM.dailyApi = {}                -- ordered list of active daily challenge entries
IBM.dailyIds = {}                -- id string -> true
IBM.dailyTitles = {}             -- lower-case title -> true
IBM.dailyDoneIds = {}            -- v1.0.5: id string -> true for today's completed dailies
IBM.dailyDoneTitles = {}         -- v1.0.5: title key -> true for today's completed dailies
IBM.dailyWidgets = { rows = {} }
IBM.dailyShownRows = {}
IBM.dailyShownCount = 0
IBM.dailyReady = false

local function IBDTruthy(v)
	return v == true or v == 1 or v == "true"
end

function IBDTruthyOpt(v)
	return v == true or v == 1 or v == "true"
end

function IBM.DailyShowDescOn()
	if IBM.dailyShowDesc == nil then return IBM.look.showDesc == true end
	return IBM.dailyShowDesc == true
end

function IBM.DailySplitActive()
	return IBM.enabled == true and IBM.useDailyList == true
end

local function IBDDailyId(item)
	if type(item) == "table" then
		item = item.id or item.missionId or item.achievementId
	end
	if item == nil then return nil end
	return tostring(item)
end

-- v1.0.5: completed daily missions are hidden.
-- Title key: lower case, and without a leading "DAILY:" (the game names daily
-- achievements "DAILY: <name>").
local function IBDTitleKey(t)
	local s = string.lower(IBM.OneLine(tostring(t or "")))
	s = string.gsub(s, "^daily:%s*", "")
	return s
end

-- Progress written in an objective text, e.g. "Tanken Bandits defeated 15/15".
-- Uses the LAST "N/M" in the text, so "Thumpers returned at 100% 0/1" reads 0/1.
-- "0/0" (M = 0) never counts. Returns done, total or nil.
local function IBDTextProgress(text)
	if type(text) ~= "string" then return nil end
	local lastDone, lastTotal = nil, nil
	for d, t in string.gmatch(text, "(%d+)%s*/%s*(%d+)") do
		lastDone, lastTotal = tonumber(d), tonumber(t)
	end
	if lastDone == nil or lastTotal == nil or lastTotal <= 0 then return nil end
	return lastDone, lastTotal
end

local function IBDTextDone(text)
	local d, t = IBDTextProgress(text)
	return d ~= nil and d >= t
end

-- One objective is done when it is flagged completed, or its text shows N/N (N > 0).
local IBDTextSaysCompleted   -- v1.0.6: defined below
local function IBDObjectiveDone(obj)
	if type(obj) == "string" then return IBDTextDone(obj) or IBDTextSaysCompleted(obj) end
	if type(obj) ~= "table" then return false end
	if IBDTruthy(obj.completed) or IBDTruthy(obj.complete) or IBDTruthy(obj.is_completed) then return true end
	if IBDTextSaysCompleted(obj.description) or IBDTextSaysCompleted(obj.name) or IBDTextSaysCompleted(obj.obj_text) then return true end
	if IBDTextDone(obj.description) then return true end
	if (obj.description == nil or obj.description == "") and IBDTextDone(obj.name) then return true end
	return false
end

-- All objectives done (and there is at least one objective).
local function IBDAllObjectivesDone(objs)
	if type(objs) ~= "table" then return false end
	local n = 0
	for _, obj in ipairs(objs) do
		n = n + 1
		if not IBDObjectiveDone(obj) then return false end
	end
	return n > 0
end

local function IBDStatusDone(v)
	local s = string.lower(tostring(v or ""))
	return s == "completed" or s == "complete"
end

-- v1.0.6: ARES-35 shows the blue objective text "Completed" for a daily that was
-- finished before this login, while its status can stay open. Treat that text as done.
IBDTextSaysCompleted = function(v)
	if v == nil then return false end
	local t = string.lower(IBM.OneLine(tostring(v)))
	if t == "completed" or t == "complete" then return true end
	if string.sub(t, 1, 9) == "completed" then return true end
	return false
end

-- A daily challenge (Player.GetDailyChallengeInfo) is done when it is flagged
-- completed, or when every one of its objectives is done.
local function IBDMissionInfoDone(id)
	if id == nil or type(Player) ~= "table" or type(Player.GetMissionInfo) ~= "function" then return false end
	local mission = Player.GetMissionInfo(tostring(id))
	if type(mission) ~= "table" then return false end
	if IBDTextSaysCompleted(mission.obj_text) or IBDStatusDone(mission.status) then return true end
	if IBDTruthy(mission.completed) or IBDTruthy(mission.is_completed) then return true end
	return IBDAllObjectivesDone(mission.objectives)
end

local function IBDDailyDone(info)
	if IBDStatusDone(info.status) then return true end
	if IBDTextSaysCompleted(info.obj_text) or IBDTextSaysCompleted(info.description) then return true end
	local c = tonumber(info.completion_count)
	if c ~= nil and c > 0 then return true end
	if IBDTruthy(info.completed) or IBDTruthy(info.is_completed) then return true end
	return IBDAllObjectivesDone(info.objectives)
end

local function IBDObjectiveActive(obj)
	if type(obj) ~= "table" then return false end
	if IBDTruthy(obj.completed) then return false end
	if obj.active == nil then return true end
	return IBDTruthy(obj.active)
end

local function IBDObjectiveText(obj)
	local t = obj.description
	if t == nil or t == "" then t = obj.name end
	if t == nil then return nil end
	t = IBM.OneLine(tostring(t))
	if t == "" then return nil end
	return t
end

-- Read today's daily challenges from the client.
function IBM.LoadDailyChallenges()
	IBM.dailyApi = {}
	IBM.dailyIds = {}
	IBM.dailyTitles = {}
	IBM.dailyTitleKeys = {}
	IBM.dailyDoneIds = {}
	IBM.dailyDoneTitles = {}
	if type(Player) ~= "table" or type(Player.GetDailyChallengeIds) ~= "function" then return end
	local ids = Player.GetDailyChallengeIds()
	if type(ids) ~= "table" then return end
	local order = {}
	for k, item in pairs(ids) do order[#order + 1] = { k = k, item = item } end
	table.sort(order, function(a, b)
		local na, nb = tonumber(a.k), tonumber(b.k)
		if na ~= nil and nb ~= nil then return na < nb end
		return tostring(a.k) < tostring(b.k)
	end)
	for _, o in ipairs(order) do
		local id = IBDDailyId(o.item)
		if id ~= nil then
			local info = nil
			if type(Player.GetDailyChallengeInfo) == "function" then
				info = Player.GetDailyChallengeInfo(tonumber(id) or id)
				if type(info) ~= "table" and tonumber(id) ~= nil then info = Player.GetDailyChallengeInfo(id) end
			end
			if type(info) == "table" then
				IBM.dailyIds[id] = true
				local title = (info.name ~= nil and tostring(info.name) ~= "") and IBM.OneLine(tostring(info.name)) or "Daily Mission"
				IBM.dailyTitles[string.lower(title)] = true
				IBM.dailyTitleKeys[IBDTitleKey(title)] = true
				if IBDDailyDone(info) or IBDMissionInfoDone(id) then
					-- v1.0.5: remember completed dailies, so a tracker row for the same daily is hidden too
					IBM.dailyDoneIds[id] = true
					IBM.dailyDoneTitles[IBDTitleKey(title)] = true
				else
					local lines, wp = {}, nil
					if type(info.objectives) == "table" then
						for _, obj in ipairs(info.objectives) do
							if IBDObjectiveActive(obj) then
								local t = IBDObjectiveText(obj)
								if t ~= nil then lines[#lines + 1] = t end
								if wp == nil and type(obj.waypoint) == "table" and tonumber(obj.waypoint.x) ~= nil then wp = obj.waypoint end
							end
						end
					end
					if wp == nil and type(info.waypoint) == "table" and tonumber(info.waypoint.x) ~= nil then wp = info.waypoint end
					local e = {
						key = "d:" .. id, dailyId = id, isDailyChallenge = true, fromTracker = true,
						objectives = info.objectives,   -- v1.0.5: all objectives, for the completion check
						obj_text = info.obj_text,   -- v1.0.6: ARES-35 "Completed" text
						title = title, badge = lines[1],
						description = (info.description ~= nil and info.description ~= "") and IBM.OneLine(tostring(info.description)) or nil,
					}
					if #lines > 1 and (e.description == nil or e.description == "") then
						e.description = table.concat(lines, " ", 2)
					end
					if wp ~= nil then
						e.x, e.y, e.z = tonumber(wp.x), tonumber(wp.y), tonumber(wp.z)
						e.latestDistM = IBM.CalcDistance2D(e.x, e.y)
					end
					IBM.dailyApi[#IBM.dailyApi + 1] = e
				end
			end
		end
	end
end

-- Is this Missions-list entry (nearby or tracker row) a daily mission?
function IBM.IsDailyEntry(e)
	if type(e) ~= "table" then return false end
	if e.isDailyChallenge == true then return true end
	if IBDTruthy(e.isDaily) or IBDTruthy(e.daily) then return true end
	local ids = IBM.dailyIds or {}
	for _, v in ipairs({ e.trackerId, e.dailyId, e.missionId }) do
		if v ~= nil and ids[tostring(v)] then return true end
	end
	local t = string.lower(IBM.OneLine(tostring(e.title or "")))
	if t ~= "" and IBM.dailyTitles ~= nil and IBM.dailyTitles[t] then return true end
	-- v1.0.5: titles written as "DAILY: <name>"
	local k = IBDTitleKey(e.title)
	if k ~= "" and k ~= t and IBM.dailyTitleKeys ~= nil and IBM.dailyTitleKeys[k] then return true end
	if string.find(t, "^daily:%s*") ~= nil then return true end
	return false
end

-- v1.0.5: is this daily mission (API, tracker or nearby row) completed?
function IBM.IsDailyCompleted(e)
	if type(e) ~= "table" then return false end
	if IBDStatusDone(e.status) then return true end
	-- v1.0.6: the shown blue objective line, or the daily text, says Completed.
	if IBDTextSaysCompleted(e.obj_text) or IBDTextSaysCompleted(e.badge) or IBDTextSaysCompleted(e.description) or IBDTextSaysCompleted(e.progressText) then return true end
	if type(e.objectiveLines) == "table" and #e.objectiveLines > 0 then
		local allSaid = true
		for _, line in ipairs(e.objectiveLines) do
			if not IBDTextSaysCompleted(line) then allSaid = false end
		end
		if allSaid then return true end
	end
	local c = tonumber(e.completion_count)
	if c ~= nil and c > 0 then return true end
	if IBDTruthy(e.completed) or IBDTruthy(e.is_completed) then return true end
	if IBDMissionInfoDone(e.dailyId or e.trackerId or e.missionId) then return true end
	local doneIds = IBM.dailyDoneIds or {}
	for _, v in ipairs({ e.dailyId, e.trackerId, e.missionId }) do
		if v ~= nil and doneIds[tostring(v)] then return true end
	end
	local k = IBDTitleKey(e.title)
	if k ~= "" and IBM.dailyDoneTitles ~= nil and IBM.dailyDoneTitles[k] then return true end
	if type(e.objectives) == "table" and #e.objectives > 0 then
		return IBDAllObjectivesDone(e.objectives)
	end
	-- Rows that only kept their shown objective lines (nearby rows).
	if type(e.objectiveLines) == "table" and #e.objectiveLines > 0 then
		return IBDAllObjectivesDone(e.objectiveLines)
	end
	if e.badge ~= nil and IBDTextDone(tostring(e.badge)) then return true end
	return false
end

-- Daily rows for the Daily Missions window: active daily challenges first, then
-- tracker / nearby rows that are dailies and not already listed (same id or title).
function IBM.DailyEntries()
	local list = {}
	local ids, titles = {}, {}
	for _, e in ipairs(IBM.dailyApi) do
		if not IBM.IsDailyCompleted(e) then
			list[#list + 1] = e
		end
		ids[tostring(e.dailyId)] = true
		titles[IBDTitleKey(e.title)] = true
	end
	local extra = {}
	local function consider(e)
		if not IBM.IsDailyEntry(e) then return end
		if IBM.IsDailyCompleted(e) then return end   -- v1.0.5
		local id = e.trackerId or e.dailyId or e.missionId
		if id ~= nil and ids[tostring(id)] then return end
		local t = IBDTitleKey(e.title)
		if t ~= "" and titles[t] then return end
		extra[#extra + 1] = e
		if id ~= nil then ids[tostring(id)] = true end
		if t ~= "" then titles[t] = true end
	end
	for _, e in pairs(IBM.events) do
		if IBM.ShouldTrack(e) then consider(e) end
	end
	for _, e in pairs(IBM.tracker) do consider(e) end
	table.sort(extra, function(a, b)
		local da = (type(a.latestDistM) == "number") and a.latestDistM or math.huge
		local db = (type(b.latestDistM) == "number") and b.latestDistM or math.huge
		if da ~= db then return da < db end
		return tostring(a.key) < tostring(b.key)
	end)
	for _, e in ipairs(extra) do list[#list + 1] = e end
	return list
end

function IBM.InitDailyUI()
	if IBM.dailyReady then return end
	if type(Component) ~= "table" or type(Component.GetFrame) ~= "function" then return end
	local frame = Component.GetFrame("IBD_Window")
	if frame == nil then return end
	local w = IBM.dailyWidgets
	w.frame = frame
	w.headerTitle = IBM.GetWidget("IBD_HeaderTitle")
	w.headerCount = IBM.GetWidget("IBD_HeaderCount")
	w.rows = {}
	for i = 1, IBM.MAX_ROWS_LIMIT do
		local p = "IBD_Row" .. tostring(i)
		w.rows[i] = {
			group = IBM.GetWidget(p), bg = IBM.GetWidget(p .. "Bg"),
			timer = IBM.GetWidget(p .. "Timer"),
			body = IBM.GetWidget(p .. "Body"), title = IBM.GetWidget(p .. "Title"),
			dist = IBM.GetWidget(p .. "Dist"),
			distO1 = IBM.GetWidget(p .. "DistO1"), distO2 = IBM.GetWidget(p .. "DistO2"),
			distO3 = IBM.GetWidget(p .. "DistO3"), distO4 = IBM.GetWidget(p .. "DistO4"),
			sub = IBM.GetWidget(p .. "Sub"), badge = IBM.GetWidget(p .. "Badge"),
			arrow = IBM.GetWidget(p .. "Arrow"),
		}
	end
	IBM.dailyReady = true
	if type(InterfaceOptions) == "table" and type(InterfaceOptions.AddMovableFrame) == "function" then
		InterfaceOptions.AddMovableFrame({ frame = frame, label = "Daily Missions", scalable = true })
		IBM.dailyMovableRegistered = true
	end
	if type(frame.Show) == "function" then frame:Show(false) end
end

function IBM.ResizeDailyFrame(h)
	local frame = IBM.dailyWidgets.frame
	if frame == nil then return end
	if h == IBM.lastDailyFrameHeight then return end
	IBM.lastDailyFrameHeight = h
	if IBM.dailyMovableRegistered and IBM.optionsLoaded and type(InterfaceOptions) == "table" and type(InterfaceOptions.ChangeFrameHeight) == "function" then
		InterfaceOptions.ChangeFrameHeight(frame, h)
	elseif type(frame.SetDims) == "function" then
		frame:SetDims("height:" .. tostring(h))
	end
end

-- Draw one daily card. Same layout rules as a normal (non-boss) Missions card,
-- using the shared Colors and Font sizes, with its own description toggle.
local function IBDDrawRow(row, e, rowTop)
	IBM.SetVisible(row.group, true)
	IBM.SetVisible(row.timer, false)
	IBM.SetTint(row.bg, "#0C1016")
	if row.body ~= nil and type(row.body.SetDims) == "function" then
		row.body:SetDims("left:" .. IBM.BODY_LEFT_NORMAL .. "; right:" .. IBM.BODY_RIGHT .. "; top:0; bottom:100%")
	end
	local titleText, subText, distText, badgeText = IBM.BuildRowStrings(e)
	if e.x == nil or e.y == nil then distText = "" end
	IBM.SetTextColor(row.badge, IBM.look.objective)
	IBM.SetTextColor(row.title, IBM.look.dailyTitle or IBM.LOOK_DEFAULTS.dailyTitle)   -- v1.0.4
	local fitTitle, fitSub, bodyWidth = IBM.FitRowTexts(titleText, subText, distText, badgeText, false)
	local lines = IBM.WrapPx(subText, bodyWidth, bodyWidth, IBM.MAX_DESC_LINES, IBM.Metrics().descChar)
	local subLines = #lines
	fitSub = table.concat(lines, "\n")
	local m = IBM.Metrics()
	local lineTop = m.titleBottom
	local hasObj = badgeText ~= nil and badgeText ~= ""
	local objTop = lineTop
	local subTop = lineTop
	if hasObj then subTop = objTop + m.objH + 2 end
	IBM.SetVisible(row.badge, hasObj)
	local showSub = IBM.DailyShowDescOn() and fitSub ~= nil and fitSub ~= ""
	IBM.SetVisible(row.sub, showSub)
	if not showSub then subLines = 0 end
	local rowHeight = m.minRow
	if not showSub then
		local bottom = hasObj and (objTop + m.objH) or m.titleBottom
		if bottom + 8 > rowHeight then rowHeight = bottom + 8 end
	elseif subLines > 1 or hasObj then
		rowHeight = subTop + subLines * m.pitch + 8
	end
	if rowHeight < m.minRow then rowHeight = m.minRow end
	IBM.SetFont(row.title, IBM.look.fontTitle)
	IBM.SetFont(row.badge, IBM.look.fontObjective)
	IBM.SetFont(row.sub, IBM.look.fontDesc)
	IBM.SetTextColor(row.sub, IBM.look.desc)
	IBM.SetFont(row.dist, IBM.look.fontDistance)
	IBM.SetTextColor(row.dist, IBM.look.distance)
	for k = 1, 4 do IBM.SetFont(row["distO" .. k], IBM.look.fontDistance) end
	if row.arrow ~= nil and type(row.arrow.SetParam) == "function" then row.arrow:SetParam("tint", "#" .. IBM.look.arrow) end
	if row.group ~= nil and type(row.group.SetDims) == "function" then
		row.group:SetDims("left:0; right:100%; top:" .. tostring(rowTop) .. "; height:" .. tostring(rowHeight))
	end
	if row.arrow ~= nil and type(row.arrow.SetDims) == "function" then
		local gutTop = math.floor((rowHeight - m.gutterH) / 2)
		row.arrow:SetDims("left:11; width:34; top:" .. tostring(gutTop) .. "; height:34")
		local dt = gutTop + 36
		local dh = m.distH
		if row.dist ~= nil and type(row.dist.SetDims) == "function" then row.dist:SetDims(string.format("left:1; width:56; top:%d; height:" .. tostring(dh) .. "", dt)) end
		if row.distO1 ~= nil and type(row.distO1.SetDims) == "function" then row.distO1:SetDims(string.format("left:0; width:56; top:%d; height:" .. tostring(dh) .. "", dt)) end
		if row.distO2 ~= nil and type(row.distO2.SetDims) == "function" then row.distO2:SetDims(string.format("left:2; width:56; top:%d; height:" .. tostring(dh) .. "", dt)) end
		if row.distO3 ~= nil and type(row.distO3.SetDims) == "function" then row.distO3:SetDims(string.format("left:0; width:56; top:%d; height:" .. tostring(dh) .. "", dt - 1)) end
		if row.distO4 ~= nil and type(row.distO4.SetDims) == "function" then row.distO4:SetDims(string.format("left:0; width:56; top:%d; height:" .. tostring(dh) .. "", dt + 1)) end
	end
	if row.sub ~= nil and type(row.sub.SetDims) == "function" then
		local subRightEdge = bodyWidth
		if subRightEdge < 1 then subRightEdge = 1 end
		local subH = (subLines > 1) and (subLines * m.pitch + 2) or math.max(20, m.pitch)
		row.sub:SetDims("left:0; width:" .. tostring(subRightEdge) .. "; top:" .. tostring(subTop) .. "; height:" .. tostring(subH))
		if row.badge ~= nil and type(row.badge.SetDims) == "function" then
			row.badge:SetDims("left:0; width:" .. tostring(subRightEdge) .. "; top:" .. tostring(objTop) .. "; height:" .. tostring(m.objH))
		end
	end
	if row.title ~= nil and type(row.title.SetDims) == "function" then
		local titleRightEdge = bodyWidth
		if titleRightEdge < 1 then titleRightEdge = 1 end
		row.title:SetDims("left:0; width:" .. tostring(math.floor(titleRightEdge)) .. "; top:6; height:" .. tostring(m.titleH))
	end
	IBM.SetText(row.title, fitTitle)
	IBM.SetText(row.dist, distText)
	IBM.SetText(row.distO1, distText)
	IBM.SetText(row.distO2, distText)
	IBM.SetText(row.distO3, distText)
	IBM.SetText(row.distO4, distText)
	IBM.SetText(row.sub, showSub and fitSub or "")
	IBM.SetText(row.badge, badgeText)
	return rowHeight
end

function IBM.RefreshDailies()
	if not IBM.dailyReady then return end
	local w = IBM.dailyWidgets
	IBM.dailyShownRows = {}
	IBM.dailyShownCount = 0
	if not IBM.DailySplitActive() then
		for i = 1, IBM.MAX_ROWS_LIMIT do
			IBM.SetVisible(w.rows[i].group, false)
			IBM.ShowArrow(w.rows[i].arrow, false)
		end
		IBM.ApplyDailyVisibility()
		return
	end
	for _, e in ipairs(IBM.dailyApi) do
		if e.x ~= nil then e.latestDistM = IBM.CalcDistance2D(e.x, e.y) end
	end
	local list = IBM.DailyEntries()
	local total = #list
	local showCount = math.min(total, IBM.dailyMaxRows)
	IBM.SetText(w.headerTitle, "Daily Missions")
	IBM.ApplyHeaderColors()   -- v1.0.4
	if showCount < total then
		IBM.SetHeaderCount(w.headerCount, showCount .. " of " .. total .. " active")
	else
		IBM.SetHeaderCount(w.headerCount, total .. " active")
	end
	local rowTop, sum = 0, 0
	for i = 1, IBM.MAX_ROWS_LIMIT do
		local row = w.rows[i]
		local e = (i <= showCount) and list[i] or nil
		if e ~= nil then
			IBM.dailyShownRows[i] = e
			local h = IBDDrawRow(row, e, rowTop)
			rowTop = rowTop + h + 2
			sum = sum + h + 2
		else
			IBM.SetVisible(row.group, false)
			IBM.ShowArrow(row.arrow, false)
			IBM.SetVisible(row.timer, false)
		end
	end
	IBM.dailyShownCount = showCount
	if showCount > 0 then IBM.ResizeDailyFrame(IBM.FRAME_PAD_HEIGHT + sum) end
	IBM.UpdateDailyArrows()
	IBM.ApplyDailyVisibility()
end

function IBM.UpdateDailyArrows()
	if not IBM.dailyReady then return end
	local yaw = IBM.GetViewYaw()
	for i = 1, IBM.MAX_ROWS_LIMIT do
		local row = IBM.dailyWidgets.rows[i]
		local e = IBM.dailyShownRows[i]
		if row ~= nil and row.arrow ~= nil then
			local angle = nil
			if e ~= nil and i <= IBM.dailyShownCount and type(e.x) == "number" and type(e.y) == "number" then
				angle = IBM.RelativeAngle(e.x, e.y, yaw)
			end
			if angle ~= nil then
				IBM.ShowArrow(row.arrow, true)
				IBM.SetArrow(row.arrow, angle)
			else
				IBM.ShowArrow(row.arrow, false)
			end
		end
	end
end

-- Same hide rules as the Missions window, plus: only while both switches are on,
-- and hidden when there are no active dailies.
function IBM.ApplyDailyVisibility()
	local frame = IBM.dailyWidgets.frame
	if frame ~= nil and type(frame.Show) == "function" then
		frame:Show(IBM.DailySplitActive() and (not IBM.hidden) and (not IBM.HiddenByGameState()) and (not IBM.inPvP) and (IBM.dailyShownCount or 0) > 0)
	end
end

function IBM.LoadDailySettings()
	if type(Component) ~= "table" or type(Component.GetSetting) ~= "function" then return end
	local u = Component.GetSetting(IBM.SETTING_DAILY_USE)
	-- Default on. Only an explicit saved "off" turns the daily list off.
	if u == nil then
		IBM.useDailyList = true
	else
		IBM.useDailyList = IBDTruthy(u)
	end
	local rawMax = Component.GetSetting(IBM.SETTING_DAILY_MAX)
	local mx = tonumber(rawMax)
	if mx ~= nil then IBM.dailyMaxRows = IBM.ClampMaxRows(mx) end
	local d = Component.GetSetting(IBM.SETTING_DAILY_DESC)
	if d ~= nil then
		IBM.dailyShowDesc = IBDTruthy(d)
		IBM.dailyDescSaved = true
	end
end

function IBM.SetDailyUse(on, save)
	IBM.useDailyList = on and true or false
	if save and type(Component) == "table" and type(Component.SaveSetting) == "function" then
		Component.SaveSetting(IBM.SETTING_DAILY_USE, IBM.useDailyList)
	end
	IBM.RefreshUI()
end

function IBM_OnDailiesChanged(args)
	IBM.LoadDailyChallenges()
	if IBM.uiReady then IBM.RefreshUI() end
end

-- v1.0.2 hooks: keep the Daily Missions window in step with the Missions window.
local IBM_RefreshUI_BeforeDailies = IBM.RefreshUI
function IBM.RefreshUI()
	IBM_RefreshUI_BeforeDailies()
	IBM.RefreshDailies()
end

local IBM_ApplyVisibility_BeforeDailies = IBM.ApplyVisibility
function IBM.ApplyVisibility()
	IBM_ApplyVisibility_BeforeDailies()
	IBM.ApplyDailyVisibility()
end

local IBM_UpdateArrows_BeforeDailies = IBM.UpdateArrows
function IBM.UpdateArrows()
	IBM_UpdateArrows_BeforeDailies()
	IBM.UpdateDailyArrows()
end
