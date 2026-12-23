
--
-- XP Bar
--   by: John Su
--

require "math";
require "string";
require "table";

-- CONSTANTS

local FRAME				= Component.GetFrame("Main");

local COMBAT_LEFT		= FRAME:GetChild("left");
local COMBAT_CENTER		= FRAME:GetChild("center");
local COMBAT_RIGHT		= FRAME:GetChild("right");

local ARC_TOP			= Component.GetWidget("arcTop");
local ARC_BOTTOM		= Component.GetWidget("arcBottom");
local STATUS_BRANCH		= Component.GetWidget("status_branch");
local BUFF_BRANCH		= Component.GetWidget("buff_branch");

local BUFF_GROUP		= Component.GetWidget("buffGroup");
local BUFF_STATUS		= Component.GetWidget("buffStatus");
local BUFFERS			= Component.GetWidget("buffers");
local BUFF_COMBO		= Component.GetWidget("buffCombo");
local BUFF_ICON			= Component.GetWidget("buffIcon");

local HP_COUNTER		= Component.GetWidget("HP_Counter");
local HP_PCT		= Component.GetWidget("HP_PCT");
--local HP_ALT_COUNTER	= Component.GetWidget("HP_AltCounter");

local COMBAT_FRAME_DIMS	= FRAME:GetDims();

local CLEAR_COMBO_DELAY	= 3;

-- VARIABLES
local g_name
local vitals = {};
local d_buffers = {};
local g_healCombo;
local g_hudShow = true;
local cb_ClearCombo;
local g_hpPCT = false

local g_spectating = false;

local cb_SpectatorHealthUpdate = nil;

-- EVENTS
function OnHudShow(args)
	g_hudShow = args.show;
	if (not g_hudShow) then
		if (args.reticle_scope) then
			args.requests = args.requests-1;
		end
		g_hudShow = (args.requests == 0);
	end
	ShowUbar(g_hudShow, args.dur);
end

function OnVehicleModeShow(args)
	if args.show == nil then
		FRAME:Show(not FRAME:IsVisible())
	else
		FRAME:Show(not args.show)
	end
	ABP_AfterVehicleMode(args);
end

function OnSpectatorMode(args)
	if (args.spectating ~= g_spectating) then
		g_spectating = args.spectating;
			if( not g_spectating )then
		if( cb_SpectatorHealthUpdate ) then 
			cancel_callback(cb_SpectatorHealthUpdate);
			cb_SpectatorHealthUpdate = nil;
		end
			ShowUbar(g_hudShow);
		else
			ShowUbar(false);
		end
	end	
end

function OnSpectatePlayer( args )
	if( Player.IsSpectating() ) then
		if( args.entityId )then
			if( not cb_SpectatorHealthUpdate ) then 
				OnSpectatorUpdate();
			else
				execute_callback(cb_SpectatorHealthUpdate);
			end
			ShowUbar(g_hudShow);
		elseif( args.entityId  == nil ) then	
			if( cb_SpectatorHealthUpdate ) then 
				cancel_callback(cb_SpectatorHealthUpdate);
				cb_SpectatorHealthUpdate = nil;
			end
			ShowUbar(false);
		end
	end
end

function OnComponentLoad(args)
	ClearCombo();
end

function OnPlayerReady()
	g_name = Player.GetInfo()
	OnVitalsChanged();
end

function OnMessage(args)
	if (args.type == "resize_abilities") then
		local center_width = tonumber(args.data);
		local dur = 0.4;
		COMBAT_CENTER:MoveTo("center-x:50%; width:"..center_width, dur);
		COMBAT_LEFT:MoveTo("width:_; right:50%-"..(center_width/2), dur);
		COMBAT_RIGHT:MoveTo("width:_; left:50%+"..(center_width/2), dur);
	elseif (args.type == "HEALTH_PCT") then
		g_hpPCT = (args.data == true or args.data == "true");
		HP_PCT:Show(g_hpPCT)
		if g_name then OnVitalsChanged() end
	end
end

function OnVitalsChanged()
	vitals = Player.GetLifeInfo();
	local pct = 0
	if vitals.MaxHealth ~= 0 then
		pct = vitals.Health / vitals.MaxHealth;
	end
	local color = math.min(1, pct)
	color = {r=1, g=color, b=color};
	HP_COUNTER:SetTextColor(color);
	if g_hpPCT then
		HP_COUNTER:SetText(math.ceil(pct*100));
	else
		HP_COUNTER:SetText(vitals.Health);
	end
end

function OnSpectatorUpdate()
	cb_SpectatorHealthUpdate = nil;
	OnVitalsChanged();
	cb_SpectatorHealthUpdate = callback(OnSpectatorUpdate, 0, 0.25);
end

