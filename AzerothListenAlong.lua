local prefix = "OctoRadio1"
local interval, lifetime = 25, 80
local sessions, listeners, roster = {}, {}, {}
local hosting, following, channel, player, refresh
local lastSend, lastTick, serial = 0, 0, 0
local nextHost, nextListener, lastAnnouncement = 0, 0, -2
local sent, received = 0, 0
local note = ""
local whisperTag = "[Azeroth Listen Along] "
local pending, directListeners, closures = nil, {}, {}
local responseWindow, responses = 0, 0
local frame = CreateFrame("Frame", "OctoRadioWindow", UIParent)
local events = CreateFrame("Frame")

local function say(message)
    DEFAULT_CHAT_FRAME:AddMessage("|cffdfb761Azeroth Listen Along|r " .. message)
end

local function invite(value)
    if type(value) ~= "string" then return end
    value = string.gsub(value, "^%s*(.-)%s*$", "%1")
    if string.len(value) > 195 then return end
    if string.find(value, "^https://spotify%.link/[%w]+$") then return value end
    if string.find(value, "^https://open%.spotify%.com/socialsession/[%w]+$") then return value end
    if string.find(value, "^https://open%.spotify%.com/socialsession/[%w]+%?[%w%-%._~%%&=:+]+$") then
        return value
    end
end

local function send(message)
    if not channel or type(SendAddonMessage) ~= "function" then return end
    SendAddonMessage(prefix, message, channel)
    sent = sent + 1
end

local function whisper(target, message)
    if type(SendChatMessage) ~= "function" then return end
    local ok = pcall(SendChatMessage, whisperTag .. message, "WHISPER", nil, target)
    if ok then sent = sent + 1 end
    return ok
end

local function announce()
    local now = GetTime()
    if not hosting or not channel or now < lastAnnouncement + 2 then return end
    lastAnnouncement = now
    send("A " .. hosting.id .. " " .. hosting.link)
    nextHost = GetTime() + interval
end

local function presence(code)
    if not following then return end
    if following.direct then
        if code == "L" then whisper(following.name, "Left " .. following.id) end
        return
    end
    send(code .. " " .. following.id .. " " .. following.name)
    nextListener = GetTime() + interval
end

local function leave()
    pending = nil
    if not following then return end
    presence("L")
    following = nil
    note = "To stop listening, leave the Jam in Spotify."
end

local function stop()
    if not hosting then return end
    send("S " .. hosting.id)
    for _, listener in pairs(directListeners) do
        table.insert(closures, { name = listener.name, id = hosting.id })
    end
    hosting, listeners, directListeners = nil, {}, {}
    note = "Board closed. End the Jam in Spotify."
end

local function updateRoster()
    local raid, party = GetNumRaidMembers(), GetNumPartyMembers()
    local oldChannel = channel
    local oldRoster = roster
    roster = {}
    channel = nil
    if raid > 0 then channel = "RAID" elseif party > 0 then channel = "PARTY" end
    local count, token = party, "party"
    if raid > 0 then count, token = raid, "raid" end
    for i = 1, count do
        local name = UnitName(token .. i)
        if name then roster[string.lower(name)] = name end
    end
    local added
    for key in pairs(roster) do
        if not oldRoster[key] then added = true end
    end
    for key in pairs(sessions) do
        if not roster[key] then sessions[key] = nil end
    end
    for key in pairs(listeners) do
        if not roster[key] then listeners[key] = nil end
    end
    if following and not following.direct and not roster[following.key] then
        following = nil
        note = "Host left the group. Spotify manages the Jam."
    end
    if hosting and (channel ~= oldChannel or added) then nextHost = 0 end
    if following and channel ~= oldChannel then nextListener = 0 end
end

