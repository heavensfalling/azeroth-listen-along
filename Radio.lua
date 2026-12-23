local events = CreateFrame("Frame")
local tag = "[ALA6] "
local station, pending, listening, oldMusic, oldVolume
local serial = 0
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
    if type(code)~="string" or string.len(code)~=40 then return end
    if not string.find(code,"^ppng%.io/[a-f0-9]+$") then return end
    return "http://"..code..".mp3"
end

local request, subscribers, active = nil, {}, nil
local preview,previewCode
local nextRead, nextWrite = 0, 0

local trackTitle
local function radioInfo()
    local names={}
    if request and station then
        for name,item in pairs(subscribers) do
            if item.connected then table.insert(names,name) end
        end
        table.sort(names)
    end
    return trackTitle,names
end


local room, beginRoom
local checkMembers
local sessionPasswords={}
local function account(hostName)
    return sessionPasswords,string.lower(GetRealmName().."@"..hostName)
end

local function matches(channel)
    if not room or type(channel)~="string" then return false end
    local bare=string.gsub(channel,"^%d+%.%s*","")
    return string.lower(bare)==string.lower(room.channel)
end

local function send(kind,id,code,name)
    if not room or not room.ready then return false end
    local number=GetChannelName(room.channel)
    if not number or number<=0 then return false end
    local msg=tag..name.." "..kind.." "..id..(code and " "..code or "")
    if string.len(msg)>240 or string.find(msg,"[%c|]") then return false end
    SendChatMessage(msg,"CHANNEL",nil,number)
    return true
end

local function closeRoom()
    if not room then return end
    local channel=room.channel
    room=nil
    LeaveChannelByName(channel)
end


local function leave()
    trackTitle=nil
    preview,previewCode=nil,nil
    if request then pcall(ExportFile,"ALA6Request","stop") end
    if active then send("Leave",active.id,nil,active.name) end
    if pending then send("Leave",pending.id,nil,pending.name) end
    if request then send("Closed","0",nil,"*") end
    closeRoom()
    request,station,pending,active,subscribers=nil,nil,nil,nil,{}
    off()
end

local function host()
    if not ImportFile or not ExportFile then say("Enable SuperWoW to host.") return end
    if request then say("Already hosting. Click Leave to stop.") return end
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
    if room.checked then
        for member in pairs(room.members) do
            if member~=string.lower(room.host) and not trusted(member) then
                leave() say("Friends list changed. Hosting stopped.") return
            end
        end
    end
    if now>=nextWrite then
        nextWrite=now+2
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
        pcall(ExportFile,"ALA6Request",roster)
    end
    if now<nextRead then return end
    nextRead=now+1
    local ok,data=pcall(ImportFile,"ALA6Station")
    if not ok or type(data)~="string" or string.len(data)>1024 then return end
    local _,_,payload,title=string.find(data,"^([^~]+)~(.*)$")
    data=payload or data
    local _,_,id,address=string.find(data,"^(%d+) (%S+)")
    if id~=request then return end
    if address=="stopped" then leave() say("Companion stopped.") return end
    if address=="waiting" then station=nil trackTitle=nil return end
    trackTitle=title and title~="" and title or nil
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
    if not room.checked then return end
    local hasListener=false
    for name,item in pairs(subscribers) do
        if room.members[string.lower(name)] and trusted(name) then
            local code=ticket(item.slot)
            item.connected=code and string.find(data," "..item.slot.."=%x+%+")~=nil
            if code and item.sent~=code and send("Station",item.id,code,name) then
                item.sent=code
                room.lastTitle=nil
            end
            if item.connected then hasListener=true end
        end
    end
    local title=trackTitle or "-"
    if string.len(title)>160 or string.find(title,"[%c|]") then title="-" end
    if hasListener and title~=room.lastTitle and now>=(room.nextTitle or 0) then
        if send("Song","0",title,"*") then room.lastTitle=title end
        room.nextTitle=now+3
    end
end

local function join(name)
    if not string.find(name,"^%a+$") or string.len(name)>24 then say("Enter a character name.") return end
    serial=serial+1
    pending={name=name,id=tostring(time())..tostring(serial),expires=GetTime()+45}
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
        checkMembers()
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
        trackTitle=nil
        active,pending=nil,nil
        closeRoom()
        off()
        say("Host stopped.")
    elseif kind=="Station" and (peer==active or now<peer.expires) then
        local url=endpoint(code)
        if not url then return end
        active,pending=peer,nil
        active.expires=nil
        local saved,key=account(room.host)
        saved[key]=room.password
        if url~=listening then play(url) end
    end
