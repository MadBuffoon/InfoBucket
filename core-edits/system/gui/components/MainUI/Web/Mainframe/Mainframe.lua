
-- ------------------------------------------
-- MainFrame
--   Various
-- ------------------------------------------

require "string"
require "table"
require "math"

require "lib/lib_ScriptedTutorial";
-- ARES-35 lab (Round 54): in-game "Report a problem" (see the LabReport_* functions at the end of the file)
require "lib/lib_UserKeybinds";
require "./CoreInventory";	-- Native Core Inventory UI replacement	-- Round 55 live fix: a plain require (the 1688 sandbox has no pcall); 1688 itself requires it in five components

-- ------------------------------------------
-- CONSTANTS
-- ------------------------------------------
local WEBFRAME = Component.GetFrame("Main")
local PAPERDOLL = Component.GetWidget("Paperdoll")
local HOST;
local WEB_HOST;
local MARKET_HOST;

local c_PlayerName
local c_PlayerId

local c_Terminals = {
	ARMY = function() Web_ShowPanel({panel="armies"}); end,
	MATCHMAKER = function() Web_ShowPanel({panel="matchmaker"}); end,
	MATCHMAKER_PVE = function() Web_ShowPanel({panel="matchmaker_pve"}); end,
	FOUNDERS_STORE = function() Web_OpenExternalBrowser( {url = System.GetOperatorSetting("frontend_host").."/founders"} ); end,
	VENDOR = function(args) Web_ShowPanel({panel="vendors", vendor_id=args.terminal_id}); end,
	VIDEO = function(args) Web_ShowPanel({panel="video", video_id=args.terminal_id}); end,
};

-- ------------------------------------------
-- VARIABLES
-- ------------------------------------------
local g_CurrentPanel
local g_CurrentHost
local g_CurrentUrl
local g_CurrentAjaxMode = false
local g_WebPageReady = false
local g_CurrentObject
local g_TypeTargetDefault = false
local g_BagInventoryDirty = false
local g_CacheInventoryDirty = false
local g_ScreenShotData = false
local g_HudActive = true;
local g_AutoRequeue = true
local g_RequeueArgs = nil
local g_AutoRequeueMode = false
local cb_Requeue = nil
local g_BlurBackground = false
local g_BlurredBackground = false

local cb_QueueErrorResponse = nil

local g_ShowDashboard = false;
local g_EnterWorld = false;

-- ARES-35 lab (Round 54): "Report a problem" state. Everything below is fail-safe: the 1688 behaviour is the fallback.
local LAB_REPORT_HOTKEY = true;		-- false = no F8 hotkey (Escape menu and /bug still work)
local LAB_REPORT_KEY = 119;			-- VK_F8 as a numeric keycode (BindUserKey accepts numbers; F8 is unbound in play, only Spectator uses it)
local LAB_SHOT_DELAY = 0.25;		-- seconds for the Escape menu to close and the scene to unblur before the screenshot
local LAB_SHOT_TIMEOUT = 3.0;		-- seconds to wait for ON_SCREENSHOT before opening the form without a picture
local LAB_SHOT_WIDTH = 1280;		-- System.TakeScreenshot(1280, -1): JPEG q75, ~150-250 KB, well under the 400 KB page limit
local g_LabReportPending = false;	-- phase 1 done, waiting for ON_SCREENSHOT
local g_LabReportText = nil;		-- "/bug <text>" prefill for the page
local g_LabShotTimeout = nil;		-- callback handle of the screenshot timeout
local g_LabConnProblems = {count = 0, last_s = 0, active = false, since = nil};
local g_LabKeys = nil;

-- ------------------------------------------
-- GENERAL EVENTS
-- ------------------------------------------
function OnComponentLoad()
	HOST = System.GetOperatorSetting("ingame_host")
	MARKET_HOST = System.GetOperatorSetting("market_host")
	WEB_HOST = System.GetOperatorSetting("web_host")

	WEBFRAME:AddWebValue('host', HOST)
	WEBFRAME:AddWebValue('screenshot_data', g_ScreenShotData)
	-- expose Steam info
	WEBFRAME:AddWebValue('steam_wallet', Steam.UsesWallet())
	WEBFRAME:AddWebValue('steam_id', Steam.GetId())
	WEBFRAME:AddWebValue('steam_language', Steam.GetLanguage())
	WEBFRAME:AddWebCallback('steam_open_url', Web_SteamOpenUrl)
	--Web_ prefixed functions identify the function as something the web can trigger
	WEBFRAME:AddWebCallback('get_client_data',					Web_GetClientData);
	WEBFRAME:AddWebCallback('open_external_browser',			Web_OpenExternalBrowser)
	WEBFRAME:AddWebCallback('webui_show_panel',					Web_ShowPanel)
	WEBFRAME:AddWebCallback('close_window',						Web_HidePanel)
	WEBFRAME:AddWebCallback('client_notify',					Web_ClientNotify)
	WEBFRAME:AddWebCallback('enable_type_target',				Web_EnableTypeTarget)
	WEBFRAME:AddWebCallback('play_sound',						System.PlaySound)
	WEBFRAME:AddWebCallback('play_radio',						Web_PlayRadio)
	WEBFRAME:AddWebCallback('play_sound_on_actor',				Web_PlaySoundOnActor)
	WEBFRAME:AddWebCallback('show_paperdoll',					Web_ShowPaperdoll)
	WEBFRAME:AddWebCallback('hide_paperdoll',					Web_HidePaperdoll)

	WEBFRAME:AddWebCallback('get_cache_items',					Web_GetCacheItems)
	WEBFRAME:AddWebCallback('get_item_info',					Web_GetItemInfo)
	WEBFRAME:AddWebCallback('equip_consumable',					Web_EquipConsumable)

	WEBFRAME:AddWebCallback('matchmaker_queue_pvp_toggle',		Web_QueueMatchmakerToggle)
	WEBFRAME:AddWebCallback('matchmaker_get_pvp_queue',			Web_GetPvPQueue)
	WEBFRAME:AddWebCallback('matchmaker_auto_queue_toggle',		Web_RequeueToggle)
	WEBFRAME:AddWebCallback('matchmaker_auto_queue_status',		Web_RequeueStatus)
	WEBFRAME:AddWebCallback('matchmaker_create_custom_match',	Web_ShowLobbyScreen)
	WEBFRAME:AddWebCallback('start_match_replay',				Web_SpectateMatch)

	WEBFRAME:AddWebCallback('set_active_loadout',				Web_SetActiveLoadout);
	WEBFRAME:AddWebCallback('get_loadouts',						Web_GetLoadouts);
	WEBFRAME:AddWebCallback('edit_loadout',						Web_EditLoadout);
	WEBFRAME:AddWebCallback('equip_module',						Web_EquipModule);

	WEBFRAME:AddWebCallback('show_friendslist',					Web_ShowFriendsList)
	WEBFRAME:AddWebCallback('_update_friends_list',				Web_UpdateFriendsList) --does nothing
	
	WEBFRAME:AddWebCallback('sell_item',						Web_SellItem);
	WEBFRAME:AddWebCallback('sell_resource_stack',				Web_SellResourceStack);

	-- ARES-35 lab (Round 54): report-a-problem callback + optional hotkey (never raises)
	LabReport_Init();
	CI_OnComponentLoad();

	local pct, completed, total = Game.GetLoadingProgress();
	local zoneId = Game.GetZoneId()
	g_EnterWorld = (pct < 1 and tonumber(zoneId) == 448)
