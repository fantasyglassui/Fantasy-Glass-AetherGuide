-- AetherGuide/HardcoreCompanion.lua
-- Hardcore companion (roadmap, 4.0):
--   * /ag risk rates the next stretch of your route (the next 30 steps that
--     apply to you): steps the route warns about, group steps, dungeons and
--     quests whose monsters are well above your level, with the riskiest named.
--   * Close calls: when your health drops under 20% and you live, AetherGuide
--     notes where and on which step. /ag closecalls lists them, so you can
--     see which parts of a route have been dangerous for you.
-- Advice only: it never moves you or fights for you.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local HC = {}
Engine.HardcoreCompanion = HC

HC.AHEAD = 30
HC.LOW = 0.20       -- health share that counts as a close call
HC.SAFE = 0.50      -- back above this: you made it
HC.KEEP = 20        -- close calls remembered per character

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function Level() return math.max(UnitLevel and UnitLevel("player") or 1, Engine.knownLevel or 0) end

---------------------------------------------------------------------------
-- Risk rating
---------------------------------------------------------------------------
-- Points for one step, and why. Pure apart from the reference risk lookup.
function HC.StepRisk(step, level, risk)
    local points, why = 0, nil
    if step.warn then points, why = points + 3, step.warn end
    if step.dungeon then points, why = points + 3, why or (L["dungeon: %s"]):format(tostring(step.dungeon)) end
    local group = tonumber(step.groupSize) or 1
    if group > 1 then points, why = points + 2, why or (L["meant for %d players"]):format(group) end
    if risk then
        if risk.elite then points, why = points + 2, why or L["possible elite monsters"] end
        if risk.maxLevel and risk.maxLevel >= level + 3 then
            points, why = points + 2, why or (L["monsters up to level %d"]):format(risk.maxLevel)
        end
    end
    return points, why
end

-- "low", "medium" or "high" for a total. Pure.
function HC.Rating(total)
    if total >= 15 then return "high" end
    if total >= 6 then return "medium" end
    return "low"
end

function HC:Rate(guide, fromIdx)
    local R = Engine.ReferenceWorld
    local level = Level()
    local total, worst, worstIdx, worstWhy, n = 0, 0, nil, nil, 0
    for i = fromIdx or 1, #guide.steps do
        local s = guide.steps[i]
        if Engine:IsStepApplicable(s) and not Engine:IsStepSkipped(guide.id, i) then
            n = n + 1
            local risk = R and R.Risk and s.questId and R:Risk(s.questId) or nil
            local p, why = HC.StepRisk(s, level, risk)
            total = total + p
            if p > worst then worst, worstIdx, worstWhy = p, i, why end
            if n >= self.AHEAD then break end
        end
    end
    return HC.Rating(total), total, worstIdx, worstWhy, n
end

local RATING_TEXT = { low = L["low"], medium = L["medium"], high = L["high"] }

HC.SUB = HC.SUB or {}   -- /ag risk <word>: more risk tools (HardcoreGuardian.lua)

Engine:RegisterSlash("risk", function(rest)
    local word, more = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local sub = word and HC.SUB[word:lower()]
    if sub then return sub(more) end
    local _, idx, guide = Engine:GetActiveStep()
    if not guide then return Say(L["No guide is active."]) end
    local rating, _, worstIdx, why, n = HC:Rate(guide, idx)
    Say((L["risk over the next %d steps: %s."]):format(n, RATING_TEXT[rating]))
    if worstIdx then
        local note = Engine.GetStepNote and Engine:GetStepNote(guide.steps[worstIdx], guide, worstIdx) or guide.steps[worstIdx].note or ""
        AetherGuide.Out("  " .. (L["Riskiest: step %d (%s): %s"]):format(worstIdx, tostring(why or ""), note))
    end
    AetherGuide.Out("  " .. L["The data isn't complete: no warning doesn't mean it's safe."])
    if next(HC.SUB) then AetherGuide.Out("  " .. L["More: /ag risk journey, compare, prep, chains, panel, retreat, note, lock, excluded, why, rules, downgrade."]) end
end, L["how risky the next stretch of your route is, for hardcore players"])

