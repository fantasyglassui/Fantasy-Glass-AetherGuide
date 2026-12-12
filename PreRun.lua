-- AetherGuide/PreRun.lua
-- Pre-run quest checklist (roadmap, 4.0): before a dungeon, the quests for
-- it you can still pick up, and where.
--   /ag prerun <dungeon>   ("/ag prerun deadmines"); with no name, the
--                          dungeon you're in or the one your step is about
-- Entering a dungeon with quests for it still waiting in the world, a line
-- in chat says how many (once per visit). The quests come from every loaded
-- guide's pickups marked with that dungeon (the campaign's dungeon quests,
-- the routes, the packs).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local PR = {}
Engine.PreRun = PR

Engine:RegisterSetting({
    key = "preRunReminder", section = "quests", default = true,
    label = "Dungeon quest reminder",
    tooltip = "When you enter a dungeon, say how many of its quests you haven't picked up yet (/ag prerun lists them).",
})

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Level() return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0) end

-- Does a step's dungeon match what was asked? Case and "The " don't matter. Pure.
function PR.Matches(stepDungeon, want)
    if type(stepDungeon) ~= "string" or type(want) ~= "string" or want == "" then return false end
    local a = stepDungeon:lower():gsub("^the ", "")
    local b = want:lower():gsub("^the ", "")
    return a == b or a:find(b, 1, true) ~= nil
end

-- Make sure the campaign's dungeon quest guides are loaded (they load on demand).
local function LoadDungeonQuests()
    if not (Engine.GetUnloadedGuides and Engine.EnsureGuideLoaded) then return end
    for id, g in pairs(Engine:GetUnloadedGuides() or {}) do
        if g.category == "Dungeon quests" then Engine:EnsureGuideLoaded(id) end
    end
end

-- Pickups for a dungeon you can still do: { { questId, note, minLevel } ... }.
function PR:Missing(want, load)
    if load then LoadDungeonQuests() end
    local out, seen = {}, {}
    for _, g in pairs(Engine:GetAllGuides() or {}) do
        for _, s in ipairs(g.steps or {}) do
            local q = s.questId
            if s.action == "ACCEPT" and q and not seen[q] and PR.Matches(s.dungeon, want) and Engine:IsStepApplicable(s) then
                seen[q] = true
                local have = C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q)
                if not have and not Engine:IsQuestDone(q) and Engine:QuestAvailability(s, g) ~= "closed" then
                    out[#out + 1] = { questId = q, note = s.note, minLevel = tonumber(s.minLevel) }
                end
            end
        end
    end
    table.sort(out, function(a, b) return (a.minLevel or 0) < (b.minLevel or 0) end)
    return out
end

function PR:CurrentDungeon()
    if IsInInstance and GetInstanceInfo then
        local inside, kind = IsInInstance()
        if inside and (kind == "party" or kind == "raid") then return (GetInstanceInfo()) end
    end
    local step = Engine:GetActiveStep()
    return step and step.dungeon or nil
end

Engine:RegisterSlash("prerun", function(rest)
    local want = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if want == "" then want = PR:CurrentDungeon() end
    if not want then return Say(L["which dungeon? Type /ag prerun <dungeon name>."]) end
    local list = PR:Missing(want, true)
    if #list == 0 then return Say((L["nothing left to pick up for %s."]):format(want)) end
    Say((L["quests for %s you haven't picked up yet:"]):format(want))
    local level = Level()
    for _, m in ipairs(list) do
        local wait = m.minLevel and m.minLevel > level and (" " .. (L["(from level %d)"]):format(m.minLevel)) or ""
        AetherGuide.Out("  - " .. (m.note or (L["Quest #%s"]):format(m.questId)) .. wait)
    end
end, L["the quests for a dungeon you can still pick up, and where (/ag prerun <dungeon>)"])

local told = {}
local events = AetherGuide:EventFrame("PreRun")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("preRun", function()
    if not Engine:GetSetting("preRunReminder") or not (IsInInstance and GetInstanceInfo) then return end
    local inside, kind = IsInInstance()
    if not inside or kind ~= "party" then return end
    local name = GetInstanceInfo()
    if not name or told[name] then return end
    told[name] = true
    local n = #PR:Missing(name, false)
    if n > 0 then Say((L["%d quests for %s are still waiting outside. /ag prerun lists them."]):format(n, name)) end
end))