end

function OnPlayerReady()
	g_WebPageReady = false;
	-- expose character info to the web
	c_PlayerName = Player.GetInfo()
	c_PlayerId = Player.GetTargetId()
	WEBFRAME:AddWebValue('character_name', c_PlayerName)
	WEBFRAME:AddWebValue('character_id', c_PlayerId)
	-- Preservation inventory bridge: the fifth result is the HTTP inventory owner,
	-- distinct from the first result (name) and GetTargetId's world entity.
	local _, _, _, _, inventory_owner_id = Player.GetInfo()
	WEBFRAME:AddWebValue('inventory_owner_id', tostring(inventory_owner_id))
	-- load the page
	WEBFRAME:SetUrlFilters("*");
	if g_EnterWorld then
		g_CurrentHost = HOST;
		g_CurrentUrl = HOST.."/dashboard";
		WEBFRAME:LoadUrl(HOST.."/dashboard");
	else
		log("priming web page");
		WEBFRAME:LoadUrl("about:blank");
	end
	g_CurrentHost = nil;
	g_CurrentAjaxMode = false;
	g_CurrentPanel = nil;
	g_CurrentUrl = nil;
	g_CurrentObject = nil;
	CI_OnPlayerReady();
end

function OnHudShow(args)
	g_HudActive = false;
	local reasons_to_hide = args.requests;
	if (reasons_to_hide > 0) then
		if (args.downed) then reasons_to_hide = reasons_to_hide-1 end
		if (args.sinvironment) then reasons_to_hide = reasons_to_hide-1 end
		if (args.dashboard) then reasons_to_hide = reasons_to_hide-1 end
		if (args.web) then reasons_to_hide = reasons_to_hide-1 end
		g_HudActive = (reasons_to_hide > 0);
	end
	UpdateVisibility(args.dur);
end

function OnExitZone()
	CI_Hide();
	Web_HidePanel()
end

function OnScreenshot(args)
	if args.success then
		g_ScreenShotData = args.image
	else
		g_ScreenShotData = false
	end

	WEBFRAME:AddWebValue('screenshot_data', g_ScreenShotData)
	-- ARES-35 lab (Round 54): phase 2 of the report flow (opens the form once the clean screenshot is in)
	LabReport_Phase2(args.success == true);
end

function OnStreamProgress()
	local pct, completed, total = Game.GetLoadingProgress();
	--This is very hacky
	if pct == 1 and not Game.GetPvPMatchId() then
		-- requeue for pvp
		if( g_RequeueArgs  ) then
			g_AutoRequeueMode = true
			Web_QueueMatchmakerToggle(g_RequeueArgs)
		end
		
		-- On enter world
		if( g_EnterWorld ) then
			if( g_ShowDashboard ) then
				DisplayFirstTimeDashboard();
			else
				g_ShowDashboard = true;
			end
		end
	end
end

function OnMessage( args )
	if( args.type == "leaderboards_pvp" )then	
		Web_ShowPanel( {panel = "leaderboards_pvp"} );
	elseif( args.type == "dashboard" )then	
		Web_ShowPanel( {panel = "dashboard"} );
	elseif( args.type =="support_portal" )then
		WEBFRAME:CallWebFunc('open_support_portal');
	elseif( args.type == "video" )then
		Web_ShowPanel( {panel = "video", video_id = args.data} );
	elseif( args.type == "close" or (args.type == "default" and args.data == "close") )then
		-- Original Sinvironment sends (default, close) when taking input.
		Web_HidePanel();
	end
end

function OnNavigationStarted(args)
	if (args and (args.status < 200 or args.status >= 400)) then
		warn("WebUI Load Failure: "..args.status.." "..args.url)
		Web_HidePanel()
		Web_ClientNotify({text = "S.I.N Connection Failure"})
	end
end