---------------------------------------------------------------------------
-- Close calls
---------------------------------------------------------------------------
local function Log()
    if not AetherGuideCharDB then return {} end
    AetherGuideCharDB.closeCalls = AetherGuideCharDB.closeCalls or {}
    return AetherGuideCharDB.closeCalls
end

HC.low = nil -- { zone, step, guide, at } while health is low

-- Track health. Pure on its inputs: share of health, the state, where you are.
-- Returns the new state and a finished close call (or nil).
function HC.Watch(state, share, where)
    if not share then return state, nil end
    if share <= HC.LOW and not state then return where, nil end
    if state and share >= HC.SAFE then return nil, state end
    return state, nil
end

function HC:Where()
    local step, idx, guide = Engine:GetActiveStep()
    local zone = GetRealZoneText and GetRealZoneText() or nil
    local w = { zone = zone, step = idx, guide = guide and guide.title or nil, at = (time and time()) or 0 }
    -- The quest and objective, for danger evidence (5.0 #81).
    if type(step) == "table" and tonumber(step.questId) then
        w.questId = tonumber(step.questId)
        w.objective = type(step.objective) == "string" and step.objective or nil
    end
    w.t = AetherGuide.Plain(GetTime and GetTime()) or nil
    -- Where on the map (5.0 #86): so the route can warn you near it next time.
    local R = Engine.ReferenceWorld
    if R and R.PlayerPoint then
        local m, x, y = R:PlayerPoint()
        if m and x and y then w.map, w.x, w.y = m, math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10 end
    end
    return w
end

function HC:OnHealth()
    local P = AetherGuide.Plain
    local hp, max = P(UnitHealth and UnitHealth("player")), P(UnitHealthMax and UnitHealthMax("player"))
    if not hp or not max or max <= 0 then return end
    local share = hp / max
    -- Capture the incident location only on entry, never on ordinary heals.
    if not self.low and share > HC.LOW then return end
    if UnitIsDeadOrGhost and P(UnitIsDeadOrGhost("player")) then self.low = nil return end
    local done
    self.low, done = HC.Watch(self.low, share, self.low or self:Where())
    -- What brought you low (5.0 #82): the hardest hitter from just before
    -- your health dropped until you're safe again.
    local DE = Engine.DangerEvidence
    if done and DE and DE.CurrentThreat then
        local by = DE:CurrentThreat(done.t and (done.t - 10) or nil)
        pcall(DE.Record, DE, "c", { questId = done.questId, objective = done.objective, map = done.map, x = done.x, y = done.y }, by)
        done.by = by
    end
    if done and Engine:GetSetting("recordCloseCalls") ~= false then
        local log = Log()
        table.insert(log, 1, done)
        while #log > self.KEEP do table.remove(log) end
        if done.zone then
            Say((L["close call in %s. That's %d noted; /ag closecalls lists them."]):format(done.zone, #log))
        else
            Say((L["close call. That's %d noted; /ag closecalls lists them."]):format(#log))
        end
    end
end

Engine:RegisterSlash("closecalls", function(rest)
    local log = Log()
    if (rest or ""):lower():match("^clear") then
        for i = #log, 1, -1 do log[i] = nil end
        return Say(L["close calls cleared."])
    end
    if #log == 0 then return Say(L["no close calls noted on this character. Long may it last."]) end
    Say(L["your close calls, newest first:"])
    for i, c in ipairs(log) do
        local when = Engine.Dates and Engine.Dates:DateTime(c.at) or ""
        AetherGuide.Out(("  %d. %s, %s%s"):format(i, when, tostring(c.zone or "?"),
            c.step and (" " .. (L["(%s, step %d)"]):format(tostring(c.guide or "?"), c.step)) or ""))
    end
end, L["where your health dropped under 20% and you lived (/ag closecalls clear empties it)"])

-- The shared event hub filters other units and isolates callback failures.
Engine:OnPlayerHealth("HardcoreCompanion", function(_, unit)
    if not Engine.saveBlocked and Engine.Plain(unit) == "player" then HC:OnHealth() end
end, function(share) return HC.low ~= nil or share <= HC.LOW end)
