
-- internal version 1.0.0 | 2026-12-26 | initial internal version stamp
--
-- EntityRules
--	basic rules, like which icon/color/data to display for which entities under what circumstances
--   by: John Su
--	 modifications by: TuffGhost

--[[
	rules = EntityRules.GetRules(info)				-- get entity rules based on info
													rules = {
														title				-- title
														name				-- name
														use_icon			-- use an icon (on entityPlates)
														worldmap			-- show on world map
														radar				-- show on radar
														texture				-- texture of icon
														region				-- region of icon
														relationship		-- relationship to player
														stage				-- difficulty level in relation to player
														marker_scale		-- scale of marker
														edge_mode			-- edge mode to use (see MapMarker.EDGE_* from lib_MapMarker)
														min_zoom
														max_zoom
													}
--]]

require "lib/lib_MapMarker";
require "./lib/lib_ConColor" -- ARES-35 port: local copy (lib_ConColor is not in ARES-35)
require "./lib/lib_ChatLib" -- ARES-35 port: local copy (lib_ChatLib is not in ARES-35)
require 'string'

-- regions map to "deployables" texture
local DEPLOYABLE_CATEGORIES = {
	["default"]					= {region="generic", scale=1.0, radar=true, worldMap=true},
	["Turret"]					= {region="turret"},
	["Mannable Turret"]			= {region="big_turret", scale=1.5},
	["Shield"]					= {region="shield"},
	["Repair Station"]			= {region="station"},
	["Charged Pulse"]			= {region="pulse"},
	["Loadout Station"]			= {texture="icons", region="battleframe_station", use_icon=true},
	["Forge"]					= {texture="icons", region="forge", use_icon=true},
	["Manufacturing Terminal"]	= {texture="icons", region="refining", scale=1.5}, -- ARES-35 fix: no "crafting" region on ARES-35
	["Vending Machine"]			= {texture="icons", region="vendor"}, -- ARES-35 fix: no "slotmachine" region on ARES-35
	["Glider pad"]				= {texture="icons", region="glider"},
	["Adventurer's Glider Pad"] = {texture="icons", region="glider"},
	["SIN Tower"]				= {region="sin_tower", worldMap=false},
	["Spawner"]					= {region="generic"},	-- TODO: Chosen-ify
	["Arcporter"]				= {region="generic"},
	["New You"]					= {texture="icons", region="fashion"},
	["PVP Terminal"]			= {texture="icons", region="two_flags"},
	["Army Terminal"]			= {texture="icons", region="Army"},
	["Surface Deposit"]			= {texture="icons", region="raw_resource", use_icon=true, scale=1.0, radar=true, worldMap=true},
	
	
}

--local DEPLOYABLE_TYPE_IDS = {}

local VEHICLE_CLASSES = {
	["default"]				= {region="generic", radar = true, worldMap=true, scale=1.0},
	["Dropship"]			= {region="dropship", radar = true, worldMap=true, scale=1.75, min_zoom=0.25},
	["Battlecruiser"]		= {region="battlecruiser", radar = true, worldMap=true, scale=2.5, min_zoom=0},
	["LGV"]					= {region="lgv", radar = true, worldMap=true},
	["MGV"]					= {region="mgv", radar = true, worldMap=true, scale=1.25},
	["HGV"]					= {region="hgv", radar = true, worldMap=true, scale=1.25},
	["Cargo"]				= {region="hgv", radar = true, worldMap=true, scale=1.25},
	["Train"]				= {region="hgv", radar = true, worldMap=true, scale=1.25},
}


