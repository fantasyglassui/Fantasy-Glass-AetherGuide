-- AetherGuide/GuideEngine.lua (5.0, phase 3): a smarter guide engine.
--
--   Here now          the dashboard's For you picks include the guide with the
--                     most quests where you stand (21)
--   Outleveled        a setting skips quests that have turned grey, with the
--                     steps that follow them (22)
--   Missed quests     a step for a quest you never took says where to get it,
--                     and offers another quest nearby to do instead (23, 24)
--   Session plan      /ag now 45 stops at a hand-in, so nothing is left
--                     half done (25)
--   Balanced picks    picks weigh level fit, quests here, steps left, danger
--                     and time together (26)
--   Difficulty        each guide's difficulty and what to bring (27)
--   Checkpoints       the last places you were in each guide, to go back to
--                     after a break, a reload or a guide update (28)
--   Requirements      what a guide needs before it's suggested (29)
--   Confidence        whether a guide was checked against the quest data,
--                     played in game, or made by a player (30)
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GE = {}
E.GuideEngine = GE

local QUEST_ACTIONS = { ACCEPT = true, COMPLETE = true, TURNIN = true }

local function PlayerLevel()
    return math.max(UnitLevel and UnitLevel("player") or 1, E.knownLevel or 0)
end
GE.PlayerLevel = PlayerLevel

local function OnQuest(qid)
    if not (C_QuestLog and C_QuestLog.IsOnQuest) then return false end
    local ok, on = pcall(C_QuestLog.IsOnQuest, qid)
    return ok and on == true
end

local function Done(qid) return E.IsQuestDone and E:IsQuestDone(qid) or false end

local function PlayerMap()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local ok, m = pcall(C_Map.GetBestMapForUnit, "player")
    return ok and E.Plain(m) or nil
end

local function MapName(id)
    if not (id and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, id)
    return ok and info and E.Plain(info.name) or nil
end

---------------------------------------------------------------------------
-- Grey quests (22)
---------------------------------------------------------------------------

-- Is the quest grey for you now (too far below your level to give much)?
function GE:IsGrey(qid, level)
    local ql = E:QuestLevel(qid)
    if not ql then return false end
    local Tidy = E.QuestLogTidy
    if Tidy and Tidy.IsGrey then return Tidy:IsGrey(ql, level or PlayerLevel()) end
    return (level or PlayerLevel()) - ql > 5
end

E:RegisterSetting({
    key = "skipOutleveled", section = "quests", default = false,
    label = "Skip quests you've outleveled",
    tooltip = "Leveled faster than the route? Quests that have turned grey for you are skipped, with the steps that follow them. Quests already in your quest log stay.",
    onChange = function() if E.InvalidateApplicableIndices then E:InvalidateApplicableIndices() end; E:FireEvent("ROUTE_FILTER_CHANGED") end,
})

-- A quest step applies unless the setting is on, you haven't got the quest and it's grey.
E:RegisterStepCondition("questId", function(qid, step)
    if not QUEST_ACTIONS[step.action] then return true end
    if E:GetSetting("skipOutleveled") ~= true then return true end
    if OnQuest(qid) or Done(qid) then return true end
    return not GE:IsGrey(qid)
end)

---------------------------------------------------------------------------
-- Requirements (29) and difficulty (27)
---------------------------------------------------------------------------