end

local function abortRoom(text)
    if room then room.ready=false end
    leave()
    say(text)
end

local function ready()
    if room.ready then return end
    room.audit=GetTime()+15
    room.ready=true
    room.deadline=nil
    if room.owner then
        local saved,key=account(room.host)
        saved[key]=room.password
        host()
    else
        join(room.host)
    end
end

checkMembers=function()
    if not room or not room.owner or not room.locked then return end
    if room.listPending then room.recheck=true return end
    room.checked=false
    room.listPending=nil
    room.listDue=GetTime()+0.5
    room.deadline=GetTime()+12
end

local function members(text)
    if not room.owner or not room.locked or not room.listPending then return end
    room.listPending=nil
    if room.recheck then room.recheck=nil checkMembers() return end
    local names={}
    local count=0
    for name in string.gfind(text or "","[^, @%*#]+") do
        if not string.find(name,"^%a+$") then abortRoom("Could not verify room membership.") return end
        local key=string.lower(name)
        if key~=string.lower(room.host) and not trusted(name) then
            abortRoom("Room closed. A player outside your Friends list joined.")
            return
        end
        names[key]=true
        count=count+1
    end
    if not names[string.lower(room.host)] or count>16 then
        abortRoom("Could not verify room membership.")
        return
    end
    for player in pairs(subscribers) do
        if not names[string.lower(player)] then subscribers[player]=nil nextWrite=0 end
    end
    room.members=names
    room.checked=true
    room.deadline=nil
    ready()
end

local function notice(kind,actor)
    if kind=="YOU_JOINED" then
        if room.owner then
            SetChannelPassword(room.channel,room.password)
        else
            ready()
        end
    elseif kind=="PASSWORD_CHANGED" and room.owner then
        if room.locked or not actor or string.lower(actor)~=string.lower(room.host) then
            abortRoom("Room ownership changed.")
            return
        end
        room.locked=true
        checkMembers()
    elseif kind=="OWNER_CHANGED" or (kind=="PASSWORD_CHANGED" and not room.owner) then
        abortRoom("Room settings changed. Reconnect to verify access.")
    elseif kind=="WRONG_PASSWORD" then
        local saved,key=account(room.host)
        saved[key]=nil
        abortRoom("Room password rejected. Try again.")
    elseif kind=="NOT_MODERATOR" or kind=="YOU_LEFT" or kind=="YOU_KICKED"
        or kind=="BANNED" or kind=="INVALID_NAME" then
        abortRoom("Room unavailable. Check the host and available channel slots.")
    end
end

beginRoom=function(owner,name,password)
    if room then say("Click Leave before switching rooms.") return end
    if not name or not string.find(name,"^%a+$") or string.len(name)>24 then say("Enter a character name.") return end
    if not password or string.len(password)<10 or string.len(password)>24 or not string.find(password,"^%w+$") then
        say("Use a dedicated room password of 10 to 24 letters or digits.")
        return
    end
    if owner and (not ImportFile or not ExportFile or not SetChannelPassword or not ListChannelByName) then
        say("Hosting needs SuperWoW and channel management support.")
        return
    end
    local channel="ALRoom"..string.lower(name)
    local existing=GetChannelName(channel)
    if existing and existing>0 then say("Leave the existing radio channel first.") return end
    room={host=name,owner=owner,channel=channel,password=password,deadline=GetTime()+15}
    JoinChannelByName(channel,password)
end

local function packet(msg,sender)
    if not room.ready or not sender or not msg or string.sub(msg,1,string.len(tag))~=tag then return end
    if string.lower(sender)==string.lower(UnitName("player")) then return end
    local _,_,to,body=string.find(string.sub(msg,string.len(tag)+1),"^(%S+) (.+)$")
    if not to then return end
    if to=="*" and not room.owner and string.lower(sender)==string.lower(room.host) then
        if body=="Closed 0" then leave() say("Host stopped.") return end
        if active and string.sub(body,1,7)=="Song 0 " then
            local title=string.sub(body,8)
            if string.len(title)<=160 and not string.find(title,"[%c|]") then
                trackTitle=title~="-" and title or nil
            end
        end
    elseif string.lower(to)==string.lower(UnitName("player")) then
        receive(tag..body,sender)
    end
end

