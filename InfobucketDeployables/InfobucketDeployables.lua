-- ##########################################################################
-- internal version 1.0.0 | 2026-12-26 | initial internal version stamp
-- InfoBucket Deployables (standalone addon component)
-- ##########################################################################

require "unicode"
require "math"
require "string"
require "table"
require "lib/lib_Colors"
require "lib/lib_InterfaceOptions"
require "lib/lib_Callback2"
require "lib/lib_WebCache"   -- Healing Generator: live scaled Range from garage_slot + gear_items

InterfaceOptions.NotifyOnDisplay(true)
InterfaceOptions.NotifyOnLoaded(true)

local DEP_OptionsLoaded = false

local DEP_COLORS = {
	STOCK_GREEN = Colors.Create("5AE332"),
	LOW_YELLOW  = Colors.Create("F3D642"),
	LOW_ORANGE  = Colors.Create("FF9A2E"),
	LOW_RED     = Colors.Create("FF3B30"),
}

local function HealthBarColor(ratio)
	local pct = (tonumber(ratio) or 0) * 100
	if pct >= 60 then
		return DEP_COLORS.STOCK_GREEN
	elseif pct >= 40 then
		return DEP_COLORS.LOW_YELLOW
	elseif pct >= 25 then
		return DEP_COLORS.LOW_ORANGE
	end
	return DEP_COLORS.LOW_RED
end

local function DEP_RestoreFrameScale(frame, settingName)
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
	GrowUp = true,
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
	TiltCamera = false,  -- Tilt 3D Timers with Camera (false = stay upright, as before)
	TimerHeight = 0.6,        -- 3D Timer Height (m): how high the 3D timer circle floats above the deployable (0.6 = original)
	ShowPlus = true,          -- Show Station + (3D Indicator): the big overhead "+" above stations
	ShowHealingIcon = true,   -- Show Healing Generator Icon (3D Indicators): green circle with a white knife above nearby friendly Healing Generators
	HealingRing = false,       -- Show Range Ring (3D Indicators > Healing Generator): spinning ribbon ring on the ground
	HealingRingThickness = 0.40, -- Ring Thickness (m): height of the Healing Generator ribbon band
	HealingRingOffset = 0.00,    -- Ground Offset (m): 0 = current ring height, -1 to +5 m from there
	Range3D = 50,             -- 3D UI Max Range (m): hide 3D timers and the Restock "+" farther than this
	RangeTestRing = false,    -- Show Range Test Ring (Fortify Buff): one blue ground ring centered on the player
	TestRingRadius = 10.5,    -- Buff Radius (m): 1 to 20 in 0.5 steps, default 10.5
	SentTimers = {}, -- key -> "created|duration" last sent to InfobucketPlates
	Debug = false,   -- Debug logging (General > Debug): off by default, writes nothing when off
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
	["35487"] = { typeId = "899", name = "Sentinel Pod" },
	-- Healing Generator (Biotech): ability 34753, item 81468 (seen in console.log, Dec 25, 2026).
	-- Its deployable type id is not known yet, so it is matched by ability id or name.
	["34753"] = { name = "Healing Generator" },
	-- Healing Dome (Dragonfly HKM): ability 34928, deployable typeId 718 ("Healing Dome Station", 10 s live duration, Dec 25, 2026).
	["34928"] = { typeId = "718", name = "Healing Dome Station" },
	-- Thunderdome (Mammoth): ability 31259, deployable typeId 209 ("Thunderdome Deployable", state_dur_total 4 s, Dec 25, 2026).
	["31259"] = { typeId = "209", name = "Thunderdome Deployable" },
}

