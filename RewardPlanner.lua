-- AetherGuide/RewardPlanner.lua
-- Quest reward planner (roadmap #144): picks quest rewards across the whole
-- route, not one quest at a time.
--
-- The usual picker takes the best item for your class from each quest. That
-- can waste a choice: a sword now is worth little if the route hands you a
-- better sword two levels later, while the boots on offer would have lasted
-- ten. The planner looks down your route (this part and the parts after
-- it), and for each quest with a choice weighs every item you can use by how
-- much it beats what you'll be wearing in that slot, times how many levels it
-- lasts before the route offers something better for the same slot.
--
-- Possible rewards per quest come from the reward reference module
-- (AetherGuide_Rewards, possible items, not a promise of what the quest
-- offers); item stats from the game. A planned pick is only used when that
-- item is really among the choices on the quest window; otherwise the usual
-- picker (and your /ag prefer rules, which always win) decide.
--
-- /ag rewards builds the plan and lists it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RP = {}
Engine.RewardPlanner = RP

RP.MAX_QUESTS = 250 -- quests with a choice looked at down the route
RP.CAP = 60

Engine:RegisterSetting({
    key = "rewardPlanner", section = "gear", default = true,
    label = "Plan rewards across the route",
    tooltip = "Picks each quest reward knowing what the route gives you later, so a choice isn't spent on a slot you'll soon replace. /ag rewards plan shows the plan.",
})

-- Slot groups by equip location.
local GROUP = {
    INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CHEST = "chest",
    INVTYPE_ROBE = "chest", INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet",
    INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands", INVTYPE_FINGER = "finger", INVTYPE_TRINKET = "trinket",
    INVTYPE_CLOAK = "back", INVTYPE_2HWEAPON = "mainhand", INVTYPE_WEAPONMAINHAND = "mainhand",
    INVTYPE_WEAPON = "mainhand", INVTYPE_WEAPONOFFHAND = "offhand", INVTYPE_SHIELD = "offhand",
    INVTYPE_HOLDABLE = "offhand", INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged",
    INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged",
}
RP.GROUP = GROUP
-- Inventory slots per group (the weaker of two counts).
local SLOT_IDS = { head = { 1 }, neck = { 2 }, shoulder = { 3 }, chest = { 5 }, waist = { 6 }, legs = { 7 },
    feet = { 8 }, wrist = { 9 }, hands = { 10 }, finger = { 11, 12 }, trinket = { 13, 14 }, back = { 15 },
    mainhand = { 16 }, offhand = { 17 }, ranged = { 18 } }

---------------------------------------------------------------------------
-- The plan (pure, tested)
---------------------------------------------------------------------------
-- quests = { { id, level, items = { { id, slot, score, req }, ... } }, ... } in
-- route order; current = { [slot] = score now }. Returns { [questId] = itemId }
-- and the details { [questId] = { item, gain, lasts } }.
function RP.Plan(quests, current, cap)
    cap = cap or RP.CAP
    local cur, plan, why = {}, {}, {}
    for k, v in pairs(current or {}) do cur[k] = v end
    for qi, q in ipairs(quests) do
        local best, bestValue, bestGain, bestLasts
        for _, it in ipairs(q.items) do
            if it.score and it.slot then
                local gain = it.score - (cur[it.slot] or 0)
                if gain > 0 then
                    -- Levels until a later quest offers better for this slot.
                    local untilLevel = cap
                    for k = qi + 1, #quests do
                        local later = quests[k]
                        for _, o in ipairs(later.items) do
                            if o.slot == it.slot and o.score and o.score > it.score then untilLevel = later.level; break end
                        end
                        if untilLevel ~= cap then break end
                    end
                    local lasts = math.max(1, untilLevel - math.max(q.level, it.req or 0))
                    local value = gain * lasts
                    if not bestValue or value > bestValue then best, bestValue, bestGain, bestLasts = it, value, gain, lasts end
                end
            end
        end
        if best then
            plan[q.id] = best.id
            why[q.id] = { item = best, gain = bestGain, lasts = bestLasts }
            cur[best.slot] = best.score
        end
    end
    return plan, why
end

---------------------------------------------------------------------------
-- Reading the route and the items
---------------------------------------------------------------------------
local function Index()
    if not Engine.GuideRewardIndex and Engine.ReferenceWorld and Engine.ReferenceWorld.Load then
        pcall(Engine.ReferenceWorld.Load, Engine.ReferenceWorld, "AetherGuide_Rewards")
    end
    return Engine.GuideRewardIndex or {}
end

local function Class() return UnitClass and select(2, UnitClass("player")) or "WARRIOR" end
local function Level() return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0) end

-- { id, slot, score, req } for an item, or nil (pending = true when the
-- game hasn't loaded it yet).
local function ItemFor(itemId, classFile)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local name, link, _, _, req, _, _, _, equipLoc = get(itemId)
    if not link then
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemId) end
        return nil, true
    end
    local slot = GROUP[equipLoc or ""]
    if not slot then return nil end
    local score = Engine:ScoreItemForClass(link, classFile, math.max(Level(), tonumber(req) or 0))
    if not score or score <= 0 then return nil end
    return { id = itemId, slot = slot, score = score, req = tonumber(req) or 0, name = name, link = link }
end

