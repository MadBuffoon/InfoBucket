-- ------------------------------------------
-- Entity Plates
--   by: John Su
--   modifications by: TuffGhost
--	 further modifications by: Skuly
--		PlayerPlates 1.5.5
-- ------------------------------------------
require "unicode";
require "math";
require "table";
require 'string'
require "./PlayerRules";
require "lib/lib_Callback2";
require "lib/lib_MapMarker";
require "lib/lib_Liaison";
require "lib/lib_math";
require "lib/lib_MultiArt";
require "lib/lib_HudManager";
require "lib/lib_Vector";
require "lib/lib_NavWheel";
require "lib/lib_Wallet";
require "lib/lib_Slash"
-- ARES-35 port: removed require "lib/lib_PlayerContextualMenu" (library missing on ARES-35 and unused here)



-- ------------------------------------------
-- CONSTANTS
-- ------------------------------------------
local MAP_INFO_GROUP = Component.GetWidget("map_info");
local MAP_INFO_VITALS = Component.GetWidget("shadow_vitals");
local w_MAP_INFO;
local SPECTATOR_TEAM = "1";
local c_Endcap = "♦"	--needs to be a unique char to prevent false matches
local c_EndcapPTS = "~"
local c_updateAFK = "pP^a"
local c_PairBreak = "|"
local afklist = {}
local onlinelist = ""
local Message = 0
local g_Leader = nil
local npct = nil
local g_induel = nil
local pvpcheck = false
local g_Version -- System.GetBuildInfo();



-- for use in entity suppression
local SUPPRESS_HUD = "hud";	-- don't show HUD plate
local SUPPRESS_MAP = "map";	-- don't show radar/map entries
local SUPPRESS_ALL = "all";	-- don't show ANYTHING

local IGNORE_TYPES = {
	["loot"]		= false,
	["sin_object"]	= false,
	["Globe"]		= false,
}

local ARES_ITEMS = {
	["Accord Datapad"]				= true,
	["Crashed Thumper Part"]		= true,
	["Crystite Core"]				= true,
	["Disruption Defuse Pin Black"]	= true,
	["Disruption Defuse Pin Red"]	= true,
	["Disruption Defuse Pin White"]	= true,
	["Drill Parts"]					= true,
	["Medical Supplies"]			= true,
	["Tainted Crystite"]			= true,
}

local PRIORITY_NONE = 0;	-- I don't care
local PRIORITY_LOW = 1;		-- deployables, npc's; things that are not urgent
local PRIORITY_MEDIUM = 2;	-- enemies, allies; combat significant
local PRIORITY_HIGH = 3;	-- squadmates

local PRIORITY_SETTINGS = {
	[PRIORITY_NONE]		= {cull_alpha=0, docks_to_edge=false},
	[PRIORITY_LOW]		= {cull_alpha=0, docks_to_edge=false},
	[PRIORITY_MEDIUM]	= {cull_alpha=0.8, always_visible=true, docks_to_edge=false},
	[PRIORITY_HIGH]		= {cull_alpha=0.8, docks_to_edge=true},
}


local RELEASE_PLATE_FOCUS_DELAY = 1.5;

local MEDIMODES = {
	NONE		= false,
	MEDIC		= {patientType="character"},
	ENGINEER	= {patientType="deployable"},
	SNIPER		= {patientType="character"},
	DRED		= {patientType="character"},
	ASSAULT		= {patientType="character"},
}

local COLOR_DAMAGE = Component.LookupColor("damage");
local COLOR_HEALING = Component.LookupColor("healing");
local MIN_STANDBY_PLATES = 16;	-- try to keep at least this many plates in standby/recycling

