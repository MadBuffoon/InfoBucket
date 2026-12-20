-- ARES-35 port: small replacement for the Steam-era lib_ChatLib, which ARES-35 does not include.
-- PlayerPlates only uses ChatLib.StripArmyTag, so only that function is provided here.
ChatLib = ChatLib or {}

ChatLib.StripArmyTag = function(name)
	-- Removes an army tag like "[TAG]" from a player name. Safe if name is missing.
	if type(name) ~= "string" then
		return ""
	end
	return (string.gsub(name, "%s*%[.+%]%s*", ""))
end
