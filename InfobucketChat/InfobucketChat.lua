-- ##########################################################################
-- InfoBucket Chat (standalone addon, runs next to the base game chat R5Chat)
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
require "lib/lib_Slash"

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
local IBCHAT_Enabled   = true    -- "Show chat" in General -> Show / Hide Sections
local IBCHAT_Loaded    = false   -- true after ON_COMPONENT_LOAD
local IBCHAT_HudShown  = true    -- false while the HUD is hidden (loading screen, menus)
local IBCHAT_Fostered  = false   -- true while the Lobby / Garage / New You / Crafting screen borrowed the chat
-- A PanelFrame only gets the Esc key while it is "interactable". While a screen
-- borrowed our chat and we are not typing, keep our frame NOT interactable,
-- even though that screen shows the mouse. Otherwise our frame can take Esc
-- and the screen cannot close with Esc.
function IBCHAT_FosterBlocksEsc()
	return IBCHAT_Fostered and not IBCHAT_Typing
end
local IBCHAT_UpdateWedges        -- defined near the bottom; earlier functions must see it
local IBCHAT_OptTime = true       -- Chat settings (Stage 3b), set near the bottom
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
local IBCHAT_ParkAfterTyping = false -- stock chat came back while typing
local IBCHAT_MessagesWaiting = false -- messages arrived while typing
local IBCHAT_CopyOpen = false
local IBCHAT_WaitingRecords = {}     -- those messages, for unread marks later
local IBCHAT_ClosedSerial = -1      -- opening number that was closed
local IBCHAT_PendingText = nil   -- text to put in our input when it opens
local IBCHAT_ShowStock = false   -- compare mode: base game chat window shown (declared here so earlier functions see it)
local IBCHAT_OpenSerial = 0      -- counts how often the input was opened
local IBCHAT_SubmitArmed = true  -- false right after opening, until the opening key is released
local IBCHAT_SettingText = false -- true while we change the input text ourselves

-- Stage 2 functions (defined at the end of this file)
local IBCHAT_MainView, IBCHAT_Floats, IBCHAT_ViewLayout, IBCHAT_ViewScrollBy, IBCHAT_LayoutAllViews
local IBCHAT_RouteRecord, IBCHAT_TabsInit, IBCHAT_RefreshFloats
local IBCHAT_AllViews, IBCHAT_ViewRebuild, IBCHAT_UpdateTabBar
local IBCHAT_ParkStockChat
local IBCHAT_UpdateClickOutside   -- click-outside catcher, defined later
local IBCHAT_CloseRename          -- rename popup (Stage 2), defined later
local IBCHAT_RenameIsOpen         -- returns true while the rename popup is open
-- true while one of our own popup text boxes (Rename Tab / Copy Name) is open
function IBCHAT_TextBoxOpen()
	if IBCHAT_CopyOpen then return true end
	if IBCHAT_RenameIsOpen ~= nil and IBCHAT_RenameIsOpen() then return true end
	return false
end
local IBCHAT_DragOnModeChanged    -- drag / resize (defined at the end)
local IBCHAT_DragInit
local IBCHAT_ClosePlayerMenu   -- Stage 3a, defined at the end
-- Global mouse cursor state, from the game event ON_INPUT_MODE_CHANGED (args.mode).
-- Component.GetInputMode() only tells whether THIS addon turned the cursor on
-- (e.g. the Rename Tab box), not whether Alt or the base game chat did.
local IBCHAT_GlobalCursor = false

-- Sets whether our chat frame can take keys (Esc). Menus and popups count too.
function IBCHAT_UpdateInteractable()
	if IBCHAT_FRAME == nil or IBCHAT_FRAME.SetInteractable == nil then return end
	local interact = IBCHAT_Typing or IBCHAT_GlobalCursor or (IBCHAT_MenuKeepsCursor ~= nil and IBCHAT_MenuKeepsCursor())
	if IBCHAT_FosterBlocksEsc() then interact = false end
	IBCHAT_FRAME:SetInteractable(interact and true or false)
end

-- ------------------------------------------
-- Small helpers
-- ------------------------------------------
local function IBCHAT_IsOn(v)
	return v == true or v == "true" or v == 1
end

local function IBCHAT_Trim(s)
	return (string.gsub(s or "", "^%s*(.-)%s*$", "%1"))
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

local function IBCHAT_UpdateChannelTag()
	local text, color
	if IBCHAT_WhisperTo ~= nil then
		text = "[Whisper -> " .. IBCHAT_WhisperTo .. "]"
		color = IBCHAT_COLORS.whisper
	else
		local c = IBCHAT_Channel or "zone"
		if c == "say" then c = "local" end
		text = "[" .. string.upper(string.sub(c, 1, 1)) .. string.sub(c, 2) .. "]"
		color = IBCHAT_COLORS[c] or "#FFFFFF"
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
	if IBCHAT_OptTime ~= false and type(rec.stamp) == "string" and rec.stamp ~= "" then
		return "[" .. rec.stamp .. "] " .. body
	end
	return body
end

local function IBCHAT_AddLine(channel, text, color, itemColor, itemName, fromSelf)
	if not IBCHAT_Loaded then return end
	-- short timestamp (kept apart so it can be hidden by the setting)
	local stamp = System.GetDate("%H:%M")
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
	IBCHAT_AddLine("system", text, IBCHAT_COLORS.system)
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

-- Mouse wheel over the chat: wheel up shows older lines, wheel down newer.
-- amount > 0 = wheel up (same as the base game chat).
function IBCHAT_WheelAmount(args)
	local a = nil
	if type(args) == "table" and type(args.amount) == "number" then a = args.amount
	elseif type(args) == "number" then a = args end
	if a ~= nil and a < 0 then return -3 end
	return 3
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
	if IBCHAT_LOC ~= nil then
		local L = IBCHAT_LOC.LineOf(args)
		local h = L ~= nil and IBCHAT_LOC.HitAt(L) or nil
		-- the line's own click box may sit on top of the coord box: if this line
		-- has exactly one coordinate, a click on the line goes there too
		if h == nil and L ~= nil and L.locHits ~= nil and #L.locHits == 1 then h = L.locHits[1] end
		if h ~= nil and h.x ~= nil then IBCHAT_LOC.Go(h.x, h.y) end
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
local IBCHAT_ReclaimSerial = 0
local function IBCHAT_ReclaimTextInput(serial, label)
	if serial ~= IBCHAT_ReclaimSerial or not IBCHAT_Typing then return end
	local typed = IBCHAT_INPUT ~= nil and IBCHAT_INPUT.GetText ~= nil and IBCHAT_INPUT:GetText() or ""
	if type(typed) == "string" and string.len(typed) > 0 then return end   -- player already typed: do not touch the box
	Component.SetTextInput(IBCHAT_INPUT)
	local had = IBCHAT_INPUT.HasFocus ~= nil and IBCHAT_INPUT:HasFocus()
	if not had then IBCHAT_INPUT:SetFocus() end