function OnNavigationFinished()
	g_WebPageReady = true;
	-- The initial Show event can precede document/bridge readiness. Deliver
	-- the selected panel only after navigation, so its first read is not lost.
	if g_CurrentPanel and WEBFRAME:IsVisible() then
		WEBFRAME:CallWebFunc('PanelManager_show_panel', {name=g_CurrentPanel});
	end
	if( g_ShowDashboard ) then
		DisplayFirstTimeDashboard();
	elseif( g_EnterWorld )then
		g_ShowDashboard = true;
	end
end

function OnWebUiToggle(args)
	args = args or {};
	if (args.panel == "inventory" and not args.stock_web) then
		CI_Toggle(args);
		return;
	end
	if (args.show == nil) then
		args.show = not WEBFRAME:IsVisible();
		if (not args.show) then
			-- The web frame is visible. 
			-- If we're trying to toggle the current panel, then close. Otherwise, we are opening a different panel
			args.show = not (args.panel == g_CurrentPanel)
		end
	end

	if (not args.show) then
		Web_HidePanel()
	elseif (args.panel) then
		Web_ShowPanel(args)
	end
end

function OnOpen()
	-- enter mouse mode
	Component.SetInputMode("cursor");
	if g_WebPageReady then WEBFRAME:CallWebFunc('window_visible',true) end
	WEBFRAME:SetFocus();
	
	if (g_BlurBackground) then
		Component.GenerateEvent("MY_HIDE_HUD_REQUEST", {reason="web", hide=true});
		System.BlurMainScene(true);
		g_BlurredBackground = true;
	end
end

function OnClose()
	Component.SetInputMode(nil);
	if (g_BlurredBackground) then
		Component.GenerateEvent("MY_HIDE_HUD_REQUEST", {reason="web", hide=false});
		System.BlurMainScene(false);
		g_BlurredBackground = false;
	end
end

function OnEscape()
	Web_HidePanel();
end

-- ------------------------------------------
-- GENERAL FUNCTIONS
-- ------------------------------------------
function Web_ShowPanel(args)
	-- Keep the recovered inventory bridge, but route the retired web loadout
	-- entry to the original native garage. This grants no equipment or XP.
	if (args.panel == "loadouts") then
		Component.PostMessage("Sinvironment:main", "activate", "battleframegarage");
		return;
	end
	-- args.object_id contains the U64 GUID that should be sent to System.PlaySoundOnActor("<sound>", args.object_id)
	if args.stock_web then
		g_HudActive = false;
	end
	if g_HudActive and args.panel ~= "leaderboards_pvp" then
		return nil
	end
	local host = HOST
	local url
	local ajax_mode = false
	local panel = args.panel
	local panel_options = {name = panel}
	local force_reload = false
	local sound
	local object

	-- Hide all panels if we are in ajax_mode
	g_TypeTargetDefault = false
	g_BlurBackground = false
	WEBFRAME:SetDims( "center-x:50%; center-y:50%; width:100%; height:100%;" )
	if g_WebPageReady then
		WEBFRAME:CallWebFunc('PanelManager_hide_panels')
	end

	if( panel ~= "dashboard")then
		HideEscapeMenu();
		Web_HidePaperdoll()
	end
	
	if panel == "dashboard" then
		-- This replacement dashboard and inventory share a document. Avoid
		-- tearing down Awesomium while changing panels in the same web frame.
		url = HOST..'/#dashboard'
		sound = "Play_State_Interact"
		ajax_mode = true
		WEBFRAME:SetDims("center-x:50%; width:100%; center-y:50%; height:100%-100")
	elseif panel == "armies" then
		url = HOST.."/armies"
		sound = "Play_State_Interact"
		ajax_mode = false
	elseif panel == "inventory" then
		url = HOST.."/#inventory"
		sound = "Play_State_Interact"
		ajax_mode = true
	elseif panel == "vendors" then
		if( not args.vendor_id ) then
			warn("Missing Vendor ID.\n".. tostring(args))
			return;
		end
		url = HOST.."/#vendors/"..args.vendor_id
		panel_options = {name = panel, options = {vendor_id = args.vendor_id}}
		sound = "Play_State_Interact"
		ajax_mode = true
		if (args.object_id) then
			object = args.object_id
		end
	elseif panel == "matchmaker" then
		url = HOST.."/#matchmaker"
		sound = "Play_State_Interact"
		ajax_mode = true
	elseif panel == "matches" then
		url = HOST.."/#matchmaker/watch_replays"
		panel_options = {name = "matchmaker", options = {show_match_replay_panel = true}}
		sound = "Play_State_Interact"
		ajax_mode = true
	elseif panel == "matchmaker_pve" then
		url = HOST.."/#zone_setting"
		sound = "Play_State_Interact"
		ajax_mode = true
	elseif panel == "billing" then
		url = HOST.."/#billing"
		sound = "Play_State_Interact"
		ajax_mode = true
	elseif panel == "marketplace" then
		if (args.query) then
			url = MARKET_HOST .. "/#/buy?query=" .. url_encode(args.query)
		else
			url = MARKET_HOST
		end
		sound = "Play_State_Interact"
		ajax_mode = false
		g_TypeTargetDefault = true
		g_BlurBackground = true
	elseif panel == "leaderboards_pvp" then
		url = HOST.."/leaderboards/pvp"
		sound = "Play_State_Interact"
		ajax_mode = false
		WEBFRAME:SetDims( "left:5%; right:95%; top:0; bottom:100%-160" )
	elseif panel == "support" then
		-- ARES-35 lab (Round 54): two phases. Phase 1 (no args.lab_ready): hide everything, take the screenshot after
		-- LAB_SHOT_DELAY and return; OnScreenshot re-enters with lab_ready=true (phase 2) and the page is shown. The
		-- "/bug <text>" argument (args.text) reaches the page as the web value lab_report_text.
		if LabReport_Phase1(args) then
			return nil
		end
		url = HOST.."/#support"
		g_TypeTargetDefault = true
		sound = "Play_State_Interact"
		ajax_mode = true
	elseif panel == "video" then
		if( not args.video_id ) then
			warn("Missing Video ID.\n".. tostring(args))
			return;
		end
		if(args.video_id == "crafting")then
			url = HOST.."/videos/tutorial_manufacturing?controls=true"
		elseif(args.video_id == "garage")then
			url = HOST.."/videos/tutorial_battleframes?controls=true"
		elseif(args.video_id == "tutorial" or args.video_id == 1)then
			url = HOST.."/videos/tutorial_getting_started?controls=true"
		end
		ajax_mode = false
		if (args.object_id) then
			object = args.object_id
		end
	else	
		error("Unsupported Panel: "..tostring(panel))
	end

	if url then
		CI_Hide(true);
		System.PlaySound("Play_SFX_WebUI_Open")
		if g_CurrentUrl == url and force_reload == false then
			if g_WebPageReady then WEBFRAME:CallWebFunc('PanelManager_show_panel',panel_options) end
		else
			if g_WebPageReady and host == g_CurrentHost and g_CurrentAjaxMode == true and ajax_mode == true and force_reload == false and panel_options ~= nil then
				WEBFRAME:CallWebFunc('PanelManager_show_panel',panel_options)
			else
				g_WebPageReady = false;
				WEBFRAME:LoadUrl(url)
			end
			if sound then
				System.PlaySound(sound)
			end
			WEBFRAME:EnableTypeTarget(g_TypeTargetDefault)
			-- Loading a different frame will automatically refresh the inventory
			g_CacheInventoryDirty = false
			g_BagInventoryDirty = false
		end
		if (not WEBFRAME:IsVisible()) then
			Component.PostMessage("WorldMap:Main", "hide");
			Component.GenerateEvent("MY_SHOW_WEBUI", {panel=panel})
			WEBFRAME:Show();
			if (g_CacheInventoryDirty or g_BagInventoryDirty) then
				UpdateInventory();
			end
		end
		-- Set current state
		g_CurrentHost = host
		g_CurrentUrl = url
		g_CurrentPanel = panel
		g_CurrentAjaxMode = ajax_mode
		g_CurrentObject = object
	else
		Web_HidePanel()
	end
