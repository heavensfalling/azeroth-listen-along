
local now = 100
local group = 2
local clients, queue = {}, {}
local function client(name, other, settings)
    local env = setmetatable({SlashCmdList = {}, UISpecialFrames = {}, UIParent = {},
        GameFontHighlightSmall = {}, OctoRadioSettings = settings}, {__index = _G})
    local eventFrame, messages = nil, {}
    env.DEFAULT_CHAT_FRAME = {AddMessage = function(_, message) table.insert(messages, message) end}
    local function frame(kind, id)
        local f = {scripts = {}, shown = true, text = ""}
        function f:SetScript(key, handler) self.scripts[key] = handler end
        function f:RegisterEvent(key) eventFrame = self end
        function f:SetText(text) self.text = text end
        function f:GetText() return self.text end
        function f:CreateFontString() return frame() end
        function f:Show()
            if self.shown then return end
            self.shown = true
            if self.scripts.OnShow then self.scripts.OnShow() end
        end
        function f:Hide()
            if not self.shown then return end
            self.shown = false
            if self.scripts.OnHide then self.scripts.OnHide() end
        end
        function f:IsShown() return self.shown end
        if id then env[id] = f end
        return setmetatable(f, {__index = function() return function() end end})
    end
    env.CreateFrame = frame
    env.GetTime = function() return now end
    env.time = function() return 1800000000 + now end
    env.GetNumPartyMembers = function() return group == 2 and 1 or 0 end
    env.GetNumRaidMembers = function() return group == 3 and 2 or 0 end
    env.UnitName = function(unit)
        if unit == "player" or unit == "raid1" then return name end
        if unit == "party1" or unit == "raid2" then return other end
    end
    env.SendAddonMessage = function(tag, body, scope)
        assert(string.len(tag .. "\t" .. body) <= 255)
        assert(scope == (group == 3 and "RAID" or "PARTY"))
        table.insert(queue, {tag, body, scope, name})
    end
    env.SendChatMessage = function(body, scope, language, target)
        assert(scope == "WHISPER")
        assert(string.len(body) <= 255)
        table.insert(queue, {body, name, target, direct = true})
    end
    local chunk = assert(loadfile("AzerothListenAlong.lua"))
    setfenv(chunk, env)()
    local c = {name = name, field = env.OctoRadioInvite, window = env.OctoRadioWindow, intro = env.AzerothListenAlongIntro}
    c.fire = function(event, a, b, d, e)
        env.event, env.arg1, env.arg2, env.arg3, env.arg4 = event, a, b, d, e
        eventFrame.scripts.OnEvent()
    end
    c.command = env.SlashCmdList.OCTORADIO
    c.shareField = env.AzerothListenAlongShareText
    c.shareButton = env.AzerothListenAlongShareButton
    c.settings = function() return env.OctoRadioSettings end
    c.continue = env.AzerothListenAlongIntroContinue.scripts.OnClick
    c.tick = function() eventFrame.scripts.OnUpdate() end
    c.status = function() c.command("debug"); return messages[table.getn(messages)] end
    c.fire("PLAYER_LOGIN")
    table.insert(clients,c)
    return c
end
local function flush()
    while table.getn(queue) > 0 do
        local m = table.remove(queue, 1)
        for _, c in ipairs(clients) do
            if m.direct then
                if string.lower(c.name) == string.lower(m[3]) then c.fire("CHAT_MSG_WHISPER", m[1], m[2]) end
            else
                c.fire("CHAT_MSG_ADDON", unpack(m))
            end
        end
    end
end

