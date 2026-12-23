
-- ------------------------------------------
-- R5Chat
--   by: Brian Blose
-- ------------------------------------------

require "string"
require "math"
require "table"
require "lib/lib_table"
require "lib/lib_Items"
require "lib/lib_Slash"
require "./ChatOptions"
require "./ChatBubble"

-- ------------------------------------------
-- Core chat: InfoBucket Chat is the chat window.
-- This file keeps the chat "backend" the rest of the game relies on:
-- the 99% loading auto-reload, the ignore list, slash commands (/ignore,
-- /help, /afk, /anon, /lfg, /leavezone, /bug and commands other addons
-- register), system / join / leave notices, channel sounds, chat bubbles
-- over players' heads and the AFK auto-reply. Lines it makes itself go to
-- InfoBucket Chat through PrepChatMessage.
-- Each file is its own Lua chunk (own 200-local limit) but they share globals.
-- ------------------------------------------
require "./InfobucketChat"
require "./IBChatBetter"
require "./IBChatCore"

-- ------------------------------------------
-- CONSTANTS
-- ------------------------------------------
local c_ReceiveSingle, c_ReceiveStack, c_LootSingle, c_LootStack

local c_MaxWhisperHistory		= 10	-- how many whisperers to keep in memory
local c_ChatlineMaxCharLength	= 256

local SLASH_FUNC = {}

local SLASH_LIST = {CHAT={},COMS={}}
local IGNORE_LIST = {}
local IBCHAT_RELOAD_IGNORE   -- reads the saved ignore list again (defined below)

local CHANNELS = {
	-- [External Channels]
	say				= {Connected=true},
	yell			= {Connected=true},
	zone			= {Connected=false},
	squad			= {Connected=false},
	team			= {Connected=false},
	whisper			= {Connected=true},
	reply			= {Connected=true},
	broadcast		= {Connected=true},
	twitch			= {Connected=false},
	lobby			= {Connected=false},
	army			= {Connected=false},
}

-- ------------------------------------------
-- VARIABLES
-- ------------------------------------------
local g_Name								-- your name
local d_WhisperHistory = {}					-- list of people you've whispered to and received whispers from
local g_inAFK = false
local g_AFKmessage = nil
local g_TwitchChatError

-- Renewal preservation recovery hook.
--
-- The beta client can reach a stable 99% loading state before chat is usable,
-- which makes the normal /reloadui command inaccessible.  The desktop
-- launcher writes a unique token for each client process.  Once loading has
-- remained at 99% for two seconds, save that token before rebuilding the UI.
-- The rebuilt component sees the saved token and cannot recursively reload.
local c_RenewalAutoReloadSetting = "renewal_auto_reload_token"
local c_RenewalAutoReloadFallbackToken = "run22-static-99pct-curtain-v1"
local c_RenewalAutoReloadPollSeconds = 0.5
local c_RenewalAutoReloadStablePolls = 4
local g_RenewalAutoReloadStablePolls = 0
local g_RenewalAutoReloadIssued = false

-- Bounded diagnostics for the incomplete preserved-player bootstrap. Firefall's
-- sandbox does not expose Lua pcall/xpcall, so every native getter runs in its
-- own scheduled callback. An error in one probe cannot abort R5Chat's
-- OnPlayerReady handler or suppress the other probes.
local c_RenewalPlayerStateMaxTableEntries = 12
local c_RenewalPlayerStateMaxTableScan = 24
local c_RenewalPlayerStateMaxStringChars = 96
local c_RenewalPlayerStateMaxValueChars = 320
local g_RenewalPlayerStateProbeGeneration = 0

local function GetRenewalAutoReloadToken()
	local token = System.GetConfig("Renewal", "AutoReloadToken")
	if token ~= nil then
		token = tostring(token)
	end
	if token == nil or token == "" or token == "0" then
		return c_RenewalAutoReloadFallbackToken
	end
	return token
end

local function RequestRenewalLoadingScreenReconcile()
	Component.PostMessage("LoadingScreen:Main", "reconcile_after_renewal_reload", GetRenewalAutoReloadToken())
end

local function RenewalAutoReloadPoll()
	if g_RenewalAutoReloadIssued then
		return
	end

	local token = GetRenewalAutoReloadToken()
	if tostring(Component.GetSetting(c_RenewalAutoReloadSetting)) == token then
		return
	end

	local pct = Game.GetLoadingProgress()
	if type(pct) == "number" and pct >= 0.99 and pct < 1 then
		g_RenewalAutoReloadStablePolls = g_RenewalAutoReloadStablePolls + 1
		if g_RenewalAutoReloadStablePolls >= c_RenewalAutoReloadStablePolls then
			Component.SaveSetting(c_RenewalAutoReloadSetting, token)
			if tostring(Component.GetSetting(c_RenewalAutoReloadSetting)) ~= token then
				warn("[Renewal] automatic UI reload refused: guard token did not persist")
				g_RenewalAutoReloadStablePolls = 0
			else
				g_RenewalAutoReloadIssued = true
				warn("[Renewal] automatic UI reload firing after stable 99% load; token="..token)
				System.ReloadUI()
				return
			end
		end
	else
		g_RenewalAutoReloadStablePolls = 0
	end

	callback(RenewalAutoReloadPoll, nil, c_RenewalAutoReloadPollSeconds)
