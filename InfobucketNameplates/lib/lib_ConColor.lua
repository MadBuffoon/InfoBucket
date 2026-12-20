-- ARES-35 port: small replacement for the Steam-era lib_ConColor, which ARES-35 does not include.
-- Returns a difficulty stage 1..5 (1 = grey, 2 = green, 3 = yellow, 4 = red, 5 = skull),
-- which PlayerPlates uses as an index into its io_StageColors list.
ConColor = ConColor or {}

function ConColor.GetStage(target_level, my_level)
	local t = tonumber(target_level)
	local m = tonumber(my_level)
	if not t or not m then
		return 3	-- unknown level: treat as even match (yellow)
	end
	local diff = t - m
	if diff <= -6 then
		return 1
	elseif diff <= -3 then
		return 2
	elseif diff <= 2 then
		return 3
	elseif diff <= 4 then
		return 4
	end
	return 5
end
