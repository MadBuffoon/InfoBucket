-- ##########################################################################
-- InfoBucket Chat (standalone addon, runs next to the base game chat R5Chat)
--
-- Merged from the core chat (core R5Chat: InfobucketChat.lua + IBChatBetter.lua).
-- The base game chat R5Chat keeps running next to this addon (ignore list,
-- chat bubbles, 99% loading auto-reload). Its window is moved off screen
-- (see "Stock chat: move it off the screen") and kept there.
--
--   * Draws the chat window in the bottom-left corner, with tabs, undocked
--     tab windows, resize / move, fade and saved history.
--   * Enter, "/" and reply open its own input box.
--   * Shows chat, system and loot messages with the stock channel colours.
--   * Lets you type, switch channels with /z /s /y /sq /a /t /w /r,
--     send messages, and use slash commands such as /reloadui.
--   * The Lobby, Garage, New You and Crafting screens borrow this chat
--     window through MY_FOSTER_CHAT_TAB (see IBChat_OnFosterRequest).
-- ##########################################################################

require "lib/lib_Callback2"
require "lib/lib_InterfaceOptions"
require "lib/lib_Items"
require "lib/lib_Slash"
require "./IBChatBetter"
require "lib/lib_UserKeybinds"

-- ------------------------------------------
-- Widgets
-- ------------------------------------------
local IBCHAT_FRAME      = Component.GetFrame("IBChat")
local IBCHAT_LIST       = Component.GetWidget("IBChatList")
local IBCHAT_INPUTGROUP = Component.GetWidget("IBChatInputGroup")
local IBCHAT_CHANNEL    = Component.GetWidget("IBChatChannel")
local IBCHAT_INPUT      = Component.GetWidget("IBChatInput")
local IBCHAT_JUMP       = Component.GetWidget("IBChatJump")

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

-- Channel colours from Options > Interface > Chat > Channels ("Channel Color").
-- ChatOptions.lua stores them in IO_Settings.Channels[channel].Color (default
-- from the skin, or the colour the player picked). IBCHAT_COLORS above is the
-- fallback for channels without an option, or before ChatOptions.lua is ready.
function IBCHAT_NormColor(c)
	if type(c) == "table" then c = c.tint or c.rgb end
	if type(c) ~= "string" then return nil end
	c = string.gsub(c, "^#", "")
	if string.len(c) == 8 then c = string.sub(c, 3) end   -- drop alpha, if any
	if string.len(c) ~= 6 or string.find(c, "[^%x]") ~= nil then return nil end
	return "#" .. string.upper(c)
end
function IBCHAT_ChannelColor(channel)
	if channel == "local" then channel = "say" end
	if type(IO_Settings) == "table" and type(IO_Settings.Channels) == "table" then
		local ch = IO_Settings.Channels[channel]
		if type(ch) == "table" then
			local c = IBCHAT_NormColor(ch.Color)
			if c ~= nil then return c end
		end
	end
	return IBCHAT_COLORS[channel] or "#FFFFFF"
end
-- A channel colour changed in the options: redraw every chat line and the
-- input channel label with the new colours (called by ChatOptions.lua).
function IBChat_OnChannelColorChanged()
	if not IBCHAT_Loaded then return end
	if IBCHAT_History ~= nil then
		for _, r in ipairs(IBCHAT_History) do
			if r.color ~= nil then r.color = IBCHAT_ChannelColor(r.channel) end
		end
	end
	if IBCHAT_AllViews ~= nil then
		for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
	end
	if IBCHAT_CHANNEL ~= nil and IBCHAT_UpdateChannelTag ~= nil then IBCHAT_UpdateChannelTag() end
end

local IBCHAT_TAGS = {
	say = "[Local] ", yell = "[Yell] ", zone = "[Zone] ", squad = "[Squad] ",
	team = "[Team] ", army = "[Army] ", whisper = "[Whisper] ", reply = "[To] ",
	broadcast = "[Broadcast] ", lobby = "[Lobby] ", twitch = "[Twitch] ",
	radio = "[Radio] ",
}

-- Channel slash commands -> channel name (same short forms as stock chat)
local IBCHAT_CHANNEL_SLASH = {
	s = "squad", say = "say", ["local"] = "say",
	y = "yell", yell = "yell", shout = "yell",
	z = "zone", zone = "zone",
	sq = "squad", squad = "squad",
	t = "team", team = "team",
	a = "army", army = "army",
	l = "say", lobby = "lobby",
}
local IBCHAT_WHISPER_SLASH = { w = true, whisper = true, tell = true, send = true }
local IBCHAT_REPLY_SLASH   = { r = true, reply = true }

-- Channels we know are joined. Stock chat starts with say/yell always open.
local IBCHAT_CONNECTED = { say = true, yell = true, whisper = true, reply = true }

-- ------------------------------------------
-- State
-- ------------------------------------------
local IBCHAT_Enabled   = true
local IBCHAT_Loaded    = false   -- true after ON_COMPONENT_LOAD
local IBCHAT_HudShown  = true    -- false while the HUD is hidden (loading screen, menus)
local IBCHAT_Fostered  = false   -- true while the Lobby / Garage / New You / Crafting screen borrowed our chat
-- Standalone addon: stock chat parking (globals on purpose, see the 200 local limit)
IBCHAT_ShowStock = false          -- compare mode: base game chat window shown
IBCHAT_ParkAfterTyping = false    -- stock chat came back while typing
IBCHAT_StockParked = false        -- true while the stock chat is in our off-screen holder
IBCHAT_ExternalFoster = false     -- true while Lobby / Garage / etc. borrowed the stock chat
IBCHAT_FosterOurs = false         -- true while OUR chat window is moved into a screen's panel
IBCHAT_FosterSerial = 0
IBCHAT_HolderPath = nil
IBCHAT_RehidePending = false
IBCHAT_ParkStockChat = nil

-- A PanelFrame only gets the Esc key while it is "interactable". While the
-- Garage / New You / Crafting screen borrowed our chat and we are not typing,
-- keep our frame NOT interactable, even though that screen shows the mouse.
-- Otherwise our (now empty) frame takes Esc and the screen cannot close with Esc.
function IBCHAT_FosterBlocksEsc()
	return IBCHAT_Fostered and not IBCHAT_Typing
end
local IBCHAT_UpdateWedges        -- defined near the bottom; earlier functions must see it
local IBCHAT_OptTime = true       -- Chat settings, set near the bottom
local IBCHAT_OptUnread = false
local IBCHAT_Typing    = false   -- true while our input box is open
local IBCHAT_Name      = nil     -- our own character name

local IBCHAT_Channel   = "zone"  -- channel we type in
local IBCHAT_WhisperTo = nil     -- player name when whispering

local IBCHAT_SentHistory = {}    -- sent messages, [1] = newest
local IBCHAT_History   = {}      -- received messages (records), [1] = newest
local IBCHAT_HistIdx   = 0
local IBCHAT_Whispers  = {}      -- whisper partners, [1] = newest
local IBCHAT_WhisperIdx = 1

local IBCHAT_SlashComs = {}      -- slash commands registered by other addons (MY_SLASH_HANDLER)

local IBCHAT_RelayoutTimer = nil   -- lays the messages out again after a new one has wrapped
local IBCHAT_MessagesWaiting = false -- messages arrived while typing
local IBCHAT_CopyOpen = false
local IBCHAT_WaitingRecords = {}     -- those messages, for unread marks later
local IBCHAT_ClosedAt = nil         -- time when typing ended
local IBCHAT_ClosedSerial = -1      -- opening number that was closed
local IBCHAT_PendingText = nil   -- text to put in our input when it opens
local IBCHAT_OpenSerial = 0      -- counts how often the input was opened
local IBCHAT_SubmitArmed = true  -- false right after opening, until the opening key is released
local IBCHAT_SettingText = false -- true while we change the input text ourselves

-- functions defined at the end of this file
local IBCHAT_MainView, IBCHAT_Floats, IBCHAT_ViewLayout, IBCHAT_ViewScrollBy, IBCHAT_LayoutAllViews
local IBCHAT_RouteRecord, IBCHAT_TabsInit, IBCHAT_RefreshFloats
local IBCHAT_AllViews, IBCHAT_ViewRebuild, IBCHAT_UpdateTabBar
local IBCHAT_CloseRename          -- rename popup, defined later
local IBCHAT_UpdateClickOutside   -- click-outside catcher, defined later
local IBCHAT_RenameIsOpen         -- returns true while the rename popup is open
-- true while one of our own popup text boxes (Rename Tab / Copy Name) is open
function IBCHAT_TextBoxOpen()
	if IBCHAT_CopyOpen then return true end
	if IBCHAT_RenameIsOpen ~= nil and IBCHAT_RenameIsOpen() then return true end
	return false
end
local IBCHAT_DragOnModeChanged    -- drag / resize (defined at the end)
local IBCHAT_DragInit
local IBCHAT_ClosePlayerMenu   -- defined at the end
-- Global mouse cursor state, from the game event ON_INPUT_MODE_CHANGED (args.mode).
-- Component.GetInputMode() only tells whether THIS addon turned the cursor on
-- (e.g. the Rename Tab box), not whether Alt or the base game chat did.
local IBCHAT_GlobalCursor = false

-- ------------------------------------------
-- Small helpers
-- ------------------------------------------
local function IBCHAT_IsOn(v)
	return v == true or v == "true" or v == 1
end

local function IBCHAT_Trim(s)
	return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

-- Tab names are at most 16 characters (FA-120). Trims spaces, then cuts to 16.
IBCHAT_TABNAME = { maxLen = 16, maxWidth = 140 }   -- maxWidth: px per tab at Header Font Size 12
function IBCHAT_TABNAME.Clamp(name)
	name = IBCHAT_Trim(tostring(name or ""))
	if string.len(name) > IBCHAT_TABNAME.maxLen then
		name = IBCHAT_Trim(string.sub(name, 1, IBCHAT_TABNAME.maxLen))
	end
	if name == "" then name = "Tab" end
	return name
end

-- Should our chat window be on screen right now?
local function IBCHAT_ShouldShow()
	if IBCHAT_Fostered and IBCHAT_FosterOurs then return IBCHAT_Enabled end   -- borrowed by Lobby / Garage etc.: shown there
	return IBCHAT_Enabled and IBCHAT_HudShown and not IBCHAT_Fostered
end

-- ------------------------------------------
-- Channel tag in front of the input box
-- ------------------------------------------
-- Name of a channel as the player sees it ("say" is shown as "local")
function IBCHAT_ChannelLabel(ch)
	if ch == "say" then return "local" end
	return tostring(ch)
end

function IBCHAT_UpdateChannelTag()   -- global: also called when a channel colour changes
	local text, color
	if IBCHAT_WhisperTo ~= nil then
		text = "[Whisper -> " .. IBCHAT_WhisperTo .. "]"
		color = IBCHAT_ChannelColor("whisper")
	else
		local c = IBCHAT_Channel or "zone"
		local col = c
		if c == "say" then c = "local" end
		text = "[" .. string.upper(string.sub(c, 1, 1)) .. string.sub(c, 2) .. "]"
		color = IBCHAT_ChannelColor(col)
	end
	IBCHAT_CHANNEL:SetText(text)
	IBCHAT_CHANNEL:SetTextColor(color)
	-- typed text uses the same colour as the channel label (stock R5Chat does this with SetTextColor)
	IBCHAT_INPUT:SetTextColor(color or "#FFFFFF")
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
local IBCHAT_LINE_XML = "<Group dimensions='left:0; right:100%; top:100%; height:16' style='clip-children:true'>" ..
	"<Text name='text' dimensions='left:4; right:100%-4; top:0; height:400' " ..
	"style='font:" .. IBCHAT_FONT .. "; halign:left; valign:top; wrap:true; clip:false; drop-shadow:true'/>" ..
	"<FocusBox name='hit' dimensions='dock:fill'><Events><OnMouseUp bind='IBChat_OnLineClick'/><OnRightMouse bind='IBChat_OnLineRightClick'/><OnScroll bind='IBChat_OnLineScroll'/><OnMouseEnter bind='IBChat_OnLineMouseEnter'/><OnMouseLeave bind='IBChat_OnLineMouseLeave'/></Events></FocusBox>" ..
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
	return h + 2   -- small gap under each message (was 6, which left a big gap)
end

-- Lay out all message lists again (main window and undocked windows).
local IBCHAT_LayoutPending = false
local function IBCHAT_Layout()
	-- Moving / showing / hiding the message lines while our input is open can
	-- take the keyboard away from the text box. Wait until typing ends.
	if IBCHAT_Typing then
		IBCHAT_LayoutPending = true
		return
	end
	if IBCHAT_LayoutAllViews ~= nil then IBCHAT_LayoutAllViews() end
end

-- A new message arrived. Save it, then show it in every tab / window
-- whose channel filter lets it through.
-- True if this chat author is our own character (case-insensitive).
-- ON_CHAT_MESSAGE gives {channel, author, author_id, text}; there is no
-- "is_self" flag, so we compare the author with our own name.
-- Our own character name as a string. Player.GetInfo() can come back as a
-- table ({ name = ... }) in some clients; comparing that with the author
-- never matched, so our own messages marked other tabs as unread (gold).
function IBCHAT_NameString(v)
	if type(v) == "string" then return v end
	if type(v) == "table" and type(v.name) == "string" then return v.name end
	return nil
end

function IBCHAT_MyName()
	local me = IBCHAT_NameString(IBCHAT_Name)
	if (me == nil or me == "") and Player ~= nil and Player.GetInfo ~= nil then
		me = IBCHAT_NameString(Player.GetInfo())
		if me ~= nil then IBCHAT_Name = me end
	end
	return me
end

function IBCHAT_IsSelf(author)
	if type(author) ~= "string" or author == "" then return false end
	local me = IBCHAT_MyName()
	if type(me) ~= "string" or me == "" then return false end
	return string.lower(author) == string.lower(me)
end

IBCHAT_NextAuthor = nil   -- player name for the next line (set by IBChat_OnChatMessage)
-- Text shown for a message: with the [HH:MM] stamp unless timestamps are off.
function IBCHAT_RecordText(rec)
	local body = rec.body or rec.text or ""
	-- Item links "[Name #id]" / "[Name (585) #id]" are shown without the "#id".
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.ItemLinkDisplay ~= nil then
		body = IBCHAT_BETTER.ItemLinkDisplay(rec, body)
	end
	if IBCHAT_OptTime ~= false and type(rec.stamp) == "string" and rec.stamp ~= "" then
		local st = rec.stamp
		if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.FormatStamp ~= nil then
			st = IBCHAT_BETTER.FormatStamp(st, IBCHAT_BETTER.time24h, IBCHAT_BETTER.timeSec)
		end
		return "[" .. st .. "] " .. body
	end
	return body
end

-- Friend online / offline notices ("<Name> ONLINE" / "<Name> OFFLINE") come
-- from the base game Friends list (FriendsList.lua). It compares the new
-- status with its own cached friends list, and that cache is only refreshed
-- while the Friends list window is open, so when ARES-35 reports the same
-- status change twice the same notice is sent to chat twice. Show only the
-- first one: skip an identical notice for the same player within 5 seconds.
-- A different notice for that player (ONLINE after OFFLINE, or the other way
-- round) is always shown.
IBCHAT_STATUS_SEEN = {}
local function IBCHAT_RepeatStatusNotice(channel, text)
	if channel ~= "system" or type(text) ~= "string" then return false end
	local name, state = string.match(text, "^(.-) (ONLINE)$")
	if name == nil then name, state = string.match(text, "^(.-) (OFFLINE)$") end
	if name == nil or name == "" then return false end
	local now = nil
	if System ~= nil and System.GetClientTime ~= nil then
		now = tonumber(System.GetClientTime())   -- game clock in milliseconds
	end
	if now == nil then return false end
	local key = string.lower(name)
	local prev = IBCHAT_STATUS_SEEN[key]
	IBCHAT_STATUS_SEEN[key] = { state = state, t = now }
	if prev ~= nil and prev.state == state then
		local dt = now - prev.t
		if dt >= 0 and dt <= 5000 then return true end
	end
	return false
end

local function IBCHAT_AddLine(channel, text, color, itemColor, itemName, fromSelf)
	if not IBCHAT_Loaded then return end
	if IBCHAT_RepeatStatusNotice(channel, text) then return end
	-- full HH:MM:SS timestamp (formatted dynamically for 12h/24h and show-seconds)
	local stamp = System.GetDate("%H:%M:%S")
	if type(stamp) ~= "string" then stamp = "" end
	local rec = { channel = channel, body = text, stamp = stamp, color = color, itemColor = itemColor, itemName = itemName, fromSelf = fromSelf == true, author = IBCHAT_NextAuthor }
	rec.text = IBCHAT_RecordText(rec)
	IBCHAT_HIST.seq = (IBCHAT_HIST.seq or 0) + 1
	rec.seq = IBCHAT_HIST.seq
	table.insert(IBCHAT_History, 1, rec)
	IBCHAT_HIST.Trim()
	if IBCHAT_ScheduleHistorySave ~= nil then IBCHAT_ScheduleHistorySave() end
	if IBCHAT_RelayoutTimer ~= nil and not (IBCHAT_RelayoutTimer.Pending ~= nil and IBCHAT_RelayoutTimer:Pending()) then
		IBCHAT_RelayoutTimer:Schedule(0.05)
	end
	IBCHAT_RouteRecord(rec)
end

local function IBCHAT_System(text)
	if text == nil or text == "" then return end
	IBCHAT_AddLine("system", text, IBCHAT_ChannelColor("system"))
end

IBCHAT_LineViews = setmetatable({}, { __mode = "k" })

function IBCHAT_ViewOfLine(args)
	if type(args) ~= "table" or args.widget == nil then return IBCHAT_MainView end
	local v = IBCHAT_LineViews[args.widget]
	if v ~= nil then return v end
	-- Not found by the hit box itself: walk up to the message list it sits in,
	-- so the wheel over an undocked window scrolls that window, not the main one.
	local w = args.widget
	for _ = 1, 4 do
		if w == nil or w.GetParent == nil then break end
		w = w:GetParent()
		if w == nil then break end
		v = IBCHAT_LineViews[w]
		if v ~= nil then return v end
		for _, fv in ipairs(IBCHAT_AllViews()) do
			if fv ~= nil and fv.LIST == w then return fv end
		end
	end
	return IBCHAT_MainView
end

-- Which undocked window is the mouse over right now? (nil if none)
-- Used so the wheel over an undocked window always scrolls that window,
-- whichever widget under the mouse received the wheel event.
function IBCHAT_FloatUnderCursor()
	if Component.GetCursorPos == nil then return nil end
	local cx, cy = Component.GetCursorPos()
	if type(cx) ~= "number" or type(cy) ~= "number" then return nil end
	for i = 1, 4 do
		local view = IBCHAT_Floats[i]
		if view ~= nil and view.tab ~= nil and view.FRAME ~= nil then
			local a, b, c, d = view.FRAME:GetBounds()
			local x, y, w, h
			if type(a) == "table" then x, y, w, h = a.left, a.top, a.width, a.height else x, y, w, h = a, b, c, d end
			x, y, w, h = tonumber(x), tonumber(y), tonumber(w), tonumber(h)
			if x ~= nil and y ~= nil and w ~= nil and h ~= nil and cx >= x and cx <= x + w and cy >= y and cy <= y + h then
				return view, i
			end
		end
	end
	return nil
end

function IBCHAT_ScrollDbg(where, args, view)
	local amt = type(args) == "table" and tostring(args.amount) or tostring(args)
	local tag = "?"
	if type(args) == "table" and args.widget ~= nil and args.widget.GetTag ~= nil then tag = tostring(args.widget:GetTag()) end
	local which = "main"
	for i = 1, 4 do if IBCHAT_Floats[i] == view then which = "undocked " .. i end end
end

-- Click-to-focus scrolling: clicking an undocked window makes the mouse
-- wheel scroll that window; clicking the main window, or starting / ending
-- typing, puts the wheel back on the main window.
IBCHAT_ActiveScroll = nil   -- undocked view chosen by a click, or nil = main

function IBCHAT_SetScrollWindow(view, why)
	if view == IBCHAT_MainView then view = nil end
	if IBCHAT_ActiveScroll == view then return end
	IBCHAT_ActiveScroll = view
	local which = "main"
	for i = 1, 4 do if IBCHAT_Floats[i] ~= nil and IBCHAT_Floats[i] == view then which = "undocked " .. i end end
end

function IBCHAT_ScrollTarget(fallback)
	local v = IBCHAT_ActiveScroll
	if v ~= nil and v.tab ~= nil then return v end
	IBCHAT_ActiveScroll = nil
	return fallback
end

function IBChat_OnLineScroll(args)
	if not IBCHAT_Enabled then return end
	local view = IBCHAT_ScrollTarget(IBCHAT_FloatUnderCursor() or IBCHAT_ViewOfLine(args))
	IBCHAT_ScrollDbg("line", args, view)
	IBCHAT_ScrollView(view, IBCHAT_WheelAmount(args))
end

function IBChat_OnLineMouseEnter(args)
	if IBCHAT_FadeHover ~= nil then IBCHAT_FadeHover(IBCHAT_ViewOfLine(args), true) end
end

function IBChat_OnLineMouseLeave(args)
	if IBCHAT_FadeHover ~= nil then IBCHAT_FadeHover(IBCHAT_ViewOfLine(args), false) end
end

-- "v Latest": go back to the newest lines. While typing, the layout is
-- normally held back, so allow this layout like a mouse-wheel scroll.
function IBCHAT_JumpToBottom(view)
	if view == nil then return end
	view.scroll = 0
	if IBCHAT_FadeWake ~= nil then IBCHAT_FadeWake(view) end
	local was = IBCHAT_ScrollLayout
	IBCHAT_ScrollLayout = true
	IBCHAT_ViewLayout(view)
	IBCHAT_ScrollLayout = was
	if view.JUMP ~= nil then view.JUMP:Show(false) end
	if IBCHAT_RefocusAfterScroll ~= nil then IBCHAT_RefocusAfterScroll() end
end

function IBChat_OnJumpClick()
	IBCHAT_JumpToBottom(IBCHAT_MainView)
end

-- Mouse wheel over the chat, like a normal web page:
-- wheel up shows older lines (toward the top), wheel down shows newer lines
-- (toward the bottom). In game a positive amount is wheel down, so the sign
-- is flipped compared with the old code.
function IBCHAT_WheelAmount(args)
	local a = nil
	if type(args) == "table" and type(args.amount) == "number" then a = args.amount
	elseif type(args) == "number" then a = args end
	if a ~= nil and a < 0 then return 3 end
	return -3
end

function IBCHAT_ScrollView(view, lines)
	if view == nil then return end
	IBCHAT_ScrollLayout = true
	IBCHAT_ViewScrollBy(view, -lines)   -- ViewScrollBy: positive amount moves toward the bottom
	IBCHAT_ScrollLayout = false
	if IBCHAT_FadeWake ~= nil then IBCHAT_FadeWake(view) end
	IBCHAT_RefocusAfterScroll()
end

-- Forward declaration: IBCHAT_TakeFocus is a local defined further down, and a
-- local is only visible below its declaration. Without this line the call in
-- IBCHAT_RefocusAfterScroll looked for a global that does not exist.
local IBCHAT_TakeFocus

-- Scrolling moves message widgets, which can take the keyboard away while
-- typing. Give it back (same rules as auto-refocus), keeping the typed text.
function IBCHAT_RefocusAfterScroll()
	if not IBCHAT_Typing then return end
	if IBCHAT_HasInputFocus ~= nil and IBCHAT_HasInputFocus() then return end
	if IBCHAT_CanAutoRefocus ~= nil then
		local ok = IBCHAT_CanAutoRefocus()
		if not ok then return end
	end
	IBCHAT_TakeFocus()
end

function IBChat_OnMainListClick(args)
	IBCHAT_SetScrollWindow(nil, "click on main window")
end

function IBChat_OnFloatClick(args)
	local f = nil
	if type(args) == "table" and args.widget ~= nil and args.widget.GetTag ~= nil then f = tonumber(args.widget:GetTag()) end
	if f ~= nil and IBCHAT_Floats[f] ~= nil then IBCHAT_SetScrollWindow(IBCHAT_Floats[f], "click on undocked window") end
end

