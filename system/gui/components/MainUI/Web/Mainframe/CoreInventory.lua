-- ----------------------------------------------------------------------------
-- CoreInventory.lua
--   Native Core Inventory UI replacement for ARES-35 (hosted in Mainframe).
--   Matches the approved v2b layout: 6 left tabs (incl. Calldowns), search bar,
--   TYPE subtype filter, SORT selector + direction, rarity color dots,
--   4 view modes (LIST / ICONS / NAMES / GROUPED), right-side Inspector,
--   Calldown readying via Player.SlotTech, and Stock Web UI handoff for
--   server-side Destroy / Report a problem.
--
--   Firefall Lua 5.1 rules:
--     - No pcall / xpcall anywhere.
--     - Minimal top-level locals (well under 200).
--     - LF line endings, no BOM.
-- ----------------------------------------------------------------------------

require "string";
require "table";
require "math";
require "lib/lib_Items";
require "lib/lib_WebCache";
require "lib/lib_Wallet";
require "lib/lib_Slash";

-- ----------------------------------------------------------------------------
-- CONSTANTS & VISUAL PALETTE
-- ----------------------------------------------------------------------------
local CI_RARITY_ORDER = {
	common    = 1,
	salvage   = 1,
	uncommon  = 2,
	rare      = 3,
	epic      = 4,
	legendary = 5,
	powerup   = 3,
};

local CI_RARITY_COLOR = {
	common    = "#D8E0E8",
	salvage   = "#B0B8C0",
	uncommon  = "#6FD05E",
	rare      = "#4499FF",
	epic      = "#AA30EE",
	legendary = "#FF6630",
	powerup   = "#44CCEE",
};

local CI_RARITY_BG = {
	common    = "#18212B",
	salvage   = "#171E26",
	uncommon  = "#142419",
	rare      = "#122133",
	epic      = "#20162B",
	legendary = "#2A1812",
	powerup   = "#12262C",
};

local CI_RARITY_LABEL = {
	common    = "COMMON",
	salvage   = "SALVAGE",
	uncommon  = "UNCOMMON",
	rare      = "RARE",
	epic      = "EPIC",
	legendary = "LEGENDARY",
	powerup   = "POWERUP",
};

local CI_TABS = {
	{ id = "all",        label = "ALL",        sub = "ALL ITEMS" },
	{ id = "equipment",  label = "EQUIPMENT",  sub = "GEAR" },
	{ id = "materials",  label = "MATERIALS",  sub = "RESOURCES" },
	{ id = "calldowns",  label = "CALLDOWNS",  sub = "TECH" },
	{ id = "cy",         label = "CY",         sub = "RAW & REF" },   -- FA-163 CY materials matrix
};

local CI_SORT_MODES = {
	{ id = "cy",      label = "CY" },
	{ id = "rarity",  label = "Rarity" },
	{ id = "name",    label = "Name" },
	{ id = "count",   label = "Count" },
};
-- Level and Slots were removed. The old "quality" sort is now called "cy".
-- Anything else (removed or unknown) falls back to the default "rarity".
CI_SORT_KEYS = { cy = true, rarity = true, name = true, count = true };
function CI_NormalizeSortBy(by)
	if by == "quality" then return "cy"; end
	if type(by) == "string" and CI_SORT_KEYS[by] then return by; end
	return "rarity";
end

local CI_VIEW_MODES = { "list", "icons", "names", "grouped" };

local CI_COLOR = {
	TAB_IDLE_BG     = "#32506A",
	TAB_IDLE_BORDER = "#62829E",
	TAB_IDLE_TEXT   = "#DCE6F0",
	TAB_IDLE_SUB    = "#98B2C8",
	TAB_ACT_BG      = "#DFC896",
	TAB_ACT_BORDER  = "#FFF2CC",
	TAB_ACT_TEXT    = "#141C24",
	TAB_ACT_SUB     = "#3B3424",
	VIEW_IDLE_BG    = "#16212C",
	VIEW_IDLE_TEXT  = "#9AB0C4",
	VIEW_ACT_BG     = "#DFC896",
	VIEW_ACT_TEXT   = "#141C24",
	SEL_BORDER      = "#DFC896",
	GROUP_HDR_BG    = "#1B2A38",
	ROW_EVEN_BG     = "#101820",
	ROW_ODD_BG      = "#141E28",
	ROW_SEL_BG      = "#24303B",
	STATUS_OK       = "#8FD3A8",
	STATUS_WARN     = "#E5BE78",
	STATUS_INFO     = "#8FB8DF",
};

local CI_POOL_NAMES = 16;   -- 4 cols x 4 rows
local CI_POOL_ICONS = 35;   -- 7 cols x 5 rows
local CI_POOL_LIST  = 14;   -- 14 rows (used by LIST and GROUPED)
local CI_MAX_SUBTYPES = 14;
local CI_CRYSTITE_ID = 10;

-- ----------------------------------------------------------------------------
-- MODULE STATE (single table keeps top-level locals minimal)
-- ----------------------------------------------------------------------------
local CI = {
	ready       = false,
	initialized = false,
	open        = false,

	-- View & filter state
	tab         = "all",
	subtype     = "all",
	sortBy      = "rarity",
	sortAsc     = false,
	rarity      = "all",
	view        = "names",
	search      = "",
	scrollRow   = 0,
	totalRows   = 0,
	visibleRows = 4,

	-- Data
	bagItems        = {},   -- from WebCache bag/items + resources
	cacheItems      = {},   -- from Player.GetItems()
	consumables     = {},   -- from Player.GetConsumableItems() (stacked)
	allItems        = {},   -- merged normalized entries
	filteredItems   = {},   -- current filtered + sorted items
	groupedRows     = {},   -- { isHeader=true, label=..., count=... } or { isHeader=false, item=... }
	tabCounts       = {},
	subtypes        = {},   -- dynamic subtypes for active tab
	selectedKey     = nil,
	selectedItem    = nil,
	multiSelectMode = false,
	multiKeys       = {},
	crystite        = 0,
	sourceLabel     = "Waiting for bag...",
	bagUrl          = nil,
	crystiteUrl     = nil,
	bagSubscribed   = false,
	crySubscribed   = false,
	bagError        = nil,
	statusText      = "",
	statusColor     = "#8FB8DF",
	statusTimer     = nil,
	lastLoadTime    = 0,

	-- Dropdown visibility
	typeMenuOpen    = false,
	sortMenuOpen    = false,

	-- Widgets
	w = {
		tabs = {},
		views = {},
		rarityDots = {},
		cardsNames = {},
		cardsIcons = {},
		rowsList = {},
		typeRows = {},
		sortRows = {},
	},
	itemInfoCache = {},
	favorites = {},     -- saved favorite keys -> true
	suppressSlider = false,
};

-- ----------------------------------------------------------------------------
-- SMALL SAFE HELPERS (no pcall)
-- ----------------------------------------------------------------------------
local function CI_Str(v)
	if v == nil then return ""; end
	return tostring(v);
end

local function CI_Lower(v)
	if type(v) ~= "string" then
		if v == nil then return ""; end
		v = tostring(v);
	end
	return string.lower(v);
end

local function CI_Trim(s)
	if type(s) ~= "string" then return ""; end
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"));
end

local function CI_FormatNumber(n)
	n = tonumber(n) or 0;
	local neg = n < 0;
	if neg then n = -n; end
	local s = tostring(math.floor(n + 0.5));
	local k;
	while true do
		s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2");
		if k == 0 then break; end
	end
	if neg then s = "-" .. s; end
	return s;
end

-- Stat values for the inspector: whole numbers stay whole ("50"),
-- other numbers are rounded to 2 decimals and trailing zeros removed
-- ("52.71738815" -> "52.72", "10.50" -> "10.5"). Non-numbers are left as-is.
local function CI_FormatStatValue(v)
	local n = tonumber(v);
	if n == nil then return tostring(v); end
	local r = math.floor(n * 100 + 0.5) / 100;
	if r == math.floor(r) then
		return string.format("%d", math.floor(r));
	end
	local out = string.format("%.2f", r);
	out = string.gsub(out, "0+$", "");
	out = string.gsub(out, "%.$", "");
	return out;
end

local function CI_RarityKey(rawRarity, quality, isResource)
	if isResource and type(quality) == "number" and quality > 0 then
		if quality >= 1000 then return "legendary";
		elseif quality >= 901 then return "epic";
		elseif quality >= 701 then return "rare";
		elseif quality >= 401 then return "uncommon";
		else return "common";
		end
	end
	local r = CI_Lower(rawRarity);
	if CI_RARITY_COLOR[r] then
		return r;
	end
	return "common";
end

local function CI_StripMarkupName(rawName, quality)
	local name = CI_Str(rawName);
	local isCy = false;
	if string.find(name, "^CY", 1, true) then
		isCy = true;
		name = string.gsub(name, "%^CY", "");
	end
	if string.find(name, "^Q", 1, true) then
		name = string.gsub(name, "%^Q", "");
	end
	name = string.gsub(name, "%^%w+", "");
	name = CI_Trim(name);
	if name == "" then
		name = "Unknown Item";
	end
	return name, isCy;
end

local function CI_SetStatus(msg, color)
	CI.statusText = CI_Str(msg);
	CI.statusColor = color or CI_COLOR.STATUS_INFO;
	if CI.w.statusLabel then
		CI.w.statusLabel:SetText(CI.statusText);
		CI.w.statusLabel:SetTextColor(CI.statusColor);
	end
end

local function CI_LookupItemInfo(sdbId, attrMods)
	local numId = tonumber(sdbId);
	if not numId or numId <= 0 then
		return nil;
	end
	local useCache = (attrMods == nil);
	if useCache and CI.itemInfoCache[numId] ~= nil then
		if CI.itemInfoCache[numId] == false then return nil; end
		return CI.itemInfoCache[numId];
	end
	local info = nil;
	if Game and type(Game.GetItemInfoByType) == "function" then
		if attrMods ~= nil then
			info = Game.GetItemInfoByType(numId, attrMods);
		else
			info = Game.GetItemInfoByType(numId);
		end
	end
	if useCache then
		CI.itemInfoCache[numId] = info or false;
	end
	return info;
end

local function CI_TitleCase(s)
	s = CI_Str(s);
	s = string.gsub(s, "_", " ");
	s = string.gsub(s, "(%a)([%w']*)", function(first, rest)
		return string.upper(first) .. string.lower(rest);
	end);
	return CI_Trim(s);
end

-- ----------------------------------------------------------------------------
-- ITEM CATEGORIZATION (matches 6 tabs: all, equipment, materials, nanoprints,
-- supplies, calldowns)
-- ----------------------------------------------------------------------------
function CI_ClassifyCategory(info, rawItem, isConsumable)
	if isConsumable then
		return "calldowns", "Calldown";
	end

	local itemType = CI_Lower((info and info.type) or (rawItem and rawItem.type) or "");
	local uiCat    = CI_Lower((info and info.uiCategory) or (rawItem and rawItem.uiCategory) or "");
	local nameLow  = CI_Lower((info and info.name) or (rawItem and rawItem.name) or "");
	local descLow  = CI_Lower((info and info.description) or "");
	local subId    = tonumber((info and (info.subTypeId or info.item_subtype)) or (rawItem and rawItem.subTypeId)) or 0;
	local flags    = (info and info.flags) or {};

	-- Scan Hammer is flagged as type "resource" in ARES-35's SDB, but it's a calldown tool
	if itemType == "scan_hammer" or string.find(nameLow, "scan hammer", 1, true) then
		return "calldowns", "Tool";
	end

	-- Resources / materials
	if rawItem and (rawItem._isResource or rawItem.resource_type ~= nil) then
		return "materials", "Resource";
	end
	if itemType == "resource" or itemType == "mineral" or itemType == "organic"
		or itemType == "gas" or itemType == "component" or itemType == "material"
		or string.find(itemType, "resource", 1, true)
		or string.find(uiCat, "material", 1, true)
		or string.find(uiCat, "resource", 1, true)
		or (info and type(info.name) == "string" and string.find(info.name, "^CY", 1, true))
		or (rawItem and type(rawItem.quality) == "number" and rawItem.quality > 0 and itemType == "")
	then
		local sub = "Resource";
		if string.find(nameLow, "dna", 1, true) or string.find(itemType, "organic", 1, true) then
			sub = "Organic";
		elseif string.find(itemType, "component", 1, true) or string.find(nameLow, "component", 1, true) then
			sub = "Component";
		end
		return "materials", sub;
	end

	-- Nanoprints / blueprints / recipes
	if subId == 3340 or subId == 1516 or subId == 77 or subId == 87
		or string.find(itemType, "blueprint", 1, true)
		or string.find(itemType, "nanoprint", 1, true)
		or string.find(itemType, "recipe", 1, true)
		or string.find(uiCat, "blueprint", 1, true)
		or string.find(uiCat, "nanoprint", 1, true)
		or string.find(nameLow, "nanoprint", 1, true)
		or string.find(nameLow, "blueprint", 1, true)
	then
		return "nanoprints", "Nanoprint";
	end

	-- Creature parts / organic drops (never calldowns unless Player.GetConsumableItems returned them)
	if string.find(nameLow, "gland", 1, true)
		or string.find(nameLow, "hisser shell", 1, true)
		or string.find(nameLow, "mosquito wing", 1, true)
		or string.find(nameLow, "carapace", 1, true)
		or string.find(nameLow, "chitin", 1, true)
	then
		return "materials", "Organic";
	end

	-- Equipment: battleframes, weapons, abilities (incl. Multi Turret), modules, backpacks, tools
	-- Checked BEFORE Calldowns so abilities/gear with Mass/Power/Cores never get pulled into Calldowns
	if itemType == "chassis" or itemType == "frame" or itemType == "battleframe"
		or itemType == "weapon" or itemType == "primary_weapon" or itemType == "secondary_weapon"
		or itemType == "ability_module" or itemType == "ability" or itemType == "backpack"
		or itemType == "jumpjets" or itemType == "servos" or itemType == "plating"
		or itemType == "module" or itemType == "equipment" or itemType == "gear"
		or itemType == "scan_hammer" or itemType == "tool"
		or string.find(uiCat, "equip", 1, true)
		or string.find(uiCat, "weapon", 1, true)
		or string.find(uiCat, "ability", 1, true)
		or string.find(uiCat, "frame", 1, true)
		or string.find(nameLow, "scan hammer", 1, true)
		or string.find(nameLow, "multi turret", 1, true)
		or (info and info.constraints ~= nil)
		or (info and info.durability ~= nil)
	then
		local sub = "Equipment";
		if string.find(itemType, "weapon", 1, true) or string.find(nameLow, "rifle", 1, true)
			or string.find(nameLow, "cannon", 1, true) or string.find(nameLow, "launcher", 1, true)
			or string.find(nameLow, "pistol", 1, true) or string.find(nameLow, "shotgun", 1, true)
		then
			sub = "Weapon";
		elseif string.find(itemType, "chassis", 1, true) or string.find(itemType, "frame", 1, true) then
			sub = "Battleframe";
		elseif string.find(itemType, "ability", 1, true) or string.find(nameLow, "turret", 1, true) then
			sub = "Ability";
		elseif string.find(itemType, "backpack", 1, true) or string.find(itemType, "jumpjet", 1, true)
			or string.find(itemType, "servo", 1, true) or string.find(itemType, "plating", 1, true)
		then
			sub = "Component";
		elseif string.find(nameLow, "hammer", 1, true) or itemType == "tool" then
			sub = "Tool";		elseif itemType ~= "" then
			sub = CI_TitleCase(itemType);
		end
		return "equipment", sub;
	end

	-- Calldowns / consumables / tech (when listed in bag too)
	if itemType == "consumable" or itemType == "calldown" or itemType == "tech"
		or itemType == "powerup" or flags.consumable or flags.is_consumable
		or string.find(uiCat, "calldown", 1, true)
		or string.find(uiCat, "consumable", 1, true)
		or string.find(nameLow, "thumper", 1, true)
		or string.find(nameLow, "lgv", 1, true)
		or string.find(nameLow, "glider", 1, true)
		or string.find(nameLow, "ammo pack", 1, true)
		or string.find(nameLow, "health pack", 1, true)
		or string.find(descLow, "calldown", 1, true)
	then
		if string.find(nameLow, "lgv", 1, true) or string.find(nameLow, "vehicle", 1, true)
			or string.find(nameLow, "cobra", 1, true) or string.find(nameLow, "bike", 1, true)
			or string.find(nameLow, "glider", 1, true)
		then
			return "calldowns", "Vehicle";
		elseif string.find(nameLow, "thumper", 1, true) then
			return "calldowns", "Thumper";
		end
		return "calldowns", "Calldown";
	end

	-- Default: Supplies / miscellaneous
	local sub = "Supply";
	if itemType ~= "" then
		sub = CI_TitleCase(itemType);
	elseif uiCat ~= "" then
		sub = CI_TitleCase(uiCat);
	end
	return "supplies", sub;
end

-- ----------------------------------------------------------------------------
-- NORMALIZE & MERGE ITEMS FROM ALL LIVE SOURCES
-- ----------------------------------------------------------------------------
-- Shallow copy of an item-info table with one field replaced (never edits the cached info).
function CI_CopyInfoWith(info, field, value)
	local copy = {};
	for k, v in pairs(info) do copy[k] = v; end
	copy[field] = value;
	return copy;
end

local function CI_BuildEntry(raw, isConsumable, isResource, slotOrder)
	local sdbId = tonumber(raw.item_sdb_id or raw.itemTypeId or raw.item_type_id or raw.sdb_id or raw.type_id) or 0;
	local itemId = raw.item_id or raw.itemId or raw.guid or raw.id;
	local attrMods = raw.attribute_modifiers or raw.attributeModifiers or raw.modifiers;
	if type(attrMods) == "table" and next(attrMods) == nil then attrMods = nil; end
	local info = raw.itemInfo or CI_LookupItemInfo(sdbId, attrMods);
	-- Calldowns come from Player.GetConsumableItems() as {abilityId, itemId, itemTypeId}
	-- with no attribute_modifiers, so ask the game for this copy's own item info.
	if info ~= nil and attrMods == nil and isConsumable and itemId ~= nil
		and Player and type(Player.GetItemInfo) == "function" then
		local inst = Player.GetItemInfo(itemId);
		if type(inst) == "table" then
			local im = inst.attribute_modifiers or inst.attributeModifiers or inst.modifiers;
			if type(im) == "table" and next(im) ~= nil then
				attrMods = im;
				info = CI_LookupItemInfo(sdbId, attrMods) or info;
			end
			if (type(info.stats) ~= "table" or next(info.stats) == nil) and type(inst.stats) == "table" then
				info = CI_CopyInfoWith(info, "stats", inst.stats);
			end
			if (type(info.attributes) ~= "table" or next(info.attributes) == nil) and type(inst.attributes) == "table" then
				info = CI_CopyInfoWith(info, "attributes", inst.attributes);
			end
		end
	end
	if info == nil and sdbId == 0 and raw.name == nil then
		return nil;
	end

	local rawName = (info and info.name) or raw.name or ("Item " .. CI_Str(sdbId));
	local quality = tonumber(raw.quality or (info and info.quality)) or 0;
	local displayName, hasCyTag = CI_StripMarkupName(rawName, quality);
	local qty = tonumber(raw.quantity or raw.count or raw.amount or raw.stack_size) or 1;
	if qty < 1 then qty = 1; end

	local level = tonumber((info and (info.level or info.required_level or info.min_level)) or raw.level) or 0;
	local category, subtype = CI_ClassifyCategory(info, raw, isConsumable);
	if isResource then
		category = "materials";
		if subtype == "Supply" then subtype = "Resource"; end
	end

	local resFlag = (category == "materials") or isResource or hasCyTag;
	local rawRarity = (info and info.rarity) or raw.rarity or "common";
	local rarity = CI_RarityKey(rawRarity, quality, resFlag);
	local webIcon = (info and info.web_icon) or raw.web_icon or "";
	local webIconId = (info and info.web_icon_id) or raw.web_icon_id or nil;
	local desc = (info and info.description) or raw.description or "";

	local key;
	if isConsumable then
		key = "cd:" .. CI_Str(sdbId);
	elseif itemId ~= nil and CI_Str(itemId) ~= "" and CI_Str(itemId) ~= "0" then
		key = "id:" .. CI_Str(itemId);
	else
		key = "sdb:" .. CI_Str(sdbId) .. ":q:" .. CI_Str(math.floor(quality));
	end

	return {
		key          = key,
		itemId       = itemId,
		sdbId        = sdbId,
		name         = displayName,
		nameLow      = CI_Lower(displayName),
		category     = category,
		subtype      = subtype,
		subtypeLow   = CI_Lower(subtype),
		rarity       = rarity,
		rarityRank   = CI_RARITY_ORDER[rarity] or 1,
		rarityColor  = CI_RARITY_COLOR[rarity] or "#D8E0E8",
		rarityBg     = CI_RARITY_BG[rarity] or "#18212B",
		level        = level,
		quality      = quality,
		isResource   = resFlag,
		hasCyTag     = hasCyTag,
		quantity     = qty,
		slotOrder    = slotOrder or 99999,
		webIcon      = webIcon,
		webIconId    = webIconId,
		description  = desc,
		isCalldown   = isConsumable or (category == "calldowns"),
		canSlotTech  = (isConsumable or (category == "calldowns")) and (sdbId ~= nil and sdbId > 0),
		guids        = raw.guids,
		info         = info,
		durability   = raw.durability or (info and info.durability),
		stats        = (info and info.stats) or raw.stats or nil,
		attributes   = (info and info.attributes) or raw.attributes or nil,
		attrMods     = attrMods,
		constraints  = (info and info.constraints) or nil,
		certifications = (info and info.certifications) or nil,
		source       = raw._source or "bag",
		searchBlob   = CI_Lower(displayName .. " " .. subtype .. " " .. category .. " " .. rarity .. (quality > 0 and (" cy-" .. tostring(math.floor(quality)) .. " cy" .. tostring(math.floor(quality))) or "")),
	};