-- regions map to "icons" texture
local TITLE_ID_CATEGORIES = {
	["6"]				= {region="business"},	-- "Loadout Vendor"
	["8"]				= {region="business"},	-- "Calldown Vendor"
	["16"]				= {region="business"},	-- "Aesthetics Vendor"
	["17"]				= {region="business"},	-- "General Vendor"
	["37"]				= {region="business"},	-- "Faction Vendor: Crimson Storm"
	["45"]				= {region="business"},	-- "Vehicle Component Vendor"
	["46"]				= {region="business"},	-- "Accord Stock Gear Vendor"
	["49"]				= {region="business"},	-- "Bartender"
	["103"]				= {region="business"},	-- "Crafting Component Vendor"
	["104"]				= {region="business"},	-- "Beta Crystite Vendor"
	["105"]				= {region="business"},	-- "Classified Tech Vendor"
	["106"]				= {region="business"},	-- "Starter Component Vendor"
	["109"]				= {region="business"},	-- "Battle Arena Vendor"
	["110"]				= {region="business"},	-- "Omnidyne - M Vendor"
	["111"]				= {region="business"},	-- "Astrek Vendor"
	["112"]				= {region="business"},	-- "HelioSys Vendor"
	["113"]				= {region="business"},	-- "Kisuton Vendor"
	["132"]				= {region="business"},	-- "Beta Starter Pack Quartermaster"
	["138"]				= {region="business"},	-- "Omnidyne Vendor"
	["315"]				= {region="business"},	-- "Rep Vendors"
	["276"]				= {region="business"},	-- "Pilot Token Vendor"
	["420"]				= {region="business"},	-- "Specialty Goods"
	["421"]				= {region="business"},	-- "Weapon and Ability Modules"
	["422"]				= {region="business"},	-- "Campaign Equipment"
	["174"]				= {region="mystery"},	-- "Infobot"
}

local framenamesnear = {
	onfly = "DragonFly",
	recat = "FireCat",
	rclaw = "TigerClaw",
	Rhino = "Rhino",
	Dread = "Dred",
	mmoth = "Mammoth",
	senal = "Arsenal",
	sault = "Assault",
	otech = "Biotech",
	cluse = "Recluse",
	ineer = "Engineer",
	stion = "Bastion",
	ctron = "Electron",
	Recon = "Recon",
	thawk = "NightHawk",
	aptor = "Raptor",
}

local framenearPTS = {
	["231698"] = "DragonFly",
	["231670"] = "FireCat",
	["231410"] = "TigerClaw",
	["231425"] = "Rhino",
	["231825"] = "Dred",
	["231644"] = "Mammoth",
	["231827"] = "Assault",
	["231826"] = "Biotech",
	["231527"] = "Recluse",
	["231824"] = "Engineer",
	["231805"] = "Bastion",
	["231694"] = "Electron",
	["231823"] = "Recon",
	["231544"] = "NightHawk",
	["231528"] = "Raptor",
}

 local hideme = {
	 "bandit cache torch",
	 "bandit cache",
	 "bandit shelter",
	 "bandit torch",
	 "large cover",
	 "bandit barricade",
	 "bandit barrel",
	 "supply crate interacted",
	 "copy of chosen sentinal - accord tent",
	 }




local HOSTILE = "hostile";
local NEUTRAL = "neutral";
local NPC = "npc";
local SQUAD = "squad";
local PLATOON = "platoon";
local ARMY = "army";
local ME = "me";
local DRAGON = "dragon";
local FRIECAT = "firecat";
local TIGERCLAW = "tigerclaw";
local RHINO = "rhino";
local DRED = "dred";
local MAMM = "mamm";
local ARSE = "arse";
local ASSAULT = "assault";
local BIOTECH = "biotech";
local RECLUSE = "recluse";
local ENG = "eng";
local BASTION = "bastion";
local ELECTRON = "electron";
local RECON = "recon";
local NIGHTHAWK = "nighthawk";
local RAPTOR = "raptor";
local SALVAGE = "salvage";
local COMMON = "common";
local UNCOMMON = "uncommon";
local RARE = "rare";
local EPIC = "epic";
local PROTOTYPE = "prototype";
local LEGENDARY = "legendary";

local g_entityInfo;
local GetNonNil;

EntityRules = {};
PTSEntityRules = {};


