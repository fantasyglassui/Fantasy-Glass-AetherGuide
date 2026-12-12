-- AetherGuide/GuildHelp.lua
-- Guild help request (4.5): on a group quest step, an "Ask guild" button
-- (above the tracker) posts a short message to guild chat: which quest,
-- where, your level and how many more players you need. It's posted only
-- when you click; /ag ghelp puts the message in your chat box instead, for
-- you to send. After a post the button rests for a few minutes.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GH = {}
Engine.GuildHelp = GH

GH.REST = 300 -- seconds before the same quest can be posted again

Engine:RegisterSetting({
    key = "guildHelp", section = "party",
    label = "Ask your guild for help",
    tooltip = "On group quest steps, show an \"Ask guild\" button that posts the quest to guild chat. It's posted only when you click.",
    default = true,
    onChange = function() if Engine.GroupBar then Engine.GroupBar:Refresh() end end,
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Now() return (GetTime and GetTime()) or os.time() end
local function P(v) return Engine.Plain(v) end

-- How many players the step's quest wants, or nil for a solo step.
function GH.Size(step, guide)
    local GS, GF = Engine.GroupSize, Engine.GroupFinder
    local n = GS and GS:For(step, guide)
    if not n and GF then n = GF:Size(step) end
    return n
end

local function Members()
    if IsInGroup and not P(IsInGroup()) then return 1 end
    return math.max(1, (GetNumGroupMembers and P(GetNumGroupMembers())) or 1)
end

local function Title(step)
    local q = tonumber(step.questId)
    return (q and Engine:QuestTitle(q)) or step.questTitle or step.title or (Engine.DescribeStep and Engine:DescribeStep(step)) or L["a group quest"]
end

-- The chat message, or nil. Pure on its inputs.
function GH.Message(title, zone, level, need)
    if not title or not need or need < 1 then return nil end
    if zone and zone ~= "" then
        return (L["Anyone up for %s in %s? I'm level %d and need %d more."]):format(title, zone, level or 0, need)
    end
    return (L["Anyone up for %s? I'm level %d and need %d more."]):format(title, level or 0, need)
end

local postedAt = {} -- [questId or title] = time

-- What we'd post for the step you're on, and its key; nil when it isn't a
-- group step or the group is already big enough.
function GH:Current()
    local step, _, guide = Engine:GetActiveStep()
    if not step or (step.action ~= "ACCEPT" and step.action ~= "COMPLETE") then return nil end
    local size = GH.Size(step, guide)
    if not size then return nil end
    local need = size - Members()
    if need < 1 then return nil end
    local zone = step.zone or (GetRealZoneText and P(GetRealZoneText())) or nil
    local level = UnitLevel and P(UnitLevel("player")) or 0
    local msg = GH.Message(Title(step), zone, level, need)
    return msg, tostring(step.questId or Title(step))
end

function GH:CanPost()
    if Engine:GetSetting("guildHelp") == false then return false end
    if not (IsInGuild and P(IsInGuild())) then return false end
    local msg, key = self:Current()
    if not msg then return false end
    return not (postedAt[key] and Now() - postedAt[key] < self.REST)
end

-- Posts to guild chat (from a click only).
function GH:Post()
    local msg, key = self:Current()
    if not msg or not SendChatMessage then return false end
    postedAt[key] = Now()
    SendChatMessage(msg, "GUILD")
    return true, msg
end

if Engine.GroupBar then
    Engine.GroupBar:Add({
        id = "guildHelp", order = 20, width = 84,
        label = function() return L["Ask guild"] end,
        tooltip = function() return L["Post this group quest in guild chat to find helpers. It's posted only when you click."] end,
        shown = function() return GH:CanPost() end,
        click = function() GH:Post() end,
    })
end

Engine:RegisterSlash("ghelp", function()
    if not (IsInGuild and P(IsInGuild())) then return Say(L["You're not in a guild."]) end
    local msg = GH:Current()
    if not msg then return Say(L["this step doesn't need a group."]) end
    if ChatFrame_OpenChat then ChatFrame_OpenChat("/g " .. msg) else Say(msg) end
end, "put a guild message asking for help with this group quest in your chat box (you send it)")
