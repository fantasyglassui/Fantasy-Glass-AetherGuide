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
-- Kept per character.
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
    elseif goal.kind == "item" then now = have.item(goal.what) end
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
        return L["/ag goldplan for today's best way to make it."]
    elseif goal.kind == "item" then
        local DD = E.DungeonData
        local src = DD and DD.Sources and DD:Sources(goal.what)[1]
        if src then return (L["It drops from %s."]):format(DD:SourceText(src)) end
        return L["/ag prices shows it if you've seen it on the auction house."]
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
    end
end
G.Name = Name

-- The plan: open goals, the one furthest behind first. { { goal, now, share, next } }.
function G:Plan(have, goals)
    have, goals = have or Have(), goals or List()
    local rows = {}
    for _, goal in ipairs(goals) do
        local now, _, share = G.Progress(goal, have)
        rows[#rows + 1] = { goal = goal, now = now, share = share, next = share < 1 and G.Next(goal, goals) or nil }
    end
    table.sort(rows, function(a, b) return a.share < b.share end)
    return rows
end

E:RegisterSlash("goals", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    local list = List()
    if word == "clear" then
        local n = tonumber(tostring(rest):match("clear%s+(%d+)"))
        if n and list[n] then table.remove(list, n) else for i = #list, 1, -1 do list[i] = nil end end
        E:Print(L["Goals cleared."])
        return
    end
    if word ~= "" then
        local goal = G.Parse(rest)
        if not goal then E:Print(L["Try: /ag goals level 40, skill mining 150, gold 100 or item 12345."]); return end
        if #list >= G.MAX then E:Print(L["That's eight goals already: /ag goals clear 1 removes the first."]); return end
        list[#list + 1] = goal
        E:Print((L["Goal added: %s."]):format(Name(goal)))
    end
    if #list == 0 then E:Print(L["No goals yet. Try: /ag goals level 40, skill mining 150, gold 100 or item 12345."]); return end
    E:Print(L["Your goals, furthest behind first:"])
    for _, r in ipairs(G:Plan(nil, list)) do
        local pct = math.floor(r.share * 100 + 0.5)
        local line = ("%s: %d%%"):format(Name(r.goal), pct)
        if r.next then line = line .. " - " .. r.next else line = line .. " - " .. L["done"] end
        print("  " .. line)
    end
end, L["several goals at once: level, profession, gold, items (/ag goals level 40)"])
