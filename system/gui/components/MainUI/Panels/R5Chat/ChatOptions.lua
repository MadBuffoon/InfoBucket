
-- ------------------------------------------
-- ChatOptions
--   by: Brian Blose
-- ------------------------------------------




























































require "lib/lib_InterfaceOptions"

-- ------------------------------------------
-- CONSTANTS
-- ------------------------------------------
local c_ChannelsTab = {Component.LookupText("CHAT_CHANNEL_SUBTAB")}
local c_SoundLabel = Component.LookupText("CHAT_PLAY_SOUND")

local c_ChatSoundOptions = {
	"Play_SFX_UI_WhisperTickle",
	"Play_SFX_UI_GeneralAnnouncement",
	"Play_UI_Login_Click",
	"Play_SFX_UI_Loot_Abilities",
	"Play_SFX_UI_AbilitySelect03_v4",
}

local c_ChannelOrder = {
	"say",
	"yell",
	"zone",
	"squad",
	"team",
	"army",



	"whisper",
	"reply",
	"lobby",
	"broadcast",
	"system",
	"radio",
	"award",
	"xp",
	"loot",
	"loot_others",
	"combat",
	"twitch",




}

-- ------------------------------------------
-- DEFAULT SETTINGS
-- ------------------------------------------
IO_Settings = {
	Channels = {
		-- [External Channels]
		say				= {Aliases=true,	LogSelf=nil,	LogOthers=nil,		ChatBubble=true,	Sound=false},
		yell			= {Aliases=true,	LogSelf=nil,	LogOthers=nil,		ChatBubble=true,	Sound=false},
		zone			= {Aliases=true,	LogSelf=false,	LogOthers=false,	ChatBubble=true,	Sound=false},
		squad			= {Aliases=true,	LogSelf=false,	LogOthers=true,		ChatBubble=true,	Sound=false},
		team			= {Aliases=true,	LogSelf=true,	LogOthers=false,	ChatBubble=true,	Sound=false},
		army			= {Aliases=true,	LogSelf=true,	LogOthers=true,		ChatBubble=true,	Sound=false},



		whisper			= {Aliases=true,	LogSelf=nil,	LogOthers=nil,		ChatBubble=true,	Sound="Play_SFX_UI_WhisperTickle"},
		broadcast		= {Aliases=nil,		LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound="Play_SFX_UI_GeneralAnnouncement"},
		twitch			= {Aliases=true,	LogSelf=true,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
		lobby			= {Aliases=true,	LogSelf=true,	LogOthers=true,		ChatBubble=true,	Sound=false},



		-- [Internal Channels] 



		reply			= {Aliases=true,	LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
		loot_others		= {Aliases=nil,		LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
		loot			= {Aliases=nil,		LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
		xp				= {Aliases=nil,		LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
		radio			= {Aliases=nil,		LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
		combat			= {Aliases=nil,		LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
		system			= {Aliases=nil,		LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
		award			= {Aliases=nil,		LogSelf=nil,	LogOthers=nil,		ChatBubble=nil,		Sound=false},
	},
	General = {
		DefaultAfkMessage = Component.LookupText("AFK_DEFAULT_MESSAGE"),
	},
}

local ChannelColorLookup = function(key)
	local color = Component.LookupColor(key)
	if color then
		return color.rgb
	else
		warn("Unable to find a color for "..key)
		return "FF0000"
	end
end

for k,tbl in pairs(IO_Settings.Channels) do
	tbl.Color = ChannelColorLookup(k)
	tbl.Title = Component.LookupText("CHAT_"..k.."_TITLE")
	tbl.Name = Component.LookupText("CHAT_"..k.."_NAME")
	if tbl.Aliases then
		tbl.Aliases = Component.LookupText("CHAT_"..k.."_SLASH")
	end
end

-- ------------------------------------------
-- VARIABLES
-- ------------------------------------------
local g_Loaded = false

-- ------------------------------------------
-- INTERFACE OPTIONS
-- ------------------------------------------
InterfaceOptions.NotifyOnLoaded(true)
InterfaceOptions.SaveVersion(1.4)
-- The base game chat window options (timestamp, font, number of lines, frame
-- width, fadeout timer, background opacity) are gone: InfoBucket Chat has its
-- own settings, added by InfobucketChat.lua on this same Chat page.
for _, channel in ipairs(c_ChannelOrder) do
	local values = IO_Settings.Channels[channel]
	local found = false
	if values then
		local StartGroup = function(found)
			if not found then
				local tbl = {label=values.Title, subtab=c_ChannelsTab}
				


				InterfaceOptions.StartGroup(tbl)
				found = true
			end
			return found
		end
		if values.Color ~= nil then
			found = StartGroup(found)
			InterfaceOptions.AddColorPicker({id="Channels|"..channel.."|Color", label_key="CHAT_CHANNEL_COLOR", subtab=c_ChannelsTab, default={tint=values.Color}})
		end
		if values.Sound ~= nil then
			found = StartGroup(found)
			local id = "Channels|"..channel.."|Sound"
			InterfaceOptions.AddChoiceMenu({id=id, label_key="CHAT_PLAY_SOUND_ON_MESSAGE", subtab=c_ChannelsTab, default=tostring(values.Sound)})
			InterfaceOptions.AddChoiceEntry({menuId=id, label_key="CHAT_NO_SOUND", val="false"})
			for i, sound in ipairs(c_ChatSoundOptions) do
				InterfaceOptions.AddChoiceEntry({menuId=id, label=string.gsub(c_SoundLabel, "<index>", i), val=sound})
			end
		end
		if values.ChatBubble ~= nil then
			found = StartGroup(found)
			InterfaceOptions.AddCheckBox({id="Channels|"..channel.."|ChatBubble", label_key="CHAT_SHOW_CHATBUBBLE", subtab=c_ChannelsTab, default=values.ChatBubble})
		end
		if values.LogSelf ~= nil then
			found = StartGroup(found)
			InterfaceOptions.AddCheckBox({id="Channels|"..channel.."|LogSelf", label_key="CHAT_LOG_SELF", subtab=c_ChannelsTab, default=values.LogSelf})
		end
		if values.LogOthers ~= nil then
			found = StartGroup(found)
			InterfaceOptions.AddCheckBox({id="Channels|"..channel.."|LogOthers", label_key="CHAT_LOG_OTHERS", subtab=c_ChannelsTab, default=values.LogOthers})
		end
		if found then
			InterfaceOptions.StopGroup({subtab=c_ChannelsTab})
		end
	end
end

-- ------------------------------------------
-- EVENT FUNCTIONS
-- ------------------------------------------
function InitInterfaceOptions()
	InterfaceOptions.SetCallbackFunc(OnOptionChange, Component.LookupText("CHAT"))
end

-- ------------------------------------------
-- GENERAL FUNCTIONS
-- ------------------------------------------
function OnOptionChange(id, val)
	if type(id) == "string" and string.sub(id, 1, 9) == "IBChatOpt" then
		if id ~= "IBChatOptHeader" and IBChat_OnChatSetting ~= nil then
			IBChat_OnChatSetting(id, val)
		end
		return
	end
	if id == "__LOADED" then
		g_Loaded = true
		if IBCHAT_RESET ~= nil then IBCHAT_RESET.loaded = true end
	elseif id == "__DISPLAY" then
		return
	else
		if val == "false" then  --support for Choice options that need a disable option
			val = false 
		end
		local tbl = {}
		for match in string.gmatch(id, "[^%|]+") do
			table.insert(tbl, match)
		end
		local settings = IO_Settings
		for i, match in ipairs(tbl) do
			if i < #tbl then
				settings = settings[match]
				if settings == nil then
					break
				end
			else
				if match == "Color" then
					settings[match] = val.tint
					-- InfoBucket Chat: redraw chat lines and the input label in the new colour
					if IBChat_OnChannelColorChanged ~= nil then IBChat_OnChannelColorChanged() end
				else
					settings[match] = val
				end
				if match == "Sound" and val and g_Loaded then
					System.PlaySound(val)
				end
			end
		end
	end
end

-- ------------------------------------------
-- UTILITY/RETURN FUNCTIONS
-- ------------------------------------------





