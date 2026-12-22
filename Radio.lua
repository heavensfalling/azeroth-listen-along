local events = CreateFrame("Frame")
local tag = "[ALA2] "
local station, pending, listening, oldMusic, oldVolume
local serial, nextQuery, nextReply = 0, 0, 0
local function say(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd26aLive radio|r " .. text)
end

local function settings()
    if type(OctoRadioSettings) ~= "table" then OctoRadioSettings = {} end
    return OctoRadioSettings
end

local function radioVolume()
    local value = tonumber(settings().radioVolume) or tonumber(GetCVar("MusicVolume")) or 0.5
    return math.max(0, math.min(1, value))
end

local function off()
    if listening then
        StopMusic()
        SetCVar("EnableMusic", oldMusic)
        if oldVolume then SetCVar("MusicVolume", oldVolume) end
        listening, oldMusic, oldVolume = nil, nil, nil
    end
end

local function play(url)
    off()
    oldMusic = GetCVar("EnableMusic")
    oldVolume = GetCVar("MusicVolume")
    SetCVar("MusicVolume", tostring(radioVolume()))
    SetCVar("EnableMusic", "1")
    listening = url
    local ok, result = pcall(PlayMusic, url)
    if not ok or result == false then
        off()
        say("WoW rejected the station.")
        return
    end
    say("Tuning in. Allow a few seconds. Use /aradio leave to stop.")
end

local function endpoint(code)
    local _,_,domain,port,key = string.find(code, "^([a-z0-9%-]+%.run%.pinggy%-free%.link):(%d+)/(%x+)$")
    if not domain or string.len(key) ~= 32 or string.len(code)>128 then return end
    if tonumber(port)<1 or tonumber(port)>65535 then return end
    return "http://"..code.."/radio.mp3"
end

local request, subscribers, active = nil, {}, nil
local nextRead, nextWrite, refresh = 0, 0, 0

local function send(kind,id,code,name)
    SendChatMessage(tag..kind.." "..id..(code and " "..code or ""),"WHISPER",nil,name)
end

local function leave()
    if request then pcall(ExportFile,"ALARequest","stop") end
    if active then send("Leave",active.id,nil,active.name) end
    if pending then send("Leave",pending.id,nil,pending.name) end
    for name,item in pairs(subscribers) do send("Ended",item.id,nil,name) end
    request,station,pending,active,subscribers=nil,nil,nil,nil,{}
    off()
end

local function host()
    if not ImportFile or not ExportFile then say("Enable SuperWoW to host.") return end
    if request then say("Already hosting. Click Leave to stop.") return end
    leave()
    serial=serial+1
    request=tostring(time())..tostring(serial)
    nextRead,nextWrite=0,0
    say("Starting radio. Keep AzerothRadio.exe open.")
end

local function updateHost(now)
    if now>=nextWrite then
        nextWrite=now+5
        pcall(ExportFile,"ALARequest",request)
    end
    if now<nextRead then return end
    nextRead=now+1
    local ok,data=pcall(ImportFile,"ALAStation")
    if not ok or type(data)~="string" then return end
    local _,_,id,code=string.find(data,"^(%d+) (%S+)")
    if id~=request then return end
    if code=="stopped" then leave() say("Companion stopped.") return end
    if code=="waiting" then station=nil return end
    if station==code or not endpoint(code) then return end
    station=code
    if listening and listening~=endpoint(code) then play(endpoint(code)) end
    say("Hosting as "..UnitName("player"))
    for name,item in pairs(subscribers) do
        if now<item.expires then send("Station",item.id,station,name)
        else subscribers[name]=nil end
    end
end

local function join(name)
    if not string.find(name,"^%a+$") or string.len(name)>24 then say("Enter a character name.") return end
    if GetTime()<nextQuery then return end
    if string.lower(name)==string.lower(UnitName("player")) then
        if station then play(endpoint(station)) end
        return
    end
    leave()
    serial=serial+1
    nextQuery=GetTime()+2
    pending={name=name,id=tostring(time())..tostring(serial),expires=GetTime()+30}
    send("Request",pending.id,nil,name)
    say("Connecting to "..name.."...")
end

local function receive(msg,sender)
    if not msg or not sender or string.sub(msg,1,string.len(tag))~=tag then return end
    local _,_,kind,id,code=string.find(string.sub(msg,string.len(tag)+1),"^(%a+) (%d+) ?(.*)$")
    if not id or string.len(id)>20 then return end
    local now=GetTime()
    if kind=="Request" and code=="" and request then
        subscribers[sender]={id=id,expires=now+200}
        if station then send("Station",id,station,sender) end
        return
    end
    if kind=="Leave" and subscribers[sender] and subscribers[sender].id==id then
        subscribers[sender]=nil
        return
    end
    local peer=pending or active
    if not peer or peer.id~=id or string.lower(peer.name)~=string.lower(sender) then return end
    if kind=="Ended" then
        active,pending=nil,nil
        off()
        say("Host stopped.")
    elseif kind=="Station" and now<peer.expires then
        local url=endpoint(code)
        if not url then return end
        active,pending=peer,nil
        active.expires=now+210
        refresh=now+75
        if url~=listening then play(url) end
    end
end

local original=ChatFrame_OnEvent
if original then
    ChatFrame_OnEvent=function(evt)
        local e=evt or event
        if (e=="CHAT_MSG_WHISPER" or e=="CHAT_MSG_WHISPER_INFORM") and type(arg1)=="string"
            and (string.find(arg1,"^%[ALA2%] Request %d+$") or string.find(arg1,"^%[ALA2%] Leave %d+$") or string.find(arg1,"^%[ALA2%] Ended %d+$") or string.find(arg1,"^%[ALA2%] Station %d+ [a-z0-9%.%-]+:%d+/%x+$")) then return end
        return original(evt)
    end
end
events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent",function()
    if event=="CHAT_MSG_WHISPER" then receive(arg1,arg2) else leave() end
end)
events:SetScript("OnUpdate",function()
    local now=GetTime()
    if request then updateHost(now) end
    if pending and now>=pending.expires then leave() say("Host did not reply.") end
    if active and now>=active.expires then leave() say("Lost the host.") end
    if active and now>=refresh then
        refresh=now+75
        send("Request",active.id,nil,active.name)
    end
end)
SLASH_AZLIVE1="/aradio"
SLASH_AZLIVE2="/oradio"
SlashCmdList.AZLIVE=function(input)
    local _,_,cmd,value=string.find(input,"^(%S*)%s*(.*)$")
    if cmd=="host" then host()
    elseif cmd=="join" then join(value)
    elseif cmd=="leave" or cmd=="stop" then leave()
    else AzerothRadioToggle() end
