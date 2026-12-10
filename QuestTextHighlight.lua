-- AetherGuide/QuestTextHighlight.lua
-- Quest text highlights (4.5): when a quest's text opens (taking it, or
-- reading it in the log's detail view), the places and creatures the route's
-- steps for that quest use are coloured in the text, so you can see at a
-- glance who to talk to and where to go. Names come from the steps:
--   mobs / objects / objectName / itemName       (written names)
--   npcId / npc / mobIds and the guidance data's quest monsters
--                                                (names from AetherGuide_NPC)
--   zoneMapId                                    (the game's map names)
-- Only the text in the quest window changes, and only its colour.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local Plain = Engine.Plain

local QH = {}
Engine.QuestTextHighlight = QH

QH.MIN_LEN = 4
QH.COLOR = "ffffd966"

Engine:RegisterSetting({
    key = "questTextHighlight", section = "quests", default = true,
    label = "Highlight names in quest text",
    tooltip = "In the quest window, colour the places and creatures your route uses for that quest.",
})

local function List(v)
    if v == nil then return {} end
    if type(v) == "table" then return v end
    return { v }
end

local function NpcName(id)
    local R = Engine.ReferenceWorld
    local n = R and R.NPC and R:NPC(id)
    return n and Plain(n.name) or nil
end

local function MapName(id)
    local info = tonumber(id) and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(tonumber(id))
    return info and Plain(info.name) or nil
end

-- Names the route uses for a quest (no repeats, longest first).
function QH.Names(questId)
    questId = tonumber(questId)
    if not questId then return {} end
    local seen, out = {}, {}
    local function add(name)
        name = Plain(name)
        if type(name) == "string" and #name >= QH.MIN_LEN and not seen[name] then
            seen[name] = true
            out[#out + 1] = name
        end
    end
    local steps = {}
    for _, e in ipairs(Engine:GetQuestRouteEntries(questId)) do steps[#steps + 1] = e.guide.steps[e.idx] end
    for _, s in ipairs(steps) do
        for _, v in ipairs(List(s.mobs)) do add(v) end
        for _, v in ipairs(List(s.objects)) do add(v) end
        add(s.objectName); add(s.itemName)
        for _, v in ipairs(List(s.mobIds)) do add(NpcName(v)) end
        if tonumber(s.npcId) then add(NpcName(s.npcId)) end
        if tonumber(s.npc) then add(NpcName(s.npc)) end
        add(MapName(s.zoneMapId))
    end
    local G = Engine.Guidance
    local d = #steps > 0 and G and G.Data and G:Data()
    for _, id in ipairs(d and d.questMobs and d.questMobs[questId] or {}) do add(NpcName(id)) end
    table.sort(out, function(a, b) if #a ~= #b then return #a > #b end return a < b end)
    return out
end

-- The text with each name coloured, whole words only, once colouring is in
-- place a name inside it is left alone. Pure.
function QH.Highlight(text, names, color)
    if type(text) ~= "string" or text == "" or #names == 0 then return text end
    color = color or QH.COLOR
    -- Cut the text into plain parts and parts already coloured.
    local parts = { { text = text, done = false } }
    for _, name in ipairs(names) do
        local nextParts = {}
        for _, p in ipairs(parts) do
            if p.done then
                nextParts[#nextParts + 1] = p
            else
                local s, pos = p.text, 1
                while true do
                    local a, b = s:find(name, pos, true)
                    if not a then break end
                    local before, after = s:sub(a - 1, a - 1), s:sub(b + 1, b + 1)
                    if before:match("[%w']") or after:match("%w") then
                        -- part of a longer word: keep looking after it
                        nextParts[#nextParts + 1] = { text = s:sub(pos, b), done = false, keep = true }
                    else
                        if a > pos then nextParts[#nextParts + 1] = { text = s:sub(pos, a - 1), done = false } end
                        nextParts[#nextParts + 1] = { text = "|c" .. color .. name .. "|r", done = true }
                    end
                    pos = b + 1
                end
                if pos <= #s then nextParts[#nextParts + 1] = { text = s:sub(pos), done = false } end
            end
        end
        -- Join neighbouring plain parts again.
        parts = {}
        for _, p in ipairs(nextParts) do
            local last = parts[#parts]
            if last and not last.done and not p.done then last.text = last.text .. p.text
            else parts[#parts + 1] = { text = p.text, done = p.done } end
        end
    end
    local out = {}
    for _, p in ipairs(parts) do out[#out + 1] = p.text end
    return table.concat(out)
end

local function Recolor(fontString, names)
    if not fontString or not fontString.GetText then return end
    local text = Plain(fontString:GetText())
    if type(text) ~= "string" or text:find("|c" .. QH.COLOR, 1, true) then return end
    local new = QH.Highlight(text, names)
    if new ~= text then fontString:SetText(new) end
end

-- Colour the quest window's text for this quest. Returns the names used.
function QH:Apply(questId)
    if not Engine:GetSetting("questTextHighlight") then return {} end
    local names = QH.Names(questId)
    if #names == 0 then return names end
    Recolor(_G.QuestInfoDescriptionText, names)
    Recolor(_G.QuestInfoObjectivesText, names)
    return names
end

local function CurrentQuest()
    local id = GetQuestID and Plain(GetQuestID())
    if tonumber(id) and tonumber(id) > 0 then return tonumber(id) end
    if C_QuestLog and C_QuestLog.GetSelectedQuest then
        id = Plain(C_QuestLog.GetSelectedQuest())
        if tonumber(id) and tonumber(id) > 0 then return tonumber(id) end
    end
end

-- After the game fills the quest window in.
if hooksecurefunc and _G.QuestInfo_Display then
    hooksecurefunc("QuestInfo_Display", Engine:Guard("questTextHighlight", function()
        local q = CurrentQuest()
        if q then QH:Apply(q) end
    end))
elseif CreateFrame then
    local events = AetherGuide:EventFrame("QuestTextHighlight")
    AetherGuide.SafeRegister(events, "QUEST_DETAIL")
    events:SetScript("OnEvent", Engine:Guard("questTextHighlight", function()
        local q = CurrentQuest()
        if q then QH:Apply(q) end
    end))
end