-- ------------------------------------------
-- VARIABLES
-- ------------------------------------------
local w_RecycleBin = {};	-- recycle bin for PLATEs
local w_PLATES	= {};	-- w_PLATES[tostring(entityId)] = PLATE
local w_ToRecycle = {};	-- list of PLATEs to clean out
local d_suppressedEntities = {};	-- list of entityId's to ignore
local g_myId	= nil;	-- myself (or my spectatee)
local g_myTeamId = nil;	-- my team (or spectatee's)
local g_FriendsInfo = {};
local g_FriendsInfoPTS = {};
local g_FriendsNextPage = 1
local g_sinView	= false;
local g_Afk = false;
local g_ShowHud = true;
local g_spectating = false;
local g_spectating_follow = true;
local g_lastFocusedPlate = nil;
local g_focused_MARKER = nil;
local g_mediMode = MEDIMODES.NONE;	-- medic on the prowl, looking for injured allies
local g_maxPatients = 20;	-- max patients to show
local CYCLE_DisposePlates;
local CYCLE_PPRefresh; -- ARES-35 fix: periodic refresh of creature/focus state
local CYCLE_MediModePulse;
local CYCLE_PlatesRangePulse;
local CB2_RecyclePlates = Callback2.Create();
local CB2_ReleaseFocusedPlate = Callback2.Create();
local CYCLE_sendafk;
local g_is_challenge_ready = false;
local g_InPvP = false
local g_Loaded = false;
local g_doUpdateStyle = false;
local g_doUpdateVisibility = false;
local g_doUpdateLayout = false;
local g_doUpdateConfiguration = false;

local fontname = "UbuntuBold_9"
local fontlevel = "UbuntuBold_9"
local fonttitle = "UbuntuBold_9"
local fontafk = "UbuntuBold_9"
local fonthp = "UbuntuBold_9"

local c_EnemyHP = "enemyonly"
local c_Both = "both"
local c_NoneHP = "none"

local c_UbuntuRegular = "UbuntuRegular"
local c_UbuntuMedium = "UbuntuMedium"
local c_UbuntuBold = "UbuntuBold"
local c_Demi = "Demi"
local c_Bold = "Bold"
local c_Wide = "Wide"

local buildId = nil



-- ------------------------------------------
-- INTERFACE OPTIONS
-- ------------------------------------------
require "lib/lib_InterfaceOptions";

-- ARES-35 port: declared here so the plate coloring code above its definition can use it.
local PP_IsArmyMate
local PP_IsOtherPlayer -- ARES-35 fix: forward declaration
local PP_IsVisible -- ARES-35 fix: forward declaration

local io_Enabled = true;
local io_PlateAlpha = 1.0;
local io_ShadowAlpha = 0.8;
local c_Modern = "modern";
local c_Beta = "beta";
local c_Tenths = "tenths";
local c_SlimHP = "slimhp";
local io_HideFullHealthbars = true;


local lootoptions = {
io_disablesalvage = false,
io_disablecommon = false,
io_disableuncommon = false,
io_disablerare = false,
io_disableepic = false,
	io_HidePowerups = false,
io_show_powerup_am = "Ammo Powerup",
io_show_powerup_sam = "Small Ammo Powerup",
io_show_powerup_hp = "Health Powerup",
io_show_powerup_shp = "Small Health Powerup",
io_show_crystite = "CY",
io_show_rawmat_0 = "Shell Fragments",
io_show_rawmat_1 = "Bone Fragments",
io_show_rawmat_2 = "Biomass Samples",
io_show_rawmat_3 = "Crystatic Biofluids",
io_show_rawmat_4 = "Iron Ore",
io_show_rawmat_5 = "Tungsten Ore",
io_show_rawmat_6 = "Titanium Ore",
io_show_rawmat_7 = "Uranium Ore",
io_show_rawmat_8 = "Melded Chitin Fragment",
io_show_rawmat_9 = "Melded Blood Sample",
io_show_rawmat_10 = "Melded Muscle Tissue",
io_show_rawmat_11 = "Melded DNA Solution",
io_lootmap = true,
io_show_dmgup = "Damage Up!",
io_show_scharge = "Superchare!",
io_show_refresh = "Refresh!"
}

local miscoptions = {
io_budley = false,
g_onpts = false,
io_ShowRealLevel = true,
io_ShowArmytag = "sin_view_only",
io_interested_players = true,
io_interested_devs = true,
io_interested_mentors = true,
io_interested_squad = true,
	io_interested_vendors = false,
io_show_skuly = true,
io_fadeend = 1000,
io_medimode_npc = true,
io_nameoption1 = "",
io_nameoption2 = "",
io_nameoption3 = "",
io_nameoption4 = "",
io_nameoption5 = "",
io_nameoption6 = "",
io_nameoption7 = "",
io_nameoption8 = "",
io_nameoption9 = "",
io_nameoption10 = "",
io_nameoption11 = "",
io_nameoption12 = "",
io_nameoption13 = "",
io_nameoption14 = "",
io_nameoption15 = "",
io_nameoption16 = "",
io_nameoption17 = "",
io_nameoption18 = "",
io_nameoutput = false,
io_ptsicon = true,
io_hidenmeonfp = true,
io_ShowNMELevels = "always",
io_ShowNMEHPTHRESH = 0.80,
io_numberhp = "enemyonly",
io_scale = 1.5,
io_platemove = 160,
io_reversetag = true,
io_showplayervitals = true,
io_leftoftag = "<",
io_rightoftag = ">", 
io_exposure = 0,
io_PlateStyle_PVP = "tenths",
io_PlateStyle = "tenths",
io_offset = 110,
io_ShowInsquad = true,
}


local io_UseArchetypeIcon = false
local io_HideLevelsForNPCs = true;

local io_ShowTitles = "sin_view_only";
local io_ShowLevels = "always";
local c_Always = "always";
local c_SinViewOnly = "sin_view_only";
local c_Never = "never";
local c_Focus = "focused_only";

local io_MediModeHealthThreshold = 0.75;
local io_MediModeMaxRange = 200;

local io_MediModeEngineer = "all";
local c_AllDeployables = "all";
local c_MyDeployablesOnly = "mine";

local io_IncreasedVisiblity = true;
local io_RangeSettings = {
	["VENDORS"] = {label = "Vendors", visibleRange = 100},
	["GLIDER_PADS"] = {label = "Glider Pads", visibleRange = 100},
	["BATTLEFRAME_STATIONS"] = {label = "Battleframe Stations", visibleRange = 100},
	["ARES_ITEMS"] = {label = "ARES Mission Items", visibleRange = 100},
	["LOOT"] = {label = "Loot", visibleRange = 200},
	["ARCPORT"] = {label = "Melding Fragment Arcfolders", visibleRange = 100},
	["GARAGE"] = {label = "Battleframe Garage", visibleRange = 150},
	["POWERUPS"] = {label = "Ammo/Health Stations", visibleRange = 40},
	["SIN_IMPRINTS"] = {label = "SIN Imprints", visibleRange = 200},
}

local io_RelationshipColors = {
	dred		= Component.LookupColor("friendly").rgb,
	dragon		= Component.LookupColor("friendly").rgb,
	assault		= Component.LookupColor("friendly").rgb,
	firecat		= Component.LookupColor("friendly").rgb,
	tigerclaw  	= Component.LookupColor("friendly").rgb,
	biotech		= Component.LookupColor("friendly").rgb,
	recluse		= Component.LookupColor("friendly").rgb,
	arse		= Component.LookupColor("friendly").rgb,
	bastion		= Component.LookupColor("friendly").rgb,
	electron	= Component.LookupColor("friendly").rgb,
	recon		= Component.LookupColor("friendly").rgb,
	nighthawk	= Component.LookupColor("friendly").rgb,
	raptor		= Component.LookupColor("friendly").rgb,
	mamm		= Component.LookupColor("friendly").rgb,
	rhino		= Component.LookupColor("friendly").rgb,
	eng			= Component.LookupColor("friendly").rgb,
	hostile		= Component.LookupColor("hostile").rgb,
	neutral		= Component.LookupColor("neutral").rgb,
	npc			= Component.LookupColor("npc").rgb,
	squad		= Component.LookupColor("squad").rgb,
	platoon		= "#551A8B", -- ARES-35 port: direct color (was Component.LookupColor("551a8b").rgb)
	army		= "#FF00FF", -- ARES-35 port: direct color (was Component.LookupColor("FF00FF").rgb)
	me			= Component.LookupColor("me").rgb,
	salvage		= "#7E7E7E", -- ARES-35 port: direct color (was Component.LookupColor("7e7e7e").rgb)
	common		= "#FFFFFF", -- ARES-35 port: direct color (was Component.LookupColor("white").rgb)
	uncommon	= "#88CF88", -- ARES-35 port: direct color (was Component.LookupColor("88CF88").rgb)
	rare		= "#0070DD", -- ARES-35 port: direct color (was Component.LookupColor("ff0070dd").rgb)	
	epic		= "#970F86", -- ARES-35 port: direct color (was Component.LookupColor("970f86").rgb)
	prototype	= "#E6CC80", -- ARES-35 port: direct color (was Component.LookupColor("ffe6cc80").rgb)
	legendary	= "#FF8000", -- ARES-35 port: direct color (was Component.LookupColor("ff8000").rgb)
	friend		= Component.LookupColor("me").rgb,
	station		= Component.LookupColor("me").rgb,
	playertarget = Component.LookupColor("me").rgb,
	enemytarget	= Component.LookupColor("me").rgb,
};



local io_GlobalOptions = {
	font_type_name = c_UbuntuBold, -- ARES-35 fix: was UbuntuRegular
	font_size_name = 9,
	font_type_level = c_UbuntuBold, -- ARES-35 fix: was UbuntuRegular
	font_size_level = 9,
	font_type_title = c_UbuntuBold, -- ARES-35 fix: was UbuntuRegular
	font_size_title = 9,
	font_type_afk = c_UbuntuBold, -- ARES-35 fix: was UbuntuRegular
	font_size_afk = 9,
	font_type_hp = c_UbuntuBold, -- ARES-35 fix: was UbuntuRegular
	font_size_hp = 9,
}


local io_StageColors = {
	"#888888", -- ARES-35 port: con_grey is not in the ARES-35 skin
	"#58E26F", -- ARES-35 port: con_green is not in the ARES-35 skin
	"#E6E625", -- ARES-35 port: con_yellow is not in the ARES-35 skin
	"#E81700", -- ARES-35 port: con_red is not in the ARES-35 skin
	"#E81700", -- ARES-35 port: con_skull is not in the ARES-35 skin
};

local io_ColorSettings = {
	name = "relationship",
	title = "relationship",
	level = "relationship",
	icon = "stage",
	health_bar = "stage",
};


local c_UseRelationshipColor = "relationship";
local c_UseStageColor = "stage";

-- Nameplates settings now live in InfoBucket's options, on the "Nameplates" tab.
-- InfoBucket sends every setting here (see IB_OnNameplateOption below), so this
-- component no longer registers its own options and has no entry in the sidebar.

function OnOptionChange(id, val)
	if id == "ENABLED" then
		io_Enabled = val;
		if (WF_SyncAll ~= nil) then
			WF_SyncAll();   -- remove 3D timer circles / Restock + when off, bring them back when on
		end
		for _, PLATE in pairs(w_PLATES) do
			PLATE.GROUP:Show(io_Enabled);
			-- ARES-35 fix: give the stock plates back when PlayerPlates is turned off.
			if (PLATE.entityId) then
				Component.GenerateEvent("MY_HIDE_ENTITY_PLATE", {entityId=PLATE.entityId, hide=io_Enabled and true or false});
			end
		end
		SetOptionsAvailability();

	elseif id == "PLATE_STYLE" then
		miscoptions.io_PlateStyle = val;
		g_doUpdateStyle = true;

		-- make sure vitals are aligned correctly in map mode
		if (miscoptions.io_PlateStyle == c_Modern) then
			MAP_INFO_VITALS:SetDims("left:50%+42t; width:80; height:7; top:30;");
		elseif (miscoptions.io_PlateStyle == c_Tenths) then
			MAP_INFO_VITALS:SetDims("left:50%+42t; width:80; height:7; top:30;");	
		elseif (miscoptions.io_PlateStyle == c_Beta) then
			MAP_INFO_VITALS:SetDims("left:50%+42t; width:60; height:6; top:30;");
		elseif (miscoptions.io_PlateStyle == c_SlimHP) then
			MAP_INFO_VITALS:SetDims("left:50%+42t; width:60; height:6; top:30;");
		end
		
		
	elseif id == "PLATE_STYLE_PVP" then
		miscoptions.io_PlateStyle_PVP = val;
		g_doUpdateStyle = true;

		-- make sure vitals are aligned correctly in map mode
		if (miscoptions.io_PlateStyle_PVP == c_Modern) then
			MAP_INFO_VITALS:SetDims("left:50%+42t; width:80; height:7; top:30;");
		elseif (miscoptions.io_PlateStyle_PVP == c_Tenths) then
			MAP_INFO_VITALS:SetDims("left:50%+42t; width:80; height:7; top:30;");	
		elseif (miscoptions.io_PlateStyle_PVP == c_Beta) then
			MAP_INFO_VITALS:SetDims("left:50%+42t; width:60; height:6; top:30;");
		elseif (miscoptions.io_PlateStyle_PVP == c_SlimHP) then
			MAP_INFO_VITALS:SetDims("left:50%+42t; width:60; height:6; top:30;");
		end	

	elseif id == "PLATE_ALPHA" then
		io_PlateAlpha = val;
		for _, PLATE in pairs(w_PLATES) do
			PLATE.GROUP:SetParam("alpha", io_PlateAlpha);
		end

	elseif id == "SHADOW_ALPHA" then
		io_ShadowAlpha = val;
		for _, PLATE in pairs(w_PLATES) do
			for _, SHADOW in pairs(PLATE.SHADOWS) do
				SHADOW:SetParam("alpha", io_ShadowAlpha);
			end
		end

	elseif id == "USE_ARCHETYPE_ICON" then
		io_UseArchetypeIcon = val;
		for _,PLATE in pairs(w_PLATES) do
			if (PLATE.icon) then
				if (PLATE.icon.use_icon) then
					SetIconVisuals(PLATE.MIN_PLATE.ART, PLATE.icon);
					SetIconVisuals(PLATE.MIN_PLATE.SHADOW, PLATE.icon);
					SetIconVisuals(PLATE.FULL_PLATE.ICON.ART, PLATE.icon);
					SetIconVisuals(PLATE.FULL_PLATE.ICON.SHADOW, PLATE.icon);
				end
				if (PLATE.MAPMARKER and not PLATE.MAPMARKER.texture_override) then
					SetIconVisuals(PLATE.MAPMARKER:GetIcon(), PLATE.icon);
				end
			end
			if (w_MAP_INFO) then
				SetIconVisuals(w_MAP_INFO.ICON, w_MAP_INFO.rules);
			end
		end
		

	--[[	
	elseif id == "PTS" then
		miscoptions.io_onPTS = val
		g_doUpdateLayout = true;
		g_doUpdateStyle = true;
		g_doGetmyfriends = true;
	--]]	
		elseif id == "SHOW_REAL_LEVEL" then
		miscoptions.io_ShowRealLevel = val;
		g_doUpdateStyle = true;
	
		elseif id == "FONT_TYPE_NAME" then
		io_GlobalOptions.font_type_name = val;
		g_doUpdateLayout = true;
		
		elseif id == "FONT_TYPE_LEVEL" then
		io_GlobalOptions.font_type_level = val;
		g_doUpdateLayout = true;
		
		elseif id == "FONT_TYPE_TITLE" then
		io_GlobalOptions.font_type_title = val;
		g_doUpdateLayout = true;
		
		elseif id == "FONT_TYPE_AFK" then
		io_GlobalOptions.font_type_afk = val;
		g_doUpdateLayout = true;
		
		
		elseif id == "FONT_TYPE_HP" then
		io_GlobalOptions.font_type_hp = val;
		g_doUpdateLayout = true;
		
		
		elseif id == "FONT_SIZE_NAME" then
		io_GlobalOptions.font_size_name = val;
		g_doUpdateLayout = true;
		
		elseif id == "FONT_SIZE_LEVEL" then
		io_GlobalOptions.font_size_level = val;
		g_doUpdateLayout = true;
		
		elseif id == "FONT_SIZE_TITLE" then
		io_GlobalOptions.font_size_title = val;
		g_doUpdateLayout = true;
		
		elseif id == "FONT_SIZE_AFK" then
		io_GlobalOptions.font_size_afk = val;
		g_doUpdateLayout = true;
		
		
		elseif id == "FONT_SIZE_HP" then
		io_GlobalOptions.font_size_hp = val;
		g_doUpdateLayout = true;

		elseif id == "CORPSE_FADE" then
		miscoptions.io_fadeend = val; 
		System.SetCvar("character.fadeoutStart", miscoptions.io_fadeend);
		
		elseif id == "LOOTMAP" then
		lootoptions.io_lootmap = val;
		g_doUpdateLayout = true;
		
		elseif id == "REVERSETAG" then
		miscoptions.io_reversetag = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "armyopen" then
		miscoptions.io_leftoftag = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "armyclose" then
		miscoptions.io_rightoftag = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "SHOW_SKULY" then
		miscoptions.io_show_skuly = val;
		g_doUpdateLayout = true;
		
		elseif id == "SHOW_PLAYER_VITALS" then
		miscoptions.io_showplayervitals = val;
		g_doUpdateConfiguration = true;

		
		elseif id == "NAME_OPTION1" then
		miscoptions.io_nameoption1 = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "NAME_OPTION2" then
		miscoptions.io_nameoption2 = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "NAME_OPTION3" then
		miscoptions.io_nameoption3 = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "NAME_OPTION4" then
		miscoptions.io_nameoption4 = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "NAME_OPTION5" then
		miscoptions.io_nameoption5 = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "NAME_OPTION6" then
		miscoptions.io_nameoption6 = val;
		g_doUpdateConfiguration = true;
		
		elseif id == "NAME_OPTION7" then
		miscoptions.io_nameoption7 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION8" then
		miscoptions.io_nameoption8 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION9" then
		miscoptions.io_nameoption9 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION10" then
		miscoptions.io_nameoption10 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION11" then
		miscoptions.io_nameoption11 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION12" then
		miscoptions.io_nameoption12 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "PLATE_EXPOSURE" then
		miscoptions.io_exposure = val;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION13" then
		miscoptions.io_nameoption13 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION14" then
		miscoptions.io_nameoption14 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION15" then
		miscoptions.io_nameoption15 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION16" then
		miscoptions.io_nameoption16 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION17" then
		miscoptions.io_nameoption17 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		
		elseif id == "NAME_OPTION18" then
		miscoptions.io_nameoption18 = val;
		g_doUpdateConfiguration = true;
		g_doUpdateLayout = true;
		

		elseif id == "NAME_OUTPUT" then
		miscoptions.io_nameoutput = val;

	elseif id == "ENABLE_STAGES" then
		miscoptions.io_enableshownme = val
		g_doUpdateConfiguration = true;

		
	elseif id == "ICON_PTS" then
		miscoptions.io_ptsicon = val;
		g_doUpdateLayout = true;
		
	elseif id == "ICON_HIDEONFP" then
		miscoptions.io_hidenmeonfp = val;
		g_doUpdateLayout = true;
		
	elseif id == "NME_HPTHRESH" then
		miscoptions.io_ShowNMEHPTHRESH = val
		g_doUpdateStyle = true;
		
	elseif id == "PLATE_SCALE" then
		miscoptions.io_scale = val
		g_doUpdateStyle = true;
	
	elseif id == "PLATE_MOVE" then
		miscoptions.io_platemove = val
		g_doUpdateLayout = true;
		
	elseif id == "PLATE_SLIDE" then
		miscoptions.io_offset = val
		g_doUpdateLayout = true;
		
	elseif id == "BUDLEY" then
		miscoptions.io_budley = val;
		g_doUpdateLayout = true;

	elseif id == "SHOW_INSQAUD" then
		miscoptions.io_ShowInsquad = val;
		g_doUpdateLayout = true;	
		
	elseif id == "HIDE_POWERUPS" then
		lootoptions.io_HidePowerups = val;
		SetOptionsAvailability();
		g_doUpdateVisibility = true;
		
	elseif id == "HIDE_SALVAGE" then
		lootoptions.io_disablesalvage = val;
		g_doUpdateVisibility = true;
		
	elseif id == "HIDE_COMMON" then
		lootoptions.io_disablecommon = val;
		g_doUpdateVisibility = true;
		
	elseif id == "HIDE_UNCOMMON" then
		lootoptions.io_disableuncommon = val;
		g_doUpdateVisibility = true;	
		
	elseif id == "HIDE_RARE" then
		lootoptions.io_disablerare = val;
		g_doUpdateVisibility = true;	
	
	elseif id == "HIDE_EPIC" then
		lootoptions.io_disableepic = val;
		g_doUpdateVisibility = true;	

	elseif id == "SHOW_POWERUP_AM" then
		lootoptions.io_show_powerup_am = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_POWERUP_SAM" then
		lootoptions.io_show_powerup_sam = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_POWERUP_HP" then
		lootoptions.io_show_powerup_hp = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_POWERUP_SHP" then
		lootoptions.io_show_powerup_shp = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_CRYSTITE" then
		lootoptions.io_show_crystite = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_SHELL" then
		lootoptions.io_show_rawmat_0 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_BONE" then
		lootoptions.io_show_rawmat_1 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_BIOMASS" then
		lootoptions.io_show_rawmat_2 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_BIOFLUID" then
		lootoptions.io_show_rawmat_3 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_IRON" then
		lootoptions.io_show_rawmat_4 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_TUNGSTEN" then
		lootoptions.io_show_rawmat_5 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_TITANIUM" then
		lootoptions.io_show_rawmat_6 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_URANIUM" then
		lootoptions.io_show_rawmat_7 = val;
		g_doUpdateVisibility = true;

	elseif id == "SHOW_CHIT" then
		lootoptions.io_show_rawmat_8 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_BLOOD" then
		lootoptions.io_show_rawmat_9 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_MUSCL" then
		lootoptions.io_show_rawmat_10 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_DMGUP" then
		lootoptions.io_show_dmgup = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_SUPERCHARGE" then
		lootoptions.io_show_scharge = val;
		g_doUpdateVisibility = true;	
		
	elseif id == "SHOW_REFRESH" then
		lootoptions.io_show_refresh = val;
		g_doUpdateVisibility = true;

	elseif id == "SHOW_DNA" then
		lootoptions.io_show_rawmat_11 = val;
		g_doUpdateVisibility = true;
		
	elseif id == "SHOW_ARMYTAG" then
		miscoptions.io_ShowArmytag = val;
		g_doUpdateConfiguration = true;
		
	elseif id == "INTERESTED_PLAYERS" then
		miscoptions.io_interested_players = val;
		g_doUpdateConfiguration = true;
		
	elseif id == "INTERESTED_DEVS" then
		miscoptions.io_interested_devs = val;
		g_doUpdateConfiguration = true;
		
	elseif id == "INTERESTED_MENTORS" then
		miscoptions.io_interested_mentors = val;
		g_doUpdateConfiguration = true;

	elseif id == "INTERESTED_SQUAD" then
		miscoptions.io_interested_squad = val;
		g_doUpdateConfiguration = true;

	elseif id == "INTERESTED_VENDORS" then
		miscoptions.io_interested_vendors = val;
		g_doUpdateConfiguration = true;
		
		
	elseif id == "SHOW_NMELEVELS" then
		miscoptions.io_ShowNMELevels = val;
		g_doUpdateConfiguration = true;

	elseif id == "SHOW_TITLES" then
		io_ShowTitles = val;
		g_doUpdateConfiguration = true;

	elseif id == "SHOW_LEVELS" then
		io_ShowLevels = val;
		g_doUpdateConfiguration = true;
		
	elseif id == "HIDE_FULL_HEALTHBARS" then
		io_HideFullHealthbars = val;
		g_doUpdateConfiguration = true;
		
	elseif id == "NUMBERHP" then
		miscoptions.io_numberhp = val;
		g_doUpdateStyle = true;

	elseif id == "HIDE_LEVELS_FOR_NPCS" then
		io_HideLevelsForNPCs = val;
		g_doUpdateConfiguration = true;
		
	elseif id == "MEDIMODE_ENGINEER" then
		io_MediModeEngineer = val;
		SelectMediMode();
		
	elseif id == "MEDIMODE_NPC" then
		miscoptions.io_medimode_npc = val;
		MediModePulse();

	elseif id == "MEDIMODE_HEALTH_THRESHOLD" then
		io_MediModeHealthThreshold = val;

	elseif id == "MEDIMODE_MAX_RANGE" then
		io_MediModeMaxRange = val;

	elseif id == "INCREASED_VISIBILITY" then
		io_IncreasedVisiblity = val;
		if (io_Enabled and io_IncreasedVisiblity) then
			if (not (CYCLE_PlatesRangePulse.CB2 and CYCLE_PlatesRangePulse.CB2:Pending())) then
				CYCLE_PlatesRangePulse:Run(1);
			end
		else
			CYCLE_PlatesRangePulse:Stop();
		end
		g_doUpdateConfiguration = true;

	elseif (unicode.sub(id, 1, 7) == "INC_VIS") then
		local idx = unicode.sub(id, 9);
		io_RangeSettings[idx].visibleRange = val;
		PlatesRangePulse(); -- ARES-35 fix: apply the new range to existing plates right away.
		if (val == 0) then
			-- ARES-35 port: InterfaceOptions.UpdateLabel does not exist on ARES-35 (label text only).
		else
			-- ARES-35 port: InterfaceOptions.UpdateLabel does not exist on ARES-35 (label text only).
		end

		
		
	elseif (unicode.sub(id, 1, 14) == "COLOR_SETTINGS") then
		io_ColorSettings[string.lower(unicode.sub(id, 16))] = val;
		g_doUpdateLayout = true;

	elseif (unicode.sub(id, 1, 25) == "COLOR_PICKER_RELATIONSHIP") then
		io_RelationshipColors[string.lower(unicode.sub(id, 27))] = val.tint
		g_doUpdateLayout = true;
		
	elseif (unicode.sub(id, 1, 11) == "LOOT_COLORS") then
		io_RelationshipColors[string.lower(unicode.sub(id, 13))] = val.tint;
		g_doUpdateLayout = true;

	elseif (unicode.sub(id, 1, 18) == "COLOR_PICKER_STAGE") then
		io_StageColors[tonumber(unicode.sub(id, 20))] = val.tint;
		g_doUpdateLayout = true;
		
		
	elseif (id == "__LOADED") then
		-- finished startup
		g_Loaded = true;
	end

	if (g_Loaded and IB_ApplyingBatch) then
		-- Batched settings: remember what needs refreshing, refresh once at the end of the batch.
		IB_BatchStyle = IB_BatchStyle or g_doUpdateStyle;
		IB_BatchVis = IB_BatchVis or g_doUpdateVisibility;
		IB_BatchLay = IB_BatchLay or g_doUpdateLayout;
		IB_BatchConf = IB_BatchConf or g_doUpdateConfiguration;
		g_doUpdateStyle = false;
		g_doUpdateVisibility = false;
		g_doUpdateLayout = false;
		g_doUpdateConfiguration = false;
	elseif (g_Loaded) then
		if (g_doUpdateStyle) then
			for _,PLATE in pairs(w_PLATES) do
				PLATE_CreateElements(PLATE);
				PLATE.vitals = {};
				PLATE_UpdateInfo(PLATE);
				PLATE_UpdateVitals(PLATE, 0);
				PLATE_UpdateStatus(PLATE, 0);
				PLATE_UpdateConfiguration(PLATE, 0.1);
				
			end
			
		elseif (g_doUpdateVisibility) then
			for _,PLATE in pairs(w_PLATES) do
				PLATE_UpdateVisibility(PLATE);
				PLATE_UpdateConfiguration(PLATE, 0.1);
				PLATE_UpdateInfo(PLATE);
			end

		elseif (g_doUpdateLayout) then
			for _,PLATE in pairs(w_PLATES) do
				PLATE_UpdateLayout(PLATE);
				PLATE_UpdateConfiguration(PLATE, 0.1);
			end

		elseif (g_doUpdateConfiguration) then
			for _,PLATE in pairs(w_PLATES) do
				PLATE_UpdateConfiguration(PLATE, 0.1);
			end
		end

		g_doUpdateStyle = false;
		g_doUpdateVisibility = false;
		g_doUpdateLayout = false;
		g_doUpdateConfiguration = false;
	end
end

-- ARES-35 port: InterfaceOptions.EnableOption does not exist on ARES-35.
-- DisableOption(id, true) disables, so enabling means DisableOption(id, false).
local function PP_EnableOption(id, enabled)
	-- Nameplates options now belong to InfoBucket (Nameplates tab), which greys them
	-- out itself. This component has no options any more, and DisableOption throws
	-- an error for an unknown id, so do nothing here.
end

function SetOptionsAvailability()
	PP_EnableOption("PLATE_STYLE", io_Enabled);
	PP_EnableOption("PLATE_ALPHA", io_Enabled);
	PP_EnableOption("SHADOW_ALPHA", io_Enabled);

	PP_EnableOption("SHOW_TITLES", io_Enabled);
	PP_EnableOption("INTERESTED_PLAYERS", io_Enabled);
	PP_EnableOption("INTERESTED_SQUAD", io_Enabled);
	PP_EnableOption("INTERESTED_VENDORS", io_Enabled);

	
	
	

	
	PP_EnableOption("INC_VIS_ARES_ITEMS", io_Enabled);
	PP_EnableOption("INC_VIS_BATTLEFRAME_STATIONS", io_Enabled);
	PP_EnableOption("INC_VIS_GLIDER_PADS", io_Enabled);
	PP_EnableOption("INC_VIS_VENDORS", io_Enabled);
	PP_EnableOption("INC_VIS_LOOT", io_Enabled);
	PP_EnableOption("INC_VIS_ARCPORT", io_Enabled);
	PP_EnableOption("INC_VIS_GARAGE", io_Enabled);
	PP_EnableOption("HIDE_POWERUPS", io_Enabled);
	PP_EnableOption("INC_VIS_POWERUPS", io_Enabled and not lootoptions.io_HidePowerups);

	if (io_Enabled and io_IncreasedVisiblity) then
		if (not (CYCLE_PlatesRangePulse.CB2 and CYCLE_PlatesRangePulse.CB2:Pending())) then
			CYCLE_PlatesRangePulse:Run(1);
		end
	else
		CYCLE_PlatesRangePulse:Stop();
	end
	

	if (io_Enabled) then
		if (not (CYCLE_sendafk.CB2 and CYCLE_sendafk.CB2:Pending())) then
			CYCLE_sendafk:Run(10);
		end
	else
		CYCLE_sendafk:Stop();
	end
	

	
end


-- ------------------------------------------
-- EVENT FUNCTIONS
-- ------------------------------------------
function OnComponentLoad()
	-- Settings come from InfoBucket now (no own options callback).
	IB_RequestNameplateSync()
	-- ARES-35 port: removed the Steam/PTS build check and the missing lib_PVPRank load.
	-- ARES-35 is not the PTS client, so always use the normal (non-PTS) code paths.
	miscoptions.g_onpts = false;
	

	g_myTeamId = SPECTATOR_TEAM;

	g_InPvP = Game.IsInPvP()
	MapInfo_Create();

	CB2_RecyclePlates:Bind(RecyclePlates);
	CB2_ReleaseFocusedPlate:Bind(ReleaseFocusedPlate);

	CYCLE_MediModePulse = Callback2.CreateCycle(MediModePulse);
	CYCLE_PlatesRangePulse = Callback2.CreateCycle(PlatesRangePulse);
	CYCLE_DisposePlates = Callback2.CreateCycle(DisposePlates);
	CYCLE_sendafk = Callback2.CreateCycle(sendafk);

	CYCLE_DisposePlates:Run(20);	-- do a clean up every 20 seconds
	-- ARES-35 fix: refresh plates twice a second (see PP_RefreshPulse).
	CYCLE_PPRefresh = Callback2.CreateCycle(PP_RefreshPulse);
	CYCLE_PPRefresh:Run(0.5);

	-- ARES-35 port: ARES-35 Squad sends "dock_squadmates" (Steam used "dock_groupmates")
	Liaison.BindMessage("dock_squadmates", function(data)
		OnDockGroupMates(data == "true");
	end);

	HudManager.BlacklistReasons({"reticle_scope"})
	-- ARES-35 fix: HudManager.BindOnShow calls Component.BindEvent, which ARES-35 does not have.
	-- On ARES-35, MY_HUD_SHOW is bound in PlayerPlates.xml to OnHudShowEvent instead.
	if (Component.BindEvent) then
		HudManager.BindOnShow(OnHudShow)
	end
	
	-- ARES-35 port: AFK chat-tag sharing disabled (Steam chat link feature).
	

	

	
end

function OnEnterZone()
afklist = {}
g_InPvP = Game.IsInPvP()
end


function OnPlayerReady()
	if (not IB_GotSync) then
		IB_RequestNameplateSync()
	end
	-- ARES-35 fix: do not depend only on the "__LOADED" option signal for showing names.
	if (not g_Loaded) then
		g_Loaded = true;
		for _,PLATE in pairs(w_PLATES) do
			PLATE_UpdateConfiguration(PLATE, 0.1);
		end
	end
	g_myId = Player.GetTargetId();
	--g_myBattleframe = Player.GetCurrentLoadout().name;
	-- destroy own PLATE, if exists
	
	
	local PLATE = w_PLATES[tostring(g_myId)];
	if (PLATE) then
	PLATE_RecycleOut(PLATE);
	end
	if miscoptions.g_onpts then
	LoadFriendsListPTS();
	else
	LoadFriendsList();
	end
	OnTeamChanged();
	OnBattleframeChanged();
end

function Handle_Link(args)
	local link_type = args.link_type
	local data = args.link_data
	local author = args.author
	local authtext = ""..author..""
	
	if link_type == c_updateAFK then
		local myname = Player.GetInfo()
	
		if author ~= myname then
		if data == "1" then
		afklist[author] = author
		elseif data == "0" then
		afklist[author] = nil
		end

		end
		
		
		

end

for _,PLATE in pairs(w_PLATES) do
		PLATE_UpdateConfiguration(PLATE, 0.1);
			end
end

function OnAfkChanged(args)
g_Afk = args.isAfk
local msg = ""

if g_Afk then
g_Afk = true
Message = 1
if miscoptions.g_onpts then
msg = c_EndcapPTS..c_updateAFK..c_PairBreak..Message..c_EndcapPTS
else
msg = c_Endcap..c_updateAFK..c_PairBreak..Message..c_Endcap
end
-- ARES-35 port: AFK chat broadcast disabled (would post marker text to zone chat)
else
g_Afk = false
Message = 0
if miscoptions.g_onpts then
msg = c_EndcapPTS..c_updateAFK..c_PairBreak..Message..c_EndcapPTS
else
msg = c_Endcap..c_updateAFK..c_PairBreak..Message..c_Endcap
end
-- ARES-35 port: AFK chat broadcast disabled (would post marker text to zone chat)
end
end


function sendafk()
	if g_Afk then
			Send_Data(Message,c_updateAFK)
	end	
		
end

function Send_Data(data,link)
local msg = ""
if miscoptions.g_onpts then
	msg = c_EndcapPTS..link..c_PairBreak..data..c_EndcapPTS
	else
	msg = c_Endcap..link..c_PairBreak..data..c_Endcap
	end
	-- ARES-35 port: AFK chat broadcast disabled (would post marker text to yell chat)
end

-- ARES-35 fix: receives the MY_HUD_SHOW event directly (args = {show=..., dur=...}).
function OnHudShowEvent(args)
	args = args or {};
	OnHudShow(args.show and true or false, args.dur or 0);
end

function OnHudShow(show, dur)
	g_ShowHud = show;

	if (g_ShowHud) then
		if (g_lastFocusedPlate) then
			PLATE_OnLostFocus(g_lastFocusedPlate);
		end

		if (g_focused_MARKER) then
			g_focused_MARKER:DispatchEvent("OnLostFocus");
		end
	end

	for _,PLATE in pairs(w_PLATES) do
		PLATE_UpdateConfiguration(PLATE, dur);
	end
end

function OnTeamChanged()
	local info = Game.GetTargetInfo(g_myId);

	if (info) then
		g_myTeamId = Game.GetTargetInfo(g_myId).teamId;
	else
		g_myTeamId = SPECTATOR_TEAM;
	end

	for _,PLATE in pairs(w_PLATES) do
		PLATE_UpdateInfo(PLATE);
		PLATE_UpdateConfiguration(PLATE, 0.1);
	end
end

function OnLevelChanged()
	for _,PLATE in pairs(w_PLATES) do
		PLATE_UpdateInfo(PLATE);
		PLATE_UpdateConfiguration(PLATE, 0.1);
	end
end

function OnBattleframeChanged()
	SelectMediMode();
end

-- ARES-35: the local player must never get a PlayerPlates plate. Entity ids need isequal, and g_myId can be unset early.
function PP_IsSelf(entityId)
	if (entityId == nil) then
		return false;
	end
	local me = Player.GetTargetId();
	if (me ~= nil and isequal(entityId, me)) then
		return true;
	end
	if (g_myId ~= nil and isequal(entityId, g_myId)) then
		return true;
	end
	return false;
end

function OnEntityAvailable(args)

	-- args = {entityId, type}
	local tag = tostring(args.entityId);
	
	if (PP_IsSelf(args.entityId)) then
		return;
	end
	
	-- put the dying predecessor into the recycle bin for immediate use, if it exists
	local PLATE = w_ToRecycle[tag];

	if (PLATE) then
		PLATE_RecycleOut(PLATE);
	end

	PLATE = GetPlateFromArgs(args);
	if (not PLATE) then
		PLATE = PrepareCleanPLATE(args.entityId);
	end
	

	PLATE_UpdateInfo(PLATE);
	PLATE_UpdateVitals(PLATE, 0);
	PLATE_UpdateStatus(PLATE, 0);
	PLATE_UpdateConfiguration(PLATE, 0.1);

	-- ARES-35 fix: hide the stock EntityPlates plate for this entity while PlayerPlates is enabled,
	-- so the base game nameplate does not show next to ours. Stock EntityPlates listens to this event.
	if (io_Enabled) then
		Component.GenerateEvent("MY_HIDE_ENTITY_PLATE", {entityId=args.entityId, hide=true});
	end
end

function OnEntityLost(args)
	-- args = {entityId[, timeout]}
	local PLATE = GetPlateFromArgs(args);
	if (not PLATE) then
		return;	-- none of our concern
	end

	if (args.timeout) then
		PLATE_SlowKill(PLATE, 0.5);
	elseif (PLATE and not PLATE.kill_start) then
		PLATE_SlowKill(PLATE, 1.0);
	end
end

function OnHitTarget(args)
	if (not args.damage) then
		return;
	end
	
	local PLATE = GetPlateFromArgs(args);
	if (PLATE) then
		PLATE_AnimateHit(PLATE, args.damage, 0.4);
	end
end

function OnSimulatedHit(args)
	local PLATE = GetPlateFromArgs(args);
	if (PLATE) then
		local vitals = PLATE.vitals;
		local pct = math.ceil(vitals.health_pct*100);
		local overfill_pct = math.max(0, pct-100);
		local max_hp =  PLATE.vitals.MaxHealth * ( overfill_pct + 100 );

		local dur = math.max( 0.15, args.health_change / max_hp * 5 );
		local delay = math.max( 0.1,args.health_change / max_hp * 0.6 );
		PLATE.FULL_PLATE.VITALS.FLASH:SetParam( "alpha", 1 );
		PLATE.FULL_PLATE.VITALS.FLASH:ParamTo( "alpha", 0, dur, delay, "ease-in" );
	end
end

function OnEntityVitalsChanged(args)
	-- args = {entityId}
	local PLATE = GetPlateFromArgs(args);
	if (PLATE) then
		PLATE_UpdateVitals(PLATE, 0.2);
	end

	
end

function OnEntityStatusChanged(args)
	-- args = {entityId}
	local PLATE = GetPlateFromArgs(args);
	if (PLATE) then
		PLATE_UpdateStatus(PLATE, 0.2);
		PLATE_UpdateConfiguration(PLATE, 0.2);
	end
end

function OnEntityInfoChanged(args)
	-- args = {entityId}
	local PLATE = GetPlateFromArgs(args);
	if (PLATE) then
		PLATE_UpdateInfo(PLATE);
		PLATE_UpdateConfiguration(PLATE, 0.2);
	end
end

function OnEntityFocus(args)
	if (args.entityId) then
		local PLATE = GetPlateFromArgs(args);
		if (PLATE) then
			PLATE_OnGotFocus(PLATE);
			
			--local name = tostring(Game.GetTargetInfo(PLATE.entityId))
			--Component.GenerateEvent("MY_SYSTEM_MESSAGE", {text=name});

		end
	end
end

function OnFullView(args)
	g_sinView = args.sinView;

	if g_sinView then
		System.PlaySound("Play_UI_SINView_Mode");
	else
		System.PlaySound("Stop_UI_SINView_Mode");
	end

	
	for _,PLATE in pairs(w_PLATES) do
	PLATE_UpdateConfiguration(PLATE, 0.2);

	if PLATE.focus then
	local name = tostring(Game.GetTargetInfo(PLATE.entityId).name)
	local blevel = tostring(Game.GetTargetInfo(PLATE.entityId).level)
	local bname = ChatLib.StripArmyTag(name)
	local vitals = tostring(Game.GetTargetVitals(PLATE.entityId))

	if miscoptions.io_nameoutput and (PLATE.info.type == "character" and not PLATE.info.isNpc) then
	Component.GenerateEvent("MY_SYSTEM_MESSAGE", {text="Player Name = "..name.."  Level = "..blevel});
	end
end
end
end




function ScopeInEntity( entityId )
	local info = Game.GetTargetInfo(entityId);
	if (info) then
		OnEntityAvailable({entityId=entityId, type=info.type});
	end
end

function ScopeOutEntity( entityId )
	PLATE_SlowKill(GetPlateFromArgs({entityId=entityId}), 0.5);
end

function OnSpectatorMode( args )
	g_spectating = Player.IsSpectating();
	if (g_spectating) then
		--g_passiveFocusMin = PRIORITY_CLASS.player;

		-- handle overhead and camera views
		if( args.follow or args.killshot ) then
			g_spectating_follow = true;
			if( g_myId ) then
				ScopeOutEntity(g_myId)
			end
		elseif( args.overhead or args.static or args.flycam or args.custom ) then
			-- when not following a player, make all player aags display
			g_spectating_follow = false;

			if (g_myId) then
				ScopeInEntity(g_myId)
			end
		end
	else
		g_spectating_follow = true;
		--g_passiveFocusMin = PRIORITY_CLASS.squad;
	end
end


function OnSpectatePlayer(arg)
	if (g_spectating) then
		local prev_ent = g_myId;
		g_myId = arg.entityId;
		if (not g_myId) then
			g_myId = Player.GetTargetId();
		end
		--OnTeamChanged();

		-- "scope in" the previous local entity
		if (prev_ent) then
			ScopeInEntity(prev_ent)
		end

		-- "scope out" the new local entity
		if (g_myId and g_spectating_follow) then
			ScopeOutEntity(g_myId)
		end
	end
end

function PLATE_OnGotFocus(PLATE)
	PLATE.focus = true;
	PLATE_UpdateConfiguration(PLATE, 0.2);

	if (PLATE ~= g_lastFocusedPlate) then
		if (g_lastFocusedPlate) then
			-- quickly fade out previously focused plate
			g_lastFocusedPlate.focus = false;
			CB2_ReleaseFocusedPlate:Execute();
		end
		g_lastFocusedPlate = PLATE;
	else
		if (CB2_ReleaseFocusedPlate:Pending()) then
			-- cancel fade-out of this plate because we want it to remain focused
			CB2_ReleaseFocusedPlate:Cancel();
		end
	end
end

function PLATE_OnLostFocus(PLATE)
	if (PLATE.focus and PLATE == g_lastFocusedPlate) then
		PLATE.focus = false;

		if (CB2_ReleaseFocusedPlate:Pending()) then
			CB2_ReleaseFocusedPlate:Cancel();
		end
		CB2_ReleaseFocusedPlate:Schedule(RELEASE_PLATE_FOCUS_DELAY);
	end
end

function PLATE_OnEdgeTrip(PLATE, args)
	PLATE.docked = not args.onscreen;

	if (PLATE.minimized ~= PLATE.docked) then
		PLATE.minimized = PLATE.docked;
		PLATE_UpdateConfiguration(PLATE, 0.2);
	end
end

function OnDockGroupMates(will_dock)
	-- called from GroupUI component ("dock_groupmates")
	PRIORITY_SETTINGS[PRIORITY_HIGH].docks_to_edge = will_dock;
	-- update all plates at this priority
	for _,PLATE in pairs(w_PLATES) do
		if (PLATE.priority == PRIORITY_HIGH) then
			PLATE_UpdateConfiguration(PLATE, 0.1);
		end
	end
end


function OnEliteLevelsInfoInitialized()
	for _,PLATE in pairs(w_PLATES) do		
		PLATE_UpdateInfo(PLATE)
	end
end

-- ------------------------------------------
-- GENERAL FUNCTIONS
-- ------------------------------------------

function GetPlateFromArgs(args)
	local tag;
	if (args.frame) then
		tag = args.frame:GetName();
	elseif (args.entityId) then
		tag = tostring(args.entityId);
	else
		error("cannot find plate from args:"..tostring(args));
	end
	return w_PLATES[tag];
end

function RecyclePlates()
	-- recycles inactive plates for re-use later
	local soonest_recycle = nil;
	local nextToRecycle = {};
	for idx,PLATE in pairs(w_ToRecycle) do
		local remaining_dur = PLATE.kill_dur - System.GetElapsedTime(PLATE.kill_start);
		if (remaining_dur <= 0) then
			PLATE_RecycleOut(PLATE);
		else
			nextToRecycle[idx] = PLATE;
			if (not soonest_recycle or remaining_dur < soonest_recycle) then
				soonest_recycle = remaining_dur;
			end
		end
	end
	w_ToRecycle = nextToRecycle;
	if (soonest_recycle) then
		CB2_RecyclePlates:Schedule(soonest_recycle+.1);
	end
end

-- ARES-35 fix: ARES-35 does not always tell PlayerPlates when you aim at something, or when a creature
-- becomes hostile, and moving while still looking at something may not re-send an update. Twice a second,
-- re-read info/status/vitals and refresh living creatures and every plate marked focused.
-- ARES-35 fix: true for a living creature / non-player character (not a player, not dead, not a server placeholder).
function PP_IsLivingCreature(PLATE)
	local info = PLATE.info or {};
	if (info.type ~= "character" or PP_IsOtherPlayer(info)) then
		return false;
	end
	if (PLATE.status and PLATE.status.state == "dead") then
		return false;
	end
	if (string.match(tostring(info.name or ""), "^[^|]+|[^|]*|[ADN]%d+ ~$")) then
		return false;
	end
	return true;
end

-- ARES-35 fix: keep a living creature's plate drawn (undo prominence 0 from a missing/false visible flag)
-- and make sure its health bar widget is shown once health data exists.
function PP_KeepCreatureVisible(PLATE)
	if (not PP_IsLivingCreature(PLATE)) then
		return;
	end
	if (PLATE.FRAME and PLATE.prominence) then
		PLATE.FRAME:SetParam("prominence", PLATE.prominence);
	end
	local v = PLATE.vitals;
	if (v and v.MaxHealth ~= nil and v.MaxHealth ~= 0 and PLATE.FULL_PLATE) then
		if (not PLATE.FULL_PLATE.VITALS.GROUP:IsVisible()) then
			PLATE.FULL_PLATE.VITALS.GROUP:Show(true);
		end
	end
end

local PP_FriendRefreshCount = 0;
function PP_RefreshPulse()
	-- ARES-35 fix: refresh the friends list every 10 seconds (it can be empty when first loaded).
	PP_FriendRefreshCount = PP_FriendRefreshCount + 1;
	if (PP_FriendRefreshCount >= 20 and Friends and Friends.GetList) then
		PP_FriendRefreshCount = 0;
		local list = Friends.GetList();
		if (list) then
			g_FriendsInfo = list;
		end
	end
	-- ARES-35 fix: create plates for nearby creatures that never sent ON_UI_ENTITY_AVAILABLE.
	if (Game.GetAvailableTargets) then
		for _, entityId in ipairs(Game.GetAvailableTargets() or {}) do
			local tag = tostring(entityId);
			if (not PP_IsSelf(entityId) and not w_PLATES[tag] and not w_ToRecycle[tag]) then
				local info = Game.GetTargetInfo(entityId);
				if (info and info.type == "character" and not PP_IsOtherPlayer(info)) then
					OnEntityAvailable({entityId = entityId});
				end
			end
		end
	end
	-- ARES-35: drop a plate that belongs to the local player, if one slipped through.
	for tag, PLATE in pairs(w_PLATES) do
		if (PLATE.entityId and PP_IsSelf(PLATE.entityId)) then
			PLATE_RecycleOut(PLATE);
		end
	end
	for _, PLATE in pairs(w_PLATES) do
		if (PLATE.entityId and PLATE.FRAME) then
			-- Note: do not read FRAME:HasFocus() here. These frames are never shown, so a false
			-- result would wrongly clear focus; focus is left to the OnGotFocus/OnLostFocus events.
			local info = PLATE.info or {};
			local creature = (info.type == "character" and not PP_IsOtherPlayer(info));
			if (PLATE.focus or creature) then
				local info2 = Game.GetTargetInfo(PLATE.entityId);
				if (info2) then
					PLATE.info = info2;
				end
				local status = Game.GetTargetStatus(PLATE.entityId);
				if (status) then
					PLATE.status = status;
				end
				local vitals = Game.GetTargetVitals(PLATE.entityId);
				if (vitals) then
					PLATE.vitals = vitals;
				end
				PLATE_UpdateConfiguration(PLATE, 0.2);
				PP_KeepCreatureVisible(PLATE);
				PLATE_UpdateLayout(PLATE); -- ARES-35 fix: keep relationship colors current
			end
		end
	end
end

function DisposePlates()
	-- discards excess plates from the recycling bin to free up memory
	local to_dispose = #w_RecycleBin - MIN_STANDBY_PLATES;
	if (to_dispose > 0) then
		to_dispose = math.ceil(to_dispose*.10);	-- shave off the excess 10%
		for i=1, to_dispose do
			local PLATE = w_RecycleBin[#w_RecycleBin];
			if (PLATE) then
				PLATE_Finalize(PLATE);
			end
			w_RecycleBin[#w_RecycleBin] = nil;
		end
	end
end

function ReleaseFocusedPlate()
	if (g_lastFocusedPlate) then
		PLATE_UpdateConfiguration(g_lastFocusedPlate, 0.4);
		g_lastFocusedPlate = nil;
	end
end

--tuff
function PlatesRangePulse()
	local check;
	for _,PLATE in pairs(w_PLATES) do
		if (PLATE.rangeSetting) then
			local visibleRange = io_RangeSettings[PLATE.rangeSetting].visibleRange;
			check = PLATE.isWithinRange;

			if (visibleRange > 0) then
				local pos = Game.GetTargetBounds(PLATE.entityId);
				if (pos) then
					PLATE.isWithinRange = (Vec3.Distance(Player.GetPosition(), pos) <= io_RangeSettings[PLATE.rangeSetting].visibleRange);
				else
					PLATE.isWithinRange = false;
				end
			else
				-- ARES-35 fix: 0m always means hidden, even if the plate was never in range yet.
				PLATE.isWithinRange = false;
			end
			
			if (check ~= PLATE.isWithinRange) then
				-- only update plate visibility if it comes within or goes out of range
				PLATE_UpdateConfiguration(PLATE, 0.2);
			end
		end
	end
end

function LoadFriendsList()
	

	-- Make sure friends list is up to date.
	g_FriendsInfo = Getmyfriends();
	if not g_FriendsInfo then
		callback(LoadFriendsList, nil, 1)--not ready yet, check again in a second
		return
	end

	
end

function LoadFriendsListPTS()
	
	
	g_FriendsInfoPTS = GetmyfriendsPTS();
	if not g_FriendsInfoPTS then
		callback(LoadFriendsListPTS, nil, 1)--not ready yet, check again in a second
		return
	end
end


function GetmyfriendsPTS(args)
	local friendslist = {}
	
	for i, friend in ipairs(args.friends) do
		friendslist[friend.player_name] = friend.player_name
	end
	








	return friendslist
end


function Getmyfriends()
	local friendslist = (Friends and Friends.GetList) and Friends.GetList() or {} -- ARES-35 fix: guard missing Friends API








	return friendslist
end



function SelectMediMode()
	local type = Player.GetCurrentArchtype();

	g_mediMode = MEDIMODES.NONE;

	if (type == "medic") then
		g_mediMode = MEDIMODES.MEDIC;
		
	elseif (type == "recon") then
		g_mediMode = MEDIMODES.SNIPER;
		
	elseif (type == "guardian") then
		g_mediMode = MEDIMODES.DRED;
		
	elseif (type == "berzerker") then
		g_mediMode = MEDIMODES.ASSAULT;

	elseif (type == "bunker") then
			g_mediMode = MEDIMODES.ENGINEER;
	end

	if (g_mediMode) then
		-- ARES-35 fix: Callback2 errors ("callback in progress") when Run is called on a cycle that already runs.
		if (not (CYCLE_MediModePulse.CB2 and CYCLE_MediModePulse.CB2:Pending())) then
			CYCLE_MediModePulse:Run(1);
		end
	else
		CYCLE_MediModePulse:Stop();
		MediModePulse();
	end
end

function MediModePulse()
	local pulse_dur = 1;
	local oldPatients = {};
	local currentPatients = {};
	local maxDist2 = io_MediModeMaxRange*io_MediModeMaxRange;
	local myPos = Player.GetPosition();
	local meditype = Player.GetCurrentArchtype();

for _,PLATE in pairs(w_PLATES) do
		if (g_mediMode and not PLATE.info.hostile) then
			-- score on proximity, injury, and relation
			local score = 0;

			-- base scoring
			if (PLATE.info.squad_member or isequal(PLATE.info.ownerId, g_myId)) then
				score = 200;
			elseif (PLATE.info.type == g_mediMode.patientType and not (g_mediMode.patientType == "deployable" and io_MediModeEngineer == c_MyDeployablesOnly)) or (meditype == "bunker" and PLATE.info.type == "character") then
				score = 100;

				if PLATE.info.isNpc and PLATE.info.type == "character" then
				if (PP_IsVisible(PLATE) and not miscoptions.io_medimode_npc) then
						score = 20;
					else
						score = 0;
					end
				end
				end
			

			if (score > 0 and PLATE.vitals.health_pct) then
				-- injury scoring
				if io_MediModeHealthThreshold ~= 1 and (PLATE.vitals.health_pct < io_MediModeHealthThreshold) then
					score = score * (1-PLATE.vitals.health_pct);
				else
					score = 0;
				end

				if (PLATE.focus) then
					-- you care about this man
					score = score * 2;
				else
					-- score by distance
					local pos = Game.GetTargetBounds(PLATE.ANCHOR:GetBoundEntity());
					if (pos) then
						local dPos = {x=pos.x-myPos.x, y=pos.y-myPos.y, z=pos.z-myPos.z};
						local dist2 = dPos.x*dPos.x + dPos.y*dPos.y + dPos.z*dPos.z;
						if (dist2 > maxDist2) then
							score = 0;
						else
							score = score * (.2 + .8/math.max(1,dist2*.1));
						end
					end
				end

				if (score > 0) then
					local patient = {score=score, PLATE=PLATE};
					currentPatients[#currentPatients + 1] = patient;
				end
			end
		end

		if (PLATE.inMediView) then
			oldPatients[PLATE.tag] = PLATE;
		end
	end

	-- pick the top N patients
	table.sort(currentPatients, SortPatients);
	local dur = 0.2;
	if (#currentPatients > 0) then
		for i = 1, math.min(g_maxPatients, #currentPatients) do
			local PLATE = currentPatients[i].PLATE;
			if (PLATE.inMediView and currentPatients[i].score > 0) then
				-- exclude from expiring list
				oldPatients[PLATE.tag] = nil;
			else
				-- add to mediview
				PLATE.inMediView = true;
				PLATE_UpdateConfiguration(PLATE, dur);
			end
			-- pulse injured portion
			PLATE.FULL_PLATE.VITALS.EMPTY:ParamTo("exposure", 1, pulse_dur/2);
			PLATE.FULL_PLATE.VITALS.EMPTY:QueueParam("exposure", -.25, pulse_dur/2);
		end
	end
	for _,PLATE in pairs(oldPatients) do
		-- remove from mediview
		PLATE.FULL_PLATE.VITALS.EMPTY:ParamTo("exposure", -0.6, pulse_dur/2);
		PLATE.inMediView = false;
		PLATE_UpdateConfiguration(PLATE, dur);
	end
end

function SortPatients(a,b)
	return (a.score > b.score);
end

-- ------------------------------------------
-- PLATE FUNCTIONS
-- ------------------------------------------
function PLATE_Construct()
	local FRAME = Component.CreateFrame("TrackingFrame");

	local PLATE = {
		FRAME = FRAME,
		ANCHOR = FRAME:GetAnchor(),
	};
	
	-- one time initialization
	PLATE.FRAME:SetBounds(-120, -80, 240, 230);   -- taller so the Restock "+" badge and Both rings below the plate are not cut off
	PLATE.FRAME:Show(false);
	PLATE.FRAME:SetScene("world");
	
	--PLATE.ANCHOR:SetParam("rotation",{axis={x=0,y=0,z=1}, angle=0});
	PLATE.ANCHOR:LookAt("screen");

	
	
	PLATE.FRAME:BindEvent("OnGotFocus", function()
		if (not PLATE.kill_start) then
			PLATE_OnGotFocus(PLATE);
		end
	end);

	PLATE.FRAME:BindEvent("OnLostFocus", function()
		if (not PLATE.kill_start) then
			PLATE_OnLostFocus(PLATE);
		end
	end);

	PLATE.FRAME:BindEvent("OnEdgeTrip", function(args)
		PLATE_OnEdgeTrip(PLATE, args);
	end);
	

	if g_induel or g_myTeamId or g_InPvP then
PLATE.style = miscoptions.io_PlateStyle_PVP;
else
PLATE.style = miscoptions.io_PlateStyle;
end
	
	
	PLATE_CreateElements(PLATE);

	return PLATE;
end

function PLATE_CreateElements(PLATE)
	if (PLATE.GROUP) then
		Component.RemoveWidget(PLATE.GROUP);
		PLATE.GROUP = nil;
	end

	local GROUP = nil;
if g_induel or g_myTeamId or g_InPvP then
GROUP = Component.CreateWidget(miscoptions.io_PlateStyle_PVP, PLATE.FRAME);
else
GROUP = Component.CreateWidget(miscoptions.io_PlateStyle, PLATE.FRAME);
end
	
	
	
	--local GROUP = Component.CreateWidget(miscoptions.io_PlateStyle, PLATE.FRAME);
	PLATE.GROUP = GROUP;
	
	PLATE.MIN_PLATE = {
		GROUP = GROUP:GetChild("min_plate"),
		TEXT = GROUP:GetChild("min_plate.text"),
		SHADOWT = GROUP:GetChild("min_plate.shadowt"),
		ART = MultiArt.Create(GROUP:GetChild("min_plate.art")),
		SHADOW = MultiArt.Create(GROUP:GetChild("min_plate.shadow")),
	};
	
	GROUP = PLATE.GROUP:GetChild("full_plate");
	PLATE.FULL_PLATE = {
		GROUP = GROUP,
		ICON = {
			GROUP = GROUP:GetChild("icon"),
			ART = MultiArt.Create(GROUP:GetChild("icon.art")),
			SHADOW = MultiArt.Create(GROUP:GetChild("icon.shadow")),
		},
		NAME = {
			GROUP = GROUP:GetChild("name"),
			TEXT = GROUP:GetChild("name.text"),
			SHADOW = GROUP:GetChild("name.shadow"),
		},
		LEVEL = {
			GROUP = GROUP:GetChild("level"),
			TEXT = GROUP:GetChild("level.text"),
			SHADOW = GROUP:GetChild("level.shadow"),
		},
		TITLE = {
			GROUP = GROUP:GetChild("title"),
			TEXT = GROUP:GetChild("title.text"),
			SHADOW = GROUP:GetChild("title.shadow"),
		},
		DEV_ICON = {
			GROUP = GROUP:GetChild("dev_icon"),
			ART = GROUP:GetChild("dev_icon.art"),
			SHADOW = GROUP:GetChild("dev_icon.shadow"),
		},
		MENTOR_ICON = {
			GROUP = GROUP:GetChild("mentor_icon"),
			ART = GROUP:GetChild("mentor_icon.art"),
			SHADOW = GROUP:GetChild("mentor_icon.shadow"),
		},
		VTEXT = {
			GROUP = GROUP:GetChild("vtext"),
			TEXT = GROUP:GetChild("vtext.text"),
			SHADOW = GROUP:GetChild("vtext.shadow"),
		},
		AFK = {
			GROUP = GROUP:GetChild("afk"),
			TEXT = GROUP:GetChild("afk.text"),
			SHADOW = GROUP:GetChild("afk.shadow"),
		},
				
	};
	
	GROUP = PLATE.FULL_PLATE.GROUP:GetChild("vitals");
	PLATE.FULL_PLATE.VITALS = {
		GROUP = GROUP,
		FILL = GROUP:GetChild("fill"),
		SHADOW = GROUP:GetChild("shadow"),
		--OVERFILL = GROUP:GetChild("overfill"),
		EMPTY = GROUP:GetChild("empty"),
		FLASH = GROUP:GetChild("flash"),
		DELTA = {
			GROUP = GROUP:GetChild("delta"),
			FILL = GROUP:GetChild("delta.fill"),
		},
	};
	
	-- only for iterating over to set opacity
	PLATE.SHADOWS = {
		MIN_ICON = PLATE.MIN_PLATE.SHADOW,
		MIN_TEXT = PLATE.MIN_PLATE.SHADOWT,
		NAME = PLATE.FULL_PLATE.NAME.SHADOW,
		TITLE = PLATE.FULL_PLATE.TITLE.SHADOW,
		ICON = PLATE.FULL_PLATE.ICON.SHADOW,
		DEV_ICON = PLATE.FULL_PLATE.DEV_ICON.SHADOW,
		MENTOR_ICON = PLATE.FULL_PLATE.DEV_ICON.SHADOW,
		LEVEL = PLATE.FULL_PLATE.LEVEL.SHADOW,
		VITALS = PLATE.FULL_PLATE.VITALS.SHADOW,
		VTEXT = PLATE.FULL_PLATE.VTEXT.SHADOW,
		AFK = PLATE.FULL_PLATE.AFK.SHADOW,
	};

 	PLATE.GROUP:Show(io_Enabled);
	PLATE.GROUP:SetDims("center-x:50%; bottom:50%; width:256; height:48;");
	PLATE.GROUP:SetParam("alpha", io_PlateAlpha);

	PLATE.MIN_PLATE.GROUP:SetParam("alpha", 0);
	PLATE.FULL_PLATE.GROUP:SetParam("alpha", 0);

	for _, SHADOW in pairs(PLATE.SHADOWS) do
		SHADOW:SetParam("alpha", io_ShadowAlpha);
	end

	PLATE.MIN_PLATE.SHADOW:SetParam("tint", "#000000");
	PLATE.FULL_PLATE.ICON.SHADOW:SetParam("tint", "#000000");

if g_induel or g_myTeamId or g_InPvP then
PLATE.style = miscoptions.io_PlateStyle_PVP;
else
PLATE.style = miscoptions.io_PlateStyle;
end
	
	--PLATE.style = miscoptions.io_PlateStyle;
end

function PLATE_Init(PLATE, entityId)
	assert(not PLATE.tag);

	PLATE.entityId = entityId;
	PLATE.tag = tostring(entityId);
	PLATE.isPowerup = nil;

	local rules;
	local info = Game.GetTargetInfo(PLATE.entityId) or {};
	local status = Game.GetTargetStatus(PLATE.entityId);
	if miscoptions.g_onpts then
	rules = PTSEntityRules.GetRules(info);
	else
	rules = EntityRules.GetRules(info);
	end

	


	PLATE.kill_start = nil;
	PLATE.kill_dur = nil;
	PLATE.isWithinRange = nil;
	PLATE.inMediView = false;
	PLATE.focus = false;
	
	PLATE.FRAME:Show(false);
		
	

if (PLATE.style ~= miscoptions.io_PlateStyle_PVP or PLATE.style ~= miscoptions.io_PlateStyle) then
		PLATE_CreateElements(PLATE);
	else
		-- reset visibility
		PLATE.GROUP:Show(io_Enabled);
		PLATE.GROUP:SetParam("alpha", io_PlateAlpha);

		PLATE.MIN_PLATE.GROUP:SetParam("alpha", 0);
		PLATE.FULL_PLATE.GROUP:SetParam("alpha", 0);

		for _, SHADOW in pairs(PLATE.SHADOWS) do
			SHADOW:SetParam("alpha", io_ShadowAlpha);
		end
	end



	if (w_PLATES[PLATE.tag]) then
		local PRE_PLATE = w_PLATES[PLATE.tag];
		error(PRE_PLATE.info.name.." ("..tostring(entityId)..") is already registered!");
	end
	w_PLATES[PLATE.tag] = PLATE;

	-- initialize frame
	local bindSuccess = PLATE.ANCHOR:BindToEntity(entityId, "FX_Head", false, true); -- ARES-35 port: same attach point as stock ARES-35 EntityPlates
	if (bindSuccess) then
		PLATE.ANCHOR:SetParam("translation", {x=0, y=0, z=0.2});
		PLATE.ANCHOR:SetParam("entity_bounds_offset", {x=0, y=0, z=0});
	else
		PLATE.ANCHOR:SetParam("translation", {x=0, y=0, z=0});
		PLATE.ANCHOR:SetParam("entity_bounds_offset", {x=0, y=0, z=1});
	end

	local bounds = Game.GetTargetBounds(entityId, true);
	
	if (bounds) then
		PLATE.prominence = (bounds.width+bounds.height+bounds.length)/6;
	else
		PLATE.prominence = 1;
	end
	
	
	PLATE.FRAME:SetFocalMode(true);
	PLATE.FRAME:SetParam("alpha", 1);
	PLATE.FRAME:SetParam("prominence", PLATE.prominence);
			

	-- create and bind map marker
	if (not PLATE.MAPMARKER and (rules.worldmap or rules.radar)) then
		PLATE.MAPMARKER = MapMarker.Create();
	end

	if (PLATE.MAPMARKER) then
		PLATE.MAPMARKER:BindToEntity(entityId);
		PLATE.MAPMARKER:GetIcon():SetParam("alpha", 1);

		PLATE.MAPMARKER:AddHandler("OnGotFocus", function()
			g_focused_MARKER = PLATE.MAPMARKER;
			MAP_INFO_GROUP:Show(true);
			if (PLATE.FULL_PLATE.VITALS.GROUP:IsVisible()) then
				Component.FosterWidget(PLATE.FULL_PLATE.VITALS.GROUP, MAP_INFO_VITALS);
				--MAP_INFO_VITALS:SetTarget(PLATE.FULL_PLATE.VITALS.GROUP);
			else
				MAP_INFO_VITALS:SetTarget(nil);
			end
			PLATE.FULL_PLATE.VITALS.GROUP:SetParam("alpha", 1);
			Component.FosterWidget(MAP_INFO_GROUP, PLATE.MAPMARKER:GetBody());
			MapInfo_Update(PLATE)
		end);

		PLATE.MAPMARKER:AddHandler("OnLostFocus", function()
			PLATE.FULL_PLATE.VITALS.GROUP:SetParam("alpha", 0);
			Component.FosterWidget(PLATE.FULL_PLATE.VITALS.GROUP, nil);
			if (g_focused_MARKER == PLATE.MAPMARKER) then
				MAP_INFO_GROUP:Show(false);
				g_focused_MARKER = nil;
			end
		end);
	end
	
	
	-- initialize cached data
	
	PLATE.info = {};
	PLATE.rules = nil;
	PLATE.status = {};
	PLATE.vitals = {};
	PLATE.icon = nil;
	PLATE.priority = PRIORITY_NONE;
	

if g_induel or g_myTeamId or g_InPvP then
PLATE.style = miscoptions.io_PlateStyle_PVP;
else
PLATE.style = miscoptions.io_PlateStyle;
end

	return PLATE;
end

-- ARES-35: recognise vendors that the Steam title-id list misses (for example Luau Larry).
-- A vendor is: a known vendor title id (rules.region "business"), a "vendor" icon, a vendor word in the
-- title, a known vendor name, or an NPC whose interact action is "vendor".
local PP_VENDOR_NAMES = {
	["luau larry"] = true,
};
local PP_VENDOR_WORDS = {"vendor", "merchant", "quartermaster", "bartender", "trader", "shopkeeper", "vending"};
function PP_IsVendor(info, rules, entityId)
	info = info or {};
	rules = rules or {};
	if (rules.region == "business" or rules.region == "vendor") then
		return true;
	end
	if (info.type ~= "character" or not info.isNpc or info.hostile) then
		return false;
	end
	if (PP_VENDOR_NAMES[string.lower(tostring(info.name or ""))]) then
		return true;
	end
	local title = string.lower(tostring(info.title or ""));
	for _, word in ipairs(PP_VENDOR_WORDS) do
		if (string.find(title, word, 1, true)) then
			return true;
		end
	end
	if (entityId and Player.GetInteracteeInfo) then
		local interactInfo = Player.GetInteracteeInfo(entityId); -- ARES-35: pcall does not exist here
		local ok = true;
		if (ok and interactInfo and interactInfo.interactType == "vendor") then
			return true;
		end
	end
	return false;
end

function PLATE_UpdateInfo(PLATE)
	local info = Game.GetTargetInfo(PLATE.entityId) or {};
	local rules;
	if miscoptions.g_onpts then
	rules = PTSEntityRules.GetRules(info);
	else
	rules = EntityRules.GetRules(info);
	end
	
	local name = PLATE.info.name
	
	if g_induel or g_myTeamId or g_InPvP then
PLATE.style = miscoptions.io_PlateStyle_PVP;
else
PLATE.style = miscoptions.io_PlateStyle;
end
	
	
	
	if (rules.name == "Crystite") then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.cyname);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.cyname);
	end

	
	if (name == "Small Health Powerup") then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_powerup_shp);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_powerup_shp);
		--PLATE.FULL_PLATE.NAME.TEXT:SetDims("center-x:50%")
	end
	
	if (name == "Health Powerup") then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_powerup_hp);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_powerup_hp);
	--	PLATE.FULL_PLATE.NAME.TEXT:SetDims("center-x:50%")
	end
	
	if (name == "Small Ammo Powerup") then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_powerup_sam);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_powerup_sam);
		--PLATE.FULL_PLATE.NAME.TEXT:SetDims("center-x:50%")
	end
	
	if (name == "Ammo Powerup") then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_powerup_am);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_powerup_am);
		--PLATE.FULL_PLATE.NAME.TEXT:SetDims("center-x:50%")
	end
	
	
	if name == "Shell Fragments" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_0);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_0);
	end
	
	if name == "Bone Fragments" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_1);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_1);
	end
	
	if name == "Biomass Samples" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_2);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_2);
	end
	
	if name == "Crystatic Biofluids" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_3);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_3);
	end
	
	if name == "Iron Ore" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_4);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_4);
	end
	
	if name == "Tungsten Ore" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_5);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_5);
	end
	
	if name == "Titanium Ore" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_6);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_6);
	end
	
	if name == "Uranium Ore" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_7);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_7);
	end
	
	if name == "Melded Chitin Fragment" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_8);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_8);
	end
	
	if name == "Melded Blood Sample" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_9);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_9);
	end
	
	if name == "Melded Muscle Tissue" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_10);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_10);
	end
	
	if name == "Melded DNA Solution" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_11);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_11);
	end
	
	if name == "Supercharge!" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_scharge);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_scharge);
	end

	
	if name == "Damage Up!" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_dmgup);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_dmgup);
	end
	
	if name == "Refresh!" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_refresh);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_refresh);
	end
	

	if (rules.title) then
		PLATE.FULL_PLATE.TITLE.TEXT:SetText(rules.title);
		PLATE.FULL_PLATE.TITLE.SHADOW:SetText(rules.title);
		PLATE.FULL_PLATE.TITLE.GROUP:Show(true);
	else
		PLATE.FULL_PLATE.TITLE.GROUP:Show(false);
	end

	
	-- ARES-35 fix: other players never show a level (ARES-35 is 0.7, before player levels existed).
	-- NPCs/enemies keep their level; use info.level when info.effective_level is missing so SetText gets a string.
	local pp_is_other_player = PP_IsOtherPlayer(info);
	if (info.level and info.level > 0 and not pp_is_other_player) then
		local pp_level_text = tostring(info.effective_level or info.level);
		PLATE.FULL_PLATE.LEVEL.TEXT:SetText(pp_level_text);
		PLATE.FULL_PLATE.LEVEL.SHADOW:SetText(pp_level_text);
		PLATE.FULL_PLATE.LEVEL.GROUP:Show(true);
	else
		PLATE.FULL_PLATE.LEVEL.GROUP:Show(false);
		end
		
	

	if miscoptions.g_onpts then
		local myTeamId = Player.GetTeamId()
		if (g_InPvP and info.pvp_rank) or (myTeamId and info.teamId and not isequal(myTeamId, info.teamId)) then
		PLATE.FULL_PLATE.LEVEL.TEXT:SetText("<" .. info.pvp_rank + 1 .. ">");
		PLATE.FULL_PLATE.LEVEL.SHADOW:SetText("<" .. info.pvp_rank + 1 .. ">");
		PLATE.FULL_PLATE.LEVEL.GROUP:Show(true);
		elseif (info.level and info.level > 0) and (info.type == "character" and not info.isNpc) then
			if (info.elite_level or 0) > 0 then -- ARES-35 port: guard nil elite_level
		PLATE.FULL_PLATE.LEVEL.TEXT:SetText(info.level.."+"..info.elite_level);
		PLATE.FULL_PLATE.LEVEL.SHADOW:SetText(info.level.."+"..info.elite_level);
		PLATE.FULL_PLATE.LEVEL.GROUP:Show(true);
		else
		PLATE.FULL_PLATE.LEVEL.TEXT:SetText(info.level);
		PLATE.FULL_PLATE.LEVEL.SHADOW:SetText(info.level);
		PLATE.FULL_PLATE.LEVEL.GROUP:Show(true);
		end
		end
		if (info.isNpc and info.hostile) then
		if (info.scaling_level or 0) >= 2 then -- ARES-35 port: guard nil scaling_level 
		PLATE.FULL_PLATE.LEVEL.TEXT:SetText(info.level .. " +" .. info.scaling_level);
		PLATE.FULL_PLATE.LEVEL.SHADOW:SetText(info.level .. " +" .. info.scaling_level);
		PLATE.FULL_PLATE.LEVEL.GROUP:Show(true);
		end
		end
		end
		

	
	if (rules.use_icon) then
		if miscoptions.g_onpts then
		PLATE.icon = {use_icon=rules.use_icon, texture=rules.texture, region=rules.region, icon_id=rules.icon_id};
		else
		PLATE.icon = {use_icon=rules.use_icon, texture=rules.texture, region=rules.region, icon_url=rules.icon_url};
		end
		SetIconVisuals(PLATE.MIN_PLATE.ART, rules);
		SetIconVisuals(PLATE.MIN_PLATE.SHADOW, rules);
		SetIconVisuals(PLATE.FULL_PLATE.ICON.ART, rules);
		SetIconVisuals(PLATE.FULL_PLATE.ICON.SHADOW, rules);
		PLATE.MIN_PLATE.GROUP:Show(true);
		PLATE.FULL_PLATE.ICON.GROUP:Show(true);
	else
		PLATE.icon = nil;
		PLATE.MIN_PLATE.GROUP:Show(false);
		PLATE.FULL_PLATE.ICON.GROUP:Show(false);
	end
	
	-- ARES-35: vendors that the title list missed (for example Luau Larry) get the same $ icon as regular vendors.
	if (PP_IsVendor(info, rules, PLATE.entityId) and not (PLATE.icon and (rules.region == "business" or rules.region == "vendor"))) then
		local vendorIcon = {use_icon=true, texture="icons", region="business"};
		PLATE.icon = vendorIcon;
		SetIconVisuals(PLATE.MIN_PLATE.ART, vendorIcon);
		SetIconVisuals(PLATE.MIN_PLATE.SHADOW, vendorIcon);
		SetIconVisuals(PLATE.FULL_PLATE.ICON.ART, vendorIcon);
		SetIconVisuals(PLATE.FULL_PLATE.ICON.SHADOW, vendorIcon);
		PLATE.MIN_PLATE.GROUP:Show(true);
		PLATE.FULL_PLATE.ICON.GROUP:Show(true);
	end

	if (info.hostile and not PP_IsOtherPlayer(info)) then
		if not miscoptions.io_hidenmeonfp then
		PLATE.FULL_PLATE.ICON.GROUP:Show(true);
		else
		PLATE.FULL_PLATE.ICON.GROUP:Show(false);
		end
		if miscoptions.io_ptsicon then
			PLATE.MIN_PLATE.ART:SetTexture("MapMarkerSimple", "enemy");
			PLATE.MIN_PLATE.SHADOW:SetTexture("MapMarkerSimple", "enemy");
			PLATE.FULL_PLATE.ICON.ART:SetTexture("MapMarkerSimple", "enemy");
			PLATE.FULL_PLATE.ICON.SHADOW:SetTexture("MapMarkerSimple", "enemy");
		else
			PP_SetTextureSafe(PLATE.MIN_PLATE.ART, rules.texture, rules.region);
			PP_SetTextureSafe(PLATE.MIN_PLATE.SHADOW, rules.texture, rules.region);
			PP_SetTextureSafe(PLATE.FULL_PLATE.ICON.ART, rules.texture, rules.region);
			PP_SetTextureSafe(PLATE.FULL_PLATE.ICON.SHADOW, rules.texture, rules.region);
	end
	
		end
		
	if (info.type == "loot") then
		PLATE.FULL_PLATE.VTEXT.GROUP:Show(false)
		PLATE.FULL_PLATE.AFK.GROUP:Show(false)
	end
	

	
	if (info.isDev) then
		PLATE.FULL_PLATE.DEV_ICON.GROUP:Show(true);
	else
		PLATE.FULL_PLATE.DEV_ICON.GROUP:Show(false);
	end

	if (info.isMentor) then
		PLATE.FULL_PLATE.MENTOR_ICON.GROUP:Show(true);
	else
		PLATE.FULL_PLATE.MENTOR_ICON.GROUP:Show(false);
	end
	
	
	
	local vitals = Game.GetTargetVitals(PLATE.entityId) or {};
	if (vitals.MaxHealth ~= nil and vitals.MaxHealth ~= 0) then
		PLATE.FULL_PLATE.VITALS.GROUP:Show(true);
	else
		PLATE.FULL_PLATE.VITALS.GROUP:Show(false);
	end
	
	
	
	-- marker set up
	if (PLATE.MAPMARKER) then
		PLATE.MAPMARKER:SetTitle(rules.name);
		PLATE.MAPMARKER:SetSubtitle(rules.title);

		local ICON = PLATE.MAPMARKER:GetIcon();
		if (not PLATE.MAPMARKER.texture_override) then
			SetIconVisuals(ICON, rules)
		end
		local scale = math.ceil(65 * rules.marker_scale);
		ICON:SetDims("width:" .. scale .. "%; height:" .. scale .. "%");

		--PLATE.MAPMARKER:ShowOnWorldMap(rules.worldmap, rules.min_zoom, rules.max_zoom);
		
		
		PLATE.MAPMARKER:ShowOnWorldMap(false);	
		PLATE.MAPMARKER:ShowOnRadar(rules.radar);
		PLATE.MAPMARKER:SetRadarEdgeMode(rules.edge_mode);
	end

	-- priority settings
	if (info.squad_member) then
		PLATE.priority = PRIORITY_HIGH;
	elseif (info.hostile or (info.type == "character" and not info.isNpc)) then
		PLATE.priority = PRIORITY_MEDIUM;
	else
		PLATE.priority = PRIORITY_LOW;
	end
	
		

	-- increased visibility settings
	if (rules.region == "business" or PP_IsVendor(info, rules, PLATE.entityId)) then
		PLATE.rangeSetting = "VENDORS";
	elseif (rules.region == "glider") then
		PLATE.rangeSetting = "GLIDER_PADS";
	elseif (rules.region == "battleframe_station") then
		PLATE.rangeSetting = "BATTLEFRAME_STATIONS";
	elseif (ARES_ITEMS[rules.name]) then
		PLATE.rangeSetting = "ARES_ITEMS";
	elseif (info.type == "loot") then
		PLATE.rangeSetting = "LOOT";
	elseif (rules.DeployablePowerups) then
		PLATE.rangeSetting = "POWERUPS";
	elseif (rules.name == "SIN Imprint") then
		PLATE.rangeSetting = "SIN_IMPRINTS";
	elseif (rules.name == "Melding Fragment Arcfolder") then
		PLATE.rangeSetting = "ARCPORT";
	elseif (rules.region == "forge") then
		PLATE.rangeSetting = "GARAGE";
	else
		PLATE.rangeSetting = nil;
	end


	
	
	
	PLATE.info = info;
	PLATE.rules = rules;
	
	PLATE_UpdateLayout(PLATE);
	PLATE_UpdateVisibility(PLATE);
