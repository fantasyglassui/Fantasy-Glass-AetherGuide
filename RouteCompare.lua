-- AetherGuide/RouteCompare.lua
-- Route compare (4.0): /ag compare <route> [<other route>] puts two routes
-- side by side (the current one if you name only one): levels, steps,
-- quests, zones, the walking between steps and its time at your speed,
-- then their steps. The time is the running between step spots in straight
-- lines; flights, boats and the quest work itself aren't in it, so it's a
-- floor to compare with, not a promise.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local G = Engine.Guidance

local RC = {}
Engine.RouteCompare = RC

RC.JUMP = 1500 -- yards: a longer gap between steps is travel (flight, boat), not walking

-- Find a route by id or a part of its title.
function RC:Find(text)
    text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local all = Engine:GetAllGuides() or {}
    if all[text] then return all[text] end
    local found
    for id, g in pairs(all) do
        if tostring(g.title or ""):lower():find(text, 1, true) or tostring(id):lower():find(text, 1, true) then
            if not found or tostring(id) < tostring(found.id) then found = g end
        end
    end
    return found
end

-- Facts about a route. Pure apart from map positions.
function RC.Stats(guide)
    local st = { steps = #guide.steps, quests = 0, work = 0, zones = 0, yards = 0 }
    local quests, zones, prev = {}, {}, nil
    for _, s in ipairs(guide.steps) do
        if s.questId and s.questId > 0 and not quests[s.questId] then quests[s.questId] = true; st.quests = st.quests + 1 end
        if s.action == "COMPLETE" then st.work = st.work + 1 end
        local m = tonumber(s.zoneMapId)
        if m and m > 0 and not zones[m] then zones[m] = true; st.zones = st.zones + 1 end
        local cont, x, y = Engine:GetStepWorldPos(s)
        if cont then
            local here = { cont = cont, x = x, y = y }
            local d = G.Yards(prev, here)
            if d and d <= RC.JUMP then st.yards = st.yards + d end
            prev = here
        end
    end
    return st
end

function RC.Lines(guide, speed)
    local st = RC.Stats(guide)
    local lines = {
        Engine:ThemeText("|cffffd966") .. tostring(guide.title or guide.id) .. "|r",
        L["Levels %s"]:format(("%s-%s"):format(guide.minLevel or "?", guide.maxLevel or "?")),
        L["%d steps, %d quests"]:format(st.steps, st.quests),
        L["%d zones, %d steps of quest work"]:format(st.zones, st.work),
        L["Walking: about %s (%d yards)"]:format(G.Duration(st.yards / speed), math.floor(st.yards)),
        " ",
    }
    for i, s in ipairs(guide.steps) do
        lines[#lines + 1] = ("%d. %s"):format(i, (Engine.DescribeStep and Engine:DescribeStep(s)) or s.note or s.action)
    end
    return lines, st
end

function RC:Show(a, b)
    local speed = (Engine.Travel and Engine.Travel:Speed()) or 7
    local la, sa = RC.Lines(a, speed)
    local lb, sb = RC.Lines(b, speed)
    local w = G:ListWindow("AetherGuideRouteCompare", L["Compare routes"], 2)
    if w then
        w:SetColumns({ la, lb })
        w:SetButtons({ { L["Close"], function() w:Hide() end } })
        w:Show()
    end
    return sa, sb
end

Engine:RegisterSlash("compare", function(rest)
    rest = rest or ""
    local first, second = rest:match("^(.-)%s*,%s*(.+)$")
    local a, b
    if first then a, b = RC:Find(first), RC:Find(second)
    else a, b = Engine:GetActiveGuide(), RC:Find(rest) end
    if not a or not b then
        return G.Say(L["name a route to compare with yours, or two routes with a comma: /ag compare westfall, barrens"])
    end
    RC:Show(a, b)
    G.Say(L["walking times are straight lines between steps at your speed: flights, boats and the quest work aren't in them."])
end, L["two routes side by side: /ag compare <route>[, <other route>]"])