function IBChat_OnLineClick(args)
	local clickedLink = false
	if IBCHAT_LOC ~= nil then
		local L = IBCHAT_LOC.LineOf(args)
		local h = L ~= nil and IBCHAT_LOC.HitAt(L) or nil
		-- the line's own click box may sit on top of the coord box: if this line
		-- has exactly one coordinate, a click on the line goes there too
		-- (unless the line also has an item link: then the line opens the item card)
		if h == nil and L ~= nil and L.locHits ~= nil and #L.locHits == 1
			and not (L.itemLinks ~= nil and #L.itemLinks > 0) then h = L.locHits[1] end
		if h ~= nil and h.x ~= nil then IBCHAT_LOC.Go(h.x, h.y); clickedLink = true end
	end
	-- Item link: open the item card pop-up.
	if not clickedLink and IBCHAT_BETTER ~= nil and IBCHAT_BETTER.ItemLinkLineClick ~= nil then
		clickedLink = IBCHAT_BETTER.ItemLinkLineClick(args) == true
	end
	local view = nil
	if type(args) == "table" and args.widget ~= nil then
		view = IBCHAT_LineViews[args.widget]
		if view == nil then
			local w = args.widget
			for _ = 1, 3 do
				if w == nil or w.GetParent == nil then break end
				w = w:GetParent()
				if w == nil then break end
				view = IBCHAT_LineViews[w]
				if view ~= nil then break end
			end
		end
	end
	IBCHAT_SetScrollWindow(view or IBCHAT_FloatUnderCursor(), "click on message")
end

function IBChat_OnListScroll(args)
	if not IBCHAT_Enabled or IBCHAT_MainView == nil then return end
	local view = IBCHAT_ScrollTarget(IBCHAT_FloatUnderCursor() or IBCHAT_MainView)
	IBCHAT_ScrollDbg("main list", args, view)
	IBCHAT_ScrollView(view, IBCHAT_WheelAmount(args))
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
		if IBCHAT_Typing then IBChat_CloseInput(nil, "chat hidden") end
		IBCHAT_FRAME:Show(false)
	end
	-- undocked windows follow the main window
	IBCHAT_RefreshFloats()
end

-- ------------------------------------------
-- Opening and closing the input box
-- ------------------------------------------
local function IBCHAT_SetInputText(text)
	IBCHAT_SettingText = true
	IBCHAT_INPUT:SetText(text or "")
	IBCHAT_SettingText = false
end

IBCHAT_TakeFocus = function ()
	Component.SetInputMode("cursor")
	Component.SetTextInput(IBCHAT_INPUT)
	IBCHAT_INPUT:SetFocus()
end

-- Stock R5Chat.lua OnBeginChat: when it is fostered with inputLock=true it does
-- NOT open, but it still runs  Component.SetTextInput(INPUT_TEXT)  on its own
-- (off-screen) input. Whichever component handles Enter last wins, so the keys
-- can end up going to the hidden stock input, and our text box then loses focus.
-- Point the keys back at our text box shortly after Enter, BEFORE the player
-- types anything (only while our box is still empty, and never SetFocus again
-- while it already has focus, which would reset the box).
IBCHAT_ReclaimSerial = 0
function IBCHAT_ReclaimTextInput(serial)
	if serial ~= IBCHAT_ReclaimSerial or not IBCHAT_Typing then return end
	local typed = IBCHAT_INPUT ~= nil and IBCHAT_INPUT.GetText ~= nil and IBCHAT_INPUT:GetText() or ""
	if type(typed) == "string" and string.len(typed) > 0 then return end
	Component.SetTextInput(IBCHAT_INPUT)
	local had = IBCHAT_INPUT.HasFocus ~= nil and IBCHAT_INPUT:HasFocus()
	if not had then IBCHAT_INPUT:SetFocus() end
end
function IBCHAT_ScheduleReclaim()
	if IBCHAT_ShowStock then return end
	IBCHAT_ReclaimSerial = IBCHAT_ReclaimSerial + 1
	local serial = IBCHAT_ReclaimSerial
	callback(IBCHAT_ReclaimTextInput, serial, 0.05)
	callback(IBCHAT_ReclaimTextInput, serial, 0.25)
end

-- Enter / "/" / reply open only this input box, so nothing takes the keyboard
-- away from it and no delayed "reclaim" is needed.

local function IBCHAT_ShowWaitingMessages()
	if not IBCHAT_MessagesWaiting or IBCHAT_MainView == nil then return end
	IBCHAT_MessagesWaiting = false
	for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
	IBCHAT_UpdateTabBar()
	IBCHAT_FlushWaitingUnread()
end

-- set while typing if the game switched the input mode away from "cursor"
-- (Alt cursor off, a menu, the mouse wheel ...): then we do not take focus back
IBCHAT_LeftCursorWhileTyping = false

function IBChat_OnInputModeChanged(args)
	if IBCHAT_Typing and type(args) == "table" and args.mode ~= nil and args.mode ~= "cursor" then
		IBCHAT_LeftCursorWhileTyping = true
	end
	-- global cursor state (same test Ares35Comfort uses: anything but "game")
	if type(args) == "table" and args.mode ~= nil then
		IBCHAT_GlobalCursor = (args.mode ~= "game")
	end
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil then
		local interact = IBCHAT_Typing or IBCHAT_GlobalCursor or (IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor())
		if IBCHAT_FosterBlocksEsc() then interact = false end
		IBCHAT_FRAME:SetInteractable(interact and true or false)
	end
	local m = type(args) == "table" and args.mode or Component.GetInputMode()
	if m ~= "cursor" then IBCHAT_ShowWaitingMessages() end
	if IBCHAT_DragOnModeChanged ~= nil then IBCHAT_DragOnModeChanged() end
end

local function IBCHAT_Now()
	-- System.GetClientTime() is the game clock in MILLISECONDS. In ARES-35 it
	-- comes back as a userdata, so convert it with tonumber before doing maths.
	if System ~= nil and System.GetClientTime ~= nil then
		return tonumber(System.GetClientTime())
	end
	return nil
end

local function IBCHAT_OpenNow()
	if not IBCHAT_ShouldShow() then return end
	if IBCHAT_Typing then return end   -- already open: never reset the typed text
	IBCHAT_Typing = true
	IBCHAT_UpdateClickOutside()
	if IBCHAT_FadeWakeAll ~= nil then IBCHAT_FadeWakeAll() end
	-- Ignore a submit that comes from the same Enter press that opened chat.
	IBCHAT_OpenSerial = IBCHAT_OpenSerial + 1
	IBCHAT_SubmitArmed = false
	local serial = IBCHAT_OpenSerial
	callback(function()
		if serial == IBCHAT_OpenSerial then IBCHAT_SubmitArmed = true end
	end, nil, 0.3)
	IBCHAT_INPUTGROUP:Show(true)
	if IBCHAT_Fostered then IBCHAT_UpdateFosterChrome() end
	IBCHAT_INPUT:Show(true)   -- text box only exists on screen while typing
	-- Like the stock chat's EnterChatMode: make the chat frame interactable.
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil then IBCHAT_FRAME:SetInteractable(true) end
	IBCHAT_HistIdx = 0
	IBCHAT_UpdateChannelTag()
	IBCHAT_SetInputText(IBCHAT_PendingText or "")
	IBCHAT_PendingText = nil
	-- Show the corner resize wedges BEFORE the text box gets the keyboard.
	-- While typing the wedges are never touched, so they have to be shown now,
	-- otherwise they stay hidden for the whole time the input is open.
	if IBCHAT_ShowWedgesForTyping ~= nil then IBCHAT_ShowWedgesForTyping() end
	IBCHAT_TakeFocus()
	IBCHAT_LeftCursorWhileTyping = false
	if IBCHAT_MainView ~= nil then IBCHAT_MainView.scroll = 0 end
	IBCHAT_Layout()
end

-- Stop typing. FIRST switch off typing and cancel every timer that could
-- give the keyboard back to our input (the focus guard and the delayed open
-- after Enter). Only then give the keyboard back to the game, so
-- ON_INPUT_MODE_CHANGED cannot pull focus back.
-- cancelPending = true also cancels a chat that is about to open (used by
-- waypoint clicks). Otherwise a call while the input is closed does nothing.
function IBChat_CloseInput(cancelPending, reason)
	if IBCHAT_SetScrollWindow ~= nil then IBCHAT_SetScrollWindow(nil, "typing closed") end
	local wasTyping = IBCHAT_Typing
	if not wasTyping and not cancelPending then return end
	IBCHAT_Typing = false
	IBCHAT_PendingText = nil
	IBCHAT_OpenSerial = IBCHAT_OpenSerial + 1   -- cancels the "ignore submit" callback too
	if wasTyping then IBCHAT_ClosedSerial = IBCHAT_OpenSerial - 1 end
	IBCHAT_UpdateClickOutside()   -- hides the click-outside catcher
	if not wasTyping then return end   -- only cancelled a pending open
	IBCHAT_ClosedAt = IBCHAT_Now()
	if IBCHAT_ParkAfterTyping then
		IBCHAT_ParkAfterTyping = false
		if IBCHAT_ParkStockChat ~= nil then IBCHAT_ParkStockChat() end
	end
	if IBCHAT_MessagesWaiting then
		IBCHAT_MessagesWaiting = false
		for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
		IBCHAT_UpdateTabBar()
		IBCHAT_FlushWaitingUnread()
	end
	IBCHAT_SetInputText("")
	if IBCHAT_INPUT.HasFocus == nil or IBCHAT_INPUT:HasFocus() then IBCHAT_INPUT:ReleaseFocus() end
	Component.SetTextInput(nil)
	IBCHAT_INPUT:Show(false)   -- hide again so it cannot take focus by itself
	-- Like the stock chat's LeaveChatMode: not interactable any more.
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil then
		local cursorKey = IBCHAT_CORE ~= nil and IBCHAT_CORE.CursorKeyHeld ~= nil and IBCHAT_CORE.CursorKeyHeld()
		local keep = cursorKey or (IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor())
		IBCHAT_FRAME:SetInteractable(keep and true or false)
	end
	if IBCHAT_LayoutPending then
		IBCHAT_LayoutPending = false
		IBCHAT_Layout()
	end
	if IBCHAT_UpdateWedges ~= nil then IBCHAT_UpdateWedges() end   -- corners held back while typing
	if IBCHAT_Fostered then IBCHAT_UpdateFosterChrome() end
	if IBCHAT_TabBarPending then
		IBCHAT_TabBarPending = false
		IBCHAT_UpdateTabBar()
	end
	-- always release InfoBucket's own cursor lock (same as stock LeaveChatMode),
	-- unless a right-click menu or popup is open: it needs the cursor to stay on.
	if (IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor()) or IBCHAT_CursorHeldForMenu then
		IBCHAT_CursorHeldForMenu = true
	else
		Component.SetInputMode(nil)
	end
	-- the window stays clickable so the input bar and mouse wheel work
end

-- args = {command = true} for "/", {reply = true}, {text = "..."} or {}
function IBChat_OnBeginChat(args)
	if IBCHAT_SetScrollWindow ~= nil then IBCHAT_SetScrollWindow(nil, "typing started") end
	-- Enter / "/" / reply ("r"). While the base game chat window is shown
	-- (compare mode) the base game chat opens its own input, so we stay closed
	-- and never show two input boxes. Otherwise the base game chat is parked
	-- with inputLock and ignores these keys, so we open our own input bar.
	if IBCHAT_ShowStock then return end
	if not IBCHAT_ShouldShow() then return end
	if type(args) ~= "table" then args = {} end
	local text = ""
	if args.command then
		text = "/"
	elseif args.reply then
		if #IBCHAT_Whispers == 0 then return end
		text = "/r "
	elseif type(args.text) == "string" then
		text = args.text
	end
	if IBCHAT_Typing then
		if text ~= "" then IBCHAT_SetInputText(text) end
		IBCHAT_TakeFocus()
		IBCHAT_ScheduleReclaim()
		return
	end
	IBCHAT_PendingText = text
	IBCHAT_OpenNow()
	IBCHAT_ScheduleReclaim()
	-- "/r " or "/tell name " given by the key / menu: apply the channel switch now
	if IBCHAT_Typing and text ~= "" and text ~= "/" then IBChat_OnTextChange({}) end
end

IBCHAT_OpenWhisperTo = function (name)
	if name == nil or name == "" or not IBCHAT_ShouldShow() then return end
	if not IBCHAT_Typing then
		IBCHAT_PendingText = ""
		IBCHAT_OpenNow()
	end
	IBCHAT_WhisperTo = name
	IBCHAT_UpdateChannelTag()
	IBCHAT_SetInputText("")
	IBCHAT_TakeFocus()
end

-- Clicking the input bar opens chat
function IBChat_OnInputBarClick()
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
	if IBCHAT_SettingText or not IBCHAT_Typing then return end
	IBCHAT_TABCYCLE.StripTabs()   -- no literal tab characters in chat text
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
			IBCHAT_System("You are not connected to the " .. IBCHAT_ChannelLabel(ch) .. " channel.")
		end
		IBCHAT_SetInputText(string.sub(text, cut + 1))
	end
end


-- Tab while typing: switch to the next channel you can type in.
-- Order: Zone, Local, Yell, Squad, Team, Army, Lobby (only channels you are
-- connected to, so Squad/Army/Lobby are skipped when you are not in them).
-- While whispering, Tab leaves the whisper and goes to the next channel
-- after the one you were typing in before. Typed text and keyboard focus
-- are not touched.
IBCHAT_TABCYCLE = { order = { "zone", "say", "yell", "squad", "team", "army", "lobby" } }
function IBCHAT_TABCYCLE.Next()
	local order = IBCHAT_TABCYCLE.order
	local list = {}
	for _, ch in ipairs(order) do
		if IBCHAT_CONNECTED[ch] then table.insert(list, ch) end
	end
	if #list == 0 then return nil end
	local pos = nil
	for i, ch in ipairs(list) do
		if ch == IBCHAT_Channel then pos = i end
	end
	if pos == nil then return list[1] end
	return list[(pos % #list) + 1]
end

-- Tab can also type a literal tab character into the text box. Remove any
-- tab characters from the input, keeping the rest of the typed text.
function IBCHAT_TABCYCLE.StripTabs()
	if IBCHAT_INPUT == nil then return end
	local text = IBCHAT_INPUT:GetText()
	if type(text) ~= "string" or string.find(text, "\t", 1, true) == nil then return end
	IBCHAT_SetInputText((string.gsub(text, "\t", "")))
end

-- The tab character may be inserted just before or just after OnTab, so also
-- check again shortly after Tab was pressed.
function IBCHAT_TABCYCLE.StripTabsSoon()
	IBCHAT_TABCYCLE.StripTabs()
	if callback ~= nil then
		callback(IBCHAT_TABCYCLE.StripTabs, nil, 0.01)
		callback(IBCHAT_TABCYCLE.StripTabs, nil, 0.1)
	end
end

-- Tab (TextInput OnTab event): switch to the next channel to type in.
-- (Stock chat used Tab to cycle whisper partners while whispering.)
function IBChat_OnTabKey(args)
	IBCHAT_TABCYCLE.StripTabsSoon()
	if not IBCHAT_Typing then return end
	local ch = IBCHAT_TABCYCLE.Next()
	if ch ~= nil then IBCHAT_ChangeChannel(ch) end   -- also leaves a whisper
end

-- Up / Down: previous sent messages
function IBChat_OnUpArrow()
	if IBCHAT_HistIdx < #IBCHAT_SentHistory then IBCHAT_HistIdx = IBCHAT_HistIdx + 1 end
	if IBCHAT_HistIdx > 0 then IBCHAT_SetInputText(IBCHAT_SentHistory[IBCHAT_HistIdx]) end
end

function IBChat_OnDownArrow()
	if IBCHAT_HistIdx > 0 then IBCHAT_HistIdx = IBCHAT_HistIdx - 1 end
	if IBCHAT_HistIdx > 0 then
		IBCHAT_SetInputText(IBCHAT_SentHistory[IBCHAT_HistIdx])
	else
		IBCHAT_SetInputText("")
	end
end

-- Click on the input bar while the text box is hidden: open our input.
function IBChat_OnInputBarClick()
	if IBCHAT_Typing or not IBCHAT_ShouldShow() then return end
	IBCHAT_PendingText = ""
	IBCHAT_OpenNow()
end

-- Focus loss while typing:
-- The game can take the keyboard away from the text box by itself while
-- typing (for example while nearby mobs stream in). The lost-focus check
-- gives the keyboard back to the text box instead of closing it
-- (auto-refocus), so chat never drops focus at random while typing. Typing is
-- closed with Enter, by clicking outside the chat, by clicking a waypoint
-- link, or when chat is hidden or borrowed.
-- The delayed layout passes (SettleLayout / BoundsRelayoutTick) do not move
-- message lines while typing, so they cannot take the keyboard away.

-- Auto-refocus: the game sometimes takes the keyboard away from our text box
-- while typing (focus lost, input mode stays "cursor"). Give it back, unless
-- typing was closed on purpose (Enter / click outside / menu), a popup is open, or the
-- game switched the input mode away from cursor.
-- The typed text is not touched: SetFocus is only called when the box has no focus.
function IBCHAT_CanAutoRefocus()
	if not IBCHAT_Typing then return false, "not typing" end
	if IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor() then return false, "menu or popup open" end
	if IBCHAT_TextBoxOpen ~= nil and IBCHAT_TextBoxOpen() then return false, "text box popup open" end
	if IBCHAT_LeftCursorWhileTyping then return false, "input mode left cursor" end
	if Component.GetInputMode() ~= "cursor" then return false, "input mode " .. tostring(Component.GetInputMode()) end
	return true, ""
end

function IBCHAT_HasInputFocus()
	return IBCHAT_INPUT.HasFocus ~= nil and IBCHAT_INPUT:HasFocus()
end

function IBCHAT_CheckFocusAfterLost(serial)
	if serial ~= nil and serial ~= IBCHAT_LostFocusSerial then return end
	if not IBCHAT_Typing then return end   -- Enter / click outside / menu already closed it
	if IBCHAT_HasInputFocus() then return end
	local ok, why = IBCHAT_CanAutoRefocus()
	if not ok then
		return
	end
	-- Auto-refocus: the text box lost the keyboard while typing and did not
	-- get it back, so give it back.
	IBCHAT_TakeFocus()
	-- fallback: try once more a little later if it still has no focus
	callback(function()
		if serial ~= nil and serial ~= IBCHAT_LostFocusSerial then return end
		if not IBCHAT_Typing or IBCHAT_HasInputFocus() then return end
		local ok2, why2 = IBCHAT_CanAutoRefocus()
		if not ok2 then
			return
		end
		IBCHAT_TakeFocus()
	end, nil, 0.15)
end
IBCHAT_LostFocusSerial = 0

function IBChat_OnGotFocus()
	-- The text box is hidden while idle. If it still gets focus then, it was
	-- not the player: give the focus and the mouse back.
	if not IBCHAT_Typing and IBCHAT_INPUT.IsShown ~= nil and not IBCHAT_INPUT:IsShown() then
		IBCHAT_INPUT:ReleaseFocus()
		return
	end
	-- Right after typing closed the game can give our input focus again for a moment.
	-- Do not start typing again for that same opening.
	if not IBCHAT_Typing and IBCHAT_ClosedSerial >= 0 and IBCHAT_ClosedSerial + 1 == IBCHAT_OpenSerial then
		if IBCHAT_INPUT.HasFocus == nil or IBCHAT_INPUT:HasFocus() then IBCHAT_INPUT:ReleaseFocus() end
		return
	end
	-- clicked straight into our input box
	if not IBCHAT_Typing and IBCHAT_ShouldShow() then
		IBCHAT_Typing = true
		IBCHAT_UpdateClickOutside()
	if IBCHAT_FadeWakeAll ~= nil then IBCHAT_FadeWakeAll() end
		IBCHAT_SubmitArmed = true
		IBCHAT_HistIdx = 0
		Component.SetInputMode("cursor")
		Component.SetTextInput(IBCHAT_INPUT)
	end
end

function IBChat_OnLostFocus()
	if IBCHAT_Typing then
		-- Give the keyboard back shortly after (auto-refocus) if the text box
		-- still has no keyboard then and typing is still open in cursor mode.
		-- This covers the game taking focus away by itself, so chat never
		-- drops focus at random while typing.
		IBCHAT_LostFocusSerial = IBCHAT_LostFocusSerial + 1
		callback(IBCHAT_CheckFocusAfterLost, IBCHAT_LostFocusSerial, 0.05)
	end
end

-- ------------------------------------------
-- Sending
-- ------------------------------------------
local function IBCHAT_LogSent(text)
	if text == nil or text == "" then return end
	for i = #IBCHAT_SentHistory, 1, -1 do
		if IBCHAT_SentHistory[i] == text then table.remove(IBCHAT_SentHistory, i) end
	end
	table.insert(IBCHAT_SentHistory, 1, text)
	if #IBCHAT_SentHistory > IBCHAT_MAX_HISTORY then table.remove(IBCHAT_SentHistory) end
end

local function IBCHAT_Send(text)
	if IBCHAT_WhisperTo ~= nil then
		-- the game does not echo our own whispers, so show it ourselves
		-- (the Chat.SendWhisperText hook does it when installed)
		if not IBCHAT_WhisperHooked then
			IBCHAT_AddLine("reply", "[To " .. IBCHAT_WhisperTo .. "] " .. text, IBCHAT_ChannelColor("reply"), nil, nil, true)
		end
		Chat.SendWhisperText(IBCHAT_WhisperTo, text)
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
	elseif cmd == "afk" and IBCHAT_RunStockSlash == nil then
		Player.SetForcedAfk(true)
	elseif cmd == "played" then
		IBCHAT_System("Time Played: " .. tostring(Player.GetTimePlayed()))
	elseif cmd == "afk" and rest ~= nil and IBCHAT_Trim(rest) ~= "" then
		IBCHAT_AFKMessage = IBCHAT_Trim(rest)
		Player.SetForcedAfk(true)
	elseif cmd == "help" then
		IBCHAT_ShowSlashHelp()
	elseif cmd == "anon" and Chat ~= nil and Chat.ToggleAnon ~= nil then
		Chat.ToggleAnon()
	elseif cmd == "lfg" and Chat ~= nil and Chat.ToggleLFG ~= nil then
		Chat.ToggleLFG(rest)
	elseif cmd == "leavezone" and Game ~= nil and Game.ReturnToPvE ~= nil then
		Game.ReturnToPvE()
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

-- ------------------------------------------
-- Location sharing: /loc and ;loc, and clickable (x, y) coordinates
-- ------------------------------------------
IBCHAT_LOC = { boxes = setmetatable({}, { __mode = "k" }), lines = setmetatable({}, { __mode = "k" }), color = "#66CCFF", pattern = "%(%s*%-?%d+%s*,%s*%-?%d+%s*%)" }

-- Same rounding as the World Map: math.floor(v + 0.5)
function IBCHAT_LOC.Text()
	local p = nil
	if Player ~= nil and Player.GetPosition ~= nil then p = Player.GetPosition() end
	if type(p) ~= "table" or type(p.x) ~= "number" or type(p.y) ~= "number" then return nil end
	return string.format("(%d, %d)", math.floor(p.x + 0.5), math.floor(p.y + 0.5))
end

-- Nearest SIN tower or watchtower name using the same world-object API as stock ow_OutpostState.
function IBCHAT_LOC.NearestTowerName(p)
	if type(p) ~= "table" or type(p.x) ~= "number" or type(p.y) ~= "number" then return nil end
	if Game == nil or Game.GetWorldObjectList == nil or Game.GetWorldObjectInfo == nil then return nil end
	local list = Game.GetWorldObjectList()
	if type(list) ~= "table" then return nil end
	local bestName, bestD2 = nil, nil
	for i = 1, #list do
		local info = Game.GetWorldObjectInfo(list[i])
		if type(info) == "table" and info.type == "outpost"
			and (info.outpost_type == "SIN_TOWER" or info.outpost_type == "WATCHTOWER")
			and type(info.name) == "string" and info.name ~= ""
			and type(info.position) == "table"
			and type(info.position.x) == "number" and type(info.position.y) == "number" then
			local dx = info.position.x - p.x
			local dy = info.position.y - p.y
			local d2 = dx * dx + dy * dy
			if bestD2 == nil or d2 < bestD2 then
				bestD2 = d2
				bestName = info.name
			end
		end
	end
	return bestName
end

-- "(-620, -664) near Copacabana" (falls back to "(-620, -664)" if no tower is found in this zone)
function IBCHAT_LOC.TextNear()
	local p = nil
	if Player ~= nil and Player.GetPosition ~= nil then p = Player.GetPosition() end
	if type(p) ~= "table" or type(p.x) ~= "number" or type(p.y) ~= "number" then return nil end
	local coords = string.format("(%d, %d)", math.floor(p.x + 0.5), math.floor(p.y + 0.5))
	local name = IBCHAT_LOC.NearestTowerName(p)
	if name ~= nil and name ~= "" then
		return coords .. " near " .. name
	end
	return coords
end

-- "/loc" or "/LOC thumper here" -> "(-620, -664)" / "(-620, -664) thumper here"
-- "/locn" -> "(-620, -664) near <nearest SIN/watchtower>"
-- ";loc" / ";locn" anywhere (any case, more than once) -> coordinates / coordinates near tower
-- Options > Interface > Chat > Commands > Location lets the player change the two
-- command words. Blank turns that command off.
IBCHAT_LOC.coordsWord = "loc"    -- "Coords Command": posts (x, y)
IBCHAT_LOC.nearWord = "locn"     -- "Near Tower Command": posts (x, y) near <tower>

-- Clean a saved command word: trim spaces, drop leading "/" or ";" (so "loc",
-- "/loc" and ";loc" all mean the same), lower case. Blank = off.
-- A saved true/false comes from the short time this option was a checkbox.
function IBCHAT_LOC.CleanWord(v, default)
	if v == true or v == "true" then return default end
	if v == false or v == "false" then return "" end
	if type(v) ~= "string" then return default end
	v = string.gsub(v, "^%s+", "")
	v = string.gsub(v, "%s+$", "")
	v = string.gsub(v, "^[/%;]+", "")
	v = string.gsub(v, "^%s+", "")
	return string.lower(v)
end

-- Plain (no pattern) case-insensitive search from byte position `init`.
function IBCHAT_LOC.FindPlain(text, needle, init)
	return string.find(string.lower(text), string.lower(needle), init, true)
end

-- Is `short` the start of `long`, and is `long` longer?
local function IBCHAT_LOC_IsPrefixOf(short, long)
	if short == "" or long == "" then return false end
	if string.len(long) <= string.len(short) then return false end
	return string.sub(long, 1, string.len(short)) == short
end

-- Replace every ";<word>" (any case) in `text` with `replacement`.
-- protect = the other command's word when it starts with this word (e.g. word
-- "loc", other "locn"): ";locn" is then left alone, even if that command is off.
function IBCHAT_LOC.ReplaceTag(text, word, replacement, protect)
	if word == "" or replacement == nil then return text end
	local needle = ";" .. word
	if IBCHAT_LOC.FindPlain(text, needle, 1) == nil then return text end
	local guard = nil
	if protect ~= nil and IBCHAT_LOC_IsPrefixOf(word, protect) then guard = ";" .. protect end
	local out, pos = {}, 1
	while true do
		local s, e = IBCHAT_LOC.FindPlain(text, needle, pos)
		if s == nil then break end
		local guarded = guard ~= nil and IBCHAT_LOC.FindPlain(text, guard, s) == s
		if guarded then
			table.insert(out, string.sub(text, pos, e))
		else
			table.insert(out, string.sub(text, pos, s - 1))
			table.insert(out, replacement)
		end
		pos = e + 1
	end
	table.insert(out, string.sub(text, pos))
	return table.concat(out)
end

-- If `text` starts with "/<word>" (alone or followed by a space), return the
-- text after it. Otherwise return nil.
local function IBCHAT_LOC_SlashRest(text, word)
	if word == "" then return nil end
	local cmd = "/" .. word
	if string.lower(string.sub(text, 1, string.len(cmd))) ~= cmd then return nil end
	local rest = string.sub(text, string.len(cmd) + 1)
	if rest == "" or string.match(rest, "^%s") ~= nil then return rest end
	return nil
end

-- The two commands, longest word first, so a longer word is always tried
-- before a shorter word that starts the same way.
local function IBCHAT_LOC_Order()
	local coords = { word = IBCHAT_LOC.coordsWord or "", near = false, default = "loc" }
	local near = { word = IBCHAT_LOC.nearWord or "", near = true, default = "locn" }
	-- a command that is off still protects its default word if nothing replaced it
	coords.reserve = coords.word ~= "" and coords.word or coords.default
	near.reserve = near.word ~= "" and near.word or near.default
	if string.len(near.word) > string.len(coords.word) then return { near, coords } end
	return { coords, near }
end

-- "/<word>" at start of message, and ";<word>" anywhere in message.
function IBCHAT_LOC.Expand(text)
	if type(text) ~= "string" then return text end
	local order = IBCHAT_LOC_Order()
	if string.sub(text, 1, 1) == "/" then
		for _, c in ipairs(order) do
			local rest = IBCHAT_LOC_SlashRest(text, c.word)
			if rest ~= nil then
				local loc = c.near and IBCHAT_LOC.TextNear() or IBCHAT_LOC.Text()
				if loc == nil then return text end
				return loc .. rest
			end
		end
		-- a slash command that is one of our words but switched off: leave it alone
	end
	for _, c in ipairs(order) do
		local other = (c == order[1]) and order[2] or order[1]
		local replacement = c.near and IBCHAT_LOC.TextNear() or IBCHAT_LOC.Text()
		text = IBCHAT_LOC.ReplaceTag(text, c.word, replacement, other.reserve)
	end
	return text
end

-- All "(x, y)" in a line: { {s=, e=, x=, y=}, ... } (s/e are byte positions, 1-based)
function IBCHAT_LOC.Find(text)
	local out = {}
	if type(text) ~= "string" or string.find(text, "(", 1, true) == nil then return out end
	local pos = 1
	while true do
		local s, e = string.find(text, IBCHAT_LOC.pattern, pos)
		if s == nil then break end
		local x, y = string.match(string.sub(text, s, e), "%(%s*(%-?%d+)%s*,%s*(%-?%d+)%s*%)")
		table.insert(out, { s = s, e = e, x = tonumber(x), y = tonumber(y) })
		pos = e + 1
	end
	return out
end

function IBCHAT_LOC.Width(TEXT, str)
	if str == nil or str == "" then return 0 end
	local d = TEXT:GetTextDims(str, false)
	if type(d) == "table" and type(d.width) == "number" then return d.width end
	return string.len(str) * 6
end

-- Lay the text out the way the widget wraps it (at spaces) and remember where
-- each coordinate sits: row, left and right edge in pixels inside the text box.
function IBCHAT_LOC.Place(L)
	local text = L.locText
	local hits = IBCHAT_LOC.Find(text)
	L.locHits = hits
	if #hits == 0 then return hits end
	local bounds = L.TEXT:GetBounds()
	local W = bounds and tonumber(bounds.width) or 0
	if W <= 0 then W = 400 end
	-- split into words, keeping the spaces
	local pieces = {}
	for piece in string.gmatch(text, "%S+%s*") do table.insert(pieces, piece) end
	local lead = string.match(text, "^%s*") or ""
	local row, x, bytePos = 0, IBCHAT_LOC.Width(L.TEXT, lead), string.len(lead)
	local chars = {}   -- byte position -> { row, x }
	for _, piece in ipairs(pieces) do
		local word = string.match(piece, "^%S+")
		local ww = IBCHAT_LOC.Width(L.TEXT, word)
		if x > 0 and x + ww > W then row = row + 1; x = 0 end
		-- place each byte of the piece
		local plen = string.len(piece)
		for k = 1, plen do
			chars[bytePos + k] = { row = row, x = x + IBCHAT_LOC.Width(L.TEXT, string.sub(piece, 1, k - 1)) }
		end
		x = x + IBCHAT_LOC.Width(L.TEXT, piece)
		if x > W then
			-- trailing spaces past the edge: next word starts a new row anyway
		end
		bytePos = bytePos + plen
	end
	for _, h in ipairs(hits) do
		local a = chars[h.s]
		local b = chars[h.e]
		if a ~= nil and b ~= nil then
			h.row = a.row
			h.x1 = a.x
			h.x2 = b.x + IBCHAT_LOC.Width(L.TEXT, string.sub(text, h.e, h.e))
			h.row2 = b.row
		end
	end
	return hits
end

-- Colour the coordinates and draw a thin line under each one.
function IBCHAT_LOC.Decorate(L)
	if L == nil or L.TEXT == nil then return end
	local text = L.TEXT:GetText()
	if L.locText ~= text then
		L.locText = text
		L.locPlaced = nil
	end
	local hits = IBCHAT_LOC.Find(text)
	if #hits == 0 then
		if L.locBars ~= nil then for _, bar in ipairs(L.locBars) do bar:Show(false) end end
		L.locHits = hits
		return
	end
	for _, h in ipairs(hits) do
		L.TEXT:SetTextColor(IBCHAT_LOC.color, nil, h.s - 1, h.e)
	end
	IBCHAT_LOC.Place(L)
	L.locBars = L.locBars or {}
	local lh = L.lh or IBCHAT_LineHeight(L)
	local used = 0
	for _, h in ipairs(L.locHits) do
		if h.row ~= nil and h.row == h.row2 and h.x2 > h.x1 then
			used = used + 1
			local bar = L.locBars[used]
			if bar == nil then
				-- a click box right over the coordinates: it gets the click itself,
				-- so no guessing where the mouse is. The bar inside it is the underline.
				bar = Component.CreateWidget("<FocusBox dimensions='left:0; top:0; width:1; height:1'><Events>" ..
					"<OnMouseUp bind='IBChat_OnLocClick'/><OnScroll bind='IBChat_OnLineScroll'/>" ..
					"<OnRightMouse bind='IBChat_OnLocRightClick'/></Events>" ..
					"<StillArt name='bar' dimensions='left:0; right:100%; bottom:100%; height:1' style='texture:colors; region:white'/></FocusBox>", L.GROUP)
				L.locBars[used] = bar
				-- bind the clicks in Lua as well as in the XML above
				if bar ~= nil and bar.BindEvent ~= nil then
					bar:BindEvent("OnMouseUp", "IBChat_OnLocClick")
					bar:BindEvent("OnScroll", "IBChat_OnLineScroll")
					bar:BindEvent("OnRightMouse", "IBChat_OnLocRightClick")
				end
			end
			if bar ~= nil then
				IBCHAT_LOC.boxes[bar] = { L = L, h = h }
				-- the game may hand the click a different wrapper for the same widget,
				-- so the coordinates are also written on the box itself as its tag
				if bar.SetTag ~= nil and h.x ~= nil and h.y ~= nil then bar:SetTag(tostring(h.x) .. "," .. tostring(h.y)) end
				local u = bar.GetChild ~= nil and bar:GetChild("bar") or nil
				if u ~= nil and u.SetParam ~= nil then u:SetParam("tint", IBCHAT_LOC.color) end
				bar:SetDims("left:" .. math.floor(4 + h.x1) .. "; top:" .. math.floor(h.row * lh) .. "; width:" .. math.ceil(h.x2 - h.x1) .. "; height:" .. math.ceil(lh))
				bar:Show(true)
			end
		end
	end
	for i = used + 1, #L.locBars do L.locBars[i]:Show(false) end
end

-- Which coordinate (if any) is under the mouse cursor?
function IBCHAT_LOC.HitAt(L)
	if L == nil or L.locHits == nil or #L.locHits == 0 then return nil end
	if Component.GetCursorPos == nil then return nil end
	local cx, cy = Component.GetCursorPos()
	if type(cx) ~= "number" or type(cy) ~= "number" then return nil end
	local b = L.GROUP:GetBounds()
	if type(b) ~= "table" then return nil end
	local lh = L.lh or IBCHAT_LineHeight(L)
	local tx, ty = cx - b.left - 4, cy - b.top
	for _, h in ipairs(L.locHits) do
		if h.row ~= nil and h.row == h.row2 then
			local top = h.row * lh
			if ty >= top - 1 and ty <= top + lh + 1 and tx >= h.x1 - 2 and tx <= h.x2 + 2 then return h end
		end
	end
	return nil
end

-- Set the personal waypoint at (x, y) and draw the nav trail there.
function IBCHAT_LOC.Go(x, y)
	local z = 0
	local p = Player ~= nil and Player.GetPosition ~= nil and Player.GetPosition() or nil
	if type(p) == "table" and type(p.z) == "number" then z = p.z end
	if Game ~= nil and Game.SetWayPoint ~= nil then
		if Game.GetWayPoint ~= nil and Game.GetWayPoint() ~= nil and Game.ClearWayPoint ~= nil then Game.ClearWayPoint() end
		Game.SetWayPoint(x, y, z)
	end
	if Game ~= nil and Game.ShowTrailTo ~= nil and Game.GetFreeTrailHandle ~= nil then
		if IBCHAT_LOC.trail == nil then IBCHAT_LOC.trail = Game.GetFreeTrailHandle() end
		if IBCHAT_LOC.trail ~= nil then
			if Game.SetTrailTitle ~= nil then Game.SetTrailTitle(IBCHAT_LOC.trail, string.format("(%d, %d)", x, y)) end
			Game.ShowTrailTo(IBCHAT_LOC.trail, x, y, z)
		end
	end
	-- close typing too, so the player can move right away
	if IBCHAT_Typing and IBChat_CloseInput ~= nil then IBChat_CloseInput(true, "waypoint click") end
end

function IBChat_OnLocClick(args)
	local b = type(args) == "table" and args.widget ~= nil and IBCHAT_LOC.boxes[args.widget] or nil
	if b == nil and type(args) == "table" and args.widget ~= nil and args.widget.GetParent ~= nil then
		local p = args.widget:GetParent()
		if p ~= nil then b = IBCHAT_LOC.boxes[p] end
	end
	local x, y = nil, nil
	if b ~= nil and b.h ~= nil then x, y = b.h.x, b.h.y end
	if x == nil and type(args) == "table" and args.widget ~= nil and args.widget.GetTag ~= nil then
		local w = args.widget
		for _ = 1, 3 do
			if w == nil then break end
			local tx, ty = string.match(tostring(w:GetTag() or ""), "^(%-?%d+),(%-?%d+)$")
			if tx ~= nil then x, y = tonumber(tx), tonumber(ty); break end
			if w.GetParent == nil then break end
			w = w:GetParent()
		end
	end
	if x ~= nil and y ~= nil then IBCHAT_LOC.Go(x, y) end
end

function IBChat_OnLocRightClick(args)
	-- Right-click on coordinates: squad waypoint, but only if you are the squad leader.
	-- Do not open the player-name menu that sits on the chat line underneath.
	local b = type(args) == "table" and args.widget ~= nil and IBCHAT_LOC.boxes[args.widget] or nil
	if b == nil and type(args) == "table" and args.widget ~= nil and args.widget.GetParent ~= nil then
		local p = args.widget:GetParent()
		if p ~= nil then b = IBCHAT_LOC.boxes[p] end
	end
	local x, y = nil, nil
	if b ~= nil and b.h ~= nil then x, y = b.h.x, b.h.y end
	if x == nil and type(args) == "table" and args.widget ~= nil and args.widget.GetTag ~= nil then
		local w = args.widget
		for _ = 1, 3 do
			if w == nil then break end
			local tx, ty = string.match(tostring(w:GetTag() or ""), "^(%-?%d+),(%-?%d+)$")
			if tx ~= nil then x, y = tonumber(tx), tonumber(ty); break end
			if w.GetParent == nil then break end
			w = w:GetParent()
		end
	end
	if x == nil or y == nil then return end
	if Squad == nil or Squad.GetRoster == nil then return end
	local roster = Squad.GetRoster()
	if roster == nil then return end
	local leader = false
	if roster.is_mine ~= nil then
		leader = roster.is_mine == true
	elseif roster.leader ~= nil and Player ~= nil and Player.GetInfo ~= nil then
		local me = Player.GetInfo()
		if me ~= nil then
			leader = string.lower(tostring(me)) == string.lower(tostring(roster.leader))
		end
	end
	if not leader then return end
	local z = 0
	local pos = Player ~= nil and Player.GetPosition ~= nil and Player.GetPosition() or nil
	if type(pos) == "table" and type(pos.z) == "number" then z = pos.z end
	if Squad.SetWayPoint ~= nil then
		Squad.SetWayPoint(x, y, z)
	end
	if IBCHAT_Typing and IBChat_CloseInput ~= nil then IBChat_CloseInput(true, "squad waypoint click") end
end

-- Find the message line widget that was clicked.
function IBCHAT_LOC.LineOf(args)
	if type(args) ~= "table" or args.widget == nil then return nil end
	local w = args.widget
	for _ = 1, 3 do
		if w == nil then break end
		if IBCHAT_LOC.lines[w] ~= nil then return IBCHAT_LOC.lines[w] end
		if w.GetParent == nil then break end
		w = w:GetParent()
	end
	return nil
end

function IBChat_OnSubmit(args)
	if not IBCHAT_Typing then return end   -- a submit while chat is closed: ignore
	if not IBCHAT_SubmitArmed then
		-- this is the Enter key that opened the chat, not a real send
		-- keep the keyboard on our input
		IBCHAT_TakeFocus()
		return
	end
	local text = IBCHAT_INPUT:GetText() or ""
	if IBCHAT_LOC ~= nil then text = IBCHAT_LOC.Expand(text) end
	IBCHAT_LogSent(text)
	if IBCHAT_Trim(text) ~= "" then
		if string.sub(text, 1, 2) == "//" then
			-- "//" sends a message that starts with a single "/"
			IBCHAT_Send(string.sub(text, 2))
		elseif string.sub(text, 1, 1) == "/" then
			local cmd = string.match(text, "^/([^%s]+)")
			if cmd == nil then
				IBChat_CloseInput(nil, "submit unknown command")
				return
			end
			cmd = string.lower(cmd)
			local rest = string.match(text, "^/[^%s]+%s+(.*)$") or ""
			local addon = IBCHAT_FindAddonSlash(cmd)
			if IBCHAT_IGNORE ~= nil and IBCHAT_IGNORE.Slash(cmd, rest) then
				-- ignore commands handled by InfoBucket Chat (see IBCHAT_IGNORE)
			else
			if IBCHAT_CHANNEL_SLASH[cmd] or IBCHAT_WHISPER_SLASH[cmd] or IBCHAT_REPLY_SLASH[cmd] then
				-- "/z" without a message: switch channel
				if IBCHAT_CHANNEL_SLASH[cmd] then
					local ch = IBCHAT_CHANNEL_SLASH[cmd]
					if IBCHAT_CONNECTED[ch] then
						IBCHAT_ChangeChannel(ch)
						IBCHAT_System("Now typing in the " .. IBCHAT_ChannelLabel(ch) .. " channel.")
					else
						IBCHAT_System("You are not connected to the " .. IBCHAT_ChannelLabel(ch) .. " channel.")
					end
				elseif IBCHAT_WHISPER_SLASH[cmd] then
					-- "/w name message" sent with Enter before the channel switch happened
					local name, msg = string.match(rest, "^(%S+)%s*(.*)$")
					if name ~= nil then
						IBCHAT_WhisperTo = name
						IBCHAT_UpdateChannelTag()
						if IBCHAT_Trim(msg) ~= "" then IBCHAT_Send(msg) end
					end
				elseif IBCHAT_REPLY_SLASH[cmd] then
					local last = IBCHAT_Whispers[1]
					if last == nil then
						IBCHAT_System("Nobody has whispered you yet.")
					else
						IBCHAT_WhisperTo = last
						IBCHAT_WhisperIdx = 1
						IBCHAT_UpdateChannelTag()
						if IBCHAT_Trim(rest) ~= "" then IBCHAT_Send(rest) end
					end
				end
			elseif IBCHAT_StockSlash(cmd, rest) then
				-- handled above
			elseif addon ~= nil then
				-- slash command registered by another addon
				Component.PostMessage(addon.reply, addon.replytype, rest)
			else
				-- everything else (comfort, server commands...)
				Game.SlashCommand(text)
			end
			end
		else
			IBCHAT_Send(text)
		end
	end
	IBChat_CloseInput(nil, "submit")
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
-- Put the CY quality number into a loot item name (same rule as the stock
-- Resource Scan hologram). Raw resource names end in "^CY", e.g.
-- "Raw Copper^CY", which the game draws as "[CY]". With quality 776 the
-- marker becomes "[CY-776]". Without a quality it is left alone -> "[CY]".
function IBCHAT_FormatQualityName(name, quality)
	if type(name) ~= "string" then return "" end
	local q = tonumber(quality)
	if quality == "-" then q = nil end   -- Firefall's tonumber("-") returns 0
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

function IBChat_OnChatMessage(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) ~= "table" then return end
	-- no channel (nil or "") means a whisper, same as the Steam chat code
	local channel = args.channel
	if channel == nil or channel == "" then channel = "whisper" end
	channel = string.lower(tostring(channel))
	if channel == "tell" then channel = "whisper" end
	if IBCHAT_COLORS[channel] == nil then return end
	local author = args.author or ""
	-- ignore list (saved by the base game chat): hide messages from ignored players
	if IBCHAT_IsIgnored(author, channel) then return end
	if channel == "whisper" and author ~= "" then
		IBCHAT_LogWhisper(author)
	end

	-- loot lines: fill in the item name
	if (channel == "loot" or channel == "loot_others") and args.itemInfo ~= nil then
		local quality = args.quality
		if quality == nil and args.itemTypeId ~= nil and IBCHAT_BETTER ~= nil and IBCHAT_BETTER.LookupLootQuality ~= nil then
			quality = IBCHAT_BETTER.LookupLootQuality(args.itemTypeId)
		end
		local itemName = IBCHAT_FormatQualityName(args.itemInfo.name or "", quality)
		local qty = ""
		if args.quantity and (args.quantity > 1 or (args.itemInfo.flags and args.itemInfo.flags.resource)) then
			qty = " x" .. tostring(args.quantity)
		end
		local verb = args.rewardType and "Received: " or "Looted: "
		local who = ""
		if channel == "loot_others" and author ~= "" then who = author .. " " end
		-- raw resources with a known CY quality use the quality tier colour
		local itemColor = LIB_ITEMS.GetItemColor(args.itemInfo)
		local qn = tonumber(quality)
		if quality == "-" then qn = nil end
		if qn ~= nil and qn > 0 and LIB_ITEMS.GetResourceQualityColor ~= nil
				and (string.find(itemName, "[CY", 1, true) ~= nil or string.find(args.itemInfo.name or "", "^CY", 1, true) ~= nil) then
			itemColor = LIB_ITEMS.GetResourceQualityColor(qn)
		end
		IBCHAT_AddLine(channel, who .. verb .. itemName .. qty, IBCHAT_ChannelColor(channel),
			itemColor, itemName)
		return
	end

	local text = args.text or ""
	local tag = IBCHAT_TAGS[channel] or ""
	if author ~= "" then
		text = tag .. author .. ": " .. text
	else
		text = tag .. text
	end
	-- remember the player name so right-clicking the line can open the player menu
	if author ~= "" and channel ~= "loot" and channel ~= "loot_others" then IBCHAT_NextAuthor = author end
	IBCHAT_AddLine(channel, text, nil, nil, nil, IBCHAT_IsSelf(author))
	IBCHAT_NextAuthor = nil
end

-- Outgoing whispers: the game does not send them back as ON_CHAT_MESSAGE.
-- Stock chat shows them itself (SendWhisperMessage -> PrepChatMessage "reply").
-- Watch Chat.SendWhisperText so whispers sent from the base game chat input
-- also show in InfoBucket Chat as "[To name] text".
IBCHAT_LastOwnWhisper = nil
function IBCHAT_HookWhisperSend()
	if Chat == nil or Chat.SendWhisperText == nil or IBCHAT_WhisperHooked then return end
	IBCHAT_WhisperHooked = true
	local orig = Chat.SendWhisperText
	Chat.SendWhisperText = function(player, text, ...)
		local r = orig(player, text, ...)
		if type(player) == "string" and type(text) == "string" and text ~= "" then
			IBCHAT_AddLine("reply", "[To " .. player .. "] " .. text, IBCHAT_ChannelColor("reply"), nil, nil, true)
			IBCHAT_LogWhisper(player)
		end
		IBCHAT_ScheduleRehideStock()   -- stock shows its own whisper line (and its window)
		return r
	end
end

function IBChat_OnLootCollected(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) ~= "table" then return end
	local itemInfo = Game.GetItemInfoByType(args.itemTypeId)
	if itemInfo == nil then return end
	local chan = "loot"
	if IBCHAT_Name ~= nil and args.lootedTo ~= nil and string.lower(args.lootedTo) ~= string.lower(IBCHAT_Name) then
		chan = "loot_others"
	end
	-- CY quality: the event's own quality if it has one. On ARES-35 the loot and
	-- encounter reward events carry no quality, so fall back to the quality of
	-- the same resource from a recent Scan Hammer report (IBChatBetter.lua).
	local quality = nil
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.LootQuality ~= nil then
		quality = IBCHAT_BETTER.LootQuality(args, itemInfo)
	else
		quality = args.quality
	end
	local seqBefore = IBCHAT_HIST.seq or 0
	IBChat_OnChatMessage({ channel = chan, author = args.lootedTo, itemInfo = itemInfo,
		quantity = args.quantity, boosted = args.boosted, rewardType = args.rewardType,
		quality = quality, itemTypeId = args.itemTypeId })
	-- CY resource drawn without a number: remember the line and look up which
	-- CY stack grew in the live bag about 1.5 s later (IBChatBetter.lua).
	if quality == nil and chan == "loot" and IBCHAT_BETTER ~= nil and IBCHAT_BETTER.QueueLootDiff ~= nil
			and IBCHAT_BETTER.GetHistory ~= nil then
		local hist = IBCHAT_BETTER.GetHistory()
		local rec = (type(hist) == "table") and hist[1] or nil
		if rec ~= nil and rec.seq ~= nil and rec.seq > seqBefore and (rec.channel == "loot") then
			IBCHAT_BETTER.QueueLootDiff(args, itemInfo, rec)
		end
	end
end

function IBChat_OnEncounterReward(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) ~= "table" or type(args.rewards) ~= "table" then return end
	for _, reward in ipairs(args.rewards) do
		reward.rewardType = true
		reward.lootedTo = IBCHAT_Name
		IBChat_OnLootCollected(reward)
	end
end

function IBChat_OnJoinChannel(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) == "table" and args.channel then
		local ch = string.lower(args.channel)
		local was = IBCHAT_CONNECTED[ch]
		IBCHAT_CONNECTED[ch] = true
		-- stock: "Joining <channel>" when LogSelf is on and the channel was not joined yet
		if not was and IBCHAT_STOCKLOG.logSelf[ch] then
			IBCHAT_StockNotice(ch, IBCHAT_Lookup("JOINING_CHAT", IBCHAT_StockChannelName(ch), "Joining %s"))
		end
	end
end

function IBChat_OnLeaveChannel(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) == "table" and args.channel then
		local ch = string.lower(args.channel)
		local was = IBCHAT_CONNECTED[ch]
		IBCHAT_CONNECTED[ch] = false
		if IBCHAT_Channel == ch then IBCHAT_ChangeChannel("say") end
		-- stock notices
		if was and IBCHAT_STOCKLOG.logSelf[ch] then
			IBCHAT_StockNotice(ch, IBCHAT_Lookup("LEAVING_CHAT", IBCHAT_StockChannelName(ch), "Leaving %s"))
		elseif args.room_full then
			if ch == "squad" then
				IBCHAT_StockNotice(ch, IBCHAT_Lookup("SQUAD_ONJOIN_FULL", nil, "The squad chat room is full."))
			else
				IBCHAT_StockNotice(ch, "ERROR: Chat Room was Full")
			end
		end
	end
end

-- Scroll keys bound to chat scroll (ON_CHAT_SCROLL)
function IBChat_OnChatScroll(args)
	if not IBCHAT_ShouldShow() or type(args) ~= "table" then return end
	if IBCHAT_MainView == nil then return end
	local target = IBCHAT_ScrollTarget(IBCHAT_MainView)
	if target ~= IBCHAT_MainView then
		local was = IBCHAT_ScrollLayout
		IBCHAT_ScrollLayout = true
		if args.amount then
			IBCHAT_ViewScrollBy(target, args.amount)
		elseif args.op == "up" then
			IBCHAT_ViewScrollBy(target, -3)
		elseif args.op == "down" then
			IBCHAT_ViewScrollBy(target, 3)
		elseif args.op == "bottom" then
			IBCHAT_JumpToBottom(target)
		end
		IBCHAT_ScrollLayout = was
		return
	end
	if args.amount then
		IBCHAT_ViewScrollBy(IBCHAT_MainView, args.amount)
	elseif args.op == "up" then
		IBCHAT_ViewScrollBy(IBCHAT_MainView, -3)
	elseif args.op == "down" then
		IBCHAT_ViewScrollBy(IBCHAT_MainView, 3)
	elseif args.op == "top" then
		IBCHAT_ViewScrollBy(IBCHAT_MainView, -10000)
	elseif args.op == "bottom" then
		IBCHAT_MainView.scroll = 0
		IBCHAT_ViewLayout(IBCHAT_MainView)
	end
end

-- ------------------------------------------
-- Lobby / Garage / New You / Crafting borrow the chat (MY_FOSTER_CHAT_TAB)
-- ------------------------------------------
-- Those screens used to move the base game chat window into their own chat
-- panel, for example:
--   {foster="LobbyScreen:ChatGroup", tab="lobby", channel="lobby", inputLock=true, fosterheight=...}
-- Now they get our chat window instead: the group IBChatRoot (everything
-- inside the IBChat frame) is moved into their panel and fills it. When they
-- send foster = nil, IBChatRoot goes back into our IBChat frame.
local IBCHAT_ROOT = Component.GetWidget("IBChatRoot")
local IBCHAT_FosterOldChannel = nil   -- channel we typed in before the screen borrowed the chat

-- While the Lobby / Garage / New You / Crafting screen borrowed our chat,
-- the [Zone] input bar is hidden unless the player is typing, and the main
-- resize wedge is hidden (the screen owns the panel size). The tab bar and
-- the messages stay visible. Enter still opens typing (IBChat_OnBeginChat).
function IBCHAT_UpdateFosterChrome()
	if IBCHAT_INPUTGROUP ~= nil then
		IBCHAT_INPUTGROUP:Show((not IBCHAT_Fostered) or IBCHAT_Typing == true)
	end
	local list = Component.GetWidget("IBChatList")
	if list ~= nil and IBCHAT_HeaderBarH ~= nil then
		local bottom = "100%-25"
		if IBCHAT_Fostered and not IBCHAT_Typing then bottom = "100%-2" end
		list:SetDims("left:0; right:100%; top:" .. (IBCHAT_HeaderBarH() + 1) .. "; bottom:" .. bottom)
	end
	if IBCHAT_UpdateWedges ~= nil then IBCHAT_UpdateWedges() end
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil then
		if IBCHAT_FosterBlocksEsc() then
			IBCHAT_FRAME:SetInteractable(false)
		elseif not IBCHAT_Fostered then
			local interact = IBCHAT_Typing or IBCHAT_GlobalCursor or (IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor())
			IBCHAT_FRAME:SetInteractable(interact and true or false)
		end
	end
	-- if our hidden text box still holds the keyboard while we are not typing, give it back
	if IBCHAT_FosterBlocksEsc() and IBCHAT_INPUT ~= nil and IBCHAT_INPUT.HasFocus ~= nil and IBCHAT_INPUT:HasFocus() then
		IBCHAT_INPUT:ReleaseFocus()
		Component.SetTextInput(nil)
	end
end

local function IBCHAT_FosterTo(target, args)
	if IBCHAT_ROOT == nil or Component.FosterWidget == nil then return false end
	if IBCHAT_Typing then IBChat_CloseInput(nil, "chat borrowed") end
	Component.FosterWidget(IBCHAT_ROOT, target, "full")
	IBCHAT_FosterOurs = true
	IBCHAT_Fostered = true
	IBCHAT_UpdateClickOutside()
	-- our own frame is empty now; keep it shown so nothing hides the borrowed chat
	if IBCHAT_FRAME ~= nil then IBCHAT_FRAME:Show(IBCHAT_Enabled) end
	if type(args.channel) == "string" and args.channel ~= "" then
		if IBCHAT_FosterOldChannel == nil then IBCHAT_FosterOldChannel = IBCHAT_Channel end
		IBCHAT_ChangeChannel(string.lower(args.channel))
	end
	IBCHAT_ApplyVisibility()
	IBCHAT_UpdateFosterChrome()
	-- Base game chat only opens typing here when the screen asked for a tab
	-- (the Lobby does). The Garage, New You and Crafting send no tab, so they
	-- only borrow the chat window: chat stays visible, typing stays closed,
	-- and Enter still opens it (IBChat_OnBeginChat).
	if args.tab and not args.inputLock and IBCHAT_ShouldShow() and not IBCHAT_Typing then
		IBCHAT_PendingText = ""
		IBCHAT_OpenNow()
	end
	IBCHAT_ScheduleSettleLayout()
	return true
end

local function IBCHAT_FosterBack()
	if IBCHAT_ROOT ~= nil and IBCHAT_FosterOurs and Component.FosterWidget ~= nil then
		Component.FosterWidget(IBCHAT_ROOT, nil)
	end
	IBCHAT_FosterOurs = false
	IBCHAT_Fostered = false
	if IBCHAT_Typing then IBChat_CloseInput(nil, "chat given back") end
	IBCHAT_UpdateClickOutside()
	if IBCHAT_FosterOldChannel ~= nil then
		IBCHAT_ChangeChannel(IBCHAT_FosterOldChannel)
		IBCHAT_FosterOldChannel = nil
	end
	IBCHAT_ApplyVisibility()
	IBCHAT_UpdateFosterChrome()
	IBCHAT_ScheduleSettleLayout()
end

function IBChat_OnFosterRequest(args)
	if type(args) ~= "table" then return end
	local target = args.foster
	if type(target) == "string" and string.lower(target) == string.lower(IBCHAT_GetHolderPath()) then
		-- our own request: stock chat is parked off screen, our chat stays visible
		return
	end
	IBCHAT_FosterSerial = IBCHAT_FosterSerial + 1
	if target ~= nil and target ~= false then
		-- Lobby / Garage / New You / Crafting borrowed the chat
		IBCHAT_ExternalFoster = true
		IBCHAT_StockParked = false
		IBCHAT_Fostered = true
		if IBCHAT_Enabled and not IBCHAT_ShowStock then
			if IBCHAT_FosterOurs then
				-- already borrowed: move to the new panel
				if IBCHAT_ROOT ~= nil then Component.FosterWidget(IBCHAT_ROOT, target, "full") end
			else
				IBCHAT_FosterTo(target, args)
			end
			if IBCHAT_FosterOurs then
				-- after the base game chat moved into the panel, park it off screen
				local serial = IBCHAT_FosterSerial
				callback(function() if serial == IBCHAT_FosterSerial then IBCHAT_ParkStockWhileBorrowed() end end, nil, 0.05)
				callback(function() if serial == IBCHAT_FosterSerial then IBCHAT_ParkStockWhileBorrowed() end end, nil, 0.3)
			end
		end
	else
		-- they gave it back: park the stock chat off screen again
		IBCHAT_ExternalFoster = false
		if IBCHAT_FosterOurs then
			IBCHAT_FosterBack()
		else
			IBCHAT_Fostered = false
		end
		if IBCHAT_ShowStock then
			-- compare mode: the stock chat stays in its normal window
		elseif IBCHAT_Typing then
			IBCHAT_ParkAfterTyping = true   -- park it once typing ends
		else
			IBCHAT_ParkStockChat()
		end
	end
	IBCHAT_ApplyVisibility()
end

-- ------------------------------------------
-- Startup and shared events
-- ------------------------------------------
function IBChat_OnComponentLoad()
	IBCHAT_Loaded = true
	IBCHAT_RelayoutTimer = Callback2.Create()
	IBCHAT_RelayoutTimer:Bind(function() IBCHAT_Layout() end)

	IBCHAT_INPUTGROUP:Show(true)
	IBCHAT_INPUT:Show(false)
	IBCHAT_JUMP:Show(false)
	if IBCHAT_FRAME ~= nil then
		if IBCHAT_FRAME.SetInteractable ~= nil then IBCHAT_FRAME:SetInteractable(false) end
	end
	-- make sure the tab labels are set (same text as in the XML)
	local tabAll = Component.GetWidget("IBChatTabAll")
	if tabAll ~= nil then tabAll:SetText("All") end
	local plus = Component.GetWidget("IBChatPlus")
	if plus ~= nil then plus:SetText("+") end
	if IBCHAT_BindBetter ~= nil then IBCHAT_BindBetter() end
	IBCHAT_UpdateChannelTag()
	IBCHAT_TabsInit()
	IBCHAT_ApplyVisibility()
	IBCHAT_RefreshFloats()
	IBCHAT_LoadShowStock()
	IBCHAT_ChatSettingsLoaded()
	IBCHAT_ApplyStockMode()
	IBCHAT_FadeStart()
	-- register /ibchat (compare mode)
	if LIB_SLASH ~= nil and LIB_SLASH.BindCallback ~= nil then
		LIB_SLASH.BindCallback({ slash_list = "ibchat", description = "InfoBucket Chat: /ibchat stock shows or hides the base game chat window", func = function(args)
			local a = string.lower(tostring(args and args[1] or ""))
			if a == "stock" or a == "" then
				IBCHAT_SetShowStock(not IBCHAT_ShowStock)
			else
				IBCHAT_System("Usage: /ibchat stock")
			end
		end })
	end
	-- try again a little later, in case the stock chat was not ready yet
	callback(IBCHAT_RetryPark, nil, 1.0)
	callback(IBCHAT_RetryPark, nil, 3.0)
	-- safety net: re-park the base game chat every 0.5 s
	callback(IBCHAT_StockWatchTick, nil, IBCHAT_STOCK_WATCH_SECONDS)
	IBCHAT_StartWatch()
	IBCHAT_BindCursorKey()
	IBCHAT_DragInit()
	-- CY bag baseline: first live snapshot 3 s after load (character info ready)
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.OnChatLoadedForBag ~= nil and type(callback) == "function" then
		callback(IBCHAT_BETTER.OnChatLoadedForBag, nil, 3)
	end
	IBCHAT_System("InfoBucket Chat Loaded")
end

function IBChat_OnPlayerReady()
	IBCHAT_Name = IBCHAT_NameString(Player.GetInfo()) or Player.GetInfo()
	IBCHAT_HookWhisperSend()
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

-- MY_HUD_SHOW: hide chat only for a loading screen, like the stock chat
function IBChat_OnHudShow(args)
	if type(args) ~= "table" then return end
	-- MY_HUD_SHOW from HudManager: show=false while anything hides the HUD,
	-- and each active reason is a field set to true, for example
	--   downed (bleedout), reticle_scope (scoped), dashboard (Esc menu),
	--   loading_screen, worldMap, lobbyscreen, cutscene, tab, ...
	-- Chat stays visible when the HUD is shown, and when the HUD is hidden
	-- only because the player is downed and/or scoped. Any other reason
	-- (Esc menu, loading screen, full-screen menus) hides chat.
	local shown = true
	if args.loading_screen then
		shown = false
	elseif args.show == false then
		if args.requests ~= nil then
			local others = tonumber(args.requests) or 0
			if args.downed then others = others - 1 end
			if args.reticle_scope then others = others - 1 end
			shown = others <= 0
		else
			-- no request count: hide unless downed / scoped is the only reason given
			shown = (args.downed == true or args.reticle_scope == true)
			for k, v in pairs(args) do
				if v == true and k ~= "downed" and k ~= "reticle_scope" then shown = false end
			end
		end
	end
	IBCHAT_HudShown = shown
	IBCHAT_ApplyVisibility()
	if IBCHAT_HudShown then IBCHAT_ScheduleRehideStock() end
end

function IBChat_OnTeamChanged()
	if IBCHAT_Typing then return end
	if Player.GetTeamId() then
		if IBCHAT_Channel == "zone" or IBCHAT_Channel == "say" then IBCHAT_ChangeChannel("team") end
	else
		if IBCHAT_Channel == "team" then IBCHAT_ChangeChannel("zone") end
	end
end

-- ##########################################################################
-- Tabs, tab menu, undocked windows
-- ##########################################################################
local IBCHAT_MAX_TABS = 8
local IBCHAT_TAB_PAD = 16        -- left + right padding inside a tab
local IBCHAT_TAB_MIN_W = 44
local IBCHAT_TAB_GAP = 2
local IBCHAT_PLUS_W = 22
local IBCHAT_DRAG_STRIP = 30     -- free header space kept on the right for dragging
local IBCHAT_MAX_FLOATS = 4

-- Channel groups shown in the tab menu. A tab shows a message if the
-- message's channel belongs to a group that is ticked for that tab.
-- The base game's per-tab channel list (ChatOptions.lua, c_ChannelOrder), same order.
-- "say" is shown as "Local". Each channel can be ticked separately, like stock chat.
local IBCHAT_GROUPS = {
	{ key = "say",         label = "Local" },
	{ key = "yell",        label = "Yell" },
	{ key = "zone",        label = "Zone" },
	{ key = "squad",       label = "Squad" },
	{ key = "team",        label = "Team" },
	{ key = "army",        label = "Army" },
	{ key = "whisper",     label = "Whisper" },
	{ key = "reply",       label = "Reply" },
	{ key = "lobby",       label = "Lobby" },
	{ key = "broadcast",   label = "Broadcast" },
	{ key = "system",      label = "System" },
	{ key = "radio",       label = "Radio" },
	{ key = "award",       label = "Award" },
	{ key = "xp",          label = "XP" },
	{ key = "loot",        label = "Loot" },
	{ key = "loot_others", label = "Loot (Others)" },
	{ key = "combat",      label = "Combat" },
	{ key = "twitch",      label = "Twitch" },
}
local IBCHAT_CHANNEL_GROUP = {}
for _, g in ipairs(IBCHAT_GROUPS) do IBCHAT_CHANNEL_GROUP[g.key] = g.key end
IBCHAT_CHANNEL_GROUP.notification = "system"   -- notifications follow System
local IBCHAT_MENU_W, IBCHAT_MENU_H = 336, 468

-- Default tabs (based on the base game chat tabs).
-- Interface > Chat shows them as "Tab 1".."Tab 4"; their names are below.
local function IBCHAT_ChannelSet(list)
	local t = {}
	for _, k in ipairs(list) do t[k] = true end
	return t
end
local function IBCHAT_DefaultTabs()
	return {
		-- Tab 1 "General": everything except Loot, Loot (Others), XP and Combat
		{ name = "General", docked = true, unread = false,
		  groups = IBCHAT_ChannelSet({ "say", "yell", "zone", "squad", "team", "army", "whisper", "reply", "lobby", "broadcast", "system", "radio", "award", "twitch" }) },
		-- Tab 2 "Combat": Broadcast, Loot (Others), Loot, Combat, Award, XP
		{ name = "Combat", docked = true, unread = false,
		  groups = IBCHAT_ChannelSet({ "broadcast", "loot_others", "loot", "combat", "award", "xp" }) },
		-- Tab 3 "Team/Squad": Local, Yell, Squad, Team, Whisper, Reply, Lobby, Broadcast
		{ name = "Team/Squad", docked = true, unread = false,
		  groups = IBCHAT_ChannelSet({ "say", "yell", "squad", "team", "whisper", "reply", "lobby", "broadcast" }) },
		-- Tab 4 "Army": Whisper, Reply, Army, Broadcast
		{ name = "Army", docked = true, unread = false,
		  groups = IBCHAT_ChannelSet({ "whisper", "reply", "army", "broadcast" }) },
	}
end

local IBCHAT_SavedFormat = 3

local IBCHAT_Tabs = {}        -- { name, groups = {key=true}, docked, unread }
local IBCHAT_ActiveTab = 1    -- index into IBCHAT_Tabs of the tab shown in the main window
IBCHAT_MainView = nil   -- { LIST, JUMP, lines, scroll, tab }
IBCHAT_Floats = {}      -- [i] = { FRAME, LIST, JUMP, TITLE, lines, scroll, tab }
local IBCHAT_MenuTab = nil    -- tab index the tab menu is open for
local IBCHAT_RenameTab = nil
local IBCHAT_RenameWasCursor = false
local IBCHAT_MENU = nil
local IBCHAT_CATCHER = nil
local IBCHAT_RENAME = nil
local IBCHAT_RENAME_INPUT = nil

local function IBCHAT_TabShows(tab, channel)
	if tab == nil then return false end
	local key = IBCHAT_CHANNEL_GROUP[channel] or "system"
	return tab.groups[key] == true
end

-- ---------- saving / loading ----------
local function IBCHAT_SaveTabs()
	if not IBCHAT_Loaded then return end
	local parts = { "format=3", "active=" .. tostring(IBCHAT_ActiveTab) }
	for _, tab in ipairs(IBCHAT_Tabs) do
		local keys = {}
		for _, g in ipairs(IBCHAT_GROUPS) do
			if tab.groups[g.key] then table.insert(keys, g.key) end
		end
		local name = string.gsub(IBCHAT_TABNAME.Clamp(tab.name), "[;\n\r=]", " ")
		local slot = ""
		if not tab.docked and type(tab.undockSlot) == "number" then slot = tostring(tab.undockSlot) end
		-- 4th field: which undocked window (1..4) this tab uses, so it keeps
		-- that window's position and size after /reloadui
		table.insert(parts, table.concat({ name, tab.docked and "1" or "0", table.concat(keys, ","), slot }, ";"))
	end
	Component.SaveSetting("IBChatTabs_v3", table.concat(parts, "\n"))
	if IBCHAT_TABOPT ~= nil and IBCHAT_TABOPT.Save ~= nil then IBCHAT_TABOPT.Save() end
end

local function IBCHAT_LoadTabs()
	IBCHAT_Tabs = {}
	IBCHAT_ActiveTab = 1
	-- v3: start from the base game default tabs (older v2 test tabs are ignored)
	local saved = Component.GetSetting("IBChatTabs_v3")
	IBCHAT_SavedFormat = 2
	if type(saved) == "string" and saved ~= "" then
		for line in string.gmatch(saved, "[^\n]+") do
			local active = string.match(line, "^active=(%d+)$")
			local fmt = string.match(line, "^format=(%d+)$")
			if fmt then
				IBCHAT_SavedFormat = tonumber(fmt) or 2
			elseif active then
				IBCHAT_ActiveTab = tonumber(active) or 1
			else
				local name, docked, keys, slot = string.match(line, "^([^;]*);([01]);?([^;]*);?(%d*)$")
				if name ~= nil and #IBCHAT_Tabs < IBCHAT_MAX_TABS then
					local undockSlot = tonumber(slot)
					if undockSlot ~= nil and (undockSlot < 1 or undockSlot > IBCHAT_MAX_FLOATS) then undockSlot = nil end
					if docked == "1" then undockSlot = nil end
					local groups = {}
					for k in string.gmatch(keys or "", "[^,]+") do groups[k] = true end
					if IBCHAT_SavedFormat < 3 then
						-- older saves used grouped channels
						local old = groups
						groups = {}
						if old["local"] then groups.say = true end
						for _, k in ipairs({ "yell", "zone", "squad", "team", "army", "combat" }) do
							if old[k] then groups[k] = true end
						end
						if old.whisper then groups.whisper = true; groups.reply = true end
						if old.system then
							for _, k in ipairs({ "system", "broadcast", "radio", "lobby", "twitch" }) do groups[k] = true end
						end
						if old.loot then
							for _, k in ipairs({ "loot", "loot_others", "xp", "award" }) do groups[k] = true end
						end
					end
					table.insert(IBCHAT_Tabs, { name = IBCHAT_TABNAME.Clamp(name), groups = groups, docked = docked == "1", unread = false, undockSlot = undockSlot })
				end
			end
		end
	end
	if #IBCHAT_Tabs == 0 then
		IBCHAT_Tabs = IBCHAT_DefaultTabs()
	end
	-- make sure at least one tab is docked
	local anyDocked = false
	for _, t in ipairs(IBCHAT_Tabs) do if t.docked then anyDocked = true end end
	if not anyDocked then IBCHAT_Tabs[1].docked = true end
	if IBCHAT_Tabs[IBCHAT_ActiveTab] == nil or not IBCHAT_Tabs[IBCHAT_ActiveTab].docked then
		for i, t in ipairs(IBCHAT_Tabs) do
			if t.docked then IBCHAT_ActiveTab = i break end
		end
	end
end

-- ---------- views (a message list showing one tab) ----------
local function IBCHAT_ViewClear(view)
	for _, L in ipairs(view.lines) do
		if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.ForgetLine ~= nil then IBCHAT_BETTER.ForgetLine(L) end
		Component.RemoveWidget(L.GROUP)
	end
	view.lines = {}
end

IBCHAT_ScrollLayout = false

-- Height of a message list. Right after /reloadui (and when a tab or an
-- undocked window is first shown) GetBounds() can still report 0 or a tiny
-- height. Then every line counts as "outside" and stays hidden until a scroll
-- or a new message lays it out again. Use the window height minus the tab bar
-- (and input bar) instead, and lay out again shortly after.
IBCHAT_ListHeightGuess = function (view)
	local frame = IBCHAT_FRAME
	local chrome = 19 + 25
	if view ~= nil and view ~= IBCHAT_MainView then
		frame = view.FRAME
		chrome = 28 + 2
	end
	if frame ~= nil and frame.GetBounds ~= nil then
		local b = frame:GetBounds()
		if b ~= nil and type(b.height) == "number" and b.height - chrome >= 20 then
			return b.height - chrome
		end
	end
	return 160
end

IBCHAT_ViewListHeight = function (view)
	local bounds = view.LIST:GetBounds()
	local h = bounds and bounds.height
	if type(h) == "number" and h >= 20 then
		view.listH = h
		return h
	end
	IBCHAT_ScheduleBoundsRelayout()
	if type(view.listH) == "number" and view.listH >= 20 then return view.listH end
	return IBCHAT_ListHeightGuess(view)
end

IBCHAT_BoundsRelayoutTimer = nil
IBCHAT_BoundsRelayoutLeft = 0
function IBCHAT_BoundsRelayoutTick()
	IBCHAT_BoundsRelayoutLeft = IBCHAT_BoundsRelayoutLeft - 1
	if IBCHAT_Typing then
		-- moving message lines while typing can take the keyboard away;
		-- do it when typing ends instead
		IBCHAT_LayoutPending = true
		if IBCHAT_BoundsRelayoutLeft > 0 and IBCHAT_BoundsRelayoutTimer ~= nil then
			IBCHAT_BoundsRelayoutTimer:Schedule(0.25)
		end
		return
	end
	local was = IBCHAT_ScrollLayout
	IBCHAT_ScrollLayout = true
	for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewLayout(v) end
	IBCHAT_ScrollLayout = was
	if IBCHAT_BoundsRelayoutLeft > 0 and IBCHAT_BoundsRelayoutTimer ~= nil then
		IBCHAT_BoundsRelayoutTimer:Schedule(0.25)
	end
end

function IBCHAT_ScheduleBoundsRelayout()
	if IBCHAT_BoundsRelayoutTimer == nil then
		if Callback2 == nil or Callback2.Create == nil then return end
		IBCHAT_BoundsRelayoutTimer = Callback2.Create()
		IBCHAT_BoundsRelayoutTimer:Bind(function() IBCHAT_BoundsRelayoutTick() end)
	end
	if IBCHAT_BoundsRelayoutTimer.Pending ~= nil and IBCHAT_BoundsRelayoutTimer:Pending() then return end
	IBCHAT_BoundsRelayoutLeft = 4
	IBCHAT_BoundsRelayoutTimer:Schedule(0.05)
end

IBCHAT_ViewLayout = function (view)
	if view == nil or view.LIST == nil then return end
	-- Moving / showing / hiding message lines while typing can take the
	-- keyboard away from the text box (mouse wheel / chat scroll keys).
	if IBCHAT_Typing and not IBCHAT_ScrollLayout then
		IBCHAT_LayoutPending = true
		return
	end
	local listH = IBCHAT_ViewListHeight(view)
	local y = listH - 4
	local skipPx = 0
	local below = 0
	for i = 1, #view.lines do
		local L = view.lines[i]
		local h = IBCHAT_Measure(L)
		if i == 1 then skipPx = view.scroll * L.lh end
		local bottom = y + skipPx
		local top = bottom - h
		-- Anchor from the bottom of the list: a line scrolled partly above the
		-- top would need a negative "top", which the game reads as "from the
		-- bottom", so those lines landed on top of the newest lines.
		-- "bottom:Y" (no 100%) is measured DOWN from the top, so a plain number
		-- put every line at or above the top edge. "bottom:100%-Y" is Y pixels
		-- up from the bottom; "bottom:100%+Y" is Y pixels below the bottom.
		local fromBottom = listH - bottom
		local anchor
		if fromBottom >= 0 then
			anchor = "bottom:100%-" .. fromBottom
		else
			anchor = "bottom:100%+" .. (-fromBottom)
		end
		L.GROUP:SetDims("left:0; right:100%; " .. anchor .. "; height:" .. h)
		L.GROUP:Show(bottom > 0 and top < listH)
		if IBCHAT_LOC ~= nil then IBCHAT_LOC.Decorate(L) end
		if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.ItemLinkDecorate ~= nil then IBCHAT_BETTER.ItemLinkDecorate(L) end
		-- below = messages hidden under the bottom edge (fully, or cut off there)
		if fromBottom < 0 then below = below + 1 end
		-- y must not carry skipPx, or the scroll offset is added again for every
		-- line and the lines spread apart and slide off the bottom.
		y = top - skipPx
	end
	if view.JUMP ~= nil then view.JUMP:Show(view.scroll > 0) end
	if view.JUMPTEXT ~= nil then
		if below > 0 then
			view.JUMPTEXT:SetText("v Latest (" .. below .. ")")
		else
			view.JUMPTEXT:SetText("v Latest")
		end
		view.JUMPTEXT:SetTextColor("#FFFFFF")
	end
end

local function IBCHAT_ViewAddRecord(view, rec, isNew)
	local L = {}
	local lineXml = IBCHAT_LINE_XML
	if IBCHAT_TABOPT ~= nil then lineXml = IBCHAT_TABOPT.LineXml(IBCHAT_TABOPT.ViewFont(view)) end
	L.GROUP = Component.CreateWidget(lineXml, view.LIST)
	L.GROUP:Show(false)   -- hidden until the layout places it
	IBCHAT_LineViews[L.GROUP] = view
	L.TEXT = L.GROUP:GetChild("text")
	L.author = rec.author
	L.rec = rec
	local hit = L.GROUP:GetChild("hit")
	if hit ~= nil and hit.SetTag ~= nil and rec.author ~= nil then hit:SetTag(rec.author) end
	if hit ~= nil then
		IBCHAT_LineViews[hit] = view
		if IBCHAT_BETTER ~= nil then IBCHAT_BETTER.lineRecs[hit] = rec end
	end
	L.TEXT:SetTextColor(IBCHAT_ChannelColor(rec.channel))
	L.TEXT:SetText(rec.text)
	if IBCHAT_LOC ~= nil then
		IBCHAT_LOC.lines[L.GROUP] = L
		if hit ~= nil then IBCHAT_LOC.lines[hit] = L end
		IBCHAT_LOC.lines[L.TEXT] = L
	end
	if rec.itemColor ~= nil and rec.itemName ~= nil and rec.itemName ~= "" then
		local s = string.find(rec.text, rec.itemName, 1, true)
		if s ~= nil then
			-- SetTextColor ranges are 1-based and inclusive on both ends (same as the
			-- stock chat and lib_TextFormat), so the span is s .. s + len - 1.
			L.TEXT:SetTextColor(rec.itemColor, nil, s, s + string.len(rec.itemName) - 1)
		end
	end
	if isNew then
		table.insert(view.lines, 1, L)
	else
		table.insert(view.lines, L)   -- rebuilding: history is newest first, so older ones go to the end
	end
	if isNew and view.scroll > 0 then view.scroll = view.scroll + 1 end
	while #view.lines > IBCHAT_HIST.viewCap do
		local old = view.lines[#view.lines]
		if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.ForgetLine ~= nil then IBCHAT_BETTER.ForgetLine(old) end
		Component.RemoveWidget(old.GROUP)
		view.lines[#view.lines] = nil
	end
end

-- Rebuild a view from the saved message history, using its tab's filters.
IBCHAT_ViewRebuild = function (view)
	if view == nil then return end
	IBCHAT_ViewClear(view)
	local tab = IBCHAT_Tabs[view.tab or 0]
	for i = 1, #IBCHAT_History do
		local rec = IBCHAT_History[i]
		if IBCHAT_TabShows(tab, rec.channel) and not IBCHAT_IsIgnored(rec.author, rec.channel) then
			IBCHAT_ViewAddRecord(view, rec, false)
		end
	end
	view.scroll = 0
	-- Switching tabs rebuilds the lines hidden. While typing the layout was
	-- held back, so the new tab stayed empty until a scroll or typing ended.
	local was = IBCHAT_ScrollLayout
	IBCHAT_ScrollLayout = true
	IBCHAT_ViewLayout(view)
	IBCHAT_ScrollLayout = was
	IBCHAT_ScheduleSettleLayout()
end

-- Lay the lists out again a moment later (text sizes can settle late).
IBCHAT_SettleTimer = nil
function IBCHAT_SettleLayout()
	if IBCHAT_Typing then
		-- moving message lines while typing can take the keyboard away;
		-- do it when typing ends instead
		IBCHAT_LayoutPending = true
		return
	end
	local was = IBCHAT_ScrollLayout
	IBCHAT_ScrollLayout = true
	for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewLayout(v) end
	IBCHAT_ScrollLayout = was
end

function IBCHAT_ScheduleSettleLayout()
	if Callback2 == nil or Callback2.Create == nil then return end
	if IBCHAT_SettleTimer == nil then
		IBCHAT_SettleTimer = Callback2.Create()
		IBCHAT_SettleTimer:Bind(function() IBCHAT_SettleLayout() end)
	end
	if IBCHAT_SettleTimer.Pending ~= nil and IBCHAT_SettleTimer:Pending() then return end
	IBCHAT_SettleTimer:Schedule(0.05)
end

IBCHAT_ViewScrollBy = function (view, amount)
	if view == nil then return end
	view.scroll = view.scroll - amount
	if view.scroll < 0 then view.scroll = 0 end
	local totalPx = 0
	local lh = IBCHAT_LINE_HEIGHT
	for i = 1, #view.lines do
		totalPx = totalPx + IBCHAT_Measure(view.lines[i])
		lh = view.lines[i].lh or lh
	end
	local bounds = view.LIST:GetBounds()
	local maxScroll = math.max(0, math.ceil((totalPx - ((bounds.height or 160) - 2)) / lh))
	if view.scroll > maxScroll then view.scroll = maxScroll end
	IBCHAT_ViewLayout(view)
end

IBCHAT_AllViews = function ()
	local views = { IBCHAT_MainView }
	for i = 1, IBCHAT_MAX_FLOATS do
		if IBCHAT_Floats[i] ~= nil and IBCHAT_Floats[i].tab ~= nil then table.insert(views, IBCHAT_Floats[i]) end
	end
	return views
end

IBCHAT_LayoutAllViews = function ()
	for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewLayout(v) end
end

-- ---------- header font size (tab bar labels, + button, floating window titles) ----------
IBCHAT_HeaderFontSize = 12            -- default: Header Font Size 12 (Demi_12)
IBCHAT_HEADER_FONTS = { [10] = "Demi_10", [11] = "Demi_11", [12] = "Demi_12", [13] = "Demi_13",
	[14] = "Demi_15", [15] = "Demi_15", [16] = "Demi_17", [17] = "Demi_17", [18] = "Demi_18" }
function IBCHAT_HeaderBarH()
	-- tab bar height: 18 at the default size, taller for bigger header text
	return 18 + math.max(0, IBCHAT_HeaderFontSize - 10)
end
function IBCHAT_HeaderPad()
	-- padding inside a tab grows a little with the header font
	return math.floor(IBCHAT_TAB_PAD * IBCHAT_HeaderFontSize / 10 + 0.5)
end
function IBCHAT_ApplyHeaderFont()
	local size = IBCHAT_HeaderFontSize
	local font = IBCHAT_HEADER_FONTS[size] or "Demi_10"
	local plusFont = IBCHAT_HEADER_FONTS[math.min(18, size + 2)] or "Demi_12"   -- + is 2 sizes bigger, like the defaults (12 vs 10)
	for s = 1, IBCHAT_MAX_TABS do
		local tx = Component.GetWidget("IBChatTabText" .. s)
		if tx ~= nil and tx.SetFont ~= nil then tx:SetFont(font) end
	end
	local plus = Component.GetWidget("IBChatPlus")
	if plus ~= nil and plus.SetFont ~= nil then plus:SetFont(plusFont) end
	-- docked tab bar and the message list under it
	local barH = IBCHAT_HeaderBarH()
	local tabs = Component.GetWidget("IBChatTabs")
	if tabs ~= nil then tabs:SetDims("left:0; right:100%; top:0; height:" .. barH) end
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.LayoutHeaderButtons ~= nil then IBCHAT_BETTER.LayoutHeaderButtons(barH) end
	local list = Component.GetWidget("IBChatList")
	if list ~= nil then
		local bottom = "100%-25"
		if IBCHAT_Fostered and not IBCHAT_Typing then bottom = "100%-2" end
		list:SetDims("left:0; right:100%; top:" .. (barH + 1) .. "; bottom:" .. bottom)
	end
	-- floating window titles and the lists under them
	local titleH = 26 + math.max(0, size - 10)
	for i = 1, 4 do
		local t = Component.GetWidget("IBChatFloatTitle" .. i)
		if t ~= nil then t:SetDims("left:0; right:100%; top:0; height:" .. titleH) end
		local tt = Component.GetWidget("IBChatFloatTitleText" .. i)
		if tt ~= nil then
			if tt.SetFont ~= nil then tt:SetFont(font) end
			-- keep the title filling the (taller) header bar
			tt:SetDims("left:6; right:100%-6; top:0; height:100%")
			tt:SetTextColor("#FFFFFF")
			-- changing the font can clear the title text: put the tab name back
			local view = IBCHAT_Floats[i]
			if view ~= nil and view.tab ~= nil and IBCHAT_Tabs[view.tab] ~= nil then
				tt:SetText(IBCHAT_TABNAME.Clamp(IBCHAT_Tabs[view.tab].name))
			end
			tt:Show(true)
		end
		local fl = Component.GetWidget("IBChatFloatList" .. i)
		if fl ~= nil then fl:SetDims("left:0; right:100%; top:" .. (titleH + 2) .. "; bottom:100%-2") end
	end
	for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewLayout(v) end
	IBCHAT_UpdateTabBar(true)
end

-- ---------- tab bar ----------
local IBCHAT_TabBarPending = false
-- force = true: the player changed the tabs (added, switched, renamed,
-- removed, docked / undocked), so redraw now even while typing.
IBCHAT_UpdateTabBar = function (force)
	if not IBCHAT_Loaded then return end
	-- Showing / moving / hiding the tab buttons while our input is open can
	-- take the keyboard away from the text box (the input mode change to
	-- "cursor" when typing starts runs this through IBCHAT_DragOnModeChanged).
	if IBCHAT_Typing and not force then
		IBCHAT_TabBarPending = true
		return
	end
	if force then IBCHAT_TabBarPending = false end
	-- width of the tab bar
	local barW = 800
	local tabsGroup = Component.GetWidget("IBChatTabs")
	if tabsGroup ~= nil then
		local b = tabsGroup:GetBounds()
		if type(b) == "table" and type(b.width) == "number" and b.width > 50 then barW = b.width end
	end
	-- natural width of each docked tab = text width + padding
	local slots = {}
	for i, tab in ipairs(IBCHAT_Tabs) do
		if tab.docked then table.insert(slots, { i = i, tab = tab }) end
	end
	local widths = {}
	local total = 0
	for s, e in ipairs(slots) do
		local tx = Component.GetWidget("IBChatTabText" .. s)
		if tx ~= nil then tx:SetText(IBCHAT_TABNAME.Clamp(e.tab.name)) end
		local tw = nil
		-- Measure the tab's own name directly (testString, clipping=false).
		-- GetTextDims() with no arguments can still report the width of the
		-- text this slot showed before (old name, or the tab that was in this
		-- slot before a reorder), which left stale tab widths.
		local tname = IBCHAT_TABNAME.Clamp(e.tab.name)
		if tx ~= nil and tx.GetTextDims ~= nil then
			local d = tx:GetTextDims(tname, false)
			if not (type(d) == "table" and type(d.width) == "number" and d.width > 0) then d = tx:GetTextDims() end
			if type(d) == "table" and type(d.width) == "number" and d.width > 0 then tw = d.width end
		end
		if tw == nil then tw = string.len(IBCHAT_TABNAME.Clamp(e.tab.name)) * 6 * (IBCHAT_HeaderFontSize or 10) / 10 end   -- fallback estimate
		local w = math.max(IBCHAT_TAB_MIN_W, math.ceil(tw) + IBCHAT_HeaderPad())
		-- max tab width: 140 px at Header Font Size 12, scaled with the header font
		w = math.min(w, math.floor(IBCHAT_TABNAME.maxWidth * (IBCHAT_HeaderFontSize or 12) / 12 + 0.5))
		widths[s] = w
		total = total + w
	end
	local n = #slots
	local rightReserve = (IBCHAT_BETTER ~= nil and IBCHAT_BETTER.HeaderRightReserve ~= nil) and IBCHAT_BETTER.HeaderRightReserve(IBCHAT_HeaderBarH()) or 0
	local avail = barW - 4 - IBCHAT_DRAG_STRIP - rightReserve - math.floor(IBCHAT_PLUS_W * IBCHAT_HeaderFontSize / 10 + 0.5) - IBCHAT_TAB_GAP - math.max(0, n - 1) * IBCHAT_TAB_GAP
	local scale = 1
	if total > avail and total > 0 then scale = math.max(0.2, avail / total) end

	local x = 2
	for s, e in ipairs(slots) do
		local i, tab = e.i, e.tab
		local g = Component.GetWidget("IBChatTabSlot" .. s)
		local w = math.floor(widths[s] * scale)
		if g ~= nil then
			g:Show(true)
			g:SetDims("left:" .. x .. "; width:" .. w .. "; top:0; height:" .. IBCHAT_HeaderBarH())
			local bg = Component.GetWidget("IBChatTabBg" .. s)
			local tx = Component.GetWidget("IBChatTabText" .. s)
			if i == IBCHAT_ActiveTab then
				bg:SetParam("tint", "#2D5F86")
				tx:SetTextColor("#FFFFFF")
			elseif tab.unread then
				bg:SetParam("tint", "#8A6A1A")   -- unread messages on this tab
				tx:SetTextColor("#FFE08A")
			else
				bg:SetParam("tint", "#1C2A38")
				tx:SetTextColor("#B8B8B8")
			end
			tab.slot = s
		end
		x = x + w + IBCHAT_TAB_GAP
	end
	for s = n + 1, IBCHAT_MAX_TABS do
		local g = Component.GetWidget("IBChatTabSlot" .. s)
		if g ~= nil then g:Hide() end
	end
	local plus = Component.GetWidget("IBChatPlusGroup")
	if plus ~= nil then
		plus:SetDims("left:" .. (x + 2) .. "; width:" .. math.floor(IBCHAT_PLUS_W * IBCHAT_HeaderFontSize / 10 + 0.5) .. "; top:0; height:" .. IBCHAT_HeaderBarH())
		plus:Show(#IBCHAT_Tabs < IBCHAT_MAX_TABS)
	end
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.LayoutHeaderButtons ~= nil then IBCHAT_BETTER.LayoutHeaderButtons(IBCHAT_HeaderBarH()) end
end

-- Lay the tab bar out again a moment later, in case the game finishes
-- updating text sizes on the next frame (after rename / reorder / dock).
IBCHAT_TABNAME.Relayout = function ()
	if IBCHAT_UpdateTabBar ~= nil then IBCHAT_UpdateTabBar(true) end
end
IBCHAT_TABNAME.RelayoutSoon = function ()
	if callback == nil then return end
	callback(IBCHAT_TABNAME.Relayout, nil, 0.01)
	callback(IBCHAT_TABNAME.Relayout, nil, 0.05)
	callback(IBCHAT_TABNAME.Relayout, nil, 0.15)
end

-- slot number -> tab index
local function IBCHAT_TabForSlot(slot)
	for i, tab in ipairs(IBCHAT_Tabs) do
		if tab.docked and tab.slot == slot then return i end
	end
	return nil
end

-- ---------- floating windows ----------
local function IBCHAT_FloatForTab(tabIndex)
	for i = 1, IBCHAT_MAX_FLOATS do
		if IBCHAT_Floats[i] ~= nil and IBCHAT_Floats[i].tab == tabIndex then return i end
	end
	return nil
end

IBCHAT_RefreshFloats = function ()
	local used = {}
	-- Pass 1: tabs that already have a window keep it; otherwise use the
	-- window saved for this tab (undockSlot). Pass 2: the rest (older saves)
	-- take the lowest free window. So docking one window never moves another.
	local pending = {}
	local function freeSlot(k)
		return IBCHAT_Floats[k] ~= nil and IBCHAT_Floats[k].tab == nil and not used[k]
	end
	for i, tab in ipairs(IBCHAT_Tabs) do
		if not tab.docked then
			local f = IBCHAT_FloatForTab(i)
			if f == nil and type(tab.undockSlot) == "number" and freeSlot(tab.undockSlot) then
				f = tab.undockSlot
			end
			if f ~= nil then used[f] = true; tab.undockSlot = f else table.insert(pending, i) end
		else
			tab.undockSlot = nil
		end
	end
	for _, i in ipairs(pending) do
		local tab = IBCHAT_Tabs[i]
		if not tab.docked then
			local f = nil
			for k = 1, IBCHAT_MAX_FLOATS do
				if freeSlot(k) then f = k break end
			end
			if f ~= nil then used[f] = true; tab.undockSlot = f end
			if f ~= nil then
				local view = IBCHAT_Floats[f]
				local changed = view.tab ~= i
				view.tab = i
				view.TITLE:SetText(IBCHAT_TABNAME.Clamp(tab.name))
				if IBCHAT_Enabled and IBCHAT_ShouldShow() and not IBCHAT_Fostered then view.FRAME:Show(true) else view.FRAME:Show(false) end
				if changed then IBCHAT_ViewRebuild(view) end
			else
				tab.docked = true
			end
		end
	end
	for i, tab in ipairs(IBCHAT_Tabs) do
		if not tab.docked and type(tab.undockSlot) == "number" and used[tab.undockSlot] then
			local f = tab.undockSlot
			if IBCHAT_Floats[f] ~= nil then
				local view = IBCHAT_Floats[f]
				local changed = view.tab ~= i
				view.tab = i
				view.TITLE:SetText(IBCHAT_TABNAME.Clamp(tab.name))
				if IBCHAT_Enabled and IBCHAT_ShouldShow() and not IBCHAT_Fostered then view.FRAME:Show(true) else view.FRAME:Show(false) end
				if changed then IBCHAT_ViewRebuild(view) end
			else
				-- no free window: keep the tab docked
				tab.docked = true
			end
		end
	end
	for k = 1, IBCHAT_MAX_FLOATS do
		local view = IBCHAT_Floats[k]
		if view ~= nil and not used[k] then
			view.tab = nil
			view.FRAME:Show(false)
		end
	end
end
-- after undocking / docking or restoring undocked tabs, re-apply the header font
-- and put the undocked window titles back (changing the font can clear them)
IBCHAT_RefreshFloatsAfterHeader = IBCHAT_RefreshFloats
IBCHAT_RefreshFloats = function ()
	IBCHAT_RefreshFloatsAfterHeader()
	if IBCHAT_TABOPT ~= nil then IBCHAT_TABOPT.ApplyLook() end
	if IBCHAT_ApplyHeaderFont ~= nil then IBCHAT_ApplyHeaderFont() end
end

-- ---------- tab actions ----------
-- After the player clicked a tab or + while typing: keep typing, keep the
-- typed text, and give the text box the keyboard back if the tab redraw took it.
function IBCHAT_KeepTypingAfterTabAction()
	if not IBCHAT_Typing then return end
	if IBCHAT_HasInputFocus ~= nil and IBCHAT_HasInputFocus() then return end
	if IBCHAT_CanAutoRefocus ~= nil then
		local ok = IBCHAT_CanAutoRefocus()
		if not ok then return end
	end
	IBCHAT_TakeFocus()
end

local function IBCHAT_SelectTab(i)
	local tab = IBCHAT_Tabs[i]
	if tab == nil or not tab.docked then return end
	IBCHAT_ActiveTab = i
	tab.unread = false
	IBCHAT_MainView.tab = i
	IBCHAT_ViewRebuild(IBCHAT_MainView)
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.ApplyScales ~= nil then IBCHAT_BETTER.ApplyScales() end
	IBCHAT_UpdateTabBar(true)
	IBCHAT_KeepTypingAfterTabAction()
	IBCHAT_SaveTabs()
end

function IBChat_OnTabClick(args)
	local slot = tonumber(args.widget:GetTag())
	local i = slot and IBCHAT_TabForSlot(slot)
	if i ~= nil then IBCHAT_SelectTab(i) end
end

function IBChat_OnPlusClick()
	if #IBCHAT_Tabs >= IBCHAT_MAX_TABS then
		IBCHAT_System("You can have up to " .. IBCHAT_MAX_TABS .. " chat tabs.")
		return
	end
	local n = #IBCHAT_Tabs + 1
	table.insert(IBCHAT_Tabs, { name = "Tab " .. n, groups = {}, docked = true, unread = false })
	IBCHAT_UpdateTabBar(true)
	IBCHAT_SelectTab(#IBCHAT_Tabs)
end

-- ---------- tab menu ----------

-- Forward declaration of the player menu's name (set further down). A local is
-- only visible below its declaration, so without this IBCHAT_MenuKeepsCursor
-- read a global that is always nil and never saw the player menu open.
local IBCHAT_PlayerMenuName

-- true while a tab menu, player menu, Rename Tab or Copy Name box is open
function IBCHAT_MenuKeepsCursor()
	if IBCHAT_MenuTab ~= nil then return true end
	if IBCHAT_PlayerMenuName ~= nil then return true end
	if IBCHAT_CopyOpen then return true end
	if IBCHAT_RenameIsOpen ~= nil and IBCHAT_RenameIsOpen() then return true end
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.AnyPopupOpen ~= nil and IBCHAT_BETTER.AnyPopupOpen() then return true end
	return false
end
IBCHAT_CursorHeldForMenu = false

-- Right-click while typing: close typing but keep the cursor on for the menu.
-- Give the keyboard back to the chat input after a menu, the Rename Tab box
-- or the Copy Name box, if chat was being typed in.
function IBCHAT_RefocusTypingAfterPopup()
	if not IBCHAT_Typing then return end
	IBCHAT_INPUT:Show(true)
	IBCHAT_TakeFocus()
	callback(function()
		if IBCHAT_Typing and not IBCHAT_MenuKeepsCursor() and not IBCHAT_HasInputFocus() then
			IBCHAT_TakeFocus()
		end
	end, nil, 0.1)
end

-- Right-click while typing: keep the chat input open (MadBuffoon: keep it open
-- when renaming a tab, undocking a tab and closing the copy window) and keep
-- the cursor on for the menu.
local function IBCHAT_CloseTypingForMenu()
	if IBCHAT_Typing then
		IBCHAT_CursorHeldForMenu = true
		-- keep the cursor on without ever switching to game mode in between
		Component.SetInputMode("cursor")
		-- the game can still drop cursor mode shortly after the text box lost
		-- the keyboard: put it back while the menu is open
		for _, d in ipairs({ 0.1, 0.25, 0.5 }) do
			callback(IBCHAT_KeepMenuCursor, nil, d)
		end
	elseif IBCHAT_GlobalCursor then
		-- opened a right-click menu while holding the cursor keybind: keep cursor on
		-- even if the player lets go of the cursor key before clicking a menu row
		IBCHAT_CursorHeldForMenu = true
		Component.SetInputMode("cursor")
	end
	if IBCHAT_CursorHeldForMenu then Component.SetInputMode("cursor") end
end

function IBCHAT_KeepMenuCursor()
	if not IBCHAT_CursorHeldForMenu then return end
	if IBCHAT_MenuKeepsCursor ~= nil and not IBCHAT_MenuKeepsCursor() then return end
	if Component.GetInputMode() ~= "cursor" then
		Component.SetInputMode("cursor")
	end
end

-- A menu closed: if typing was closed for it, give the mouse back now,
-- unless another menu / popup is still open.
function IBCHAT_ReleaseMenuCursor()
	if IBCHAT_MenuKeepsCursor() or IBCHAT_MenuToRename then return end
	if IBCHAT_Typing then
		-- a menu closed (menu row, Esc, or a click outside it) while chat was
		-- being typed in: keep the chat input open and give it the keyboard back,
		-- even if the menu was open for a while or the cursor mode dipped
		IBCHAT_CursorHeldForMenu = false
		IBCHAT_LeftCursorWhileTyping = false
		IBCHAT_RefocusTypingAfterPopup()
		IBCHAT_UpdateClickOutside()
		return
	end
	if not IBCHAT_CursorHeldForMenu then return end
	IBCHAT_CursorHeldForMenu = false
	if IBCHAT_CORE ~= nil and IBCHAT_CORE.CursorKeyHeld ~= nil and IBCHAT_CORE.CursorKeyHeld() then
		return
	end
	Component.SetInputMode(nil)
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil and not IBCHAT_GlobalCursor then
		IBCHAT_FRAME:SetInteractable(false)
	end
end

local function IBCHAT_CloseMenu()
	IBCHAT_MenuTab = nil
	if IBCHAT_MENU ~= nil then IBCHAT_MENU:Show(false) end
	if IBCHAT_CATCHER ~= nil then IBCHAT_CATCHER:Show(false) end
	if IBCHAT_ClosePlayerMenu ~= nil then IBCHAT_ClosePlayerMenu() end
	if IBCHAT_BETTER ~= nil then
		if IBCHAT_BETTER.CloseSettings ~= nil then IBCHAT_BETTER.CloseSettings() end
		if IBCHAT_BETTER.CloseShare ~= nil then IBCHAT_BETTER.CloseShare() end
		if IBCHAT_BETTER.CloseItemPopup ~= nil then IBCHAT_BETTER.CloseItemPopup() end
	end
	IBCHAT_ReleaseMenuCursor()
end

local function IBCHAT_UpdateMenu()
	local tab = IBCHAT_Tabs[IBCHAT_MenuTab or 0]
	if tab == nil then return end
	for i, g in ipairs(IBCHAT_GROUPS) do
		local check = Component.GetWidget("IBChatMenuCheck" .. i)
		if check ~= nil then check:Show(tab.groups[g.key] == true) end
	end
	local dockText = Component.GetWidget("IBChatMenuActionText2")
	if dockText ~= nil then dockText:SetText(tab.docked and "Undock Window" or "Dock to Main Chat") end
	local closeGroup = Component.GetWidget("IBChatMenuAction3")
	if closeGroup ~= nil then closeGroup:Show(#IBCHAT_Tabs > 1) end
	if IBCHAT_TABOPT ~= nil then IBCHAT_TABOPT.UpdateMenu() end
end

local function IBCHAT_OpenMenu(tabIndex)
	if tabIndex == nil or IBCHAT_Tabs[tabIndex] == nil then return end
	IBCHAT_MenuTab = tabIndex
	IBCHAT_UpdateMenu()
	local x, y = 100, 100
	if Component.GetCursorPos ~= nil then x, y = Component.GetCursorPos() end
	-- keep the whole menu on screen (the main chat is at the bottom)
	local sw, sh = 1920, 1080
	if Component.GetScreenSize ~= nil then
		local w, h = Component.GetScreenSize()
		if type(w) == "number" and w > 0 then sw = w end
		if type(h) == "number" and h > 0 then sh = h end
	end
	if x + IBCHAT_MENU_W > sw - 10 then x = sw - 10 - IBCHAT_MENU_W end
	if y + IBCHAT_MENU_H > sh - 10 then y = sh - 10 - IBCHAT_MENU_H end
	if x < 0 then x = 0 end
	if y < 0 then y = 0 end
	IBCHAT_MENU:SetDims(string.format("left:%d; top:%d; width:%d; height:%d", math.floor(x), math.floor(y), IBCHAT_MENU_W, IBCHAT_MENU_H))
	IBCHAT_SetMenuLabels()
	IBCHAT_CATCHER:Show(true)
	IBCHAT_MENU:Show(true)
	IBCHAT_MarkMenuOpened()
	IBCHAT_UpdateClickOutside()
end

function IBChat_OnTabRightClick(args)
	IBCHAT_CloseTypingForMenu()
	local slot = tonumber(args.widget:GetTag())
	IBCHAT_OpenMenu(slot and IBCHAT_TabForSlot(slot))
end

function IBChat_OnFloatRightClick(args)
	IBCHAT_CloseTypingForMenu()
	local f = tonumber(args.widget:GetTag())
	if f ~= nil and IBCHAT_Floats[f] ~= nil then IBCHAT_OpenMenu(IBCHAT_Floats[f].tab) end
end

-- The right-click that opens a menu can also reach the click-catcher behind it
-- (for example when the button is released after the catcher appeared). Ignore
-- "clicked outside" for a moment after a menu opens, so the menu stays open.
IBCHAT_MenuOpenedAt = nil
function IBCHAT_MarkMenuOpened()
	IBCHAT_MenuOpenedAt = IBCHAT_Now()
end
function IBChat_OnMenuOutside()
	if IBCHAT_MenuOpenedAt ~= nil then
		local now = IBCHAT_Now()
		if now ~= nil and now - IBCHAT_MenuOpenedAt < 300 then
			return
		end
	end
	IBCHAT_CloseMenu()
end

function IBChat_OnMenuChannelClick(args)
	local row = tonumber(args.widget:GetTag())
	local tab = IBCHAT_Tabs[IBCHAT_MenuTab or 0]
	local g = row and IBCHAT_GROUPS[row]
	if tab == nil or g == nil then return end
	tab.groups[g.key] = not tab.groups[g.key]
	IBCHAT_UpdateMenu()
	-- live update the tab's messages
	if IBCHAT_MainView.tab == IBCHAT_MenuTab then IBCHAT_ViewRebuild(IBCHAT_MainView) end
	local f = IBCHAT_FloatForTab(IBCHAT_MenuTab)
	if f ~= nil then IBCHAT_ViewRebuild(IBCHAT_Floats[f]) end
	IBCHAT_SaveTabs()
end

-- Check All / Uncheck All: set every channel toggle of the menu's tab
function IBChat_OnMenuAllChannels(args)
	local tab = IBCHAT_Tabs[IBCHAT_MenuTab or 0]
	if tab == nil then return end
	local on = args.widget:GetTag() == "on"
	for _, g in ipairs(IBCHAT_GROUPS) do tab.groups[g.key] = on end
	IBCHAT_UpdateMenu()
	-- live update the tab's messages
	if IBCHAT_MainView.tab == IBCHAT_MenuTab then IBCHAT_ViewRebuild(IBCHAT_MainView) end
	local f = IBCHAT_FloatForTab(IBCHAT_MenuTab)
	if f ~= nil then IBCHAT_ViewRebuild(IBCHAT_Floats[f]) end
	IBCHAT_SaveTabs()
end

local function IBCHAT_DockToggle(i)
	local tab = IBCHAT_Tabs[i]
	if tab == nil then return end
	local wasDocked = tab.docked
	local usedBefore = {}
	for k = 1, IBCHAT_MAX_FLOATS do
		if IBCHAT_Floats[k] ~= nil and IBCHAT_Floats[k].tab ~= nil then usedBefore[k] = true end
	end
	if tab.docked then
		-- undock, unless it is the last docked tab or no floating window is free
		local docked = 0
		for _, t in ipairs(IBCHAT_Tabs) do if t.docked then docked = docked + 1 end end
		local free = 0
		for k = 1, IBCHAT_MAX_FLOATS do if IBCHAT_Floats[k] ~= nil and IBCHAT_Floats[k].tab == nil then free = free + 1 end end
		if docked <= 1 then
			IBCHAT_System("The last tab in the main chat window cannot be undocked.")
			return
		end
		if free == 0 then
			IBCHAT_System("Only " .. IBCHAT_MAX_FLOATS .. " chat tabs can be undocked at the same time.")
			return
		end
		tab.docked = false
		if IBCHAT_ActiveTab == i then
			for j, t in ipairs(IBCHAT_Tabs) do
				if t.docked then IBCHAT_ActiveTab = j break end
			end
		end
	else
		tab.docked = true
		IBCHAT_ActiveTab = i
		tab.unread = false
	end
	IBCHAT_RefreshFloats()
	IBCHAT_UpdateTabBar(true)
	IBCHAT_MainView.tab = IBCHAT_ActiveTab
	IBCHAT_ViewRebuild(IBCHAT_MainView)
	IBCHAT_SaveTabs()
	IBCHAT_TABNAME.RelayoutSoon()   -- dock / undock changes which tabs are on the bar
	-- newly undocked (right-click menu or drag): keep the window in front,
	-- and if it was not placed by a drag, keep it clear of the main window
	if wasDocked and not tab.docked then
		for k = 1, IBCHAT_MAX_FLOATS do
			local v = IBCHAT_Floats[k]
			if v ~= nil and v.tab ~= nil and not usedBefore[k] and IBCHAT_SPAWN ~= nil then
				if IBCHAT_SPAWN.menuUndock then IBCHAT_SPAWN.PlaceClear(k, false) end
			end
		end
		if IBCHAT_LAYER ~= nil then IBCHAT_LAYER.RaiseFloats() end
	end
end

function IBChat_OnMenuDockToggle()
	local i = IBCHAT_MenuTab
	IBCHAT_CloseMenu()
	IBCHAT_SPAWN.menuUndock = true
	if i ~= nil then IBCHAT_DockToggle(i) end
	IBCHAT_SPAWN.menuUndock = false
	-- undocking / docking shows or hides a floating window, which can take the
	-- keyboard: keep typing and give the chat input the keyboard back
	IBCHAT_KeepTypingAfterTabAction()
	IBCHAT_LAYER.RaiseFloats()
end

local function IBCHAT_CloseTab(i)
	if #IBCHAT_Tabs <= 1 or IBCHAT_Tabs[i] == nil then return end
	table.remove(IBCHAT_Tabs, i)
	-- fix floating window tab numbers
	for k = 1, IBCHAT_MAX_FLOATS do
		local v = IBCHAT_Floats[k]
		if v ~= nil and v.tab ~= nil then
			if v.tab == i then v.tab = nil elseif v.tab > i then v.tab = v.tab - 1 end
		end
	end
	if IBCHAT_ActiveTab == i or IBCHAT_Tabs[IBCHAT_ActiveTab] == nil or not IBCHAT_Tabs[IBCHAT_ActiveTab].docked then
		IBCHAT_ActiveTab = 1
		for j, t in ipairs(IBCHAT_Tabs) do if t.docked then IBCHAT_ActiveTab = j break end end
	elseif IBCHAT_ActiveTab > i then
		IBCHAT_ActiveTab = IBCHAT_ActiveTab - 1
	end
	local anyDocked = false
	for _, t in ipairs(IBCHAT_Tabs) do if t.docked then anyDocked = true end end
	if not anyDocked then IBCHAT_Tabs[1].docked = true IBCHAT_ActiveTab = 1 end
	IBCHAT_RefreshFloats()
	IBCHAT_UpdateTabBar(true)
	IBCHAT_MainView.tab = IBCHAT_ActiveTab
	IBCHAT_ViewRebuild(IBCHAT_MainView)
	IBCHAT_SaveTabs()
end

function IBChat_OnMenuClose()
	local i = IBCHAT_MenuTab
	IBCHAT_CloseMenu()
	if i ~= nil then IBCHAT_CloseTab(i) end
end

-- ---------- rename ----------
function IBChat_OnMenuRename()
	local i = IBCHAT_MenuTab
	IBCHAT_MenuToRename = true
	IBCHAT_CloseMenu()
	IBCHAT_MenuToRename = false
	if i == nil then return end
	IBCHAT_RenameTab = i
	-- remember whether the cursor was already showing before the rename box
	IBCHAT_RenameWasCursor = IBCHAT_GlobalCursor
	IBCHAT_RENAME_INPUT:SetText(IBCHAT_Tabs[i].name or "")
	IBCHAT_RENAME:Show(true)
	IBCHAT_UpdateClickOutside()
	Component.SetInputMode("cursor")
	Component.SetTextInput(IBCHAT_RENAME_INPUT)
	IBCHAT_RENAME_INPUT:SetFocus()
	-- labels in white, set from Lua so they always show
	local title = Component.GetWidget("IBChatRenameTitle")
	if title ~= nil then title:SetText("Rename Tab") title:SetTextColor("#FFFFFF") end
	local save = Component.GetWidget("IBChatRenameSaveText")
	if save ~= nil then save:SetText("Save") save:SetTextColor("#FFFFFF") end
	local cancel = Component.GetWidget("IBChatRenameCancelText")
	if cancel ~= nil then cancel:SetText("Cancel") cancel:SetTextColor("#FFFFFF") end
end

IBCHAT_RenameIsOpen = function() return IBCHAT_RenameTab ~= nil end
IBCHAT_CloseRename = function()
	IBCHAT_RenameTab = nil
	IBCHAT_RENAME:Show(false)
	IBCHAT_UpdateClickOutside()
	IBCHAT_CursorHeldForMenu = false
	if IBCHAT_RENAME_INPUT.HasFocus == nil or IBCHAT_RENAME_INPUT:HasFocus() then IBCHAT_RENAME_INPUT:ReleaseFocus() end
	Component.SetTextInput(nil)
	if IBCHAT_Typing then
		-- chat was being typed in: keep the chat input open and focused
		IBCHAT_RefocusTypingAfterPopup()
	else
		-- Always release InfoBucket's own cursor lock (same as stock chat
		-- LeaveChatMode). Calling SetInputMode("cursor") here locked the mouse on
		-- after the box closed. nil lets Alt / the game decide the cursor again.
		Component.SetInputMode(nil)
	end
	if IBCHAT_UpdateWedges ~= nil then IBCHAT_UpdateWedges() end
	IBCHAT_ShowWaitingMessages()   -- show messages that arrived while the box was open
	-- Enter that closed the rename box can also fire begin-chat:
	-- ignore those for a moment, same as after closing chat.
	IBCHAT_ClosedAt = IBCHAT_Now()
end

function IBChat_OnRenameSubmit(args)
	local i = IBCHAT_RenameTab
	local name = IBCHAT_Trim(IBCHAT_RENAME_INPUT:GetText() or "")
	if i ~= nil and IBCHAT_Tabs[i] ~= nil and name ~= "" then
		IBCHAT_Tabs[i].name = IBCHAT_TABNAME.Clamp(name)   -- at most 16 characters
		IBCHAT_UpdateTabBar(true)
		IBCHAT_TABNAME.RelayoutSoon()
		IBCHAT_RefreshFloats()
		IBCHAT_SaveTabs()
	end
	IBCHAT_CloseRename()
end

function IBChat_OnRenameCancel()
	IBCHAT_CloseRename()
end

-- ---------- floating window scrolling ----------
function IBChat_OnFloatScroll(args)
	local f = nil
	if type(args) == "table" and args.widget ~= nil and args.widget.GetTag ~= nil then f = tonumber(args.widget:GetTag()) end
	local view = IBCHAT_ScrollTarget(IBCHAT_FloatUnderCursor() or (f and IBCHAT_Floats[f]))
	if view == nil then return end
	IBCHAT_ScrollDbg("undocked list", args, view)
	IBCHAT_ScrollView(view, IBCHAT_WheelAmount(args))
end

function IBChat_OnFloatJumpClick(args)
	local f = tonumber(args.widget:GetTag())
	local view = f and IBCHAT_Floats[f]
	if view == nil then return end
	IBCHAT_JumpToBottom(view)
end

-- Menu labels: set them from Lua in white, so they always show.
function IBCHAT_SetMenuLabels()
	-- Tab Style labels: set from Lua like the other menu labels
	if IBCHAT_TABOPT ~= nil and IBCHAT_TABOPT.SetLabels ~= nil then IBCHAT_TABOPT.SetLabels() end
	for i, g in ipairs(IBCHAT_GROUPS) do
		local t = Component.GetWidget("IBChatMenuLabel" .. i)
		if t ~= nil then t:SetText(g.label) t:SetTextColor("#FFFFFF") end
	end
	-- not ipairs: it would stop at the nil entry for action 2
	local labels = { "Rename Tab", nil, "Remove Tab" }
	for i = 1, 3 do
		local label = labels[i]
		local t = Component.GetWidget("IBChatMenuActionText" .. i)
		if t ~= nil then
			if label ~= nil then t:SetText(label) end
			if i == 3 then t:SetTextColor("#FF7777") else t:SetTextColor("#FFFFFF") end
		end
	end
end

-- Called from IBChat_OnComponentLoad

-- Show a new message in the main window and every undocked window whose
-- tab lets its channel through, and mark the other tabs as unread.
IBCHAT_RouteRecord = function (rec)
	if IBCHAT_MainView == nil then return end
	-- Do not create / move / remove message widgets while a text box has the
	-- keyboard (input mode "cursor", e.g. typing in the base game chat input
	-- in our input strip): changing widgets can drop the input focus.
	-- The messages are shown as soon as typing ends.
	-- Only hold messages while the player is typing, or while the Rename Tab
	-- or Copy Name text box is open (changing message widgets can drop the
	-- text box focus). Cursor mode alone (Alt cursor, or cursor left on after
	-- a popup closed) must NOT hold them: that stopped the chat updating live.
	-- While the Rename Tab or Copy Name text box is open, still hold them.
	-- While the player is typing in the chat input, show them right away
	-- (like scrolling and tab switching already do while typing).
	if IBCHAT_TextBoxOpen() then
		IBCHAT_MessagesWaiting = true
		table.insert(IBCHAT_WaitingRecords, rec)
		return
	end
	local shown = {}
	local was = IBCHAT_ScrollLayout
	if IBCHAT_Typing then IBCHAT_ScrollLayout = true end   -- allow the layout while typing
	for _, v in ipairs(IBCHAT_AllViews()) do
		local tab = IBCHAT_Tabs[v.tab or 0]
		if IBCHAT_TabShows(tab, rec.channel) then
			IBCHAT_ViewAddRecord(v, rec, true)
			IBCHAT_ViewLayout(v)
			if IBCHAT_FadeWake ~= nil then IBCHAT_FadeWake(v) end
		end
		shown[v.tab or 0] = true
	end
	IBCHAT_ScrollLayout = was
	IBCHAT_MarkUnread(rec, shown)
	-- showing the new lines can take the keyboard away: give it back,
	-- keeping the typed text (same as after scrolling while typing)
	if IBCHAT_Typing and IBCHAT_RefocusAfterScroll ~= nil then IBCHAT_RefocusAfterScroll() end
end

-- Mark inactive docked tabs that receive this message as unread.
-- Our own messages never mark other tabs as unread.
function IBCHAT_MarkUnread(rec, shown)
	if rec.fromSelf or IBCHAT_OptUnread == false then return end
	shown = shown or {}
	local changed = false
	for i, tab in ipairs(IBCHAT_Tabs) do
		if tab.docked and i ~= IBCHAT_ActiveTab and not shown[i] and IBCHAT_TabShows(tab, rec.channel) then
			if not tab.unread then tab.unread = true changed = true end
		end
	end
	if changed then IBCHAT_UpdateTabBar() end
end

-- Messages held while typing: mark unread now that they are shown.
function IBCHAT_FlushWaitingUnread()
	local list = IBCHAT_WaitingRecords
	IBCHAT_WaitingRecords = {}
	for _, rec in ipairs(list) do
		local shown = {}
		for _, v in ipairs(IBCHAT_AllViews()) do shown[v.tab or 0] = true end
		IBCHAT_MarkUnread(rec, shown)
	end
end

-- ---------- click outside the chat closes the input ----------
-- The full-screen catcher (IBChatClickOutsideFrame, far behind everything)
-- is shown only while typing, and only while no tab menu, player menu,
-- Rename Tab or Copy Name box is open and the chat is not borrowed by the
-- Lobby / Garage / New You / Crafting screen.
local IBCHAT_CLICKOUTSIDE = nil

IBCHAT_UpdateClickOutside = function ()
	if IBCHAT_CLICKOUTSIDE == nil then return end
	local show = IBCHAT_Typing and not IBCHAT_Fostered
	if show and IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor() then show = false end
	if show and not IBCHAT_ShouldShow() then show = false end
	IBCHAT_CLICKOUTSIDE:Show(show and true or false)
end

function IBChat_OnClickOutside()
	if not IBCHAT_Typing then
		if IBCHAT_CLICKOUTSIDE ~= nil then IBCHAT_CLICKOUTSIDE:Show(false) end
		return
	end
	if IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor() then return end
	if IBCHAT_CLICKOUTSIDE ~= nil then IBCHAT_CLICKOUTSIDE:Show(false) end
	IBChat_CloseInput(nil, "click outside")
end

IBCHAT_TabsInit = function ()
	IBCHAT_CLICKOUTSIDE = Component.GetFrame("IBChatClickOutsideFrame")
	if IBCHAT_CLICKOUTSIDE ~= nil then IBCHAT_CLICKOUTSIDE:Show(false) end
	IBCHAT_MENU = Component.GetFrame("IBChatMenu")
	IBCHAT_CATCHER = Component.GetFrame("IBChatMenuCatcher")
	IBCHAT_RENAME = Component.GetFrame("IBChatRename")
	IBCHAT_RENAME_INPUT = Component.GetWidget("IBChatRenameInput")
	IBCHAT_MENU:Show(false)
	IBCHAT_CATCHER:Show(false)
	IBCHAT_RENAME:Show(false)
	if IBCHAT_TABOPT.ImportStandalone ~= nil then IBCHAT_TABOPT.ImportStandalone() end
	IBCHAT_LoadTabs()
	IBCHAT_TABOPT.Load()
	IBCHAT_MainView = { LIST = IBCHAT_LIST, JUMP = IBCHAT_JUMP, JUMPTEXT = Component.GetWidget("IBChatJumpText"), lines = {}, scroll = 0, tab = IBCHAT_ActiveTab }
	for i = 1, IBCHAT_MAX_FLOATS do
		local frame = Component.GetFrame("IBChatFloat" .. i)
		IBCHAT_Floats[i] = {
			FRAME = frame,
			LIST = Component.GetWidget("IBChatFloatList" .. i),
			JUMP = Component.GetWidget("IBChatFloatJump" .. i),
			JUMPTEXT = Component.GetWidget("IBChatFloatJumpText" .. i),
			TITLE = Component.GetWidget("IBChatFloatTitleText" .. i),
			lines = {}, scroll = 0, tab = nil,
		}
		frame:Show(false)
	end
	IBCHAT_UpdateTabBar()
	IBCHAT_RefreshFloats()
	IBCHAT_ViewRebuild(IBCHAT_MainView)
end

-- ##########################################################################
-- Auto-width tabs, click-and-drag moving, corner resize
-- ##########################################################################
-- Moving uses the same method as the HUD editor (lib_InterfaceOptions):
-- on mouse down the frame follows the cursor (SetDims "relative:cursor"),
-- on mouse up it is put back to "relative:screen" and clamped on screen.
-- Resizing cannot use that, so while the corner grip is held a small timer
-- reads Component.GetCursorPos() and changes width / height.


local function IBCHAT_ScreenSize()
	local sw, sh = 1920, 1080
	if Component.GetScreenSize ~= nil then
		local w, h = Component.GetScreenSize()
		if type(w) == "number" and w > 0 then sw = w end
		if type(h) == "number" and h > 0 then sh = h end
	end
	return sw, sh
end

local function IBCHAT_Cursor()
	if Component.GetCursorPos == nil then return nil, nil end
	local x, y = Component.GetCursorPos()
	if type(x) ~= "number" or type(y) ~= "number" then return nil, nil end
	return x, y
end

local function IBCHAT_CursorIsVisible()
	return IBCHAT_GlobalCursor
end

-- Current place and size of a frame in screen pixels.
local function IBCHAT_FrameRect(frame)
	local a, b, c, d = frame:GetBounds()
	local x, y, w, h
	if type(a) == "table" then
		x, y, w, h = a.left, a.top, a.width, a.height
	else
		x, y, w, h = a, b, c, d
	end
	x, y, w, h = tonumber(x), tonumber(y), tonumber(w), tonumber(h)
	if x == nil or y == nil or w == nil or h == nil then return nil end
	return x, y, w, h
end

local function IBCHAT_PlaceFrame(frame, x, y, w, h)
	frame:SetDims(string.format("left:%d; top:%d; width:%d; height:%d", math.floor(x + 0.5), math.floor(y + 0.5), math.floor(w + 0.5), math.floor(h + 0.5)))
end

local IBCHAT_MAIN_DEFAULT_W, IBCHAT_MAIN_DEFAULT_H = 800, 250   -- default IBChat frame in R5Chat.xml
local function IBCHAT_MinSize(key)
	if key == "main" then return 320, 160 end   -- smallest main window size (default stays 800x250)
	return 200, 100
end

local function IBCHAT_FrameForKey(key)
	if key == "main" then return IBCHAT_FRAME end
	local n = tonumber(string.match(key or "", "^float(%d)$"))
	if n ~= nil then return Component.GetFrame("IBChatFloat" .. n) end
	return nil
end

local function IBCHAT_ClampRect(key, x, y, w, h)
	local sw, sh = IBCHAT_ScreenSize()
	local minW, minH = IBCHAT_MinSize(key)
	if w < minW then w = minW end
	if h < minH then h = minH end
	if w > sw then w = sw end
	if h > sh then h = sh end
	if x + w > sw then x = sw - w end
	if y + h > sh then y = sh - h end
	if x < 0 then x = 0 end
	if y < 0 then y = 0 end
	return x, y, w, h
end

-- ---------- saving / restoring place and size ----------
local function IBCHAT_SaveGeom(key)
	local frame = IBCHAT_FrameForKey(key)
	if frame == nil then return end
	local x, y, w, h = IBCHAT_FrameRect(frame)
	if x == nil or w <= 0 or h <= 0 then return end
	Component.SaveSetting("IBChatGeom_" .. key, string.format("%d;%d;%d;%d", math.floor(x + 0.5), math.floor(y + 0.5), math.floor(w + 0.5), math.floor(h + 0.5)))
end

-- ---------- undocked window layer + spawn position ----------
-- Undocked windows: keep them in front of the main chat window.
-- Changing the XML depth (-18, then -20) did not put them in front of IBChat
-- (-19) in game, so the XML now also puts them in the "topmost" layer, the
-- same layer the chat menus use (menus are at -40, so they stay on top).
-- SetDepth repeats that depth from Lua whenever the windows are refreshed.
IBCHAT_LAYER = { floatDepth = -30 }
function IBCHAT_LAYER.RaiseFloats()
	for k = 1, IBCHAT_MAX_FLOATS do
		local v = IBCHAT_Floats[k]
		if v ~= nil and v.FRAME ~= nil and v.FRAME.SetDepth ~= nil then
			v.FRAME:SetDepth(IBCHAT_LAYER.floatDepth)
		end
	end
end

-- Where a newly undocked window goes when it has no saved place, or when its
-- place overlaps the main chat window: just above the main chat window,
-- moved a little to the right for each window slot (1..4), kept on screen.
IBCHAT_SPAWN = { gap = 6, stagger = 28 }
function IBCHAT_SPAWN.Overlaps(ax, ay, aw, ah, bx, by, bw, bh)
	return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah
end
function IBCHAT_SPAWN.PlaceClear(k, force)
	local view = IBCHAT_Floats[k]
	if view == nil or view.FRAME == nil or IBCHAT_FRAME == nil then return false end
	local fx, fy, fw, fh = IBCHAT_FrameRect(view.FRAME)
	local mx, my, mw, mh = IBCHAT_FrameRect(IBCHAT_FRAME)
	if fx == nil or mx == nil or fw <= 0 or fh <= 0 then return false end
	local saved = Component.GetSetting("IBChatGeom_float" .. k)
	local hasSaved = type(saved) == "string" and saved ~= ""
	local overlaps = IBCHAT_SPAWN.Overlaps(fx, fy, fw, fh, mx, my, mw, mh)
	if not force and hasSaved and not overlaps then return false end
	if not force and not hasSaved and not overlaps then
		-- default place is already clear of the main window: keep it
		return false
	end
	local x = mx + (k - 1) * IBCHAT_SPAWN.stagger
	local y = my - fh - IBCHAT_SPAWN.gap
	if y < 0 then
		-- no room above: put it to the right of the main window
		x = mx + mw + IBCHAT_SPAWN.gap + (k - 1) * IBCHAT_SPAWN.stagger
		y = my
	end
	x, y, fw, fh = IBCHAT_ClampRect("float" .. k, x, y, fw, fh)
	if IBCHAT_SPAWN.Overlaps(x, y, fw, fh, mx, my, mw, mh) then
		x = mx + mw + IBCHAT_SPAWN.gap
		y = my - fh - IBCHAT_SPAWN.gap
		if y < 0 then y = my end
		x, y, fw, fh = IBCHAT_ClampRect("float" .. k, x, y, fw, fh)
	end
	IBCHAT_PlaceFrame(view.FRAME, x, y, fw, fh)
	IBCHAT_SaveGeom("float" .. k)
	return true
end
-- after a tab was undocked from the right-click menu: keep its window clear
function IBCHAT_SPAWN.AfterMenuUndock(i)
	local tab = IBCHAT_Tabs[i]
	if tab == nil or tab.docked then return end
	local f = IBCHAT_FloatForTab(i)
	if f ~= nil then IBCHAT_SPAWN.PlaceClear(f, false) end
	IBCHAT_LAYER.RaiseFloats()
end

local function IBCHAT_RestoreGeom(key)
	local frame = IBCHAT_FrameForKey(key)
	if frame == nil then return end
	local saved = Component.GetSetting("IBChatGeom_" .. key)
	if type(saved) ~= "string" then return end
	local x, y, w, h = string.match(saved, "^(%-?%d+);(%-?%d+);(%d+);(%d+)$")
	if x == nil then return end
	x, y, w, h = IBCHAT_ClampRect(key, tonumber(x), tonumber(y), tonumber(w), tonumber(h))
	IBCHAT_PlaceFrame(frame, x, y, w, h)
end

-- Reset the main chat window to its default place and size (Options tick box).
-- Floating windows are left alone.
IBCHAT_RESET = { loaded = false }
function IBCHAT_RESET.Main()
	if IBCHAT_FRAME == nil then return end
	Component.SaveSetting("IBChatGeom_main", nil)
	Component.SaveSetting("FrameDims:IBChat", nil)
	Component.SaveSetting("FrameScale:IBChat", nil)
	if IBCHAT_FRAME.GetInitialDims ~= nil then
		IBCHAT_FRAME:SetDims(IBCHAT_FRAME:GetInitialDims())
	end
	local sw, sh = IBCHAT_ScreenSize()
	local x, y, w, h = IBCHAT_ClampRect("main", 0, sh - 2 - IBCHAT_MAIN_DEFAULT_H, IBCHAT_MAIN_DEFAULT_W, IBCHAT_MAIN_DEFAULT_H)
	IBCHAT_PlaceFrame(IBCHAT_FRAME, x, y, w, h)
	IBCHAT_FRAME:SetParam("ScaleX", 1)
	IBCHAT_FRAME:SetParam("ScaleY", 1)
	IBCHAT_UpdateTabBar()
	IBCHAT_Layout()
	IBCHAT_UpdateWedges()
end

local function IBCHAT_RestoreAllGeom()
	IBCHAT_RestoreGeom("main")
	for i = 1, IBCHAT_MAX_FLOATS do IBCHAT_RestoreGeom("float" .. i) end
	IBCHAT_UpdateTabBar()
	IBCHAT_Layout()
end

-- ---------- resize wedges ----------
-- The wedge is a Group inside each chat window, anchored to the window's
-- lower-right corner (right:100%; bottom:100%), so it needs no position maths.
-- It is the last child of the window. The base game chat is moved into the
-- input strip after we load, and widgets added later can draw on top, so the
-- wedge is moved to the end again (removed and created again) after that.
local IBCHAT_WedgeTimer = nil

local function IBCHAT_WedgeGroup(key)
	return Component.GetWidget("IBChatWedge_" .. key)
end

local function IBCHAT_WindowShown(key)
	if not IBCHAT_ShouldShow() then return false end
	if key ~= "main" then
		local n = tonumber(string.match(key, "^float(%d)$"))
		if n == nil or IBCHAT_Floats[n] == nil or IBCHAT_Floats[n].tab == nil then return false end
	end
	return IBCHAT_FrameForKey(key) ~= nil
end

-- Cursor visible anywhere on screen (Alt mouse mode, base game chat open,
-- Rename Tab open...). Comes from the global ON_INPUT_MODE_CHANGED event.
local function IBCHAT_CursorIsVisible()
	return IBCHAT_GlobalCursor
end

-- Called right before our text box takes the keyboard: the cursor will be on,
-- so show the wedges now. Nothing touches them again until typing ends.
IBCHAT_ShowWedgesForTyping = function ()
	if not IBCHAT_Loaded or IBCHAT_UpdateWedges == nil then return end
	IBCHAT_GlobalCursor = true
	local wasTyping = IBCHAT_Typing
	IBCHAT_Typing = false
	IBCHAT_UpdateWedges()
	IBCHAT_Typing = wasTyping
end

IBCHAT_UpdateWedges = function ()
	if not IBCHAT_Loaded then return end
	-- While our input is open, never touch the corner widgets: showing /
	-- hiding widgets in the same window can take the keyboard away from the
	-- text box (Space then reaches the game and the character jumps).
	if IBCHAT_Typing then return end
	local vis = IBCHAT_CursorIsVisible()
	local keys = { "main", "float1", "float2", "float3", "float4" }
	local shownMain = false
	for _, key in ipairs(keys) do
		local wedge = IBCHAT_WedgeGroup(key)
		if wedge ~= nil then
			local show = vis and IBCHAT_WindowShown(key)
			if key == "main" and IBCHAT_Fostered then show = false end
			wedge:Show(show and true or false)
			if key == "main" then shownMain = show and true or false end
		end
	end
end

local function IBCHAT_WedgeTick()
	IBCHAT_UpdateWedges()
	IBCHAT_WedgeTimer:Schedule(0.1)
end

-- ---------- drag state ----------
local IBCHAT_Drag = nil          -- { kind = "move"/"resize", key, frame, ... }
local IBCHAT_ResizeTimer = nil

local function IBCHAT_ResizeTick()
	local d = IBCHAT_Drag
	if d == nil or d.kind ~= "resize" then return end
	local cx, cy = IBCHAT_Cursor()
	if cx ~= nil then
		local w = d.w + (cx - d.cx)
		local h = d.h + (cy - d.cy)
		local x, y
		x, y, w, h = IBCHAT_ClampRect(d.key, d.x, d.y, w, h)
		-- keep the top-left corner where it was
		x, y = d.x, d.y
		local sw, sh = IBCHAT_ScreenSize()
		if x + w > sw then w = sw - x end
		if y + h > sh then h = sh - y end
		IBCHAT_PlaceFrame(d.frame, x, y, w, h)
		IBCHAT_UpdateTabBar()
		IBCHAT_Layout()
		IBCHAT_UpdateWedges()
	end
	IBCHAT_ResizeTimer:Schedule(0.03)
end

local function IBCHAT_FinishDrag()
	local d = IBCHAT_Drag
	if d == nil then return end
	IBCHAT_Drag = nil
	if IBCHAT_ResizeTimer ~= nil then IBCHAT_ResizeTimer:Cancel() end
	if d.kind == "move" then
		d.frame:SetDims("relative:screen")
	end
	local x, y, w, h = IBCHAT_FrameRect(d.frame)
	if x ~= nil then
		local cx, cy, cw, ch = IBCHAT_ClampRect(d.key, x, y, w, h)
		if cx ~= x or cy ~= y or cw ~= w or ch ~= h then IBCHAT_PlaceFrame(d.frame, cx, cy, cw, ch) end
	end
	IBCHAT_UpdateTabBar()
	IBCHAT_Layout()
	IBCHAT_SaveGeom(d.key)
	-- drag a tab off / drop an undocked window back on the tab bar
	if IBCHAT_CORE ~= nil and IBCHAT_CORE.DragEnded ~= nil then IBCHAT_CORE.DragEnded(d) end
end

local function IBCHAT_DragKey(args)
	if type(args) ~= "table" or args.widget == nil then return nil end
	local tag = tostring(args.widget:GetTag() or "")
	if tag == "main" or string.match(tag, "^float%d$") then return tag end
	local n = tonumber(tag)   -- float title bars use the float number as tag
	if n ~= nil then return "float" .. n end
	return nil
end

function IBChat_OnHeaderDown(args)
	-- a FocusBox only gets clicks while the mouse cursor is on screen
	local key = IBCHAT_DragKey(args)
	-- clicking a title bar also picks which window the mouse wheel scrolls
	if IBCHAT_SetScrollWindow ~= nil then
		local n = key and tonumber(string.match(key, "^float(%d)$"))
		if n ~= nil and IBCHAT_Floats[n] ~= nil then
			IBCHAT_SetScrollWindow(IBCHAT_Floats[n], "click on undocked title")
		elseif key == "main" then
			IBCHAT_SetScrollWindow(nil, "click on main title")
		end
	end
	local frame = key and IBCHAT_FrameForKey(key)
	if frame == nil then return end
	if IBCHAT_Drag ~= nil then IBCHAT_FinishDrag() end
	IBCHAT_Drag = { kind = "move", key = key, frame = frame }
	frame:SetDims("relative:cursor")
end

function IBChat_OnResizeDown(args)
	-- a FocusBox only gets clicks while the mouse cursor is on screen
	local key = IBCHAT_DragKey(args)
	local frame = key and IBCHAT_FrameForKey(key)
	if frame == nil then return end
	local cx, cy = IBCHAT_Cursor()
	local x, y, w, h = IBCHAT_FrameRect(frame)
	if cx == nil or x == nil then return end
	if IBCHAT_Drag ~= nil then IBCHAT_FinishDrag() end
	-- start from a pixel position (a frame may still use % positions)
	IBCHAT_PlaceFrame(frame, x, y, w, h)
	IBCHAT_Drag = { kind = "resize", key = key, frame = frame, cx = cx, cy = cy, x = x, y = y, w = w, h = h }
	if IBCHAT_ResizeTimer == nil then
		IBCHAT_ResizeTimer = Callback2.Create()
		IBCHAT_ResizeTimer:Bind(function() IBCHAT_ResizeTick() end)
	end
	IBCHAT_ResizeTimer:Schedule(0.03)
end

function IBChat_OnDragUp(args)
	IBCHAT_FinishDrag()
end

-- Called from the input mode handler: grips only while the cursor is visible,
-- and a drag ends if the cursor disappears.
function IBCHAT_DragOnModeChanged()
	local vis = IBCHAT_CursorIsVisible()
	IBCHAT_UpdateWedges()
	if not vis and IBCHAT_Drag ~= nil then IBCHAT_FinishDrag() end
	if IBCHAT_MainView ~= nil then
		IBCHAT_UpdateTabBar()
	end
end

function IBCHAT_DragInit()
	IBCHAT_RestoreAllGeom()
	IBCHAT_UpdateWedges()
	if IBCHAT_TABOPT ~= nil and IBCHAT_TABOPT.LookSoon ~= nil then IBCHAT_TABOPT.LookSoon() end
	-- keep the wedges on the corners and in sync with cursor visibility
	IBCHAT_WedgeTimer = Callback2.Create()
	IBCHAT_WedgeTimer:Bind(function() IBCHAT_WedgeTick() end)
	IBCHAT_WedgeTimer:Schedule(0.5)
end

local function IBCHAT_WedgeHover(args, hover)
	local key = IBCHAT_DragKey(args)
	if key == nil then return end
	for i = 0, 5 do
		local bar = Component.GetWidget("IBChatWedgeBar_" .. key .. "_" .. i)
		if bar ~= nil then
			if hover then
				bar:SetParam("tint", "#FFFFFF")
			else
				bar:SetParam("tint", (i % 2 == 0) and "#DCEEFF" or "#6FA8DC")
			end
		end
	end
end

function IBChat_OnWedgeEnter(args)
	IBCHAT_WedgeHover(args, true)
end

function IBChat_OnWedgeLeave(args)
	IBCHAT_WedgeHover(args, false)
end


-- ##########################################################################
-- Right-click a player name in chat
-- ##########################################################################
local IBCHAT_PMENU_W = 150
-- ##########################################################################
-- Ignore list (right-click a name -> Ignore, plus /ignore,
-- /unignore, /ignorelist, /ignoreclear).
-- Uses the same saved list as the base game chat and the Friends panel:
-- "IGNORE_LIST_<your name>", a table [lower-case name] = name as typed.
-- ##########################################################################
IBCHAT_IGNORE = {}

function IBCHAT_IGNORE.Norm(name)
	if type(name) ~= "string" then return nil end
	name = string.gsub(name, "^%s+", "")
	name = string.gsub(name, "%s+$", "")
	-- drop an army / clan tag in front of the name, like "[TAG] Bob"
	name = string.gsub(name, "^%b[]%s*", "")
	if name == "" then return nil end
	if type(normalize) == "function" then return normalize(name) end
	return string.lower(name)
end

function IBCHAT_IGNORE.Key()
	local me = IBCHAT_MyName()
	if type(me) ~= "string" or me == "" then return nil end
	return "IGNORE_LIST_" .. (IBCHAT_IGNORE.Norm(me) or string.lower(me))
end

-- always read the saved list, so changes from the Friends panel count too
function IBCHAT_IGNORE.List()
	local key = IBCHAT_IGNORE.Key()
	if key == nil then return {} end
	local list = Component.GetSetting(key)
	if type(list) ~= "table" then return {} end
	return list
end

function IBCHAT_IGNORE.Has(name)
	local n = IBCHAT_IGNORE.Norm(name)
	if n == nil then return false end
	local list = IBCHAT_IGNORE.List()
	if list[n] ~= nil then return true end
	for k in pairs(list) do
		if type(k) == "string" and string.lower(k) == string.lower(n) then return true end
	end
	return false
end

function IBCHAT_IGNORE.Refresh()
	for _, v in ipairs(IBCHAT_AllViews()) do
		if v ~= nil then IBCHAT_ViewRebuild(v) end
	end
end

function IBCHAT_IGNORE.Add(name)
	local n = IBCHAT_IGNORE.Norm(name)
	local key = IBCHAT_IGNORE.Key()
	if n == nil or key == nil then return false end
	if IBCHAT_IsSelf(n) or IBCHAT_IsSelf(name) then
		IBCHAT_System("You can not ignore yourself.")
		return false
	end
	if IBCHAT_IGNORE.Has(n) then
		IBCHAT_System(tostring(name) .. " is already on the Ignore List.")
		return false
	end
	local copy = {}
	for k, v in pairs(IBCHAT_IGNORE.List()) do copy[k] = v end
	copy[n] = n
	Component.SaveSetting(key, copy)
	IBCHAT_IGNORE.Refresh()
	IBCHAT_System("Ignored " .. n .. ". Use /unignore " .. n .. " or right-click to unignore.")
	if Component.PostMessage ~= nil then Component.PostMessage("FriendsList:Main", "updateignore") end
	return true
end

function IBCHAT_IGNORE.Remove(name)
	local n = IBCHAT_IGNORE.Norm(name)
	local key = IBCHAT_IGNORE.Key()
	if n == nil or key == nil then return false end
	if not IBCHAT_IGNORE.Has(n) then
		IBCHAT_System(tostring(name) .. " was not found on the Ignore List.")
		return false
	end
	local copy = {}
	for k, v in pairs(IBCHAT_IGNORE.List()) do
		if not (type(k) == "string" and string.lower(k) == string.lower(n)) then copy[k] = v end
	end
	Component.SaveSetting(key, copy)
	IBCHAT_IGNORE.Refresh()
	IBCHAT_System("No longer ignoring " .. n .. ".")
	if Component.PostMessage ~= nil then Component.PostMessage("FriendsList:Main", "updateignore") end
	return true
end

function IBCHAT_IGNORE.Show()
	local names = {}
	for k, v in pairs(IBCHAT_IGNORE.List()) do table.insert(names, tostring(v or k)) end
	table.sort(names, function(a, b) return string.lower(a) < string.lower(b) end)
	if #names == 0 then IBCHAT_System("Ignore List: empty") else IBCHAT_System("Ignore List: " .. table.concat(names, ", ")) end
end

function IBCHAT_IGNORE.Clear()
	local key = IBCHAT_IGNORE.Key()
	if key == nil then return end
	Component.SaveSetting(key, {})
	IBCHAT_IGNORE.Refresh()
	IBCHAT_System("Ignore List has been cleared.")
	if Component.PostMessage ~= nil then Component.PostMessage("FriendsList:Main", "updateignore") end
end

-- /ignore etc. typed in our chat. Handled here (not passed on to the base game
-- chat) so the logs refresh right away.
function IBCHAT_IGNORE.Slash(cmd, rest)
	if cmd ~= "ignore" and cmd ~= "unignore" and cmd ~= "ignorelist" and cmd ~= "ignoreclear" then return false end
	rest = string.gsub(rest or "", "^%s*(.-)%s*$", "%1")
	if cmd == "ignorelist" then IBCHAT_IGNORE.Show() return true end
	if cmd == "ignoreclear" then IBCHAT_IGNORE.Clear() return true end
	if rest == "" then
		IBCHAT_System("Usage: /" .. cmd .. " <player name>")
	elseif cmd == "ignore" then IBCHAT_IGNORE.Add(rest)
	else IBCHAT_IGNORE.Remove(rest) end
	return true
end

local IBCHAT_PMENU_ROW_H = 19
local IBCHAT_PMENU_HEAD_H = 22
IBCHAT_PlayerMenuName = nil
IBCHAT_PlayerMenuLine = nil
local IBCHAT_PlayerMenuItems = {}   -- row number -> action

-- Friends.GetList() returns { unique_name = ..., status_type = ... } entries
-- (FriendsList.lua).
local function IBCHAT_IsFriend(name)
	if Friends == nil or Friends.GetList == nil or name == nil then return false end
	local list = Friends.GetList()
	if type(list) ~= "table" then return false end
	local want = string.lower(name)
	for i = 1, #list do
		local e = list[i]
		if type(e) == "table" and type(e.unique_name) == "string" and string.lower(e.unique_name) == want then
			return true
		end
	end
	return false
end

local function IBCHAT_PlayerMenuFrame()
	return Component.GetFrame("IBChatPlayerMenuFrame")
end

local IBCHAT_CopyClose
IBCHAT_ClosePlayerMenu = function (includeCopy)
	local was = false
	local f = IBCHAT_PlayerMenuFrame()
	if IBCHAT_PlayerMenuName ~= nil then was = true end
	IBCHAT_PlayerMenuName = nil
	IBCHAT_PlayerMenuLine = nil
	if f ~= nil then f:Show(false) end
	if includeCopy and IBCHAT_CopyOpen then
		IBCHAT_CopyClose()
		was = true
	end
	return was
end

local function IBCHAT_SetLabel(id, text)
	local w = Component.GetWidget(id)
	if w ~= nil then
		if text ~= nil then w:SetText(text) end
		w:SetTextColor("#FFFFFF")
	end
end

function IBChat_OnLineRightClick(args)
	if type(args) ~= "table" or args.widget == nil then return end
	local rawTag = args.widget:GetTag()
	local name = rawTag ~= nil and tostring(rawTag) or ""
	-- Item-link boxes pack link data + author into their tag:
	-- "IBIL|id|quality|mods|author|name". Pull out just the author for the menu.
	if string.sub(name, 1, 5) == "IBIL|" then
		local _, _, _, a = string.match(name, "^IBIL|(%d+)|(%d+)|([^|]*)|([^|]*)|")
		name = a or ""
	end
	local rec = (IBCHAT_BETTER ~= nil and IBCHAT_BETTER.lineRecs ~= nil) and IBCHAT_BETTER.lineRecs[args.widget] or nil
	local lineText = rec ~= nil and IBCHAT_RecordText(rec) or nil
	if name == "" and (lineText == nil or lineText == "") then return end
	-- Close any old menu FIRST. If typing were closed first, closing the old menu
	-- would release the cursor we just kept on for the new player menu.
	IBCHAT_CloseMenu()
	IBCHAT_CloseTypingForMenu()
	IBCHAT_PlayerMenuName = name ~= "" and name or "Message"
	IBCHAT_PlayerMenuLine = lineText
	local mine = (name ~= "") and IBCHAT_IsSelf(name) or false
	local items = {}
	if mine then
		-- Right-clicking yourself shows ONLY a plain non-clickable "Self" label
		-- with no action options.
		IBCHAT_PlayerMenuItems = {}
		for n = 1, 6 do
			local row = Component.GetWidget("IBChatPlayerMenuRow" .. n)
			local hit = Component.GetWidget("IBChatPlayerMenuHit" .. n)
			local bg = Component.GetWidget("IBChatPlayerMenuBg" .. n)
			if bg ~= nil then bg:SetParam("alpha", 0) end
			if n == 1 then
				if row ~= nil then row:Show(true) end
				if hit ~= nil and hit.SetInteractable ~= nil then hit:SetInteractable(false) end
				local tx = Component.GetWidget("IBChatPlayerMenuText1")
				if tx ~= nil then
					tx:SetText("Self")
					tx:SetTextColor("#9AA6B2")
				end
			else
				if row ~= nil then row:Show(false) end
			end
		end
		IBCHAT_SetLabel("IBChatPlayerMenuTitle", name)
		local h = IBCHAT_PMENU_HEAD_H + IBCHAT_PMENU_ROW_H + 2
		local x, y = 100, 100
		if Component.GetCursorPos ~= nil then
			local cx, cy = Component.GetCursorPos()
			if type(cx) == "number" then x, y = cx, cy end
		end
		local sw, sh = IBCHAT_ScreenSize()
		if x + IBCHAT_PMENU_W > sw - 4 then x = sw - 4 - IBCHAT_PMENU_W end
		if y + h > sh - 4 then y = sh - 4 - h end
		if x < 0 then x = 0 end
		if y < 0 then y = 0 end
		local f = IBCHAT_PlayerMenuFrame()
		if f == nil then return end
		f:SetDims(string.format("left:%d; top:%d; width:%d; height:%d", math.floor(x), math.floor(y), IBCHAT_PMENU_W, h))
		if IBCHAT_CATCHER ~= nil then IBCHAT_CATCHER:Show(true) end
		f:Show(true)
		IBCHAT_MarkMenuOpened()
		IBCHAT_UpdateClickOutside()
		return
	end
	if name ~= "" then
		table.insert(items, { "whisper", "Whisper" })
		table.insert(items, { "invite", "Invite" })
		if not IBCHAT_IsFriend(name) then table.insert(items, { "friend", "Add Friend" }) end
		-- Only "Ignore": an ignored player's messages are hidden anyway, and
		-- unignoring is done with /unignore <name> or in the Friends panel.
		table.insert(items, { "ignore", "Ignore" })
		table.insert(items, { "copy", "Copy Name" })
	end
	if lineText ~= nil and lineText ~= "" then
		table.insert(items, { "copyline", "Copy Line" })
	end
	IBCHAT_PlayerMenuItems = {}
	for n = 1, 6 do
		local row = Component.GetWidget("IBChatPlayerMenuRow" .. n)
		local hit = Component.GetWidget("IBChatPlayerMenuHit" .. n)
		local it = items[n]
		if it ~= nil then
			IBCHAT_PlayerMenuItems[n] = it[1]
			IBCHAT_SetLabel("IBChatPlayerMenuText" .. n, it[2])
			if hit ~= nil and hit.SetInteractable ~= nil then hit:SetInteractable(true) end
		else
			if hit ~= nil and hit.SetInteractable ~= nil then hit:SetInteractable(false) end
		end
		if row ~= nil then row:Show(it ~= nil) end
		local bg = Component.GetWidget("IBChatPlayerMenuBg" .. n)
		if bg ~= nil then bg:SetParam("alpha", 0) end
	end
	IBCHAT_SetLabel("IBChatPlayerMenuTitle", name ~= "" and name or "Message")
	local h = IBCHAT_PMENU_HEAD_H + #items * IBCHAT_PMENU_ROW_H + 2
	local x, y = 100, 100
	if Component.GetCursorPos ~= nil then
		local cx, cy = Component.GetCursorPos()
		if type(cx) == "number" then x, y = cx, cy end
	end
	local sw, sh = IBCHAT_ScreenSize()
	if x + IBCHAT_PMENU_W > sw - 4 then x = sw - 4 - IBCHAT_PMENU_W end
	if y + h > sh - 4 then y = sh - 4 - h end
	if x < 0 then x = 0 end
	if y < 0 then y = 0 end
	local f = IBCHAT_PlayerMenuFrame()
	if f == nil then return end
	f:SetDims(string.format("left:%d; top:%d; width:%d; height:%d", math.floor(x), math.floor(y), IBCHAT_PMENU_W, h))
	if IBCHAT_CATCHER ~= nil then IBCHAT_CATCHER:Show(true) end
	f:Show(true)
	IBCHAT_MarkMenuOpened()
	IBCHAT_UpdateClickOutside()
end

local function IBCHAT_HoverRow(args, on)
	if type(args) ~= "table" or args.widget == nil then return end
	local n = tonumber(args.widget:GetTag())
	if on and (n == nil or IBCHAT_PlayerMenuItems[n] == nil) then return end
	local bg = n and Component.GetWidget("IBChatPlayerMenuBg" .. n)
	if bg ~= nil then bg:SetParam("alpha", on and 0.6 or 0) end
end

function IBChat_OnPlayerMenuEnter(args) IBCHAT_HoverRow(args, true) end
function IBChat_OnPlayerMenuLeave(args) IBCHAT_HoverRow(args, false) end

-- Copy Name: ARES-35 has no Lua clipboard function, so show the name
-- selected in a text box; Ctrl+C copies the selected text.
IBCHAT_CopyClose = function ()
	IBCHAT_CopyOpen = false
	IBCHAT_UpdateClickOutside()
	IBCHAT_CursorHeldForMenu = false
	local f = Component.GetFrame("IBChatCopyName")
	if f ~= nil then f:Show(false) end
	local inp = Component.GetWidget("IBChatCopyNameInput")
	if inp ~= nil and (inp.HasFocus == nil or inp:HasFocus()) then inp:ReleaseFocus() end
	Component.SetTextInput(nil)
	if IBCHAT_Typing then
		-- chat was being typed in: keep the chat input open and focused
		IBCHAT_RefocusTypingAfterPopup()
	else
		-- Always release InfoBucket's own cursor lock (same as stock chat
		-- LeaveChatMode). Going back to "cursor" because Alt was held locked the
		-- mouse on after the box closed.
		Component.SetInputMode(nil)
	end
	IBCHAT_ShowWaitingMessages()   -- show messages that arrived while the box was open
end

function IBChat_OnCopyNameClose()
	IBCHAT_CopyClose()
end

local function IBCHAT_OpenCopy(text, title, width)
	local f = Component.GetFrame("IBChatCopyName")
	local inp = Component.GetWidget("IBChatCopyNameInput")
	if f == nil or inp == nil then return end
	text = tostring(text or "")
	local sw = IBCHAT_ScreenSize()
	local w = tonumber(width) or 260
	if w > sw - 20 then w = sw - 20 end
	if w < 220 then w = 220 end
	if f.SetDims ~= nil then
		f:SetDims(string.format("center-x:50%%; center-y:40%%; width:%d; height:96", math.floor(w)))
	end
	local closeBtn = Component.GetWidget("IBChatCopyNameClose")
	if closeBtn ~= nil and closeBtn.SetDims ~= nil then
		closeBtn:SetDims(string.format("left:%d; width:100; top:62; height:30", math.floor((w - 100) / 2)))
	end
	IBCHAT_CopyOpen = true
	IBCHAT_UpdateClickOutside()
	IBCHAT_CopyWasCursor = IBCHAT_GlobalCursor
	IBCHAT_SetLabel("IBChatCopyNameTitle", title or "Copy Name: press Ctrl+C")
	-- "Close" label in white, set from Lua exactly like Rename Save/Cancel
	local closeText = Component.GetWidget("IBChatCopyNameCloseText")
	if closeText ~= nil then closeText:SetText("Close") closeText:SetTextColor("#FFFFFF") end
	inp:SetText(text)
	f:Show(true)
	Component.SetInputMode("cursor")
	Component.SetTextInput(inp)
	inp:SetFocus()
	if inp.SelectText ~= nil then inp:SelectText(0, string.len(text)) end
end

function IBChat_OnPlayerMenuClick(args)
	local n = tonumber(args.widget:GetTag())
	local action = n and IBCHAT_PlayerMenuItems[n]
	if action == nil then return end   -- plain "Self" row or empty row: non-clickable
	local name = IBCHAT_PlayerMenuName
	local lineText = IBCHAT_PlayerMenuLine
	IBCHAT_CloseMenu()
	if action == "whisper" and name ~= nil then
		-- open InfoBucket's own input bar in whisper mode for this player
		-- (no MY_BEGIN_CHAT, so the base game chat input does not open too)
		IBCHAT_OpenWhisperTo(name)
	elseif action == "invite" and name ~= nil then
		if Squad ~= nil and Squad.Invite ~= nil then
			Squad.Invite(name)
			IBCHAT_System("Invited " .. name .. " to squad.")
		end
	elseif action == "friend" and name ~= nil then
		if Friends ~= nil and Friends.Add ~= nil then
			Friends.Add(name)
			IBCHAT_System("Sent friend request to " .. name .. ".")
		end
	elseif action == "copy" and name ~= nil then
		IBCHAT_OpenCopy(name, "Copy Name: press Ctrl+C", 260)
	elseif action == "copyline" and lineText ~= nil then
		IBCHAT_OpenCopy(lineText, "Copy Line: press Ctrl+C", 520)
	elseif action == "ignore" and name ~= nil then
		IBCHAT_IGNORE.Add(name)
	end
end

-- ##########################################################################
-- Chat settings (InterfaceOptions)
-- ##########################################################################
local IBCHAT_OptHistory = true
local IBCHAT_OptFont = 11
local IBCHAT_OptOpacity = 70
local IBCHAT_FONTS = { [10] = "Demi_10", [11] = "Demi_11", [12] = "Demi_12", [13] = "Demi_13",
	[14] = "Demi_15", [15] = "Demi_15", [16] = "Demi_17", [17] = "Demi_17", [18] = "Demi_18" }
local IBCHAT_HISTORY_KEY = "IBChatHistory_v1"
IBCHAT_HIST = {
	activityKey = "ibchatactivity_v1",
	chatCap = 150,
	xpCap = 20,
	otherCap = 100,
	viewCap = 270,
	seq = 0,
	activity = { xp = true, loot = true, loot_others = true, combat = true, award = true },
}
function IBCHAT_HIST.Kind(channel)
	if channel == "xp" then return "xp" end
	if IBCHAT_HIST.activity[channel] then return "other" end
	return "chat"
end
function IBCHAT_HIST.Trim()
	local counts = { chat = 0, xp = 0, other = 0 }
	local caps = { chat = IBCHAT_HIST.chatCap, xp = IBCHAT_HIST.xpCap, other = IBCHAT_HIST.otherCap }
	local i = 1
	while i <= #IBCHAT_History do
		local kind = IBCHAT_HIST.Kind(IBCHAT_History[i].channel)
		counts[kind] = counts[kind] + 1
		if counts[kind] > caps[kind] then
			table.remove(IBCHAT_History, i)
		else
			i = i + 1
		end
	end
end
-- history text: one record per line, fields separated by tabs.
-- Kept on IBCHAT_HIST (not local) so the save and load functions can always find them.
function IBCHAT_HIST.Esc(v)
	v = tostring(v or "")
	v = string.gsub(v, "\\", "\\\\")
	v = string.gsub(v, "\t", "\\t")
	v = string.gsub(v, "\n", "\\n")
	return v
end
function IBCHAT_HIST.Unesc(v)
	v = string.gsub(v, "\\t", "\t")
	v = string.gsub(v, "\\n", "\n")
	v = string.gsub(v, "\\\\", "\\")
	return v
end
function IBCHAT_HIST.Line(r)
	return table.concat({ IBCHAT_HIST.Esc(r.channel), IBCHAT_HIST.Esc(r.color), IBCHAT_HIST.Esc(r.stamp),
		r.fromSelf and "1" or "0", IBCHAT_HIST.Esc(r.author), IBCHAT_HIST.Esc(r.itemColor), IBCHAT_HIST.Esc(r.itemName), IBCHAT_HIST.Esc(r.body),
		tostring(r.seq or "") }, "\t")
end
local IBCHAT_HistorySaveTimer = nil
local IBCHAT_Restoring = false

local function IBCHAT_OptBool(v, default)
	if v == nil then return default end
	if v == true or v == "true" or v == 1 or v == "1" then return true end
	if v == false or v == "false" or v == 0 or v == "0" then return false end
	return default
end

local function IBCHAT_RebuildLineXml()
	local font = IBCHAT_FONTS[IBCHAT_OptFont] or "Demi_11"
	IBCHAT_LINE_XML = "<Group dimensions='left:0; right:100%; top:100%; height:16' style='clip-children:true'>" ..
		"<Text name='text' dimensions='left:4; right:100%-4; top:0; height:400' " ..
		"style='font:" .. font .. "; halign:left; valign:top; wrap:true; clip:false; drop-shadow:true'/>" ..
		"<FocusBox name='hit' dimensions='dock:fill'><Events><OnMouseUp bind='IBChat_OnLineClick'/><OnRightMouse bind='IBChat_OnLineRightClick'/><OnScroll bind='IBChat_OnLineScroll'/><OnMouseEnter bind='IBChat_OnLineMouseEnter'/><OnMouseLeave bind='IBChat_OnLineMouseLeave'/></Events></FocusBox>" ..
		"</Group>"
end

-- Rebuild every chat log (main window and undocked windows) with the current
-- font and jump to the newest message. Changing the font of lines that are
-- already on screen left the log blank in game until the player scrolled;
-- rebuilding makes fresh lines, and the rebuild lays them out even while
-- typing (a plain layout is held back while typing) and sets scroll to 0.
local function IBCHAT_RefreshLogsForFont()
	for _, v in ipairs(IBCHAT_AllViews()) do
		if v ~= nil then IBCHAT_ViewRebuild(v) end
	end
end

local function IBCHAT_ApplyFont()
	IBCHAT_RebuildLineXml()
	local font = IBCHAT_FONTS[IBCHAT_OptFont] or "Demi_11"
	IBCHAT_RefreshLogsForFont()
	if IBCHAT_INPUT ~= nil and IBCHAT_INPUT.SetFont ~= nil then IBCHAT_INPUT:SetFont(font) end
end

local function IBCHAT_ApplyOpacity()
	if IBCHAT_TABOPT ~= nil then
		IBCHAT_TABOPT.ApplyLook()
		return
	end
	local a = IBCHAT_OptOpacity / 100
	local ids = { "IBChatBack", "IBChatFloatBack1", "IBChatFloatBack2", "IBChatFloatBack3", "IBChatFloatBack4" }
	for _, id in ipairs(ids) do
		local w = Component.GetWidget(id)
		if w ~= nil then w:SetParam("alpha", a) end
	end
end

-- ##########################################################################
-- Per-tab style (right-click tab menu): chat font size, and when undocked
-- the window opacity, auto-fade, fade-to % and fade delay.
-- A value left unset (nil) means "Default": use the main chat's setting.
-- Font size: used by the tab wherever it is shown (docked or undocked).
-- Opacity / fade: only used while the tab is undocked in a floating window.
-- A docked tab always shows the main chat's opacity and fade.
-- Saved as "IBChatTabStyle_v1", one line per tab in tab order:
--   index;font;opacity;fade;fadeto;delay     ("" = Default)
-- ##########################################################################
IBCHAT_TABOPT = { key = "IBChatTabStyle_v1", menuH = 408 }
IBCHAT_TABOPT.rows = {
	{ id = "Font",    label = "Chat Font Size",   field = "font",    min = 10, max = 18,  step = 1 },
	{ id = "Opacity", label = "Undocked Opacity", field = "opacity", min = 0,  max = 100, step = 5, suffix = "%" },
	{ id = "Fade",    label = "Auto-Fade",        field = "fade" },
	{ id = "FadeTo",  label = "Fade To",          field = "fadeTo",  min = 0,  max = 100, step = 5, suffix = "%" },
	{ id = "Delay",   label = "Fade Delay",       field = "delay",   min = 0,  max = 60,  step = 1, suffix = "s" },
	{ id = "Scale",   label = "Window Scale",     field = "scale",   min = 50, max = 200, step = 10, suffix = "%" },
}

function IBCHAT_TABOPT.FontName(size)
	return IBCHAT_FONTS[size] or "Demi_11"
end

-- font size used by the tab shown in this view
function IBCHAT_TABOPT.ViewFont(view)
	local tab = view ~= nil and IBCHAT_Tabs[view.tab or 0] or nil
	if tab ~= nil and type(tab.font) == "number" then return tab.font end
	return IBCHAT_OptFont
end

function IBCHAT_TABOPT.LineXml(size)
	return "<Group dimensions='left:0; right:100%; top:100%; height:16' style='clip-children:true'>" ..
		"<Text name='text' dimensions='left:4; right:100%-4; top:0; height:400' " ..
		"style='font:" .. IBCHAT_TABOPT.FontName(size) .. "; halign:left; valign:top; wrap:true; clip:false; drop-shadow:true'/>" ..
		"<FocusBox name='hit' dimensions='dock:fill'><Events><OnMouseUp bind='IBChat_OnLineClick'/><OnRightMouse bind='IBChat_OnLineRightClick'/><OnScroll bind='IBChat_OnLineScroll'/><OnMouseEnter bind='IBChat_OnLineMouseEnter'/><OnMouseLeave bind='IBChat_OnLineMouseLeave'/></Events></FocusBox>" ..
		"</Group>"
end

-- tab shown in an undocked window (nil for the main window)
function IBCHAT_TABOPT.FloatTabOf(view)
	if view == nil or view == IBCHAT_MainView then return nil end
	for k = 1, IBCHAT_MAX_FLOATS do
		if IBCHAT_Floats[k] == view then return IBCHAT_Tabs[view.tab or 0] end
	end
	return nil
end

function IBCHAT_TABOPT.FloatIndexOf(view)
	for k = 1, IBCHAT_MAX_FLOATS do
		if IBCHAT_Floats[k] == view then return k end
	end
	return nil
end

-- background opacity (0..1) of a view
function IBCHAT_TABOPT.BackAlpha(view)
	local tab = IBCHAT_TABOPT.FloatTabOf(view)
	if tab ~= nil and type(tab.opacity) == "number" then return tab.opacity / 100 end
	return IBCHAT_OptOpacity / 100
end

-- seconds before fading (0 = never) and fade-to alpha (0..1) of a view
function IBCHAT_TABOPT.FadeFor(view)
	local delay = IBCHAT_Fade.delay
	local to = IBCHAT_Fade.to
	local tab = IBCHAT_TABOPT.FloatTabOf(view)
	if tab ~= nil then
		if type(tab.delay) == "number" then delay = tab.delay end
		if type(tab.fadeTo) == "number" then to = tab.fadeTo end
		if tab.fade == false then
			delay = 0
		elseif tab.fade == true and delay <= 0 then
			delay = 10   -- main chat never fades, but this window is set to fade
		end
	end
	return delay, to / 100
end

function IBCHAT_TABOPT.ApplyLook()
	local w = Component.GetWidget("IBChatBack")
	if w ~= nil then w:SetParam("alpha", IBCHAT_OptOpacity / 100) end
	for k = 1, IBCHAT_MAX_FLOATS do
		local back = Component.GetWidget("IBChatFloatBack" .. k)
		if back ~= nil then back:SetParam("alpha", IBCHAT_TABOPT.BackAlpha(IBCHAT_Floats[k])) end
	end
	if IBCHAT_FadeWakeAll ~= nil then IBCHAT_FadeWakeAll() end
	-- Undocked windows start hidden (visible="false") and are shown later.
	-- In game, the background alpha set while a window is hidden does not
	-- stick, so the undocked windows came up with no background until
	-- "Reset Tab Style to Default" set it again while they were visible.
	-- Set it again shortly after, when the windows are on screen.
	if IBCHAT_TABOPT.LookSoon ~= nil then IBCHAT_TABOPT.LookSoon() end
end

-- re-apply only the background alphas (no fade wake, so idle fade still works)
function IBCHAT_TABOPT.ApplyBacks()
	local w = Component.GetWidget("IBChatBack")
	if w ~= nil then w:SetParam("alpha", IBCHAT_OptOpacity / 100) end
	for k = 1, IBCHAT_MAX_FLOATS do
		local back = Component.GetWidget("IBChatFloatBack" .. k)
		if back ~= nil then back:SetParam("alpha", IBCHAT_TABOPT.BackAlpha(IBCHAT_Floats[k])) end
	end
end
IBCHAT_TABOPT.lookSoonPending = false

function IBCHAT_TABOPT.LookSoon()
	if IBCHAT_TABOPT.lookSoonPending then return end
	IBCHAT_TABOPT.lookSoonPending = true
	callback(function()
		IBCHAT_TABOPT.lookSoonPending = false
		IBCHAT_TABOPT.ApplyBacks()
	end, nil, 0.1)
	callback(IBCHAT_TABOPT.ApplyBacks, nil, 0.5)
end

-- set the font of every line already in a view
function IBCHAT_TABOPT.ApplyViewFont(view)
	if view == nil then return end
	local font = IBCHAT_TABOPT.FontName(IBCHAT_TABOPT.ViewFont(view))
	for _, L in ipairs(view.lines or {}) do
		if L.TEXT ~= nil and L.TEXT.SetFont ~= nil then L.TEXT:SetFont(font) end
	end
end

function IBCHAT_TABOPT.ApplyAll()
	-- per-tab font / reset: rebuild the logs (see IBCHAT_RefreshLogsForFont)
	IBCHAT_RefreshLogsForFont()
	IBCHAT_TABOPT.ApplyLook()
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.ApplyScales ~= nil then IBCHAT_BETTER.ApplyScales() end
	IBCHAT_TABOPT.UpdateMenu()
end

-- One-time import of the standalone InfobucketChat addon's saved chat settings.
-- Component.GetSetting(componentName, key) can read another component's saved
-- settings (stock FriendsList reads R5Chat's ignore list that way).
-- Only runs while core R5Chat has no saved tabs of its own.
IBCHAT_TABOPT.importFlag = "IBChatImportedStandalone_v1"
function IBCHAT_TABOPT.ImportStandalone()
	if Component.GetSetting(IBCHAT_TABOPT.importFlag) ~= nil then return end
	local own = Component.GetSetting("IBChatTabs_v3")
	if type(own) == "string" and own ~= "" then return end
	local src = "InfobucketChat"
	local ok, tabs = true, Component.GetSetting(src, "IBChatTabs_v3")
	if type(tabs) ~= "string" or tabs == "" then
		tabs = Component.GetSetting(src, "IBChatTabs_v2")
	end
	if type(tabs) ~= "string" or tabs == "" then return end   -- nothing to import
	Component.SaveSetting("IBChatTabs_v3", tabs)
	local keys = { "IBChatGeom_main", "IBChatGeom_float1", "IBChatGeom_float2", "IBChatGeom_float3", "IBChatGeom_float4",
		"IBChatHistory_v1", "IBChatActivity_v1", "IBChatTabStyle_v1",
		"FrameDims:IBChat", "FrameScale:IBChat",
		"FrameDims:IBChatFloat1", "FrameDims:IBChatFloat2", "FrameDims:IBChatFloat3", "FrameDims:IBChatFloat4" }
	for _, id in ipairs(IBCHAT_RESET.optionIds or {}) do
		table.insert(keys, "Option-checkbox:" .. id)
		table.insert(keys, "Option-slider:" .. id)
		table.insert(keys, "Option-textinput:" .. id)
	end
	for _, k in ipairs(keys) do
		local v = Component.GetSetting(src, k)
		if v ~= nil and Component.GetSetting(k) == nil then Component.SaveSetting(k, v) end
	end
	Component.SaveSetting(IBCHAT_TABOPT.importFlag, "1")
end

function IBCHAT_TABOPT.Save()
	local parts = {}
	for i, tab in ipairs(IBCHAT_Tabs) do
		local fade = ""
		if tab.fade == true then fade = "1" elseif tab.fade == false then fade = "0" end
		-- unset (Default) is saved as "-", so a real 0 (0% / 0s) stays "0"
		local function sv(v) if type(v) == "number" then return tostring(v) end return "-" end
		table.insert(parts, table.concat({ tostring(i), sv(tab.font), sv(tab.opacity),
			fade, sv(tab.fadeTo), sv(tab.delay), sv(tab.scale) }, ";"))
	end
	Component.SaveSetting(IBCHAT_TABOPT.key, table.concat(parts, "\n"))
end

-- Read a saved number. "-" (and "") mean Default. The game's tonumber("-")
-- returns 0 instead of nil, so a Default saved as "-" came back as 0 after
-- /reloadui (undocked background fully transparent). Only accept real digits.
function IBCHAT_TABOPT.Num(s)
	if type(s) ~= "string" then return nil end
	if string.match(s, "^%s*%-?%d+%.?%d*%s*$") == nil and string.match(s, "^%s*%-?%.%d+%s*$") == nil then return nil end
	return tonumber(s)
end

function IBCHAT_TABOPT.Load()
	for _, tab in ipairs(IBCHAT_Tabs) do
		tab.font, tab.opacity, tab.fade, tab.fadeTo, tab.delay, tab.scale = nil, nil, nil, nil, nil, nil
	end
	local saved = Component.GetSetting(IBCHAT_TABOPT.key)
	if type(saved) ~= "string" then return end
	local migrated = false
	for line in string.gmatch(saved, "[^\n]+") do
		local i, f, o, fa, ft, d, sc = string.match(line, "^(%d+);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*)$")
		if i == nil then
			i, f, o, fa, ft, d = string.match(line, "^(%d+);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*)$")
		end
		local tab = i ~= nil and IBCHAT_Tabs[tonumber(i)] or nil
		if tab ~= nil then
			-- Older build: unset values could come back as 0. A font of 0 is
			-- never valid, and an entry "i;0;0;;0;0" (font, opacity, fade-to and
			-- delay all 0) is that broken pattern: treat the whole entry as Default.
			local brokenAllZero = (f == "0" and o == "0" and ft == "0" and d == "0")
			if brokenAllZero then
				migrated = true
			else
				local font = IBCHAT_TABOPT.Num(f)
				if font ~= nil and font >= 10 and font <= 18 then tab.font = font end
				if f == "0" then migrated = true end
				tab.opacity = IBCHAT_TABOPT.Num(o)
				tab.fadeTo = IBCHAT_TABOPT.Num(ft)
				tab.delay = IBCHAT_TABOPT.Num(d)
				local scale = IBCHAT_TABOPT.Num(sc)
				if scale ~= nil and scale >= 50 and scale <= 200 then tab.scale = scale end
				if fa == "1" then tab.fade = true elseif fa == "0" then tab.fade = false end
			end
			-- "-", "" and anything not a number mean Default (nil)
		elseif i == nil then
			migrated = true   -- unreadable line: ignore it
		end
	end
	if migrated then IBCHAT_TABOPT.Save() end
end

function IBCHAT_TABOPT.ClearAll()
	for _, tab in ipairs(IBCHAT_Tabs) do
		tab.font, tab.opacity, tab.fade, tab.fadeTo, tab.delay, tab.scale = nil, nil, nil, nil, nil, nil
	end
	Component.SaveSetting(IBCHAT_TABOPT.key, nil)
end

-- step a numeric row: Default -> min -> ... -> max -> Default (and back)
function IBCHAT_TABOPT.Step(tab, row, dir)
	local v = tab[row.field]
	if type(v) ~= "number" then
		if dir > 0 then v = row.min else v = row.max end
	else
		v = v + dir * row.step
		if v > row.max or v < row.min then v = nil end
	end
	tab[row.field] = v
end

function IBCHAT_TABOPT.StepFade(tab, dir)
	-- order: inherit (nil) -> on (true) -> off (false) -> inherit
	local order = { "inherit", "on", "off" }
	local cur = 1
	if tab.fade == true then cur = 2 elseif tab.fade == false then cur = 3 end
	cur = ((cur - 1 + dir) % 3) + 1
	if order[cur] == "on" then tab.fade = true elseif order[cur] == "off" then tab.fade = false else tab.fade = nil end
end

function IBCHAT_TABOPT.ValueText(tab, row)
	if row.field == "fade" then
		if tab.fade == true then return "On" elseif tab.fade == false then return "Off" end
		return "Inherit"
	end
	local v = tab[row.field]
	if type(v) ~= "number" then return "Default" end
	return tostring(v) .. (row.suffix or "")
end

-- Static labels of the Tab Style section, written with SetText (same way the
-- channel and action labels of this menu are set).
function IBCHAT_TABOPT.SetLabels()
	local labels = {
		IBChatMenuStyleTitle = "Tab Style (Default = same as main chat)",
		IBChatMenuChannelsTitle = "Channels",
		IBChatMenuCheckAllText = "Check All",
		IBChatMenuUncheckAllText = "Uncheck All",
		IBChatMenuStyleNote = "Only applies undocked",
		IBChatMenuStyleFontLabel = "Chat Font Size",
		IBChatMenuStyleOpacityLabel = "Undocked Opacity",
		IBChatMenuStyleFadeLabel = "Auto-Fade",
		IBChatMenuStyleFadeToLabel = "Fade To",
		IBChatMenuStyleDelayLabel = "Fade Delay",
		IBChatMenuStyleScaleLabel = "Window Scale",
		IBChatMenuStyleResetText = "Reset Tab Style to Default",
	}
	for id, text in pairs(labels) do
		local w = Component.GetWidget(id)
		if w ~= nil then w:SetText(text) end
	end
	for _, row in ipairs(IBCHAT_TABOPT.rows) do
		for _, side in ipairs({ "Minus", "Plus" }) do
			local w = Component.GetWidget("IBChatMenuStyle" .. row.id .. side .. "Text")
			if w ~= nil then w:SetText(side == "Minus" and "-" or "+") end
		end
	end
end

function IBCHAT_TABOPT.UpdateMenu()
	local tab = IBCHAT_Tabs[IBCHAT_MenuTab or 0]
	if tab == nil then return end
	for _, row in ipairs(IBCHAT_TABOPT.rows) do
		local w = Component.GetWidget("IBChatMenuStyle" .. row.id .. "Value")
		if w ~= nil then w:SetText(IBCHAT_TABOPT.ValueText(tab, row)) end
	end
	IBCHAT_TABOPT.UpdateEnabled(tab)
end

-- The 4 undocked-only rows are dimmed and their - / + do nothing while the
-- tab is docked. Chat Font Size and Reset Tab Style stay active.
IBCHAT_TABOPT.undockedOnly = { Opacity = true, Fade = true, FadeTo = true, Delay = true }
function IBCHAT_TABOPT.RowEnabled(tab, id)
	if not IBCHAT_TABOPT.undockedOnly[id] then return true end
	return tab ~= nil and tab.docked == false
end
function IBCHAT_TABOPT.UpdateEnabled(tab)
	local on = tab ~= nil and tab.docked == false
	local function set(id, fn)
		local w = Component.GetWidget(id)
		if w ~= nil then fn(w) end
	end
	for id in pairs(IBCHAT_TABOPT.undockedOnly) do
		local p = "IBChatMenuStyle" .. id
		set(p .. "Label", function(w) w:SetTextColor(on and "#FFFFFF" or "#808890") end)
		set(p .. "Value", function(w) w:SetTextColor(on and "#FFE08A" or "#808890") end)
		set(p .. "MinusText", function(w) w:SetTextColor(on and "#FFFFFF" or "#808890") end)
		set(p .. "PlusText", function(w) w:SetTextColor(on and "#FFFFFF" or "#808890") end)
		set(p .. "MinusBg", function(w) w:SetParam("tint", on and "#2D5F86" or "#2A2F35"); w:SetParam("alpha", on and 0.9 or 0.6) end)
		set(p .. "PlusBg", function(w) w:SetParam("tint", on and "#2D5F86" or "#2A2F35"); w:SetParam("alpha", on and 0.9 or 0.6) end)
		set(p .. "MinusHit", function(w) if w.SetInteractable ~= nil then w:SetInteractable(on) end end)
		set(p .. "PlusHit", function(w) if w.SetInteractable ~= nil then w:SetInteractable(on) end end)
	end
	-- note: brighter while docked (when it matters), muted while undocked
	set("IBChatMenuStyleNote", function(w) w:SetTextColor(on and "#6E7884" or "#9BB2C8") end)
end

function IBCHAT_TABOPT.Changed()
	IBCHAT_TABOPT.Save()
	IBCHAT_TABOPT.ApplyAll()
end

-- args.widget tag: "Font+" "Font-" ... "Reset"
function IBChat_OnMenuStyleClick(args)
	local tab = IBCHAT_Tabs[IBCHAT_MenuTab or 0]
	if tab == nil or type(args) ~= "table" or args.widget == nil then return end
	local tag = tostring(args.widget:GetTag() or "")
	if tag == "Reset" then
		tab.font, tab.opacity, tab.fade, tab.fadeTo, tab.delay, tab.scale = nil, nil, nil, nil, nil, nil
		IBCHAT_TABOPT.Changed()
		return
	end
	local id, dir = string.match(tag, "^(%a+)([%+%-])$")
	if id == nil then return end
	if not IBCHAT_TABOPT.RowEnabled(tab, id) then return end   -- undocked-only row while docked
	for _, row in ipairs(IBCHAT_TABOPT.rows) do
		if row.id == id then
			local d = (dir == "+") and 1 or -1
			if row.field == "fade" then IBCHAT_TABOPT.StepFade(tab, d) else IBCHAT_TABOPT.Step(tab, row, d) end
		end
	end
	IBCHAT_TABOPT.Changed()
end

local function IBCHAT_ApplyUnreadOption()
	if IBCHAT_OptUnread then return end
	for _, t in ipairs(IBCHAT_Tabs) do t.unread = false end
	IBCHAT_UpdateTabBar()
	for i = 1, IBCHAT_MAX_FLOATS do
		local f = IBCHAT_Floats[i]
		if f ~= nil then IBCHAT_ViewRebuild(f) end
	end
end

function IBCHAT_SaveHistory()
	if not IBCHAT_OptHistory then return end
	local chat, activity = {}, {}
	local chatN, xpN, otherN = 0, 0, 0
	for i = 1, #IBCHAT_History do
		local r = IBCHAT_History[i]
		local kind = IBCHAT_HIST.Kind(r.channel)
		local private = (r.channel == "whisper" or r.channel == "reply")
		if kind == "chat" and not private and chatN < IBCHAT_HIST.chatCap then
			chatN = chatN + 1
			table.insert(chat, IBCHAT_HIST.Line(r))
		elseif kind == "xp" and xpN < IBCHAT_HIST.xpCap then
			xpN = xpN + 1
			table.insert(activity, IBCHAT_HIST.Line(r))
		elseif kind == "other" and otherN < IBCHAT_HIST.otherCap then
			otherN = otherN + 1
			table.insert(activity, IBCHAT_HIST.Line(r))
		end
	end
	Component.SaveSetting(IBCHAT_HISTORY_KEY, table.concat(chat, "\n"))
	Component.SaveSetting(IBCHAT_HIST.activityKey, table.concat(activity, "\n"))
end

function IBCHAT_ScheduleHistorySave()
	if not IBCHAT_OptHistory or IBCHAT_Restoring then return end
	if IBCHAT_HistorySaveTimer == nil then
		IBCHAT_HistorySaveTimer = Callback2.Create()
		IBCHAT_HistorySaveTimer:Bind(function() IBCHAT_SaveHistory() end)
	end
	-- do not reschedule a timer that is already waiting ("Callback already in progress")
	if IBCHAT_HistorySaveTimer.Pending ~= nil and IBCHAT_HistorySaveTimer:Pending() then return end
	IBCHAT_HistorySaveTimer:Schedule(2.0)
end

function IBCHAT_HIST.Parse(v, base)
	local recs = {}
	if type(v) ~= "string" or v == "" then return recs end
	local lines = {}
	for line in string.gmatch(v .. "\n", "([^\n]*)\n") do
		if line ~= "" then table.insert(lines, line) end
	end
	-- saved newest first
	for i = 1, #lines do
		local f = {}
		for field in string.gmatch(lines[i] .. "\t", "([^\t]*)\t") do table.insert(f, field) end
		if #f >= 8 then
			local rec = { channel = IBCHAT_HIST.Unesc(f[1]), color = IBCHAT_HIST.Unesc(f[2]), stamp = IBCHAT_HIST.Unesc(f[3]),
				fromSelf = f[4] == "1", author = IBCHAT_HIST.Unesc(f[5]), itemColor = IBCHAT_HIST.Unesc(f[6]),
				itemName = IBCHAT_HIST.Unesc(f[7]), body = IBCHAT_HIST.Unesc(f[8]) }
			if rec.color == "" then rec.color = nil end
			if rec.author == "" then rec.author = nil end
			if rec.itemColor == "" then rec.itemColor = nil end
			if rec.itemName == "" then rec.itemName = nil end
			local seq = tonumber(f[9])
			if seq == nil then
				-- old saves have no sequence: keep newest-first file order
				seq = base - i
			end
			rec.seq = seq
			rec.text = IBCHAT_RecordText(rec)
			table.insert(recs, rec)
		end
	end
	return recs
end

function IBCHAT_RestoreHistory()
	if not IBCHAT_OptHistory then return end
	local chatText = Component.GetSetting(IBCHAT_HISTORY_KEY)
	local actText = Component.GetSetting(IBCHAT_HIST.activityKey)
	if (type(chatText) ~= "string" or chatText == "") and (type(actText) ~= "string" or actText == "") then return end
	IBCHAT_Restoring = true
	local merged = IBCHAT_HIST.Parse(chatText, 2000000)
	local activity = IBCHAT_HIST.Parse(actText, 1000000)
	for _, rec in ipairs(activity) do table.insert(merged, rec) end
	table.sort(merged, function(a, b) return (a.seq or 0) > (b.seq or 0) end)
	IBCHAT_History = {}
	local maxSeq = IBCHAT_HIST.seq or 0
	for _, rec in ipairs(merged) do
		-- private messages saved by an older version are not restored
		if rec.channel ~= "whisper" and rec.channel ~= "reply" then
			table.insert(IBCHAT_History, rec)
			if rec.seq ~= nil and rec.seq > maxSeq and rec.seq < 900000 then maxSeq = rec.seq end
		end
	end
	IBCHAT_HIST.seq = maxSeq
	IBCHAT_HIST.Trim()
	IBCHAT_Restoring = false
	for _, rec in ipairs(IBCHAT_History) do
		if rec.color ~= nil then rec.color = IBCHAT_ChannelColor(rec.channel) end
	end
	for _, view in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(view) end
end

-- option changes are forwarded here by ChatOptions.lua (OnOptionChange)
function IBChat_OnChatSetting(id, value)
	if id == "IBChatOptEnabled" then
		IBChat_OnOption(IBCHAT_OptBool(value, true))
	elseif id == "IBChatOptStock" then
		local on = IBCHAT_OptBool(value, false)
		if on ~= IBCHAT_ShowStock then IBCHAT_SetShowStock(on, true) end
	else
	if id == "IBChatOptUnread" then
		IBCHAT_OptUnread = IBCHAT_OptBool(value, false)
		IBCHAT_ApplyUnreadOption()
	elseif id == "IBChatOptTime" then
		IBCHAT_OptTime = IBCHAT_OptBool(value, true)
		for _, r in ipairs(IBCHAT_History) do r.text = IBCHAT_RecordText(r) end
		for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
	elseif id == "IBChatOptTime24h" then
		if IBCHAT_BETTER ~= nil then IBCHAT_BETTER.time24h = IBCHAT_OptBool(value, true) end
		for _, r in ipairs(IBCHAT_History) do r.text = IBCHAT_RecordText(r) end
		for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
	elseif id == "IBChatOptTimeSec" then
		if IBCHAT_BETTER ~= nil then IBCHAT_BETTER.timeSec = IBCHAT_OptBool(value, false) end
		for _, r in ipairs(IBCHAT_History) do r.text = IBCHAT_RecordText(r) end
		for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
	elseif id == "IBChatOptScanRange" then
		if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.ClampScanRange ~= nil then
			IBCHAT_BETTER.scanRange = IBCHAT_BETTER.ClampScanRange(value)
		end
	elseif id == "IBChatOptScale" then
		if IBCHAT_BETTER ~= nil then
			IBCHAT_BETTER.defaultScale = IBCHAT_BETTER.ClampScale(value)
			IBCHAT_BETTER.ApplyScales()
		end
	elseif id == "IBChatOptFont" then
		local n = tonumber(value) or 11
		IBCHAT_OptFont = math.max(10, math.min(18, math.floor(n + 0.5)))
		IBCHAT_ApplyFont()
	elseif id == "IBChatOptHeaderFont" then
		local n = tonumber(value) or 12
		IBCHAT_HeaderFontSize = math.max(10, math.min(18, math.floor(n + 0.5)))
		IBCHAT_ApplyHeaderFont()
	elseif id == "IBChatOptOpacity" then
		local n = tonumber(value) or 70
		IBCHAT_OptOpacity = math.max(0, math.min(100, n))
		IBCHAT_ApplyOpacity()
	elseif id == "IBChatOptFadeDelay" then
		local n = tonumber(value) or 10
		IBCHAT_Fade.delay = math.max(0, math.min(60, math.floor(n + 0.5)))
		IBCHAT_FadeWakeAll()
	elseif id == "IBChatOptFadeTo" then
		local n = tonumber(value) or 50
		IBCHAT_Fade.to = math.max(0, math.min(100, n))
		IBCHAT_FadeWakeAll()
	elseif id == "IBChatOptLoc" then
		IBCHAT_LOC.coordsWord = IBCHAT_LOC.CleanWord(value, "loc")
	elseif id == "IBChatOptLocn" then
		IBCHAT_LOC.nearWord = IBCHAT_LOC.CleanWord(value, "locn")
	elseif id == "IBChatOptCursorKey" then
		if IBCORE_SetCursorKey ~= nil then IBCORE_SetCursorKey(value) end
	elseif id == "IBChatOptHistory" then
		IBCHAT_OptHistory = IBCHAT_OptBool(value, true)
		if not IBCHAT_OptHistory then
			Component.SaveSetting(IBCHAT_HISTORY_KEY, "")
			Component.SaveSetting(IBCHAT_HIST.activityKey, "")
		end
	elseif id == "IBChatOptResetGeom" then
		-- tick box used as a button: every click (tick or untick) resets
		if IBCHAT_RESET.loaded and IBCHAT_Loaded then IBCHAT_RESET.All() end
	end
	if IBCHAT_BETTER ~= nil and IBCHAT_BETTER.settingsOpen and IBCHAT_BETTER.RefreshSettingsPopup ~= nil then
		IBCHAT_BETTER.RefreshSettingsPopup()
	end
	end
end

function IBCHAT_SetJumpLabels()
	local ids = { "IBChatJumpText" }
	for i = 1, 4 do table.insert(ids, "IBChatFloatJumpText" .. i) end
	for _, id in ipairs(ids) do
		local w = Component.GetWidget(id)
		if w ~= nil then w:SetText("v Latest"); w:SetTextColor("#FFFFFF") end
	end
end


-- ---------- Reset Chat Settings (Options tick box used as a button) ----------
-- Puts every Chat setting back to its default, restores the default tabs
-- (General, Combat, Team/Squad, Army, all docked, in that order), re-docks
-- undocked tabs, puts the windows back to their default place and size,
-- saves those defaults and redraws the chat right away.
function IBCHAT_RESET.All()
	if not IBCHAT_Loaded or IBCHAT_FRAME == nil then return end
	if IBCHAT_CloseMenu ~= nil then IBCHAT_CloseMenu() end
	if IBCHAT_RenameIsOpen ~= nil and IBCHAT_RenameIsOpen() and IBCHAT_CloseRename ~= nil then IBCHAT_CloseRename() end
	-- saved option values: delete them so the defaults are used again
	for _, id in ipairs(IBCHAT_RESET.optionIds) do
		Component.SaveSetting("Option-checkbox:" .. id, nil)
		Component.SaveSetting("Option-slider:" .. id, nil)
		Component.SaveSetting("Option-textinput:" .. id, nil)
	end
	-- tabs: defaults, all docked
	IBCHAT_Tabs = IBCHAT_DefaultTabs()
	IBCHAT_ActiveTab = 1
	for k = 1, IBCHAT_MAX_FLOATS do
		local v = IBCHAT_Floats[k]
		if v ~= nil then v.tab = nil end
		Component.SaveSetting("IBChatGeom_float" .. k, nil)
		local fr = Component.GetFrame("IBChatFloat" .. k)
		if fr ~= nil then
			if fr.GetInitialDims ~= nil then fr:SetDims(fr:GetInitialDims()) end
			fr:SetParam("ScaleX", 1)
			fr:SetParam("ScaleY", 1)
		end
	end
	IBCHAT_SaveTabs()
	IBCHAT_TABOPT.ClearAll()   -- per-tab font / opacity / fade back to Default
	-- options
	IBCHAT_OptUnread = false
	IBCHAT_OptTime = true
	if IBCHAT_BETTER ~= nil then
		IBCHAT_BETTER.time24h = true
		IBCHAT_BETTER.timeSec = false
		IBCHAT_BETTER.defaultScale = 100
		IBCHAT_BETTER.scanRange = 15
	end
	IBCHAT_OptFont = 11
	IBCHAT_HeaderFontSize = 12
	IBCHAT_OptOpacity = 70
	IBCHAT_Fade.delay = 10
	IBCHAT_Fade.to = 50
	IBCHAT_OptHistory = true
	IBCHAT_LOC.coordsWord = "loc"
	IBCHAT_LOC.nearWord = "locn"
	if IBCORE_SetCursorKey ~= nil then IBCORE_SetCursorKey("") end
	-- main window place, size and scale
	IBCHAT_RESET.Main()
	-- redraw everything
	if IBCHAT_MainView ~= nil then IBCHAT_MainView.tab = IBCHAT_ActiveTab end
	IBCHAT_RefreshFloats()
	IBCHAT_ApplyHeaderFont()
	IBCHAT_ApplyFont()
	IBCHAT_ApplyOpacity()
	IBCHAT_ApplyUnreadOption()
	IBCHAT_ApplyVisibility()
	IBCHAT_UpdateTabBar(true)
	IBCHAT_Layout()
	for _, r in ipairs(IBCHAT_History) do r.text = IBCHAT_RecordText(r) end
	for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
	IBCHAT_FadeWakeAll()
	if IBCHAT_UpdateWedges ~= nil then IBCHAT_UpdateWedges() end
	IBCHAT_System("Chat settings, tabs and windows were reset to their defaults.")
end
IBCHAT_RESET.optionIds = { "IBChatOptUnread", "IBChatOptTime", "IBChatOptTime24h", "IBChatOptTimeSec",
	"IBChatOptFont", "IBChatOptHeaderFont", "IBChatOptScale",
	"IBChatOptOpacity", "IBChatOptFadeDelay", "IBChatOptFadeTo", "IBChatOptHistory", "IBChatOptResetGeom",
	"IBChatOptLoc", "IBChatOptLocn", "IBChatOptCursorKey", "IBChatOptScanRange" }

function IBCHAT_ChatSettingsLoaded()
	IBCHAT_SetJumpLabels()
	IBCHAT_FadeWakeAll()
	IBCHAT_ApplyFont()
	IBCHAT_ApplyHeaderFont()
	IBCHAT_ApplyOpacity()
	IBCHAT_ApplyUnreadOption()
	if IBCHAT_BETTER ~= nil then
		if IBCHAT_BETTER.ApplyScales ~= nil then IBCHAT_BETTER.ApplyScales() end
		if IBCHAT_BETTER.LayoutHeaderButtons ~= nil then IBCHAT_BETTER.LayoutHeaderButtons(IBCHAT_HeaderBarH()) end
	end
	IBCHAT_RestoreHistory()
end

-- Core chat: InfoBucket Chat is the chat, so its settings sit directly on Options > Interface > Chat.
-- Standalone addon: this addon's own entry in Options > Interface.
InterfaceOptions.NotifyOnLoaded(true)
InterfaceOptions.SetCallbackFunc(function(id, val)
	if id == "__LOADED" then IBCHAT_RESET.loaded = true; return end
	if id == "__DISPLAY" or id == "IBChatOptHeader" then return end
	IBChat_OnChatSetting(id, val)
end, "InfoBucket Chat")
InterfaceOptions.StartGroup({ id = "IBChatOptHeader", label = "Chat Window", checkbox = false, default = true })
InterfaceOptions.AddCheckBox({ id = "IBChatOptEnabled", label = "Show InfoBucket Chat", default = true,
	tooltip = "Turns the InfoBucket Chat window on or off. When it is off, the stock chat works as usual." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptStock", label = "Show Base Game Chat (Compare Mode)", default = false,
	tooltip = "Shows the base game chat window next to InfoBucket Chat. Same as /ibchat stock." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptUnread", label = "Tab Unread Highlights", default = false,
	tooltip = "Turns tabs gold when new messages arrive on them." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptTime", label = "Show Timestamps", default = true })
InterfaceOptions.AddCheckBox({ id = "IBChatOptTime24h", label = "24-Hour Time", default = true,
	tooltip = "Use 24-hour timestamps (14:05) instead of 12-hour (2:05 PM)." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptTimeSec", label = "Show Seconds in Timestamps", default = false,
	tooltip = "Show seconds in chat timestamps (14:05:09 or 2:05:09 PM)." })
InterfaceOptions.AddSlider({ id = "IBChatOptFont", label = "Font Size", default = 11, min = 10, max = 18, inc = 1 })
InterfaceOptions.AddSlider({ id = "IBChatOptHeaderFont", label = "Header Font Size", default = 12, min = 10, max = 18, inc = 1,
	tooltip = "Font size of the tab names on the tab bar and the titles of undocked tab windows." })
InterfaceOptions.AddSlider({ id = "IBChatOptScale", label = "Default Window Scale", default = 100, min = 50, max = 200, inc = 10, suffix = "%",
	tooltip = "Scales the whole chat window proportionally (text, tabs, buttons and frame). Can be overridden per tab." })
InterfaceOptions.AddSlider({ id = "IBChatOptOpacity", label = "Background Opacity", default = 70, min = 0, max = 100, inc = 1, suffix = "%" })
InterfaceOptions.AddSlider({ id = "IBChatOptFadeDelay", label = "Fade Delay", default = 10, min = 0, max = 60, inc = 1, suffix = " sec",
	tooltip = "Seconds without activity before the whole chat window fades. 0 = never fade." })
InterfaceOptions.AddSlider({ id = "IBChatOptFadeTo", label = "Fade To Opacity", default = 50, min = 0, max = 100, inc = 5, suffix = "%",
	tooltip = "How visible the whole chat window is after it fades. 100 = no fade." })
InterfaceOptions.AddSlider({ id = "IBChatOptScanRange", label = "Scan Hammer Range", default = 15, min = 5, max = 20, inc = 1, suffix = " m",
	tooltip = "How close (5-20 m) a Scan Hammer report must be for Share to Chat to list its materials." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptHistory", label = "Save Chat History Across /reloadui", default = true,
	tooltip = "Keeps up to 150 chat messages, plus a separate activity log (XP capped at the last 20 lines), after /reloadui." })
-- Reset "button" (made from a tick box, because this client has no option buttons)
InterfaceOptions.AddCheckBox({ id = "IBChatOptResetGeom", label = "Reset Chat Settings", default = false,
	tooltip = "Tick this box to put all Chat settings back to their defaults: tabs (names, channels, order, all docked), font sizes, opacity, fade, commands and window size and position. Click it again to untick it; every click resets." })
InterfaceOptions.StopGroup({})

-- ##########################################################################
-- Own component: events
-- ##########################################################################
function IBChat_OnPreReloadUI(args)
	if IBCHAT_SaveHistory ~= nil then IBCHAT_SaveHistory() end
end

-- ##########################################################################
-- Whole-window fade: after "Fade Delay" seconds without activity, the whole
-- chat window (text, tabs, background together) fades to "Fade To Opacity".
-- Background Opacity is the alpha of the background fill inside the window,
-- so the two multiply and never overwrite each other.
-- ##########################################################################
IBCHAT_Fade = { delay = 10, to = 50, optionsOpen = false }
IBCHAT_FadeState = setmetatable({}, { __mode = "k" })   -- [view] = { idle, alpha, hover }

function IBCHAT_FadeFrame(view)
	if view == nil then return nil end
	if view == IBCHAT_MainView then return Component.GetFrame("IBChat") end
	return view.FRAME
end

function IBCHAT_FadeStateOf(view)
	local st = IBCHAT_FadeState[view]
	if st == nil then st = { idle = 0, alpha = 1, hover = 0 }; IBCHAT_FadeState[view] = st end
	return st
end

function IBCHAT_FadeSetAlpha(view, a, dur)
	local st = IBCHAT_FadeStateOf(view)
	if math.abs(st.alpha - a) < 0.005 then return end
	st.alpha = a
	local f = IBCHAT_FadeFrame(view)
	if f == nil then return end
	if dur ~= nil and dur > 0 and f.ParamTo ~= nil then
		f:ParamTo("alpha", a, dur)
	elseif f.SetParam ~= nil then
		f:SetParam("alpha", a)
	end
end

-- something happened in this window: full opacity, idle timer starts again
function IBCHAT_FadeWake(view)
	if view == nil then return end
	local st = IBCHAT_FadeStateOf(view)
	st.idle = 0
	IBCHAT_FadeSetAlpha(view, 1, 0.15)
end

function IBCHAT_FadeWakeAll()
	for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_FadeWake(v) end
end

function IBCHAT_FadeHover(view, inside)
	if view == nil then return end
	local st = IBCHAT_FadeStateOf(view)
	if inside then st.hover = st.hover + 1 else st.hover = math.max(0, st.hover - 1) end
	if inside then IBCHAT_FadeWake(view) end
	-- leaving: the idle timer starts again from now
	if not inside and st.hover == 0 then st.idle = 0 end
end

-- windows that must stay fully visible right now
function IBCHAT_FadeHeld(view)
	if IBCHAT_Typing then return true end
	if IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor() then return true end
	if IBCHAT_Fade.optionsOpen then return true end
	local st = IBCHAT_FadeStateOf(view)
	if st.hover > 0 then return true end
	return false
end

function IBCHAT_FadeTick()
	local step = 0.5
	for _, v in ipairs(IBCHAT_AllViews()) do
		local st = IBCHAT_FadeStateOf(v)
		local delay, target = IBCHAT_Fade.delay, IBCHAT_Fade.to / 100
		if IBCHAT_TABOPT ~= nil then delay, target = IBCHAT_TABOPT.FadeFor(v) end
		if delay <= 0 or IBCHAT_FadeHeld(v) then
			st.idle = 0
			IBCHAT_FadeSetAlpha(v, 1, 0.15)
		else
			st.idle = st.idle + step
			if st.idle >= delay then
				IBCHAT_FadeSetAlpha(v, target, 0.6)
			end
		end
	end
	callback(IBCHAT_FadeTick, nil, step)
end

function IBCHAT_FadeStart()
	IBCHAT_FadeWakeAll()
	callback(IBCHAT_FadeTick, nil, 0.5)
end

function IBChat_OnFadeHover(args, inside)
	local view = IBCHAT_MainView
	if type(args) == "table" and args.widget ~= nil and args.widget.GetTag ~= nil then
		local t = tonumber(args.widget:GetTag())
		if t ~= nil and IBCHAT_Floats[t] ~= nil then view = IBCHAT_Floats[t] end
	end
	IBCHAT_FadeHover(view, inside)
end
function IBChat_OnFadeEnter(args) IBChat_OnFadeHover(args, true) end
function IBChat_OnFadeLeave(args) IBChat_OnFadeHover(args, false) end

function IBChat_OnOptionsDisplay(args)
	local vis = type(args) == "table" and args.visible
	IBCHAT_Fade.optionsOpen = (vis == true or vis == "true")
	if IBCHAT_Fade.optionsOpen then IBCHAT_FadeWakeAll() end
end

-- ##########################################################################
-- Core chat additions (core-edits): InfoBucket Chat runs inside the base game
-- chat component (R5Chat). These globals are used by IBChatCore.lua.
-- ##########################################################################

-- True if "author" is on the ignore list saved by the base game chat
-- (setting "IGNORE_LIST_<name>" of this component, which is R5Chat).
function IBCHAT_IsIgnored(author, channel)
	if type(author) ~= "string" or author == "" or channel == "radio" then return false end
	local me = IBCHAT_Name
	if me == nil or me == "" then
		if Player == nil or Player.GetInfo == nil then return false end
		me = IBCHAT_NameString(Player.GetInfo())
	end
	if type(me) ~= "string" or me == "" then return false end
	local norm = normalize
	if type(norm) ~= "function" then norm = string.lower end
	-- (this UI has no pcall) an unset setting comes back as no value
	-- IBCHAT_IGNORE also matches names with an army tag in front and ignores case
	if IBCHAT_IGNORE ~= nil then return IBCHAT_IGNORE.Has(author) end
	local list = Component.GetSetting("IGNORE_LIST_" .. norm(me))
	if type(list) ~= "table" then return false end
	return list[norm(author)] ~= nil
end

-- Lines the base game chat makes itself (system messages, ignore list replies,
-- /help, channel join / leave, players joining / leaving, friend request declined).
function IBCHAT_CoreNotice(channel, author, text)
	if text == nil or text == "" then return end
	channel = string.lower(tostring(channel or "system"))
	if channel == "reply" then return end   -- own whispers: already shown by IBCHAT_HookWhisperSend
	if IBCHAT_COLORS[channel] == nil then channel = "system" end
	if author ~= nil and author ~= "" then
		text = (IBCHAT_TAGS[channel] or "") .. tostring(author) .. ": " .. tostring(text)
	end
	IBCHAT_AddLine(channel, tostring(text), IBCHAT_ChannelColor(channel))
end

-- ##########################################################################
-- Alt mouse + drag a tab off to undock it (core-edits)
-- Added at the end of the file so it can use the tab and window locals above.
-- Called from IBChatCore.lua (IBCore_AltTick, IBCore_TabDragTick).
-- ##########################################################################

-- Functions IBChatCore.lua uses. Everything is stored in one table so this
-- file does not need more top-level locals (Lua 5.1 allows 200 per file).
IBCHAT_CORE = {}

-- ---------- small helpers ----------
function IBCHAT_CORE.IBCORE_ButtonDown()
	if Component.GetMouseButtonState == nil then return nil end
	local b = Component.GetMouseButtonState()
	return b and true or false
end

function IBCHAT_CORE.IBCORE_InRect(px, py, x, y, w, h, pad)
	pad = pad or 0
	return px >= x - pad and px <= x + w + pad and py >= y - pad and py <= y + h + pad
end

-- How far (px) a point is outside a rectangle. 0 when it is inside.
function IBCHAT_CORE.IBCORE_DistOutside(px, py, x, y, w, h)
	local dx, dy = 0, 0
	if px < x then dx = x - px elseif px > x + w then dx = px - (x + w) end
	if py < y then dy = y - py elseif py > y + h then dy = py - (y + h) end
	return math.max(dx, dy)
end

function IBCHAT_CORE.IBCORE_DockedCount()
	local n = 0
	for _, t in ipairs(IBCHAT_Tabs) do if t.docked then n = n + 1 end end
	return n
end

function IBCHAT_CORE.IBCORE_FreeFloat()
	for k = 1, IBCHAT_MAX_FLOATS do
		if IBCHAT_Floats[k] ~= nil and IBCHAT_Floats[k].tab == nil then return true end
	end
	return false
end

-- ---------- Alt mouse ----------
-- The game shows the mouse cursor while Alt is held. InfoBucket Chat already
-- hears about that through ON_INPUT_MODE_CHANGED and then shows the resize
-- wedges. This keeps the tab bar awake (no fade) while the cursor is on, so
-- tabs, links and the wedges can be clicked without pressing Enter first.
IBCHAT_CORE.CursorOn = function ()
	return IBCHAT_GlobalCursor and true or false
end

IBCHAT_CORE.OnCursorChanged = function (on)
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil then
		local interact = on or IBCHAT_Typing or (IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor())
		if IBCHAT_FosterBlocksEsc() then interact = false end
		IBCHAT_FRAME:SetInteractable(interact and true or false)
	end
	if on and IBCHAT_FadeWakeAll ~= nil then IBCHAT_FadeWakeAll() end
	if IBCHAT_UpdateWedges ~= nil then IBCHAT_UpdateWedges() end
end

-- While the cursor is on (and we are not typing), keep the chat windows at
-- full opacity so the tab bar and wedges are easy to see and click.
IBCHAT_CORE.KeepAwake = function ()
	if IBCHAT_Typing or not IBCHAT_GlobalCursor then return end
	if IBCHAT_FadeWakeAll ~= nil then IBCHAT_FadeWakeAll() end
end

-- Alt mouse fix: IBChatCore.lua turns the cursor on while Alt is held.
-- These tell it when the chat itself needs the cursor / keyboard.
IBCHAT_CORE.IsTyping = function ()
	return IBCHAT_Typing and true or false
end

IBCHAT_CORE.TextBoxOpen = function ()
	if IBCHAT_TextBoxOpen ~= nil and IBCHAT_TextBoxOpen() then return true end
	if IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor() then return true end
	if IBCHAT_CursorHeldForMenu then return true end
	return false
end

-- Called when Alt turned the cursor on or off.
IBCHAT_CORE.AltCursor = function (on)
	IBCHAT_GlobalCursor = on and true or false
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil then
		local interact = on or IBCHAT_Typing or (IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor())
		if IBCHAT_FosterBlocksEsc() then interact = false end
		IBCHAT_FRAME:SetInteractable(interact and true or false)
	end
	if on and IBCHAT_FadeWakeAll ~= nil then IBCHAT_FadeWakeAll() end
	if IBCHAT_UpdateWedges ~= nil then IBCHAT_UpdateWedges() end
	if IBCHAT_DragOnModeChanged ~= nil and not on then IBCHAT_DragOnModeChanged() end
end

-- ---------- drag a tab off ----------
IBCHAT_CORE.IBCORE_TAB_PULL = 30      -- px away from the tab bar before the tab pops out
IBCHAT_CORE.IBCORE_TabDrag = nil      -- { tab = index, moved = false, torn = false }
IBCHAT_CORE.IBCORE_SkipClick = false  -- the mouse up after a drag must not also switch tabs

-- ---------- drag a tab sideways along the tab bar to reorder tabs ----------
-- Dragging a docked tab left/right while the mouse stays on (or near) the tab
-- bar moves it past a neighbour once the mouse passes that neighbour's centre.
-- Pulling the tab vertically off the bar still undocks it, as before.
IBCHAT_REORDER = { startDist = 6 }   -- px of sideways movement before reordering starts

-- Swap two tabs in the tab list and keep every tab number pointing at the same tab.
function IBCHAT_REORDER.Swap(a, b)
	if a == b or IBCHAT_Tabs[a] == nil or IBCHAT_Tabs[b] == nil then return end
	IBCHAT_Tabs[a], IBCHAT_Tabs[b] = IBCHAT_Tabs[b], IBCHAT_Tabs[a]
	local function fix(i)
		if i == a then return b elseif i == b then return a end
		return i
	end
	IBCHAT_ActiveTab = fix(IBCHAT_ActiveTab)
	if IBCHAT_MainView ~= nil and IBCHAT_MainView.tab ~= nil then IBCHAT_MainView.tab = fix(IBCHAT_MainView.tab) end
	if IBCHAT_MenuTab ~= nil then IBCHAT_MenuTab = fix(IBCHAT_MenuTab) end
	if IBCHAT_RenameTab ~= nil then IBCHAT_RenameTab = fix(IBCHAT_RenameTab) end
	for k = 1, IBCHAT_MAX_FLOATS do
		local v = IBCHAT_Floats[k]
		if v ~= nil and v.tab ~= nil then v.tab = fix(v.tab) end
	end
end

-- Called while a docked tab is held and the mouse is still near the tab bar.
function IBCHAT_REORDER.Drag(d, cx)
	if d == nil or cx == nil then return end
	if d.startX == nil then d.startX = cx end
	if not d.reordered and math.abs(cx - d.startX) < IBCHAT_REORDER.startDist then return end
	local tab = IBCHAT_Tabs[d.tab]
	if tab == nil or not tab.docked then return end
	local changed = false
	for _ = 1, IBCHAT_MAX_TABS do
		-- docked tabs in bar order: order[s] = tab index shown in slot s
		local order = {}
		for i, t in ipairs(IBCHAT_Tabs) do if t.docked then table.insert(order, i) end end
		local pos = nil
		for s, i in ipairs(order) do if i == d.tab then pos = s end end
		if pos == nil then break end
		local moved = false
		if pos < #order then
			local g = Component.GetWidget("IBChatTabSlot" .. (pos + 1))
			local nx, ny, nw, nh = nil, nil, nil, nil
			if g ~= nil then nx, ny, nw, nh = IBCHAT_FrameRect(g) end
			if nx ~= nil and cx > nx + nw / 2 then
				IBCHAT_REORDER.Swap(d.tab, order[pos + 1])
				d.tab = order[pos + 1]
				moved = true
			end
		end
		if not moved and pos > 1 then
			local g = Component.GetWidget("IBChatTabSlot" .. (pos - 1))
			local px, py, pw, ph = nil, nil, nil, nil
			if g ~= nil then px, py, pw, ph = IBCHAT_FrameRect(g) end
			if px ~= nil and cx < px + pw / 2 then
				IBCHAT_REORDER.Swap(d.tab, order[pos - 1])
				d.tab = order[pos - 1]
				moved = true
			end
		end
		if not moved then break end
		changed = true
	end
	if changed then
		d.reordered = true
		IBCHAT_UpdateTabBar(true)
		IBCHAT_TABNAME.RelayoutSoon()
		if IBCHAT_MainView ~= nil then IBCHAT_MainView.tab = IBCHAT_ActiveTab end
		IBCHAT_SaveTabs()
	end
end

-- How far (px) a point is above or below a rectangle. 0 when inside vertically.
function IBCHAT_REORDER.VertOutside(py, y, h)
	if py < y then return y - py end
	if py > y + h then return py - (y + h) end
	return 0
end

-- Mouse down on a tab in the main tab bar.
function IBChat_OnTabDown(args)
	IBCHAT_CORE.IBCORE_SkipClick = false
	if type(args) ~= "table" or args.widget == nil then return end
	local slot = tonumber(args.widget:GetTag())
	local i = slot and IBCHAT_TabForSlot(slot)
	if i == nil then return end
	IBCHAT_CORE.IBCORE_TabDrag = { tab = i, moved = false, torn = false, startX = IBCHAT_Cursor() }
end

-- Called by IBChatCore.lua every 0.03 s while a tab is held.
-- Returns true while the drag is still going on.
IBCHAT_CORE.TabDragTick = function ()
	local d = IBCHAT_CORE.IBCORE_TabDrag
	if d == nil then return false end
	local down = IBCHAT_CORE.IBCORE_ButtonDown()
	local cx, cy = IBCHAT_Cursor()
	if down == false then
		-- button released
		IBCHAT_CORE.IBCORE_TabDrag = nil
		if d.torn or d.reordered then
			IBCHAT_CORE.IBCORE_SkipClick = true
			IBCHAT_UpdateTabBar(true)
			IBCHAT_TABNAME.RelayoutSoon()   -- drop after reorder / undock
			-- the new window was following the mouse: stop it and check
			-- whether it was dropped back on the main tab bar
			if IBCHAT_Drag ~= nil and IBCHAT_Drag.fromTabDrag then IBCHAT_FinishDrag() end
		end
		return false
	end
	if cx == nil or d.torn then return true end
	local bar = Component.GetWidget("IBChatTabs")
	if bar == nil then return true end
	local x, y, w, h = IBCHAT_FrameRect(bar)
	if x == nil then return true end
	-- only pulling vertically off the tab bar undocks; sideways movement reorders
	if IBCHAT_REORDER.VertOutside(cy, y, h) < IBCHAT_CORE.IBCORE_TAB_PULL then
		IBCHAT_REORDER.Drag(d, cx)
		return true
	end

	-- pulled far enough off the tab bar: undock this tab
	local tab = IBCHAT_Tabs[d.tab]
	if tab == nil or not tab.docked then IBCHAT_CORE.IBCORE_TabDrag = nil; return false end
	if IBCHAT_CORE.IBCORE_DockedCount() <= 1 then
		d.torn = true   -- do not repeat the message while the button is held
		IBCHAT_CORE.IBCORE_SkipClick = true
		IBCHAT_System("The last tab in the main chat window cannot be undocked.")
		return true
	end
	if not IBCHAT_CORE.IBCORE_FreeFloat() then
		d.torn = true
		IBCHAT_CORE.IBCORE_SkipClick = true
		IBCHAT_System("Only " .. IBCHAT_MAX_FLOATS .. " chat tabs can be undocked at the same time.")
		return true
	end
	d.torn = true
	IBCHAT_CORE.IBCORE_SkipClick = true
	IBCHAT_DockToggle(d.tab)
	-- put the new window under the mouse, title bar at the cursor
	local f = nil
	for k = 1, IBCHAT_MAX_FLOATS do
		if IBCHAT_Floats[k] ~= nil and IBCHAT_Floats[k].tab == d.tab then f = k end
	end
	if f ~= nil then
		local frame = IBCHAT_Floats[f].FRAME
		local fx, fy, fw, fh = IBCHAT_FrameRect(frame)
		if fx ~= nil then
			local nx, ny, nw, nh = IBCHAT_ClampRect("float" .. f, cx - fw / 2, cy - 9, fw, fh)
			IBCHAT_PlaceFrame(frame, nx, ny, nw, nh)
			IBCHAT_SaveGeom("float" .. f)
		end
		-- if the button is still held, keep moving the new window with the mouse
		if down == true then
			if IBCHAT_Drag ~= nil then IBCHAT_FinishDrag() end
			IBCHAT_Drag = { kind = "move", key = "float" .. f, frame = frame, fromTabDrag = true }
			frame:SetDims("relative:cursor")
		end
	end
	IBCHAT_KeepTypingAfterTabAction()
	return true
end

-- Mouse up on a tab: switch to it, unless this was the end of a drag.
IBCHAT_CORE.IBCORE_OldTabClick = IBChat_OnTabClick
function IBChat_OnTabClick(args)
	local dd = IBCHAT_CORE.IBCORE_TabDrag
	if dd ~= nil and dd.reordered then IBCHAT_CORE.IBCORE_SkipClick = true end
	if IBCHAT_CORE.IBCORE_SkipClick then
		IBCHAT_CORE.IBCORE_SkipClick = false
		IBCHAT_CORE.IBCORE_TabDrag = nil
		return
	end
	IBCHAT_CORE.IBCORE_TabDrag = nil
	IBCHAT_CORE.IBCORE_OldTabClick(args)
end

-- After an undocked window was moved: if its title bar was dropped on the
-- main tab bar, dock it again.
-- After an undocked window was moved: if it was dropped over the main chat
-- window (anywhere on it, not only the tab bar), dock it again.
IBCHAT_CORE.CheckDropOnMain = function (key)
	local n = tonumber(string.match(key or "", "^float(%d)$"))
	if n == nil then return end
	local view = IBCHAT_Floats[n]
	if view == nil or view.tab == nil then return end
	if not IBCHAT_ShouldShow() then return end
	local fx, fy, fw, fh = IBCHAT_FrameRect(view.FRAME)
	local x, y, w, h = IBCHAT_FrameRect(IBCHAT_FRAME)
	if fx == nil or x == nil then return end
	local inside = function (px, py)
		return IBCHAT_CORE.IBCORE_InRect(px, py, x, y, w, h, 0)
	end
	-- the mouse, or the middle of the floating window's title bar, or the
	-- middle of the floating window
	local cx, cy = IBCHAT_Cursor()
	local hit = (cx ~= nil and inside(cx, cy))
		or inside(fx + fw / 2, fy + 9)
		or inside(fx + fw / 2, fy + fh / 2)
	if hit then
		IBCHAT_DockToggle(view.tab)
		IBCHAT_KeepTypingAfterTabAction()
	end
end

IBCHAT_CORE.DragEnded = function (d)
	if d == nil or d.kind ~= "move" then return end
	IBCHAT_CORE.CheckDropOnMain(d.key)
end

IBCHAT_CORE.TabDragActive = function ()
	return IBCHAT_CORE.IBCORE_TabDrag ~= nil
end

-- Options > Interface > Chat > Commands > Location: command words for sharing your location.
local IBCHAT_COMMANDS_SUBTAB = { "Commands" }
InterfaceOptions.StartGroup({ id = "IBChatOptLocHeader", label = "Location", subtab = IBCHAT_COMMANDS_SUBTAB, checkbox = false, default = true })
InterfaceOptions.AddTextInput({ id = "IBChatOptLoc", label = "Coords Command", subtab = IBCHAT_COMMANDS_SUBTAB, default = "loc", maxlen = 24,
	tooltip = "Posts your coordinates, for example (-620, -664). Works as /loc at the start of a message and as ;loc anywhere in it. Type a different word to change it. Leave it blank to turn it off." })
InterfaceOptions.AddTextInput({ id = "IBChatOptLocn", label = "Near Tower Command", subtab = IBCHAT_COMMANDS_SUBTAB, default = "locn", maxlen = 24,
	tooltip = "Posts your coordinates and the nearest SIN tower or watchtower, for example (-620, -664) near Copacabana. Works as /locn at the start of a message and as ;locn anywhere in it. Type a different word to change it. Leave it blank to turn it off." })
InterfaceOptions.StopGroup({ subtab = IBCHAT_COMMANDS_SUBTAB })

-- Options > Interface > Chat > Commands > Mouse Control: the Show Mouse Cursor key.
-- Default blank = unbound. lib_UserKeybinds calls this while the key is held.
InterfaceOptions.StartGroup({ id = "IBChatOptCursorHeader", label = "Mouse Control", subtab = IBCHAT_COMMANDS_SUBTAB, checkbox = false, default = true })
InterfaceOptions.AddTextInput({ id = "IBChatOptCursorKey", label = "Show Mouse Cursor Key", subtab = IBCHAT_COMMANDS_SUBTAB, default = "", maxlen = 3, whitespace = false,
	tooltip = "Hold this key to show the mouse cursor, like Alt in other games. Use one letter, number, F1-F12 or ` (~). Blank = unbound." })
InterfaceOptions.StopGroup({ subtab = IBCHAT_COMMANDS_SUBTAB })

-- ##########################################################################
-- Bridge hooks for IBChatBetter.lua (zero new top-level locals)
-- ##########################################################################
function IBCHAT_BindBetter()
	if IBCHAT_BETTER == nil then return end
	IBCHAT_BETTER.ConnectedChannels = function ()
		local out = {}
		local order = (IBCHAT_TABCYCLE ~= nil and IBCHAT_TABCYCLE.order) or { "zone", "say", "yell", "squad", "team", "army", "lobby" }
		for _, ch in ipairs(order) do
			if IBCHAT_CONNECTED[ch] then table.insert(out, ch) end
		end
		return out
	end
	IBCHAT_BETTER.CloseMenu = function ()
		IBCHAT_CloseMenu()
	end
	IBCHAT_BETTER.CloseTypingForMenu = function ()
		IBCHAT_CloseTypingForMenu()
	end
	IBCHAT_BETTER.ReleaseMenuCursor = function ()
		IBCHAT_ReleaseMenuCursor()
	end
	IBCHAT_BETTER.OpenCopy = function (text, title, width)
		IBCHAT_OpenCopy(text, title, width)
	end
	IBCHAT_BETTER.GetDefaultSettings = function ()
		return {
			font = IBCHAT_OptFont,
			headerFont = IBCHAT_HeaderFontSize,
			scale = IBCHAT_BETTER.defaultScale,
			opacity = IBCHAT_OptOpacity,
			fadeDelay = IBCHAT_Fade.delay,
			fadeTo = IBCHAT_Fade.to,
			time = IBCHAT_OptTime,
			time24h = IBCHAT_BETTER.time24h,
			timeSec = IBCHAT_BETTER.timeSec,
			unread = IBCHAT_OptUnread,
			history = IBCHAT_OptHistory,
			scanRange = IBCHAT_BETTER.ScanRange ~= nil and IBCHAT_BETTER.ScanRange() or 15,
		}
	end
	IBCHAT_BETTER.RefreshTimestamps = function ()
		for _, r in ipairs(IBCHAT_History) do r.text = IBCHAT_RecordText(r) end
		for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
	end
	IBCHAT_BETTER.GetMainFrame = function ()
		return IBCHAT_FRAME
	end
	IBCHAT_BETTER.UpdateClickOutside = function ()
		if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
	end
	IBCHAT_BETTER.GetScaleTargets = function ()
		local out = {}
		if IBCHAT_FRAME ~= nil then
			local mt = IBCHAT_MainView ~= nil and IBCHAT_Tabs[IBCHAT_MainView.tab or 0] or nil
			table.insert(out, { frame = IBCHAT_FRAME, tab = mt })
		end
		if IBCHAT_Floats ~= nil then
			for k = 1, IBCHAT_MAX_FLOATS do
				local v = IBCHAT_Floats[k]
				if v ~= nil and v.FRAME ~= nil then
					local ft = IBCHAT_Tabs[v.tab or 0]
					table.insert(out, { frame = v.FRAME, tab = ft })
				end
			end
		end
		return out
	end
	IBCHAT_BETTER.GetHistory = function () return IBCHAT_History end
	IBCHAT_BETTER.GetTabs = function () return IBCHAT_Tabs end
	-- Redraw lines whose text changed in place (CY reward quality filled in
	-- later). Updates the existing line widgets, so scroll position stays.
	IBCHAT_BETTER.RedrawLootLines = function ()
		for _, r in ipairs(IBCHAT_History) do r.text = IBCHAT_RecordText(r) end
		if IBCHAT_ScheduleHistorySave ~= nil then IBCHAT_ScheduleHistorySave() end
		if IBCHAT_AllViews == nil then return end
		for _, v in ipairs(IBCHAT_AllViews()) do
			if v ~= nil and type(v.lines) == "table" then
				for _, L in ipairs(v.lines) do
					local rec = L.rec
					if rec ~= nil and L.TEXT ~= nil and (rec.channel == "loot" or rec.channel == "loot_others") then
						L.TEXT:SetTextColor(IBCHAT_ChannelColor(rec.channel))
						L.TEXT:SetText(rec.text)
						if rec.itemColor ~= nil and rec.itemName ~= nil and rec.itemName ~= "" then
							local s = string.find(rec.text, rec.itemName, 1, true)
							if s ~= nil then
								-- same colour span rule as IBCHAT_ViewAddRecord in this addon
								L.TEXT:SetTextColor(rec.itemColor, nil, s, s + string.len(rec.itemName) - 1)
							end
						end
					end
				end
				IBCHAT_ViewLayout(v)
			end
		end
	end
end

-- ##########################################################################
-- Standalone addon: keep the base game chat (R5Chat) off screen
-- ##########################################################################
-- Stock chat: move it off the screen (MadBuffoon: "just move it off the screen")
-- Same event and same target format the Lobby uses:
--   {foster="LobbyScreen:ChatGroup", tab="lobby", channel="lobby", inputLock=true, fosterheight=...}
-- We send our own off-screen Group "<this addon>:IBChatStockHolder" with
-- inputLock=true and WITHOUT tab / channel.
-- With inputLock=true the stock chat no longer takes the keyboard.

function IBCHAT_GetHolderPath()
	if IBCHAT_HolderPath == nil then
		IBCHAT_HolderPath = Component.GetInfo() .. ":IBChatStockHolder"
	end
	return IBCHAT_HolderPath
end

-- Send our park request: stock moves its window into our off-screen holder
-- and hides its Main frame (stock R5Chat OnFosterRequest: FRAME:Hide()).
function IBCHAT_SendParkStock()
	Component.GenerateEvent("MY_FOSTER_CHAT_TAB", {
		foster = IBCHAT_GetHolderPath(),
		fosterheight = 225,
		inputLock = true,
	})
end

-- Stock R5Chat shows its own Main frame again (FRAME:Show) every time it adds a
-- chat line, and when the HUD comes back. While it is parked in our off-screen
-- holder that makes the base game chat window pop up. Send our park request
-- again so stock hides its Main frame again: once right away (next frame) and
-- once more 0.1 s later, in case stock adds its line after the first re-hide.
function IBCHAT_RehideStockFrame()
	IBCHAT_RehidePending = false
	if not IBCHAT_Loaded or not IBCHAT_Enabled then return end
	if IBCHAT_ShowStock or not IBCHAT_StockParked then return end
	-- while a screen borrows the chat, only re-hide if we parked stock ourselves
	if IBCHAT_ExternalFoster and not IBCHAT_FosterOurs then return end
	IBCHAT_SendParkStock()
end

-- call after anything that makes stock chat add a line; many lines in one
-- frame schedule only one re-hide
function IBCHAT_ScheduleRehideStock()
	if IBCHAT_RehidePending then return end
	if not IBCHAT_Loaded or not IBCHAT_Enabled then return end
	if IBCHAT_ShowStock or not IBCHAT_StockParked then return end
	IBCHAT_RehidePending = true
	callback(IBCHAT_RehideStockFrame, nil, 0)
	callback(IBCHAT_RehideStockFrame, nil, 0.1)
end

IBCHAT_ParkStockChat = function ()
	if not IBCHAT_Loaded or not IBCHAT_Enabled or IBCHAT_ExternalFoster then return end
	if IBCHAT_ShowStock then return end   -- compare mode: leave the stock chat where it is
	if IBCHAT_StockParked then return end
	IBCHAT_StockParked = true
	IBCHAT_SendParkStock()
	if IBCHAT_UpdateWedges ~= nil then
		callback(IBCHAT_UpdateWedges, nil, 0.1)
		callback(IBCHAT_UpdateWedges, nil, 1.2)
	end
end

function IBCHAT_RetryPark()
	if IBCHAT_StockParked then return end
	IBCHAT_ParkStockChat()
end

function IBCHAT_UnparkStockChat()
	if not IBCHAT_StockParked then return end
	IBCHAT_StockParked = false
	-- foster = nil gives the stock chat back to its normal window
	Component.GenerateEvent("MY_FOSTER_CHAT_TAB", { foster = nil })
end

-- While our chat is borrowed by a screen, the base game chat is in that panel
-- too (under ours). Move it into our off-screen holder.
function IBCHAT_ParkStockWhileBorrowed()
	if not IBCHAT_ExternalFoster or not IBCHAT_FosterOurs then return end
	if IBCHAT_ShowStock or not IBCHAT_Enabled then return end
	IBCHAT_StockParked = true
	IBCHAT_SendParkStock()
end

-- Safety net: every 0.5 s, while stock is parked and compare mode is off,
-- send the park request again. Stock hides its Main frame again, so even a
-- line we did not hear about cannot leave the base game chat popped open.
IBCHAT_STOCK_WATCH_SECONDS = 0.5
function IBCHAT_StockWatchTick()
	if IBCHAT_Loaded and IBCHAT_Enabled and IBCHAT_StockParked and not IBCHAT_ShowStock
		and not (IBCHAT_ExternalFoster and not IBCHAT_FosterOurs) then
		IBCHAT_SendParkStock()
	end
	callback(IBCHAT_StockWatchTick, nil, IBCHAT_STOCK_WATCH_SECONDS)
end

IBCHAT_ApplyStockMode = function ()
	if not IBCHAT_Loaded or IBCHAT_ExternalFoster then return end
	if IBCHAT_ShowStock or not IBCHAT_Enabled then
		IBCHAT_UnparkStockChat()
	else
		IBCHAT_StockParked = false
		IBCHAT_ParkStockChat()
	end
end

-- Give the mouse back after switching compare mode, unless we are typing or a
-- text box (Rename / Copy Name) is open.
function IBCHAT_ReleaseAfterStockToggle()
	if IBCHAT_Typing then return end
	if IBCHAT_TextBoxOpen ~= nil and IBCHAT_TextBoxOpen() then return end
	if IBCHAT_INPUT.HasFocus == nil or IBCHAT_INPUT:HasFocus() then IBCHAT_INPUT:ReleaseFocus() end
	Component.SetTextInput(nil)
	IBCHAT_INPUT:Show(false)
	Component.SetInputMode(nil)
end

function IBCHAT_SetShowStock(on, quiet)
	IBCHAT_ShowStock = on and true or false
	Component.SaveSetting("IBChatShowStock", IBCHAT_ShowStock and "1" or "0")
	Component.SaveSetting("Option-checkbox:IBChatOptStock", IBCHAT_ShowStock)
	IBCHAT_ApplyStockMode()
	IBCHAT_ReleaseAfterStockToggle()
	if not quiet then
		if IBCHAT_ShowStock then
			IBCHAT_System("Base game chat window is ON (compare mode). Type /ibchat stock to hide it.")
		else
			IBCHAT_System("Base game chat window is OFF. Type /ibchat stock to show it.")
		end
	end
end

function IBCHAT_LoadShowStock()
	local v = Component.GetSetting("IBChatShowStock")
	IBCHAT_ShowStock = (v == "1" or v == 1 or v == true)
end

-- "Show InfoBucket Chat" option: off = our chat hides and the stock chat works as usual.
function IBChat_OnOption(value)
	IBCHAT_Enabled = IBCHAT_IsOn(value)
	if IBCHAT_Loaded then
		IBCHAT_ApplyVisibility()
		if IBCHAT_Enabled then IBCHAT_ApplyStockMode() else IBCHAT_UnparkStockChat() end
	end
end

-- ##########################################################################
-- Standalone addon: notices the base game chat prints by itself
-- ##########################################################################
-- Stock ChatOptions.lua defaults for "log myself joining / leaving" and
-- "log other players joining / leaving".
IBCHAT_STOCKLOG = {
	logSelf = { team = true, army = true, twitch = true, lobby = true },
	logOthers = { squad = true, army = true, lobby = true },
}

function IBCHAT_StockChannelName(ch)
	local names = { say = "Local", yell = "Yell", zone = "Zone", squad = "Squad", team = "Team",
		army = "Army", lobby = "Lobby", twitch = "Twitch", whisper = "Whisper" }
	local n = Component.LookupText ~= nil and Component.LookupText("CHAT_" .. tostring(ch) .. "_NAME") or nil
	if type(n) == "string" and n ~= "" and string.find(n, "UIKey", 1, true) == nil then return n end
	return names[ch] or tostring(ch)
end

-- localized text; fallback (with one %s) if the key is missing
function IBCHAT_Lookup(key, arg, fallback)
	local t = nil
	if Component.LookupText ~= nil then
		if arg ~= nil then t = Component.LookupText(key, arg) else t = Component.LookupText(key) end
	end
	if type(t) ~= "string" or t == "" or string.find(t, "UIKey", 1, true) ~= nil then
		if arg ~= nil and string.find(fallback, "%%s") then t = string.format(fallback, tostring(arg))
		else t = fallback end
	end
	return t
end

-- a line on a channel, like stock PrepChatMessage(channel, nil, text)
function IBCHAT_StockNotice(channel, text)
	if text == nil or text == "" then return end
	channel = string.lower(tostring(channel or "system"))
	if IBCHAT_COLORS[channel] == nil then channel = "system" end
	IBCHAT_AddLine(channel, tostring(text), IBCHAT_ChannelColor(channel))
end

-- MY_SYSTEM_MESSAGE (the core chat got these through the stock backend)
function IBChat_OnSystemMessage(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) ~= "table" then return end
	if args.json then args = jsontotable(args.json) end
	if type(args) ~= "table" then return end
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
	if text == nil or text == "" then return end
	IBCHAT_System(tostring(text))
end

local function IBCHAT_MyChatName()
	if IBCHAT_Name ~= nil then return IBCHAT_Name end
	if Player ~= nil and Player.GetInfo ~= nil then return IBCHAT_NameString(Player.GetInfo()) end
	return nil
end

local function IBCHAT_SameName(a, b)
	if type(a) ~= "string" or type(b) ~= "string" then return false end
	return string.lower(a) == string.lower(b)
end

-- ON_AFK_CHANGED
IBCHAT_AFKMessage = nil
function IBChat_OnAFKChanged(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) ~= "table" then return end
	if args.isAfk then
		IBCHAT_System(IBCHAT_Lookup("AFK_ENTER", nil, "You are now AFK."))
	else
		IBCHAT_AFKMessage = nil
		IBCHAT_System(IBCHAT_Lookup("AFK_LEAVE", nil, "You are no longer AFK."))
	end
end

-- ON_PLAYER_JOINED_CHAT_CHANNEL
function IBChat_OnPlayerJoinChannel(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) ~= "table" or args.channel == nil then return end
	local ch = string.lower(tostring(args.channel))
	if IBCHAT_STOCKLOG.logOthers[ch] and not IBCHAT_SameName(IBCHAT_MyChatName(), args.player_name) then
		local name = IBCHAT_StockChannelName(ch)
		local t = Component.LookupText ~= nil and Component.LookupText("PLAYER_JOINED_CHAT", args.player_name, name) or nil
		if type(t) ~= "string" or t == "" or string.find(t, "UIKey", 1, true) ~= nil then
			t = tostring(args.player_name) .. " has joined " .. name .. "."
		end
		IBCHAT_StockNotice(ch, t)
	end
end

-- ON_PLAYER_LEFT_CHAT_CHANNEL
function IBChat_OnPlayerLeaveChannel(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) ~= "table" or args.channel == nil then return end
	local ch = string.lower(tostring(args.channel))
	if IBCHAT_STOCKLOG.logOthers[ch] and not IBCHAT_SameName(IBCHAT_MyChatName(), args.player_name) then
		local name = IBCHAT_StockChannelName(ch)
		local key = args.was_kicked and "PLAYER_KICKED_CHAT" or "PLAYER_LEFT_CHAT"
		local t = Component.LookupText ~= nil and Component.LookupText(key, args.player_name, name) or nil
		if type(t) ~= "string" or t == "" or string.find(t, "UIKey", 1, true) ~= nil then
			t = tostring(args.player_name) .. (args.was_kicked and " was kicked from " or " has left ") .. name .. "."
		end
		IBCHAT_StockNotice(ch, t)
	end
end

-- ON_CHAT_MESSAGE_RATE_LIMITED
function IBChat_OnRateLimited(args)
	IBCHAT_ScheduleRehideStock()
	local ch = type(args) == "table" and args.channel or nil
	IBCHAT_System(IBCHAT_Lookup("CHAT_ERROR_RATE_LIMITED", ch, "You are sending messages too quickly."))
end

-- ON_CHAT_MESSAGE_USER_NOT_AVAILABLE
function IBChat_OnUserUnavailable(args)
	IBCHAT_ScheduleRehideStock()
	if type(args) ~= "table" then return end
	if args.username_exists then
		IBCHAT_System(IBCHAT_Lookup("CHAT_ERROR_USER_OFFLINE", args.user, "%s is offline."))
	else
		IBCHAT_System(IBCHAT_Lookup("CHAT_ERROR_USER_NONEXIST", args.user, "%s does not exist."))
	end
end

-- ON_FRIEND_REQUEST_DECLINED
function IBChat_OnFriendRequestDeclined(args)
	IBCHAT_ScheduleRehideStock()
	local who = type(args) == "table" and args.player_name or ""
	IBCHAT_System(IBCHAT_Lookup("SYS_DECLINED_FRIEND_RESPONSE", who, "%s declined your friend request."))
end

-- /help: list the chat commands and the commands other addons registered
function IBCHAT_ShowSlashHelp()
	local lines = {
		"/s, /say, /local: Local channel",
		"/y, /yell: Yell channel",
		"/z, /zone: Zone channel",
		"/sq, /squad: Squad channel",
		"/t, /team: Team channel",
		"/a, /army: Army channel",
		"/w, /whisper, /tell <name>: Whisper",
		"/r, /reply: Reply to the last whisper",
		"/ignore <name>, /unignore <name>, /ignorelist, /ignoreclear: Ignore list",
		"/afk [message]: Away",
		"/played: Time played",
		"/reloadui: Reload the UI",
		"/stuck, /unstuck: Unstuck",
		"/logout, /exit: Log out / exit",
		"/ibchat stock: Show or hide the base game chat window",
	}
	for _, l in ipairs(lines) do IBCHAT_System(l) end
	local extra = {}
	for first, info in pairs(IBCHAT_SlashComs) do
		local names = {}
		for _, sl in ipairs(info.list or {}) do table.insert(names, "/" .. sl) end
		if #names == 0 then table.insert(names, "/" .. tostring(first)) end
		table.insert(extra, table.concat(names, ", ") .. ": " .. tostring(info.description or ""))
	end
	table.sort(extra)
	for _, l in ipairs(extra) do IBCHAT_System(l) end
end

-- ##########################################################################
-- Standalone addon: cursor watcher + "Show Mouse Cursor" key
-- (was IBChatCore.lua in the core chat)
-- ##########################################################################
IBCHAT_WATCH = { lastCursor = nil, timer = nil, cursorKey = "", keys = nil, held = false, on = false }
if IBCHAT_CORE ~= nil then
	IBCHAT_CORE.CursorKeyHeld = function () return IBCHAT_WATCH.held end
end

function IBCHAT_WatchTick()
	if IBCHAT_CORE ~= nil then
		local on = IBCHAT_CORE.CursorOn()
		if on ~= IBCHAT_WATCH.lastCursor then
			IBCHAT_WATCH.lastCursor = on
			IBCHAT_CORE.OnCursorChanged(on)
		end
		if on then IBCHAT_CORE.KeepAwake() end
		if IBCHAT_CORE.TabDragActive() then
			IBCHAT_CORE.TabDragTick()
			if IBCHAT_WATCH.timer ~= nil then IBCHAT_WATCH.timer:Schedule(0.03) end
			return
		end
	end
	if IBCHAT_WATCH.timer ~= nil then IBCHAT_WATCH.timer:Schedule(0.1) end
end

function IBCHAT_StartWatch()
	if IBCHAT_WATCH.timer == nil then
		IBCHAT_WATCH.timer = Callback2.Create()
		IBCHAT_WATCH.timer:Bind(function() IBCHAT_WatchTick() end)
	end
	IBCHAT_WATCH.timer:Schedule(0.5)
end

function IBCHAT_CursorBusy()
	if IBCHAT_CORE == nil then return true end
	if IBCHAT_CORE.IsTyping ~= nil and IBCHAT_CORE.IsTyping() then return true end
	if IBCHAT_CORE.TextBoxOpen ~= nil and IBCHAT_CORE.TextBoxOpen() then return true end
	return false
end

function IBCHAT_CursorShow()
	if IBCHAT_CursorBusy() then return end
	IBCHAT_WATCH.held = true
	IBCHAT_WATCH.on = true
	Component.SetInputMode("cursor")
	if IBCHAT_CORE.AltCursor ~= nil then IBCHAT_CORE.AltCursor(true) end
end

function IBCHAT_CursorHide()
	IBCHAT_WATCH.on = false
	if not IBCHAT_WATCH.held then return end
	IBCHAT_WATCH.held = false
	if IBCHAT_CursorBusy() then return end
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
		if IBCHAT_WATCH.on then IBCHAT_CursorHide() else IBCHAT_CursorShow() end
		return
	end
	if pressed then IBCHAT_CursorShow() else IBCHAT_CursorHide() end
end

function IBCHAT_BindCursorKey()
	if IBCHAT_WATCH.keys ~= nil then return end
	if type(UserKeybinds) ~= "table" or type(UserKeybinds.Create) ~= "function" then
		warn("[InfobucketChat] lib_UserKeybinds is not available: the Show Mouse Cursor key cannot be bound")
		return
	end
	if Component.ActivateUserKeybinds ~= nil then
		Component.ActivateUserKeybinds(true)
	end
	IBCHAT_WATCH.keys = UserKeybinds.Create()
	IBCHAT_WATCH.keys:RegisterAction("IBChatShowCursor", IBCore_OnCursorKey, "toggle")
	if IBCHAT_WATCH.cursorKey ~= "" then
		IBCHAT_WATCH.keys:BindKey("IBChatShowCursor", IBCHAT_WATCH.cursorKey)
	end
end

function IBCORE_CleanCursorKey(text)
	if text == nil then return "" end
	local key = string.upper(string.gsub(tostring(text), "%s", ""))
	if key == "" then return "" end
	if key == "~" then return "`" end
	if key == "`" then return "`" end
	if string.find(key, "^[A-Z0-9]$") then return key end
	if string.find(key, "^F%d%d?$") then return key end
	return nil
end

function IBCORE_SetCursorKey(text)
	local key = IBCORE_CleanCursorKey(text)
	if key == nil then
		if Component.GenerateEvent ~= nil then
			Component.GenerateEvent("MY_SYSTEM_MESSAGE", { text = "[Chat] '" .. tostring(text) .. "' is not a key I can use for Show Mouse Cursor. Use one letter, number, F1-F12 or `. Keeping " .. (IBCHAT_WATCH.cursorKey ~= "" and IBCHAT_WATCH.cursorKey or "unbound") .. "." })
		end
		return
	end
	IBCHAT_WATCH.cursorKey = key
	if IBCHAT_WATCH.keys == nil then return end
	if IBCHAT_WATCH.held then IBCHAT_CursorHide() end
	if key == "" then
		IBCHAT_WATCH.keys:BindKey("IBChatShowCursor", nil)
	else
		IBCHAT_WATCH.keys:BindKey("IBChatShowCursor", key)
	end
end