-- What the guide needs that you haven't got: { { kind, text } ... }.
function GE:Requirements(g, level)
    local out = {}
    if type(g) ~= "table" then return out end
    level = level or PlayerLevel()
    if g.minLevel and level < g.minLevel - 2 then
        out[#out + 1] = { kind = "level", text = (L["Starts at level %d (you're %d)."]):format(g.minLevel, level) }
    end
    local seen = 0
    for _, s in ipairs(g.steps or {}) do
        if s.action == "ACCEPT" and s.questId and (not E.IsStepApplicable or E:IsStepApplicable(s)) then
            seen = seen + 1
            local _, need = E:QuestLevel(s.questId)
            if need and need > level and not out.levelQuest then
                out.levelQuest = true
                out[#out + 1] = { kind = "quest", text = (L["%s needs level %d."]):format(E:QuestTitle(s.questId) or ("#" .. s.questId), need) }
            end
            for _, pre in ipairs(type(s.pre) == "table" and s.pre or {}) do
                if not Done(pre) and not OnQuest(pre) and not out["pre" .. pre] then
                    local inGuide = false
                    for _, t in ipairs(g.steps) do if t.questId == pre and t.action == "TURNIN" then inGuide = true; break end end
                    if not inGuide then
                        out["pre" .. pre] = true
                        out[#out + 1] = { kind = "pre", text = (L["Do %s first (it isn't in this guide)."]):format(E:QuestTitle(pre) or ("#" .. pre)) }
                    end
                end
            end
            if seen >= 15 then break end
        end
    end
    return out
end

-- { rating = "easy"|"normal"|"hard"|"group", elites, group, above, prep = { ... } }
function GE:Difficulty(g, level)
    local d = { elites = 0, group = 0, above = 0, prep = {} }
    if type(g) ~= "table" then d.rating = "normal"; return d end
    level = level or math.max(PlayerLevel(), g.minLevel or 1)
    local top = g.maxLevel or level
    for _, s in ipairs(g.steps or {}) do
        if (tonumber(s.groupSize) or 0) >= 2 then d.group = d.group + 1 end
        if s.elite or (s.note and tostring(s.note):lower():find("elite", 1, true)) then d.elites = d.elites + 1 end
        if s.action == "ACCEPT" and s.questId then
            local ql = E:QuestLevel(s.questId)
            if ql and ql > top + 1 then d.above = d.above + 1 end
        end
    end
    if d.group >= 3 then d.rating = "group"
    elseif d.elites >= 3 or d.above >= 3 then d.rating = "hard"
    elseif d.elites == 0 and d.group == 0 and d.above == 0 then d.rating = "easy"
    else d.rating = "normal" end
    if d.group > 0 then d.prep[#d.prep + 1] = (L["A group for %d steps (/ag lfg writes the message)."]):format(d.group) end
    if d.elites > 0 then d.prep[#d.prep + 1] = (L["Potions or bandages for %d steps with elites."]):format(d.elites) end
    if d.above > 0 then d.prep[#d.prep + 1] = (L["%d quests above the guide's top level: come a level early or bring a friend."]):format(d.above) end
    if #d.prep == 0 then d.prep[1] = L["Food and drink, and room in your bags."] end
    return d
end

GE.RATING_TEXT = { easy = L["Easy"], normal = L["Normal"], hard = L["Hard"], group = L["Needs a group"] }

---------------------------------------------------------------------------
-- Confidence (30): checked, played, or made by a player
---------------------------------------------------------------------------

E.guideChecks = E.guideChecks or { checked = {}, played = {} }

E.guideChecks.sources = E.guideChecks.sources or {}
E.guideChecks.hand = E.guideChecks.hand or {}

-- The content's GuideChecks.lua says which guides passed the quest data check
-- and which were played through, and (5.0 #40) where each guide's steps come
-- from: RegisterGuideChecks({ id, ... }, { id = "2026-12-10" },
--   { { by = "generator", data = "QuestieDB abc1234", built = date, checked = date, ids = { id, ... } }, ...,
--     hand = { questId, ... } })   -- steps whose notes were written by hand
function E:RegisterGuideChecks(checked, played, sources)
    for _, id in ipairs(checked or {}) do self.guideChecks.checked[id] = true end
    for id, date in pairs(played or {}) do self.guideChecks.played[id] = date end
    for _, src in ipairs(type(sources) == "table" and sources or {}) do
        if type(src) == "table" then
            for _, id in ipairs(type(src.ids) == "table" and src.ids or {}) do self.guideChecks.sources[id] = src end
        end
    end
    for _, q in ipairs(type(sources) == "table" and type(sources.hand) == "table" and sources.hand or {}) do
        self.guideChecks.hand[q] = true
    end
end

-- Where a step comes from (#40): { kind = "hand"|"data"|"player"|"guide", by, data, built, checked }.
function GE:Source(g, step)
    if type(g) ~= "table" then return nil end
    local c = E.guideChecks
    local src = c.sources[g.id]
    local out = { kind = "guide" }
    if g.imported or g.shared or g.recorded or g.userMade then out.kind = "player"
    elseif src then
        out.kind, out.by, out.data, out.built, out.checked = "data", src.by, src.data, src.built, src.checked
    end
    if type(step) == "table" and step.questId and c.hand[step.questId] and out.kind ~= "player" then out.kind = "hand" end
    return out
end

GE.SOURCE_TEXT = {
    hand = L["Written by hand"],
    data = L["Built from the quest data"],
    player = L["Made by a player: not checked"],
    guide = L["Written by hand"],
}

-- "Built from the quest data (QuestieDB abc1234), checked 2026-12-10."
function GE:SourceText(g, step)
    local s = self:Source(g, step)
    if not s then return nil end
    local text = self.SOURCE_TEXT[s.kind] or s.kind
    if s.data then text = text .. " (" .. tostring(s.data) .. ")" end
    if s.checked then text = (L["%s, checked %s."]):format(text, tostring(s.checked)) else text = text .. "." end
    return text
end

-- "played", "checked", "player" (a route someone made) or "guide" (written by
-- us, not in the check list), and the date it was played.
function GE:Confidence(g)
    if type(g) ~= "table" then return nil end
    local c = E.guideChecks
    if c.played[g.id] then return "played", c.played[g.id] end
    if c.checked[g.id] then return "checked" end
    if g.imported or g.shared or g.recorded or g.userMade then return "player" end
    return "guide"
end

GE.CONFIDENCE_TEXT = {
    played = L["Played through in game"],
    checked = L["Checked against the quest data"],
    player = L["Made by a player: not checked"],
    guide = L["Written by hand"],
}

function GE:ConfidenceText(g)
    local kind, date = self:Confidence(g)
    if not kind then return nil end
    local text = self.CONFIDENCE_TEXT[kind]
    if kind == "played" and date then text = text .. " (" .. tostring(date) .. ")" end
    return text
end

---------------------------------------------------------------------------
-- Picks: here now (21), requirements (29), balance (26)
---------------------------------------------------------------------------

-- How many quests the guide still has for you on this map.
function GE:QuestsHere(g, mapId, level)
    if not (g and type(g.steps) == "table" and mapId) then return 0 end
    level = level or PlayerLevel()
    local n = 0
    for _, s in ipairs(g.steps) do
        if s.action == "ACCEPT" and s.zoneMapId == mapId and s.questId and not Done(s.questId) and not OnQuest(s.questId)
            and not GE:IsGrey(s.questId, level) and (not E.IsStepApplicable or E:IsStepApplicable(s)) then
            n = n + 1
        end
    end
    return n
end

-- A score to order guides that fit: quests here, level fit, how much is left,
-- danger and length weighed together. Higher is better.
function GE:Score(e, level, mapId, session)
    level = level or PlayerLevel()
    local g = e.guide
    local score = 0
    local mid = ((e.minLevel or level) + (e.maxLevel or level)) / 2
    score = score - math.abs(level - mid) * 2                      -- level fit
    if g then
        score = score + math.min(self:QuestsHere(g, mapId, level), 10) * 3   -- no travel to start
        local d = self:Difficulty(g, level)
        if d.rating == "hard" then score = score - 4 elseif d.rating == "group" then score = score - 6 end
        local steps = #(g.steps or {})
        if session == "30m" and steps > 60 then score = score - 5 end   -- too long for a short session
        if session == "2h" and steps < 20 then score = score - 2 end
    end
    if #self:Requirements(g or {}, level) > 0 then score = score - 20 end
    return score
end

local function WrapPicks()
    local D = E.Dashboard
    if not (D and D.Picks) or D.picksWrapped then return end
    D.picksWrapped = true
    local base = D.Picks
    D.Picks = function(entries, level, opts)
        local picks = base(entries, level, opts)
        opts = opts or {}
        level = level or PlayerLevel()
        -- Requirements: drop picks you can't start yet.
        for i = #picks, 1, -1 do
            local g = picks[i].entry and picks[i].entry.guide
            if g and #GE:Requirements(g, level) > 0 and picks[i].entry.id ~= opts.active then table.remove(picks, i) end
        end
        -- Here now: the guide with the most quests where you stand.
        local mapId = PlayerMap()
        if mapId then
            local taken = {}
            for _, p in ipairs(picks) do taken[p.entry.id] = true end
            local best, bestN, bestScore = nil, 1, -math.huge   -- at least 2 quests here
            for _, e in ipairs(entries) do
                if e.owned ~= false and e.guide and not taken[e.id] and e.id ~= opts.active and (not opts.hidden or not opts.hidden[e.id])
                    and (not D.Fits or D.Fits(e, level)) then
                    local n = GE:QuestsHere(e.guide, mapId, level)
                    if n > bestN or (n == bestN and best and GE:Score(e, level, mapId, opts.session) > bestScore) then
                        best, bestN, bestScore = e, n, GE:Score(e, level, mapId, opts.session)
                    end
                end
            end
            if best then
                local where = MapName(mapId) or L["this zone"]
                local p = { entry = best, why = (L["%d quests here in %s"]):format(bestN, where), mark = D.MarkOf and D.MarkOf(best) }
                table.insert(picks, math.min(2, #picks + 1), p)
                local max = opts.max or 4
                while #picks > max do table.remove(picks) end
            end
        end
        return picks
    end
end

---------------------------------------------------------------------------
-- Missed quests and replacements (23, 24)
---------------------------------------------------------------------------

-- For a step whose quest you never took: the step that gives it, and another
-- quest nearby you could do instead. nil when the step is fine.
function GE:Recovery(step, g, idx)
    if not (step and g and step.questId) then return nil end
    if step.action ~= "COMPLETE" and step.action ~= "TURNIN" then return nil end
    local qid = step.questId
    if OnQuest(qid) or Done(qid) then return nil end
    local from
    for i = (idx or #g.steps) - 1, 1, -1 do
        local s = g.steps[i]
        if s.action == "ACCEPT" and s.questId == qid then from = i; break end
    end
    local instead
    for i = (idx or 0) + 1, math.min(#g.steps, (idx or 0) + 40) do
        local s = g.steps[i]
        if s.action == "ACCEPT" and s.questId and s.questId ~= qid and s.zoneMapId == step.zoneMapId
            and not Done(s.questId) and not OnQuest(s.questId) and not GE:IsGrey(s.questId)
            and (not E.IsStepApplicable or E:IsStepApplicable(s)) then
            instead = i; break
        end
    end
    return { from = from, instead = instead }
end

E:RegisterSetting({
    key = "missedQuestHelp", section = "quests", default = true,
    label = "Help with quests you didn't take",
    tooltip = "When a step is for a quest that isn't in your log, say which step gives it and offer a quest nearby to do instead.",
})

E:RegisterNoteLine("missedQuest", function(step, g, idx)
    if E:GetSetting("missedQuestHelp") == false then return end
    local r = GE:Recovery(step, g, idx)
    if not r then return end
    local name = E:QuestTitle(step.questId) or ("#" .. step.questId)
    local parts = {}
    if r.from then
        parts[#parts + 1] = (L["You haven't taken %s: it's from step %d."]):format(name, r.from)
    else
        parts[#parts + 1] = (L["You haven't taken %s."]):format(name)
    end
    if r.instead then
        local other = g.steps[r.instead]
        parts[#parts + 1] = (L["Or do %s nearby instead (step %d), and /ag skip this one."]):format(E:QuestTitle(other.questId) or ("#" .. other.questId), r.instead)
    end
    return table.concat(parts, " ")
end, 45)

---------------------------------------------------------------------------
-- Session plan (25): /ag now <minutes> stops at a hand-in
---------------------------------------------------------------------------
-- /ag now (Together.lua) counts steps at your pace. Its stopping point moves
-- back to the last hand-in within reach, so the session doesn't end with
-- quests half done (unless there's no hand-in at all in that stretch).

-- reach (from Together.Reach) moved back to the last TURNIN after fromIdx; returns index, steps.
function GE.SnapToTurnin(guide, fromIdx, reach, n)
    for i = reach, fromIdx + 1, -1 do
        local s = guide.steps[i]
        if s and s.action == "TURNIN" and E:IsStepApplicable(s) then
            if i == reach then return reach, n end
            local cut = 0
            for j = i + 1, reach do if E:IsStepApplicable(guide.steps[j]) then cut = cut + 1 end end
            return i, n - cut
        end
    end
    return reach, n
end

local function WrapNow()
    local TG = E.Together
    if not (TG and TG.Reach) or TG.engineWrapped then return end
    TG.engineWrapped = true
    local base = TG.Reach
    TG.Reach = function(guide, fromIdx, perHour, minutes)
        local reach, n = base(guide, fromIdx, perHour, minutes)
        return GE.SnapToTurnin(guide, fromIdx, reach, n)
    end
end

---------------------------------------------------------------------------
-- Checkpoints (28)
---------------------------------------------------------------------------

GE.MAX_CHECKPOINTS = 10
GE.CHECKPOINT_EVERY = 10   -- steps

local function Checkpoints()
    if not AetherGuideCharDB then return {} end
    if type(AetherGuideCharDB.checkpoints) ~= "table" then AetherGuideCharDB.checkpoints = {} end
    return AetherGuideCharDB.checkpoints
end
GE.Checkpoints = Checkpoints

-- Saves where you are: the guide, the step's lasting id (so it still finds
-- the spot after a guide update), its number and your level.
function GE:Checkpoint(g, idx, why)
    if not (g and idx and g.steps and g.steps[idx]) then return end
    local list = Checkpoints()
    local last = list[#list]
    local s = g.steps[idx]
    -- 9.0 (9127): the step's content identity too, so a step without a
    -- lasting id is still found after the guide's steps move.
    local okId, ident = pcall(E.RouteStepIdentity, E, g, idx)
    if last and not last.cleared and last.guide==g.id and last.index==idx
        and okId and last.ident==ident and last.quest==s.questId then return end
    list[#list + 1] = { guide = g.id, index = idx, stepId = type(s.stepId) == "string" and s.stepId or nil,
        ident = okId and type(ident) == "string" and ident or nil,
        quest = s.questId, level = PlayerLevel(), at = (time and time()) or os.time(), why = why }
    while #list > self.MAX_CHECKPOINTS do table.remove(list, 1) end
end

-- The step a checkpoint points at now: by its lasting id, then its quest, then its number.
function GE:Resolve(cp)
    local g = cp and E:GetGuide(cp.guide)
    if not g then return nil end
    if cp.stepId then for i, s in ipairs(g.steps) do if s.stepId == cp.stepId then return g, i end end end
    if cp.ident and E.RouteLayoutOf then
        local best
        for i, id in ipairs(E:RouteLayoutOf(g)) do
            if id == cp.ident and (not best or math.abs(i - cp.index) < math.abs(best - cp.index)) then best = i end
        end
        if best then return g, best end
    end
    if cp.quest then
        local best
        for i, s in ipairs(g.steps) do
            if s.questId == cp.quest and (not best or math.abs(i - cp.index) < math.abs(best - cp.index)) then best = i end
        end
        if best then return g, best end
    end
    return g, math.min(cp.index, #g.steps)
end

-- 9.0 (9127): after an interrupted session (an error part way through
-- choosing a guide, a pack that failed to load and was cleared), the
-- character can come back with no guide while its last checkpoint names one
-- that is loaded. Then the guide comes back at that checkpoint's step, found
-- by its lasting id or content. Only the place is restored: nothing is taken,
-- handed in, used or targeted for you, and in combat it waits for the fight
-- to end. A guide you stopped following yourself (STEP_CHANGED without a
-- guide) isn't brought back.
function GE:RecoverInterrupted()
    if E.JourneyState and E.JourneyState:IsStopped() then return false end
    local db = AetherGuideCharDB
    if not db or db.activeGuideId ~= nil then return false end
    local list = Checkpoints()
    local cp = list[#list]
    if type(cp)~="table" or cp.cleared then return false end
    local id,ident,stepID,quest=cp.guide,cp.ident,cp.stepId,cp.quest
    if type(id)~="string" or not (ident or stepID) then return false end
    local revision=E.JourneyState and E.JourneyState.revision
    local function unique()
        local g=E:GetGuide(id)
        if not g then return end
        local found
        for i,s in ipairs(g.steps) do
            local same=stepID and s.stepId==stepID
            if not stepID and ident and E.StableStepIdentity then same=E:StableStepIdentity(s)==ident end
            if same then
                if found or (quest and quest~=s.questId) then return end
                found=i
            end
        end
        if found and E:FindApplicableStep(g,found,1)==found then return g,found end
    end
    local function restore()
        if E.JourneyState and E.JourneyState:IsStopped() then return end
        if db~=AetherGuideCharDB or db.activeGuideId~=nil or db.checkpoints~=list
            or cp~=list[#list] or cp.cleared or cp.ident~=ident or cp.guide~=id
            or cp.stepId~=stepID or cp.quest~=quest then return end
        if E.JourneyState and revision~=E.JourneyState.revision then return end
        if not E:GetGuide(id) and E.EnsureGuideLoaded then E:EnsureGuideLoaded(id) end
        local g,idx=unique()
        if not g then return end
        if E:SelectGuide(g.id, idx) then
            E:Print((L["Your guide was interrupted last time. Back to %s, step %d."]):format(g.title or g.id, idx))
        end
    end
    if E.OutOfCombat then
        local ran,why=E:OutOfCombat("checkpointRestore",restore)
        return (ran and db.activeGuideId==id) or why=="queued" or why=="replaced",why
    end
    restore()
    return db.activeGuideId==id
end
-- Started with the features (Foundation.lua's startup graph, 9123): only
-- once the checkpoints' service is there.
if E.Provide then E:Provide("Checkpoints", { Resolve = function(cp) return GE:Resolve(cp) end, List = Checkpoints }) end
if E.DeclareFeature then
    E:DeclareFeature("CheckpointRecovery", { needs = { "Checkpoints" }, start = function() GE:RecoverInterrupted() end })
else
    E:RegisterCallback("ENGINE_READY", function() GE:RecoverInterrupted() end)
end

local lastZone, sinceSave = nil, 0
E:RegisterCallback("STEP_CHANGED", function(guide)
    local _, idx, g = E:GetActiveStep()
    if not guide and not g then
        local list = Checkpoints()
        if list[#list] then list[#list].cleared = true end
        return
    end
    if not g then return end
    sinceSave = sinceSave + 1
    local s = g.steps[idx]
    local zone = s and s.zoneMapId
    if zone ~= lastZone then lastZone = zone; GE:Checkpoint(g, idx, "zone"); sinceSave = 0
    elseif sinceSave >= GE.CHECKPOINT_EVERY then GE:Checkpoint(g, idx, "steps"); sinceSave = 0 end
end)
E:OnGameEvent("PLAYER_LOGOUT", "GuideEngine", function()
    local _, idx, g = E:GetActiveStep()
    GE:Checkpoint(g, idx, "logout")
end)

E:RegisterSlash("checkpoints", function(rest)
    local n = tonumber((tostring(rest or "")):match("(%d+)"))
    local list = Checkpoints()
    if #list == 0 then E:Print(L["No checkpoints yet: they're saved as you play."]); return end
    if n then
        local cp = list[#list + 1 - n]
        local g, idx = GE:Resolve(cp)
        if not g then E:Print(L["That checkpoint's guide isn't loaded."]); return end
        E:SelectGuide(g.id, idx)
        E:Print((L["Back to %s, step %d."]):format(g.title or g.id, idx))
        return
    end
    for i = #list, math.max(1, #list - 4), -1 do
        local cp = list[i]
        local g = E:GetGuide(cp.guide)
        E:Print(("%d. %s, step %d (level %d)"):format(#list + 1 - i, g and g.title or cp.guide, cp.index, cp.level or 0))
    end
    E:Print(L["/ag checkpoints 2 goes back to the second one."])
end, "the last places you were in your guides; /ag checkpoints 2 goes back to one")

---------------------------------------------------------------------------
-- Other ways to finish (37): another spot for an objective, or a group
---------------------------------------------------------------------------

GE.ALT_AWAY = 12        -- map units: closer than this is the same place

-- The busiest other place on this step's map for its quest's objectives, or nil.
function GE:AltSpot(step)
    if type(step) ~= "table" or step.action ~= "COMPLETE" or not step.questId then return nil end
    local spots = E.RouteData and E.RouteData.alts and E.RouteData.alts[step.questId]
    if not spots then return nil end
    local best
    for _, a in ipairs(spots) do
        local far = not (step.x and step.y) or math.sqrt((a.x - step.x) ^ 2 + (a.y - step.y) ^ 2) >= self.ALT_AWAY
        if tonumber(a.m) == tonumber(step.zoneMapId) and far and (not best or (a.n or 0) > (best.n or 0)) then best = a end
    end
    return best
end

local function HardStep(step)
    return (tonumber(step.groupSize) or 0) >= 2 or step.elite
        or (step.note and tostring(step.note):lower():find("elite", 1, true)) ~= nil
end

E:RegisterSetting({ key = "otherWays", section = "quests", default = true,
    label = L["Show other ways to finish"],
    tooltip = L["On a step to kill or collect, say where else those monsters live (/ag alt sends the arrow there), and on a hard step, that a friend helps."] })

E:RegisterNoteLine("otherWays", function(step)
    if E:GetSetting("otherWays") == false or type(step) ~= "table" then return end
    local parts = {}
    local a = GE:AltSpot(step)
    if a then parts[#parts + 1] = (L["Busy here? They're also at %.0f, %.0f (/ag alt)."]):format(a.x, a.y) end
    if step.action == "COMPLETE" and HardStep(step) then parts[#parts + 1] = L["Hard alone: /ag lfg writes a message to find a friend."] end
    if #parts > 0 then return table.concat(parts, " ") end
end, 60)

-- /ag alt: the arrow to the other spot; again to go back to the step.
GE.altOn = false
E:RegisterSlash("alt", function()
    local step = E.GetActiveStep and E:GetActiveStep()
    local a = GE:AltSpot(step)
    if GE.altOn or not a then
        GE.altOn = false
        if step then E:SetWaypoint(step, true) end
        if not a then E:Print(L["No other spot for this step."]) else E:Print(L["The arrow is back on the step."]) end
        return
    end
    GE.altOn = true
    E:SetWaypoint({ zoneMapId = a.m, x = a.x, y = a.y }, true)
    E:Print((L["The arrow points to the other spot (%.0f, %.0f). /ag alt again to go back."]):format(a.x, a.y))
end, L["another place for this step's objective; again to go back"])
E:RegisterCallback("STEP_CHANGED", function() GE.altOn = false end)

---------------------------------------------------------------------------
-- Guide check page: difficulty, requirements, confidence
---------------------------------------------------------------------------

local function WrapGuideCheck()
    local Q = E.GuideQuality
    if not (Q and Q.Rows) or Q.engineWrapped then return end
    Q.engineWrapped = true
    local base = Q.Rows
    Q.Rows = function(self, g, idx)
        local rows = base(self, g, idx)
        if not g then return rows end
        local add = {}
        local conf = GE:ConfidenceText(g)
        if conf then add[#add + 1] = { text = conf } end
        local src = GE:SourceText(g, idx and g.steps and g.steps[idx])
        if src then add[#add + 1] = { text = src } end
        local d = GE:Difficulty(g)
        add[#add + 1] = { text = (L["Difficulty: %s"]):format(GE.RATING_TEXT[d.rating]), tooltip = table.concat(d.prep, "\n") }
        for _, p in ipairs(d.prep) do add[#add + 1] = { text = (L["Bring: %s"]):format(p) } end
        for _, r in ipairs(GE:Requirements(g)) do add[#add + 1] = { text = r.text } end
        for i = #add, 1, -1 do table.insert(rows, math.min(3, #rows + 1), add[i]) end
        return rows
    end
end

E:RegisterCallback("ENGINE_READY", function() WrapPicks(); WrapGuideCheck(); WrapNow() end)
WrapPicks(); WrapGuideCheck(); WrapNow()
