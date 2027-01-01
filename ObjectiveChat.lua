-- Public quest objective announcements. Only observed changes in the local
-- character's visible quest log can produce a message. No saved event history.
local E = AetherGuide
local L = E.L
local A = {}
E.ObjectiveChat = A
local key = "objectiveChatChannel"
local states, queue, latest = {}, {}, nil
local scheduled, draining, restricted, muted = false, false, false, false
local epoch = 0
local function reset()
    epoch = epoch + 1
    states, queue, latest = {}, {}, nil
    scheduled, draining = false, false
end

local function channel()
    if E.saveBlocked or (E.QuietChat and E.QuietChat:On()) then return end
    local choice = E:GetSetting(key)
    if choice == "SAY" or choice == "YELL" then return choice end
end

local function clean(s)
    if type(s) ~= "string" then return "" end
    -- Chat is plain text. Strip links, colors, texture markup and newlines.
    -- Lua 5.1 control and space classes depend on the host locale. Match ASCII
    -- controls and whole nonbreaking spaces without stripping UTF-8 continuation bytes.
    return (s:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
        :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "")
        :gsub("\194\160", " "):gsub("[%z\1-\32\127]+", " "):match("^ *(.-) *$"))
end
local function fit(s, bytes)
    if #s <= bytes then return s end
    local last = bytes - 3
    while last > 0 and s:byte(last + 1) >= 128 and s:byte(last + 1) < 192 do last = last - 1 end
    return s:sub(1, last) .. "..."