end

function Web_HidePanel()
	WEBFRAME:CallWebFunc('PanelManager_hide_panels');
	WEBFRAME:CallWebFunc('window_visible',false)
	HideEscapeMenu();
	if g_CurrentPanel == "vendors" then
		Web_PlaySoundOnActor("Play_Vox_Vendor_Generic_Farewell")

		if (ScriptedTutorial.HasFlag("listen_Vendor_Close")) then
			ScriptedTutorial.DispatchEvent("VendorClose");
		end


		g_CurrentUrl = nil
		g_CurrentObject = nil
	elseif g_CurrentPanel == "leaderboards_pvp" then
		Component.PostMessage( "EndScreen:Main", "close" );
	end
	g_CurrentPanel = nil
	System.PlaySound("Play_State_InteractNone")
	System.PlaySound("Play_SFX_WebUI_Close")
	Component.GenerateEvent("MY_HIDE_WEBUI", nil)
	Web_HidePaperdoll()
	WEBFRAME:Hide()
end

function HideEscapeMenu()
	if g_CurrentPanel == "dashboard" then
		Component.PostMessage("EscMenu:Menu", "close");
	end
end

function OnTerminalAuth(args)
	local func = c_Terminals[args.terminal_type];
	if (func ~= nil) then
		func(args);
	else
		Web_HidePanel();
	end
end

function Web_EnableTypeTarget(bool)
	if type(bool) == "boolean" then
		if bool then
			WEBFRAME:EnableTypeTarget(bool)
		else
			WEBFRAME:EnableTypeTarget(g_TypeTargetDefault)
		end
	else
		warn("EnableTypeTarget param not boolean")
	end
end

function Web_ClientNotify(args)
	if args and (args.text or args.key) then
		if not args.dur then args.dur = 3 end
		Component.GenerateEvent("MY_NOTIFY",args);
	end
end

function UpdateVisibility(dur)
	if g_HudActive and g_CurrentPanel ~= "leaderboards_pvp" then
		Web_HidePanel()
	end
end

function Web_PlaySoundOnActor(sound)
	if g_CurrentObject then
		System.PlaySoundOnActor(sound,g_CurrentObject)
	end
end

function Web_ShowPaperdoll(args)
	--[[ Usage:
		args = {
			dims = dimension string; required		-- aspect should always be 0.5
			rotation = degree number; optional		-- used to set the direction that paperdoll faces
			spin = signed number; optional			-- +/- determines direction of spin, size of number determines degreesPerSecond of spin
			emote = emote string; optional			-- emote to player when the Paperdoll gets created
		}
	--]]
	if not args.dims then
		args.dims = "center-x:50%; center-y:50%; height:100%; width:50t;"
		--return false			--can't show the paperdoll without the dims
	end
	Paperdoll.Release()
	PAPERDOLL:SetDims(args.dims)
	local bounds = PAPERDOLL:GetBounds()
	Paperdoll.Create(bounds.width, bounds.height)
	Paperdoll.ApplyPlayerCharacterInfo()
	--Paperdoll.SetPosition(0,-0.5,0)  --use to move the model further back so it is less likely to hit the edge of the field and get clipped
	if args.rotation then
		Paperdoll.SetRotation(args.rotation)
	end
	if args.spin then
		Paperdoll.SetSpin(args.spin)
	end
	if args.emote then
		Paperdoll.PlayEmote(args.emote)
	else
		Paperdoll.PlayEmote(nil)
	end
	PAPERDOLL:Show()
