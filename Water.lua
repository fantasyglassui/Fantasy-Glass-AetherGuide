-- AetherGuide/Water.lua
-- Water tips (4.5). The terrain data that steers the arrow marks which
-- parts of each map are water. With it:
--   * a step whose spot is in water gets a line saying so, with how long
--     your breath lasts (learned from the game's breath bar the first time
--     you dive; Forsaken and others breathe longer) and what you carry or
--     know that helps (Elixir of Water Breathing, Water Breathing, Unending
--     Breath);
--   * when the straight way to the step crosses water and you can walk on
--     it (Elixir of Water Walking, Water Walking), the line says so.
-- The data marks water, not its depth, and it's a best guess like the
-- terrain arrow: nothing shows where the map has no terrain data.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local W = {}
Engine.Water = W

W.ITEMS = { breathing = { 5996, 18294 }, walking = { 8827 } }       -- the elixirs
W.SPELLS = { breathing = { 131, 5697 }, walking = { 546 } }         -- Water Breathing, Unending Breath; Water Walking
local NAMES = { [5996] = "Elixir of Water Breathing", [18294] = "Elixir of Greater Water Breathing",
    [8827] = "Elixir of Water Walking", [131] = "Water Breathing", [5697] = "Unending Breath", [546] = "Water Walking" }

Engine:RegisterSetting({
    key = "waterTips", section = "travel", default = true,
    label = "Water tips",
    tooltip = "When a step is in water or the way there crosses it, say so, with how long your breath lasts and anything you have that helps.",
})

---------------------------------------------------------------------------
-- The terrain data. A zone is a grid of cells; each cell has up to three
-- regions, each covering some of the cell's 4x4 sub-squares, wet or dry.
---------------------------------------------------------------------------
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local val = {}
for i = 1, #alphabet do val[alphabet:byte(i)] = i - 1 end
local function field(s, i) return val[s:byte(i)] * 4096 + val[s:byte(i + 1)] * 64 + val[s:byte(i + 2)] end
local function bit(v, i) return math.floor(v / 2 ^ i) % 2 end

-- true: water, false: dry ground, nil: nothing known there. Pure on a zone.
function W.InWater(z, x, y)
    if type(x) ~= "number" or type(y) ~= "number" or x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    local n = z.grid
    local xx, yy = math.min(n - 1e-8, x * n), math.min(n - 1e-8, y * n)
    local i, j = math.floor(xx), math.floor(yy)
    local b = math.floor((yy - j) * 4) * 4 + math.floor((xx - i) * 4)
    local c = j * n + i
    local wet, dry = false, false
    for r = 1, 3 do
        local at = (c * 3 + r - 1) * 8 + 1
        local mask = field(z.packed, at)
        if mask > 0 and bit(mask, b) == 1 then
            if z.packed:sub(at + 6, at + 6) == "1" then wet = true else dry = true end
        end
    end
    if dry then return false end
    if wet then return true end
    return nil
end

-- Does the straight line from (x1,y1) to (x2,y2) cross water? Pure on a zone.
function W.Crosses(z, x1, y1, x2, y2)
    local steps = math.max(1, math.ceil(math.max(math.abs(x2 - x1), math.abs(y2 - y1)) * z.grid * 4))
    for k = 1, steps - 1 do
        local t = k / steps
        if W.InWater(z, x1 + (x2 - x1) * t, y1 + (y2 - y1) * t) then return true end
    end
    return false
end

local function Zone(map)
    local R = Engine.ReferenceWorld
    if not (R and R:Enabled() and map) then return nil end
    -- A map not unpacked yet is unpacked in the background (10.1.2); the
    -- tracker draws the step again when it's ready.
    local ok, z = pcall(R.ZoneReady or R.Zone, R, map, R.ZoneReady and W.TerrainReady or nil)
    return ok and z or nil
end
W.Zone = Zone

---------------------------------------------------------------------------
-- Breath: the game's breath bar says how long it lasts (in milliseconds).
---------------------------------------------------------------------------
function W.BreathSeconds()
    local t = AetherGuideCharDB and AetherGuideCharDB.travel
    return t and t.breath or nil
end

function W.NoteBreath(timer, maxValue)
    maxValue = Engine.Plain(maxValue)
    if timer ~= "BREATH" or type(maxValue) ~= "number" or maxValue <= 0 or not AetherGuideCharDB then return end
    AetherGuideCharDB.travel = AetherGuideCharDB.travel or {}
    AetherGuideCharDB.travel.breath = math.floor(maxValue / 1000 + 0.5)
end

-- What you have that helps: the name of an item in your bags or a spell you know.
function W.Helper(kind)
    for _, id in ipairs(W.ITEMS[kind]) do
        local n = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id)) or (GetItemCount and GetItemCount(id)) or 0
        if Engine.Plain(n) and Engine.Plain(n) > 0 then
            local name = GetItemInfo and Engine.Plain(GetItemInfo(id))
            return name or L[NAMES[id]]
        end
    end
    for _, id in ipairs(W.SPELLS[kind]) do
        if IsSpellKnown and Engine.Plain(IsSpellKnown(id)) then
            local name = GetSpellInfo and Engine.Plain(GetSpellInfo(id))
            return name or L[NAMES[id]]
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- The line under the step
---------------------------------------------------------------------------
local cache = { at = -100 }
function W.TerrainReady(mid)
    if mid then
        local step=Engine:GetActiveStep()
        if not step or not Engine:GetSetting("waterTips") or Engine:GetStepPoint(step)~=mid then return end
    end
    cache.step = nil
    if Engine.RedrawTracker then Engine.RedrawTracker() end
