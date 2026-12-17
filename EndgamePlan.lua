-- AetherGuide/EndgamePlan.lua
-- 5.0 phase 8: one plan for a dungeon, and what to do at 60. The pieces were
-- already there (pre-run quests, walkthroughs and boss cards, dungeon gear,
-- raid readiness, attunements, pre-raid gear, reputations); these put them in
-- the order you'd use them:
--
--   /ag dungeonplan [dungeon]   the dungeon's quests you can still take, its
--                               walkthrough and boss cards, and the gear it
--                               has for you (#77, with #74, #75, #76)
--   /ag at60                    a path from your first day at 60: what's
--                               done, and the next thing on it (#80)
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local EP = {}
E.EndgamePlan = EP

local function Run(word, rest)
    local c = E.slashCommands and E.slashCommands[word]
    if not c then return false end
    local ok, err = pcall(c.fn, rest or "")
    if not ok and E.ReportError then E:ReportError("endgame plan /ag " .. word, err) end
    return ok
end
EP.Run = Run

E:RegisterSlash("dungeonplan", function(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    -- 7.0: your own order of dungeons (DungeonIntel.lua): list, add, suggest...
    local DI = E.DungeonIntel
    if DI and DI.PlanCommand and DI:PlanCommand(rest) then return end
    E:Print(rest ~= "" and (L["Plan for %s:"]):format(rest) or L["Plan for the dungeon you're in or near:"])
    E:Print(L["1. Quests to take before you go"])
    Run("prerun", rest)
    E:Print(L["2. The way through and the bosses"])
    if not Run("bosses", rest) then E:Print("  " .. L["The walkthrough opens when you enter the dungeon."]) end
    E:Print(L["3. Gear it has for you"])
    Run("dungeongear", "")
    if E.DungeonIntel then E:Print(L["Your own order of dungeons: /ag dungeonplan list, add <dungeon> or suggest."]) end
end, L["one plan for a dungeon, or your own order of dungeons (/ag dungeonplan [dungeon] or list||add||suggest||up||down||done||remove||clear)"])

---------------------------------------------------------------------------
-- What to do at 60 (80)
---------------------------------------------------------------------------

-- The path, in order: { key, text, done(state) }. state: what the checks found.
EP.PATH = {
    { key = "gear", text = L["Pre-raid gear from dungeons, quests and crafts (/ag preraid)"],
        done = function(s) return (s.gearShare or 0) >= 0.8 end },
    { key = "attune", text = L["Attunements: Molten Core first, then Onyxia and Blackwing Lair (/ag attunements)"],
        done = function(s) return (s.attune or 0) >= 1 end },
    { key = "fire", text = L["Fire resistance for Molten Core, 50 or more"],
        done = function(s) return (s.fire or 0) >= 1 end },
    { key = "reps", text = L["Reputations that give gear and keys (/ag reps)"], optional = true,
        done = function() return false end },
    { key = "supplies", text = L["Raid supplies: potions, food, resistances (/ag raidcheck)"],
        done = function(s) return (s.supplies or 0) >= 1 end },
    { key = "raid", text = L["Raid: /ag ready says what's left to fix"],
        done = function(s) return (s.score or 0) >= 90 end },
}

-- What's done on the path, from RaidReady's check: state table.
function EP:State()
    local RR = E.RaidReady
    if not (RR and RR.Check) then return {} end
    local ok, score, _, parts = pcall(RR.Check, RR)
    if not ok then return {} end
    parts = parts or {}
    return { score = score, gearShare = parts.gear, attune = parts.attune, supplies = parts.supplies, fire = parts.fire }
end

-- The steps with done flags, and the first one not done.
function EP:Path(state)
    state = state or self:State()
    local out, nextStep = {}, nil
    for _, p in ipairs(self.PATH) do
        local done = p.done(state) and true or false
        out[#out + 1] = { text = p.text, done = done, optional = p.optional }
        if not done and not p.optional and not nextStep then nextStep = #out end
    end
    return out, nextStep
end

E:RegisterSlash("at60", function(rest)
    -- 9.0 (9160): the checklist from leveling to the endgame (CampaignContinuity.lua).
    local CC = E.CampaignContinuity
    local word = tostring(rest or ""):lower():match("^%s*(%a+)")
    if CC and (word == "list" or word == "tick" or word == "untick" or word == "clear") then return CC:SayTransition(rest) end
    local level = (UnitLevel and UnitLevel("player")) or 1
    if level < 60 then E:Print((L["At 60 this is your path. You're %d: the leveling guides come first."]):format(level)) end
    local path, nextStep = EP:Path()
    E:Print(L["From your first day at 60:"])
    for i, p in ipairs(path) do
        local mark = p.done and "|cff66ff66" .. L["done"] .. "|r" or (i == nextStep and "|cffffd966" .. L["next"] .. "|r")
            or (p.optional and L["(any time)"]) or ""
        E:Print(("  %d. %s %s"):format(i, p.text, mark))
    end
    -- 9.0 (9250): the unlocks seen so far, one line each (EndgameActivities.lua).
    local EA = E.EndgameActivities
    if EA and EA.Recap then
        local rows = EA.Recap(EA:Attunements(false), EA:Look())
        for _, r in ipairs(rows) do E:Print("  " .. EA.RecapLine(r)) end
        E:Print("  " .. L["/ag endgame map shows each unlock quest by quest; /ag endgame recap sums them up."])
    end
end,L["what to do at 60, in order, with what's done (/ag at60 list: a checklist from leveling to the endgame)"])