-- What you wear now, scored by slot group.
function RP.CurrentScores(classFile)
    local out = {}
    for group, ids in pairs(SLOT_IDS) do
        local low
        for _, s in ipairs(ids) do
            local link = GetInventoryItemLink and GetInventoryItemLink("player", s)
            local score = link and Engine:ScoreItemForClass(link, classFile, Level()) or 0
            if not low or (score or 0) < low then low = score or 0 end
        end
        out[group] = low or 0
    end
    return out
end

-- The quests with a choice down the route, in order, with the level you'll
-- likely be: { id, level, items }. Also returns how many items aren't loaded.
function RP:RouteQuests()
    local guide = Engine:GetActiveGuide()
    if not guide then return {}, 0 end
    local _, idx = Engine:GetActiveStep()
    local index, classFile, level = Index(), Class(), Level()
    local out, pending, seen = {}, 0, {}
    local g, from = guide, idx or 1
    local guides = 0
    while g and guides < 12 and #out < self.MAX_QUESTS do
        guides = guides + 1
        local pickLevel = {}
        for _, i in ipairs(Engine:GetUpcomingSteps(g, from, 5000, 5000)) do
            local s = g.steps[i]
            if s.action == "ACCEPT" and s.questId then pickLevel[s.questId] = tonumber(s.minLevel) end
            if s.action == "TURNIN" and s.questId and not seen[s.questId] then
                seen[s.questId] = true
                local ids = index[s.questId]
                if type(ids) == "table" and #ids >= 2 then
                    local items = {}
                    for _, itemId in ipairs(ids) do
                        local it, wait = ItemFor(itemId, classFile)
                        if it then items[#items + 1] = it elseif wait then pending = pending + 1 end
                    end
                    local lvl = math.max(level, pickLevel[s.questId] or tonumber(g.minLevel) or level)
                    out[#out + 1] = { id = s.questId, level = lvl, items = items, guide = g.id, idx = i }
                end
            end
        end
        local nextId = g.nextGuideId
        g, from = nextId and Engine:GetGuide(nextId), 1
        if g and g.id == guide.id then break end
    end
    return out, pending
end

function RP:Build()
    local quests, pending = self:RouteQuests()
    local plan, why = RP.Plan(quests, RP.CurrentScores(Class()))
    if AetherGuideCharDB then AetherGuideCharDB.rewardPlan = plan end
    self.why, self.quests = why, quests
    return plan, why, quests, pending
end

function RP:Planned(questId)
    local plan = AetherGuideCharDB and AetherGuideCharDB.rewardPlan
    return plan and plan[tonumber(questId) or 0]
end

---------------------------------------------------------------------------
-- Using the plan on the quest window
---------------------------------------------------------------------------
local function LinkId(link)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local id = get and get(link)
    return tonumber(id) or tonumber(tostring(link or ""):match("item:(%d+)"))
end

-- Index of the planned item among the choices, or nil.
function RP:PickFromPlan(numChoices)
    if not Engine:GetSetting("rewardPlanner") or not GetQuestID then return nil end
    local want = self:Planned(GetQuestID())
    if not want then return nil end
    for i = 1, numChoices do
        local link = GetQuestItemLink and GetQuestItemLink("choice", i)
        if link and LinkId(link) == want then return i end
    end
    return nil
end

local usual = Engine.PickBestReward
if usual then
    function Engine:PickBestReward(numChoices)
        if not numChoices or numChoices < 2 then return usual(self, numChoices) end
        -- Your own rules always win.
        local rules = self.RewardRules and self:GetSetting("useRewardRules") ~= false and self.RewardRules:List() or {}
        if #rules == 0 then
            local ok, pick = pcall(RP.PickFromPlan, RP, numChoices)
            if not ok then self:ReportError("reward planner", pick) elseif pick then return pick end
        end
        return usual(self, numChoices)
    end
end

Engine:RegisterCallback("ENGINE_READY", function()
    -- Logging in: after the first frame (Core.lua, AfterLoginQuiet).
    Engine:AfterLoginQuiet(function() if Engine:GetSetting("rewardPlanner") then pcall(RP.Build, RP) end end)
end)
local events = AetherGuide:EventFrame("RewardPlanner")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
events:SetScript("OnEvent", Engine:Guard("reward planner", function()
    if Engine:GetSetting("rewardPlanner") then RP:Build() end
end))

---------------------------------------------------------------------------
-- /ag rewards
---------------------------------------------------------------------------
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

Engine:RegisterSlash("rewards", function()
    local plan, why, quests, pending = RP:Build()
    local n = 0
    for _, q in ipairs(quests) do
        local w = why[q.id]
        if w then
            n = n + 1
            if n == 1 then Say(L["reward plan for the rest of your route:"]) end
            if n <= 15 then
                AetherGuide.Out(("  %s: %s (%s, lasts about %d levels)"):format(Engine:QuestTitle(q.id) or ("#" .. q.id),
                    w.item.link or w.item.name or ("#" .. w.item.id), w.item.slot, w.lasts))
            end
        end
    end
    if n == 0 then Say(L["no quest reward choices to plan on the rest of your route."]) end
    if n > 15 then AetherGuide.Out("  " .. (L["... and %d more."]):format(n - 15)) end
    if pending > 0 then AetherGuide.Out("  " .. (L["%d items are still loading from the game; run /ag rewards plan again in a moment."]):format(pending)) end
end, L["your reward plan for the rest of the route (/ag rewards plan); /ag rewards alone turns auto-picking on or off"])
