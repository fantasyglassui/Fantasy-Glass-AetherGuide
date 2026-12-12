-- AetherGuide/WeaponSkillWarning.lua
-- Weapon skill warning (4.5): when the weapon you're holding uses a weapon
-- skill far under its cap (five times your level), a line in chat says so:
-- with a low skill you miss more and hit less. Said once per weapon and
-- level, after you equip it or level up. Builds on /ag weapons
-- (WeaponSkills.lua), which lists all your weapon skills.
-- The weapon's type and your skills are read from the game, in your language.
local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local WW = {}
Engine.WeaponSkillWarning = WW

WW.GAP = 25            -- points under the cap that count as far under
WW.SLOTS = { 16, 17, 18 }
WW.mem = {}

-- "skill:level" -> true: said already (per character, so a login doesn't repeat it).
function WW.Told()
    local db = AetherGuideCharDB
    if not db then return WW.mem end
    db.weaponSkillTold = type(db.weaponSkillTold) == "table" and db.weaponSkillTold or {}
    return db.weaponSkillTold
end

Engine:RegisterSetting({
    key = "weaponSkillWarning", section = "gear", default = true,
    label = "Warn when a weapon skill is low",
    tooltip = "When the weapon you're holding uses a weapon skill far under its cap, say so in chat (you miss more with a low skill).",
})

local function P(v) return Engine.Plain(v) end
local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

-- The skill a weapon type uses: an exact name match, else the longest skill
-- name inside the type's name ("Swords" in "One-Handed Swords"). Pure.
function WW.Match(subType, skills)
    if type(subType) ~= "string" then return nil end
    local want = subType:lower()
    local best
    for _, s in ipairs(skills or {}) do
        local name = s.name:lower()
        if name == want then return s end
        if want:find(name, 1, true) and (not best or #s.name > #best.name) then best = s end
    end
    return best
end

-- Weapons you hold: { { slot, link, subType } }.
function WW:Held()
    local out = {}
    if not GetInventoryItemLink then return out end
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    for _, slot in ipairs(WW.SLOTS) do
        local link = P(GetInventoryItemLink("player", slot))
        if link and get then
            local _, _, subType, _, _, classID = get(link)
            if classID == 2 and subType then out[#out + 1] = { slot = slot, link = link, subType = subType } end
        end
    end
    return out
end

-- Skills far under the cap among the ones your weapons use: { { name, rank, max, link } }.
function WW:Low()
    local W = Engine.WeaponSkills
    if not W then return {} end
    local skills = W:Skills()
    local out, seen = {}, {}
    for _, w in ipairs(self:Held()) do
        local s = WW.Match(w.subType, skills)
        if s and not seen[s.name] and s.max - s.rank >= WW.GAP then
            seen[s.name] = true
            out[#out + 1] = { name = s.name, rank = s.rank, max = s.max, link = w.link }
        end
    end
    return out
end

function WW:Check()
    if not Engine:GetSetting("weaponSkillWarning") then return {} end
    local level = P(UnitLevel and UnitLevel("player")) or 0
    local said = {}
    for _, s in ipairs(self:Low()) do
        local key = s.name .. ":" .. level
        local told = WW.Told()
        if not told[key] then
            told[key] = true
            said[#said + 1] = s
            Say((L["your %s skill is %d of %d, so %s misses more. Fight with it to raise it, or use a weapon you're better with."])
                :format(s.name, s.rank, s.max, s.link))
        end
    end
    return said
end

local events = AetherGuide:EventFrame("WeaponSkillWarning")
AetherGuide.SafeRegister(events, "PLAYER_EQUIPMENT_CHANGED")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
local pending = false
events:SetScript("OnEvent", Engine:Guard("weaponSkillWarning", function()
    if pending then return end
    pending = true
    -- Skills update a moment after a level-up or a weapon swap.
    local function Run() pending = false; WW:Check() end
    if C_Timer and C_Timer.After then C_Timer.After(3, Engine:Guard("weaponSkillWarning", Run)) else Run() end
end))