-- Fallback lifetimes in seconds, matched by part of the name (lower case).
-- Heavy Turret lasts 10 minutes. If the game gives a live duration for it, that is used instead.
local DEP_DURATIONS = {
	{ "heavy turret", 600 },
	{ "multi turret", 180 },
	{ "multi deploy turret", 180 },
	{ "restock station", 45 },
	{ "engineer deployable health station", 45 },
	{ "deployable health station", 45 },
	{ "supply station", 45 },
	{ "anti-personnel", 20 },
	{ "forcefield", 8 },
	{ "sin beacon", 30 },
	{ "sentinel pod", 180 },
	{ "healing generator", 16 },   -- Tier 1 duration 16 s (Dec 25, 2026); the equipped module's scaled duration is used when known
	{ "healing dome", 10 },        -- Dragonfly HKM Healing Dome Station (live duration 10 s, Dec 25, 2026)
	{ "thunderdome", 4 },         -- Mammoth Thunderdome Deployable (state_dur_total 4 s, Dec 25, 2026)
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

-- Stations that get the overhead "+": Restock Station and the Engineer Deployable
-- Health Station (the same station under another name, so it shares the Restock
-- duration), plus Supply / Resupply Station.
local function DEP_IsHealthStation(name)
	return DEP_Contains(name, "engineer deployable health station") or DEP_Contains(name, "deployable health station")
end

local function DEP_IsSupply(name)
	return DEP_Contains(name, "supply station")   -- also matches "resupply station"
end

local function DEP_IsPlusStation(name)
	return DEP_IsRestock(name) or DEP_IsHealthStation(name) or DEP_IsSupply(name)
end

local function DEP_InfoIsPlusStation(info)
	return info ~= nil and (DEP_IsPlusStation(info.name) or DEP_IsPlusStation(info.deployableType))
end

-- Healing Generator (ability 34753): gets the overhead green circle with the white
-- knife, and the ground ribbon ring. It is not a station, so it never gets the "+".
function DEP_IsHealingRow(row)
	if row == nil then return false end
	if tostring(row.ability or "") == "34753" then return true end
	if tostring(row.typeId or "") == "1018" then return true end
	return DEP_Contains(row.name, "healing generator") or DEP_Contains(row.typeName, "healing generator")
end

-- Same check for entity info from the game (any player's Healing Generator).
-- Matches deployable type id 1018 (confirmed in the live log), source ability
-- 34753, or "healing generator" in the name / type name.
function DEP_IsHealingInfo(info)
	if info == nil then return false end
	if tostring(info.sourceAbilityId or "") == "34753" then return true end
	if tostring(info.deployableTypeId or "") == "1018" then return true end
	return DEP_Contains(info.name, "healing generator") or DEP_Contains(info.deployableType, "healing generator")
end

local function DEP_FallbackDuration(name, typeName)
	for _, d in ipairs(DEP_DURATIONS) do
		if DEP_Contains(name, d[1]) or DEP_Contains(typeName, d[1]) then
			return d[2]
		end
	end
	return nil
end

-- ---------------------------------------------------------------- Durations subtab
-- One slider per deployable type. The slider starts at the known stock duration.
-- Auto: while the slider is at its stock default (or at 0), the game's live duration
-- is used when the game reports one, otherwise the stock duration.
-- Override: any other value above 0 replaces both the live and the stock duration.
-- keys  = parts of the name (lower case) that identify the type.
-- stock = known stock duration in seconds (from DEP_DURATIONS); nil = not known, shown as 0.
-- inc   = slider step (1, so learned durations like 215s are exact).
-- zeroInfinite = true: the slider at 0 means "infinite" (no countdown, never
--            expires, stays tracked until destroyed or removed). Used by Heavy Turret,
--            whose default is 0 (infinite). Other types keep 0 = Auto.
DEP_DUR = {
	types = {
		{ id = "DEP_DurHeavyTurret",   label = "Heavy Turret",          keys = { "heavy turret" },                 stock = 600, inc = 1, zeroInfinite = true },
		{ id = "DEP_DurMultiTurret",   label = "Multi-Turret",          keys = { "multi turret", "multi deploy turret" }, stock = 180, inc = 1 },
		{ id = "DEP_DurRocketTurret",  label = "Rocket Turret",         keys = { "rocket turret" },                stock = nil, inc = 1 },
		{ id = "DEP_DurAPTurret",      label = "Anti-Personnel Turret", keys = { "anti-personnel" },               stock = 20,  inc = 1 },
		{ id = "DEP_DurSupplyStation", label = "Supply Station",        keys = { "supply station" },               stock = 45,  inc = 1 },
		{ id = "DEP_DurRestockStation",label = "Restock Station",       keys = { "restock station", "engineer deployable health station", "deployable health station" }, stock = 45,  inc = 1 },
		{ id = "DEP_DurShield",        label = "Deployable Shield",     keys = { "deployable shield" },            stock = nil, inc = 1 },
		{ id = "DEP_DurBulwark",       label = "Bulwark",               keys = { "bulwark" },                      stock = nil, inc = 1 },
		{ id = "DEP_DurForcefield",    label = "Forcefield",            keys = { "forcefield" },                   stock = 8,   inc = 1 },
		{ id = "DEP_DurSentinelPod",   label = "Sentinel Pod",          keys = { "sentinel" },                     stock = 180, inc = 1 },
		{ id = "DEP_DurSinBeacon",     label = "SIN Beacon",            keys = { "sin beacon" },                   stock = 30,  inc = 1 },
	},
	custom = {},   -- option id -> slider value in seconds
	max = 900,     -- highest slider value
}

function DEP_DUR.Default(t)
	if t.zeroInfinite then return 0 end   -- Heavy Turret starts infinite (0)
	return t.stock or 0
end

-- true when this deployable's Durations slider is at 0 and 0 means infinite (Heavy Turret).
function DEP_DUR.Infinite(name, typeName)
	for _, t in ipairs(DEP_DUR.types) do
		if t.zeroInfinite then
			for _, k in ipairs(t.keys) do
				if DEP_Contains(name, k) or DEP_Contains(typeName, k) then
					local v = DEP_DUR.custom[t.id]
					return v == nil or v <= 0
				end
			end
		end
	end
	return false
end

-- Custom duration (seconds) for this deployable, or nil when it is Auto / unknown type.
function DEP_DUR.Custom(name, typeName)
	for _, t in ipairs(DEP_DUR.types) do
		for _, k in ipairs(t.keys) do
			if DEP_Contains(name, k) or DEP_Contains(typeName, k) then
				local v = DEP_DUR.custom[t.id]
				-- not set, 0, or left at the stock default = Auto
				if v == nil or v <= 0 or v == DEP_DUR.Default(t) then return nil end
				return v
			end
		end
	end
	return nil
end

-- Option id -> slider value. Returns true when the id belongs to the Durations subtab.
function DEP_DUR.Option(id, val)
	if id == "DEP_DurReset" then
		-- tick box used as a button: every click (tick or untick) resets.
		-- The saved tick value sent while options load is only remembered, not treated as a click.
		-- (not DEP_Bool: that local is declared further down, so it is not visible here)
		local on = (val == true or val == "true" or val == 1 or val == "1")
		if DEP_OptionsLoaded and DEP_DUR.resetLast ~= nil and on ~= DEP_DUR.resetLast then
			DEP_DUR.Reset()
		end
		DEP_DUR.resetLast = on
		return true
	end
	for _, t in ipairs(DEP_DUR.types) do
		if t.id == id then
			local n = tonumber(val) or DEP_DUR.Default(t)
			DEP_DUR.custom[id] = math.max(0, math.min(DEP_DUR.max, n))
			DEP_DUR.Refresh()
			return true
		end
	end
	return false
end

-- "Heavy Turret - Rank I" -> "Heavy Turret" (drop the rank at the end of the name)
local function DEP_DisplayName(name)
	if name == nil then return nil end
	local shown = (string.gsub(name, "%s*%-%s*[Rr]ank%s+[%w]+$", ""))
	-- Engineer Deployable Health Station is the Restock Station under another name:
	-- show it with the short name. Detection still uses the raw entity name/type.
	if DEP_IsHealthStation(shown) then return "Restock Station" end
	return shown
end

-- Text shown instead of a timer while a deployable is infinite (Heavy Turret at 0).
-- Change only this line to use another label ("0", "" for blank, ...).
DEP_INFINITE_LABEL = "INF"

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
		-- pairs, not ipairs: the ids are the table keys, not 1..n
		for _, id in pairs(Game.GetAvailableTargets() or {}) do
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
	if not (DEP_IsRestock(info.name) or DEP_IsRestock(info.deployableType) or DEP_IsHealthStation(info.name) or DEP_IsHealthStation(info.deployableType) or tostring(entry.ability) == "34744") then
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
		return DEP_IsRestock(info.name) or DEP_IsRestock(info.deployableType) or DEP_IsHealthStation(info.name) or DEP_IsHealthStation(info.deployableType)
	end
	if cast.ability == "35487" then
		return tostring(info.deployableTypeId) == "899" or DEP_Contains(info.name, "sentinel") or DEP_Contains(info.deployableType, "sentinel")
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
		local custom = DEP_DUR.Custom(row.name)
		local duration = custom or DEP_FallbackDuration(row.name) or 45
		if custom == nil and DEP_HGR ~= nil and DEP_Contains(row.name, "healing generator") then
			duration = DEP_HGR.HealingDuration()
		end
		row.customDur = (custom ~= nil)
		row.duration = duration
		row.remaining = math.max(0, duration - (now - row.created) / 1000)
		return row.remaining > 0
	end
	local info = Game.GetTargetInfo(row.id)
	local status = Game.GetTargetStatus and Game.GetTargetStatus(row.id) or nil
	if status ~= nil and status.state == "dead" then
		DEP_DUR.OnGone(row, true)     -- killed
		return false
	end
	if info == nil and Game.IsTargetAvailable ~= nil and not Game.IsTargetAvailable(row.id) then
		DEP_DUR.OnGone(row, false)    -- gone from the world
		return false
	end
	if info ~= nil then
		if info.name ~= nil and info.name ~= "" then row.name = info.name end
		row.typeName = info.deployableType or row.typeName
		if info.deployableTypeId ~= nil then row.typeId = info.deployableTypeId end
		if info.deployableCategory ~= nil then row.category = info.deployableCategory end
		if tonumber(info.sourceAbilityId) ~= nil and tonumber(info.sourceAbilityId) > 0 then
			row.ability = tostring(info.sourceAbilityId)
		end
	end
	row.restock = row.restock or DEP_IsRestock(row.name) or DEP_IsRestock(row.typeName)
		or DEP_IsHealthStation(row.name) or DEP_IsHealthStation(row.typeName)
	row.station = row.restock or row.station or DEP_IsSupply(row.name) or DEP_IsSupply(row.typeName) or false
	local vitals = Game.GetTargetVitals and Game.GetTargetVitals(row.id) or nil
	local pct = vitals ~= nil and tonumber(vitals.health_pct) or nil
	if pct == nil and vitals ~= nil and tonumber(vitals.Health) ~= nil and tonumber(vitals.MaxHealth) ~= nil and tonumber(vitals.MaxHealth) > 0 then
		pct = tonumber(vitals.Health) / tonumber(vitals.MaxHealth)
	end
	if pct == nil and vitals ~= nil and tonumber(vitals.health) ~= nil and tonumber(vitals.maxHealth or vitals.max_health) ~= nil and tonumber(vitals.maxHealth or vitals.max_health) > 0 then
		pct = tonumber(vitals.health) / tonumber(vitals.maxHealth or vitals.max_health)
	end
	if pct ~= nil then row.health = math.max(0, math.min(1, pct)) end
	-- remember whether the game really gave health (the 3D shield health bar stays hidden until it did)
	if pct ~= nil then row.healthKnown = true end
	if row.created == nil then row.created = row.firstSeen end
	row.elapsed = math.max(0, (now - (row.created or row.firstSeen)) / 1000)

	local duration = DEP_FallbackDuration(row.name, row.typeName)
	-- Healing Generator: use the equipped module's scaled duration when known (Tier 1 fallback 16 s)
	if DEP_HGR ~= nil and DEP_IsHealingRow(row) then
		duration = DEP_HGR.HealingDuration()
	end
	local remaining = nil
	local liveTotal = status ~= nil and tonumber(status.state_dur_total) or nil
	local liveRemaining = status ~= nil and tonumber(status.state_dur_remaining) or nil
	if liveTotal ~= nil and liveTotal > 0 and liveRemaining ~= nil and liveRemaining >= 0 then
		if DEP_DBG ~= nil and DEP_DBG.On() and DEP_IsHealingRow(row) and row.liveDuration ~= liveTotal then
			DEP_DBG.Line("healing duration=" .. tostring(liveTotal) .. " source=server")
		end
		row.liveDuration = liveTotal
		row.liveExpiry = now + liveRemaining * 1000
	end
	-- A live timer with duration 0 is not a real timer: drop it so the fallback / saved duration is used.
	if row.liveExpiry ~= nil and not (row.liveDuration ~= nil and row.liveDuration > 0) then
		row.liveExpiry = nil
		row.liveDuration = nil
	end
	-- Auto (Durations subtab at 0): the game's live duration when it reports one, otherwise the stock fallback.
	if row.liveExpiry ~= nil then
		duration = row.liveDuration
		remaining = (row.liveExpiry - now) / 1000
	elseif duration ~= nil and row.created ~= nil then
		remaining = duration - (now - row.created) / 1000
	end
	-- Durations subtab: a custom value replaces both the live and the stock duration,
	-- counted from when the deployable was placed.
	local custom = DEP_DUR.Custom(row.name, row.typeName)
	row.customDur = (custom ~= nil)
	if custom ~= nil then
		duration = custom
		remaining = custom - (now - (row.created or row.firstSeen)) / 1000
	end
	row.duration = duration
	row.remaining = remaining ~= nil and math.max(0, remaining) or nil
	-- Heavy Turret with its Durations slider at 0: infinite timer. No duration, so no
	-- countdown, no overtime and no learned duration; the list and 3D circle count up.
	row.infinite = DEP_DUR.Infinite(row.name, row.typeName)
	if row.infinite then
		row.duration = nil
		row.remaining = nil
		row.overtime = nil
		row.baseDuration = nil
		row.overElapsed = nil
		row.customDur = true
	end
	-- Restored after /reloadui: keep the duration saved for this deployable, unless a
	-- Durations slider value or the game's own live timer is driving it, or it is infinite.
	if row.savedDuration ~= nil and row.savedDuration > 0 and not row.infinite and custom == nil
		and row.liveExpiry == nil then
		row.duration = row.savedDuration
		row.remaining = math.max(0, row.savedDuration - (now - (row.created or row.firstSeen)) / 1000)
	end
	row.seenAlive = true
	DEP_DUR.Overtime(row, now)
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

-- Layout. The DeployablesInfo frame is NEVER moved or resized by this addon:
-- it stays the fixed 5-row box (260 x 214 in the XML, width follows DEP_Width),
-- so the HUD Edit blue box always matches the frame and the player's position.
-- The rows and the background panel are placed inside (or just outside) it:
--   Grow Up (default): row 1 sits at the bottom of the box, newer rows stack up.
--                      More than 5 rows draw above the box.
--   Grow Down:         row 1 sits at the top of the box, newer rows stack down.
--                      More than 5 rows draw below the box.
local DEP_BOX_HEIGHT = 5 * DEP_ROW_HEIGHT + 4   -- 214

local function DEP_GrowUp()
	return DEPLOYABLES.GrowUp ~= false
end

local function DEP_RowTop(index, count)
	if DEP_GrowUp() then
		return DEP_BOX_HEIGHT - 2 - index * DEP_ROW_HEIGHT
	end
	return (index - 1) * DEP_ROW_HEIGHT + 2
end

-- Top edge and height of the background panel for the rows shown.
local function DEP_BackDims(rows)
	rows = math.max(1, rows or 1)
	local h = rows * DEP_ROW_HEIGHT + 4
	if DEP_GrowUp() then
		return DEP_BOX_HEIGHT - h, h
	end
	return 0, h
end

DEP_FIT = { w = nil, h = nil }

-- Keep the frame at the fixed box size (width from the Width option, 5 rows tall).
-- Only the size is set, never left/top, so the position the player chose stays.
function DEP_FIT.Apply(frame, rows)
	local w = DEPLOYABLES.Width
	local h = DEP_BOX_HEIGHT
	local a, b, cw, ch = frame:GetBounds()
	if type(a) == "table" then cw, ch = a.width, a.height end
	if cw == nil or ch == nil or math.abs(cw - w) > 0.5 or math.abs(ch - h) > 0.5 then
		frame:SetDims("width:" .. w .. "; height:" .. h)
		DEP_RestoreFrameScale(frame, "FrameScale:DeployablesInfo")
	end
	DEP_FIT.w, DEP_FIT.h = w, h
end

-- Tell the HUD Editor box the new size (it keeps its own copy of width/height).
function DEP_FIT.EditorBox(frame)
	if InterfaceOptions.ChangeFrameWidth ~= nil and DEP_FIT.w ~= nil then
		InterfaceOptions.ChangeFrameWidth(frame, DEP_FIT.w)
	end
	if InterfaceOptions.ChangeFrameHeight ~= nil and DEP_FIT.h ~= nil then
		InterfaceOptions.ChangeFrameHeight(frame, DEP_FIT.h)
	end
	DEP_RestoreFrameScale(frame, "FrameScale:DeployablesInfo")
end

local DEP_WIDGETS = { "DepName", "DepTimer", "DepHpTrack", "DepHpBar", "DepTimeTrack", "DepTimeBar" }

local function DEP_HideRow(i)
	for _, w in ipairs(DEP_WIDGETS) do
		Component.GetWidget(w .. i):Show(false)
	end
end

local function DEP_SetRow(i, top, name, timer, health, timeRatio, overtime)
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
	if timerW.SetTextColor ~= nil then
		timerW:SetTextColor(overtime and "#80E0FF" or "#FFFFFF")   -- overtime counts up in blue
	end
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
	if not show and not (DEPLOYABLES.Preview and DEPLOYABLES.ShowList ~= false) then
		frame:Show(false)
		return
	end
	local back = Component.GetWidget("DepBack")
	local count = 0
	if DEPLOYABLES.Preview then
		count = math.min(#DEP_PREVIEW, 5)   -- HUD Edit always shows the 5 example rows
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
			if row.infinite then
				timer = DEP_INFINITE_LABEL   -- infinite (Heavy Turret at 0): static, no count-up
			elseif row.overtime then
				timer = DEP_FormatTime((row.elapsed or 0) - (row.baseDuration or 0), true)
				ratio = 0
			elseif row.remaining ~= nil and row.duration ~= nil and row.duration > 0 then
				timer = DEP_FormatTime(row.remaining, false)
				ratio = math.max(0, math.min(1, row.remaining / row.duration))
			else
				timer = DEP_FormatTime(row.elapsed or 0, true)
			end
			local name = DEP_DisplayName(row.name) or "Deployable"
			if row.estimated then name = "~" .. name end
			DEP_SetRow(i, DEP_RowTop(i, count), name, timer, row.health or 1, ratio, row.overtime or row.infinite)
		end
	end
	for i = count + 1, DEP_MAX_ROWS do
		DEP_HideRow(i)
	end
	local rowsShown = math.max(count, DEPLOYABLES.Preview and 1 or 0)
	if DEPLOYABLES.Preview then rowsShown = 5 end
	DEP_FIT.Apply(frame, rowsShown)
	local backTop, backH = DEP_BackDims(rowsShown)
	back:SetDims("left:0; width:" .. DEPLOYABLES.Width .. "; top:" .. backTop .. "; height:" .. backH)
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
		if not DEPLOYABLES.Enabled then
			DEP_WF.RemoveAll()      -- Deployables turned off: no 3D circles or Restock "+"
			if DEP_TR ~= nil then DEP_TR.RemoveAll() end   -- and no range test ring
			if DEP_FB ~= nil then DEP_FB.ClearAll() end   -- and no Fortify bolts
		elseif DEP_WF.SyncAll ~= nil then
			DEP_WF.SyncAll()        -- not ready yet: still show friendly Restock Station "+"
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
				spawnKnown = (entry.created ~= nil),
				ability = entry.ability, health = 1,
				typeId = info.deployableTypeId, category = info.deployableCategory,
			}
			IBDEP_CACHE.Apply(key, DEPLOYABLES.List[key])
			DEPLOYABLES.Pending[key] = nil
			DEP_DBG.Row(key, DEPLOYABLES.List[key])
		elseif DEP_Now() - (entry.firstSeen or DEP_Now()) > 10000 then
			DEP_DBG.Entity("pending", entry.id, "dropped: game gave no name or type within 10 s")
			DEPLOYABLES.Pending[key] = nil
		end
		if DEPLOYABLES.Pending[key] ~= nil and entry.firstSeen == nil then
			entry.firstSeen = DEP_Now()
		end
	end
	for key, row in pairs(DEPLOYABLES.List) do
		if not DEP_UpdateRow(row) then
			if DEP_DBG.On() then
				DEP_DBG.Line("list remove key=" .. tostring(key) .. " name=" .. tostring(row.name) .. " -> gone, dead or estimated timer finished")
				DEP_DBG.seen["row|" .. tostring(key)] = nil
			end
			DEPLOYABLES.List[key] = nil
		else
			DEP_DBG.Row(key, row)
		end
	end
	IBDEP_CACHE.Tick()
	DEP_SendPlateTimers()
	IB_Deployables_Draw()
	DEP_WF.SyncAll()
	IBDEP_CACHE.Save()
	DEPLOYABLES.LastTick = DEP_Now()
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
	if row.overtime or row.infinite then duration = 0 end   -- overtime: the circle counts up
	-- live timers: send the moment it ends, so the circle matches the panel even if the clock differs
	if row.liveExpiry ~= nil and row.duration ~= nil and duration > 0 and not row.customDur then
		created = row.liveExpiry - duration * 1000
	end
	created = math.floor(created)
	duration = math.floor(duration * 10 + 0.5) / 10
	local sig = tostring(created) .. "|" .. tostring(duration)
	if DEPLOYABLES.SentTimers[key] ~= sig then
		DEPLOYABLES.SentTimers[key] = sig
		Component.GenerateEvent("IB_DEP_PLATE_TIMER", { id = tostring(key), created = created, duration = duration })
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
			Component.GenerateEvent("IB_DEP_PLATE_CLEAR", { id = tostring(key) })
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
	if DEP_WF ~= nil and DEP_WF.RemoveAll ~= nil then DEP_WF.RemoveAll() end
end

-- ---------------------------------------------------------------- reload cache
-- Keeps your active deployables across /reloadui.
-- While playing, the tracked deployables (id, name, start time, duration, end time)
-- are saved in the setting IBDepCache_v1, together with your character, the zone and
-- the game clock. After /reloadui the addon finds your deployables again and gives
-- each one back its saved start time, so the timers continue where they were.
-- The saved list is only used when it is from the same character and the same zone,
-- and the game clock has not gone backwards (System.GetClientTime keeps counting
-- through /reloadui but starts again when the game is restarted).
IBDEP_CACHE = {
	KEY = "IBDepCache_v1",
	RANGE = 55,          -- metres: the game removes deployables past about 50 m
	WAIT = 12000,        -- ms after loading to wait for saved deployables to show up again
	MAX_AGE = 1800000,   -- ms: a saved list older than 30 minutes is not used
	REFRESH = 5000,      -- ms: rewrite the saved list this often so its save time stays current
	Loaded = false,      -- saved list read once per UI load
	Saved = nil,         -- saved entries still waiting to be matched, key -> entry
	WaitUntil = nil,
	LastText = nil,      -- text last written, so unchanged lists are not saved again
	LastSave = nil,
}

function IBDEP_CACHE.CharId()
	if Player ~= nil and Player.GetCharacterId ~= nil then
		local id = Player.GetCharacterId()
		if id ~= nil then return tostring(id) end
	end
	return ""
end

function IBDEP_CACHE.ZoneId()
	if Game ~= nil and Game.GetZoneId ~= nil then
		local id = Game.GetZoneId()
		if id ~= nil then return tostring(id) end
	end
	return ""
end

-- Session marker: wall clock minus the game clock = when this game session started.
-- Only written down for information; the checks use character, zone and the game clock.
function IBDEP_CACHE.Session()
	if System == nil or System.GetLocalUnixTime == nil then return "" end
	local unix = tonumber(System.GetLocalUnixTime())
	if unix == nil then return "" end
	return string.format("%.0f", unix - DEP_Now() / 1000)
end

function IBDEP_CACHE.Clean(s)
	s = tostring(s or "")
	s = string.gsub(s, "[|\n\r]", " ")
	return s
end

function IBDEP_CACHE.Split(line)
	local f = {}
	for field in string.gmatch((line or "") .. "|", "([^|]*)|") do
		table.insert(f, field)
	end
	return f
end

function IBDEP_CACHE.ClearSaved()
	IBDEP_CACHE.Saved = nil
	IBDEP_CACHE.WaitUntil = nil
	if IBDEP_CACHE.LastText ~= "" then
		Component.SaveSetting(IBDEP_CACHE.KEY, nil)
		IBDEP_CACHE.LastText = ""
	end
	IBDEP_CACHE.LastBody = nil
end

-- Distance to a deployable in metres, or nil if it cannot be measured.
function IBDEP_CACHE.Distance(entityId)
	if DEP_WF ~= nil and DEP_WF.DistanceTo ~= nil then
		return DEP_WF.DistanceTo(entityId)
	end
	return nil
end

function IBDEP_CACHE.IsDead(entityId)
	local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(entityId) or nil
	return status ~= nil and status.state == "dead"
end

-- The live entity id for a saved key, from your active deployables or nearby things.
function IBDEP_CACHE.LiveId(key)
	if DEPLOYABLES.SeenIds[key] ~= nil then return DEPLOYABLES.SeenIds[key] end
	local row = DEPLOYABLES.List[key]
	if row ~= nil and row.id ~= nil then return row.id end
	if Player.GetActiveDeployables ~= nil then
		for _, rid in pairs(Player.GetActiveDeployables() or {}) do
			if tostring(rid) == key then return rid end
		end
	end
	if Game.GetAvailableTargets ~= nil then
		for _, rid in pairs(Game.GetAvailableTargets() or {}) do
			if tostring(rid) == key then return rid end
		end
	end
	return nil
end

-- true if the saved deployable is still there, alive and within RANGE.
-- Returns false if it is gone, and nil if it is not visible yet.
function IBDEP_CACHE.StillThere(key)
	local id = IBDEP_CACHE.LiveId(key)
	if id == nil then return nil end
	if IBDEP_CACHE.IsDead(id) then return false end
	if Game.GetTargetInfo(id) == nil and Game.IsTargetAvailable ~= nil and not Game.IsTargetAvailable(id) then
		return false
	end
	local dist = IBDEP_CACHE.Distance(id)
	if dist ~= nil and dist > IBDEP_CACHE.RANGE then return false end
	return true, id
end

-- Read the saved list once, and keep it only if it belongs to this character, zone and session.
function IBDEP_CACHE.Load()
	if IBDEP_CACHE.Loaded then return end
	IBDEP_CACHE.Loaded = true
	local text = Component.GetSetting(IBDEP_CACHE.KEY)
	if type(text) ~= "string" or text == "" then
		IBDEP_CACHE.LastText = ""
		return
	end
	IBDEP_CACHE.LastText = text
	local lines = {}
	for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
		if line ~= "" then table.insert(lines, line) end
	end
	local head = IBDEP_CACHE.Split(lines[1])
	-- header: IBDEP1|character|zone|savedAt|session
	local now = DEP_Now()
	local savedAt = tonumber(head[4])
	local ok = head[1] == "IBDEP1" and savedAt ~= nil
	if ok and (head[2] or "") ~= IBDEP_CACHE.CharId() then ok = false end
	if ok and (head[3] or "") ~= IBDEP_CACHE.ZoneId() then ok = false end
	-- game clock went backwards, or the saved list is very old: game restarted
	if ok and (now < savedAt or now - savedAt > IBDEP_CACHE.MAX_AGE) then ok = false end
	if not ok then
		IBDEP_CACHE.ClearSaved()
		return
	end
	local saved = {}
	local count = 0
	for i = 2, #lines do
		local f = IBDEP_CACHE.Split(lines[i])
		local start = tonumber(f[5])
		if f[1] ~= nil and f[1] ~= "" and start ~= nil and start <= now then
			saved[f[1]] = {
				id = f[1], name = f[2], typeName = f[3], ability = f[4],
				start = start, duration = tonumber(f[6]), liveEnd = tonumber(f[7]),
				liveDuration = tonumber(f[8]),
			}
			count = count + 1
		end
	end
	if count == 0 then
		IBDEP_CACHE.ClearSaved()
		return
	end
	IBDEP_CACHE.Saved = saved
	IBDEP_CACHE.WaitUntil = now + IBDEP_CACHE.WAIT
end

-- Give a tracked row back its saved start time.
function IBDEP_CACHE.Apply(key, row)
	local saved = IBDEP_CACHE.Saved
	if saved == nil or row == nil or row.id == nil or row.estimated then return end
	local skey = tostring(row.id)
	local entry = saved[skey] or saved[key]
	if entry == nil then return end
	saved[skey] = nil
	saved[key] = nil
	if IBDEP_CACHE.StillThere(skey) == false then return end
	-- Duration this deployable was counting down from before /reloadui.
	-- DEP_UpdateRow uses it when the game gives no live duration and no slider is set,
	-- so the green countdown continues instead of turning into a blue +elapsed count-up.
	if entry.duration ~= nil and entry.duration > 0 then
		row.savedDuration = entry.duration
	end
	-- a start time seen in this session (from placing it) is trusted over the saved one
	if not (row.spawnKnown and row.created ~= nil and row.created <= entry.start + 500) then
		row.created = entry.start
		row.spawnKnown = true
	end
	if (row.ability == nil or row.ability == "") and entry.ability ~= nil and entry.ability ~= "" then
		row.ability = entry.ability
	end
	-- the game's own end time from before the reload (a live report from the game replaces it)
	-- liveDuration 0 means the game gave no real duration; ignore such a saved live timer
	if entry.liveEnd ~= nil and entry.liveDuration ~= nil and entry.liveDuration > 0 and row.liveExpiry == nil then
		row.liveExpiry = entry.liveEnd
		row.liveDuration = entry.liveDuration
	end
end

-- Called every tick: match saved deployables that came back, and stop waiting after a while.
function IBDEP_CACHE.Tick()
	local saved = IBDEP_CACHE.Saved
	if saved == nil then return end
	for key, row in pairs(DEPLOYABLES.List) do
		IBDEP_CACHE.Apply(key, row)
	end
	local now = DEP_Now()
	local left = 0
	for key, entry in pairs(saved) do
		local there, id = IBDEP_CACHE.StillThere(key)
		if there == false then
			saved[key] = nil          -- dead, gone or too far away
		elseif there == true and DEPLOYABLES.List[key] == nil and DEPLOYABLES.Pending[key] == nil then
			DEP_Queue(id)             -- still there but not picked up yet: track it again
			left = left + 1
		else
			left = left + 1
		end
	end
	if left == 0 or now >= (IBDEP_CACHE.WaitUntil or 0) then
		IBDEP_CACHE.Saved = nil
		IBDEP_CACHE.WaitUntil = nil
	end
end

-- Save the tracked deployables (only when something changed, or every few seconds).
function IBDEP_CACHE.Save()
	if not IBDEP_CACHE.Loaded then return end
	local now = DEP_Now()
	local rows = {}
	local keys = {}
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil and not row.estimated then table.insert(keys, key) end
	end
	table.sort(keys)
	for _, key in ipairs(keys) do
		local row = DEPLOYABLES.List[key]
		local dist = IBDEP_CACHE.Distance(row.id)
		local known = row.spawnKnown and row.created ~= nil
		local liveStart = nil
		if row.liveExpiry ~= nil and row.liveDuration ~= nil and row.liveDuration > 0 then
			liveStart = row.liveExpiry - row.liveDuration * 1000
		end
		if (dist == nil or dist <= IBDEP_CACHE.RANGE) and (known or liveStart ~= nil) and not IBDEP_CACHE.IsDead(row.id) then
			local start = known and row.created or liveStart
			-- overtime stretches row.duration to the elapsed time; save the real duration instead
			local saveDur = row.duration
			if row.overtime and row.baseDuration ~= nil then saveDur = row.baseDuration end
			-- never save 0 as a duration; keep the duration restored for this deployable instead
			if (saveDur == nil or saveDur <= 0) and row.savedDuration ~= nil and row.savedDuration > 0 and not row.infinite then
				saveDur = row.savedDuration
			end
			if saveDur ~= nil and saveDur <= 0 then saveDur = nil end
			table.insert(rows, table.concat({
				IBDEP_CACHE.Clean(row.id), IBDEP_CACHE.Clean(row.name), IBDEP_CACHE.Clean(row.typeName),
				IBDEP_CACHE.Clean(row.ability), string.format("%.0f", start),
				saveDur ~= nil and string.format("%.1f", saveDur) or "",
				(row.liveExpiry ~= nil and row.liveDuration ~= nil and row.liveDuration > 0) and string.format("%.0f", row.liveExpiry) or "",
				(row.liveDuration ~= nil and row.liveDuration > 0) and string.format("%.1f", row.liveDuration) or "",
			}, "|"))
		end
	end
	-- saved deployables still waiting to show up again are kept
	if IBDEP_CACHE.Saved ~= nil then
		local waiting = {}
		for key in pairs(IBDEP_CACHE.Saved) do table.insert(waiting, key) end
		table.sort(waiting)
		for _, key in ipairs(waiting) do
			local entry = IBDEP_CACHE.Saved[key]
			if DEPLOYABLES.List[key] == nil and IBDEP_CACHE.StillThere(key) ~= false then
				table.insert(rows, table.concat({
					IBDEP_CACHE.Clean(entry.id), IBDEP_CACHE.Clean(entry.name), IBDEP_CACHE.Clean(entry.typeName),
					IBDEP_CACHE.Clean(entry.ability), string.format("%.0f", entry.start),
					entry.duration ~= nil and string.format("%.1f", entry.duration) or "",
					(entry.liveEnd ~= nil and entry.liveDuration ~= nil and entry.liveDuration > 0) and string.format("%.0f", entry.liveEnd) or "",
					(entry.liveDuration ~= nil and entry.liveDuration > 0) and string.format("%.1f", entry.liveDuration) or "",
				}, "|"))
			end
		end
	end
	if #rows == 0 then
		IBDEP_CACHE.ClearSaved()
		return
	end
	local body = table.concat(rows, "\n")
	if IBDEP_CACHE.LastBody == body and IBDEP_CACHE.LastSave ~= nil and now - IBDEP_CACHE.LastSave < IBDEP_CACHE.REFRESH then
		return
	end
	local text = table.concat({
		"IBDEP1", IBDEP_CACHE.CharId(), IBDEP_CACHE.ZoneId(), string.format("%.0f", now), IBDEP_CACHE.Session(),
	}, "|") .. "\n" .. body
	IBDEP_CACHE.LastBody = body
	IBDEP_CACHE.LastSave = now
	if text ~= IBDEP_CACHE.LastText then
		Component.SaveSetting(IBDEP_CACHE.KEY, text)
		IBDEP_CACHE.LastText = text
	end
end

-- ---------------------------------------------------------------- debug logging
-- General > Debug > "Debug logging" (off by default). When on, writes one line to
-- console.log for each deployable event the addon gets: roster updates, new nearby
-- entities, ability uses, deployables added to the list, and deployables removed.
-- Each line shows the exact name, type, type id, category, owner, source ability,
-- timer and health the game reports, and whether the addon tracked it or skipped it.
-- Lines are only written when something is new or changes, never every tick.
-- When the option is off nothing is written and no entity info is read for logging.
DEP_DBG = { seen = {} }

function DEP_DBG.On()
	return DEPLOYABLES.Debug == true and log ~= nil
end

local function DEP_DBG_Val(v)
	if v == nil then return "nil" end
	return tostring(v)
end

-- Text with the fields the game gives for one entity.
function DEP_DBG.Describe(entityId)
	local info = Game.GetTargetInfo ~= nil and Game.GetTargetInfo(entityId) or nil
	local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(entityId) or nil
	local vitals = Game.GetTargetVitals ~= nil and Game.GetTargetVitals(entityId) or nil
	local parts = { "id=" .. DEP_DBG_Val(entityId) }
	if info == nil then
		table.insert(parts, "info=nil")
	else
		table.insert(parts, "name=" .. DEP_DBG_Val(info.name))
		table.insert(parts, "type=" .. DEP_DBG_Val(info.type))
		table.insert(parts, "depType=" .. DEP_DBG_Val(info.deployableType))
		table.insert(parts, "typeId=" .. DEP_DBG_Val(info.deployableTypeId))
		table.insert(parts, "category=" .. DEP_DBG_Val(info.deployableCategory))
		table.insert(parts, "owner=" .. DEP_DBG_Val(info.ownerId))
		local mine = "unknown"
		if info.ownerId ~= nil and DEPLOYABLES.PlayerId ~= nil then
			mine = DEP_SameId(info.ownerId, DEPLOYABLES.PlayerId) and "yes" or "no"
		end
		table.insert(parts, "mine=" .. mine)
		table.insert(parts, "hostile=" .. DEP_DBG_Val(info.hostile))
		table.insert(parts, "sourceAbility=" .. DEP_DBG_Val(info.sourceAbilityId))
	end
	if status ~= nil then
		table.insert(parts, "state=" .. DEP_DBG_Val(status.state))
		table.insert(parts, "durTotal=" .. DEP_DBG_Val(status.state_dur_total))
		table.insert(parts, "durLeft=" .. DEP_DBG_Val(status.state_dur_remaining))
		if status.max_duration ~= nil then table.insert(parts, "maxDuration=" .. tostring(status.max_duration)) end
		if status.expires ~= nil then table.insert(parts, "expires=" .. tostring(status.expires)) end
	end
	if vitals ~= nil then
		table.insert(parts, "healthPct=" .. DEP_DBG_Val(vitals.health_pct))
		local hp = vitals.Health or vitals.health
		local maxhp = vitals.MaxHealth or vitals.maxHealth or vitals.max_health
		if hp ~= nil or maxhp ~= nil then
			table.insert(parts, "health=" .. DEP_DBG_Val(hp) .. "/" .. DEP_DBG_Val(maxhp))
		end
	end
	return table.concat(parts, " ")
end

function DEP_DBG.Line(text)
	if not DEP_DBG.On() then return end
	log("[InfobucketDeployables debug] " .. text)
end

-- Log an entity once per event kind, and again only when its reported fields change.
function DEP_DBG.Entity(kind, entityId, verdict)
	if not DEP_DBG.On() or entityId == nil then return end
	local desc = DEP_DBG.Describe(entityId)
	local key = kind .. "|" .. tostring(entityId)
	local sig = desc .. "|" .. tostring(verdict)
	if DEP_DBG.seen[key] == sig then return end
	DEP_DBG.seen[key] = sig
	log("[InfobucketDeployables debug] " .. kind .. " " .. desc .. " -> " .. tostring(verdict))
end

function DEP_DBG.Forget(entityId)
	if entityId == nil then return end
	local suffix = "|" .. tostring(entityId)
	for key in pairs(DEP_DBG.seen) do
		if string.sub(key, -string.len(suffix)) == suffix then DEP_DBG.seen[key] = nil end
	end
end

function DEP_DBG.Ability(ability, name, verdict)
	if not DEP_DBG.On() then return end
	log("[InfobucketDeployables debug] ability used id=" .. tostring(ability) .. " name=" .. tostring(name) .. " -> " .. tostring(verdict))
end

-- Log a tracked row when it is added, and again when its name, duration or timer source changes.
function DEP_DBG.Row(key, row)
	if not DEP_DBG.On() or row == nil then return end
	local verdict = "tracked"
	if row.duration == nil then verdict = "tracked, no duration known (counts up)" end
	local desc = "key=" .. tostring(key) .. " name=" .. tostring(row.name) .. " depType=" .. tostring(row.typeName)
		.. " typeId=" .. tostring(row.typeId) .. " category=" .. tostring(row.category) .. " ability=" .. tostring(row.ability)
		.. " duration=" .. tostring(row.duration) .. " liveDuration=" .. tostring(row.liveDuration)
		.. " health=" .. tostring(row.health) .. (row.estimated and " estimated=yes" or "")
	local skey = "row|" .. tostring(key)
	local sig = desc .. "|" .. verdict
	if DEP_DBG.seen[skey] == sig then return end
	local first = DEP_DBG.seen[skey] == nil
	DEP_DBG.seen[skey] = sig
	log("[InfobucketDeployables debug] " .. (first and "list add " or "list change ") .. desc .. " -> " .. verdict)
end

-- ---------------------------------------------------------------- events (called from InfoBucket handlers)

function IB_Deployables_OnLoad()
	DEP_DUR.MigrateLearned()   -- move durations learned by the previous build into the slider settings
	InterfaceOptions.SetCallbackFunc(function(id, val)
		if id == "__LOADED" then
			DEP_OptionsLoaded = true
			DEP_UpdateListEditorBox()
			DEP_OnPlateSyncReq()
			IB_Deployables_Draw()
		elseif id == "__DISPLAY" then
			IB_Deployables_SetPreview(val == true)
		else
			IB_Deployables_HandleOption(id, val)
		end
	end, "Infobucket Deployables")
	InterfaceOptions.AddMovableFrame({ frame = Component.GetFrame("DeployablesInfo"), label = "Deployables", scalable = true })
	DEP_RestoreFrameScale(Component.GetFrame("DeployablesInfo"), "FrameScale:DeployablesInfo")
	DEP_RequestMigration()
	local f = Component.GetFrame("DeployablesInfo")
	if f ~= nil then f:Show(false) end
	DEP_StartTimer()
end

function IB_Deployables_OnPlayerReady()
	if Player.IsReady ~= nil and not Player.IsReady() then return end
	DEPLOYABLES.Ready = true
	DEPLOYABLES.PlayerId = Player.GetTargetId()
	if DEP_TR ~= nil then DEP_TR.SyncAll() end   -- range test ring: attach to the (new) player right away
	IBDEP_CACHE.Load()
	DEP_ReadRoster()
	DEP_StartTimer()
end

function IB_Deployables_OnRoster(args)
	if args == nil or args.entityId == nil then return end
	local key = tostring(args.entityId)
	if args.tracking then
		if DEPLOYABLES.Ready then
			DEP_Queue(args.entityId, DEP_Now())
			DEP_DBG.Entity("roster add", args.entityId, "queued (your deployable roster)")
		else
			DEP_DBG.Entity("roster add", args.entityId, "skipped: player not ready yet")
		end
	else
		DEP_DBG.Entity("roster remove", args.entityId, (DEPLOYABLES.List[key] ~= nil or DEPLOYABLES.Pending[key] ~= nil) and "removed from list" or "was not tracked")
		DEPLOYABLES.Pending[key] = nil
		DEPLOYABLES.List[key] = nil
		DEP_DBG.Forget(args.entityId)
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
		local info = DEP_Check(args.entityId, DEPLOYABLES.Seen[key] or nil)
		if DEP_DBG.On() then
			local verdict
			if info == nil then
				verdict = "skipped: no info, or not a deployable/turret"
			elseif DEPLOYABLES.List[key] ~= nil or DEPLOYABLES.Pending[key] ~= nil then
				verdict = "queued"
			elseif info.ownerId ~= nil then
				verdict = "skipped: owned by someone else"
			else
				verdict = "not queued yet: no owner info, waits for a matching ability use"
			end
			DEP_DBG.Entity("entity available (event type " .. tostring(args.type) .. ")", args.entityId, verdict)
		end
	elseif DEP_DBG.On() and args ~= nil and args.entityId ~= nil then
		DEP_DBG.Entity("entity available (event type " .. tostring(args.type) .. ")", args.entityId,
			DEPLOYABLES.Ready and "skipped: event type is not deployable/turret" or "skipped: player not ready yet")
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
	if not DEPLOYABLES.Ready or args == nil or args.id == nil or not DEPLOYABLES.Enabled then
		if args ~= nil then DEP_DBG.Ability(args.id, nil, "skipped: player not ready or deployables turned off") end
		return
	end
	if DEP_FB ~= nil then DEP_FB.OnAbilityUsed(args) end   -- Fortify: stamp the buff timer on your deployables in range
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
	if expected == nil and (name == nil or name == "") then
		DEP_DBG.Ability(ability, name, "skipped: ability name not known")
		return
	end
	if expected == nil and not (DEP_Contains(name, "turret") or DEP_Contains(name, "station") or DEP_Contains(name, "deploy") or DEP_Contains(name, "shield") or DEP_Contains(name, "wall") or DEP_Contains(name, "pod") or DEP_Contains(name, "healing generator")) then
		DEP_DBG.Ability(ability, name, "skipped: not a known deployable ability name")
		return
	end
	table.insert(DEPLOYABLES.Casts, {
		time = now, ability = ability, typeId = expected ~= nil and expected.typeId or nil,
		name = (expected ~= nil and expected.name) or name, multi = multi,
	})
	DEP_DBG.Ability(ability, (expected ~= nil and expected.name) or name, "cast recorded")
end

function IB_Deployables_OnZoneChange()
	DEP_Clear()
	IBDEP_CACHE.ClearSaved()   -- deployables do not carry over to another zone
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
	local frame = Component.GetFrame("DeployablesInfo")
	if frame ~= nil then
		DEP_FIT.EditorBox(frame)
	end
	IB_Deployables_Draw()
end

-- ---------------------------------------------------------------- options

InterfaceOptions.StartGroup({subtab = {"General"}, id = "DEP_Enabled", label = "Enable Deployables", checkbox = true, default = true})
InterfaceOptions.StopGroup({subtab = {"General"}})

InterfaceOptions.StartGroup({subtab = {"General"}, label = "Deployables list"})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ShowList", label = "Show Deployables list", default = true, tooltip = "Shows the Deployables list on the HUD. The 3D timers above your deployables keep working when it is off."})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ShowHealth", label = "Show health bar", default = true})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ShowTimer", label = "Show timer", default = true})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ShowTimerBar", label = "Show timer bar", default = true})
InterfaceOptions.AddChoiceMenu({subtab = {"General"}, id = "DEP_GrowDirection", label = "Grow direction", default = "up", tooltip = "Up: the list grows upward from the bottom of the box. Down: the list grows downward from the top of the box."})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GrowDirection", val = "down", label = "Down"})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GrowDirection", val = "up", label = "Up"})
InterfaceOptions.AddSlider({subtab = {"General"}, id = "DEP_Width", label = "Width", default = 260, min = 180, max = 360, inc = 10})
InterfaceOptions.AddSlider({subtab = {"General"}, id = "DEP_MaxRows", label = "Max rows", default = 8, min = 3, max = 12, inc = 1})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ResetPos", label = "Reset position and scale", default = false, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"General"}})

