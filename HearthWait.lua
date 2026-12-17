-- AetherGuide/HearthWait.lua
-- Hearth cooldown in the route (4.5). Smart travel (Travel.lua) uses your
-- Hearthstone when it's ready. When it's still cooling down but waiting for
-- it would get you to the step sooner than going now, a line under the step
-- says so, and names the next few route steps close to you that you can do
-- right now while it cools down. Nothing is reordered for you: the line only
-- points them out (click them in the step list, or let smart order pick).
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local HW = {}
Engine.HearthWait = HW

HW.MIN_GAIN = 120     -- seconds waiting for the hearth must save
HW.MAX_WAIT = 30 * 60 -- longest cooldown worth talking about
HW.NEAR = 250         -- yards: a later step this close to you counts as nearby
HW.LOOKAHEAD = 20     -- steps ahead to look for nearby ones
HW.MAX_LISTED = 3

Engine:RegisterSetting({
    key = "hearthWait", section = "travel", default = true,
    label = "Hearthstone cooldown advice",
    tooltip = "When waiting for your Hearthstone gets you to the step sooner than going now, say so, and point out route steps near you to do while it cools down.",
})

local HEARTHSTONE_ITEM = 6948

-- Seconds until the Hearthstone is ready (0 when ready), or nil with none in your bags.
function HW.CooldownLeft()
    local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(HEARTHSTONE_ITEM))
        or (GetItemCount and GetItemCount(HEARTHSTONE_ITEM)) or 0
    if count < 1 then return nil end
    local getCd = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
    if not getCd then return nil end
    local start, duration = getCd(HEARTHSTONE_ITEM)
    start, duration = Engine.Plain(start), Engine.Plain(duration)
    if not start or start == 0 or not duration or duration == 0 then return 0 end
    return math.max(0, start + duration - (GetTime and GetTime() or 0))
end

local function Copy(t) local c = {}; for k, v in pairs(t) do c[k] = v end; return c end

-- Is waiting for the hearth worth it? Pure apart from Travel:Plan.
-- Returns { wait, hearthCost (wait included), goCost } or nil.
function HW.Advice(start, goal, ctx, spot, left)
    local T = Engine.Travel
    if not (T and start and goal and spot and left) or left <= 0 or left > HW.MAX_WAIT then return nil end
    local without = Copy(ctx); without.hearth = nil
    local go = T:Plan(start, goal, without)
    local goCost = go and go.cost
    if not goCost then
        local d = T.Dist(start, goal)
        local speed = (ctx.speed and ctx.speed > 0) and ctx.speed or T.constants.RUN_SPEED
        goCost = d and d / speed
    end
    -- No known time the other way (another continent, no path): nothing to compare.
    if not goCost or goCost ~= goCost or goCost == math.huge then return nil end
    local with = Copy(ctx); with.hearth = spot
    local plan = T:Plan(start, goal, with)
    if not plan then return nil end
    local used = false
    for _, leg in ipairs(plan.legs) do if leg.kind == "hearth" then used = true end end
    if not used then return nil end
    local hearthCost = plan.cost + left
    if hearthCost + HW.MIN_GAIN > goCost then return nil end
    return { wait = left, hearthCost = hearthCost, goCost = goCost }
end

-- Later route steps near you that you can do now: { idx ... }.
function HW.NearbySteps(guide, idx, me)
    local out = {}
    if not (guide and idx and me) then return out end
    local onQuest = C_QuestLog and C_QuestLog.IsOnQuest
    local ready = C_QuestLog and (C_QuestLog.ReadyForTurnIn or C_QuestLog.IsComplete)
    for i = idx + 1, math.min(#guide.steps, idx + HW.LOOKAHEAD) do
        local s = guide.steps[i]
        local doable = false
        if s.questId and not Engine.IsStepDone(Engine, guide, i) then
            if s.action == "ACCEPT" then
                doable = Engine:QuestAvailability(s, guide) == "ok" and not (onQuest and onQuest(s.questId))
            elseif s.action == "COMPLETE" then
                doable = onQuest and onQuest(s.questId) and not (ready and ready(s.questId))
            elseif s.action == "TURNIN" then
                doable = ready and ready(s.questId) or false
            end
        end
        if doable then
            local cont, x, y = Engine:GetStepWorldPos(s)
            local d = cont and Engine.Travel.Dist(me, { cont = cont, x = x, y = y })
            if d and d <= HW.NEAR then
                out[#out + 1] = i
                if #out >= HW.MAX_LISTED then break end
            end
        end
    end
    return out
end

local function Duration(s)
    if Engine.Guidance and Engine.Guidance.Duration then return Engine.Guidance.Duration(s) end
    if s ~= s or s == math.huge or s == -math.huge then s = 0 end
    return ("%d min"):format(math.floor(s / 60 + 0.5))
end

local cache = { at = -100 }
function HW:Line(step, guide, idx)
    if not (step and Engine:GetSetting("hearthWait")) then return nil end
    if Engine.IsHardcoreProfile and Engine:IsHardcoreProfile() then return nil end
    local T = Engine.Travel
    if not (T and T:Enabled()) or (UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))) then return nil end
    local now = GetTime and GetTime() or 0
    if cache.step == step and now - cache.at < 2 then return cache.line end
    local line
    local left = HW.CooldownLeft()
    local me = T:PlayerWorld()
    local cont, x, y = Engine:GetStepWorldPos(step)
    if left and left > 0 and me and cont then
        local ok, ctx = pcall(T.Context, T)
        local a = ok and ctx and HW.Advice(me, { cont = cont, x = x, y = y }, ctx, T:HearthSpot(), left)
        if a then
            line = (L["Your Hearthstone is ready in %s, and waiting for it gets you there sooner (about %s against %s)."]):format(
                Duration(a.wait), Duration(a.hearthCost), Duration(a.goCost))
            local near = HW.NearbySteps(guide, idx, me)
            if #near == 1 then
                line = line .. " " .. (L["Step %d is close by: do it while you wait."]):format(near[1])
            elseif #near > 1 then
                local list = {}
                for i, n in ipairs(near) do list[i] = tostring(n) end
                line = line .. " " .. (L["Steps %s are close by: do them while you wait."]):format(table.concat(list, ", "))
            end
            line = AetherGuide:ThemeText("|cff7fd1ff") .. line .. "|r"
        end
    end
    cache.step, cache.at, cache.line = step, now, line
    return line
end

Engine:RegisterNoteLine("hearthWait", function(step, guide, idx) return HW:Line(step, guide, idx) end, 18)