end

-- ARES-35 fix: fonts that exist in the ARES-35 skin, and a fallback for sizes that do not exist.
local PP_FONTS = {
	UbuntuRegular_7=true, UbuntuRegular_8=true, UbuntuRegular_9=true, UbuntuRegular_10=true, UbuntuRegular_11=true, UbuntuRegular_13=true,
	UbuntuMedium_7=true, UbuntuMedium_8=true, UbuntuMedium_9=true, UbuntuMedium_10=true, UbuntuMedium_11=true, UbuntuMedium_12=true, UbuntuMedium_14=true,
	UbuntuBold_7=true, UbuntuBold_8=true, UbuntuBold_9=true, UbuntuBold_10=true, UbuntuBold_11=true, UbuntuBold_13=true,
	Demi_7=true, Demi_8=true, Demi_9=true, Demi_10=true, Demi_11=true, Demi_12=true, Demi_13=true,
	Bold_7=true, Bold_8=true, Bold_9=true, Bold_10=true, Bold_11=true, Bold_13=true,
	Wide_7=true, Wide_8=true, Wide_10=true, Wide_10B=true, Wide_11=true, Wide_13=true, Wide_15B=true,
};
function PP_FixFont(name)
	name = tostring(name or "");
	-- slider values can arrive as 9.0; turn "UbuntuRegular_9.0" into "UbuntuRegular_9"
	name = string.gsub(name, "%.(%d+)$", "");
	-- ARES-35 fix: the log keeps reporting "Unable to find font 'ubunturegular_9'" and the text falls back to a
	-- small ugly font, so use UbuntuBold (the font stock ARES-35 EntityPlates uses) instead of UbuntuRegular.
	name = string.gsub(name, "^UbuntuRegular", "UbuntuBold");
	name = string.gsub(name, "^ubunturegular", "UbuntuBold");
	if (PP_FONTS[name]) then
		return name;
	end
	-- ignore upper/lower case differences
	local lname = string.lower(name);
	for known in pairs(PP_FONTS) do
		if (string.lower(known) == lname) then
			return known;
		end
	end
	local fam, size = string.match(name, "^(.-)_(%d+)$");
	size = tonumber(size) or 9;
	if (fam) then
		for _, try in ipairs({size - 1, size + 1, size - 2, 9, 10, 8}) do
			local cand = fam .. "_" .. tostring(try);
			if (PP_FONTS[cand]) then
				return cand;
			end
		end
	end
	return "UbuntuBold_9";