InterfaceOptions.StartGroup({subtab = {"General"}, label = "Time bar colors"})
if InterfaceOptions.AddColorPicker then
	InterfaceOptions.AddColorPicker({subtab = {"General"}, id = "DEP_TimeBarColor", label = "Time bar color", default = {tint = "B8B8B8", alpha = 1},
		tooltip = "Colour of the time bar under the health bar while more than 50% of the deployable's time is left. The Alpha slider makes it see-through."})
	InterfaceOptions.AddColorPicker({subtab = {"General"}, id = "DEP_TimeBarWarnColor", label = "Time bar warning color", default = {tint = "FFDD00", alpha = 1},
		tooltip = "Colour of the time bar when 20% to 50% of the deployable's time is left."})
	InterfaceOptions.AddColorPicker({subtab = {"General"}, id = "DEP_TimeBarLowColor", label = "Time bar low color", default = {tint = "FF3333", alpha = 1},
		tooltip = "Colour of the time bar when less than 20% of the deployable's time is left."})
end
InterfaceOptions.StopGroup({subtab = {"General"}})

InterfaceOptions.StartGroup({subtab = {"3D Timers"}, label = "3D Timers"})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_Circles", label = "Show nameplate timer circles", default = true, tooltip = "Show a small circle with the time left above your deployables' nameplates in the world."})
InterfaceOptions.AddChoiceMenu({subtab = {"3D Timers"}, id = "DEP_CircleStyle", label = "Timer circle style", default = "both", tooltip = "Both: the outer ring drains during the first half of the time, then the inner ring drains during the second half. Draining Ring: only the ring that empties as time runs out. Solid Ring: only the full ring, which changes colour."})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "both", label = "Both"})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "drain", label = "Draining ring"})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "solid", label = "Solid ring"})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_HideNames", label = "Hide deployable names", default = true, tooltip = "Hide the normal nameplate (name and health bar) of deployables that show a 3D timer circle or Restock + in the world, so the name does not overlap it."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_Range3D", label = "3D UI max range", default = 50, min = 10, max = 200, inc = 5, suffix = " m", tooltip = "Hide the 3D timer circles and Restock + when you are farther than this from the deployable. They come back when you walk closer."})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_TiltCamera", label = "Tilt 3D timers with camera", default = false, tooltip = "Off: the 3D timer circles and Restock + stay upright. On: they tilt to face the camera when you look up or down."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_TimerHeight", label = "3D timer height", default = 0.6, min = 0.6, max = 6.0, inc = 0.1, suffix = " m", tooltip = "How high the 3D timer circle floats above your deployables. 0.6 m is the original height; raise it to move the timer circle up. The station + and the Deployables list are not affected. Changes show right away."})
InterfaceOptions.StopGroup({subtab = {"3D Timers"}})
-- 3D Indicator: the big overhead "+" above Restock / Health / Supply Stations.
InterfaceOptions.StartGroup({subtab = {"3D Indicators"}, label = "Stations"})
InterfaceOptions.AddCheckBox({subtab = {"3D Indicators"}, id = "DEP_ShowPlus", label = "Show station +", default = true, tooltip = "Show the big overhead + above Restock Stations, Engineer Deployable Health Stations and Supply Stations. Turn it off to hide the +. The timer circles and the Deployables list are not affected."})
InterfaceOptions.StopGroup({subtab = {"3D Indicators"}})
-- Healing Generator: overhead green circle with a white knife, plus the spinning ground ribbon ring.
InterfaceOptions.StartGroup({subtab = {"3D Indicators"}, label = "Healing Generator"})
InterfaceOptions.AddCheckBox({subtab = {"3D Indicators"}, id = "DEP_ShowHealingIcon", label = "Show Healing Generator icon", default = true, tooltip = "Show a green circle with a white knife above nearby friendly Healing Generators (yours and other players'), placed like the station +. Turn it off to hide the icon. The timer circle and the ground ring are not affected."})
InterfaceOptions.AddCheckBox({subtab = {"3D Indicators"}, id = "DEP_HealingRing", label = "Show range ring", default = false, tooltip = "Draw the spinning ring on the ground around your Healing Generator, with green + and white knife icons. The ring size follows the live scaled Range of your equipped Healing Generator (5.00 m Tier 1 until that is known). Turn it off to hide the ring. Restock and Supply Stations do not get this ring."})
InterfaceOptions.AddSlider({subtab = {"3D Indicators"}, id = "DEP_HealingRingThickness", label = "Ring thickness", default = 0.40, min = 0.10, max = 2.00, inc = 0.05, format = "%0.2f", suffix = " m", tooltip = "Height of the Healing Generator ring band, in meters (0.10 to 2.00). Default 0.40 m. Changes show right away."})
InterfaceOptions.AddSlider({subtab = {"3D Indicators"}, id = "DEP_HealingRingOffset", label = "Ground offset", default = 0, min = -1, max = 5, inc = 0.1, format = "%0.1f", suffix = " m", tooltip = "Moves the Healing Generator ring up or down from its current height, in meters (-1.00 to 5.00). 0.00 m is the current height. Changes show right away."})
InterfaceOptions.StopGroup({subtab = {"3D Indicators"}})
-- Fortify Buff: one blue range test ring on the ground around the player,
-- to check how far Fortify reaches, plus the Fortify bolt + countdown on your deployables inside it. Off by default.
InterfaceOptions.StartGroup({subtab = {"3D Indicators"}, label = "Fortify Buff"})
InterfaceOptions.AddCheckBox({subtab = {"3D Indicators"}, id = "DEP_RangeTestRing", label = "Show range ring", default = false, tooltip = "Draw one blue ring on the ground around you. The ring shows how far the Fortify radius reaches from you, so you can see which deployables are inside it and check if Fortify would reach them. Off by default."})
InterfaceOptions.AddSlider({subtab = {"3D Indicators"}, id = "DEP_TestRingRadius", label = "Fortify radius", default = 10.5, min = 1, max = 20, inc = 0.5, format = "%0.1f", suffix = " m", tooltip = "Size of the blue range test ring, from you to the ring, in meters (1 to 20). Changes show right away."})
InterfaceOptions.StopGroup({subtab = {"3D Indicators"}})
-- Deployable Shield: the health bar under the 3D timer circle of your Deployable Shields.
InterfaceOptions.StartGroup({subtab = {"3D Indicators"}, label = "Deployable Shield"})
InterfaceOptions.AddCheckBox({subtab = {"3D Indicators"}, id = "DEP_ShieldHealthBar", label = "Show shield health bar", default = true, tooltip = "Show a health bar under the 3D timer circle of your Deployable Shields. Turn it off to hide the health bar. The timer circle and the Fortify bolt are not affected. Changes show right away."})
InterfaceOptions.StopGroup({subtab = {"3D Indicators"}})
-- Durations: one slider per deployable type, starting at the known stock duration.
InterfaceOptions.StartGroup({subtab = {"Durations"}, label = "Durations"})
for _, t in ipairs(DEP_DUR.types) do
	local tip
	if t.zeroInfinite then
		tip = "0s = infinite (no countdown). Move the slider up to set a countdown; the stock duration is " .. t.stock .. "s."
	elseif t.stock ~= nil then
		tip = "Default " .. t.stock .. "s (stock). At the default or 0s, the game's own duration is used when known. Any other value sets the countdown."
	else
		tip = "Default 0s = Auto: the game's own duration is used when the game reports one. Move the slider up to set the countdown."
	end
	InterfaceOptions.AddSlider({subtab = {"Durations"}, id = t.id, label = t.label, default = DEP_DUR.Default(t), min = 0, max = DEP_DUR.max, inc = t.inc, suffix = "s",
		tooltip = tip})
end
-- Reset "button" (made from a tick box, because this client has no option buttons)
InterfaceOptions.AddCheckBox({subtab = {"Durations"}, id = "DEP_DurReset", label = "Reset durations to default", default = false,
	tooltip = "Tick this box to set every duration slider back to its stock default (Auto). Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Durations"}})

-- Debug: off by default. Writes deployable events to console.log only while ticked.
InterfaceOptions.StartGroup({subtab = {"General"}, label = "Debug"})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_Debug", label = "Debug logging", default = false, tooltip = "Write each deployable the addon sees to console.log: name, type id, category, owner, timer and health, and whether it was tracked or skipped. Off by default."})
InterfaceOptions.StopGroup({subtab = {"General"}})

-- Re-time every tracked deployable now and redraw the HUD list, the nameplate
-- circles and the 3D world timers.
function DEP_DUR.Refresh()
	for key, row in pairs(DEPLOYABLES.List) do
		DEP_UpdateRow(row)
	end
	DEP_SendAllPlateTimers()
	if DEP_WF ~= nil and DEP_WF.SyncAll ~= nil then DEP_WF.SyncAll() end
	IB_Deployables_Draw()
end

