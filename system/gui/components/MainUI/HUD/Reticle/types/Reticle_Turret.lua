
--
-- Turret [Reticle]
--   by: John Su
--

--require "math";
--require "string";
require "lib/lib_Keybind"
require "lib/lib_Reticle"

-- CONSTANTS
local FRAME	= Component.GetFrame("Main");
local BASE	= Component.GetWidget("base");
local EXIT	= Component.GetWidget("exit");
--local HITS	= Component.GetWidget("hits");

-- MODES
local MODE_OFF = 0;
local MODE_STANDBY = 1;	-- reloading, weapon down, etc.
local MODE_ACTIVE = 2;
local MODE_OUTOFAMMO = 3;--active but out of ammo

-- VARIABLES
local g_mode = nil;

-- EVENTS
function OnComponentLoad()
	OnKeybindingsChange()
	ChangeMode(MODE_OFF, 0);
	local data = {
		label		= "[R5] "..Component.LookupText("TURRET"),
		compatible	= {"AA_TURRET"},
	}
	LibReticle.RegisterWithManager(data)
end

function OnKeybindingsChange()
	EXIT:SetText(Component.LookupText("EXIT_TURRET", LIB_KEYBIND.GetKeyBind({Group="Combat", Action="Interact"})))
end

-- FUNCTIONS
function ChangeMode(newMode, dur)
	local oldMode = g_mode;
	if (g_mode ~= newMode) then
		g_mode = newMode;
	else
		return;
	end
	--[[
	if (not dur) then
		dur = 0.3;
	end--]]
	local dur = 0.3
	
	if (oldMode == MODE_OFF) then
		FRAME:Show();
	end
	
	if (newMode == MODE_OFF) then
		FRAME:ParamTo("alpha", 0.0, dur);
		EXIT:ParamTo("alpha", 0.0, dur/2);
		BASE:MoveTo("bottom:90%; height:0%", dur);
		FRAME:Show(false, dur);
	elseif (newMode == MODE_STANDBY) then
		FRAME:ParamTo("alpha", 0.2, dur);
	elseif (newMode == MODE_ACTIVE) then
		FRAME:ParamTo("alpha", 1.0, dur, delay);
		BASE:MoveTo("center-y:50%; height:100%", dur);
		BASE:ParamTo("exposure", 1.0, dur*.5);
		BASE:QueueParam("exposure", 0.5, dur*.5, dur*.5);
		BASE:ParamTo("alpha", 1.0, dur*.5);
		BASE:QueueParam("alpha", 0.5, dur*.5, dur*.5);
		BASE:ParamTo("glow", "FF"..Component.LookupColor("reticle_glow").rgb, 0);
		BASE:QueueParam("glow", "AA"..Component.LookupColor("reticle_glow").rgb, dur*.5, dur);
		EXIT:ParamTo("exposure", 1.0, dur*.5);
		EXIT:QueueParam("exposure", 0.5, dur*.5, dur*.5);
		EXIT:ParamTo("alpha", 1.0, dur*.5);
		EXIT:QueueParam("alpha", 0.5, dur*.5, dur*.5);

	end
end

function PlayAnimToShortPct(ANIM, pct, dur)
	-- plays an anim to pct, ensuring that the delta is < .5
	local cur = ANIM:GetPercent();
	if (cur > pct+.5) then
		pct = pct+1;
	elseif (cur < pct-.5) then
		pct = pct-1;
	end
	ANIM:PlayTo(pct, dur);
end

-- ------------------------------------------
-- ACTION BAR PREVIEW (core edit)
-- UBar sends MY_ABPREVIEW {turret=true/false}. While on, the real stock
-- turret reticle overlay is shown even while on foot.
-- ------------------------------------------
local g_abpTurret = false
local ABP_LABEL = Component.GetWidget("ABPreviewLabel")

function OnABPreview(args)
	local want = false
	if (args ~= nil and args.turret) then
		want = true;
	end
	if (want == g_abpTurret) then
		return;
	end
	g_abpTurret = want;
	if (want) then
		FRAME:Show(true);
		FRAME:SetParam("alpha", 1.0);
		BASE:SetDims("center-y:50%; height:100%");
		BASE:SetParam("alpha", 0.5);
		EXIT:SetParam("alpha", 0.5);
		if (ABP_LABEL ~= nil) then
			ABP_LABEL:SetText("TURRET RETICLE (preview)");
			ABP_LABEL:Show(true);
		end
	else
		if (ABP_LABEL ~= nil) then
			ABP_LABEL:Show(false);
		end
		-- only hide it if the player is not actually manning a turret
		if (g_mode == nil or g_mode == MODE_OFF) then
			FRAME:Show(false);
		else
			local m = g_mode;
			g_mode = nil;
			ChangeMode(m);
		end
	end
end