end

function Web_HidePaperdoll()
	if PAPERDOLL:IsVisible() then
		PAPERDOLL:Hide()
		Paperdoll.Release()
	end
end

function Web_PlayRadio(args)
	-- Starts a radio conversation
	-- eg: Web_PlayRadio( {sound_id="PROGRESSION_VO"} )
	Radio.StartRadioDialog( args.sound_id );
end

function Web_OpenExternalBrowser(args)
	System.PopUrl(args.url)
end

-- ------------------------------------------
-- STEAM FUNCTIONS
-- ------------------------------------------
function Web_SteamOpenUrl(args)
	Steam.OpenUrl(args.url)
end

-- ------------------------------------------
-- DASHBOARD FUNCTIONS
-- ------------------------------------------
function OnDashboardToggle( args )
	args.panel = "dashboard"
	OnWebUiToggle(args)
end

function DisplayFirstTimeDashboard()
	WEBFRAME:CallWebFunc('on_enter_world', {action = 'show_panel', panel = 'dashboard'})
	g_ShowDashboard = false
	g_EnterWorld = false;
end

-- ------------------------------------------
-- INVENTORY FUNCTIONS
-- ------------------------------------------
function OnInventoryToggle(args)
	args = args or {};
	args.panel = "inventory"
	OnWebUiToggle(args)
end

function OnInventoryChanged()
	g_CacheInventoryDirty = true;
	if (WEBFRAME:IsVisible()) then
		UpdateInventory();
	end
end

function UpdateInventory()
	-- see what has changed
	local cacheonly = false;
	if (not g_BagInventoryDirty) then
		if (not g_CacheInventoryDirty) then
			return; -- nothing, no update
		end
		-- just the cache
		cacheonly = true
	end

	-- call the web function
	WEBFRAME:CallWebFunc('inventory_changed', cacheonly)
	
	-- clear dirty flags
	g_BagInventoryDirty = false
	g_CacheInventoryDirty = false
end

function Web_GetItemInfo(item_types)
	local result = {};
	for i=1,#item_types do
		local type = tonumber(item_types[i])
		local info = Game.GetItemInfoByType(type)

		if (info ~= nil) then
			table.insert(result, type, info)
		end
	end
	return result;
end

function Web_GetCacheItems()
	local cache = Player.GetItems()
	return cache
end

function Web_EquipConsumable(itemTypeId)
	itemTypeId = tonumber(itemTypeId)
	local consumables = Player.GetConsumableItems()
	for i, item in ipairs(consumables) do
		if tonumber(item.itemTypeId) == itemTypeId then
			Player.SlotTech(item.itemId, item.itemTypeId)
			break
		end
	end
end

-- ------------------------------------------
-- VENDOR FUNCTIONS
-- ------------------------------------------
function OnVendorBegin(args)
	args.panel = "vendors"
	Web_ShowPanel(args)
end

function OnVendorEnd(args)
	Web_HidePanel()
end

function OnVendorToggle(args)
	args.panel = "vendors"
	OnWebUiToggle(args);
end

-- ------------------------------------------
-- PVP PAGE FUNCTIONS
-- ------------------------------------------
function OnPVPToggle(args)
	args.panel = "matchmaker";
	OnWebUiToggle(args);
	--og( "show pvp" );
	--Component.PostMessage("MatchMaker:Main", "toggle"); -- quick way
end

function OnPvPCancel( args )
	Game.QueueForPvP({}, false);
	
	-- close and reload the matchmaker webui if open
	if( g_CurrentPanel == "matchmaker" ) then 
		args.panel = "matchmaker";
		
		args.show = "false";
		OnWebUiToggle(args)
		args.show = "true";
		OnWebUiToggle(args)
	end
	
	cb_QueueErrorResponse = callback(function() 
						log("Pvp Queue TimeOut.")
						Component.GenerateEvent("MY_MATCH_QUEUE_RESPONSE", {timeout=true})
						end, nil, 5)
end

function Web_ShowLobbyScreen(args)
	Web_HidePanel()
	Component.GenerateEvent("MY_LOBBY_TOGGLE", {show=true})
end

-- ------------------------------------------
-- ARMY FUNCTIONS
-- ------------------------------------------
function OnArmyToggle(args)
	args.panel = "armies"
	OnWebUiToggle(args)
end

-- ------------------------------------------
-- RED BEAN STORE FUNCTIONS
-- ------------------------------------------
function OnRedBeanStore(args)
	args.panel = "vendors";
	args.vendor_id = 10;
	OnWebUiToggle(args)
end

-- ------------------------------------------
-- FOUNDERS STORE FUNCTIONS
-- ------------------------------------------
function OnFoundersStore(args)
	Web_OpenExternalBrowser( {url = System.GetOperatorSetting("frontend_host").."/founders"} )
end

-- ------------------------------------------
-- BROWSER FUNCTIONS
-- ------------------------------------------
function OnBrowserToggle(args)
	if args.url then
		args.panel = "browser"
		OnWebUiToggle(args)
	end
end

-- ------------------------------------------
-- SUPPORT FUNCTIONS
-- ------------------------------------------
function OnSupportToggle(args)
	args.panel = "support"
	OnWebUiToggle(args)
end

function Web_GetClientData()
	local client_data = {}
	client_data.build_number = System.GetBuildNumber();
	client_data.zone_id = Game.GetZoneId();
	client_data.zone_info = Game.GetZoneInfo(client_data.zone_id);
	client_data.player_coordinates = Game.GetMapCoordinates();
	-- ARES-35 lab (Round 54): the problem report's client block (fps, build, position, ...)
	LabReport_FillClientData(client_data);
	return client_data
