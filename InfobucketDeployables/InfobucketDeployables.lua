-- ##########################################################################
-- InfoBucket Deployables (standalone addon component)
-- ##########################################################################

require "unicode"
require "math"
require "string"
require "table"
require "lib/lib_Colors"
require "lib/lib_InterfaceOptions"
require "lib/lib_Callback2"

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
	GroundRing = true,        -- Enable Restock / Supply Ground Ring
	GroundRingSupply = true,  -- Include Supply Station
	GroundRingRadius = 5.5,   -- Ring Radius (m) (matches Restock Station skill range)
	GroundRingLift = -0.20,   -- Ring Height Lift (m)
	GroundRingBandSize = 0.40,-- Ring Band Size (m): height of the ribbon band
	GroundRingOpacity = 70,     -- Ring Opacity (%)
	GroundRingIconOpacity = 95, -- Icon Opacity (%)
	GroundRingColor = {tint = "2BB742", alpha = 1}, -- Ring Color
	GroundRingHealthIconColor = {tint = "44FF66", alpha = 1}, -- Health (+) icon color on ground ring
	GroundRingAmmoIconColor = {tint = "FFCC33", alpha = 1},   -- Ammo icon color on ground ring
	GroundRingIconMult = 1.75, -- Multiplier for icon count on the ground ring (always rounded to even)
	GroundRingThroughWalls = false, -- Show ground ring through walls/objects (cullalpha 1 vs 0)
	GroundRingSpinSpeed = 4, -- Ring spin speed in deg/s (0 = stopped, negative = reverse)
	GroundRingRefreshRate = "half", -- Ring spin refresh rate: "15" (15 Hz), "half" (every 2nd frame, max 60 Hz, default) or "full" (engine glide, max 60 Hz)
	Range3D = 50,             -- 3D UI Max Range (m): hide 3D timers, Restock "+" and ground rings farther than this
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
	["35487"] = { typeId = "899", name = "Sentinel Pod" },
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
	{ "sentinel pod", 180 },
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

-- ---------------------------------------------------------------- Durations subtab
-- One slider per deployable type. The slider starts at the known stock duration.
-- Auto: while the slider is at its stock default (or at 0), the game's live duration
-- is used when the game reports one, otherwise the stock duration.
-- Override: any other value above 0 replaces both the live and the stock duration.
-- keys  = parts of the name (lower case) that identify the type.
-- stock = known stock duration in seconds (from DEP_DURATIONS); nil = not known, shown as 0.
-- inc   = slider step (1, so learned durations like 215s are exact).
DEP_DUR = {
	types = {
		{ id = "DEP_DurHeavyTurret",   label = "Heavy Turret",          keys = { "heavy turret" },                 stock = 600, inc = 1 },
		{ id = "DEP_DurMultiTurret",   label = "Multi-Turret",          keys = { "multi turret", "multi deploy turret" }, stock = 180, inc = 1 },
		{ id = "DEP_DurRocketTurret",  label = "Rocket Turret",         keys = { "rocket turret" },                stock = nil, inc = 1 },
		{ id = "DEP_DurAPTurret",      label = "Anti-Personnel Turret", keys = { "anti-personnel" },               stock = 20,  inc = 1 },
		{ id = "DEP_DurSupplyStation", label = "Supply Station",        keys = { "supply station" },               stock = 45,  inc = 1 },
		{ id = "DEP_DurRestockStation",label = "Restock Station",       keys = { "restock station" },              stock = 45,  inc = 1 },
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
	return t.stock or 0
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
			if row.overtime then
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
			DEP_SetRow(i, DEP_RowTop(i, count), name, timer, row.health or 1, ratio, row.overtime)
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
			}
			IBDEP_CACHE.Apply(key, DEPLOYABLES.List[key])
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
	if row.overtime then duration = 0 end   -- overtime: the circle counts up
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
	-- a start time seen in this session (from placing it) is trusted over the saved one
	if row.spawnKnown and row.created ~= nil and row.created <= entry.start + 500 then return end
	row.created = entry.start
	row.spawnKnown = true
	if (row.ability == nil or row.ability == "") and entry.ability ~= nil and entry.ability ~= "" then
		row.ability = entry.ability
	end
	-- the game's own end time from before the reload (a live report from the game replaces it)
	if entry.liveEnd ~= nil and entry.liveDuration ~= nil and row.liveExpiry == nil then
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
		if row.liveExpiry ~= nil and row.liveDuration ~= nil then
			liveStart = row.liveExpiry - row.liveDuration * 1000
		end
		if (dist == nil or dist <= IBDEP_CACHE.RANGE) and (known or liveStart ~= nil) and not IBDEP_CACHE.IsDead(row.id) then
			local start = known and row.created or liveStart
			table.insert(rows, table.concat({
				IBDEP_CACHE.Clean(row.id), IBDEP_CACHE.Clean(row.name), IBDEP_CACHE.Clean(row.typeName),
				IBDEP_CACHE.Clean(row.ability), string.format("%.0f", start),
				row.duration ~= nil and string.format("%.1f", row.duration) or "",
				row.liveExpiry ~= nil and string.format("%.0f", row.liveExpiry) or "",
				row.liveDuration ~= nil and string.format("%.1f", row.liveDuration) or "",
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
					entry.liveEnd ~= nil and string.format("%.0f", entry.liveEnd) or "",
					entry.liveDuration ~= nil and string.format("%.1f", entry.liveDuration) or "",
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
	end, "InfoBucket Deployables")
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
	if expected == nil and not (DEP_Contains(name, "turret") or DEP_Contains(name, "station") or DEP_Contains(name, "deploy") or DEP_Contains(name, "shield") or DEP_Contains(name, "wall") or DEP_Contains(name, "pod")) then
		return
	end
	table.insert(DEPLOYABLES.Casts, {
		time = now, ability = ability, typeId = expected ~= nil and expected.typeId or nil,
		name = (expected ~= nil and expected.name) or name, multi = multi,
	})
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
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ShowList", label = "Show Deployables List", default = true, tooltip = "Shows the Deployables list on the HUD. When off, the list is hidden, but the timer and health circles above your deployables keep working."})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ShowHealth", label = "Show Health Bar", default = true})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ShowTimer", label = "Show Timer", default = true})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ShowTimerBar", label = "Show Timer Bar", default = true})
if InterfaceOptions.AddColorPicker then
	InterfaceOptions.AddColorPicker({subtab = {"General"}, id = "DEP_TimeBarColor", label = "Time Bar Color", default = {tint = "B8B8B8", alpha = 1},
		tooltip = "Colour of the time bar under the health bar while more than 50% of the deployable's time is left. The Alpha slider makes it see-through."})
	InterfaceOptions.AddColorPicker({subtab = {"General"}, id = "DEP_TimeBarWarnColor", label = "Time Bar Warning Color", default = {tint = "FFDD00", alpha = 1},
		tooltip = "Colour of the time bar when 20% to 50% of the deployable's time is left."})
	InterfaceOptions.AddColorPicker({subtab = {"General"}, id = "DEP_TimeBarLowColor", label = "Time Bar Low Color", default = {tint = "FF3333", alpha = 1},
		tooltip = "Colour of the time bar when less than 20% of the deployable's time is left."})