end
function IBCHAT_ScheduleReclaim()
	IBCHAT_ReclaimSerial = IBCHAT_ReclaimSerial + 1
	local serial = IBCHAT_ReclaimSerial
	callback(function() IBCHAT_ReclaimTextInput(serial, "0.05s") end, nil, 0.05)
	callback(function() IBCHAT_ReclaimTextInput(serial, "0.25s") end, nil, 0.25)
end

-- The game tells us when the input mode changes (ON_INPUT_MODE_CHANGED).
-- Messages that arrived while the base game chat input was open are drawn
-- once the keyboard goes back to the game.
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
	local m = type(args) == "table" and args.mode or Component.GetInputMode()
	if m ~= "cursor" then IBCHAT_ShowWaitingMessages() end
	if IBCHAT_DragOnModeChanged ~= nil then IBCHAT_DragOnModeChanged() end
	IBCHAT_UpdateInteractable()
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
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
	if IBCHAT_FadeWakeAll ~= nil then IBCHAT_FadeWakeAll() end
	-- Ignore a submit that comes from the same Enter press that opened chat.
	IBCHAT_OpenSerial = IBCHAT_OpenSerial + 1
	IBCHAT_SubmitArmed = false
	local serial = IBCHAT_OpenSerial
	callback(function()
		if serial == IBCHAT_OpenSerial then IBCHAT_SubmitArmed = true end
	end, nil, 0.3)
	IBCHAT_INPUTGROUP:Show(true)
	if IBCHAT_Fostered and IBCHAT_UpdateFosterChrome ~= nil then IBCHAT_UpdateFosterChrome() end
	IBCHAT_INPUT:Show(true)   -- text box only exists on screen while typing
	IBCHAT_UpdateInteractable()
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
	IBCHAT_ScheduleReclaim()
	if IBCHAT_MainView ~= nil then IBCHAT_MainView.scroll = 0 end
	IBCHAT_Layout()
end

-- Stop typing. FIRST switch off typing, then give the keyboard back to the
-- game. Esc is not handled by the chat any more (Esc opens the game menu);
-- typing is closed with Enter, by clicking outside the chat, or by clicking
-- a waypoint link.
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
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end   -- hides the click-outside catcher
	if not wasTyping then return end   -- only cancelled a pending open
	if IBCHAT_ParkAfterTyping then
		IBCHAT_ParkAfterTyping = false
		IBCHAT_ParkStockChat()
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
	IBCHAT_UpdateInteractable()
	if IBCHAT_LayoutPending then
		IBCHAT_LayoutPending = false
		IBCHAT_Layout()
	end
	if IBCHAT_UpdateWedges ~= nil then IBCHAT_UpdateWedges() end   -- corners held back while typing
	if IBCHAT_Fostered and IBCHAT_UpdateFosterChrome ~= nil then IBCHAT_UpdateFosterChrome() end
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
	-- (Stock: on) the base game chat opens its own input, so we stay closed and
	-- never show two input boxes. With Stock: off the base game chat is parked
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

-- Give the mouse back after switching Stock on/off, unless we are typing or a
-- text box (Rename / Copy Name) is open.
local function IBCHAT_ReleaseAfterStockToggle()
	if IBCHAT_Typing then return end
	if IBCHAT_TextBoxOpen ~= nil and IBCHAT_TextBoxOpen() then return end
	if IBCHAT_INPUT.HasFocus == nil or IBCHAT_INPUT:HasFocus() then IBCHAT_INPUT:ReleaseFocus() end
	Component.SetTextInput(nil)
	IBCHAT_INPUT:Show(false)
	Component.SetInputMode(nil)
end

-- Auto-refocus: the game sometimes takes the keyboard away from our text box
-- while typing (focus lost, input mode stays "cursor"). Give it back, unless
-- typing was closed on purpose (Enter / click outside), a popup is open, or the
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
	if not IBCHAT_Typing then return end   -- Enter / click outside already closed it
	if IBCHAT_HasInputFocus() then return end
	local ok, why = IBCHAT_CanAutoRefocus()
	if not ok then
		return
	end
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
		if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
		IBCHAT_UpdateInteractable()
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
			IBCHAT_AddLine("reply", "[To " .. IBCHAT_WhisperTo .. "] " .. text, IBCHAT_COLORS.reply, nil, nil, true)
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
-- Settings (Options > InfoBucket > Chat). Blank turns that one off.
IBCHAT_LOC.slash = "/loc"
IBCHAT_LOC.tag = ";loc"

function IBCHAT_LOC.CleanSetting(v, isSlash)
	if type(v) ~= "string" then return "" end
	v = string.gsub(v, "^%s+", "")
	v = string.gsub(v, "%s+$", "")
	if v == "" then return "" end
	if isSlash and string.sub(v, 1, 1) ~= "/" then v = "/" .. v end
	return v
end

-- Plain (no pattern) case-insensitive search from byte position `init`.
function IBCHAT_LOC.FindPlain(text, needle, init)
	return string.find(string.lower(text), string.lower(needle), init, true)
end

-- Replace every plain case-insensitive occurrence of `needle` with `replacement`.
function IBCHAT_LOC.ReplaceTag(text, needle, replacement)
	if needle == "" or replacement == nil then return text end
	if IBCHAT_LOC.FindPlain(text, needle, 1) == nil then return text end
	local out, pos = {}, 1
	while true do
		local s, e = IBCHAT_LOC.FindPlain(text, needle, pos)
		if s == nil then break end
		table.insert(out, string.sub(text, pos, s - 1))
		table.insert(out, replacement)
		pos = e + 1
	end
	table.insert(out, string.sub(text, pos))
	return table.concat(out)
end