end

local function ArmRenewalAutoReload()
	local token = GetRenewalAutoReloadToken()
	if tostring(Component.GetSetting(c_RenewalAutoReloadSetting)) ~= token then
		log("[Renewal] automatic UI reload armed; token="..token)
		callback(RenewalAutoReloadPoll, nil, c_RenewalAutoReloadPollSeconds)
	else
		-- This is the MainUI instance rebuilt by System.ReloadUI. LoadingScreen
		-- owns its own visibility, so ask it to poll the engine's authoritative
		-- progress and close itself even if the final stream event was missed.
		callback(RequestRenewalLoadingScreenReconcile, nil, 0.1)
	end
end

local function RenewalQuotePlayerStateString(value)
	local text = value
	if string.len(text) > c_RenewalPlayerStateMaxStringChars then
		text = string.sub(text, 1, c_RenewalPlayerStateMaxStringChars - 3).."..."
	end
	text = string.gsub(text, "\\", "\\\\")
	text = string.gsub(text, "\"", "\\\"")
	text = string.gsub(text, "\r", "\\r")
	text = string.gsub(text, "\n", "\\n")
	text = string.gsub(text, "\t", "\\t")
	return "\""..text.."\""
end

local function RenewalFormatPlayerStateValue(value, depth, seen)
	local valueType = type(value)
	if valueType == "nil" then
		return "nil"
	elseif valueType == "boolean" or valueType == "number" then
		return tostring(value)
	elseif valueType == "string" then
		return RenewalQuotePlayerStateString(value)
	elseif valueType ~= "table" then
		return "<"..valueType..">"
	end

	if seen[value] then
		return "<cycle>"
	end
	if depth >= 1 then
		return "{...}"
	end

	seen[value] = true
	local parts = {}
	local scanned = 0
	local truncated = false
	for key, item in pairs(value) do
		scanned = scanned + 1
		if scanned > c_RenewalPlayerStateMaxTableScan then
			truncated = true
			break
		end
		if #parts < c_RenewalPlayerStateMaxTableEntries then
			local keyText = RenewalFormatPlayerStateValue(key, depth + 1, seen)
			local itemText = RenewalFormatPlayerStateValue(item, depth + 1, seen)
			table.insert(parts, "["..keyText.."]="..itemText)
		else
			truncated = true
		end
	end
	seen[value] = nil
	table.sort(parts)
	if truncated then
		table.insert(parts, "...")
	end

	local text = "{"..table.concat(parts, ",").."}"
	if string.len(text) > c_RenewalPlayerStateMaxValueChars then
		text = string.sub(text, 1, c_RenewalPlayerStateMaxValueChars - 3).."..."
	end
	return text
end

local function RenewalPlayerStateProbeIsCurrent(args)
	if type(args) ~= "table" or
		args.generation ~= g_RenewalPlayerStateProbeGeneration then
		return false
	end
	return true
end

local function RenewalLogPlayerStateField(args, fieldName, value)
	log("[Renewal] player-state "..args.label.." "..fieldName.."="..
		RenewalFormatPlayerStateValue(value, 0, {}))
end

local function RenewalLogPlayerStateProbeBegin(args, fieldName)
	log("[Renewal] player-state "..args.label.." begin="..fieldName)
end

local function RenewalProbeIsReady(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "IsReady")
	RenewalLogPlayerStateField(args, "IsReady", Player.IsReady())
end