local function onMessage(tag, message, scope, sender)
    if tag ~= prefix or scope ~= channel or not sender or type(message) ~= "string" then return end
    local key = string.lower(sender)
    if key == player or not roster[key] or string.len(message) > 230 then return end
    local _, _, code, id, body = string.find(message, "^([AJLS]) (%d+) ?(.*)$")
    if not id or string.len(id) > 16 then return end
    local now = GetTime()
    if code == "A" then
        local link = invite(body)
        if not link then return end
        local previous = sessions[key]
        if following and not following.direct and following.key == key and (following.id ~= id or following.link ~= link) then
            following = nil
            note = "Host changed the Jam. Join again for the new link."
        end
        sessions[key] = { key = key, name = roster[key], id = id, link = link, expires = now + lifetime }
        if previous and previous.id == id and previous.link == link then return end
    elseif code == "S" and body == "" then
        if sessions[key] and sessions[key].id == id then sessions[key] = nil end
        if following and not following.direct and following.key == key and following.id == id then
            following = nil
            note = "Host closed the board. Spotify manages the Jam."
        end
    elseif hosting and id == hosting.id and string.lower(body) == player then
        if code == "J" then
            if listeners[key] then
                listeners[key] = now + lifetime
                return
            end
            listeners[key] = now + lifetime
        elseif code == "L" then
            listeners[key] = nil
        else
            return
        end
    else
        return
    end
    received = received + 1
    refresh()
end

local function host(value)
    if hosting and value == "" then
        frame:Show()
        return
    end
    local link = invite(value)
    if not link then
        note = "Paste the Jam invite from Spotify, then click Host."
        frame:Show()
        refresh()
        return
    end
    if type(SendChatMessage) ~= "function" then
        note = "The game whisper API is unavailable."
        frame:Show()
        refresh()
        return
    end
    if GetTime() < lastSend then
        say("Wait a moment before changing the board again.")
        return
    end
    stop()
    leave()
    serial = serial + 1
    hosting = { id = string.format("%d%04d", time(), serial), link = link }
    lastSend = GetTime() + 2
    note = "Click Share invite to select the join command for your friends."
    nextHost = 0
    announce()
    frame:Show()
    refresh()
end

local function follow(session)
    stop()
    leave()
    following = session
    lastSend = GetTime() + 2
    note = "Copy the link and open it to join in Spotify."
    presence("J")
    frame:Show()
    refresh()
end

local function join(name)
    if not name or not string.find(name, "^%a+$") or string.len(name) > 24 then
        say("Enter a character name with /oradio join PlayerName.")
        return
    end
    local key = string.lower(name)
    if key == player then
        say("Enter another character's name to join their Jam.")
        return
    end
    if GetTime() < lastSend then
        say("Wait a moment before switching sessions again.")
        return
    end
    local session = sessions[key]
    if session and session.expires > GetTime() then
        if following and following.key == key then frame:Show(); return end
        follow(session)
        return
    end
    serial = serial + 1
    local nonce = string.format("%d%04d", time(), serial)
    lastSend = GetTime() + 2
    pending = { key = key, nonce = nonce, expires = GetTime() + 12 }
    note = "Requesting the Jam from " .. name .. "..."
    if not whisper(name, "Join " .. nonce) then
        pending = nil
        note = "Couldn't send a whisper to " .. name .. "."
    end
    frame:Show()
    refresh()
end

local function onWhisper(message, sender)
    if not sender or type(message) ~= "string" or not player or string.len(message) > 255 then return end
    local tagLength = string.len(whisperTag)
    if string.sub(message, 1, tagLength) ~= whisperTag then return end
    local key = string.lower(sender)
    if key == player then return end
    local _, _, action, id, body = string.find(string.sub(message, tagLength + 1), "^(%a+) (%d+) ?(.*)$")
    if not id or string.len(id) > 16 then return end
    local now = GetTime()
    if action == "Join" and body == "" and hosting then
        local listener = directListeners[key]
        if listener and now < listener.lastReply + 4 then return end
        if now >= responseWindow then responseWindow, responses = now + 2, 0 end
        if responses >= 6 then return end
        if whisper(sender, "Jam " .. id .. " " .. hosting.id .. " " .. hosting.link) then
            responses = responses + 1
            directListeners[key] = { name = sender, lastReply = now }
        end
    elseif action == "Jam" and pending and key == pending.key
        and id == pending.nonce and now < pending.expires then
        local _, _, sessionID, link = string.find(body, "^(%d+) (.+)$")
        link = invite(link)
        if not sessionID or string.len(sessionID) > 16 or not link then return end
        if following and following.direct and following.key == key then following = nil end
        received = received + 1
        follow({ name = sender, key = key, direct = true, id = sessionID, link = link })
        return
    elseif action == "Left" and body == "" and hosting and id == hosting.id and directListeners[key] then
        directListeners[key] = nil
    elseif action == "Ended" and body == "" and following and following.direct
        and key == following.key and id == following.id then
        following = nil
        note = "Host closed the board. Spotify manages the Jam."
    else
        return
    end
    received = received + 1
    refresh()
