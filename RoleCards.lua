-- AetherGuide/RoleCards.lua
-- (roadmap, 4.0)
--   * Role cheat sheets: one card per dungeon boss for tanks, healers and
--     damage dealers. Under a walkthrough's step you see your role's line
--     for the next boss still up (your role: /ag role).
--       /ag bosscard            the next boss's card, all three roles
--       /ag bosscard <boss>     another boss in this dungeon
--   * Tank training: pull plans and threat tips for each dungeon. As a tank,
--     the plan shows under the walkthrough's first step.
--       /ag tanktips            this dungeon's (or your walkthrough's)
-- Cards and notes come from the Dungeons and classes pack.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = Engine.DungeonData
if not DD then return end

local RC = {}
Engine.RoleCards = RC

Engine:RegisterSetting({
    key = "roleCards", section = "party", default = true,
    label = "Boss cards for your role",
    tooltip = "Under a dungeon walkthrough's step, show what your role should do against the next boss, and the pull plan if you tank (/ag role sets your role).",
})

local ROLE_ORDER = { "tank", "healer", "damage" }

-- The card for a boss: { tank, healer, damage } or nil.
function RC:Card(guide, npc)
    local x = DD:Extras()
    local cards = x and x.roles and x.roles[tonumber(guide and guide.instanceId)]
    return cards and npc and cards[tonumber(npc)] or nil
end

-- Index of the next boss still up that has a card (or any next boss). Pure on guide + killed(i).
function RC.NextBoss(guide, killed, hasCard)
    local first
    for i, b in ipairs(guide and guide.bosses or {}) do
        if not killed(i) then
            first = first or i
            if not hasCard or hasCard(b) then return i end
        end
    end
    return first
end

local function Killed(guide)
    return function(i) return Engine.Walkthrough and Engine.Walkthrough:IsKilled(guide, i) or false end
end

function RC:Line(guide, step)
    local session=Engine.ConnectedTrip and Engine.ConnectedTrip.boss
    if session and session.Target and Engine:GetSetting("roleCards")~=false then
        local line=session:Target()
        if line then return line end
    end
    if Engine:GetSetting("roleCards") == false or type(guide) ~= "table" or guide.kind ~= "walkthrough" then return nil end
    local role = DD:Role()
    local boss=Engine.ConnectedTrip and Engine.ConnectedTrip.boss
    local current=boss and boss:Line(guide)
    if current then return current end
    local lines = {}
    local idx = step and step.bossIndex
    if not idx or (Engine.Walkthrough and Engine.Walkthrough:IsKilled(guide, idx)) then
        idx = RC.NextBoss(guide, Killed(guide), function(b) return RC:Card(guide, b.npcId) ~= nil end)
    end
    local boss = idx and guide.bosses[idx]
    local card = boss and self:Card(guide, boss.npcId)
    if card and card[role] then
        lines[#lines + 1] = AetherGuide:ThemeText((L["|cffffd966%s (%s):|r "]):format(boss.name or "?", DD.ROLE_NAMES[role])) .. card[role]
    end
    if role == "tank" and step and not (InCombatLockdown and InCombatLockdown()) then
        local first = Engine.FindApplicableStep and Engine:FindApplicableStep(guide, 1, 1)
        local x = DD:Extras()
        local plan = x and x.tank and x.tank[tonumber(guide.instanceId)]
        if plan and (step.action == "TRAVEL" or (first and guide.steps and guide.steps[first] == step)) then
            lines[#lines + 1] = AetherGuide:ThemeText(L["|cff99ccffPull plan:|r "]) .. table.concat(plan, " ")
        end
    end
    return #lines > 0 and table.concat(lines, "\n") or nil
end

Engine:RegisterNoteLine("roleCards", function(step, guide) return RC:Line(guide, step) end, 12)

local function CurrentGuide()
    local g = Engine:GetActiveGuide()
    if g and g.kind == "walkthrough" then return g end
    if Engine.Walkthrough then
        local inside, id, map = Engine.Walkthrough:CurrentInstance()
        return inside and Engine.Walkthrough:FindFor(id, map) or nil
    end
end
RC.CurrentGuide = CurrentGuide

Engine:RegisterSlash("bosscard", function(rest)
    if not DD:Need() then return end
    local g = CurrentGuide()
    if not g then return DD.Say(L["you're not on a dungeon walkthrough. Enter a dungeon that has one, or pick one from the guide list."]) end
    local want = (rest or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local idx
    if want ~= "" then
        for i, b in ipairs(g.bosses or {}) do
            if (b.name or ""):lower():find(want, 1, true) then idx = i; break end
        end
        if not idx then return DD.Say((L["no boss called %s in %s."]):format(want, g.dungeon or g.title)) end
    else
        idx = RC.NextBoss(g, Killed(g), function(b) return RC:Card(g, b.npcId) ~= nil end)
    end
    local boss = idx and g.bosses[idx]
    local card = boss and RC:Card(g, boss.npcId)
    if not card then return DD.Say((L["no card for %s yet."]):format(boss and boss.name or (g.dungeon or g.title))) end
    DD.Say((L["%s, by role:"]):format(boss.name))
    local mine = DD:Role()
    for _, r in ipairs(ROLE_ORDER) do
        local mark = r == mine and " *" or ""
        AetherGuide.Out(("  %s%s: %s"):format(DD.ROLE_NAMES[r], mark, card[r] or "-"))
    end
end, L["the next boss's card for tanks, healers and damage dealers (/ag bosscard [boss])"])

Engine:RegisterSlash("tanktips", function()
    local x = DD:Need()
    if not x then return end
    local g = CurrentGuide()
    local plan = g and x.tank and x.tank[tonumber(g.instanceId)]
    if g then DD.Say((L["tanking %s:"]):format(g.dungeon or g.title)) else DD.Say(L["tanking tips:"]) end
    for _, line in ipairs(plan or {}) do AetherGuide.Out("  - " .. line) end
    for _, line in ipairs(x.tankGeneral or {}) do AetherGuide.Out("  - " .. line) end
end, L["pull plan and threat tips for this dungeon"])