end

if Minimap then
    local panel = CreateFrame("Frame", "AzerothRadioPanel", UIParent)
    panel:SetWidth(280)
    panel:SetHeight(235)
    panel:SetPoint("TOPRIGHT", Minimap, "BOTTOMLEFT", 0, -8)
    panel:SetFrameStrata("DIALOG")
    panel:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 24,
        insets = { left = 5, right = 5, top = 5, bottom = 5 }
    })
    panel:Hide()

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", panel, "TOP", 0, -17)
    title:SetText("Azeroth Listen Along")

    local name = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    name:SetWidth(145)
    name:SetHeight(24)

    name:SetAutoFocus(false)
    name:SetMaxLetters(24)

    local function control(label, x, y, width, run)
        local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        button:SetWidth(width)
        button:SetHeight(23)
        button:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
        button:SetText(label)
        button:SetScript("OnClick", run)
    end
    local hint=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    hint:SetPoint("TOP",panel,"TOP",0,-76)
    hint:SetText("Choose Host or Join")
    name:SetPoint("TOPLEFT",panel,"TOPLEFT",24,-95)
    name:SetWidth(230)
    name:SetMaxLetters(128)
    name:Hide()

    local function choose()
        name:SetText("")
        name:Show()
        name:SetFocus()
        hint:SetText("Enter character name and press Enter")
    end
    local function finish()
        name:ClearFocus()
        name:Hide()
        hint:SetText("Choose Host or Join")
    end
    name:SetScript("OnEscapePressed",finish)
    name:SetScript("OnEnterPressed",function()
        join(name:GetText()) finish()
    end)
    control("Host",17,-40,120,function() finish() host() end)
    control("Join",143,-40,120,function() choose() end)
    control("Leave",17,-194,246,function() finish() leave() end)

    local slider = CreateFrame("Slider", "AzerothRadioVolumeSlider", panel, "OptionsSliderTemplate")
    slider:SetWidth(220)
    slider:SetPoint("TOP", panel, "TOP", 0, -153)
    slider:SetMinMaxValues(0, 100)
    slider:SetValueStep(1)
    AzerothRadioVolumeSliderLow:SetText("0%")
    AzerothRadioVolumeSliderHigh:SetText("100%")
    local refreshing
    slider:SetScript("OnValueChanged", function()
        local percent = math.floor(slider:GetValue() + 0.5)
        AzerothRadioVolumeSliderText:SetText("Radio volume  " .. percent .. "%")
        if refreshing then return end
        settings().radioVolume = percent / 100
        if listening then SetCVar("MusicVolume", tostring(settings().radioVolume)) end
    end)
    panel:SetScript("OnShow", function()
        local percent = math.floor(radioVolume() * 100 + 0.5)
        refreshing = true
        slider:SetValue(percent)
        refreshing = nil
        AzerothRadioVolumeSliderText:SetText("Radio volume  " .. percent .. "%")
    end)

    function AzerothRadioToggle()
        if panel:IsShown() then panel:Hide() else panel:Show() end
    end
    local minimapButton = CreateFrame("Button", "AzerothRadioMinimapButton", Minimap)
    minimapButton:SetWidth(29)
    minimapButton:SetHeight(29)
    minimapButton:SetPoint("BOTTOMLEFT", Minimap, "BOTTOMLEFT", 6, 6)
    minimapButton:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    minimapButton:SetNormalTexture("Interface\\Icons\\INV_Misc_Horn_01")
    minimapButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    minimapButton:SetScript("OnClick", AzerothRadioToggle)
    minimapButton:SetScript("OnEnter", function()
        GameTooltip:SetOwner(minimapButton, "ANCHOR_LEFT")
        GameTooltip:SetText("Azeroth Listen Along")
        GameTooltip:AddLine("Open radio controls")
        GameTooltip:Show()
    end)
    minimapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
end