local function installFilter()
    local original=ChatFrame_OnEvent
    if not original then return end
    ChatFrame_OnEvent=function(evt)
        local e=evt or event
        if room and (matches(arg9) or matches(arg4)) then
            if e=="CHAT_MSG_CHANNEL" and type(arg1)=="string" and string.sub(arg1,1,string.len(tag))==tag then return end
            if e=="CHAT_MSG_CHANNEL_LIST" or e=="CHAT_MSG_CHANNEL_NOTICE" then return end
        end
        return original(evt)
    end
end
for _,kind in ipairs({"PLAYER_LOGIN","PLAYER_LOGOUT","CHAT_MSG_CHANNEL","CHAT_MSG_CHANNEL_NOTICE",
    "CHAT_MSG_CHANNEL_LIST","CHAT_MSG_CHANNEL_JOIN","CHAT_MSG_CHANNEL_LEAVE","CHAT_MSG_CHANNEL_NOTICE_USER"}) do
    events:RegisterEvent(kind)
end
events:SetScript("OnEvent",function()
    if event=="PLAYER_LOGIN" then installFilter() return end
    if event=="PLAYER_LOGOUT" then leave() return end
    if not room or not (matches(arg9) or matches(arg4)) then return end
    if event=="CHAT_MSG_CHANNEL_NOTICE" or event=="CHAT_MSG_CHANNEL_NOTICE_USER" then notice(arg1,arg2)
    elseif event=="CHAT_MSG_CHANNEL_LIST" then members(arg1)
    elseif event=="CHAT_MSG_CHANNEL" then packet(arg1,arg2)
    elseif event=="CHAT_MSG_CHANNEL_JOIN" then
        if room.owner then
            if arg2 and string.lower(arg2)~=string.lower(room.host) and not trusted(arg2) then
                abortRoom("Unrecognized room member. Hosting stopped.") return
            end
            checkMembers()
        end
    elseif event=="CHAT_MSG_CHANNEL_LEAVE" and arg2 then
        if room.owner then
            subscribers[arg2]=nil
            nextWrite=0
            checkMembers()
        elseif string.lower(arg2)==string.lower(room.host) then leave() end
    end
end)
events:SetScript("OnUpdate",function()
    local now=GetTime()
    if room and room.deadline and now>=room.deadline then abortRoom("Could not confirm the private room.") return end
    if room and room.listDue and now>=room.listDue then
        room.listDue=nil
        room.listPending=true
        ListChannelByName(room.channel)
    end
    if request and now>=(room.audit or 0) then
        room.audit=now+15
        checkMembers()
    end
    if request then updateHost(now) end
    if pending and now>=pending.expires then leave() say("Host did not reply. Check the room password and Friends list.") end
end)

local promptPassword
local function start(owner,who)
    if not who or not string.find(who,"^%a+$") or string.len(who)>24 then say("Enter a character name.") return end
    if not owner and string.lower(who)==string.lower(UnitName("player")) then
        if station then preview=true nextWrite=0 else say("Start hosting first.") end
        return
    end
    if room then say("Leave the current room first.") return end
    local saved,key=account(who)
    if saved[key] then beginRoom(owner,who,saved[key])
    elseif promptPassword then promptPassword(owner,who) end
end
local hud=CreateFrame("Frame","AzerothListenAlongHUD",UIParent)
local ticker=CreateFrame("Frame",nil,UIParent)
local editing,dragging,inCombat,session,lastTrack
local recent={}
local nextTick=0
local expiresAt=0
local oldSizes={85,100,120}
local function prefs()
    local s=settings()
    if type(s.nowPlaying)~="table" then s.nowPlaying={} end
    local h=s.nowPlaying
    local percent=tonumber(h.percent) or oldSizes[h.size] or 100
    h.percent=math.max(50,math.min(200,math.floor(percent+0.5)))
    h.size=nil
    return h