end
function W:Line(step)
    if not (step and Engine:GetSetting("waterTips")) then return nil end
    if UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player")) then return nil end
    local now = GetTime and GetTime() or 0
    if cache.step == step and now - cache.at < 2 then return cache.line end
    local line
    local map, gx, gy = Engine:GetStepPoint(step)
    local z = Zone(map)
    if z then
        local parts = {}
        if W.InWater(z, gx, gy) and not step.underwater then -- Helpers.lua already covers marked underwater steps
            parts[#parts + 1] = L["This step is in water."]
            local breath = W.BreathSeconds()
            if breath then parts[#parts + 1] = (L["Your breath lasts about %d seconds when you dive."]):format(breath) end
            local help = W.Helper("breathing")
            if help then parts[#parts + 1] = (L["%s lets you stay under longer."]):format(help) end
        else
            local pm, px, py
            if Engine.ReferenceWorld then pm, px, py = Engine.ReferenceWorld:PlayerPoint() end
            local help = pm == map and W.Helper("walking")
            if help and W.Crosses(z, px, py, gx, gy) then
                parts[#parts + 1] = (L["The way there crosses water: %s lets you walk straight over it."]):format(help)
            end
        end
        if #parts > 0 then line = AetherGuide:ThemeText("|cff7fd1ff") .. table.concat(parts, " ") .. "|r" end
    end
    cache.step, cache.at, cache.line = step, now, line
    return line
end

Engine:RegisterNoteLine("waterTips", function(step) return W:Line(step) end, 15)

local events = AetherGuide:EventFrame("Water")
AetherGuide.SafeRegister(events, "MIRROR_TIMER_START")
events:SetScript("OnEvent", Engine:Guard("water", function(_, _, timer, _, maxValue) W.NoteBreath(timer, maxValue) end))

---------------------------------------------------------------------------
-- Swim path (4.5). The terrain arrow keeps to dry land, so it never sends
-- you into water you might not breathe in. When that walk around the water
-- is much longer than swimming straight across, a line says so and gives
-- both distances, so you can choose. (The data has no depth, so the arrow
-- treats all water the same.)
---------------------------------------------------------------------------
W.SWIM_RATIO = 1.5   -- the way round must be this much longer
W.SWIM_MIN = 150     -- and at least this many yards longer

Engine:RegisterSetting({
    key = "swimShortcut", section = "travel", default = true,
    label = "Say when swimming is shorter",
    tooltip = "The arrow keeps to dry land. When going round the water is much longer than swimming straight across, say so with both distances.",
})

-- Should we offer the swim? Pure: yards around, yards straight, crosses water.
function W.SwimWorthIt(around, straight, crosses)
    if not (around and straight and crosses) then return false end
    return around >= straight * W.SWIM_RATIO and around - straight >= W.SWIM_MIN
end

-- Yards left along the terrain arrow's path from where you are, or nil.
function W.PathYardsLeft(N, z, result, x, y, gx, gy)
    if not (result and result.path and result.path.ids) then return nil end
    local here = N:Locate(z, x, y)
    local ids, from = result.path.ids, nil
    for i, id in ipairs(ids) do if id == here then from = i; break end end
    if not from then return nil end
    local total, px, py = 0, x, y
    for i = from + 1, #ids do
        local nx, ny = N:XY(z, ids[i])
        total = total + N:Distance(z, px, py, nx, ny)
        px, py = nx, ny
    end
    return total + N:Distance(z, px, py, gx, gy)
end

local swimCache = { at = -100 }
function W:SwimLine(step)
    if not (step and Engine:GetSetting("swimShortcut")) then return nil end
    local N, R = Engine.TerrainNavigation, Engine.ReferenceWorld
    if not (N and R) or (UnitOnTaxi and AetherGuide.Plain(UnitOnTaxi("player"))) then return nil end
    local now = GetTime and GetTime() or 0
    if swimCache.step == step and now - swimCache.at < 2 then return swimCache.line end
    local line
    local map, gx, gy = Engine:GetStepPoint(step)
    local pm, px, py = R:PlayerPoint()
    local z = pm == map and Zone(map)
    local result = N.result
    if z and result and result.map == map then
        local around = W.PathYardsLeft(N, z, result, px, py, gx, gy)
        local straight = N:Distance(z, px, py, gx, gy)
        if W.SwimWorthIt(around, straight, around and W.Crosses(z, px, py, gx, gy)) then
            line = AetherGuide:ThemeText("|cff7fd1ff") .. (L["Swimming straight across is shorter: about %d yards against %d around the water."]):format(
                math.floor(straight + 0.5), math.floor(around + 0.5)) .. "|r"
        end
    end
    swimCache.step, swimCache.at, swimCache.line = step, now, line
    return line
end

Engine:RegisterNoteLine("swimShortcut", function(step) return W:SwimLine(step) end, 15)
