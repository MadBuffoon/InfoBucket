
-- ------------------------------------------
-- Vehicle
--   by: Brian Blose
-- ------------------------------------------
require "string"
require "math"

-- ------------------------------------------
-- CONSTANTS
-- ------------------------------------------
local FRAME		= Component.GetFrame("Main")
local HEALTH	= Component.GetWidget("Health")
local SPEEDTYPE = Component.GetWidget("SpeedType")
local SPEED		= Component.GetWidget("Speed")
local GEAR		= Component.GetWidget("Gear")
local RPM_BAR	= Component.GetWidget("rpm_bar")

-- ------------------------------------------
-- VARIABLES
-- ------------------------------------------
local g_showHUD = true
local g_inVehicle = false
local g_driver = false
local g_isGV = false
local g_attachmentId

local g_speedType = "kmph"

-- Action Bar Preview (core edit)
local g_abpVehicle = false
local g_abpHaveData = false

-- ------------------------------------------
-- EVENT FUNCTIONS
-- ------------------------------------------
function OnComponentLoad()
	SPEEDTYPE:SetTextKey(g_speedType)
end

function OnPlayerReady()
	OnSeatChanged()
end

function OnHUDShow(args)
	g_showHUD = args.show
	UpdateFrame()
end

function OnSeatChanged(args)
	local attachmentId = Player.GetAttachmentId()
	if not isequal(g_attachmentId, attachmentId) then
		--og(tostring(attachmentId).." vs "..tostring(g_attachmentId))
		if (g_attachmentId) then
			Component.GenerateEvent("MY_HIDE_ENTITY_PLATE", {entityId=g_attachmentId, hide=false});
		end
		g_attachmentId = attachmentId
		if (g_attachmentId) then
			Component.GenerateEvent("MY_HIDE_ENTITY_PLATE", {entityId=g_attachmentId, hide=true});
		end
	end
	g_isGV = false
	if g_attachmentId then
		local entityInfo = Game.GetTargetInfo(g_attachmentId)
		if entityInfo and entityInfo.vehicleTypeId then
			local vehicleInfo = Vehicle.GetVehicleInfo(entityInfo.vehicleTypeId)
			if vehicleInfo and vehicleInfo.class then
				g_isGV = (isequal(vehicleInfo.class, "LGV") or isequal(vehicleInfo.class, "HGV"))
			end
		end
	end
	
	local seat = Player.GetSeat()
	g_driver = isequal(seat, "VEHICLE_DRIVER")
	
	if Player.IsInVehicle() then
		OnEnterVehicle()
	end
end

function OnEnterVehicle()
	g_inVehicle = true
	UpdateFrame()
	OnVitalsChanged()
end

function OnExitVehicle()
	g_inVehicle = false
	UpdateFrame()
end

function OnVitalsChanged()
	local vitals = Vehicle.GetVitals()
	HEALTH:SetText(vitals.Health)
	local color = math.min(1, vitals.Health/vitals.MaxHealth)
	color = {r=1, g=color, b=color};
	HEALTH:SetTextColor(color);
end

function OnUpdate(args)
	g_abpHaveData = true;
	-- args = {rpm, rpm_min, rpm_max, mph, gear, gear_count, reversing}
	local speed = math.floor(args[g_speedType])
	local dur = 0.2
	SPEED:SetText(speed)
	RPM_BAR:MaskMoveTo("left:0; width:"..(100 * (args.rpm-args.rpm_min) / (args.rpm_max-args.rpm_min)).."%", dur, 0, "ease-in")
	if args.reversing then
		GEAR:SetTextKey("REVERSE_GEAR_LETTER")
	else
		GEAR:SetText(args.gear)
	end
end

-- ------------------------------------------
-- FUNCTIONS
-- ------------------------------------------
function UpdateFrame()
	if (g_abpVehicle) then
		FRAME:Show(true);
		ABP_FillSample();
	else
		FRAME:Show(g_showHUD and g_inVehicle and g_driver and g_isGV)
	end
	Component.GenerateEvent("MY_VEHICLE_MODE_SHOW", {show=(g_inVehicle--[[ and g_driver and g_isGV--]])});
end

function RequestHideHUD(bool, dur)
	if not dur then dur = 0.4 end
	Component.GenerateEvent("MY_HIDE_HUD_REQUEST", {reason="seat", hide=bool, dur=dur})
end

-- ------------------------------------------
-- ACTION BAR PREVIEW (core edit)
-- UBar sends MY_ABPREVIEW {vehicle=true/false}. While on, the real stock
-- vehicle dashboard is shown (moved up so it does not cover the foot bar).
-- While on foot with no vehicle data, sample numbers are filled in.
-- ------------------------------------------
local ABP_LABEL = Component.GetWidget("ABPreviewLabel")
local ABP_NORMAL_DIMS = "center-x:50%; bottom:100%+10; width:392; height:160"
local ABP_PREVIEW_DIMS = "left:4%; bottom:62%; width:392; height:160"

function ABP_FillSample()
	if (g_inVehicle and g_abpHaveData) then
		return;
	end
	HEALTH:SetText("850");
	HEALTH:SetTextColor({r=1, g=1, b=1});
	SPEED:SetText("72");
	GEAR:SetText("3");
	RPM_BAR:SetMaskDims("left:0; width:60%; height:100%");
end

function OnABPreview(args)
	local want = false
	if (args ~= nil and args.vehicle) then
		want = true;
	end
	if (want == g_abpVehicle) then
		return;
	end
	g_abpVehicle = want;
	if (want) then
		FRAME:SetDims(ABP_PREVIEW_DIMS);
		if (ABP_LABEL ~= nil) then
			ABP_LABEL:SetText("VEHICLE DASHBOARD (preview)");
			ABP_LABEL:Show(true);
		end
		FRAME:Show(true);
		ABP_FillSample();
	else
		FRAME:SetDims(ABP_NORMAL_DIMS);
		if (ABP_LABEL ~= nil) then
			ABP_LABEL:Show(false);
		end
		UpdateFrame();
	end
end
