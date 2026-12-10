-- AetherGuide/PatrolWarning.lua
-- Patrol warning (4.5): names the elite monsters whose patrol path passes
-- near the step ("Patrols near here: Mor'Ladim (elite, level 35)"). Only
-- patrols the data knows: QuestieDB's patrol paths for elite, rare elite and
-- boss monsters, in AetherGuide_Risk/Patrols.lua (tools/patrol_data.py).
-- Monsters friendly to your faction (city guards) are left out.
-- With the danger score on (StepDanger.lua) the patrols are among its
-- reasons; with it off, they get a line of their own.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local PW = {}
Engine.PatrolWarning = PW

PW.NEAR = 150      -- yards from the step to any point of the path
PW.SHOW = 2        -- patrols named at most
PW.POINTS = 2      -- danger points for each patrol (StepDanger)

Engine:RegisterSetting({
    key = "patrolWarning", section = "safety", default = true,
    label = "Name patrolling elites near the step",
    tooltip = "Name elite monsters whose patrol path passes near the step, from the patrol paths in AetherGuide's data. Only known patrols: no warning doesn't mean none.",
})

local function P(v) return Engine.Plain(v) end
local RANK = { [1] = L["elite"], [2] = L["rare elite"], [3] = L["boss"] }

-- Is this patrol a danger to your faction? Pure. friendly: "A", "H", "AH" or "".
function PW.Hostile(friendly, faction)
    friendly = friendly or ""
    if faction == "Alliance" then return not friendly:find("A", 1, true) end
    if faction == "Horde" then return not friendly:find("H", 1, true) end
    return friendly == ""
end

-- Points of a path string "map,x,y;..." on one map: { {x, y} } in %. Pure.
function PW.PathOn(path, mid)
    local out = {}
    for m, x, y in tostring(path or ""):gmatch("(%d+),([%d.]+),([%d.]+)") do
        if tonumber(m) == mid then out[#out + 1] = { tonumber(x), tonumber(y) } end
    end
    return out
end

local function WorldPos(mid, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos) then return nil end
    local v = CreateVector2D and CreateVector2D(x / 100, y / 100) or { x = x / 100, y = y / 100 }
    local cont, world = C_Map.GetWorldPosFromMapPos(mid, v)
    if not world then return nil end
    return cont, P(world.x), P(world.y)
end

-- The patrol data, loading it out of combat.
function PW:Data()
    local R = Engine.ReferenceWorld
    if not R then return nil end
    if R.patrols then return R.patrols end
    local G = Engine.Guidance
    if G and G.InCombat and G.InCombat() then return nil end
    if R.Data then pcall(R.Data, R, "risks") end
    return R.patrols
end

-- Hostile patrols on a map, with world positions of their points.
local byMap = {}
function PW:OnMap(mid)
    if byMap[mid] then return byMap[mid] end
    local data = self:Data()
    if not data then return {} end
    local faction = UnitFactionGroup and P(UnitFactionGroup("player")) or nil
    local out = {}
    for id, p in pairs(data) do
        if PW.Hostile(p.friendly, faction) then
            local pts = {}
            for _, xy in ipairs(PW.PathOn(p.path, mid)) do
                local c, wx, wy = WorldPos(mid, xy[1], xy[2])
                if wx then pts[#pts + 1] = { c, wx, wy } end
            end
            if #pts > 0 then out[#out + 1] = { id = id, name = p.name, level = p.maxLevel, rank = p.rank, pts = pts } end
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    byMap[mid] = out
    return out
end

local near = setmetatable({}, { __mode = "k" })
-- Patrols near a step: { { name, level, rank } }, highest level first.
function PW:Near(step)
    if type(step) ~= "table" or not tonumber(step.zoneMapId) then return {} end
    if near[step] then return near[step] end
    local c, sx, sy = Engine:GetStepWorldPos(step)
    if not sx then return {} end
    local out = {}
    for _, p in ipairs(self:OnMap(tonumber(step.zoneMapId))) do
        for _, pt in ipairs(p.pts) do
            if pt[1] == c and math.sqrt((pt[2] - sx) ^ 2 + (pt[3] - sy) ^ 2) <= PW.NEAR then
                out[#out + 1] = { name = p.name, level = p.level, rank = p.rank }
                break
            end
        end
    end
    table.sort(out, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.name < b.name end)
    if self:Data() then near[step] = out end
    return out
end

local function Describe(p)
    return ("%s (%s, %s)"):format(p.name, RANK[p.rank] or L["elite"], (L["level %d"]):format(p.level))
end

function PW.List(list)
    local parts = {}
    for i = 1, math.min(PW.SHOW, #list) do parts[#parts + 1] = Describe(list[i]) end
    local more = #list > PW.SHOW and (L[" and %d more"]):format(#list - PW.SHOW) or ""
    return table.concat(parts, ", ") .. more
end

local function On() return Engine:GetSetting("patrolWarning") ~= false end
local function ScoreOn() return Engine.StepDanger and Engine:GetSetting("stepDanger") ~= false end

-- Reasons for the danger score.
if Engine.StepDanger then
    Engine.StepDanger:AddSource(function(step)
        if not On() then return 0 end
        local list = PW:Near(step)
        if #list == 0 then return 0 end
        return math.min(2, #list) * PW.POINTS, (L["patrols: %s"]):format(PW.List(list))
    end)
end

-- Its own line when the danger score is off.
function PW:Line(step)
    if not On() or ScoreOn() or type(step) ~= "table" or step.virtual then return nil end
    local list = self:Near(step)
    if #list == 0 then return nil end
    return AetherGuide:ThemeText("|cffffcc66") .. (L["Patrols near here: %s."]):format(PW.List(list)) .. "|r"
end

Engine:RegisterNoteLine("patrolWarning", function(step) return PW:Line(step) end, 8)
