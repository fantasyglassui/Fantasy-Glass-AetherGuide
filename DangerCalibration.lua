-- AetherGuide/DangerCalibration.lua
-- 6.0 #6032 Personalized danger calibration: danger advice that learns from
-- how you play.
--
-- With it on, each quest objective you start counts once under the danger
-- rating it had (low, medium or high), and each close call or death counts
-- under the rating of the step you were on (a death counts double). From
-- that, your trouble rate on each rating is set against a usual rate: a
-- player who gets into trouble more than usual gets warned sooner, one who
-- gets through rated quests cleanly gets warned less. The result is one
-- factor (0.6 to 1.6) that the danger score is multiplied by, so the danger
-- lines, safer choices, readiness and risk-against-reward all follow it.
--
-- It also notes how far above you the enemies that nearly killed you were:
-- when they're usually closer to your level than the Hardcore style's line
-- for "much higher", the nearby-danger warning uses your own line.
--
-- Nothing changes until enough is known (20 quests). Kept per character,
-- capped, and off until you turn it on.
--   /ag mydanger            what it learned and what it changes
--   /ag mydanger on|off     learn and apply, or stop
--   /ag mydanger style      take the Hardcore style it suggests
--   /ag mydanger clear      forget it
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local DC = {}
E.DangerCalibration = DC

-- Usual trouble per quest on each rating: a start point for the comparison,
-- not game data. Your own numbers outweigh it as they grow.
DC.BASE = { low = 0.03, medium = 0.10, high = 0.25 }
DC.PRIOR = 10          -- quests' worth of weight the usual rate starts with
DC.MIN = 20            -- quests before anything changes
DC.MIN_F, DC.MAX_F = 0.6, 1.6
DC.KEEP_GAPS = 30      -- level gaps kept
DC.KEEP_SEEN = 600     -- quests remembered (so each counts once)

E:RegisterSetting({ key = "personalDanger", section = "safety", default = false,
    label = L["Danger advice that learns from you"],
    tooltip = L["Count your quests and your close calls and deaths by danger rating, and raise or lower the danger warnings to fit how you play. Kept for this character. /ag mydanger says what it learned."],
    onChange = function() DC:Apply() end })

local function P(v) return E.Plain(v) end
local function On() return E:GetSetting("personalDanger") == true end
DC.On = On

---------------------------------------------------------------------------
-- Saved counts
---------------------------------------------------------------------------
function DC:Store()
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return { tries = {}, hits = {}, gaps = {}, seen = {}, seenList = {}, held = {}, hold = { tries = {}, hits = {} } } end
    if type(cdb.dangerCalibration) ~= "table" then cdb.dangerCalibration = {} end
    local s = cdb.dangerCalibration
    for _, k in ipairs({ "tries", "hits", "gaps", "seen", "seenList", "held", "hold" }) do if type(s[k]) ~= "table" then s[k] = {} end end
    for _, k in ipairs({ "tries", "hits" }) do if type(s.hold[k]) ~= "table" then s.hold[k] = {} end end
    return s
end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------

-- The factor the danger score is multiplied by. tries, hits: { [rating] = n }. Pure.
function DC.Factor(tries, hits)
    local total = 0
    for _, n in pairs(tries or {}) do total = total + (tonumber(n) or 0) end
    if total < DC.MIN then return 1, total end
    local logSum, weight = 0, 0
    for rating, base in pairs(DC.BASE) do
        local n = tonumber(tries[rating]) or 0
        local h = tonumber(hits and hits[rating]) or 0
        if n > 0 then
            local rate = (h + base * DC.PRIOR) / (n + DC.PRIOR)
            logSum = logSum + n * math.log(rate / base)
            weight = weight + n
        end
    end
    if weight == 0 then return 1, total end
    local f = math.exp(logSum / weight)
    return math.max(DC.MIN_F, math.min(DC.MAX_F, f)), total
end

-- The Hardcore style that fits a factor. Pure.
function DC.Style(f)
    if f >= 1.25 then return "careful" end
    if f <= 0.8 then return "bold" end
    return "balanced"
end

