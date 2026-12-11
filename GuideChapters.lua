-- AetherGuide/GuideChapters.lua
-- 8.0 phase 23 (Aether Guide Experience):
--   Chapters (8228): a long guide is split into chapters, at the guide's own
--     chapter marks (step.chapter = "The Barrens", or guide.chapters =
--     { { at = 40, title = "..." } }) or, without them, where the route
--     moves to another zone (short side trips stay in the chapter they're
--     in). With "Step text: chapters in the title" on, the tracker's title
--     says which chapter you're in and how far through it you are.
--   Difficulty heatmap (8227): how hard each part of the guide is, from the
--     route's own data: the step danger score (StepDanger.lua: monster levels
--     and elites from the reference data, dungeons, group quests, the
--     route's warnings), elites the route marks and long walks. Shown on the
--     guide check page (/ag guidecheck) and by /ag chapters.
-- Nothing is saved. The heat is read from data, so a calm part isn't a
-- promise that it's safe.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GC = {}
E.GuideChapters = GC

GC.LONG = 40          -- a guide with fewer steps has no chapters by zone
GC.MIN_RUN = 8        -- a zone visit shorter than this stays in the chapter around it
GC.SEGMENTS = 12      -- parts of the heatmap for a guide without chapters
GC.WALK = 30          -- map units between two steps in one zone that count as a long walk
GC.RATINGS = { "calm", "some", "hard", "veryhard" }
GC.COLORS = { calm = { 102, 255, 153 }, some = { 255, 217, 102 }, hard = { 255, 159, 102 }, veryhard = { 255, 102, 102 } }
GC.RATING_TEXT = { calm = L["calm"], some = L["some danger"], hard = L["hard"], veryhard = L["very hard"] }
GC.REASON_TEXT = { danger = L["dangerous enemies"], elite = L["elites"], group = L["group quests"],
    dungeon = L["dungeons"], walk = L["long walks"] }

local TRAVEL = { FLY = true, HEARTH = true }