end
InterfaceOptions.AddChoiceMenu({subtab = {"General"}, id = "DEP_GrowDirection", label = "Grow Direction", default = "up", tooltip = "Up: the list grows upward from the bottom of the box. Down: the list grows downward from the top of the box."})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GrowDirection", val = "down", label = "Down"})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GrowDirection", val = "up", label = "Up"})
InterfaceOptions.AddSlider({subtab = {"General"}, id = "DEP_Width", label = "Width", default = 260, min = 180, max = 360, inc = 10})
InterfaceOptions.AddSlider({subtab = {"General"}, id = "DEP_MaxRows", label = "Max Rows", default = 8, min = 3, max = 12, inc = 1})
InterfaceOptions.AddCheckBox({subtab = {"General"}, id = "DEP_ResetPos", label = "Reset position and scale", default = false, tooltip = "Tick this box to put this frame back where it started, at 100% size. Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"General"}})
InterfaceOptions.StartGroup({subtab = {"3D Timers"}, label = "3D Timers"})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_Circles", label = "Show Nameplate Timer Circles", default = true, tooltip = "Show a small circle with the time left above your deployables' nameplates in the world."})
InterfaceOptions.AddChoiceMenu({subtab = {"3D Timers"}, id = "DEP_CircleStyle", label = "Timer Circle Style", default = "both", tooltip = "Both: the outer ring drains during the first half of the time, then the inner ring drains during the second half. Draining Ring: only the ring that empties as time runs out. Solid Ring: only the full ring, which changes colour."})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "both", label = "Both"})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "drain", label = "Draining Ring"})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_CircleStyle", val = "solid", label = "Solid Ring"})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_HideNames", label = "Hide Deployable Names", default = true, tooltip = "Hide the normal nameplate (name and health bar) of deployables that show a 3D timer circle or Restock + in the world, so the name does not overlap it."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_Range3D", label = "3D UI Max Range", default = 50, min = 10, max = 200, inc = 5, suffix = " m", tooltip = "Hide the 3D timer circles, Restock + and ground rings when you are farther than this from the deployable. They come back when you walk closer."})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_TiltCamera", label = "Tilt 3D Timers with Camera", default = false, tooltip = "Off: the 3D timer circles and Restock + stay upright. On: they tilt to face the camera when you look up or down."})
InterfaceOptions.StopGroup({subtab = {"3D Timers"}})
InterfaceOptions.StartGroup({subtab = {"3D Timers"}, label = "Ground Ring"})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_GroundRing", label = "Enable Restock / Supply Ground Ring", default = true, tooltip = "Draws a flat ring on the ground around Restock Stations (yours and friendly ones nearby)."})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_GroundRingSupply", label = "Include Supply Station", default = true, tooltip = "Also draw the ground ring around your Supply Stations."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_GroundRingRadius", label = "Ring Radius (m)", default = 5.5, min = 2, max = 25, inc = 0.5, suffix = " m", tooltip = "Size of the ground ring, from the station to the ring."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_GroundRingLift", label = "Ring Height Lift (m)", default = -0.20, min = -2, max = 3, inc = 0.05, suffix = " m", tooltip = "How far above the ground the ring floats, so it does not flicker with the ground."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_GroundRingBandSize", label = "Ring Band Size (m)", default = 0.40, min = 0.1, max = 2.0, inc = 0.05, suffix = " m", tooltip = "Height (thickness) of the spinning holographic ribbon band."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_GroundRingOpacity", label = "Ring Opacity", default = 70, min = 0, max = 100, inc = 5, suffix = "%", tooltip = "Opacity of the spinning ring band and borders."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_GroundRingIconOpacity", label = "Icon Opacity", default = 95, min = 0, max = 100, inc = 5, suffix = "%", tooltip = "Opacity of the + health and ammo icons on the ring."})
if InterfaceOptions.AddColorPicker then
	InterfaceOptions.AddColorPicker({subtab = {"3D Timers"}, id = "DEP_GroundRingColorPicker", label = "Ring Color", default = {tint = "2BB742", alpha = 1},
		tooltip = "Colour and opacity of the spinning holographic ring band and borders."})
	InterfaceOptions.AddColorPicker({subtab = {"3D Timers"}, id = "DEP_GroundRingHealthIconColor", label = "Health (+) Icon Color", default = {tint = "44FF66", alpha = 1},
		tooltip = "Colour and opacity of the + health icons on the spinning ground ring."})
	InterfaceOptions.AddColorPicker({subtab = {"3D Timers"}, id = "DEP_GroundRingAmmoIconColor", label = "Ammo Icon Color", default = {tint = "FFCC33", alpha = 1},
		tooltip = "Colour and opacity of the ammo icons on the spinning ground ring."})
