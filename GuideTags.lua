-- AetherGuide/GuideTags.lua
-- Tags (roadmap 4.5 #18): Solo, Group, Hardcore-safe and Short, worked out
-- from the guides themselves (nothing tagged by hand), so the dashboard's
-- lists and search can show only the guides with the tags you pick.
--   Hardcore-safe  the Hardcore-safe and Hardcore duo routes.
--   Group          group, duo, healer and dungeon routes, dungeon guides and
--                  battlegrounds; and a loaded guide where at least a quarter
--                  of its quests are group quests (groupSize) or in dungeons.
--   Solo           a loaded guide with no group quests, no dungeon steps and
--                  no quests against elite monsters (the monster data).
--   Short          40 steps or fewer, or an hour or less to finish
--                  (GuideTime.lua's real numbers).
-- A guide that isn't loaded yet only has the tags its kind gives (and Short
-- from the route's estimate): its steps aren't known until it loads.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local GT = {}
Engine.GuideTags = GT

GT.TAGS = {
    { id = "solo", label = L["Solo"], tip = L["No group quests, dungeons or elite quests. Known once a guide has loaded."] },
    { id = "group", label = L["Group"], tip = L["Group, duo and dungeon routes, and guides where a quarter or more of the quests need a group."] },
    { id = "hardcore", label = L["Hardcore-safe"], tip = L["The Hardcore-safe routes: no risky elites or deadly quests."] },
    { id = "short", label = L["Short"], tip = L["40 steps or fewer, or about an hour or less to finish."] },
}
GT.GROUP_SHARE = 0.25
GT.SHORT_STEPS = 40

local GROUP_WORDS = { "group route", "duo route", "healer route", "dungeon", "raid", "battleground" }

-- The tags a guide's kind gives: { hardcore, group } (true or nil).
function GT.FromCategory(e)
    local lc = tostring(e.category or ""):lower()
    local out = {}
    if lc:find("hardcore", 1, true) and lc:find("route", 1, true) then out.hardcore = true end
    if e.hardcore == true then out.hardcore = true end
    for _, w in ipairs(GROUP_WORDS) do
        if lc:find(w, 1, true) then out.group = true end
    end
    if e.kind == "dungeons" or e.kind == "pvp" then out.group = true end
    return out
end

-- What a loaded guide's steps say: quests, group quests, dungeon steps and
-- quests against elites. Kept per guide.
local counted = setmetatable({}, { __mode = "k" })
function GT.Count(g)
    if type(g) ~= "table" or type(g.steps) ~= "table" then return nil end
    local c = counted[g]
    if c then return c end
    c = { quests = 0, group = 0, dungeon = 0, elite = 0, steps = #g.steps }
    local seen, groupQ, eliteChecked = {}, {}, {}
    local SD = Engine.StepDanger
    for _, s in ipairs(g.steps) do
        local q = tonumber(s.questId)
        if s.dungeon then c.dungeon = c.dungeon + 1 end
        if q and q > 0 then
            if not seen[q] then seen[q] = true; c.quests = c.quests + 1 end
            if (tonumber(s.groupSize) or 1) > 1 or s.dungeon then groupQ[q] = true end
            if not eliteChecked[q] then
                eliteChecked[q] = true
                local risk = SD and SD.Risk and SD:Risk(s)
                if type(risk) == "table" and risk.elite then c.elite = c.elite + 1 end
            end
        end
    end
    for _ in pairs(groupQ) do c.group = c.group + 1 end
    counted[g] = c
    return c
end

-- { solo, group, hardcore, short } for a dashboard entry (true or nil).
function GT.TagsOf(e)
    if type(e) ~= "table" then return {} end
    local tags = GT.FromCategory(e)
    local g = e.guide or (e.id and Engine:GetGuide(e.id))
    local c = g and GT.Count(g)
    if c then
        if c.quests > 0 and c.group / c.quests >= GT.GROUP_SHARE then tags.group = true end
        if not tags.group and c.group == 0 and c.dungeon == 0 and c.elite == 0 then tags.solo = true end
        if c.steps > 0 and c.steps <= GT.SHORT_STEPS then tags.short = true end
    end
    if not tags.short then
        local Time = Engine.GuideTime
        local ok, minutes = pcall(function() return Time and Time.Estimate(e) end)
        if ok and tonumber(minutes) and minutes > 0 and minutes <= ((Time and Time.ONE_SITTING) or 60) then tags.short = true end
    end
    return tags
end

-- "Solo, Short", or nil.
function GT.Line(e)
    local tags, names = GT.TagsOf(e), {}
    for _, t in ipairs(GT.TAGS) do if tags[t.id] then names[#names + 1] = t.label end end
    return #names > 0 and table.concat(names, ", ") or nil
end

-- The tags picked in the dashboard (saved per character): a set.
function GT.Picked()
    local c = AetherGuideCharDB
    return c and type(c.dashTags) == "table" and c.dashTags or {}
end
function GT:Toggle(id)
    if not AetherGuideCharDB then return end
    local t = type(AetherGuideCharDB.dashTags) == "table" and AetherGuideCharDB.dashTags or {}
    t[id] = not t[id] or nil
    AetherGuideCharDB.dashTags = next(t) and t or nil
end
function GT.AnyPicked() return next(GT.Picked()) ~= nil end

-- Does a guide have every picked tag? picked = a set (the saved one when left out).
function GT.Passes(e, picked)
    picked = picked or GT.Picked()
    if not next(picked) then return true end
    local tags = GT.TagsOf(e)
    for id in pairs(picked) do if not tags[id] then return false end end
    return true
end

-- The dashboard's preview says a guide's tags.
local D = Engine.Dashboard
if D and D.Preview then
    local preview = D.Preview
    function D.Preview(e)
        local p = preview(e)
        if type(p) == "table" and not p.tagged then
            p.tagged = true
            local line = GT.Line(e)
            if line then table.insert(p.lines, 2, { text = (L["Tags: %s"]):format(line), color = "muted" }) end
        end
        return p
    end
end