-- Your own line for "much higher": the middle gap (enemy level minus yours)
-- of the enemies that nearly killed you, when there are 5 or more. Pure.
function DC.Gap(gaps)
    local list = {}
    for _, g in ipairs(gaps or {}) do if tonumber(g) then list[#list + 1] = tonumber(g) end end
    if #list < 5 then return nil end
    table.sort(list)
    local mid = list[math.floor((#list + 1) / 2)]
    return math.max(1, mid)
end

-- Note one quest start or one incident in the counts. Pure on the store.
-- 9.0 (9219): every DC.HOLD_EVERY-th new quest is held out: it and the
-- trouble on it are counted apart (s.hold), never learned from, and used
-- only to check whether the learned factor predicts better than the usual.
DC.HOLD_EVERY = 4      -- one quest in this many is held out
DC.HOLD_MIN = 8        -- held-out quests before a change can be adopted

local function Held(s, key) return type(s.held) == "table" and s.held[key] == true end
DC.IsHeld = Held

function DC.CountTry(s, key, rating)
    if not rating or s.seen[key] then return false end
    s.seen[key] = true
    s.seenList[#s.seenList + 1] = key
    while #s.seenList > DC.KEEP_SEEN do
        local old = table.remove(s.seenList, 1)
        s.seen[old] = nil
        if type(s.held) == "table" then s.held[old] = nil end
    end
    s.n = (tonumber(s.n) or 0) + 1
    if s.hold and s.n % DC.HOLD_EVERY == 0 then
        s.held = s.held or {}
        s.held[key] = true
        s.hold.tries = s.hold.tries or {}
        s.hold.tries[rating] = (s.hold.tries[rating] or 0) + 1
        return true
    end
    s.tries[rating] = (s.tries[rating] or 0) + 1
    return true
end

-- key: the quest the trouble happened on (its held-out trouble is counted apart).
function DC.CountHit(s, kind, rating, gap, key)
    if not rating then return end
    if key and s.hold and Held(s, key) then
        s.hold.hits = s.hold.hits or {}
        s.hold.hits[rating] = (s.hold.hits[rating] or 0) + (kind == "death" and 2 or 1)
        return
    end
    s.hits[rating] = (s.hits[rating] or 0) + (kind == "death" and 2 or 1)
    if tonumber(gap) then
        s.gaps[#s.gaps + 1] = gap
        while #s.gaps > DC.KEEP_GAPS do table.remove(s.gaps, 1) end
    end
end

-- The check on the held-out quests (9219): what the usual rates and the
-- learned factor f expect against the trouble seen there. { n (quests), seen,
-- usual, usualSd, learned, learnedSd, factor, adopt, why }. adopt: the
-- learned factor is used only with DC.HOLD_MIN held-out quests and when it
-- misses the trouble seen there by no more than the usual rates do. Pure.
function DC.Holdout(s)
    local f = DC.Factor(s.tries, s.hits)
    local hold = type(s.hold) == "table" and s.hold or {}
    local out = { n = 0, seen = 0, usual = 0, learned = 0, factor = f }
    for rating, base in pairs(DC.BASE) do
        local n = tonumber(hold.tries and hold.tries[rating]) or 0
        out.n = out.n + n
        out.seen = out.seen + (tonumber(hold.hits and hold.hits[rating]) or 0)
        out.usual = out.usual + n * base
        out.learned = out.learned + n * math.min(1, base * f)
    end
    -- Trouble counts are small: their spread is about the square root of what's expected.
    out.usualSd, out.learnedSd = math.sqrt(out.usual), math.sqrt(out.learned)
    if f == 1 then out.adopt, out.why = false, "nochange"
    elseif out.n < DC.HOLD_MIN then out.adopt, out.why = false, "few"
    elseif math.abs(out.seen - out.learned) <= math.abs(out.seen - out.usual) then out.adopt, out.why = true, "better"
    else out.adopt, out.why = false, "worse" end
    return out
end

-- Lines for /ag mydanger. Pure apart from L.
function DC.HoldoutLines(h)
    local lines = {}
    if h.n == 0 then
        lines[1] = L["No quests held out yet: one in four is kept apart to check any change before it's used."]
        return lines
    end
    lines[1] = (L["Checked on %d held-out quests: %d trouble seen; the usual rates expect %.1f (give or take %.1f), what it learned expects %.1f (give or take %.1f)."]):format(
        h.n, h.seen, h.usual, h.usualSd, h.learned, h.learnedSd)
    if h.why == "few" then lines[2] = (L["Not used yet: it waits for %d held-out quests."]):format(DC.HOLD_MIN)
    elseif h.why == "worse" then lines[2] = L["Not used: on the held-out quests it does worse than the usual rates."]
    elseif h.why == "better" then lines[2] = L["Used: on the held-out quests it does at least as well as the usual rates."] end
    return lines
end

---------------------------------------------------------------------------
-- Learning
---------------------------------------------------------------------------
local inside = false
-- The step's rating before this calibration (so it doesn't learn from itself).
function DC:BaseRating(step)
    local SD = E.StepDanger
    if not (SD and SD.Rate) then return nil end
    inside = true
    local ok, rating = pcall(SD.Rate, SD, step)
    inside = false
    return ok and rating or nil
end

function DC:OnStep(step)
    if not On() or type(step) ~= "table" or step.action ~= "COMPLETE" or not tonumber(step.questId) then return end
    local key = tostring(step.questId) .. "|" .. tostring(step.objective or "")
    if DC.CountTry(self:Store(), key, self:BaseRating(step)) then self:Apply() end
end

function DC:OnIncident(ev)
    if not On() or type(ev) ~= "table" then return end
    local step = E:GetActiveStep()
    local rating = step and self:BaseRating(step) or ev.rating
    local gap = tonumber(ev.bl) and tonumber(ev.lvl) and (ev.bl - ev.lvl) or nil
    local key = type(step) == "table" and tonumber(step.questId) and (tostring(step.questId) .. "|" .. tostring(step.objective or "")) or nil
    DC.CountHit(self:Store(), ev.k, rating, gap, key)
    self:Apply()
end

---------------------------------------------------------------------------
-- Applying
---------------------------------------------------------------------------
DC.factor = 1

function DC:Apply()
    local s = self:Store()
    -- 9.0 (9219): a learned change is used only once the held-out quests back it.
    local f = 1
    if On() then
        local h = DC.Holdout(s)
        if h.adopt then f = h.factor end
    end
    local changed = f ~= DC.factor
    DC.factor = f
    -- The nearby-danger line: the style's, or yours when it's lower.
    local HS = E.HardcoreStyle
    if HS and HS.Apply then HS:Apply() end
    local D = E.Danger
    local gap = On() and DC.Gap(s.gaps) or nil
    if D and gap and D.LEVELS_ABOVE and gap < D.LEVELS_ABOVE then D.LEVELS_ABOVE = gap end
    if changed then
        local DE = E.DangerEvidence
        if DE and DE.Changed then DE:Changed() end
    end
    return f
end

local function Hook()
    local SD = E.StepDanger
    if not SD or SD.calibrationHooked then return end
    SD.calibrationHooked = true
    local base = SD.Rate
    function SD:Rate(step)
        local rating, points, why = base(self, step)
        if inside or DC.factor == 1 or not On() or not tonumber(points) then return rating, points, why end
        local p = points * DC.factor
        return SD.Rating(p), p, why
    end
end
Hook()
E:RegisterCallback("ENGINE_READY", function() Hook(); DC:Apply() end)

---------------------------------------------------------------------------
-- /ag mydanger
---------------------------------------------------------------------------
local RATING = { low = L["low"], medium = L["medium"], high = L["high"] }
local STYLE = { careful = L["Careful"], balanced = L["Balanced"], bold = L["Bolder"] }

function DC:Show()
    local s = self:Store()
    local f, total = DC.Factor(s.tries, s.hits)
    if not On() then
        E:Print(L["Personal danger is off. /ag mydanger on starts learning from your quests and close calls."])
        if total == 0 then return end
    end
    E:Print((L["Personal danger: learned from %d quests."]):format(total))
    for _, r in ipairs({ "low", "medium", "high" }) do
        local n, h = s.tries[r] or 0, s.hits[r] or 0
        if n > 0 or h > 0 then AetherGuide.Out("  " .. (L["%s danger: %d quests, %d trouble"]):format(RATING[r], n, h)) end
    end
    if total < DC.MIN then
        return AetherGuide.Out("  " .. (L["Nothing changes until %d quests are known."]):format(DC.MIN))
    end
    local h = DC.Holdout(s)
    for _, line in ipairs(DC.HoldoutLines(h)) do AetherGuide.Out("  " .. line) end
    if not h.adopt then f = 1 end
    local pct = math.floor((f - 1) * 100 + 0.5)
    if pct > 0 then AetherGuide.Out("  " .. (L["You get into trouble more than usual: danger scores are raised by %d%%."]):format(pct))
    elseif pct < 0 then AetherGuide.Out("  " .. (L["You get through rated quests cleanly: danger scores are lowered by %d%%."]):format(-pct))
    else AetherGuide.Out("  " .. L["You're about as safe as usual: danger scores stay as they are."]) end
    local gap = DC.Gap(s.gaps)
    if gap then AetherGuide.Out("  " .. (L["Enemies %d levels above you are the ones that nearly get you: nearby danger warns from there."]):format(gap)) end
    local want = DC.Style(f)
    local HS = E.HardcoreStyle
    if HS and HS.Style and HS:Style() ~= want then
        AetherGuide.Out("  " .. (L["The %s Hardcore style fits you better: /ag mydanger style takes it."]):format(STYLE[want]))
    end
end

E:RegisterSlash("mydanger", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    if word == "on" or word == "off" then
        E:SetSetting("personalDanger", word == "on")
        DC:Apply()
        return E:Print(word == "on" and L["Personal danger on: it learns from your quests and close calls."]
            or L["Personal danger off: danger scores are back to the usual."])
    elseif word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.dangerCalibration = nil end
        DC:Apply()
        return E:Print(L["Personal danger forgotten."])
    elseif word == "style" then
        local s = DC:Store()
        local f, total = DC.Factor(s.tries, s.hits)
        if total < DC.MIN then return E:Print((L["Nothing changes until %d quests are known."]):format(DC.MIN)) end
        if not DC.Holdout(s).adopt then return E:Print(L["The held-out quests don't back a change yet, so the style stays."]) end
        local want = DC.Style(f)
        E:SetSetting("hardcoreStyle", want)
        return E:Print((L["Hardcore style: %s."]):format(STYLE[want]))
    end
    DC:Show()
end, L["danger advice that learns from how you play (/ag mydanger on)"])

E:RegisterCallback("STEP_CHANGED", function(_, step) DC:OnStep(step) end)
E:RegisterCallback("SURVIVAL_INCIDENT", function(ev) DC:OnIncident(ev) end)
E:RegisterCallback("SETTING_CHANGED", function(key)
    if key == "hardcoreStyle" then DC:Apply() end
end)