end
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_GroundRingIconMult", label = "Icon Count Multiplier", default = 1.75, min = 0, max = 4.0, inc = 0.25, suffix = "x", tooltip = "Multiplies how many + and ammo icons appear on the ring. Always rounded to an even number so they alternate evenly (0x hides icons)."})
InterfaceOptions.AddSlider({subtab = {"3D Timers"}, id = "DEP_GroundRingSpinSpeed", label = "Ring Spin Speed", default = 4, min = -90, max = 90, inc = 2, suffix = " deg/s", tooltip = "How fast the holographic ring spins (0 stops it, negative spins the other way)."})
InterfaceOptions.AddChoiceMenu({subtab = {"3D Timers"}, id = "DEP_GroundRingRefreshRate", label = "Ring Spin Refresh Rate (cap 60)", default = "half", tooltip = "How often the spinning ring is moved. 15 Hz is lightest on CPU. Half Frame Rate (default) moves the ring every 2nd frame, but never more than 60 times a second. Full Frame Rate lets the game engine glide the ring, up to 60 times a second. Changes apply right away."})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GroundRingRefreshRate", val = "15", label = "15 Hz"})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GroundRingRefreshRate", val = "half", label = "Half Frame Rate"})
InterfaceOptions.AddChoiceEntry({menuId = "DEP_GroundRingRefreshRate", val = "full", label = "Full Frame Rate"})
InterfaceOptions.AddCheckBox({subtab = {"3D Timers"}, id = "DEP_GroundRingThroughWalls", label = "Show Ring Through Walls", default = false, tooltip = "On: the ground ring stays visible through walls and objects. Off: walls and objects hide the parts of the ring behind them."})
InterfaceOptions.StopGroup({subtab = {"3D Timers"}})

-- Durations: one slider per deployable type, starting at the known stock duration.
InterfaceOptions.StartGroup({subtab = {"Durations"}, label = "Durations (default = stock duration, auto-detects the game duration)"})
for _, t in ipairs(DEP_DUR.types) do
	local tip
	if t.stock ~= nil then
		tip = "Default " .. t.stock .. "s = stock duration. At the default (or 0s) the game's own duration is used automatically when the game reports one, otherwise the stock duration. Move the slider to any other value to override the countdown duration of " .. t.label .. " (useful for modded or perked deployables)."
	else
		tip = "Default 0s = Auto (stock duration not known): the game's own duration is used when the game reports one. Move the slider above 0s to set the countdown duration of " .. t.label .. "."
	end
	InterfaceOptions.AddSlider({subtab = {"Durations"}, id = t.id, label = t.label, default = DEP_DUR.Default(t), min = 0, max = DEP_DUR.max, inc = t.inc, suffix = "s",
		tooltip = tip})
end
-- Reset "button" (made from a tick box, because this client has no option buttons)
InterfaceOptions.AddCheckBox({subtab = {"Durations"}, id = "DEP_DurReset", label = "Reset Durations to Default", default = false,
	tooltip = "Tick this box to set every duration slider back to its stock default (Auto). Click it again to untick it; every click resets."})