-- Reset Durations to Default: all sliders back to their stock default (Auto), saved values cleared.
-- This client has no way to move the slider handles on screen, so they show the
-- old value until the options are opened again, but the new value is used right away.
function DEP_DUR.Reset()
	for _, t in ipairs(DEP_DUR.types) do
		DEP_DUR.custom[t.id] = DEP_DUR.Default(t)
		Component.SaveSetting("Option-slider:" .. t.id, nil)
		DEP_DUR.ClearLegacyLearned(t)
	end
	DEP_DUR.Refresh()
end

-- ---------------------------------------------------------------- learned durations
-- If a deployable stays alive longer than its current duration, the extra seconds
-- are added: while it is alive the row goes into "overtime" (counts up), and when it
-- is gone the longer lifetime is written into that deployable's Durations slider
-- setting, so the next one starts with that duration and the slider shows it after
-- /reloadui. The slider setting is the only stored value, so moving the slider by
-- hand (even lower) always sticks.
-- lib_InterfaceOptions saves slider values as "Option-slider:<id>" and reads them
-- once, when the component loads. It has no function to change a slider on screen.
function DEP_DUR.TypeFor(name, typeName)
	for _, t in ipairs(DEP_DUR.types) do
		for _, k in ipairs(t.keys) do
			if DEP_Contains(name, k) or DEP_Contains(typeName, k) then return t end
		end
	end
	return nil
end

function DEP_DUR.SliderKey(t)
	return "Option-slider:" .. t.id
end

function DEP_DUR.LegacyKey(t)
	return "DEP_Learned_" .. t.id
end

function DEP_DUR.ClearLegacyLearned(t)
	Component.SaveSetting(DEP_DUR.LegacyKey(t), nil)
end

-- Write a learned duration into the slider's own saved setting and use it right away.
function DEP_DUR.SetSlider(t, seconds)
	DEP_DUR.custom[t.id] = seconds
	if seconds == DEP_DUR.Default(t) then
		Component.SaveSetting(DEP_DUR.SliderKey(t), nil)   -- same as the default: nothing to save
	else
		Component.SaveSetting(DEP_DUR.SliderKey(t), seconds)
	end
end

-- Previous build saved learned durations as "DEP_Learned_<id>". Move them into the
-- slider setting, unless the slider was set by hand. Called from ON_COMPONENT_LOAD,
-- before lib_InterfaceOptions reads the saved slider values (0.05 s after load).
function DEP_DUR.MigrateLearned()
	for _, t in ipairs(DEP_DUR.types) do
		local saved = Component.GetSetting(DEP_DUR.LegacyKey(t))
		local n = tonumber(saved)
		if n ~= nil then
			n = math.min(DEP_DUR.max, math.ceil(n))
			-- read into a local first: when nothing is saved, Component.GetSetting returns
			-- no value at all, and tonumber() with no argument stops the addon with an error
			local sliderRaw = Component.GetSetting(DEP_DUR.SliderKey(t))
			local sliderSaved = nil
			if sliderRaw ~= nil then sliderSaved = tonumber(sliderRaw) end
			local manual = sliderSaved ~= nil and sliderSaved > 0 and sliderSaved ~= DEP_DUR.Default(t)
			if not manual and n > DEP_DUR.Default(t) then
				DEP_DUR.SetSlider(t, n)
			end
			DEP_DUR.ClearLegacyLearned(t)
		end
	end
end

-- Still alive past its duration: extend the row so it keeps counting instead of sitting at 0.
function DEP_DUR.Overtime(row, now)
	if row.estimated or row.id == nil then return end
	if not row.spawnKnown or row.created == nil then return end
	local start = row.created
	-- live timers are counted from their own end time, unless a custom slider value drives them
	if row.liveExpiry ~= nil and row.liveDuration ~= nil and not row.customDur then
		start = row.liveExpiry - row.liveDuration * 1000
	end
	local elapsed = (now - start) / 1000
	if elapsed < 0 or elapsed > 3600 then return end   -- bogus clock / timestamp jump
	local d = row.duration
	if d ~= nil and d > 0 and elapsed > d then
		if not row.overtime then
			row.overtime = true
			row.baseDuration = d
		end
		row.duration = math.min(DEP_DUR.max, math.max(d, elapsed))
		row.remaining = 0
		row.overElapsed = elapsed
	end
end

-- The deployable is gone. killed = true when the game reported it dead.
function DEP_DUR.OnGone(row, killed)
	if row.estimated or row.id == nil or row.learnedDone then return end
	row.learnedDone = true
	if not row.spawnKnown or row.created == nil or not row.seenAlive then return end
	local t = DEP_DUR.TypeFor(row.name, row.typeName)
	if t == nil or row.infinite then return end   -- infinite (Heavy Turret at 0): nothing to learn
	local elapsed = row.elapsed
	if row.overElapsed ~= nil then elapsed = row.overElapsed end
	if elapsed == nil or elapsed < 5 or elapsed > 3600 then return end
	local observed = math.ceil(elapsed - 0.05)   -- whole seconds, rounded up
	if observed > DEP_DUR.max then observed = DEP_DUR.max end

	local current = row.baseDuration or row.duration
	local learn = false
	if row.overtime and current ~= nil and elapsed > current then
		learn = true    -- outlived its duration: elapsed is a safe lower bound, even if killed afterwards
	elseif (row.duration == nil or row.duration <= 0) and not killed and (row.health == nil or row.health > 0) then
		learn = true    -- unknown duration (e.g. Rocket Turret on Auto): learn only if it was not destroyed
	end
	if not learn then return end

	-- compare with the duration this deployable was using (stock, live, slider or earlier learned)
	local known = current or 0
	local slider = DEP_DUR.custom[t.id]
	if slider ~= nil and slider > known then known = slider end
	if observed > known and observed > DEP_DUR.Default(t) then
		DEP_DUR.SetSlider(t, observed)
	end
end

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
		if DEP_OnPlateSyncReq ~= nil then DEP_OnPlateSyncReq() end
	elseif id == "DEP_Debug" then
		local on = DEP_Bool(val, false)
		if on ~= (DEPLOYABLES.Debug == true) then
			DEPLOYABLES.Debug = on
			DEP_DBG.seen = {}
			if on then
				DEP_DBG.Line("debug logging on")
				-- snapshot of the game's own deployable roster (the same list the stock deployable bar uses)
				if Player.GetActiveDeployables ~= nil then
					local roster = Player.GetActiveDeployables() or {}
					local n = 0
					for _, id in pairs(roster) do
						n = n + 1
						local key = tostring(id)
						local state = "not in the addon list"
						if DEPLOYABLES.List[key] ~= nil then state = "in the addon list"
						elseif DEPLOYABLES.Pending[key] ~= nil then state = "waiting for its name" end
						DEP_DBG.Line("game roster " .. DEP_DBG.Describe(id) .. " -> " .. state)
					end
					if n == 0 then DEP_DBG.Line("game roster is empty") end
				end
				for key, row in pairs(DEPLOYABLES.List) do DEP_DBG.Row(key, row) end
			end
		end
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
		Component.GenerateEvent("IB_DEP_PLATE_OPT", { circles = tostring(DEPLOYABLES.Circles) })
	elseif id == "DEP_CircleStyle" then
		if val ~= "drain" and val ~= "solid" then val = "both" end
		DEPLOYABLES.CircleStyle = val
		Component.GenerateEvent("IB_DEP_PLATE_OPT", { style = val })
	elseif id == "DEP_HideNames" then
		DEPLOYABLES.HideNames = DEP_Bool(val, true)
		Component.GenerateEvent("IB_DEP_PLATE_OPT", { hideNames = tostring(DEPLOYABLES.HideNames) })
	elseif id == "DEP_Range3D" then
		DEPLOYABLES.Range3D = math.max(10, math.min(200, tonumber(val) or 50))
		DEP_WF.ApplyRangeAll()
	elseif id == "DEP_TiltCamera" then
		DEPLOYABLES.TiltCamera = DEP_Bool(val, false)
		DEP_WF.ApplyTiltAll()
	elseif id == "DEP_TimerHeight" then
		DEPLOYABLES.TimerHeight = DEP_WF.ClampPlusHeight(val)
		DEP_WF.ApplyPlusHeightAll()
	elseif id == "DEP_ShieldHealthBar" then
		DEPLOYABLES.ShieldHealthBar = DEP_Bool(val, true)
		if DEP_WF ~= nil and DEP_WF.SyncAll ~= nil then DEP_WF.SyncAll() end   -- hide / show the shield health bars right away
	elseif id == "DEP_ShowPlus" then
		DEPLOYABLES.ShowPlus = DEP_Bool(val, true)
		if DEP_WF.SyncAll ~= nil then DEP_WF.SyncAll() end
	elseif id == "DEP_ShowHealingIcon" then
		DEPLOYABLES.ShowHealingIcon = DEP_Bool(val, true)
		if DEP_WF.SyncAll ~= nil then DEP_WF.SyncAll() end
	elseif id == "DEP_HealingRing" then
		DEPLOYABLES.HealingRing = DEP_Bool(val, false)
		if DEP_HG ~= nil then DEP_HG.SyncAll() end
	elseif id == "DEP_HealingRingThickness" then
		DEPLOYABLES.HealingRingThickness = math.max(0.10, math.min(2.00, tonumber(val) or 0.40))
		if DEP_HG ~= nil then DEP_HG.ApplyAll() end
	elseif id == "DEP_HealingRingOffset" then
		DEPLOYABLES.HealingRingOffset = DEP_HG.ClampOffset(val)
		if DEP_HG ~= nil then DEP_HG.ApplyAll() end
	elseif id == "DEP_RangeTestRing" then
		DEPLOYABLES.RangeTestRing = DEP_Bool(val, false)
		if DEP_TR ~= nil then DEP_TR.SyncAll() end   -- on: make the rings now; off: remove them all
	elseif id == "DEP_TestRingRadius" then
		DEPLOYABLES.TestRingRadius = DEP_TR.ClampRadius(val)
		if DEP_TR ~= nil then DEP_TR.ApplyAll() end  -- resize the rings right away, no /reloadui needed
	elseif id == "DEP_GrowDirection" then
		DEPLOYABLES.GrowUp = (val ~= "down")
		IB_Deployables_Draw()
	elseif id == "DEP_Width" then
		DEPLOYABLES.Width = math.max(180, math.min(360, tonumber(val) or 260))
	elseif id == "DEP_MaxRows" then
		DEPLOYABLES.MaxRows = math.max(3, math.min(12, math.floor(tonumber(val) or 8)))
	elseif id == "DEP_ResetPos" then
		-- ignore the saved value the options send when they load
		if DEP_OptionsLoaded then
			Component.PostMessage(Component.GetInfo() .. ":_Liaison", "ApplyDefaults", "")
		end
	elseif DEP_DUR.Option(id, val) then
		-- Durations subtab (sliders and Reset Durations to Default)
	else
		return false
	end
	IB_Deployables_Draw()
	return true
end

function IB_Deployables_OnExitZone()
	DEP_Clear()
	IBDEP_CACHE.ClearSaved()
end

function DEP_OnPlateSyncReq()
	Component.GenerateEvent("IB_DEP_PLATE_OPT", {
		enabled = tostring(DEPLOYABLES.Enabled ~= false),
		circles = tostring(DEPLOYABLES.Circles ~= false),
		style = tostring(DEPLOYABLES.CircleStyle or "both"),
		hideNames = tostring(DEPLOYABLES.HideNames ~= false),
	})
	DEP_SendAllPlateTimers()
end

-- One-time settings migration from legacy core InfoBucket (infobucket.json)
local DEP_MIGRATE_OPT_IDS = {
	["option-checkbox:dep_enabled"] = "DEP_Enabled",
	["option-checkbox:dep_showlist"] = "DEP_ShowList",
	["option-checkbox:dep_showhealth"] = "DEP_ShowHealth",
	["option-checkbox:dep_showtimer"] = "DEP_ShowTimer",
	["option-checkbox:dep_showtimerbar"] = "DEP_ShowTimerBar",
	["option-colorpicker:dep_timebarcolor"] = "DEP_TimeBarColor",
	["option-colorpicker:dep_timebarwarncolor"] = "DEP_TimeBarWarnColor",
	["option-colorpicker:dep_timebarlowcolor"] = "DEP_TimeBarLowColor",
	["option-checkbox:dep_circles"] = "DEP_Circles",
	["option-listmenu:dep_circlestyle"] = "DEP_CircleStyle",
	["option-checkbox:dep_hidenames"] = "DEP_HideNames",
	["option-listmenu:dep_growdirection"] = "DEP_GrowDirection",
	["option-slider:dep_width"] = "DEP_Width",
	["option-slider:dep_maxrows"] = "DEP_MaxRows",
}

function DEP_RequestMigration()
	if not Component.GetSetting("IB_MigratedFromCore") then
		Component.GenerateEvent("IB_MIGRATE_REQUEST", { section = "deployables" })
	end
end

function DEP_OnMigrateReady()
	DEP_RequestMigration()
end

function DEP_OnMigrateData(args)
	if args == nil or args.section ~= "deployables" then return end
	if Component.GetSetting("IB_MigratedFromCore") then return end
	local data = nil
	if type(args.payload) == "string" and args.payload ~= "" and jsontotable ~= nil then
		data = jsontotable(args.payload)
	elseif type(args.payload) == "table" then
		data = args.payload
	end
	if type(data) == "table" then
		local frame = Component.GetFrame("DeployablesInfo")
		for key, val in pairs(data) do
			local lkey = string.lower(tostring(key))
			Component.SaveSetting(lkey, val)
			local optId = DEP_MIGRATE_OPT_IDS[lkey]
			if optId ~= nil then
				Component.PostMessage(Component.GetInfo() .. ":_Liaison", "SetOption", tostring({ id = optId, value = val }))
				IB_Deployables_HandleOption(optId, val)
			elseif lkey == "framedims:deployablesinfo" and frame ~= nil and type(val) == "table" and val.Xbound ~= nil and val.Ybound ~= nil then
				frame:SetDims(val.Xbound .. ":" .. val.Xpct .. "%; " .. val.Ybound .. ":" .. val.Ypct .. "%; height:_; width:_;")
			elseif lkey == "framescale:deployablesinfo" and frame ~= nil then
				local sc = tonumber(val)
				if sc ~= nil and sc > 0 then
					frame:SetParam("ScaleX", sc / 100)
					frame:SetParam("ScaleY", sc / 100)
				end
			end
		end
		DEP_UpdateListEditorBox()
		DEP_OnPlateSyncReq()
		IB_Deployables_Draw()
	end
	Component.SaveSetting("IB_MigratedFromCore", true)
end

-- ##########################################################################
-- 3D world markers: deployable timer circle and Restock Station "+"
-- Moved here from InfobucketNameplates so Deployables works on its own.
-- Each deployable that needs one gets its own TrackingFrame, attached to the
-- deployable (FX_Head) and facing the camera with LookAt("camera").
-- ##########################################################################
-- High-res text: the timer circle text and the Fortify countdown use UbuntuBold_26
-- (a real font in the game's human_skin.xml) drawn 3 times bigger, then the box is
-- scaled down to 1/3. The digits end up the same size as the old UbuntuBold_9,
-- but sharper.
DEP_HIRES_SCALE = 1 / 3
function DEP_HiResText(group)
	if group == nil or group.SetParam == nil then return end
	group:SetParam("scaleX", DEP_HIRES_SCALE)
	group:SetParam("scaleY", DEP_HIRES_SCALE)
end

DEP_WF = {
	markers = {},     -- key -> marker
	restocks = {},    -- key -> entity id of friendly Restock Stations nearby
	healings = {},    -- key -> entity id of friendly Healing Generators nearby (any player)
	scale = 1,
}

function DEP_WF.FormatCircle(seconds, plus)
	seconds = math.max(0, math.floor(seconds + 0.5))
	if plus then
		return string.format("+%d:%02d", math.floor(seconds / 60), seconds % 60)
	end
	if seconds < 60 then
		return tostring(seconds) .. "s"
	end
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- Heights of the 3D marker parts. The marker itself always stays at its original
-- height: 0.6 m above the deployable's FX_Head (or 1 m bounds offset when FX_Head
-- is missing). The station "+" and the timer circle are moved separately inside
-- the marker, in pixels (64 px = 1 m), so each slider only moves its own part:
--   Station + Height (3D Indicator) -> only the "+"
--   3D Timer Height (3D Timers)     -> only the timer circle (+ shield health bar)
-- Higher value = higher up. Screen y grows downward, so "up" is a negative offset.
-- The marker frame grows the same amount up and down, so its center (50%) stays
-- on the anchor and nothing gets cut off.
DEP_WF.PLUS_BASE = 0.6      -- original height (m), also the slider default and minimum
DEP_WF.PLUS_BASE_BOUNDS = 1 -- original bounds offset (m) when FX_Head is missing
DEP_WF.PX_PER_M = 64        -- world frames: 64 px = 1 m at scale 1
DEP_WF.PLUS_ABOVE = 56      -- px: the "+" sits this far above the timer circle when both are shown
DEP_WF.STATION_TIMER_RAISE = 0.6  -- m: stations' timer circle sits this much higher than other deployables (Dec 25, 2026)
DEP_WF.FRAME_HALF_W = 80
DEP_WF.FRAME_HALF_H = 100

function DEP_WF.ClampPlusHeight(val)
	local h = tonumber(val)
	if h == nil then h = DEP_WF.PLUS_BASE end
	return math.max(0.6, math.min(6.0, h))
end

-- meters -> whole pixels inside the marker
function DEP_WF.MetersToPx(m)
	local scale = tonumber(DEP_WF.scale) or 1
	if scale <= 0 then scale = 1 end
	return math.floor((tonumber(m) or 0) * DEP_WF.PX_PER_M / scale + 0.5)
end

-- "50%", "50%-12" or "50%+12"
function DEP_WF.CenterY(offset)
	offset = math.floor((tonumber(offset) or 0) + 0.5)
	if offset < 0 then return "50%" .. offset end
	if offset > 0 then return "50%+" .. offset end
	return "50%"
end

-- px the timer circle is moved up from its original spot.
-- Stations (Restock / Engineer Deployable Health / Supply Station) get an extra
-- 0.6 m on top of the 3D Timer Height slider; other deployables use the slider only.
function DEP_WF.TimerUpPx(M)
	local up = DEP_WF.ClampPlusHeight(DEPLOYABLES.TimerHeight) - DEP_WF.PLUS_BASE
	if M ~= nil and M.STATION then
		up = up + DEP_WF.STATION_TIMER_RAISE
	end
	return DEP_WF.MetersToPx(up)
end

-- The station "+" is attached to the timer spot: it moves with the timer circle
-- (3D Timer Height slider, plus the 0.6 m station raise). There is no separate
-- "+" height slider any more (the old saved DEP_PlusHeight value is ignored).

