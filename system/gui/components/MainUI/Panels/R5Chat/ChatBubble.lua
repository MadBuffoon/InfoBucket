
-- ------------------------------------------
-- ChatBubbles
--   by: Brian Blose
-- ------------------------------------------

-- ------------------------------------------
-- CONSTANTS
-- ------------------------------------------
local c_BaseDuration = 4
local c_DurationPerChar = 0.1
local c_FadeDuration = 0.5

local lf = {} --table of local function

-- ------------------------------------------
-- VARIABLES
-- ------------------------------------------
local w_BUBBLES = {}		-- the in-world text bubbles

-- ------------------------------------------
-- GLOBAL FUNCTIONS
-- ------------------------------------------
function ChatBubble_Create(args)
	-- args = {channel, author, author_id, text, dev}
	local CHAT = w_BUBBLES[args.author]
	if not CHAT then
		local id_list = Game.GetAvailableTargets()
		local found
		for _, id in ipairs(id_list) do
			local info = Game.GetTargetInfo(id)
			if info.type == "character" and not info.isNpc and namecompare(args.author, info.name) then
				found = id
				break
			end
		end
		if found then
			CHAT = lf.Init(args.author, found)
		else
			--Ignore, they must be out of scope
			return nil
		end
	end
	if CHAT then
		local dur = string.len(args.text) * c_DurationPerChar + c_BaseDuration
		CHAT.FRAME:SetParam("alpha", 1.0)
		CHAT.FRAME:ParamTo("alpha", 0, c_FadeDuration, dur-c_FadeDuration)
		CHAT.TEXT:SetText(args.text)
		local color = IO_Settings.Channels[args.channel].Color
		CHAT.TEXT:SetTextColor(color)
		CHAT.SPEAKER:SetTextColor(color)
		for i = 1, CHAT.BUBBLE:GetChildCount() do
			CHAT.BUBBLE:GetChild(i):SetParam("tint", color)
		end
		
		if args.author and args.dev and not CHAT.cb_Finalize then
			CHAT.MARKER = Component.CreateWidget("<TextMarker dimensions='left:0; top:0%; height:"..(CHAT.SPEAKER:GetLineHeight()-4).."; aspect:1.1363;' style='index:0'/>", CHAT.SPEAKER)
			CHAT.MARKER_VISUAL = Component.CreateWidget("<StillArt name='logo' dimensions='left:-1; width:100%; top:0; bottom:100%;' style='texture:icons; region:r5_logo; eatsmice:false; alpha:1'/>", CHAT.MARKER)
			CHAT.MARKER:SetAlign("center")
		end
		
		lf.Resize(CHAT)
		
		if (CHAT.cb_Finalize) then
			cancel_callback(CHAT.cb_Finalize)
			CHAT.cb_Finalize = nil
		end
		CHAT.cb_Finalize = callback(lf.Finalize, CHAT, dur)
	end
end

-- ------------------------------------------
-- LOCAL FUNCTIONS
-- ------------------------------------------
function lf.Init(speaker, id)
	local CHAT = {}
	CHAT.FRAME = Component.CreateFrame("TrackingFrame", "ChatBubble_"..speaker)
	CHAT.ANCHOR = CHAT.FRAME:GetAnchor()
	CHAT.ANCHOR:BindToEntity(id, "FX_Head", false, true)
	CHAT.ANCHOR:LookAt("camera", 0.05)
	CHAT.FRAME:SetParam("cullalpha", 0)
	CHAT.FRAME:SetScaleRamp(0, 10, 0.08, 0.7)
	CHAT.ANCHOR:SetParam("translation", {x=.02, y=-0.1, z=.15})
	CHAT.FRAME:SetBounds(-37, -170, 150, 150)
	CHAT.FRAME:SetScene("world");
	-- Create Contents
	CHAT.GROUP = Component.CreateWidget("ChatBubble", CHAT.FRAME)
	CHAT.id = id
	CHAT.speaker = speaker
	w_BUBBLES[speaker] = CHAT
	CHAT.GROUP:SetParam("alpha", 0)
	CHAT.GROUP:ParamTo("alpha", 1.0, 0.15)
	CHAT.BUBBLE = CHAT.GROUP:GetChild("bubble")
	CHAT.SPEAKER = CHAT.GROUP:GetChild("speaker")
	CHAT.TEXT = CHAT.GROUP:GetChild("message")
	CHAT.SPEAKER:SetText(speaker..":")
	CHAT.TEXT:SetText("...")
	return CHAT
end

function lf.Resize(CHAT)
	local dims = CHAT.TEXT:GetTextDims()
	local lines = CHAT.TEXT:GetNumLines()
	local dims2 = CHAT.SPEAKER:GetTextDims()
	dims.width = math.max(math.min(200, dims.width),dims2.width)
	CHAT.GROUP:SetDims("left:0; bottom:_; width:"..(dims.width+20).."; height:"..(dims.height+40)..";")
end

function lf.Finalize(CHAT)
	CHAT.cb_Finalize = nil
	Component.RemoveFrame(CHAT.FRAME)
	w_BUBBLES[CHAT.speaker] = nil
	CHAT = nil
end