-- "/loc" / "/locn" at start of message, and ";loc" / ";locn" anywhere in message.
function IBCHAT_LOC.Expand(text)
	if type(text) ~= "string" then return text end
	local slash = IBCHAT_LOC.slash or ""
	if slash ~= "" and string.sub(text, 1, 1) == "/" then
		local slashN = slash .. "n"
		local nN = string.len(slashN)
		local headN = string.sub(text, 1, nN)
		local restN = string.sub(text, nN + 1)
		if string.lower(headN) == string.lower(slashN) and (restN == "" or string.match(restN, "^%s")) then
			local locN = IBCHAT_LOC.TextNear()
			if locN == nil then return text end
			return locN .. restN
		end
		local n = string.len(slash)
		local head = string.sub(text, 1, n)
		local rest = string.sub(text, n + 1)
		if string.lower(head) == string.lower(slash) and (rest == "" or string.match(rest, "^%s")) then
			local loc = IBCHAT_LOC.Text()
			if loc == nil then return text end
			return loc .. rest
		end
	end
	local tag = IBCHAT_LOC.tag or ""
	if tag == "" then return text end
	local tagN = tag .. "n"
	if IBCHAT_LOC.FindPlain(text, tagN, 1) ~= nil then
		text = IBCHAT_LOC.ReplaceTag(text, tagN, IBCHAT_LOC.TextNear())
	end
	if IBCHAT_LOC.FindPlain(text, tag, 1) ~= nil then
		text = IBCHAT_LOC.ReplaceTag(text, tag, IBCHAT_LOC.Text())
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
	-- close typing the same way Esc does, so the player can move right away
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
				-- everything else (ignore list, comfort, server commands...)
				Game.SlashCommand(text)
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
function IBChat_OnChatMessage(args)
	if type(args) ~= "table" then return end
	-- no channel (nil or "") means a whisper, same as the Steam chat code
	local channel = args.channel
	if channel == nil or channel == "" then channel = "whisper" end
	channel = string.lower(tostring(channel))
	if channel == "tell" then channel = "whisper" end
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
			IBCHAT_AddLine("reply", "[To " .. player .. "] " .. text, IBCHAT_COLORS.reply, nil, nil, true)
			IBCHAT_LogWhisper(player)
		end
		return r
	end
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
-- Stock chat: move it off the screen (MadBuffoon: "just move it off the screen")
-- ------------------------------------------
-- Same event and same target format the Lobby uses:
--   {foster="LobbyScreen:ChatGroup", tab="lobby", channel="lobby", inputLock=true, fosterheight=...}
-- We send our own off-screen Group "infobucket:IBChatStockHolder" with inputLock=true
-- and WITHOUT tab / channel, so the stock chat never switches to the lobby channel.
-- With inputLock=true the stock chat no longer takes the keyboard or clears it.
local IBCHAT_HolderPath = nil
local IBCHAT_StockParked = false     -- true while the stock chat is in our off-screen holder
-- Compare mode: show the base game chat window in its normal spot next to ours.
-- Default ON for testing. Saved as IBChatShowStock ("1" / "0").
IBCHAT_ShowStock = false  -- declared near the top (used by IBChat_OnBeginChat)
local IBCHAT_ApplyStockMode   -- defined below
local IBCHAT_ExternalFoster = false  -- true while Lobby / Garage / etc. borrowed the stock chat

local function IBCHAT_GetHolderPath()
	if IBCHAT_HolderPath == nil then
		IBCHAT_HolderPath = Component.GetInfo() .. ":IBChatStockHolder"
	end
	return IBCHAT_HolderPath
end

IBCHAT_ParkStockChat = function ()
	if not IBCHAT_Loaded or not IBCHAT_Enabled or IBCHAT_ExternalFoster then return end
	if IBCHAT_ShowStock then return end   -- compare mode: leave the stock chat where it is
	-- do not move the stock chat again if it is already in our input strip
	if IBCHAT_StockParked then return end
	-- stock chat works out its line spacing from fosterheight - 25
	local h = 225
	IBCHAT_StockParked = true
	-- No inputLock: the base game chat handles Enter, typing, Esc, Tab,
	-- Up/Down history and sending by itself. Its input bar sits at the bottom
	-- of our clipped input strip; its log is clipped away above the strip.
	Component.GenerateEvent("MY_FOSTER_CHAT_TAB", {
		foster = IBCHAT_GetHolderPath(),
		fosterheight = h,
		inputLock = true,   -- stock chat ignores Enter / "/" / reply: only our input opens
	})
	-- the base game chat was just moved: update the resize wedges
	if IBCHAT_UpdateWedges ~= nil then
		callback(IBCHAT_UpdateWedges, nil, 0.1)
		callback(IBCHAT_UpdateWedges, nil, 1.2)
	end
end

-- Retry after load: only if the stock chat was given back in the meantime.
function IBCHAT_RetryPark()
	if IBCHAT_StockParked then return end
	IBCHAT_ParkStockChat()
end

local function IBCHAT_UnparkStockChat()
	if not IBCHAT_StockParked then return end
	IBCHAT_StockParked = false
	-- foster = nil gives the stock chat back to its normal full window (R5Chat OnFosterRequest)
	Component.GenerateEvent("MY_FOSTER_CHAT_TAB", { foster = nil })
end

IBCHAT_ApplyStockMode = function ()
	if not IBCHAT_Loaded or IBCHAT_ExternalFoster then return end
	if IBCHAT_ShowStock or not IBCHAT_Enabled then
		IBCHAT_UnparkStockChat()
	else
		IBCHAT_StockParked = false
		IBCHAT_ParkStockChat()
	end
	local t = Component.GetWidget("IBChatStockToggleText")
	if t ~= nil then
		t:SetText(IBCHAT_ShowStock and "Stock: on" or "Stock: off")
		t:SetTextColor("#FFFFFF")
	end
end

local function IBCHAT_SetShowStock(on, quiet)
	IBCHAT_ShowStock = on and true or false
	Component.SaveSetting("IBChatShowStock", IBCHAT_ShowStock and "1" or "0")
	-- keep the Chat settings checkbox in step with /ibchat stock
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

function IBChat_OnStockToggle()
	IBCHAT_SetShowStock(not IBCHAT_ShowStock)
end

local function IBCHAT_LoadShowStock()
	local v = Component.GetSetting("IBChatShowStock")
	-- own component: default OFF, so typing in InfoBucket Chat can be tested right away
	IBCHAT_ShowStock = (v == "1" or v == 1 or v == true)
end