end
local function message(id, title, obj)
    local objective = clean(obj.text)
    if objective == "" then return end
    title = clean(title)
    if title == "" then title = "#" .. id end
    local prefix = "[AetherGuide] " .. L["Objective complete"] .. " - " .. fit(title, 70) .. ": "
    local count = ""
    if obj.have and obj.need and obj.need > 0 and obj.have >= obj.need
        and obj.need <= 1000000 and obj.have <= 1000000 then
        count = ("%d/%d"):format(obj.have, obj.need)
        if objective:find("%d+%s*/%s*%d+") and #prefix + #objective <= 240 then count = ""
        else count = " (" .. count .. ")" end
    end
    return prefix .. fit(objective, 240 - #prefix - #count) .. count
end

local function notice(item)
    E:Print(item.text .. "  " .. L["Use /ag announce post to prepare this message."])
end
local function blocked(_, addon, action)
    if addon ~= "AetherGuide" or type(action) ~= "string" or not action:find("SendChatMessage",1,true) then return end
    if latest and not restricted and channel() == latest.channel then
        restricted = true
        notice(latest)
    end
end
local function send(item)
    latest = item
    if restricted then return notice(item) end
    local fn = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
    local ok, result = pcall(fn, item.text, item.channel)
    if (not ok or result == false) and not restricted then
        -- Never retry via another channel or API after a client refusal.
        restricted = true
        notice(item)
    end
end
local function drain()
    if draining then return end
    local ch = channel()
    if not ch then reset(); return end
    while #queue > 0 do
        local item = table.remove(queue, 1)
        if item.channel == ch and states[item.id] == item.quest then
            draining = true
            local at = epoch
            send(item)
            if C_Timer and C_Timer.After then
                C_Timer.After(1.2, E:Guard("objective chat", function()
                    if at == epoch then draining = false; drain() end
                end))
            else
                draining = false
                queue = {}
            end
            return
        end
    end
end
local function scan()
    scheduled = false
    local ch = channel()
    if not ch then reset(); return end
    if not E.QuestLogTidy or not E.QuestMastery then return end
    local ok, log = pcall(E.QuestLogTidy.LogQuests, E.QuestLogTidy)
    if not ok or type(log) ~= "table" then return end
    local current = {}
    for _, row in ipairs(log) do
        local id = tonumber(E.Plain(row.questID))
        if id and id > 0 and not current[id] then
            local quest = states[id] or {}
            current[id] = quest
            local readable, objectives = pcall(E.QuestMastery.LogObjectives, id, row.index)
            if readable then
                for _, o in ipairs(objectives) do
                    local slot = o.index
                    local valid = o.have and o.need and o.need > 0 and o.have >= 0
                    if slot and (o.observed or valid) then
                        local done = o.done or (valid and o.have >= o.need) or false
                        local before = quest[slot]
                        if not before or before.kind ~= o.kind or before.need ~= o.need then
                            -- First sight, including completed objectives at login, is silent.
                            quest[slot] = { kind = o.kind, need = o.need, complete = done }
                        elseif done and not before.complete then
                            -- Latch once per objective until abandonment or turn-in.
                            before.complete = true
                            local text = message(id, E.Plain(row.title), o)
                            if text and #queue < 8 then
                                queue[#queue + 1] = { text = text, channel = ch, id = id, quest = quest }
                            end
                        end
                    end
                end
            end
        end
    end
    states = current
    drain()
end

local function dirty()
    if scheduled or E.saveBlocked then return end
    if not channel() then
        if not muted then reset(); muted = true end
        return
    end
    muted = false
    if not (C_Timer and C_Timer.After) then return scan() end
    scheduled = true
    local at = epoch
    C_Timer.After(0.15, E:Guard("objective chat", function()
        if at == epoch then scan() end
    end))
end
local function restart() reset(); dirty() end
local function forget(_, q)
    q = tonumber(E.Plain(q))
    if not q then return end
    states[q] = nil
    if latest and latest.id == q then latest = nil end
end
E:OnGameEvent("PLAYER_ENTERING_WORLD", "ObjectiveChat", restart)
E:OnGameEvent("PLAYER_LOGOUT", "ObjectiveChat", reset)
E:OnGameEvent("QUEST_LOG_UPDATE", "ObjectiveChat", dirty)
E:OnGameEvent("QUEST_WATCH_UPDATE", "ObjectiveChat", dirty)
E:OnGameEvent("QUEST_REMOVED", "ObjectiveChat", forget)
E:OnGameEvent("QUEST_TURNED_IN", "ObjectiveChat", forget)
E:OnGameEvent("QUEST_ACCEPTED", "ObjectiveChat", function(_, index, id)
    forget(nil, id or index)
    dirty()
end)
for _, event in ipairs({"ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN"}) do
    E:OnGameEvent(event, "ObjectiveChat", blocked)
end
E:RegisterCallback("SETTING_CHANGED", function(k)
    if k == key or k == "chatHelpers" or k == "streamerMode" then restart() end
end)
E:RegisterSetting({
    key = key, section = "quests", default = "SAY",
    label = L["Objective announcements"],
    tooltip = L["Announce completed quest objectives publicly. Say reaches nearby players. Yell reaches farther."],
    choices = {
        {value = "SAY", label = "/say"}, {value = "YELL", label = "/yell"}, {value = "OFF", label = L["Off"]},
    },
})
function A:Status()
    local mode = E:GetSetting(key)
    local name = mode == "SAY" and "/say" or mode == "YELL" and "/yell" or L["Off"]
    if name ~= L["Off"] and not channel() then name = name .. " (" .. L["Off"] .. ")" end
    return L["Objective announcements"] .. " - " .. name
end
function A:Post()
    local open = ChatFrame_OpenChat or (ChatFrameUtil and ChatFrameUtil.OpenChat)
    if latest and latest.channel == channel() and open then
        open("/" .. latest.channel:lower() .. " " .. latest.text)
    else
        E:Print(L["No recent objective announcement."])
    end
end
E:RegisterSlash("announce", function(rest)
    local arg = (rest or ""):lower():match("^%s*(.-)%s*$")
    if arg == "post" then return A:Post() end
    if arg == "say" or arg == "yell" or arg == "off" then
        E:SetSetting(key, arg:upper())
    end
    E:Print(A:Status() .. "  /ag announce say | yell | off | post")
end, "public quest objective announcements /ag announce say||yell||off||post")
