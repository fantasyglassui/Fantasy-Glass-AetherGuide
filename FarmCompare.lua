-- AetherGuide/FarmCompare.lua
-- Farm comparison (roadmap, 4.0; uses the Gold maker pack): /ag farms puts
-- every farm you've recorded with /ag farmrecord side by side, best gold an
-- hour first, with how many runs and minutes each is based on.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local FC = {}
Engine.FarmCompare = FC

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Money(c)
    if Engine.Alts and Engine.Alts.FormatMoney then return Engine.Alts.FormatMoney(c) end
    return tostring(math.floor(c)) .. "c"
end

-- Runs -> { { id, runs, minutes, perHour } ... }, best first. Pure.
function FC.Compare(runs)
    local by = {}
    for _, r in ipairs(runs or {}) do
        local m, rev, cost = tonumber(r.minutes), tonumber(r.revenue), tonumber(r.cost)
        if r.id and m and m > 0 and rev and cost then
            local e = by[r.id] or { id = r.id, runs = 0, minutes = 0, net = 0 }
            e.runs, e.minutes, e.net = e.runs + 1, e.minutes + m, e.net + rev - cost
            by[r.id] = e
        end
    end
    local list = {}
    for _, e in pairs(by) do
        e.perHour = e.net * 60 / e.minutes
        list[#list + 1] = e
    end
    table.sort(list, function(a, b) return a.perHour > b.perHour end)
    return list
end

function FC:Runs()
    local d = AetherGuideCharDB and AetherGuideCharDB.adventure
    return type(d) == "table" and d.farms or {}
end

Engine:RegisterSlash("farms", function()
    local list = FC.Compare(FC:Runs())
    if #list == 0 then
        return Say(L["no farm runs recorded yet. After a run of a Gold maker guide, record it with /ag farmrecord."])
    end
    Say(L["your farms, best gold an hour first:"])
    for i, e in ipairs(list) do
        local g = Engine:GetGuide(e.id)
        AetherGuide.Out(("  %d. %s: %s"):format(i, g and g.title or e.id,
            (L["%s an hour (%d runs, %d minutes)"]):format(Money(math.max(0, e.perHour)), e.runs, math.floor(e.minutes + 0.5))))
    end
end, L["your recorded gold farms side by side, best gold an hour first"])