-- ------------------------------------------
-- Lobby / Battleframe Garage / New You / Molecular Printer borrow the chat
-- ------------------------------------------
-- Those screens send MY_FOSTER_CHAT_TAB to move the base game chat into their
-- own chat panel, for example:
--   {foster="LobbyScreen:ChatGroup", tab="lobby", channel="lobby", inputLock=true, fosterheight=...}
-- The base game chat (R5Chat) still gets that event and moves itself there.
-- We move OUR chat window (the group IBChatRoot) into the same panel, on top,
-- so InfoBucket Chat is the chat shown there too. When the screen sends
-- foster = nil, IBChatRoot goes back into our IBChat frame.
-- While our chat is borrowed:
--   * chat stays visible, typing does not open by itself (except the Lobby)
--   * the [Zone] input bar and the resize wedge are hidden until Enter is pressed
--   * our frame does not take Esc, so Esc closes the screen right away
-- Compare mode (base game chat shown) and "Show InfoBucket Chat" off keep the
-- old behaviour: our chat hides and the base game chat works there as usual.
IBCHAT_FosterOurs = false         -- true while OUR chat window is moved into a screen's panel
IBCHAT_FosterOldChannel = nil     -- channel we typed in before the screen borrowed the chat
IBCHAT_FosterSerial = 0

-- While our chat is borrowed by a screen, the base game chat is in that panel
-- too (under ours). Move it into our off-screen holder so it cannot show
-- through or take keys. The screen gives it back later with foster = nil.
function IBCHAT_ParkStockWhileBorrowed()
	if not IBCHAT_ExternalFoster or not IBCHAT_FosterOurs then return end
	if IBCHAT_ShowStock or not IBCHAT_Enabled then return end
	IBCHAT_StockParked = true
	Component.GenerateEvent("MY_FOSTER_CHAT_TAB", {
		foster = IBCHAT_GetHolderPath(),
		fosterheight = 225,
		inputLock = true,
	})
end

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
	IBCHAT_UpdateInteractable()
	-- if our hidden text box still holds the keyboard while we are not typing, give it back
	if IBCHAT_FosterBlocksEsc() and IBCHAT_INPUT ~= nil and IBCHAT_INPUT.HasFocus ~= nil and IBCHAT_INPUT:HasFocus() then
		IBCHAT_INPUT:ReleaseFocus()
		Component.SetTextInput(nil)
	end
end

local function IBCHAT_FosterTo(target, args)
	local root = Component.GetWidget("IBChatRoot")
	if root == nil or Component.FosterWidget == nil then return false end
	if IBCHAT_Typing then IBChat_CloseInput(nil, "chat borrowed") end
	Component.FosterWidget(root, target, "full")
	IBCHAT_FosterOurs = true
	IBCHAT_Fostered = true
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
	-- our own frame is empty now; keep it shown so nothing hides the borrowed chat
	if IBCHAT_FRAME ~= nil then IBCHAT_FRAME:Show(IBCHAT_Enabled) end
	if type(args.channel) == "string" and args.channel ~= "" then
		if IBCHAT_FosterOldChannel == nil then IBCHAT_FosterOldChannel = IBCHAT_Channel end
		IBCHAT_ChangeChannel(string.lower(args.channel))
	end
	IBCHAT_ApplyVisibility()
	IBCHAT_UpdateFosterChrome()
	-- The base game chat only opens typing here when the screen asked for a tab
	-- (the Lobby does). The Garage, New You and Crafting send no tab, so they
	-- only borrow the chat window: typing stays closed, Enter still opens it.
	if args.tab and not args.inputLock and IBCHAT_ShouldShow() and not IBCHAT_Typing then
		IBCHAT_PendingText = ""
		IBCHAT_OpenNow()
	end
	if IBCHAT_ScheduleSettleLayout ~= nil then IBCHAT_ScheduleSettleLayout() end
	return true
end

local function IBCHAT_FosterBack()
	local root = Component.GetWidget("IBChatRoot")
	if root ~= nil and IBCHAT_FosterOurs and Component.FosterWidget ~= nil then
		Component.FosterWidget(root, nil)
	end
	IBCHAT_FosterOurs = false
	IBCHAT_Fostered = false
	if IBCHAT_Typing then IBChat_CloseInput(nil, "chat given back") end
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
	if IBCHAT_FosterOldChannel ~= nil then
		IBCHAT_ChangeChannel(IBCHAT_FosterOldChannel)
		IBCHAT_FosterOldChannel = nil
	end
	IBCHAT_ApplyVisibility()
	IBCHAT_UpdateFosterChrome()
	if IBCHAT_ScheduleSettleLayout ~= nil then IBCHAT_ScheduleSettleLayout() end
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
				local root = Component.GetWidget("IBChatRoot")
				if root ~= nil then Component.FosterWidget(root, target, "full") end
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
-- "Show chat" option (General -> Show / Hide Sections)
-- ------------------------------------------
function IBChat_OnOption(value)
	IBCHAT_Enabled = IBCHAT_IsOn(value)
	if IBCHAT_Loaded then
		IBCHAT_ApplyVisibility()
		if IBCHAT_Enabled then IBCHAT_ApplyStockMode() else IBCHAT_UnparkStockChat() end
	end
end

-- ------------------------------------------
-- Startup and shared events (called from InfoBucket.lua)
-- ------------------------------------------
function IBChat_OnComponentLoad()
	IBCHAT_Loaded = true
	IBCHAT_RelayoutTimer = Callback2.Create()
	IBCHAT_RelayoutTimer:Bind(function() IBCHAT_Layout() end)

	IBCHAT_INPUTGROUP:Show(true)
	IBCHAT_INPUT:Show(false)
	IBCHAT_JUMP:Show(false)
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil then IBCHAT_FRAME:SetInteractable(false) end
	-- make sure the tab labels are set (same text as in the XML)
	local tabAll = Component.GetWidget("IBChatTabAll")
	if tabAll ~= nil then tabAll:SetText("All") end
	local plus = Component.GetWidget("IBChatPlus")
	if plus ~= nil then plus:SetText("+") end
	IBCHAT_UpdateChannelTag()
	IBCHAT_TabsInit()
	IBCHAT_LoadShowStock()
	IBCHAT_ApplyVisibility()
	IBCHAT_RefreshFloats()
	IBCHAT_ApplyStockMode()
	IBCHAT_ChatSettingsLoaded()
	IBCHAT_FadeStart()
	-- register /ibchat (stock chat forwards it to us through lib_Slash)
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
	IBCHAT_DragInit()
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

-- ##########################################################################
-- Stage 2: tabs, tab menu, undocked windows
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
local IBCHAT_MENU_W, IBCHAT_MENU_H = 336, 241