function EntityRules.GetRules(info)
	local myTargetId = Player.GetTargetId();
	local myTeamId = Player.GetTeamId();
	local my_effective_level = (Player.GetLevel and Player.GetLevel()) or 1; -- ARES-35 port: was Player.GetEffectiveLevel()
	
	local myArmyId = (Game.GetTargetInfo(myTargetId) or {}).armyId; -- ARES-35 port: guard nil info
	local hostile = (info.hostile or (myTeamId and info.teamId and not isequal(myTeamId, info.teamId)))
	
	
	local marker_scale = 1;
	
	-- visibility
	local worldmap = true;
	local radar = true;
	
	-- labels
	local title = info.title;
	local name = info.name;
	local armyname;


	
	
	 if (info.type == "character" and not info.isNpc and (info.battleframe or info.frame_url or info.frame)) then
		local fullname = tostring(info.name)
		local fulltag = string.match(fullname, "%[.*%]")
		if fulltag ~= nil then
		local tag = string.sub(fulltag, 2, -2)
		armyname = tag
		name = ChatLib.StripArmyTag(info.name);
		else
		name = info.name
		end
	end

	
	local cyname;
	local shname;
	local lhname;
	local saname;
	local laname;
	local faction = info.faction
	local DeployablePowerups;
	local framename;
	local nameofframe;
	
	
	if (info.type == "character" and info.isNpc) then
		if info.name == nil then
		info.name = info.title
		name = info.title
		end
	 end
	 
	--[[ 
 if name ~= nil then
	local lowname = string.lower(info.name)
	if string.match(lowname, "jump") then
	name = nil
	end
end
	--]]
	 
	for _,v in ipairs(hideme) do
	if info.name ~= nil then
	local lowname = string.lower(info.name)
	 if lowname == v then
	 name = nil
	 end
	 end