end

-- ARES-35 fix: on ARES-35 creatures (Aranha Worker, Skiver, ...) are reported as type "character" with
-- isNpc = false, just like real players. Real players always carry their battleframe, so a "character"
-- without a battleframe/frame that is not an NPC is treated as an enemy creature, not as a player.
PP_IsOtherPlayer = function(info)
	if (not info or info.type ~= "character" or info.isNpc) then
		return false;
	end
	if (info.battleframe or info.frame_url or info.frame) then
		return true;
	end
	-- ARES-35 fix: no battleframe means it is a creature, even if it is not hostile right now.
	return false;
end

-- ARES-35 fix: treat a missing status.visible as visible, so a plate is not hidden just because
-- ARES-35 did not fill in that field.
PP_IsVisible = function(PLATE)
	return (not PLATE.status) or PLATE.status.visible ~= false;
end

function PLATE_UpdateLayout(PLATE)
	-- updates layout/colors for visible elements
	local rules = PLATE.rules;
	if (not rules) then
		return;
	end
	
		if g_induel or g_myTeamId or g_InPvP then
PLATE.style = miscoptions.io_PlateStyle_PVP;
else
PLATE.style = miscoptions.io_PlateStyle;
end
			
	local has_name = PLATE.FULL_PLATE.NAME.GROUP:IsVisible();
	local has_title = PLATE.FULL_PLATE.TITLE.GROUP:IsVisible();
	local has_dev_icon = PLATE.FULL_PLATE.DEV_ICON.GROUP:IsVisible();
	local has_mentor_icon = PLATE.FULL_PLATE.MENTOR_ICON.GROUP:IsVisible();
	local has_icon = PLATE.FULL_PLATE.ICON.GROUP:IsVisible();
	local has_level = PLATE.FULL_PLATE.LEVEL.GROUP:IsVisible();
	local has_vitals = PLATE.FULL_PLATE.VITALS.GROUP:IsVisible();
	local has_afk = PLATE.FULL_PLATE.AFK.GROUP:IsVisible();
	
	
	if miscoptions.g_onpts then
	fontname = "" .. io_GlobalOptions.font_type_name .. "_" .. tostring(math.floor(tonumber(io_GlobalOptions.font_size_name) or 9)) .. ""
	fontlevel = "" .. io_GlobalOptions.font_type_level .. "_" .. tostring(math.floor(tonumber(io_GlobalOptions.font_size_level) or 9)) .. ""
	fonttitle = "" .. io_GlobalOptions.font_type_title .. "_" .. tostring(math.floor(tonumber(io_GlobalOptions.font_size_title) or 9)) .. ""
	fontafk = "" .. io_GlobalOptions.font_type_afk .. "_" .. tostring(math.floor(tonumber(io_GlobalOptions.font_size_afk) or 9)) .. ""
	fonthp = "" .. io_GlobalOptions.font_type_hp .. "_" .. tostring(math.floor(tonumber(io_GlobalOptions.font_size_hp) or 9)) .. ""
	
	else
	fontname = "" .. io_GlobalOptions.font_type_name .. "_" .. io_GlobalOptions.font_size_name .. ""
	fontlevel = "" .. io_GlobalOptions.font_type_level .. "_" .. io_GlobalOptions.font_size_level .. ""
	fonttitle = "" .. io_GlobalOptions.font_type_title .. "_" .. io_GlobalOptions.font_size_title .. ""
	fontafk = "" .. io_GlobalOptions.font_type_afk .. "_" .. io_GlobalOptions.font_size_afk .. ""
	fonthp = "" .. io_GlobalOptions.font_type_hp .. "_" .. io_GlobalOptions.font_size_hp .. ""
	end
	
	-- ARES-35 fix: make sure every font name exists in the ARES-35 skin (e.g. there is no UbuntuRegular_12),
	-- otherwise the text falls back and the log fills with "Unable to find font" warnings.
	fontname = PP_FixFont(fontname);
	fontlevel = PP_FixFont(fontlevel);
	fonttitle = PP_FixFont(fonttitle);
	fontafk = PP_FixFont(fontafk);
	fonthp = PP_FixFont(fonthp);

	if fontname == "Wide_9" then 
	fontname = "Wide_10"
	end
	
	if fontname == "Wide_12" then
	fontname = "Wide_11"
	end

	if fontlevel == "Wide_9" then 
	fontlevel = "Wide_10"
	end
	
	if fontlevel == "Wide_12" then
	fontlevel = "Wide_11"
	end

	if fonttitle == "Wide_9" then 
	fonttitle = "Wide_10"
	end
	
	if fonttitle == "Wide_12" then
	fonttitle = "Wide_11"
	end

	if fontafk == "Wide_9" then 
	fontafk = "Wide_10"
	end
	
	if fontafk == "Wide_12" then
	fontafk = "Wide_11"
	end

	if fonthp == "Wide_9" then 
	fonthp = "Wide_10"
	end
	
	if fonthp == "Wide_12" then
	fonthp = "Wide_11"
	end

	

	if (PLATE.style == c_Modern) then
		local offset = 110;
		
		if (PLATE.info.type == "character" and not PLATE.info.isNpc) then
		offset = miscoptions.io_offset ;
		end
	

		if PLATE.info.type == "character" then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset .. "; width:_;");
		
		if (has_name) then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset .. "; width:_;");
		end
		
		if (has_afk) then
		PLATE.FULL_PLATE.AFK.GROUP:SetDims("left:" .. offset + 15 .. "; width:_;");
		end

		if (has_icon) then
			PLATE.FULL_PLATE.ICON.GROUP:SetDims("right:" .. offset - 2 .. "; width:_;");
		end
		
		if (has_dev_icon) then
			PLATE.FULL_PLATE.DEV_ICON.GROUP:SetDims("right:" .. offset - 6 .. "; width:_;");
		end
		
		if (has_mentor_icon) then
			PLATE.FULL_PLATE.MENTOR_ICON.GROUP:SetDims("right:" .. offset - 7 .. "; width:_;");
		end
		
		if (has_title) then
		PLATE.FULL_PLATE.TITLE.GROUP:SetDims("left:" .. offset .. "; width:_;");
		end

		
		if (has_level) then
			PLATE.FULL_PLATE.LEVEL.GROUP:SetDims("right:" .. offset - 23 .. "; width:_;");
		end
		else 
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset - 40 .. "; width:_;");
		end
		
		
