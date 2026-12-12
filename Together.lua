-- AetherGuide/Together.lua
-- (roadmap, 4.0)
--   * Follow the leader: with "Follow the group leader" on, your tracker
--     goes to the step your group leader is on whenever you're both on the
--     same guide (uses the group step sharing in Party.lua).
--   * "What now?": /ag now <minutes> suggests what fits in the time you have:
--     how far along the route you'll get at your pace, finished quests to
--     hand in, and where to stop at an inn.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local TG = {}
Engine.Together = TG

TG.DEFAULT_STEPS_PER_HOUR = 30

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSetting({
    key = "followLeader", section = "party", default = false,
    label = "Follow the group leader",
    tooltip = "In a group, your tracker goes to the step your group leader is on whenever you're both on the same guide.",
})

---------------------------------------------------------------------------
-- Follow the leader
---------------------------------------------------------------------------
function TG:LeaderName()
    local Party = Engine.Party
    if not Party then return nil end
    for _, unit in ipairs(Party:Units()) do
        if UnitIsGroupLeader and AetherGuide.Plain(UnitIsGroupLeader(unit)) then
            local name, realm = UnitName(unit)
            name, realm = Engine.Plain(name), Engine.Plain(realm)
            if name then return (realm and realm ~= "") and (name .. "-" .. realm) or name end
        end
    end
    return nil
end

-- Where to go, or nil. Pure: leader's status, my guide id and step.
function TG.FollowTarget(leader, guideId, myIdx)
    if not leader or leader.guideId ~= guideId then return nil end
    local idx = tonumber(leader.idx)
    if not idx or idx < 1 or idx == myIdx then return nil end
    return idx
end

function TG:Follow()
    if not Engine:GetSetting("followLeader") then return false end
    local Party = Engine.Party
    local name = self:LeaderName()
    if not (Party and name) then return false end
    local _, idx, guide = Engine:GetActiveStep()
    if not guide then return false end
    local target = TG.FollowTarget(Party.members[name], guide.id, idx)
    if not target or not guide.steps[target] then return false end
    Engine:JumpToStep(target)
    return true
end

-- Comms keeps one handler per message kind, so follow the leader listens
-- for the party's own event instead of the "S" message.
Engine:RegisterCallback("PARTY_STATUS", function() TG:Follow() end)

---------------------------------------------------------------------------
-- "What now?"
---------------------------------------------------------------------------
TG.steps = { count = 0, since = nil }
local clock = function() return (Engine.Away and Engine.Away.Clock or GetTime or os.clock)() end

-- Steps an hour at your pace this session, or the default. Pure-ish.
function TG:StepsPerHour()
    local s = self.steps
    if s.since and s.count >= 5 then
        local hours = (clock() - s.since) / 3600
        if hours > 0.05 then return s.count / hours end
    end
    return TG.DEFAULT_STEPS_PER_HOUR
end

local lastIdx
Engine:RegisterCallback("STEP_CHANGED", function(guide, _, idx)
    if not idx then return end
    if lastIdx and idx > lastIdx then
        TG.steps.since = TG.steps.since or clock()
        TG.steps.count = TG.steps.count + (idx - lastIdx)
    end
    lastIdx = idx
end)

-- The step you'd reach in the given minutes, counting only steps that apply
-- to you; the step you're on is step 0. Pure: guide, from index, steps an
-- hour, minutes. Returns the step index and how many steps that is.
function TG.Reach(guide, fromIdx, perHour, minutes)
    local budget = math.floor(perHour * minutes / 60 + 0.5)
    local idx, n = fromIdx, 0
    for i = fromIdx + 1, #guide.steps do
        if n >= budget then break end
        if Engine:IsStepApplicable(guide.steps[i]) then
            idx, n = i, n + 1
        end
    end
    return idx, n
end

-- 7.0: the Adventure Director's best three things end the list.
local function DirectorLines(minutes)
    local AD = Engine.AdventureDirector
    if not (AD and AD.NowLines) then return end
    local ok, lines = pcall(AD.NowLines, AD, minutes, 3)
    if not (ok and type(lines) == "table" and #lines > 0) then return end
    AetherGuide.Out("  " .. L["Also worth doing now (/ag next says why):"])
    for _, l in ipairs(lines) do AetherGuide.Out("    " .. l) end
end

Engine:RegisterSlash("now", function(rest)
    local minutes = tonumber((rest or ""):match("%d+")) or 30
    local step, idx, guide = Engine:GetActiveStep()
    if not (step and guide) then
        Say(L["No guide is active."])
        return DirectorLines(minutes)
    end
    Say((L["with %d minutes:"]):format(minutes))
    local reach, n = TG.Reach(guide, idx, TG:StepsPerHour(), minutes)
    local note = Engine.GetStepNote and Engine:GetStepNote(guide.steps[reach], guide, reach) or guide.steps[reach].note or ""
    AetherGuide.Out("  " .. (L["About %d steps at your pace, to step %d: %s"]):format(n, reach, note))
    local F = Engine.FieldNotes
    if F then
        local _, ready = F.ReadyXP(F:FinishedQuests())
        if ready > 0 then AetherGuide.Out("  " .. (L["Hand in your %d finished quests first; it's quick experience."]):format(ready)) end
    end
    local Rest = Engine.Rest
    if Rest and Rest.NearestInn then
        local ok, inn = pcall(Rest.NearestInn, Rest)
        if ok and inn then AetherGuide.Out("  " .. Rest:InnLine(inn)) end
    end
    DirectorLines(minutes)
end, L["what fits in the time you have (/ag now 30)"])
