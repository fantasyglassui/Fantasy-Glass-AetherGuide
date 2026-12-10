-- AetherGuide/PartySplit.lua
-- Group split warning (4.5): a line under the step when your group is
-- drifting apart: members on your guide who are several steps away, members
-- on another guide, and members who don't have the quest your next step
-- needs. It uses what leveling together (Party.lua) already shares; for
-- members without AetherGuide the game is asked when it can say.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine or not Engine.Party then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Party = Engine.Party

local PS = {}
Engine.PartySplit = PS

PS.GAP = 3 -- steps apart before it counts as split

Engine:RegisterSetting({
    key = "partySplit", section = "party",
    label = "Warn when your group splits up",
    tooltip = "Under the step, say when group members are several steps away, on another guide, or don't have the quest your next step needs.",
    default = true,
})

-- Pure: who's away. members = Party.members; returns a list of phrases.
function PS.Apart(members, guideId, myIdx, gap)
    local names = {}
    for name in pairs(members) do names[#names + 1] = name end
    table.sort(names)
    local out = {}
    for _, name in ipairs(names) do
        local m = members[name]
        if m.action ~= "DONE" then
            if m.guideId ~= guideId then
                out[#out + 1] = (L["%s is on another guide"]):format(name)
            elseif myIdx and m.idx then
                local d = m.idx - myIdx
                if d >= (gap or PS.GAP) then out[#out + 1] = (L["%s is %d steps ahead"]):format(name, d)
                elseif -d >= (gap or PS.GAP) then out[#out + 1] = (L["%s is %d steps behind"]):format(name, -d) end
            end
        end
    end
    return out
end

-- The next step after idx that needs a quest in the log (do or hand in).
function PS.NextQuestStep(guide, idx)
    for i = idx + 1, #guide.steps do
        local s = guide.steps[i]
        if (not Engine.IsStepApplicable or Engine:IsStepApplicable(s)) and tonumber(s.questId)
            and (s.action == "COMPLETE" or s.action == "TURNIN") then
            return s, i
        end
        if s.action == "ACCEPT" and tonumber(s.questId) then return nil end -- they'd take it there
    end
    return nil
end

function PS:Line()
    if Engine:GetSetting("partySplit") == false or Engine:GetSetting("partySteps") == false then return nil end
    local step, idx, guide = Engine:GetActiveStep()
    if not (guide and idx) then return nil end
    if #Party:Units() == 0 then return nil end
    Party:Prune()
    local parts = PS.Apart(Party.members, guide.id, idx)
    local nextStep = PS.NextQuestStep(guide, idx)
    local qid = nextStep and tonumber(nextStep.questId)
    -- Only for a quest you have; the step you're on is the share bar's job.
    if qid and not (step and tonumber(step.questId) == qid)
        and C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(qid) then
        local missing = Party:Missing(qid)
        if #missing > 0 then
            local title = Engine:QuestTitle(qid) or L["Quest #%s"]:format(tostring(qid))
            parts[#parts + 1] = (L["%s doesn't have %s for your next step"]):format(table.concat(missing, ", "), title)
        end
    end
    if #parts == 0 then return nil end
    return AetherGuide:ThemeText("|cffff9966") .. L["Group split:"] .. "|r " .. table.concat(parts, "; ") .. "."
end

Engine:RegisterNoteLine("partySplit", function() return PS:Line() end, 79)