local function RenewalProbeInfo(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetInfo")
	RenewalLogPlayerStateField(args, "GetInfo", Player.GetInfo())
end

local function RenewalProbeInfoTuple(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetInfoTuple")
	local name, class, faction, race, gender = Player.GetInfo()
	log("[Renewal] player-state "..args.label.." GetInfoTuple={"..
		"name="..RenewalFormatPlayerStateValue(name, 0, {})..","..
		"class="..RenewalFormatPlayerStateValue(class, 0, {})..","..
		"faction="..RenewalFormatPlayerStateValue(faction, 0, {})..","..
		"race="..RenewalFormatPlayerStateValue(race, 0, {})..","..
		"gender="..RenewalFormatPlayerStateValue(gender, 0, {}).."}")
end

local function RenewalProbeLifeInfo(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetLifeInfo")
	RenewalLogPlayerStateField(args, "GetLifeInfo", Player.GetLifeInfo())
end

local function RenewalProbeCharacterId(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetCharacterId")
	RenewalLogPlayerStateField(
		args, "GetCharacterId", Player.GetCharacterId())
end

local function RenewalProbeCharacterState(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetCharacterState")
	RenewalLogPlayerStateField(
		args, "GetCharacterState", Player.GetCharacterState())
end

local function RenewalProbeCurrentArchtype(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetCurrentArchtype")
	RenewalLogPlayerStateField(
		args, "GetCurrentArchtype", Player.GetCurrentArchtype())
end

local function RenewalProbeIsSpectating(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "IsSpectating")
	RenewalLogPlayerStateField(
		args, "IsSpectating", Player.IsSpectating())
end

local function RenewalProbeSpectatorMode(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetSpectatorMode")
	RenewalLogPlayerStateField(
		args, "GetSpectatorMode", Player.GetSpectatorMode())
end

local function RenewalProbeTargetId(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetTargetId")
	RenewalLogPlayerStateField(args, "GetTargetId", Player.GetTargetId())
end

local function RenewalProbeSeat(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetSeat")
	RenewalLogPlayerStateField(args, "GetSeat", Player.GetSeat())
end

local function RenewalProbeWeaponCharge(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetWeaponCharge")
	RenewalLogPlayerStateField(
		args, "GetWeaponCharge", Player.GetWeaponCharge(false))
end

local function RenewalProbeWeaponIndex(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetWeaponIndex")
	RenewalLogPlayerStateField(
		args, "GetWeaponIndex", Player.GetWeaponIndex())
end

local function RenewalProbeWeaponInfo(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetWeaponInfo")
	RenewalLogPlayerStateField(
		args, "GetWeaponInfo", Player.GetWeaponInfo(false))
end

local function RenewalProbeWeaponState(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetWeaponState")
	RenewalLogPlayerStateField(
		args, "GetWeaponState", Player.GetWeaponState(false))
end

local function RenewalProbeEnergy(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetEnergy")
	local current, maximum, rate = Player.GetEnergy()
	log("[Renewal] player-state "..args.label.." GetEnergy={"..
		"current="..RenewalFormatPlayerStateValue(current, 0, {})..","..
		"maximum="..RenewalFormatPlayerStateValue(maximum, 0, {})..","..
		"rate="..RenewalFormatPlayerStateValue(rate, 0, {}).."}")
end

local function RenewalProbeCurrentLoadout(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetCurrentLoadout")
	RenewalLogPlayerStateField(
		args, "GetCurrentLoadout", Player.GetCurrentLoadout())
end

local function RenewalProbeCurrentLoadoutId(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetCurrentLoadoutId")
	RenewalLogPlayerStateField(
		args, "GetCurrentLoadoutId", Player.GetCurrentLoadoutId())
end

local function RenewalProbePosition(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetPosition")
	RenewalLogPlayerStateField(args, "GetPosition", Player.GetPosition())
end

local function RenewalProbeCharacterInfo(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	RenewalLogPlayerStateProbeBegin(args, "GetCharacterInfo")
	RenewalLogPlayerStateField(
		args, "GetCharacterInfo", Player.GetCharacterInfo())
end

local function ScheduleRenewalPlayerStateSnapshot(label, generation, delay)
	local args = {
		label = label,
		generation = generation,
	}
	callback(RenewalProbeIsReady, args, delay)
	callback(RenewalProbeInfo, args, delay + 0.01)
	callback(RenewalProbeInfoTuple, args, delay + 0.02)
	callback(RenewalProbeLifeInfo, args, delay + 0.03)
	callback(RenewalProbeCharacterId, args, delay + 0.04)
	callback(RenewalProbeCharacterState, args, delay + 0.05)
	callback(RenewalProbeCurrentArchtype, args, delay + 0.06)
	callback(RenewalProbeIsSpectating, args, delay + 0.07)
	callback(RenewalProbeSpectatorMode, args, delay + 0.08)
	callback(RenewalProbeTargetId, args, delay + 0.09)
	callback(RenewalProbeSeat, args, delay + 0.10)
	callback(RenewalProbeWeaponCharge, args, delay + 0.11)
	callback(RenewalProbeWeaponIndex, args, delay + 0.12)
	callback(RenewalProbeWeaponInfo, args, delay + 0.13)
	callback(RenewalProbeWeaponState, args, delay + 0.14)
	callback(RenewalProbeEnergy, args, delay + 0.15)
	callback(RenewalProbeCurrentLoadout, args, delay + 0.16)
	callback(RenewalProbeCurrentLoadoutId, args, delay + 0.17)
	callback(RenewalProbePosition, args, delay + 0.18)
	callback(RenewalProbeCharacterInfo, args, delay + 0.19)
end

-- Read-only diagnostic series. One pending callback; bounded duration. These
-- values do not assign health, force a pose, or synthesize movement input.
local function RenewalInputDiagnosticTick(args)
	if not RenewalPlayerStateProbeIsCurrent(args) then return end
	local prefix = "[Renewal36D] tick="..args.tick.." time="..tostring(System.GetClientTime())
	log(prefix.." inputmode="..tostring(Component.GetInputMode())..
		" ready="..tostring(Player.IsReady())..
		" position="..RenewalFormatPlayerStateValue(Player.GetPosition(), 0, {}))
	-- Run57: use the existing bounded callback, no extra scheduling or pcall.
	-- Explicit main/alternate forms distinguish late equipment from defaults.
	if Player.IsReady() and (args.tick == 4 or args.tick == 12 or args.tick == 24) then
		log("[Renewal57Weapon] tick="..args.tick.." mainInfo="..RenewalFormatPlayerStateValue(Player.GetWeaponInfo(true), 0, {}))
		log("[Renewal57Weapon] tick="..args.tick.." mainState="..RenewalFormatPlayerStateValue(Player.GetWeaponState(true), 0, {}))
		log("[Renewal57Weapon] tick="..args.tick.." altInfo="..RenewalFormatPlayerStateValue(Player.GetWeaponInfo(false), 0, {}))
		log("[Renewal57Weapon] tick="..args.tick.." altState="..RenewalFormatPlayerStateValue(Player.GetWeaponState(false), 0, {}))
	end
	if args.tick == 1 then
		for _, defaults in ipairs({false, true}) do
			local bindings = System.GetKeyBindings("Movement", defaults) or {}
			for _, action in ipairs({"MoveForward", "MoveBackward", "MoveLeft", "MoveRight", "Jump", "AutoRun"}) do
				for slot, binding in ipairs(bindings[action] or {}) do
					log("[Renewal36D] defaults="..tostring(defaults).." action="..action..
						" slot="..slot.." binding="..RenewalFormatPlayerStateValue(binding, 0, {}))
				end
			end
		end
		log("[Renewal36D] console.loseinputfocus="..tostring(System.GetCvar("console.loseinputfocus")))
	end
	if args.tick < 30 then
		args.tick = args.tick + 1
		callback(RenewalInputDiagnosticTick, args, 2)
	else
		log("[Renewal36D] diagnostic series complete")
	end
end

local function ArmRenewalPlayerStateDiagnostics()
	g_RenewalPlayerStateProbeGeneration =
		g_RenewalPlayerStateProbeGeneration + 1
	local generation = g_RenewalPlayerStateProbeGeneration
	log("[Renewal] player-state diagnostics armed generation="..generation)

	-- One snapshot already reserves 20 isolated getter callbacks. The beta
	-- client permits only 32 pending callbacks, and scheduling five waves
	-- canceled the entire pool (including the stable-99 UI recovery poll).
	-- Keep this immediate snapshot as the sole Run32-B diagnostic wave.
	ScheduleRenewalPlayerStateSnapshot("OnPlayerReady", generation, 0.1)
	callback(RenewalInputDiagnosticTick, {generation=generation, tick=1}, 1.5)
end




-- Round 20 (lab): weapon and ability diagnostics into console.log ([Renewal20] lines).
-- This UI sandbox has no pcall/select: only call getters that exist, never error out of an event.
local g_Renewal20Last = {}
local g_Renewal20Armed = false
local function Renewal20Deep(value, depth)
	local t = type(value)
	if t == "string" then return RenewalQuotePlayerStateString(value) end
	if t ~= "table" then return tostring(value) end
	if depth > 3 then return "{...}" end
	local parts = {}
	local n = 0
	for k, v in pairs(value) do
		n = n + 1
		if n > 48 then break end
		table.insert(parts, "["..tostring(k).."]="..Renewal20Deep(v, depth + 1))
	end
	table.sort(parts)
	if n > 48 then table.insert(parts, "...") end
	return "{"..table.concat(parts, ",").."}"
end
local function Renewal20Call(name, arg)
	local f = Player[name]
	if type(f) ~= "function" then return "<no "..name..">" end
	local a, b, c
	if arg == nil then a, b, c = f() else a, b, c = f(arg) end
	return Renewal20Deep(a, 0).." "..Renewal20Deep(b, 0).." "..Renewal20Deep(c, 0)
end
local function Renewal20Sample(name, arg)
	local text = Renewal20Call(name, arg)
	local key = name..":"..tostring(arg)
	if g_Renewal20Last[key] ~= text then
		g_Renewal20Last[key] = text
		log("[Renewal20] "..name.."("..tostring(arg)..")="..text)
	end
end
local function Renewal20Poll()
	Renewal20Sample("GetWeaponState")
	Renewal20Sample("GetWeaponCharge", true)
	Renewal20Sample("GetWeaponCharge", false)
	Renewal20Sample("GetWeaponMode")
	Renewal20Sample("GetSelectedAbility")
	callback(Renewal20Poll, nil, 0.1)
end
local function Renewal20Snapshot()
	log("[Renewal20] GetWeaponInfo="..Renewal20Call("GetWeaponInfo"))
	log("[Renewal20] GetAbilities="..Renewal20Call("GetAbilities"))
end
local function ArmRenewal20()
	Renewal20Snapshot()
	if not g_Renewal20Armed then
		g_Renewal20Armed = true
		callback(Renewal20Poll, nil, 1)
	end
end
function OnRenewal20Event(args)
	log("[Renewal20] event "..Renewal20Deep(args, 0))
end
function OnRenewal20Changed(args)
	log("[Renewal20] event "..Renewal20Deep(args, 0))
	Renewal20Snapshot()
end

-- ------------------------------------------
-- GLOBAL EVENT FUNCTIONS
-- ------------------------------------------
-- GLOBAL EVENT FUNCTIONS
-- ------------------------------------------
function OnComponentLoad()
	ArmRenewalAutoReload()
	c_ReceiveSingle = Component.LookupText("RECEIVED_SINGLE_ITEM")
	c_ReceiveStack = Component.LookupText("RECEIVED_STACK_ITEM")
	c_PickupSingle = Component.LookupText("PICKUP_SINGLE_ITEM")
	c_PickupStack = Component.LookupText("PICKUP_STACK_ITEM")
	InitInterfaceOptions()
	for k, tbl in pairs(IO_Settings.Channels) do
		if tbl.Aliases and type(tbl.Aliases) == "string" then
			SLASH_LIST.CHAT[k] = {
				list = ParseSlashList(tbl.Aliases),
				channel = k,
				description = Component.LookupText("CHAT_"..k.."_DESCRIPTION"),
			}
		end
	end
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_HELP_LIST", description_key="SLASH_CHAT_HELP_DESC", func=SLASH_FUNC.help})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_RELOADUI_LIST", description_key="SLASH_CHAT_RELOADUI_DESC", func=SLASH_FUNC.reloadui})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_STUCK_LIST", description_key="SLASH_CHAT_STUCK_DESC", func=SLASH_FUNC.stuck})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_AFK_LIST", description_key="SLASH_CHAT_AFK_DESC", func=SLASH_FUNC.afk})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_LOGOUT_LIST", description_key="SLASH_CHAT_LOGOUT_DESC", func=SLASH_FUNC.logout})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_EXIT_LIST", description_key="SLASH_CHAT_EXIT_DESC", func=SLASH_FUNC.exit})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_IGNORE_LIST", description_key="SLASH_CHAT_IGNORE_DESC", func=SLASH_FUNC.ignore})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_UNIGNORE_LIST", description_key="SLASH_CHAT_UNIGNORE_DESC", func=SLASH_FUNC.unignore})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_IGNORECLEAR_LIST", description_key="SLASH_CHAT_IGNORECLEAR_DESC", func=SLASH_FUNC.ignoreclear})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_IGNORELIST_LIST", description_key="SLASH_CHAT_IGNORELIST_DESC", func=SLASH_FUNC.ignorelist})

	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_ANON_LIST", description_key="SLASH_CHAT_ANON_DESC", func=SLASH_FUNC.anon})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_LFG_LIST", description_key="SLASH_CHAT_LFG_DESC", func=SLASH_FUNC.lfg})
	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_LEAVEZONE_LIST", description_key="SLASH_CHAT_LEAVEZONE_DESC", func=SLASH_FUNC.leavezone})
	LIB_SLASH.BindCallback({slash_list="played", description="Prints time played", func=SLASH_FUNC.played})

	LIB_SLASH.BindCallback({slash_list_key="SLASH_CHAT_BUG_LIST", description_key="SLASH_CHAT_BUG_DESC", func=SLASH_FUNC.publicbug})
end

function OnPlayerReady()
	ArmRenewalPlayerStateDiagnostics()
	callback(ArmRenewal20, nil, 2)
	g_Name = Player.GetInfo()
	local savedlist = Component.GetSetting("IGNORE_LIST_"..normalize(g_Name))
	if savedlist then
		IGNORE_LIST = savedlist
	end
	local channels = Chat.GetChannelList()
	if (channels and #channels > 0) then
		for i = 1, #channels do
			OnJoinChannel({channel=channels[i]})
		end
	end
end

function OnAFKChanged(args)
	g_inAFK = args.isAfk
	if g_inAFK then
		if not g_AFKmessage then
			g_AFKmessage = IO_Settings.General.DefaultAfkMessage
		end
		OnSystemMessage({key="AFK_ENTER"})
	else
		g_AFKmessage = nil
		OnSystemMessage({key="AFK_LEAVE"})
	end
end

function OnSlashHandler(args)
	--args = {action, slashlist, description, reply, replytype}
	local tbl
	if args.action == "register" then
		tbl = ParseSlashList(string.lower(args.slashlist))
		for i, slash in ipairs(tbl) do
			if SlashLookup(slash, "CHAT", true) or SlashLookup(slash, "COMS") then
				warn("SLASH COMMAND ["..slash.."] already in use.")
				return
			end
		end
		SLASH_LIST.COMS[tbl[1]] = {list=tbl, description=args.description, reply=args.reply, replytype=args.replytype}
	elseif args.action == "unregister" then
		tbl = ParseSlashList(string.lower(args.slashlist))
		SLASH_LIST.COMS[tbl[1]] = nil
	end
end

function OnChatMessage(args)
	-- args = {channel (nil for whisper), author, author_id, text, dev}
	-- InfoBucket Chat shows the message itself; this keeps the side effects:
	-- ignore list, whisper history, AFK auto-reply, channel sounds, chat bubbles.
	IBCHAT_RELOAD_IGNORE()
	if args.author and args.channel ~= "radio" and IGNORE_LIST[normalize(args.author)] then
		return nil
	end
	if not args.channel then
		args.channel = "whisper"
	end
	if args.channel ~= string.lower(args.channel) then
		args.channel = string.lower(args.channel)
	end
	if not IO_Settings.Channels[args.channel] then
		return nil
	end
	if (not args.author) then
		args.author = ""
	end
	if args.channel == "whisper" and args.author ~= "" then
		LogWhisperer(args.author)
		if g_inAFK then
			SendWhisperMessage(args.author, Component.LookupText("AFK_TAG", g_AFKmessage), args.dev)
		end
	end
	if string.len(args.text) > c_ChatlineMaxCharLength then
		warn("Received Chat greater then max length. Length = "..string.len(args.text))
		args.text = string.sub(args.text, 1, c_ChatlineMaxCharLength)
	end
	if IO_Settings.Channels[args.channel].Sound then
		System.PlaySound(IO_Settings.Channels[args.channel].Sound)
	end
	if args.author and IO_Settings.Channels[args.channel].ChatBubble and not namecompare(g_Name, args.author) then
		ChatBubble_Create(args)
	end
end

function OnEncounterReward(args)
	if args.rewards then
		for _, reward in ipairs(args.rewards) do
			reward.rewardType = true
			reward.lootedTo = g_Name
			OnLootCollected(reward)
		end
	end
end

function OnLootCollected(args)
	-- build the text and store it in the next history slot
	local itemInfo = Game.GetItemInfoByType(args.itemTypeId)
	if not itemInfo then
		error("itemTypeId does not have itemInfo: "..tostring(args.itemTypeId))
	end
	local text
	local stack = (args.quantity and (args.quantity > 1 or itemInfo.flags.resource))
	if args.rewardType then
		if stack then
			text = c_ReceiveStack
		else
			text = c_ReceiveSingle
		end
	else
		if stack then
			text = c_PickupStack
		else
			text = c_PickupSingle
		end
	end
	if args.quality then
		itemInfo.name = itemInfo.name.." ["..args.quality.."]"
		itemInfo.rarity = LIB_ITEMS.GetResourceQualityColor(args.quality)
	end
	local chan = "loot"
	if not namecompare(g_Name, args.lootedTo) then chan = "loot_others" end
	OnChatMessage({channel=chan, author=args.lootedTo, text=text, itemInfo=itemInfo, quantity=args.quantity, boosted=args.boosted})
end

function OnSystemMessage(args)
	if args.json then
		args = jsontotable(args.json)
	end
	if args.key then
		if args.replace then
			if type(args.replace) == "table" then
				--can use an array of replaces, current limitation is 25 replaces
				args.text = Component.LookupText(args.key, unpack(args.replace))
			else
				args.text = Component.LookupText(args.key, args.replace)
			end
		elseif args.replace_key then
			if type(args.replace_key) == "string" then
				args.text = Component.LookupText(args.key, Component.LookupText(args.replace))
			end
		else
			args.text = Component.LookupText(args.key)
		end
	end
	PrepChatMessage("system", "", args.text, false)
end

function OnJoinChannel(args)
	if not CHANNELS[args.channel] then
		warn("Unknown Chat Channel: "..tostring(args.channel))
		return nil
	end
	if IO_Settings.Channels[args.channel].LogSelf and CHANNELS[args.channel].Connected == false then
		PrepChatMessage(args.channel, nil, Component.LookupText("JOINING_CHAT", IO_Settings.Channels[args.channel].Name), false)
	end
	CHANNELS[args.channel].Connected = true
end

function OnLeaveChannel(args)
	if not CHANNELS[args.channel] then
		warn("Unknown Chat Channel: "..tostring(args.channel))
		return nil
	end
	if IO_Settings.Channels[args.channel].LogSelf and CHANNELS[args.channel].Connected == true then
		PrepChatMessage(args.channel, nil, Component.LookupText("LEAVING_CHAT", IO_Settings.Channels[args.channel].Name), false)
	elseif args.room_full then
		if args.channel == "squad" then
			PrepChatMessage(args.channel, nil, Component.LookupText("SQUAD_ONJOIN_FULL"), false)
		else
			PrepChatMessage(args.channel, nil, "ERROR: Chat Room was Full", false)
		end
	end
	CHANNELS[args.channel].Connected = false
end

function OnPlayerJoin(args)
	if IO_Settings.Channels[args.channel].LogOthers and not namecompare(g_Name, args.player_name) then
		PrepChatMessage(args.channel, nil, Component.LookupText("PLAYER_JOINED_CHAT", args.player_name, IO_Settings.Channels[args.channel].Name), false)
	end
end

function OnPlayerLeave(args)
	if IO_Settings.Channels[args.channel].LogOthers and not namecompare(g_Name, args.player_name) then
		if args.was_kicked then
			PrepChatMessage(args.channel, nil, Component.LookupText("PLAYER_KICKED_CHAT", args.player_name, IO_Settings.Channels[args.channel].Name), false)
		else
			PrepChatMessage(args.channel, nil, Component.LookupText("PLAYER_LEFT_CHAT", args.player_name, IO_Settings.Channels[args.channel].Name), false)
		end
	end
end

function OnRateLimited(args)
	text = Component.LookupText("CHAT_ERROR_RATE_LIMITED", args.channel)
	OnSystemMessage({text=text})
end

function OnUserUnavailable(args)
	local text
	if args.username_exists then
		text = Component.LookupText("CHAT_ERROR_USER_OFFLINE", args.user)
	else
		text = Component.LookupText("CHAT_ERROR_USER_NONEXIST", args.user)
	end
	OnSystemMessage({text=text})
end

function OnFriendRequestDeclined(args)
	PrepChatMessage("system", nil, Component.LookupText("SYS_DECLINED_FRIEND_RESPONSE", args.player_name ), false )
end

function OnTwitchStatus(args)
	if args.chatlive then
		g_TwitchChatError = nil
	elseif args.chaterror and not g_TwitchChatError then
		g_TwitchChatError = true
		--[[Needs sorting out first
		PrepChatMessage("twitch", nil, Component.LookupText("TWITCH_CHAT_ERROR"), false)
		--]]
	end
end

-- ------------------------------------------
-- FRAME EVENT FUNCTIONS
-- ------------------------------------------
-- FriendsList sends "unignore" to R5Chat:Main when the player un-ignores someone there.
function OnMessage(args)
	if args.type == "OnInsertItemLink" then
		-- Core Inventory: put the item link into the chat input
		if IBCHAT_InsertItemLink ~= nil then IBCHAT_InsertItemLink(args.data) end
	elseif args.type == "unignore" then
		IBCHAT_RELOAD_IGNORE()
		 SLASH_FUNC.unignore({text=args.data})
	end
end

-- ------------------------------------------
-- SLASH FUNCTIONS
-- ------------------------------------------
SLASH_FUNC.reloadui = function(args)
	System.ReloadUI()
end
SLASH_FUNC.stuck = function(args)
	Game.Unstuck()
end
SLASH_FUNC.logout = function(args)
	Component.GenerateEvent("MY_LOGOUT_HANDLER")
end
SLASH_FUNC.exit = function(args)
	Component.GenerateEvent("MY_EXITGAME_HANDLER")
end
SLASH_FUNC.afk = function(args)
	if args.text and args.text ~= "" then
		g_AFKmessage = args.text
	else
		g_AFKmessage = nil
	end
	Player.SetForcedAfk(true)
end
SLASH_FUNC.help = function(args)
	local text = ""
	local order = {"CHAT", "COMS"}
	local helplist = {}
	for _, list in ipairs(order) do
		helplist = {}
		for key, tbl in pairs(SLASH_LIST[list]) do
			text = ""
			for i, slash in ipairs(tbl.list) do
				if i ~= 1 then
					text = text..";"
				end
				text = text.."/"..slash
			end
			text = text..": "..tbl.description
			table.insert(helplist, text)
		end
		table.sort(helplist, function(a,b) return a < b end)
		for _, text in ipairs(helplist) do
			OnSystemMessage({text=text})
		end
	end
end
SLASH_FUNC.publicbug = function(args)--Public Bug Reports
	Component.GenerateEvent("MY_WEBUI_TOGGLE", {panel="support", text=args.text})
end
-- TEMP IGNORE CODE --
-- InfoBucket Chat (right-click Ignore / Unignore and its /ignore commands) writes
-- the saved list directly, so read the saved list again before using it here.
IBCHAT_RELOAD_IGNORE = function()
	if g_Name == nil then return end
	local savedlist = Component.GetSetting("IGNORE_LIST_"..normalize(g_Name))
	if type(savedlist) == "table" then IGNORE_LIST = savedlist else IGNORE_LIST = {} end
end
SLASH_FUNC.ignore = function(args)
	IBCHAT_RELOAD_IGNORE()
	local name = normalize(args.text)
	if namecompare(g_Name, name) then
		OnSystemMessage({text="You can not ignore yourself."})
	elseif IGNORE_LIST[name] then
		OnSystemMessage({text="Player "..name.." is already on the Ignore List."})
	else
		IGNORE_LIST[name] = args.text 
		OnSystemMessage({text="Player "..name.." has been added to the Ignore List."})         
		Component.SaveSetting("IGNORE_LIST_"..normalize(g_Name), IGNORE_LIST)
		
		Component.PostMessage("FriendsList:Main", "updateignore" )
	end
end
SLASH_FUNC.unignore = function(args)
	IBCHAT_RELOAD_IGNORE()
	local name = normalize(args.text)
	if namecompare(g_Name, name) then
		OnSystemMessage({text="You can not ignore yourself."})
	elseif IGNORE_LIST[name] then
		IGNORE_LIST[name] = nil
		OnSystemMessage({text="Player "..name.." has been removed from the Ignore List."})
		Component.SaveSetting("IGNORE_LIST_"..normalize(g_Name), IGNORE_LIST)
	else
		OnSystemMessage({text="Player "..name.." was not found on the Ignore List."})         
	end
	Component.PostMessage("FriendsList:Main", "updateignore" )
end
SLASH_FUNC.ignoreclear = function(args)
	IBCHAT_RELOAD_IGNORE()
	IGNORE_LIST = {}
	OnSystemMessage({text="Ignore List has been cleared."})
	Component.SaveSetting("IGNORE_LIST_"..normalize(g_Name), IGNORE_LIST)
	Component.PostMessage("FriendsList:Main", "updateignore" )
end
SLASH_FUNC.ignorelist = function(args)
	IBCHAT_RELOAD_IGNORE()
	local count = 0  -- X.Y     X=count in buffer, Y=num chat strings
	local buffer = "Ignore List:"
	for name, message in pairs(IGNORE_LIST) do
		buffer = buffer .. "\n" .. name
		count = count + 1
		if string.len(buffer) >= c_ChatlineMaxCharLength - 20 then
			OnSystemMessage({text=buffer})
			count = (count%1) + 0.01
			buffer = "Ignore List(cont):"
		end
	end
	if count >= 1 then
		OnSystemMessage({text=buffer})
	elseif count == 0 then
		OnSystemMessage({text="Ignore List: empty"})
	end
end
SLASH_FUNC.leavezone = function()
	Game.ReturnToPvE()
end

SLASH_FUNC.played = function()
	local played = Player.GetTimePlayed();
	OnSystemMessage({text="Time Played: "..played})
end

SLASH_FUNC.anon = function()
	Chat.ToggleAnon()
end

SLASH_FUNC.lfg = function(args)
	Chat.ToggleLFG(args.text);
end
-- END OF HACK --

-- ------------------------------------------
-- FUNCTIONS
-- ------------------------------------------
-- A line made by the chat backend itself (system message, ignore list reply,
-- /help, join / leave notice...). It goes straight to InfoBucket Chat.
function PrepChatMessage(channel, author, text, dev)
	if IBCHAT_CoreNotice ~= nil then
		IBCHAT_CoreNotice(channel, author, text)
	end
end

-- Runs a slash command the way the base game chat did when the player pressed
-- Enter: addon / component commands registered with MY_SLASH_HANDLER get their
-- reply message, everything else (comfort, server commands...) goes to
-- Game.SlashCommand. Called by InfoBucket Chat (IBCHAT_RunStockSlash).
function R5Chat_RunSlash(text)
	if type(text) ~= "string" or text == "" then return false end
	if string.match(string.sub(text,1,2), "/[^%s]+") then
		local command = string.lower(string.match(text, "/([^%s]+)") or "")
		local slash_coms = SlashLookup(command, "COMS")
		if slash_coms then
			local message = string.match(text, command.."%s+(.+)")
			if message == nil then message = "" end
			Component.PostMessage(SLASH_LIST.COMS[slash_coms].reply, SLASH_LIST.COMS[slash_coms].replytype, message)
		else
			Game.SlashCommand(text)
		end
		return true
	end
	return false
end

function SlashLookup(slash, group, checkWhisper)
	if group == "CHAT" then
		for key, tbl in pairs(SLASH_LIST.CHAT) do
			if checkWhisper or (key ~= "whisper" and key ~= "reply") then
				for i = 1, #tbl.list do
					if slash == tbl.list[i] then
						return tbl.channel
					end
				end
			end
		end
	elseif group == "COMS" then
		for key, tbl in pairs(SLASH_LIST.COMS) do
			for i = 1, #tbl.list do
				if slash == tbl.list[i] then
					return tbl.list[1]
				end
			end
		end
	end
	return false
end

function ParseSlashList(str)
	local tbl = {}
	for match in string.gmatch(str, "[^,^%s^/]+") do
		table.insert(tbl, match)
	end
	return tbl
end

function LogWhisperer(wsp)
	if (not wsp or wsp == "") then
		return false
	end
	for i = 1, #d_WhisperHistory do
		if (d_WhisperHistory[i] == wsp) then
			-- remove the entry; no duplicates
			table.remove(d_WhisperHistory, i)
		end
	end
	-- insert name at beginning of history
	table.insert(d_WhisperHistory, 1, wsp)
	if (#d_WhisperHistory > c_MaxWhisperHistory) then
		table.remove(d_WhisperHistory, #d_WhisperHistory)
	end
end

function SendWhisperMessage(player, text)
	Chat.SendWhisperText(player, text)
	PrepChatMessage("reply", player, text, Player.IsDevChar())
end