end

-- ------------------------------------------
-- ARES-35 lab (Round 54): REPORT A PROBLEM
--   Escape menu "Report a problem", "/bug <text>", F8 -> clean screenshot -> the /ingame/#support form -> HUD note.
--   Round 55 live fix (2026-10-14): the 1688 UI sandbox has NO pcall/xpcall/select (calling one aborts the whole script,
--   which broke this component, the vendor panels and the Escape menu). Nothing here uses them: every optional engine
--   function is called only after checking that it exists (type(...) == "function").
-- ------------------------------------------
local function LabFn(f) return type(f) == "function" end

function LabReport_Init()
	WEBFRAME:AddWebCallback('lab_report_sent', Web_LabReportSent);
	if (LAB_REPORT_HOTKEY and type(UserKeybinds) == "table" and LabFn(UserKeybinds.Create)) then
		g_LabKeys = UserKeybinds.Create();
		if (g_LabKeys) then
			g_LabKeys:RegisterAction("lab_report", LabReport_Hotkey);
			g_LabKeys:BindKey("lab_report", LAB_REPORT_KEY);
		end
	end
end

function LabReport_Hotkey()
	-- F8: open the report; a no-op while the form is already open (never throws typed text away) or a shot is pending
	if (g_LabReportPending or (g_CurrentPanel == "support" and WEBFRAME:IsVisible())) then
		return;
	end
	OnWebUiToggle({show = true, panel = "support"});
end

function LabReport_Phase1(args)
	-- returns true when phase 1 was started (the caller returns without loading the page)
	if (args and args.lab_ready) then
		return false;
	end
	-- the "/bug <text>" prefill belongs to this invocation only (a draft typed earlier lives in the page)
	if (args and type(args.text) == "string" and args.text ~= "") then
		g_LabReportText = args.text;
	else
		g_LabReportText = nil;
	end
	if (WEBFRAME:IsVisible()) then
		Web_HidePanel();
	end
	if (g_LabShotTimeout) then
		cancel_callback(g_LabShotTimeout);
		g_LabShotTimeout = nil;
	end
	g_LabReportPending = true;
	callback(LabReport_TakeShot, nil, LAB_SHOT_DELAY);
	g_LabShotTimeout = callback(LabReport_ShotTimeout, nil, LAB_SHOT_DELAY + LAB_SHOT_TIMEOUT);
	return true;
end

function LabReport_TakeShot()
	if (not g_LabReportPending) then
		return;
	end
	System.TakeScreenshot(LAB_SHOT_WIDTH, -1);
end

function LabReport_ShotTimeout()
	g_LabShotTimeout = nil;
	if (g_LabReportPending) then
		warn("[lab-report] no ON_SCREENSHOT within "..tostring(LAB_SHOT_TIMEOUT).." s; opening the form without a picture");
		g_ScreenShotData = false;
		WEBFRAME:AddWebValue('screenshot_data', false);
		LabReport_Phase2(false);
	end
end

function LabReport_Phase2(success)
	if (not g_LabReportPending) then
		return;
	end
	g_LabReportPending = false;
	if (g_LabShotTimeout) then
		cancel_callback(g_LabShotTimeout);
		g_LabShotTimeout = nil;
	end
	WEBFRAME:AddWebValue('lab_report_text', g_LabReportText or false);
	WEBFRAME:AddWebValue('lab_client_json', LabReport_ClientJson());
	Web_ShowPanel({panel = "support", lab_ready = true});
	-- tell the page (after navigation); the page also polls Red5.screenshot_data for 3 s, so a dropped call is harmless
	callback(function()
		WEBFRAME:CallWebFunc('screenshot_ready', success == true);
	end, nil, 0.5);
end

function Web_LabReportSent(id)
	-- the page sent the report (F-0042); HUD note, forget the /bug prefill, close the panel
	g_LabReportText = nil;
	WEBFRAME:AddWebValue('lab_report_text', false);
	Web_ClientNotify({text = "Report "..tostring(id or "").." sent, thank you", dur = 5});
	Web_HidePanel();
end

function OnConnectionProblems(args)
	-- ON_CONNECTION_PROBLEMS {enable=true/false}: the event behind the pink "connection problems" HUD text
	local now = System.GetClientTime();
	if (args and args.enable) then
		if (not g_LabConnProblems.active) then
			g_LabConnProblems.count = g_LabConnProblems.count + 1;
			g_LabConnProblems.active = true;
			g_LabConnProblems.since = now;
		end
	else
		if (g_LabConnProblems.active and g_LabConnProblems.since) then
			g_LabConnProblems.last_s = System.GetElapsedTime(g_LabConnProblems.since);
		end
		g_LabConnProblems.active = false;
	end
end

