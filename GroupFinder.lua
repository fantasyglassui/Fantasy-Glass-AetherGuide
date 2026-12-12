-- AetherGuide/GroupFinder.lua
-- Finding a group (roadmap #70). When the current step needs a group (a
-- step with group = N, or groupSize, or an elite quest), the tracker note
-- offers a ready-made message, and /ag lfg puts it in your chat box for the
-- group-finding channel. It is never sent for you: you press Enter.
-- 4.5: dungeons too. /ag lfg <dungeon> (or plain /ag lfg in a dungeon
-- walkthrough) writes "LF2M The Deadmines (16-21), level 18", with the
-- dungeon's levels from the guide catalog; and an "LFG message" button above
-- the tracker (GroupBar.lua) does the same as /ag lfg on group steps.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GF = {}
Engine.GroupFinder = GF

Engine:RegisterSetting({
    key = "groupFinderHint", section = "party",
    label = "Group-finding message for group steps",
    tooltip = "On steps that need a group, show /ag lfg, which puts a ready-made message in your chat box (you send it yourself).",
    default = true,
})

GF.CHANNELS = { "LookingForGroup", "LFG", "World" }

-- How many players the step wants (nil when it's a solo step).
function GF:Size(step)
    if type(step) ~= "table" then return nil end
    local n = tonumber(step.group) or tonumber(step.groupSize)
    if n and n > 1 then return math.min(n, 5) end
    if step.group == true or step.elite == true then return 3 end
    return nil
end

local function QuestTitle(step)
    if step.questTitle or step.quest then return step.questTitle or step.quest end
    local id = tonumber(step.questId)
    if id and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local t = C_QuestLog.GetTitleForQuestID(id)
        if t then return t end
    end
    return nil
end

-- "LFM Hogger (Elwynn Forest), need 2, level 11"
function GF:Message(step)
    local size = self:Size(step)
    if not size then return nil end
    local title = QuestTitle(step) or (Engine.DescribeStep and Engine:DescribeStep(step)) or L["a group quest"]
    local zone = step.zone or (GetRealZoneText and GetRealZoneText())
    local inGroup = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    local need = math.max(1, size - math.max(1, inGroup))
    local level = UnitLevel and UnitLevel("player") or nil
    local msg = (L["LFM %s"]):format(title)
    if zone and zone ~= "" then msg = msg .. " (" .. zone .. ")" end
    msg = msg .. (L[", need %d"]):format(need)
    if level then msg = msg .. (L[", level %d"]):format(level) end
    return msg
end

-- The chat prefix for the first group channel you're in, else none.
function GF:ChannelPrefix()
    if not GetChannelName then return "" end
    for _, name in ipairs(self.CHANNELS) do
        local id = GetChannelName(name)
        if type(id) == "number" and id > 0 then return "/" .. id .. " " end
    end
    return ""
end

-- Puts the message in the chat box. Returns the text, or nil.
function GF:Open(step)
    local msg = self:Message(step or Engine:GetActiveStep())
    if not msg then return nil end
    local text = self:ChannelPrefix() .. msg
    if ChatFrame_OpenChat then ChatFrame_OpenChat(text) end
    return text
end

---------------------------------------------------------------------------
-- Dungeons (4.5)
---------------------------------------------------------------------------
-- Dungeons we know from walkthrough guides (loaded ones and the catalog's):
-- { name, min, max }, by name.
function GF:Dungeons()
    local out, seen = {}, {}
    local function add(g)
        if type(g) ~= "table" or g.kind ~= "walkthrough" then return end
        local name = g.dungeon or (tostring(g.title or ""):gsub(" walkthrough$", ""))
        if name == "" or seen[name] then return end
        seen[name] = true
        out[#out + 1] = { name = name, min = tonumber(g.minLevel), max = tonumber(g.maxLevel) }
    end
    for _, g in pairs(Engine.GetAllGuides and Engine:GetAllGuides() or {}) do add(g) end
    for _, g in pairs(Engine.AdaptiveCatalog or {}) do add(g) end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- The dungeon whose name has the text in it (an exact name wins).
function GF:FindDungeon(text)
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local hit
    for _, d in ipairs(self:Dungeons()) do
        local n = d.name:lower()
        if n == text or n == "the " .. text then return d end
        if not hit and n:find(text, 1, true) then hit = d end
    end
    return hit
end

-- "LF2M The Deadmines (16-21), level 18". Pure on its inputs.
function GF.DungeonMessage(d, inGroup, level)
    local need = math.max(1, 5 - math.max(1, inGroup or 1))
    local msg = (L["LF%dM %s"]):format(need, d.name)
    if d.min and d.max then msg = msg .. (" (%d-%d)"):format(d.min, d.max) end
    if level then msg = msg .. (L[", level %d"]):format(level) end
    return msg
end

function GF:OpenDungeon(d)
    local msg = GF.DungeonMessage(d, (GetNumGroupMembers and Engine.Plain(GetNumGroupMembers())) or 0,
        UnitLevel and Engine.Plain(UnitLevel("player")) or nil)
    local text = self:ChannelPrefix() .. msg
    if ChatFrame_OpenChat then ChatFrame_OpenChat(text) end
    return text
end

-- The dungeon of the walkthrough you're on, if you're on one.
function GF:CurrentDungeon()
    local g = Engine.GetActiveGuide and Engine:GetActiveGuide()
    if not (g and g.kind == "walkthrough") then return nil end
    local name = g.dungeon or (tostring(g.title or ""):gsub(" walkthrough$", ""))
    return self:FindDungeon(name) or { name = name, min = tonumber(g.minLevel), max = tonumber(g.maxLevel) }
end

do
    local def = {
        id = "lfg", order = 30, width = 96,
        label = function() return L["LFG message"] end,
        tooltip = function() return L["Put a group-finding message for this step in your chat box. You send it yourself."] end,
        shown = function()
            if not Engine:GetSetting("groupFinderHint") then return false end
            local step = Engine:GetActiveStep()
            local size = GF:Size(step)
            local have = (GetNumGroupMembers and Engine.Plain(GetNumGroupMembers())) or 0
            return size ~= nil and math.max(1, have) < size
        end,
        click = function() GF:Open() end,
    }
    -- GroupBar.lua loads after this file: it takes the button from the queue.
    if Engine.GroupBar then Engine.GroupBar:Add(def)
    else Engine.pendingGroupButtons = Engine.pendingGroupButtons or {}; table.insert(Engine.pendingGroupButtons, def) end
end

Engine:RegisterNoteLine("groupFinder", function(step)
    if not Engine:GetSetting("groupFinderHint") then return nil end
    local size = GF:Size(step)
    if not size then return nil end
    return AetherGuide:ThemeText((L["|cff8899aaGroup step (%d players): /ag lfg writes a message for the group channel.|r"]):format(size))
end, 85)

---------------------------------------------------------------------------
-- A group quest coming up (4.5): when one of the next few steps needs a
-- group, a line in chat (only you see it) with the ready-made message, once
-- per step, so you can look for help before you get there.
---------------------------------------------------------------------------
GF.AHEAD = 6 -- applicable steps to look through after the current one

Engine:RegisterSetting({
    key = "groupQuestAhead", section = "party", default = false,
    label = "Say when a group quest is coming up",
    tooltip = "When one of the next steps needs a group, a line in chat (only you see it) with a message you can paste to find help. /ag lfg puts it in your chat box.",
})

-- The next step that needs a group after idx (not done): step, index.
function GF:Upcoming(guide, idx)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or not idx then return nil end
    local seen = 0
    for i = idx + 1, #guide.steps do
        local s = guide.steps[i]
        if Engine:IsStepApplicable(s) then
            seen = seen + 1
            if seen > GF.AHEAD then break end
            if self:Size(s) and not (Engine.IsStepDone and Engine.IsStepDone(Engine, guide, i)) then return s, i end
        end
    end
    return nil
end

GF.told = {}
function GF:TellAhead()
    if not Engine:GetSetting("groupQuestAhead") then return nil end
    local step, idx, guide = Engine:GetActiveStep()
    if not step or not guide or self:Size(step) then return nil end
    local s, i = self:Upcoming(guide, idx)
    if not s then return nil end
    local key = tostring(guide.id) .. ":" .. i
    if self.told[key] then return nil end
    self.told[key] = true
    local msg = self:Message(s)
    if not msg then return nil end
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. (L["a group quest is coming up. To find help, paste: %s (/ag lfg puts it in your chat box)"]):format(msg))
    return msg
end
Engine:RegisterCallback("STEP_CHANGED", function() GF:TellAhead() end)

Engine:RegisterSlash("lfg", function(rest)
    local say = function(t) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. t) end
    if (rest or ""):match("%S") then
        local d = GF:FindDungeon(rest)
        if not d then return say((L["no dungeon called \"%s\" in your guides."]):format(rest:gsub("^%s+", ""))) end
        return GF:OpenDungeon(d)
    end
    if GF:Open() then return end
    local _, idx, guide = Engine:GetActiveStep()
    local ahead = GF:Upcoming(guide, idx)
    if ahead and GF:Open(ahead) then return end
    local d = GF:CurrentDungeon()
    if d then return GF:OpenDungeon(d) end
    say(L["this step doesn't need a group."])
end, "put a group-finding message for this step, or a dungeon (/ag lfg deadmines), in your chat box (you send it)")