end
	 
	 
		 if (((info.type == "deployable" and (info.name == nil or info.name == "Ammo Powerup")) or info.name == "Supply Station") and not info.hidden) then
		info.name = info.deployableType
		DeployablePowerups = true
		local depname = tostring(info.name)
		local title = depname
		title = string.gsub(title, "_", "")
		if title ~= nil then
		name = title
		--else
		--name = info.deployableType
	 end
	 end
	 
	 
	 

	if string.match(tostring(info.name), "SIN Imprint") then
	info.name = "SIN Imprint"
	name = "SIN Imprint"
	end
	 
	 
	 if info.deployableCategory == "Surface Deposit" and info.name == nil then
	 info.name = info.deployableType
	 name = info.deployableType
	 end
	 
	 if name == "Metallics Surface Deposit" then 
		name = "Iron Surface Deposit"
	end
	 
	 
	 if string.match(tostring(info.deployableType), "Invisible Object") then
	 name = nil
	 end
	 
	 if info.faction == "bandit" and info.characterType == "Human NPC" and info.name == nil then
	 name = "Ninja"
	 end
	 
	 
	 if info.type == "loot" then
	if info.name == "Shell Fragments" then
		name = ""
	end
	if info.name == "Bone Fragments" then
		name = ""
	end
	if info.name == "Biomass Samples" then
		name = ""
	end
	if info.name == "Crystatic Biofluids" then
		name = ""
	end
	if info.name == "Iron Ore" then
		name = ""
	end
	if info.name == "Tungsten Ore" then
		name = ""
	end
	if info.name == "Titanium Ore" then
		name = ""
	end
	if info.name == "Uranium Ore" then
		name = ""
	end
	if info.name == "Melded Chitin Fragment" then
		name = ""
	end
	if info.name == "Melded Blood Sample" then
		name = ""
	end
	if info.name == "Melded Muscle Tissue" then
		name = ""
	end
	
	if info.name == "Supercharge!" then
		name = ""
	end
	
	if info.name == "Refresh!" then
		name = ""
	end
	
	if info.name == "Damage Up!" then
		name = ""
	end
	
	if info.name == "Melded DNA Solution" then
		name = ""
	end
	if info.name == "Small Health Powerup" then
	name = ""
	end
	if info.name == "Health Powerup"then
	name = ""
	end
	if info.name == "Small Ammo Powerup" then
	name = ""
	end
	if info.name == "Ammo Powerup" then
	name = ""
	end
	 end
	 
	 
	 if (info.name == "Battleframe Garage") then
	 info.name = nil;
	 end
	 
	 if (info.name == "Mobile Battleframe Garage") then
	 info.name = nil;
	 end
	
	 if (info.name == "Battleframe Station") then
	 info.name = nil;
	 end
	
	if (info.name == "Mobile Battleframe Station") then
	 info.name = nil;
	 end
	 
	 
	 if (info.type == "loot" and info.name == "Crystite") then
		cyname = tostring(info.quantity or "") .. "cy" -- ARES-35 port: guard nil quantity
		end
		
		
		

	if (info.ownerName and not title) then
		-- the owner is the title!
		title = info.ownerName;
	elseif (info.ownerId and not title) then
		-- the owner is the title!
		local ownerInfo = Game.GetTargetInfo(info.ownerId);
		if (ownerInfo and not ownerInfo.isNpc and not ownerInfo.deployableType) then
			title = ownerInfo.name;
		end
	end

	-- relationship
	local rawmats0 = info.name == "Shell Fragments";
	local rawmats1 = info.name == "Bone Fragments";
	local rawmats2 = info.name == "Biomass Samples";
	local rawmats3 = info.name == "Crystatic Biofluids";
	local rawmats4 = info.name == "Iron Ore";
	local rawmats5 = info.name == "Tungsten Ore";
	local rawmats6 = info.name == "Titanium Ore";
	local rawmats7 = info.name == "Uranium Ore";
	local rawmats8 = info.name == "Melded Chitin Fragment";
	local rawmats9 = info.name == "Melded Blood Sample";
	local rawmats10 = info.name == "Melded Muscle Tissue";
	local rawmats11 = info.name == "Melded DNA Solution";
	local damageup = info.name == "Damage Up!";
	local refresh = info.name == "Refresh!";
	local supercharge = info.name == "Supercharge!";
	
	
	local rawmatsall = rawmats1 or rawmats2 or rawmats3 or rawmats4 or rawmats5 or rawmats6 or rawmats7 or rawmats8 or rawmats9 or rawmats10 or rawmats11 or damageup or refresh or supercharge;
	
	local relationship = NEUTRAL;
	local stage;

	if info.ownerId and isequal(info.ownerId, myTargetId) then
		relationship = ME;
	elseif info.type == "loot" and not rawmatsall then
	local itemInfo = Game.GetItemInfoByType(info.itemTypeId, info.modules);
    local rarity = (itemInfo and itemInfo.rarity) or "unknown_rarity"; -- ARES-35 port: guard nil itemInfo
		relationship = NEUTRAL;
		if rarity == "salvage" then
		relationship = SALVAGE;
		elseif rarity == "common" then
		relationship = COMMON;
		elseif rarity == "uncommon" then
		relationship = UNCOMMON;
		elseif rarity == "rare" then
		relationship = RARE;
		elseif rarity == "epic" then
		relationship = EPIC;
		elseif rarity == "prototype" then
		relationship = PROTOTYPE;
		elseif rarity == "legendary" then
		relationship = LEGENDARY;
		end
		elseif rawmats0 or rawmats4 or rawmats8 then
		relationship = COMMON;
		elseif rawmats1 or rawmats5 or rawmats9 then
		relationship = UNCOMMON;
		elseif rawmats2 or rawmats6 or rawmats10 then
		relationship = RARE;
		elseif rawmats3 or rawmats7 or rawmats11 then
		relationship = EPIC;
	elseif hostile then
		relationship = HOSTILE;
		local level = info.level
		if info.effective_level and info.effective_level > 0 then
			level = info.effective_level
		end
		stage = ConColor.GetStage(level, my_effective_level);

	else
		
		if (info.faction ~= "neutral") then
			if (info.isNpc) then
				relationship = NPC;
			elseif (info.type == "character" and not info.isNpc and (info.frame_url ~= nil or info.battleframe or info.frame)) and not info.deployableType then
		-- ARES-35 fix: players are recognised by battleframe when frame_url is missing; unknown class = friendly color.
		relationship = ASSAULT;
		local getframeurl = info.frame_url and string.sub(info.frame_url, -9, -5) or "" -- 9 from the end until 5 from the end
		local framename1 = framenamesnear[getframeurl]
		framename = framename1
			if framename == "DragonFly" then
			relationship = DRAGON;
			elseif framename == "FireCat" then
			relationship = FRIECAT;
			elseif framename == "TigerClaw" then
			relationship = TIGERCLAW;
			elseif framename == "Rhino" then
			relationship = RHINO;
			elseif framename == "Dred" then
			relationship = DRED;
			elseif framename == "Mammoth" then
			relationship = MAMM;
			elseif framename == "Arsenal" then
			relationship = ARSE;
			elseif framename == "Assault" then
			relationship = ASSAULT;
			elseif framename == "Biotech" then
			relationship = BIOTECH;
			elseif framename == "Recluse" then
			relationship = RECLUSE;
			elseif framename == "Engineer" then
			relationship = ENG;
			elseif framename ==	"Bastion" then
			relationship = BASTION;
			elseif framename ==	"Electron" then
			relationship = ELECTRON;
			elseif framename == "Recon" then
			relationship = RECON;
			elseif framename == "NightHawk" then
			relationship = NIGHTHAWK;
			elseif framename == "Raptor" then
			relationship = RAPTOR;
			end
			elseif (info.type == "character" and not info.isNpc and not info.deployableType
				and not string.match(tostring(info.name or ""), "^[^|]+|[^|]*|[ADN]%d+ ~$")) then
				-- ARES-35 fix: creatures (no battleframe) use the hostile color even before they are flagged hostile.
				relationship = HOSTILE;
			end
			else
			relationship = NEUTRAL;
			local level = info.level
			if info.effective_level and info.effective_level > 0 then
				level = info.effective_level
			end
			stage = ConColor.GetStage(level, my_effective_level);
		end
	end



	
	-- icon
	local use_icon = true;
	local icon_url = nil;
	local texture = "MapMarkers";
	local region = "unit";
	local done = false;
	local min_zoom = MapMarker.ZOOM_TACTICAL_MIN;
	local max_zoom = MapMarker.ZOOM_TACTICAL_MAX;
	


	if (info.type == "character" and not info.isNpc and (info.battleframe or info.frame_url or info.frame)) then
		--Player Character
		done = true;
		icon_url = info.frame_url
		texture = "battleframes";
		
		if info.battleframe then
			region = info.battleframe;
		else
			use_icon = false
			region = "unknown";
		end
		

	end
	if (not done and info.title and TITLE_ID_CATEGORIES[tostring(info.titleId)]) then
		done = true;
		texture = "icons";
		region = TITLE_ID_CATEGORIES[tostring(info.titleId)].region;
	end
	if (not done and info.battleframe) then
		texture = "battleframes";
		--icon_url = info.frame_url --once npcs have chassis with good icons, then turn this back on
		region = info.battleframe;
		done = true;
	end
	if (not done and info.deployableType) then
		use_icon = false;
		worldmap = false;
		radar = false;
		local CAT;
		
	
		if (info.deployableCategory) then
			CAT = DEPLOYABLE_CATEGORIES[info.deployableCategory];
			
		end
		
		if (CAT) then
			done = true;
			texture = CAT.texture or "deployables";
			region = CAT.region;
			marker_scale = CAT.scale or DEPLOYABLE_CATEGORIES.default.scale;
			use_icon = GetNonNil(CAT.use_icon, use_icon);
			worldmap = true --not info.mapHidden;
			radar = true;
		end

	end
	if (not done and info.vehicleClass) then
		local CLASS = VEHICLE_CLASSES[info.vehicleClass] or VEHICLE_CLASSES.default;
		done = true;
		texture = "vehicles";
		region = CLASS.region;
		marker_scale = CLASS.scale or VEHICLE_CLASSES.default.scale;
		use_icon = GetNonNil(CLASS.use_icon, use_icon);
		min_zoom = CLASS.min_zoom or min_zoom
		max_zoom = CLASS.max_zoom or max_zoom
	end
	if (not done and info.thumper_name) then
		use_icon = false;
		marker_scale = 0.25;
		name = info.thumper_name;
		done = true;
	end
	if (not done) then
	
		if (info.faction and hostile) then
			texture = "factions";
			region = info.faction;
			-- when faction is neutral but is now aggroed, use gaea plate for now
			if (info.faction == "neutral") then 
				region = "gaea";
			end
		else
			use_icon = false;
			radar = (hostile);
			worldmap = (hostile);
			marker_scale = .5;
		end
		
		if (info.faction == "Rebels" or info.faction == "Ophanim") then
			texture = "factions";
			region = "bandit";
		end

	done = true;

	end
	
	local edge_mode = MapMarker.EDGE_NONE;
	if (info.squad_member) then
		edge_mode = MapMarker.EDGE_ICON;
		
		min_zoom = MapMarker.ZOOM_MIN;
		max_zoom = MapMarker.ZOOM_MAX;
	end
	
	if use_icon and not icon_url and not Component.GetTextureInfo(texture, region) then
		use_icon = false;
		region = nil;
	end
	

	
	return {
		name = name or "",
		title = title,
		use_icon = use_icon,
		worldmap = worldmap,
		radar = radar,
		icon_url = icon_url,
		texture = texture,
		region = region,
		relationship = relationship,
		stage = stage,
		edge_mode = edge_mode,
		min_zoom = min_zoom,
		max_zoom = max_zoom,
		marker_scale = marker_scale,
		armyname = armyname or nil,
		hostile = hostile,
		cyname = cyname or "",
		shname = shname or "",
		lhname = lhname or "",
		saname = saname or "",
		laname = laname or "",
		faction = faction,
		DeployablePowerups = DeployablePowerups,
		myTeamId = myTeamId,
	};
