local clock, queue = 100, {}
local function client(name)
    local env = setmetatable({SlashCmdList={},music="0",volume="0.2",OctoRadioSettings={radioVolume=0.65}}, {__index=_G})
    local event
    env.GetNumFriends=function() return 2 end
    env.GetFriendInfo=function(i) return ({"Bravo","Charlie"})[i] end
    env.ExportFile=function(file,data) assert(file=="ALA3Request") env.request=data end
    env.ImportFile=function(file) assert(file=="ALA3Station") return env.reply end
    env.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,script,cb) if script=="OnEvent" then event=cb else env.tick=cb end end} end
    env.DEFAULT_CHAT_FRAME={AddMessage=function() end}
    env.GetTime=function() return clock end
    env.time=function() return 1800000000 end
    env.UnitName=function() return name end
    env.GetCVar=function(key) if key=="MusicVolume" then return env.volume end return env.music end
    env.SetCVar=function(key,v) if key=="MusicVolume" then env.volume=v else env.music=v end end
    env.PlayMusic=function(url) env.playing=url end
    env.StopMusic=function() env.playing=nil end
    env.SendChatMessage=function(msg,kind,_,to)
        assert(not string.find(msg,"pinggy") and not string.find(msg,"203.0.113.42",1,true))
        assert(kind=="WHISPER" and string.len(msg)<256)
        table.insert(queue,{msg,name,to})
    end
    local chunk=assert(loadfile("Radio.lua"))
    env.string.gfind=string.gmatch or string.gfind
    setfenv(chunk,env)()
    env.cmd=env.SlashCmdList.AZLIVE
    env.receive=function(packet)
        env.event,env.arg1,env.arg2="CHAT_MSG_WHISPER",packet[1],packet[2]
        event()
    end
    return env
end
local a,b,c=client("Alpha"),client("Bravo"),client("Charlie")
local function route()
    while queue[1] do
        local packet=table.remove(queue,1)
        local clients={Alpha=a,Bravo=b,Charlie=c}
        clients[packet[3]].receive(packet)
    end
end
a.cmd("host")
a.tick()
assert(a.request)
local function update(code)
    a.reply=a.request.." "..code
    clock=clock+2
    a.tick()
    route()
end
local key=string.rep("a",32)
local first="172.232.203.221:5010/"..key
local second="172.232.203.222:5020/"..key
update("secret-203-0-113-42.run.pinggy-free.link:5010/"..key)
a.receive({"[ALA3] Request 111","Charlie"})
assert(not queue[1])
update("127.0.0.1:5010/"..key)
assert(not queue[1])
a.receive({"[ALA3] Leave 111","Charlie"})
update(first)
a.receive({"[ALA3] Request 123","Stranger"})
a.receive({"[ALA2] Request 123","Bravo"})
assert(not queue[1])
b.cmd("join Alpha")
c.cmd("join Alpha")
route()
assert(b.playing=="http://"..first.."/radio.mp3" and b.playing==c.playing)
update("waiting")
update(second)
assert(b.playing=="http://"..second.."/radio.mp3" and b.playing==c.playing)
b.cmd("leave")
route()
update(first)
assert(not b.playing and c.playing=="http://"..first.."/radio.mp3")
assert(b.volume=="0.2")
a.cmd("leave")
route()
assert(a.request=="stop" and not c.playing and c.volume=="0.2")
print("PASS Host, two subscribers, automatic relay change, Leave, shutdown, volume")