elseif (PLATE.style == c_Tenths) then

		
		local offset = 110;
		
		if (PLATE.info.type == "character" and not PLATE.info.isNpc) then
		offset = miscoptions.io_offset ;
		end
	

		if PLATE.info.type == "character" then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset .. "; width:_;");
		
		if (has_name) then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset .. "; width:_;");
		end
		
		if (has_afk) then
		PLATE.FULL_PLATE.AFK.GROUP:SetDims("left:" .. offset + 15 .. "; width:_;");
		end

		if (has_icon) then
			PLATE.FULL_PLATE.ICON.GROUP:SetDims("right:" .. offset - 2 .. "; width:_;");
		end
		
		if (has_dev_icon) then
			PLATE.FULL_PLATE.DEV_ICON.GROUP:SetDims("right:" .. offset - 6 .. "; width:_;");
		end
		
		if (has_mentor_icon) then
			PLATE.FULL_PLATE.MENTOR_ICON.GROUP:SetDims("right:" .. offset - 7 .. "; width:_;");
		end
		
		if (has_title) then
		PLATE.FULL_PLATE.TITLE.GROUP:SetDims("left:" .. offset .. "; width:_;");
		end

		
		if (has_level) then
			PLATE.FULL_PLATE.LEVEL.GROUP:SetDims("right:" .. offset - 23 .. "; width:_;");
		end
		else 
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset - 40 .. "; width:_;");

		end
		
		
		
	elseif (PLATE.style == c_Beta) then
		local offset = 110;
		
		if (PLATE.info.type == "character" and not PLATE.info.isNpc) then
		offset = miscoptions.io_offset ;
		end
	

		if PLATE.info.type == "character" then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset .. "; width:_;");
		
		if (has_name) then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset .. "; width:_;");
		end
		
		if (has_afk) then
		PLATE.FULL_PLATE.AFK.GROUP:SetDims("left:" .. offset + 15 .. "; width:_;");
		end

		if (has_icon) then
			PLATE.FULL_PLATE.ICON.GROUP:SetDims("right:" .. offset - 2 .. "; width:_;");
		end
		
		if (has_dev_icon) then
			PLATE.FULL_PLATE.DEV_ICON.GROUP:SetDims("right:" .. offset - 6 .. "; width:_;");
		end
		
		if (has_mentor_icon) then
			PLATE.FULL_PLATE.MENTOR_ICON.GROUP:SetDims("right:" .. offset - 7 .. "; width:_;");
		end
		
		if (has_title) then
		PLATE.FULL_PLATE.TITLE.GROUP:SetDims("left:" .. offset .. "; width:_;");
		end

		
		if (has_level) then
			PLATE.FULL_PLATE.LEVEL.GROUP:SetDims("right:" .. offset - 23 .. "; width:_;");
		end
		else 
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset - 40 .. "; width:_;");
		end
		
		
		elseif (PLATE.style == c_SlimHP) then
		local offset = 110;
		
		if (PLATE.info.type == "character" and not PLATE.info.isNpc) then
		offset = miscoptions.io_offset ;
		end
	

		if PLATE.info.type == "character" then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset .. "; width:_;");
		
		if (has_name) then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset .. "; width:_;");
		end
		
		if (has_afk) then
		PLATE.FULL_PLATE.AFK.GROUP:SetDims("left:" .. offset + 15 .. "; width:_;");
		end

		if (has_icon) then
			PLATE.FULL_PLATE.ICON.GROUP:SetDims("right:" .. offset - 2 .. "; width:_;");
		end
		
		if (has_dev_icon) then
			PLATE.FULL_PLATE.DEV_ICON.GROUP:SetDims("right:" .. offset - 6 .. "; width:_;");
		end
		
		if (has_mentor_icon) then
			PLATE.FULL_PLATE.MENTOR_ICON.GROUP:SetDims("right:" .. offset - 7 .. "; width:_;");
		end
		
		if (has_title) then
		PLATE.FULL_PLATE.TITLE.GROUP:SetDims("left:" .. offset .. "; width:_;");
		end

		
		if (has_level) then
			PLATE.FULL_PLATE.LEVEL.GROUP:SetDims("right:" .. offset - 23 .. "; width:_;");
		end
		else 
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("left:" .. offset - 40 .. "; width:_;");
		end


	end
	

	-- colors
	
	
	
	if (PLATE.info.type == "character" and not PLATE.info.isNpc) then
		PLATE.FRAME:SetBounds(-120, -80, 240, miscoptions.io_platemove);
		end
		
		
	

	
	local inplatoon = ((PP_IsSquadMate(PLATE.info) and (false --[[ARES-35 port: no Platoon API on ARES-35]])))
	local fora = (PP_IsArmyMate(PLATE.info) or (IsOnFriendsList(PLATE.info.name) or IsOnFriendsListPTS(PLATE.info.name)))
	if (has_name) then
	

	
		PLATE.FULL_PLATE.NAME.TEXT:SetFont(fontname)
		PLATE.FULL_PLATE.NAME.SHADOW:SetFont(fontname)
		
		PLATE.FULL_PLATE.AFK.TEXT:SetFont(fontafk)
		PLATE.FULL_PLATE.AFK.SHADOW:SetFont(fontafk)
		
			
			PLATE.FULL_PLATE.AFK.TEXT:SetTextColor((io_ColorSettings.name == "relationship" and io_RelationshipColors[rules.relationship])
			or (io_ColorSettings.health_bar == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));
			
			
	local name_color = ((io_ColorSettings.name == "relationship" and io_RelationshipColors[rules.relationship])
		or (io_ColorSettings.name == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));
		
		
		if PLATE.info.type == "loot" then
		PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors[rules.relationship]);
		end
		
		if (PP_IsSquadMate(PLATE.info)) then
			PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(name_color);
			end
			if (inplatoon) then
			PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(name_color);
			end
			if not PP_IsSquadMate(PLATE.info) then
			PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(name_color);
			end
			
		
end

	if (has_title) then
		PLATE.FULL_PLATE.TITLE.TEXT:SetTextColor((io_ColorSettings.title == "relationship" and io_RelationshipColors[rules.relationship])
			or (io_ColorSettings.title == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));
			
			PLATE.FULL_PLATE.TITLE.TEXT:SetFont(fonttitle)
			PLATE.FULL_PLATE.TITLE.SHADOW:SetFont(fonttitle)
	end

	if (has_level) then
		PLATE.FULL_PLATE.LEVEL.TEXT:SetFont(fontlevel)
		PLATE.FULL_PLATE.LEVEL.SHADOW:SetFont(fontlevel)
	
		PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor((io_ColorSettings.level == "relationship" and io_RelationshipColors[rules.relationship])
			or (io_ColorSettings.level == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));
			
			
	end

	if (has_vitals) then
		PLATE.FULL_PLATE.VITALS.FILL:SetParam("tint", (io_ColorSettings.health_bar == "relationship" and io_RelationshipColors[rules.relationship])
			or (io_ColorSettings.health_bar == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));
			PLATE.FULL_PLATE.VTEXT.TEXT:SetTextColor((io_ColorSettings.health_bar == "relationship" and io_RelationshipColors[rules.relationship])
			or (io_ColorSettings.health_bar == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));
			
			PLATE.FULL_PLATE.VTEXT.TEXT:SetFont(fonthp)
			PLATE.FULL_PLATE.VTEXT.SHADOW:SetFont(fonthp)
	end

	
	if (has_icon or PLATE.MAPMARKER) then
		local icon_color = (io_ColorSettings.icon == "relationship" and io_RelationshipColors[rules.relationship])
			or (io_ColorSettings.icon == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship]));
			
			
			
		if (PLATE.MAPMARKER) then -- ARES-35: some plates (friendly NPCs like vendors) have no map marker
			PLATE.MAPMARKER:GetIcon():SetParam("tint", icon_color);
		end
		PLATE.MIN_PLATE.TEXT:SetTextColor((io_ColorSettings.icon == "relationship" and io_RelationshipColors[rules.relationship])
			or (io_ColorSettings.icon == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));
			
			PLATE.MIN_PLATE.TEXT:SetFont(fontafk)
			
	
		if (PP_IsSquadMate(PLATE.info) and not fora) then
			if true then -- ARES-35 fix: squad color also on the name and health bar, not only the icon
			PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.squad);
			PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.squad);
			else
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.squad);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.squad);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.squad);
				PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.squad);
				PLATE.FULL_PLATE.VITALS.FILL:SetParam("tint", io_RelationshipColors.squad);
				PLATE.FULL_PLATE.TITLE.TEXT:SetTextColor(io_RelationshipColors.squad);
				PLATE.FULL_PLATE.VTEXT.TEXT:SetTextColor(io_RelationshipColors.squad);
				PLATE.FULL_PLATE.AFK.TEXT:SetTextColor(io_RelationshipColors.squad);
			end
			
			
		if (inplatoon and not fora) then
			if miscoptions.io_budley then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.platoon);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.VITALS.FILL:SetParam("tint", io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.TITLE.TEXT:SetTextColor(io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.VTEXT.TEXT:SetTextColor(io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.AFK.TEXT:SetTextColor(io_RelationshipColors.platoon);
				else
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.platoon);
			PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.platoon);
			end
			end
			end
			
			
			if not PP_IsSquadMate(PLATE.info) then
			PLATE.MIN_PLATE.ART:SetParam("tint", icon_color);
			PLATE.FULL_PLATE.ICON.ART:SetParam("tint", icon_color);
			end
			
			if (((PP_IsSquadMate(PLATE.info) and not (false --[[ARES-35 port: no Platoon API on ARES-35]]))) and fora) then
			if  miscoptions.io_budley then
				if miscoptions.io_ShowInsquad  then
				if PP_IsArmyMate(PLATE.info) then
					PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.army);
				elseif (IsOnFriendsList(PLATE.info.name) or IsOnFriendsListPTS(PLATE.info.name)) then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.friend);
				end
				else
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.squad);
				end
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.squad);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.squad);
				PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.squad);
				PLATE.FULL_PLATE.VITALS.FILL:SetParam("tint", io_RelationshipColors.squad);
				PLATE.FULL_PLATE.TITLE.TEXT:SetTextColor(io_RelationshipColors.squad);
				PLATE.FULL_PLATE.VTEXT.TEXT:SetTextColor(io_RelationshipColors.squad);
				PLATE.FULL_PLATE.AFK.TEXT:SetTextColor(io_RelationshipColors.squad);
			else
			PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.squad);
			PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.squad);
			end
			end
			
			if (((PP_IsSquadMate(PLATE.info) and (false --[[ARES-35 port: no Platoon API on ARES-35]]))) and fora) then
			if  miscoptions.io_budley then
				if miscoptions.io_ShowInsquad  then
				if PP_IsArmyMate(PLATE.info) then
					PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.army);
				elseif (IsOnFriendsList(PLATE.info.name) or IsOnFriendsListPTS(PLATE.info.name)) then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.friend);
				end
				else
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.platoon);
				end
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.platoon);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.VITALS.FILL:SetParam("tint", io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.TITLE.TEXT:SetTextColor(io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.VTEXT.TEXT:SetTextColor(io_RelationshipColors.platoon);
				PLATE.FULL_PLATE.AFK.TEXT:SetTextColor(io_RelationshipColors.platoon);
			else
			PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.platoon);
			PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.platoon);
			end
			end
			
			

			
			if PP_IsArmyMate(PLATE.info) and not (PP_IsSquadMate(PLATE.info) or inplatoon) then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.army);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.army);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.army);
				PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.army);
				PLATE.FULL_PLATE.VITALS.FILL:SetParam("tint", io_RelationshipColors.army);
				PLATE.FULL_PLATE.TITLE.TEXT:SetTextColor(io_RelationshipColors.army);
				PLATE.FULL_PLATE.VTEXT.TEXT:SetTextColor(io_RelationshipColors.army);

			end
			

			
		if (PLATE.MAPMARKER and PP_IsSquadMate(PLATE.info)) and not inplatoon then
			PLATE.MAPMARKER:GetIcon():SetParam("tint", io_RelationshipColors.squad);
			end
		if inplatoon then
			PLATE.MAPMARKER:GetIcon():SetParam("tint", io_RelationshipColors.platoon);
			end
		

		
		
			
		if (PLATE.MAPMARKER and PLATE.info.type == "loot") then
				PLATE.MAPMARKER:ShowOnWorldMap(false);
			
				if lootoptions.io_lootmap then
				PLATE.MAPMARKER:ShowOnRadar(true);
				if 	(rules.relationship == "salvage" and lootoptions.io_disablesalvage) then
						PLATE.MAPMARKER:ShowOnRadar(false);
				elseif (rules.relationship == "common" and lootoptions.io_disablecommon) then
						PLATE.MAPMARKER:ShowOnRadar(false);
				elseif (rules.relationship == "uncommon" and lootoptions.io_disableuncommon) then
						PLATE.MAPMARKER:ShowOnRadar(false);
				elseif (rules.relationship == "rare" and lootoptions.io_disablerare)  then
						PLATE.MAPMARKER:ShowOnRadar(false);
				elseif (rules.relationship == "epic" and lootoptions.io_disableepic) then
						PLATE.MAPMARKER:ShowOnRadar(false);
				end
				end
				end
		
			

			if rules.name == "skuly" then
			if miscoptions.io_show_skuly then
			if not ((IsOnFriendsList(PLATE.info.name) or IsOnFriendsListPTS(PLATE.info.name)) or PP_IsSquadMate(PLATE.info) or PP_IsArmyMate(PLATE.info)) then
			PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.me);
			PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.assault);
			PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.assault);
			PLATE.FULL_PLATE.VITALS.FILL:SetParam("tint", io_RelationshipColors.hostile);
			PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.hostile);
			PLATE.FULL_PLATE.TITLE.TEXT:SetTextColor(io_RelationshipColors.hostile);
			PLATE.FULL_PLATE.VTEXT.TEXT:SetTextColor(io_RelationshipColors.army);
			end
			end
			end
			
			
			if ((IsOnFriendsList(PLATE.info.name) or IsOnFriendsListPTS(PLATE.info.name)) and not (PP_IsArmyMate(PLATE.info) or PP_IsSquadMate(PLATE.info))) then
			if true then -- ARES-35 fix: friend color also on the name and health bar, not only the icon
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.friend);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.friend);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.friend);
				PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.friend);
				PLATE.FULL_PLATE.VITALS.FILL:SetParam("tint", io_RelationshipColors.friend);
				PLATE.FULL_PLATE.TITLE.TEXT:SetTextColor(io_RelationshipColors.friend);
				PLATE.FULL_PLATE.VTEXT.TEXT:SetTextColor(io_RelationshipColors.friend);
				PLATE.FULL_PLATE.AFK.TEXT:SetTextColor(io_RelationshipColors.friend);
				else
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.friend);
				PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.friend);
			
				end
			end
			
		
			if (PLATE.info.type == "character" and not PLATE.info.isNpc) then
			
			if rules.name == miscoptions.io_nameoption7 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.playertarget);
			end
			if rules.name == miscoptions.io_nameoption8 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.playertarget);
			end
			if rules.name == miscoptions.io_nameoption9 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.playertarget);
			end
			if rules.name == miscoptions.io_nameoption10 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.playertarget);
			end
			if rules.name == miscoptions.io_nameoption11 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.playertarget);
			end
			if rules.name == miscoptions.io_nameoption12 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.playertarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.playertarget);
			end
			
			end
			
				
			if PLATE.info.hostile then
			if PLATE.info.name == miscoptions.io_nameoption13 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.enemytarget);
			end
			if PLATE.info.name == miscoptions.io_nameoption14 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.enemytarget);
			end
			if PLATE.info.name == miscoptions.io_nameoption15 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.enemytarget);
			end
			if PLATE.info.name == miscoptions.io_nameoption136 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.enemytarget);
			end
			if PLATE.info.name == miscoptions.io_nameoption17 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.enemytarget);
			end
			if PLATE.info.name == miscoptions.io_nameoption18 then
				PLATE.FULL_PLATE.NAME.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_RelationshipColors.enemytarget);
				PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.enemytarget);
			end
		if miscoptions.io_hidenmeonfp then
			PLATE.FULL_PLATE.LEVEL.TEXT:SetTextColor(io_StageColors[rules.stage]);
			end
		end
			
			
			
			if rules.region == "forge" or rules.region == "battleframe_station" then
			PLATE.FULL_PLATE.ICON.ART:SetParam("tint", io_RelationshipColors.station);
			PLATE.MIN_PLATE.ART:SetParam("tint", io_RelationshipColors.station);
			end
			
			
		end
		
		
PLATE.MIN_PLATE.ART:SetParam("exposure", miscoptions.io_exposure);
PLATE.FULL_PLATE.ICON.ART:SetParam("exposure", miscoptions.io_exposure);
PLATE.FULL_PLATE.VITALS.FILL:SetParam("exposure", miscoptions.io_exposure);

	end
	
	
-- ARES-35 port: Steam set info.army_member; ARES-35 gives armyId instead.
-- Treat a player as an army mate if army_member is set, or if both armyIds are set, non-zero and equal.
local function PP_ArmyTag(name)
	if type(name) ~= "string" then return nil end
	local tag = string.match(name, "%[(.-)%]")
	if tag and tag ~= "" then return string.lower(tag) end
	return nil
end

PP_IsArmyMate = function(info) -- ARES-35 port: assigned to the local declared at the top of the file
	if not info then return false end
	if info.army_member then return true end
	local myInfo = g_myId and Game.GetTargetInfo(g_myId)
	local myArmy = myInfo and myInfo.armyId
	if myArmy and tostring(myArmy) ~= "0" and info.armyId and tostring(info.armyId) ~= "0" then
		return tostring(myArmy) == tostring(info.armyId)
	end
	-- ARES-35 fix: if armyId is missing, army mates share the same [TAG] in front of their name.
	if PP_IsOtherPlayer(info) and myInfo then
		local mine = PP_ArmyTag(myInfo.name)
		local theirs = PP_ArmyTag(info.name)
		if mine and theirs and mine == theirs then
			return true
		end
	end
	return false
end

-- ARES-35 fix: squad_member is not always set; also check the squad roster by name (Squad.GetIndexOf, as the stock radar does).
function PP_IsSquadMate(info)
	if not info then return false end
	if info.squad_member then return true end
	if info.type == "character" and not info.isNpc and info.name and Squad and Squad.GetIndexOf then
		local plain = ChatLib.StripArmyTag(info.name)
		if Squad.GetIndexOf(info.name) ~= nil or (plain ~= "" and Squad.GetIndexOf(plain) ~= nil) then
			return true
		end
	end
	return false
end

-- ARES-35 fix: compare names without the army tag and ignoring upper/lower case.
local function PP_SameName(a, b)
	if type(a) ~= "string" or type(b) ~= "string" then return false end
	a = string.lower(ChatLib.StripArmyTag(a))
	b = string.lower(ChatLib.StripArmyTag(b))
	return a ~= "" and a == b
end

function IsOnFriendsList(name)
	-- ARES-35 port: ARES-35 friend entries use unique_name; keep player_name as a fallback.
	if g_FriendsInfo and name then
		for _, tbl in ipairs(g_FriendsInfo) do
			if type(tbl) == "table" then
				local fname = tbl.unique_name or tbl.player_name
				if fname and (namecompare(fname, name) or PP_SameName(fname, name)) then
					return true
				end
			end
		end
	end
	return false
end

function IsOnFriendsListPTS(name)
	if g_FriendsInfoPTS then
		for _, tbl in ipairs(g_FriendsInfoPTS) do
			if namecompare(tbl.player_name, name) then
				return true
			end
		end
	end
	return false
end
	

-- ARES-35: recognise powerups by any name the game gives them (info name, rules name, deployable type),
-- ignoring case and extra spaces, so "Ammo Powerup" pads are caught even after PlayerRules renames them.
local function PP_NormName(v)
	if (v == nil) then return ""; end
	local t = string.lower(tostring(v));
	t = string.gsub(t, "_", " ");
	t = string.gsub(t, "^%s+", "");
	t = string.gsub(t, "%s+$", "");
	return t;
end
function PP_IsPowerup(PLATE)
	if (not PLATE) then return false; end
	local info = PLATE.info or {};
	local rules = PLATE.rules or {};
	if (rules.DeployablePowerups) then
		PLATE.isPowerup = true;
	end
	local names = {PP_NormName(info.name), PP_NormName(rules.name), PP_NormName(info.deployableType), PP_NormName(info.deployableCategory)};
	for _, n in ipairs(names) do
		if (n ~= "" and (string.find(n, "powerup", 1, true) or string.find(n, "power up", 1, true)
			or string.find(n, "ammo station", 1, true) or string.find(n, "health station", 1, true)
			or string.find(n, "supply station", 1, true) or string.find(n, "damage up", 1, true)
			or n == "refresh!" or n == "refresh" or string.find(n, "supercharge", 1, true))) then
			PLATE.isPowerup = true;
		end
	end
	-- Also ask the game directly, in case the stored info was renamed earlier.
	if (not PLATE.isPowerup and PLATE.entityId) then
		local fresh = Game.GetTargetInfo(PLATE.entityId);
		if (fresh) then
			local n = PP_NormName(fresh.name);
			local d = PP_NormName(fresh.deployableType);
			if (string.find(n, "powerup", 1, true) or string.find(d, "powerup", 1, true) or string.find(n, "supply station", 1, true)
				or string.find(n, "damage up", 1, true) or n == "refresh!" or string.find(n, "supercharge", 1, true)
				or (fresh.type == "deployable" and fresh.name == nil)) then
				PLATE.isPowerup = true;
			end
		end
	end
	return PLATE.isPowerup == true;
end

function PLATE_UpdateVisibility(PLATE)
	local info = PLATE.info or {};
	local rules = PLATE.rules or {};
	local suppression = d_suppressedEntities[PLATE.tag];	-- tag = tostring(entityId)
	
	local will_show = (not info.hidden) and (suppression ~= SUPPRESS_ALL and suppression ~= SUPPRESS_HUD);
		
		local pname = PLATE.info.name;
	local powerup_sam = pname == "Small Ammo Powerup";
	local powerup_am = pname == "Ammo Powerup";
	local powerup_hp = pname == "Health Powerup";
	local powerup_shp = pname == "Small Health Powerup";
	local powerups = (powerup_sam) or (powerup_am) or (powerup_hp) or (powerup_shp);
	local rawmat_0 = pname == "Shell Fragments";
	local rawmat_1 = pname == "Bone Fragments";
	local rawmat_2 = pname == "Biomass Samples";
	local rawmat_3 = pname == "Crystatic Biofluids";
	local rawmat_4 = pname == "Iron Ore";
	local rawmat_5 = pname == "Tungsten Ore";
	local rawmat_6 = pname == "Titanium Ore";
	local rawmat_7 = pname == "Uranium Ore";
	local rawmat_8 = pname == "Melded Chitin Fragment";
	local rawmat_9 = pname == "Melded Blood Sample";
	local rawmat_10 = pname == "Melded Muscle Tissue";
	local rawmat_11 = pname == "Melded DNA Solution";
	
	local rawmats = (rawmat_0) or (rawmat_1) or (rawmat_2) or (rawmat_3) or (rawmat_4) or (rawmat_5) or (rawmat_6) or (rawmat_7) or (rawmat_8) or (rawmat_9) or (rawmat_10) or (rawmat_11);
	
	local crystite = pname == "Crystite";

	if (not will_show) then
		-- special case: hide *GROUP* instead if this is interactable, since we need the FRAME to be visible and catch focus
		local interactInfo = Player.GetInteracteeInfo(PLATE.entityId);
		if (interactInfo and interactInfo.interactType) then
			will_show = true;
		end
	
	end
	

	
if rules.relationship == "salvage" then
if lootoptions.io_disablesalvage then
		will_show = false;
		end
end


if pname == "Supply Station" then 
		will_show = true;
		end


if rules.relationship == "uncommon" then
if lootoptions.io_disableuncommon then
		will_show = false;
		end
end

if rules.relationship == "rare" then
if lootoptions.io_disablerare then
		will_show = false;
		end
