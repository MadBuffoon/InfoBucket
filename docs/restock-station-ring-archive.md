# Restock / Supply Station ground ring — reference archive

- **Archived:** Dec 23, 2026
- **Reason:** The upcoming ARES-35 update changes the Restock Station from an AoE (area) station into a walk-over station, so MadBuffoon asked to scrap the ground ring for the next InfoBucket update, but keep the full ring code, XML, options, textures and technical knowledge for future reference.
- **Source (live addon):** C:\Users\MadBuffoon\Documents\Firefall\Addons\InfobucketDeployables\ on MadBuffoon-PC
- **Source repo:** G:\GitHub\InfoBucket (branch main, HEAD c6b3bd6 "Release v2.0.2", main = origin/main). The repo copy of InfobucketDeployables was byte-identical to the live Addons copy before this change.
- **Original files (before removal):**

| File | Bytes | SHA-256 |
|---|---|---|
| InfobucketDeployables.lua (2445 lines, LF) | 98,042 | 329208b808cd9658bd0e153bd235939bd2f60195368eacfe6b936f75d2b6e1d9 |
| InfobucketDeployables.xml (268 lines, LF) | 24,351 | 10cb9c3fe104203a78f57dbcdff8edf2b6a93ebca0ea0e9a252dfbaead4eaade |
| textures/ring_health.png (128x128 RGBA PNG) — ring-only | 1,289 | e6569a6192e5a18685c221f1cc32bd975534c605c856489517768cf35b83d3f2 |
| textures/ring_ammo.png (128x128 RGBA PNG) — ring-only | 1,547 | f2c7029c469ab28a18844d4e97a7e99a112ee3175ea192d89cb84b6facd1bf57 |

Full pre-edit copies of every addon file are in pre-edit/ next to this document on the box (/workspace/infobucket-deployables-archive/pre-edit/). The ring code is also still in git history (commits 9f56b77 v2.0.1 and 8fec955 v2.0.2).

## 1. What the ring was

- A spinning **3D holographic ribbon ring** drawn on the ground around **Restock Stations** (yours and friendly ones nearby) and, if *Include Supply Station* was on, around your **Supply Stations**.
- It was **not** a single flat ring texture in the final version. It was built from **32 upright panels placed around a circle, each with a second copy facing inward** (64 TrackingFrames per station), so the band is visible from outside and inside. Each panel is a plain white quad (texture:colors; region:white) with brighter top and bottom edges, plus alternating **+** (health) and **ammo** icons.
- MadBuffoon called it "the ring, the panel ring" — the panels are these ribbon panels.
- An older **flat ground ring** blueprint world_dep_ground_ring (one chromeCircle image laid flat) was still in the XML but **no longer used by the Lua** (0 references). It is archived below too.
- **Not part of the ground ring (kept):** the small circular outline around the overhead Restock **+** badge (rs_plus → ring StillArt using dep_ring = chromeCircle.png), and the 3D deployable **timer circles** (dep_timer, with Both / Draining Ring / Solid Ring styles). These stay.
- **Supply Station:** only ever had the ground ring (optional). It never had an overhead **+**; the **+** badge is only drawn for Restock Stations (DEP_WF.ScanRestocks / row.restock).
- No HUD panel row drawing was involved; the ring lived only in the 3D world.

## 2. History (git log, G:\GitHub\InfoBucket)

- 9f56b77 (Dec 20, 2026) — Release v2.0.1: InfobucketChat core fixes & Deployables Restock Station 3D ring — ring first shipped.
- 8fec955 (Dec 22, 2026) — Update standalone addons: ... tested fixes — later ring tweaks synced from the live addon.
- Box work folders from the ring development: /workspace/deployables-3d-ring (ribbon, icons, watchdog, handedness, crash hunt backups), /workspace/deployables-smooth-spin, /workspace/deployables-half-rate, /workspace/deployables-half-default.

## 3. InterfaceOptions entries (all in subtab 3D Timers, group "Ground Ring")