-- Base game default tabs (ChatOptions.lua, IO_Settings.Tabs [1]..[4]).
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
		local name = string.gsub(tab.name or "Tab", "[;\n\r=]", " ")
		local slot = ""
		if not tab.docked and type(tab.undockSlot) == "number" then slot = tostring(tab.undockSlot) end
		-- 4th field: which undocked window (1..4) this tab uses, so it keeps
		-- that window's position and size after /reloadui
		table.insert(parts, table.concat({ name, tab.docked and "1" or "0", table.concat(keys, ","), slot }, ";"))
	end
	Component.SaveSetting("IBChatTabs_v3", table.concat(parts, "\n"))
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
					table.insert(IBCHAT_Tabs, { name = name ~= "" and name or "Tab", groups = groups, docked = docked == "1", unread = false, undockSlot = undockSlot })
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
	L.GROUP = Component.CreateWidget(IBCHAT_LINE_XML, view.LIST)
	L.GROUP:Show(false)   -- hidden until the layout places it
	IBCHAT_LineViews[L.GROUP] = view
	L.TEXT = L.GROUP:GetChild("text")
	L.author = rec.author
	local hit = L.GROUP:GetChild("hit")
	if hit ~= nil and hit.SetTag ~= nil and rec.author ~= nil then hit:SetTag(rec.author) end
	if hit ~= nil then IBCHAT_LineViews[hit] = view end
	L.TEXT:SetTextColor(rec.color or IBCHAT_COLORS[rec.channel] or "#FFFFFF")
	L.TEXT:SetText(rec.text)
	if IBCHAT_LOC ~= nil then
		IBCHAT_LOC.lines[L.GROUP] = L
		if hit ~= nil then IBCHAT_LOC.lines[hit] = L end
		IBCHAT_LOC.lines[L.TEXT] = L
	end
	if rec.itemColor ~= nil and rec.itemName ~= nil and rec.itemName ~= "" then
		local s = string.find(rec.text, rec.itemName, 1, true)
		if s ~= nil then
			L.TEXT:SetTextColor(rec.itemColor, nil, s - 1, s - 1 + string.len(rec.itemName) - 1)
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
		if IBCHAT_TabShows(tab, rec.channel) then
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
			local view = IBCHAT_Floats ~= nil and IBCHAT_Floats[i] or nil
			if view ~= nil and view.tab ~= nil and IBCHAT_Tabs[view.tab] ~= nil then
				tt:SetText(IBCHAT_Tabs[view.tab].name or "")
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
		if tx ~= nil then tx:SetText(e.tab.name or "Tab") end
		local tw = nil
		if tx ~= nil and tx.GetTextDims ~= nil then
			local d = tx:GetTextDims()
			if type(d) == "table" and type(d.width) == "number" and d.width > 0 then tw = d.width end
		end
		if tw == nil then tw = string.len(e.tab.name or "Tab") * 6 * (IBCHAT_HeaderFontSize or 10) / 10 end   -- fallback estimate
		local w = math.max(IBCHAT_TAB_MIN_W, math.ceil(tw) + IBCHAT_HeaderPad())
		widths[s] = w
		total = total + w
	end
	local n = #slots
	local avail = barW - 4 - IBCHAT_DRAG_STRIP - math.floor(IBCHAT_PLUS_W * IBCHAT_HeaderFontSize / 10 + 0.5) - IBCHAT_TAB_GAP - math.max(0, n - 1) * IBCHAT_TAB_GAP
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
				view.TITLE:SetText(tab.name)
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
				view.TITLE:SetText(tab.name)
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
	return false
end
IBCHAT_CursorHeldForMenu = false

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

-- Right-click while typing: keep the chat input open (keep it open when
-- renaming a tab, undocking a tab and closing the copy window) and keep the
-- cursor on for the menu.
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
		-- being typed in: keep the chat input open and give it the keyboard back
		IBCHAT_CursorHeldForMenu = false
		IBCHAT_LeftCursorWhileTyping = false
		IBCHAT_RefocusTypingAfterPopup()
		if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
		return
	end
	if not IBCHAT_CursorHeldForMenu then return end
	IBCHAT_CursorHeldForMenu = false
	Component.SetInputMode(nil)
	if IBCHAT_FRAME ~= nil and IBCHAT_FRAME.SetInteractable ~= nil and not IBCHAT_GlobalCursor and not IBCHAT_FosterBlocksEsc() then
		IBCHAT_FRAME:SetInteractable(false)
	end
end

local function IBCHAT_CloseMenu()
	IBCHAT_MenuTab = nil
	if IBCHAT_MENU ~= nil then IBCHAT_MENU:Show(false) end
	if IBCHAT_CATCHER ~= nil then IBCHAT_CATCHER:Show(false) end
	if IBCHAT_ClosePlayerMenu ~= nil then IBCHAT_ClosePlayerMenu() end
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
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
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

local function IBCHAT_DockToggle(i)
	local tab = IBCHAT_Tabs[i]
	if tab == nil then return end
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
end

function IBChat_OnMenuDockToggle()
	local i = IBCHAT_MenuTab
	IBCHAT_CloseMenu()
	if i ~= nil then IBCHAT_DockToggle(i) end
	-- undocking / docking shows or hides a floating window, which can take the
	-- keyboard: keep typing and give the chat input the keyboard back
	IBCHAT_KeepTypingAfterTabAction()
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
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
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
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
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
	-- Enter / Esc that closed the rename box can also fire begin-chat:
	-- ignore those for a moment, same as after closing chat.
end

function IBChat_OnRenameSubmit(args)
	local i = IBCHAT_RenameTab
	local name = IBCHAT_Trim(IBCHAT_RENAME_INPUT:GetText() or "")
	if i ~= nil and IBCHAT_Tabs[i] ~= nil and name ~= "" then
		IBCHAT_Tabs[i].name = name
		IBCHAT_UpdateTabBar(true)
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
-- Rename Tab or Copy Name box is open and our chat is not borrowed by the
-- Lobby / Garage / New You / Crafting screen.
IBCHAT_CLICKOUTSIDE = nil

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
	IBCHAT_LoadTabs()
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