end

if rules.relationship == "epic" then
if lootoptions.io_disableepic then
		will_show = false;
		end
end



if rules.relationship == "common" and not (PLATE.info.name == "Supercharge!" or PLATE.info.name == "Damage Up!" or PLATE.info.name == "Refresh!") then
if lootoptions.io_disablecommon then
will_show = false;
if (crystite and lootoptions.io_show_crystite) or powerups or rawmats then 
		will_show = true;
		end
		end
		end
		
		
	if PLATE.info.deployableCategory == "Surface Deposit" then
	will_show = true;
	end

	-- ARES-35: "Hide Powerups" toggle. Checked last so nothing above can show a powerup again.
	if (lootoptions.io_HidePowerups and PP_IsPowerup(PLATE)) then
		will_show = false;
	end

	PLATE.FRAME:Show(will_show);

	-- ARES-35: keep the stock EntityPlates label hidden for hidden powerups too.
	if (io_Enabled and not will_show and PLATE.entityId and PLATE.isPowerup) then
		Component.GenerateEvent("MY_HIDE_ENTITY_PLATE", {entityId=PLATE.entityId, hide=true});
	end
end

function PLATE_UpdateVitals(PLATE, dur)
	local vitals = Game.GetTargetVitals(PLATE.entityId) or {};
	local has_vitals = (vitals.MaxHealth ~= nil and vitals.MaxHealth ~= 0);
	
		if (PLATE.info and (has_vitals ~= PLATE.FULL_PLATE.VITALS.GROUP:IsVisible())) then
		PLATE.FULL_PLATE.VITALS.GROUP:Show(has_vitals);
		PLATE_UpdateLayout(PLATE);
		PLATE_UpdateConfiguration(PLATE, 0.1);
	end
	
	
	
	if (vitals.health_pct) then
	
		if (PLATE.vitals.health_pct ~= vitals.health_pct) then
			local pct = math.ceil(vitals.health_pct * 100);
			local fill_pct = math.min(100, pct);
			local overfill_pct = math.max(0, pct - 100);
			npct = (pct - overfill_pct)
			
			local unformatedHP = tostring(PLATE.vitals.Health)
			local unformatedMaxHP = tostring(PLATE.vitals.MaxHealth)
			local health = reformatInt(vitals.Health) or ""
			local maxhealth = reformatInt(vitals.MaxHealth) or ""
			
			
			
			
			
			PLATE.FULL_PLATE.VTEXT.TEXT:SetText(health .. "/" .. maxhealth .. " (" .. npct .. "%" .. ")")
			PLATE.FULL_PLATE.VTEXT.SHADOW:SetText(health .. "/" .. maxhealth .. " (" .. npct .. "%" .. ")")
		
			

			PLATE.FULL_PLATE.VITALS.FILL:MaskMoveTo("left:_; width:" .. fill_pct .. "%", dur, 0, "smooth");
			PLATE.FULL_PLATE.VITALS.SHADOW:MaskMoveTo("left:_; width:" .. fill_pct .. "%", dur, 0, "smooth");
			PLATE.FULL_PLATE.VITALS.EMPTY:MaskMoveTo("right:_; width:" .. (100 - fill_pct) .. "%-1", dur, 0, "smooth");
			-- PLATE.FULL_PLATE.VITALS.OVERFILL:MaskMoveTo("left:_; width:" .. overfill_pct .. "%", dur, 0, "smooth");	
			
			
			
			
			if (pct <= 100) then
				Component.FosterWidget(PLATE.FULL_PLATE.VITALS.DELTA.GROUP, PLATE.FULL_PLATE.VITALS.FILL);
			--else
				--Component.FosterWidget(PLATE.FULL_PLATE.VITALS.DELTA.GROUP, PLATE.FULL_PLATE.VITALS.OVERFILL);
			end
			
			
			
			end
			
	
		PLATE.vitals = vitals;
		PLATE_UpdateConfiguration(PLATE, 0.2); -- ARES-35 fix: health changes must refresh visibility
	end

	
end

function PLATE_AnimateHit(PLATE, damage, dur)
	if (PLATE.vitals.health_pct and damage ~= 0) then
		local bar_pct = math.min(math.max(PLATE.vitals.health_pct, .01), 1);
		local delta_pct = 1;

		if (bar_pct > 0 and PLATE.vitals.MaxHealth > 0) then
			delta_pct = math.ceil(math.abs(100*damage/PLATE.vitals.MaxHealth/bar_pct));
		end
		
		if (damage > 0) then
			PLATE.FULL_PLATE.VITALS.DELTA.GROUP:SetDims("right:100%; width:" .. math.min(100, delta_pct) .. "%+1");
			PLATE.FULL_PLATE.VITALS.DELTA.GROUP:MoveTo("right:_; width:0", dur, 0, "smooth");
			PLATE.FULL_PLATE.VITALS.DELTA.FILL:SetParam("tint", COLOR_DAMAGE);
		else
			PLATE.FULL_PLATE.VITALS.DELTA.GROUP:SetDims("left:100%; width:" .. math.min(100 * (1 - bar_pct)/bar_pct, delta_pct) .. "%+1");
			PLATE.FULL_PLATE.VITALS.DELTA.GROUP:MoveTo("left:_; width:0", dur, 0, "smooth");
			PLATE.FULL_PLATE.VITALS.DELTA.FILL:SetParam("tint", COLOR_HEALING);
		end

		PLATE.FULL_PLATE.VITALS.DELTA.GROUP:SetParam("alpha", 1);
		PLATE.FULL_PLATE.VITALS.DELTA.GROUP:ParamTo("alpha", 0, dur, 0, "smooth");
	end
	

end

function PLATE_UpdateStatus(PLATE, dur)
	local status = Game.GetTargetStatus(PLATE.entityId);
	if g_induel or g_myTeamId or g_InPvP then
PLATE.style = miscoptions.io_PlateStyle_PVP;
else
PLATE.style = miscoptions.io_PlateStyle;
end
	
	if status then
		PLATE.status = status;

		if PLATE.MAPMARKER then
			local ICON = PLATE.MAPMARKER:GetIcon();
			if not isequal(PLATE.info.type, "vehicle") and (status.state == "incapacitated") then
				PLATE.MAPMARKER.texture_override = true;
				ICON:SetTexture("MapMarkers", "skull");
				ICON:ParamTo("alpha", 1, dur);
			elseif not isequal(PLATE.info.type, "vehicle") and (status.state == "dead") then
				PLATE.MAPMARKER.texture_override = true;
				ICON:SetTexture("MapMarkers", "skull");
				ICON:ParamTo("alpha", 0.4, dur);
			else
				PLATE.MAPMARKER.texture_override = false;
				if (PLATE.icon) then
					SetIconVisuals(ICON, PLATE.icon)
				end
				ICON:ParamTo("alpha", 1, dur);
			end
		end

		
		
		if (status.visible ~= false or PP_IsLivingCreature(PLATE)) then -- ARES-35 fix: a missing visible flag means visible; living creatures always stay drawn
			PLATE.FRAME:SetParam("prominence", PLATE.prominence);
		else
			PLATE.FRAME:SetParam("prominence", 0);
		end
	--else
		--warn("Game.GetTargetStatus returned nil")
	end


end

function PLATE_UpdateConfiguration(PLATE, dur)
	-- shuffles and shows/hides elements
	local info = Game.GetTargetInfo(PLATE.entityId) or {};
	local rules;
	if miscoptions.g_onpts then
	rules = PTSEntityRules.GetRules(info);
	else
	rules = EntityRules.GetRules(info);
	end


			local health = reformatInt(PLATE.vitals.Health) or ""
			local maxhealth = reformatInt(PLATE.vitals.MaxHealth) or ""
	
	local is_vehicle = (PLATE.info.type == "vehicle");
	local is_dead = (PLATE.status.state == "dead");
	local has_vitals = (PLATE.vitals.MaxHealth ~= nil and PLATE.vitals.MaxHealth ~= 0);
	local is_other_player = PP_IsOtherPlayer(PLATE.info);
	local is_hostile_npc = (PLATE.info.hostile and (PLATE.info.isNpc or not PP_IsOtherPlayer(PLATE.info)));
	local has_icon = PLATE.FULL_PLATE.ICON.GROUP:IsVisible();
	local name = PLATE.info.name
	local hidehpn = (PLATE.info.mapHidden or PLATE.info.hidden or PLATE.info.deployableCategory == "Surface Deposit" or PLATE.info.deployableType == "SIN Shield Generator" or PLATE.info.deployableType == "Arcfolder" or name == "Jump Pad" or ((is_other_player or (PLATE.info.isNpc and not PLATE.info.hostile)) and miscoptions.io_numberhp == c_EnemyHP)
	or g_induel or (g_InPvP and g_myTeamId) or (miscoptions.io_numberhp == c_NoneHP))
	local extrainterested = name == (PLATE.info.is_interactible and PLATE.info.isNpc)
	--local show_nme = (not miscoptions.io_onPTS and ((is_hostile_npc and not is_dead) and (PLATE.vitals.health_pct < miscoptions.io_ShowNMEHPTHRESH)));
	  local show_nme = (((PLATE.info.hostile and not is_other_player) and not is_dead and has_vitals) and (PLATE.vitals.health_pct < miscoptions.io_ShowNMEHPTHRESH));


	local is_name_option = (name == miscoptions.io_nameoption1 or name == miscoptions.io_nameoption2 or name == miscoptions.io_nameoption3 or name == miscoptions.io_nameoption4 or name == miscoptions.io_nameoption5 or name == miscoptions.io_nameoption6);
	local is_name_option2 = (rules.name == miscoptions.io_nameoption7 or rules.name == miscoptions.io_nameoption8 or rules.name == miscoptions.io_nameoption9 or rules.name == miscoptions.io_nameoption10 or rules.name == miscoptions.io_nameoption11 or rules.name == miscoptions.io_nameoption12);
	local is_name_option3 = (name == miscoptions.io_nameoption13 or name == miscoptions.io_nameoption14 or name == miscoptions.io_nameoption15 or name == miscoptions.io_nameoption16 or name == miscoptions.io_nameoption17 or name == miscoptions.io_nameoption18);
	
	local interested = ((g_sinView and ((PLATE.focus and PP_IsVisible(PLATE)) or is_other_player)) or (is_other_player and miscoptions.io_interested_players) or ((PLATE.info.type == "character" or (PLATE.info.hostile and not is_other_player) or PLATE.info.deployableType) and (PLATE.focus and PP_IsVisible(PLATE))) or PLATE.inMediView
		 or (io_IncreasedVisiblity and PLATE.isWithinRange) or show_nme or ((PLATE.info.squad_member or PP_IsArmyMate(PLATE.info)) and miscoptions.io_interested_squad) or extrainterested or  PLATE.info.deployableCategory == "Surface Deposit" or is_name_option or is_name_option2 or (PLATE.info.isDev and miscoptions.io_interested_devs) or (PLATE.info.isMentor and miscoptions.io_interested_mentors));
	-- ARES-35 fix: living enemy creatures show their name and health bar (like the ARES-35 stock plates do
	-- when you look at or fight them, and while they are hurt).
	local is_creature = (PLATE.info.type == "character" and not is_other_player and not PLATE.info.isNpc and not is_dead and not string.match(tostring(PLATE.info.name or ""), "^[^|]+|[^|]*|[ADN]%d+ ~$")); -- ARES-35 fix: skip server placeholder characters
	if (is_creature) then -- ARES-35 fix: living creatures always show their name and health bar, even before being hit
		interested = true;
	end

	-- ARES-35: "Always Show Vendor Names". On: vendors show within the Vendors range. Off: only when aimed at or in SIN view.
	if (not is_creature and (PLATE.rangeSetting == "VENDORS" or PP_IsVendor(PLATE.info, rules, PLATE.entityId))) then
		local vendor_aimed = (PLATE.focus and PP_IsVisible(PLATE)) or (g_sinView and PLATE.focus);
		if (miscoptions.io_interested_vendors) then
			if ((io_IncreasedVisiblity and PLATE.isWithinRange) or vendor_aimed) then
				interested = true;
			end
		elseif (not vendor_aimed) then
			interested = false;
		end
	end

	local priority = PLATE.priority;
	
	local show_top_icon = ((PLATE.icon and PLATE.status.inSin and not is_dead) or ((is_hostile_npc) and not PLATE.focus and not is_dead));
	local show_header = (name ~= nil and not is_dead and g_Loaded);
	local show_army = ((is_other_player and rules.armyname) and ((g_sinView and miscoptions.io_ShowArmytag == c_SinViewOnly) or miscoptions.io_ShowArmytag == c_Always));
	local show_title = ((g_sinView and io_ShowTitles == c_SinViewOnly) or io_ShowTitles == c_Always);
	
	local show_hpnumbers = (not hidehpn and (PLATE.focus and PP_IsVisible(PLATE) and has_vitals and not is_dead) or (((is_hostile_npc or name == "Sand Drinker") and miscoptions.io_numberhp == c_EnemyHP) and (PLATE.focus and PP_IsVisible(PLATE) and has_vitals and not is_dead)))
	
	local show_level = (PLATE.info.level ~= nil and not is_other_player and ((false and ((g_sinView and io_ShowLevels == c_SinViewOnly) or io_ShowLevels == c_Always)) -- ARES-35 fix: no player levels
		or (is_hostile_npc and ((g_sinView  and miscoptions.io_ShowNMELevels == c_SinViewOnly) or miscoptions.io_ShowNMELevels == c_Always))) or (PLATE.info.isNpc and not io_HideLevelsForNPCs));
	
	
	
	local show_vitals = ((PLATE.vitals.health_pct ~= nil) and PLATE.info.deployableCategory ~= "Surface Deposit") -- ARES-35 fix: "not x == y" was always false, so health bars started hidden
	
	if (has_vitals) then
	local getpct = math.ceil(PLATE.vitals.health_pct * 100)
	if getpct ~= nil then
	if getpct > 100 then
	npct = 100
	else
	npct = getpct
	end
	end
	end
	
	local is_station = (rules.region == "forge" or rules.region == "battleframe_station");
	
	if (is_station) then
		if ((io_IncreasedVisiblity and PLATE.isWithinRange) or (PLATE.focus and PP_IsVisible(PLATE))) then
		show_top_icon = true;
		else
		show_top_icon = false;
		end
		end
		
		if rules.region == "glider" then
		show_vitals = false
		end
	
	
	if ((PLATE.info.isNpc and not PLATE.info.hostile) and has_vitals or(PLATE.focus and PP_IsVisible(PLATE))) then
	show_vitals = true;
	if io_HideFullHealthbars and ((health >= maxhealth)) then
	show_vitals = false;
	end
	end
	
	
	if (show_hpnumbers and is_other_player) then
	PLATE.FULL_PLATE.VTEXT.GROUP:SetDims("right:" .. 165 .. "; width:_;");
	end

	

		if is_other_player then
		if name == afklist[name] and not is_station then
		PLATE.FULL_PLATE.AFK.GROUP:Show(true)
		PLATE.FULL_PLATE.AFK.GROUP:SetParam("alpha", 1);
		PLATE.MIN_PLATE.TEXT:SetParam("alpha", 1);
		PLATE.MIN_PLATE.TEXT:SetText("AFK")	
		if show_header then
		PLATE.FULL_PLATE.AFK.TEXT:SetText("AFK")	
		PLATE.FULL_PLATE.AFK.SHADOW:SetText("AFK")
		if show_title then
		PLATE.FULL_PLATE.AFK.GROUP:SetDims("top:" .. -55 .. "; bottom:_;");
		else
		PLATE.FULL_PLATE.AFK.GROUP:SetDims("top:" .. -33 .. "; bottom:_;");
		end
		end
		else
		PLATE.FULL_PLATE.AFK.GROUP:SetParam("alpha", 0);
		PLATE.FULL_PLATE.AFK.GROUP:Show(false)
		PLATE.MIN_PLATE.TEXT:SetParam("alpha", 0);
		end
		end
	
	if (is_other_player and not PLATE.info.hostile) then
		show_vitals = false;
		if (has_vitals and ((PLATE.vitals.health_pct <= io_MediModeHealthThreshold))) then
		show_vitals = true;
		end
		if (miscoptions.io_showplayervitals and PLATE.focus) then
		show_vitals = true;
		end
		end
		
		
		if (is_other_player) and PLATE.info.hostile then
		show_vitals = true;
		end
		
		if is_hostile_npc and (PLATE.focus and PP_IsVisible(PLATE)) then
		show_vitals = true;
		
		end
		
		
		
	
	if ((PLATE.info.isNpc and not PLATE.info.hostile) or (PLATE.info.type == "deployable" and not PLATE.info.hostile) and has_vitals) then
		if (PLATE.vitals.health_pct ~= nil and PLATE.vitals.health_pct <= io_MediModeHealthThreshold) then
		show_vitals = true;
		end
	end
	


	-- ARES-35 fix: living creatures always show their health bar, even at full health and before being hit.
	if (is_creature and (has_vitals or PLATE.vitals.health_pct ~= nil)) then
		show_vitals = true;
	end

	if (show_hpnumbers) then
	PLATE.FULL_PLATE.VTEXT.GROUP:Show(true)
	PLATE.FULL_PLATE.VTEXT.GROUP:SetParam("alpha", 1);
	PLATE.FULL_PLATE.VTEXT.TEXT:SetText(health .. "/" .. maxhealth .. " (" .. npct .. "%" .. ")")
	PLATE.FULL_PLATE.VTEXT.SHADOW:SetText(health .. "/" .. maxhealth .. " (" .. npct .. "%" .. ")")
	else
	PLATE.FULL_PLATE.VTEXT.GROUP:Show(false)
	PLATE.FULL_PLATE.VTEXT.GROUP:SetParam("alpha", 0);
	end
	
		

		
		if show_nme then
		show_vitals = true;
		show_header = true;
		end
		
	if (not g_ShowHud) then
		interested = false;
		show_top_icon = false;
		show_header = false;
		priority = PRIORITY_NONE;
	end

	if (not dock_to_edge and PLATE.minimized) then
		PLATE.minimized = false;
	elseif (dock_to_edge and not PLATE.minimized and PLATE.docked) then
		PLATE.minimized = true;
	end

	

		if (show_army) then
		if rules.armyname then
		if miscoptions.io_reversetag then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. miscoptions.io_leftoftag .. rules.armyname .. miscoptions.io_rightoftag);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. miscoptions.io_leftoftag .. rules.armyname .. miscoptions.io_rightoftag);
		else
		PLATE.FULL_PLATE.NAME.TEXT:SetText(miscoptions.io_leftoftag .. rules.armyname .. miscoptions.io_rightoftag .. rules.name);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(miscoptions.io_leftoftag .. rules.armyname .. miscoptions.io_rightoftag .. rules.name);
		end
		else
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name);
		end
		else
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name);
	
		end
		
		if show_header and not is_other_player then
		PLATE.FULL_PLATE.VTEXT.GROUP:SetDims("right:" .. 170 .. "; width:_;");
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("right:" .. 345 .. "; width:_;");

		if has_icon then
		PLATE.FULL_PLATE.VTEXT.GROUP:SetDims("right:" .. 170 .. "; width:_;");
		PLATE.FULL_PLATE.LEVEL.GROUP:SetDims("right:" .. 100 .. "; width:_;");
		if show_level then
		PLATE.FULL_PLATE.ICON.GROUP:SetDims("right:" .. 120 .. "; width:_;");
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("right:" .. 375 .. "; width:_;");
			else
		PLATE.FULL_PLATE.ICON.GROUP:SetDims("right:" .. 105 .. "; width:_;");
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("right:" .. 360 .. "; width:_;");
		end
			else
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("right:" .. 360 .. "; width:_;");
		PLATE.FULL_PLATE.VTEXT.GROUP:SetDims("right:" .. 170 .. "; width:_;");
		PLATE.FULL_PLATE.LEVEL.GROUP:SetDims("right:" .. 105 .. "; width:_;");
		if not show_level then
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("right:" .. 345 .. "; width:_;");
			else
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("right:" .. 365 .. "; width:_;");
		end
		end
		end
	
	if (interested) then
		priority = math.max(priority, PRIORITY_MEDIUM);
	else
		show_header = false;
	end

	if (g_spectating and priority >= PRIORITY_MEDIUM) then
		show_header = true;
		show_vitals = has_vitals;
	end

	if (show_header) then
		show_top_icon = false;
	end

	local priority_setting = PRIORITY_SETTINGS[priority];	
	local dock_to_edge = (priority_setting.docks_to_edge or PLATE.inMediView);


	if (show_top_icon) then
		PLATE.MIN_PLATE.GROUP:ParamTo("alpha", 1, dur);
	else
		PLATE.MIN_PLATE.GROUP:ParamTo("alpha", 0, dur);
	end
	
	-- ARES-35: vendors never show a health bar or HP numbers, even when aimed at.
	if (PLATE.rangeSetting == "VENDORS" or PP_IsVendor(PLATE.info, rules, PLATE.entityId)) then
		show_vitals = false;
		show_hpnumbers = false;
		PLATE.FULL_PLATE.VTEXT.GROUP:Show(false);
		PLATE.FULL_PLATE.VTEXT.GROUP:SetParam("alpha", 0);
	end

	if (show_vitals) then
		PLATE.FULL_PLATE.VITALS.GROUP:ParamTo("alpha", 1, dur);
	else
		PLATE.FULL_PLATE.VITALS.GROUP:ParamTo("alpha", 0, dur);
	end

	if (show_header) then
		PLATE.FULL_PLATE.GROUP:ParamTo("alpha", 1, dur);
	else
		PLATE.FULL_PLATE.GROUP:ParamTo("alpha", 0, dur);
	end

	-- Icon-only stations: Battleframe Garage (forge icon) and Battleframe Station
	-- (battleframe icon) show just the icon. Their name text sat right on top of the icon,
	-- because the layout only moves the icon beside the name for characters.
	-- Players, creatures and vendors are characters, so they are not affected.
	local pp_icon_only = (PLATE.info ~= nil and PLATE.info.type ~= "character" and rules ~= nil
		and (rules.region == "forge" or rules.region == "battleframe_station"));
	if (pp_icon_only) then
		PLATE.FULL_PLATE.NAME.GROUP:Show(false);
		PLATE.FULL_PLATE.TITLE.GROUP:Show(false);
	elseif (PLATE.iconOnlyHidden) then
		PLATE.FULL_PLATE.NAME.GROUP:Show(true);
		PLATE.FULL_PLATE.TITLE.GROUP:Show(true);
	end
	PLATE.iconOnlyHidden = pp_icon_only;
	-- Icon-only stations: the icon sits at left:87, just left of where the (now hidden) name
	-- would start, so it looked shifted left. Center it on the plate instead.
	-- The plate is 240 wide and the icon 18 wide, so left:111 puts it in the middle.
	if (pp_icon_only) then
		PLATE.FULL_PLATE.ICON.GROUP:SetDims("left:111; width:_;");
		PLATE.iconOnlyCentered = true;
	elseif (PLATE.iconOnlyCentered) then
		-- Reused for something else: back to the normal spot. Characters get their
		-- beside-the-name position again from the layout / header code.
		PLATE.FULL_PLATE.ICON.GROUP:SetDims("left:87; width:_;");
		if (PLATE.info ~= nil and PLATE.info.type == "character") then
			PLATE_UpdateLayout(PLATE);
		end
		PLATE.iconOnlyCentered = false;
	end
	
	if (show_title) then
		PLATE.FULL_PLATE.TITLE.GROUP:ParamTo("alpha", 1, dur);
	else
		PLATE.FULL_PLATE.TITLE.GROUP:FinishParam("alpha");
		PLATE.FULL_PLATE.TITLE.GROUP:ParamTo("alpha", 0, dur);
	end


	if (show_level) then
		PLATE.FULL_PLATE.LEVEL.GROUP:ParamTo("alpha", 1, dur);
	else
		PLATE.FULL_PLATE.LEVEL.GROUP:FinishParam("alpha");
		PLATE.FULL_PLATE.LEVEL.GROUP:ParamTo("alpha", 0, dur);
	end
	
	
		
		if (show_hpnumbers) then
			if show_header then
				if show_vitals then
		PLATE.FULL_PLATE.VTEXT.GROUP:SetDims("top:" .. 50 .. "; bottom:_;");
			else
		PLATE.FULL_PLATE.VTEXT.GROUP:SetDims("top:" .. 35 .. "; bottom:_;");
				end
			end
	end


	if PLATE.info.type == "loot" then
	if name == "Crystite" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.cyname);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.cyname);
		PLATE.FULL_PLATE.NAME.GROUP:SetDims("right:" .. 380 .. "; width:_;");
	elseif name == "Small Health Powerup" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_powerup_shp);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_powerup_shp);
		
	elseif name == "Health Powerup" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_powerup_hp);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_powerup_hp);
		
	elseif name == "Small Ammo Powerup" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_powerup_sam);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_powerup_sam);
	
	elseif name == "Ammo Powerup" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_powerup_am);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_powerup_am);
	
	elseif name == "Shell Fragments" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_0);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_0);

	elseif name == "Bone Fragments" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_1);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_1);

	elseif name == "Biomass Samples" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_2);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_2);

	elseif name == "Crystatic Biofluids" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_3);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_3);

	elseif name == "Iron Ore" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_4);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_4);

	elseif name == "Tungsten Ore" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_5);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_5);

	elseif name == "Titanium Ore" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_6);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_6);

	elseif name == "Uranium Ore" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_7);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_7);

	elseif name == "Melded Chitin Fragment" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_8);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_8);
	
	elseif name == "Melded Blood Sample" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_9);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_9);

	elseif name == "Melded Muscle Tissue" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_10);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_10);

	elseif name == "Melded DNA Solution" then
		PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_rawmat_11);
		PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_rawmat_11);
		
	elseif name == "Supercharge!" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_scharge);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_scharge);
	
	
	elseif name == "Damage Up!" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_dmgup);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_dmgup);
	
	
	elseif name == "Refresh!" then
	PLATE.FULL_PLATE.NAME.TEXT:SetText(rules.name .. lootoptions.io_show_refresh);
	PLATE.FULL_PLATE.NAME.SHADOW:SetText(rules.name .. lootoptions.io_show_refresh);
	

	end
	local offset = PLATE.FULL_PLATE.NAME.TEXT:GetTextDims().width / 4;
	PLATE.FULL_PLATE.NAME.GROUP:SetDims("right:" .. 380 - offset .. "; width:_;");
	end
	--[[
	if miscoptions.g_onpts and PLATE.info.squad_member then
	show_top_icon = true
	show_header = true
	end
--]]

	PLATE.ANCHOR:LookAt("screen", dock_to_edge);
	PLATE.FRAME:ParamTo("cullalpha", priority_setting.cull_alpha, dur);
	PLATE.ANCHOR:SetParam("scale",{x=miscoptions.io_scale,y=miscoptions.io_scale,z=miscoptions.io_scale});