function DEP_WF.ApplyPlusHeight(M)
	if M == nil or M.ANCHOR == nil then return end
	-- the marker anchor never moves: both parts are placed inside the marker
	if M.HEAD_OK then
		M.ANCHOR:SetParam("translation", {x=0, y=0, z=DEP_WF.PLUS_BASE})
	else
		M.ANCHOR:SetParam("entity_bounds_offset", {x=0, y=0, z=DEP_WF.PLUS_BASE_BOUNDS})
	end
	local timerUp = DEP_WF.TimerUpPx(M)
	-- room above for the "+" when it sits above the timer circle (56 px + half of it)
	local grow = timerUp
	if (M.RESTOCK and M.BADGE_POS == "below") or (M.HEAL and M.KNIFE_POS == "below") then
		grow = grow + DEP_WF.PLUS_ABOVE + 22
	end
	if M.FRAME ~= nil then
		local halfH = DEP_WF.FRAME_HALF_H + grow
		local bounds = -DEP_WF.FRAME_HALF_W .. "," .. -halfH .. "," .. (2 * DEP_WF.FRAME_HALF_W) .. "," .. (2 * halfH)
		if M.BOUNDS ~= bounds then
			M.FRAME:SetBounds(-DEP_WF.FRAME_HALF_W, -halfH, 2 * DEP_WF.FRAME_HALF_W, 2 * halfH)
			M.BOUNDS = bounds
		end
	end
	if M.CIRCLE ~= nil and M.CIRCLE.GROUP ~= nil then
		local dims = "center-x:50%; center-y:" .. DEP_WF.CenterY(-timerUp) .. "; width:44; height:44;"
		if M.CIRCLE_DIMS ~= dims then
			M.CIRCLE.GROUP:SetDims(dims)
			M.CIRCLE_DIMS = dims
		end
	end
	if M.BADGE ~= nil and M.RESTOCK then
		-- timer circle shown: "+" 56 px above the timer circle; timer hidden: "+" on the timer's spot
		local base = (M.BADGE_POS == "below") and -DEP_WF.PLUS_ABOVE or 0
		local dims = "center-x:50%; center-y:" .. DEP_WF.CenterY(base - timerUp) .. "; width:44; height:44;"
		if M.BADGE_DIMS ~= dims then
			M.BADGE:SetDims(dims)
			M.BADGE_DIMS = dims
		end
	end
	if M.KNIFE ~= nil and M.HEAL then
		-- Healing Generator knife icon: same placement as the station "+"
		local base = (M.KNIFE_POS == "below") and -DEP_WF.PLUS_ABOVE or 0
		local dims = "center-x:50%; center-y:" .. DEP_WF.CenterY(base - timerUp) .. "; width:44; height:44;"
		if M.KNIFE_DIMS ~= dims then
			M.KNIFE:SetDims(dims)
			M.KNIFE_DIMS = dims
		end
	end
	M.TIMER_UP = timerUp
end

function DEP_WF.ApplyPlusHeightAll()
	for _, M in pairs(DEP_WF.markers) do
		DEP_WF.ApplyPlusHeight(M)
	end
end

function DEP_WF.Create(tag, entityId)
	local M = {}
	M.tag = tag
	M.entityId = entityId
	M.FRAME = Component.CreateFrame("TrackingFrame")
	M.FRAME:SetBounds(-80, -100, 160, 200)
	M.FRAME:SetScene("world")
	M.FRAME:SetParam("cullalpha", 1)
	M.ANCHOR = M.FRAME:GetAnchor()
	local ok = M.ANCHOR:BindToEntity(entityId, "FX_Head", false, true)
	M.HEAD_OK = ok and true or false
	if ok then
		M.ANCHOR:SetParam("entity_bounds_offset", {x=0, y=0, z=0})
	end
	DEP_WF.ApplyPlusHeight(M)   -- sets the height (0.6 m above FX_Head, or 1 m bounds offset)
	DEP_WF.ApplyTilt(M)
	M.ANCHOR:SetParam("scale", {x=DEP_WF.scale, y=DEP_WF.scale, z=DEP_WF.scale})
	M.GROUP = Component.CreateWidget("world_dep_marker", M.FRAME)
	local g = M.GROUP:GetChild("dep_timer")
	M.CIRCLE = { GROUP = g, RING = g:GetChild("ring"), TRACK = g:GetChild("track"), SOLID = g:GetChild("solid"), HEALTH = g:GetChild("health"), TEXTHI = g:GetChild("texthi") }
	M.CIRCLE.TEXT = M.CIRCLE.TEXTHI:GetChild("text")
	DEP_HiResText(M.CIRCLE.TEXTHI)
	M.BADGE = M.GROUP:GetChild("rs_plus")
	M.KNIFE = M.GROUP:GetChild("hg_knife")   -- Healing Generator: green circle with white knife
	-- Deployable Shield health bar (hidden until DrawShieldHealth shows it)
	local hb = M.GROUP:GetChild("shield_hp")
	M.HPBAR = { GROUP = hb, FILL = hb ~= nil and hb:GetChild("fill") or nil }
	M.FRAME:Show(true)
	DEP_WF.markers[tag] = M
	return M
end

-- LookAt("camera", tilt): tilt 0 = faces the camera but stays upright (no pitch),
-- tilt 1 = fully faces the camera, so it tilts when you look up or down.
function DEP_WF.ApplyTilt(M)
	if M == nil or M.ANCHOR == nil then return end
	if DEPLOYABLES.TiltCamera then
		M.ANCHOR:LookAt("camera", 1)
	else
		M.ANCHOR:LookAt("camera", 0)
	end
end

-- Called when the Tilt option changes: update every 3D timer already on screen.
function DEP_WF.ApplyTiltAll()
	for _, M in pairs(DEP_WF.markers) do
		DEP_WF.ApplyTilt(M)
	end
end

function DEP_WF.Remove(tag)
	local M = DEP_WF.markers[tag]
	if M == nil then return end
	DEP_WF.markers[tag] = nil
	if M.ANCHOR ~= nil then
		M.ANCHOR:BindToEntity(nil)
	end
	if M.GROUP ~= nil then
		Component.RemoveWidget(M.GROUP)
	end
	if M.FRAME ~= nil then
		M.FRAME:Show(false)
		Component.RemoveFrame(M.FRAME)
	end
end

function DEP_WF.RemoveAll()
	local keys = {}
	for tag in pairs(DEP_WF.markers) do table.insert(keys, tag) end
	for _, tag in ipairs(keys) do DEP_WF.Remove(tag) end
	if DEP_TR ~= nil then DEP_TR.RemoveAll() end   -- range test ring goes away with the markers
	if DEP_FB ~= nil then DEP_FB.ClearAll() end   -- Fortify bolts and timers go away too
	if DEP_HG ~= nil then DEP_HG.RemoveAll() end  -- Healing Generator ground rings go away too
end

-- Draw the timer circle on a marker. t = { created = ms, duration = seconds (nil/0 = count up) }
function DEP_WF.DrawCircle(M, t)
	local C = M.CIRCLE
	local style = DEPLOYABLES.CircleStyle or "both"
	if style ~= "drain" and style ~= "solid" then style = "both" end
	local now = DEP_Now()
	local created = t.created or now
	if t.liveExpiry ~= nil and t.duration ~= nil and t.duration > 0 and not t.customDur then
		created = t.liveExpiry - t.duration * 1000
	end
	local elapsed = (now - created) / 1000
	local text, color, frame
	if t.infinite then
		text = DEP_INFINITE_LABEL   -- infinite (Heavy Turret at 0): static label, full blue ring
		color = "#80E0FF"
		frame = 100
	elseif t.overtime then
		text = "+" .. DEP_WF.FormatCircle(math.max(0, elapsed - (t.baseDuration or 0)), false)
		color = "#80E0FF"
		frame = 100
	elseif t.duration ~= nil and t.duration > 0 then
		local remaining = math.max(0, t.duration - elapsed)
		local ratio = remaining / t.duration
		text = DEP_WF.FormatCircle(remaining, false)
		frame = math.floor(ratio * 100 + 0.5)
		if frame > 100 then frame = 100 end
		if ratio > 0.5 then
			color = "#33FF33"
		elseif ratio >= 0.2 then
			color = "#FFDD00"
		else
			color = "#FF3333"
		end
	else
		text = DEP_WF.FormatCircle(elapsed, true)
		color = "#80E0FF"
		frame = 100
	end
	if M.STYLE ~= style then
		if C.TRACK ~= nil then
			C.TRACK:Show(style ~= "solid")
		end
		if C.SOLID ~= nil then
			C.SOLID:SetDims("center-x:50%; center-y:50%; width:100%; height:100%;")
			if C.SOLID.SetTexture ~= nil then
				if style == "both" then
					C.SOLID:SetTexture("dep_charge", "c100")
				else
					C.SOLID:SetTexture("dep_ring")
				end
			end
			C.SOLID:Show(style == "solid" or style == "both")
		end
		if C.HEALTH ~= nil then
			C.HEALTH:Show(false)
		end
		M.INNER_FRAME = nil
		M.INNER_SHOWN = nil
		if style == "both" then
			C.RING:SetDims("center-x:50%; center-y:50%; width:138%; height:138%;")
		else
			C.RING:SetDims("center-x:50%; center-y:50%; width:100%; height:100%;")
		end
		M.STYLE = style
		M.FRAME_NO = nil
	end
	local bothSplit = (style == "both" and t.duration ~= nil and t.duration > 0)
	local outerFrame = frame
	local ratio = nil
	if t.duration ~= nil and t.duration > 0 then
		ratio = math.min(1, math.max(0, t.duration - elapsed) / t.duration)
	end
	if bothSplit then
		outerFrame = math.floor(math.max(0, (ratio - 0.5) * 2) * 100 + 0.5)
		if outerFrame > 100 then outerFrame = 100 end
	end
	if M.FRAME_NO ~= outerFrame then
		if outerFrame < 1 or style == "solid" then
			C.RING:Show(false)
		else
			C.RING:SetRegion("c" .. outerFrame)
			C.RING:Show(true)
		end
		M.FRAME_NO = outerFrame
	end
	if style == "both" and C.SOLID ~= nil then
		local innerFrame = 100
		if bothSplit then
			innerFrame = math.floor(math.min(1, ratio * 2) * 100 + 0.5)
		end
		if M.INNER_FRAME ~= innerFrame then
			if innerFrame >= 1 then
				C.SOLID:SetRegion("c" .. innerFrame)
			end
			M.INNER_FRAME = innerFrame
		end
		local innerShown = (innerFrame >= 1)
		if M.INNER_SHOWN ~= innerShown then
			C.SOLID:Show(innerShown)
			M.INNER_SHOWN = innerShown
		end
	end
	if M.TEXT ~= text then
		C.TEXT:SetText(text)
		M.TEXT = text
	end
	if M.COLOR ~= color then
		C.RING:SetParam("tint", color)
		if C.SOLID ~= nil then
			C.SOLID:SetParam("tint", color)
		end
		M.COLOR = color
	end
	if not M.CIRCLE_SHOWN then
		C.GROUP:Show(true)
		M.CIRCLE_SHOWN = true
	end
end

