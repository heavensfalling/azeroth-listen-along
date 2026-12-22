local events = CreateFrame("Frame")
local tag = "[ALA4] "
local station, pending, listening, oldMusic, oldVolume
local serial, nextQuery = 0, 0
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
    if type(code) ~= "string" or string.len(code)>54 then return end
    local _,_,a,b,c,d,port,key=string.find(code,"^(%d+)%.(%d+)%.(%d+)%.(%d+):(%d+)/(%x+)$")
    if not a or string.len(key)~=32 then return end
    local function octet(value)
        return tonumber(value)<=255 and tostring(tonumber(value))==value
    end
    if not octet(a) or not octet(b) or not octet(c) or not octet(d) then return end
    a,b,c=tonumber(a),tonumber(b),tonumber(c)
    if a==0 or a==10 or a==127 or a>=224
        or (a==100 and b>=64 and b<=127) or (a==169 and b==254)
        or (a==172 and b>=16 and b<=31) or (a==192 and (b==168 or b==0))
        or (a==198 and (b==18 or b==19 or (b==51 and c==100)))
        or (a==203 and b==0 and c==113) then return end
    if tonumber(port)<1024 or tonumber(port)>65535 or tostring(tonumber(port))~=port then return end
    return "http://"..code.."/radio.mp3"
end

local request, subscribers, active = nil, {}, nil
local preview,previewCode
local nextRead, nextWrite = 0, 0

local function send(kind,id,code,name)
    SendChatMessage(tag..kind.." "..id..(code and " "..code or ""),"WHISPER",nil,name)
end

local function leave()
    preview,previewCode=nil,nil
    if request then pcall(ExportFile,"ALA4Request","stop") end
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

local function trusted(name)
    if not GetNumFriends or not GetFriendInfo then return false end
    for i=1,GetNumFriends() do
        local friend,level,class,zone,online=GetFriendInfo(i)
        if friend and string.lower(name)==string.lower(friend) then return true,online end
    end
    return false
end

local function updateHost(now)
    if now>=nextWrite then
        nextWrite=now+4
        local roster=request
        if preview then roster=roster.." 0" end
        for name,item in pairs(subscribers) do
            local allowed,online=trusted(name)
            if not allowed or not online or online==0 then
                subscribers[name]=nil
                if not allowed then send("Ended",item.id,nil,name) end
            else
                roster=roster.." "..item.slot
            end
        end
        pcall(ExportFile,"ALA4Request",roster)
    end
    if now<nextRead then return end
    nextRead=now+1
    local ok,data=pcall(ImportFile,"ALA4Station")
    if not ok or type(data)~="string" or string.len(data)>1024 then return end
    local _,_,id,address=string.find(data,"^(%d+) (%S+)")
    if id~=request then return end
    if address=="stopped" then leave() say("Companion stopped.") return end
    if address=="waiting" then station=nil return end
    if not endpoint(address.."/"..string.rep("0",32)) then return end
    if station~=address then
        station=address
        say("Hosting for friends as "..UnitName("player"))
    end
    local function ticket(slot)
        local _,_,token=string.find(data," "..slot.."=(%x+)")
        if not token then return end
        local code=address.."/"..token
        if endpoint(code) then return code end
    end
    if preview then
        local code=ticket("0")
        if code and previewCode~=code then
            previewCode=code
            play(endpoint(code))
        end
    end
    for name,item in pairs(subscribers) do
        local code=ticket(item.slot)
        if code and item.sent~=code and trusted(name) then
            send("Station",item.id,code,name)
            item.sent=code
        end
    end
end

local function join(name)
    if not string.find(name,"^%a+$") or string.len(name)>24 then say("Enter a character name.") return end
    if GetTime()<nextQuery then return end
    if string.lower(name)==string.lower(UnitName("player")) then
        if station then preview=true nextWrite=0 end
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
        if not trusted(sender) then return end
        local previous=subscribers[sender]
        if previous and now<previous.nextReply then return end
        if not previous or previous.id~=id then
            local count=0
            for _ in pairs(subscribers) do count=count+1 end
            if not previous and count>=15 then return end
            serial=serial+1
            previous={id=id,slot=tostring(serial)}
            subscribers[sender]=previous
            nextWrite=0
        end
        previous.nextReply=now+5
        return
    end
    if kind=="Leave" and subscribers[sender] and subscribers[sender].id==id then
        subscribers[sender]=nil
        nextWrite=0
        return
    end
    local peer=pending or active
    if not peer or peer.id~=id or string.lower(peer.name)~=string.lower(sender) then return end
    if kind=="Ended" then
        active,pending=nil,nil
        off()
        say("Host stopped.")
    elseif kind=="Station" and (peer==active or now<peer.expires) then
        local url=endpoint(code)
        if not url then return end
        active,pending=peer,nil
        active.expires=nil
        if url~=listening then play(url) end
    end
end

-- Filter only radio protocol messages. Install after other chat addons load.
local function isRadioMessage(msg)
    if type(msg)~="string" or string.sub(msg,1,string.len(tag))~=tag then return false end
    local body=string.sub(msg,string.len(tag)+1)
    return string.find(body,"^Request %d+$") or string.find(body,"^Leave %d+$")
        or string.find(body,"^Ended %d+$") or string.find(body,"^Station %d+ [%d%.]+:%d+/%x+$")
end

local function installFilter()
    local original=ChatFrame_OnEvent
    if not original then return end
    ChatFrame_OnEvent=function(evt)
        local e=evt or event
        if (e=="CHAT_MSG_WHISPER" or e=="CHAT_MSG_WHISPER_INFORM") and isRadioMessage(arg1) then return end
        return original(evt)
    end
end
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent",function()
    if event=="PLAYER_LOGIN" then installFilter()
    elseif event=="CHAT_MSG_WHISPER" then receive(arg1,arg2)
    else leave() end
end)
events:SetScript("OnUpdate",function()
    local now=GetTime()
    if request then updateHost(now) end
    if pending and now>=pending.expires then leave() say("Host did not reply.") end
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
    hint:SetText("Host for friends or join a host")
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
        hint:SetText("Host for friends or join a host")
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