end

function PLATE_RecycleOut(PLATE)
	-- dump it here
	PLATE.ANCHOR:BindToEntity(nil);
	PLATE.FRAME:Show(false);

	w_PLATES[PLATE.tag] = nil;
	w_ToRecycle[PLATE.tag] = nil;
	PLATE.tag = nil;
	PLATE.entityId = nil;

	if (PLATE.MAPMARKER) then
		PLATE.MAPMARKER:ShowOnWorldMap(false);
		PLATE.MAPMARKER:ShowOnRadar(false);
		PLATE.MAPMARKER:SetRadarEdgeMode(MapMarker.EDGE_NONE);
		PLATE.MAPMARKER.texture_override = false;
	end

	w_RecycleBin[#w_RecycleBin+1] = PLATE;
	if (g_lastFocusedPlate == PLATE) then
		g_lastFocusedPlate = nil;
	end
end

function PrepareCleanPLATE(entityId)
	local n = #w_RecycleBin;
	local PLATE = w_RecycleBin[n];
	if (PLATE) then
		w_RecycleBin[n] = nil;
	else
		-- create one
		PLATE = PLATE_Construct();
	end
	-- initialize
	PLATE_Init(PLATE, entityId);

	return PLATE;
end

function PLATE_Finalize(PLATE)
	if (PLATE.GROUP) then
		Component.RemoveWidget(PLATE.GROUP);
		PLATE.GROUP = nil;
	end
	if (PLATE.MAPMARKER) then
		PLATE.MAPMARKER:Destroy();
		PLATE.MAPMARKER = nil;
	end
	if (PLATE.FRAME) then
		Component.RemoveFrame(PLATE.FRAME);
		PLATE.FRAME = nil;
	end
end

function PLATE_SlowKill(PLATE, death_dur)
	if (PLATE == nil) then
		return;
	end

	PLATE.FRAME:ParamTo("alpha", 0, death_dur);
	PLATE.FRAME:SetFocalMode(false);
	PLATE.kill_start = System.GetClientTime();
	PLATE.kill_dur = death_dur;

	if PLATE.MAPMARKER then
		PLATE.MAPMARKER:GetIcon():ParamTo("alpha", 0, death_dur);
	end

	-- move into the ToRecycle pile
	w_PLATES[PLATE.tag] = nil;
	assert(not w_ToRecycle[PLATE.tag], "there can only be one");
	w_ToRecycle[PLATE.tag] = PLATE;

	if (not CB2_RecyclePlates:Pending()) then
		CB2_RecyclePlates:Schedule(PLATE.kill_dur);
	end
end

function MapInfo_Create()
	w_MAP_INFO = {
		ICON = MultiArt.Create(MAP_INFO_GROUP:GetChild("detail.icon_group")),
		NAME = MAP_INFO_GROUP:GetChild("readouts.name"),
		TITLE = MAP_INFO_GROUP:GetChild("readouts.title"),
	}
end

function MapInfo_Update(PLATE)
	local info = Game.GetTargetInfo(PLATE.entityId) or {};
	local rules;
	if miscoptions.g_onpts then
	rules = PTSEntityRules.GetRules(info);
	else
	rules = EntityRules.GetRules(info);
	end

	w_MAP_INFO.rules = rules;
	w_MAP_INFO.NAME:SetText(rules.name);

	if (rules.title) then
		w_MAP_INFO.TITLE:SetText(rules.title);
		w_MAP_INFO.TITLE:Show(true);
	else
		w_MAP_INFO.TITLE:Show(false);
	end

	w_MAP_INFO.ICON:SetParam("tint", (io_ColorSettings.icon == "relationship" and io_RelationshipColors[rules.relationship])
		or (io_ColorSettings.icon == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));

	w_MAP_INFO.TITLE:SetTextColor((io_ColorSettings.title == "relationship" and io_RelationshipColors[rules.relationship])
		or (io_ColorSettings.title == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));

	w_MAP_INFO.NAME:SetTextColor((io_ColorSettings.name == "relationship" and io_RelationshipColors[rules.relationship])
		or (io_ColorSettings.name == "stage" and (io_StageColors[rules.stage] or io_RelationshipColors[rules.relationship])));

	SetIconVisuals(w_MAP_INFO.ICON, rules);
end

-- ARES-35 fix: only set a texture region that really exists, so a missing icon can never stop the
-- rest of PLATE_UpdateInfo (which would leave that plate hidden).
function PP_SetTextureSafe(ICON, texture, region)
	if (not ICON or not texture) then
		return;
	end
	if (region and Component.GetTextureInfo and not Component.GetTextureInfo(texture, region)) then
		local lower = string.lower(tostring(region));
		if (Component.GetTextureInfo(texture, lower)) then
			region = lower;
		elseif (Component.GetTextureInfo(texture, "generic")) then
			region = "generic";
		else
			return;
		end
	end
	ICON:SetTexture(texture, region);
end

function SetIconVisuals(ICON, rules)
	if type(rules) == "table" then
		if rules.icon_url and not io_UseArchetypeIcon then
			ICON:SetUrl(rules.icon_url);
		elseif rules.icon_id and rules.icon_id ~= 0 and not (io_UseArchetypeIcon and rules.texture) then
		ICON:SetIcon(rules.icon_id)
		elseif rules.faction == "Ophanim" then
			PP_SetTextureSafe(ICON, "factions", "bandit");
		elseif rules.texture then
			PP_SetTextureSafe(ICON, rules.texture, rules.region);
		end
	end
end

function reformatInt(i)
  return tostring(i):reverse():gsub("%d%d%d", "%1,"):reverse():gsub("^,", "")
end



function OnDuelUpdated(args) -- ON_DUEL_UPDATED

if not args then return nil end
for _,PLATE in pairs(w_PLATES) do
if tostring(args.state) == "CONFIRMED" and not tostring(args.state) ~= "PROPOSED" then
g_induel = true
else
g_induel = false
end
				-- ARES-35 port: removed PLATE_Construct() here; its new plate was never saved.
				PLATE_CreateElements(PLATE);
				PLATE_UpdateInfo(PLATE);
				PLATE_UpdateVitals(PLATE, 0);
				PLATE_UpdateStatus(PLATE, 0);
				PLATE_UpdateConfiguration(PLATE, 0.1);
				PLATE_UpdateVisibility(PLATE);
				PLATE_UpdateConfiguration(PLATE, 0.1);
				PLATE_UpdateLayout(PLATE);
			end
end

-- ##########################################################################
-- Settings from InfoBucket (Nameplates tab)
-- InfoBucket registers the nameplate options and sends each one here as
-- "ID|type|value" (type is b = true/false, n = number, s = text, c = colour tint).
-- On load (and when the player is ready) we ask InfoBucket for all settings,
-- so it does not matter which addon loads first.
-- ##########################################################################
local IB_BOOL_OPTIONS = {
	ENABLED = true, INTERESTED_PLAYERS = true, INTERESTED_SQUAD = true, INTERESTED_VENDORS = true,
	HIDE_FULL_HEALTHBARS = true, HIDE_POWERUPS = true, HIDE_SALVAGE = true, HIDE_COMMON = true,
	HIDE_UNCOMMON = true, HIDE_RARE = true, HIDE_EPIC = true,
}

local function IB_DecodeOption(data)
	if type(data) ~= "string" then
		return nil
	end
	local id, kind, value = string.match(data, "^([^|]+)|([^|]*)|(.*)$")
	if id == nil then
		return nil
	end
	if kind == "b" then
		value = (value == "true")
	elseif kind == "n" then
		value = tonumber(value)
	elseif kind == "c" then
		value = { tint = value }
	end
	return id, value
end

-- Batched settings from InfoBucket: "SYNC|ID=type:value;ID=type:value;...".
-- Apply every value first, then refresh the plates one single time.
IB_ApplyingBatch = false;
local function IB_ApplyBatch(data)
	local body = string.sub(data, 6);
	local style, vis, lay, conf = false, false, false, false;
	IB_ApplyingBatch = true;
	IB_BatchStyle, IB_BatchVis, IB_BatchLay, IB_BatchConf = false, false, false, false;
	for item in string.gmatch(body, "[^;]+") do
		local id, kind, value = string.match(item, "^([^|=]+)=([^:]*):(.*)$");
		if id ~= nil then
			if kind == "b" then
				value = (value == "true");
			elseif kind == "n" then
				value = tonumber(value);
			elseif kind == "c" then
				value = { tint = value };
			end
			if value ~= nil then
				if IB_BOOL_OPTIONS[id] and type(value) ~= "boolean" then
					value = (value == "true" or value == true);
				end
				OnOptionChange(id, value);
			end
		end
	end
	IB_ApplyingBatch = false;
	style, vis, lay, conf = IB_BatchStyle, IB_BatchVis, IB_BatchLay, IB_BatchConf;
	if (g_Loaded) then
		if style then
			for _,PLATE in pairs(w_PLATES) do
				PLATE_CreateElements(PLATE);
				PLATE.vitals = {};
				PLATE_UpdateInfo(PLATE);
				PLATE_UpdateVitals(PLATE, 0);
				PLATE_UpdateStatus(PLATE, 0);
				PLATE_UpdateConfiguration(PLATE, 0.1);
			end
		elseif vis then
			for _,PLATE in pairs(w_PLATES) do
				PLATE_UpdateVisibility(PLATE);
				PLATE_UpdateConfiguration(PLATE, 0.1);
				PLATE_UpdateInfo(PLATE);
			end
		elseif lay then
			for _,PLATE in pairs(w_PLATES) do
				PLATE_UpdateLayout(PLATE);
				PLATE_UpdateConfiguration(PLATE, 0.1);
			end
		elseif conf then
			for _,PLATE in pairs(w_PLATES) do
				PLATE_UpdateConfiguration(PLATE, 0.1);
			end
		end
	end
end

function IB_OnNameplateOption(data)
	if type(data) == "string" and string.sub(data, 1, 5) == "SYNC|" then
		IB_GotSync = true;
		IB_ApplyBatch(data);
		return;
	end
	local id, value = IB_DecodeOption(data)
	if id == nil or value == nil then
		return
	end
	if IB_BOOL_OPTIONS[id] and type(value) ~= "boolean" then
		value = (value == "true" or value == true)
	end
	OnOptionChange(id, value)
end

-- Ask InfoBucket to send every nameplate setting
IB_GotSync = false;   -- true once a batched settings message arrived

-- Ask InfoBucket to send every nameplate setting. Log lines show the component
-- name in lower case ("infobucket"), so only that spelling is used.
function IB_RequestNameplateSync()
	Component.PostMessage("infobucket:_Liaison", "NP_SYNC", "InfobucketPlates")
end

Liaison.BindMessage("NP_OPT", function(data) IB_OnNameplateOption(data) end)   -- looks up the current function, so the deployable timer circles can add to it

-- ##########################################################################
-- Deployable timer circles
-- InfoBucket tells us about YOUR deployables over Liaison, once when one appears
-- or its timing changes, and once when it goes away:
--   DEP_TIMER|<entityId>|<created ms>|<duration s>   (duration 0 = unknown, counts up)
--   DEP_CLEAR|<entityId>
-- We count the seconds ourselves on a 1 second timer, and only change the text
-- and ring colour when they actually change. Plates are never rebuilt for this.
-- Plates are keyed by tostring(entityId) (PLATE.tag), same as the ids we get here.
-- ##########################################################################
local DEP_Timers = {};        -- tag -> { created = ms, duration = seconds (0 = count up) }
local DEP_CirclesOn = true;
local DEP_CircleStyle = "both";
local DEP_ShowHealth = false;   -- Show Health Circle (InfoBucket > Deployables, default off)   -- "both", "drain" or "solid" (Timer Circle Style)   -- "Show Nameplate Timer Circles" (InfoBucket > Deployables)
local DEP_TimerCount = 0;
local DEP_Cycle = nil;

local function DEP_NowMs()
	if (System ~= nil and System.GetClientTime ~= nil) then
		return tonumber(System.GetClientTime()) or 0;
	end
	return 0;
end

local function DEP_FormatCircle(seconds, plus)
	seconds = math.max(0, math.floor(seconds + 0.5));
	if (plus) then
		return string.format("+%d:%02d", math.floor(seconds / 60), seconds % 60);
	end
	if (seconds < 60) then
		return tostring(seconds) .. "s";
	end
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60);
end

-- Find the circle widgets on this plate (nil if the plate has no widgets yet)
local function DEP_GetCircle(PLATE)
	if (PLATE == nil or PLATE.GROUP == nil) then
		return nil;
	end
	if (PLATE.DEP_CIRCLE == nil or PLATE.DEP_CIRCLE_GROUP ~= PLATE.GROUP) then
		local g = PLATE.GROUP:GetChild("dep_timer");
		if (g == nil) then
			return nil;
		end
		PLATE.DEP_CIRCLE = { GROUP = g, RING = g:GetChild("ring"), TRACK = g:GetChild("track"), SOLID = g:GetChild("solid"), TEXT = g:GetChild("text") };
		PLATE.DEP_CIRCLE_GROUP = PLATE.GROUP;
		PLATE.DEP_SHOWN = nil;
		PLATE.DEP_TEXT = nil;
		PLATE.DEP_COLOR = nil;
		PLATE.DEP_FRAME = nil;
		PLATE.DEP_STYLE = nil;
	end
	return PLATE.DEP_CIRCLE;
end

-- Show or update the circle on one plate. Returns true if the circle is shown.
function DEP_UpdateCircle(PLATE)
	local C = DEP_GetCircle(PLATE);
	if (C == nil) then
		return false;
	end
	local t = nil;
	if (PLATE.tag ~= nil and DEP_CirclesOn) then
		t = DEP_Timers[PLATE.tag];
	end
	-- The timer circle is drawn in its own 3D world frame now (see WF_ below),
	-- so the copy on the nameplate always stays hidden.
	if (PLATE.DEP_SHOWN ~= false) then
		C.GROUP:Show(false);
		PLATE.DEP_SHOWN = false;
	end
	if (t == nil) then
		return false;
	end
	local elapsed = (DEP_NowMs() - t.created) / 1000;
	local text, color, frame;
	if (t.duration ~= nil and t.duration > 0) then
		local remaining = math.max(0, t.duration - elapsed);
		local ratio = remaining / t.duration;
		text = DEP_FormatCircle(remaining, false);
		-- The ring drains: frame n of chargeCircleSheet shows n% of the circle
		-- (opposite of the slot 4 charge ring, which fills up).
		frame = math.floor(ratio * 100 + 0.5);
		if (frame > 100) then frame = 100; end
		if (ratio > 0.5) then
			color = "#33FF33";      -- green: more than 50% left
		elseif (ratio >= 0.2) then
			color = "#FFDD00";      -- yellow: 20% to 50% left
		else
			color = "#FF3333";      -- red: less than 20% left
		end
	else
		text = DEP_FormatCircle(elapsed, true);
		color = "#80E0FF";          -- light cyan: counting up, no known length
		frame = 100;                -- full ring
	end
	if (PLATE.DEP_FRAME ~= frame) then
		if (frame < 1 or DEP_CircleStyle == "solid") then
			C.RING:Show(false);     -- empty, or solid style: only the track / solid ring stays
		else
			C.RING:SetRegion("c" .. frame);
			C.RING:Show(true);
		end
		PLATE.DEP_FRAME = frame;
	end
	if (PLATE.DEP_TEXT ~= text) then
		C.TEXT:SetText(text);
		PLATE.DEP_TEXT = text;
	end
	if (PLATE.DEP_COLOR ~= color) then
		C.RING:SetParam("tint", color);
		if (C.SOLID ~= nil) then
			C.SOLID:SetParam("tint", color);
		end
		PLATE.DEP_COLOR = color;
	end
	if (PLATE.DEP_STYLE ~= DEP_CircleStyle) then
		-- both: draining ring outside + full solid ring inside (flipped)
		-- drain: draining ring + faint dark track
		-- solid: only the full solid ring (same size as the draining ring)
		local style = DEP_CircleStyle;
		if (C.TRACK ~= nil) then
			C.TRACK:Show(style ~= "solid");
		end
		-- solid ring always stays at 100% (inside, around the text)
		if (C.SOLID ~= nil) then
			C.SOLID:SetDims("center-x:50%; center-y:50%; width:100%; height:100%;");
			C.SOLID:Show(style ~= "drain");
		end
		-- draining ring: bigger (outside) in Both, normal size in Draining Ring
		if (style == "both") then
			C.RING:SetDims("center-x:50%; center-y:50%; width:138%; height:138%;");
		else
			C.RING:SetDims("center-x:50%; center-y:50%; width:100%; height:100%;");
		end
		PLATE.DEP_STYLE = style;
		PLATE.DEP_FRAME = nil;   -- re-apply the draining ring visibility for the new style
	end
	return true;
end

local function DEP_UpdateAllCircles()
	for _, PLATE in pairs(w_PLATES) do
		local shown = DEP_UpdateCircle(PLATE);
		if (shown and PLATE.DEP_FORCED) then
			PLATE.FRAME:Show(true);
		end
	end
end

local function DEP_TickCircles()
	DEP_UpdateAllCircles();
	if (DEP_TimerCount > 0 and DEP_CirclesOn and DEP_Cycle ~= nil) then
		DEP_Cycle:Schedule(1);
	end
end

local function DEP_StartCycle()
	if (DEP_TimerCount > 0 and DEP_CirclesOn) then
		if (DEP_Cycle == nil) then
			DEP_Cycle = Callback2.Create();
			DEP_Cycle:Bind(DEP_TickCircles);
		end
		DEP_Cycle:Cancel();
		DEP_Cycle:Schedule(1);
	end
end

local function DEP_Recount()
	local n = 0;
	for _ in pairs(DEP_Timers) do
		n = n + 1;
	end
	DEP_TimerCount = n;
end

local function DEP_RefreshPlate(tag)
	local PLATE = w_PLATES[tag];
	if (PLATE ~= nil) then
		PLATE_UpdateVisibility(PLATE);
	end
end

Liaison.BindMessage("DEP_TIMER", function(data)
	if (type(data) ~= "string") then return end
	local id, created, duration, health = string.match(data, "^([^|]+)|([^|]*)|([^|]*)|?(.*)$");
	if (id == nil) then return end
	DEP_Timers[id] = { created = tonumber(created) or DEP_NowMs(), duration = tonumber(duration) or 0, health = tonumber(health) };
	DEP_Recount();
	DEP_RefreshPlate(id);
	-- health may have changed: redraw the 3D marker right away
	if (WF_SyncAll ~= nil) then
		WF_SyncAll();
	end
	DEP_StartCycle();
end)

Liaison.BindMessage("DEP_CLEAR", function(data)
	if (data == nil) then return end
	local id = tostring(data);
	if (DEP_Timers[id] ~= nil) then
		DEP_Timers[id] = nil;
		DEP_Recount();
		DEP_RefreshPlate(id);
	end
end)

function DEP_SetCirclesOn(on)
	on = (on == true or on == "true");
	if (on ~= DEP_CirclesOn) then
		DEP_CirclesOn = on;
		for _, PLATE in pairs(w_PLATES) do
			PLATE_UpdateVisibility(PLATE);
		end
		DEP_StartCycle();
	end
end

function DEP_SetCircleStyle(style)
	if (style ~= "drain" and style ~= "solid") then
		style = "both";
	end
	if (style ~= DEP_CircleStyle) then
		DEP_CircleStyle = style;
		DEP_UpdateAllCircles();
	end
end

-- Settings: DEP_CIRCLES arrives on its own ("DEP_CIRCLES|b|true") or inside the batched SYNC.
local DEP_OldOnNameplateOption = IB_OnNameplateOption;
IB_OnNameplateOption = function(data)
	if (type(data) == "string") then
		if (string.sub(data, 1, 5) == "SYNC|") then
			local v = string.match(data, "DEP_CIRCLES=b:([^;]*)");
			if (v ~= nil) then
				DEP_SetCirclesOn(v);
			end
			local st = string.match(data, "DEP_CIRCLE_STYLE=s:([^;]*)");
			if (st ~= nil) then
				DEP_SetCircleStyle(st);
			end
		elseif (string.sub(data, 1, 12) == "DEP_CIRCLES|") then
			local _, _, v = string.match(data, "^([^|]+)|([^|]*)|(.*)$");
			DEP_SetCirclesOn(v);
			return;
		elseif (string.sub(data, 1, 17) == "DEP_CIRCLE_STYLE|") then
			local _, _, v = string.match(data, "^([^|]+)|([^|]*)|(.*)$");
			DEP_SetCircleStyle(v);
			return;
		end
	end
	return DEP_OldOnNameplateOption(data);