---------------------------------------------------------------------------
-- Chapters (pure)
---------------------------------------------------------------------------
-- { { first, last, title, map, authored }, ... }. mapName(id) names a zone.
-- A guide with no marks and fewer than GC.LONG steps has none.
function GC.Build(guide, mapName)
    local out = {}
    if type(guide) ~= "table" or type(guide.steps) ~= "table" or #guide.steps == 0 then return out end
    local steps = guide.steps
    -- The guide's own marks first.
    local marks = {}
    if type(guide.chapters) == "table" then
        for _, c in ipairs(guide.chapters) do
            local at = type(c) == "table" and tonumber(c.at)
            if at and at >= 1 and at <= #steps then marks[at] = tostring(c.title or "") end
        end
    end
    for i, s in ipairs(steps) do
        if type(s) == "table" and type(s.chapter) == "string" and s.chapter ~= "" then marks[i] = s.chapter end
    end
    if next(marks) then
        if not marks[1] then marks[1] = "" end
        local starts = {}
        for i in pairs(marks) do starts[#starts + 1] = i end
        table.sort(starts)
        for n, first in ipairs(starts) do
            local last = (starts[n + 1] or (#steps + 1)) - 1
            local title = marks[first]
            out[#out + 1] = { first = first, last = last, title = title ~= "" and title or nil, authored = true }
        end
    else
        if #steps < GC.LONG then return out end
        -- Runs of one zone.
        local runs = {}
        for i, s in ipairs(steps) do
            local map = type(s) == "table" and s.zoneMapId or nil
            local cur = runs[#runs]
            if cur and (map == nil or map == cur.map) then cur.last = i
            else runs[#runs + 1] = { first = i, last = i, map = map } end
        end
        -- Short visits join the chapter before them (or after, at the start).
        for _, r in ipairs(runs) do
            local prev = out[#out]
            if prev and (r.last - r.first + 1 < GC.MIN_RUN or r.map == prev.map) then
                prev.last = r.last
            else
                out[#out + 1] = { first = r.first, last = r.last, map = r.map }
            end
        end
        if #out >= 2 and out[1].last - out[1].first + 1 < GC.MIN_RUN then
            out[2].first = out[1].first
            table.remove(out, 1)
        end
        if #out < 2 then return {} end
    end
    for n, c in ipairs(out) do
        c.index = n
        if not c.map then c.map = type(steps[c.first]) == "table" and steps[c.first].zoneMapId or nil end
        if not c.title then c.title = (mapName and c.map and mapName(c.map)) or (L["Part %d"]):format(n) end
    end
    return out
end

-- The chapter holding step idx: chapter, its number, how many there are.
function GC.Find(chapters, idx)
    idx = tonumber(idx) or 1
    for n, c in ipairs(chapters) do
        if idx >= c.first and idx <= c.last then return c, n, #chapters end
    end
    return nil, nil, #chapters
end

local function MapName(id)
    local SX = E.StepExperience
    if SX and SX.MapName then return SX.MapName(id) end
end

local cache = setmetatable({}, { __mode = "k" })
function GC:For(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return {} end
    local key = #guide.steps .. ":" .. tostring(E.registryRevision or 0)
    local c = cache[guide]
    if c and c.key == key and c.chapters then return c.chapters end
    local list = GC.Build(guide, MapName)
    cache[guide] = { key = key, chapters = list }
    return list
end

-- " · Duskwood (2/5, 40%)" after the guide's name, or the plain name.
function E:GuideHeaderTitle(guide, idx)
    local title = type(guide) == "table" and (guide.title or guide.id) or ""
    if self:GetSetting("trackerChapters") ~= true then return title end
    local c, n, total = GC.Find(GC:For(guide), idx)
    if not c then return title end
    local size = c.last - c.first + 1
    local pct = math.floor(((tonumber(idx) or c.first) - c.first) / size * 100 + 0.5)
    return title .. "  " .. self:ColorText("muted", (L["· %s (%d/%d, %d%%)"]):format(c.title, n, total, pct))
end

---------------------------------------------------------------------------
-- Difficulty heatmap (pure parts)
---------------------------------------------------------------------------
-- Points and reason kinds for one step. dangerPoints = the step danger
-- score's points (StepDanger) or nil; prev = the step before.
function GC.StepHeat(step, prev, dangerPoints, risk)
    local points, why = 0, {}
    if type(step) ~= "table" then return 0, why end
    if tonumber(dangerPoints) and dangerPoints > 0 then
        points = points + dangerPoints
        -- Beyond what the dungeon, group and elite reasons below already explain.
        local named = (step.dungeon and 3 or 0) + ((tonumber(step.groupSize) or 0) > 1 and 2 or 0) + (risk and risk.elite and 3 or 0)
        if dangerPoints > named then why.danger = true end
    end
    if step.dungeon then why.dungeon = true; if not dangerPoints then points = points + 3 end end
    if (tonumber(step.groupSize) or 0) > 1 then why.group = true; if not dangerPoints then points = points + 2 end end
    if step.elite or (risk and risk.elite) then
        why.elite = true
        if not (risk and risk.elite and dangerPoints) then points = points + 3 end
    end
    if type(prev) == "table" and not TRAVEL[step.action] and not TRAVEL[prev.action] then
        local far = false
        if prev.zoneMapId and step.zoneMapId and prev.zoneMapId ~= step.zoneMapId then far = true
        elseif tonumber(prev.x) and tonumber(step.x) and tonumber(prev.y) and tonumber(step.y) then
            local dx, dy = step.x - prev.x, step.y - prev.y
            far = math.sqrt(dx * dx + dy * dy) > GC.WALK
        end
        if far then points = points + 1; why.walk = true end
    end
    return points, why
end

-- "calm", "some", "hard" or "veryhard" for points per step.
function GC.Rating(perStep)
    perStep = tonumber(perStep) or 0
    if perStep >= 1.6 then return "veryhard" end
    if perStep >= 0.8 then return "hard" end
    if perStep >= 0.3 then return "some" end
    return "calm"
end

-- The parts of a guide for the heatmap: its chapters, or even pieces.
function GC:Sections(guide)
    local chapters = self:For(guide)
    if #chapters >= 2 then return chapters, true end
    local out, n = {}, #(guide.steps or {})
    if n == 0 then return out, false end
    local size = math.max(5, math.ceil(n / GC.SEGMENTS))
    for first = 1, n, size do
        out[#out + 1] = { first = first, last = math.min(n, first + size - 1), index = #out + 1 }
    end
    for _, s in ipairs(out) do s.title = (L["Steps %d-%d"]):format(s.first, s.last) end
    return out, false
end

-- The level a player would be at step i of the guide (between its levels).
local function LevelAt(guide, i)
    local lo, hi = tonumber(guide.minLevel), tonumber(guide.maxLevel)
    if not lo then return nil end
    hi = hi or lo
    local n = math.max(1, #guide.steps)
    return math.floor(lo + (hi - lo) * (i - 1) / n)
end

-- { { section, points, perStep, rating, reasons = { kind = count } } }.
-- danger(step, level) -> points, risk (optional: the step danger score).
function GC.Heat(guide, sections, danger)
    local out = {}
    for _, sec in ipairs(sections) do
        local points, reasons, prev = 0, {}, nil
        for i = sec.first, sec.last do
            local s = guide.steps[i]
            if type(s) == "table" then
                local dp, risk
                if danger then dp, risk = danger(s, LevelAt(guide, i)) end
                local p, why = GC.StepHeat(s, prev, dp, risk)
                points = points + p
                for k in pairs(why) do reasons[k] = (reasons[k] or 0) + 1 end
                prev = s
            end
        end
        local size = sec.last - sec.first + 1
        out[#out + 1] = { section = sec, points = points, perStep = points / math.max(1, size),
            rating = GC.Rating(points / math.max(1, size)), reasons = reasons }
    end
    return out
end

-- "elites (4), group quests (2)": the top reasons, most first.
function GC.ReasonText(reasons, most)
    local list = {}
    for k, n in pairs(reasons or {}) do list[#list + 1] = { k = k, n = n } end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.k < b.k end)
    local out = {}
    for i = 1, math.min(most or 3, #list) do
        out[#out + 1] = ("%s (%d)"):format(GC.REASON_TEXT[list[i].k] or list[i].k, list[i].n)
    end
    return table.concat(out, ", ")
end

-- One coloured block per section.
function GC.Strip(heat)
    local out = {}
    for _, h in ipairs(heat) do
        local c = GC.COLORS[h.rating]
        out[#out + 1] = ("|TInterface\\Buttons\\WHITE8X8:10:8:0:0:8:8:0:8:0:8:%d:%d:%d|t"):format(c[1], c[2], c[3])
    end
    return table.concat(out, "")
end

local function Danger(step, level)
    local SD = E.StepDanger
    if not (SD and SD.Score) then return nil end
    local risk = SD.Risk and SD:Risk(step) or nil
    local points = SD.Score(step, level or 1, risk)
    return points, risk
end

local heatCache = setmetatable({}, { __mode = "k" })
function GC:GuideHeat(guide)
    if type(guide) ~= "table" or type(guide.steps) ~= "table" then return {}, false end
    local key = #guide.steps .. ":" .. tostring(E.registryRevision or 0)
    local c = heatCache[guide]
    if c and c.key == key then return c.heat, c.chapters end
    local sections, chapters = self:Sections(guide)
    local heat = GC.Heat(guide, sections, Danger)
    heatCache[guide] = { key = key, heat = heat, chapters = chapters }
    return heat, chapters
end

-- Rows for the guide check page: the strip, then the hardest parts.
function GC:OverviewRows(guide)
    local rows = {}
    local heat, chapters = self:GuideHeat(guide)
    if #heat == 0 then return rows end
    local tip = { L["How hard each part of the guide is, from our data: dangerous enemies, elites, group quests, dungeons and long walks. Calm doesn't mean safe."] }
    rows[#rows + 1] = { text = (L["Hard parts: %s"]):format(GC.Strip(heat)), tooltip = table.concat(tip, "\n") }
    local hard = {}
    for _, h in ipairs(heat) do if h.rating == "hard" or h.rating == "veryhard" then hard[#hard + 1] = h end end
    table.sort(hard, function(a, b) if a.perStep ~= b.perStep then return a.perStep > b.perStep end return a.section.first < b.section.first end)
    for i = 1, math.min(4, #hard) do
        local h = hard[i]
        rows[#rows + 1] = { text = (L["%s (steps %d-%d): %s, %s"]):format(h.section.title, h.section.first, h.section.last,
            GC.RATING_TEXT[h.rating], GC.ReasonText(h.reasons, 3)) }
    end
    if chapters then rows[#rows + 1] = { text = (L["Chapters: %d (/ag chapters lists them)"]):format(#heat) } end
    return rows
end

local function WrapOverview()
    local Q = E.GuideQuality
    if not (Q and Q.Rows) or Q.chaptersWrapped then return end
    Q.chaptersWrapped = true
    local base = Q.Rows
    Q.Rows = function(self, g, idx)
        local rows = base(self, g, idx)
        if not g then return rows end
        local ok, add = pcall(GC.OverviewRows, GC, g)
        if ok then
            for i = #add, 1, -1 do table.insert(rows, math.min(3, #rows + 1), add[i]) end
        end
        return rows
    end
end
E:RegisterCallback("ENGINE_READY", WrapOverview)
WrapOverview()

---------------------------------------------------------------------------
-- /ag chapters
---------------------------------------------------------------------------
E:RegisterSlash("chapters", function()
    local _, idx, guide = E:GetActiveStep()
    if not guide then return E:Print(L["No guide is open: pick one first."]) end
    local heat, chapters = GC:GuideHeat(guide)
    E:Print((L["%s: how hard each part is"]):format(tostring(guide.title or guide.id)) .. "  " .. GC.Strip(heat))
    if not chapters then E:Print("  " .. L["This guide is short or stays in one zone, so it has no chapters."]) end
    for _, h in ipairs(heat) do
        local s = h.section
        local here = idx and idx >= s.first and idx <= s.last
        local why = GC.ReasonText(h.reasons, 3)
        E:Print(("  %s%d. %s (%s %d-%d): %s%s"):format(here and "> " or "", s.index or 0, tostring(s.title), L["steps"], s.first, s.last,
            GC.RATING_TEXT[h.rating], why ~= "" and (", " .. why) or ""))
    end
    E:Print("  " .. L["From our data: a calm part isn't a promise that it's safe."])
end, L["the chapters of the guide you're on and how hard each part is"])
