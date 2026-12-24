-- ##########################################################################
-- IBChatBetter: Better Chat features for core R5Chat
--
-- Features:
--   1. Top-right Settings Gear button + in-chat Default Chat Settings popup
--   2. Top-right Share button ("S") + Share popup (location, nearby tower,
--      dynamic Scan Hammer material checklist, nearest world event, live
--      preview line, channel dropdown defaulting to Zone, Send)
--   3. Timestamp options: 12-hour / 24-hour toggle + Show Seconds toggle
--   4. Right-click Copy Line (reusing the pre-selected Ctrl+C box; ARES-35
--      has no Lua clipboard API)
--   5. Chat Window Scaling (Default 50%-200% + Per-Tab override)
--   6. Right-clicking Self shows only a plain non-clickable "Self" label
--
-- Kept in its own Lua chunk so InfobucketChat.lua stays well under Lua 5.1's
-- 200 top-level local limit. No pcall is used (not available in ARES-35).
-- ##########################################################################

IBCHAT_BETTER = {
	time24h = true,
	timeSec = false,
	defaultScale = 100,
	SCALE_MIN = 50,
	SCALE_MAX = 200,
	SCALE_STEP = 10,

	SCAN_MAX_DIST = 40,          -- old fixed radius (kept for reference; the setting below is used)
	scanRange = 15,              -- "Scan Hammer Range" setting, meters (5..20, default 15)
	SCAN_RANGE_MIN = 5,
	SCAN_RANGE_MAX = 20,
	SCAN_RANGE_STEP = 1,
	SCAN_RANGE_DEFAULT = 15,
	eventRange = 30,             -- "World Event Range" setting, meters (5..100 in steps of 5, default 30)
	EVENT_RANGE_MIN = 5,
	EVENT_RANGE_MAX = 100,
	EVENT_RANGE_STEP = 5,
	EVENT_RANGE_DEFAULT = 30,
	EVENT_RANGE_KEY = "Option-slider:IBChatOptEventRange",   -- same saved-setting name style as the other slider rows
	eventRangeLoaded = false,
	lootQuality = {},            -- itemTypeId -> { q = CY quality, at = ms } remembered from scans
	bagSnap = {},                -- itemTypeId -> { [quality] = totalQty } for reward bag-delta lookup
	LOOT_QUALITY_MS = 1800000,   -- remember scan qualities for 30 min (thumpers take a while)
	SCAN_CACHE_MS = 120000,      -- keep expired/recent scan reports for 2 min (ms)
	SCAN_MAX_ROWS = 6,
	CHAN_MAX_ROWS = 7,
	MSG_MAX_LEN = 256,

	settingsOpen = false,
	shareOpen = false,
	shareDropOpen = false,

	scanCache = {},              -- tostring(scanId) -> cached scan record
	lineRecs = setmetatable({}, { __mode = "k" }), -- hit widget -> chat record (weak keys)

	shareState = {
		loc = true,
		locn = false,
		scan = nil,
		mats = {},               -- array of { name, pctText, pct, checked, quality, rarity }
		event = nil,
		includeEvent = false,
		channel = "zone",
		channels = {},
	},
}

