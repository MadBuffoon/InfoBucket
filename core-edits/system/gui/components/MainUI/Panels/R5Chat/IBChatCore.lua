-- ##########################################################################
-- IBChatCore (core chat)
--
-- Loaded last by R5Chat.lua, after the chat backend (R5Chat.lua, the parts of
-- the base game chat that are not its window) and InfoBucket Chat
-- (InfobucketChat.lua). All three are separate Lua chunks, so each has its
-- own 200-local limit, but they share one set of globals.
--
-- 1. The backend and InfoBucket Chat listen to the same events, but R5Chat.xml
--    can bind each event to only ONE Lua function. So every shared event is
--    bound to an IBCore_* function here, which calls the backend handler
--    first and then the InfoBucket Chat handler.
-- 2. Slash commands InfoBucket Chat does not handle itself (/ignore, /help,
--    /afk <message>, /anon, /lfg, /leavezone, /bug and addon commands) are run
--    by the backend's R5Chat_RunSlash.
-- ##########################################################################

-- ------------------------------------------
-- 1. Shared events: chat backend first, then InfoBucket Chat
-- ------------------------------------------
-- NOTE: this file is loaded by a "require" near the TOP of R5Chat.lua, BEFORE
-- R5Chat.lua defines its handler functions further down. So the wrappers must
-- look the backend functions up by name every time the event happens, not
-- store them once while this file loads (then they would still be nil).

local IBCORE_StartWatch
IBCore_OnComponentLoad = function(args)
	if OnComponentLoad ~= nil then OnComponentLoad(args) end
	if IBChat_OnComponentLoad ~= nil then IBChat_OnComponentLoad(args) end
	if IBCORE_StartWatch ~= nil then IBCORE_StartWatch() end
end
IBCore_OnPlayerReady   = function(args)
	if OnPlayerReady ~= nil then OnPlayerReady(args) end
	if IBChat_OnPlayerReady ~= nil then IBChat_OnPlayerReady(args) end
end
IBCore_OnSlashHandler  = function(args)
	if OnSlashHandler ~= nil then OnSlashHandler(args) end
	if IBChat_OnSlashHandler ~= nil then IBChat_OnSlashHandler(args) end
end
IBCore_OnChatMessage   = function(args)
	if OnChatMessage ~= nil then OnChatMessage(args) end
	if IBChat_OnChatMessage ~= nil then IBChat_OnChatMessage(args) end
end
IBCore_OnLootCollected = function(args)
	if OnLootCollected ~= nil then OnLootCollected(args) end
	if IBChat_OnLootCollected ~= nil then IBChat_OnLootCollected(args) end
end
IBCore_OnEncounterReward = function(args)
	if OnEncounterReward ~= nil then OnEncounterReward(args) end
	if IBChat_OnEncounterReward ~= nil then IBChat_OnEncounterReward(args) end
end
IBCore_OnJoinChannel   = function(args)
	if OnJoinChannel ~= nil then OnJoinChannel(args) end
	if IBChat_OnJoinChannel ~= nil then IBChat_OnJoinChannel(args) end
end
IBCore_OnLeaveChannel  = function(args)
	if OnLeaveChannel ~= nil then OnLeaveChannel(args) end
	if IBChat_OnLeaveChannel ~= nil then IBChat_OnLeaveChannel(args) end
end
-- MY_SYSTEM_MESSAGE stays bound to the backend OnSystemMessage: it passes the
-- text on through PrepChatMessage, which shows it in InfoBucket Chat.

-- ------------------------------------------
-- 2. Slash commands through the chat backend
-- ------------------------------------------
IBCHAT_RunStockSlash = function (text)
	if type(R5Chat_RunSlash) ~= "function" then return false end
	-- (this UI has no pcall: R5Chat_RunSlash checks its input before using it)
	return R5Chat_RunSlash(text)
end

-- ------------------------------------------
-- 3. Alt mouse + drag a tab off (core chat)
-- ------------------------------------------
-- A small timer watches the global cursor state and any tab being dragged.
-- Alt: the stock GUI has no Lua code that turns Alt into cursor mode, and in
-- this core chat Alt did not bring up the mouse. So we listen for Alt
-- ourselves (section 4) and switch cursor mode on while it is held.
local IBCORE_LastCursor = nil
local IBCORE_WatchTimer = nil

local function IBCORE_WatchTick()
	if IBCHAT_CORE ~= nil then
		local on = IBCHAT_CORE.CursorOn()
		if on ~= IBCORE_LastCursor then
			IBCORE_LastCursor = on
			IBCHAT_CORE.OnCursorChanged(on)
		end
		if on then IBCHAT_CORE.KeepAwake() end
		if IBCHAT_CORE.TabDragActive() then
			IBCHAT_CORE.TabDragTick()
			if IBCORE_WatchTimer ~= nil then IBCORE_WatchTimer:Schedule(0.03) end
			return
		end
	end
	if IBCORE_WatchTimer ~= nil then IBCORE_WatchTimer:Schedule(0.1) end
end

IBCORE_StartWatch = function()
	if IBCORE_WatchTimer == nil then
		IBCORE_WatchTimer = Callback2.Create()
		IBCORE_WatchTimer:Bind(function() IBCORE_WatchTick() end)
	end
	IBCORE_WatchTimer:Schedule(0.5)
end