end

frame:SetWidth(390)
frame:SetHeight(338)
frame:SetPoint("CENTER", UIParent, "CENTER", 0, 70)
frame:SetFrameStrata("DIALOG")
local backdrop = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 10, right = 10, top = 10, bottom = 10 }
}
frame:SetBackdrop(backdrop)
frame:SetMovable(true)
frame:SetClampedToScreen(true)

local grip = CreateFrame("Frame", nil, frame)
grip:SetHeight(37)
grip:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -6)
grip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -39, -6)
grip:EnableMouse(true)
grip:RegisterForDrag("LeftButton")
grip:SetScript("OnDragStart", function() frame:StartMoving() end)
grip:SetScript("OnDragStop", function()
    frame:StopMovingOrSizing()
    local x, y = frame:GetCenter()
    local centerX, centerY = UIParent:GetCenter()
    if x and y and centerX and centerY then
        OctoRadioSettings.x = x - centerX
        OctoRadioSettings.y = y - centerY
    end
end)

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -5, -5)
close:SetScript("OnClick", function() frame:Hide() end)
table.insert(UISpecialFrames, "OctoRadioWindow")

local function label(parent, text, template, x, y)
    local font = parent:CreateFontString(nil, "OVERLAY", template)
    font:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    font:SetText(text)
    font:SetJustifyH("LEFT")
    return font
end

label(grip, "Azeroth Listen Along", "GameFontNormalLarge", 13, -9)
local status = label(frame, "", "GameFontHighlight", 25, -49)
local instruction = label(frame, "", "GameFontHighlightSmall", 25, -72)
instruction:SetWidth(340)
instruction:SetHeight(30)
instruction:SetJustifyV("TOP")

local field = CreateFrame("EditBox", "OctoRadioInvite", frame, "InputBoxTemplate")
field:SetPoint("TOPLEFT", frame, "TOPLEFT", 32, -105)
field:SetWidth(326)
field:SetHeight(24)
field:SetAutoFocus(false)
field:SetMaxLetters(512)
field:SetFontObject(GameFontHighlightSmall)
field:SetScript("OnEscapePressed", function() field:ClearFocus() end)
field:SetScript("OnEnterPressed", function()
    if not following then host(field:GetText()) end
    field:ClearFocus()
end)

local function button(text, width, x, y, onClick, parent, name)
    parent = parent or frame
    local control = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
    control:SetWidth(width)
    control:SetHeight(22)
    control:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    control:SetText(text)
    control:SetScript("OnClick", onClick)
    return control
end

local publish = button("Host", 104, 24, -134, function() host(field:GetText()) end)
local copy = button("Select link", 104, 24, -134, function()
    field:SetText(following.link)
    field:SetFocus()
    field:HighlightText()
end)
local endButton = button("Leave", 104, 135, -134, function()
    if hosting then stop() else leave() end
    field:ClearFocus()
    field:SetText("")
    refresh()
end)
local shareField = CreateFrame("EditBox", "AzerothListenAlongShareText", frame, "InputBoxTemplate")
shareField:SetPoint("TOPLEFT", frame, "TOPLEFT", 32, -163)
shareField:SetWidth(326)
shareField:SetHeight(24)
shareField:SetAutoFocus(false)
shareField:SetFontObject(GameFontHighlightSmall)
shareField:SetScript("OnEscapePressed", function() shareField:ClearFocus() end)
shareField:Hide()

local shareButton = button("Share invite", 110, 246, -134, function()
    if not hosting then return end
    shareField:SetText("/oradio join " .. UnitName("player"))
    shareField:Show()
    shareField:SetFocus()
    shareField:HighlightText()
    say("Press Ctrl+C, send the command to a friend, and ask them to run it in WoW.")
end, frame, "AzerothListenAlongShareButton")