-- Find friendly stations nearby (yours and other players'): Restock Stations,
-- Engineer Deployable Health Stations and Supply Stations.
function DEP_WF.ScanRestocks()
	local found = {}
	if Game.GetAvailableTargets ~= nil and Game.GetTargetInfo ~= nil then
		for _, entityId in pairs(Game.GetAvailableTargets() or {}) do
			local info = Game.GetTargetInfo(entityId)
			if info ~= nil and not info.hostile and DEP_InfoIsPlusStation(info) then
				local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(entityId) or nil
				if status == nil or status.state ~= "dead" then
					found[tostring(entityId)] = entityId
				end
			end
		end
	end
	-- own restock stations we already track
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil and (row.restock or row.station) then
			found[tostring(row.id)] = row.id
		end
	end
	DEP_WF.restocks = found
end

-- Find friendly Healing Generators nearby (yours and other players'), the same way
-- ScanRestocks finds friendly stations. Hostile ones are skipped.
function DEP_WF.ScanHealing()
	local found = {}
	if Game.GetAvailableTargets ~= nil and Game.GetTargetInfo ~= nil then
		for _, entityId in pairs(Game.GetAvailableTargets() or {}) do
			local info = Game.GetTargetInfo(entityId)
			if info ~= nil and not info.hostile and DEP_IsHealingInfo(info) then
				local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(entityId) or nil
				if status == nil or status.state ~= "dead" then
					found[tostring(entityId)] = entityId
				end
			end
		end
	end
	DEP_WF.healings = found
end

-- 3D UI Max Range: hide a 3D frame when the player is farther than Range3D meters
-- from it, and show it again when the player comes back. The frame stays alive,
-- so its timer keeps counting while hidden.
-- Distance from the player to a deployable, in meters (nil if unknown).
-- Uses the same stock calls as EntityPlates.lua / InfobucketPlates:
--   Player.GetPosition() and Game.GetTargetBounds(entityId).
function DEP_WF.DistanceTo(entityId)
	if entityId == nil or Player == nil or Player.GetPosition == nil or Game.GetTargetBounds == nil then return nil end
	local me = Player.GetPosition()
	local at = Game.GetTargetBounds(entityId)
	if type(me) ~= "table" or type(at) ~= "table" then return nil end
	local mx, my, mz = tonumber(me.x), tonumber(me.y), tonumber(me.z) or 0
	local ax, ay, az = tonumber(at.x), tonumber(at.y), tonumber(at.z) or 0
	if mx == nil or my == nil or ax == nil or ay == nil then return nil end
	local dx, dy, dz = ax - mx, ay - my, az - mz
	return math.sqrt(dx*dx + dy*dy + dz*dz)
end

function DEP_WF.InRange(obj)
	local maxRange = tonumber(DEPLOYABLES.Range3D) or 50
	if obj == nil or maxRange <= 0 then return true end
	local dist = DEP_WF.DistanceTo(obj.entityId)
	if dist == nil or dist < 0 then return true end
	return dist <= maxRange
end

function DEP_WF.ApplyRange(obj)
	if obj == nil or obj.FRAME == nil then return end
	local show = DEP_WF.InRange(obj)
	if obj.RANGE_SHOWN ~= show then
		if obj.PARTS ~= nil then
			for _, P in ipairs(obj.PARTS) do P.FRAME:Show(show) end
		else
			obj.FRAME:Show(show)
		end
		obj.RANGE_SHOWN = show
	end
end

function DEP_WF.ApplyRangeAll()
	for _, M in pairs(DEP_WF.markers) do DEP_WF.ApplyRange(M) end
	if DEP_HG ~= nil then
		for _, R in pairs(DEP_HG.rings) do DEP_WF.ApplyRange(R) end
	end
end

function DEP_WF.Update(tag, entityId, row, restock, healOnly)
	local showCircle = row ~= nil and DEPLOYABLES.Circles ~= false
	-- healOnly: another player's friendly Healing Generator, knife icon only (no timer circle)
	local heal = (DEP_IsHealingRow(row) and not restock) or (healOnly == true and row == nil)
	local healOn = heal and DEPLOYABLES.ShowHealingIcon ~= false
	if not showCircle and not restock and not healOn then
		DEP_WF.Remove(tag)
		return
	end
	local M = DEP_WF.markers[tag]
	if M ~= nil and M.entityId ~= entityId then
		DEP_WF.Remove(tag)
		M = nil
	end
	if M == nil then
		M = DEP_WF.Create(tag, entityId)
	end
	if showCircle then
		DEP_WF.DrawCircle(M, row)
	elseif M.CIRCLE_SHOWN then
		M.CIRCLE.GROUP:Show(false)
		M.CIRCLE_SHOWN = false
	end
	local plusOn = DEPLOYABLES.ShowPlus ~= false
	if restock and not plusOn and not showCircle then
		-- "+" turned off and no timer circle on this station: nothing to draw
		DEP_WF.Remove(tag)
		return
	end
	-- height: only raise the marker while the "+" is shown
	M.RESTOCK = (restock and plusOn) and true or false
	M.STATION = restock and true or false   -- station timer circle sits 0.6 m higher (even when the "+" is hidden)
	if restock and plusOn then
		local pos = showCircle and "below" or "center"
		if M.BADGE_POS ~= pos then
			if showCircle then
				-- own station: big "+" (same 44 px size) above the timer circle
				M.BADGE:SetDims("center-x:50%; center-y:50%-56; width:44; height:44;")
			else
				-- station without a timer circle: big "+" where the timer circle would be
				M.BADGE:SetDims("center-x:50%; center-y:50%; width:44; height:44;")
			end
			M.BADGE_POS = pos
			M.BADGE_DIMS = nil   -- ApplyPlusHeight places the "+" (attached to the timer spot)
		end
		if not M.BADGE_SHOWN then
			M.BADGE:Show(true)
			M.BADGE_SHOWN = true
		end
	elseif M.BADGE_SHOWN then
		M.BADGE:Show(false)
		M.BADGE_SHOWN = false
	end
	-- Healing Generator: green circle with the white knife, placed like the station "+"
	M.HEAL = healOn and true or false
	if healOn and M.KNIFE ~= nil then
		local pos = showCircle and "below" or "center"
		if M.KNIFE_POS ~= pos then
			M.KNIFE_POS = pos
			M.KNIFE_DIMS = nil   -- ApplyPlusHeight places the icon (attached to the timer spot)
		end
		if not M.KNIFE_SHOWN then
			M.KNIFE:Show(true)
			M.KNIFE_SHOWN = true
		end
	elseif M.KNIFE_SHOWN then
		M.KNIFE:Show(false)
		M.KNIFE_SHOWN = false
	end
	DEP_WF.ApplyPlusHeight(M)
	DEP_WF.DrawShieldHealth(M, row, showCircle)   -- Deployable Shield: health bar below the timer circle
	DEP_WF.ApplyRange(M)
end

-- ##########################################################################
-- Deployable Shield health bar (3D, directly below the timer circle)
-- The game gives every deployable's health through Game.GetTargetVitals(id):
-- health_pct, or Health / MaxHealth. DEP_UpdateRow already reads it 4 times a
-- second into row.health, so the bar follows damage live.
-- Only Deployable Shields get this bar ("Deployable Shield", "Deployable Shield
-- IV", "^QDeployable Shield III" ...). It is hidden while the game has not
-- given health yet, while the timer circle is hidden, and it goes away with the
-- marker when the shield expires or is destroyed.
-- Layout (marker px, the timer circle is 44 x 44 centered on the marker):
--   circle bottom edge   = center + 22 (outer ring in "both" style: + 30.4)
--   about 3.6 px gap below the outer ring (default "both" style)
--   bar 48 x 6           = top at center + 34, bottom at center + 40
--   1 px dark border, dark track, fill from the left in the list health colours
--   (green >= 60%, yellow >= 40%, orange >= 25%, red below).
-- The Fortify bolt + countdown is attached to the deployable base, well below
-- the overhead timer circle, so the bar never overlaps it.
-- ##########################################################################
DEP_WF.SHIELD_BAR_W = 48
DEP_WF.SHIELD_BAR_H = 6
DEP_WF.SHIELD_BAR_TOP = 34    -- px below the marker center
DEP_WF.SHIELD_BAR_BORDER = 1

-- Deployable Shield names seen in game data / older addons:
--   "Deployable Shield" (skill name, any tier), DeployableHelper type id 612 =
--   "Quick-Deploy Forcefield" (8 s), and the stock category "Shield".
DEP_WF.SHIELD_NAMES = { "deployable shield", "quick-deploy forcefield", "quick deploy forcefield", "thunderdome" }

function DEP_WF.IsShield(row)
	if row == nil then return false end
	for _, k in ipairs(DEP_WF.SHIELD_NAMES) do
		if DEP_Contains(row.name, k) or DEP_Contains(row.typeName, k) then return true end
	end
	if tostring(row.typeId) == "612" then return true end
	if DEP_Lower(row.category) == "shield" then return true end
	return false
end

function DEP_WF.DrawShieldHealth(M, row, showCircle)
	if M == nil or M.HPBAR == nil or M.HPBAR.GROUP == nil then return end
	local H = M.HPBAR
	local show = showCircle and DEPLOYABLES.ShieldHealthBar ~= false and DEP_WF.IsShield(row) and row.healthKnown == true and row.health ~= nil
	if not show then
		if H.SHOWN ~= false then
			H.GROUP:Show(false)
			H.SHOWN = false
		end
		return
	end
	-- follow the timer circle when the 3D Timer Height slider moves it up
	local up = DEP_WF.TimerUpPx(M)
	local top = DEP_WF.CenterY(DEP_WF.SHIELD_BAR_TOP - up)
	if H.TOP ~= top then
		H.GROUP:SetDims("center-x:50%; top:" .. top .. "; width:" .. DEP_WF.SHIELD_BAR_W .. "; height:" .. DEP_WF.SHIELD_BAR_H .. ";")
		H.TOP = top
	end
	local ratio = math.max(0, math.min(1, tonumber(row.health) or 0))
	local inner = DEP_WF.SHIELD_BAR_W - 2 * DEP_WF.SHIELD_BAR_BORDER
	local w = math.floor(inner * ratio + 0.5)
	if H.FILL ~= nil then
		if H.W ~= w then
			H.FILL:SetDims("left:" .. DEP_WF.SHIELD_BAR_BORDER .. "; width:" .. w .. "; top:" .. DEP_WF.SHIELD_BAR_BORDER .. "; bottom:100%-" .. DEP_WF.SHIELD_BAR_BORDER .. ";")
			H.W = w
		end
		local tint = HealthBarColor(ratio):toRGB()
		if H.TINT ~= tint then
			H.FILL:SetParam("tint", tint)
			H.TINT = tint
		end
		-- 0% health: no fill at all, only the empty dark track
		local fillShown = w > 0
		if H.FILL_SHOWN ~= fillShown then
			H.FILL:Show(fillShown)
			H.FILL_SHOWN = fillShown
		end
	end
	if H.SHOWN ~= true then
		H.GROUP:Show(true)
		H.SHOWN = true
	end
end

function DEP_WF.SyncAll()
	if DEPLOYABLES.Enabled == false then
		DEP_WF.RemoveAll()
		return
	end
	DEP_WF.ScanRestocks()
	DEP_WF.ScanHealing()
	local want = {}
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil then
			want[tostring(row.id)] = { id = row.id, row = row }
		end
	end
	for key, entityId in pairs(DEP_WF.restocks) do
		if want[key] == nil then want[key] = { id = entityId } end
		want[key].restock = true
	end
	-- other players' friendly Healing Generators: knife icon only. Your own tracked
	-- Healing Generator already has its marker (timer circle + knife), so it is not added twice.
	for key, entityId in pairs(DEP_WF.healings) do
		if want[key] == nil then want[key] = { id = entityId, healOnly = true } end
	end
	local gone = {}
	for tag in pairs(DEP_WF.markers) do
		if want[tag] == nil then table.insert(gone, tag) end
	end
	for _, tag in ipairs(gone) do DEP_WF.Remove(tag) end
	for tag, w in pairs(want) do
		DEP_WF.Update(tag, w.id, w.row, w.restock == true, w.healOnly == true)
	end
	if DEP_TR ~= nil then DEP_TR.SyncAll() end   -- range test ring follows the player
	if DEP_FB ~= nil then DEP_FB.SyncAll() end   -- Fortify bolts + countdowns on your deployables
	if DEP_HG ~= nil then DEP_HG.SyncAll() end   -- Healing Generator ground ribbon rings
end

-- ##########################################################################
-- Fortify Buff: ONE blue range test ring on the ground, centered on the player
-- Used to check how far Fortify reaches: turn on "Show Range Test Ring" and set
-- "Test Ring Radius (m)" to the Fortify range. The ring is drawn around you and
-- moves with you, so you can see which deployables are inside it.
-- Same proven setup as the old flat Restock Station ground ring:
--   * one TrackingFrame in the "world" scene
--   * attached to the player with no hardpoint (the player's base, at the feet)
--     with BindToEntity(Player.GetTargetId()). Stock WorldMap.lua attaches its
--     player marker the same way (BindToEntity(Player.GetTargetId())).
--   * turned flat with a 90 degree rotation around the X axis
--   * lifted a little so it does not flicker with the ground
-- Because the ring is attached to the player, the game moves it along with you,
-- so no per-frame timer is needed. When the option is off the ring does not exist.
-- After respawn or a zone load the player can get a new entity id, so the
-- 0.25 s addon tick checks the id and attaches the ring again if it changed.
-- Size: the game draws 64 pixels of a world frame as 1 meter (at scale 1).
--   The visible line of fortifyRangeRing.png (1024x1024) sits at about 95% of the
--   picture's half-width, so the scale is corrected to put that line at the chosen radius.
-- ##########################################################################
DEP_TR = {
	ring = nil,        -- the single ring { FRAME, ANCHOR, GROUP, ART, playerId } or nil
	PIXELS = 1024,     -- frame size in pixels (same as the 1024x1024 ring picture)
	PX_PER_M = 64,     -- world frames: 64 px = 1 m at scale 1
	LINE_FRACTION = 0.9502,  -- where the visible ring line is, as part of the picture radius (0.95 drawn)
	LIFT = 0.05,       -- meters above the ground
	MIN_R = 1,
	MAX_R = 20,
	DEFAULT_R = 10.5,
	COLOR = "#3BA8FF", -- crisp blue
	ALPHA = 0.85,
}

-- Keep the radius between 1 and 20 meters, in 0.5 m steps (10.5 stays 10.5). Saved values outside that range are clamped.
function DEP_TR.ClampRadius(val)
	local r = tonumber(val)
	if r == nil then r = DEP_TR.DEFAULT_R end
	r = math.floor(r * 2 + 0.5) / 2
	return math.max(DEP_TR.MIN_R, math.min(DEP_TR.MAX_R, r))
end

-- True when the ring should be drawn.
function DEP_TR.Wanted()
	return DEPLOYABLES.Enabled ~= false and DEPLOYABLES.RangeTestRing == true
end

-- The player's current entity id (nil if not known yet).
function DEP_TR.PlayerId()
	if Player == nil or Player.GetTargetId == nil then return nil end
	local id = Player.GetTargetId()
	if id == nil or tostring(id) == "0" then return nil end
	return id
end

-- Attach (or attach again) the ring to the player.
function DEP_TR.Bind(R, playerId)
	if R == nil or R.ANCHOR == nil or playerId == nil then return end
	R.ANCHOR:BindToEntity(playerId)
	R.playerId = playerId
	DEP_TR.Apply(R)
end

function DEP_TR.Create(playerId)
	local R = {}
	R.FRAME = Component.CreateFrame("TrackingFrame")
	R.FRAME:SetBounds(-DEP_TR.PIXELS / 2, -DEP_TR.PIXELS / 2, DEP_TR.PIXELS, DEP_TR.PIXELS)
	R.FRAME:SetScene("world")
	R.FRAME:SetParam("cullalpha", 1)   -- stays visible, not faded out by distance
	R.ANCHOR = R.FRAME:GetAnchor()
	R.ANCHOR:SetParam("rotation", {axis={x=1, y=0, z=0}, angle=90})
	R.GROUP = Component.CreateWidget("world_dep_test_ring", R.FRAME)
	R.ART = R.GROUP:GetChild("ring")
	R.FRAME:Show(true)
	DEP_TR.ring = R
	DEP_TR.Bind(R, playerId)
	return R
end

-- Size, lift and blue colour from the options.
function DEP_TR.Apply(R)
	if R == nil or R.ANCHOR == nil then return end
	local radius = DEP_TR.ClampRadius(DEPLOYABLES.TestRingRadius)
	-- picture radius in meters at scale 1 = (PIXELS / 2) / PX_PER_M; the line is at LINE_FRACTION of that
	local scale = radius * DEP_TR.PX_PER_M / (DEP_TR.PIXELS / 2 * DEP_TR.LINE_FRACTION)
	R.ANCHOR:SetParam("scale", {x=scale, y=scale, z=scale})
	R.ANCHOR:SetParam("translation", {x=0, y=0, z=DEP_TR.LIFT})
	if R.ART ~= nil then
		R.ART:SetParam("tint", DEP_TR.COLOR)
		R.ART:SetParam("alpha", DEP_TR.ALPHA)
	end
	R.RADIUS = radius
end

function DEP_TR.ApplyAll()
	DEP_TR.Apply(DEP_TR.ring)
end

function DEP_TR.RemoveAll()
	local R = DEP_TR.ring
	if R == nil then return end
	DEP_TR.ring = nil
	if R.ANCHOR ~= nil then
		R.ANCHOR:BindToEntity(nil)
	end
	if R.GROUP ~= nil then
		Component.RemoveWidget(R.GROUP)
	end
	if R.FRAME ~= nil then
		R.FRAME:Show(false)
		Component.RemoveFrame(R.FRAME)
	end
end

-- Show one ring on the player while the option is on, otherwise remove it.
-- Called by the 0.25 s addon tick, by the options and after the player is ready.
function DEP_TR.SyncAll()
	if not DEP_TR.Wanted() then
		DEP_TR.RemoveAll()
		return
	end
	local playerId = DEP_TR.PlayerId()
	if playerId == nil then
		-- player not in the world (dead / loading): hide the ring, keep it for later
		if DEP_TR.ring ~= nil and DEP_TR.ring.FRAME ~= nil then
			DEP_TR.ring.FRAME:Show(false)
			DEP_TR.ring.HIDDEN = true
		end
		return
	end
	local R = DEP_TR.ring
	if R == nil then
		DEP_TR.Create(playerId)
		return
	end
	if tostring(R.playerId) ~= tostring(playerId) then
		-- respawn / zone load gave the player a new entity id: attach again
		DEP_TR.Bind(R, playerId)
	end
	if R.HIDDEN and R.FRAME ~= nil then
		R.FRAME:Show(true)
		R.HIDDEN = nil
	end
end

-- /reloadui or leaving the UI: remove the ring so none stays behind on the ground.
function IB_Deployables_OnDestroy()
	DEP_TR.RemoveAll()
	if DEP_WF ~= nil and DEP_WF.RemoveAll ~= nil then DEP_WF.RemoveAll() end
end

-- ##########################################################################
-- Fortify Buff on deployables: blue lightning bolt + Fortify countdown
-- When you cast Fortify, every one of YOUR active deployables that is within
-- "Test Ring Radius (m)" of you (flat ground distance) gets the Fortify end
-- time. It shows a small blue lightning bolt with the seconds left, placed low
-- inside the deployable body. Bolt and countdown show and hide together.
-- This works even when the blue range test ring itself is turned off.
--
-- Fortify detection is the same as the Core Action Bar Fortify buff countdown:
--   * ON_ABILITY_USED gives the ability id
--   * the ability is Fortify when its name (or its item's name) is "Fortify",
--     "Fortify II", "Fortify IV^Q", "^CYFortify III" ... but not "Fortifier"
--   * the buff length is the rolled "Buff Duration" stat of that Fortify copy,
--     looked up in the slot, item, ability and item type info
-- ##########################################################################
DEP_FB = {
	marks = {},      -- key (entity id as text) -> { entityId, FRAME, ANCHOR, GROUP, BOLT, TEXT, ... }
	ends = {},       -- key (entity id as text) -> Fortify end time (client ms)
	HEIGHT = 0.0,    -- meters above the deployable base: at the base, below the countdown circle rings (was 0.7, then 0.2)
	COLOR = "#3BA8FF",
}

local function DEP_FB_CleanName(name)
	if name == nil then return nil end
	local s = string.gsub(tostring(name), "%^%a%a?", "")
	return string.gsub(s, "%s+$", "")
end

-- "Fortify", "Fortify II", "Fortify IV^Q", "^CYFortify III" ... but not "Fortifier"
function DEP_FB.IsFortifyName(name)
	local s = DEP_FB_CleanName(name)
	if s == nil then return false end
	s = string.lower(s)
	s = string.gsub(s, "^%s+", "")
	local rest = string.match(s, "^fortify(.*)$")
	if rest == nil then return false end
	if rest == "" then return true end
	local first = string.sub(rest, 1, 1)
	-- the word must end here: a space (then tier) or a digit is fine, a letter is not
	if string.match(first, "%a") then return false end
	return true
end

local function DEP_FB_Label(label)
	if label == nil then return nil end
	local s = string.lower(tostring(label))
	s = string.gsub(s, "%^%a%a?", "")
	s = string.gsub(s, "[^%a]", "")
	return s
end

-- Turn a stat value into seconds. Values above 600 are treated as milliseconds.
local function DEP_FB_Seconds(v)
	if type(v) == "table" then
		v = v.value or v.Value or v.val or v.amount
	end
	local n = tonumber(v)
	if n == nil and type(v) == "string" then
		n = tonumber(string.match(v, "[%d%.]+"))
	end
	if n == nil or n <= 0 then return nil end
	if n > 600 then n = n / 1000 end
	return n
end

local FB_CONTAINERS = { "stats", "attributes", "attribute_modifiers", "attributeModifiers", "modifiers", "requirements" }
local FB_DIRECT = { "buffDuration", "buff_duration", "buffduration", "BuffDuration" }
local FB_LABELS = { "display_name", "name", "label", "displayName", "stat", "attribute", "key" }

-- Search one table (and its stat containers) for a "Buff Duration" value.
function DEP_FB.FindDuration(t, depth)
	if type(t) ~= "table" then return nil end
	depth = depth or 0
	for _, k in ipairs(FB_DIRECT) do
		local n = DEP_FB_Seconds(t[k])
		if n then return n end
	end
	for k, v in pairs(t) do
		if type(k) == "string" and DEP_FB_Label(k) == "buffduration" then
			local n = DEP_FB_Seconds(v)
			if n then return n end
		end
		if type(v) == "table" then
			for _, lk in ipairs(FB_LABELS) do
				if DEP_FB_Label(v[lk]) == "buffduration" then
					local n = DEP_FB_Seconds(v.value or v.Value or v.val or v.amount)
					if n then return n end
				end
			end
		end
	end
	if depth < 2 then
		for _, ck in ipairs(FB_CONTAINERS) do
			local sub = t[ck]
			if type(sub) == "table" then
				local n = DEP_FB.FindDuration(sub, depth + 1)
				if n then return n end
			end
		end
	end
	return nil
end

local function DEP_FB_Table(fn, arg)
	if type(fn) ~= "function" or arg == nil then return nil end
	local r = fn(arg)
	if type(r) == "table" then return r end
	return nil
end

-- The skill slot holding this ability (or nil), and every table that could carry
-- this Fortify copy's rolled stats.
local function DEP_FB_Sources(abilityId, hintIndex)
	local slotInfo = nil
	if Player ~= nil and Player.GetAbilities ~= nil then
		local all = Player.GetAbilities()
		local slotted = type(all) == "table" and all.slotted or nil
		if type(slotted) == "table" then
			local want = tonumber(abilityId) or abilityId
			for i = 1, 4 do
				local s = slotted[i]
				if type(s) == "table" and s.abilityId and (tonumber(s.abilityId) or s.abilityId) == want then
					slotInfo = s
					break
				end
			end
		end
	end
	local itemId = type(slotInfo) == "table" and (slotInfo.itemId or slotInfo.item_id) or nil
	local itemTypeId = type(slotInfo) == "table" and (slotInfo.itemTypeId or slotInfo.sdbId or slotInfo.item_sdb_id) or nil
	local abInfo = DEP_FB_Table(Player and Player.GetAbilityInfo, abilityId)
	local st = DEP_FB_Table(Player and Player.GetAbilityState, abilityId)
	if itemId == nil and abInfo then itemId = abInfo.itemId or abInfo.item_id end
	if itemTypeId == nil and abInfo then itemTypeId = abInfo.itemTypeId or abInfo.item_sdb_id end
	local itemInfo = DEP_FB_Table(Player and Player.GetItemInfo, itemId)
	if itemTypeId == nil and itemInfo then itemTypeId = itemInfo.item_sdb_id or itemInfo.sdb_id or itemInfo.itemTypeId end
	local typeInfo = DEP_FB_Table(Game and Game.GetItemInfoByType, itemTypeId)
	local list = {}
	if type(slotInfo) == "table" then table.insert(list, slotInfo) end
	if itemInfo then table.insert(list, itemInfo) end
	if abInfo then
		table.insert(list, abInfo)
		if type(abInfo.itemInfo) == "table" then table.insert(list, abInfo.itemInfo) end
	end
	if st then table.insert(list, st) end
	if typeInfo then table.insert(list, typeInfo) end
	return slotInfo, abInfo, itemInfo, typeInfo, list
end

-- True if this used ability is a Fortify skill.
function DEP_FB.IsFortify(abilityId)
	local slotInfo, abInfo, itemInfo, typeInfo = DEP_FB_Sources(abilityId)
	if abInfo and DEP_FB.IsFortifyName(abInfo.name) then return true end
	if itemInfo and DEP_FB.IsFortifyName(itemInfo.name) then return true end
	if typeInfo and DEP_FB.IsFortifyName(typeInfo.name) then return true end
	if type(slotInfo) == "table" and DEP_FB.IsFortifyName(slotInfo.name) then return true end
	return false
end

-- Rolled Buff Duration (seconds) of this Fortify, or nil.
function DEP_FB.Duration(abilityId)
	local _, _, _, _, list = DEP_FB_Sources(abilityId)
	for _, t in ipairs(list) do
		local n = DEP_FB.FindDuration(t, 0)
		if n then return n end
	end
	return nil
end

-- Flat ground distance (meters) from the player to a deployable: only X and Y.
function DEP_FB.GroundDistance(entityId)
	if entityId == nil or Player == nil or Player.GetPosition == nil or Game.GetTargetBounds == nil then return nil end
	local me = Player.GetPosition()
	local at = Game.GetTargetBounds(entityId)
	if type(me) ~= "table" or type(at) ~= "table" then return nil end
	local mx, my = tonumber(me.x), tonumber(me.y)
	local ax, ay = tonumber(at.x), tonumber(at.y)
	if mx == nil or my == nil or ax == nil or ay == nil then return nil end
	local dx, dy = ax - mx, ay - my
	return math.sqrt(dx * dx + dy * dy)
end

-- Place the bolt and the countdown side by side, centered together on the
-- turret's middle (x = 0 of the frame). The number box is as wide as the
-- number (1 digit like "6" or 2 digits like "12"), so the pair stays centered.
DEP_FB.FRAME_W = 80     -- frame width in px (SetBounds -40 .. 40)
DEP_FB.BOLT_W = 24      -- bolt picture width in px
DEP_FB.BOLT_H = 30
DEP_FB.GAP = 3          -- px between the bolt and the number
DEP_FB.DIGIT_W = 7      -- approx. width of one digit in UbuntuBold_9
DEP_FB.NUM_H = 30
-- Visible (opaque) parts, in UI px. Both pictures have empty space at their sides,
-- so the layout uses what you actually see, not the widget boxes.
DEP_FB.BOLT_PAD_L = 4.5        -- empty px left of the bolt drawing inside the 24 px bolt box (48/256 of 24)
DEP_FB.BOLT_VIS_W = 15.375     -- visible bolt width incl. its dark outline (164/256 of 24)
DEP_FB.VIS_GAP = 3.5           -- visible gap between the bolt and the number (incl. its outline)
DEP_FB.DIGIT_INK = 13 / 3      -- visible width of one UbuntuBold_26 digit, scaled to 1/3
DEP_FB.DIGIT_ADV = 14.765625 / 3  -- extra width for each extra digit
DEP_FB.NUM_OUTLINE = 1         -- 1 px black outline on each side of the number

function DEP_FB.NumberWidth(F, text)
	-- width from the digit count (the text itself is drawn 3x bigger and scaled down)
	local n = string.len(text or "")
	if n < 1 then n = 1 end
	return n * DEP_FB.DIGIT_W + 2
end

-- Visible width of the countdown number, including its 1 px black outline.
function DEP_FB.VisibleNumberWidth(text)
	local n = string.len(text or "")
	if n < 1 then n = 1 end
	return DEP_FB.DIGIT_INK + (n - 1) * DEP_FB.DIGIT_ADV + 2 * DEP_FB.NUM_OUTLINE
end

local function DEP_FB_Px(v)
	return string.format("%.2f", v)
end

-- Place the bolt and the countdown so the VISIBLE pair [bolt][gap][number] is
-- centered on the turret's middle (x = 0 of the 80 px frame), with a visible
-- gap of about 3.5 px. Works for 1-digit ("5") and 2-digit ("12") numbers.
function DEP_FB.Layout(F, text)
	if F == nil then return end
	local numW = DEP_FB.NumberWidth(F, text)
	local vn = DEP_FB.VisibleNumberWidth(text)
	local visW = DEP_FB.BOLT_VIS_W + DEP_FB.VIS_GAP + vn
	local visLeft = DEP_FB.FRAME_W / 2 - visW / 2
	local boltLeft = visLeft - DEP_FB.BOLT_PAD_L
	local numCenter = visLeft + DEP_FB.BOLT_VIS_W + DEP_FB.VIS_GAP + vn / 2
	local numLeft = numCenter - numW / 2
	if F.BOLT ~= nil and F.BOLT.SetDims ~= nil then
		F.BOLT:SetDims("left:" .. DEP_FB_Px(boltLeft) .. "; center-y:50%; width:" .. DEP_FB.BOLT_W .. "; height:" .. DEP_FB.BOLT_H .. ";")
	end
	if F.NUM ~= nil and F.NUM.SetDims ~= nil then
		F.NUM:SetDims("left:" .. DEP_FB_Px(numLeft) .. "; center-y:50%; width:" .. numW .. "; height:" .. DEP_FB.NUM_H .. ";")
	end
	F.PAIR_START = visLeft
	F.PAIR_W = visW
	F.BOLT_LEFT = boltLeft
	F.NUM_LEFT = numLeft
end

function DEP_FB.Create(key, entityId)
	local F = { key = key, entityId = entityId }
	F.FRAME = Component.CreateFrame("TrackingFrame")
	F.FRAME:SetBounds(-40, -18, 80, 36)
	F.FRAME:SetScene("world")
	F.FRAME:SetParam("cullalpha", 1)
	F.ANCHOR = F.FRAME:GetAnchor()
	-- no hardpoint: the deployable base, then a small fixed lift so it sits low inside the body
	F.ANCHOR:BindToEntity(entityId)
	F.ANCHOR:SetParam("translation", {x=0, y=0, z=DEP_FB.HEIGHT})
	F.ANCHOR:LookAt("camera", 0)   -- faces the camera but stays upright; it never moves up or down
	F.GROUP = Component.CreateWidget("world_dep_fortify", F.FRAME)
	F.BOLT = F.GROUP:GetChild("bolt")
	F.NUM = F.GROUP:GetChild("num")
	F.HI = F.NUM:GetChild("hi")
	F.TEXT = F.HI:GetChild("text")
	DEP_HiResText(F.HI)
	F.OUTLINE = { F.HI:GetChild("o_left"), F.HI:GetChild("o_right"), F.HI:GetChild("o_up"), F.HI:GetChild("o_down") }
	DEP_FB.Layout(F, "")
	if F.TEXT ~= nil and F.TEXT.SetTextColor ~= nil then
		F.TEXT:SetTextColor(DEP_FB.COLOR)
	end
	F.FRAME:Show(true)
	DEP_FB.marks[key] = F
	return F
end

function DEP_FB.RemoveMark(key)
	local F = DEP_FB.marks[key]
	if F == nil then return end
	DEP_FB.marks[key] = nil
	if F.ANCHOR ~= nil then
		F.ANCHOR:BindToEntity(nil)
	end
	if F.GROUP ~= nil then
		Component.RemoveWidget(F.GROUP)
	end
	if F.FRAME ~= nil then
		F.FRAME:Show(false)
		Component.RemoveFrame(F.FRAME)
	end
end

-- Remove every bolt/countdown and forget every Fortify end time.
function DEP_FB.ClearAll()
	local keys = {}
	for key in pairs(DEP_FB.marks) do table.insert(keys, key) end
	for _, key in ipairs(keys) do DEP_FB.RemoveMark(key) end
	DEP_FB.ends = {}
end

-- Called for every ON_ABILITY_USED. If it is Fortify, stamp the end time on
-- each of your own active deployables within the test ring radius.
function DEP_FB.OnAbilityUsed(args)
	if DEPLOYABLES.Enabled == false then return end
	if args == nil or args.id == nil then return end
	if not DEP_FB.IsFortify(args.id) then return end
	local duration = DEP_FB.Duration(args.id)
	if duration == nil then return end   -- no Buff Duration found: show nothing (same as the Action Bar)
	local radius = DEP_TR.ClampRadius(DEPLOYABLES.TestRingRadius)
	local endTime = DEP_Now() + duration * 1000
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil and not row.estimated then
			local dist = DEP_FB.GroundDistance(row.id)
			if dist ~= nil and dist <= radius then
				DEP_FB.ends[tostring(row.id)] = endTime   -- re-cast refreshes the timer
			end
		end
	end
	DEP_FB.SyncAll()
end

-- Keep one bolt + countdown on each own deployable whose Fortify time is still running.
function DEP_FB.SyncAll()
	if DEPLOYABLES.Enabled == false then
		DEP_FB.ClearAll()
		return
	end
	local now = DEP_Now()
	local alive = {}
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil then alive[tostring(row.id)] = row.id end
	end
	local keys = {}
	for key in pairs(DEP_FB.ends) do table.insert(keys, key) end
	for _, key in ipairs(keys) do
		local endTime = DEP_FB.ends[key]
		if alive[key] == nil or endTime == nil or endTime - now <= 0 then
			-- expired, or the deployable died / despawned
			DEP_FB.ends[key] = nil
			DEP_FB.RemoveMark(key)
		else
			local F = DEP_FB.marks[key]
			if F == nil or tostring(F.entityId) ~= key then
				if F ~= nil then DEP_FB.RemoveMark(key) end
				F = DEP_FB.Create(key, alive[key])
			end
			local text = tostring(math.ceil((endTime - now) / 1000 - 0.001))
			if F.TEXT ~= nil and F.SHOWN_TEXT ~= text then
				F.TEXT:SetText(text)
				for _, o in ipairs(F.OUTLINE or {}) do
					if o ~= nil then o:SetText(text) end
				end
				F.SHOWN_TEXT = text
				DEP_FB.Layout(F, text)   -- keep the bolt + number pair centered
			end
			-- hide while the 3D UI Max Range hides this deployable's marker
			local show = DEP_WF.DistanceTo(F.entityId)
			local maxRange = tonumber(DEPLOYABLES.Range3D) or 50
			local visible = not (show ~= nil and maxRange > 0 and show > maxRange)
			if F.VISIBLE ~= visible then
				F.FRAME:Show(visible)
				F.VISIBLE = visible
			end
		end
	end
	-- marks whose timer is gone
	local stale = {}
	for key in pairs(DEP_FB.marks) do
		if DEP_FB.ends[key] == nil then table.insert(stale, key) end
	end
	for _, key in ipairs(stale) do DEP_FB.RemoveMark(key) end
end

-- ##########################################################################
-- Healing Generator: spinning 3D holographic ribbon ring on the ground
-- Same proven ribbon ring that used to be drawn around Restock Stations
-- (archived Dec 23, 2026 in docs/restock-station-ring-archive), now drawn ONLY
-- around your Healing Generators. Restock / Supply Stations do not get it back.
-- 32 upright panels (plus 32 facing inward) sit on the circle, and a shared
-- timer moves them around it (4 deg/s, Half Frame Rate, max 60 moves a second).
-- The icons on the band alternate the green health "+" and the white knife.
-- Radius: "Ring Radius (m)" (3D Indicators > Healing Generator), default 11.25 m
-- (the Healing Generator range). The other ring settings are the old defaults.
-- ##########################################################################
DEP_HG = {
	rings = {},      -- key -> ring { entityId, PARTS, FRAME }
	stations = {},   -- key -> entity id of Healing Generators that should have a ribbon
	PX_PER_M = 64,   -- exact engine scale (measured 63.967 +/- 0.018 px/m); scale = 1.0
	TEX_PX_PER_M = 64, -- pixel density used for SetBounds/icons; anchor scale converts back to exact meters
	PANELS = 32,     -- upright panels around the ring (each gets an inward copy)
	BAND_M = 0.40,   -- height of the ribbon band in meters (old default)
	LIFT_M = -0.20,  -- ring height lift in meters (old default)
	DEG_PER_SEC = 4, -- spin speed (old default)
	TICK = 0.067,    -- spin update interval (~15 Hz), used when the refresh mode is 15 Hz
	SEG = 1 / 60,    -- Full Frame Rate: shortest engine glide (s)
	MAX_HZ_MS = 1000 / 60 - 1, -- 60 Hz cap
	WD_EVERY = 250,  -- safety-net watchdog runs this often (ms)
	REFRESH = "half", -- Half Frame Rate (old default)
	RADIUS_DEFAULT = 5.0,    -- Tier 1 Healing Generator range, used until the live module Range is known
	RADIUS_MIN = 2,
	RADIUS_MAX = 25,
	ICON_MULT = 1.75, -- icon count multiplier (old default), always an even count
	RING_ALPHA = 0.70,   -- band and border opacity (old default 70%)
	ICON_ALPHA = 0.95,   -- icon opacity (old default 95%)
	RING_TINT = "#2BB742",   -- band colour (old default)
	HEALTH_TINT = "#44FF66", -- health "+" colour (old default)
	KNIFE_TINT = "#FFFFFF",  -- knife colour: white, like the overhead knife
	TRANSLATION_IN_LOCAL_SPACE = false,
	SPIN_CB = nil,
	LAST_T = nil,
}

function DEP_HG.ClampRadius(val)
	local r = tonumber(val)
	if r == nil then r = DEP_HG.RADIUS_DEFAULT end
	return math.max(DEP_HG.RADIUS_MIN, math.min(DEP_HG.RADIUS_MAX, r))
end

-- Ring thickness (band height) and ground offset from the options.
function DEP_HG.Band()
	local v = tonumber(DEPLOYABLES.HealingRingThickness)
	if v == nil then v = DEP_HG.BAND_M end
	return math.max(0.10, math.min(2.00, v))
end

-- Ground offset slider: 0 = the current ring height (LIFT_M), -1 to +5 m from there.
-- Ground offset slider value: snap to 0.1 m steps, keep between -1 and 5.
function DEP_HG.ClampOffset(val)
	local v = tonumber(val)
	if v == nil then v = 0 end
	v = math.floor(v * 10 + 0.5) / 10
	return math.max(-1, math.min(5, v))
end

-- Ground offset slider: 0 = the current ring height (LIFT_M), -1 to +5 m from there.
function DEP_HG.Offset()
	return DEP_HG.LIFT_M + DEP_HG.ClampOffset(DEPLOYABLES.HealingRingOffset)
end

-- Live scaled Range of the equipped Healing Generator module when known,
-- otherwise 5.00 m (Tier 1). There is no radius slider any more.
function DEP_HG.Radius()
	local live = nil
	if DEP_HGR ~= nil then live = DEP_HGR.LiveRange() end
	local r, source
	if live ~= nil then
		r, source = DEP_HG.ClampRadius(live), "module"
	else
		r, source = DEP_HG.RADIUS_DEFAULT, "tier 1 default"
	end
	if DEP_HGR ~= nil then
		DEP_HGR.appliedRadius = r
		if DEP_HGR.lastRadius ~= r or DEP_HGR.lastSource ~= source then
			DEP_HGR.lastRadius, DEP_HGR.lastSource = r, source
			if DEP_DBG ~= nil and DEP_DBG.On() then
				DEP_DBG.Line("healing ring radius=" .. tostring(r) .. " source=" .. source)
			end
		end
	end
	return r
end

-- Find your Healing Generators (tracked in the Deployables list).
function DEP_HG.Scan()
	local found = {}
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil and DEP_IsHealingRow(row) then
			local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(row.id) or nil
			if status == nil or status.state ~= "dead" then
				found[tostring(row.id)] = row.id
			end
		end
	end
	-- other players' friendly Healing Generators (same scan as the knife icon):
	-- ring only, never a timer circle. Ones already tracked as yours keep your ring.
	DEP_HG.others = {}
	if DEP_WF ~= nil and DEP_WF.ScanHealing ~= nil then
		DEP_WF.ScanHealing()
		for key, entityId in pairs(DEP_WF.healings or {}) do
			if found[key] == nil and DEPLOYABLES.List[key] == nil then
				found[key] = entityId
				DEP_HG.others[key] = true
			end
		end
	end
	DEP_HG.stations = found
end

-- Range of another player's Healing Generator.
-- Looks for a range/radius field on the entity info or status (also inside a nested
-- stats / stats_list table), then on the source ability info (Player.GetAbilityInfo /
-- Game.GetAbilityInfo with sourceAbilityId) and the item info (Game.GetItemInfoByType
-- with itemTypeId / itemId / deployableTypeId). The other player's module is not
-- available through lib_WebCache (that only has your own loadout). When nothing
-- plausible is found the Tier 1 default (5.00 m) is used.
DEP_HG.RANGE_FIELDS = { "range", "radius", "Range", "Radius", "aoe", "aoeRadius", "effectRadius", "effect_radius" }
DEP_HG.RANGE_NESTED = { "stats", "stats_list", "statsList" }

-- First plausible range field in table t. Returns value, field path or nil.
function DEP_HG.RangeIn(t, prefix)
	if type(t) ~= "table" then return nil end
	for _, f in ipairs(DEP_HG.RANGE_FIELDS) do
		local v = tonumber(t[f])
		if v ~= nil and v >= DEP_HG.RADIUS_MIN and v <= DEP_HG.RADIUS_MAX then
			return v, prefix .. "." .. f
		end
	end
	for _, n in ipairs(DEP_HG.RANGE_NESTED) do
		local sub = t[n]
		if type(sub) == "table" then
			for _, f in ipairs(DEP_HG.RANGE_FIELDS) do
				local v = tonumber(sub[f])
				if v ~= nil and v >= DEP_HG.RADIUS_MIN and v <= DEP_HG.RADIUS_MAX then
					return v, prefix .. "." .. n .. "." .. f
				end
			end
		end
	end
	return nil
end

function DEP_HG.OtherRange(entityId)
	local info = (type(Game.GetTargetInfo) == "function") and Game.GetTargetInfo(entityId) or nil
	local status = (type(Game.GetTargetStatus) == "function") and Game.GetTargetStatus(entityId) or nil
	local v, path = DEP_HG.RangeIn(info, "info")
	if v ~= nil then return v, "api:" .. path end
	v, path = DEP_HG.RangeIn(status, "status")
	if v ~= nil then return v, "api:" .. path end
	local abId = type(info) == "table" and info.sourceAbilityId or nil
	if abId ~= nil then
		if Player ~= nil and type(Player.GetAbilityInfo) == "function" then
			v, path = DEP_HG.RangeIn(Player.GetAbilityInfo(abId), "Player.GetAbilityInfo")
			if v ~= nil then return v, "ability:" .. path end
		end
		if type(Game.GetAbilityInfo) == "function" then
			v, path = DEP_HG.RangeIn(Game.GetAbilityInfo(abId), "Game.GetAbilityInfo")
			if v ~= nil then return v, "ability:" .. path end
		end
	end
	if type(info) == "table" and type(Game.GetItemInfoByType) == "function" then
		for _, f in ipairs({ "itemTypeId", "itemId", "deployableTypeId" }) do
			local it = info[f]
			if it ~= nil then
				v, path = DEP_HG.RangeIn(Game.GetItemInfoByType(it), "Game.GetItemInfoByType(" .. f .. ")")
				if v ~= nil then return v, "item:" .. path end
			end
		end
	end
	return DEP_HG.RADIUS_DEFAULT, "default:" .. string.format("%.2f", DEP_HG.RADIUS_DEFAULT)
end

-- Put one panel on the circle: angle a (radians), yaw (degrees), radius.
function DEP_HG.PlacePanel(P, a, yaw, radius, z, dur)
	local x = radius * math.cos(a)
	local y = radius * math.sin(a)
	if DEP_HG.TRANSLATION_IN_LOCAL_SPACE then
		local r = math.rad(yaw)
		local c, s = math.cos(r), math.sin(r)
		x, y = x * c + y * s, -x * s + y * c
	end
	if dur ~= nil and P.ANCHOR.ParamTo ~= nil then
		P.ANCHOR:ParamTo("translation", {x=x, y=y, z=z}, dur, 0, "linear")
		P.ANCHOR:ParamTo("rotation", {axis={x=0, y=0, z=1}, angle=yaw}, dur, 0, "linear")
		P.GLIDING = true
		return
	elseif P.GLIDING then
		if P.ANCHOR.ParamTo ~= nil then
			P.ANCHOR:ParamTo("translation", {x=x, y=y, z=z}, 0)
			P.ANCHOR:ParamTo("rotation", {axis={x=0, y=0, z=1}, angle=yaw}, 0)
		end
		P.GLIDING = nil
	end
	P.ANCHOR:SetParam("translation", {x=x, y=y, z=z})
	P.ANCHOR:SetParam("rotation", {axis={x=0, y=0, z=1}, angle=yaw})
end

-- Radius of one ring: your own Healing Generators use your module Range (or Tier 1),
-- other players' Healing Generators use their own detected range or Tier 1.
function DEP_HG.RingRadius(R)
	if R ~= nil and R.OTHER then
		return R.RADIUS or DEP_HG.RADIUS_DEFAULT, R.RANGE_SOURCE or "default"
	end
	return DEP_HG.Radius()
end

-- Move every panel of a ring to its place for the ring's current base angle.
function DEP_HG.Layout(R, baseOverride, dur)
	if R == nil or R.PARTS == nil then return end
	local n = DEP_HG.PANELS
	local radius = DEP_HG.RingRadius(R)
	-- band bottom sits at the lift height
	local z = DEP_HG.Offset() + DEP_HG.Band() * 0.5
	local base = baseOverride or R.BASE or 0
	for k, P in ipairs(R.PARTS) do
		local i = math.floor((k - 1) / 2)
		local deg = base + i * 360 / n
		-- the game turns Z rotations the opposite way from the circle angle
		local yaw = 90 - deg + P.EXTRA
		DEP_HG.PlacePanel(P, math.rad(deg), yaw, radius, z, dur)
	end
end

function DEP_HG.ClockMs()
	if System ~= nil and System.GetClientTime ~= nil then
		return tonumber(System.GetClientTime())
	end
	return nil
end

function DEP_HG.SpinInterval()
	if DEP_HG.REFRESH == "15" then return DEP_HG.TICK end
	return 0.001   -- next frame; every 2nd frame moves the ring
end

-- Seconds since the previous spin tick, from the millisecond game clock.
function DEP_HG.StepDt(nowMs, interval)
	local dt = interval
	if DEP_HG.LAST_T ~= nil and nowMs ~= nil then
		local d = (nowMs - DEP_HG.LAST_T) / 1000
		if d > 0 and d <= 0.5 then
			dt = d
		elseif d > 0.5 then
			dt = interval   -- long freeze: carry on at normal speed instead of jumping ahead
		else
			dt = (d == 0) and 0 or interval
		end
	end
	if nowMs ~= nil then DEP_HG.LAST_T = nowMs end
	return dt
end

-- True if the entity is gone from the world (same checks as DEP_UpdateRow).
function DEP_HG.EntityGone(entityId)
	if entityId == nil then return false end
	local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(entityId) or nil
	if status ~= nil and status.state == "dead" then return true end
	local info = Game.GetTargetInfo ~= nil and Game.GetTargetInfo(entityId) or nil
	if info == nil and Game.IsTargetAvailable ~= nil and not Game.IsTargetAvailable(entityId) then return true end
	return false
end

-- Safety net, run by the spin timer every 0.25 s:
--  * if the main update loop has not run for 2 s, start it again;
--  * if a Healing Generator is gone, remove its ribbon right away.
function DEP_HG.Watchdog()
	local now = DEP_Now()
	local last = DEPLOYABLES.LastTick
	if last ~= nil and now - last > 2000 and DEPLOYABLES.Timer ~= nil and DEP_Tick ~= nil then
		DEPLOYABLES.LastTick = now
		DEPLOYABLES.Timer:Cancel()
		DEPLOYABLES.Timer:Schedule(0.25)
	end
	local gone = {}
	for tag, R in pairs(DEP_HG.rings) do
		if DEP_HG.EntityGone(R.entityId) then table.insert(gone, tag) end
	end
	for _, tag in ipairs(gone) do DEP_HG.Remove(tag) end
end

function DEP_HG.SpinTick()
	local nowMs = DEP_HG.ClockMs()
	local mode = DEP_HG.REFRESH
	-- Half Frame Rate: on every 2nd frame do nothing except ask for the next frame
	if mode == "half" and DEP_HG.HALF_SKIP then
		DEP_HG.HALF_SKIP = false
		if next(DEP_HG.rings) ~= nil and DEP_HG.SPIN_CB ~= nil then
			DEP_HG.SPIN_CB:Schedule(0.001)
		end
		return
	end
	DEP_HG.HALF_SKIP = (mode == "half")
	-- 60 Hz cap
	if mode ~= "15" and nowMs ~= nil and DEP_HG.LAST_MOVE_MS ~= nil then
		local since = nowMs - DEP_HG.LAST_MOVE_MS
		if since >= 0 and since < DEP_HG.MAX_HZ_MS then
			DEP_HG.HALF_SKIP = false
			if next(DEP_HG.rings) ~= nil and DEP_HG.SPIN_CB ~= nil then
				DEP_HG.SPIN_CB:Schedule(0.001)
			end
			return
		end
	end
	DEP_HG.LAST_MOVE_MS = nowMs
	if DEP_HG.WD_MS == nil or nowMs == nil or nowMs - DEP_HG.WD_MS >= DEP_HG.WD_EVERY or nowMs < DEP_HG.WD_MS then
		DEP_HG.WD_MS = nowMs
		DEP_HG.Watchdog()
	end
	local interval = DEP_HG.SpinInterval()
	local dt = DEP_HG.StepDt(nowMs, interval)
	local dps = DEP_HG.DEG_PER_SEC
	local any = false
	for _, R in pairs(DEP_HG.rings) do
		any = true
		if R.RANGE_SHOWN ~= false then
			if dps ~= 0 then
				R.BASE = (R.BASE or 0) + dps * dt
				DEP_HG.Layout(R)
				R.STOPPED = nil
			elseif not R.STOPPED then
				DEP_HG.Layout(R)
				R.STOPPED = true
			end
		end
	end
	if any and DEP_HG.SPIN_CB ~= nil then
		DEP_HG.SPIN_CB:Schedule(interval)
	end
end

function DEP_HG.StartSpin()
	if DEP_HG.SPIN_CB == nil then
		DEP_HG.SPIN_CB = Callback2.Create()
		DEP_HG.SPIN_CB:Bind(DEP_HG.SpinTick)
	end
	if not DEP_HG.SPIN_CB:Pending() then
		DEP_HG.LAST_T = DEP_HG.ClockMs()
		DEP_HG.SPIN_CB:Schedule(DEP_HG.SpinInterval())
	end
end

function DEP_HG.StopSpinIfIdle()
	if DEP_HG.SPIN_CB ~= nil and next(DEP_HG.rings) == nil then
		DEP_HG.SPIN_CB:Cancel()
	end
end

-- One upright panel: TrackingFrame, world scene, own anchor bound to the generator base.
function DEP_HG.MakePanel(R, extra, wpx, hpx)
	local P = { EXTRA = extra }
	P.FRAME = Component.CreateFrame("TrackingFrame")
	P.FRAME:SetBounds(-wpx / 2, -hpx / 2, wpx, hpx)
	P.FRAME:SetScene("world")
	P.FRAME:SetParam("cullalpha", 0)   -- walls and objects hide the parts behind them (old default)
	P.ANCHOR = P.FRAME:GetAnchor()
	P.ANCHOR:BindToEntity(R.entityId)
	local s = (DEP_HG.PX_PER_M or 64) / (DEP_HG.TEX_PX_PER_M or 64)
	P.ANCHOR:SetParam("scale", {x=s, y=s, z=s})
	P.GROUP = Component.CreateWidget("world_dep_ribbon_panel", P.FRAME)
	P.FILL = P.GROUP:GetChild("fill")
	P.TOP = P.GROUP:GetChild("top")
	P.BOTTOM = P.GROUP:GetChild("bottom")
	P.ICON = P.GROUP:GetChild("icon")
	if P.ICON ~= nil then P.ICON:Show(false) end
	P.FRAME:Show(true)
	return P
end

function DEP_HG.Create(tag, entityId, other)
	local R = { tag = tag, entityId = entityId, PARTS = {}, BASE = 0, OTHER = other == true }
	if R.OTHER then R.RADIUS, R.RANGE_SOURCE = DEP_HG.OtherRange(entityId) end
	DEP_HG.rings[tag] = R
	DEP_HG.BuildPanels(R)
	DEP_HG.Apply(R)
	DEP_WF.ApplyRange(R)
	DEP_HG.StartSpin()
	return R
end

-- 32 panels facing outward + 32 facing inward (so the band shows from both sides).
function DEP_HG.BuildPanels(R)
	DEP_HG.ClearPanels(R)
	local n = DEP_HG.PANELS
	local radius = DEP_HG.RingRadius(R)
	local texPpm = DEP_HG.TEX_PX_PER_M or 64
	local wpx = 2 * radius * math.tan(math.pi / n) * texPpm
	local hpx = DEP_HG.Band() * texPpm
	-- icons: alternate health "+" and knife, always an even count
	local count = 0
	if DEP_HG.ICON_MULT > 0 then
		local raw = math.floor(((2 * math.pi * radius) / 3.8) * DEP_HG.ICON_MULT + 0.5)
		count = math.floor((raw + 1) / 2) * 2
		if count < 2 then count = 2 end
		if count > n then count = n end
	end
	local iconAt = {}
	for k = 0, count - 1 do
		local idx = math.floor(k * n / count) + 1
		iconAt[idx] = (k % 2 == 0) and "health" or "knife"
	end
	local isize = math.max(8, math.floor(math.min(wpx * 0.68, hpx * 0.78)))
	for i = 1, n do
		for _, extra in ipairs({0, 180}) do
			local P = DEP_HG.MakePanel(R, extra, wpx, hpx)
			P.ICON_KIND = iconAt[i]
			-- The inward copy (extra 180) is turned around, so a knife on it shows
			-- mirrored behind the outward knife and the two make an X. Put the knife
			-- only on the outward panel. The health "+" looks the same mirrored, so it
			-- stays on both sides.
			if extra == 180 and iconAt[i] == "knife" then
				P.ICON_KIND = nil
			end
			if P.ICON ~= nil and P.ICON_KIND ~= nil then
				P.ICON:SetDims("center-x:50%; center-y:50%; width:" .. isize .. "; height:" .. isize)
				if P.ICON.SetTexture ~= nil then
					P.ICON:SetTexture(P.ICON_KIND == "health" and "dep_ring_health" or "dep_ring_healing_knife")
				end
				P.ICON:Show(true)
			end
			table.insert(R.PARTS, P)
		end
	end
	R.ICON_COUNT = count
	R.RADIUS_BUILT = radius
	R.BAND_BUILT = DEP_HG.Band()
	R.FRAME = R.PARTS[1] and R.PARTS[1].FRAME or nil
	R.RANGE_SHOWN = nil
	DEP_HG.Layout(R)
end

function DEP_HG.ClearPanels(R)
	for _, P in ipairs(R.PARTS or {}) do
		if P.ANCHOR ~= nil then P.ANCHOR:BindToEntity(nil) end
		if P.GROUP ~= nil then Component.RemoveWidget(P.GROUP) end
		if P.FRAME ~= nil then
			P.FRAME:Show(false)
			Component.RemoveFrame(P.FRAME)
		end
	end
	R.PARTS = {}
	R.FRAME = nil
end

-- Radius, colour and opacity.
function DEP_HG.Apply(R)
	if R == nil then return end
	if R.RADIUS_BUILT ~= DEP_HG.RingRadius(R) or R.BAND_BUILT ~= DEP_HG.Band() then DEP_HG.BuildPanels(R) end
	DEP_HG.Layout(R)
	for _, P in ipairs(R.PARTS) do
		if P.FILL ~= nil then
			P.FILL:SetParam("tint", DEP_HG.RING_TINT)
			P.FILL:SetParam("alpha", DEP_HG.RING_ALPHA * 0.35)
		end
		if P.TOP ~= nil then
			P.TOP:SetParam("tint", DEP_HG.RING_TINT)
			P.TOP:SetParam("alpha", DEP_HG.RING_ALPHA)
		end
		if P.BOTTOM ~= nil then
			P.BOTTOM:SetParam("tint", DEP_HG.RING_TINT)
			P.BOTTOM:SetParam("alpha", DEP_HG.RING_ALPHA)
		end
		if P.ICON ~= nil and P.ICON_KIND ~= nil then
			P.ICON:SetParam("tint", (P.ICON_KIND == "health") and DEP_HG.HEALTH_TINT or DEP_HG.KNIFE_TINT)
			P.ICON:SetParam("alpha", DEP_HG.ICON_ALPHA)
		end
	end
	DEP_WF.ApplyRange(R)
end

function DEP_HG.ApplyAll()
	for _, R in pairs(DEP_HG.rings) do
		DEP_HG.Apply(R)
	end
end

function DEP_HG.Remove(tag)
	local R = DEP_HG.rings[tag]
	if R == nil then return end
	DEP_HG.rings[tag] = nil
	DEP_HG.ClearPanels(R)
	DEP_HG.StopSpinIfIdle()
end

function DEP_HG.RemoveAll()
	local keys = {}
	for tag in pairs(DEP_HG.rings) do table.insert(keys, tag) end
	for _, tag in ipairs(keys) do DEP_HG.Remove(tag) end
end

function DEP_HG.SyncAll()
	if DEPLOYABLES.Enabled == false or DEPLOYABLES.HealingRing == false then
		DEP_HG.RemoveAll()
		return
	end
	DEP_HG.Scan()
	local gone = {}
	for tag, R in pairs(DEP_HG.rings) do
		if DEP_HG.stations[tag] == nil or R.entityId ~= DEP_HG.stations[tag] then
			table.insert(gone, tag)
		end
	end
	for _, tag in ipairs(gone) do DEP_HG.Remove(tag) end
	for tag, entityId in pairs(DEP_HG.stations) do
		local R = DEP_HG.rings[tag]
		local other = DEP_HG.others ~= nil and DEP_HG.others[tag] == true
		if R ~= nil and (R.OTHER == true) ~= other then
			-- an unowned generator became tracked as yours (or the other way): rebuild once
			DEP_HG.Remove(tag)
			R = nil
		end
		if R == nil then
			R = DEP_HG.Create(tag, entityId, other)
		end
		if other then
			local r, source = DEP_HG.OtherRange(entityId)
			if R.RADIUS ~= r or R.RANGE_SOURCE ~= source then
				R.RADIUS, R.RANGE_SOURCE = r, source
				DEP_HG.Apply(R)
			end
		end
	end
	for _, R in pairs(DEP_HG.rings) do
		DEP_WF.ApplyRange(R)
	end
end

-- ##########################################################################
-- Healing Generator: live scaled Range from the equipped module
-- Same proven source as the InfoBucket buff timers (garage_slot + gear_items):
-- the "garage_slot" feed lists the equipped ability modules (ability slots 1-3 =
-- slot_type_id 7-9, slot 4 = 6), and the "gear_items" feed has each copy's
-- attribute_modifiers. Game.GetItemInfoByType(sdb, modifiers) returns that copy's
-- real scaled stats. The Healing Generator's "Range" stat is the ring radius.
-- If the module data is not loaded yet, 5.00 m (Tier 1) is used.
-- ##########################################################################
DEP_HGR = {
	loadouts = nil,
	gear = {},
	subscribed = false,
	lastRadius = nil,
	lastSource = nil,
	SLOT_TO_GARAGE_TYPE = { [1] = "7", [2] = "8", [3] = "9", [4] = "6" },
	-- Healing Generator items (ARES-35 lib_Items.lua): 75829 and 81465-81468
	ITEMS = { ["75829"] = true, ["81465"] = true, ["81466"] = true, ["81467"] = true, ["81468"] = true },
}

function DEP_HGR.OnGarageSlot(resp, err)
	if err or type(resp) ~= "table" then return end
	DEP_HGR.loadouts = resp
	DEP_HGR.Changed()
end

function DEP_HGR.OnGearItems(resp, err)
	if err or type(resp) ~= "table" then return end
	local map = {}
	for _, itm in pairs(resp) do
		if type(itm) == "table" then
			local g = itm.item_id or itm.item_guid
			if g ~= nil then map[tostring(g)] = itm end
		end
	end
	DEP_HGR.gear = map
	DEP_HGR.Changed()
end

function DEP_HGR.Subscribe()
	if DEP_HGR.subscribed then return end
	if WebCache == nil or type(WebCache.MakeUrl) ~= "function" or type(WebCache.Subscribe) ~= "function" then return end
	if Player == nil or type(Player.GetCharacterId) ~= "function" then return end
	local charId = Player.GetCharacterId()
	if not charId or tostring(charId) == "" then return end
	local gUrl = WebCache.MakeUrl("garage_slot", charId)
	local iUrl = WebCache.MakeUrl("gear_items", charId)
	if gUrl then
		WebCache.Subscribe(gUrl, DEP_HGR.OnGarageSlot, false)
		if type(WebCache.QuickUpdate) == "function" then WebCache.QuickUpdate(gUrl) end
	end
	if iUrl then
		WebCache.Subscribe(iUrl, DEP_HGR.OnGearItems, false)
		if type(WebCache.QuickUpdate) == "function" then WebCache.QuickUpdate(iUrl) end
	end
	DEP_HGR.subscribed = (gUrl ~= nil)
end

-- attribute_modifiers -> { {id=, value=}, ... } (same as InfoBucket)
function DEP_HGR.FormatAttrMods(mods)
	if type(mods) ~= "table" then return nil end
	local attr = {}
	for k, v in pairs(mods) do
		if type(v) == "table" then
			local id = v.id or v.stat_id or v.attribute_id
			if id ~= nil and v.value ~= nil then attr[#attr + 1] = { id = id, value = v.value } end
		elseif v ~= nil then
			attr[#attr + 1] = { id = k, value = v }
		end
	end
	if #attr == 0 then return nil end
	return attr
end

function DEP_HGR.CurrentLoadout()
	local list = DEP_HGR.loadouts
	if type(list) ~= "table" then return nil end
	local curId = nil
	if Player ~= nil and type(Player.GetCurrentLoadoutId) == "function" then curId = Player.GetCurrentLoadoutId() end
	local first = nil
	for _, raw in pairs(list) do
		if type(raw) == "table" and type(raw.equipped_slots) == "table" then
			if curId ~= nil and raw.id ~= nil and tostring(raw.id) == tostring(curId) then return raw end
			if first == nil and (raw.garage_type == nil or raw.garage_type == "battleframe") then first = raw end
		end
	end
	return first
end

-- "Range" stat (meters) from a scaled item info table, or nil.
function DEP_HGR.RangeFromInfo(info)
	if type(info) ~= "table" or type(info.attributes) ~= "table" then return nil end
	for _, a in pairs(info.attributes) do
		if type(a) == "table" then
			local label = a.display_name or a.name
			if type(label) == "string" and string.lower(label) == "range" then
				local v = tonumber(a.value)
				if v ~= nil and v > 0 then return v end
			end
		end
	end
	return nil
end

-- Live scaled Range of the equipped Healing Generator, or nil if not known (yet).
-- Scaled item info of the equipped Healing Generator module, or nil if not known (yet).
function DEP_HGR.ScaledInfo()
	DEP_HGR.Subscribe()
	local gl = DEP_HGR.CurrentLoadout()
	if gl == nil then return nil end
	for slot = 1, 4 do
		local st = DEP_HGR.SLOT_TO_GARAGE_TYPE[slot]
		for _, es in pairs(gl.equipped_slots) do
			if type(es) == "table" and tostring(es.slot_type_id) == st then
				local guid = es.item_guid
				local sdb = es.item_sdb_id or es.sdb_id or es.item_type_id
				local rec = guid ~= nil and DEP_HGR.gear[tostring(guid)] or nil
				if type(rec) == "table" and (rec.item_sdb_id or rec.sdb_id) then sdb = rec.item_sdb_id or rec.sdb_id end
				if sdb ~= nil and DEP_HGR.ITEMS[tostring(tonumber(sdb) or sdb)] and type(rec) == "table" then
					local attr = DEP_HGR.FormatAttrMods(rec.attribute_modifiers or rec.attributeModifiers)
					if attr ~= nil and Game ~= nil and type(Game.GetItemInfoByType) == "function" then
						local info = Game.GetItemInfoByType(tonumber(sdb), attr)
						if type(info) == "table" then return info, sdb end
					end
				end
			end
		end
	end
	return nil
end

-- Live scaled Range of the equipped Healing Generator, or nil if not known (yet).
function DEP_HGR.LiveRange()
	local info, sdb = DEP_HGR.ScaledInfo()
	if info == nil then return nil end
	local r = DEP_HGR.RangeFromInfo(info)
	if r ~= nil then return r, sdb end
	return nil
end

-- Duration stat (seconds) from a scaled item info table, or nil.
-- Looks for "Deployable Duration" first, then "Duration", "Lifetime" or "Life Time".
DEP_HGR.DURATION_LABELS = { "deployable duration", "duration", "lifetime", "life time" }
function DEP_HGR.DurationFromInfo(info)
	if type(info) ~= "table" or type(info.attributes) ~= "table" then return nil end
	for _, want in ipairs(DEP_HGR.DURATION_LABELS) do
		for _, a in pairs(info.attributes) do
			if type(a) == "table" then
				local label = a.display_name or a.name
				if type(label) == "string" and string.lower(label) == want then
					local v = tonumber(a.value)
					if v ~= nil and v > 0 then return v, label end
				end
			end
		end
	end
	return nil
end

-- Duration to use for a Healing Generator on Auto: module scaled duration, else 16 s (Tier 1).
function DEP_HGR.HealingDuration()
	local info = DEP_HGR.ScaledInfo()
	local d, label = nil, nil
	if info ~= nil then d, label = DEP_HGR.DurationFromInfo(info) end
	local source = "module"
	if d == nil then
		d, source = 16, "tier 1 default"
	end
	if DEP_HGR.lastDuration ~= d or DEP_HGR.lastDurSource ~= source then
		DEP_HGR.lastDuration, DEP_HGR.lastDurSource = d, source
		if DEP_DBG ~= nil and DEP_DBG.On() then
			local extra = ""
			if label ~= nil then extra = " stat=" .. tostring(label) end
			if info ~= nil and label == nil then extra = " stats: " .. DEP_HGR.AttrText(info) end
			DEP_DBG.Line("healing duration=" .. tostring(d) .. " source=" .. source .. extra)
		end
	end
	return d
end

-- All attribute labels and values of an item info (debug help to find the stat name).
function DEP_HGR.AttrText(info)
	if type(info) ~= "table" or type(info.attributes) ~= "table" then return "(none)" end
	local parts = {}
	for _, a in pairs(info.attributes) do
		if type(a) == "table" then
			table.insert(parts, tostring(a.display_name or a.name) .. "=" .. tostring(a.value))
		end
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

-- Feed arrived or changed: resize the rings if the radius changed.
function DEP_HGR.Changed()
	if DEP_HG == nil then return end
	local beforeDur = DEP_HGR.lastDuration
	local before = DEP_HGR.appliedRadius
	local r = DEP_HG.Radius()
	if r ~= before then
		DEP_HG.ApplyAll()
	end
	-- duration: update tracked Healing Generators when the module duration changes
	local d = DEP_HGR.HealingDuration()
	if d ~= beforeDur and DEP_DUR ~= nil and DEP_DUR.Refresh ~= nil then
		DEP_DUR.Refresh()
	end
end