-- ------------------------------------------
-- 4. "Show Mouse Cursor" key (default: unbound)
-- ------------------------------------------
-- Uses the stock helper lib/lib_UserKeybinds (same as Mainframe's F8 key).
-- The key is bound with trigger "toggle": the client sends both edges of the
-- key to a "toggle" action (see the CalldownPicker addon), with args.pressed
-- telling press from release. So the cursor shows while the key is held and
-- goes away when it is released, like Alt in other games.
-- The stock Options -> Key Bindings tab only lists the game's own key actions,
-- and lib_UserKeybinds custom keys are not shown there. So the key is set in
-- Options > Interface > Chat > Commands > Mouse Control ("Show Mouse Cursor
-- Key"), the same way the Squad UI offers its "Squad Menu key". It starts
-- unbound: players bind a key themselves. A change applies right away.
require "lib/lib_UserKeybinds"

local IBCORE_CURSOR_KEY = ""      -- default: unbound ("" = no key)
local IBCORE_CursorKeys = nil     -- lib_UserKeybinds key set
local IBCORE_CursorHeld = false   -- the key is down and we turned the cursor on
if IBCHAT_CORE ~= nil then
	IBCHAT_CORE.CursorKeyHeld = function () return IBCORE_CursorHeld end
end
local IBCORE_CursorOn = false     -- fallback toggle state, if no press/release info arrives

local function IBCORE_CursorBusy()
	-- chat typing or a text box / menu is open: that code owns the cursor
	if IBCHAT_CORE == nil then return true end
	if IBCHAT_CORE.IsTyping ~= nil and IBCHAT_CORE.IsTyping() then return true end
	if IBCHAT_CORE.TextBoxOpen ~= nil and IBCHAT_CORE.TextBoxOpen() then return true end
	return false
end

local function IBCORE_CursorShow()
	if IBCORE_CursorBusy() then return end
	IBCORE_CursorHeld = true
	IBCORE_CursorOn = true
	Component.SetInputMode("cursor")
	if IBCHAT_CORE.AltCursor ~= nil then IBCHAT_CORE.AltCursor(true) end
end

local function IBCORE_CursorHide()
	IBCORE_CursorOn = false
	if not IBCORE_CursorHeld then return end
	IBCORE_CursorHeld = false
	-- if the player started typing while the key was held, leave the cursor alone
	if IBCORE_CursorBusy() then return end
	Component.SetInputMode(nil)
	if IBCHAT_CORE.AltCursor ~= nil then IBCHAT_CORE.AltCursor(false) end
end

function IBCore_OnCursorKey(args)
	local pressed = nil
	if type(args) == "table" then
		if args.pressed ~= nil then
			pressed = (args.pressed == true or args.pressed == 1)
		elseif args.is_pressed ~= nil then
			pressed = (args.is_pressed == true or args.is_pressed == 1)
		elseif args.is_released ~= nil then
			pressed = not (args.is_released == true or args.is_released == 1)
		end
	end
	if pressed == nil then
		-- no press/release info: behave as a toggle (press once on, press again off)
		if IBCORE_CursorOn then IBCORE_CursorHide() else IBCORE_CursorShow() end
		return
	end
	if pressed then IBCORE_CursorShow() else IBCORE_CursorHide() end
end

local function IBCORE_BindCursorKey()
	if IBCORE_CursorKeys ~= nil then return end
	if type(UserKeybinds) ~= "table" or type(UserKeybinds.Create) ~= "function" then
		warn("[IBChatCore] lib_UserKeybinds is not available: the Show Mouse Cursor key cannot be bound")
		return
	end
	-- Stock CraftingEnvironment turns user key actions off when it closes
	-- (Component.ActivateUserKeybinds(false)), so make sure they are on.
	if Component.ActivateUserKeybinds ~= nil then
		Component.ActivateUserKeybinds(true)
	end
	IBCORE_CursorKeys = UserKeybinds.Create()
	IBCORE_CursorKeys:RegisterAction("IBChatShowCursor", IBCore_OnCursorKey, "toggle")
	if IBCORE_CURSOR_KEY ~= "" then
		IBCORE_CursorKeys:BindKey("IBChatShowCursor", IBCORE_CURSOR_KEY)
	end
end

-- Only allow simple key names: one letter or number, F1..F12, or ` (~).
-- Blank means unbound. Returns the clean key, "" for unbound, or nil if invalid.
local function IBCORE_CleanCursorKey(text)
	if text == nil then return "" end
	local key = string.upper(string.gsub(tostring(text), "%s", ""))
	if key == "" then return "" end
	if key == "~" then return "`" end
	if key == "`" then return "`" end
	if string.find(key, "^[A-Z0-9]$") then return key end
	if string.find(key, "^F%d%d?$") then
		local num = tonumber(string.sub(key, 2))
		if num ~= nil and num >= 1 and num <= 12 then return key end
	end
	return nil
end

-- Called by InfobucketChat.lua when the "Show Mouse Cursor Key" option changes.
function IBCORE_SetCursorKey(text)
	local key = IBCORE_CleanCursorKey(text)
	if key == nil then
		if Component.GenerateEvent ~= nil then
			Component.GenerateEvent("MY_SYSTEM_MESSAGE", { text = "[Chat] '" .. tostring(text) .. "' is not a key I can use for Show Mouse Cursor. Use one letter, number, F1-F12 or `. Keeping " .. (IBCORE_CURSOR_KEY ~= "" and IBCORE_CURSOR_KEY or "unbound") .. "." })
		end
		return
	end
	IBCORE_CURSOR_KEY = key
	if IBCORE_CursorKeys == nil then return end   -- not loaded yet: bound at load
	if IBCORE_CursorHeld then IBCORE_CursorHide() end
	if key == "" then
		IBCORE_CursorKeys:BindKey("IBChatShowCursor", nil)   -- unbound
	else
		IBCORE_CursorKeys:BindKey("IBChatShowCursor", key)
	end
end

local IBCORE_OldStartWatch = IBCORE_StartWatch
IBCORE_StartWatch = function()
	if IBCORE_OldStartWatch ~= nil then IBCORE_OldStartWatch() end
	IBCORE_BindCursorKey()
end