label(frame, "Party and raid Jams", "GameFontNormal", 25, -200)
local rows, page = {}, 1
local more = button("More", 65, 299, -194, function() page = page + 1; refresh() end)
local empty = label(frame, "No invites received yet.", "GameFontDisableSmall", 27, -229)
for i = 1, 4 do
    local row = button("", 340, 25, -218 - (i - 1) * 24, function() join(this.hostName) end)
    rows[i] = row
end

local radioButton = button("Live radio", 105, 246, -134, function() SlashCmdList.AZLIVE("") end)
local lastSession
refresh = function()
    if not frame:IsShown() then return end
    if following ~= lastSession then
        field:SetText(following and following.link or "")
        lastSession = following
    end
    if pending then
        status:SetText("Joining by name")
        instruction:SetText(note)
    elseif hosting then
        local count, names = 0, {}
        for key in pairs(listeners) do
            count = count + 1
            table.insert(names, roster[key])
        end
        for key, listener in pairs(directListeners) do
            if not listeners[key] then
                count = count + 1
                table.insert(names, listener.name)
            end
        end
        table.sort(names)
        local preview = table.concat(names, ", ", 1, math.min(count, 3))
        if count > 3 then preview = preview .. ", ..." end
        status:SetText(string.format("Hosting  |  %d following in WoW", count))
        if count > 0 then
            instruction:SetText(preview)
        else
            instruction:SetText(note)
        end
    elseif following then
        status:SetText("Following " .. following.name)
        instruction:SetText("Select the invite, press Ctrl+C, and open it in your browser.")
    else
        status:SetText(channel and "Ready  |  " .. channel or "Ready to host or join")
        instruction:SetText(note ~= "" and note or "Paste a Jam invite to host, or type /oradio join PlayerName.")
    end
    if following then publish:Hide(); copy:Show() else copy:Hide(); publish:Show() end
    if hosting or following then
        endButton:SetText(hosting and "Stop hosting" or "Leave board")
        endButton:Show()
    else
        endButton:Hide()
    end
    if hosting then
        radioButton:Hide()
        shareButton:Show()
    else
        radioButton:Show()
        shareButton:Hide()
        shareField:ClearFocus()
        shareField:Hide()
    end
    local ordered = {}
    local now = GetTime()
    for key, session in pairs(sessions) do
        if session.expires > now then table.insert(ordered, key) end
    end
    table.sort(ordered)
    local count = table.getn(ordered)
    if (page - 1) * 4 >= count then page = 1 end
    if count > 4 then more:Show() else more:Hide() end
    if count == 0 then empty:Show() else empty:Hide() end
    for i = 1, 4 do
        local session = sessions[ordered[(page - 1) * 4 + i]]
        local row = rows[i]
        if session then
            row.hostName = session.name
            row:SetText("Join " .. session.name)
            row:Show()
        else
            row:Hide()
        end
    end
end
frame:SetScript("OnShow", function() refresh() end)
frame:Hide()

local intro = CreateFrame("Frame", "AzerothListenAlongIntro", UIParent)
intro:SetWidth(470)
intro:SetHeight(398)
intro:SetPoint("CENTER", UIParent, "CENTER", 0, 70)
intro:SetFrameStrata("FULLSCREEN_DIALOG")
intro:SetBackdrop(backdrop)
intro:EnableMouse(true)
intro:Hide()
table.insert(UISpecialFrames, "AzerothListenAlongIntro")

label(intro, "Welcome to Azeroth Listen Along", "GameFontNormalLarge", 25, -24)
local function introStep(title, description, y, height)
    label(intro, title, "GameFontNormal", 25, y)
    local details = label(intro, description, "GameFontHighlightSmall", 25, y - 18)
    details:SetWidth(420)
    details:SetHeight(height)
    details:SetJustifyV("TOP")
end
introStep("What this addon does",
    "Use /aradio for live HTTP radio inside WoW. For Spotify Jam, follow the steps below. Spotify plays the music on your device.",
    -55, 33)
introStep("1. Get your Jam link in Spotify",
    "Desktop: Right-click a song or playlist, choose Start a Jam, then Invite > Share link. Copy that invite.\nMobile: Open the device picker, tap Start a Jam, then Invite > Share link. Send the link to your PC if needed.",
    -112, 62)
