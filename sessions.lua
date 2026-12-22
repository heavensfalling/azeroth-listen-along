local clock, queue = 100, {}
local function client(name)
    local env = setmetatable({SlashCmdList={},music="0",volume="0.2",OctoRadioSettings={radioVolume=0.65}}, {__index=_G})
    local event
    env.GetNumFriends=function() return 2 end
    env.GetFriendInfo=function(i) return ({"Bravo","Charlie"})[i],1,"Rogue","City",true end
    env.ExportFile=function(file,data) assert(file=="ALA4Request") env.request=data end
    env.ImportFile=function(file) assert(file=="ALA4Station") return env.reply end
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
    local displayed=0
    env.ChatFrame_OnEvent=function() displayed=displayed+1 end
    env.event="PLAYER_LOGIN"
    event()
    env.arg1="[ALA4] Request 123"
    env.ChatFrame_OnEvent("CHAT_MSG_WHISPER")
    env.arg1="[ALA4] Station 123 172.232.203.221:5020/"..string.rep("a",32)
    env.ChatFrame_OnEvent("CHAT_MSG_WHISPER_INFORM")
    assert(displayed==0)
    env.arg1="normal whisper"
    env.ChatFrame_OnEvent("CHAT_MSG_WHISPER")
    assert(displayed==1)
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
local id=a.request
local function update(value)
    a.reply=id.." "..value
    clock=clock+2
    a.tick()
    route()
end
local address="172.232.203.221:5010"
local alpha=string.rep("a",32)
local beta=string.rep("b",32)
local function validOffer()
    return address.." 2="..alpha.." 3="..beta
end
update(address)
a.receive({"[ALA4] Request 123","Stranger"})
a.receive({"[ALA3] Request 123","Bravo"})
assert(not queue[1])
b.cmd("join Alpha")
c.cmd("join Alpha")
route()
a.tick()
assert(string.find(a.request," 2") and string.find(a.request," 3"))
update("secret-203-0-113-42.run.pinggy-free.link:5010 2="..alpha)
update("127.0.0.1:5010 2="..alpha)
assert(not b.playing and not c.playing)
update(validOffer())
assert(b.playing=="http://"..address.."/"..alpha.."/radio.mp3")
assert(c.playing=="http://"..address.."/"..beta.."/radio.mp3")
-- Simulate two hours of stable playback. Every tick must be silent.
for i=1,7200 do
    clock=clock+1
    a.tick()
    b.tick()
    c.tick()
    assert(not queue[1], "unexpected whisper at second "..i)
    assert(b.playing and c.playing)
end
print("PASS: two listeners, two hours, zero periodic whispers")
local prior=b.playing
update("waiting")
address="172.232.203.222:5020"
alpha=string.rep("c",32)
beta=string.rep("d",32)
update(validOffer())
assert(b.playing~=prior and b.playing~=c.playing and c.playing)
a.GetNumFriends=function() return 1 end
clock=clock+5
a.tick()
route()
assert(not c.playing and not string.find(a.request," 3") and b.playing)
b.cmd("leave")
route()
a.tick()
assert(not b.playing and a.request==id and b.volume=="0.2")
a.cmd("leave")
assert(a.request=="stop")
print("PASS: friends only, separate tickets, renewal, invalid endpoints, friend removal, leave")
