-- ##########################################################################
-- InfoBucket Chat (Stage 1: foundation and stock chat takeover)
--
-- This module lives inside the Infobucket folder and is loaded by
-- InfoBucket.lua with  require "./InfoBucketChat".
--
-- Every global in this file starts with IBChat_, so nothing here can clash
-- with InfoBucket.lua or InfoBucketPlates.lua.
--
-- What Stage 1 does:
--   * Draws our own chat window in the bottom-left corner, on top of the
--     stock chat (R5Chat), so the stock chat is covered.
--   * When Enter or / is pressed, the stock chat opens its input first.
--     A moment later we move the keyboard focus to our own input box.
--   * Shows chat, system and loot messages with the stock channel colours.
--   * Lets you type, switch channels with /z /s /y /sq /a /t /w /r,
--     send messages, and use slash commands such as /reloadui.
--
-- Why we COVER the stock chat instead of hiding it:
--   * An addon cannot hide another component's frame directly.
--   * The only stock "hide" switch is MY_FOSTER_CHAT_TAB, but that moves the
--     stock chat into another panel. The Lobby, Garage, New You and Crafting
--     screens use it, so sending it ourselves would break chat in those
--     screens. It also does not touch the 99% loading auto-reload or the
--     ignore list, but we still leave it alone.
--   * So the stock chat keeps running normally (auto-reload, ignore list,
--     Lobby chat) and we simply draw over it.
-- ##########################################################################

require "lib/lib_Callback2"
require "lib/lib_InterfaceOptions"
require "lib/lib_Items"

-- ------------------------------------------
-- Widgets
-- ------------------------------------------
local IBCHAT_FRAME      = Component.GetFrame("IBChat")
local IBCHAT_LIST       = Component.GetWidget("IBChatList")
local IBCHAT_INPUTGROUP = Component.GetWidget("IBChatInputGroup")
local IBCHAT_CHANNEL    = Component.GetWidget("IBChatChannel")
local IBCHAT_INPUT      = Component.GetWidget("IBChatInput")
local IBCHAT_JUMP       = Component.GetWidget("IBChatJump")
local IBCHAT_HOLDER     = Component.GetFrame("IBChatStockHolder")

-- ------------------------------------------
-- Settings / constants
-- ------------------------------------------
local IBCHAT_MAX_LINES    = 150   -- how many messages we keep
local IBCHAT_LINE_HEIGHT  = 16    -- pixels per text line (used to work out how many fit)
local IBCHAT_MAX_HISTORY  = 25    -- sent messages remembered for Up / Down
local IBCHAT_MAX_WHISPERS = 10    -- whisper names remembered for Tab
local IBCHAT_FONT         = "Demi_11"  -- Eurostile Demi

-- Stock ARES-35 channel colours (R5Chat.xml and the skin)
local IBCHAT_COLORS = {
	say         = "#FFFFFF",
	yell        = "#FF8C66",
	zone        = "#C8A064",
	squad       = "#40FFC4",
	team        = "#44AAFF",
	army        = "#00E04B",
	whisper     = "#FF4080",
	reply       = "#FF80B0",
	broadcast   = "#B080FF",
	debug       = "#B080FF",
	loot        = "#B0B0B0",
	loot_others = "#808080",
	radio       = "#D1D160",
	combat      = "#C04040",
	system      = "#FFFF00",
	award       = "#B0B0B0",
	xp          = "#B0B0B0",
	twitch      = "#B9A3E3",
	lobby       = "#AACCFF",
}

local IBCHAT_TAGS = {
	say = "[Say] ", yell = "[Yell] ", zone = "[Zone] ", squad = "[Squad] ",
	team = "[Team] ", army = "[Army] ", whisper = "[Whisper] ", reply = "[To] ",
	broadcast = "[Broadcast] ", lobby = "[Lobby] ", twitch = "[Twitch] ",
	radio = "[Radio] ",
}

-- Channel slash commands -> channel name (same short forms as stock chat)
local IBCHAT_CHANNEL_SLASH = {
	s = "say", say = "say",
	y = "yell", yell = "yell", shout = "yell",
	z = "zone", zone = "zone",
	sq = "squad", squad = "squad",
	t = "team", team = "team",
	a = "army", army = "army",
	l = "lobby", lobby = "lobby",
}
local IBCHAT_WHISPER_SLASH = { w = true, whisper = true, tell = true, send = true }
local IBCHAT_REPLY_SLASH   = { r = true, reply = true }

-- Channels we know are joined. Stock chat starts with say/yell always open.
local IBCHAT_CONNECTED = { say = true, yell = true, whisper = true, reply = true }

-- ------------------------------------------
-- State
-- ------------------------------------------
local IBCHAT_Enabled   = true    -- "Show chat" in General -> Show / Hide Sections
local IBCHAT_Loaded    = false   -- true after ON_COMPONENT_LOAD
local IBCHAT_HudShown  = true    -- false while the HUD is hidden (loading screen, menus)
local IBCHAT_Fostered  = false   -- true while the Lobby / Garage / etc. borrowed the stock chat
local IBCHAT_Typing    = false   -- true while our input box is open
local IBCHAT_Name      = nil     -- our own character name