end

function CI_RebuildItems()
	local merged = {};
	local seen = {};
	local slot = 1;

	local function AddEntry(entry)
		if not entry then return; end
		if entry.sdbId == CI_CRYSTITE_ID and entry.isResource then
			-- Keep Crystite tracked in footer balance; still allow viewing if desired
			if entry.quantity > CI.crystite then
				CI.crystite = entry.quantity;
			end
		end
		if seen[entry.key] then
			local existing = seen[entry.key];
			-- Prefer richer metadata / calldown slottability
			if entry.canSlotTech and not existing.canSlotTech then
				existing.canSlotTech = true;
				existing.itemId = entry.itemId;
				existing.guids = entry.guids;
				existing.category = "calldowns";
				existing.isCalldown = true;
			end
			if (existing.webIcon == "" or existing.webIcon == nil) and entry.webIcon ~= "" then
				existing.webIcon = entry.webIcon;
			end
			if entry.quantity > existing.quantity then
				existing.quantity = entry.quantity;
			end
			return;
		end
		seen[entry.key] = entry;
		merged[#merged + 1] = entry;
	end

	-- 1. Live consumables / calldowns from Player.GetConsumableItems()
	for i = 1, #CI.consumables do
		local entry = CI_BuildEntry(CI.consumables[i], true, false, slot);
		if entry then
			slot = slot + 1;
			AddEntry(entry);
		end
	end

	-- 2. Bag items & resources from WebCache bag endpoint
	for i = 1, #CI.bagItems do
		local raw = CI.bagItems[i];
		local entry = CI_BuildEntry(raw, false, raw._isResource == true, slot);
		if entry then
			slot = slot + 1;
			AddEntry(entry);
		end
	end

	-- 3. Local cache items from Player.GetItems()
	for i = 1, #CI.cacheItems do
		local raw = CI.cacheItems[i];
		local entry = CI_BuildEntry(raw, false, raw._isResource == true, slot);
		if entry then
			slot = slot + 1;
			AddEntry(entry);
		end
	end

	CI.allItems = merged;

	-- Compute tab counts
	local counts = {
		all        = 0,
		equipment  = 0,
		materials  = 0,
		nanoprints = 0,
		supplies   = 0,
		calldowns  = 0,
	};
	for i = 1, #merged do
		local it = merged[i];
		counts.all = counts.all + 1;
		if counts[it.category] ~= nil then
			counts[it.category] = counts[it.category] + 1;
		end
	end
	CI.tabCounts = counts;
	CI_CyBuildData();   -- FA-163: also sets counts.cy

	-- Rebuild subtypes for active tab
	local subMap = {};
	local subList = {};
	for i = 1, #merged do
		local it = merged[i];
		if CI.tab == "all" or it.category == CI.tab then
			local st = it.subtype or "Other";
			if not subMap[st] then
				subMap[st] = true;
				subList[#subList + 1] = st;
			end
		end
	end
	table.sort(subList);
	CI.subtypes = subList;
	CI.subtype = CI_NormalizeSubtype(CI.subtype);
	-- CY filters are not real subtypes, so keep them instead of resetting.
	if CI.subtype ~= "all" and not CI_IsCyFilterKey(CI.subtype) and not subMap[CI.subtype] then
		CI.subtype = "all";
	end

	CI_ApplyFilters();
end

-- ----------------------------------------------------------------------------
-- FAVORITES
--   Right-click an item and pick Favorite / Unfavorite. Favorites always sort
--   to the top (and to the top of their group in GROUPED view) and show a small
--   gold star in the upper-left corner. Saved with Component.SaveSetting so
--   they are remembered after a reload or restart.
-- ----------------------------------------------------------------------------
-- Build the saved name for an item. Items with their own itemId use it.
-- Items without one (resources, calldowns) use sdb id + quality instead.
function CI_FavoriteKey(it)
	if not it then return nil; end
	local id = it.itemId;
	if id ~= nil and CI_Str(id) ~= "" and CI_Str(id) ~= "0" then
		return "id:" .. CI_Str(id);
	end
	return "sdb:" .. CI_Str(it.sdbId) .. ":" .. tostring(math.floor(tonumber(it.quality) or 0));
end

function CI_IsFavorite(it)
	if not it or type(CI.favorites) ~= "table" then return false; end
	local k = CI_FavoriteKey(it);
	return k ~= nil and CI.favorites[k] == true;
end

function CI_LoadFavorites()
	CI.favorites = {};
	if Component and type(Component.GetSetting) == "function" then
		local saved = Component.GetSetting("CoreInv_Favorites");
		if type(saved) == "table" then
			for k, v in pairs(saved) do
				if v == true or v == "true" or v == 1 then
					CI.favorites[tostring(k)] = true;
				end
			end
		end
	end
end

function CI_SaveFavorites()
	if Component and type(Component.SaveSetting) == "function" then
		-- Save a plain copy (only the favorited keys, value true)
		local out = {};
		for k, v in pairs(CI.favorites or {}) do
			if v == true then out[k] = true; end
		end
		Component.SaveSetting("CoreInv_Favorites", out);
	end
end

-- Show or hide the gold star on one card / row
function CI_ShowFavStar(starW, it)
	if starW then starW:Show(CI_IsFavorite(it)); end
end

-- ----------------------------------------------------------------------------
-- FILTERING, SORTING, GROUPING
-- ----------------------------------------------------------------------------
-- Name used for sorting: lowercase, without a leading "raw " and without a
-- trailing "[###]" CY tag, so "Toxins" and "Raw Toxins" sort together.
local function CI_SortName(it)
	local s = it.nameLow or CI_Lower(it.name or "");
	s = string.gsub(s, "%s*%[%d+%]%s*$", "");
	s = string.gsub(s, "^raw%s+", "");
	return s;
end

local function CI_CompareItems(a, b)
	-- Favorites always come first, whatever the sort field or direction.
	local aFav = CI_IsFavorite(a);
	local bFav = CI_IsFavorite(b);
	if aFav ~= bFav then
		return aFav;
	end
	local asc = CI.sortAsc;
	local by = CI_NormalizeSortBy(CI.sortBy);
	local diff = 0;

	if by == "cy" then
		diff = (tonumber(a.quality) or 0) - (tonumber(b.quality) or 0);
		if diff == 0 then
			local an = CI_SortName(a);
			local bn = CI_SortName(b);
			if an < bn then return true;
			elseif an > bn then return false;
			end
			if a.nameLow ~= b.nameLow then return a.nameLow < b.nameLow; end
			return (a.rarityRank or 0) > (b.rarityRank or 0);
		end
	elseif by == "rarity" then
		diff = (a.rarityRank or 0) - (b.rarityRank or 0);
		if diff == 0 then diff = (a.level or 0) - (b.level or 0); end
	elseif by == "count" then
		diff = (a.quantity or 0) - (b.quantity or 0);
	elseif by == "name" then
		local an = CI_SortName(a);
		local bn = CI_SortName(b);
		if an < bn then diff = -1;
		elseif an > bn then diff = 1;
		else
			-- Same material (e.g. "Toxins" and "Raw Toxins"): highest CY first,
			-- then the plain name before the "Raw" one.
			local aq = tonumber(a.quality) or 0;
			local bq = tonumber(b.quality) or 0;
			if aq ~= bq then return aq > bq; end
			if a.nameLow < b.nameLow then return true;
			elseif a.nameLow > b.nameLow then return false;
			end
			return (a.slotOrder or 0) < (b.slotOrder or 0);
		end
	end

	if diff == 0 then
		if a.nameLow < b.nameLow then return true;
		elseif a.nameLow > b.nameLow then return false;
		else return (a.slotOrder or 0) < (b.slotOrder or 0);
		end
	end

	if asc then
		return diff < 0;
	else
		return diff > 0;
	end
end

-- ----------------------------------------------------------------------------
-- CY TYPE FILTERS (Materials tab): "CY All", "CY Refined", "CY Raw"
--   A CY item is one with a CY quality above 0 (same test the old "CY Only"
--   filter used). "Raw" means the item name contains the whole word "raw"
--   (case-insensitive), so "Raw Toxins" is raw, while "Toxins" and
--   "Drawn Metal" are refined.
-- ----------------------------------------------------------------------------
function CI_NormalizeSubtype(sub)
	-- The old "CY Only" key now means "CY All".
	if sub == "__cy_only__" then return "__cy_all__"; end
	return sub;
end

function CI_IsCyFilterKey(sub)
	return sub == "__cy_all__" or sub == "__cy_refined__" or sub == "__cy_raw__";
end

function CI_NameHasRawWord(name)
	local padded = " " .. string.lower(tostring(name or "")) .. " ";
	return string.find(padded, "[^%a]raw[^%a]") ~= nil;
end

-- Returns true if the item passes the chosen CY filter.
function CI_PassesCyFilter(it, sub)
	if not (it.quality and it.quality > 0) then return false; end
	if sub == "__cy_refined__" then return not CI_NameHasRawWord(it.name); end
	if sub == "__cy_raw__" then return CI_NameHasRawWord(it.name); end
	return true;  -- "__cy_all__"
end

function CI_ApplyFilters()
	CI.subtype = CI_NormalizeSubtype(CI.subtype);
	local q = CI_Lower(CI_Trim(CI.search));
	local filtered = {};

	for i = 1, #CI.allItems do
		local it = CI.allItems[i];
		local ok = true;

		if CI.tab ~= "all" and it.category ~= CI.tab then
			ok = false;
		end
		if ok and CI_IsCyFilterKey(CI.subtype) then
			if not CI_PassesCyFilter(it, CI.subtype) then
				ok = false;
			end
		elseif ok and CI.subtype ~= "all" and it.subtype ~= CI.subtype then
			ok = false;
		end
		if ok and CI.rarity ~= "all" and it.rarity ~= CI.rarity then
			ok = false;
		end
		if ok and q ~= "" and not string.find(it.searchBlob, q, 1, true) then
			ok = false;
		end

		if ok then
			filtered[#filtered + 1] = it;
		end
	end

	table.sort(filtered, CI_CompareItems);
	CI.filteredItems = filtered;

	-- Build grouped rows list for GROUPED view
	local gRows = {};
	local order = { "equipment", "materials", "nanoprints", "supplies", "calldowns" };
	local labels = {
		equipment  = "EQUIPMENT",
		materials  = "MATERIALS & RESOURCES",
		nanoprints = "NANOPRINTS",
		supplies   = "SUPPLIES",
		calldowns  = "CALLDOWNS",
	};
	local buckets = {};
	for i = 1, #filtered do
		local cat = filtered[i].category;
		if not buckets[cat] then buckets[cat] = {}; end
		local b = buckets[cat];
		b[#b + 1] = filtered[i];
	end
	for i = 1, #order do
		local cat = order[i];
		local b = buckets[cat];
		if b and #b > 0 then
			gRows[#gRows + 1] = { isHeader = true, label = labels[cat] or string.upper(cat), count = #b };
			for j = 1, #b do
				gRows[#gRows + 1] = { isHeader = false, item = b[j] };
			end
		end
	end
	CI.groupedRows = gRows;

	-- FA-163: on the CY tab the normal filtered list is not shown, so only
	-- check that the selected item still exists.
	if CI.tab == "cy" then
		CI_CyKeepSelection();
		CI.totalRows = 0;
		if CI.initialized then
			CI_Render();
		end
		return;
	end

	-- Keep selection valid
	local stillFound = false;
	if CI.selectedKey then
		for i = 1, #filtered do
			if filtered[i].key == CI.selectedKey then
				CI.selectedItem = filtered[i];
				stillFound = true;
				break;
			end
		end
	end
	if not stillFound then
		if #filtered > 0 then
			CI.selectedKey = filtered[1].key;
			CI.selectedItem = filtered[1];
		else
			CI.selectedKey = nil;
			CI.selectedItem = nil;
		end
	end

	-- Recompute scroll bounds
	local totalRows;
	if CI.view == "names" then
		CI.visibleRows = 4;
		totalRows = math.ceil(#filtered / 4);
	elseif CI.view == "icons" then
		CI.visibleRows = 5;
		totalRows = math.ceil(#filtered / 7);
	elseif CI.view == "grouped" then
		CI.visibleRows = CI_POOL_LIST;
		totalRows = #gRows;
	else
		CI.visibleRows = CI_POOL_LIST;
		totalRows = #filtered;
	end
	CI.totalRows = totalRows;
	local maxScroll = math.max(0, totalRows - CI.visibleRows);
	if CI.scrollRow > maxScroll then CI.scrollRow = maxScroll; end
	if CI.scrollRow < 0 then CI.scrollRow = 0; end

	if CI.initialized then
		CI_Render();
	end
end

-- ----------------------------------------------------------------------------
-- LIVE DATA FETCHING (WebCache + Player APIs + Wallet)
-- ----------------------------------------------------------------------------
local function CI_RefreshLocalConsumables()
	local list = {};
	if Player and type(Player.GetConsumableItems) == "function" then
		local raw = Player.GetConsumableItems();
		if type(raw) == "table" then
			local stacks = {};
			local order = {};
			for i = 1, #raw do
				local entry = raw[i];
				local tid = tonumber(entry.itemTypeId);
				if tid and tid > 0 then
					local k = tostring(tid);
					if not stacks[k] then
						stacks[k] = {
							itemTypeId = tid,
							itemId     = entry.itemId,
							abilityId  = entry.abilityId,
							quantity   = 0,
							guids      = {},
							_source    = "consumables",
						};
						order[#order + 1] = k;
					end
					local st = stacks[k];
					st.quantity = st.quantity + 1;
					st.guids[#st.guids + 1] = entry.itemId;
				end
			end
			for i = 1, #order do
				list[#list + 1] = stacks[order[i]];
			end
		end
	end
	CI.consumables = list;
end

local function CI_RefreshLocalCacheItems()
	local list = {};
	if Player and type(Player.GetItems) == "function" then
		local raw = Player.GetItems();
		if type(raw) == "table" then
			for _, v in pairs(raw) do
				if type(v) == "table" then
					local copy = {};
					for fk, fv in pairs(v) do copy[fk] = fv; end
					copy._source = "cache";
					list[#list + 1] = copy;
				end
			end
		end
	end
	CI.cacheItems = list;
end

local function CI_RefreshCrystite()
	local found = nil;
	if Wallet and type(Wallet.GetFunds) == "function" then
		local funds = Wallet.GetFunds();
		if type(funds) == "table" and type(funds.crystite) == "number" then
			found = funds.crystite;
		end
	end
	if (not found or found == 0) and Player and type(Player.GetItemCount) == "function" then
		local c = Player.GetItemCount(CI_CRYSTITE_ID);
		if type(c) == "number" and c >= 0 then
			found = c;
		end
	end
	if found ~= nil and found >= 0 then
		CI.crystite = found;
	end
	if CI.w.crystiteLabel then
		CI.w.crystiteLabel:SetText(CI_FormatNumber(CI.crystite));
	end
end

local function CI_OnBagResponse(resp, err)
	if err then
		CI.bagError = CI_Str(err);
		CI.sourceLabel = "Local cache + Calldowns (bag offline)";
		CI_RebuildItems();
		return;
	end
	CI.bagError = nil;
	local list = {};
	if type(resp) == "table" then
		if type(resp.items) == "table" then
			for _, item in pairs(resp.items) do
				if type(item) == "table" then
					local copy = {};
					for fk, fv in pairs(item) do copy[fk] = fv; end
					copy._isResource = false;
					copy._source = "bag";
					list[#list + 1] = copy;
				end
			end
		end
		if type(resp.resources) == "table" then
			for _, res in pairs(resp.resources) do
				if type(res) == "table" then
					local copy = {};
					for fk, fv in pairs(res) do copy[fk] = fv; end
					copy._isResource = true;
					copy._source = "bag";
					list[#list + 1] = copy;
				end
			end
		end
		-- Fallback if endpoint returns a flat array
		if #list == 0 and #resp > 0 then
			for i = 1, #resp do
				local item = resp[i];
				if type(item) == "table" then
					local copy = {};
					for fk, fv in pairs(item) do copy[fk] = fv; end
					copy._isResource = (copy.resource_type ~= nil);
					copy._source = "bag";
					list[#list + 1] = copy;
				end
			end
		end
	end
	CI.bagItems = list;
	CI.sourceLabel = "Live Bag + Calldowns";
	CI_RebuildItems();
end

local function CI_OnCrystiteResponse(resp, err)
	if err or type(resp) ~= "table" then return; end
	local total = 0;
	if type(resp.quantity) == "number" then
		total = resp.quantity;
	elseif #resp > 0 then
		for i = 1, #resp do
			local st = resp[i];
			if type(st) == "table" then
				total = total + (tonumber(st.quantity) or 0);
			end
		end
	else
		for _, st in pairs(resp) do
			if type(st) == "table" then
				total = total + (tonumber(st.quantity) or 0);
			end
		end
	end
	if total > 0 then
		CI.crystite = total;
		if CI.w.crystiteLabel then
			CI.w.crystiteLabel:SetText(CI_FormatNumber(CI.crystite));
		end
	end
end

local function CI_EnsureSubscriptions()
	if not Player or type(Player.GetCharacterId) ~= "function" then return; end
	local charId = Player.GetCharacterId();
	if not charId or CI_Str(charId) == "" then return; end
	if not WebCache or type(WebCache.MakeUrl) ~= "function" then return; end

	if not CI.bagSubscribed then
		local bagUrl = WebCache.MakeUrl("bag", charId);
		if bagUrl then
			CI.bagUrl = bagUrl;
			WebCache.Subscribe(bagUrl, CI_OnBagResponse, false);
			CI.bagSubscribed = true;
		end
	end
	if not CI.crySubscribed then
		local cryUrl = WebCache.MakeUrl("resource_stacks", charId, CI_CRYSTITE_ID);
		if cryUrl then
			CI.crystiteUrl = cryUrl;
			WebCache.Subscribe(cryUrl, CI_OnCrystiteResponse, false);
			CI.crySubscribed = true;
		end
	end
end

function CI_RefreshData(force)
	CI_RefreshLocalConsumables();
	CI_RefreshLocalCacheItems();
	CI_RefreshCrystite();
	CI_EnsureSubscriptions();

	if Wallet and type(Wallet.Refresh) == "function" then
		Wallet.Refresh();
	end
	if CI.bagUrl and WebCache then
		if force and type(WebCache.Request) == "function" then
			WebCache.Request(CI.bagUrl, true);
		elseif type(WebCache.QuickUpdate) == "function" then
			WebCache.QuickUpdate(CI.bagUrl);
		end
	end
	if CI.crystiteUrl and WebCache and force and type(WebCache.Request) == "function" then
		WebCache.Request(CI.crystiteUrl, true);
	end

	CI_RebuildItems();
	if force then
		CI_SetStatus("Refreshed (" .. tostring(#CI.allItems) .. " items)", CI_COLOR.STATUS_OK);
	end
end

-- ----------------------------------------------------------------------------
-- WIDGET RENDERING (pooled, zero widget churn)
-- ----------------------------------------------------------------------------
local function CI_SetSlotIcon(slotW, item)
	if not slotW then return; end
	local url = (item and item.webIcon) or "";
	local iconId = (item and item.webIconId) or nil;
	if slotW.webIcon then
		if url ~= "" then
			slotW.webIcon:SetUrl(url);
			slotW.webIcon:Show(true);
			if slotW.icon then slotW.icon:Show(false); end
			return;
		else
			slotW.webIcon:Show(false);
		end
	end
	if slotW.icon then
		if iconId ~= nil then
			slotW.icon:SetIcon(iconId);
			slotW.icon:Show(true);
		else
			slotW.icon:Show(false);
		end
	end
end

local function CI_BadgeTextForItem(item)
	if not item then return ""; end
	if item.isResource and item.quality and item.quality > 0 then
		return "CY-" .. tostring(math.floor(item.quality));
	elseif item.level and item.level > 1 then
		return "Lv " .. tostring(math.floor(item.level));
	elseif item.isCalldown then
		return "CD";
	end
	return "";
end

local function CI_SetInspectorBorder(tintColor)
	local c = tintColor or "#4E657A";
	if CI.w.inspBorderTop   then CI.w.inspBorderTop:SetParam("tint", c); end
	if CI.w.inspBorderBot   then CI.w.inspBorderBot:SetParam("tint", c); end
	if CI.w.inspBorderLeft  then CI.w.inspBorderLeft:SetParam("tint", c); end
	if CI.w.inspBorderRight then CI.w.inspBorderRight:SetParam("tint", c); end
end

local function CI_BuildInspectorStats(item)
	if not item then return ""; end
	local lines = {};

	-- Hide Quantity completely when item count is 1
	if item.quantity and tonumber(item.quantity) and tonumber(item.quantity) > 1 then
		lines[#lines + 1] = "Quantity: " .. CI_FormatNumber(item.quantity);
	end
	if item.quality and item.quality > 0 then
		lines[#lines + 1] = "Quality: CY-" .. tostring(math.floor(item.quality));
	end
	if item.durability and type(item.durability) == "table" then
		local cur = item.durability.current or item.durability.cur;
		local max = item.durability.max or item.durability.pool;
		if cur and max then
			if tonumber(max) == 0 then
				lines[#lines + 1] = "Durability: Infinite";
			else
				lines[#lines + 1] = "Durability: " .. CI_FormatNumber(cur) .. " / " .. CI_FormatNumber(max);
			end
		end
	elseif item.category == "equipment" then
		lines[#lines + 1] = "Durability: Infinite";
	end
	if item.stats and type(item.stats) == "table" then
		local count = 0;
		local sKeys = {};
		for k in pairs(item.stats) do sKeys[#sKeys + 1] = k; end
		table.sort(sKeys);
		for i = 1, #sKeys do
			if count >= 9 then break; end
			local k = sKeys[i];
			local v = item.stats[k];
			if type(v) == "number" or type(v) == "string" then
				lines[#lines + 1] = CI_TitleCase(k) .. ": " .. CI_FormatStatValue(v);
				count = count + 1;
			end
		end
	end
	if item.attributes and type(item.attributes) == "table" then
		local count = 0;
		for k, v in pairs(item.attributes) do
			if count >= 5 then break; end
			if type(v) == "number" or type(v) == "string" then
				lines[#lines + 1] = CI_TitleCase(k) .. ": " .. CI_FormatStatValue(v);
				count = count + 1;
			elseif type(v) == "table" and v.name and v.value ~= nil then
				lines[#lines + 1] = tostring(v.name) .. ": " .. CI_FormatStatValue(v.value);
				count = count + 1;
			end
		end
	end
	if item.isCalldown and not item.canSlotTech then
		lines[#lines + 1] = "Equipped calldown (slot via Tech).";
	end
	return table.concat(lines, "\n");
end

local function CI_BuildInspectorRequirements(item)
	if not item then return ""; end
	local lines = {};
	if item.constraints and type(item.constraints) == "table" then
		local order = {
			{ key = "mass",  label = "Mass"  },
			{ key = "power", label = "Power" },
			{ key = "cpu",   label = "Cores" },
			{ key = "cores", label = "Cores" },
		};
		local handled = {};
		for i = 1, #order do
			local o = order[i];
			local v = item.constraints[o.key];
			if type(v) == "number" and v ~= 0 then
				lines[#lines + 1] = o.label .. ": " .. tostring(math.abs(v));
				handled[o.key] = true;
			end
		end
		local extra = {};
		for k, v in pairs(item.constraints) do
			if not handled[k] and type(v) == "number" and v ~= 0 then
				extra[#extra + 1] = CI_TitleCase(k) .. ": " .. tostring(math.abs(v));
			end
		end
		table.sort(extra);
		for i = 1, #extra do lines[#lines + 1] = extra[i]; end
	end
	if item.certifications and type(item.certifications) == "table" then
		local seenCert = {};
		for _, c in pairs(item.certifications) do
			local label = nil;
			if type(c) == "table" then
				label = c.name or c.label or c.description;
			elseif type(c) == "number" or (type(c) == "string" and tonumber(c) ~= nil) then
				if Game and type(Game.GetCertificationInfo) == "function" then
					local ci = Game.GetCertificationInfo(tostring(c));
					if ci and ci.name and ci.name ~= "" then
						label = ci.name;
					end
				end
			elseif type(c) == "string" and c ~= "" then
				label = c;
			end
			if label and label ~= "" and not seenCert[label] then
				seenCert[label] = true;
				if string.find(CI_Lower(label), "requires", 1, true) == 1 then
					lines[#lines + 1] = label;
				else
					lines[#lines + 1] = "Requires " .. label;
				end
			end
		end
	end
	return table.concat(lines, "\n");
end

-- Estimates how tall a wrapped text block is (in pixels).
-- Uses the game's own GetTextDims() when it works, and also a safe
-- character-count wrap estimate; the bigger of the two wins so we never
-- make the box too short.
local function CI_EstimateBlockHeight(widget, text, charsPerLine, lineH)
	local est = 0;
	if text and text ~= "" then
		for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
			est = est + math.max(1, math.ceil(#line / charsPerLine));
		end
	end
	local h = est * lineH;
	if widget and type(widget.GetTextDims) == "function" then
		local d = widget:GetTextDims();
		if d and d.height and d.height > 0 then
			h = math.max(h, math.ceil(d.height));
		end
	end
	return h;
end

local function CI_RenderInspector()
	local w = CI.w;
	local it = CI.selectedItem;
	if not it then
		CI_SetInspectorBorder("#3B4F62");
		if w.inspName then
			w.inspName:SetText("No matching items");
			w.inspName:SetTextColor("#C4D4E4");
		end
		if w.inspMeta then w.inspMeta:SetText("Try clearing search or filters."); end
		if w.inspDesc then w.inspDesc:SetText(""); end
		if w.inspDetails then w.inspDetails:SetText(""); end
		if w.inspReqGroup then w.inspReqGroup:Show(false); end
		if w.inspIconBorder then w.inspIconBorder:SetParam("tint", "#3B4F62"); end
		if w.inspIconBg then w.inspIconBg:SetParam("tint", "#0D131A"); end
		CI_SetSlotIcon(w.inspIconSlot, nil);
		if w.btnReadyCalldown then w.btnReadyCalldown:Show(false); end
		-- No item and no EQUIP CALLDOWN button: let the card use the extra space.
		if w.inspCard then
			w.inspCard:SetDims("left:4; right:100%-4; top:4; bottom:100%-50");
		end
		if w.btnDestroy then w.btnDestroy:Show(false); end
		if w.btnLinkChat then w.btnLinkChat:Show(false); end
		return;
	end

	CI_SetInspectorBorder(it.rarityColor);
	local title = tostring(it.name or "Unknown Item");
	if it.quality and it.quality > 0 then
		title = title .. " [" .. tostring(math.floor(it.quality)) .. "]";
	end
	if w.inspName then
		w.inspName:SetText(title);
		w.inspName:SetTextColor(it.rarityColor or "#FFFFFF");
	end

	local meta = tostring(it.subtype or "") .. "  |  " .. CI_TitleCase(it.rarity);
	if it.level and it.level > 1 then
		meta = meta .. "  |  Lv " .. tostring(math.floor(it.level));
	end
	if w.inspMeta then w.inspMeta:SetText(meta); end

	-- Dynamically tighten title/meta spacing and auto-expand description so long descriptions never get clipped
	-- Demi_12 fits about 21 characters on one title line (title area is ~316px wide).
	-- GetTextDims() can still report 1 line right after SetText, so also use the
	-- character-count estimate and keep the bigger of the two.
	local titleLines = math.max(1, math.ceil(#title / 21));
	if w.inspName and type(w.inspName.GetTextDims) == "function" then
		local td = w.inspName:GetTextDims();
		if td and td.height and td.height > 20 then
			titleLines = math.max(titleLines, math.ceil(td.height / 16));
		end
	end
	titleLines = math.min(3, titleLines);
	-- Generous line height (about 20px per line + 4px) so the bottom of a
	-- wrapped 2-line title like "Anti-Personnel Turret II [614]" never clips.
	-- 1 line stays 20px, the same as before.
	local nameH = (titleLines == 1) and 20 or (titleLines * 20 + 4);
	if w.inspName then
		w.inspName:SetDims("left:0; right:100%-56; top:0; height:" .. tostring(nameH));
	end
	if w.inspMeta then
		w.inspMeta:SetDims("left:0; right:100%-56; top:" .. tostring(nameH + 2) .. "; height:16");
	end

	local descTop = math.max(60, 10 + nameH + 22);
	local desc = CI_Trim(it.description);
	local descH = 0;
	if w.inspDesc then
		w.inspDesc:SetText(desc ~= "" and desc or "");
		if desc ~= "" then
			-- UbuntuRegular_10: ~34 characters per line is a safe (low) guess.
			local estLines = math.max(1, math.ceil(#desc / 34));
			local _, nlCount = string.gsub(desc, "\n", "\n");
			estLines = estLines + nlCount;
			descH = math.min(180, math.max(20, estLines * 17 + 8));
			if type(w.inspDesc.GetTextDims) == "function" then
				local dd = w.inspDesc:GetTextDims();
				if dd and dd.height and dd.height > 0 then
					descH = math.min(180, math.max(descH, math.ceil(dd.height) + 6));
				end
			end
			w.inspDesc:SetDims("left:12; right:100%-12; top:" .. tostring(descTop) .. "; height:" .. tostring(descH));
			w.inspDesc:Show(true);
		else
			w.inspDesc:Show(false);
		end
	end

	local divTop = (descH > 0) and (descTop + descH + 6) or (descTop + 2);
	if w.inspDiv1 then
		w.inspDiv1:SetDims("left:12; right:100%-12; top:" .. tostring(divTop) .. "; height:1");
	end
	local statsTop = divTop + 8;

	local statsText = CI_BuildInspectorStats(it);
	local reqText   = CI_BuildInspectorRequirements(it);

	-- Card height: the inspector panel is 526px tall (CIContent).
	-- With EQUIP CALLDOWN shown the card ends ~8px above it (bottom offset 92).
	-- Without it the card grows down to ~8px above LINK IN CHAT / DESTROY ITEM (bottom offset 50).
	local showCalldown = (it.canSlotTech == true or it.category == "calldowns" or CI.tab == "calldowns");
	local cardBottom = showCalldown and 92 or 50;
	local cardH = 526 - 4 - cardBottom;
	if w.inspCard then
		w.inspCard:SetDims("left:4; right:100%-4; top:4; bottom:100%-" .. tostring(cardBottom));
	end

	if reqText ~= "" then
		-- Size the Requirements box for ALL of its lines (including wrapped ones).
		if w.inspReqText then w.inspReqText:SetText(reqText); end
		-- UbuntuRegular_10: about 16px per line. ~32 chars per line is a safe (low) guess for the width.
		local reqTextH = CI_EstimateBlockHeight(w.inspReqText, reqText, 32, 16) + 6;
		-- 32px = divider + "Requirements" header + divider above the text.
		local reqGroupH = 32 + reqTextH;
		-- Never let Requirements start above the stats area (keep at least ~20px for stats).
		local maxReqH = cardH - 10 - (statsTop + 20);
		-- (If there is very little room, cap it; the clipped text stays inside the card.)
		if reqGroupH > maxReqH then reqGroupH = math.max(32, math.min(reqGroupH, maxReqH)); end
		if maxReqH < 32 then reqGroupH = math.max(1, maxReqH); end
		if w.inspReqGroup then
			w.inspReqGroup:SetDims("left:12; right:100%-12; bottom:100%-10; height:" .. tostring(reqGroupH));
			w.inspReqGroup:Show(true);
		end
		-- Stats stop 6px above the Requirements box, so they never overlap it.
		if w.inspDetails then
			w.inspDetails:SetText(statsText);
			w.inspDetails:SetDims("left:12; right:100%-12; top:" .. tostring(statsTop) .. "; bottom:100%-" .. tostring(10 + reqGroupH + 6));
		end
	else
		if w.inspDetails then
			w.inspDetails:SetText(statsText);
			w.inspDetails:SetDims("left:12; right:100%-12; top:" .. tostring(statsTop) .. "; bottom:100%-12");
		end
		if w.inspReqGroup then w.inspReqGroup:Show(false); end
	end

	if w.inspIconBorder then w.inspIconBorder:SetParam("tint", it.rarityColor); end
	if w.inspIconBg then w.inspIconBg:SetParam("tint", it.rarityBg); end
	CI_SetSlotIcon(w.inspIconSlot, it);

	if w.btnReadyCalldown then
		w.btnReadyCalldown:Show(showCalldown);
	end
	if w.btnDestroy then
		w.btnDestroy:Show(true);
	end
	if w.btnLinkChat then
		w.btnLinkChat:Show(it.sdbId ~= nil and it.sdbId > 0);
	end
	if CI_UpdateMultiUi then
		CI_UpdateMultiUi();
	end
end
local function CI_RenderTabs()
	for i = 1, #CI_TABS do
		local def = CI_TABS[i];
		local tw = CI.w.tabs[def.id];
		if tw then
			local active = (CI.tab == def.id);
			tw.bg:SetParam("tint", active and CI_COLOR.TAB_ACT_BG or CI_COLOR.TAB_IDLE_BG);
			tw.border:SetParam("tint", active and CI_COLOR.TAB_ACT_BORDER or CI_COLOR.TAB_IDLE_BORDER);
			-- FA-168 Draft B: chamfered tab outline follows the same active / idle colors.
			if tw.frame then tw.frame:SetParam("tint", active and CI_COLOR.TAB_ACT_BORDER or CI_COLOR.TAB_IDLE_BORDER); end
			tw.title:SetTextColor(active and CI_COLOR.TAB_ACT_TEXT or CI_COLOR.TAB_IDLE_TEXT);
			tw.sub:SetTextColor(active and CI_COLOR.TAB_ACT_SUB or CI_COLOR.TAB_IDLE_SUB);
			local cnt = CI.tabCounts[def.id] or 0;
			tw.count:SetText(tostring(cnt));
			tw.count:SetTextColor(active and "#2E2616" or "#BBD0E4");
		end
	end
end

local function CI_RenderToolbar()
	local w = CI.w;
	if w.typeValue then
		local sub = CI_NormalizeSubtype(CI.subtype);
		local lbl = sub;
		if sub == "all" then lbl = "All Subtypes";
		elseif sub == "__cy_all__" then lbl = "CY All";
		elseif sub == "__cy_refined__" then lbl = "CY Refined";
		elseif sub == "__cy_raw__" then lbl = "CY Raw";
		end
		CI.w.typeValue:SetText(lbl);
	end
	if w.sortValue then
		local lbl = "Rarity";
		for i = 1, #CI_SORT_MODES do
			if CI_SORT_MODES[i].id == CI.sortBy then lbl = CI_SORT_MODES[i].label; break; end
		end
		w.sortValue:SetText(lbl);
	end
	if w.sortDirText then
		w.sortDirText:SetText(CI.sortAsc and "ASC" or "DSC");
	end
	if w.searchPlaceholder then
		w.searchPlaceholder:Show(CI.search == "");
	end
	if w.searchClear then
		w.searchClear:Show(CI.search ~= "");
	end
	for k, dw in pairs(w.rarityDots) do
		local active = (CI.rarity == k);
		dw.ring:SetParam("alpha", active and 1.0 or 0.18);
		dw.ring:SetParam("tint", active and "#DFC896" or "#5A6E82");
	end
	for i = 1, #CI_VIEW_MODES do
		local vm = CI_VIEW_MODES[i];
		local vw = w.views[vm];
		if vw then
			local active = (CI.view == vm);
			vw.bg:SetParam("tint", active and CI_COLOR.VIEW_ACT_BG or CI_COLOR.VIEW_IDLE_BG);
			vw.label:SetTextColor(active and CI_COLOR.VIEW_ACT_TEXT or CI_COLOR.VIEW_IDLE_TEXT);
		end
	end
	if w.countLabel then
		w.countLabel:SetText(tostring(#CI.filteredItems) .. " / " .. tostring(#CI.allItems) .. " items  |  " .. CI.sourceLabel);
	end
	if w.crystiteLabel then
		w.crystiteLabel:SetText(CI_FormatNumber(CI.crystite));
	end
end

local function CI_RenderScrollbar()
	local sl = CI.w.scroll;
	if not sl then return; end
	local maxScroll = math.max(0, CI.totalRows - CI.visibleRows);
	if maxScroll <= 0 then
		sl:SetParam("thumbsize", 1.0);
		CI.suppressSlider = true;
		sl:SetPercent(0);
		CI.suppressSlider = false;
	else
		local thumb = math.max(0.08, math.min(0.95, CI.visibleRows / CI.totalRows));
		sl:SetParam("thumbsize", thumb);
		CI.suppressSlider = true;
		sl:SetPercent(CI.scrollRow / maxScroll);
		CI.suppressSlider = false;
	end
end

local function CI_RenderNamesGrid()
	local startIdx = (CI.scrollRow * 4) + 1;
	for i = 1, CI_POOL_NAMES do
		local cw = CI.w.cardsNames[i];
		local it = CI.filteredItems[startIdx + i - 1];
		if it then
			local selected = (CI.selectedKey == it.key) or (CI.multiKeys and CI.multiKeys[it.key] == true);
			cw.root:Show(true);
			cw.itemKey = it.key;
			cw.bg:SetParam("tint", it.rarityBg);
			cw.border:SetParam("tint", selected and CI_COLOR.SEL_BORDER or it.rarityColor);
			cw.border:SetParam("alpha", selected and 1.0 or 0.85);
			cw.selTag:Show(selected);
			-- Gold star for favorites; move the SELECTED tag right so they don't overlap
			local fav = CI_IsFavorite(it);
			CI_ShowFavStar(cw.favStar, it);
			if cw.selTag then
				if fav then
					cw.selTag:SetDims("left:21; top:5; width:62; height:15");
				else
					cw.selTag:SetDims("left:5; top:5; width:62; height:15");
				end
			end
			cw.name:SetText(it.name);
			cw.name:SetTextColor(selected and "#FFF4D2" or "#EEF3F7");

			local badge = CI_BadgeTextForItem(it);
			if badge ~= "" then
				cw.badge:SetText(badge);
				cw.badge:SetTextColor(it.isResource and it.rarityColor or "#D8E4F0");
				cw.badgeBg:Show(true);
			else
				cw.badgeBg:Show(false);
			end

			if it.quantity and it.quantity > 1 then
				cw.qty:SetText("x" .. CI_FormatNumber(it.quantity));
				cw.qtyBg:Show(true);
			else
				cw.qtyBg:Show(false);
			end

			CI_SetSlotIcon(cw.iconSlot, it);
		else
			cw.itemKey = nil;
			cw.root:Show(false);
		end
	end
end

local function CI_RenderIconsGrid()
	local startIdx = (CI.scrollRow * 7) + 1;
	for i = 1, CI_POOL_ICONS do
		local cw = CI.w.cardsIcons[i];
		local it = CI.filteredItems[startIdx + i - 1];
		if it then
			local selected = (CI.selectedKey == it.key) or (CI.multiKeys and CI.multiKeys[it.key] == true);
			cw.root:Show(true);
			cw.itemKey = it.key;
			cw.bg:SetParam("tint", it.rarityBg);
			cw.border:SetParam("tint", selected and CI_COLOR.SEL_BORDER or it.rarityColor);
			cw.border:SetParam("alpha", selected and 1.0 or 0.85);
			cw.dot:SetParam("tint", it.rarityColor);
			CI_ShowFavStar(cw.favStar, it);

			local badge = "";
			if it.quantity and it.quantity > 1 then
				badge = "x" .. tostring(it.quantity);
			elseif it.isResource and it.quality > 0 then
				badge = tostring(math.floor(it.quality));
			elseif it.level and it.level > 1 then
				badge = "L" .. tostring(math.floor(it.level));
			end
			if badge ~= "" then
				cw.badge:SetText(badge);
				cw.badgeBg:Show(true);
			else
				cw.badgeBg:Show(false);
			end
			CI_SetSlotIcon(cw.iconSlot, it);
		else
			cw.itemKey = nil;
			cw.root:Show(false);
		end
	end
end

local function CI_RenderListOrGrouped(isGrouped)
	local source = isGrouped and CI.groupedRows or CI.filteredItems;
	local startIdx = CI.scrollRow + 1;

	for i = 1, CI_POOL_LIST do
		local rw = CI.w.rowsList[i];
		local entry = source[startIdx + i - 1];
		if entry then
			rw.root:Show(true);
			if isGrouped and entry.isHeader then
				rw.itemKey = nil;
				rw.headerBg:Show(true);
				if rw.favStar then rw.favStar:Show(false); end
				rw.headerLabel:SetText(entry.label .. "  (" .. tostring(entry.count) .. ")");
				rw.rowContent:Show(false);
				rw.bg:SetParam("tint", CI_COLOR.GROUP_HDR_BG);
				rw.border:SetParam("tint", "#3B5975");
			else
				local it = isGrouped and entry.item or entry;
				local selected = (CI.selectedKey == it.key) or (CI.multiKeys and CI.multiKeys[it.key] == true);
				rw.itemKey = it.key;
				rw.headerBg:Show(false);
				rw.rowContent:Show(true);
				rw.bg:SetParam("tint", selected and CI_COLOR.ROW_SEL_BG or ((i % 2 == 0) and CI_COLOR.ROW_EVEN_BG or CI_COLOR.ROW_ODD_BG));
				rw.border:SetParam("tint", selected and CI_COLOR.SEL_BORDER or "#243240");
				rw.rarityBar:SetParam("tint", it.rarityColor);
				rw.name:SetText(it.name);
				rw.name:SetTextColor(selected and "#FFF4D2" or it.rarityColor);
				rw.sub:SetText(it.subtype);
				local lvCy = CI_BadgeTextForItem(it);
				rw.lvCy:SetText(lvCy ~= "" and lvCy or "-");
				rw.lvCy:SetTextColor(it.isResource and it.rarityColor or "#B7C8D8");
				rw.rar:SetText(CI_TitleCase(it.rarity));
				rw.rar:SetTextColor(it.rarityColor);
				rw.qty:SetText(CI_FormatNumber(it.quantity));
				CI_ShowFavStar(rw.favStar, it);
				CI_SetSlotIcon(rw.iconSlot, it);
			end
		else
			rw.itemKey = nil;
			if rw.favStar then rw.favStar:Show(false); end
			rw.root:Show(false);
		end
	end
end

local function CI_RenderEmptyState()
	if not CI.w.emptyLabel then return; end
	if #CI.filteredItems == 0 then
		CI.w.emptyLabel:Show(true);
		if #CI.allItems == 0 then
			CI.w.emptyLabel:SetText("No items loaded yet. Click REFRESH or open while in-game.");
		else
			CI.w.emptyLabel:SetText("No items match your current tab, search, or rarity filters.");
		end
	else
		CI.w.emptyLabel:Show(false);
	end
end

function CI_Render()
	if not CI.initialized then return; end
	CI_RenderTabs();
	CI_RenderToolbar();
	CI_RenderInspector();
	CI_CyApplyTabMode();
	if CI.tab == "cy" then
		CI_CyRenderScrollbar();
		CI_CyRenderMatrix();
		CI_CyRenderPanel();
		return;
	end
	CI_RenderScrollbar();

	CI.w.gridNames:Show(CI.view == "names");
	CI.w.gridIcons:Show(CI.view == "icons");
	CI.w.gridList:Show(CI.view == "list" or CI.view == "grouped");

	if CI.view == "names" then
		CI_RenderNamesGrid();
	elseif CI.view == "icons" then
		CI_RenderIconsGrid();
	elseif CI.view == "grouped" then
		CI_RenderListOrGrouped(true);
	else
		CI_RenderListOrGrouped(false);
	end
	CI_RenderEmptyState();
end

-- ----------------------------------------------------------------------------
-- DROPDOWNS
-- ----------------------------------------------------------------------------
local function CI_CloseDropdowns()
	CI.typeMenuOpen = false;
	CI.sortMenuOpen = false;
	CI_HideCtxMenu();
	CI_HideCurrencies();
	if CI.w.typeMenu then CI.w.typeMenu:Show(false); end
	if CI.w.sortMenu then CI.w.sortMenu:Show(false); end
end

local function CI_PopulateTypeMenu()
	local items = { { id = "all", label = "All Subtypes" } };
	if CI.tab == "materials" then
		items[#items + 1] = { id = "__cy_all__",     label = "CY All" };
		items[#items + 1] = { id = "__cy_refined__", label = "CY Refined" };
		items[#items + 1] = { id = "__cy_raw__",     label = "CY Raw" };
	end
	for i = 1, #CI.subtypes do
		items[#items + 1] = { id = CI.subtypes[i], label = CI.subtypes[i] };
	end
	local count = math.min(#items, CI_MAX_SUBTYPES);
	if CI.w.typeMenu then
		CI.w.typeMenu:SetDims("left:308; top:102; width:188; height:" .. tostring(count * 24 + 8));
	end
	for i = 1, CI_MAX_SUBTYPES do
		local rw = CI.w.typeRows[i];
		local entry = items[i];
		if entry then
			rw.root:Show(true);
			rw.val = entry.id;
			local active = (CI_NormalizeSubtype(CI.subtype) == entry.id);
			rw.bg:SetParam("tint", active and "#2C455C" or "#121C26");
			rw.label:SetText(entry.label);
			rw.label:SetTextColor(active and "#DFC896" or "#DCE6F0");
		else
			rw.root:Show(false);
		end
	end
end

local function CI_PopulateSortMenu()
	for i = 1, #CI_SORT_MODES do
		local rw = CI.w.sortRows[i];
		local entry = CI_SORT_MODES[i];
		if rw and entry then
			rw.root:Show(true);
			rw.val = entry.id;
			local active = (CI.sortBy == entry.id);
			rw.bg:SetParam("tint", active and "#2C455C" or "#121C26");
			rw.label:SetText(entry.label);
			rw.label:SetTextColor(active and "#DFC896" or "#DCE6F0");
		end
	end
end

-- ----------------------------------------------------------------------------
-- FOCUS / SEARCH HELPERS
-- ----------------------------------------------------------------------------
local function CI_BlurSearch()
	if CI.w.searchInput then
		if CI.w.searchInput.HasFocus == nil or CI.w.searchInput:HasFocus() then
			CI.w.searchInput:ReleaseFocus();
		end
	end
	if Component and type(Component.SetTextInput) == "function" then
		Component.SetTextInput(nil);
	end
end

-- ----------------------------------------------------------------------------
-- INITIALIZATION (called from Mainframe OnComponentLoad)
-- ----------------------------------------------------------------------------
function CI_OnComponentLoad()
	if CI.initialized then return; end
	local w = CI.w;

	w.frame             = Component.GetFrame("CoreInventory");
	if not w.frame then
		warn("CoreInventory: PanelFrame 'CoreInventory' not found in Mainframe.xml");
		return;
	end

	w.countLabel        = Component.GetWidget("CICountLabel");
	w.statusLabel       = Component.GetWidget("CIStatusLabel");
	w.crystiteLabel     = Component.GetWidget("CICrystiteVal");
	w.emptyLabel        = Component.GetWidget("CIEmptyLabel");
	w.scroll            = Component.GetWidget("CIScroll");

	w.searchInput       = Component.GetWidget("CISearchInput");
	w.searchPlaceholder = Component.GetWidget("CISearchPlaceholder");
	w.searchClear       = Component.GetWidget("CISearchClear");

	w.typeValue         = Component.GetWidget("CITypeValue");
	w.sortValue         = Component.GetWidget("CISortValue");
	w.sortDirText       = Component.GetWidget("CISortDirText");
	w.typeMenu          = Component.GetWidget("CITypeMenu");
	w.sortMenu          = Component.GetWidget("CISortMenu");
	CI.w.destroyConfirm      = Component.GetWidget("CIDestroyConfirm");
	CI.w.destroyConfirmTitle = Component.GetWidget("CIDestroyConfirmTitle");
	CI.w.destroyConfirmMsg   = Component.GetWidget("CIDestroyConfirmMsg");
	CI.w.destroyCancelLabel  = Component.GetWidget("CIDestroyCancelLabel");
	CI.w.destroyOkLabel      = Component.GetWidget("CIDestroyOkLabel");
	CI.w.destroyPopup        = Component.GetWidget("CIDestroyPopup");
	CI.w.destroyPopupTitle   = Component.GetWidget("CIDestroyPopupTitle");
	CI.w.destroyPopupDismiss = Component.GetWidget("CIDestroyPopupDismiss");
	CI.w.destroyPopupMsg     = Component.GetWidget("CIDestroyPopupMsg");
	CI.w.ctxBackdrop         = Component.GetWidget("CICtxBackdrop");
	CI.w.ctxMenu             = Component.GetWidget("CICtxMenu");
	CI.w.ctxRowEquip         = Component.GetWidget("CICtxRowEquip");
	CI.w.ctxEquipLabel       = Component.GetWidget("CICtxEquipLabel");
	CI.w.ctxRowLink          = Component.GetWidget("CICtxRowLink");
	CI.w.ctxLinkLabel        = Component.GetWidget("CICtxLinkLabel");
	CI.w.ctxRowDestroy       = Component.GetWidget("CICtxRowDestroy");
	CI.w.ctxRowFav           = Component.GetWidget("CICtxRowFav");
	CI.w.ctxFavLabel         = Component.GetWidget("CICtxFavLabel");
	CI.w.ctxDestroyLabel     = Component.GetWidget("CICtxDestroyLabel");
	if CI.w.ctxEquipLabel   then CI.w.ctxEquipLabel:SetText("Equip to Slot 5"); end
	if CI.w.ctxDestroyLabel then CI.w.ctxDestroyLabel:SetText("Destroy Item"); end
	CI.w.multiBtnBg          = Component.GetWidget("CIMultiBtnBg");
	CI.w.multiBtnTop         = Component.GetWidget("CIMultiBtnTop");
	CI.w.multiBtnBot         = Component.GetWidget("CIMultiBtnBot");
	CI.w.multiBtnLabel       = Component.GetWidget("CIMultiBtnLabel");
	CI.w.btnDestroyLabel     = Component.GetWidget("CIStatic_17");
	CI.w.inspBorderTop       = Component.GetWidget("CIInspBorderTop");
	CI.w.inspBorderBot       = Component.GetWidget("CIInspBorderBot");
	CI.w.inspBorderLeft      = Component.GetWidget("CIInspBorderLeft");
	CI.w.inspBorderRight     = Component.GetWidget("CIInspBorderRight");
	CI.w.inspCard            = Component.GetWidget("CIInspCard");
	CI.w.inspReqGroup        = Component.GetWidget("CIInspReqGroup");
	CI.w.inspReqHeader       = Component.GetWidget("CIInspReqHeader");
	CI.w.inspReqText         = Component.GetWidget("CIInspReqText");
	CI.w.inspDiv1            = Component.GetWidget("CIInspDiv1");
	CI.w.currBtnLabel        = Component.GetWidget("CICurrenciesBtnLabel");
	CI.w.currBackdrop        = Component.GetWidget("CICurrBackdrop");
	CI.w.currencyPopup       = Component.GetWidget("CICurrencyPopup");
	CI.w.currTitle           = Component.GetWidget("CICurrTitle");
	CI.w.currCloseLabel      = Component.GetWidget("CICurrCloseLabel");
	CI.w.currRows            = {};
	for i = 1, 10 do
		CI.w.currRows[i] = {
			row     = Component.GetWidget("CICurrRow_" .. tostring(i)),
			cryIcon = Component.GetWidget("CICurrCryIcon_" .. tostring(i)),
			webIcon = Component.GetWidget("CICurrWebIcon_" .. tostring(i)),
			icon    = Component.GetWidget("CICurrIcon_" .. tostring(i)),
			name    = Component.GetWidget("CICurrName_" .. tostring(i)),
			val     = Component.GetWidget("CICurrVal_" .. tostring(i)),
		};
	end
	if CI.w.multiBtnLabel  then CI.w.multiBtnLabel:SetText("MULTI-SELECT"); end
	if CI.w.inspReqHeader  then CI.w.inspReqHeader:SetText("Requirements"); end
	if CI.w.currBtnLabel   then CI.w.currBtnLabel:SetText("CURRENCIES"); end
	if CI.w.currTitle      then CI.w.currTitle:SetText("CURRENCIES"); end
	if CI.w.currCloseLabel then CI.w.currCloseLabel:SetText("CLOSE"); end
	if CI.w.destroyConfirmTitle then CI.w.destroyConfirmTitle:SetText("DESTROY ITEM"); end
	if CI.w.destroyCancelLabel  then CI.w.destroyCancelLabel:SetText("CANCEL"); end
	if CI.w.destroyOkLabel      then CI.w.destroyOkLabel:SetText("DESTROY"); end
	if CI.w.destroyPopupTitle   then CI.w.destroyPopupTitle:SetText("FAILED TO DELETE"); end
	if CI.w.destroyPopupDismiss then CI.w.destroyPopupDismiss:SetText("CLOSE"); end

	w.gridNames         = Component.GetWidget("CIGridNames");
	w.gridIcons         = Component.GetWidget("CIGridIcons");
	w.gridList          = Component.GetWidget("CIGridList");

	-- Inspector widgets
	w.inspRarity        = Component.GetWidget("CIInspRarity");
	w.inspName          = Component.GetWidget("CIInspName");
	w.inspMeta          = Component.GetWidget("CIInspMeta");
	w.inspQty           = Component.GetWidget("CIInspQty");
	w.inspQualityRow    = Component.GetWidget("CIInspQualityRow");
	w.inspQualityVal    = Component.GetWidget("CIInspQualityVal");
	w.inspDesc          = Component.GetWidget("CIInspDesc");
	w.inspDetails       = Component.GetWidget("CIInspDetails");
	w.inspIconBorder    = Component.GetWidget("CIInspIconBorder");
	w.inspIconBg        = Component.GetWidget("CIInspIconBg");
	w.inspIconSlot      = {
		webIcon = Component.GetWidget("CIInspWebIcon"),
		icon    = Component.GetWidget("CIInspIcon"),
	};
	w.btnReadyCalldown  = Component.GetWidget("CIBtnReadyCalldown");
	w.btnDestroy        = Component.GetWidget("CIBtnDestroy");
	w.btnLinkChat       = Component.GetWidget("CIBtnLinkChat");

	-- Bind left tabs
	for i = 1, #CI_TABS do
		local def = CI_TABS[i];
		w.tabs[def.id] = {
			bg     = Component.GetWidget("CITabBg_" .. def.id),
			border = Component.GetWidget("CITabBorder_" .. def.id),
			frame  = Component.GetWidget("CITabFrame_" .. def.id),
			title  = Component.GetWidget("CITabTitle_" .. def.id),
			sub    = Component.GetWidget("CITabSub_" .. def.id),
			count  = Component.GetWidget("CITabCount_" .. def.id),
		};
	end

	-- Bind view buttons
	for i = 1, #CI_VIEW_MODES do
		local vm = CI_VIEW_MODES[i];
		w.views[vm] = {
			bg    = Component.GetWidget("CIViewBg_" .. vm),
			label = Component.GetWidget("CIViewLbl_" .. vm),
		};
	end

	-- Bind rarity dots
	local dotKeys = { "all", "common", "uncommon", "rare", "epic", "legendary" };
	for i = 1, #dotKeys do
		local dk = dotKeys[i];
		w.rarityDots[dk] = {
			ring = Component.GetWidget("CIDotRing_" .. dk),
		};
	end

	-- Populate static XML <Text> labels (Firefall ignores inner XML text)
	local staticLabels = {
		{ "CITabTitle_all", "ALL" },
		{ "CITabSub_all", "ALL ITEMS" },
		{ "CITabCount_all", "0" },
		{ "CITabTitle_equipment", "EQUIPMENT" },
		{ "CITabSub_equipment", "GEAR" },
		{ "CITabCount_equipment", "0" },
		{ "CITabTitle_materials", "MATERIALS" },
		{ "CITabSub_materials", "RESOURCES" },
		{ "CITabCount_materials", "0" },

		{ "CITabTitle_calldowns", "CALLDOWNS" },
		{ "CITabSub_calldowns", "TECH" },
		{ "CITabCount_calldowns", "0" },
		{ "CIStatic_2", "INVENTORY" },
		{ "CICountLabel", "0 / 0 items" },
		{ "CIStatic_4", "X" },
		{ "CIStatic_5", "/" },
		{ "CISearchPlaceholder", "Search items, resources, CY..." },
		{ "CIStatic_6", "x" },
		{ "CIStatic_7", "TYPE" },
		{ "CITypeValue", "All Subtypes" },
		{ "CIStatic_8", "v" },
		{ "CIStatic_9", "SORT" },
		{ "CISortValue", "Rarity" },
		{ "CIStatic_10", "v" },
		{ "CISortDirText", "DSC" },
		{ "CIStatic_11", "ALL" },
		{ "CIViewLbl_list", "LIST" },
		{ "CIViewLbl_icons", "ICONS" },
		{ "CIViewLbl_names", "NAMES" },
		{ "CIViewLbl_grouped", "GROUPED" },
		{ "CIInspRarity", "NO SELECTION" },
		{ "CIInspName", "Select an item" },
		{ "CIStatic_12", "QUANTITY" },
		{ "CIInspQty", "-" },
		{ "CIStatic_13", "QUALITY" },
		{ "CIInspQualityVal", "CY-0" },
		{ "CIStatic_14", "DESCRIPTION" },
		{ "CIStatic_15", "DETAILS & STATS" },
		{ "CIStatic_16", "EQUIP CALLDOWN" },
		{ "CIStatic_17", "DESTROY ITEM" },
		{ "CILinkChatLabel", "LINK IN CHAT" },
		{ "CICtxLinkLabel", "Link in Chat" },
		{ "CIStatic_18", "DESTROY SELECTED" },
		{ "CIStatic_19", "REFRESH" },
		{ "CIStatic_20", "STOCK WEB UI" },
		{ "CIStatic_21", "CRYSTITE" },
		{ "CICrystiteVal", "0" },
	};
	for i = 1, #staticLabels do
		local sw = Component.GetWidget(staticLabels[i][1]);
		if sw ~= nil and sw.SetText ~= nil then sw:SetText(staticLabels[i][2]); end
	end

	-- Create pooled NAMES cards (4x4 = 16)
	for i = 1, CI_POOL_NAMES do
		local col = (i - 1) % 4;
		local row = math.floor((i - 1) / 4);
		local card = Component.CreateWidget("CI_NameCard", w.gridNames);
		card:SetDims("left:" .. tostring(col * 182) .. "; top:" .. tostring(row * 130) .. "; width:176; height:124");
		local fb = card:GetChild("focus");
		fb:BindEvent("OnMouseDown", function(args) CI_OnCardClick(w.cardsNames[i], args); end); fb:BindEvent("OnRightMouse", function() CI_OnCardRightClick(w.cardsNames[i]); end);
		local nSelTag  = card:GetChild("selTag");
		if nSelTag ~= nil then local sl = nSelTag:GetChild("selLbl"); if sl ~= nil then sl:SetText("SELECTED"); end end
		local nBadgeBg = card:GetChild("badgeBg");
		local nQtyBg   = card:GetChild("qtyBg");
		w.cardsNames[i] = {
			root    = card,
			bg      = card:GetChild("bg"),
			border  = card:GetChild("border"),
			selTag  = card:GetChild("selTag"),
			badgeBg = nBadgeBg,
			badge   = nBadgeBg:GetChild("badge"),
			qtyBg   = nQtyBg,
			qty     = nQtyBg:GetChild("qty"),
			name    = card:GetChild("name"),
			favStar = card:GetChild("favStar"),
			iconSlot = {
				webIcon = card:GetChild("webIcon"),
				icon    = card:GetChild("icon"),
			},
		};
		card:Show(false);
	end

	-- Create pooled ICONS cards (7x5 = 35)
	for i = 1, CI_POOL_ICONS do
		local col = (i - 1) % 7;
		local row = math.floor((i - 1) / 7);
		local card = Component.CreateWidget("CI_IconCard", w.gridIcons);
		card:SetDims("left:" .. tostring(col * 104) .. "; top:" .. tostring(row * 104) .. "; width:98; height:98");
		local fb = card:GetChild("focus");
		fb:BindEvent("OnMouseDown", function(args) CI_OnCardClick(w.cardsIcons[i], args); end); fb:BindEvent("OnRightMouse", function() CI_OnCardRightClick(w.cardsIcons[i]); end);
		local iBadgeBg = card:GetChild("badgeBg");
		w.cardsIcons[i] = {
			root    = card,
			bg      = card:GetChild("bg"),
			border  = card:GetChild("border"),
			dot     = card:GetChild("dot"),
			favStar = card:GetChild("favStar"),
			badgeBg = iBadgeBg,
			badge   = iBadgeBg:GetChild("badge"),
			iconSlot = {
				webIcon = card:GetChild("webIcon"),
				icon    = card:GetChild("icon"),
			},
		};
		card:Show(false);
	end

	-- Create pooled LIST / GROUPED rows (14)
	for i = 1, CI_POOL_LIST do
		local rw = Component.CreateWidget("CI_ListRow", w.gridList);
		rw:SetDims("left:0; top:" .. tostring((i - 1) * 37) .. "; width:722; height:35");
		local fb = rw:GetChild("focus");
		fb:BindEvent("OnMouseDown", function(args) CI_OnCardClick(w.rowsList[i], args); end); fb:BindEvent("OnRightMouse", function() CI_OnCardRightClick(w.rowsList[i]); end);
		local rc = rw:GetChild("rowContent");
		local hb = rw:GetChild("headerBg");
		w.rowsList[i] = {
			root        = rw,
			bg          = rw:GetChild("bg"),
			border      = rw:GetChild("border"),
			headerBg    = hb,
			headerLabel = hb:GetChild("headerLabel"),
			rowContent  = rc,
			rarityBar   = rc:GetChild("rarityBar"),
			favStar     = rw:GetChild("favStar"),
			name        = rc:GetChild("name"),
			sub         = rc:GetChild("sub"),
			lvCy        = rc:GetChild("lvCy"),
			rar         = rc:GetChild("rar"),
			qty         = rc:GetChild("qty"),
			iconSlot    = {
				webIcon = rc:GetChild("webIcon"),
				icon    = rc:GetChild("icon"),
			},
		};
		rw:Show(false);
	end

	-- Create pooled TYPE dropdown rows
	for i = 1, CI_MAX_SUBTYPES do
		local rw = Component.CreateWidget("CI_MenuRow", w.typeMenu);
		rw:SetDims("left:4; top:" .. tostring(4 + (i - 1) * 24) .. "; width:180; height:22");
		local fb = rw:GetChild("focus");
		fb:BindEvent("OnMouseDown", function()
			CI.subtype = w.typeRows[i].val or "all";
			CI.scrollRow = 0;
			CI_CloseDropdowns();
			CI_ApplyFilters();
		end);
		w.typeRows[i] = {
			root  = rw,
			bg    = rw:GetChild("bg"),
			label = rw:GetChild("label"),
		};
		rw:Show(false);
	end

	-- Create SORT dropdown rows
	w.sortMenu:SetDims("left:492; top:102; width:152; height:" .. tostring(#CI_SORT_MODES * 24 + 8));
	for i = 1, #CI_SORT_MODES do
		local rw = Component.CreateWidget("CI_MenuRow", w.sortMenu);
		rw:SetDims("left:4; top:" .. tostring(4 + (i - 1) * 24) .. "; width:144; height:22");
		local fb = rw:GetChild("focus");
		fb:BindEvent("OnMouseDown", function()
			CI.sortBy = CI_NormalizeSortBy(w.sortRows[i].val);
			CI.scrollRow = 0;
			CI_CloseDropdowns();
			CI_ApplyFilters();
		end);
		w.sortRows[i] = {
			root  = rw,
			bg    = rw:GetChild("bg"),
			label = rw:GetChild("label"),
		};
	end

	-- Slash commands
	if LIB_SLASH and type(LIB_SLASH.BindCallback) == "function" then
		LIB_SLASH.BindCallback({
			slash_list = "inv, inventory",
			description = "Toggle Core Inventory UI",
			func = function() CI_Toggle({}); end,
		});
		LIB_SLASH.BindCallback({
			slash_list = "invstock",
			description = "Open Stock Web Inventory UI",
			func = function() CI_OpenStockWebUI(); end,
		});
		LIB_SLASH.BindCallback({
			slash_list = "invrefresh",
			description = "Refresh Core Inventory data",
			func = function() CI_RefreshData(true); end,
		});
	end

	CI_CyInitWidgets();   -- FA-163

	CI_LoadFavorites();
	CI.initialized = true;
	CI_Render();
end

-- ----------------------------------------------------------------------------
-- OPEN / CLOSE / TOGGLE
-- ----------------------------------------------------------------------------
function CI_OnPlayerReady()
	CI.ready = true;
	CI.bagSubscribed = false;
	CI.crySubscribed = false;
	CI.bagUrl = nil;
	CI.crystiteUrl = nil;
	CI_EnsureSubscriptions();
	CI_RefreshData(false);
end

function CI_Show()
	if not CI.initialized then return; end
	-- Hide stock WebFrame & WorldMap cleanly so panels never collide
	local wf = Component.GetFrame("Main");
	if wf and wf:IsVisible() and type(Web_HidePanel) == "function" then
		Web_HidePanel();
	end
	Component.PostMessage("WorldMap:Main", "hide");
	CI_CloseDropdowns();
	CI.dragging = false;
	CI.w.frame:SetDims("relative:screen; center-x:50%; center-y:50%; width:1200; height:690");
	CI.w.frame:Show(true);
	if CI.w.searchInput then
		CI.w.searchInput:Show(true);
	end
	CI_RefreshData(false);
	CI_Render();
end

function CI_Hide(keepCursor)
	if not CI.initialized or not CI.w.frame then return; end
	CI.keepCursorOnClose = (keepCursor == true);
	CI_OnHeaderUp();
	CI_HideDestroyConfirm();
	CI_HideDestroyPopup();
	CI_CloseDropdowns();
	CI_BlurSearch();
	if CI.w.searchInput then
		CI.w.searchInput:Show(false);
	end
	if CI.w.frame:IsVisible() then
		CI.w.frame:Hide();
	end
end

function CI_Toggle(args)
	if not CI.initialized then return; end
	local show = args and args.show;
	if show == nil then
		show = not CI.w.frame:IsVisible();
	end
	if show then
		CI_Show();
	else
		CI_Hide();
	end
end

function CI_OnOpen()
	CI.open = true;
	Component.SetInputMode("cursor");
	if CI.w.frame then CI.w.frame:SetFocus(); end
	if System and type(System.PlaySound) == "function" then
		System.PlaySound("Play_SFX_WebUI_Open");
	end
end

function CI_OnClose()
	CI.open = false;
	CI_OnHeaderUp();
	CI_HideDestroyConfirm();
	CI_HideDestroyPopup();
	CI_CloseDropdowns();
	CI_BlurSearch();
	if CI.w.searchInput then
		CI.w.searchInput:Show(false);
	end
	if not CI.keepCursorOnClose then
		Component.SetInputMode(nil);
	end
	CI.keepCursorOnClose = false;
	if System and type(System.PlaySound) == "function" then
		System.PlaySound("Play_SFX_WebUI_Close");
	end
end

function CI_OnEscape()
	if CI.ctxMenuOpen then
		CI_HideCtxMenu();
	CI_HideCurrencies();
		return;
	end
	if CI.destroyConfirmOpen then
		CI_HideDestroyConfirm();
		return;
	end
	if CI.typeMenuOpen or CI.sortMenuOpen then
		CI_CloseDropdowns();
		return;
	end
	CI_Hide();
end

function CI_OpenStockWebUI()
	CI_Hide(true);
	if type(Web_ShowPanel) == "function" then
		Web_ShowPanel({ panel = "inventory", stock_web = true });
	end
end

-- ----------------------------------------------------------------------------
-- GAME EVENTS
-- ----------------------------------------------------------------------------
function CI_OnCacheInventoryChanged()
	if CI.open then
		CI_RefreshData(false);
	else
		CI_RefreshLocalConsumables();
		CI_RefreshLocalCacheItems();
	end
end

function CI_OnWalletChanged()
	CI_RefreshCrystite();
end

-- ----------------------------------------------------------------------------
-- UI EVENT HANDLERS (bound from Mainframe.xml)
-- ----------------------------------------------------------------------------
function CI_OnHeaderDown()
	if not CI.initialized or not CI.w.frame then return; end
	CI_CloseDropdowns();
	CI.dragging = true;
	CI.w.frame:SetDims("relative:cursor");
end

function CI_OnHeaderUp()
	if not CI.dragging then return; end
	CI.dragging = false;
	if CI.w.frame then
		CI.w.frame:SetDims("relative:screen");
	end
end

function CI_OnCloseClick()     CI_Hide(); end
function CI_OnRefreshClick()   CI_RefreshData(true); end
function CI_OnStockWebClick()  CI_OpenStockWebUI(); end

function CI_HideCurrencies()
	CI.currenciesOpen = false;
	if CI.w and CI.w.currBackdrop then CI.w.currBackdrop:Show(false); end
	if CI.w and CI.w.currencyPopup then CI.w.currencyPopup:Show(false); end
end

local CI_CURRENCY_SDB_IDS = {
	[10]    = true, -- Crystite
	[34106] = true, -- Node Coins
	[82628] = true, -- Melded Crystite
};

local function CI_IsCurrencyItem(it)
	if not it then return false; end
	if it.sdbId and CI_CURRENCY_SDB_IDS[it.sdbId] then return true; end
	-- Never treat gear, calldowns, or CY-rated crafting resources as currencies
	if it.category == "equipment" or it.isCalldown or it.canSlotTech then return false; end
	if it.quality and it.quality > 0 then return false; end
	local nm = CI_Lower(tostring(it.name or ""));
	-- Explicitly exclude non-currency items whose names contain currency-like words
	if string.find(nm, "resonator", 1, true)
		or string.find(nm, "engine", 1, true)
		or string.find(nm, "hybrid", 1, true)
		or string.find(nm, "refined", 1, true)
		or string.find(nm, "module", 1, true)
		or string.find(nm, "blueprint", 1, true)
		or string.find(nm, "nanoprint", 1, true) then
		return false;
	end
	if nm == "crystite"
		or nm == "melded crystite"
		or nm == "beta crystite"
		or nm == "node coins"
		or nm == "battleframe token"
		or nm == "battleframe tokens"
		or nm == "accord merit point"
		or nm == "accord merit points"
		or string.find(nm, "voucher", 1, true)
		or string.find(nm, "merit point", 1, true)
		or string.find(nm, "battleframe token", 1, true)
		or string.find(nm, "red bean", 1, true)
		or string.find(nm, "currency", 1, true) then
		return true;
	end
	local sub = CI_Lower(tostring(it.subtype or ""));
	if sub == "currency" or sub == "currencies" then
		return true;
	end
	return false;
end

function CI_CollectCurrencies()
	local list = {};
	local seen = {};
	local function addCurr(key, label, amount, webIcon, webIconId, isCrystite)
		local amt = tonumber(amount) or 0;
		if seen[key] then
			if amt > seen[key].amount then seen[key].amount = amt; end
			if webIcon and webIcon ~= "" and (not seen[key].webIcon or seen[key].webIcon == "") then
				seen[key].webIcon = webIcon;
			end
			if webIconId ~= nil and seen[key].webIconId == nil then
				seen[key].webIconId = webIconId;
			end
			return;
		end
		local entry = {
			key        = key,
			name       = label,
			amount     = amt,
			webIcon    = webIcon or "",
			webIconId  = webIconId,
			isCrystite = (isCrystite == true),
		};
		seen[key] = entry;
		list[#list + 1] = entry;
	end

	-- 1. Crystite (always top row with its stock crystal icon)
	addCurr("crystite", "Crystite", CI.crystite or 0, "", nil, true);

	-- 2. Node Coins (item ID 34106 — always directly below Crystite with its real item icon)
	local nodeQty = 0;
	local nodeWebIcon = "";
	local nodeIconId = nil;
	for i = 1, #CI.allItems do
		local it = CI.allItems[i];
		if it and (it.sdbId == 34106 or CI_Lower(tostring(it.name or "")) == "node coins") then
			nodeQty = nodeQty + (tonumber(it.quantity) or 0);
			if it.webIcon and it.webIcon ~= "" then nodeWebIcon = it.webIcon; end
			if it.webIconId ~= nil then nodeIconId = it.webIconId; end
		end
	end
	if (nodeWebIcon == "" or nodeIconId == nil) and Game and type(Game.GetItemInfoByType) == "function" then
		local info = Game.GetItemInfoByType(34106);
		if type(info) == "table" then
			if nodeWebIcon == "" and info.web_icon and info.web_icon ~= "" then nodeWebIcon = tostring(info.web_icon); end
			if nodeIconId == nil and info.web_icon_id ~= nil then nodeIconId = info.web_icon_id; end
		end
	end
	addCurr("node_coins", "Node Coins", nodeQty, nodeWebIcon, nodeIconId, false);

	-- 3. Bag currency items (Battleframe Token, Accord Merit Point, Vouchers, Melded Crystite, etc.) with real icons
	for i = 1, #CI.allItems do
		local it = CI.allItems[i];
		if CI_IsCurrencyItem(it) and (tonumber(it.quantity) or 0) > 0 then
			local lk = CI_Lower(tostring(it.name or ""));
			if lk == "crystite" or it.sdbId == 10 then
				addCurr("crystite", "Crystite", it.quantity, "", nil, true);
			elseif lk == "node coins" or it.sdbId == 34106 then
				addCurr("node_coins", "Node Coins", it.quantity, it.webIcon, it.webIconId, false);
			else
				addCurr("item:" .. lk, tostring(it.name), it.quantity, it.webIcon, it.webIconId, false);
			end
		end
	end

	-- 4. Wallet.GetFunds() extras (skip duplicate pilot_tokens since Battleframe Token is already listed above)
	if Wallet and type(Wallet.GetFunds) == "function" then
		local funds = Wallet.GetFunds();
		if type(funds) == "table" then
			local labels = {
				crystite = "Crystite",
				red_beans = "Red Beans",
				redbeans = "Red Beans",
				credits = "Credits",
				beta_crystite = "Beta Crystite",
				vouchers = "Vouchers",
			};
			for k, v in pairs(funds) do
				if type(v) == "number" and v > 0 then
					local lk = CI_Lower(tostring(k));
					if lk ~= "pilot_tokens" and lk ~= "crystite" then
						addCurr(lk, labels[lk] or CI_TitleCase(string.gsub(lk, "_", " ")), v, "", nil, false);
					end
				end
			end
		end
	end

	return list;
end
function CI_OnCurrenciesToggle()
	local willOpen = not CI.currenciesOpen;
	CI_CloseDropdowns();
	if not willOpen then return; end
	if not CI.w or not CI.w.currencyPopup then return; end

	local list = CI_CollectCurrencies();
	local count = math.min(#list, 10);
	for i = 1, 10 do
		local rw = CI.w.currRows and CI.w.currRows[i];
		if rw and rw.row then
			local item = list[i];
			if item then
				rw.row:Show(true);
				if item.isCrystite then
					if rw.cryIcon then rw.cryIcon:Show(true); end
					if rw.webIcon then rw.webIcon:Show(false); end
					if rw.icon    then rw.icon:Show(false); end
				else
					if rw.cryIcon then rw.cryIcon:Show(false); end
					CI_SetSlotIcon(rw, item);
				end
				if rw.name then rw.name:SetText(item.name); end
				if rw.val  then rw.val:SetText(CI_FormatNumber(item.amount)); end
			else
				rw.row:Show(false);
			end
		end
	end
	local h = math.max(76, 44 + count * 26);
	CI.w.currencyPopup:SetDims("right:100%-14; bottom:100%-56; width:340; height:" .. tostring(h));
	CI.currenciesOpen = true;
	if CI.w.currBackdrop then CI.w.currBackdrop:Show(true); end
	CI.w.currencyPopup:Show(true);
end
function CI_HideCtxMenu()
	CI.ctxMenuOpen = false;
	if CI.w and CI.w.ctxBackdrop then CI.w.ctxBackdrop:Show(false); end
	if CI.w and CI.w.ctxMenu then CI.w.ctxMenu:Show(false); end
end

function CI_OnCardRightClick(cardWidget)
	if not cardWidget or not cardWidget.itemKey then return; end
	local alreadyInMulti = (CI_MultiCount() > 1) and (CI.multiKeys and CI.multiKeys[cardWidget.itemKey] == true);
	if not alreadyInMulti then
		CI.multiKeys = {};
		CI_OnCardClick(cardWidget, nil, true);
	else
		CI_CloseDropdowns();
		for i = 1, #CI.filteredItems do
			if CI.filteredItems[i].key == cardWidget.itemKey then
				CI.selectedKey = cardWidget.itemKey;
				CI.selectedItem = CI.filteredItems[i];
				break;
			end
		end
		if CI.tab == "cy" then
			for i = 1, #CI.allItems do
				if CI.allItems[i].key == cardWidget.itemKey then
					CI.selectedKey = cardWidget.itemKey;
					CI.selectedItem = CI.allItems[i];
					break;
				end
			end
		end
	end
	local it = CI.selectedItem;
	if not it or not CI.w or not CI.w.ctxMenu then return; end

	local mc = CI_MultiCount();
	local isCalldown = (mc <= 1) and ((it.canSlotTech == true) or (it.isCalldown == true) or (CI.tab == "calldowns"));
	-- Rows: [Equip Calldown] (calldowns only), Favorite / Unfavorite, [Link in Chat], Destroy.
	-- Each row is 28px + 8px padding.
	local canLink = (it.sdbId ~= nil and it.sdbId > 0);
	local rows = 2 + (isCalldown and 1 or 0) + (canLink and 1 or 0);
	local menuH = 8 + rows * 28 - 2;
	if CI.w.ctxRowEquip then
		CI.w.ctxRowEquip:Show(isCalldown);
	end
	if CI.w.ctxFavLabel then
		if CI_IsFavorite(it) then
			CI.w.ctxFavLabel:SetText("Unfavorite");
		else
			CI.w.ctxFavLabel:SetText("Favorite");
		end
	end
	if CI.w.ctxDestroyLabel then
		if mc > 1 then
			CI.w.ctxDestroyLabel:SetText("Destroy Selected (" .. tostring(mc) .. ")");
		else
			CI.w.ctxDestroyLabel:SetText("Destroy Item");
		end
	end
	local nextTop = isCalldown and 32 or 4;
	if CI.w.ctxRowFav then
		CI.w.ctxRowFav:SetDims("left:4; right:100%-4; top:" .. tostring(nextTop) .. "; height:26");
		nextTop = nextTop + 28;
	end
	if CI.w.ctxRowLink then
		CI.w.ctxRowLink:Show(canLink);
		if canLink then
			CI.w.ctxRowLink:SetDims("left:4; right:100%-4; top:" .. tostring(nextTop) .. "; height:26");
			nextTop = nextTop + 28;
		end
	end
	if CI.w.ctxRowDestroy then
		CI.w.ctxRowDestroy:SetDims("left:4; right:100%-4; top:" .. tostring(nextTop) .. "; height:26");
	end

	local mx, my = 320, 260;
	if Component and type(Component.GetCursorPos) == "function" then
		local cx, cy = Component.GetCursorPos();
		local rootW = (CI.w.ctxBackdrop and CI.w.ctxBackdrop:GetParent()) or CI.w.frame;
		if cx and cy and rootW and type(rootW.GetBounds) == "function" then
			local b = rootW:GetBounds();
			if b and b.left and b.top then
				mx = math.max(8, math.min(916, math.floor(cx - b.left + 4)));
				my = math.max(8, math.min(682 - menuH, math.floor(cy - b.top + 4)));
			end
		end
	end

	CI.w.ctxMenu:SetDims("left:" .. tostring(mx) .. "; top:" .. tostring(my) .. "; width:196; height:" .. tostring(menuH));
	CI.ctxMenuOpen = true;
	if CI.w.ctxBackdrop then CI.w.ctxBackdrop:Show(true); end
	CI.w.ctxMenu:Show(true);
end
function CI_OnCtxEquip()
	CI_HideCtxMenu();
	CI_HideCurrencies();
	CI_OnReadyCalldownClick();
end

function CI_OnCtxDestroy()
	CI_HideCtxMenu();
	CI_HideCurrencies();
	CI_OnDestroyClick();
end

-- ----------------------------------------------------------------------------
-- LINK IN CHAT: "[Item Name #12345]" or "[Item Name (585) #12345]" when the item
-- has a CY quality. Core R5Chat receives it on its hidden "Main" frame, puts it
-- in the chat input, and later shows it as a clickable rarity-colored link.
-- ----------------------------------------------------------------------------
function CI_PackAttrMods(attrMods, maxLen)
	if type(attrMods) ~= "table" then return nil; end
	local pairsList = {};
	local isArr = (#attrMods > 0 and type(attrMods[1]) == "table" and attrMods[1].id ~= nil);
	if isArr then
		for i = 1, #attrMods do
			local entry = attrMods[i];
			local nv = tonumber(entry.value);
			if entry.id ~= nil and nv ~= nil then
				local idStr = string.gsub(tostring(entry.id), "[^%w_%-]", "");
				if idStr ~= "" then
					pairsList[#pairsList + 1] = { k = idStr, kn = tonumber(idStr), v = nv };
				end
			end
		end
	else
		for k, v in pairs(attrMods) do
			local nv = tonumber(v);
			if nv ~= nil then
				local idStr = string.gsub(tostring(k), "[^%w_%-]", "");
				if idStr ~= "" then
					pairsList[#pairsList + 1] = { k = idStr, kn = tonumber(idStr), v = nv };
				end
			end
		end
	end
	if #pairsList == 0 then return nil; end
	table.sort(pairsList, function(a, b)
		if a.kn ~= nil and b.kn ~= nil then return a.kn < b.kn; end
		return a.k < b.k;
	end);
	-- Round every packed value to 2 decimals, dropping a trailing ".00" on whole numbers.
	local function Fmt2(v)
		local s = string.format("%.2f", v);
		s = string.gsub(s, "%.00$", "");
		if s == "-0" then s = "0"; end
		return s;
	end
	local parts = {};
	for i = 1, #pairsList do
		local e = pairsList[i];
		parts[#parts + 1] = e.k .. "=" .. Fmt2(e.v);
	end
	local packed = table.concat(parts, ",");
	if maxLen == nil or string.len(packed) <= maxLen then
		return packed;
	end
	-- Last resort: pack as many entries as fit inside maxLen at 2 decimals.
	local parts, curLen = {}, 0;
	for i = 1, #pairsList do
		local e = pairsList[i];
		local s = Fmt2(e.v);
		local tok = e.k .. "=" .. s;
		local addLen = (curLen > 0) and (1 + string.len(tok)) or string.len(tok);
		if curLen + addLen > maxLen then break; end
		parts[#parts + 1] = tok;
		curLen = curLen + addLen;
	end
	if #parts == 0 then return nil; end
	return table.concat(parts, ",");
end

-- Pack the stat lines the Core Inventory inspector shows (item.stats and
-- item.attributes) as "Label=Value,Label=Value" with 2-decimal rounding (x.xx, ".00" dropped).
-- Skips Quantity / Quality / Durability lines, which the link already handles.
function CI_PackInspectorStats(it, maxLen)
	if not it then return nil; end
	local list, seen = {}, {};
	local function Clean(s)
		s = tostring(s or "");
		s = string.gsub(s, "%^%w+", "");
		s = string.gsub(s, "[|%[%]#,=;]", "");
		return CI_Trim(s);
	end
	local function Add(label, value)
		if type(value) ~= "number" and type(value) ~= "string" then return; end
		local l = Clean(label);
		local nv = tonumber(value);
		local v;
		if nv ~= nil then
			-- Round packed link stats to 2 decimals, dropping a trailing ".00" on whole numbers.
			v = string.format("%.2f", nv);
			v = string.gsub(v, "%.00$", "");
			if v == "-0" then v = "0"; end
		else
			v = Clean(CI_FormatStatValue(value));
		end
		if l == "" or v == "" then return; end
		local low = CI_Lower(l);
		if seen[low] then return; end
		seen[low] = true;
		list[#list + 1] = l .. "=" .. v;
	end
	if it.stats and type(it.stats) == "table" then
		local count = 0;
		local sKeys = {};
		for k in pairs(it.stats) do sKeys[#sKeys + 1] = k; end
		table.sort(sKeys);
		for i = 1, #sKeys do
			if count >= 9 then break; end
			local k = sKeys[i];
			local v = it.stats[k];
			if type(v) == "number" or type(v) == "string" then
				Add(CI_TitleCase(k), v);
				count = count + 1;
			end
		end
	end
	if it.attributes and type(it.attributes) == "table" then
		local count = 0;
		local aKeys = {};
		for k in pairs(it.attributes) do aKeys[#aKeys + 1] = k; end
		table.sort(aKeys, function(a, b) return tostring(a) < tostring(b); end);
		for i = 1, #aKeys do
			if count >= 5 then break; end
			local v = it.attributes[aKeys[i]];
			if type(v) == "number" or type(v) == "string" then
				Add(CI_TitleCase(aKeys[i]), v);
				count = count + 1;
			elseif type(v) == "table" and (v.display_name or v.name) and v.value ~= nil then
				if tonumber(v.value) == nil or tonumber(v.value) ~= 0 then
					Add(v.display_name or v.name, v.value);
					count = count + 1;
				end
			end
		end
	end
	if #list == 0 then return nil; end
	local parts, curLen = {}, 0;
	for i = 1, #list do
		local tok = list[i];
		local addLen = (curLen > 0) and (1 + string.len(tok)) or string.len(tok);
		if maxLen ~= nil and curLen + addLen > maxLen then break; end
		parts[#parts + 1] = tok;
		curLen = curLen + addLen;
	end
	if #parts == 0 then return nil; end
	return table.concat(parts, ",");
end

function CI_FormatItemLink(it)
	if not it then return nil; end
	local sdbId = tonumber(it.sdbId) or 0;
	if sdbId <= 0 then return nil; end
	local name = CI_Trim(CI_Str(it.name or ""));
	-- keep the tag parseable: no brackets, #, or | inside the name
	name = string.gsub(name, "[%[%]#|]", "");
	name = CI_Trim(name);
	if name == "" then name = "Item " .. tostring(sdbId); end
	local q = tonumber(it.quality) or 0;
	local base;
	if q > 0 then
		base = "[" .. name .. " (" .. tostring(math.floor(q)) .. ") #" .. tostring(math.floor(sdbId));
	else
		base = "[" .. name .. " #" .. tostring(math.floor(sdbId));
	end
	-- Leave room for surrounding message text inside Firefall's 256-char chat limit.
	local budget = 240 - string.len(base) - 4;
	if budget > 4 and it.attrMods ~= nil then
		local packed = CI_PackAttrMods(it.attrMods, budget);
		if packed ~= nil and packed ~= "" then
			return base .. "|m:" .. packed .. "]";
		end
	end
	-- No modifiers on this copy (e.g. calldowns): share the inspector's stat lines instead.
	if budget > 6 then
		local shared = CI_PackInspectorStats(it, budget - 2);
		if shared ~= nil and shared ~= "" then
			return base .. "|s:" .. shared .. "]";
		end
	end
	return base .. "]";
end

function CI_OnLinkInChat()
	local it = CI.selectedItem;
	if not it then
		CI_SetStatus("No item selected.", CI_COLOR.STATUS_WARN);
		return;
	end
	local link = CI_FormatItemLink(it);
	if link == nil then
		CI_SetStatus("This item cannot be linked in chat.", CI_COLOR.STATUS_WARN);
		return;
	end
	if Component and type(Component.PostMessage) == "function" then
		Component.PostMessage("R5Chat:Main", "OnInsertItemLink", link);
		if type(Component.GenerateEvent) == "function" then
			Component.GenerateEvent("IBCHAT_INSERT_ITEM_LINK", { link = link });
		end
		CI_SetStatus("Linked in chat: " .. CI_Str(it.name or ""), CI_COLOR.STATUS_OK);
	else
		CI_SetStatus("Chat is not available.", CI_COLOR.STATUS_WARN);
	end
end

-- Right-click menu: Favorite / Unfavorite the right-clicked item
function CI_OnCtxFavorite()
	CI_HideCtxMenu();
	CI_HideCurrencies();
	local it = CI.selectedItem;
	if not it then return; end
	local k = CI_FavoriteKey(it);
	if k == nil then return; end
	if type(CI.favorites) ~= "table" then CI.favorites = {}; end
	if CI.favorites[k] then
		CI.favorites[k] = nil;
		CI_SetStatus("Removed from favorites: " .. CI_Str(it.name or ""), CI_COLOR.STATUS_INFO);
	else
		CI.favorites[k] = true;
		CI_SetStatus("Added to favorites: " .. CI_Str(it.name or ""), CI_COLOR.STATUS_OK);
	end
	CI_SaveFavorites();
	CI.scrollRow = 0;
	CI_ApplyFilters();   -- re-sorts so the item jumps to (or leaves) the top
end

function CI_OnCtxLink()
	CI_HideCtxMenu();
	CI_HideCurrencies();
	CI_OnLinkInChat();
end
function CI_HideDestroyConfirm()
	CI.destroyConfirmOpen = false;
	CI.pendingDestroy = nil;
	if CI.w and CI.w.destroyConfirm then
		CI.w.destroyConfirm:Show(false);
	end
end

function CI_HideDestroyPopup()
	CI.popupSeq = (CI.popupSeq or 0) + 1;
	if CI.w and CI.w.destroyPopup then
		CI.w.destroyPopup:Show(false);
	end
end

function CI_ShowDestroyPopup(title, message)
	CI.popupSeq = (CI.popupSeq or 0) + 1;
	local seq = CI.popupSeq;
	if CI.w and CI.w.destroyPopupTitle then
		CI.w.destroyPopupTitle:SetText(tostring(title or "FAILED TO DELETE"));
	end
	if CI.w and CI.w.destroyPopupMsg then
		CI.w.destroyPopupMsg:SetText(tostring(message or "Failed to delete item."));
	end
	if CI.w and CI.w.destroyPopup then
		CI.w.destroyPopup:Show(true);
	end
	if Callback2 and type(Callback2.FireAndForget) == "function" then
		Callback2.FireAndForget(function()
			if CI.popupSeq == seq then
				CI_HideDestroyPopup();
			end
		end, nil, 6.0);
	end
end

function CI_GetClientApiHost(charId)
	local host = nil;
	if System and type(System.GetOperatorSetting) == "function" then
		host = System.GetOperatorSetting("clientapi_host");
	end
	if (not host or host == "") and WebCache and type(WebCache.MakeUrl) == "function" then
		local bagUrl = WebCache.MakeUrl("bag", charId);
		if type(bagUrl) == "string" then
			host = string.match(bagUrl, "^(https?://[^/]+)");
		end
	end
	if type(host) == "string" then
		host = string.gsub(host, "/+$", "");
	end
	return host;
end

function CI_MultiCount()
	local n = 0;
	if type(CI.multiKeys) == "table" then
		for _, v in pairs(CI.multiKeys) do
			if v then n = n + 1; end
		end
	end
	return n;
end

function CI_UpdateMultiUi()
	local mc = CI_MultiCount();
	if CI.w then
		if CI.w.multiBtnLabel then
			if mc > 0 then
				CI.w.multiBtnLabel:SetText("MULTI (" .. tostring(mc) .. ")");
				CI.w.multiBtnLabel:SetTextColor("#FFE89C");
			elseif CI.multiSelectMode then
				CI.w.multiBtnLabel:SetText("MULTI: ON");
				CI.w.multiBtnLabel:SetTextColor("#FFE89C");
			else
				CI.w.multiBtnLabel:SetText("MULTI-SELECT");
				CI.w.multiBtnLabel:SetTextColor("#C4D9EC");
			end
		end
		local active = CI.multiSelectMode or (mc > 0);
		if CI.w.multiBtnBg  then CI.w.multiBtnBg:SetParam("tint", active and "#2D2818" or "#1A2B3C"); end
		if CI.w.multiBtnTop then CI.w.multiBtnTop:SetParam("tint", active and "#E8C86E" or "#567D9E"); end
		if CI.w.multiBtnBot then CI.w.multiBtnBot:SetParam("tint", active and "#E8C86E" or "#567D9E"); end
		if CI.w.btnDestroyLabel then
			if mc > 1 then
				CI.w.btnDestroyLabel:SetText("DESTROY SELECTED (" .. tostring(mc) .. ")");
			else
				CI.w.btnDestroyLabel:SetText("DESTROY ITEM");
			end
		end
	end
end

function CI_OnMultiSelectToggle()
	CI_CloseDropdowns();
	CI.multiSelectMode = not CI.multiSelectMode;
	if not CI.multiSelectMode then
		CI.multiKeys = {};
		CI_SetStatus("Multi-select off.", CI_COLOR.STATUS_INFO);
	else
		CI_SetStatus("Multi-select ON: click items", CI_COLOR.STATUS_INFO);
	end
	CI_UpdateMultiUi();
	CI_Render();
end

local function CI_IsShiftHeld(args)
	if type(args) == "table" and (args.shift == true or args.ctrl == true) then
		return true;
	end
	if System and type(System.IsKeyDown) == "function" then
		if System.IsKeyDown(16) or System.IsKeyDown(160) or System.IsKeyDown(161) then
			return true;
		end
	end
	return false;
end

local function CI_CollectSelectedItems()
	local list = {};
	local mc = CI_MultiCount();
	if mc > 1 then
		local byKey = {};
		for i = 1, #CI.allItems do
			local it = CI.allItems[i];
			if it and it.key then byKey[it.key] = it; end
		end
		for i = 1, #CI.filteredItems do
			local it = CI.filteredItems[i];
			if it and it.key and CI.multiKeys[it.key] then
				list[#list + 1] = it;
				byKey[it.key] = nil;
			end
		end
		for k, v in pairs(CI.multiKeys) do
			if v and byKey[k] then
				list[#list + 1] = byKey[k];
			end
		end
	elseif CI.selectedItem then
		list[1] = CI.selectedItem;
	end
	return list;
end

function CI_OnDestroyClick()
	if CI.destroyBatchRunning then
		CI_SetStatus("Destroy routine is already running...", CI_COLOR.STATUS_WARN);
		return;
	end
	local items = CI_CollectSelectedItems();
	if #items == 0 then
		CI_SetStatus("No item selected.", CI_COLOR.STATUS_WARN);
		return;
	end
	local queue = {};
	for i = 1, #items do
		local it = items[i];
		local itemId = (it.guids and it.guids[1]) or it.itemId;
		local qty = tonumber(it.quantity) or 1;
		if qty < 1 then qty = 1; end
		queue[#queue + 1] = {
			key      = it.key,
			itemId   = itemId,
			name     = tostring(it.name or "this item"),
			quantity = qty,
		};
	end
	CI.pendingDestroy = { items = queue };
	CI.destroyConfirmOpen = true;
	CI_HideDestroyPopup();
	if CI.w and CI.w.destroyConfirmMsg then
		if #queue == 1 then
			local q = queue[1];
			local suffix = (q.quantity > 1) and (" x" .. tostring(q.quantity)) or "";
			CI.w.destroyConfirmMsg:SetText("Destroy " .. q.name .. suffix .. "? This cannot be undone.");
		else
			CI.w.destroyConfirmMsg:SetText("Destroy " .. tostring(#queue) .. " selected items one at a time? This cannot be undone.");
		end
	end
	if CI.w and CI.w.destroyConfirm then
		CI.w.destroyConfirm:Show(true);
	end
end

function CI_OnDestroyCancel()
	CI_HideDestroyConfirm();
	CI_SetStatus("Destroy canceled.", CI_COLOR.STATUS_INFO);
end

function CI_GetDiscardOwnerId()
	if Player and type(Player.GetInfo) == "function" then
		local _, _, _, _, ownerId = Player.GetInfo();
		if ownerId ~= nil and tostring(ownerId) ~= "" and tostring(ownerId) ~= "0" then
			return tostring(ownerId);
		end
	end
	if Player and type(Player.GetCharacterId) == "function" then
		local cid = Player.GetCharacterId();
		if cid ~= nil and tostring(cid) ~= "" then
			return tostring(cid);
		end
	end
	return nil;
end

function CI_ExtractWebError(resp, err)
	if type(resp) == "table" then
		if type(resp.message) == "string" and resp.message ~= "" then return resp.message; end
		if type(resp.error) == "string" and resp.error ~= "" then return resp.error; end
	end
	if type(err) == "table" then
		if type(err.message) == "string" and err.message ~= "" then return err.message; end
		if type(err.code) == "string" and err.code ~= "" then return err.code; end
	elseif type(err) == "string" and err ~= "" then
		return err;
	end
	return "That item could not be destroyed.";
end

function CI_OnDestroyConfirmOk()
	local req = CI.pendingDestroy;
	CI_HideDestroyConfirm();
	local queue = req and req.items or nil;
	if not queue or #queue == 0 then
		CI_ShowDestroyPopup("FAILED TO DELETE", "Failed to delete: No item ID available for this entry.");
		return;
	end
	local ownerId = CI_GetDiscardOwnerId();
	local apiHost = ownerId and CI_GetClientApiHost(ownerId) or nil;
	local ingameHost = (System and type(System.GetOperatorSetting) == "function") and System.GetOperatorSetting("ingame_host") or nil;
	if type(ingameHost) == "string" then
		ingameHost = string.gsub(ingameHost, "/+$", "");
	end
	if not ownerId or (not apiHost and not ingameHost) or not HTTP or type(HTTP.IssueRequest) ~= "function" then
		local msg = "Destroying items is not available on this server.";
		CI_SetStatus("Failed to delete: " .. msg, CI_COLOR.STATUS_ERR);
		CI_ShowDestroyPopup("FAILED TO DELETE", "Failed to delete: " .. msg);
		return;
	end
	local urls = {};
	if apiHost and apiHost ~= "" then
		urls[#urls + 1] = apiHost .. "/preservation/v1/characters/" .. ownerId .. "/inventory-discard";
	end
	if ingameHost and ingameHost ~= "" then
		urls[#urls + 1] = ingameHost .. "/clientapi/preservation/v1/characters/" .. ownerId .. "/inventory-discard";
	end

	local total = #queue;
	local deleted = 0;
	local failed = 0;
	local reasonCounts = {};
	local reasonOrder = {};
	CI.destroyBatchRunning = true;

	local function recordFailure(reason)
		failed = failed + 1;
		local r = tostring(reason or "That item could not be destroyed.");
		if not reasonCounts[r] then
			reasonCounts[r] = 1;
			reasonOrder[#reasonOrder + 1] = r;
		else
			reasonCounts[r] = reasonCounts[r] + 1;
		end
	end

	local function finishBatch()
		CI.destroyBatchRunning = false;
		CI.multiKeys = {};
		CI.multiSelectMode = false;
		if deleted > 0 then
			CI.selectedItem = nil;
			CI.selectedKey = nil;
		end
		CI_UpdateMultiUi();

		if total == 1 then
			if deleted == 1 then
				CI_SetStatus("Destroyed: " .. queue[1].name, CI_COLOR.STATUS_OK);
				CI_RefreshData(true);
			else
				local webMsg = reasonOrder[1] or "That item could not be destroyed.";
				CI_SetStatus("Failed to delete: " .. webMsg, CI_COLOR.STATUS_ERR);
				CI_ShowDestroyPopup("FAILED TO DELETE", "Failed to delete: " .. webMsg);
			end
			return;
		end

		local summary = "Deleted " .. tostring(deleted) .. " of " .. tostring(total) .. " items";
		if failed > 0 then
			summary = summary .. ", " .. tostring(failed) .. " failed.";
			local parts = {};
			for i = 1, math.min(#reasonOrder, 3) do
				local r = reasonOrder[i];
				parts[#parts + 1] = r .. " (" .. tostring(reasonCounts[r]) .. ")";
			end
			if #parts > 0 then
				summary = summary .. " " .. table.concat(parts, " | ");
			end
			CI_SetStatus(summary, (deleted > 0) and CI_COLOR.STATUS_WARN or CI_COLOR.STATUS_ERR);
			CI_ShowDestroyPopup("DESTROY SUMMARY", summary);
		else
			summary = summary .. ".";
			CI_SetStatus(summary, CI_COLOR.STATUS_OK);
			CI_ShowDestroyPopup("DESTROY COMPLETE", summary);
		end
		if deleted > 0 then
			CI_RefreshData(true);
		else
			CI_Render();
		end
	end

	local function processIndex(qIdx)
		if qIdx > total then
			finishBatch();
			return;
		end
		local entry = queue[qIdx];
		if not entry.itemId then
			recordFailure("No item ID available.");
			processIndex(qIdx + 1);
			return;
		end
		if total > 1 then
			CI_SetStatus("Destroying " .. tostring(qIdx) .. " of " .. tostring(total) .. ": " .. entry.name .. "...", CI_COLOR.STATUS_WARN);
		else
			CI_SetStatus("Destroying " .. entry.name .. "...", CI_COLOR.STATUS_WARN);
		end
		local payload = { item_id = entry.itemId, quantity = entry.quantity };
		local function tryUrl(uIdx)
			local url = urls[uIdx];
			HTTP.IssueRequest(url, "POST", payload, function(resp, err)
				if resp and resp.discarded == true then
					deleted = deleted + 1;
					processIndex(qIdx + 1);
					return;
				end
				local webMsg = CI_ExtractWebError(resp, err);
				if uIdx < #urls and string.find(tostring(webMsg), "404", 1, true) ~= nil then
					tryUrl(uIdx + 1);
					return;
				end
				recordFailure(webMsg);
				processIndex(qIdx + 1);
			end);
		end
		tryUrl(1);
	end

	processIndex(1);
end
function CI_OnReadyCalldownClick()
	local it = CI.selectedItem;
	if not it then
		CI_SetStatus("Select a calldown in the CALLDOWNS tab first.", CI_COLOR.STATUS_WARN);
		return;
	end
	if Player and type(Player.SlotTech) == "function" then
		local targetSdb = tonumber(it.sdbId);
		local slotted = false;
		-- Look up live consumable entry first (matches stock Mainframe.lua Web_EquipConsumable)
		if targetSdb and type(Player.GetConsumableItems) == "function" then
			local consumables = Player.GetConsumableItems();
			if type(consumables) == "table" then
				for i = 1, #consumables do
					local c = consumables[i];
					if c and tonumber(c.itemTypeId) == targetSdb then
						Player.SlotTech(c.itemId, c.itemTypeId);
						slotted = true;
						break;
					end
				end
			end
		end
		if not slotted then
			local guid = (it.guids and it.guids[1]) or it.itemId;
			Player.SlotTech(guid, targetSdb or it.sdbId);
		end
		CI_SetStatus("Equipped calldown: " .. it.name, CI_COLOR.STATUS_OK);
		if System and type(System.PlaySound) == "function" then
			System.PlaySound("Play_SFX_UI_ButtonClick");
		end
	end
end

function CI_OnCardClick(card, args, fromRightClick)
	CI_CloseDropdowns();
	if card and card.itemKey then
		local isMulti = CI.multiSelectMode or CI_IsShiftHeld(args);
		if isMulti then
			if type(CI.multiKeys) ~= "table" then CI.multiKeys = {}; end
			if CI_MultiCount() == 0 and CI.selectedKey and CI.selectedKey ~= card.itemKey then
				CI.multiKeys[CI.selectedKey] = true;
			end
			if CI.multiKeys[card.itemKey] then
				CI.multiKeys[card.itemKey] = nil;
			else
				CI.multiKeys[card.itemKey] = true;
			end
		else
			CI.multiKeys = {};
		end
		CI.selectedKey = card.itemKey;
		for i = 1, #CI.filteredItems do
			if CI.filteredItems[i].key == CI.selectedKey then
				CI.selectedItem = CI.filteredItems[i];
				break;
			end
		end
		if CI.tab == "cy" then
			-- FA-163: pop-up rows are not in the normal filtered list.
			for i = 1, #CI.allItems do
				if CI.allItems[i].key == CI.selectedKey then
					CI.selectedItem = CI.allItems[i];
					break;
				end
			end
		end
		CI_UpdateMultiUi();
		CI_Render();

		-- Double-click (same item twice within 0.40s) equips a calldown,
		-- same equippable check and same function as EQUIP CALLDOWN / right-click Equip Calldown.
		-- Right-click also routes through here to select; it never counts as a click for this.
		if not fromRightClick and not isMulti and System and type(System.GetClientTime) == "function" then
			local now = System.GetClientTime();
			local isDouble = false;
			if CI.lastClickKey == card.itemKey and CI.lastClickTime ~= nil and type(System.GetElapsedTime) == "function" then
				local dt = System.GetElapsedTime(CI.lastClickTime);
				if type(dt) == "number" and dt >= 0 and dt <= 0.40 then
					isDouble = true;
				end
			end
			if isDouble then
				-- Reset so a third quick click does not equip again.
				CI.lastClickKey = nil;
				CI.lastClickTime = nil;
				local it = CI.selectedItem;
				if it and it.key == card.itemKey and ((it.canSlotTech == true) or (it.isCalldown == true) or (CI.tab == "calldowns")) then
					CI_OnReadyCalldownClick();
				end
			else
				CI.lastClickKey = card.itemKey;
				CI.lastClickTime = now;
			end
		else
			-- Multi-select click or right-click: break any pending double-click.
			CI.lastClickKey = nil;
			CI.lastClickTime = nil;
		end
	end
end

function CI_OnTabAll()        CI_SelectTab("all"); end
function CI_OnTabEquipment()  CI_SelectTab("equipment"); end
function CI_OnTabMaterials()  CI_SelectTab("materials"); end
function CI_OnTabNanoprints() CI_SelectTab("nanoprints"); end
function CI_OnTabSupplies()   CI_SelectTab("supplies"); end
function CI_OnTabCalldowns()  CI_SelectTab("calldowns"); end

function CI_SelectTab(tabId)
	CI_CloseDropdowns();
	if CI.tab == tabId then return; end
	if tabId == "cy" or CI.tab == "cy" then CI.cyScroll = 0; end
	if tabId == "cy" then
		-- Entering the CY tab starts with the prompt in the right panel.
		CI.cySelKey = nil;
		CI.cySelSide = nil;
		CI.cyPanScroll = 0;
	end
	CI.tab = tabId;
	CI.subtype = "all";
	CI.scrollRow = 0;
	CI_RebuildItems();
end

function CI_OnViewList()    CI_SetView("list"); end
function CI_OnViewIcons()   CI_SetView("icons"); end
function CI_OnViewNames()   CI_SetView("names"); end
function CI_OnViewGrouped() CI_SetView("grouped"); end

function CI_SetView(vm)
	CI_CloseDropdowns();
	if CI.view == vm then return; end
	CI.view = vm;
	CI.scrollRow = 0;
	CI_ApplyFilters();
end

function CI_OnDotAll()       CI_ToggleRarity("all"); end
function CI_OnDotCommon()    CI_ToggleRarity("common"); end
function CI_OnDotUncommon()  CI_ToggleRarity("uncommon"); end
function CI_OnDotRare()      CI_ToggleRarity("rare"); end
function CI_OnDotEpic()      CI_ToggleRarity("epic"); end
function CI_OnDotLegendary() CI_ToggleRarity("legendary"); end

function CI_ToggleRarity(r)
	CI_CloseDropdowns();
	if r == "all" or CI.rarity == r then
		CI.rarity = "all";
	else
		CI.rarity = r;
	end
	CI.scrollRow = 0;
	CI_ApplyFilters();
end

function CI_OnTypeToggle()
	local willOpen = not CI.typeMenuOpen;
	CI_CloseDropdowns();
	if willOpen then
		CI_PopulateTypeMenu();
		CI.typeMenuOpen = true;
		if CI.w.typeMenu then CI.w.typeMenu:Show(true); end
	end
end

function CI_OnSortToggle()
	local willOpen = not CI.sortMenuOpen;
	CI_CloseDropdowns();
	if willOpen then
		CI_PopulateSortMenu();
		CI.sortMenuOpen = true;
		if CI.w.sortMenu then CI.w.sortMenu:Show(true); end
	end
end

function CI_OnSortDirToggle()
	CI_CloseDropdowns();
	CI.sortAsc = not CI.sortAsc;
	CI.scrollRow = 0;
	CI_ApplyFilters();
end

function CI_OnSearchFocus()
	CI_CloseDropdowns();
	if CI.w.searchInput then
		CI.w.searchInput:Show(true);
		if Component and type(Component.SetTextInput) == "function" then
			Component.SetTextInput(CI.w.searchInput);
		end
		CI.w.searchInput:SetFocus();
	end
	if CI.w.searchPlaceholder then
		CI.w.searchPlaceholder:Show(false);
	end
end

function CI_OnSearchTextChange()
	if not CI.w.searchInput then return; end
	CI.search = CI.w.searchInput:GetText() or "";
	CI.scrollRow = 0;
	CI_ApplyFilters();
end

function CI_OnSearchLostFocus()
	if CI.w.searchPlaceholder then
		CI.w.searchPlaceholder:Show(CI.search == "");
	end
end

function CI_OnSearchClear()
	CI.search = "";
	if CI.w.searchInput then
		CI.w.searchInput:SetText("");
	end
	CI.scrollRow = 0;
	CI_ApplyFilters();
end

function CI_OnMouseScroll(args)
	local amt = (args and tonumber(args.amount)) or 0;
	if amt == 0 then return; end
	if CI.tab == "cy" then
		-- FA-163: pixel scrolling of the CY matrix
		local m = CI_CyMaxScroll();
		local nxt = math.max(0, math.min(m, (CI.cyScroll or 0) + amt * CI_CY_L.STEP));
		if nxt ~= CI.cyScroll then
			CI.cyScroll = nxt;
			CI_Render();
		end
		return;
	end
	local maxScroll = math.max(0, CI.totalRows - CI.visibleRows);
	local nextRow = math.max(0, math.min(maxScroll, CI.scrollRow + amt));
	if nextRow ~= CI.scrollRow then
		CI.scrollRow = nextRow;
		CI_Render();
	end
end

function CI_OnScrollSlider()
	if CI.suppressSlider or not CI.w.scroll then return; end
	if CI.tab == "cy" then
		local m = CI_CyMaxScroll();
		if m <= 0 then return; end
		local pct = CI.w.scroll:GetPercent() or 0;
		local nxt = math.max(0, math.min(m, math.floor(pct * m + 0.5)));
		if nxt ~= CI.cyScroll then
			CI.cyScroll = nxt;
			CI_Render();
		end
		return;
	end
	local maxScroll = math.max(0, CI.totalRows - CI.visibleRows);
	if maxScroll <= 0 then return; end
	local pct = CI.w.scroll:GetPercent() or 0;
	local nextRow = math.max(0, math.min(maxScroll, math.floor(pct * maxScroll + 0.5)));
	if nextRow ~= CI.scrollRow then
		CI.scrollRow = nextRow;
		CI_Render();
	end
end

-- ----------------------------------------------------------------------------
-- FA-163: CY MATERIALS TAB (5th left tab, below CALLDOWNS)
--   Fixed matrix of the 16 CY resources, grouped MINERAL (Metal / Composite),
--   GAS (Reactive / Inert) and ORGANIC (Biomaterials / Enzymes). Each resource
--   card shows the top 3 CY stacks for REFINED (left) and RAW (right) plus a
--   total. Clicking a half opens a full-list pop-up over the center grid;
--   clicking a stack in the pop-up shows it in the right-hand inspector.
-- ----------------------------------------------------------------------------
CI_CY_GROUPS = {
	{ cat = "MINERAL", subs = {
		{ sub = "Metal", res = {
			{ key = "aluminum", name = "Aluminum", stat = "Malleability" },
			{ key = "copper",   name = "Copper",   stat = "Conductivity" },
			{ key = "iron",     name = "Iron",     stat = "Toughness" },
		} },
		{ sub = "Composite", res = {
			{ key = "carbon",   name = "Carbon",   stat = "Toughness" },
			{ key = "ceramics", name = "Ceramics", stat = "Thermal Resistance" },
			{ key = "silicate", name = "Silicate", stat = "Density" },
		} },
	} },
	{ cat = "GAS", subs = {
		{ sub = "Reactive", res = {
			{ key = "methine", name = "Methine", stat = "Volatility" },
			{ key = "octine",  name = "Octine",  stat = "Potential Energy" },
		} },
		{ sub = "Inert", res = {
			{ key = "nitrine", name = "Nitrine", stat = "Compressibility" },
			{ key = "radine",  name = "Radine",  stat = "Thermal Resistance" },
		} },
	} },
	{ cat = "ORGANIC", subs = {
		{ sub = "Biomaterials", res = {
			{ key = "biopolymer",   name = "Biopolymer",   stat = "Toughness" },
			{ key = "petrochemical", name = "Petrochemical", stat = "Potential Energy" },
			{ key = "xenografts",   name = "Xenografts",   stat = "Thermal Resistance" },
		} },
		{ sub = "Enzymes", res = {
			{ key = "anabolics", name = "Anabolics", stat = "Potential Energy" },
			{ key = "regenics",  name = "Regenics",  stat = "Resilience" },
			{ key = "toxins",    name = "Toxins",    stat = "Potency" },
		} },
	} },
};

-- Layout (pixels). Grid area is 726 wide; content height 526.
CI_CY_L = {
	CARD_W = 240, CARD_H = 132,
	GAP_X = 3, GAP_Y = 8,
	LEFT = 0,            -- 3 cards (726 wide) fill the 726 grid
	STRIP_W = 726,
	CAT_H = 24, SUB_H = 18,
	VIEW_H = 526,
	STEP = 44,           -- mouse-wheel step on the matrix
	PAN_ROWS = 16, PAN_ROW_H = 24, PAN_ROW_W = 270,
};

-- Resource lookup: key -> { def, cat, sub }
CI_CY_RES = {};
CI_CY_NAME_TO_KEY = {};
for _, g in ipairs(CI_CY_GROUPS) do
	for _, sb in ipairs(g.subs) do
		for _, d in ipairs(sb.res) do
			CI_CY_RES[d.key] = { def = d, cat = g.cat, sub = sb.sub };
			CI_CY_NAME_TO_KEY[d.key] = d.key;
		end
	end
end
-- Minor singular / plural variants
CI_CY_NAME_TO_KEY["ceramic"] = "ceramics";
CI_CY_NAME_TO_KEY["silicates"] = "silicate";
CI_CY_NAME_TO_KEY["xenograft"] = "xenografts";
CI_CY_NAME_TO_KEY["anabolic"] = "anabolics";
CI_CY_NAME_TO_KEY["regenic"] = "regenics";
CI_CY_NAME_TO_KEY["toxin"] = "toxins";
CI_CY_NAME_TO_KEY["petrochemicals"] = "petrochemical";
CI_CY_NAME_TO_KEY["biopolymers"] = "biopolymer";

-- Work out which resource an item is, and whether it is raw.
-- Returns key, isRaw (or nil if the item is not one of the 16 CY resources).
function CI_CyClassifyName(name)
	local s = CI_Lower(name);
	s = string.gsub(s, "%^%w+", "");
	-- Drop a trailing CY tag such as "[756]" or "(756)".
	s = string.gsub(s, "%s*%[%d+%]%s*$", "");
	s = string.gsub(s, "%s*%(%d+%)%s*$", "");
	s = CI_Trim(s);
	local isRaw = CI_NameHasRawWord(s);
	if isRaw then
		-- Remove the whole word "raw" wherever it is.
		s = " " .. s .. " ";
		s = string.gsub(s, "([^%a])raw([^%a])", "%1%2");
		s = CI_Trim(s);
	end
	s = string.gsub(s, "%s+", " ");
	local key = CI_CY_NAME_TO_KEY[s];
	if key == nil then return nil, isRaw; end
	return key, isRaw;
end

function CI_CyCompareStacks(a, b)
	local aq = tonumber(a.quality) or 0;
	local bq = tonumber(b.quality) or 0;
	if aq ~= bq then return aq > bq; end
	local an = tonumber(a.quantity) or 0;
	local bn = tonumber(b.quantity) or 0;
	if an ~= bn then return an > bn; end
	return (a.slotOrder or 0) < (b.slotOrder or 0);
end

-- Build per-resource refined/raw lists from all items. Also sets the CY tab count.
function CI_CyBuildData()
	local data = {};
	for k in pairs(CI_CY_RES) do
		data[k] = {
			refined = {}, raw = {},
			refinedTotal = 0, rawTotal = 0,
		};
	end
	local count = 0;
	for i = 1, #CI.allItems do
		local it = CI.allItems[i];
		if (tonumber(it.quality) or 0) > 0 then
			local key, isRaw = CI_CyClassifyName(it.name);
			if key ~= nil then
				local d = data[key];
				local qty = tonumber(it.quantity) or 0;
				if isRaw then
					d.raw[#d.raw + 1] = it;
					d.rawTotal = d.rawTotal + qty;
				else
					d.refined[#d.refined + 1] = it;
					d.refinedTotal = d.refinedTotal + qty;
				end
				count = count + 1;
			end
		end
	end
	for k, d in pairs(data) do
		table.sort(d.refined, CI_CyCompareStacks);
		table.sort(d.raw, CI_CyCompareStacks);
	end
	CI.cyData = data;
	if type(CI.tabCounts) ~= "table" then CI.tabCounts = {}; end
	CI.tabCounts.cy = count;
end

-- Does a resource card match the current search text?
function CI_CyMatchesSearch(key)
	local q = CI_Lower(CI_Trim(CI.search));
	if q == "" then return true; end
	local info = CI_CY_RES[key];
	if not info then return false; end
	local blob = CI_Lower(info.def.name .. " raw " .. info.def.name .. " " .. info.def.stat .. " " .. info.sub .. " " .. info.cat);
	return string.find(blob, q, 1, true) ~= nil;
end

-- Lay out category strips, subcategory strips and cards once (fixed positions).
-- Record the category / subcategory / card structure (widgets are created once;
-- their positions are recomputed by CI_CyArrangeLayout, which also handles search).
function CI_CyBuildLayout()
	local layout = { cats = {}, subs = {}, cards = {}, height = 0 };
	for _, g in ipairs(CI_CY_GROUPS) do
		layout.cats[#layout.cats + 1] = { label = g.cat, y = 0, show = true };
		local ci = #layout.cats;
		for _, sb in ipairs(g.subs) do
			layout.subs[#layout.subs + 1] = { label = string.upper(sb.sub), cat = ci, y = 0, show = true };
			local si = #layout.subs;
			for _, rd in ipairs(sb.res) do
				layout.cards[#layout.cards + 1] = { key = rd.key, sub = si, x = 0, y = 0, show = true };
			end
		end
	end
	CI.cyLayout = layout;
	CI_CyArrangeLayout();
end

-- Place strips and cards top to bottom, skipping anything the search hides.
-- Matching cards are packed left to right within their subcategory row.
function CI_CyArrangeLayout()
	local L = CI_CY_L;
	local lay = CI.cyLayout;
	if not lay then return; end
	local y = 4;
	local shownCats = 0;
	for ci = 1, #lay.cats do
		local catHas = false;
		for si = 1, #lay.subs do
			if lay.subs[si].cat == ci then
				for k = 1, #lay.cards do
					if lay.cards[k].sub == si and CI_CyMatchesSearch(lay.cards[k].key) then catHas = true; end
				end
			end
		end
		lay.cats[ci].show = catHas;
		if catHas then
			if shownCats > 0 then y = y + 6; end
			shownCats = shownCats + 1;
			lay.cats[ci].y = y;
			y = y + L.CAT_H + 4;
		end
		for si = 1, #lay.subs do
			if lay.subs[si].cat == ci then
				local col = 0;
				for k = 1, #lay.cards do
					local c = lay.cards[k];
					if c.sub == si then
						c.show = CI_CyMatchesSearch(c.key);
						if c.show then
							c.x = L.LEFT + col * (L.CARD_W + L.GAP_X);
							c.y = y;
							col = col + 1;
						end
					end
				end
				lay.subs[si].show = (col > 0);
				if col > 0 then
					-- y is the subcategory strip position; cards go below it
					lay.subs[si].y = y;
					y = y + L.SUB_H + 4;
					for k = 1, #lay.cards do
						if lay.cards[k].sub == si and lay.cards[k].show then
							lay.cards[k].y = y;
						end
					end
					y = y + L.CARD_H + L.GAP_Y;
				end
			end
		end
	end
	lay.height = y + 2;
end

function CI_CyMaxScroll()
	if not CI.cyLayout then return 0; end
	return math.max(0, CI.cyLayout.height - CI_CY_L.VIEW_H);
end

function CI_CyClampScroll()
	local m = CI_CyMaxScroll();
	CI.cyScroll = tonumber(CI.cyScroll) or 0;
	if CI.cyScroll > m then CI.cyScroll = m; end
	if CI.cyScroll < 0 then CI.cyScroll = 0; end
end

-- Show / hide the CY matrix and the normal grids; hide toolbar controls that
-- do not apply to the fixed matrix (Search stays and filters the cards).
function CI_CyApplyTabMode()
	local w = CI.w;
	local cy = (CI.tab == "cy");
	if w.gridCy then w.gridCy:Show(cy); end
	if cy then
		if w.gridNames then w.gridNames:Show(false); end
		if w.gridIcons then w.gridIcons:Show(false); end
		if w.gridList then w.gridList:Show(false); end
		if w.emptyLabel then w.emptyLabel:Show(false); end
		-- CY tab: hide the single-item inspector and all three action buttons.
		if w.inspCard then w.inspCard:Show(false); end
		if w.btnReadyCalldown then w.btnReadyCalldown:Show(false); end
		if w.btnLinkChat then w.btnLinkChat:Show(false); end
		if w.btnDestroy then w.btnDestroy:Show(false); end
	else
		-- Other tabs: bring the normal inspector card back (buttons are set by CI_RenderInspector).
		if w.inspCard then w.inspCard:Show(true); end
	end
	if w.cyPanel then w.cyPanel:Show(cy); end
	CI_CyUpdateActiveHalf();
	if w.tbType then w.tbType:Show(not cy); end
	if w.tbSort then w.tbSort:Show(not cy); end
	if w.tbSortDir then w.tbSortDir:Show(not cy); end
	if w.tbDots then w.tbDots:Show(not cy); end
	if w.tbViews then w.tbViews:Show(not cy); end
	if cy then
		CI.typeMenuOpen = false;
		CI.sortMenuOpen = false;
		if w.typeMenu then w.typeMenu:Show(false); end
		if w.sortMenu then w.sortMenu:Show(false); end
	end
end

function CI_CyFillHalf(card, side, list, total)
	local rows;
	if side == "raw" then
		rows = { card.raw1, card.raw2, card.raw3 };
	else
		rows = { card.ref1, card.ref2, card.ref3 };
	end
	for r = 1, 3 do
		local t = rows[r];
		local it = list[r];
		if t then
			if it then
				t:SetText("Q" .. tostring(math.floor(tonumber(it.quality) or 0)) .. " - " .. CI_FormatNumber(it.quantity));
				t:SetTextColor(it.rarityColor or "#D8E0E8");
			elseif #list == 0 and r == 1 then
				t:SetText("None");
				t:SetTextColor("#5F7386");
			else
				t:SetText("-");
				t:SetTextColor("#3E5060");
			end
		end
	end
	local totW = (side == "raw") and card.totRaw or card.totRef;
	if totW then
		totW:SetText("Total: " .. CI_FormatNumber(total or 0));
	end
end

-- Icon source for a resource: highest-CY refined stack, else highest-CY raw stack.
function CI_CyIconItem(key)
	local d = CI.cyData and CI.cyData[key];
	if not d then return nil; end
	if d.refined[1] then return d.refined[1]; end
	return d.raw[1];
end

-- FA-168 Draft B: category accent colors (MINERAL blue, GAS amber, ORGANIC green).
CI_CY_CAT_COLOR = {
	MINERAL = "#5EB8E6",
	GAS     = "#E4AE56",
	ORGANIC = "#69C586",
};
CI_CY_PAN_NEUTRAL = "#5B758E";

function CI_CyCatColor(cat)
	return CI_CY_CAT_COLOR[cat or ""] or CI_CY_PAN_NEUTRAL;
end

-- Tint one CY category header strip (left bar, bottom hairline, wash, wedge, label).
function CI_CyTintCatStrip(strip, label)
	if not strip then return; end
	local col = CI_CyCatColor(label);
	local accent = strip:GetChild("accent");
	if accent then accent:SetParam("tint", col); end
	local line = strip:GetChild("accentLine");
	if line then line:SetParam("tint", col); end
	local wash = strip:GetChild("wash");
	if wash then wash:SetParam("tint", col); end
	local wedge = strip:GetChild("wedge");
	if wedge then wedge:SetParam("tint", col); end
	local t = strip:GetChild("label");
	if t then t:SetTextColor(col); end
end

-- Tint one CY resource card's chamfered accents to its category color.
function CI_CyTintCard(cw)
	if not cw or not cw.accent then return; end
	local info = CI_CY_RES[cw.key or ""];
	cw.accent:SetParam("tint", CI_CyCatColor(info and info.cat));
end

-- Right CY panel border: selected resource's category color, neutral before any click.
function CI_CyPanelAccentColor()
	local info = CI.cySelKey and CI_CY_RES[CI.cySelKey] or nil;
	if not info then return CI_CY_PAN_NEUTRAL; end
	return CI_CyCatColor(info.cat);
end

function CI_CyRenderMatrix()
	local w = CI.w;
	if not w.cyContent or not CI.cyLayout then return; end
	if not CI.cyData then CI_CyBuildData(); end
	-- Re-pack when the search text changes, and jump back to the top.
	local q = CI_Lower(CI_Trim(CI.search));
	if CI.cyLayoutSearch ~= q then
		CI.cyLayoutSearch = q;
		CI.cyScroll = 0;
	end
	CI_CyArrangeLayout();
	CI_CyClampScroll();
	local lay = CI.cyLayout;
	local L = CI_CY_L;
	w.cyContent:SetDims("left:0; width:726; top:" .. tostring(-math.floor(CI.cyScroll)) .. "; height:" .. tostring(lay.height));

	local shown = 0;
	for i = 1, #lay.cards do
		local c = lay.cards[i];
		local cw = w.cyCards[i];
		if cw then
			local vis = CI_CyMatchesSearch(c.key);
			cw.root:Show(vis);
			if vis then
				shown = shown + 1;
				local d = CI.cyData[c.key];
				CI_CyFillHalf(cw, "refined", d.refined, d.refinedTotal);
				CI_CyFillHalf(cw, "raw", d.raw, d.rawTotal);
				CI_SetSlotIcon(cw.iconSlot, CI_CyIconItem(c.key));
				CI_CyTintCard(cw);
			end
		end
	end
	-- Position cards (packed) and place the name beside the material icon.
	for i = 1, #lay.cards do
		local c = lay.cards[i];
		local cw = w.cyCards[i];
		if cw and c.show then
			cw.root:SetDims("left:" .. tostring(c.x) .. "; top:" .. tostring(c.y) .. "; width:" .. tostring(L.CARD_W) .. "; height:" .. tostring(L.CARD_H));
			local iconItem = CI_CyIconItem(c.key);
			local hasIcon = iconItem ~= nil and (((iconItem.webIcon or "") ~= "") or iconItem.webIconId ~= nil);
			if cw.title then
				if hasIcon then
					cw.title:SetDims("left:38; width:100; top:2; height:28");
				else
					cw.title:SetDims("left:8; width:110; top:2; height:28");
				end
			end
		end
	end
	for i = 1, #w.cyCats do
		w.cyCats[i]:Show(lay.cats[i].show);
		w.cyCats[i]:SetDims("left:" .. tostring(L.LEFT) .. "; top:" .. tostring(lay.cats[i].y) .. "; width:" .. tostring(L.STRIP_W) .. "; height:" .. tostring(L.CAT_H));
	end
	for i = 1, #w.cySubs do
		w.cySubs[i]:Show(lay.subs[i].show);
		w.cySubs[i]:SetDims("left:" .. tostring(L.LEFT) .. "; top:" .. tostring(lay.subs[i].y) .. "; width:" .. tostring(L.STRIP_W) .. "; height:" .. tostring(L.SUB_H));
	end
	if w.cyEmpty then
		w.cyEmpty:Show(shown == 0);
		if shown == 0 then
			w.cyEmpty:SetText("No CY resources match your search.");
		end
	end
	if w.countLabel then
		w.countLabel:SetText(tostring(CI.tabCounts.cy or 0) .. " CY stacks  |  " .. CI.sourceLabel);
	end
end

function CI_CyRenderScrollbar()
	local sl = CI.w.scroll;
	if not sl then return; end
	local m = CI_CyMaxScroll();
	if m <= 0 then
		sl:SetParam("thumbsize", 1.0);
		CI.suppressSlider = true;
		sl:SetPercent(0);
		CI.suppressSlider = false;
	else
		local h = CI.cyLayout.height;
		local thumb = math.max(0.08, math.min(0.95, CI_CY_L.VIEW_H / h));
		sl:SetParam("thumbsize", thumb);
		CI.suppressSlider = true;
		sl:SetPercent(CI.cyScroll / m);
		CI.suppressSlider = false;
	end
end

-- Keep the inspector selection valid on the CY tab without jumping to some
-- unrelated first item of the normal filtered list.
function CI_CyKeepSelection()
	if CI.selectedKey then
		for i = 1, #CI.allItems do
			if CI.allItems[i].key == CI.selectedKey then
				CI.selectedItem = CI.allItems[i];
				return;
			end
		end
	end
	CI.selectedKey = nil;
	CI.selectedItem = nil;
end

-- ------------------------------------------------ right-hand CY panel ----
-- FA-163 (updated): clicking a card half shows that resource's REFINED or RAW
-- stacks in a custom right-hand panel instead of a floating pop-up. The panel
-- is view-only: no EQUIP CALLDOWN / LINK IN CHAT / DESTROY ITEM buttons.

-- The list for the currently selected resource + side.
function CI_CyPanelList()
	if not CI.cyData then CI_CyBuildData(); end
	local d = CI.cyData[CI.cySelKey or ""];
	if not d then return {}, 0; end
	if CI.cySelSide == "raw" then return d.raw, d.rawTotal; end
	return d.refined, d.refinedTotal;
end

-- Highlight the clicked card half on the grid.
function CI_CyUpdateActiveHalf()
	if not CI.w.cyCards then return; end
	for i = 1, #CI.w.cyCards do
		local cw = CI.w.cyCards[i];
		local active = (CI.tab == "cy") and (cw.key == CI.cySelKey);
		if cw.actRef then cw.actRef:Show(active and CI.cySelSide == "refined"); end
		if cw.actRaw then cw.actRaw:Show(active and CI.cySelSide == "raw"); end
	end
end

function CI_CyRenderPanel()
	local w = CI.w;
	if not w.cyPanel then return; end
	if CI.tab ~= "cy" then
		w.cyPanel:Show(false);
		return;
	end
	local info = CI.cySelKey and CI_CY_RES[CI.cySelKey] or nil;
	local hasSel = (info ~= nil);
	local side = (CI.cySelSide == "raw") and "raw" or "refined";
	if w.cyPanAccent then w.cyPanAccent:SetParam("tint", CI_CyPanelAccentColor()); end

	-- Header / summary / columns only after a half has been clicked.
	if w.cyPanTitle then w.cyPanTitle:Show(hasSel); end
	if w.cyPanSub then w.cyPanSub:Show(hasSel); end
	if w.cyPanSummary then w.cyPanSummary:Show(hasSel); end
	if w.cyPanColCy then w.cyPanColCy:Show(hasSel); end
	if w.cyPanColName then w.cyPanColName:Show(hasSel); end
	if w.cyPanColQty then w.cyPanColQty:Show(hasSel); end
	if not hasSel then CI_SetSlotIcon(w.cyPanIconSlot, nil); end
	if w.cyPanPrompt then
		w.cyPanPrompt:Show(not hasSel);
		if not hasSel then
			w.cyPanPrompt:SetText("Click Refined or Raw on any resource card to see all stacks.");
		end
	end

	local list, total = {}, 0;
	if hasSel then
		list, total = CI_CyPanelList();
		if w.cyPanTitle then w.cyPanTitle:SetText(info.def.name .. " - " .. string.upper(side)); end
		CI_SetSlotIcon(w.cyPanIconSlot, CI_CyIconItem(CI.cySelKey));
		if w.cyPanSub then w.cyPanSub:SetText(info.cat .. " / " .. info.sub .. " / " .. info.def.stat); end
		if w.cyPanSummary then
			local word = (#list == 1) and " stack" or " stacks";
			w.cyPanSummary:SetText("Grand Total: " .. CI_FormatNumber(total) .. "  |  " .. tostring(#list) .. word);
		end
	end

	local vis = CI_CY_L.PAN_ROWS;
	local maxScroll = math.max(0, #list - vis);
	CI.cyPanScroll = tonumber(CI.cyPanScroll) or 0;
	if CI.cyPanScroll > maxScroll then CI.cyPanScroll = maxScroll; end
	if CI.cyPanScroll < 0 then CI.cyPanScroll = 0; end

	for i = 1, vis do
		local rw = w.cyPanRows and w.cyPanRows[i];
		local it = list[CI.cyPanScroll + i];
		if rw then
			if it then
				rw.root:Show(true);
				rw.bg:SetParam("tint", (i % 2 == 0) and CI_COLOR.ROW_EVEN_BG or CI_COLOR.ROW_ODD_BG);
				rw.rarityBar:SetParam("tint", it.rarityColor);
				rw.cy:SetText("Q" .. tostring(math.floor(tonumber(it.quality) or 0)));
				rw.cy:SetTextColor(it.rarityColor);
				rw.name:SetText(it.name);
				rw.name:SetTextColor(it.rarityColor);
				rw.qty:SetText(CI_FormatNumber(it.quantity));
				CI_ShowFavStar(rw.favStar, it);
			else
				rw.root:Show(false);
			end
		end
	end
	if w.cyPanEmpty then
		w.cyPanEmpty:Show(hasSel and #list == 0);
		if hasSel and #list == 0 then
			w.cyPanEmpty:SetText("No " .. ((side == "raw") and "Raw " or "Refined ") .. info.def.name .. " stacks.");
		end
	end
	if w.cyPanScroll then
		w.cyPanScroll:Show(hasSel and maxScroll > 0);
		CI.cyPanSuppressSlider = true;
		if maxScroll <= 0 then
			w.cyPanScroll:SetParam("thumbsize", 1.0);
			w.cyPanScroll:SetPercent(0);
		else
			w.cyPanScroll:SetParam("thumbsize", math.max(0.08, math.min(0.95, vis / #list)));
			w.cyPanScroll:SetPercent(CI.cyPanScroll / maxScroll);
		end
		CI.cyPanSuppressSlider = false;
	end
	w.cyPanel:Show(true);
end

-- Clicking a card half selects that resource + side for the right panel.
function CI_CySelectHalf(key, side)
	if CI_CY_RES[key] == nil then return; end
	CI_CloseDropdowns();
	CI.cySelKey = key;
	CI.cySelSide = (side == "raw") and "raw" or "refined";
	CI.cyPanScroll = 0;
	CI_Render();
end

-- Read "<key>|<side>" from the FocusBox tag (never key tables by widget).
function CI_CyTagParts(args)
	if not args or not args.widget or args.widget.GetTag == nil then return nil, nil; end
	local tag = tostring(args.widget:GetTag() or "");
	local key, side = string.match(tag, "^([%a]+)|(%a+)$");
	return key, side;
end

function CI_CyOnHalfClick(args)
	local key, side = CI_CyTagParts(args);
	if key then CI_CySelectHalf(key, side); end
end

function CI_CyHover(args, on)
	local key, side = CI_CyTagParts(args);
	if not key or not CI.w.cyCards then return; end
	for i = 1, #CI.w.cyCards do
		local cw = CI.w.cyCards[i];
		if cw.key == key then
			local h = (side == "raw") and cw.hoverRaw or cw.hoverRef;
			if h then h:Show(on); end
			return;
		end
	end
end

function CI_CyOnHalfEnter(args) CI_CyHover(args, true); end
function CI_CyOnHalfLeave(args) CI_CyHover(args, false); end

-- Wheel over the right panel scrolls only the right list.
function CI_CyOnPanelScroll(args)
	if CI.tab ~= "cy" or not CI.cySelKey then return; end
	local amt = (args and tonumber(args.amount)) or 0;
	if amt == 0 then return; end
	local list = CI_CyPanelList();
	local maxScroll = math.max(0, #list - CI_CY_L.PAN_ROWS);
	local nxt = math.max(0, math.min(maxScroll, (CI.cyPanScroll or 0) + amt));
	if nxt ~= CI.cyPanScroll then
		CI.cyPanScroll = nxt;
		CI_CyRenderPanel();
	end
end

function CI_CyOnPanelSlider()
	if CI.cyPanSuppressSlider or not CI.w.cyPanScroll or CI.tab ~= "cy" or not CI.cySelKey then return; end
	local list = CI_CyPanelList();
	local maxScroll = math.max(0, #list - CI_CY_L.PAN_ROWS);
	if maxScroll <= 0 then return; end
	local pct = CI.w.cyPanScroll:GetPercent() or 0;
	local nxt = math.max(0, math.min(maxScroll, math.floor(pct * maxScroll + 0.5)));
	if nxt ~= CI.cyPanScroll then
		CI.cyPanScroll = nxt;
		CI_CyRenderPanel();
	end
end

function CI_OnTabCy() CI_SelectTab("cy"); end

-- Create the CY matrix widgets and bind the pop-up widgets (called once at load).
function CI_CyInitWidgets()
	local w = CI.w;
	w.gridCy     = Component.GetWidget("CIGridCy");
	w.cyContent  = Component.GetWidget("CICyContent");
	w.cyEmpty    = Component.GetWidget("CICyEmptyLabel");
	w.tbType     = Component.GetWidget("CITbType");
	w.tbSort     = Component.GetWidget("CITbSort");
	w.tbSortDir  = Component.GetWidget("CITbSortDir");
	w.tbDots     = Component.GetWidget("CITbDots");
	w.tbViews    = Component.GetWidget("CITbViews");
	w.cyCards = {};
	w.cyCats = {};
	w.cySubs = {};
	if not w.cyContent then return; end

	CI_CyBuildLayout();
	local lay = CI.cyLayout;
	local L = CI_CY_L;
	for i = 1, #lay.cats do
		local s = Component.CreateWidget("CI_CyCatStrip", w.cyContent);
		s:SetDims("left:" .. tostring(L.LEFT) .. "; top:" .. tostring(lay.cats[i].y) .. "; width:" .. tostring(L.STRIP_W) .. "; height:" .. tostring(L.CAT_H));
		local t = s:GetChild("label");
		if t then t:SetText(lay.cats[i].label); end
		CI_CyTintCatStrip(s, lay.cats[i].label);
		w.cyCats[i] = s;
	end
	for i = 1, #lay.subs do
		local s = Component.CreateWidget("CI_CySubStrip", w.cyContent);
		s:SetDims("left:" .. tostring(L.LEFT) .. "; top:" .. tostring(lay.subs[i].y) .. "; width:" .. tostring(L.STRIP_W) .. "; height:" .. tostring(L.SUB_H));
		local t = s:GetChild("label");
		if t then t:SetText(lay.subs[i].label); end
		w.cySubs[i] = s;
	end
	for i = 1, #lay.cards do
		local c = lay.cards[i];
		local def = CI_CY_RES[c.key].def;
		local card = Component.CreateWidget("CI_CyCard", w.cyContent);
		card:SetDims("left:" .. tostring(c.x) .. "; top:" .. tostring(c.y) .. "; width:" .. tostring(L.CARD_W) .. "; height:" .. tostring(L.CARD_H));
		local cw = { root = card, key = c.key };
		local names = { "bg", "border", "title", "stat", "lblRef", "lblRaw", "ref1", "ref2", "ref3", "raw1", "raw2", "raw3", "totRef", "totRaw", "hoverRef", "hoverRaw", "actRef", "actRaw" };
		cw.iconSlot = { webIcon = card:GetChild("webIcon"), icon = card:GetChild("icon") };
		cw.accent = card:GetChild("accent");
		CI_CyTintCard(cw);
		for n = 1, #names do cw[names[n]] = card:GetChild(names[n]); end
		if cw.title then cw.title:SetText(def.name); end
		if cw.stat then cw.stat:SetText(def.stat); end
		if cw.lblRef then cw.lblRef:SetText("REFINED"); end
		if cw.lblRaw then cw.lblRaw:SetText("RAW"); end
		local fr = card:GetChild("focusRef");
		local fw = card:GetChild("focusRaw");
		if fr then fr:SetTag(c.key .. "|refined"); end
		if fw then fw:SetTag(c.key .. "|raw"); end
		w.cyCards[i] = cw;
	end

	-- Right-hand CY panel (replaces the old floating pop-up)
	w.cyPanel      = Component.GetWidget("CICyPanel");
	w.cyPanList    = Component.GetWidget("CICyPanList");
	w.cyPanTitle   = Component.GetWidget("CICyPanTitle");
	w.cyPanSub     = Component.GetWidget("CICyPanSub");
	w.cyPanSummary = Component.GetWidget("CICyPanSummary");
	w.cyPanColCy   = Component.GetWidget("CICyPanColCy");
	w.cyPanColName = Component.GetWidget("CICyPanColName");
	w.cyPanColQty  = Component.GetWidget("CICyPanColQty");
	w.cyPanEmpty   = Component.GetWidget("CICyPanEmpty");
	w.cyPanPrompt  = Component.GetWidget("CICyPanPrompt");
	w.cyPanScroll  = Component.GetWidget("CICyPanScroll");
	w.cyPanAccent  = Component.GetWidget("CICyPanAccent");
	w.cyPanIconSlot = {
		webIcon = Component.GetWidget("CICyPanWebIcon"),
		icon    = Component.GetWidget("CICyPanIcon"),
	};
	local statics = {
		{ "CICyPanColCy", "CY" },
		{ "CICyPanColName", "NAME" },
		{ "CICyPanColQty", "QTY" },
		{ "CITabTitle_cy", "CY" },
		{ "CITabSub_cy", "RAW & REF" },
		{ "CITabCount_cy", "0" },
	};
	for i = 1, #statics do
		local sw = Component.GetWidget(statics[i][1]);
		if sw ~= nil and sw.SetText ~= nil then sw:SetText(statics[i][2]); end
	end
	w.cyPanRows = {};
	if w.cyPanList then
		for i = 1, L.PAN_ROWS do
			local rw = Component.CreateWidget("CI_CyListRow", w.cyPanList);
			rw:SetDims("left:0; top:" .. tostring((i - 1) * L.PAN_ROW_H) .. "; width:" .. tostring(L.PAN_ROW_W) .. "; height:" .. tostring(L.PAN_ROW_H - 1));
			w.cyPanRows[i] = {
				root = rw,
				bg = rw:GetChild("bg"),
				rarityBar = rw:GetChild("rarityBar"),
				favStar = rw:GetChild("favStar"),
				cy = rw:GetChild("cy"),
				name = rw:GetChild("name"),
				qty = rw:GetChild("qty"),
			};
			rw:Show(false);
		end
	end
	-- Firefall only clips with the "clip-children" style or SetClipChildren;
	-- make sure the scroll areas clip even if the XML style is ignored.
	if w.gridCy and w.gridCy.SetClipChildren ~= nil then w.gridCy:SetClipChildren(true); end
	if w.cyPanel and w.cyPanel.SetClipChildren ~= nil then w.cyPanel:SetClipChildren(true); end
	if w.cyPanList and w.cyPanList.SetClipChildren ~= nil then w.cyPanList:SetClipChildren(true); end
	if w.cyPanel then w.cyPanel:Show(false); end
	if w.gridCy then w.gridCy:Show(false); end
end