introStep("2. Host in WoW and share your invite",
    "Type /oradio, paste the Spotify link into the box, and click Host. Click Share invite, then press Ctrl+C. Send the copied /oradio join command to your friends. Keep WoW and the Jam open.",
    -196, 46)
introStep("3. Join from WoW",
    "Run the host's command. Click Select link, press Ctrl+C, and paste the link into your browser. Open it in Spotify, choose remote listening, and click Join. Both players need the addon and Spotify Premium for remote listening. No WoW party is needed.",
    -267, 66)

intro:SetScript("OnHide", function()
    if type(OctoRadioSettings) ~= "table" then OctoRadioSettings = {} end
    OctoRadioSettings.introVersion = 2
end)
button("Open addon", 104, 183, -357, function()
    intro:Hide()
    frame:Show()
end, intro, "AzerothListenAlongIntroContinue")

events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_LOGOUT")
events:RegisterEvent("PARTY_MEMBERS_CHANGED")
events:RegisterEvent("RAID_ROSTER_UPDATE")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:SetScript("OnEvent", function()
    if event == "CHAT_MSG_ADDON" then
        onMessage(arg1, arg2, arg3, arg4)
    elseif event == "CHAT_MSG_WHISPER" then
        onWhisper(arg1, arg2)
    elseif event == "PLAYER_LOGIN" then
        player = string.lower(UnitName("player"))
        if type(OctoRadioSettings) ~= "table" then OctoRadioSettings = {} end
        if type(OctoRadioSettings.x) == "number" and type(OctoRadioSettings.y) == "number" then
            frame:ClearAllPoints()
            frame:SetPoint("CENTER", UIParent, "CENTER", OctoRadioSettings.x, OctoRadioSettings.y)
        end
        updateRoster()
        if OctoRadioSettings.introVersion ~= 2 then intro:Show() end
    elseif event == "PLAYER_LOGOUT" then
        stop()
        leave()
    elseif player then
        updateRoster()
        refresh()
    end
end)

events:SetScript("OnUpdate", function()
    local now = GetTime()
    if now < lastTick then return end
    lastTick = now + 1
    local changed
    for i = 1, 2 do
        local closure = table.remove(closures)
        if not closure then break end
        whisper(closure.name, "Ended " .. closure.id)
    end
    if pending and now >= pending.expires then
        pending = nil
        note = "No Jam reply. Check the name and that the host is online and hosting."
        say(note)
        changed = true
    end
    for key, session in pairs(sessions) do
        if now >= session.expires then sessions[key] = nil; changed = true end
    end
    for key, expiry in pairs(listeners) do
        if now >= expiry then listeners[key] = nil; changed = true end
    end
    if following and not following.direct and not sessions[following.key] then
        following = nil
        note = "Host timed out. Select their Jam when it reappears."
        changed = true
    end
    if channel then
        if hosting and now >= nextHost then announce() end
        if following and not following.direct and now >= nextListener then presence("J") end
    end
    if changed then refresh() end
end)

SLASH_OCTORADIO1 = "/oradio"
SlashCmdList["OCTORADIO"] = function(input)
    local _, _, command, value = string.find(input or "", "^%s*(%S*)%s*(.-)%s*$")
    command = string.lower(command)
    if command == "" then
        if frame:IsShown() then frame:Hide() else frame:Show() end
    elseif command == "help" then intro:Show()
    elseif command == "show" then frame:Show()
    elseif command == "hide" then frame:Hide()
    elseif command == "host" then
        if value == "" and not following then value = field:GetText() end
        host(value)
    elseif command == "join" and value ~= "" then join(value)
    elseif command == "leave" then
        if following or pending then leave(); refresh() else say("You are not following a host.") end
    elseif command == "stop" then
        if hosting then stop(); field:SetText(""); refresh() else say("You are not hosting.") end
    elseif command == "volume" or command == "mute" then
        say("Use Spotify or your system volume controls.")
    elseif command == "debug" then
        say(string.format("1.4.0-beta2 | addon chat %s | scope %s | mode %s | sent %d | updates received %d",
            type(SendAddonMessage), channel or "none", hosting and "host" or following and "follow" or "idle",
            sent, received))
    else
        say("/oradio [show, hide, help, host [invite], join PlayerName, leave, stop, volume, debug]")
    end
end