end
hud:SetFrameStrata("MEDIUM")
hud:SetMovable(true)
hud:RegisterForDrag("LeftButton")
hud:EnableMouse(false)
if hud.SetClampedToScreen then hud:SetClampedToScreen(true) end
hud:Hide()
local shade=hud:CreateTexture(nil,"BACKGROUND")
shade:SetAllPoints(hud)
shade:SetTexture(0.035,0.026,0.016,0.84)
local gold=hud:CreateTexture(nil,"ARTWORK")
gold:SetPoint("TOPLEFT",hud,"TOPLEFT",0,0)
gold:SetPoint("BOTTOMLEFT",hud,"BOTTOMLEFT",0,0)
gold:SetWidth(3)
gold:SetTexture(1,0.77,0.28,1)
local header=hud:CreateFontString(nil,"OVERLAY","GameFontNormalSmall")
header:SetPoint("TOP",hud,"TOP",0,-8)
local line=hud:CreateFontString(nil,"OVERLAY","GameFontHighlight")
line:SetJustifyH("CENTER")
line:SetShadowColor(0,0,0,1)
line:SetShadowOffset(1,-1)
local function clamp(value,min,max)
    return math.max(min,math.min(max,value))
end
local function layoutHUD()
    local h=prefs()
    local scale=h.percent/100
    local w,hgt=UIParent:GetWidth(),UIParent:GetHeight()
    if w<1 or hgt<1 then return end
    local width=math.min(370,w/scale)
    local height=h.plain and 60 or 84
    hud:SetScale(scale)
    hud:SetWidth(width)
    hud:SetHeight(height)
    line:SetWidth(width-22)
    line:SetHeight(58)
    line:ClearAllPoints()
    line:SetPoint("CENTER",hud,"CENTER",0,h.plain and 0 or -10)
    if h.plain then header:Hide() else header:Show() end
    if h.plain and not editing then gold:Hide() shade:Hide() else gold:Show() shade:Show() end
    if dragging then return end
    hud:ClearAllPoints()
    if h.anchor and h.rel and h.dx and h.dy then
        local factor=(h.anchorPercent or 100)/h.percent
        hud:SetPoint(h.anchor,UIParent,h.rel,h.dx*factor,h.dy*factor)
    else
        local x=clamp((tonumber(h.x) or 0.5)*w/scale,width/2,w/scale-width/2)
        local y=clamp((tonumber(h.y) or 0.8)*hgt/scale,height/2,hgt/scale-height/2)
        hud:SetPoint("CENTER",UIParent,"BOTTOMLEFT",x,y)
    end
end
local function saveDrag()
    if not dragging then return end
    hud:StopMovingOrSizing()
    dragging=nil
    local h=prefs()
    local point,parent,relative,dx,dy=hud:GetPoint(1)
    if point and dx and dy then
        h.anchor=point
        h.rel=relative or point
        h.dx=dx
        h.dy=dy
        h.anchorPercent=h.percent
    end
    if hud.SetUserPlaced then hud:SetUserPlaced(false) end
    expiresAt=GetTime()+60
end
hud:SetScript("OnDragStart",function()
    if editing and not inCombat then
        dragging=true
        hud:StartMoving()
    end
end)
hud:SetScript("OnDragStop",saveDrag)
local function updateHUD()
    local id=request or (active and active.id)
    if session~=id then session=id recent={} lastTrack=nil end
    if id and trackTitle and trackTitle~=lastTrack then
        lastTrack=trackTitle
        table.insert(recent,1,trackTitle)
        if table.getn(recent)>4 then table.remove(recent) end
    end
    local h=prefs()
    if not editing and (not h.enabled or not id or not trackTitle or (inCombat and h.hideCombat)) then
        hud:Hide()
        return
    end
    if editing then
        header:SetText("DRAG TO MOVE   -   RIGHT-CLICK TO LOCK")
    else
        header:SetText(request and "NOW PLAYING   -   HOST" or ("NOW PLAYING   -   "..active.name))
    end
    line:SetText(trackTitle or "Drag me, then right-click to lock")
    if not hud:IsShown() then layoutHUD() hud:Show() end
end
local function actionHUD(cmd)
    local h=prefs()
    saveDrag()
    if cmd=="move" and inCombat then say("Move the display after combat.") return end
    editing=nil
    if cmd=="move" then editing=true expiresAt=GetTime()+60 h.enabled=true
    elseif cmd=="on" then h.enabled=true
    elseif cmd=="off" then h.enabled=false
    elseif cmd=="plain" then h.plain=not h.plain
    elseif cmd=="combat" then h.hideCombat=not h.hideCombat
    elseif cmd=="size" then h.percent=100
    elseif string.find(cmd,"^size %d+$") then h.percent=clamp(tonumber(string.sub(cmd,6)),50,200)
    elseif cmd=="reset" then h.anchor=nil h.rel=nil h.dx=nil h.dy=nil h.anchorPercent=nil h.x=nil h.y=nil h.percent=100 h.plain=false
    elseif cmd=="" then h.enabled=not h.enabled
    elseif cmd~="lock" then say("/aradio hud on, off, move, lock, plain, size, combat or reset") end
    hud:EnableMouse(editing and true or false)
    layoutHUD()
    updateHUD()
