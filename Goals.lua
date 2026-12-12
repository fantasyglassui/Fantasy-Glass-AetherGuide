-- AetherGuide/Goals.lua
-- Several goals at once (5.0 #113): a level, a profession skill, an amount
-- of gold and items you want, planned together. Each goal shows how far you
-- are and its next step; the one furthest behind comes first, and goals that
-- the same activity serves are said together ("your route also levels
-- Mining: gathering detours are on").
--
--   /ag goals                    the plan
--   /ag goals level 40           reach level 40
--   /ag goals skill mining 150   Mining to 150
--   /ag goals gold 100           100 gold in your bags
--   /ag goals item 12345         get an item (its id, or shift-click it)
--   /ag goals clear [n]          remove goal n, or all of them
--   /ag goals milestones         the steps on the way to each goal (7.0, AdventurePlanning.lua)
--   /ag goals sessions [min]     your goal split into play sessions (7.0, AdventurePlanning.lua)
-- Your own goals and steps (5.0 #118):
--   /ag goals add <text>         a goal in your own words
--   /ag goals here <text>        the same, pinned to where you stand
--   /ag goals done <n>           tick goal n (or untick it)
--   /ag goals go <n>             point the arrow at goal n's spot
--   /ag mystep <text>            a step of your own after the current one:
--                                the tracker shows "Your step: ..." once
--                                you're past that step, until you tick it
--   /ag mystep done [n]          tick your step n (or the first)
--   /ag mystep                   your steps
-- Guides are never changed. Kept per character.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = E.Plain

local G = {}
E.Goals = G
G.MAX = 8

local function List()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.goals) ~= "table" then AetherGuideCharDB.goals = {} end
    return AetherGuideCharDB.goals
end
G.List = List

-- Parse "/ag goals ..." into a goal, or nil. Pure.
function G.Parse(rest)
    local raw = rest
    rest = tostring(rest or ""):lower()
    local lvl = rest:match("^%s*level%s+(%d+)")
    if lvl then lvl = tonumber(lvl); return (lvl >= 2 and lvl <= 60) and { kind = "level", target = lvl } or nil end
    local prof, skill = rest:match("^%s*skill%s+(.-)%s+(%d+)%s*$")
    if prof and skill then
        skill = tonumber(skill)
        if skill < 1 or skill > 300 then return nil end
        return { kind = "skill", what = prof:gsub("^%l", string.upper):gsub(" (%l)", function(c) return " " .. c:upper() end), target = skill }
    end
    local gold = rest:match("^%s*gold%s+(%d+)")
    if gold then return { kind = "gold", target = tonumber(gold) * 10000 } end
    local text = tostring(raw or ""):match("^%s*[Aa][Dd][Dd]%s+(.-)%s*$")
    if text and text ~= "" then return { kind = "text", text = text:sub(1, 120), target = 1 } end
    local item = rest:match("^%s*item%s+.-item:(%d+)") or rest:match("^%s*item%s+(%d+)")
    if item then return { kind = "item", what = tonumber(item), target = 1 } end
    return nil
end

-- How far a goal is: now, target, share (0-1). have: functions for the game.
function G.Progress(goal, have)
    local now
    if goal.kind == "level" then now = have.level()
    elseif goal.kind == "skill" then now = have.skill(goal.what) or 0
    elseif goal.kind == "gold" then now = have.money()
    elseif goal.kind == "item" then now = have.item(goal.what)
    elseif goal.kind == "text" then now = goal.done and 1 or 0 end
    now = now or 0
    return now, goal.target, math.min(1, now / math.max(1, goal.target))
end

local GATHER = { Mining = true, Herbalism = true, Skinning = true }

-- The next step for a goal (text), given the other goals (for doing two at once).
function G.Next(goal, goals)
    if goal.kind == "level" then
        for _, o in ipairs(goals) do
            if o.kind == "skill" and GATHER[o.what] then
                return (L["Follow your route; gathering detours level %s on the way."]):format(L[o.what] or o.what)
            end
        end
        return L["Follow your route (/ag now for the best thing nearby)."]
    elseif goal.kind == "skill" then
        if GATHER[goal.what] then return L["/ag gatherroute picks the gathering loop for your skill."] end
        return (L["/ag nextcraft %s and /ag shoplist %s."]):format(goal.what:lower(), goal.what:lower())
    elseif goal.kind == "gold" then
        -- 6.0: the gold goal planner (GoldPlans.lua) says how long it takes.
        local GP = E.GoldPlans
        local plan = GP and GP.NextText and GP:NextText(goal)
        return plan or L["/ag goldplan for today's best way to make it."]
    elseif goal.kind == "item" then
        local DD = E.DungeonData
        local src = DD and DD.Sources and DD:Sources(goal.what)[1]
        if src then return (L["It drops from %s."]):format(DD:SourceText(src)) end
        return L["/ag prices shows it if you've seen it on the auction house."]
    elseif goal.kind == "text" then
        local p = goal.point
        if type(p) == "table" and p.x and p.y then
            return (L["At %s%.1f, %.1f (/ag goals go %d points the arrow)."]):format(p.zone and (p.zone .. " ") or "", p.x * 100, p.y * 100, goal.n or 0)
        end
        return L["Your own goal: /ag goals done %d ticks it."]:format(goal.n or 0)
    end
end

local function Have()
    local B = E.Branches
    return {
        level = function() return (UnitLevel and UnitLevel("player")) or 1 end,
        skill = function(p) return B and B.GetProfessionSkill and B:GetProfessionSkill(p) end,
        money = function() return (GetMoney and GetMoney()) or 0 end,
        item = function(id) return GetItemCount and tonumber(Plain(GetItemCount(id, true))) or 0 end,
    }
end

local function Name(goal)
    if goal.kind == "level" then return (L["Level %d"]):format(goal.target)
    elseif goal.kind == "skill" then return ("%s %d"):format(L[goal.what] or goal.what, goal.target)
    elseif goal.kind == "gold" then return (L["%d gold"]):format(math.floor(goal.target / 10000))
    elseif goal.kind == "item" then
        local name = GetItemInfo and Plain(GetItemInfo(goal.what))
        return type(name) == "string" and name or ("#" .. goal.what)
    elseif goal.kind == "text" then return tostring(goal.text)
    end
end
G.Name = Name

-- The plan: open goals, the one furthest behind first. { { goal, now, share, next } }.
function G:Plan(have, goals)
    have, goals = have or Have(), goals or List()
    local rows = {}
    for i, goal in ipairs(goals) do
        goal.n = i
        local now, _, share = G.Progress(goal, have)
        rows[#rows + 1] = { goal = goal, now = now, share = share, next = share < 1 and G.Next(goal, goals) or nil }
    end
    table.sort(rows, function(a, b) return a.share < b.share end)
    return rows
end

-- More words for /ag goals from other files (7.0: milestones, sessions):
-- G.subcommands[word] = fn(rest after the word).
G.subcommands = G.subcommands or {}

E:RegisterSlash("goals", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    local sub = G.subcommands[word]
    if sub then return sub((tostring(rest or ""):match("^%s*%S+%s*(.-)%s*$"))) end
    local list = List()
    if word == "clear" then
        local n = tonumber(tostring(rest):match("clear%s+(%d+)"))
        if n and list[n] then table.remove(list, n) else for i = #list, 1, -1 do list[i] = nil end end
        E:Print(L["Goals cleared."])
        return
    end
    if word == "done" or word == "go" then
        local n = tonumber(tostring(rest):match("%a+%s+(%d+)"))
        local goal = n and list[n]
        if not goal then E:Print(L["Which goal? /ag goals lists them with their numbers."]); return end
        if word == "go" then
            local p, MP = goal.point, E.MyPins
            if type(p) == "table" and MP and MP:PointAt(p.map, p.x, p.y, Name(goal)) then
                E:Print((L["The arrow points at: %s."]):format(Name(goal)))
            else
                E:Print(L["That goal has no spot. /ag goals here <text> pins one where you stand."])
            end
            return
        end
        if goal.kind ~= "text" then E:Print(L["That goal ticks itself when you reach it."]); return end
        goal.done = not goal.done or nil
        E:Print((goal.done and L["Done: %s."] or L["Not done: %s."]):format(Name(goal)))
        return
    end
    if word == "here" then
        local text = tostring(rest):match("^%s*%S+%s+(.-)%s*$")
        local MP = E.MyPins
        local map, x, y
        if MP then map, x, y = MP:Here() end
        if not text or text == "" then E:Print(L["Try: /ag goals here kill the bear by the lake."]); return end
        if not map then E:Print(L["Your spot can't be read here."]); return end
        rest = "add " .. text
        G.pendingPoint = { map = map, x = x, y = y, zone = G.Zone(map) }
    end
    if word ~= "" then
        local goal = G.Parse(rest)
        if goal and G.pendingPoint then goal.point = G.pendingPoint end
        G.pendingPoint = nil
        if not goal then E:Print(L["Try: /ag goals level 40, skill mining 150, gold 100, item 12345 or add <your own goal>."]); return end
        if #list >= G.MAX then E:Print(L["That's eight goals already: /ag goals clear 1 removes the first."]); return end
        if goal.kind == "text" then goal.done = nil end
        list[#list + 1] = goal
        E:Print((L["Goal added: %s."]):format(Name(goal)))
    end
    if #list == 0 then E:Print(L["No goals yet. Try: /ag goals level 40, skill mining 150, gold 100, item 12345 or add <your own goal>."]); return end
    E:Print(L["Your goals, furthest behind first:"])
    for _, r in ipairs(G:Plan(nil, list)) do
        local pct = math.floor(r.share * 100 + 0.5)
        local line = r.goal.kind == "text" and ("%d. %s"):format(r.goal.n, Name(r.goal))
            or ("%d. %s: %d%%"):format(r.goal.n, Name(r.goal), pct)
        if r.next then line = line .. " - " .. r.next else line = line .. " - " .. L["done"] end
        AetherGuide.Out("  " .. line)
    end
end, L["several goals at once: level, profession, gold, items (/ag goals level 40)"])

local function ZoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return type(info) == "table" and E.Plain(info.name) or nil
end
G.Zone = ZoneName

---------------------------------------------------------------------------
-- Your own steps (5.0 #118): a small personal list, never part of a guide.
-- Each step remembers the guide step you were on when you added it; it's
-- shown under the tracker once you've moved past that step, until ticked.
---------------------------------------------------------------------------
G.MAX_STEPS = 10

local function Steps()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.mySteps) ~= "table" then AetherGuideCharDB.mySteps = {} end
    return AetherGuideCharDB.mySteps
end
G.Steps = Steps

-- A new step after (guideId, idx). Pure.
function G.NewStep(text, guideId, idx)
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    return { text = text:sub(1, 120), guide = guideId, after = tonumber(idx) or 0 }
end

-- Is a step of yours due on (guideId, idx)? Due once you're past the step
-- it was added after, or on another guide. Pure.
function G.StepDue(s, guideId, idx)
    if type(s) ~= "table" or s.done then return false end
    if s.guide == nil or s.guide ~= guideId then return true end
    return (tonumber(idx) or 0) > (tonumber(s.after) or 0)
end

-- The first of your steps that's due: step, number. Pure.
function G.DueStep(list, guideId, idx)
    for i, s in ipairs(list or {}) do
        if G.StepDue(s, guideId, idx) then return s, i end
    end
end

-- Tick step n (or the first due one): the step, or nil. Pure on the list.
function G.TickStep(list, n, guideId, idx)
    local s
    if n then s = list[n] else s, n = G.DueStep(list, guideId, idx) end
    if type(s) ~= "table" then return nil end
    table.remove(list, n)
    return s
end

local function Redraw()
    local step, idx, guide = E:GetActiveStep()
    if guide then E:FireEvent("STEP_CHANGED", guide, step, idx) end
end

local function Where()
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return nil, 0 end
    return cdb.activeGuideId, cdb.stepIndex or 1
end

E:RegisterNoteLine("mySteps", function(_, guide, idx)
    local s = G.DueStep(Steps(), guide and guide.id, idx)
    if s then return (L["Your step: %s (/ag mystep done)"]):format(s.text) end
end, 5)

E:RegisterSlash("mystep", function(rest)
    rest = tostring(rest or "")
    local word = rest:lower():match("^%s*(%S*)")
    local list = Steps()
    local gid, idx = Where()
    if word == "done" then
        local s = G.TickStep(list, tonumber(rest:match("done%s+(%d+)")), gid, idx)
        if s then E:Print((L["Done: %s."]):format(s.text)) else E:Print(L["No step of yours to tick."]) end
        Redraw()
        return
    end
    if word == "clear" then
        for i = #list, 1, -1 do list[i] = nil end
        E:Print(L["Your steps were cleared."])
        Redraw()
        return
    end
    if word ~= "" then
        if #list >= G.MAX_STEPS then E:Print(L["That's ten steps of your own already: /ag mystep done 1 ticks the first."]); return end
        local s = G.NewStep(rest, gid, idx)
        list[#list + 1] = s
        E:Print((L["Your step comes after the current one: %s."]):format(s.text))
        Redraw()
        return
    end
    if #list == 0 then E:Print(L["No steps of your own. Try: /ag mystep sell the grey items in town."]); return end
    E:Print(L["Your steps:"])
    for i, s in ipairs(list) do
        AetherGuide.Out(("  %d. %s%s"):format(i, s.text, G.StepDue(s, gid, idx) and "" or " " .. L["(after the current step)"]))
    end
end, L["a step of your own after the current one, shown until you tick it (/ag mystep done)"])