local IBCHAT_Channel   = "zone"  -- channel we type in
local IBCHAT_WhisperTo = nil     -- player name when whispering
local IBCHAT_Lines     = {}      -- message lines, [1] = newest
local IBCHAT_Scroll    = 0       -- how many lines we scrolled up (0 = newest at bottom)

local IBCHAT_History   = {}      -- sent messages, [1] = newest
local IBCHAT_HistIdx   = 0
local IBCHAT_Whispers  = {}      -- whisper partners, [1] = newest
local IBCHAT_WhisperIdx = 1

local IBCHAT_SlashComs = {}      -- slash commands registered by other addons (MY_SLASH_HANDLER)

local IBCHAT_FocusTimer = nil    -- moves focus to our input after the stock chat opened
local IBCHAT_GuardTimer = nil
local IBCHAT_RelayoutTimer = nil   -- lays the messages out again after a new one has wrapped
local IBCHAT_GuardLeft  = 0
local IBCHAT_GuardTicks = 0
local IBCHAT_PendingText = nil   -- text to put in our input when it opens
local IBCHAT_OpenSerial = 0      -- counts how often the input was opened
local IBCHAT_SubmitArmed = true  -- false right after opening, until the opening key is released
local IBCHAT_SettingText = false -- true while we change the input text ourselves

-- TEMPORARY Stage 1 diagnostics: writes "[IBChat] ..." lines to console.log.
-- Remove before Stage 2 / release.
local IBCHAT_DEBUG = true
local function IBCHAT_Log(msg)
	if IBCHAT_DEBUG then
		log("[IBChat] " .. tostring(msg) .. " mode=" .. tostring(Component.GetInputMode()))
	end
end

-- ------------------------------------------
-- Small helpers
-- ------------------------------------------
local function IBCHAT_IsOn(v)
	return v == true or v == "true" or v == 1
end

local function IBCHAT_Lookup(key, ...)
	local ok = Component.LookupText(key, ...)
	if ok == nil or ok == "" or ok == key then return nil end
	return ok
end

local function IBCHAT_Trim(s)
	return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

-- Should our chat window be on screen right now?
local function IBCHAT_ShouldShow()
	return IBCHAT_Enabled and IBCHAT_HudShown and not IBCHAT_Fostered
end

-- ------------------------------------------
-- Channel tag in front of the input box
-- ------------------------------------------
local function IBCHAT_UpdateChannelTag()
	local text, color
	if IBCHAT_WhisperTo ~= nil then
		text = "[Whisper -> " .. IBCHAT_WhisperTo .. "]"
		color = IBCHAT_COLORS.whisper
	else
		local c = IBCHAT_Channel or "zone"
		text = "[" .. string.upper(string.sub(c, 1, 1)) .. string.sub(c, 2) .. "]"
		color = IBCHAT_COLORS[c] or "#FFFFFF"
	end
	IBCHAT_CHANNEL:SetText(text)
	IBCHAT_CHANNEL:SetTextColor(color)
	IBCHAT_INPUT:SetTextColor(color)
	local dims = IBCHAT_CHANNEL:GetTextDims(true)
	IBCHAT_INPUT:SetDims("left:" .. (dims.width + 14) .. "; right:100%-4")
end

local function IBCHAT_ChangeChannel(newChannel)
	if newChannel == nil then return end
	IBCHAT_Channel = newChannel
	IBCHAT_WhisperTo = nil
	IBCHAT_UpdateChannelTag()
end

-- ------------------------------------------
-- Message list
-- ------------------------------------------
local IBCHAT_LINE_XML = "<Group dimensions='left:0; right:100%; top:100%; height:16' style='clip-children:false'>" ..
	"<Text name='text' dimensions='left:4; right:100%-4; top:0; height:400' " ..
	"style='font:" .. IBCHAT_FONT .. "; halign:left; valign:top; wrap:true; clip:false; drop-shadow:true'/>" ..
	"</Group>"

-- Height of one text line, measured from the widget itself (falls back to 16).
local function IBCHAT_LineHeight(L)
	local lh = L.TEXT:GetLineHeight()
	if type(lh) ~= "number" or lh <= 0 then lh = IBCHAT_LINE_HEIGHT end
	return lh
end

-- How tall is this message, in pixels? Uses the real text size so wrapped
-- lines are never cut off, and GetNumLines() as a second check.
local function IBCHAT_Measure(L)
	local lh = IBCHAT_LineHeight(L)
	local n = L.TEXT:GetNumLines() or 1
	if n < 1 then n = 1 end
	local h = n * lh
	local dims = L.TEXT:GetTextDims()
	if type(dims) == "table" and type(dims.height) == "number" and dims.height > h then
		h = dims.height
	end
	L.lines = math.max(n, math.ceil(h / lh - 0.05))
	L.lh = lh
	return h + 6   -- extra room under each message (line spacing, drop shadow)