local IBCHAT_MAIN_DEFAULT_W, IBCHAT_MAIN_DEFAULT_H = 800, 250   -- InfoBucket.xml IBChat frame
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
	-- drag an undocked window back onto the main chat window: dock it again
	if IBCHAT_TABDRAG ~= nil and IBCHAT_TABDRAG.DragEnded ~= nil then IBCHAT_TABDRAG.DragEnded(d) end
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
	if IBCHAT_TABDRAG ~= nil and IBCHAT_TABDRAG.drag ~= nil then IBCHAT_TABDRAG.Release() end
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
-- Stage 3a: right-click a player name in chat
-- ##########################################################################
local IBCHAT_PMENU_W = 150
local IBCHAT_PMENU_ROW_H = 19
local IBCHAT_PMENU_HEAD_H = 22
IBCHAT_PlayerMenuName = nil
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
	if f ~= nil then f:Show(false) end
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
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
	local name = args.widget:GetTag()
	if name == nil then return end
	name = tostring(name)
	if name == "" then return end
	-- Close any old menu FIRST. If typing were closed first, closing the old menu
	-- would release the cursor we just kept on for the new player menu.
	IBCHAT_CloseMenu()
	IBCHAT_CloseTypingForMenu()
	IBCHAT_PlayerMenuName = name
	local mine = IBCHAT_IsSelf(name)
	-- which actions to show
	local items = {}
	if not mine then
		table.insert(items, { "whisper", "Whisper" })
		table.insert(items, { "invite", "Invite" })
		if not IBCHAT_IsFriend(name) then table.insert(items, { "friend", "Add Friend" }) end
	end
	table.insert(items, { "copy", "Copy Name" })
	IBCHAT_PlayerMenuItems = {}
	for n = 1, 4 do
		local row = Component.GetWidget("IBChatPlayerMenuRow" .. n)
		local it = items[n]
		if it ~= nil then
			IBCHAT_PlayerMenuItems[n] = it[1]
			IBCHAT_SetLabel("IBChatPlayerMenuText" .. n, it[2])
		end
		if row ~= nil then row:Show(it ~= nil) end
		local bg = Component.GetWidget("IBChatPlayerMenuBg" .. n)
		if bg ~= nil then bg:SetParam("alpha", 0) end
	end
	IBCHAT_SetLabel("IBChatPlayerMenuTitle", name)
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
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
end

local function IBCHAT_HoverRow(args, on)
	if type(args) ~= "table" or args.widget == nil then return end
	local n = tonumber(args.widget:GetTag())
	local bg = n and Component.GetWidget("IBChatPlayerMenuBg" .. n)
	if bg ~= nil then bg:SetParam("alpha", on and 0.6 or 0) end
end

function IBChat_OnPlayerMenuEnter(args) IBCHAT_HoverRow(args, true) end
function IBChat_OnPlayerMenuLeave(args) IBCHAT_HoverRow(args, false) end

-- Copy Name: ARES-35 has no Lua clipboard function, so show the name
-- selected in a text box; Ctrl+C copies the selected text.
IBCHAT_CopyClose = function ()
	IBCHAT_CopyOpen = false
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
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

local function IBCHAT_OpenCopy(name)
	local f = Component.GetFrame("IBChatCopyName")
	local inp = Component.GetWidget("IBChatCopyNameInput")
	if f == nil or inp == nil then return end
	IBCHAT_CopyOpen = true
	if IBCHAT_UpdateClickOutside ~= nil then IBCHAT_UpdateClickOutside() end
	IBCHAT_CopyWasCursor = IBCHAT_GlobalCursor
	IBCHAT_SetLabel("IBChatCopyNameTitle", "Copy Name: press Ctrl+C")
	-- "Close" label in white, set from Lua exactly like Rename Save/Cancel
	local closeText = Component.GetWidget("IBChatCopyNameCloseText")
	if closeText ~= nil then closeText:SetText("Close") closeText:SetTextColor("#FFFFFF") end
	inp:SetText(name)
	f:Show(true)
	Component.SetInputMode("cursor")
	Component.SetTextInput(inp)
	inp:SetFocus()
	if inp.SelectText ~= nil then inp:SelectText(0, string.len(name)) end
end

function IBChat_OnPlayerMenuClick(args)
	local n = tonumber(args.widget:GetTag())
	local action = n and IBCHAT_PlayerMenuItems[n]
	local name = IBCHAT_PlayerMenuName
	IBCHAT_CloseMenu()
	if action == nil or name == nil then return end
	if action == "whisper" then
		-- open InfoBucket's own input bar in whisper mode for this player
		-- (no MY_BEGIN_CHAT, so the base game chat input does not open too)
		IBCHAT_OpenWhisperTo(name)
	elseif action == "invite" then
		if Squad ~= nil and Squad.Invite ~= nil then
			Squad.Invite(name)
			IBCHAT_System("Invited " .. name .. " to squad.")
		end
	elseif action == "friend" then
		if Friends ~= nil and Friends.Add ~= nil then
			Friends.Add(name)
			IBCHAT_System("Sent friend request to " .. name .. ".")
		end
	elseif action == "copy" then
		IBCHAT_OpenCopy(name)
	end
end

-- ##########################################################################
-- Stage 3b: Chat settings subtab (InterfaceOptions)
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

local function IBCHAT_ApplyFont()
	IBCHAT_RebuildLineXml()
	local font = IBCHAT_FONTS[IBCHAT_OptFont] or "Demi_11"
	for _, v in ipairs(IBCHAT_AllViews()) do
		for _, L in ipairs(v.lines) do
			if L.TEXT ~= nil and L.TEXT.SetFont ~= nil then L.TEXT:SetFont(font) end
		end
		IBCHAT_ViewLayout(v)
	end
	if IBCHAT_INPUT ~= nil and IBCHAT_INPUT.SetFont ~= nil then IBCHAT_INPUT:SetFont(font) end
end

local function IBCHAT_ApplyOpacity()
	local a = IBCHAT_OptOpacity / 100
	local ids = { "IBChatBack", "IBChatFloatBack1", "IBChatFloatBack2", "IBChatFloatBack3", "IBChatFloatBack4" }
	for _, id in ipairs(ids) do
		local w = Component.GetWidget(id)
		if w ~= nil then w:SetParam("alpha", a) end
	end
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
	for _, view in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(view) end
end