-- Safe numeric parser (Firefall's tonumber("-") returns 0 instead of nil).
function IBCHAT_BETTER.ParseNum(s)
	if type(s) == "number" then return s end
	if type(s) ~= "string" then return nil end
	if string.match(s, "^%s*%-?%d+%.?%d*%s*$") == nil and string.match(s, "^%s*%-?%.%d+%s*$") == nil then
		return nil
	end
	return tonumber(s)
end

function IBCHAT_BETTER.ClampScale(v)
	local n = IBCHAT_BETTER.ParseNum(v)
	if n == nil then return 100 end
	n = math.floor(n / IBCHAT_BETTER.SCALE_STEP + 0.5) * IBCHAT_BETTER.SCALE_STEP
	if n < IBCHAT_BETTER.SCALE_MIN then n = IBCHAT_BETTER.SCALE_MIN end
	if n > IBCHAT_BETTER.SCALE_MAX then n = IBCHAT_BETTER.SCALE_MAX end
	return n
end

-- Keep the Scan Hammer Range a whole number from 5 to 20.
function IBCHAT_BETTER.ClampScanRange(v)
	local n = IBCHAT_BETTER.ParseNum(v)
	if n == nil then return IBCHAT_BETTER.SCAN_RANGE_DEFAULT end
	n = math.floor(n + 0.5)
	if n < IBCHAT_BETTER.SCAN_RANGE_MIN then n = IBCHAT_BETTER.SCAN_RANGE_MIN end
	if n > IBCHAT_BETTER.SCAN_RANGE_MAX then n = IBCHAT_BETTER.SCAN_RANGE_MAX end
	return n
end

function IBCHAT_BETTER.ScanRange()
	return IBCHAT_BETTER.ClampScanRange(IBCHAT_BETTER.scanRange)
end

-- Keep the World Event Range a multiple of 5 from 5 to 100.
-- Anything missing or not a number goes back to the default (30).
function IBCHAT_BETTER.ClampEventRange(v)
	local n = IBCHAT_BETTER.ParseNum(v)
	if n == nil then return IBCHAT_BETTER.EVENT_RANGE_DEFAULT end
	local step = IBCHAT_BETTER.EVENT_RANGE_STEP
	n = math.floor(n / step + 0.5) * step
	if n < IBCHAT_BETTER.EVENT_RANGE_MIN then n = IBCHAT_BETTER.EVENT_RANGE_MIN end
	if n > IBCHAT_BETTER.EVENT_RANGE_MAX then n = IBCHAT_BETTER.EVENT_RANGE_MAX end
	return n
end

-- Read the saved World Event Range once (after /reloadui or a game restart).
-- It is saved with the same key style the gear popup uses for its other sliders.
function IBCHAT_BETTER.LoadEventRange()
	if IBCHAT_BETTER.eventRangeLoaded then return end
	IBCHAT_BETTER.eventRangeLoaded = true
	if Component ~= nil and type(Component.GetSetting) == "function" then
		local saved = Component.GetSetting(IBCHAT_BETTER.EVENT_RANGE_KEY)
		if saved ~= nil then IBCHAT_BETTER.eventRange = IBCHAT_BETTER.ClampEventRange(saved) end
	end
end

-- Current World Event Range in meters.
function IBCHAT_BETTER.EventRange()
	IBCHAT_BETTER.LoadEventRange()
	return IBCHAT_BETTER.ClampEventRange(IBCHAT_BETTER.eventRange)
end

-- Save a new World Event Range (nil or the default removes the saved value).
function IBCHAT_BETTER.SetEventRange(v)
	local n = IBCHAT_BETTER.ClampEventRange(v)
	IBCHAT_BETTER.eventRangeLoaded = true
	IBCHAT_BETTER.eventRange = n
	if Component ~= nil and type(Component.SaveSetting) == "function" then
		if n == IBCHAT_BETTER.EVENT_RANGE_DEFAULT then
			Component.SaveSetting(IBCHAT_BETTER.EVENT_RANGE_KEY, nil)
		else
			Component.SaveSetting(IBCHAT_BETTER.EVENT_RANGE_KEY, n)
		end
	end
	return n
end

-- "Reset All Chat Settings" was clicked: go back to 30 m and forget the saved value.
function IBCHAT_BETTER.ResetEventRange()
	IBCHAT_BETTER.SetEventRange(IBCHAT_BETTER.EVENT_RANGE_DEFAULT)
end

function IBCHAT_BETTER.Bool(v, default)
	if v == nil then return default end
	if v == true or v == "true" or v == 1 or v == "1" then return true end
	if v == false or v == "false" or v == 0 or v == "0" then return false end
	return default
end

local function IBCHAT_BETTER_NowMs()
	if System ~= nil and System.GetClientTime ~= nil then
		return IBCHAT_BETTER.ParseNum(System.GetClientTime()) or 0
	end
	return 0
end

local function IBCHAT_BETTER_ScreenSize()
	local sw, sh = 1920, 1080
	if Component ~= nil and Component.GetScreenSize ~= nil then
		local w, h = Component.GetScreenSize()
		if type(w) == "number" and w > 0 then sw = w end
		if type(h) == "number" and h > 0 then sh = h end
	end
	return sw, sh
end

local function IBCHAT_BETTER_Trim(s)
	if type(s) ~= "string" then return "" end
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

local function IBCHAT_BETTER_SetText(id, text, color)
	if Component == nil or Component.GetWidget == nil then return end
	local w = Component.GetWidget(id)
	if w == nil then return end
	if text ~= nil then w:SetText(text) end
	if color ~= nil and w.SetTextColor ~= nil then w:SetTextColor(color) end
end

local function IBCHAT_BETTER_Show(id, on)
	if Component == nil or Component.GetWidget == nil then return end
	local w = Component.GetWidget(id)
	if w ~= nil then w:Show(on == true) end
end

-- Clamp a popup frame (w x h) to stay completely on screen, anchored near main chat.
function IBCHAT_BETTER.PlacePopupNearMain(frame, w, h)
	if frame == nil then return end
	local sw, sh = IBCHAT_BETTER_ScreenSize()
	local x, y = 20, sh - h - 260
	local mainFrame = IBCHAT_BETTER.GetMainFrame ~= nil and IBCHAT_BETTER.GetMainFrame() or nil
	if mainFrame ~= nil and mainFrame.GetBounds ~= nil then
		local b = mainFrame:GetBounds()
		if type(b) == "table" and type(b.left) == "number" and type(b.top) == "number" then
			local bw = (type(b.width) == "number" and b.width > 0) and b.width or 400
			x = b.left + bw - w
			y = b.top - h - 6
			if y < 6 then y = b.top + 24 end
		end
	end
	if x + w > sw - 6 then x = sw - 6 - w end
	if y + h > sh - 6 then y = sh - 6 - h end
	if x < 6 then x = 6 end
	if y < 6 then y = 6 end
	frame:SetDims(string.format("left:%d; top:%d; width:%d; height:%d", math.floor(x + 0.5), math.floor(y + 0.5), w, h))
end

-- --------------------------------------------------------------------------
-- Header right-side buttons (Share "S" + Settings Gear)
-- --------------------------------------------------------------------------
function IBCHAT_BETTER.HeaderRightReserve(barH)
	local h = (type(barH) == "number" and barH > 0) and barH or 20
	return h * 2 + 8
end

function IBCHAT_BETTER.LayoutHeaderButtons(barH)
	if Component == nil or Component.GetWidget == nil then return end
	local h = (type(barH) == "number" and barH > 0) and barH or 20
	local gear = Component.GetWidget("IBChatGearBtn")
	if gear ~= nil then
		gear:SetDims(string.format("right:100%%-2; width:%d; top:0; height:%d", h, h))
	end
	local share = Component.GetWidget("IBChatShareBtn")
	if share ~= nil then
		share:SetDims(string.format("right:100%%-%d; width:%d; top:0; height:%d", h + 4, h, h))
	end
	local shareText = Component.GetWidget("IBChatShareBtnText")
	if shareText ~= nil then
		shareText:SetText("S")
		if shareText.SetTextColor ~= nil then shareText:SetTextColor("#DCE8F5") end
	end
end

function IBChat_OnGearEnter()
	local icon = Component.GetWidget("IBChatGearIcon")
	if icon ~= nil and icon.SetParam ~= nil then icon:SetParam("tint", "#FFFFFF") end
	local bg = Component.GetWidget("IBChatGearBtnBg")
	if bg ~= nil and bg.SetParam ~= nil then bg:SetParam("alpha", 0.55) end
end

function IBChat_OnGearLeave()
	local icon = Component.GetWidget("IBChatGearIcon")
	if icon ~= nil and icon.SetParam ~= nil then icon:SetParam("tint", "#B8C8D8") end
	local bg = Component.GetWidget("IBChatGearBtnBg")
	if bg ~= nil and bg.SetParam ~= nil then bg:SetParam("alpha", 0.25) end
end

function IBChat_OnShareBtnEnter()
	local bg = Component.GetWidget("IBChatShareBtnBg")
	if bg ~= nil and bg.SetParam ~= nil then bg:SetParam("alpha", 0.55) end
	IBCHAT_BETTER_SetText("IBChatShareBtnText", nil, "#FFFFFF")
end

function IBChat_OnShareBtnLeave()
	local bg = Component.GetWidget("IBChatShareBtnBg")
	if bg ~= nil and bg.SetParam ~= nil then bg:SetParam("alpha", 0.25) end
	IBCHAT_BETTER_SetText("IBChatShareBtnText", nil, "#DCE8F5")
end

-- --------------------------------------------------------------------------
-- Feature 3: Timestamp Formatting (12h/24h + Show Seconds)
-- --------------------------------------------------------------------------
-- Accepts "HH:MM:SS" or "HH:MM" (and leaves any unrecognised string untouched).
function IBCHAT_BETTER.FormatStamp(stamp, use24h, showSec)
	if type(stamp) ~= "string" or stamp == "" then return "" end
	local hs, ms, ss = string.match(stamp, "^(%d%d?):(%d%d):(%d%d)$")
	if hs == nil then
		hs, ms = string.match(stamp, "^(%d%d?):(%d%d)$")
	end
	if hs == nil then return stamp end
	local h = tonumber(hs)
	local m = tonumber(ms)
	local s = ss ~= nil and tonumber(ss) or nil
	if h == nil or m == nil or h < 0 or h > 23 or m < 0 or m > 59 then return stamp end
	if s ~= nil and (s < 0 or s > 59) then s = nil end
	local want24 = (use24h ~= false)
	local wantSec = (showSec == true) and (s ~= nil)
	if want24 then
		if wantSec then
			return string.format("%02d:%02d:%02d", h, m, s)
		end
		return string.format("%02d:%02d", h, m)
	else
		local ampm = (h >= 12) and "PM" or "AM"
		local h12 = h % 12
		if h12 == 0 then h12 = 12 end
		if wantSec then
			return string.format("%d:%02d:%02d %s", h12, m, s, ampm)
		end
		return string.format("%d:%02d %s", h12, m, ampm)
	end
end

-- --------------------------------------------------------------------------
-- Feature 5: Chat Window Scaling (Default + Per-Tab)
-- --------------------------------------------------------------------------
function IBCHAT_BETTER.ScaleForTab(tab)
	if tab ~= nil and type(tab.scale) == "number" then
		return IBCHAT_BETTER.ClampScale(tab.scale)
	end
	return IBCHAT_BETTER.ClampScale(IBCHAT_BETTER.defaultScale)
end

function IBCHAT_BETTER.ApplyFrameScale(frame, pct)
	if frame == nil or frame.SetParam == nil then return end
	local s = IBCHAT_BETTER.ClampScale(pct) / 100
	frame:SetParam("ScaleX", s)
	frame:SetParam("ScaleY", s)
end

function IBCHAT_BETTER.ApplyScales()
	if IBCHAT_BETTER.GetScaleTargets ~= nil then
		local targets = IBCHAT_BETTER.GetScaleTargets()
		if type(targets) == "table" then
			for _, t in ipairs(targets) do
				IBCHAT_BETTER.ApplyFrameScale(t.frame, IBCHAT_BETTER.ScaleForTab(t.tab))
			end
		end
	end
end

-- --------------------------------------------------------------------------
-- Feature 1: In-Chat Default Chat Settings Popup
-- --------------------------------------------------------------------------
IBCHAT_BETTER.SETTINGS_W = 316
IBCHAT_BETTER.SETTINGS_H = 408   -- extra rows: Scan Hammer Range and World Event Range

IBCHAT_BETTER.SETTINGS_ROWS = {
	{ id = "Font",       optId = "IBChatOptFont",       label = "Font Size",           kind = "slider", field = "font",       min = 10, max = 18,  step = 1,  default = 11,   suffix = "" },
	{ id = "HeaderFont", optId = "IBChatOptHeaderFont", label = "Header Font Size",    kind = "slider", field = "headerFont", min = 10, max = 18,  step = 1,  default = 12,   suffix = "" },
	{ id = "Scale",      optId = "IBChatOptScale",      label = "Window Scale",        kind = "slider", field = "scale",      min = 50, max = 200, step = 10, default = 100,  suffix = "%" },
	{ id = "Opacity",    optId = "IBChatOptOpacity",    label = "Background Opacity",  kind = "slider", field = "opacity",    min = 0,  max = 100, step = 5,  default = 70,   suffix = "%" },
	{ id = "FadeDelay",  optId = "IBChatOptFadeDelay",  label = "Fade Delay",          kind = "slider", field = "fadeDelay",  min = 0,  max = 60,  step = 1,  default = 10,   suffix = "s" },
	{ id = "FadeTo",     optId = "IBChatOptFadeTo",     label = "Fade To Opacity",     kind = "slider", field = "fadeTo",     min = 0,  max = 100, step = 5,  default = 50,   suffix = "%" },
	{ id = "Time",       optId = "IBChatOptTime",       label = "Show Timestamps",     kind = "check",  field = "time",       default = true,  onText = "On",      offText = "Off" },
	{ id = "Time24h",    optId = "IBChatOptTime24h",    label = "Time Format",         kind = "check",  field = "time24h",    default = true,  onText = "24-Hour", offText = "12-Hour" },
	{ id = "TimeSec",    optId = "IBChatOptTimeSec",    label = "Show Seconds",        kind = "check",  field = "timeSec",    default = false, onText = "On",      offText = "Off" },
	{ id = "Unread",     optId = "IBChatOptUnread",     label = "Unread Highlights",   kind = "check",  field = "unread",     default = false, onText = "On",      offText = "Off" },
	{ id = "History",    optId = "IBChatOptHistory",    label = "Save History",        kind = "check",  field = "history",    default = true,  onText = "On",      offText = "Off" },
	{ id = "ScanRange",  optId = "IBChatOptScanRange",  label = "Scan Hammer Range",   kind = "slider", field = "scanRange",  min = 5,  max = 20,  step = 1,  default = 15,   suffix = "m" },
	-- World Event Range lives only in IBChatBetter (saved under its own key), so it
	-- is handled separately from the rows above in the click handler.
	{ id = "EventRange", optId = "IBChatOptEventRange", label = "World Event Range",   kind = "slider", field = "eventRange", min = 5,  max = 100, step = 5,  default = 30,   suffix = "m", own = true },
}

function IBCHAT_BETTER.SaveOption(row, val)
	if Component == nil or Component.SaveSetting == nil then return end
	local key = "Option-" .. (row.kind == "check" and "checkbox" or "slider") .. ":" .. row.optId
	if val == row.default then
		Component.SaveSetting(key, nil)
	else
		Component.SaveSetting(key, val)
	end
end

function IBCHAT_BETTER.SetSettingValue(optId, val)
	local row = nil
	for _, r in ipairs(IBCHAT_BETTER.SETTINGS_ROWS) do
		if r.optId == optId then row = r; break end
	end
	if row == nil then return end
	if row.own then
		IBCHAT_BETTER.SetEventRange(val)
		if IBCHAT_BETTER.settingsOpen then IBCHAT_BETTER.RefreshSettingsPopup() end
		return
	end
	IBCHAT_BETTER.SaveOption(row, val)
	if IBChat_OnChatSetting ~= nil then
		IBChat_OnChatSetting(optId, val)
	end
	if IBCHAT_BETTER.settingsOpen then
		IBCHAT_BETTER.RefreshSettingsPopup()
	end
end

function IBCHAT_BETTER.RefreshSettingsPopup()
	local cur = IBCHAT_BETTER.GetDefaultSettings ~= nil and IBCHAT_BETTER.GetDefaultSettings() or {}
	IBCHAT_BETTER_SetText("IBChatSettingsTitle", "Default Chat Settings", "#FFFFFF")
	IBCHAT_BETTER_SetText("IBChatSettingsCloseX", "X", "#FFFFFF")
	IBCHAT_BETTER_SetText("IBChatSettingsResetText", "Reset All Chat Settings", "#FFFFFF")
	for _, row in ipairs(IBCHAT_BETTER.SETTINGS_ROWS) do
		local p = "IBChatSet" .. row.id
		IBCHAT_BETTER_SetText(p .. "Label", row.label, "#FFFFFF")
		local v = cur[row.field]
		if row.own then v = IBCHAT_BETTER.EventRange() end
		if v == nil then v = row.default end
		if row.kind == "slider" then
			local text = tostring(v) .. (row.suffix or "")
			if row.id == "FadeDelay" and v == 0 then text = "Off" end
			IBCHAT_BETTER_SetText(p .. "Value", text, "#FFE08A")
			IBCHAT_BETTER_SetText(p .. "MinusText", "-", "#FFFFFF")
			IBCHAT_BETTER_SetText(p .. "PlusText", "+", "#FFFFFF")
		else
			local isOn = (v == true)
			IBCHAT_BETTER_SetText(p .. "Value", isOn and row.onText or row.offText, isOn and "#8AE8A0" or "#B8C4D0")
			local bg = Component.GetWidget(p .. "ToggleBg")
			if bg ~= nil and bg.SetParam ~= nil then
				bg:SetParam("tint", isOn and "#2D6A3A" or "#26323F")
			end
		end
	end
end

function IBCHAT_BETTER.OpenSettings()
	local f = Component.GetFrame("IBChatSettingsFrame")
	if f == nil then return end
	if IBCHAT_BETTER.CloseMenu ~= nil then IBCHAT_BETTER.CloseMenu() end
	if IBCHAT_BETTER.CloseTypingForMenu ~= nil then IBCHAT_BETTER.CloseTypingForMenu() end
	IBCHAT_BETTER.settingsOpen = true
	IBCHAT_BETTER.RefreshSettingsPopup()
	IBCHAT_BETTER.PlacePopupNearMain(f, IBCHAT_BETTER.SETTINGS_W, IBCHAT_BETTER.SETTINGS_H)
	local catcher = Component.GetFrame("IBChatMenuCatcher")
	if catcher ~= nil then catcher:Show(true) end
	f:Show(true)
	if IBCHAT_MarkMenuOpened ~= nil then IBCHAT_MarkMenuOpened() end
	if IBCHAT_BETTER.UpdateClickOutside ~= nil then IBCHAT_BETTER.UpdateClickOutside() end
end

function IBCHAT_BETTER.CloseSettings()
	local was = IBCHAT_BETTER.settingsOpen
	IBCHAT_BETTER.settingsOpen = false
	local f = Component.GetFrame("IBChatSettingsFrame")
	if f ~= nil then f:Show(false) end
	return was
end

function IBChat_OnGearClick()
	if IBCHAT_BETTER.settingsOpen then
		if IBCHAT_BETTER.CloseMenu ~= nil then IBCHAT_BETTER.CloseMenu() end
	else
		IBCHAT_BETTER.OpenSettings()
	end
end

function IBChat_OnSettingsClose()
	if IBCHAT_BETTER.CloseMenu ~= nil then IBCHAT_BETTER.CloseMenu() end
end

function IBChat_OnSettingsClick(args)
	if type(args) ~= "table" or args.widget == nil then return end
	local tag = tostring(args.widget:GetTag() or "")
	if tag == "Reset" then
		if IBCHAT_BETTER.CloseMenu ~= nil then IBCHAT_BETTER.CloseMenu() end
		if IBCHAT_RESET ~= nil and IBCHAT_RESET.All ~= nil then IBCHAT_RESET.All() end
		IBCHAT_BETTER.ResetEventRange()
		return
	end
	local cur = IBCHAT_BETTER.GetDefaultSettings ~= nil and IBCHAT_BETTER.GetDefaultSettings() or {}
	local id, dir = string.match(tag, "^(%a+)([%+%-])$")
	if id ~= nil then
		for _, row in ipairs(IBCHAT_BETTER.SETTINGS_ROWS) do
			if row.id == id and row.kind == "slider" then
				local v = IBCHAT_BETTER.ParseNum(cur[row.field])
				if row.own then v = IBCHAT_BETTER.EventRange() end
				if v == nil then v = row.default end
				v = v + ((dir == "+") and row.step or -row.step)
				if v < row.min then v = row.min end
				if v > row.max then v = row.max end
				IBCHAT_BETTER.SetSettingValue(row.optId, v)
				return
			end
		end
		return
	end
	for _, row in ipairs(IBCHAT_BETTER.SETTINGS_ROWS) do
		if row.id == tag and row.kind == "check" then
			local v = cur[row.field]
			if v == nil then v = row.default end
			IBCHAT_BETTER.SetSettingValue(row.optId, not (v == true))
			return
		end
	end
end

-- --------------------------------------------------------------------------
-- Feature 2: Share Popup (Location, Nearby, Scan Hammer, Event, Channel)
-- --------------------------------------------------------------------------
IBCHAT_BETTER.SHARE_W = 450   -- wider so long "Share Nearby" POI names fit

function IBCHAT_BETTER.FormatPct(p)
	local n = IBCHAT_BETTER.ParseNum(p)
	if n == nil or n <= 0 then return "0%" end
	local pct = n * 100
	if pct < 0.1 then return "<0.1%" end
	return string.format("%.1f%%", pct)
end

-- Cache Scan Hammer events (ON_RESOURCE_SCAN_REPORT / UPDATED / EXPIRED).
function IBCHAT_BETTER.CacheScan(scanId, info)
	if scanId == nil then return end
	local key = tostring(scanId)
	if info == nil and Game ~= nil and Game.GetResourceScanInfo ~= nil then
		info = Game.GetResourceScanInfo(scanId)
	end
	if type(info) ~= "table" or type(info.x) ~= "number" or type(info.y) ~= "number" then return end
	IBCHAT_BETTER.RememberScanQualities(info.composition)
	IBCHAT_BETTER.scanCache[key] = {
		scanId = scanId,
		x = info.x,
		y = info.y,
		z = info.z or 0,
		ownerId = info.ownerId,
		locked = info.locked,
		composition = info.composition,
		cachedAt = IBCHAT_BETTER_NowMs(),
		live = true,
	}
end

function IBChat_OnResourceScanReport(args)
	if type(args) == "table" and args.scanId ~= nil then
		IBCHAT_BETTER.CacheScan(args.scanId, nil)
	end
end

function IBChat_OnResourceScanUpdated(args)
	if type(args) == "table" and args.scanId ~= nil then
		IBCHAT_BETTER.CacheScan(args.scanId, nil)
	end
end

function IBChat_OnResourceScanExpired(args)
	if type(args) ~= "table" or args.scanId == nil then return end
	local entry = IBCHAT_BETTER.scanCache[tostring(args.scanId)]
	if entry ~= nil then
		entry.live = false
		entry.cachedAt = IBCHAT_BETTER_NowMs()
	end
end

-- Remember the CY quality of each resource in a scan report, so loot /
-- encounter award lines ("Received: Raw Copper[CY]") can show the same
-- [CY-###] number. On ARES-35 the loot and encounter reward events do not
-- carry a quality value, so the scan report is where the number comes from.
IBCHAT_BETTER.CY_SAVE_KEY = "IBChatCY_v1"
IBCHAT_BETTER.CY_MAX_SAVED = 64
IBCHAT_BETTER.cyLoaded = false            -- saved CY qualities read once per UI load

-- Persist the resolved CY quality table (bounded to 64 newest entries) so
-- known CY numbers and tier colors survive /reloadui.
function IBCHAT_BETTER.PersistLootQualities()
	if Component == nil or type(Component.SaveSetting) ~= "function" then return end
	local rows = {}
	for sid, e in pairs(IBCHAT_BETTER.lootQuality) do
		if type(e) == "table" and type(e.q) == "number" and e.q > 0 then
			rows[#rows + 1] = { sid = tostring(sid), q = e.q, tier = tostring(e.tier or ""), at = tonumber(e.at) or 0 }
		end
	end
	if #rows > IBCHAT_BETTER.CY_MAX_SAVED then
		table.sort(rows, function(a, b) return a.at > b.at end)
		for i = IBCHAT_BETTER.CY_MAX_SAVED + 1, #rows do
			IBCHAT_BETTER.lootQuality[rows[i].sid] = nil
			rows[i] = nil
		end
	end
	local parts = {}
	for i = 1, #rows do
		local r = rows[i]
		parts[i] = r.sid .. "=" .. tostring(r.q) .. "," .. r.tier
	end
	Component.SaveSetting(IBCHAT_BETTER.CY_SAVE_KEY, table.concat(parts, "\n"))
end

-- Reload persisted CY qualities on component load / after /reloadui.
-- Read the saved CY qualities once. Lines that are damaged are skipped.
-- A quality already known in this session is not overwritten.
function IBCHAT_BETTER.LoadSavedQualities()
	if IBCHAT_BETTER.cyLoaded then return end
	IBCHAT_BETTER.cyLoaded = true
	if Component == nil or type(Component.GetSetting) ~= "function" then return end
	local saved = Component.GetSetting(IBCHAT_BETTER.CY_SAVE_KEY)
	if type(saved) ~= "string" or saved == "" then return end
	local now = IBCHAT_BETTER_NowMs()
	local count = 0
	for line in string.gmatch(saved, "[^\r\n]+") do
		if count >= IBCHAT_BETTER.CY_MAX_SAVED then break end
		local sid, qStr, tier = string.match(line, "^(%d+)=(%d+),?(%a*)$")
		local q = tonumber(qStr)
		if sid and q and q > 0 and IBCHAT_BETTER.lootQuality[sid] == nil then
			local qi = math.floor(q + 0.5)
			local t = (tier and tier ~= "") and tier or IBCHAT_BETTER.QualityTier(qi)
			IBCHAT_BETTER.lootQuality[sid] = {
				q = qi,
				tier = t,
				color = IBCHAT_BETTER.QUALITY_COLORS[t or "common"] or "#FFFFFF",
				at = now,
			}
			count = count + 1
		end
	end
end

-- Save one resolved CY quality for an itemTypeId (and persist to settings).
function IBCHAT_BETTER.SaveLootQuality(itemTypeId, quality, skipPersist)
	if itemTypeId == nil then return end
	local q = IBCHAT_BETTER.ParseNum(quality)
	if q == nil or q <= 0 then return end
	local qi = math.floor(q + 0.5)
	local sid = tostring(itemTypeId)
	local prev = IBCHAT_BETTER.lootQuality[sid]
	local tier = IBCHAT_BETTER.QualityTier(qi)
	IBCHAT_BETTER.lootQuality[sid] = {
		q = qi,
		tier = tier,
		color = IBCHAT_BETTER.QUALITY_COLORS[tier or "common"] or "#FFFFFF",
		at = IBCHAT_BETTER_NowMs(),
	}
	if not skipPersist and (type(prev) ~= "table" or prev.q ~= qi) then
		IBCHAT_BETTER.PersistLootQualities()
	end
end

function IBCHAT_BETTER.RememberScanQualities(composition)
	if type(composition) ~= "table" then return end
	local changed = false
	for _, comp in ipairs(composition) do
		if type(comp) == "table" and comp.itemTypeId ~= nil then
			local q = IBCHAT_BETTER.ParseNum(comp.resource_quality)
			if q ~= nil and q > 0 then
				IBCHAT_BETTER.SaveLootQuality(comp.itemTypeId, q, true)
				changed = true
			end
		end
	end
	if changed then
		IBCHAT_BETTER.PersistLootQualities()
	end
end

-- Quality remembered from a recent scan, bag delta, or persisted CY cache.
function IBCHAT_BETTER.LookupLootQuality(itemTypeId)
	if itemTypeId == nil then return nil end
	IBCHAT_BETTER.LoadSavedQualities()
	local e = IBCHAT_BETTER.lootQuality[tostring(itemTypeId)]
	if type(e) ~= "table" then return nil end
	-- remembered qualities are only used for 30 minutes (LOOT_QUALITY_MS)
	local now = IBCHAT_BETTER_NowMs()
	if now > 0 and (now - (e.at or 0)) > IBCHAT_BETTER.LOOT_QUALITY_MS then
		IBCHAT_BETTER.lootQuality[tostring(itemTypeId)] = nil
		return nil
	end
	return e.q
end

-- Read current resource stacks with CY quality from Player.GetItems() (same live
-- bag cache CoreInventory reads). Returns map: tostring(sdbId) -> { [q] = totalQty }.
function IBCHAT_BETTER.ReadBagResources()
	local map = {}
	if Player == nil or type(Player.GetItems) ~= "function" then return map end
	local raw = Player.GetItems()
	if type(raw) ~= "table" then return map end
	for _, v in pairs(raw) do
		if type(v) == "table" then
			local id = v.item_sdb_id or v.sdb_id or v.itemTypeId or v.type_id
			local q = IBCHAT_BETTER.ParseNum(v.quality or v.resource_quality or v.stat)
			local qty = IBCHAT_BETTER.ParseNum(v.quantity or v.count) or 1
			if id ~= nil and q ~= nil and q > 0 then
				local sid = tostring(id)
				local qi = math.floor(q + 0.5)
				local bucket = map[sid]
				if bucket == nil then bucket = {}; map[sid] = bucket end
				bucket[qi] = (bucket[qi] or 0) + qty
			end
		end
	end
	return map
end

function IBCHAT_BETTER.SnapshotBag()
	-- Kept for callers that want a quick local-cache snapshot. The real
	-- baseline comes from the live bag endpoint (RefreshBagSnapshotAsync).
	local m = IBCHAT_BETTER.ReadBagResources()
	if next(m) ~= nil or next(IBCHAT_BETTER.bagSnap) == nil then
		IBCHAT_BETTER.bagSnap = m
	end
end

-- Match a rewarded/looted resource against which CY quality stack in the bag
-- just increased. Updates bagSnap for that itemTypeId after checking.
function IBCHAT_BETTER.LookupBagDeltaQuality(itemTypeId, deltaQty)
	if itemTypeId == nil then return nil end
	local sid = tostring(itemTypeId)
	local curMap = IBCHAT_BETTER.ReadBagResources()
	local cur = curMap[sid]
	local prev = IBCHAT_BETTER.bagSnap[sid]
	-- Only let the local cache move the baseline when it actually knows this
	-- resource. Player.GetItems() usually has no CY bag resources, and writing
	-- its empty result here used to wipe the live baseline snapshot.
	if type(cur) == "table" then
		IBCHAT_BETTER.bagSnap[sid] = cur
	end
	if type(cur) ~= "table" then return nil end
	local bestQ, bestGain, exactQ = nil, 0, nil
	local soleQ, stackCount = nil, 0
	for q, qty in pairs(cur) do
		stackCount = stackCount + 1
		soleQ = q
		local oldQty = (type(prev) == "table" and prev[q]) or 0
		local gain = qty - oldQty
		if gain > 0 then
			if deltaQty ~= nil and deltaQty > 0 and math.abs(gain - deltaQty) < 0.5 then
				exactQ = q
			end
			if gain > bestGain then
				bestGain = gain
				bestQ = q
			end
		end
	end
	if exactQ ~= nil then return exactQ end
	if bestQ ~= nil then return bestQ end
	if stackCount == 1 and soleQ ~= nil then return soleQ end
	return nil
end

-- Quality for a loot / award line: the event's own quality when it has one,
-- otherwise the bag stack whose quantity just increased, otherwise a recent
-- Scan Hammer report of the same resource.
function IBCHAT_BETTER.LootQuality(args, itemInfo)
	if type(args) == "table" then
		for _, k in ipairs({ "quality", "resource_quality", "item_quality" }) do
			local q = IBCHAT_BETTER.ParseNum(args[k])
			if q ~= nil and q > 0 then
				local qi = math.floor(q + 0.5)
				IBCHAT_BETTER.SaveLootQuality(args.itemTypeId, qi)
				return qi, true
			end
		end
		local bq = IBCHAT_BETTER.LookupBagDeltaQuality(args.itemTypeId, IBCHAT_BETTER.ParseNum(args.quantity))
		if bq ~= nil then
			IBCHAT_BETTER.SaveLootQuality(args.itemTypeId, bq)
			return bq, false
		end
		local q = IBCHAT_BETTER.LookupLootQuality(args.itemTypeId)
		if q ~= nil then return q, false end
	end
	return nil, false
end

-- Quality tier colours, copied from the game's skin (human_skin.xml <Color>):
-- the same colours the Resource Scan hologram uses for each tier.
IBCHAT_BETTER.QUALITY_COLORS = {
	salvage = "#A0A0A0",
	common = "#FFFFFF",
	uncommon = "#6FD05E",
	rare = "#4499FF",
	epic = "#AA30EE",
	legendary = "#FF6630",
}

-- Tier name for a CY quality number. Same limits as the stock
-- lib_Items.GetResourceQualityColor: 1000+ legendary, 901+ epic, 701+ rare,
-- 401+ uncommon, anything lower common. Returns nil when there is no quality.
function IBCHAT_BETTER.QualityTier(quality)
	local q = IBCHAT_BETTER.ParseNum(quality)
	if q == nil or q <= 0 then return nil end
	if LIB_ITEMS ~= nil and LIB_ITEMS.GetResourceQualityColor ~= nil then
		local tier = LIB_ITEMS.GetResourceQualityColor(q)
		if type(tier) == "string" and IBCHAT_BETTER.QUALITY_COLORS[tier] ~= nil then return tier end
	end
	if q >= 1000 then return "legendary" end
	if q >= 901 then return "epic" end
	if q >= 701 then return "rare" end
	if q >= 401 then return "uncommon" end
	return "common"
end

-- Colour for a material row in the Share checklist.
-- With a quality number: the tier colour of that number (e.g. 776 = rare = blue).
-- Without one (Sifted Earth): the item's own rarity colour, else white.
-- Every row keeps its tier colour, checked or not: the checkbox (and the
-- percent colour) already shows which materials are picked.
function IBCHAT_BETTER.MaterialColor(m)
	local tier = IBCHAT_BETTER.QualityTier(m.quality)
	if tier == nil and type(m.rarity) == "string" and m.rarity ~= "" then tier = m.rarity end
	return IBCHAT_BETTER.QUALITY_COLORS[tier or "common"] or "#FFFFFF"
end

-- Put the CY quality number into a resource name, the same way the stock
-- Resource Scan hologram does it (lib_Items.GetNameTextFormat).
-- Raw resource names end in the marker "^CY", e.g. "Raw Carbon^CY", and the
-- game draws that marker as "[CY]". With quality 776 we replace "^CY" with
-- the text "[CY-776]". Some other names use a "^Q" marker instead.
-- Names without a marker (Sifted Earth, Melded Crystite) stay the same.
function IBCHAT_BETTER.FormatQualityName(name, quality)
	if type(name) ~= "string" then return name end
	local q = IBCHAT_BETTER.ParseNum(quality)
	local hasQ = q ~= nil and q > 0
	local num = hasQ and tostring(math.floor(q + 0.5)) or ""
	-- "^Q" marks where a plain quality goes (shown as "-###").
	name = string.gsub(name, "%^Q", hasQ and ("-" .. num) or "")
	-- Raw resources are named like "Raw Carbon^CY". The game DRAWS "^CY" as
	-- "[CY]", so with a quality we swap "^CY" for the text "[CY-776]".
	-- Without a quality we leave "^CY" alone so it still shows as "[CY]".
	if hasQ then
		name = string.gsub(name, "%^CY", "[CY-" .. num .. "]")
	end
	-- Safety net: a plain "[CY]" with no marker gets "-###" inside the brackets.
	if hasQ and string.find(name, "[CY]", 1, true) ~= nil and string.find(name, "[CY-", 1, true) == nil then
		name = string.gsub(name, "%[CY%]", "[CY-" .. num .. "]")
	end
	return name
end

-- Extract sorted material entries from a scanInfo.composition table.
-- Matches stock ResourceScans.lua: non-salvage sorted highest % first.
function IBCHAT_BETTER.ExtractMaterials(composition)
	if type(composition) ~= "table" then return {} end
	local good, scrap = {}, {}
	for _, comp in ipairs(composition) do
		if type(comp) == "table" then
			local item = nil
			if Game ~= nil and Game.GetItemInfoByType ~= nil and comp.itemTypeId ~= nil then
				item = Game.GetItemInfoByType(comp.itemTypeId)
			end
			local name = (type(item) == "table" and type(item.name) == "string" and item.name ~= "")
				and item.name
				or ("Resource #" .. tostring(comp.itemTypeId or "?"))
			name = IBCHAT_BETTER.FormatQualityName(name, comp.resource_quality)
			local rarity = (type(item) == "table" and type(item.rarity) == "string") and item.rarity or ""
			local pct = IBCHAT_BETTER.ParseNum(comp.percent) or 0
			local entry = {
				name = name,
				pct = pct,
				pctText = IBCHAT_BETTER.FormatPct(pct),
				quality = comp.resource_quality,
				rarity = rarity,
				checked = false,   -- Share to Chat opens with no materials checked
			}
			if rarity == "salvage" then
				table.insert(scrap, entry)
			else
				table.insert(good, entry)
			end
		end
	end
	table.sort(good, function(a, b) return a.pct > b.pct end)
	table.sort(scrap, function(a, b) return a.pct > b.pct end)
	for _, e in ipairs(scrap) do
		table.insert(good, e)
	end
	return good
end

-- Find the nearest active (or recently cached) Scan Hammer report within SCAN_MAX_DIST meters.
function IBCHAT_BETTER.GetNearbyScan()
	local pos = nil
	if Player ~= nil and Player.GetPosition ~= nil then pos = Player.GetPosition() end
	if type(pos) ~= "table" or type(pos.x) ~= "number" or type(pos.y) ~= "number" then return nil end

	local candidates = {}
	local seen = {}
	-- 1. Live scans directly from ARES-35 API
	if Game ~= nil and Game.GetResourceScanIds ~= nil and Game.GetResourceScanInfo ~= nil then
		local ids = Game.GetResourceScanIds()
		if type(ids) == "table" then
			for i = 1, #ids do
				local id = ids[i]
				local info = Game.GetResourceScanInfo(id)
				if type(info) == "table" and type(info.x) == "number" and type(info.y) == "number" then
					local k = tostring(id)
					seen[k] = true
					IBCHAT_BETTER.CacheScan(id, info)
					table.insert(candidates, {
						scanId = id,
						x = info.x, y = info.y, z = info.z or 0,
						composition = info.composition,
					})
				end
			end
		end
	end
	-- 2. Recent cached scans (within SCAN_CACHE_MS)
	local now = IBCHAT_BETTER_NowMs()
	for k, entry in pairs(IBCHAT_BETTER.scanCache) do
		if now > 0 and (now - (entry.cachedAt or 0)) > IBCHAT_BETTER.SCAN_CACHE_MS then
			IBCHAT_BETTER.scanCache[k] = nil
		elseif not seen[k] and type(entry.x) == "number" and type(entry.y) == "number" then
			table.insert(candidates, entry)
		end
	end

	local best, bestD = nil, nil
	local maxD = IBCHAT_BETTER.ScanRange()
	for _, s in ipairs(candidates) do
		local dx = s.x - pos.x
		local dy = s.y - pos.y
		local d = math.sqrt(dx * dx + dy * dy)
		if d <= maxD and (bestD == nil or d < bestD) then
			bestD = d
			best = s
		end
	end
	if best == nil then return nil end
	local mats = IBCHAT_BETTER.ExtractMaterials(best.composition)
	return {
		scanId = best.scanId,
		x = best.x,
		y = best.y,
		dist = math.floor(bestD + 0.5),
		materials = mats,
	}
end

-- World boss events: the map marker title is only "ARES Mission: Threat Level N".
-- The mission card's description ("World boss: a Hisser Queen is starting a colony ...")
-- comes from the encounter's public info: ask with Encounter.RequestPublicInfo(encounterId),
-- and the answer arrives as ON_ENCOUNTER_INFO (args.encounter, args.data.description).
-- Answers are cached here by encounter id (IBChat_OnEncounterInfo fills the cache).
IBCHAT_BETTER.bossDesc = {}      -- [encounterId string] = description text
IBCHAT_BETTER.bossAsked = {}     -- [encounterId string] = true once asked
IBCHAT_BETTER.bossEnc = {}       -- [encounterId string] = encounter id as the game gave it

-- Encounter id of a map marker (from the marker list entry or the marker info).
function IBCHAT_BETTER.MarkerEncounterId(pair, info)
	local enc = nil
	if type(pair) == "table" and pair.encounterId ~= nil then enc = pair.encounterId end
	if enc == nil and type(info) == "table" and info.encounter ~= nil then enc = info.encounter end
	if enc == nil then return nil end
	local key = tostring(enc)
	-- "nil" / empty / 0 = marker without a real encounter (asking would log an error)
	if key == "" or key == "nil" or tonumber(key) == 0 then return nil end
	IBCHAT_BETTER.bossEnc[key] = enc
	return key
end

-- Ask the game for an ARES mission's public info once.
function IBCHAT_BETTER.AskEncounterDesc(key)
	if key == nil or IBCHAT_BETTER.bossDesc[key] ~= nil or IBCHAT_BETTER.bossAsked[key] then return end
	if Encounter == nil or Encounter.RequestPublicInfo == nil then return end
	IBCHAT_BETTER.bossAsked[key] = true
	Encounter.RequestPublicInfo(IBCHAT_BETTER.bossEnc[key] or key)
end

-- If the description says "World boss", return "World Boss <name>" (e.g. "World Boss Hisser Queen").
-- Returns nil when the description is not about a world boss.
--   "World boss: a Hisser Queen is starting a colony ..."  -> "World Boss Hisser Queen"
--   "World boss: an Ancient Aranha has appeared ..."       -> "World Boss Ancient Aranha"
--   "World boss: the Brood Mother ..."                     -> "World Boss Brood Mother"
--   no clear name                                          -> "World Boss"
function IBCHAT_BETTER.WorldBossName(desc)
	if type(desc) ~= "string" then return nil end
	-- ignore colour codes like #RRGGBB
	local clean = string.gsub(desc, "#%x%x%x%x%x%x", "")
	local low = string.lower(clean)
	local _, e = string.find(low, "world boss", 1, true)
	if e == nil then
		_, e = string.find(low, "world%-boss")
	end
	if e == nil then return nil end
	local rest = string.sub(clean, e + 1)
	-- a name only follows "world boss" when a ":" or "-" separates it
	if string.find(rest, "^%s*[:%-]") == nil then return "World Boss" end
	-- text after "world boss", dropping ":" / "-" / spaces
	rest = string.gsub(rest, "^[%s:%-%.,]+", "")
	-- drop a leading article
	local rl = string.lower(rest)
	for _, art in ipairs({ "a ", "an ", "the " }) do
		if string.sub(rl, 1, string.len(art)) == art then
			rest = string.sub(rest, string.len(art) + 1)
			break
		end
	end
	-- the name ends where a verb or punctuation starts
	local stop = nil
	local rl2 = " " .. string.lower(rest)
	for _, v in ipairs({ " is ", " has ", " have ", " are ", " was ", " will ", " appears ", " appeared ", " begins ", " started ", " starts ", " arrived ", " arrives ", " landed ", " spawned ", " awakens ", " awakes " }) do
		local vs = string.find(rl2, v, 1, true)
		if vs ~= nil and (stop == nil or vs < stop) then stop = vs end
	end
	for _, p in ipairs({ "%.", ",", "!", "%?", ";", ":", "%(", "%-" }) do
		local ps = string.find(rest, p)
		if ps ~= nil and (stop == nil or ps < stop) then stop = ps end
	end
	local name = rest
	if stop ~= nil then name = string.sub(rest, 1, stop - 1) end
	name = IBCHAT_BETTER_Trim(name)
	-- a clean name: not empty, not too long, at most 5 words
	local words = 0
	for _ in string.gmatch(name, "%S+") do words = words + 1 end
	if name == "" or string.len(name) > 40 or words > 5 then
		return "World Boss"
	end
	return "World Boss " .. name
end

-- Called by ON_ENCOUNTER_INFO (bound in the chat XML).
function IBChat_OnEncounterInfo(args)
	if type(args) ~= "table" or args.encounter == nil then return end
	local key = tostring(args.encounter)
	local desc = ""
	if type(args.data) == "table" and type(args.data.description) == "string" then
		desc = args.data.description
	end
	IBCHAT_BETTER.bossDesc[key] = desc
	-- if the Share popup is open, update the nearest event name right away
	if IBCHAT_BETTER.shareOpen == true and IBCHAT_BETTER.shareState ~= nil then
		IBCHAT_BETTER.shareState.event = IBCHAT_BETTER.GetNearestEvent()
		IBCHAT_BETTER.RefreshSharePopup()
	end
end

-- Find the nearest world event / encounter map marker using ARES-35's MapMarker API.
-- Only markers within the "World Event Range" setting (default 30 m) count.
-- Before this setting existed there was no distance limit at all.
function IBCHAT_BETTER.GetNearestEvent()
	if Game == nil or Game.GetMapMarkerList == nil or Game.GetMapMarkerInfo == nil then return nil end
	local pos = nil
	if Player ~= nil and Player.GetPosition ~= nil then pos = Player.GetPosition() end
	if type(pos) ~= "table" or type(pos.x) ~= "number" or type(pos.y) ~= "number" then return nil end
	local list = Game.GetMapMarkerList()
	if type(list) ~= "table" then return nil end

	local best, bestD = nil, nil
	local maxD = IBCHAT_BETTER.EventRange()
	for _, pair in pairs(list) do
		local markerId = type(pair) == "table" and pair.markerId or pair
		if markerId ~= nil then
			local info = Game.GetMapMarkerInfo(markerId)
			local encKey = IBCHAT_BETTER.MarkerEncounterId(pair, info)
			if type(info) == "table" and type(info.x) == "number" and type(info.y) == "number"
				and type(info.ToolTip) == "string" and info.ToolTip ~= "" then
				-- First line only (strip hints like "\nUse a Sonic Detonator")
				local name = string.match(info.ToolTip, "^([^\r\n]+)") or info.ToolTip
				name = IBCHAT_BETTER_Trim(name)
				name = IBCHAT_BETTER.FriendlyEventName(name)
				local low = string.lower(name)
				local isScan = (low == "resource scan") or (string.find(low, "scan report", 1, true) ~= nil)
				-- Surface Deposits are small resource spots, not world events: skip them.
				local isDeposit = string.find(low, "surface deposit", 1, true) ~= nil
				-- Objective Containers and Thumper Parts are clutter, not world events: keep them out of Share.
				-- Match the whole title only (not marker type 66), so "Crashed Thumper" can still be shared.
				local isObjContainer = (low == "objective container")
				local isThumperPart = (low == "thumper part")
				if name ~= "" and not isScan and not isDeposit and not isObjContainer and not isThumperPart then
					local dx = info.x - pos.x
					local dy = info.y - pos.y
					local d = math.sqrt(dx * dx + dy * dy)
					-- too far away for the World Event Range: ignore this marker
					if d <= maxD and (bestD == nil or d < bestD) then
						bestD = d
						best = {
							markerId = markerId,
							name = name,
							encKey = encKey,
							x = math.floor(info.x + 0.5),
							y = math.floor(info.y + 0.5),
							dist = math.floor(d + 0.5),
						}
					end
				end
			end
		end
	end
	-- World boss: an "ARES Mission" marker can be a world boss; its description tells.
	if best ~= nil and best.encKey ~= nil and string.find(string.lower(best.name), "ares mission", 1, true) ~= nil then
		local desc = IBCHAT_BETTER.bossDesc[best.encKey]
		if desc == nil then
			IBCHAT_BETTER.AskEncounterDesc(best.encKey)
		else
			local boss = IBCHAT_BETTER.WorldBossName(desc)
			if boss ~= nil then best.name = boss end
		end
	end
	return best
end

-- Rename the Melding Tornado pieces. The tornado shows up as separate markers
-- called "Melding Shards" and "Melding Tornado Core"; both are really one
-- Melding Tornado event, so show them with the same name "Melding Tornado".
function IBCHAT_BETTER.FriendlyEventName(name)
	if type(name) ~= "string" then return name end
	local low = string.lower(IBCHAT_BETTER_Trim(name))
	if low == "melding shard" or low == "melding shards" or low == "melding core" or low == "melding cores" or low == "melding tornado core" then
		return "Melding Tornado"
	end
	return name
end

-- Count how many wrapped lines the preview text needs inside a box "boxW" wide.
-- Measures every word with the widget's own font (GetTextDims), then lays the
-- words out like the game does (wrap at spaces). If measuring is not possible,
-- a generous 7 px per character is used so we never guess too few lines.
function IBCHAT_BETTER.CountPreviewLines(widget, text, boxW)
	if type(text) ~= "string" or text == "" then return 1 end
	if type(boxW) ~= "number" or boxW < 20 then boxW = 20 end
	local function widthOf(str)
		if widget ~= nil and widget.GetTextDims ~= nil then
			local d = widget:GetTextDims(str, false)
			if type(d) == "table" and type(d.width) == "number" and d.width > 0 then
				return d.width
			end
		end
		return string.len(str) * 7
	end
	local spaceW = widthOf(" ")
	local total = 0
	-- go through each line the text already has (split on line breaks)
	for para in string.gmatch(text .. "\n", "([^\n]*)\n") do
		local lines = 1
		local used = 0
		local first = true
		for word in string.gmatch(para, "%S+") do
			local ww = widthOf(word)
			if ww > boxW then
				-- one very long word: it has to break across several lines
				if not first then lines = lines + 1 end
				local parts = math.ceil(ww / boxW)
				lines = lines + parts - 1
				used = ww - (parts - 1) * boxW
			elseif first then
				used = ww
			elseif used + spaceW + ww > boxW then
				lines = lines + 1
				used = ww
			else
				used = used + spaceW + ww
			end
			first = false
		end
		total = total + lines
	end
	if total < 1 then total = 1 end
	return total
end

-- Build the clean, human-readable Share message preview (no raw /loc or ;loc syntax).
function IBCHAT_BETTER.BuildShareMessage()
	local st = IBCHAT_BETTER.shareState
	local parts = {}
	-- Reuse R5Chat's existing IBCHAT_LOC.Text() / IBCHAT_LOC.TextNear() logic!
	if st.locn and IBCHAT_LOC ~= nil and IBCHAT_LOC.TextNear ~= nil then
		local t = IBCHAT_LOC.TextNear()
		if type(t) == "string" and t ~= "" then table.insert(parts, t) end
	elseif st.loc and IBCHAT_LOC ~= nil and IBCHAT_LOC.Text ~= nil then
		local t = IBCHAT_LOC.Text()
		if type(t) == "string" and t ~= "" then table.insert(parts, t) end
	end
	if st.scan ~= nil and type(st.mats) == "table" then
		local mp = {}
		for _, m in ipairs(st.mats) do
			if m.checked then
				table.insert(mp, m.name .. " " .. m.pctText)
			end
		end
		if #mp > 0 then
			table.insert(parts, table.concat(mp, ", "))
		end
	end
	if st.includeEvent and st.event ~= nil then
		table.insert(parts, tostring(st.event.name))
	end
	local msg = table.concat(parts, " | ")
	if string.len(msg) > IBCHAT_BETTER.MSG_MAX_LEN then
		msg = string.sub(msg, 1, IBCHAT_BETTER.MSG_MAX_LEN)
	end
	return msg
end

function IBCHAT_BETTER.DefaultShareChannel(list)
	if type(list) == "table" then
		for _, ch in ipairs(list) do
			if ch == "zone" then return "zone" end
		end
		if #list > 0 then return list[1] end
	end
	return "zone"
end

-- Chat colour of a channel for the Share to Chat Channel button and dropdown.
-- Uses the chat's own IBCHAT_ChannelColor (it maps "local" to "say" and uses
-- the colour set in Options > Interface > Chat > Channels).
function IBCHAT_BETTER.ShareChannelColor(ch)
	if IBCHAT_ChannelColor ~= nil then
		local c = IBCHAT_ChannelColor(ch)
		if type(c) == "string" and c ~= "" then return c end
	end
	return "#FFFFFF"
end

function IBCHAT_BETTER.ChannelLabel(ch)
	if IBCHAT_ChannelLabel ~= nil then return IBCHAT_ChannelLabel(ch) end
	if type(ch) ~= "string" or ch == "" then return "Zone" end
	return string.upper(string.sub(ch, 1, 1)) .. string.sub(ch, 2)
end

function IBCHAT_BETTER.RefreshSharePopup()
	local st = IBCHAT_BETTER.shareState
	local w = IBCHAT_BETTER.SHARE_W
	IBCHAT_BETTER_SetText("IBChatShareTitle", "Share to Chat", "#FFFFFF")
	IBCHAT_BETTER_SetText("IBChatShareCloseX", "X", "#FFFFFF")

	-- Location toggles
	local locSample = (IBCHAT_LOC ~= nil and IBCHAT_LOC.Text ~= nil) and IBCHAT_LOC.Text() or nil
	local locnSample = (IBCHAT_LOC ~= nil and IBCHAT_LOC.TextNear ~= nil) and IBCHAT_LOC.TextNear() or nil
	IBCHAT_BETTER_SetText("IBChatShareLocLabel", locSample and ("Share Location  " .. locSample) or "Share Location (unavailable)", locSample and "#FFFFFF" or "#808890")
	IBCHAT_BETTER_Show("IBChatShareLocCheck", st.loc == true)
	IBCHAT_BETTER_SetText("IBChatShareLocnLabel", locnSample and ("Share Nearby  " .. locnSample) or "Share Nearby (unavailable)", locnSample and "#FFFFFF" or "#808890")
	IBCHAT_BETTER_Show("IBChatShareLocnCheck", st.locn == true)

	-- Dynamic Scan Hammer section
	local y = 78
	local scanHdr = Component.GetWidget("IBChatShareScanHdr")
	if scanHdr ~= nil then scanHdr:SetDims("left:10; right:100%-10; top:" .. y .. "; height:16") end
	y = y + 18
	local scanEmpty = Component.GetWidget("IBChatShareScanEmpty")
	if st.scan ~= nil and #st.mats > 0 then
		IBCHAT_BETTER_SetText("IBChatShareScanHdr", string.format("Scan Hammer Materials (%dm away)", st.scan.dist), "#9FC4E8")
		if scanEmpty ~= nil then scanEmpty:Show(false) end
		local shown = math.min(#st.mats, IBCHAT_BETTER.SCAN_MAX_ROWS)
		for i = 1, IBCHAT_BETTER.SCAN_MAX_ROWS do
			local row = Component.GetWidget("IBChatShareMat" .. i)
			if i <= shown then
				local m = st.mats[i]
				if row ~= nil then
					row:SetDims("left:10; right:100%-10; top:" .. y .. "; height:20")
					row:Show(true)
				end
				IBCHAT_BETTER_Show("IBChatShareMatCheck" .. i, m.checked == true)
				IBCHAT_BETTER_SetText("IBChatShareMatLabel" .. i, m.name, IBCHAT_BETTER.MaterialColor(m))
				IBCHAT_BETTER_SetText("IBChatShareMatPct" .. i, m.pctText, m.checked and "#FFE08A" or "#808890")
				y = y + 21
			else
				if row ~= nil then row:Show(false) end
			end
		end
	else
		IBCHAT_BETTER_SetText("IBChatShareScanHdr", "Scan Hammer Materials", "#9FC4E8")
		for i = 1, IBCHAT_BETTER.SCAN_MAX_ROWS do
			IBCHAT_BETTER_Show("IBChatShareMat" .. i, false)
		end
		if scanEmpty ~= nil then
			scanEmpty:SetDims("left:14; right:100%-10; top:" .. y .. "; height:18")
			scanEmpty:SetText("No nearby scan report (within " .. IBCHAT_BETTER.ScanRange() .. "m)")
			if scanEmpty.SetTextColor ~= nil then scanEmpty:SetTextColor("#808890") end
			scanEmpty:Show(true)
		end
		y = y + 22
	end

	-- Nearest World Event section
	y = y + 4
	local evHdr = Component.GetWidget("IBChatShareEventHdr")
	if evHdr ~= nil then evHdr:SetDims("left:10; right:100%-10; top:" .. y .. "; height:16") end
	IBCHAT_BETTER_SetText("IBChatShareEventHdr", "Nearest World Event", "#9FC4E8")
	y = y + 18
	local evRow = Component.GetWidget("IBChatShareEventRow")
	local evEmpty = Component.GetWidget("IBChatShareEventEmpty")
	if st.event ~= nil then
		if evRow ~= nil then
			evRow:SetDims("left:10; right:100%-10; top:" .. y .. "; height:20")
			evRow:Show(true)
		end
		if evEmpty ~= nil then evEmpty:Show(false) end
		IBCHAT_BETTER_Show("IBChatShareEventCheck", st.includeEvent == true)
		IBCHAT_BETTER_SetText("IBChatShareEventLabel", string.format("%s (%dm)", st.event.name, st.event.dist), st.includeEvent and "#FFFFFF" or "#A0AAB4")
		y = y + 24
	else
		if evRow ~= nil then evRow:Show(false) end
		if evEmpty ~= nil then
			evEmpty:SetDims("left:14; right:100%-10; top:" .. y .. "; height:18")
			evEmpty:SetText("No nearby world event (within " .. IBCHAT_BETTER.EventRange() .. "m)")
			if evEmpty.SetTextColor ~= nil then evEmpty:SetTextColor("#808890") end
			evEmpty:Show(true)
		end
		y = y + 22
	end

	-- Live Preview line
	y = y + 4
	local prevHdr = Component.GetWidget("IBChatSharePreviewHdr")
	if prevHdr ~= nil then prevHdr:SetDims("left:10; right:100%-10; top:" .. y .. "; height:16") end
	IBCHAT_BETTER_SetText("IBChatSharePreviewHdr", "Preview", "#9FC4E8")
	y = y + 18
	local prevBg = Component.GetWidget("IBChatSharePreviewBg")
	local preview = IBCHAT_BETTER.BuildShareMessage()
	local hasMsg = (preview ~= "")
	local shownPreview = hasMsg and preview or "(select something to share)"
	IBCHAT_BETTER_SetText("IBChatSharePreviewText", shownPreview, hasMsg and "#FFFFFF" or "#808890")
	local prevText = Component.GetWidget("IBChatSharePreviewText")

	-- How many lines does the preview need? Text is inset 6 px on each side.
	local textW = w - 32
	local lines = IBCHAT_BETTER.CountPreviewLines(prevText, shownPreview, textW)
	-- Second check: ask the widget itself how many lines it wrapped into.
	if prevText ~= nil and prevText.GetNumLines ~= nil then
		local n = prevText:GetNumLines()
		if type(n) == "number" and n > lines then lines = n end
	end
	local lh = 14
	if prevText ~= nil and prevText.GetLineHeight ~= nil then
		local v = prevText:GetLineHeight()
		if type(v) == "number" and v > 0 then lh = v end
	end
	-- Preview box: at least 40 px (1-2 lines), grows for 3+ lines.
	-- 4 px padding above and below the text, plus 2 px spare so nothing clips.
	local boxH = math.max(40, math.ceil(lines * lh) + 10)
	local prevBg = Component.GetWidget("IBChatSharePreviewBg")
	if prevBg ~= nil then prevBg:SetDims("left:10; right:100%-10; top:" .. y .. "; height:" .. boxH) end
	-- Text starts at the TOP of the box (valign:top in R5Chat.xml), 4 px down.
	if prevText ~= nil then prevText:SetDims("left:16; right:100%-16; top:" .. (y + 4) .. "; height:" .. (boxH - 8)) end
	y = y + boxH + 8

	-- Bottom bar: Channel dropdown + Send button
	local chanLabel = Component.GetWidget("IBChatShareChanLabel")
	if chanLabel ~= nil then chanLabel:SetDims("left:10; width:60; top:" .. y .. "; height:26") end
	IBCHAT_BETTER_SetText("IBChatShareChanLabel", "Channel:", "#FFFFFF")
	local chanBtn = Component.GetWidget("IBChatShareChanBtn")
	if chanBtn ~= nil then chanBtn:SetDims("left:78; width:136; top:" .. y .. "; height:26") end
	IBCHAT_BETTER_SetText("IBChatShareChanText", IBCHAT_BETTER.ChannelLabel(st.channel) .. (IBCHAT_BETTER.shareDropOpen and " ^" or " v"), IBCHAT_BETTER.ShareChannelColor(st.channel))

	local sendBtn = Component.GetWidget("IBChatShareSendBtn")
	if sendBtn ~= nil then sendBtn:SetDims("right:100%-10; width:136; top:" .. y .. "; height:26") end
	local sendBg = Component.GetWidget("IBChatShareSendBg")
	if sendBg ~= nil and sendBg.SetParam ~= nil then
		sendBg:SetParam("tint", hasMsg and "#2D6A3A" or "#2A2F35")
		sendBg:SetParam("alpha", hasMsg and 0.95 or 0.6)
	end
	IBCHAT_BETTER_SetText("IBChatShareSendText", "Send", hasMsg and "#FFFFFF" or "#808890")

	local totalH = y + 36
	local dropGroup = Component.GetWidget("IBChatShareChanDrop")
	if dropGroup ~= nil then
		if IBCHAT_BETTER.shareDropOpen and #st.channels > 0 then
			local shownCh = math.min(#st.channels, IBCHAT_BETTER.CHAN_MAX_ROWS)
			local dropH = shownCh * 20 + 4
			local dropY = y - dropH - 2
			if dropY < 26 then dropY = y + 28 end
			dropGroup:SetDims("left:78; width:136; top:" .. dropY .. "; height:" .. dropH)
			for i = 1, IBCHAT_BETTER.CHAN_MAX_ROWS do
				local row = Component.GetWidget("IBChatShareChanRow" .. i)
				local ch = st.channels[i]
				if row ~= nil then
					if ch ~= nil and i <= shownCh then
						row:SetDims("left:2; right:100%-2; top:" .. (2 + (i - 1) * 20) .. "; height:20")
						row:Show(true)
						local isCur = (ch == st.channel)
						local rbg = Component.GetWidget("IBChatShareChanRowBg" .. i)
						if rbg ~= nil and rbg.SetParam ~= nil then
							rbg:SetParam("alpha", isCur and 0.7 or 0)
						end
						IBCHAT_BETTER_SetText("IBChatShareChanRowText" .. i, IBCHAT_BETTER.ChannelLabel(ch), IBCHAT_BETTER.ShareChannelColor(ch))
					else
						row:Show(false)
					end
				end
			end
			dropGroup:Show(true)
		else
			dropGroup:Show(false)
		end
	end

	local f = Component.GetFrame("IBChatShareFrame")
	if f ~= nil then
		IBCHAT_BETTER.PlacePopupNearMain(f, w, totalH)
	end
end

function IBCHAT_BETTER.OpenShare()
	local f = Component.GetFrame("IBChatShareFrame")
	if f == nil then return end
	if IBCHAT_BETTER.CloseMenu ~= nil then IBCHAT_BETTER.CloseMenu() end
	if IBCHAT_BETTER.CloseTypingForMenu ~= nil then IBCHAT_BETTER.CloseTypingForMenu() end

	local st = IBCHAT_BETTER.shareState
	st.loc = true
	st.locn = false
	st.includeEvent = false
	st.scan = IBCHAT_BETTER.GetNearbyScan()
	st.mats = st.scan ~= nil and st.scan.materials or {}
	st.event = IBCHAT_BETTER.GetNearestEvent()
	st.channels = IBCHAT_BETTER.ConnectedChannels ~= nil and IBCHAT_BETTER.ConnectedChannels() or { "zone" }
	st.channel = IBCHAT_BETTER.DefaultShareChannel(st.channels)
	IBCHAT_BETTER.shareDropOpen = false

	IBCHAT_BETTER.shareOpen = true
	IBCHAT_BETTER.RefreshSharePopup()
	local catcher = Component.GetFrame("IBChatMenuCatcher")
	if catcher ~= nil then catcher:Show(true) end
	f:Show(true)
	if IBCHAT_MarkMenuOpened ~= nil then IBCHAT_MarkMenuOpened() end
	if IBCHAT_BETTER.UpdateClickOutside ~= nil then IBCHAT_BETTER.UpdateClickOutside() end
end

function IBCHAT_BETTER.CloseShare()
	local was = IBCHAT_BETTER.shareOpen
	IBCHAT_BETTER.shareOpen = false
	IBCHAT_BETTER.shareDropOpen = false
	local f = Component.GetFrame("IBChatShareFrame")
	if f ~= nil then f:Show(false) end
	local drop = Component.GetWidget("IBChatShareChanDrop")
	if drop ~= nil then drop:Show(false) end
	return was
end

function IBChat_OnShareClick()
	if IBCHAT_BETTER.shareOpen then
		if IBCHAT_BETTER.CloseMenu ~= nil then IBCHAT_BETTER.CloseMenu() end
	else
		IBCHAT_BETTER.OpenShare()
	end
end

function IBChat_OnShareClose()
	if IBCHAT_BETTER.CloseMenu ~= nil then IBCHAT_BETTER.CloseMenu() end
end

function IBChat_OnShareToggle(args)
	if type(args) ~= "table" or args.widget == nil then return end
	local tag = tostring(args.widget:GetTag() or "")
	local st = IBCHAT_BETTER.shareState
	if tag == "loc" then
		st.loc = not st.loc
		if st.loc then st.locn = false end
	elseif tag == "locn" then
		st.locn = not st.locn
		if st.locn then st.loc = false end
	elseif tag == "event" then
		if st.event ~= nil then st.includeEvent = not st.includeEvent end
	else
		local idx = tonumber(string.match(tag, "^mat(%d+)$"))
		if idx ~= nil and st.mats[idx] ~= nil then
			st.mats[idx].checked = not st.mats[idx].checked
		end
	end
	IBCHAT_BETTER.shareDropOpen = false
	IBCHAT_BETTER.RefreshSharePopup()
end

function IBChat_OnShareChannelClick()
	IBCHAT_BETTER.shareDropOpen = not IBCHAT_BETTER.shareDropOpen
	IBCHAT_BETTER.RefreshSharePopup()
end

function IBChat_OnShareChannelPick(args)
	if type(args) ~= "table" or args.widget == nil then return end
	local idx = tonumber(args.widget:GetTag())
	local ch = idx and IBCHAT_BETTER.shareState.channels[idx]
	if ch ~= nil then
		IBCHAT_BETTER.shareState.channel = ch
	end
	IBCHAT_BETTER.shareDropOpen = false
	IBCHAT_BETTER.RefreshSharePopup()
end

function IBChat_OnShareSend()
	local msg = IBCHAT_BETTER.BuildShareMessage()
	if msg == "" then return end
	local ch = IBCHAT_BETTER.shareState.channel or "zone"
	if Chat ~= nil and Chat.SendChannelText ~= nil then
		Chat.SendChannelText(ch, msg)
	end
	if IBCHAT_BETTER.CloseMenu ~= nil then IBCHAT_BETTER.CloseMenu() end
end

-- Check if any Better Chat popup is open (for IBCHAT_MenuKeepsCursor).
function IBCHAT_BETTER.AnyPopupOpen()
	return IBCHAT_BETTER.settingsOpen == true or IBCHAT_BETTER.shareOpen == true
		or (IBCHAT_BETTER.ITEMLINK ~= nil and IBCHAT_BETTER.ITEMLINK.open == true)
end

-- ##########################################################################
-- Item links from Core Inventory
--
-- Format posted by Core Inventory:
--   [Item Name #12345]            (no CY quality)
--   [Item Name (585) #12345]      (with CY quality)
-- Chat lines show the link without the "#id": [Item Name] or [Item Name [585]],
-- colored by the item's rarity. Clicking the line opens the item card pop-up
-- (IBItemPopup in R5Chat.xml), which looks the item up with Game.GetItemInfoByType.
-- ##########################################################################

IBCHAT_BETTER.ITEMLINK = {
	-- Matches "[Name #id]", "[Name (584) #id]", "[Name (584) #id|m:12=1.013,45=52.7174]"
	-- and "[Name (584) #id|s:Charge Speed=1.01,Damage Boost=52.72]" (shared inspector stats)
	pattern = "%[([^%]#]-)%s*#(%d+)([^%]]*)%]",
	colors = {
		common    = "#FFFFFF",
		salvage   = "#B0B8C0",
		uncommon  = "#6FD05E",
		rare      = "#52A8FF",
		epic      = "#C070FF",
		legendary = "#FF9436",
		powerup   = "#44CCEE",
	},
	infoCache = {},
	open = false,
	W = 290,
	boxes = setmetatable({}, { __mode = "k" }),   -- item-link click box -> { L =, rec =, lk = }
	activeLines = {},                              -- live lines with item links (cleared before RemoveWidget)
	dragging = false,
}

-- Remove a line and all its widgets from lookup tables BEFORE Component.RemoveWidget,
-- so cursor hit-testing never calls :IsVisible() on a removed widget ("Invalid Element").
function IBCHAT_BETTER.ForgetLine(L)
	if L == nil then return end
	local IL = IBCHAT_BETTER.ITEMLINK
	if IL ~= nil then
		if IL.activeLines ~= nil then IL.activeLines[L] = nil end
		if L.itemBoxes ~= nil and IL.boxes ~= nil then
			for _, b in ipairs(L.itemBoxes) do
				if b ~= nil then
					IL.boxes[b] = nil
					if IBCHAT_LOC ~= nil and IBCHAT_LOC.lines ~= nil then IBCHAT_LOC.lines[b] = nil end
					if IBCHAT_BETTER.lineRecs ~= nil then IBCHAT_BETTER.lineRecs[b] = nil end
				end
			end
		end
	end
	if IBCHAT_LOC ~= nil and IBCHAT_LOC.lines ~= nil then
		if L.GROUP ~= nil then IBCHAT_LOC.lines[L.GROUP] = nil end
		if L.TEXT ~= nil then IBCHAT_LOC.lines[L.TEXT] = nil end
		local hit = (L.GROUP ~= nil and L.GROUP.GetChild ~= nil) and L.GROUP:GetChild("hit") or nil
		if hit ~= nil then
			IBCHAT_LOC.lines[hit] = nil
			if IBCHAT_BETTER.lineRecs ~= nil then IBCHAT_BETTER.lineRecs[hit] = nil end
		end
	end
end

-- Decode shared inspector stats ("s:Charge Speed=1.01,Damage Boost=52.72")
-- into { { label = "Charge Speed", value = "1.01" }, ... }. Returns nil otherwise.
function IBCHAT_BETTER.DecodeSharedStats(modsStr)
	if type(modsStr) ~= "string" or string.sub(modsStr, 1, 2) ~= "s:" then return nil end
	local out = {}
	for part in string.gmatch(string.sub(modsStr, 3) .. ",", "([^,]*),") do
		local label, value = string.match(part, "^%s*(.-)%s*=%s*(.-)%s*$")
		if label ~= nil and label ~= "" and value ~= "" then
			out[#out + 1] = { label = label, value = value }
		end
	end
	if #out == 0 then return nil end
	return out
end

-- Merge shared stat lines into the pop-up stats text: a line with the same label
-- is replaced by the shared value, new labels are added at the end.
function IBCHAT_BETTER.MergeSharedStats(statsText, shared)
	if type(shared) ~= "table" or #shared == 0 then return statsText, nil end
	local lines = {}
	if type(statsText) == "string" and statsText ~= "" then
		for line in string.gmatch(statsText .. "\n", "([^\n]*)\n") do
			if line ~= "" then lines[#lines + 1] = line end
		end
	end
	for _, st in ipairs(shared) do
		local want = string.lower(st.label)
		local newLine = st.label .. ": " .. st.value
		local replaced = false
		for i = 1, #lines do
			local lab = string.match(lines[i], "^(.-):")
			if lab ~= nil and string.lower(IBCHAT_BETTER.ItemTrim(lab)) == want then
				lines[i] = newLine
				replaced = true
				break
			end
		end
		if not replaced then lines[#lines + 1] = newLine end
	end
	return table.concat(lines, "\n"), #lines
end

-- Decode compact modifier string ("12=1.013,45=52.7174") into a Lua map { ["12"] = 1.013, ... }.
function IBCHAT_BETTER.DecodeMods(modsStr)
	if type(modsStr) ~= "string" or modsStr == "" then return nil end
	local out = {}
	local count = 0
	for k, v in string.gmatch(modsStr, "([%w_%-]+)=([%-]?%d+%.?%d*)") do
		local nv = tonumber(v)
		if nv ~= nil then
			out[tostring(k)] = nv
			count = count + 1
		end
	end
	if count == 0 then return nil end
	return out
end

-- Alternate array shape expected by some stock API callers: { { id = num, value = num }, ... }.
function IBCHAT_BETTER.ModsToArray(mods)
	if type(mods) ~= "table" then return nil end
	local arr = {}
	for k, v in pairs(mods) do
		local id = tonumber(k)
		local nv = tonumber(v)
		if id ~= nil and nv ~= nil then
			arr[#arr + 1] = { id = id, value = nv }
		end
	end
	if #arr == 0 then return nil end
	return arr
end

function IBCHAT_BETTER.ItemInfo(sdbId)
	local id = tonumber(sdbId)
	if id == nil or id <= 0 then return nil end
	local c = IBCHAT_BETTER.ITEMLINK.infoCache[id]
	if c ~= nil then
		if c == false then return nil end
		return c
	end
	local info = nil
	if Game ~= nil and type(Game.GetItemInfoByType) == "function" then
		info = Game.GetItemInfoByType(id)
	end
	if type(info) ~= "table" then info = false end
	IBCHAT_BETTER.ITEMLINK.infoCache[id] = info
	if info == false then return nil end
	return info
end

function IBCHAT_BETTER.ItemTrim(s)
	if type(s) ~= "string" then return "" end
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

function IBCHAT_BETTER.ItemTitleCase(s)
	if type(s) ~= "string" then s = tostring(s or "") end
	s = string.gsub(s, "_", " ")
	s = string.gsub(s, "(%a)([%w']*)", function(first, rest)
		return string.upper(first) .. string.lower(rest)
	end)
	return IBCHAT_BETTER.ItemTrim(s)
end

-- Rarity key for an item (resources use their CY quality, like Core Inventory).
function IBCHAT_BETTER.ItemRarityKey(info, quality)
	local q = tonumber(quality) or 0
	local name = (type(info) == "table" and type(info.name) == "string") and info.name or ""
	local itype = (type(info) == "table" and type(info.type) == "string") and string.lower(info.type) or ""
	local isRes = (string.find(name, "^CY", 1, true) ~= nil) or itype == "resource"
		or (type(info) == "table" and type(info.flags) == "table" and info.flags.resource == true)
	if isRes and q > 0 then
		if q >= 1000 then return "legendary"
		elseif q >= 901 then return "epic"
		elseif q >= 701 then return "rare"
		elseif q >= 401 then return "uncommon"
		else return "common" end
	end
	local r = (type(info) == "table" and type(info.rarity) == "string") and string.lower(info.rarity) or "common"
	if IBCHAT_BETTER.ITEMLINK.colors[r] == nil then r = "common" end
	return r
end

function IBCHAT_BETTER.ItemLinkColor(link)
	local info = IBCHAT_BETTER.ItemInfo(link.sdbId)
	local q = link.quality
	if (q == nil or q == 0) and info ~= nil then q = tonumber(info.quality) or 0 end
	return IBCHAT_BETTER.ITEMLINK.colors[IBCHAT_BETTER.ItemRarityKey(info, q)] or "#FFFFFF"
end

-- Find item links in a text: { {s=, e=, name=, quality=, sdbId=, modsStr=}, ... }
function IBCHAT_BETTER.ItemLinkFind(text)
	local out = {}
	if type(text) ~= "string" or string.find(text, "#", 1, true) == nil then return out end
	local pos = 1
	while true do
		local s, e, nm, id, extra = string.find(text, IBCHAT_BETTER.ITEMLINK.pattern, pos)
		if s == nil then break end
		extra = IBCHAT_BETTER.ItemTrim(extra)
		local modsStr = nil
		local okExtra = (extra == "")
		if not okExtra then
			modsStr = string.match(extra, "^|m:([%w_%.,=%-]+)$")
			if modsStr ~= nil and modsStr ~= "" then okExtra = true end
		end
		if not okExtra then
			-- shared inspector stat lines; kept with the "s:" prefix so the pop-up
			-- can tell them apart from modifier ids (tag field stays free of "|")
			local shared = string.match(extra, "^|s:(.+)$")
			if shared ~= nil and string.find(shared, "=", 1, true) ~= nil then
				modsStr = "s:" .. shared
				okExtra = true
			end
		end
		if okExtra then
			nm = IBCHAT_BETTER.ItemTrim(nm)
			local base, q = string.match(nm, "^(.-)%s*%((%d+)%)$")
			if base ~= nil and IBCHAT_BETTER.ItemTrim(base) ~= "" then
				nm = IBCHAT_BETTER.ItemTrim(base)
			else
				q = nil
			end
			if nm ~= "" then
				table.insert(out, { s = s, e = e, name = nm, quality = tonumber(q), sdbId = tonumber(id), modsStr = modsStr })
			end
		end
		pos = e + 1
	end
	return out
end

-- Called from IBCHAT_RecordText: returns the body with each link shown without
-- its "#id", "|m:..." or "|s:...", and remembers the links on the record.
function IBCHAT_BETTER.ItemLinkDisplay(rec, body)
	if type(body) ~= "string" then return body end
	local found = IBCHAT_BETTER.ItemLinkFind(body)
	if #found == 0 then
		if rec ~= nil then rec.itemLinks = nil end
		return body
	end
	local parts, pos, links = {}, 1, {}
	for _, f in ipairs(found) do
		table.insert(parts, string.sub(body, pos, f.s - 1))
		local shown
		if f.quality ~= nil and f.quality > 0 then
			shown = "[" .. f.name .. " [" .. tostring(f.quality) .. "]]"
		else
			shown = "[" .. f.name .. "]"
		end
		table.insert(parts, shown)
		table.insert(links, { name = f.name, quality = f.quality, sdbId = f.sdbId, modsStr = f.modsStr, shown = shown })
		pos = f.e + 1
	end
	table.insert(parts, string.sub(body, pos))
	if rec ~= nil then rec.itemLinks = links end
	return table.concat(parts)
end

-- Called from the chat layout for every visible line: color the links and keep
-- the line's link list for clicks.
function IBCHAT_BETTER.ItemLinkDecorate(L)
	if L == nil or L.TEXT == nil then return end
	local links = (L.rec ~= nil) and L.rec.itemLinks or nil
	-- fallback: the record still holds the raw "[Name #id]" text
	if (links == nil or #links == 0) and L.rec ~= nil and type(L.rec.body) == "string" then
		local found = IBCHAT_BETTER.ItemLinkFind(L.rec.body)
		if #found > 0 then
			IBCHAT_BETTER.ItemLinkDisplay(L.rec, L.rec.body)
			links = L.rec.itemLinks
		end
	end
	L.itemLinks = links
	if links == nil or #links == 0 then
		if IBCHAT_BETTER.ITEMLINK.activeLines ~= nil then IBCHAT_BETTER.ITEMLINK.activeLines[L] = nil end
		if L.itemBoxes ~= nil then for _, b in ipairs(L.itemBoxes) do b:Show(false) end end
		return
	end
	if IBCHAT_BETTER.ITEMLINK.activeLines ~= nil then IBCHAT_BETTER.ITEMLINK.activeLines[L] = true end
	local text = L.TEXT:GetText()
	if type(text) ~= "string" then return end
	local from = 1
	for _, lk in ipairs(links) do
		lk.s, lk.e = nil, nil
		local s = string.find(text, lk.shown, from, true)
		if s ~= nil then
			local e = s + string.len(lk.shown) - 1
			lk.s, lk.e = s, e
			lk.color = IBCHAT_BETTER.ItemLinkColor(lk)
			L.TEXT:SetTextColor(lk.color, nil, s, e)
			from = e + 1
		end
	end
	IBCHAT_BETTER.ItemLinkPlaceBoxes(L, text)
end

-- Work out where each item link sits (row, left/right edge) the same way the
-- coordinate links do: lay the words out as the text widget wraps them.
function IBCHAT_BETTER.ItemLinkSpans(L, text)
	local spans = {}
	if IBCHAT_LOC == nil or IBCHAT_LOC.Width == nil then return spans end
	local bounds = L.TEXT:GetBounds()
	local W = bounds and tonumber(bounds.width) or 0
	if W <= 0 then return spans end
	local pieces = {}
	for piece in string.gmatch(text, "%S+%s*") do table.insert(pieces, piece) end
	local lead = string.match(text, "^%s*") or ""
	local row, x, bytePos = 0, IBCHAT_LOC.Width(L.TEXT, lead), string.len(lead)
	local chars = {}
	for _, piece in ipairs(pieces) do
		local word = string.match(piece, "^%S+")
		local ww = IBCHAT_LOC.Width(L.TEXT, word)
		if x > 0 and x + ww > W then row = row + 1; x = 0 end
		local plen = string.len(piece)
		for k = 1, plen do
			chars[bytePos + k] = { row = row, x = x + IBCHAT_LOC.Width(L.TEXT, string.sub(piece, 1, k - 1)) }
		end
		x = x + IBCHAT_LOC.Width(L.TEXT, piece)
		bytePos = bytePos + plen
	end
	for _, lk in ipairs(L.itemLinks or {}) do
		if lk.s ~= nil and lk.e ~= nil then
			local r = lk.s
			while r <= lk.e do
				local a = chars[r]
				if a ~= nil then
					local last = r
					while last + 1 <= lk.e and chars[last + 1] ~= nil and chars[last + 1].row == a.row do last = last + 1 end
					local b = chars[last]
					local x2 = b.x + IBCHAT_LOC.Width(L.TEXT, string.sub(text, last, last))
					if x2 > a.x then
						table.insert(spans, { row = a.row, x1 = a.x, x2 = x2, lk = lk })
					end
					r = last + 1
				else
					r = r + 1
				end
			end
		end
	end
	return spans
end

-- Click boxes right over each item link: hand cursor on hover, and the box gets
-- the click itself (like the coordinate boxes), so the click can never miss.
function IBCHAT_BETTER.ItemLinkPlaceBoxes(L, text)
	if L.GROUP == nil then return end
	local spans = IBCHAT_BETTER.ItemLinkSpans(L, text)
	L.itemBoxes = L.itemBoxes or {}
	local lh = L.lh or 16
	local hit = L.GROUP.GetChild ~= nil and L.GROUP:GetChild("hit") or nil
	local author = (hit ~= nil and hit.GetTag ~= nil) and hit:GetTag() or nil
	for i, sp in ipairs(spans) do
		local box = L.itemBoxes[i]
		if box == nil then
			box = Component.CreateWidget("<FocusBox name='IBItemLinkBox' dimensions='left:0; top:0; width:1; height:1' style='cursor:sys_hand'><Events>" ..
				"<OnMouseUp bind='IBChat_OnItemLinkBoxClick'/><OnScroll bind='IBChat_OnLineScroll'/>" ..
				"<OnRightMouse bind='IBChat_OnLineRightClick'/></Events></FocusBox>", L.GROUP)
			L.itemBoxes[i] = box
			if box ~= nil and box.BindEvent ~= nil then
				box:BindEvent("OnMouseUp", "IBChat_OnItemLinkBoxClick")
				box:BindEvent("OnScroll", "IBChat_OnLineScroll")
				box:BindEvent("OnRightMouse", "IBChat_OnLineRightClick")
			end
		end
		if box ~= nil then
			IBCHAT_BETTER.ITEMLINK.boxes[box] = { L = L, rec = L.rec, lk = sp.lk }
			-- Store the link payload (plus author for right-click) directly on the
			-- widget tag, matching the working coordinate boxes (IBChat_OnLocClick).
			-- Firefall can hand click handlers a different Lua wrapper userdata for
			-- the same widget, and SetTag/GetTag persists across wrappers (SetName does not).
			if box.SetTag ~= nil and sp.lk ~= nil and sp.lk.sdbId ~= nil then
				local safeAuthor = string.gsub(tostring(author or ""), "|", "")
				local safeName = string.gsub(tostring(sp.lk.name or ""), "|", "")
				local safeMods = string.gsub(tostring(sp.lk.modsStr or ""), "|", "")
				box:SetTag("IBIL|" .. tostring(sp.lk.sdbId) .. "|" .. tostring(math.floor(tonumber(sp.lk.quality) or 0)) .. "|" .. safeMods .. "|" .. safeAuthor .. "|" .. safeName)
			elseif author ~= nil and box.SetTag ~= nil then
				box:SetTag(author)
			end
			if IBCHAT_BETTER.lineRecs ~= nil and L.rec ~= nil then IBCHAT_BETTER.lineRecs[box] = L.rec end
			if IBCHAT_LOC ~= nil and IBCHAT_LOC.lines ~= nil then IBCHAT_LOC.lines[box] = L end
			box:SetDims("left:" .. math.floor(4 + sp.x1) .. "; top:" .. math.floor(sp.row * lh) .. "; width:" .. math.ceil(sp.x2 - sp.x1) .. "; height:" .. math.ceil(lh))
			box:Show(true)
		end
	end
	for i = #spans + 1, #L.itemBoxes do
		if L.itemBoxes[i] ~= nil then L.itemBoxes[i]:Show(false) end
	end
end

-- Link data written on an item-link box tag ("IBIL|id|quality|mods|author|name").
function IBCHAT_BETTER.ItemLinkFromTag(w)
	if w == nil or w.GetTag == nil then return nil end
	local tag = w:GetTag()
	if type(tag) ~= "string" or string.sub(tag, 1, 5) ~= "IBIL|" then return nil end
	local id, q, modsStr, author, name = string.match(tag, "^IBIL|(%d+)|(%d+)|([^|]*)|([^|]*)|(.*)$")
	if id == nil then return nil end
	q = tonumber(q)
	if q == nil or q <= 0 then q = nil end
	if modsStr == "" then modsStr = nil end
	return { sdbId = tonumber(id), quality = q, modsStr = modsStr, author = author, name = name }
end

-- Fallback parser for legacy box names ("IBIL|id|quality|name").
function IBCHAT_BETTER.ItemLinkFromBoxName(w)
	if w == nil or w.GetName == nil then return nil end
	local nm = w:GetName()
	if type(nm) ~= "string" then return nil end
	local id, q, name = string.match(nm, "^IBIL|(%d+)|(%d+)|(.*)$")
	if id == nil then return nil end
	q = tonumber(q)
	if q == nil or q <= 0 then q = nil end
	return { sdbId = tonumber(id), quality = q, name = name }
end

-- Any item link under the mouse cursor, scanning only live lines (never removed
-- widgets in weak-key IBCHAT_LOC.lines, which throw "Invalid Element" on :IsVisible()).
function IBCHAT_BETTER.ItemLinkUnderCursorAny()
	local active = IBCHAT_BETTER.ITEMLINK.activeLines
	if active == nil then return nil end
	for L in pairs(active) do
		if L ~= nil and L.itemLinks ~= nil and #L.itemLinks > 0 then
			local visible = true
			if L.GROUP ~= nil and L.GROUP.IsVisible ~= nil then visible = L.GROUP:IsVisible() and true or false end
			if visible then
				local lk = IBCHAT_BETTER.ItemLinkUnderCursor(L)
				if lk ~= nil then return lk end
			end
		end
	end
	return nil
end

-- Find the chat line (L) and its record for a click, trying every map we keep.
function IBCHAT_BETTER.FindLineForClick(args)
	if type(args) ~= "table" or args.widget == nil then return nil, nil end
	local L, rec = nil, nil
	if IBCHAT_LOC ~= nil and IBCHAT_LOC.LineOf ~= nil then L = IBCHAT_LOC.LineOf(args) end
	local w = args.widget
	for _ = 1, 4 do
		if w == nil then break end
		if L == nil and IBCHAT_LOC ~= nil and IBCHAT_LOC.lines ~= nil and IBCHAT_LOC.lines[w] ~= nil then L = IBCHAT_LOC.lines[w] end
		local ib = IBCHAT_BETTER.ITEMLINK.boxes[w]
		if ib ~= nil then
			if L == nil then L = ib.L end
			if rec == nil then rec = ib.rec end
		end
		if rec == nil and IBCHAT_BETTER.lineRecs ~= nil and IBCHAT_BETTER.lineRecs[w] ~= nil then rec = IBCHAT_BETTER.lineRecs[w] end
		if L ~= nil and rec ~= nil then break end
		if w.GetParent == nil then break end
		w = w:GetParent()
	end
	if rec == nil and L ~= nil then rec = L.rec end
	return L, rec
end

-- Links of a line / record; re-reads the raw body if they were not stored.
function IBCHAT_BETTER.LinksForLine(L, rec)
	local links = (L ~= nil) and L.itemLinks or nil
	if (links == nil or #links == 0) and rec ~= nil then links = rec.itemLinks end
	if (links == nil or #links == 0) and rec ~= nil and type(rec.body) == "string" then
		local found = IBCHAT_BETTER.ItemLinkFind(rec.body)
		if #found > 0 then
			IBCHAT_BETTER.ItemLinkDisplay(rec, rec.body)
			links = rec.itemLinks
			if L ~= nil then L.itemLinks = links end
		end
	end
	return links
end

-- Click on a chat line: if it has an item link, open the card for the first one.
-- Returns true when the card was opened.
function IBCHAT_BETTER.ItemLinkLineClick(args)
	local L, rec = IBCHAT_BETTER.FindLineForClick(args)
	local links = IBCHAT_BETTER.LinksForLine(L, rec)
	if links == nil or #links == 0 then
		local any = IBCHAT_BETTER.ItemLinkUnderCursorAny()
		if any ~= nil then
			IBCHAT_BETTER.OpenItemPopup(any.sdbId, any.quality, any.name, false, any.modsStr)
			return true
		end
		return false
	end
	-- if the click landed on one specific link of a line with several, use that one
	local lk = links[1]
	if L ~= nil and #links > 1 and IBCHAT_LOC ~= nil and IBCHAT_LOC.HitAt ~= nil then
		local sp = IBCHAT_BETTER.ItemLinkUnderCursor(L)
		if sp ~= nil then lk = sp end
	end
	IBCHAT_BETTER.OpenItemPopup(lk.sdbId, lk.quality, lk.name, false, lk.modsStr)
	return true
end

-- Which item link (if any) is under the mouse on this line?
function IBCHAT_BETTER.ItemLinkUnderCursor(L)
	if L == nil or L.itemLinks == nil or L.TEXT == nil or L.GROUP == nil then return nil end
	if Component.GetCursorPos == nil or L.GROUP.GetBounds == nil then return nil end
	local cx, cy = Component.GetCursorPos()
	if type(cx) ~= "number" or type(cy) ~= "number" then return nil end
	local text = L.TEXT:GetText()
	if type(text) ~= "string" then return nil end
	local b = L.GROUP:GetBounds()
	if type(b) ~= "table" or type(b.left) ~= "number" then return nil end
	local lh = L.lh or 16
	local tx, ty = cx - b.left - 4, cy - b.top
	for _, sp in ipairs(IBCHAT_BETTER.ItemLinkSpans(L, text)) do
		local top = sp.row * lh
		if ty >= top - 1 and ty <= top + lh + 1 and tx >= sp.x1 - 2 and tx <= sp.x2 + 2 then return sp.lk end
	end
	return nil
end

-- Click right on an item link box.
function IBChat_OnItemLinkBoxClick(args)
	local ib = nil
	local tagged = nil
	local named = nil
	if type(args) == "table" and args.widget ~= nil then
		local w = args.widget
		for _ = 1, 3 do
			if w == nil then break end
			ib = IBCHAT_BETTER.ITEMLINK.boxes[w]
			if ib ~= nil then break end
			tagged = IBCHAT_BETTER.ItemLinkFromTag(w)
			if tagged ~= nil then break end
			named = IBCHAT_BETTER.ItemLinkFromBoxName(w)
			if named ~= nil then break end
			if w.GetParent == nil then break end
			w = w:GetParent()
		end
	end
	if ib ~= nil and ib.lk ~= nil then
		if log ~= nil then log("[IBIL] click src=box id=" .. tostring(ib.lk.sdbId) .. " q=" .. tostring(ib.lk.quality) .. " mods=" .. tostring(ib.lk.modsStr or "")) end
		IBCHAT_BETTER.OpenItemPopup(ib.lk.sdbId, ib.lk.quality, ib.lk.name, false, ib.lk.modsStr)
		return
	end
	if tagged ~= nil then
		if log ~= nil then log("[IBIL] click src=tag id=" .. tostring(tagged.sdbId) .. " q=" .. tostring(tagged.quality) .. " mods=" .. tostring(tagged.modsStr or "")) end
		IBCHAT_BETTER.OpenItemPopup(tagged.sdbId, tagged.quality, tagged.name, false, tagged.modsStr)
		return
	end
	if named ~= nil then
		if log ~= nil then log("[IBIL] click src=name id=" .. tostring(named.sdbId) .. " q=" .. tostring(named.quality)) end
		IBCHAT_BETTER.OpenItemPopup(named.sdbId, named.quality, named.name, false, named.modsStr)
		return
	end
	local under = IBCHAT_BETTER.ItemLinkUnderCursorAny()
	if under ~= nil then
		if log ~= nil then log("[IBIL] click src=cursor id=" .. tostring(under.sdbId) .. " q=" .. tostring(under.quality) .. " mods=" .. tostring(under.modsStr or "")) end
		IBCHAT_BETTER.OpenItemPopup(under.sdbId, under.quality, under.name, false, under.modsStr)
		return
	end
	if log ~= nil then log("[IBIL] click src=line-fallback") end
	IBCHAT_BETTER.ItemLinkLineClick(args)
end

-- --------------------------------------------------------------------------
-- Item card pop-up
-- --------------------------------------------------------------------------
-- Height a text widget needs for its current text (wrapped), never less than
-- the line-count estimate. GetTextDims() measures the laid-out text.
function IBCHAT_BETTER.ItemTextHeight(w, text, perLine, lineH)
	local n = 0
	for line in string.gmatch((text or "") .. "\n", "([^\n]*)\n") do
		n = n + math.max(1, math.ceil(string.len(line) / perLine))
	end
	local h = n * lineH
	if w ~= nil and w.GetTextDims ~= nil then
		local d = w:GetTextDims()
		if type(d) == "table" and type(d.height) == "number" and d.height > 0 then
			h = math.max(h, math.ceil(d.height))
		end
	end
	return h, n
end
function IBCHAT_BETTER.ItemPopupWidget(id)
	return Component.GetWidget(id)
end

-- Numbers: whole numbers stay whole (50), anything else gets at most 2 decimals
-- with trailing zeros removed (52.71738815 -> 52.72, 1.50 -> 1.5).
function IBCHAT_BETTER.ItemFmtNum(v)
	local n = tonumber(v)
	if n == nil then return tostring(v) end
	local r = math.floor(n * 100 + (n >= 0 and 0.5 or -0.5)) / 100
	if r == math.floor(r) then return string.format("%d", r) end
	local t = string.format("%.2f", r)
	t = string.gsub(t, "0+$", "")
	t = string.gsub(t, "%.$", "")
	return t
end

function IBCHAT_BETTER.ItemFmtVal(v)
	if type(v) == "number" then return IBCHAT_BETTER.ItemFmtNum(v) end
	if type(v) == "string" and tonumber(v) ~= nil then return IBCHAT_BETTER.ItemFmtNum(v) end
	return tostring(v)
end

function IBCHAT_BETTER.ItemStatsText(info, quality)
	local lines = {}
	local q = tonumber(quality) or 0
	if q <= 0 and info ~= nil then q = tonumber(info.quality) or 0 end
	if q > 0 then table.insert(lines, "Quality: CY-" .. tostring(math.floor(q))) end
	if info ~= nil then
		local d = info.durability
		if type(d) == "table" then
			local cur = d.current or d.cur
			local mx = d.max or d.pool
			if cur ~= nil and mx ~= nil then
				if tonumber(mx) == 0 then
					table.insert(lines, "Durability: Infinite")
				else
					table.insert(lines, "Durability: " .. IBCHAT_BETTER.ItemFmtVal(cur) .. " / " .. IBCHAT_BETTER.ItemFmtVal(mx))
				end
			end
		end
		if type(info.stats) == "table" then
			local keys, count = {}, 0
			for k in pairs(info.stats) do table.insert(keys, k) end
			table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
			for _, k in ipairs(keys) do
				if count >= 9 then break end
				local v = info.stats[k]
				if type(v) == "number" or type(v) == "string" then
					table.insert(lines, IBCHAT_BETTER.ItemTitleCase(k) .. ": " .. IBCHAT_BETTER.ItemFmtVal(v))
					count = count + 1
				end
			end
		end
		if type(info.attributes) == "table" then
			local count = 0
			for k, v in pairs(info.attributes) do
				if count >= 12 then break end
				if type(v) == "number" or type(v) == "string" then
					table.insert(lines, IBCHAT_BETTER.ItemTitleCase(k) .. ": " .. IBCHAT_BETTER.ItemFmtVal(v))
					count = count + 1
				elseif type(v) == "table" and (v.display_name ~= nil or v.name ~= nil) and v.value ~= nil then
					-- rolled attributes from Game.GetItemInfoByType(id, attribute_modifiers)
					-- carry their label in display_name (e.g. "Charge Speed")
					local label = v.display_name or v.name
					if type(label) == "string" then label = string.gsub(label, "%^%w+", "") end
					if tonumber(v.value) == nil or tonumber(v.value) ~= 0 then
						table.insert(lines, tostring(label) .. ": " .. IBCHAT_BETTER.ItemFmtVal(v.value))
						count = count + 1
					end
				end
			end
		end
	end
	return table.concat(lines, "\n"), #lines
end

function IBCHAT_BETTER.ItemReqText(info)
	local lines = {}
	if info == nil then return "", 0 end
	if type(info.constraints) == "table" then
		local order = { { key = "mass", label = "Mass" }, { key = "power", label = "Power" },
			{ key = "cpu", label = "Cores" }, { key = "cores", label = "Cores" } }
		local handled = {}
		for _, o in ipairs(order) do
			local v = info.constraints[o.key]
			if type(v) == "number" and v ~= 0 then
				table.insert(lines, o.label .. ": " .. IBCHAT_BETTER.ItemFmtNum(math.abs(v)))
				handled[o.key] = true
			end
		end
		local extra = {}
		for k, v in pairs(info.constraints) do
			if not handled[k] and type(v) == "number" and v ~= 0 then
				table.insert(extra, IBCHAT_BETTER.ItemTitleCase(k) .. ": " .. IBCHAT_BETTER.ItemFmtNum(math.abs(v)))
			end
		end
		table.sort(extra)
		for _, x in ipairs(extra) do table.insert(lines, x) end
	end
	if type(info.certifications) == "table" then
		local seen = {}
		for _, c in pairs(info.certifications) do
			local label = nil
			if type(c) == "table" then
				label = c.name or c.label or c.description
			elseif type(c) == "number" or (type(c) == "string" and tonumber(c) ~= nil) then
				if Game ~= nil and type(Game.GetCertificationInfo) == "function" then
					local ci = Game.GetCertificationInfo(tostring(c))
					if type(ci) == "table" and ci.name ~= nil and ci.name ~= "" then label = ci.name end
				end
			elseif type(c) == "string" and c ~= "" then
				label = c
			end
			if label ~= nil and label ~= "" and not seen[label] then
				seen[label] = true
				if string.find(string.lower(label), "requires", 1, true) == 1 then
					table.insert(lines, label)
				else
					table.insert(lines, "Requires " .. label)
				end
			end
		end
	end
	return table.concat(lines, "\n"), #lines
end

function IBCHAT_BETTER.ItemCleanName(name)
	if type(name) ~= "string" then return "" end
	name = string.gsub(name, "%^%w+", "")
	return IBCHAT_BETTER.ItemTrim(name)
end


-- ##########################################################################
-- Full item stats for the item-link pop-up
--
-- Game.GetItemInfoByType(id) alone only returns the base item. The rolled /
-- crafted stats (Charge Speed, Damage Boost, Buff Duration ...) only appear
-- when the item's own attribute_modifiers are passed as the 2nd argument,
-- which is what Core Inventory does: Game.GetItemInfoByType(id, raw.attribute_modifiers).
-- The chat link only carries name + CY quality + id, so the modifiers are
-- looked up on the player's own live bag (same clientapi bag endpoint the
-- mission-reward CY lookup uses). Items that are not in your bag (another
-- player's link) fall back to the base item info.
-- ##########################################################################

-- Find the bag item for a link: same item id, and same CY quality when the
-- link has one. If several copies match, prefer one that has modifiers.
function IBCHAT_BETTER.FindBagItemForLink(sdbId, quality)
	local L = IBCHAT_BETTER.ITEMLINK
	local list = L.bagItems
	if type(list) ~= "table" then return nil end
	local id = tonumber(sdbId)
	if id == nil then return nil end
	local q = math.floor((tonumber(quality) or 0) + 0.5)
	local fallback = nil
	for _, v in pairs(list) do
		local vid = tonumber(v.item_sdb_id or v.sdb_id or v.itemTypeId or v.item_type_id or v.type_id)
		if vid == id then
			local vq = math.floor((IBCHAT_BETTER.ParseNum(v.quality or v.resource_quality) or 0) + 0.5)
			if q <= 0 or vq == q then
				if type(v.attribute_modifiers) == "table" and next(v.attribute_modifiers) ~= nil then
					return v
				end
				if fallback == nil then fallback = v end
			end
		end
	end
	return fallback
end

-- Look up item info applying a modifier table, trying map form first (CoreInventory /
-- CraftingEnvironment) and array form ({id=, value=}) as fallback (BattleframeGarage).
function IBCHAT_BETTER.LookupWithMods(sdbId, mods)
	if type(mods) ~= "table" or next(mods) == nil then return nil end
	if Game == nil or type(Game.GetItemInfoByType) ~= "function" then return nil end
	local numId = tonumber(sdbId)
	if numId == nil or numId <= 0 then return nil end
	local info = Game.GetItemInfoByType(numId, mods)
	local hasAttrs = (type(info) == "table" and type(info.attributes) == "table" and next(info.attributes) ~= nil)
	if not hasAttrs then
		local arr = IBCHAT_BETTER.ModsToArray(mods)
		if arr ~= nil then
			local info2 = Game.GetItemInfoByType(numId, arr)
			if type(info2) == "table" then
				local hasAttrs2 = (type(info2.attributes) == "table" and next(info2.attributes) ~= nil)
				if info == nil or hasAttrs2 then info = info2 end
			end
		end
	end
	return (type(info) == "table") and info or nil
end

-- Item info for the pop-up: prefer rolled modifiers shared inside the link itself
-- (so ANY player sees the exact rolled stats), else fall back to your live bag,
-- else base item info.
function IBCHAT_BETTER.PopupItemInfo(sdbId, quality, modsStr)
	local base = IBCHAT_BETTER.ItemInfo(sdbId)
	local info = nil
	local bag = nil
	local fromLink = false
	if type(modsStr) == "string" and modsStr ~= "" and string.sub(modsStr, 1, 2) ~= "s:" then
		local linkMods = IBCHAT_BETTER.DecodeMods(modsStr)
		if linkMods ~= nil then
			info = IBCHAT_BETTER.LookupWithMods(sdbId, linkMods)
			if info ~= nil then fromLink = true end
		end
	end
	if info == nil then
		bag = IBCHAT_BETTER.FindBagItemForLink(sdbId, quality)
		if bag ~= nil then
			info = IBCHAT_BETTER.LookupWithMods(sdbId, bag.attribute_modifiers)
			if info == nil then
				if type(bag.itemInfo) == "table" then info = bag.itemInfo else info = base end
			end
		end
	end
	if info == nil then return base, false end
	-- keep base fields the modified lookup might leave out
	if type(base) == "table" and info ~= base then
		local merged = {}
		for k, v in pairs(base) do merged[k] = v end
		for k, v in pairs(info) do merged[k] = v end
		info = merged
	end
	-- durability of this specific copy, when the bag reports it
	if bag ~= nil and type(bag.durability) == "table" and info.durability == nil then
		info.durability = bag.durability
	end
	return info, (fromLink or bag ~= nil)
end

-- Remember every item in a live bag reply (items + resources).
function IBCHAT_BETTER.StoreBagItems(resp)
	if type(resp) ~= "table" then return false end
	local list = {}
	local shaped = false
	if type(resp.items) == "table" then
		shaped = true
		for _, v in pairs(resp.items) do if type(v) == "table" then list[#list + 1] = v end end
	end
	if type(resp.resources) == "table" then
		shaped = true
		for _, v in pairs(resp.resources) do if type(v) == "table" then list[#list + 1] = v end end
	end
	if not shaped and #resp > 0 then
		shaped = true
		for i = 1, #resp do if type(resp[i]) == "table" then list[#list + 1] = resp[i] end end
	end
	if not shaped then return false end
	local L = IBCHAT_BETTER.ITEMLINK
	L.bagItems = list
	L.bagItemsAt = IBCHAT_BETTER_NowMs()
	return true
end

-- Fetch the live bag for the pop-up (without disturbing reward diffs).
function IBCHAT_BETTER.RequestBagForPopup()
	local B = IBCHAT_BETTER.BAG
	local L = IBCHAT_BETTER.ITEMLINK
	L.bagWanted = true
	if IBCHAT_BETTER.BagBusy() then return true end   -- a reply is already on its way
	if #B.pending > 0 then return true end             -- reward diff owns the next reply
	return IBCHAT_BETTER.RequestBag("popup")
end

-- Bag reply arrived: if the pop-up is still open, redraw it with the rolled stats.
function IBCHAT_BETTER.OnBagForPopup()
	local L = IBCHAT_BETTER.ITEMLINK
	if not L.bagWanted then return end
	L.bagWanted = false
	if L.open and L.popup ~= nil and not L.dragging then
		IBCHAT_BETTER.OpenItemPopup(L.popup.sdbId, L.popup.quality, L.popup.name, true, L.popup.modsStr)
	end
end

function IBCHAT_BETTER.OpenItemPopup(sdbId, quality, linkName, isRefresh, modsStr)
	local f = Component.GetFrame("IBItemPopup")
	if f == nil then
		if log ~= nil then log("[IBIL] open FAILED: IBItemPopup frame is nil") end
		return
	end
	local W = IBCHAT_BETTER.ITEMLINK.W
	local L = IBCHAT_BETTER.ITEMLINK
	L.popup = { sdbId = sdbId, quality = quality, name = linkName, modsStr = modsStr }
	-- If the link does not carry rolled modifiers itself, fall back to querying
	-- the local player's bag when it is missing or older than 15 s.
	if not isRefresh and (modsStr == nil or modsStr == "") then
		local age = IBCHAT_BETTER_NowMs() - (L.bagItemsAt or -1e12)
		if L.bagItems == nil or age > 15000 or age < 0 then
			IBCHAT_BETTER.RequestBagForPopup()
		end
	end
	local info = IBCHAT_BETTER.PopupItemInfo(sdbId, quality, modsStr)
	local q = tonumber(quality) or 0
	local rarity = IBCHAT_BETTER.ItemRarityKey(info, q > 0 and q or (info ~= nil and info.quality or 0))
	-- card border uses the same rarity colors as the Core Inventory inspector
	local borderColors = { common = "#D8E0E8", salvage = "#B0B8C0", uncommon = "#6FD05E", rare = "#4499FF",
		epic = "#AA30EE", legendary = "#FF6630", powerup = "#44CCEE" }
	local border = borderColors[rarity] or "#D8E0E8"
	for _, id in ipairs({ "IBItemPopupBorderTop", "IBItemPopupBorderBot", "IBItemPopupBorderLeft", "IBItemPopupBorderRight", "IBItemPopupIconBorder" }) do
		local b = Component.GetWidget(id)
		if b ~= nil then b:SetParam("tint", border) end
	end

	local name = info ~= nil and IBCHAT_BETTER.ItemCleanName(info.name) or ""
	if name == "" then name = linkName or ("Item #" .. tostring(sdbId)) end
	local titleQ = q
	if titleQ <= 0 and info ~= nil then titleQ = tonumber(info.quality) or 0 end
	if titleQ > 0 then name = name .. " [" .. tostring(math.floor(titleQ)) .. "]" end
	local nameW = Component.GetWidget("IBItemPopupName")
	local nameH = 18
	if nameW ~= nil then
		nameW:SetText(name)
		nameW:SetTextColor(border)
		-- "Name [614]" stays inline and wraps naturally. The title box is
		-- left:10 .. right:100%-78 of the 290px card (~202px wide).
		-- Demi_12 fits about 19 characters per line there; count wrapped lines
		-- word by word with the font's own measurements, and never guess fewer
		-- lines than the character estimate or GetTextDims() reports.
		local titleW = W - 10 - 78
		local lines = IBCHAT_BETTER.CountPreviewLines(nameW, name, titleW)
		lines = math.max(lines, math.ceil(string.len(name) / 19))
		local dimsH = 0
		if nameW.GetTextDims ~= nil then
			local d = nameW:GetTextDims()
			if type(d) == "table" and type(d.height) == "number" and d.height > 0 then
				dimsH = math.ceil(d.height)
				if dimsH > 20 then lines = math.max(lines, math.ceil(dimsH / 16)) end
			end
		end
		lines = math.min(3, math.max(1, lines))
		-- generous line height so the bottom of a wrapped 2nd line never clips
		nameH = lines * 20 + 6
		if dimsH > 20 then nameH = math.max(nameH, dimsH + 6) end
		nameW:SetDims("left:10; right:100%-78; top:8; height:" .. nameH)
	end

	local sub = ""
	if info ~= nil then
		local t = info.uiCategory or info.type
		if type(t) == "string" and t ~= "" then sub = IBCHAT_BETTER.ItemTitleCase(t) .. "  |  " end
	end
	sub = sub .. IBCHAT_BETTER.ItemTitleCase(rarity)
	local lvl = info ~= nil and tonumber(info.level or info.required_level or info.min_level) or nil
	if lvl ~= nil and lvl > 1 then sub = sub .. "  |  Lv " .. tostring(math.floor(lvl)) end
	if info == nil then sub = "Item details not available" end
	local metaTop = math.max(44, 8 + nameH + 2)
	local metaW = Component.GetWidget("IBItemPopupMeta")
	if metaW ~= nil then
		metaW:SetText(sub)
		metaW:SetDims("left:10; right:100%-78; top:" .. metaTop .. "; height:16")
	end

	-- icon
	local web = Component.GetWidget("IBItemPopupWebIcon")
	local ico = Component.GetWidget("IBItemPopupIcon")
	local url = (info ~= nil and type(info.web_icon) == "string") and info.web_icon or ""
	if web ~= nil then web:Show(false) end
	if ico ~= nil then ico:Show(false) end
	if url ~= "" and web ~= nil then
		web:SetUrl(url)
		web:Show(true)
	elseif info ~= nil and info.web_icon_id ~= nil and ico ~= nil then
		ico:SetIcon(info.web_icon_id)
		ico:Show(true)
	end

	-- description: auto-size so long descriptions are never cut off
	local descTop = math.max(64, metaTop + 20)
	local desc = (info ~= nil and type(info.description) == "string") and IBCHAT_BETTER.ItemTrim(info.description) or ""
	local descH = 0
	local descW = Component.GetWidget("IBItemPopupDesc")
	if descW ~= nil then
		descW:SetText(desc)
		if desc ~= "" then
			descW:SetDims("left:10; right:100%-10; top:" .. descTop .. "; height:400")
			local dh = IBCHAT_BETTER.ItemTextHeight(descW, desc, 40, 16)
			descH = dh + 6
			descW:SetDims("left:10; right:100%-10; top:" .. descTop .. "; height:" .. descH)
			descW:Show(true)
		else
			descW:Show(false)
		end
	end

	local divTop = (descH > 0) and (descTop + descH + 6) or (descTop + 2)
	local statsText, statsN = IBCHAT_BETTER.ItemStatsText(info, q)
	local sharedStats = IBCHAT_BETTER.DecodeSharedStats(modsStr)
	if sharedStats ~= nil then
		local mergedText, mergedN = IBCHAT_BETTER.MergeSharedStats(statsText, sharedStats)
		if mergedN ~= nil then statsText, statsN = mergedText, mergedN end
	end
	local reqText, reqN = IBCHAT_BETTER.ItemReqText(info)
	local divW = Component.GetWidget("IBItemPopupDiv")
	local statsW = Component.GetWidget("IBItemPopupStats")
	local statsH = statsN * 16
	if statsN > 0 and statsW ~= nil then
		statsW:SetText(statsText)
		statsW:SetDims("left:10; right:100%-10; top:0; height:600")
		statsH = math.max(statsH, IBCHAT_BETTER.ItemTextHeight(statsW, statsText, 44, 16))
	end
	local y = divTop
	if statsN > 0 then
		if divW ~= nil then divW:Show(true); divW:SetDims("left:10; right:100%-10; top:" .. divTop .. "; height:1") end
		if statsW ~= nil then
			statsW:Show(true)
			statsW:SetText(statsText)
			statsW:SetDims("left:10; right:100%-10; top:" .. (divTop + 7) .. "; height:" .. (statsH + 4))
		end
		y = divTop + 7 + statsH + 8
	else
		if divW ~= nil then divW:Show(false) end
		if statsW ~= nil then statsW:Show(false) end
		y = divTop + 4
	end

	local reqH = 0
	local reqG = Component.GetWidget("IBItemPopupReqGroup")
	if reqN > 0 then
		local reqTextH = reqN * 16
		local rt0 = Component.GetWidget("IBItemPopupReqText")
		if rt0 ~= nil then
			rt0:SetText(reqText)
			reqTextH = math.max(reqTextH, IBCHAT_BETTER.ItemTextHeight(rt0, reqText, 44, 16))
		end
		reqH = 28 + reqTextH + 6
		if reqG ~= nil then
			reqG:Show(true)
			reqG:SetDims("left:10; right:100%-10; top:" .. (y + 4) .. "; height:" .. reqH)
			local rh = Component.GetWidget("IBItemPopupReqHeader")
			if rh ~= nil then rh:SetText("Requirements") end
			local rt = Component.GetWidget("IBItemPopupReqText")
			if rt ~= nil then rt:SetText(reqText) end
		end
		y = y + 4 + reqH
	elseif reqG ~= nil then
		reqG:Show(false)
	end
	local H = math.max(120, y + 12)

	-- end a drag that was still going, and place the card slightly up and to
	-- the right of the clicked spot (cursor). Flip to the other side when it
	-- would go off the top / right edge, then keep it inside the screen.
	IBCHAT_BETTER.ItemPopupEndDrag()
	local sw, sh = IBCHAT_BETTER_ScreenSize()
	local x, py = math.floor(sw / 2 - W / 2), math.floor(sh / 2 - H / 2)
	local mx, my = nil, nil
	if Component.GetCursorPos ~= nil then mx, my = Component.GetCursorPos() end
	local keepX, keepY = nil, nil
	if isRefresh and f.GetBounds ~= nil then
		local b = f:GetBounds()
		if type(b) == "table" and type(b.left) == "number" and type(b.top) == "number" then
			keepX, keepY = b.left, b.top
		end
	end
	if keepX ~= nil then mx, my = nil, nil end
	if type(mx) == "number" and type(my) == "number" then
		x = mx + 14
		py = my - H - 10
		if py < 6 then py = my + 18 end                 -- no room above: just below the click
		if x + W > sw - 6 then x = mx - W - 14 end       -- no room right: left of the click
	elseif keepX ~= nil then
		-- redraw after the bag reply: stay where the pop-up already is
		x, py = keepX, keepY
	else
		local mainFrame = Component.GetFrame("IBChat")
		if mainFrame ~= nil and mainFrame.GetBounds ~= nil then
			local b = mainFrame:GetBounds()
			if type(b) == "table" and type(b.left) == "number" and type(b.top) == "number" then
				local bw = (type(b.width) == "number" and b.width > 0) and b.width or 400
				x = b.left + bw + 8
				py = b.top + (type(b.height) == "number" and b.height or 250) - H
			end
		end
	end
	if x + W > sw - 6 then x = sw - 6 - W end
	if py + H > sh - 6 then py = sh - 6 - H end
	if x < 6 then x = 6 end
	if py < 6 then py = 6 end
	x, py = math.floor(x + 0.5), math.floor(py + 0.5)
	-- if a redraw grew taller, keep it on screen
	if py + H > sh - 6 then py = math.max(6, sh - 6 - H) end
	f:SetDims(string.format("left:%d; top:%d; width:%d; height:%d", x, py, W, H))

	local cx = Component.GetWidget("IBItemPopupCloseX")
	if cx ~= nil then cx:SetText("X") end
	IBCHAT_BETTER.ITEMLINK.open = true
	if f.SetDepth ~= nil then f:SetDepth(-45) end
	f:Show(true)
	if log ~= nil then
		log(string.format("[IBIL] open id=%s q=%s mx=%s my=%s sw=%s sh=%s pos=%d,%d size=%dx%d shown=true",
			tostring(sdbId), tostring(quality), tostring(mx), tostring(my), tostring(sw), tostring(sh), x, py, W, H))
	end
end

function IBCHAT_BETTER.CloseItemPopup()
	local was = IBCHAT_BETTER.ITEMLINK.open
	if IBCHAT_BETTER.ItemPopupEndDrag ~= nil then IBCHAT_BETTER.ItemPopupEndDrag() end
	IBCHAT_BETTER.ITEMLINK.open = false
	local f = Component.GetFrame("IBItemPopup")
	if f ~= nil then f:Show(false) end
	return was
end

function IBChat_OnItemPopupClose()
	IBCHAT_BETTER.CloseItemPopup()
end

function IBCHAT_BETTER.AnyItemPopupOpen()
	return IBCHAT_BETTER.ITEMLINK.open == true
end

-- Dragging the item card: same mechanism as the chat windows
-- ("relative:cursor" while the mouse button is held, back to "relative:screen"
-- on release, then kept inside the screen).
function IBChat_OnItemPopupDragDown(args)
	local f = Component.GetFrame("IBItemPopup")
	if f == nil or not IBCHAT_BETTER.ITEMLINK.open then return end
	IBCHAT_BETTER.ITEMLINK.dragging = true
	f:SetDims("relative:cursor")
end

function IBCHAT_BETTER.ItemPopupEndDrag()
	if not IBCHAT_BETTER.ITEMLINK.dragging then return end
	IBCHAT_BETTER.ITEMLINK.dragging = false
	local f = Component.GetFrame("IBItemPopup")
	if f == nil then return end
	f:SetDims("relative:screen")
	if f.GetBounds == nil then return end
	local b = f:GetBounds()
	if type(b) ~= "table" or type(b.left) ~= "number" or type(b.top) ~= "number" then return end
	local w = (type(b.width) == "number" and b.width > 0) and b.width or IBCHAT_BETTER.ITEMLINK.W
	local h = (type(b.height) == "number" and b.height > 0) and b.height or 200
	local sw, sh = IBCHAT_BETTER_ScreenSize()
	local x, y = b.left, b.top
	if x + w > sw - 6 then x = sw - 6 - w end
	if y + h > sh - 6 then y = sh - 6 - h end
	if x < 6 then x = 6 end
	if y < 6 then y = 6 end
	f:SetDims(string.format("left:%d; top:%d; width:%d; height:%d", math.floor(x + 0.5), math.floor(y + 0.5), math.floor(w + 0.5), math.floor(h + 0.5)))
end

function IBChat_OnItemPopupDragUp(args)
	IBCHAT_BETTER.ItemPopupEndDrag()
end

-- ##########################################################################
-- Mission-start CY bag snapshot + delayed reward diff
--
-- Why: mission rewards ("Received: Raw Octine^CY x781") carry no CY quality on
-- ARES-35, and Player.GetItems() is only a small local cache that does not hold
-- the CY-rated bag resources. The live bag comes from the same clientapi
-- endpoint Core Inventory reads:
--   WebCache.MakeUrl("bag", characterId)
--   = clientapi_host .. /api/v3/characters/<id>/inventories/bag
--   response table: { items = {...}, resources = {...} }
--
-- How:
--   1. Shortly after load, and whenever a mission / encounter / job starts or
--      updates (not when it completes), quietly fetch the live bag and remember
--      every CY resource stack: bagSnap[tostring(sdbId)][quality] = quantity.
--      Throttled to one fetch every 10 seconds.
--   2. When a reward line has no quality, it is drawn right away as "[CY]" and
--      remembered as pending. 1.5 s later (one shared timer) the live bag is
--      fetched again and compared with the baseline: the quality stack that
--      grew by the rewarded amount is the reward's quality.
--   3. The pending line is then rewritten in place to "[CY-###]" with the
--      quality tier colour.
-- No pcall is used. All state lives on IBCHAT_BETTER (no new top-level locals).
-- ##########################################################################

IBCHAT_BETTER.BAG = {
	SNAP_THROTTLE_MS = 10000,   -- baseline fetch at most every 10 s
	LOAD_DELAY = 3,             -- first baseline this many seconds after load
	REWARD_DELAY = 1.5,         -- wait for the server to update the bag
	RETRY_DELAY = 2.5,          -- second try if the bag had not updated yet
	TIMEOUT = 8,                -- give up waiting for a bag reply after this
	url = nil,
	subscribed = false,
	inFlight = nil,             -- "snap" or "diff" while a fetch is running
	startedAt = 0,
	lastSnapAt = nil,
	snapAgain = false,
	haveLive = false,           -- baseline came from the live endpoint at least once
	pending = {},
	timerOn = false,
	loadedQualities = false,
}

function IBCHAT_BETTER.BagNowMs()
	return IBCHAT_BETTER_NowMs()
end

function IBCHAT_BETTER.BagLater(fn, delay)
	if type(callback) == "function" then
		callback(fn, nil, delay)
		return true
	end
	return false
end

-- Turn a live bag response (same shape Core Inventory reads) into
-- tostring(sdbId) -> { [quality] = totalQty }.
function IBCHAT_BETTER.ParseBagResources(resp)
	local map = {}
	if type(resp) ~= "table" then return map, false end
	local lists = {}
	local shaped = false
	if type(resp.resources) == "table" then lists[#lists + 1] = resp.resources; shaped = true end
	if type(resp.items) == "table" then lists[#lists + 1] = resp.items; shaped = true end
	if not shaped and #resp > 0 then lists[#lists + 1] = resp; shaped = true end
	for _, list in ipairs(lists) do
		for _, v in pairs(list) do
			if type(v) == "table" then
				local id = v.item_sdb_id or v.sdb_id or v.itemTypeId or v.item_type_id or v.type_id
				local q = IBCHAT_BETTER.ParseNum(v.quality or v.resource_quality)
				local qty = IBCHAT_BETTER.ParseNum(v.quantity or v.count or v.amount or v.stack_size) or 1
				if id ~= nil and q ~= nil and q > 0 then
					local sid = tostring(id)
					local qi = math.floor(q + 0.5)
					local bucket = map[sid]
					if bucket == nil then bucket = {}; map[sid] = bucket end
					bucket[qi] = (bucket[qi] or 0) + qty
				end
			end
		end
	end
	return map, shaped
end

function IBCHAT_BETTER.BagUrl()
	local B = IBCHAT_BETTER.BAG
	if B.url ~= nil then return B.url end
	if WebCache == nil and type(require) == "function" then
		require "lib/lib_WebCache"
	end
	if WebCache == nil or type(WebCache.MakeUrl) ~= "function" then return nil end
	if Player == nil or type(Player.GetCharacterId) ~= "function" then return nil end
	local charId = Player.GetCharacterId()
	if charId == nil or tostring(charId) == "" or tostring(charId) == "0" then return nil end
	if System ~= nil and type(System.GetOperatorSetting) == "function" then
		local host = System.GetOperatorSetting("clientapi_host")
		if host == nil or host == "" then return nil end
	end
	B.url = WebCache.MakeUrl("bag", charId)
	return B.url
end

function IBCHAT_BETTER.OnBagResponse(resp, err)
	local B = IBCHAT_BETTER.BAG
	local kind = B.inFlight
	B.inFlight = nil
	-- item-link pop-up: remember the full bag item list (with attribute_modifiers)
	if not err then IBCHAT_BETTER.StoreBagItems(resp) end
	if kind == "popup" then
		IBCHAT_BETTER.OnBagForPopup()
		return
	end
	if kind == nil then
		IBCHAT_BETTER.OnBagForPopup()
		return
	end
	local map, shaped = nil, false
	if not err then map, shaped = IBCHAT_BETTER.ParseBagResources(resp) end
	if kind == "snap" then
		if shaped then
			IBCHAT_BETTER.bagSnap = map
			IBCHAT_BETTER.haveLive = true
			B.haveLive = true
		end
		if B.snapAgain then
			B.snapAgain = false
			IBCHAT_BETTER.RefreshBagSnapshotAsync(true)
		end
	elseif kind == "diff" then
		if shaped then
			IBCHAT_BETTER.ResolvePendingDiffs(map)
		else
			IBCHAT_BETTER.ResolvePendingDiffs(nil)
		end
	end
	IBCHAT_BETTER.OnBagForPopup()
end

-- Start one live bag fetch. kind = "snap" (baseline) or "diff" (after reward).
function IBCHAT_BETTER.RequestBag(kind)
	local B = IBCHAT_BETTER.BAG
	local url = IBCHAT_BETTER.BagUrl()
	if url == nil or type(WebCache.Request) ~= "function" then return false end
	if not B.subscribed then
		if type(WebCache.Subscribe) ~= "function" then return false end
		WebCache.Subscribe(url, IBCHAT_BETTER.OnBagResponse, false)
		B.subscribed = true
	end
	B.inFlight = kind
	B.startedAt = IBCHAT_BETTER.BagNowMs()
	-- forceQueue = true: still get a fresh reply if another fetch is pending
	WebCache.Request(url, true)
	-- Safety net: if the bag reply never arrives, check after TIMEOUT seconds
	-- and give up on it, so a lost reply cannot block later lookups.
	IBCHAT_BETTER.BagLater(IBCHAT_BETTER.OnBagTimeoutCheck, B.TIMEOUT + 0.5)
	return true
end

-- Runs a little after a bag fetch's timeout. If that fetch is still waiting,
-- BagBusy clears it (and, for a reward lookup, retries or drops it).
-- A reply that already arrived cleared inFlight, so this then does nothing.
function IBCHAT_BETTER.OnBagTimeoutCheck()
	IBCHAT_BETTER.BagBusy()
end

function IBCHAT_BETTER.BagBusy()
	local B = IBCHAT_BETTER.BAG
	if B.inFlight == nil then return false end
	local age = (IBCHAT_BETTER.BagNowMs() - (B.startedAt or 0)) / 1000
	if age > B.TIMEOUT or age < 0 then
		-- reply never came: forget it
		local kind = B.inFlight
		B.inFlight = nil
		if kind == "diff" then IBCHAT_BETTER.ResolvePendingDiffs(nil) end
		return B.inFlight ~= nil
	end
	return true
end

-- Quiet baseline snapshot of the live CY bag resources (throttled).
function IBCHAT_BETTER.RefreshBagSnapshotAsync(force)
	local B = IBCHAT_BETTER.BAG
	if not B.loadedQualities then
		B.loadedQualities = true
		if IBCHAT_BETTER.LoadSavedQualities ~= nil then IBCHAT_BETTER.LoadSavedQualities() end
	end
	-- never move the baseline while reward lines are waiting for their diff
	if #B.pending > 0 then return end
	if IBCHAT_BETTER.BagBusy() then
		if B.inFlight == "snap" then return end
		B.snapAgain = true
		return
	end
	local now = IBCHAT_BETTER.BagNowMs()
	if not force and B.lastSnapAt ~= nil and now > 0 and (now - B.lastSnapAt) < B.SNAP_THROTTLE_MS then
		return
	end
	B.lastSnapAt = now
	if not IBCHAT_BETTER.RequestBag("snap") then
		-- no live endpoint: fall back to the local cache
		local m = IBCHAT_BETTER.ReadBagResources()
		if next(m) ~= nil then IBCHAT_BETTER.bagSnap = m end
	end
end

-- Called 3 s after component load.
function IBCHAT_BETTER.OnChatLoadedForBag()
	IBCHAT_BETTER.RefreshBagSnapshotAsync(true)
end

-- A mission / encounter / job started or changed: refresh the baseline.
function IBCHAT_BETTER.OnMissionDetected(args, source)
	if source == "mission" or source == "daily" then
		local st = type(args) == "table" and args.status or nil
		-- rewards arrive when a mission completes: keep the earlier baseline
		if st == "completed" or st == "failed" or st == "aborted" then return end
	end
	IBCHAT_BETTER.RefreshBagSnapshotAsync(false)
end

function IBChat_OnMissionStatusUpdate(args) IBCHAT_BETTER.OnMissionDetected(args, "mission") end
function IBChat_OnMissionObjectiveUpdate(args) IBCHAT_BETTER.OnMissionDetected(args, "objective") end
function IBChat_OnDailyStatusUpdate(args) IBCHAT_BETTER.OnMissionDetected(args, "daily") end
function IBChat_OnEnterEncounterProxy(args) IBCHAT_BETTER.OnMissionDetected(args, "encounter") end
function IBChat_OnEncounterUpdate(args) IBCHAT_BETTER.OnMissionDetected(args, "encounter") end
function IBChat_OnEncounterUiUpdated(args) IBCHAT_BETTER.OnMissionDetected(args, "encounter") end

-- Is this loot line a CY resource (name has the ^CY marker)?
function IBCHAT_BETTER.IsCyResource(itemInfo)
	if type(itemInfo) ~= "table" then return false end
	local n = itemInfo.name
	if type(n) == "string" and (string.find(n, "^CY", 1, true) or string.find(n, "[CY]", 1, true)) then
		return true
	end
	return false
end

-- Remember a reward line that was drawn without a CY number.
function IBCHAT_BETTER.QueueLootDiff(args, itemInfo, rec)
	local B = IBCHAT_BETTER.BAG
	if type(args) ~= "table" or args.itemTypeId == nil or rec == nil then return end
	if not IBCHAT_BETTER.IsCyResource(itemInfo) then return end
	local qty = IBCHAT_BETTER.ParseNum(args.quantity) or 1
	B.pending[#B.pending + 1] = {
		lineRef = rec,
		rec = rec,
		itemTypeId = args.itemTypeId,
		quantity = qty,
		rawName = itemInfo.name,
		baseArgs = args,
		addedAt = IBCHAT_BETTER.BagNowMs(),
		tries = 0,
	}
	IBCHAT_BETTER.ScheduleDiff()
end

function IBCHAT_BETTER.ScheduleDiff(delay)
	local B = IBCHAT_BETTER.BAG
	if B.timerOn then return end
	B.timerOn = true
	if not IBCHAT_BETTER.BagLater(IBCHAT_BETTER.OnDiffTimer, delay or B.REWARD_DELAY) then
		B.timerOn = false
	end
end

function IBCHAT_BETTER.OnDiffTimer()
	local B = IBCHAT_BETTER.BAG
	B.timerOn = false
	if #B.pending == 0 then return end
	if IBCHAT_BETTER.BagBusy() then
		IBCHAT_BETTER.ScheduleDiff(0.5)
		return
	end
	if not IBCHAT_BETTER.RequestBag("diff") then
		IBCHAT_BETTER.ResolvePendingDiffs(nil)
	end
end

-- Which quality stack of this resource grew?
-- Only answer when the result is clear; an ambiguous result is left alone so
-- the line never shows a guessed quality (it keeps showing "[CY]").
function IBCHAT_BETTER.DiffQuality(sid, qty, curMap, prevMap, used)
	local cur = curMap[sid]
	if type(cur) ~= "table" then return nil end
	local prev = prevMap[sid]
	local bestQ, exactQ, exactCount, grewCount = nil, nil, 0, 0
	local soleQ, stackCount = nil, 0
	for q, total in pairs(cur) do
		stackCount = stackCount + 1
		soleQ = q
		local oldQty = (type(prev) == "table" and prev[q]) or 0
		local taken = (used[sid] ~= nil and used[sid][q]) or 0
		local gain = total - oldQty - taken
		if gain > 0 then
			grewCount = grewCount + 1
			bestQ = q
			if qty ~= nil and qty > 0 and math.abs(gain - qty) < 0.5 then
				exactCount = exactCount + 1
				exactQ = q
			end
		end
	end
	-- Safety: only answer when the result is clear.
	--   * exactly one stack grew by the rewarded amount -> that stack
	--   * no exact match, but only one stack grew at all -> that stack
	--   * anything else (several stacks grew, none or several by the exact
	--     amount) is ambiguous -> no answer, the line keeps showing "[CY]"
	local pick = nil
	if exactCount == 1 then
		pick = exactQ
	elseif exactCount == 0 and grewCount == 1 then
		pick = bestQ
	end
	if pick == nil and stackCount == 1 and soleQ ~= nil and type(prev) ~= "table" then
		-- no baseline for this resource, but only one quality exists now
		pick = soleQ
	end
	if pick ~= nil then
		used[sid] = used[sid] or {}
		used[sid][pick] = (used[sid][pick] or 0) + (qty or 0)
	end
	return pick
end

-- curMap = live bag after the reward, or nil if the live fetch failed.
function IBCHAT_BETTER.ResolvePendingDiffs(curMap)
	local B = IBCHAT_BETTER.BAG
	if curMap == nil then
		local m = IBCHAT_BETTER.ReadBagResources()
		if next(m) ~= nil then curMap = m end
	end
	local keep = {}
	local used = {}
	local changed = false
	if curMap ~= nil then
		for _, p in ipairs(B.pending) do
			local sid = tostring(p.itemTypeId)
			local q = IBCHAT_BETTER.DiffQuality(sid, p.quantity, curMap, IBCHAT_BETTER.bagSnap, used)
			if q ~= nil then
				IBCHAT_BETTER.SaveLootQuality(p.itemTypeId, q)
				IBCHAT_BETTER.UpdateLootLine(p.rec, p.rawName, q)
				changed = true
			else
				p.tries = (p.tries or 0) + 1
				if p.tries < 2 then keep[#keep + 1] = p end
			end
		end
		-- the bag after the reward becomes the baseline for the next reward
		IBCHAT_BETTER.bagSnap = curMap
	else
		for _, p in ipairs(B.pending) do
			p.tries = (p.tries or 0) + 1
			if p.tries < 2 then keep[#keep + 1] = p end
		end
	end
	B.pending = keep
	if changed and IBCHAT_BETTER.RedrawLootLines ~= nil then
		IBCHAT_BETTER.RedrawLootLines()
		-- RedrawLootLines already schedules a history save about 2 s later.
		-- Save right away as well, so the rewritten "[CY-###]" lines are in the
		-- saved chat log even if the UI reloads before that timer runs.
		if type(IBCHAT_SaveHistory) == "function" then IBCHAT_SaveHistory() end
	end
	if #keep > 0 then IBCHAT_BETTER.ScheduleDiff(B.RETRY_DELAY) end
end

-- Rewrite one already-drawn loot record: "Raw Octine^CY" -> "Raw Octine[CY-###]".
function IBCHAT_BETTER.UpdateLootLine(rec, rawName, q)
	if type(rec) ~= "table" or type(rawName) ~= "string" then return end
	local newName = IBCHAT_BETTER.FormatQualityName(rawName, q)
	local body = rec.body or ""
	local oldName = rec.itemName
	local done = false
	if type(oldName) == "string" and oldName ~= "" then
		local s = string.find(body, oldName, 1, true)
		if s ~= nil then
			body = string.sub(body, 1, s - 1) .. newName .. string.sub(body, s + string.len(oldName))
			done = true
		end
	end
	if not done then
		local s = string.find(body, rawName, 1, true)
		if s ~= nil then
			body = string.sub(body, 1, s - 1) .. newName .. string.sub(body, s + string.len(rawName))
		end
	end
	rec.body = body
	rec.itemName = newName
	local tier = IBCHAT_BETTER.QualityTier(q)
	if tier ~= nil then
		-- same tier names ("rare", "epic", ...) the line uses when the quality is known up front
		if LIB_ITEMS ~= nil and LIB_ITEMS.GetResourceQualityColor ~= nil then
			rec.itemColor = LIB_ITEMS.GetResourceQualityColor(math.floor(q + 0.5))
		else
			rec.itemColor = tier
		end
	end
end
