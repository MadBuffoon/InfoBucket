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
	DEP_SendPlateTimers()
	DEP_WF.SyncAll()
	IB_Deployables_Draw()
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
	M.ANCHOR:LookAt("camera", 0)
	M.ANCHOR:SetParam("scale", {x=DEP_WF.scale, y=DEP_WF.scale, z=DEP_WF.scale})
	M.GROUP = Component.CreateWidget("world_dep_marker", M.FRAME)
	local g = M.GROUP:GetChild("dep_timer")
	M.CIRCLE = { GROUP = g, RING = g:GetChild("ring"), TRACK = g:GetChild("track"), SOLID = g:GetChild("solid"), HEALTH = g:GetChild("health"), TEXT = g:GetChild("text") }
	M.BADGE = M.GROUP:GetChild("rs_plus")
	M.FRAME:Show(true)
	DEP_WF.markers[tag] = M
	return M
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
end