end

-- After a plate's widgets are (re)built, put its circle back if it has a timer.
local DEP_OldCreateElements = PLATE_CreateElements;
PLATE_CreateElements = function(PLATE)
	DEP_OldCreateElements(PLATE);
	if (PLATE ~= nil) then
		PLATE.DEP_CIRCLE = nil;
		DEP_UpdateCircle(PLATE);
	end
end

-- Own deployables with a timer circle stay visible even when their health bar is
-- hidden (Hide Full Health Bars). The health bar itself still follows that setting.
local DEP_OldUpdateVisibility = PLATE_UpdateVisibility;
PLATE_UpdateVisibility = function(PLATE)
	DEP_OldUpdateVisibility(PLATE);
	if (PLATE == nil) then return end
	local shown = DEP_UpdateCircle(PLATE);
	if (shown and io_Enabled) then
		PLATE.FRAME:Show(true);
		if (PLATE.GROUP ~= nil) then
			PLATE.GROUP:Show(true);
		end
		PLATE.DEP_FORCED = true;
	elseif (PLATE.DEP_FORCED) then
		PLATE.DEP_FORCED = nil;
	end
end

-- ##########################################################################
-- Restock Station "+" badge
-- Every friendly Restock Station nearby (yours and other players') gets a
-- green-ringed badge with a white "+" above its nameplate, so it is easy to spot.
-- On your own Restock Station the draining timer circle is there too, so the "+"
-- moves up to sit just above the timer circle and never overlaps it.
-- ##########################################################################
local function RS_IsFriendlyRestock(PLATE)
	if (PLATE == nil or PLATE.entityId == nil) then
		return false;
	end
	local info = PLATE.info or {};
	if (info.hostile) then
		return false;
	end
	local n = PP_NormName(info.name);
	local d = PP_NormName(info.deployableType);
	if (string.find(n, "restock station", 1, true) or string.find(d, "restock station", 1, true)) then
		return true;
	end
	-- the stored info may have been renamed earlier: ask the game directly
	local fresh = Game.GetTargetInfo(PLATE.entityId);
	if (fresh and not fresh.hostile) then
		n = PP_NormName(fresh.name);
		d = PP_NormName(fresh.deployableType);
		if (string.find(n, "restock station", 1, true) or string.find(d, "restock station", 1, true)) then
			return true;
		end
	end
	return false;
end

local function RS_GetBadge(PLATE)
	if (PLATE == nil or PLATE.GROUP == nil) then
		return nil;
	end
	if (PLATE.RS_BADGE == nil or PLATE.RS_BADGE_GROUP ~= PLATE.GROUP) then
		PLATE.RS_BADGE = PLATE.GROUP:GetChild("rs_plus");
		PLATE.RS_BADGE_GROUP = PLATE.GROUP;
		PLATE.RS_SHOWN = nil;
		PLATE.RS_POS = nil;
	end
	return PLATE.RS_BADGE;
end

-- Show or hide the "+" badge on one plate. Returns true if it is shown.
function RS_UpdateBadge(PLATE)
	local B = RS_GetBadge(PLATE);
	if (B == nil) then
		return false;
	end
	local show = io_Enabled and RS_IsFriendlyRestock(PLATE);
	-- The "+" badge is drawn in its own 3D world frame now (see WF_ below),
	-- so the copy on the nameplate always stays hidden.
	if (PLATE.RS_SHOWN ~= false) then
		B:Show(false);
		PLATE.RS_SHOWN = false;
	end
	if (not show) then
		return false;
	end
	-- own station with a timer circle: stack the "+" above the circle
	local aboveTimer = false;
	if (PLATE.tag ~= nil and DEP_CirclesOn and DEP_Timers[PLATE.tag] ~= nil) then
		aboveTimer = true;
	end
	local pos = aboveTimer and "above" or "normal";
	if (PLATE.RS_POS ~= pos) then
		if (aboveTimer) then
			-- timer circle: bottom +31, 44 tall (outer ring up to ~+79); badge 32 tall on top of it
			B:SetDims("center-x:50%; bottom:100%+87; width:32; height:32;");
		else
			B:SetDims("center-x:50%; bottom:100%+31; width:44; height:44;");   -- same spot and size as the timer circle
		end
		PLATE.RS_POS = pos;
	end
	PLATE.RS_SHOWN = true;   -- this plate is a friendly Restock Station
	return true;
end

-- Keep friendly Restock Station plates visible (even at full health, or if they
-- were treated as a hidden powerup). The health bar still follows Hide Full Health Bars.
local RS_OldUpdateVisibility = PLATE_UpdateVisibility;
PLATE_UpdateVisibility = function(PLATE)
	RS_OldUpdateVisibility(PLATE);
	if (PLATE == nil) then return end
	local shown = RS_UpdateBadge(PLATE);
	if (shown) then
		PLATE.FRAME:Show(true);
		if (PLATE.GROUP ~= nil) then
			PLATE.GROUP:Show(true);
		end
		if (PLATE.entityId) then
			Component.GenerateEvent("MY_HIDE_ENTITY_PLATE", {entityId=PLATE.entityId, hide=true});
		end
	end
end

-- After a plate's widgets are (re)built, put the badge back if needed.
local RS_OldCreateElements = PLATE_CreateElements;
PLATE_CreateElements = function(PLATE)
	RS_OldCreateElements(PLATE);
	if (PLATE ~= nil) then
		PLATE.RS_BADGE = nil;
		RS_UpdateBadge(PLATE);
	end
end

-- A recycled plate must not carry the "+" to its next entity.
local RS_OldRecycleOut = PLATE_RecycleOut;
PLATE_RecycleOut = function(PLATE)
	if (PLATE ~= nil and PLATE.tag ~= nil and WF_Remove ~= nil) then
		WF_Remove(PLATE.tag);
	end
	if (PLATE ~= nil and PLATE.RS_BADGE ~= nil) then
		PLATE.RS_BADGE:Show(false);
		PLATE.RS_SHOWN = false;
		PLATE.RS_POS = nil;
	end
	return RS_OldRecycleOut(PLATE);
end

-- Make sure nearby Restock Stations have a plate, even if no "available" event came.
local RS_OldRefreshPulse = PP_RefreshPulse;
PP_RefreshPulse = function(...)
	RS_OldRefreshPulse(...);
	if (io_Enabled and Game.GetAvailableTargets) then
		for _, entityId in ipairs(Game.GetAvailableTargets() or {}) do
			local tag = tostring(entityId);
			if (not w_PLATES[tag] and not w_ToRecycle[tag]) then
				local info = Game.GetTargetInfo(entityId);
				if (info and not info.hostile and (string.find(PP_NormName(info.name), "restock station", 1, true)
						or string.find(PP_NormName(info.deployableType), "restock station", 1, true))) then
					OnEntityAvailable({entityId = entityId});
				end
			end
		end
	end
	for _, PLATE in pairs(w_PLATES) do
		RS_UpdateBadge(PLATE);
	end
end


-- ##########################################################################
-- 3D world markers: deployable timer circle and Restock Station "+"
-- These are no longer drawn on the nameplate. Each deployable that needs one
-- gets its own TrackingFrame, attached to the deployable (same FX_Head point as
-- the nameplate) and facing the camera with LookAt("camera"), the way the stock
-- objective markers and loot labels sit in the world. That keeps it a fixed size
-- in the 3D world, so it gets smaller as you walk away.
-- ##########################################################################
local WF_Markers = {};          -- tag -> marker {FRAME, ANCHOR, GROUP, ...}
local WF_WORLD_SCALE = 1;       -- size of the marker (1 = same pixel size as a normal nameplate)
WF_Remove = nil;

local function WF_Create(tag, entityId)
	local M = {};
	M.tag = tag;
	M.entityId = entityId;
	M.FRAME = Component.CreateFrame("TrackingFrame");
	M.FRAME:SetBounds(-80, -100, 160, 200);
	M.FRAME:SetScene("world");
	M.FRAME:SetParam("cullalpha", 1);   -- 1 = fully visible even where the deployable model is in front (0 = hidden behind it)
	M.ANCHOR = M.FRAME:GetAnchor();
	local ok = M.ANCHOR:BindToEntity(entityId, "FX_Head", false, true);
	if (ok) then
		M.ANCHOR:SetParam("translation", {x=0, y=0, z=0.6});
		M.ANCHOR:SetParam("entity_bounds_offset", {x=0, y=0, z=0});
	else
		M.ANCHOR:SetParam("entity_bounds_offset", {x=0, y=0, z=1});
	end
	M.ANCHOR:LookAt("camera", 0);
	M.ANCHOR:SetParam("scale", {x=WF_WORLD_SCALE, y=WF_WORLD_SCALE, z=WF_WORLD_SCALE});
	M.GROUP = Component.CreateWidget("world_dep_marker", M.FRAME);
	local g = M.GROUP:GetChild("dep_timer");
	M.CIRCLE = { GROUP = g, RING = g:GetChild("ring"), TRACK = g:GetChild("track"), SOLID = g:GetChild("solid"), HEALTH = g:GetChild("health"), TEXT = g:GetChild("text") };
	M.BADGE = M.GROUP:GetChild("rs_plus");
	M.FRAME:Show(true);
	WF_Markers[tag] = M;
	return M;
end

WF_Remove = function(tag)
	local M = WF_Markers[tag];
	if (M == nil) then
		return;
	end
	WF_Markers[tag] = nil;
	if (M.ANCHOR ~= nil) then
		M.ANCHOR:BindToEntity(nil);
	end
	if (M.GROUP ~= nil) then
		Component.RemoveWidget(M.GROUP);
	end
	if (M.FRAME ~= nil) then
		M.FRAME:Show(false);
		Component.RemoveFrame(M.FRAME);
	end
end

-- Draw the timer circle on a marker (same look as before on the nameplate).
-- Inner Health ring (Both mode): drains with the deployable's health.
-- health_pct is 0..1 on the plate; if unknown, ask the game; if still unknown, assume full.
function WF_HealthPct(M)
	-- Game.GetTargetVitals returns health_pct (0..1), Health and MaxHealth (the working
	-- Deployables panel in InfoBucket reads health_pct first). Use health_pct when it is
	-- above 0; otherwise Health / MaxHealth; otherwise, if nothing says 0, assume full.
	-- Health sent by InfoBucket with DEP_TIMER (same value as the Deployables list).
	local sent = DEP_Timers[M.tag];
	if (sent ~= nil and tonumber(sent.health) ~= nil) then
		local hp = tonumber(sent.health);
		if (hp < 0) then hp = 0; end
		if (hp > 1) then hp = 1; end
		return hp;
	end
	local PLATE = w_PLATES[M.tag];
	local id = M.entityId;
	if (PLATE ~= nil and PLATE.entityId ~= nil) then
		id = PLATE.entityId;   -- the same id the rest of the nameplates use
	end
	local sources = {};
	if (id ~= nil and Game.GetTargetVitals ~= nil) then
		sources[#sources + 1] = Game.GetTargetVitals(id);
	end
	if (PLATE ~= nil) then
		sources[#sources + 1] = PLATE.vitals;
	end
	local sawZero = false;
	for _, v in ipairs(sources) do
		if (v ~= nil) then
			local hp = tonumber(v.health_pct);
			if (hp ~= nil and hp > 1) then hp = hp / 100; end
			local h = tonumber(v.Health);
			local mx = tonumber(v.MaxHealth);
			local ratio = nil;
			if (h ~= nil and mx ~= nil and mx > 0) then
				ratio = h / mx;
			end
			local pct = nil;
			if (hp ~= nil and hp > 0) then
				pct = hp;
			elseif (ratio ~= nil and ratio > 0) then
				pct = ratio;
			end
			if (pct ~= nil) then
				if (pct > 1) then pct = 1; end
				return pct;
			end
			if (hp ~= nil or ratio ~= nil) then
				sawZero = true;
			end
		end
	end
	if (sawZero) then
		return 0;
	end
	return 1;
end

function WF_DrawHealth(M)
	-- Use the inner "solid" ring widget: it is the ring that was visible in Both mode before.
	-- The separate "health" widget never showed up in game, so it stays hidden.
	local H = M.CIRCLE.SOLID;
	if (H == nil) then H = M.CIRCLE.HEALTH; end
	if (H == nil) then return end
	if (M.CIRCLE.HEALTH ~= nil and M.CIRCLE.HEALTH ~= H) then
		M.CIRCLE.HEALTH:Show(false);
	end
	if (M.HP_TEX ~= true and H.SetTexture ~= nil) then
		H:SetTexture("dep_charge", "c100");
		M.HP_TEX = true;
	end
	local pct = WF_HealthPct(M);
	local frame = math.floor(pct * 100 + 0.5);
	if (frame > 100) then frame = 100; end
	local color;
	if (pct > 0.5) then
		color = "#33FF33";
	elseif (pct >= 0.2) then
		color = "#FFDD00";
	else
		color = "#FF3333";
	end
	if (frame < 1) then frame = 1; end   -- keep at least a sliver; never hide the inner ring
	if (M.HP_FRAME ~= frame) then
		H:SetRegion("c" .. frame);
		M.HP_FRAME = frame;
	end
	H:Show(true);
	H:SetParam("tint", color);
	M.HP_COLOR = color;
end

local function WF_DrawCircle(M, t)
	local C = M.CIRCLE;
	local elapsed = (DEP_NowMs() - t.created) / 1000;
	local text, color, frame;
	if (t.duration ~= nil and t.duration > 0) then
		local remaining = math.max(0, t.duration - elapsed);
		local ratio = remaining / t.duration;
		text = DEP_FormatCircle(remaining, false);
		frame = math.floor(ratio * 100 + 0.5);
		if (frame > 100) then frame = 100; end
		if (ratio > 0.5) then
			color = "#33FF33";
		elseif (ratio >= 0.2) then
			color = "#FFDD00";
		else
			color = "#FF3333";
		end
	else
		text = DEP_FormatCircle(elapsed, true);
		color = "#80E0FF";
		frame = 100;
	end
	if (M.STYLE ~= DEP_CircleStyle) then
		local style = DEP_CircleStyle;
		if (C.TRACK ~= nil) then
			C.TRACK:Show(style ~= "solid");
		end
		if (C.SOLID ~= nil) then
			C.SOLID:SetDims("center-x:50%; center-y:50%; width:100%; height:100%;");
			-- Solid Ring mode: the solid ring. Both mode: this same inner ring shows Health.
			if (style == "both" and DEP_ShowHealth and C.SOLID.SetTexture ~= nil) then
				C.SOLID:SetTexture("dep_charge", "c100");
				M.HP_TEX = true;
			elseif (C.SOLID.SetTexture ~= nil) then
				C.SOLID:SetTexture("dep_ring");
				M.HP_TEX = false;
			end
			C.SOLID:Show(style == "solid" or style == "both");
		end
		if (C.HEALTH ~= nil) then
			C.HEALTH:Show(false);
		end
		M.HP_FRAME = nil;
		M.HP_COLOR = nil;
		M.HP_SHOWN = nil;
		if (style == "both") then
			C.RING:SetDims("center-x:50%; center-y:50%; width:138%; height:138%;");
		else
			C.RING:SetDims("center-x:50%; center-y:50%; width:100%; height:100%;");
		end
		M.STYLE = style;
		M.FRAME_NO = nil;
	end
	if (M.FRAME_NO ~= frame) then
		if (frame < 1 or DEP_CircleStyle == "solid") then
			C.RING:Show(false);
		else
			C.RING:SetRegion("c" .. frame);
			C.RING:Show(true);
		end
		M.FRAME_NO = frame;
	end
	if (M.TEXT ~= text) then
		C.TEXT:SetText(text);
		M.TEXT = text;
	end
	if (M.COLOR ~= color) then
		C.RING:SetParam("tint", color);
		-- Both + Show Health Circle: the inner ring's colour comes from health (WF_DrawHealth),
		-- not from the timer.
		if (C.SOLID ~= nil and not (DEP_CircleStyle == "both" and DEP_ShowHealth)) then
			C.SOLID:SetParam("tint", color);
		end
		M.COLOR = color;
	end
	if (not M.CIRCLE_SHOWN) then
		C.GROUP:Show(true);
		M.CIRCLE_SHOWN = true;
	end
	-- Draw health after the circle group is shown.
	if (DEP_CircleStyle == "both" and DEP_ShowHealth) then
		WF_DrawHealth(M);
	end
end

-- Update one marker: which entity, does it need a circle and/or a "+".
local function WF_Update(tag, PLATE)
	local t = nil;
	-- Nameplates turned off (Enable Nameplates / Show nameplates): no 3D markers either.
	if (DEP_CirclesOn and io_Enabled) then
		t = DEP_Timers[tag];
	end
	local restock = false;
	if (PLATE ~= nil and io_Enabled) then
		restock = RS_IsFriendlyRestock(PLATE);
	end
	if ((t == nil and not restock) or PLATE == nil or PLATE.entityId == nil) then
		WF_Remove(tag);
		return;
	end
	local M = WF_Markers[tag];
	if (M == nil) then
		M = WF_Create(tag, PLATE.entityId);
	end
	if (t ~= nil) then
		WF_DrawCircle(M, t);
	elseif (M.CIRCLE_SHOWN) then
		M.CIRCLE.GROUP:Show(false);
		M.CIRCLE_SHOWN = false;
	end
	if (restock) then
		local pos = (t ~= nil) and "below" or "center";
		if (M.BADGE_POS ~= pos) then
			if (t ~= nil) then
				-- own Restock Station: smaller "+" above the timer circle.
				-- Outer ring ~61 px (top ~30 px above centre) + ~5 px gap + 16 px half badge = ~51 px.
				-- The timer circle itself is not moved; the frame reaches 100 px above its centre.
				M.BADGE:SetDims("center-x:50%; center-y:50%-51; width:32; height:32;");
			else
				-- other players' Restock Station: "+" where the timer circle would be, same size
				M.BADGE:SetDims("center-x:50%; center-y:50%; width:44; height:44;");
			end
			M.BADGE_POS = pos;
		end
		if (not M.BADGE_SHOWN) then
			M.BADGE:Show(true);
			M.BADGE_SHOWN = true;
		end
	elseif (M.BADGE_SHOWN) then
		M.BADGE:Show(false);
		M.BADGE_SHOWN = false;
	end
end

-- Sync all markers with the current timers and Restock Stations.
function WF_SyncAll()
	local want = {};
	for tag, PLATE in pairs(w_PLATES) do
		want[tag] = PLATE;
	end
	for tag in pairs(WF_Markers) do
		if (want[tag] == nil) then
			WF_Remove(tag);
		end
	end
	for tag, PLATE in pairs(want) do
		WF_Update(tag, PLATE);
	end
end

local WF_OldRefreshPulse = PP_RefreshPulse;
PP_RefreshPulse = function(...)
	WF_OldRefreshPulse(...);
	WF_SyncAll();
end

-- 1 second timer updates: redraw the world markers too.
local WF_OldUpdateAllCircles = DEP_UpdateAllCircles;
DEP_UpdateAllCircles = function()
	WF_OldUpdateAllCircles();
	WF_SyncAll();
end

-- ##########################################################################
-- Hide Deployable Names (InfoBucket > Deployables, default on)
-- When on, the normal nameplate (name + health bar) of a deployable that has a
-- 3D world marker (timer circle or Restock "+") is hidden, so the name does not
-- show behind the marker. The marker itself is separate and stays visible.
-- When off, or when the marker goes away, the nameplate shows normally again.
-- ##########################################################################
local WF_HideNames = true;

local function WF_ApplyNameHide(tag, PLATE)
	if (PLATE == nil or PLATE.FRAME == nil) then
		return;
	end
	local hide = WF_HideNames and WF_Markers[tag] ~= nil;
	if (hide) then
		PLATE.FRAME:Show(false);
		PLATE.WF_NAME_HIDDEN = true;
	elseif (PLATE.WF_NAME_HIDDEN) then
		PLATE.WF_NAME_HIDDEN = nil;
		PLATE_UpdateVisibility(PLATE);
	end
end

local HN_OldSyncAll = WF_SyncAll;
WF_SyncAll = function()
	HN_OldSyncAll();
	for tag, PLATE in pairs(w_PLATES) do
		WF_ApplyNameHide(tag, PLATE);
	end
end

-- Any visibility update can show the plate again: hide it again afterwards.
local HN_OldUpdateVisibility = PLATE_UpdateVisibility;
PLATE_UpdateVisibility = function(PLATE)
	HN_OldUpdateVisibility(PLATE);
	if (PLATE ~= nil and PLATE.tag ~= nil and PLATE.FRAME ~= nil and WF_HideNames and WF_Markers[PLATE.tag] ~= nil) then
		PLATE.FRAME:Show(false);
		PLATE.WF_NAME_HIDDEN = true;
	end
end

function WF_SetHideNames(on)
	on = (on == true or on == "true");
	if (on ~= WF_HideNames) then
		WF_HideNames = on;
		for tag, PLATE in pairs(w_PLATES) do
			WF_ApplyNameHide(tag, PLATE);
		end
	end
end

local HN_OldOnNameplateOption = IB_OnNameplateOption;
IB_OnNameplateOption = function(data)
	if (type(data) == "string") then
		if (string.sub(data, 1, 5) == "SYNC|") then
			local v = string.match(data, "DEP_HIDE_NAMES=b:([^;]*)");
			if (v ~= nil) then
				WF_SetHideNames(v);
			end
		elseif (string.sub(data, 1, 15) == "DEP_HIDE_NAMES|") then
			local _, _, v = string.match(data, "^([^|]+)|([^|]*)|(.*)$");
			WF_SetHideNames(v);
			return;
		end
	end
	return HN_OldOnNameplateOption(data);
end

-- Health changed: update the inner Health ring right away (also while the nameplate is hidden).
local HP_OldUpdateVitals = PLATE_UpdateVitals;
PLATE_UpdateVitals = function(PLATE, dur)
	HP_OldUpdateVitals(PLATE, dur);
	if (PLATE ~= nil and PLATE.tag ~= nil and DEP_CircleStyle == "both" and DEP_ShowHealth) then
		local M = WF_Markers[PLATE.tag];
		if (M ~= nil and M.CIRCLE_SHOWN) then
			WF_DrawHealth(M);
		end
	end
end

-- ##########################################################################
-- Show Health Circle (InfoBucket > Deployables, default off)
-- In Both style, on = the inner ring shows live health; off = the inner ring is
-- the normal solid ring (in the timer colour). Other styles are not changed.
-- Arrives on its own ("DEP_SHOW_HEALTH|b|true") or inside the batched SYNC.
-- ##########################################################################
local function DEP_SetShowHealth(v)
	local on = (v == true or v == "true");
	if (on ~= DEP_ShowHealth) then
		DEP_ShowHealth = on;
		for _, M in pairs(WF_Markers) do
			M.STYLE = nil;      -- re-apply ring textures / sizes on the next draw
			M.HP_TEX = nil;
			M.COLOR = nil;
		end
		DEP_UpdateAllCircles();   -- also redraws the world markers
	end
end

local SH_OldOnNameplateOption = IB_OnNameplateOption;
IB_OnNameplateOption = function(data)
	if (type(data) == "string") then
		if (string.sub(data, 1, 5) == "SYNC|") then
			local v = string.match(data, "DEP_SHOW_HEALTH=b:([^;]*)");
			if (v ~= nil) then
				DEP_SetShowHealth(v);
			end
		elseif (string.sub(data, 1, 16) == "DEP_SHOW_HEALTH|") then
			local _, _, v = string.match(data, "^([^|]+)|([^|]*)|(.*)$");
			DEP_SetShowHealth(v);
			return;
		end
	end
	return SH_OldOnNameplateOption(data);
end
