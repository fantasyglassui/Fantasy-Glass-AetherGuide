-- AetherGuide/Talents.lua
-- Talent reminders (roadmap #41): when you level with talent points to
-- spend, a nudge in chat and a line under the step until they're spent, with
-- a simple suggestion for your class if you want one.
--
-- The suggestion is the talent tree players most often level in. A class
-- guide that carries its own talent plan (guide.talents: { fromLevel,
-- toLevel, text }, as AdaptiveProgress.lua reads them) wins over it.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Talents = {}
Engine.Talents = Talents

-- The tree most players level in, by class file name.
Talents.LEVELING_TREE = {
    WARRIOR = "Arms", PALADIN = "Retribution", HUNTER = "Beast Mastery", ROGUE = "Combat",
    PRIEST = "Shadow", SHAMAN = "Enhancement", MAGE = "Frost", WARLOCK = "Affliction", DRUID = "Feral Combat",
}

Engine:RegisterSetting({
    key = "talentReminder", section = "quests",
    label = "Talent reminders",
    tooltip = "When you have talent points to spend, say so in chat when you level and under the step until they're spent, with a simple suggestion for your class.",
    default = true,
})

function Talents:Unspent()
    if not UnitCharacterPoints then return 0 end
    local n = UnitCharacterPoints("player")
    return tonumber(n) or 0
end

local function ClassFile()
    if not UnitClass then return nil end
    local _, file = UnitClass("player")
    return file
end

local function Level()
    return (UnitLevel and UnitLevel("player")) or 1
end

-- A talent plan line from a class guide for this level, if one has it.
local function GuidePlan(level)
    local class = ClassFile()
    for _, g in pairs(Engine:GetAllGuides() or {}) do
        local plan = g.talents or g.talentPlan
        if type(plan) == "table" and (not g.class or not class or tostring(g.class):upper() == class) then
            for _, t in ipairs(plan) do
                if type(t) == "table" and t.text and (t.fromLevel or 0) <= level and level <= (t.toLevel or 60) then
                    return t.text
                end
            end
        end
    end
end

-- The suggestion to show, or nil.
function Talents:Suggestion(level)
    level = level or Level()
    local plan = GuidePlan(level)
    if plan then return plan end
    local tree = self.LEVELING_TREE[ClassFile() or ""]
    if tree then return (L["most players level in %s."]):format(L[tree]) end
end

function Talents:ChatLine(unspent, level)
    local line = unspent == 1 and L["you have a talent point to spend (press N)."]
        or (L["you have %d talent points to spend (press N)."]):format(unspent)
    local tip = self:Suggestion(level)
    if tip then line = line .. " " .. tip end
    return line
end

function Talents:NoteLine()
    if not Engine:GetSetting("talentReminder") then return nil end
    local n = self:Unspent()
    if n <= 0 then return nil end
    return (AetherGuide:ThemeText(L["|cffffd966Talent points:|r %d to spend (press N)."])):format(n)
end

Engine:RegisterNoteLine("talentPoints", function() return Talents:NoteLine() end, 90)

local function Say(msg)
    print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg)
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("CHARACTER_POINTS_CHANGED")
events:SetScript("OnEvent", Engine:Guard("talents", function(_, event, level)
    if event == "PLAYER_LEVEL_UP" then
        if not Engine:GetSetting("talentReminder") then return end
        -- The new point arrives just after the level; look a moment later.
        local function Check()
            local n = Talents:Unspent()
            if n > 0 then Say(Talents:ChatLine(n, tonumber(level) or Level())) end
        end
        if C_Timer and C_Timer.After then C_Timer.After(1, Check) else Check() end
    end
    -- Spending points changes the line under the step: it redraws with the
    -- next progress check.
    if Engine.RequestProgressEvaluation and Engine:GetActiveGuide() then Engine:RequestProgressEvaluation() end
end))

Engine:RegisterSlash("talents", function()
    local n = Talents:Unspent()
    if n > 0 then
        Say(Talents:ChatLine(n))
    else
        local tip = Talents:Suggestion()
        Say(L["no talent points to spend right now."] .. (tip and (" " .. tip) or ""))
    end
end, "talent points to spend, and a simple suggestion for your class")