end

-- Lay out all lines from the bottom up, taking wrapped lines into account.
local function IBCHAT_Layout()
	local bounds = IBCHAT_LIST:GetBounds()
	local listH = bounds.height
	if listH == nil or listH <= 0 then listH = 160 end
	local y = listH - 4                     -- pixels from the top of the list, starts near the bottom
	local skipPx = 0
	for i = 1, #IBCHAT_Lines do
		local L = IBCHAT_Lines[i]
		local h = IBCHAT_Measure(L)
		if i == 1 then skipPx = IBCHAT_Scroll * L.lh end
		local bottom = y + skipPx
		local top = bottom - h
		L.GROUP:SetDims("left:0; right:100%; top:" .. top .. "; height:" .. h)
		L.GROUP:Show(bottom > 0 and top < listH)
		y = top
	end
	-- "jump to bottom" button only while scrolled up
	IBCHAT_JUMP:Show(IBCHAT_Scroll > 0)
end

local function IBCHAT_AddLine(channel, text, color, itemColor, itemName)
	if not IBCHAT_Loaded then return end
	local L = {}
	L.GROUP = Component.CreateWidget(IBCHAT_LINE_XML, IBCHAT_LIST)
	L.TEXT = L.GROUP:GetChild("text")
	L.TEXT:SetTextColor(color or IBCHAT_COLORS[channel] or "#FFFFFF")
	-- short timestamp
	local stamp = System.GetDate("%H:%M")
	if type(stamp) == "string" and stamp ~= "" then
		text = "[" .. stamp .. "] " .. text
	end
	L.TEXT:SetText(text)
	if IBCHAT_RelayoutTimer ~= nil then IBCHAT_RelayoutTimer:Schedule(0.05) end
	-- loot lines: colour the item name
	if itemColor ~= nil and itemName ~= nil and itemName ~= "" then
		local s = string.find(text, itemName, 1, true)
		if s ~= nil then
			L.TEXT:SetTextColor(itemColor, nil, s - 1, s - 1 + string.len(itemName) - 1)
		end
	end
	table.insert(IBCHAT_Lines, 1, L)
	-- if the player scrolled up, keep the same messages in view
	if IBCHAT_Scroll > 0 then
		IBCHAT_Scroll = IBCHAT_Scroll + 1
	end
	while #IBCHAT_Lines > IBCHAT_MAX_LINES do
		local old = IBCHAT_Lines[#IBCHAT_Lines]
		Component.RemoveWidget(old.GROUP)
		IBCHAT_Lines[#IBCHAT_Lines] = nil
	end
	IBCHAT_Layout()
end

local function IBCHAT_System(text)
	if text == nil or text == "" then return end
	IBCHAT_AddLine("system", text, IBCHAT_COLORS.system)
end

local function IBCHAT_ScrollBy(amount)
	-- amount > 0 = towards newer messages (down), < 0 = older (up)
	IBCHAT_Scroll = IBCHAT_Scroll - amount
	if IBCHAT_Scroll < 0 then IBCHAT_Scroll = 0 end
	-- do not scroll past the oldest message
	local totalPx = 0
	local lh = IBCHAT_LINE_HEIGHT
	for i = 1, #IBCHAT_Lines do
		totalPx = totalPx + IBCHAT_Measure(IBCHAT_Lines[i])
		lh = IBCHAT_Lines[i].lh or lh
	end
	local bounds = IBCHAT_LIST:GetBounds()
	local maxScroll = math.max(0, math.ceil((totalPx - ((bounds.height or 160) - 2)) / lh))
	if IBCHAT_Scroll > maxScroll then IBCHAT_Scroll = maxScroll end
	IBCHAT_Layout()
end

function IBChat_OnJumpClick()
	IBCHAT_Scroll = 0
	IBCHAT_Layout()
end

function IBChat_OnListScroll(args)
	if not IBCHAT_Enabled then return end
	local amt = 3
	if type(args) == "table" and type(args.amount) == "number" then
		amt = args.amount > 0 and 3 or -3
	elseif type(args) == "number" then
		amt = args > 0 and 3 or -3
	end
	IBCHAT_ScrollBy(amt)
end

-- ------------------------------------------
-- Stock chat: move it off the screen (MadBuffoon's suggestion)
-- ------------------------------------------
-- The stock chat (R5Chat) can lend its whole chat group to another panel.
-- The Lobby, Garage, New You and Crafting screens do this with the
-- MY_FOSTER_CHAT_TAB event. We use the same event to put the stock chat into
-- our hidden holder far off the screen. The stock chat keeps running (the 99%
-- loading auto-reload, the ignore list, slash commands), and its own input box
-- can no longer sit on top of ours or take the typing.
-- The holder is its own frame, so its path is "infobucket:IBChatStockHolder".
-- (A group inside our chat frame could not be found by the stock chat.)
local IBCHAT_HOLDER_PATH = nil
local IBCHAT_StockHidden = false     -- true while we asked for the stock chat to be in our holder
local IBCHAT_ExternalFoster = false  -- true while Lobby / Garage / etc. borrowed the stock chat

local function IBCHAT_HideStockChat()
	if not IBCHAT_Enabled or IBCHAT_ExternalFoster then return end
	if IBCHAT_HOLDER_PATH == nil then
		IBCHAT_HOLDER_PATH = Component.GetInfo() .. ":IBChatStockHolder"
	end
	IBCHAT_StockHidden = true
	IBCHAT_Log("hide stock chat -> " .. tostring(IBCHAT_HOLDER_PATH))
	Component.GenerateEvent("MY_FOSTER_CHAT_TAB", { foster = IBCHAT_HOLDER_PATH, fosterheight = 200 })
end

local function IBCHAT_ShowStockChat()
	if not IBCHAT_StockHidden then return end
	IBCHAT_StockHidden = false
	IBCHAT_Log("give stock chat back")
	Component.GenerateEvent("MY_FOSTER_CHAT_TAB", { foster = nil })
end

-- ------------------------------------------
-- Show / hide
-- ------------------------------------------
local function IBCHAT_ApplyVisibility()
	if not IBCHAT_Loaded then return end
	if IBCHAT_ShouldShow() then
		IBCHAT_FRAME:Show(true)
		IBCHAT_Layout()
	else
		if IBCHAT_Typing then IBChat_CloseInput() end
		IBCHAT_FRAME:Show(false)
	end
end

-- ------------------------------------------
-- Opening and closing the input box
-- ------------------------------------------
local function IBCHAT_SetInputText(text)
	IBCHAT_SettingText = true
	IBCHAT_INPUT:SetText(text or "")
	IBCHAT_SettingText = false
end

local function IBCHAT_TakeFocus()
	Component.SetInputMode("cursor")
	Component.SetTextInput(IBCHAT_INPUT)
	IBCHAT_INPUT:SetFocus()
end

-- Give our input the keyboard again, but ONLY if it lost it.
-- Never touch an input that already has focus: calling SetFocus / SetTextInput
-- again resets the text box and stops the player from typing.
local function IBCHAT_RefocusIfLost()
	if not IBCHAT_Typing then return end
	-- "cursor" means a text box is being typed in. Anything else means the
	-- keyboard was taken away from our input.
	local mode = Component.GetInputMode()
	if mode ~= "cursor" then
		IBCHAT_TakeFocus()
	end
end

-- After we take the focus from the stock chat, the stock input loses focus.
-- Its OnLostFocus calls LeaveChatMode, which does SetTextInput(nil) and
-- SetInputMode(nil) and so turns our typing off too. We check a few times
-- during the first second and give the keyboard back only if it was taken.
-- The typed text is never reset.
local function IBCHAT_GuardFocus()
	IBCHAT_GuardTicks = IBCHAT_GuardTicks + 1
	if not IBCHAT_Typing then return end
	IBCHAT_RefocusIfLost()
	if IBCHAT_GuardTicks < 10 then
		IBCHAT_GuardTimer:Schedule(0.1)
	end
end

-- The game tells us when the input mode changes (ON_INPUT_MODE_CHANGED).
-- If the stock chat switched it back to game mode while we are typing,
-- take the keyboard back right away (only if our input lost it).
function IBChat_OnInputModeChanged(args)
	IBCHAT_Log("input mode changed to " .. tostring(type(args) == "table" and args.mode) .. " typing=" .. tostring(IBCHAT_Typing))
	if not IBCHAT_Typing then return end
	local mode = type(args) == "table" and args.mode or nil
	if mode ~= "cursor" then
		IBCHAT_GuardTimer:Schedule(0.01)
	end
end

local function IBCHAT_OpenNow()
	IBCHAT_Log("open input, text=" .. tostring(IBCHAT_PendingText))
	if not IBCHAT_ShouldShow() then return end
	IBCHAT_Typing = true
	-- Ignore a submit that comes from the same Enter press that opened chat.
	IBCHAT_OpenSerial = IBCHAT_OpenSerial + 1
	IBCHAT_SubmitArmed = false
	local serial = IBCHAT_OpenSerial
	callback(function()
		if serial == IBCHAT_OpenSerial then IBCHAT_SubmitArmed = true end
	end, nil, 0.3)
	IBCHAT_INPUTGROUP:Show(true)
	IBCHAT_HistIdx = 0
	IBCHAT_UpdateChannelTag()
	IBCHAT_SetInputText(IBCHAT_PendingText or "")
	IBCHAT_PendingText = nil
	IBCHAT_TakeFocus()
	IBCHAT_Scroll = 0
	IBCHAT_Layout()
	IBCHAT_GuardTicks = 0
	IBCHAT_GuardTimer:Schedule(0.1)
end

function IBChat_CloseInput()
	IBCHAT_Log("close input, typing=" .. tostring(IBCHAT_Typing))
	if not IBCHAT_Typing then return end
	IBCHAT_Typing = false
	IBCHAT_SetInputText("")
	if IBCHAT_INPUT.HasFocus == nil or IBCHAT_INPUT:HasFocus() then IBCHAT_INPUT:ReleaseFocus() end
	Component.SetTextInput(nil)
	Component.SetInputMode("game")
	-- the window stays clickable so the input bar and mouse wheel work
end

-- args = {command = true} for "/", {reply = true}, {text = "..."} or {}
function IBChat_OnBeginChat(args)
	IBCHAT_Log("OnBeginChat command=" .. tostring(args and args.command) .. " reply=" .. tostring(args and args.reply))
	if not IBCHAT_Loaded or not IBCHAT_Enabled then return end
	if not IBCHAT_HudShown or IBCHAT_Fostered then return end
	args = args or {}
	if args.command then
		IBCHAT_PendingText = "/"
	elseif args.reply then
		if #IBCHAT_Whispers > 0 then
			IBCHAT_PendingText = "/r "
		else
			IBCHAT_PendingText = ""
		end
	elseif type(args.text) == "string" then
		IBCHAT_PendingText = args.text
	else
		IBCHAT_PendingText = ""
	end
	-- let the stock chat open first, then take the focus
	IBCHAT_FocusTimer:Schedule(0.02)
end

-- Clicking the input bar opens chat
function IBChat_OnInputBarClick()
	IBCHAT_Log("input bar click")
	if not IBCHAT_ShouldShow() then return end
	if IBCHAT_Typing then
		IBCHAT_TakeFocus()
		return
	end
	IBCHAT_PendingText = ""
	IBCHAT_OpenNow()
end

-- ------------------------------------------
-- Whisper history (Tab cycles through it)
-- ------------------------------------------
local function IBCHAT_LogWhisper(name)
	if name == nil or name == "" then return end
	for i = #IBCHAT_Whispers, 1, -1 do
		if string.lower(IBCHAT_Whispers[i]) == string.lower(name) then
			table.remove(IBCHAT_Whispers, i)
		end
	end
	table.insert(IBCHAT_Whispers, 1, name)
	if #IBCHAT_Whispers > IBCHAT_MAX_WHISPERS then
		table.remove(IBCHAT_Whispers)
	end
end

-- ------------------------------------------
-- Typing: channel commands like "/z " switch the channel
-- ------------------------------------------
function IBChat_OnTextChange(args)
	IBCHAT_Log("text change: " .. tostring(IBCHAT_INPUT:GetText()))
	if IBCHAT_SettingText or not IBCHAT_Typing then return end
	local text = IBCHAT_INPUT:GetText()
	if string.len(text) < 3 or string.sub(text, 1, 1) ~= "/" then return end
	local cut = string.find(text, " ", 2, true)
	if cut == nil or cut < 3 then return end
	local cmd = string.lower(string.sub(text, 2, cut - 1))

	if IBCHAT_WHISPER_SLASH[cmd] then
		local cut2 = string.find(text, " ", cut + 1, true)
		if cut2 == nil then return end
		local name = IBCHAT_Trim(string.sub(text, cut + 1, cut2 - 1))
		if name == "" then return end
		IBCHAT_WhisperTo = name
		IBCHAT_UpdateChannelTag()
		IBCHAT_SetInputText(string.sub(text, cut2 + 1))
	elseif IBCHAT_REPLY_SLASH[cmd] then
		local last = IBCHAT_Whispers[1]
		if last == nil then
			IBCHAT_System("Nobody has whispered you yet.")
			IBCHAT_SetInputText(string.sub(text, cut + 1))
			return
		end
		IBCHAT_WhisperTo = last
		IBCHAT_WhisperIdx = 1
		IBCHAT_UpdateChannelTag()
		IBCHAT_SetInputText(string.sub(text, cut + 1))
	elseif IBCHAT_CHANNEL_SLASH[cmd] then
		local ch = IBCHAT_CHANNEL_SLASH[cmd]
		if IBCHAT_CONNECTED[ch] then
			IBCHAT_ChangeChannel(ch)
		else
			IBCHAT_System("You are not connected to the " .. ch .. " channel.")
		end
		IBCHAT_SetInputText(string.sub(text, cut + 1))
	end
end

-- Tab: cycle through whisper partners while whispering
-- (stock chat passes an undefined "recipient" here; we use our own list)
function IBChat_OnTabKey(args)
	if IBCHAT_WhisperTo ~= nil and #IBCHAT_Whispers > 0 then
		IBCHAT_WhisperIdx = (IBCHAT_WhisperIdx % #IBCHAT_Whispers) + 1
		IBCHAT_WhisperTo = IBCHAT_Whispers[IBCHAT_WhisperIdx]
		IBCHAT_UpdateChannelTag()
	end
end

-- Up / Down: previous sent messages
function IBChat_OnUpArrow()
	if IBCHAT_HistIdx < #IBCHAT_History then IBCHAT_HistIdx = IBCHAT_HistIdx + 1 end
	if IBCHAT_HistIdx > 0 then IBCHAT_SetInputText(IBCHAT_History[IBCHAT_HistIdx]) end
end

function IBChat_OnDownArrow()
	if IBCHAT_HistIdx > 0 then IBCHAT_HistIdx = IBCHAT_HistIdx - 1 end
	if IBCHAT_HistIdx > 0 then
		IBCHAT_SetInputText(IBCHAT_History[IBCHAT_HistIdx])
	else
		IBCHAT_SetInputText("")
	end
end

function IBChat_OnEscape()
	IBCHAT_Log("escape")
	IBChat_CloseInput()
end

function IBChat_OnGotFocus()
	IBCHAT_Log("input got focus, typing=" .. tostring(IBCHAT_Typing))
	-- clicked straight into our input box
	if not IBCHAT_Typing and IBCHAT_ShouldShow() then
		IBCHAT_Typing = true
		IBCHAT_SubmitArmed = true
		IBCHAT_HistIdx = 0
		Component.SetInputMode("cursor")
		Component.SetTextInput(IBCHAT_INPUT)
		IBCHAT_GuardTicks = 0
		IBCHAT_GuardTimer:Schedule(0.1)
	end
end

function IBChat_OnLostFocus()
	IBCHAT_Log("input lost focus, typing=" .. tostring(IBCHAT_Typing))
end

-- ------------------------------------------
-- Sending
-- ------------------------------------------
local function IBCHAT_LogSent(text)
	if text == nil or text == "" then return end
	for i = #IBCHAT_History, 1, -1 do
		if IBCHAT_History[i] == text then table.remove(IBCHAT_History, i) end
	end
	table.insert(IBCHAT_History, 1, text)
	if #IBCHAT_History > IBCHAT_MAX_HISTORY then table.remove(IBCHAT_History) end
end

local function IBCHAT_Send(text)
	if IBCHAT_WhisperTo ~= nil then
		Chat.SendWhisperText(IBCHAT_WhisperTo, text)
		-- the game does not echo our own whispers, so show it ourselves
		IBCHAT_AddLine("reply", "[To " .. IBCHAT_WhisperTo .. "] " .. text, IBCHAT_COLORS.reply)
		IBCHAT_LogWhisper(IBCHAT_WhisperTo)
	else
		Chat.SendChannelText(IBCHAT_Channel or "zone", text)
	end
end

-- Slash commands the stock chat handles itself (they are not sent to the game)
local function IBCHAT_StockSlash(cmd, rest)
	if cmd == "reloadui" then
		System.ReloadUI()
	elseif cmd == "stuck" or cmd == "unstuck" then
		Game.Unstuck()
	elseif cmd == "logout" then
		Component.GenerateEvent("MY_LOGOUT_HANDLER")
	elseif cmd == "exit" or cmd == "quit" then
		Component.GenerateEvent("MY_EXITGAME_HANDLER")
	elseif cmd == "afk" then
		Player.SetForcedAfk(true)
	elseif cmd == "played" then
		IBCHAT_System("Time Played: " .. tostring(Player.GetTimePlayed()))
	elseif cmd == "tab" then
		IBCHAT_System("Chat tabs come in a later stage.")
	else
		return false
	end
	return true
end

local function IBCHAT_FindAddonSlash(cmd)
	for first, info in pairs(IBCHAT_SlashComs) do
		for _, s in ipairs(info.list) do
			if s == cmd then return info end
		end
	end
	return nil
end

function IBChat_OnSubmit(args)
	IBCHAT_Log("submit: " .. tostring(IBCHAT_INPUT:GetText()) .. " armed=" .. tostring(IBCHAT_SubmitArmed))
	if not IBCHAT_SubmitArmed then
		-- this is the Enter key that opened the chat, not a real send
		IBCHAT_Log("ignored submit right after opening")
		-- keep the keyboard on our input
		IBCHAT_TakeFocus()
		return
	end
	local text = IBCHAT_INPUT:GetText() or ""
	IBCHAT_LogSent(text)
	if IBCHAT_Trim(text) ~= "" then
		if string.sub(text, 1, 2) == "//" then
			-- "//" sends a message that starts with a single "/"
			IBCHAT_Send(string.sub(text, 2))
		elseif string.sub(text, 1, 1) == "/" then
			local cmd = string.match(text, "^/([^%s]+)")
			if cmd == nil then
				IBChat_CloseInput()
				return
			end
			cmd = string.lower(cmd)
			local rest = string.match(text, "^/[^%s]+%s+(.*)$") or ""
			local addon = IBCHAT_FindAddonSlash(cmd)
			if IBCHAT_CHANNEL_SLASH[cmd] or IBCHAT_WHISPER_SLASH[cmd] or IBCHAT_REPLY_SLASH[cmd] then
				-- "/z" without a message: switch channel
				if IBCHAT_CHANNEL_SLASH[cmd] then
					local ch = IBCHAT_CHANNEL_SLASH[cmd]
					if IBCHAT_CONNECTED[ch] then
						IBCHAT_ChangeChannel(ch)
						IBCHAT_System("Now typing in the " .. ch .. " channel.")
					else
						IBCHAT_System("You are not connected to the " .. ch .. " channel.")
					end
				elseif IBCHAT_REPLY_SLASH[cmd] and IBCHAT_Whispers[1] then
					IBCHAT_WhisperTo = IBCHAT_Whispers[1]
					IBCHAT_UpdateChannelTag()
				end
			elseif IBCHAT_StockSlash(cmd, rest) then
				-- handled above
			elseif addon ~= nil then
				-- slash command registered by another addon
				Component.PostMessage(addon.reply, addon.replytype, rest)
			else
				-- everything else (ignore list, comfort, server commands...)
				Game.SlashCommand(text)
			end
		else
			IBCHAT_Send(text)
		end
	end
	IBChat_CloseInput()
end

-- Other addons register slash commands with MY_SLASH_HANDLER (lib_Slash)
function IBChat_OnSlashHandler(args)
	if type(args) ~= "table" or type(args.slashlist) ~= "string" then return end
	local list = {}
	for m in string.gmatch(string.lower(args.slashlist), "[^,^%s^/]+") do
		table.insert(list, m)
	end
	if #list == 0 then return end
	if args.action == "register" then
		IBCHAT_SlashComs[list[1]] = { list = list, reply = args.reply, replytype = args.replytype, description = args.description }
	elseif args.action == "unregister" then
		IBCHAT_SlashComs[list[1]] = nil
	end
end

-- ------------------------------------------
-- Incoming messages
-- ------------------------------------------
function IBChat_OnChatMessage(args)
	if type(args) ~= "table" then return end
	local channel = args.channel or "whisper"
	channel = string.lower(channel)
	if IBCHAT_COLORS[channel] == nil then return end
	local author = args.author or ""
	if channel == "whisper" and author ~= "" then
		IBCHAT_LogWhisper(author)
	end

	-- loot lines: fill in the item name
	if (channel == "loot" or channel == "loot_others") and args.itemInfo ~= nil then
		local itemName = string.gsub(args.itemInfo.name or "", "%^Q", "")
		local qty = ""
		if args.quantity and (args.quantity > 1 or (args.itemInfo.flags and args.itemInfo.flags.resource)) then
			qty = " x" .. tostring(args.quantity)
		end
		local verb = args.rewardType and "Received: " or "Looted: "
		local who = ""
		if channel == "loot_others" and author ~= "" then who = author .. " " end
		IBCHAT_AddLine(channel, who .. verb .. itemName .. qty, IBCHAT_COLORS[channel],
			LIB_ITEMS.GetItemColor(args.itemInfo), itemName)
		return
	end

	local text = args.text or ""
	local tag = IBCHAT_TAGS[channel] or ""
	if author ~= "" then
		text = tag .. author .. ": " .. text
	else
		text = tag .. text
	end
	IBCHAT_AddLine(channel, text)
end

function IBChat_OnLootCollected(args)
	if type(args) ~= "table" then return end
	local itemInfo = Game.GetItemInfoByType(args.itemTypeId)
	if itemInfo == nil then return end
	local chan = "loot"
	if IBCHAT_Name ~= nil and args.lootedTo ~= nil and string.lower(args.lootedTo) ~= string.lower(IBCHAT_Name) then
		chan = "loot_others"
	end
	IBChat_OnChatMessage({ channel = chan, author = args.lootedTo, itemInfo = itemInfo,
		quantity = args.quantity, boosted = args.boosted, rewardType = args.rewardType })
end

function IBChat_OnEncounterReward(args)
	if type(args) ~= "table" or type(args.rewards) ~= "table" then return end
	for _, reward in ipairs(args.rewards) do
		reward.rewardType = true
		reward.lootedTo = IBCHAT_Name
		IBChat_OnLootCollected(reward)
	end
end

function IBChat_OnSystemMessage(args)
	if type(args) ~= "table" then return end
	if args.json then args = jsontotable(args.json) end
	local text = args.text
	if args.key then
		if type(args.replace) == "table" then
			text = Component.LookupText(args.key, unpack(args.replace))
		elseif args.replace then
			text = Component.LookupText(args.key, args.replace)
		elseif args.replace_key then
			text = Component.LookupText(args.key, Component.LookupText(args.replace_key))
		else
			text = Component.LookupText(args.key)
		end
	end
	IBCHAT_System(text)
end

function IBChat_OnJoinChannel(args)
	if type(args) == "table" and args.channel then
		IBCHAT_CONNECTED[string.lower(args.channel)] = true
	end
end

function IBChat_OnLeaveChannel(args)
	if type(args) == "table" and args.channel then
		local ch = string.lower(args.channel)
		IBCHAT_CONNECTED[ch] = false
		if IBCHAT_Channel == ch then IBCHAT_ChangeChannel("say") end
	end
end

-- Scroll keys bound to chat scroll (ON_CHAT_SCROLL)
function IBChat_OnChatScroll(args)
	if not IBCHAT_ShouldShow() or type(args) ~= "table" then return end
	if args.amount then
		IBCHAT_ScrollBy(args.amount)
	elseif args.op == "up" then
		IBCHAT_ScrollBy(-3)
	elseif args.op == "down" then
		IBCHAT_ScrollBy(3)
	elseif args.op == "top" then
		IBCHAT_ScrollBy(-10000)
	elseif args.op == "bottom" then
		IBCHAT_Scroll = 0
		IBCHAT_Layout()
	end
end

-- The Lobby, Garage, New You and Crafting screens borrow the stock chat.
-- While they do, we hide our chat so the stock chat works there as usual.
function IBChat_OnFosterRequest(args)
	if type(args) ~= "table" then return end
	local target = args.foster
	IBCHAT_Log("foster request target=" .. tostring(target))
	if target ~= nil and target ~= false and IBCHAT_HOLDER_PATH ~= nil and target == IBCHAT_HOLDER_PATH then
		-- our own request: the stock chat is off the screen, our chat stays visible
		return
	end
	if target ~= nil and target ~= false then
		-- Lobby / Garage / New You / Crafting borrowed the stock chat
		IBCHAT_ExternalFoster = true
		IBCHAT_StockHidden = false
		IBCHAT_Fostered = true
	else
		IBCHAT_ExternalFoster = false
		IBCHAT_Fostered = false
		-- the stock chat went back to its own frame: move it off the screen again
		IBCHAT_HideStockChat()
	end
	IBCHAT_ApplyVisibility()
end

function IBChat_OnPlusClick()
	IBCHAT_System("More chat tabs come in the next stage.")
end

-- ------------------------------------------
-- "Show chat" option (General -> Show / Hide Sections)
-- ------------------------------------------
function IBChat_OnOption(value)
	IBCHAT_Enabled = IBCHAT_IsOn(value)
	if IBCHAT_Loaded then
		IBCHAT_ApplyVisibility()
		InterfaceOptions.DisableFrameMobility(IBCHAT_FRAME, not IBCHAT_Enabled)
		if IBCHAT_Enabled then IBCHAT_HideStockChat() else IBCHAT_ShowStockChat() end
	end
end

-- ------------------------------------------
-- Startup and shared events (called from InfoBucket.lua)
-- ------------------------------------------
function IBChat_OnComponentLoad()
	IBCHAT_Loaded = true
	IBCHAT_FocusTimer = Callback2.Create()
	IBCHAT_FocusTimer:Bind(function() IBCHAT_OpenNow() end)
	IBCHAT_GuardTimer = Callback2.Create()
	IBCHAT_GuardTimer:Bind(function() IBCHAT_GuardFocus() end)
	IBCHAT_RelayoutTimer = Callback2.Create()
	IBCHAT_RelayoutTimer:Bind(function() IBCHAT_Layout() end)

	InterfaceOptions.AddMovableFrame({ frame = IBCHAT_FRAME, label = "InfoBucket Chat", scalable = true })
	IBCHAT_INPUTGROUP:Show(true)
	IBCHAT_JUMP:Show(false)
	-- make sure the tab labels are set (same text as in the XML)
	local tabAll = Component.GetWidget("IBChatTabAll")
	if tabAll ~= nil then tabAll:SetText("All") end
	local plus = Component.GetWidget("IBChatPlus")
	if plus ~= nil then plus:SetText("+") end
	IBCHAT_UpdateChannelTag()
	IBCHAT_ApplyVisibility()
	IBCHAT_HideStockChat()
	-- try again a moment later, in case the stock chat was not ready yet
	callback(IBCHAT_HideStockChat, nil, 1.0)
	IBCHAT_Log("component loaded")
	IBCHAT_System("InfoBucket Chat (Stage 1) loaded.")
end

function IBChat_OnPlayerReady()
	IBCHAT_Name = Player.GetInfo()
	local channels = Chat.GetChannelList()
	if type(channels) == "table" then
		for i = 1, #channels do
			IBCHAT_CONNECTED[string.lower(channels[i])] = true
		end
	end
	if Player.GetTeamId() then
		IBCHAT_ChangeChannel("team")
	end
end

-- args.loading_screen / args.show, same as the stock chat's MY_HUD_SHOW
function IBChat_OnHudShow(args)
	if type(args) ~= "table" then return end
	if args.loading_screen ~= nil then
		IBCHAT_HudShown = not args.loading_screen
	elseif args.show ~= nil and args.reticle_scope == nil then
		IBCHAT_HudShown = args.show
	end
	IBCHAT_ApplyVisibility()
end

function IBChat_OnTeamChanged()
	if IBCHAT_Typing then return end
	if Player.GetTeamId() then
		if IBCHAT_Channel == "zone" or IBCHAT_Channel == "say" then IBCHAT_ChangeChannel("team") end
	else
		if IBCHAT_Channel == "team" then IBCHAT_ChangeChannel("zone") end
	end
end