local host = client("Host", "Guest")
local guest = client("Guest", "Host")
assert(host.intro:IsShown() and not host.settings().introVersion)
host.continue()
assert(host.settings().introVersion == 2 and not host.intro:IsShown() and host.window:IsShown())
assert(guest.intro:IsShown())
guest.intro:Hide()
assert(guest.settings().introVersion == 2)
local invite = "https://spotify.link/Example123"
local replacement = "https://open.spotify.com/socialsession/Example?si=abc&source=share"
host.command("host https://spotify.link.evil/Example123")
assert(table.getn(queue) == 0)
host.command("host " .. invite)
assert(table.getn(queue) == 1)
assert(host.shareButton:IsShown())
host.shareButton.scripts.OnClick()
assert(host.shareField:IsShown() and host.shareField:GetText() == "/oradio join Host")
assert(table.getn(queue) == 1)
flush()
guest.command("join hOsT")
flush()
assert(guest.field:GetText() == invite)
assert(string.find(guest.status(),"mode follow",1,true))
assert(string.find(host.status(),"updates received 1",1,true))
guest.command("hide")
assert(not guest.window:IsShown())
guest.command("show")
assert(guest.window:IsShown())
now = 126
host.tick(); guest.tick()
assert(table.getn(queue) == 2)
flush()
now = 130
guest.command("leave")
flush()
assert(guest.field:GetText() == "")
guest.command("join host")
flush()
assert(guest.field:GetText() == invite)
group = 3
now = 134
host.fire("RAID_ROSTER_UPDATE"); guest.fire("RAID_ROSTER_UPDATE")
host.tick(); guest.tick()
flush()
assert(string.find(guest.status(),"scope RAID",1,true))
host.command("host " .. replacement)
flush()
now = 136
host.tick()
flush()
assert(guest.field:GetText() == "")
guest.command("join Host")
flush()
assert(guest.field:GetText() == replacement)
guest.fire("CHAT_MSG_ADDON", "OctoRadio1", "A 333 " .. invite, "RAID", "Stranger")
assert(guest.field:GetText() == replacement)
guest.fire("CHAT_MSG_ADDON", "OctoRadio1", "A 333 https://evil.test/", "RAID", "Host")
assert(guest.field:GetText() == replacement)
now = 217
guest.tick()
flush()
assert(guest.field:GetText() == "")
host.tick()
flush()
guest.command("join Host")
assert(guest.field:GetText() == replacement)
flush()
host.command("stop")
assert(not host.shareButton:IsShown() and not host.shareField:IsShown())
flush()
assert(guest.field:GetText() == "")
group = 0
now = 220
host.fire("RAID_ROSTER_UPDATE")
guest.fire("RAID_ROSTER_UPDATE")
local returning = client("Returning", "Guest", {introSeen = true})
assert(returning.intro:IsShown())
returning.continue()
assert(returning.settings().introVersion == 2)
local other = client("Other", "Guest", {x = 30, y = 45, introVersion = 2})
assert(not other.intro:IsShown())
other.command("help")
assert(other.intro:IsShown())
other.continue()
assert(not other.intro:IsShown() and other.window:IsShown())
assert(other.settings().introVersion == 2 and other.settings().x == 30 and other.settings().y == 45)
host.command("host " .. invite)
other.command("host " .. replacement)
assert(table.getn(queue) == 0)
assert(string.find(host.status(),"mode host",1,true))
assert(string.find(other.status(),"mode host",1,true))
guest.command("join hOsT")
assert(table.getn(queue) == 1 and queue[1].direct)
local _, _, nonce = string.find(queue[1][1], "Join (%d+)$")
guest.fire("CHAT_MSG_WHISPER", "[Azeroth Listen Along] Jam " .. nonce .. " 42 " .. replacement, "Other")
assert(guest.field:GetText() == "")
flush()
assert(guest.field:GetText() == invite)
assert(string.find(guest.status(),"mode follow",1,true))
assert(string.find(host.status(),"mode host",1,true))
assert(string.find(other.status(),"mode host",1,true))
now = 224
guest.command("join Other")
flush()
assert(guest.field:GetText() == replacement)
other.command("stop")
other.tick()
flush()
assert(guest.field:GetText() == "")
now = 230
guest.command("join Missing")
flush()
now = 243
guest.tick()
assert(string.find(guest.status(),"mode idle",1,true))
assert(guest.field:GetText() == "")
assert(string.find(host.status(),"mode host",1,true))
guest.command("join Host")
guest.command("leave")
flush()
assert(guest.field:GetText() == "")
print("PASS: onboarding, saved state, help, share command, group flows, two independent solo hosts, join by name, reject wrong sender, switch host, stop, timeout and cancel")