function LabReport_FillClientData(d)
	-- key names follow the server's body shape (X section 6 WP1). Only engine functions that exist are called; the
	-- server adds its own view (position, subzone, mission, net) to every report, so a missing value here costs little.
	local function put(key, f)
		if (LabFn(f)) then
			local v = f();
			if (v ~= nil) then d[key] = v; end
		end
	end
	put("build", System.GetBuildNumber);
	put("build_id", System.GetBuildId);
	put("protocol", System.GetProtocolVersion);
	put("fps", System.GetCurrentFps);
	if (LabFn(System.GetFrameDuration)) then
		local fd = System.GetFrameDuration();
		if (type(fd) == "number") then d.frame_ms = fd * 1000; end
	end
	if (LabFn(System.GetSettings)) then d.quality = System.GetSettings("VideoProfile"); end
	if (LabFn(Game.GetZoneInfo) and LabFn(Game.GetZoneId)) then
		local z = Game.GetZoneInfo(Game.GetZoneId());
		if (type(z) == "table") then d.zone = z.name; end
	end
	put("pos", Player.GetPosition);
	put("cam", Game.GetCameraPos);
	put("map", Game.GetMapCoordinates);
	put("mission", Player.GetTrackedMissionId);
	put("played", Player.GetTimePlayed);
	put("unix", System.GetLocalUnixTime);
	if (LabFn(System.GetDate)) then d.date = System.GetDate("%Y-%m-%d %H:%M:%S"); end
	if (LabFn(Player.GetInfo)) then
		local name, _, _, _, id = Player.GetInfo();
		if (name ~= nil) then d.name = name; end
		if (id ~= nil) then d.char_id = tostring(id); end
	end
	d.conn_problems = {count = g_LabConnProblems.count, last_s = g_LabConnProblems.last_s, active = g_LabConnProblems.active};
end

function LabReport_ClientJson()
	-- a JSON string of Web_GetClientData() for the page (web value lab_client_json)
	local text = LabReport_ToJson(Web_GetClientData(), 0);
	if (type(text) == "string") then
		return text;
	end
	return "{}";
end

