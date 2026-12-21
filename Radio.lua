-- Optional live station mode. A listener must accept the displayed endpoint.
local events = CreateFrame("Frame")
local tag = "[AZRadio] "
local station, pending, listening, oldMusic
local serial, nextQuery, nextReply = 0, 0, 0
local function say(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd26aLive radio|r " .. text)
end

local function valid(url)
    return type(url) == "string" and string.len(url) <= 165
        and string.find(url, "^http://[%w%.%-]+:?%d*/[%w%._%-%/]+$")
        and not string.find(url, "%.%.")
end

local function off()
    if listening then
        StopMusic()
        SetCVar("EnableMusic", oldMusic)
        listening, oldMusic = nil, nil
    end
end

local function play(url)
    off()
    oldMusic = GetCVar("EnableMusic")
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

local function ask(name)
    if GetTime() < nextQuery then return end
    if not string.find(name, "^%a+$") or string.len(name) > 24 then
        say("Use /aradio join CharacterName")
        return
    end
    if string.lower(name) == string.lower(UnitName("player")) then
        if station then play(station) else say("Start a station first.") end
        return
    end
    serial = serial + 1
    nextQuery = GetTime() + 2
    pending = {key = string.lower(name), id = tostring(time()) .. tostring(serial), expires = GetTime()+15}
    SendChatMessage(tag .. "Request " .. pending.id, "WHISPER", nil, name)
    say("Request sent to " .. name .. ". Replies appear here for 15 seconds.")
end

local function receive(message, sender)
    if type(message) ~= "string" or not sender or string.sub(message,1,string.len(tag)) ~= tag then return end
    local _,_,kind,id,url = string.find(string.sub(message,string.len(tag)+1),"^(%a+) (%d+) ?(.*)$")
    if not id or string.len(id)>20 then return end
    local now = GetTime()
    if kind == "Request" and url == "" and station and now >= nextReply then
        nextReply = now + 0.5
        SendChatMessage(tag .. "Station " .. id .. " " .. station, "WHISPER", nil, sender)
    elseif kind == "Station" and pending and not pending.url and pending.id == id
        and pending.key == string.lower(sender) and now < pending.expires and valid(url) then
        pending.url = url
        pending.expires = now + 45
        say(sender .. " offers " .. url)
        say("If you trust this host, type /aradio play within 45 seconds. The station sees your IP.")
    end
end

events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function()
    if event == "CHAT_MSG_WHISPER" then receive(arg1,arg2) else off() end
end)

SLASH_AZLIVE1 = "/aradio"
SlashCmdList.AZLIVE = function(input)
    local _,_,cmd,value = string.find(input or "", "^%s*(%S*)%s*(.-)%s*$")
    cmd = string.lower(cmd)
    if cmd == "local" then
        pending = nil
        play("http://127.0.0.1:18762/radio.mp3")
    elseif cmd == "host" and valid(value) then
        pending = nil
        station = value
        say("Station available to anyone who can whisper you. Share /aradio join " .. UnitName("player"))
    elseif cmd == "host" then
        say("Use /aradio host http://station.example:8000/radio.mp3 with a direct live HTTP audio URL.")
    elseif cmd == "join" then
        ask(value)
    elseif cmd == "play" then
        if pending and pending.url and GetTime() < pending.expires then
            local url = pending.url
            pending = nil
            play(url)
        else
            say("No current offer. Use /aradio join CharacterName.")
        end
    elseif cmd == "leave" or cmd == "stop" then
        pending = nil
        off()
        if cmd == "stop" then station = nil end
        say("Radio off. Hosts can end the audio feed at its source.")
    else
        say("Use /aradio local to hear the companion on this PC.")
        say("Host a live stream with /aradio host http://server:port/radio.mp3")
        say("Listen with /aradio join CharacterName then /aradio play. Use /aradio leave or /aradio stop.")
    end
end