end

function PTSEntityRules.GetRules(info)
	local myTargetId = Player.GetTargetId();
	local myTeamId = Player.GetTeamId();
	local my_effective_level = (Player.GetLevel and Player.GetLevel()) or 1; -- ARES-35 port: was Player.GetEffectiveLevel()
	
	local myArmyId = (Game.GetTargetInfo(myTargetId) or {}).armyId; -- ARES-35 port: guard nil info
	
	local hostile = (info.hostile or (myTeamId and info.teamId and not isequal(myTeamId, info.teamId)))
	
	local marker_scale = 1;
	
	-- visibility
	local worldmap = true;
	local radar = true;
	
	-- labels
	local title = info.title;
	local name = info.name;
	local armyname;


	 if (info.type == "character" and not info.isNpc and (info.battleframe or info.frame_url or info.frame)) then
		local fullname = tostring(info.name)
		local fulltag = string.match(fullname, "%[.*%]")
		if fulltag ~= nil then
		local tag = string.sub(fulltag, 2, -2)
		armyname = tag
		name = ChatLib.StripArmyTag(info.name);
		else
		name = info.name
		end
	end
	
	
	
	local cyname;
	local shname;
	local lhname;
	local saname;
	local laname;
	local faction = info.faction
	local DeployablePowerups;
	local framename;
	local nameofframe;
	
	 
	 if (((info.type == "deployable" and info.name == nil) or info.name == "Supply Station") and not info.hidden) then
		info.name = info.deployableType
		DeployablePowerups = true
		local depname = tostring(info.name)
		local title = depname
		title = string.gsub(title, "_", "")
		if title ~= nil then
		name = title
		else
		name = info.deployableType
	 end
	 end
	 
	  if info.deployableCategory == "Surface Deposit" and info.name == nil then
	 info.name = info.deployableType
	 name = info.deployableType
	 end
	 
	 if name == "Metallics Surface Deposit" then 
		name = "Iron Surface Deposit"
	end
	 
	 
	 
	 if info.type == "loot" then
	if info.name == "Shell Fragments" then
		name = ""
	end
	if info.name == "Bone Fragments" then
		name = ""
	end
	if info.name == "Biomass Samples" then
		name = ""
	end
	if info.name == "Crystatic Biofluids" then
		name = ""
	end
	if info.name == "Iron Ore" then
		name = ""
	end
	if info.name == "Tungsten Ore" then
		name = ""
	end
	if info.name == "Titanium Ore" then
		name = ""
	end
	if info.name == "Uranium Ore" then
		name = ""
	end
	if info.name == "Melded Chitin Fragment" then
		name = ""
	end
	if info.name == "Melded Blood Sample" then
		name = ""
	end
	if info.name == "Melded Muscle Tissue" then
		name = ""
	end
	
	if info.name == "Supercharge!" then
		name = ""
	end
	
	if info.name == "Refresh!" then
		name = ""
	end
	
	if info.name == "Damage Up!" then
		name = ""
	end
	
	if info.name == "Melded DNA Solution" then
		name = ""
	end
	if info.name == "Small Health Powerup" then
	name = ""
	end
	if info.name == "Health Powerup"then
	name = ""
	end
	if info.name == "Small Ammo Powerup" then
	name = ""
	end
	if info.name == "Ammo Powerup" then
	name = ""
	end
	 end
	 
	 
	 if (info.name == "Battleframe Garage") then
	 info.name = nil;
	 end
	 
	 if (info.name == "Mobile Battleframe Garage") then
	 info.name = nil;
	 end
	
	 if (info.name == "Battleframe Station") then
	 info.name = nil;
	 end
	
	if (info.name == "Mobile Battleframe Station") then
	 info.name = nil;
	 end
	 
	 
	 if (info.type == "loot" and info.name == "Crystite") then
		cyname = tostring(info.quantity or "") .. "cy" -- ARES-35 port: guard nil quantity
		end

	if (info.ownerName and not title) then
		-- the owner is the title!
		title = info.ownerName;
	elseif (info.ownerId and not title) then
		-- the owner is the title!
		local ownerInfo = Game.GetTargetInfo(info.ownerId);
		if (ownerInfo and not ownerInfo.isNpc and not ownerInfo.deployableType) then
			title = ownerInfo.name;
		end
	end

	-- relationship
	local rawmats0 = info.name == "Shell Fragments";
	local rawmats1 = info.name == "Bone Fragments";
	local rawmats2 = info.name == "Biomass Samples";
	local rawmats3 = info.name == "Crystatic Biofluids";
	local rawmats4 = info.name == "Iron Ore";
	local rawmats5 = info.name == "Tungsten Ore";
	local rawmats6 = info.name == "Titanium Ore";
	local rawmats7 = info.name == "Uranium Ore";
	local rawmats8 = info.name == "Melded Chitin Fragment";
	local rawmats9 = info.name == "Melded Blood Sample";
	local rawmats10 = info.name == "Melded Muscle Tissue";
	local rawmats11 = info.name == "Melded DNA Solution";
	local damageup = info.name == "Damage Up!";
	local refresh = info.name == "Refresh!";
	local supercharge = info.name == "Supercharge!";
	
	
	local rawmatsall = rawmats1 or rawmats2 or rawmats3 or rawmats4 or rawmats5 or rawmats6 or rawmats7 or rawmats8 or rawmats9 or rawmats10 or rawmats11 or damageup or refresh or supercharge;
	
	local relationship = NEUTRAL;
	local stage;
	if info.ownerId and isequal(info.ownerId, myTargetId) then
		relationship = ME;
	elseif info.type == "loot" and not rawmatsall then
	local itemInfo = Game.GetItemInfoByType(info.itemTypeId, info.modules);
    local rarity = (itemInfo and itemInfo.rarity) or "unknown_rarity"; -- ARES-35 port: guard nil itemInfo
		relationship = NEUTRAL;
		if rarity == "salvage" then
		relationship = SALVAGE;
		elseif rarity == "common" then
		relationship = COMMON;
		elseif rarity == "uncommon" then
		relationship = UNCOMMON;
		elseif rarity == "rare" then
		relationship = RARE;
		elseif rarity == "epic" then
		relationship = EPIC;
		elseif rarity == "prototype" then
		relationship = PROTOTYPE;
		elseif rarity == "legendary" then
		relationship = LEGENDARY;
		end
		elseif rawmats0 or rawmats4 or rawmats8 then
		relationship = COMMON;
		elseif rawmats1 or rawmats5 or rawmats9 then
		relationship = UNCOMMON;
		elseif rawmats2 or rawmats6 or rawmats10 then
		relationship = RARE;
		elseif rawmats3 or rawmats7 or rawmats11 then
		relationship = EPIC;
	elseif hostile then
		relationship = HOSTILE;
		local level = info.level
		if info.effective_level and info.effective_level > 0 then
			level = info.effective_level
		end
		stage = ConColor.GetStage(level, my_effective_level);
	else
		if (info.faction ~= "neutral") then
			if (info.isNpc) then
				relationship = NPC;
			elseif (info.type == "character" and info.frame_icon_id ~= nil) and not info.deployableType then
		local framenamePTS = framenearPTS[tostring(info.frame_icon_id)]
			framename = framenamePTS
			if framename == "DragonFly" then
			relationship = DRAGON;
			elseif framename == "FireCat" then
			relationship = FRIECAT;
			elseif framename == "TigerClaw" then
			relationship = TIGERCLAW;
			elseif framename == "Rhino" then
			relationship = RHINO;
			elseif framename == "Dred" then
			relationship = DRED;
			elseif framename == "Mammoth" then
			relationship = MAMM;
			elseif framename == "Arsenal" then
			relationship = ARSE;
			elseif framename == "Assault" then
			relationship = ASSAULT;
			elseif framename == "Biotech" then
			relationship = BIOTECH;
			elseif framename == "Recluse" then
			relationship = RECLUSE;
			elseif framename == "Engineer" then
			relationship = ENG;
			elseif framename ==	"Bastion" then
			relationship = BASTION;
			elseif framename ==	"Electron" then
			relationship = ELECTRON;
			elseif framename == "Recon" then
			relationship = RECON;
			elseif framename == "NightHawk" then
			relationship = NIGHTHAWK;
			elseif framename == "Raptor" then
			relationship = RAPTOR;
			end
			end
			else
			relationship = NEUTRAL;
			local level = info.level
			if info.effective_level and info.effective_level > 0 then
				level = info.effective_level
			end
			stage = ConColor.GetStage(level, my_effective_level);
		end
	end

	
	
	-- icon
	local use_icon = true;
	local icon_id = nil;
	local texture = "MapMarkers";
	local region = "unit";
	local done = false;
	local min_zoom = MapMarker.ZOOM_TACTICAL_MIN;
	local max_zoom = MapMarker.ZOOM_TACTICAL_MAX;
	local eliteLevel = 0
	
	if (info.type == "character" and not info.isNpc and (info.battleframe or info.frame_url or info.frame)) then
		--Player Character
		done = true;
		icon_id = info.frame_icon_id
		texture = "battleframes";
		if info.battleframe then
			region = info.battleframe;
		else
			use_icon = false
			region = "unknown";
		end

		eliteLevel = info.elite_level or 0
	end
	if (not done and info.title and TITLE_ID_CATEGORIES[tostring(info.titleId)]) then
		done = true;
		texture = "icons";
		region = TITLE_ID_CATEGORIES[tostring(info.titleId)].region;
	end
	if (not done and info.battleframe) then
		if hostile then
			texture = "MapMarkerSimple";
			region = "enemy";
		elseif not icon_id or icon_id == 0 then
			texture = "battleframes";
			region = info.battleframe;
		end
		done = true;
	end
	if (not done and info.deployableType) then
		use_icon = false;
		worldmap = false;
		radar = false;
		local CAT;
		
		if (info.deployableCategory) then
			CAT = DEPLOYABLE_CATEGORIES[info.deployableCategory];
		end
		
		if (CAT) then
			done = true;
			texture = CAT.texture or "deployables";
			region = CAT.region;
			marker_scale = CAT.scale or DEPLOYABLE_CATEGORIES.default.scale;
			use_icon = GetNonNil(CAT.use_icon, use_icon);
			worldmap = true --not info.mapHidden;
			radar = true;
		end
	end
	if (not done and info.vehicleClass) then
		local CLASS = VEHICLE_CLASSES[info.vehicleClass] or VEHICLE_CLASSES.default;
		done = true;
		texture = "vehicles";
		region = CLASS.region;
		marker_scale = CLASS.scale or VEHICLE_CLASSES.default.scale;
		use_icon = GetNonNil(CLASS.use_icon, use_icon);
		min_zoom = CLASS.min_zoom or min_zoom
		max_zoom = CLASS.max_zoom or max_zoom
	end
	if (not done and info.thumper_name) then
		-- thumpers!
		texture = "icons";
		region = "thumper";
		marker_scale = 0.25;
		name = info.thumper_name;
		done = true;
	end
	if (not done) then
		if (info.faction and hostile) then
			texture = "MapMarkerSimple";
			region = "enemy";
		else
			use_icon = false;
			radar = (hostile);
			worldmap = (hostile);
			marker_scale = .5;
		end
	end

	local edge_mode = MapMarker.EDGE_NONE;
	if (info.squad_member) then
		edge_mode = MapMarker.EDGE_CULLED;
		
		min_zoom = MapMarker.ZOOM_MIN;
		max_zoom = MapMarker.ZOOM_MAX;
	end
	
	--if use_icon and not (icon_id and icon_id ~= 0) and not Component.GetTextureInfo(texture, region) then
		if use_icon and not (icon_id and icon_id ~= 0) and not Component.GetTextureInfo(texture, region) then -- ARES-35 fix: CheckTextureExists does not exist on ARES-35


		use_icon = false
		region = nil
	end
	
	return {
		title = title,
		name = name or "",
		use_icon = use_icon,
		worldmap = worldmap,
		radar = radar,
		icon_id = icon_id,
		texture = texture,
		region = region,
		relationship = relationship,
		text_color = text_color,
		con_color = con_color or relationship,
		edge_mode = edge_mode,
		min_zoom = min_zoom,
		max_zoom = max_zoom,
		marker_scale = marker_scale,
		hostile = hostile,
		stage = stage,
		isDev = info.isDev,
		eliteLevel = eliteLevel,
		cyname = cyname or "",
		shname = shname or "",
		lhname = lhname or "",
		saname = saname or "",
		laname = laname or "",
		faction = faction,
		DeployablePowerups = DeployablePowerups,
		myTeamId = myTeamId,
	};
end


function GetNonNil(val, default)
	if (val ~= nil) then
		return val;
	end
	return default;
end