-- settings messages come from InfoBucket.lua (OnMessageOption)
function IBChat_OnChatSetting(id, value)
	if id == "IBChatOptEnabled" then
		IBChat_OnOption(IBCHAT_OptBool(value, true))
	elseif id == "IBChatOptStock" then
		local on = IBCHAT_OptBool(value, true)
		if on ~= IBCHAT_ShowStock then IBCHAT_SetShowStock(on, true) end
	elseif id == "IBChatOptUnread" then
		IBCHAT_OptUnread = IBCHAT_OptBool(value, false)
		IBCHAT_ApplyUnreadOption()
	elseif id == "IBChatOptTime" then
		IBCHAT_OptTime = IBCHAT_OptBool(value, true)
		for _, r in ipairs(IBCHAT_History) do r.text = IBCHAT_RecordText(r) end
		for _, v in ipairs(IBCHAT_AllViews()) do IBCHAT_ViewRebuild(v) end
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
	elseif id == "IBChatOptLocSlash" then
		IBCHAT_LOC.slash = IBCHAT_LOC.CleanSetting(value, true)
	elseif id == "IBChatOptLocTag" then
		IBCHAT_LOC.tag = IBCHAT_LOC.CleanSetting(value, false)
	elseif id == "IBChatOptHistory" then
		IBCHAT_OptHistory = IBCHAT_OptBool(value, true)
		if not IBCHAT_OptHistory then
			Component.SaveSetting(IBCHAT_HISTORY_KEY, "")
			Component.SaveSetting(IBCHAT_HIST.activityKey, "")
		end
	elseif id == "IBChatOptResetGeom" then
		-- tick box used as a button: every click (tick or untick) resets
		if IBCHAT_RESET.loaded and IBCHAT_Loaded then IBCHAT_RESET.Main() end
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

function IBCHAT_ChatSettingsLoaded()
	IBCHAT_SetJumpLabels()
	IBCHAT_FadeWakeAll()
	IBCHAT_ApplyFont()
	IBCHAT_ApplyHeaderFont()
	IBCHAT_ApplyOpacity()
	IBCHAT_ApplyUnreadOption()
	IBCHAT_RestoreHistory()
end

