-- AetherGuide/WeaponSkills.lua
-- Weapon skills (roadmap, 4.0): /ag weapons lists your weapon skills with how
-- far each is under its cap (five times your level), lowest first. On a guide
-- step that names weapon skills (step.weaponSkills, e.g. a weapon master in the
-- Dungeons and classes pack), a line under the step says which of them you
-- already have and how far along they are.
-- Read from the game's skill list; nothing is stored.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local W = {}
Engine.WeaponSkills = W

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- The game's own name for the header, else English.
local function WeaponHeader()
    return (type(WEAPON_SKILLS) == "string" and WEAPON_SKILLS) or "Weapon Skills"
end

-- Skills under the weapon header: { { name, rank, max } }. Pure on rows for tests:
-- rows = { { name, isHeader, rank, max }, ... }
function W.Parse(rows, header)
    local out, inside = {}, false
    for _, r in ipairs(rows or {}) do
        if r.isHeader then
            inside = (r.name == header)
        elseif inside and r.name and tonumber(r.rank) then
            out[#out + 1] = { name = r.name, rank = tonumber(r.rank), max = tonumber(r.max) or tonumber(r.rank) }
        end
    end
    table.sort(out, function(a, b)
        local ga, gb = a.max - a.rank, b.max - b.rank
        if ga ~= gb then return ga > gb end
        return a.name < b.name
    end)
    return out
end

function W:Rows()
    local rows = {}
    if not (GetNumSkillLines and GetSkillLineInfo) then return rows end
    local P = Engine.Plain
    for i = 1, (P(GetNumSkillLines()) or 0) do
        local name, isHeader, _, rank, _, _, max = GetSkillLineInfo(i)
        rows[#rows + 1] = { name = P(name), isHeader = P(isHeader) and true or false, rank = P(rank), max = P(max) }
    end
    return rows
end

function W:Skills()
    return W.Parse(self:Rows(), WeaponHeader())
end

local function Line(s)
    if s.rank >= s.max then return (L["%s %d/%d (at the cap)"]):format(s.name, s.rank, s.max) end
    return (L["%s %d/%d (%d to go)"]):format(s.name, s.rank, s.max, s.max - s.rank)
end

-- The line under a step with weaponSkills: what you have of them.
function W:NoteLine(step)
    if type(step) ~= "table" or type(step.weaponSkills) ~= "table" then return nil end
    local have = {}
    for _, s in ipairs(self:Skills()) do have[s.name:lower()] = s end
    local known, missing = {}, {}
    for _, name in ipairs(step.weaponSkills) do
        local s = have[tostring(name):lower()]
        if s then known[#known + 1] = Line(s) else missing[#missing + 1] = name end
    end
    local parts = {}
    if #known > 0 then parts[#parts + 1] = L["You have: "] .. table.concat(known, ", ") .. "." end
    if #missing > 0 then parts[#parts + 1] = L["Not trained yet: "] .. table.concat(missing, ", ") .. "." end
    if #parts == 0 then return nil end
    return table.concat(parts, " ")
end

Engine:RegisterNoteLine("weaponSkills", function(step) return W:NoteLine(step) end, 40)

Engine:RegisterSlash("weapons", function()
    local list = W:Skills()
    if #list == 0 then return Say(L["no weapon skills found. Open your skills window once, then try again."]) end
    Say(L["your weapon skills, furthest under the cap first:"])
    for _, s in ipairs(list) do AetherGuide.Out("  " .. Line(s)) end
end, L["your weapon skills and how far each is under its cap"])
