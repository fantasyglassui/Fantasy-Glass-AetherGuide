-- AetherGuide/GuideTime.lua
-- "Under an hour" (roadmap 4.5 #19): a row on the dashboard's For you with
-- the guides at your level you can finish in one sitting. Only real numbers
-- count, in this order:
--   1. your own runs: the time each step of the guide took you (PaceLog.lua,
--      once it has timed 20 steps of it), times the steps you have left;
--   2. the route's own estimate, shipped with the guide pack (RouteData.lua's
--      paceEstimates), for the part you have left;
--   3. the guide's time at your class's pace (ClassTime.lua), only once it
--      has learned your class's pace from your own play.
-- A guide with none of these isn't listed. The picks show the same time.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GT = {}
Engine.GuideTime = GT

GT.ONE_SITTING = 60     -- minutes
GT.MIN_LOGGED = 20      -- steps your pace log needs before it counts
GT.SHOW = 4
GT.ICON = "Interface\\Icons\\INV_Misc_PocketWatch_02"

local function CharDB() return AetherGuideCharDB or {} end

-- Where you are in a guide: the step index, or nil when not started.
local function Progress(id)
    local idx = (CharDB().guideProgress or {})[id]
    if CharDB().activeGuideId == id then idx = CharDB().stepIndex or idx end
    return tonumber(idx)
end

-- The share of a guide left, 0-1, and the steps left (nil when unknown).
-- A loaded guide counts the steps that apply to you.
function GT.Left(e, routeSteps, indices)
    local idx = Progress(e.id)
    local g = e.guide or Engine:GetGuide(e.id)
    if g and type(g.steps) == "table" and #g.steps > 0 then
        if not idx then
            local ok, _, total = pcall(Engine.GetApplicableProgress, Engine, g, 1, indices)
            total = ok and tonumber(total) or #g.steps
            return 1, total
        end
        if idx > #g.steps then return 0, 0 end
        local ok, done, total = pcall(Engine.GetApplicableProgress, Engine, g, idx, indices)
        if ok and tonumber(total) and total > 0 then
            return math.max(0, total - done) / total, math.max(0, total - done)
        end
        return (#g.steps - idx + 1) / #g.steps, #g.steps - idx + 1
    end
    if not idx then return 1, routeSteps end
    if routeSteps and routeSteps > 0 then
        local left = math.max(0, routeSteps - idx + 1)
        return left / routeSteps, left
    end
    return nil, nil
end

-- The route's estimate for the whole guide: minutes, steps (or nil).
function GT.RouteTotal(id)
    local RD = Engine.RouteData
    local est = RD and RD.EstimateFor and RD:EstimateFor(id)
    if type(est) ~= "table" then return nil end
    local m, n = 0, 0
    for _, z in pairs(est) do
        if type(z) == "table" then m = m + (tonumber(z.m) or 0); n = n + (tonumber(z.n) or 0) end
    end
    if m <= 0 then return nil end
    return m, n > 0 and n or nil
end

-- Your own time a step in this guide (seconds), from the pace log, or nil.
function GT.YourStepSeconds(id)
    local PL = Engine.PaceLog
    local log = PL and PL.Log and PL.Log()
    local zones = type(log) == "table" and log[id]
    if type(zones) ~= "table" then return nil end
    local sec, steps = 0, 0
    for _, z in pairs(zones) do
        if type(z) == "table" then sec = sec + (tonumber(z.seconds) or 0); steps = steps + (tonumber(z.steps) or 0) end
    end
    if steps < GT.MIN_LOGGED or sec <= 0 then return nil end
    return sec / steps
end

-- About how long the rest of a guide takes you: minutes and where the
-- number comes from ("yours", "route" or "class"), or nil when nothing real
-- says. e = a dashboard entry (or a guide).
function GT.Estimate(e)
    if type(e) ~= "table" or not e.id then return nil end
    local routeMinutes, routeSteps = GT.RouteTotal(e.id)
    local share, left = GT.Left(e, routeSteps)
    if share == 0 then return nil end
    local per = GT.YourStepSeconds(e.id)
    if per and left then return per * left / 60, "yours" end
    if routeMinutes and share then return routeMinutes * share, "route" end
    local CT = Engine.ClassTime
    local g = e.guide or Engine:GetGuide(e.id)
    if CT and CT.Minutes and CT.Factor and CT:Factor() and g and type(g.steps) == "table" then
        local ok, minutes, learned = pcall(CT.Minutes, CT, g, Progress(e.id) or 1)
        if ok and learned and tonumber(minutes) and minutes > 0 then return minutes, "class" end
    end
    return nil
end

local function Format(minutes)
    if Engine.ClassTime and Engine.ClassTime.Format then return Engine.ClassTime.Format(minutes) end
    return ("%dm"):format(math.floor(minutes + 0.5))
end
GT.Format = Format

GT.SOURCES = {
    yours = L["From the time its steps took you."],
    route = L["From the route's own estimate."],
    class = L["At your class's pace, learned from your play."],
}

-- The row's guides: yours, at your level, not finished and not the one
-- you're on, that take an hour or less; quickest first.
function GT.Items(entries)
    local D = Engine.Dashboard
    local level = tonumber(Engine.Plain(UnitLevel and UnitLevel("player"))) or 1
    local active = CharDB().activeGuideId
    local list = {}
    for _, e in ipairs(entries or {}) do
        if e.owned and e.id ~= active and (not D or D.Fits(e, level)) then
            local _, _, finished = (D and D.StateOf or function() return nil, 0, false end)(e)
            if not finished then
                local minutes, source = GT.Estimate(e)
                if minutes and minutes > 0 and minutes <= GT.ONE_SITTING then
                    list[#list + 1] = { e = e, m = minutes, source = source }
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.m ~= b.m then return a.m < b.m end
        return tostring(a.e.title) < tostring(b.e.title)
    end)
    local out = {}
    for i = 1, math.min(#list, GT.SHOW) do
        local x = list[i]
        local e = x.e
        out[#out + 1] = {
            entry = e, icon = GT.ICON,
            text = ("%s  ·  %s"):format(e.title, Format(x.m)),
            tip = function()
                local lines = { { text = (L["About %s to finish."]):format(Format(x.m)), color = "gold" },
                                { text = GT.SOURCES[x.source] or "", color = "muted" } }
                local p = D and D.Preview and D.Preview(e)
                for _, l in ipairs(p and p.lines or {}) do lines[#lines + 1] = l end
                return e.title, lines
            end,
            click = function() if D then D:Press(e, D.Parts and D.Parts() and D.Parts().note) end end,
        }
    end
    return out
end

local D = Engine.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "hour", order = 20, head = L["Under an hour"], items = GT.Items })
    -- The picks show the same time (only when nothing else set one).
    if D.PickEstimate == nil then
        D.PickEstimate = function(e)
            local minutes = GT.Estimate(e)
            if minutes and minutes > 0 then return nil, (L["about %s"]):format(Format(minutes)) end
        end
    end
end