function LabReport_ToJson(v, depth)
	local t = type(v);
	if (t == "string") then
		local s = string.gsub(v, '[%c"\\]', function(c)
			if (c == '"') then return '\\"' elseif (c == '\\') then return '\\\\'
			elseif (c == '\n') then return '\\n' elseif (c == '\r') then return '\\r' elseif (c == '\t') then return '\\t'
			else return string.format('\\u%04x', string.byte(c)) end
		end);
		return '"'..s..'"';
	elseif (t == "number") then
		if (v ~= v or v == math.huge or v == -math.huge) then return "null"; end
		return string.format("%.14g", v);
	elseif (t == "boolean") then
		return tostring(v);
	elseif (t == "table" and depth < 4) then
		local n = #v;
		local parts = {};
		if (n > 0) then
			for i = 1, math.min(n, 64) do parts[#parts + 1] = LabReport_ToJson(v[i], depth + 1); end
			return "["..table.concat(parts, ",").."]";
		end
		local keys = {};
		for k, _ in pairs(v) do if (type(k) == "string") then keys[#keys + 1] = k; end end
		table.sort(keys);
		for i = 1, math.min(#keys, 64) do
			local k = keys[i];
			parts[#parts + 1] = LabReport_ToJson(k, depth + 1)..":"..LabReport_ToJson(v[k], depth + 1);
		end
		return "{"..table.concat(parts, ",").."}";
	end
	return "null";
end

-- ------------------------------------------
-- MATCHMAKER FUNCTIONS
-- ------------------------------------------
function OnMatchmakerToggle(args)
	args.panel = "matchmaker"
	OnWebUiToggle(args)
end

function Web_QueueMatchmakerToggle(args)
	local err
	
	local match;
	if (args.matchIds) then
		-- new webUI		
		match = {queue= args.queue};
		if (#args.matchIds == 1) then
			match.matchId = args.matchIds[1]
		else
			-- multi-queue
			match.matchId = args.matchIds;
		end
	else
		-- classic webUI
		match = args[1];
		if (type(match.matchId) == "table") then
			if (#match.matchId == 1) then
				match.matchId = match.matchId[1];
			else
				-- multi-queue
				match.matchId = {};	-- queue for all/random
			end
		end
	end
	err = Game.QueueForPvP(match.matchId, match.queue)
	
	if err then
		local err_flag = 1
		local message;
		if( err.value ) then
			message = Component.LookupText(err.key, err.value)
		else
			message = Component.LookupText(err.key)
		end
		if g_AutoRequeueMode then
			if err.key == "PVPQUEUE_ERROR_SQUADMATEINPVP" then
				-- retry later, when squadmate returns
				if (not cb_Requeue) then
					cb_Requeue = callback(function()
						cb_Requeue = nil
						Web_QueueMatchmakerToggle(g_RequeueArgs)
					end, nil, 10)
				end
			else
				if cb_Requeue then
					cancel_callback(cb_Requeue)
					cb_Requeue = nil
				end
				g_AutoRequeueMode = false
				g_RequeueArgs = nil
				Web_ClientNotify({text=message})
			end
		else
			-- notify web that we have unqueued due to error
			WEBFRAME:CallWebFunc('matchmaker_queue_pvp', {errors=err_flag, message=message} )
		end
	else
		if cb_Requeue then
			cancel_callback(cb_Requeue)
			cb_Requeue = nil
		end
		if g_AutoRequeue and args.matchIds[1] ~= 841 then
			g_RequeueArgs = args
		end
		g_AutoRequeueMode = false
	end
end

function Web_GetPvPQueue()
	local queueList
	queueList = Game.GetPvPQueue()
	WEBFRAME:CallWebFunc('matchmaker_get_pvp_queue', queueList) 
end

function Web_RequeueToggle(bool)
	g_AutoRequeue = bool
	if not g_AutoRequeue then
		g_RequeueArgs = nil
	end
end

function Web_RequeueStatus()
	WEBFRAME:CallWebFunc('matchmaker_auto_queue_status', g_AutoRequeue)
end

function OnMatchQueueResponse(args)
--[[wip
	local queue = Game.GetPvPQueue()
	local data = {}
	if (queue and queue.matchId) then
		data.matchId = queue.matchId
		data.timestamp = 1324438354
		WEBFRAME:CallWebFunc('matchmaker_startTimer',tostring(data))
	else
--		WEBFRAME:CallWebFunc('matchmaker_startTimer',true)
	end
	--]]
	
	if( cb_QueueErrorResponse ) then
		cancel_callback(cb_QueueErrorResponse);
		cb_QueueErrorResponse = nil;
	end
end

function OnPvpQueueFailure(args)
	WEBFRAME:CallWebFunc('matchmaker_failure',args)
end

function OnMyMessageHandler( args )
	if( args.action == "auto_requeue" ) then
		g_AutoRequeue = args.value;
		--og( tostring(g_AutoRequeue ) )
	end
end

function MatchList_Toggle( args )
	args.panel = "watchlist"
	OnWebUiToggle(args)
end

function Web_SpectateMatch( args )
	System.PlaySound('Play_State_InteractNone');
	Playback.StartGamePlayback( tostring(args.match_id) );
end

-- ------------------------------------------
-- MARKETPLACE FUNCTIONS
-- ------------------------------------------

local g_webMarketRefs = {};

function Web_SellItem(reference_id, item_sdb_id, item_guid, sell_price)
	assert(reference_id ~= nil);
	local internal_reference = Market.SellItem(item_sdb_id, item_guid, sell_price)
	if (internal_reference) then
		g_webMarketRefs[internal_reference] = reference_id;
	else
		WEBFRAME:CallWebFunc('market_failure', reference_id, 'ERR_CLIENT_ERROR');
	end
end

function Web_SellResourceStack(reference_id, item_sdb_id, resource_type, quantity, sell_price)
	assert(reference_id ~= nil);
	local internal_reference = Market.SellResourceStack(item_sdb_id, resource_type, quantity, sell_price)
	if (internal_reference) then
		g_webMarketRefs[internal_reference] = reference_id;
	else
		WEBFRAME:CallWebFunc('market_failure', reference_id, 'ERR_CLIENT_ERROR');
	end
end

function OnMarketListingComplete(args)
	local reference_id = g_webMarketRefs[args.reference];
	if (reference_id ~= nil) then
		-- this is one of ours (not from another component)
		g_webMarketRefs[args.reference] = nil;
		if (args.success) then
			WEBFRAME:CallWebFunc('market_success', reference_id, args.listing_id);
		else
			WEBFRAME:CallWebFunc('market_failure', reference_id, args.error_code);
		end
	end
end		

function OnMarketSearch(args)
	OnWebUiToggle({ panel = "marketplace", query = args.query })
end

-- ------------------------------------------
-- LEADERBOARDS FUNCTIONS
-- ------------------------------------------
function OnLeaderboardsPvPToggle(args)
	args.panel = "leaderboards_pvp"
	OnWebUiToggle(args)
end

-- ------------------------------------------
-- LOADOUT EDITOR FUNCTIONS
-- ------------------------------------------
function OnLoadoutsToggle(args)
	Component.PostMessage("Sinvironment:main", "activate", "battleframegarage");
end

function Web_SetActiveLoadout(loadout_id, terminal_guid)
	Player.EquipLoadout(loadout_id, terminal_guid);
end

function Web_GetLoadouts()
	local ldts = Player.GetLoadoutList();
	local ret = {};
	for i=1,#ldts do
		local loadout = ldts[i];
		if not loadout.is_default then
			local tbl = { id=tostring(loadout.id), name=loadout.name, level=loadout.level, quality=loadout.quality, archtype=loadout.archtype, items={} };
			tbl.items.battleframe = { item_id=loadout.items.chassis, item_type=loadout.item_types.chassis, modules=loadout.modules.chassis };
			tbl.items.backpack = { item_id=loadout.items.backpack, item_type=loadout.item_types.backpack, modules=loadout.modules.backpack };
			tbl.items.weapon1 = { item_id=loadout.items.primary_weapon, item_type=loadout.item_types.primary_weapon, modules=loadout.modules.primary_weapon };
			tbl.items.weapon2 = { item_id=loadout.items.secondary_weapon, item_type=loadout.item_types.secondary_weapon, modules=loadout.modules.secondary_weapon };
			ret[tbl.id] = tbl;
		end
	end
	--log("Web Loadouts: "..tostring(ret));
	local active = tostring(Player.GetCurrentLoadoutId());
	return active, ret;
end

function Web_EditLoadout(loadout)
	local items = {};
	items.chassis = loadout.items.battleframe.item_id;
	items.backpack = loadout.items.backpack.item_id;
	items.primary_weapon = loadout.items.weapon1.item_id;
	items.secondary_weapon = loadout.items.weapon2.item_id;
	local item_types = {};
	item_types.chassis = loadout.items.battleframe.item_type;
	item_types.backpack = loadout.items.backpack.item_type;
	item_types.primary_weapon = loadout.items.weapon1.item_type;
	item_types.secondary_weapon = loadout.items.weapon2.item_type;
	local err = Player.EditLoadout(loadout.id, items, item_types, loadout.name);
	if (err) then
		warn("Loadouts Error: "..err);
		return false, err;
	end
	return true;
end

function Web_EquipModule(loadout_id, parent_item_id, module_id, module_item_type, slot)
	local err = Player.SlotModule(loadout_id, parent_item_id, module_id, module_item_type, slot);
	if (err) then
		warn("Module Error: "..err);
		return false, err;
	end
	return true;
end

function OnLoadoutsChanged()
	WEBFRAME:CallWebFunc('loadouts_changed')
end

-- ------------------------------------------
-- FRIENDSLIST FUNCTIONS
-- ------------------------------------------
function Web_ShowFriendsList(args)
	Component.GenerateEvent("MY_FRIENDS_LIST_HANDLER", {action="show", panel="friend_list"});
end

function Web_UpdateFriendsList(args)
	-- Update friends list
end