| ID | Label | Type | Default | Min / Max / Inc |
|---|---|---|---|---|
| DEP_GroundRing | Enable Restock / Supply Ground Ring | checkbox | true |  |
| DEP_GroundRingSupply | Include Supply Station | checkbox | true |  |
| DEP_GroundRingRadius | Ring Radius (m) | slider | 5.5 | 2 / 25 / 0.5 |
| DEP_GroundRingLift | Ring Height Lift (m) | slider | -0.20 | -2 / 3 / 0.05 |
| DEP_GroundRingBandSize | Ring Band Size (m) | slider | 0.40 | 0.1 / 2.0 / 0.05 |
| DEP_GroundRingOpacity | Ring Opacity | slider | 70 | 0 / 100 / 5 (%) |
| DEP_GroundRingIconOpacity | Icon Opacity | slider | 95 | 0 / 100 / 5 (%) |
| DEP_GroundRingColorPicker | Ring Color | color picker | {tint="2BB742", alpha=1} | stored in DEPLOYABLES.GroundRingColor |
| DEP_GroundRingHealthIconColor | Health (+) Icon Color | color picker | {tint="44FF66", alpha=1} |  |
| DEP_GroundRingAmmoIconColor | Ammo Icon Color | color picker | {tint="FFCC33", alpha=1} |  |
| DEP_GroundRingIconMult | Icon Count Multiplier | slider | 1.75 | 0 / 4.0 / 0.25 (x) |
| DEP_GroundRingSpinSpeed | Ring Spin Speed | slider | 4 | -90 / 90 / 2 (deg/s) |
| DEP_GroundRingRefreshRate | Ring Spin Refresh Rate (cap 60) | choice menu: 15 / half / full | half | old saved "30"/"60" treated as half |
| DEP_GroundRingThroughWalls | Show Ring Through Walls | checkbox | false | cullalpha 1 vs 0 |

Saved-settings keys follow the option ids (lower-case, e.g. option-slider:dep_groundringradius). None of the ring ids were in the legacy core-migration map DEP_MIGRATE_OPT_IDS. After removal, saved ring values may still sit in the addon's settings file but are never read, and if the game replays them the option handler simply falls through to return false.

Shared option that mentioned the ring: DEP_Range3D (3D UI Max Range) also hid ground rings; its tooltip mentioned "ground rings" and was reworded after removal.

## 4. Slash commands

None. InfobucketDeployables has no slash commands at all.

## 5. Defaults in the DEPLOYABLES table (Lua lines 85-98)

~~~lua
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
~~~

## 6. Options registration (Lua lines 1215-1238)

~~~lua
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
~~~

## 7. ApplyOption branches (Lua lines 1447-1491)

~~~lua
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
~~~

## 8. Hooks from the rest of the addon into the ring

~~~lua
-- DEP_WF.RemoveAll (Lua 1679)
	if DEP_GR ~= nil then DEP_GR.RemoveAll() end

-- DEP_WF.ApplyRangeAll (Lua 1861-1863)
	if DEP_GR ~= nil then
		for _, R in pairs(DEP_GR.rings) do DEP_WF.ApplyRange(R) end
	end

-- end of DEP_WF.SyncAll (Lua 1933), called every 0.25 s by DEP_Tick
	DEP_GR.SyncAll()
~~~

DEP_WF.ApplyRange(obj) is shared: it hides/shows an object past 3D UI Max Range, and for rings it loops obj.PARTS (each panel frame). After removal it still works for markers through the else obj.FRAME:Show(show) branch.

## 9. Full ring Lua (Lua lines 1935-2445, verbatim)

~~~lua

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
~~~

## 10. XML (verbatim)

Ring icon textures (XML lines 36-38):

~~~xml
		<!-- icons on the spinning ribbon band: white + and 3 bullets, tinted by the addon -->
		<Texture name="dep_ring_health" src="./textures/ring_health.png" premultiplied="false" />
		<Texture name="dep_ring_ammo" src="./textures/ring_ammo.png" premultiplied="false" />
~~~

Blueprints (XML lines 164-175):

~~~xml
		<!-- flat ground ring drawn around Restock / Supply Stations -->
		<BluePrint name="world_dep_ground_ring" instantiable="true">
				<StillArt name="ring" dimensions="dock:fill" style="texture:dep_ring; tint:#33FF33; alpha:0.75;" />
		</BluePrint>
		<!-- one upright panel of the rotating holographic ribbon ring -->
		<BluePrint name="world_dep_ribbon_panel" instantiable="true">
			<StillArt name="fill" dimensions="dock:fill" style="texture:colors; region:white; tint:#33FF33; alpha:0.26;" />
			<StillArt name="top" dimensions="top:0%; left:0%; width:100%; height:9%" style="texture:colors; region:white; tint:#33FF33; alpha:0.75;" />
			<StillArt name="bottom" dimensions="bottom:100%; left:0%; width:100%; height:9%" style="texture:colors; region:white; tint:#33FF33; alpha:0.75;" />
			<StillArt name="icon" dimensions="center-x:50%; center-y:50%; width:24; height:24" style="texture:dep_ring_health; tint:#33FF33; alpha:0.7; visible:false;" />
		</BluePrint>
	</BluePrints>
~~~

## 11. Texture inventory