InterfaceOptions.StopGroup({subtab = {"Durations"}})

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
	if t == nil then return end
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
	elseif id == "DEP_GroundRing" then
		DEPLOYABLES.GroundRing = DEP_Bool(val, true)
		DEP_GR.SyncAll()
	elseif id == "DEP_GroundRingSupply" then
		DEPLOYABLES.GroundRingSupply = DEP_Bool(val, true)
		DEP_GR.SyncAll()
	elseif id == "DEP_GroundRingRadius" then
		DEPLOYABLES.GroundRingRadius = math.max(2, math.min(25, tonumber(val) or 5.5))
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingLift" then
		DEPLOYABLES.GroundRingLift = math.max(-2, math.min(3, tonumber(val) or -0.20))
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingBandSize" then
		DEPLOYABLES.GroundRingBandSize = math.max(0.1, math.min(2.0, tonumber(val) or 0.40))
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingOpacity" then
		DEPLOYABLES.GroundRingOpacity = math.max(0, math.min(100, tonumber(val) or 70))
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingIconOpacity" then
		DEPLOYABLES.GroundRingIconOpacity = math.max(0, math.min(100, tonumber(val) or 95))
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingColorPicker" then
		DEPLOYABLES.GroundRingColor = val
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingHealthIconColor" then
		DEPLOYABLES.GroundRingHealthIconColor = val
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingAmmoIconColor" then
		DEPLOYABLES.GroundRingAmmoIconColor = val
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingIconMult" then
		DEPLOYABLES.GroundRingIconMult = math.max(0, math.min(4.0, tonumber(val) or 1.75))
		DEP_GR.ApplyAll()
	elseif id == "DEP_GroundRingSpinSpeed" then
		DEPLOYABLES.GroundRingSpinSpeed = math.max(-90, math.min(90, tonumber(val) or 4))
	elseif id == "DEP_GroundRingRefreshRate" then
		val = tostring(val)
		-- "30" / "60" come from the earlier test build: treat them as Half Frame Rate
		if val == "30" or val == "60" then val = "half" end
		if val ~= "15" and val ~= "full" then val = "half" end
		DEPLOYABLES.GroundRingRefreshRate = val
		if DEP_GR ~= nil and DEP_GR.RefreshChanged ~= nil then DEP_GR.RefreshChanged() end
	elseif id == "DEP_GroundRingThroughWalls" then
		DEPLOYABLES.GroundRingThroughWalls = DEP_Bool(val, false)
		DEP_GR.ApplyAll()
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
DEP_WF = {
	markers = {},     -- key -> marker
	restocks = {},    -- key -> entity id of friendly Restock Stations nearby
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
	if ok then
		M.ANCHOR:SetParam("translation", {x=0, y=0, z=0.6})
		M.ANCHOR:SetParam("entity_bounds_offset", {x=0, y=0, z=0})
	else
		M.ANCHOR:SetParam("entity_bounds_offset", {x=0, y=0, z=1})
	end
	DEP_WF.ApplyTilt(M)
	M.ANCHOR:SetParam("scale", {x=DEP_WF.scale, y=DEP_WF.scale, z=DEP_WF.scale})
	M.GROUP = Component.CreateWidget("world_dep_marker", M.FRAME)
	local g = M.GROUP:GetChild("dep_timer")
	M.CIRCLE = { GROUP = g, RING = g:GetChild("ring"), TRACK = g:GetChild("track"), SOLID = g:GetChild("solid"), HEALTH = g:GetChild("health"), TEXT = g:GetChild("text") }
	M.BADGE = M.GROUP:GetChild("rs_plus")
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
	if DEP_GR ~= nil then DEP_GR.RemoveAll() end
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
	if t.overtime then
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

-- Find friendly Restock Stations nearby (yours and other players').
function DEP_WF.ScanRestocks()
	local found = {}
	if Game.GetAvailableTargets ~= nil and Game.GetTargetInfo ~= nil then
		for _, entityId in pairs(Game.GetAvailableTargets() or {}) do
			local info = Game.GetTargetInfo(entityId)
			if info ~= nil and not info.hostile and (DEP_IsRestock(info.name) or DEP_IsRestock(info.deployableType)) then
				local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(entityId) or nil
				if status == nil or status.state ~= "dead" then
					found[tostring(entityId)] = entityId
				end
			end
		end
	end
	-- own restock stations we already track
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil and row.restock then
			found[tostring(row.id)] = row.id
		end
	end
	DEP_WF.restocks = found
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
	if DEP_GR ~= nil then
		for _, R in pairs(DEP_GR.rings) do DEP_WF.ApplyRange(R) end
	end
end

function DEP_WF.Update(tag, entityId, row, restock)
	local showCircle = row ~= nil and DEPLOYABLES.Circles ~= false
	if not showCircle and not restock then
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
	if restock then
		local pos = showCircle and "below" or "center"
		if M.BADGE_POS ~= pos then
			if showCircle then
				-- own Restock Station: smaller "+" above the timer circle
				M.BADGE:SetDims("center-x:50%; center-y:50%-51; width:32; height:32;")
			else
				-- other players' Restock Station: "+" where the timer circle would be
				M.BADGE:SetDims("center-x:50%; center-y:50%; width:44; height:44;")
			end
			M.BADGE_POS = pos
		end
		if not M.BADGE_SHOWN then
			M.BADGE:Show(true)
			M.BADGE_SHOWN = true
		end
	elseif M.BADGE_SHOWN then
		M.BADGE:Show(false)
		M.BADGE_SHOWN = false
	end
	DEP_WF.ApplyRange(M)
end

function DEP_WF.SyncAll()
	if DEPLOYABLES.Enabled == false then
		DEP_WF.RemoveAll()
		return
	end
	DEP_WF.ScanRestocks()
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
	local gone = {}
	for tag in pairs(DEP_WF.markers) do
		if want[tag] == nil then table.insert(gone, tag) end
	end
	for _, tag in ipairs(gone) do DEP_WF.Remove(tag) end
	for tag, w in pairs(want) do
		DEP_WF.Update(tag, w.id, w.row, w.restock == true)
	end
	DEP_GR.SyncAll()
end

-- ##########################################################################
-- 3D holographic ribbon ring around Restock Stations (and Supply Stations)
-- Each panel is its own TrackingFrame in the "world" scene, bound straight to the
-- station base with BindToEntity (same setup as the flat ground ring that showed
-- in game). 32 upright panels (plus 32 facing inward) sit on the circle and a
-- shared ~15 Hz timer moves them around it (18 deg/s = 20 s per full turn).
-- Size: the game draws exactly 64 pixels of a world frame as 1 meter at scale 1
-- (measured 63.967 +/- 0.018 px/m from double-alpha seam width at 64.5, and
-- 63.93 px/m from 3D 24-corner fit at 37.5). Using 64.0 gives scale = 1.0 so
-- adjacent panels kiss edge-to-edge without bright double-alpha overlap seams.
-- ##########################################################################
DEP_GR = {
	rings = {},      -- key -> ring { entityId, PARTS, FRAME }
	stations = {},   -- key -> entity id of stations that should have a ribbon
	PX_PER_M = 64,   -- exact engine scale (measured 63.967 +/- 0.018 px/m); scale = 1.0
	TEX_PX_PER_M = 64, -- pixel density used for SetBounds/icons; anchor scale converts back to exact meters
	PANELS = 32,     -- upright panels around the ring (each gets an inward copy)
	HEIGHT_M = 0.55, -- height of the ribbon band in meters (thin band)
	CENTER_M = 0.35, -- band centre height above the lift (low, near the ground)
	DEG_PER_SEC = 18,  -- spin speed: 18 deg/s = 20 s per full turn
	TICK = 0.067,    -- spin update interval (~15 Hz), used when the refresh setting is 15 Hz
	SEG = 1 / 60,    -- Full Frame Rate: shortest engine glide (s) = at most 60 glides a second
	MAX_HZ_MS = 1000 / 60 - 1, -- 60 Hz cap: at least this many ms between ring moves (1 ms slack for frame timing)
	WD_EVERY = 250,  -- safety-net watchdog runs this often (ms), not on every spin tick
	-- How translation and rotation work together on an entity-bound world frame:
	--   false = translation is in the station's own space (not turned by the panel's
	--           rotation). This is how stock SNV_Ring.lua places its slots.
	--   true  = translation is in the panel's own turned space; the offset is then
	--           turned back by the panel's yaw so it still lands on the circle.
	-- If the panels show up in the wrong places after a screenshot, flip this ONE value.
	TRANSLATION_IN_LOCAL_SPACE = false,
	SPIN_CB = nil,
	LAST_T = nil,
	COLORS = {
		green = "#33FF33", cyan = "#33FFFF", white = "#FFFFFF", yellow = "#FFDD00", blue = "#3399FF",
	},
}

local function DEP_IsSupply(name)
	return DEP_Contains(name, "supply station")
end

-- Find the stations that should show a ribbon ring.
function DEP_GR.Scan()
	local found = {}
	local wantSupply = DEPLOYABLES.GroundRingSupply ~= false
	if Game.GetAvailableTargets ~= nil and Game.GetTargetInfo ~= nil then
		for _, entityId in pairs(Game.GetAvailableTargets() or {}) do
			local info = Game.GetTargetInfo(entityId)
			if info ~= nil and not info.hostile then
				local restock = DEP_IsRestock(info.name) or DEP_IsRestock(info.deployableType)
				local supply = wantSupply and (DEP_IsSupply(info.name) or DEP_IsSupply(info.deployableType))
				if restock or supply then
					local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(entityId) or nil
					if status == nil or status.state ~= "dead" then
						found[tostring(entityId)] = entityId
					end
				end
			end
		end
	end
	-- our own stations that we already track
	for key, row in pairs(DEPLOYABLES.List) do
		if row.id ~= nil then
			local restock = row.restock or DEP_IsRestock(row.name) or DEP_IsRestock(row.typeName)
			local supply = wantSupply and (DEP_IsSupply(row.name) or DEP_IsSupply(row.typeName))
			if restock or supply then
				found[tostring(row.id)] = row.id
			end
		end
	end
	DEP_GR.stations = found
end

-- Put one panel on the circle: angle a (radians), yaw (degrees), radius.
function DEP_GR.PlacePanel(P, a, yaw, radius, z, dur)
	local x = radius * math.cos(a)
	local y = radius * math.sin(a)
	if DEP_GR.TRANSLATION_IN_LOCAL_SPACE then
		local r = math.rad(yaw)
		local c, s = math.cos(r), math.sin(r)
		x, y = x * c + y * s, -x * s + y * c
	end
	if dur ~= nil and P.ANCHOR.ParamTo ~= nil then
		-- Full Frame Rate: the engine glides from where the panel is now to this spot
		-- over dur seconds, drawing every frame in between
		P.ANCHOR:ParamTo("translation", {x=x, y=y, z=z}, dur, 0, "linear")
		P.ANCHOR:ParamTo("rotation", {axis={x=0, y=0, z=1}, angle=yaw}, dur, 0, "linear")
		P.GLIDING = true
		return
	elseif P.GLIDING then
		-- a zero-length glide stops any glide that is still running, then snap into place
		if P.ANCHOR.ParamTo ~= nil then
			P.ANCHOR:ParamTo("translation", {x=x, y=y, z=z}, 0)
			P.ANCHOR:ParamTo("rotation", {axis={x=0, y=0, z=1}, angle=yaw}, 0)
		end
		P.GLIDING = nil
	end
	P.ANCHOR:SetParam("translation", {x=x, y=y, z=z})
	-- default world frame stands upright (the flat ring laid it down with 90 deg around X);
	-- turn it around Z so its face lies along the circle (facing outward / inward)
	P.ANCHOR:SetParam("rotation", {axis={x=0, y=0, z=1}, angle=yaw})
end

-- True when the "Full Frame Rate" refresh option can use the engine glide.
function DEP_GR.CanGlide()
	return DEP_GR.GLIDE_OK ~= false
end

-- Move every panel of a ring to its place for the ring's current base angle.
function DEP_GR.Layout(R, baseOverride, dur)
	if R == nil or R.PARTS == nil then return end
	local n = DEP_GR.PANELS
	local radius = DEPLOYABLES.GroundRingRadius or 10
	local lift = DEPLOYABLES.GroundRingLift or 0.15
	local bandSize = DEPLOYABLES.GroundRingBandSize or DEP_GR.HEIGHT_M
	-- band bottom sits at the lift height, so resizing the band keeps the bottom edge in place
	local z = lift + bandSize * 0.5
	local base = baseOverride or R.BASE or 0
	for k, P in ipairs(R.PARTS) do
		local i = math.floor((k - 1) / 2)
		local deg = base + i * 360 / n
		-- +90: a default panel points out from the centre like a spoke; turn it so it
		-- lies along the circle instead
		-- The game turns Z rotations the opposite way from the circle angle
		-- (x = R cos, y = R sin), so subtract deg. Outward: 90 - deg, inward: 270 - deg.
		local yaw = 90 - deg + P.EXTRA
		DEP_GR.PlacePanel(P, math.rad(deg), yaw, radius, z, dur)
	end
end

-- Spin timer: advances each visible ring's base angle.
-- Refresh rate comes from the "Ring Spin Refresh Rate" option (15 / 30 / 60 Hz,
-- or Full Frame Rate = engine glide). The watchdog runs only every 0.25 s.
-- Game clock in milliseconds (System.GetClientTime counts milliseconds).
function DEP_GR.ClockMs()
	if System ~= nil and System.GetClientTime ~= nil then
		return tonumber(System.GetClientTime())
	end
	return nil
end

function DEP_GR.RefreshMode()
	local v = tostring(DEPLOYABLES.GroundRingRefreshRate or "half")
	-- "30" / "60" come from the earlier test build: treat them as Half Frame Rate
	if v == "half" or v == "30" or v == "60" then return "half" end
	if v == "15" then return "15" end
	if v == "full" then return "full" end
	return "half"
end

-- Seconds between spin updates for the chosen refresh rate.
function DEP_GR.SpinInterval()
	local m = DEP_GR.RefreshMode()
	if m == "half" then return 0.001 end   -- next frame; every 2nd frame moves the ring
	if m == "full" then
		-- check every frame; a glide / move only starts once 1/60 s has passed
		return 0.001
	end
	return DEP_GR.TICK
end

function DEP_GR.SpinSpeed()
	local dps = DEPLOYABLES.GroundRingSpinSpeed
	if dps == nil then dps = DEP_GR.DEG_PER_SEC end
	return tonumber(dps) or 0
end

-- Seconds since the previous spin tick, from the millisecond game clock.
function DEP_GR.StepDt(nowMs, interval)
	local dt = interval
	if DEP_GR.LAST_T ~= nil and nowMs ~= nil then
		local d = (nowMs - DEP_GR.LAST_T) / 1000
		if d > 0 and d <= 0.5 then
			dt = d
		elseif d > 0.5 then
			dt = interval   -- long freeze: carry on at normal speed instead of jumping ahead
		else
			-- d == 0: two ticks in the same millisecond, nothing moved yet
			-- d < 0: clock went backwards
			dt = (d == 0) and 0 or interval
		end
	end
	if nowMs ~= nil then DEP_GR.LAST_T = nowMs end
	return dt
end

-- True if the entity is gone from the world (same checks as DEP_UpdateRow).
function DEP_GR.EntityGone(entityId)
	if entityId == nil then return false end
	local status = Game.GetTargetStatus ~= nil and Game.GetTargetStatus(entityId) or nil
	if status ~= nil and status.state == "dead" then return true end
	local info = Game.GetTargetInfo ~= nil and Game.GetTargetInfo(entityId) or nil
	if info == nil and Game.IsTargetAvailable ~= nil and not Game.IsTargetAvailable(entityId) then return true end
	return false
end

-- Safety net, run by the spin timer (~15 Hz):
--  * if the main update loop has not run for 2 s, start it again;
--  * if a station is gone, remove its ribbon and its 3D timer / "+" right away.
function DEP_GR.Watchdog()
	local now = DEP_Now()
	local last = DEPLOYABLES.LastTick
	if last ~= nil and now - last > 2000 and DEPLOYABLES.Timer ~= nil and DEP_Tick ~= nil then
		DEPLOYABLES.LastTick = now
		DEPLOYABLES.Timer:Cancel()
		DEPLOYABLES.Timer:Schedule(0.25)
	end
	local gone = {}
	for tag, R in pairs(DEP_GR.rings) do
		if DEP_GR.EntityGone(R.entityId) then table.insert(gone, tag) end
	end
	for _, tag in ipairs(gone) do
		local R = DEP_GR.rings[tag]
		DEP_GR.Remove(tag)
		if R ~= nil then
			for mtag, M in pairs(DEP_WF.markers) do
				if M.entityId == R.entityId then DEP_WF.Remove(mtag) end
			end
			DEPLOYABLES.List[tag] = nil
		end
	end
end

function DEP_GR.SpinTick()
	local nowMs = DEP_GR.ClockMs()
	local mode = DEP_GR.RefreshMode()
	-- Half Frame Rate: on every 2nd frame do nothing except ask for the next frame,
	-- so the ring moves once every two rendered frames. LAST_T is left alone, so the
	-- next moving frame advances by the real time since the last move.
	if mode == "half" and DEP_GR.HALF_SKIP then
		DEP_GR.HALF_SKIP = false
		if next(DEP_GR.rings) ~= nil and DEP_GR.SPIN_CB ~= nil then
			DEP_GR.SPIN_CB:Schedule(0.001)
		end
		return
	end
	DEP_GR.HALF_SKIP = (mode == "half")
	-- 60 Hz cap for Half and Full Frame Rate: if the last move was less than ~1/60 s
	-- ago, wait for the next frame instead of moving the ring again.
	if mode ~= "15" and nowMs ~= nil and DEP_GR.LAST_MOVE_MS ~= nil then
		local since = nowMs - DEP_GR.LAST_MOVE_MS
		if since >= 0 and since < DEP_GR.MAX_HZ_MS then
			DEP_GR.HALF_SKIP = false   -- Half Frame Rate: this frame stays a moving frame
			if next(DEP_GR.rings) ~= nil and DEP_GR.SPIN_CB ~= nil then
				DEP_GR.SPIN_CB:Schedule(0.001)
			end
			return
		end
	end
	DEP_GR.LAST_MOVE_MS = nowMs
	-- safety net only ~4 times a second, so it cannot slow down the spin updates
	if DEP_GR.WD_MS == nil or nowMs == nil or nowMs - DEP_GR.WD_MS >= DEP_GR.WD_EVERY or nowMs < DEP_GR.WD_MS then
		DEP_GR.WD_MS = nowMs
		DEP_GR.Watchdog()
	end
	local interval = DEP_GR.SpinInterval()
	local dt = DEP_GR.StepDt(nowMs, interval)
	local glide = DEP_GR.RefreshMode() == "full" and DEP_GR.CanGlide()
	-- glide length: about as long as the time since the last move (at least 1/60 s),
	-- so the engine is still gliding when the next glide starts
	local glideDur = dt
	if glideDur < DEP_GR.SEG then glideDur = DEP_GR.SEG end
	local dps = DEP_GR.SpinSpeed()
	local any = false
	for _, R in pairs(DEP_GR.rings) do
		any = true
		if R.RANGE_SHOWN ~= false then
			if dps ~= 0 then
				-- no % 360 wrap: the angle keeps growing (or shrinking) so an engine
				-- glide never turns the long way round when it crosses 360
				R.BASE = (R.BASE or 0) + dps * dt
				if glide then
					-- aim one glide ahead; the engine draws every frame on the way there
					DEP_GR.Layout(R, R.BASE + dps * glideDur, glideDur)
				else
					DEP_GR.Layout(R)
				end
				R.STOPPED = nil
			elseif not R.STOPPED then
				-- speed 0: place once (also stops a running glide), then leave it alone
				DEP_GR.Layout(R)
				R.STOPPED = true
			end
		end
	end
	if any and DEP_GR.SPIN_CB ~= nil then
		DEP_GR.SPIN_CB:Schedule(interval)
	end
end

-- "Ring Spin Refresh Rate" changed: use the new interval right away.
function DEP_GR.RefreshChanged()
	for _, R in pairs(DEP_GR.rings) do
		R.STOPPED = nil
		DEP_GR.Layout(R)   -- also ends a running glide when leaving Full Frame Rate
	end
	if DEP_GR.SPIN_CB ~= nil and DEP_GR.SPIN_CB:Pending() then
		DEP_GR.SPIN_CB:Cancel()
		DEP_GR.LAST_T = DEP_GR.ClockMs()
		DEP_GR.HALF_SKIP = false
		DEP_GR.LAST_MOVE_MS = nil
		DEP_GR.SPIN_CB:Schedule(DEP_GR.SpinInterval())
	end
end

function DEP_GR.StartSpin()
	if DEP_GR.SPIN_CB == nil then
		DEP_GR.SPIN_CB = Callback2.Create()
		DEP_GR.SPIN_CB:Bind(DEP_GR.SpinTick)
	end
	if not DEP_GR.SPIN_CB:Pending() then
		DEP_GR.LAST_T = DEP_GR.ClockMs()
		DEP_GR.SPIN_CB:Schedule(DEP_GR.SpinInterval())
	end
end

function DEP_GR.StopSpinIfIdle()
	if DEP_GR.SPIN_CB ~= nil and next(DEP_GR.rings) == nil then
		DEP_GR.SPIN_CB:Cancel()
	end
end

-- One upright panel, set up exactly like the flat ground ring that showed in game:
-- TrackingFrame, world scene, cullalpha 1, own anchor bound straight to the station.
-- No LookAt, so the panel keeps its own facing instead of turning to the camera.
function DEP_GR.MakePanel(R, extra, wpx, hpx)
	local P = { EXTRA = extra }
	P.FRAME = Component.CreateFrame("TrackingFrame")
	P.FRAME:SetBounds(-wpx / 2, -hpx / 2, wpx, hpx)
	P.FRAME:SetScene("world")
	P.FRAME:SetParam("cullalpha", (DEPLOYABLES.GroundRingThroughWalls == true) and 1 or 0)
	P.ANCHOR = P.FRAME:GetAnchor()
	-- no hardpoint: attach to the station's base (root), not FX_Head
	P.ANCHOR:BindToEntity(R.entityId)
	local s = (DEP_GR.PX_PER_M or 64) / (DEP_GR.TEX_PX_PER_M or 64)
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

function DEP_GR.Create(tag, entityId)
	local R = { tag = tag, entityId = entityId, PARTS = {}, BASE = 0 }
	DEP_GR.rings[tag] = R
	DEP_GR.BuildPanels(R)
	DEP_GR.Apply(R)
	DEP_WF.ApplyRange(R)
	DEP_GR.StartSpin()
	return R
end

-- 32 panels facing outward + 32 facing inward (so the band shows from both sides).
function DEP_GR.BuildPanels(R)
	DEP_GR.ClearPanels(R)
	local n = DEP_GR.PANELS
	local radius = DEPLOYABLES.GroundRingRadius or 10
	-- exact side of a regular n-gon around the circle of radius R: corners meet flush
	local texPpm = DEP_GR.TEX_PX_PER_M or 64
	local wpx = 2 * radius * math.tan(math.pi / n) * texPpm
	local bandSize = DEPLOYABLES.GroundRingBandSize or DEP_GR.HEIGHT_M
	local hpx = bandSize * texPpm
	-- icons: alternate + (health) and ammo, scaled by radius * multiplier, always an even count
	local mult = DEPLOYABLES.GroundRingIconMult
	if mult == nil then mult = 1.0 end
	local count = 0
	if mult > 0 then
		local raw = math.floor(((2 * math.pi * radius) / 3.8) * mult + 0.5)
		count = math.floor((raw + 1) / 2) * 2
		if count < 2 then count = 2 end
		if count > n then count = n end
	end
	local iconAt = {}
	for k = 0, count - 1 do
		local idx = math.floor(k * n / count) + 1
		iconAt[idx] = (k % 2 == 0) and "health" or "ammo"
	end
	local isize = math.max(8, math.floor(math.min(wpx * 0.68, hpx * 0.78)))
	for i = 1, n do
		for _, extra in ipairs({0, 180}) do
			local P = DEP_GR.MakePanel(R, extra, wpx, hpx)
			P.ICON_KIND = iconAt[i]
			if P.ICON ~= nil and iconAt[i] ~= nil then
				P.ICON:SetDims("center-x:50%; center-y:50%; width:" .. isize .. "; height:" .. isize)
				if P.ICON.SetTexture ~= nil then
					P.ICON:SetTexture(iconAt[i] == "health" and "dep_ring_health" or "dep_ring_ammo")
				end
				P.ICON:Show(true)
			end
			table.insert(R.PARTS, P)
		end
	end
	R.ICON_COUNT = count
	R.ICON_MULT_BUILT = mult
	R.RADIUS_BUILT = radius
	R.BAND_BUILT = bandSize
	R.FRAME = R.PARTS[1] and R.PARTS[1].FRAME or nil
	R.RANGE_SHOWN = nil
	DEP_GR.Layout(R)
end

function DEP_GR.ClearPanels(R)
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

-- Radius, lift, colour and opacity from the options.
function DEP_GR.Apply(R)
	if R == nil then return end
	local radius = DEPLOYABLES.GroundRingRadius or 10
	local bandSize = DEPLOYABLES.GroundRingBandSize or DEP_GR.HEIGHT_M
	local mult = DEPLOYABLES.GroundRingIconMult
	if mult == nil then mult = 1.0 end
	if R.RADIUS_BUILT ~= radius or R.BAND_BUILT ~= bandSize or R.ICON_MULT_BUILT ~= mult then DEP_GR.BuildPanels(R) end
	DEP_GR.Layout(R)
	local tint, ringColorAlpha
	if type(DEPLOYABLES.GroundRingColor) == "string" and DEP_GR.COLORS[DEPLOYABLES.GroundRingColor] ~= nil then
		tint, ringColorAlpha = DEP_GR.COLORS[DEPLOYABLES.GroundRingColor], 1
	else
		tint, ringColorAlpha = DEP_ReadColor(DEPLOYABLES.GroundRingColor, "2BB742")
	end
	local ringAlpha = ((DEPLOYABLES.GroundRingOpacity ~= nil and DEPLOYABLES.GroundRingOpacity or 75) / 100) * ringColorAlpha
	local iconAlpha = (DEPLOYABLES.GroundRingIconOpacity ~= nil and DEPLOYABLES.GroundRingIconOpacity or 95) / 100
	local healthTint, healthAlpha = DEP_ReadColor(DEPLOYABLES.GroundRingHealthIconColor, "44FF66")
	local ammoTint, ammoAlpha = DEP_ReadColor(DEPLOYABLES.GroundRingAmmoIconColor, "FFCC33")
	local cullAlpha = (DEPLOYABLES.GroundRingThroughWalls == true) and 1 or 0
	for _, P in ipairs(R.PARTS) do
		if P.FRAME ~= nil then
			P.FRAME:SetParam("cullalpha", cullAlpha)
		end
		if P.FILL ~= nil then
			P.FILL:SetParam("tint", tint)
			P.FILL:SetParam("alpha", ringAlpha * 0.35)
		end
		if P.TOP ~= nil then
			P.TOP:SetParam("tint", tint)
			P.TOP:SetParam("alpha", ringAlpha)
		end
		if P.BOTTOM ~= nil then
			P.BOTTOM:SetParam("tint", tint)
			P.BOTTOM:SetParam("alpha", ringAlpha)
		end
		if P.ICON ~= nil and P.ICON_KIND ~= nil then
			if P.ICON_KIND == "health" then
				P.ICON:SetParam("tint", healthTint)
				P.ICON:SetParam("alpha", iconAlpha * healthAlpha)
			else
				P.ICON:SetParam("tint", ammoTint)
				P.ICON:SetParam("alpha", iconAlpha * ammoAlpha)
			end
		end
	end
	DEP_WF.ApplyRange(R)
end

function DEP_GR.ApplyAll()
	for _, R in pairs(DEP_GR.rings) do
		DEP_GR.Apply(R)
	end
end

function DEP_GR.Remove(tag)
	local R = DEP_GR.rings[tag]
	if R == nil then return end
	DEP_GR.rings[tag] = nil
	DEP_GR.ClearPanels(R)
	DEP_GR.StopSpinIfIdle()
end

function DEP_GR.RemoveAll()
	local keys = {}
	for tag in pairs(DEP_GR.rings) do table.insert(keys, tag) end
	for _, tag in ipairs(keys) do DEP_GR.Remove(tag) end
end

function DEP_GR.SyncAll()
	if DEPLOYABLES.Enabled == false or DEPLOYABLES.GroundRing == false then
		DEP_GR.RemoveAll()
		return
	end
	DEP_GR.Scan()
	local gone = {}
	for tag, R in pairs(DEP_GR.rings) do
		if DEP_GR.stations[tag] == nil or R.entityId ~= DEP_GR.stations[tag] then
			table.insert(gone, tag)
		end
	end
	for _, tag in ipairs(gone) do DEP_GR.Remove(tag) end
	for tag, entityId in pairs(DEP_GR.stations) do
		if DEP_GR.rings[tag] == nil then
			DEP_GR.Create(tag, entityId)
		end
	end
	for _, R in pairs(DEP_GR.rings) do
		DEP_WF.ApplyRange(R)
	end
end