function OnTookHit(args)
	local healing = -args.damage;
	if (healing > 0 and vitals.Health ~= vitals.MaxHealth) then
		-- give credit to healer
		if (args.sourceId) then
			local bufferInfo = Game.GetTargetInfo(args.sourceId);
			if (bufferInfo and bufferInfo.name) then
				if (bufferInfo.name == g_name) then
					if (healing <= vitals.MaxHealth*.10) then
						-- if self heal, only combo for heals greater than 10%
						return;
					end
				else
					-- don't display yourself as a buffer
					local buffEntry = nil;
					for i = 1, #d_buffers do
						if (d_buffers[i].name == bufferInfo.name) then
							buffEntry = d_buffers[i];
						end
					end
					if (not buffEntry) then
						buffEntry = bufferInfo;
						buffEntry.healing = 0;
						d_buffers[#d_buffers+1] = buffEntry;
					end
					buffEntry.healing = buffEntry.healing + healing;
					buffEntry.lastActive = System.GetClientTime();
				end
			end
		elseif (healing <= vitals.MaxHealth*.10) then
			-- ignore regeneration
			return;
		end
		
		local curVitals = Player.GetLifeInfo();
		
		-- update status
		local buffStatus = "";
		if (args.type == "health_buff") then
			buffStatus = string.upper(Component.LookupText("being_overhealed"));
		else
			buffStatus = string.upper(Component.LookupText("being_healed"));
		end
		if (BUFF_STATUS:GetText() ~= buffStatus) then
			BUFF_STATUS:ParamTo("alpha", 0.0, CLEAR_COMBO_DELAY, CLEAR_COMBO_DELAY);
			BUFF_STATUS:SetText(buffStatus);
			local width = math.ceil(BUFF_STATUS:GetTextDims(buffStatus, false).width);
			BUFF_STATUS:SetDims("right:100%; width:0");
			BUFF_STATUS:MoveTo("right:100%; width:"..width, 0.4, 0, "linear");
		end
		BUFF_STATUS:SetParam("alpha", 1.0);
		STATUS_BRANCH:SetParam("alpha", 1.0);
		STATUS_BRANCH:ParamTo("alpha", 0.0, CLEAR_COMBO_DELAY, CLEAR_COMBO_DELAY);
		ARC_BOTTOM:SetMaskDims("top:30%; bottom:100%", 1.5);
		ARC_BOTTOM:MaskMoveTo("top:20%; bottom:100%", CLEAR_COMBO_DELAY, CLEAR_COMBO_DELAY);
		
		-- update buff list
		local buffList = "";
		local n = #d_buffers;
		for i = 0, n-1 do
			local j = n-i;
			if (System.GetElapsedTime(d_buffers[j].lastActive) >= CLEAR_COMBO_DELAY) then
				table.remove(d_buffers, j);
			else
				buffList = buffList.."\n"..d_buffers[j].name;
			end
		end
		BUFFERS:SetText(buffList);
		
		-- add to healing combo
		g_healCombo = g_healCombo + healing;
		if (cb_ClearCombo) then
			cancel_callback(cb_ClearCombo);
			cb_ClearCombo = nil;
		end
		BUFF_COMBO:SetText(math.ceil(g_healCombo));
		
		BUFF_GROUP:ParamTo("alpha", 1.0, 0.4);
		BUFF_BRANCH:ParamTo("alpha", 1.0, 0.4);
		ARC_TOP:MaskMoveTo("left:50%; right:100%", 0.4);
		cb_ClearCombo = callback(ClearCombo, 0, CLEAR_COMBO_DELAY);
	end
end

-- FUNCTIONS
function ClearCombo()
	cb_ClearCombo = nil;
	g_healCombo = 0;
	d_buffers = {};
	
	BUFF_GROUP:ParamTo("alpha", 0.0, 1.5);
	BUFF_BRANCH:ParamTo("alpha", 0.0, 1.5);
	ARC_TOP:MaskMoveTo("left:0; right:100%", 1.5);
end

function ShowUbar(show, dur)
	dur = dur or 0.4;
	if (show) then
		FRAME:MoveTo(COMBAT_FRAME_DIMS, dur);
		FRAME:ParamTo("alpha", 1.0, dur);
	else
		FRAME:ParamTo("alpha", 0.0, dur);
		FRAME:MoveTo("top:100%+30; height:_", dur);
	end
end

-- ------------------------------------------
-- ACTION BAR PREVIEW (core edit)
-- Lets you look at the stock action bar pieces for other modes while on foot.
-- /abpreview            toggle Show All
-- /abpreview all|off    show all / turn preview off
-- /abpreview vehicle    toggle the Vehicle dashboard preview
-- /abpreview turret     toggle the Turret reticle preview
-- /abpreview foot       toggle keeping the foot bottom bar (UBar) visible
-- Interface Options > Action Bar Preview has the same checkboxes.
-- Always starts OFF after login or /reloadui.
-- ------------------------------------------
require "lib/lib_InterfaceOptions";
require "lib/lib_Slash";

local ABP_STATUS_FRAME	= Component.GetFrame("ABPreviewStatusFrame");
local ABP_STATUS		= Component.GetWidget("ABPreviewStatus");

local g_abp = {all=false, foot=false, vehicle=false, turret=false};
local g_abpReady = false;		-- true after Interface Options finished loading
local g_abpFootForced = false;	-- true while WE re-showed the foot bar for the preview
local g_abpFootWasVisible = true;

local function ABP_FootWanted()
	return g_abp.all or g_abp.foot;
end

local function ABP_AnyOn()
	return g_abp.all or g_abp.foot or g_abp.vehicle or g_abp.turret;
end

local function ABP_ApplyFoot()
	if (ABP_FootWanted()) then
		if (not g_abpFootForced and not FRAME:IsVisible()) then
			g_abpFootForced = true;
			g_abpFootWasVisible = false;
			FRAME:Show(true);
		end
	elseif (g_abpFootForced) then
		g_abpFootForced = false;
		FRAME:Show(g_abpFootWasVisible);
	end
end

local function ABP_Apply()
	local veh = g_abp.all or g_abp.vehicle;
	local tur = g_abp.all or g_abp.turret;
	ABP_ApplyFoot();
	Component.GenerateEvent("MY_ABPREVIEW", {vehicle=veh, turret=tur});
	if (ABP_STATUS_FRAME ~= nil and ABP_STATUS ~= nil) then
		if (ABP_AnyOn()) then
			local footTxt = "shown";
			if (not FRAME:IsVisible()) then footTxt = "hidden" end
			local vehTxt = "off";
			if (veh) then vehTxt = "on" end
			local turTxt = "off";
			if (tur) then turTxt = "on" end
			ABP_STATUS:SetText("ACTION BAR PREVIEW   |   Foot bar: "..footTxt.."   Vehicle: "..vehTxt.."   Turret: "..turTxt.."   |   /abpreview off to close");
			ABP_STATUS_FRAME:Show(true);
		else
			ABP_STATUS_FRAME:Show(false);
		end
	end
end

local function ABP_AllOff()
	g_abp.all = false;
	g_abp.foot = false;
	g_abp.vehicle = false;
	g_abp.turret = false;
end

function OnABPreviewFoot(args)
	-- keep the foot bar up while the preview asks for it, even if something hides it
	if (ABP_FootWanted() and g_abpFootForced and not FRAME:IsVisible()) then
		FRAME:Show(true);
	end
end

function ABP_OnOption(id, val)
	if (id == "__LOADED") then
		-- preview never comes back on by itself after login or /reloadui
		g_abpReady = true;
		ABP_AllOff();
		ABP_Apply();
		return;
	end
	if (not g_abpReady) then
		return;
	end
	if (id == "ABP_ALL") then
		g_abp.all = (val == true);
	elseif (id == "ABP_FOOT") then
		g_abp.foot = (val == true);
	elseif (id == "ABP_VEHICLE") then
		g_abp.vehicle = (val == true);
	elseif (id == "ABP_TURRET") then
		g_abp.turret = (val == true);
	else
		return;
	end
	ABP_Apply();
end

function ABP_OnSlash(arg)
	local cmd = "";
	if (arg ~= nil and arg[1] ~= nil) then
		cmd = string.lower(tostring(arg[1]));
	end
	if (cmd == "") then
		g_abp.all = not g_abp.all;
	elseif (cmd == "all" or cmd == "on") then
		g_abp.all = true;
	elseif (cmd == "off") then
		ABP_AllOff();
	elseif (cmd == "vehicle") then
		g_abp.vehicle = not g_abp.vehicle;
	elseif (cmd == "turret") then
		g_abp.turret = not g_abp.turret;
	elseif (cmd == "foot") then
		g_abp.foot = not g_abp.foot;
	end
	g_abpReady = true;
	ABP_Apply();
end

InterfaceOptions.NotifyOnLoaded(true);
InterfaceOptions.SetCallbackFunc(ABP_OnOption, "Action Bar Preview");
InterfaceOptions.AddCheckBox({id="ABP_ALL", label="Show All Action Bar Modes", default=false, tooltip="Shows the foot bottom bar, the Vehicle dashboard and the Turret reticle together, even while on foot."});
InterfaceOptions.AddCheckBox({id="ABP_FOOT", label="Show Foot Bottom Bar (keep visible)", default=false, tooltip="Keeps the stock bottom bar (health, abilities, ammo) visible even when something hides it."});
InterfaceOptions.AddCheckBox({id="ABP_VEHICLE", label="Show Vehicle Dashboard", default=false, tooltip="Shows the stock ground vehicle dashboard (health, speed, gear, RPM). Sample numbers are used while on foot."});
InterfaceOptions.AddCheckBox({id="ABP_TURRET", label="Show Turret Reticle", default=false, tooltip="Shows the stock manned turret reticle overlay with its exit prompt."});

LIB_SLASH.BindCallback({slash_list="abpreview", description="Action Bar preview: /abpreview [all|off|foot|vehicle|turret]", func=ABP_OnSlash});


-- Action Bar Preview: remember what hid/showed the foot bar, and keep it up while previewing
function ABP_AfterVehicleMode(args)
	if (ABP_FootWanted()) then
		if (not FRAME:IsVisible()) then
			if (not g_abpFootForced) then
				g_abpFootForced = true;
				g_abpFootWasVisible = false;
			end
			FRAME:Show(true);
		end
	elseif (args ~= nil and args.show ~= nil) then
		g_abpFootWasVisible = not args.show;
	end
end
