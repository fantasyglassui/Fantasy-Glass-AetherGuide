-- AetherGuide/RaidTactics.lua
-- Raid boss tactics by role (4.0, with the Endgame pack's raid walkthroughs).
-- A walkthrough boss may carry tactics = { all = "...", tank = "...",
-- healer = "...", damage = "..." } and tips may carry role = "tank" | "healer"
-- | "damage". Under the step you see the next boss and the line for your role,
-- the role you set with /ag endgame role (melee and caster count as damage).
-- With no role set, pure damage classes get the damage line and everyone else
-- gets every role's tips. Entering a raid loads the Endgame pack so its
-- walkthrough can switch in.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local RT = {}
Engine.RaidTactics = RT

local ROLE_OF = { tank = "tank", healer = "healer", melee = "damage", caster = "damage" }
local DAMAGE_CLASSES = { ROGUE = true, MAGE = true, WARLOCK = true, HUNTER = true }
local ROLE_NAMES = { tank = "tank", healer = "healer", damage = "damage" }

-- "tank", "healer", "damage" or nil (not set and the class can be more than one).
function RT:Role()
    local set = Engine.Endgame and Engine.Endgame.Role and Engine.Endgame:Role()
    if ROLE_OF[set] then return ROLE_OF[set] end
    local class
    if UnitClass then class = select(2, UnitClass("player")) end
    class = Engine.Plain and Engine.Plain(class) or class
    if DAMAGE_CLASSES[class] then return "damage" end
    return nil
end

-- A tip without a role is for everyone; with one, for that role (or everyone
-- while the role isn't known).
function RT:TipFits(tip)
    if type(tip) ~= "table" or not tip.role then return true end
    local role = self:Role()
    return role == nil or tip.role == role
end

-- The first boss not down yet in this run, and its index.
function RT:NextBoss(guide)
    if type(guide) ~= "table" or type(guide.bosses) ~= "table" then return nil end
    for i, b in ipairs(guide.bosses) do
        if not (Engine.Walkthrough and Engine.Walkthrough:IsKilled(guide, i)) then return b, i end
    end
    return nil
end

-- Lines under a walkthrough step. A BOSS step's note already has the boss's
-- general tactic, so it adds only your role's line; other steps name the next boss.
function RT:Lines(guide, step)
    if type(guide) ~= "table" or guide.kind ~= "walkthrough" or type(step) ~= "table" then return nil end
    local boss
    if step.action == "BOSS" and step.bossIndex and type(guide.bosses) == "table" then
        boss = guide.bosses[step.bossIndex]
    else
        boss = self:NextBoss(guide)
    end
    if type(boss) ~= "table" or type(boss.tactics) ~= "table" then return nil end
    local t, out = boss.tactics, {}
    if step.action ~= "BOSS" and type(t.all) == "string" then
        out[#out + 1] = (AetherGuide:ThemeText(L["|cffffd966Next boss, %s:|r %s"])):format(boss.name or "?", t.all)
    end
    local role = self:Role()
    if role and type(t[role]) == "string" then
        out[#out + 1] = (AetherGuide:ThemeText(L["|cffffd966As %s:|r %s"])):format(L[ROLE_NAMES[role]], t[role])
    elseif not role and (t.tank or t.healer or t.damage) then
        out[#out + 1] = L["Set your role with /ag endgame role tank, healer, melee or caster to see tactics for it."]
    end
    return #out > 0 and table.concat(out, "\n") or nil
end

Engine:RegisterNoteLine("raidTactics", function(step, guide)
    return RT:Lines(guide, step)
end, 11)

-- Inside a raid, load the Endgame pack once so its raid walkthrough is found.
function RT:LoadForRaid()
    if self.tried or not IsInInstance then return end
    local ok, inside, kind = pcall(IsInInstance)
    if not ok or not inside or Engine.Plain(kind) ~= "raid" then return end
    self.tried = true
    if Engine.LoadEndgame then pcall(Engine.LoadEndgame, Engine) end
end