end
hud:SetScript("OnMouseUp",function()
    if dragging and arg1=="LeftButton" then saveDrag() end
    if editing and arg1=="RightButton" then actionHUD("lock") end
end)
ticker:RegisterEvent("PLAYER_REGEN_DISABLED")
ticker:RegisterEvent("PLAYER_REGEN_ENABLED")
ticker:RegisterEvent("PLAYER_ENTERING_WORLD")
ticker:SetScript("OnEvent",function()
    if event=="PLAYER_REGEN_DISABLED" then inCombat=true
    elseif event=="PLAYER_REGEN_ENABLED" then inCombat=nil
    else inCombat=UnitAffectingCombat and UnitAffectingCombat("player") end
    if editing then actionHUD("lock") else layoutHUD() updateHUD() end
end)
ticker:SetScript("OnUpdate",function()
    local now=GetTime()
    if now>=nextTick then
        nextTick=now+0.25
        if editing and not dragging and now>=expiresAt then actionHUD("lock") else updateHUD() end
    end
end)

SLASH_AZLIVE1="/aradio"
SLASH_AZLIVE2="/oradio"
SlashCmdList.AZLIVE=function(input)
    local _,_,cmd,value=string.find(input,"^(%S*)%s*(.*)$")
    if cmd=="hud" then actionHUD(string.lower(value))
    elseif cmd=="host" then start(true,UnitName("player"))
    elseif cmd=="join" then start(false,value)
    elseif cmd=="forget" and not room then
        local saved,key=account(value~="" and value or UnitName("player"))
        saved[key]=nil
        say("Room password forgotten.")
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
        return button
    end
    local hint=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    hint:SetPoint("TOP",panel,"TOP",0,-76)
    hint:SetText("Host for friends or join a host")
    name:SetPoint("TOPLEFT",panel,"TOPLEFT",24,-95)
    name:SetWidth(230)
    name:SetMaxLetters(128)
    name:Hide()

    local target,hosting
    local function finish()
        target,hosting=nil,nil
        name:ClearFocus()
        name:SetText("")
        name:SetPassword(false)
        name:Hide()
        hint:SetText("Host for friends or join a host")
    end
    local function choose()
        finish()
        name:Show()
        name:SetFocus()
        hint:SetText("Character name, then Enter")
    end
    promptPassword=function(owner,who)
        panel:Show()
        choose()
        target,hosting=who,owner
        name:SetPassword(true)
        hint:SetText("Room password (10-24 letters/digits)")
    end
    name:SetScript("OnEscapePressed",finish)
    name:SetScript("OnEnterPressed",function()
        local value,who,owner=name:GetText(),target,hosting
        finish()
        if who then beginRoom(owner,who,value) else start(false,value) end
    end)
    control("Host",17,-40,120,function() finish() start(true,UnitName("player")) end)
    control("Join",143,-40,120,function() choose() end)
    local leaveButton=control("Leave",17,-194,246,function() finish() leave() end)

    local slider = CreateFrame("Slider", "AzerothRadioVolumeSlider", panel, "OptionsSliderTemplate")
    slider:SetWidth(220)
    slider:SetPoint("TOP", panel, "TOP", 0, -153)
    slider:SetMinMaxValues(0, 100)
    slider:SetValueStep(1)
    AzerothRadioVolumeSliderLow:SetText("0%")
    AzerothRadioVolumeSliderHigh:SetText("100%")
    local function label(y, height, font)
        local text=panel:CreateFontString(nil,"OVERLAY",font)
        text:SetPoint("TOP",panel,"TOP",0,y)
        text:SetWidth(242)
        text:SetHeight(height)
        text:SetJustifyV("TOP")
        return text
    end
    local caption=label(-73,16,"GameFontNormalSmall")
    local song=label(-92,54,"GameFontHighlightSmall")
    local count=label(-151,16,"GameFontNormalSmall")
    local roster=label(-170,96,"GameFontHighlightSmall")
    local expanded=false
    local display=control("Overlay",17,-183,246,function() expanded=not expanded end)
    local options={}
    local function option(i,command)
        options[i]=control("",17,-210,120,function()
            if command=="move" and editing then actionHUD("lock") else actionHUD(command) end
        end)
        options[i]:Hide()
    end
    option(1,"")
    option(2,"move")
    option(3,"plain")
    option(4,"size")
    option(5,"combat")
    option(6,"reset")
    local scaleSlider=CreateFrame("Slider","AzerothRadioHUDScale",panel,"OptionsSliderTemplate")
    scaleSlider:SetWidth(220)
    scaleSlider:SetHeight(16)
    scaleSlider:SetMinMaxValues(50,200)
    scaleSlider:SetValueStep(1)
    AzerothRadioHUDScaleLow:SetText("50%")
    AzerothRadioHUDScaleHigh:SetText("200%")
    scaleSlider:Hide()
    local syncingScale=false
    scaleSlider:SetScript("OnValueChanged",function()
        if syncingScale then return end
        local h=prefs()
        h.percent=clamp(math.floor(scaleSlider:GetValue()+0.5),50,200)
        AzerothRadioHUDScaleText:SetText("Overlay size  "..h.percent.."%")
        if editing then expiresAt=GetTime()+60 end
        layoutHUD()
    end)
    local function displayControls(extra)
        local h=prefs()
        if expanded then
            scaleSlider:ClearAllPoints()
            scaleSlider:SetPoint("TOP",panel,"TOP",0,-304-extra)
            if scaleSlider:GetValue()~=h.percent then
                syncingScale=true
                scaleSlider:SetValue(h.percent)
                syncingScale=false
            end
            AzerothRadioHUDScaleText:SetText("Overlay size  "..h.percent.."%")
            scaleSlider:Show()
        else scaleSlider:Hide() end
        display:ClearAllPoints()
        display:SetPoint("TOPLEFT",panel,"TOPLEFT",17,-181-extra)
        display:SetText("Now Playing overlay  "..(h.enabled and "On" or "Off")..(expanded and "  [-]" or "  [+]"))
        local labels={h.enabled and "Turn off" or "Turn on",editing and "Lock" or "Move",h.plain and "Text only" or "Card","Reset size",h.hideCombat and "Hide in combat" or "Show in combat","Reset position"}
        for i,b in ipairs(options) do
            if expanded then
                local row=math.floor((i-1)/2)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT",panel,"TOPLEFT",17+126*(i-1-row*2),-207-extra-26*row)
                b:SetText(labels[i])
                b:Show()
            else b:Hide() end
        end
    end
    local function render()
        local _,names=radioInfo()
        local busy=request or active or pending or room
        if busy and not name:IsShown() then
            hint:Hide()
            caption:SetText("Now playing")
            song:SetText(trackTitle or (active and "Run the companion to see song titles" or "Waiting for track information..."))
        else
            hint:Show()
            caption:SetText("")
            song:SetText("")
        end
        if request then
            count:SetText("Connected listeners ("..table.getn(names)..")")
            roster:SetText(table.getn(names)>0 and table.concat(names,", ") or "No listeners yet")
        else
            count:SetText(active and ("Listening to "..active.name) or (room and "Connecting..." or ""))
            roster:SetText("")
        end
        local extra=request and 136 or (busy and 38 or 0)
        displayControls(extra)
        local bottom=extra+(expanded and 138 or 0)
        panel:SetHeight(248+bottom)
        slider:ClearAllPoints()
        slider:SetPoint("TOP",panel,"TOP",0,-153-extra)
        leaveButton:ClearAllPoints()
        leaveButton:SetPoint("TOPLEFT",panel,"TOPLEFT",17,-207-bottom)
    end
    local nextRender=0
    panel:SetScript("OnUpdate",function()
        if GetTime()>=nextRender then
            nextRender=GetTime()+0.5
            render()
        end
    end)
    local refreshing
    slider:SetScript("OnValueChanged", function()
        local percent = math.floor(slider:GetValue() + 0.5)
        AzerothRadioVolumeSliderText:SetText("Radio volume  " .. percent .. "%")
        if refreshing then return end
        settings().radioVolume = percent / 100
        if listening then SetCVar("MusicVolume", tostring(settings().radioVolume)) end
    end)
    panel:SetScript("OnShow", function()
        render()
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
        updateHUD()
        if table.getn(recent)>0 then
            GameTooltip:AddLine("Recent tracks",1,0.82,0.25)
            for i,track in ipairs(recent) do GameTooltip:AddLine(track,0.95,0.95,0.95,1) end
        end

        GameTooltip:Show()
    end)
    minimapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
end
