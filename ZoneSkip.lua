-- AetherGuide/ZoneSkip.lua
-- Hardcore zone skip (4.5): on a hardcore character, when the route takes
-- you into a new zone, a line in chat names the zone's most dangerous quests
-- on your route (the ones the danger score, StepDanger.lua, rates high:
-- elites, monsters well above you, group quests, dungeons) and suggests
-- skipping them. Nothing is skipped unless you ask:
--   /ag hcskip        lists them for the zone you're in
--   /ag hcskip all    skips every step of those quests
--   /ag hcskip undo   brings back what it skipped
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local ZS = {}
Engine.ZoneSkip = ZS

ZS.LOOK = 200     -- steps looked ahead in the zone
ZS.SHOW = 3       -- quests named in the chat line

Engine:RegisterSetting({
    key = "hardcoreZoneSkip", section = "safety", default = true,
    label = "Suggest skipping a zone's riskiest quests (Hardcore)",
    tooltip = "On a hardcore character, when the route enters a new zone, name its most dangerous quests on your route and suggest skipping them (/ag hcskip).",
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

local function Hardcore()
    local SW = Engine.SafeWay
    return SW and SW.IsHardcore and SW:IsHardcore() or false
end

local function QuestName(guide, q)
    local SC = Engine.SkipChain
    return SC and SC.QuestName and SC.QuestName(guide, q) or ("#" .. tostring(q))
end

-- The high-danger quests ahead in the zone of step idx:
-- { { questId, name, why, steps = { idx, ... } } }, in route order.
function ZS:Risky(guide, idx)
    local SD = Engine.StepDanger
    local out, byQuest = {}, {}
    if not (SD and guide and guide.steps and guide.steps[idx]) then return out end
    local zone = guide.steps[idx].zoneMapId
    for i = idx, math.min(#guide.steps, idx + ZS.LOOK) do
        local s = guide.steps[i]
        if s.zoneMapId == zone and s.questId and Engine:IsStepApplicable(s) and not Engine:IsStepSkipped(guide.id, i)
            and not Engine.IsStepDone(Engine, guide, i) then
            local q = byQuest[s.questId]
            if not q then
                local rating, _, why = SD:Rate(s)
                q = { questId = s.questId, high = rating == "high", why = why, steps = {} }
                byQuest[s.questId] = q
                if q.high then out[#out + 1] = q end
            end
            q.steps[#q.steps + 1] = i
        end
    end
    for _, q in ipairs(out) do q.name = QuestName(guide, q.questId) end
    return out
end

local function Describe(q)
    local why = q.why and q.why[1]
    return why and ("%s (%s)"):format(q.name, why) or q.name
end

-- The chat line for a list. Pure on its input.
function ZS.Text(list)
    if #list == 0 then return nil end
    local parts = {}
    for i = 1, math.min(ZS.SHOW, #list) do parts[#parts + 1] = Describe(list[i]) end
    local more = #list > ZS.SHOW and (L[" and %d more"]):format(#list - ZS.SHOW) or ""
    return (L["Hardcore: the riskiest quests here are %s. Think about skipping them (/ag hcskip all)."]):format(
        table.concat(parts, ", ") .. more)
end

-- Entering a new zone on the route.
ZS.lastZone = nil
function ZS:OnStep(guide, idx)
    local s = guide and idx and guide.steps[idx]
    if not s or not s.zoneMapId then return nil end
    local key = tostring(guide.id) .. ":" .. tostring(s.zoneMapId)
    if key == self.lastZone then return nil end
    self.lastZone = key
    if not Engine:GetSetting("hardcoreZoneSkip") or not Hardcore() then return nil end
    local text = ZS.Text(self:Risky(guide, idx))
    if text then Say(text) end
    return text
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, _, idx)
    local G = Engine.Guidance
    if G and G.InCombat and G.InCombat() then return end
    ZS:OnStep(guide, idx)
end)

local function Skipped()
    local db = AetherGuideCharDB
    if not db then return {} end
    db.hardcoreZoneSkips = type(db.hardcoreZoneSkips) == "table" and db.hardcoreZoneSkips or {}
    return db.hardcoreZoneSkips
end

Engine:RegisterSlash("hcskip", function(rest)
    rest = (rest or ""):lower():match("^%s*(.-)%s*$")
    local _, idx, guide = Engine:GetActiveStep()
    if rest == "undo" then
        local mine = Skipped()
        local n = 0
        for gid, list in pairs(mine) do
            local skipped = AetherGuideCharDB.skippedSteps and AetherGuideCharDB.skippedSteps[gid]
            for _, i in ipairs(list) do
                if skipped and skipped[i] then skipped[i] = nil; n = n + 1 end
            end
            mine[gid] = nil
        end
        if Engine.InvalidateApplicableIndices then Engine:InvalidateApplicableIndices() end
        if Engine.EvaluateProgress then pcall(Engine.EvaluateProgress, Engine) end
        return Say((L["%d skipped steps are back on your route."]):format(n))
    end
    if not guide then return Say(L["No guide is active."]) end
    local list = ZS:Risky(guide, idx)
    if #list == 0 then return Say(L["no high-danger quests ahead in this zone (the data isn't complete)."]) end
    if rest == "all" then
        AetherGuideCharDB.skippedSteps = AetherGuideCharDB.skippedSteps or {}
        local skipped = AetherGuideCharDB.skippedSteps
        skipped[guide.id] = skipped[guide.id] or {}
        local mine = Skipped()
        mine[guide.id] = mine[guide.id] or {}
        local n = 0
        for _, q in ipairs(list) do
            for _, i in ipairs(q.steps) do
                skipped[guide.id][i] = true
                table.insert(mine[guide.id], i)
                n = n + 1
            end
        end
        if Engine.InvalidateApplicableIndices then Engine:InvalidateApplicableIndices() end
        if Engine.EvaluateProgress then pcall(Engine.EvaluateProgress, Engine) end
        return Say((L["skipped %d quests (%d steps). /ag hcskip undo brings them back."]):format(#list, n))
    end
    Say(L["the riskiest quests ahead in this zone:"])
    for _, q in ipairs(list) do AetherGuide.Out("  " .. Describe(q)) end
    AetherGuide.Out("  " .. L["/ag hcskip all skips them; /ag hcskip undo brings them back."])
end, L["hardcore: the riskiest quests ahead in this zone, and skipping them (/ag hcskip all, /ag hcskip undo)"])