| File | Size | Format | SHA-256 | Used by |
|---|---|---|---|---|
| textures/ring_health.png | 128x128 | RGBA PNG | e6569a61...83d3f2 | ring only (+ icon on ribbon) — removed from addon, archived |
| textures/ring_ammo.png | 128x128 | RGBA PNG | f2c7029c...d1bf57 | ring only (ammo icon on ribbon) — removed from addon, archived |
| textures/chromeCircle.png (dep_ring) | 91x91 | RGBA PNG | 318b97cc...68110ab4 | shared: timer circle track/solid + the outline around the overhead + — kept |
| textures/circle.png (dep_circle) | 60x60 | RGBA PNG | 28a866eb...d37c442 | shared: dark background of timer circle and + badge — kept |
| textures/chargeCircleSheet.png (dep_charge) | 910x910 | RGBA PNG | a775c8cf...d09cbb37 | timer circle drain frames — kept |
| built-in colors / white | – | game texture | – | ribbon panel fill/edges |

Copies of the two ring-only PNGs are in restock-station-ring-archive/ beside this file.

## 12. Lessons learned and known issues

- **World frames:** each panel is its own TrackingFrame with SetScene("world"), bound straight to the station base with BindToEntity(entityId) (no hardpoint, so it sits at the root/base, not FX_Head). No LookAt, so panels keep their own facing.
- **Earlier flat ring:** the first version was a flat ring laid down with a 90° rotation around X ({axis={x=1,y=0,z=0}, angle=90}). InfobucketThumper's spacing ring work copied the working SetScene("world") + flat X=90 setup from this addon.
- **Upright panels:** a default world frame stands upright; panels are turned around Z (rotation {axis={x=0,y=0,z=1}, angle=yaw}) with yaw = 90 - deg + EXTRA (EXTRA 0 outward, 180 inward). The game turns Z rotations opposite to the circle angle (x = R cos, y = R sin), hence the minus.
- **Scale:** the engine draws 64 px of a world frame as 1 m at scale 1 (measured 63.967 ± 0.018 px/m). PX_PER_M = TEX_PX_PER_M = 64, so scale = 1.0 and neighbouring panels meet edge to edge.
- **Bright seam lines:** overlapping panel edges double the alpha and show as bright seams. Panel width uses the exact side of a regular 32-gon, 2 * radius * tan(pi / 32), so corners meet flush. Bright seams were still reported later.
- **FOV / aspect warping:** on Dec 22, 2026 the ring looked fine on MadBuffoon's 32:9 PC but was warped for another player on a different PC; a request to scale it for different screens and FOVs, and the bright seam lines, had no confirmed fix when the ring was removed.
- **Translation space:** TRANSLATION_IN_LOCAL_SPACE = false means translation is in the station's own space (like stock SNV_Ring.lua slots). Flip it if panels land in the wrong places.
- **Spin:** Callback2 spin timer. Refresh modes: 15 (~15 Hz, TICK = 0.067), half (moves every 2nd frame, capped at 60 Hz, default), full (engine glide via ParamTo(..., dur, 0, "linear"), capped at 60 Hz). Time step uses System.GetClientTime() ms; long freezes (>0.5 s) don't jump ahead. The base angle never wraps at 360 so a glide never turns the long way.
- **Watchdog:** the spin timer also ran a safety net every 0.25 s: restart the main 0.25 s DEP_Tick loop if it had not run for 2 s, and remove a ribbon plus its 3D timer / + right away when the station was gone (also dropping DEPLOYABLES.List[tag]). The main tick already drops dead/gone rows every 0.25 s through DEP_UpdateRow.
- **Range:** rings obeyed 3D UI Max Range through DEP_WF.ApplyRange, which shows/hides every panel frame.
- **Icons:** count = round(circumference / 3.8 × multiplier), rounded to an even number (2..32) so + and ammo alternate evenly; icon size = min(panel width × 0.68, band × 0.78).
- **Reload caching:** the ring was rebuilt from live entities on each DEP_WF.SyncAll, so it came back by itself after /reloadui once stations were found again; it did not store anything in the reload cache.

## 13. How to re-enable or reuse (e.g. for another AoE deployable)

1. Restore the two PNGs into InfobucketDeployables/textures/.
2. Put the XML texture lines and blueprints back (section 10).
3. Put the defaults (section 5) back into DEPLOYABLES, the Ground Ring option group (section 6) and the ApplyOption branches (section 7).
4. Paste the DEP_GR block (section 9) at the end of the Lua file.
5. Re-add the three hooks (section 8): DEP_GR.RemoveAll() in DEP_WF.RemoveAll, the ring loop in DEP_WF.ApplyRangeAll, and DEP_GR.SyncAll() at the end of DEP_WF.SyncAll.
6. For a different deployable, change DEP_GR.Scan() (it matches "restock station" and optionally "supply station") to match the new name, and adjust the radius default.
7. Before reusing, settle the unresolved FOV/aspect warping and bright-seam issues.