-- Chat settings have their own options entry: Options > Interface > InfoBucket Chat.
InterfaceOptions.StartGroup({ id = "IBChatOptHeader", label = "Chat", checkbox = false, default = true })
InterfaceOptions.AddCheckBox({ id = "IBChatOptEnabled", label = "Show InfoBucket Chat", default = true,
	tooltip = "Turns the InfoBucket Chat window on or off. When it is off, the stock chat works as usual." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptStock", label = "Show Base Game Chat (Compare Mode)", default = false,
	tooltip = "Shows the base game chat window next to InfoBucket Chat. Same as /ibchat stock." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptUnread", label = "Tab Unread Highlights", default = false,
	tooltip = "Turns tabs gold when new messages arrive on them." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptTime", label = "Show Timestamps", default = true })
InterfaceOptions.AddSlider({ id = "IBChatOptFont", label = "Font Size", default = 11, min = 10, max = 18, inc = 1 })
InterfaceOptions.AddSlider({ id = "IBChatOptHeaderFont", label = "Header Font Size", default = 12, min = 10, max = 18, inc = 1,
	tooltip = "Font size of the tab names on the tab bar and the titles of undocked tab windows." })
InterfaceOptions.AddSlider({ id = "IBChatOptOpacity", label = "Background Opacity", default = 70, min = 0, max = 100, inc = 1, suffix = "%" })
InterfaceOptions.AddSlider({ id = "IBChatOptFadeDelay", label = "Fade Delay", default = 10, min = 0, max = 60, inc = 1, suffix = " sec",
	tooltip = "Seconds without activity before the whole chat window fades. 0 = never fade." })
InterfaceOptions.AddSlider({ id = "IBChatOptFadeTo", label = "Fade To Opacity", default = 50, min = 0, max = 100, inc = 5, suffix = "%",
	tooltip = "How visible the whole chat window is after it fades. 100 = no fade." })
InterfaceOptions.AddCheckBox({ id = "IBChatOptHistory", label = "Save Chat History Across /reloadui", default = true,
	tooltip = "Keeps up to 150 chat messages, plus a separate activity log (XP capped at the last 20 lines), after /reloadui." })
-- Reset "button" (made from a tick box, because this client has no option buttons)
InterfaceOptions.AddCheckBox({ id = "IBChatOptResetGeom", label = "Reset Window Size & Position", default = false,
	tooltip = "Tick this box to put the main chat window back at the bottom left, at its default size (800x250) and 100% scale. Floating chat windows are not changed. Click it again to untick it; every click resets." })
InterfaceOptions.StopGroup({})

-- Options > Interface > InfoBucket Chat > Commands > Location: the location commands.
-- Same setting ids as before, so saved values stay.
IBCHAT_COMMANDS_SUBTAB = { "Commands" }
InterfaceOptions.StartGroup({ id = "IBChatOptLocHeader", label = "Location", subtab = IBCHAT_COMMANDS_SUBTAB, checkbox = false, default = true })
InterfaceOptions.AddTextInput({ id = "IBChatOptLocSlash", label = "Location Slash Command (blank = off)", subtab = IBCHAT_COMMANDS_SUBTAB, default = "/loc", maxlen = 24,
	tooltip = "Posts your coordinates at the start of a message, for example /loc. Adding n at the end (/locn) also posts the nearest SIN tower or watchtower. Leave it blank to turn it off." })
InterfaceOptions.AddTextInput({ id = "IBChatOptLocTag", label = "Inline Location Tag (blank = off)", subtab = IBCHAT_COMMANDS_SUBTAB, default = ";loc", maxlen = 24,
	tooltip = "Posts your coordinates anywhere in a message, for example ;loc. Adding n at the end (;locn) also posts the nearest SIN tower or watchtower. Leave it blank to turn it off." })
InterfaceOptions.StopGroup({ subtab = IBCHAT_COMMANDS_SUBTAB })

-- ##########################################################################
-- Own component: events and options (was hooked from InfoBucket.lua before)
-- ##########################################################################
function IBChat_OnPreReloadUI(args)
	if IBCHAT_SaveHistory ~= nil then IBCHAT_SaveHistory() end
end

-- Title "InfoBucket Chat": this addon's own entry in Options > Interface.
InterfaceOptions.NotifyOnLoaded(true)
InterfaceOptions.SetCallbackFunc(function(id, val)
	if id == "__LOADED" then IBCHAT_RESET.loaded = true; return end
	if id == "__DISPLAY" or id == "IBChatOptHeader" then return end
	IBChat_OnChatSetting(id, val)
end, "InfoBucket Chat")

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
	local target = IBCHAT_Fade.to / 100
	for _, v in ipairs(IBCHAT_AllViews()) do
		local st = IBCHAT_FadeStateOf(v)
		if IBCHAT_Fade.delay <= 0 or IBCHAT_FadeHeld(v) then
			st.idle = 0
			IBCHAT_FadeSetAlpha(v, 1, 0.15)
		else
			st.idle = st.idle + step
			if st.idle >= IBCHAT_Fade.delay then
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

-- after undocking / docking or restoring undocked tabs, re-apply the header font
-- and put the undocked window titles back (changing the font can clear them)
IBCHAT_RefreshFloatsBeforeHeader = IBCHAT_RefreshFloats
IBCHAT_RefreshFloats = function ()
	IBCHAT_RefreshFloatsBeforeHeader()
	if IBCHAT_ApplyHeaderFont ~= nil then IBCHAT_ApplyHeaderFont() end
end

-- ##########################################################################
-- Drag a tab off to undock it, and drag an undocked window back to dock it
-- (ported from the core chat). Everything is kept in one table so this file
-- stays under Lua 5.1's limit of 200 local variables.
-- ##########################################################################
IBCHAT_TABDRAG = {
	pull = 30,        -- px away from the tab bar before the tab pops out
	drag = nil,       -- { tab = index, torn = false } while a tab is held
	skipClick = false,-- the mouse up after a drag must not also switch tabs
	timer = nil,
}

function IBCHAT_TABDRAG.ButtonDown()
	if Component.GetMouseButtonState == nil then return nil end
	local b = Component.GetMouseButtonState()
	return b and true or false
end

function IBCHAT_TABDRAG.InRect(px, py, x, y, w, h)
	return px >= x and px <= x + w and py >= y and py <= y + h
end

-- How far (px) a point is outside a rectangle. 0 when it is inside.
function IBCHAT_TABDRAG.DistOutside(px, py, x, y, w, h)
	local dx, dy = 0, 0
	if px < x then dx = x - px elseif px > x + w then dx = px - (x + w) end
	if py < y then dy = y - py elseif py > y + h then dy = py - (y + h) end
	return math.max(dx, dy)
end

function IBCHAT_TABDRAG.DockedCount()
	local n = 0
	for _, t in ipairs(IBCHAT_Tabs) do if t.docked then n = n + 1 end end
	return n
end

function IBCHAT_TABDRAG.FreeFloat()
	for k = 1, IBCHAT_MAX_FLOATS do
		if IBCHAT_Floats[k] ~= nil and IBCHAT_Floats[k].tab == nil then return true end
	end
	return false
end

-- Mouse down on a tab in the main tab bar: start watching the drag.
function IBChat_OnTabDown(args)
	local T = IBCHAT_TABDRAG
	T.skipClick = false
	if type(args) ~= "table" or args.widget == nil then return end
	local slot = tonumber(args.widget:GetTag())
	local i = slot and IBCHAT_TabForSlot(slot)
	if i == nil then return end
	T.drag = { tab = i, torn = false }
	if T.timer == nil then
		if Callback2 == nil or Callback2.Create == nil then return end
		T.timer = Callback2.Create()
		T.timer:Bind(function() T.Tick() end)
	end
	T.timer:Schedule(0.03)
end

-- The mouse button was released (seen by the timer or by a mouse up event).
function IBCHAT_TABDRAG.Release()
	local T = IBCHAT_TABDRAG
	local d = T.drag
	T.drag = nil
	if d ~= nil and d.torn then
		T.skipClick = true
		-- the new window was following the mouse: stop it and check
		-- whether it was dropped back on the main chat window
		if IBCHAT_Drag ~= nil and IBCHAT_Drag.fromTabDrag then IBCHAT_FinishDrag() end
	end
end

-- Runs every 0.03 s while a tab is held.
function IBCHAT_TABDRAG.Tick()
	local T = IBCHAT_TABDRAG
	local d = T.drag
	if d == nil then return end
	local down = T.ButtonDown()
	local cx, cy = IBCHAT_Cursor()
	if down == false then
		T.Release()
		return
	end
	if T.timer ~= nil then T.timer:Schedule(0.03) end
	if cx == nil or d.torn then return end
	local bar = Component.GetWidget("IBChatTabs")
	if bar == nil then return end
	local x, y, w, h = IBCHAT_FrameRect(bar)
	if x == nil then return end
	if T.DistOutside(cx, cy, x, y, w, h) < T.pull then return end

	-- pulled far enough off the tab bar: undock this tab
	local tab = IBCHAT_Tabs[d.tab]
	if tab == nil or not tab.docked then T.drag = nil; return end
	if T.DockedCount() <= 1 then
		d.torn = true   -- do not repeat the message while the button is held
		T.skipClick = true
		IBCHAT_System("The last tab in the main chat window cannot be undocked.")
		return
	end
	if not T.FreeFloat() then
		d.torn = true
		T.skipClick = true
		IBCHAT_System("Only " .. IBCHAT_MAX_FLOATS .. " chat tabs can be undocked at the same time.")
		return
	end
	d.torn = true
	T.skipClick = true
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
end

-- Mouse up on a tab: switch to it, unless this was the end of a drag.
IBCHAT_TABDRAG.oldTabClick = IBChat_OnTabClick
function IBChat_OnTabClick(args)
	local T = IBCHAT_TABDRAG
	if T.drag ~= nil and T.ButtonDown() ~= true then T.Release() end
	if T.skipClick then
		T.skipClick = false
		T.drag = nil
		return
	end
	T.drag = nil
	T.oldTabClick(args)
end

-- After an undocked window was moved: if it was dropped over the main chat
-- window (anywhere on it, not only the tab bar), dock it again.
function IBCHAT_TABDRAG.CheckDropOnMain(key)
	local T = IBCHAT_TABDRAG
	local n = tonumber(string.match(key or "", "^float(%d)$"))
	if n == nil then return end
	local view = IBCHAT_Floats[n]
	if view == nil or view.tab == nil then return end
	if not IBCHAT_ShouldShow() or IBCHAT_Fostered then return end
	local fx, fy, fw, fh = IBCHAT_FrameRect(view.FRAME)
	local x, y, w, h = IBCHAT_FrameRect(IBCHAT_FRAME)
	if fx == nil or x == nil then return end
	-- the mouse, or the middle of the floating window's title bar, or the
	-- middle of the floating window
	local cx, cy = IBCHAT_Cursor()
	local hit = (cx ~= nil and T.InRect(cx, cy, x, y, w, h))
		or T.InRect(fx + fw / 2, fy + 9, x, y, w, h)
		or T.InRect(fx + fw / 2, fy + fh / 2, x, y, w, h)
	if hit then
		IBCHAT_DockToggle(view.tab)
		IBCHAT_KeepTypingAfterTabAction()
	end
end

function IBCHAT_TABDRAG.DragEnded(d)
	if d == nil or d.kind ~= "move" then return end
	IBCHAT_TABDRAG.CheckDropOnMain(d.key)
end
