-- AetherGuide/SlowSteps.lua
-- Slow step detector (roadmap 4.5 #97). Routes don't carry a time for each
-- step, so the yardstick is your own pace: the middle of the times of your
-- last finished steps (Step history, StepHistory.lua). A step that took at
-- least four times that, and five minutes or more, is noted, and one line
-- offers to report it: a step that's hard to find or in the wrong place
-- usually shows up this way. Time away (AFK) never counts.
--   /ag slow          the slow steps noted on this character
--   /ag slow report   saves the newest one with your step reports
--                     (/ag report show), nothing is sent by itself
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SL = {}
Engine.SlowSteps = SL
SL.FACTOR = 4
SL.MIN_SECONDS = 5 * 60
SL.MIN_SAMPLES = 5
SL.KEEP = 20

local function Clock(s) return Engine.StepHistory and Engine.StepHistory.Clock(s) or tostring(s) .. "s" end
local function Say(text) AetherGuide.Out(Engine:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function SL:List()
    if not AetherGuideCharDB then return {} end
    if type(AetherGuideCharDB.slowSteps) ~= "table" then AetherGuideCharDB.slowSteps = {} end
    return AetherGuideCharDB.slowSteps
end

-- The middle time of finished steps (not counting the newest, nor time
-- away). nil until there are enough. Pure on the list.
function SL.Usual(history, skipFirst)
    local t = {}
    for i, e in ipairs(history or {}) do
        if not (skipFirst and i == 1) and not e.away and tonumber(e.seconds) then t[#t + 1] = e.seconds end
    end
    if #t < SL.MIN_SAMPLES then return nil end
    table.sort(t)
    local m = math.floor(#t / 2)
    if #t % 2 == 1 then return t[m + 1] end
    return (t[m] + t[m + 1]) / 2
end

-- Is a step that took seconds slow next to usual? Pure.
function SL.IsSlow(seconds, usual)
    seconds, usual = tonumber(seconds), tonumber(usual)
    if not (seconds and usual and usual > 0) then return false end
    return seconds >= SL.MIN_SECONDS and seconds >= usual * SL.FACTOR
end

-- A step just finished (entry from Step history).
function SL:Check(entry, history)
    if not entry or entry.away or not Engine:GetSetting("slowSteps") then return nil end
    local usual = SL.Usual(history, true)
    if not SL.IsSlow(entry.seconds, usual) then return nil end
    local g = Engine:GetGuide(entry.guide)
    local step = g and g.steps and g.steps[entry.idx]
    local slow = {
        at = (time and time()) or os.time(), guide = entry.guide, title = entry.title, idx = entry.idx, text = entry.text,
        seconds = entry.seconds, usual = math.floor(usual + 0.5),
        stepId = step and type(step.stepId) == "string" and step.stepId or nil,
        questId = step and tonumber(step.questId) or nil, action = step and step.action or nil,
    }
    local list = self:List()
    table.insert(list, 1, slow)
    while #list > self.KEEP do table.remove(list) end
    Say((L["\"%s\" took %s, about %d times your usual %s. If the step itself was the trouble, /ag slow report saves it for us."])
        :format(tostring(slow.text or "?"), Clock(slow.seconds), math.floor(slow.seconds / usual + 0.5), Clock(usual)))
    return slow
end

-- Save the newest slow step with the step reports. Returns the report.
function SL:Report()
    local slow = self:List()[1]
    local SR = Engine.StepReport
    if not (slow and SR and SR.List) then return nil end
    if slow.reported then return nil, "done" end
    local entry = {
        kind = "slow", reason = "slow", at = (time and time()) or os.time(), version = Engine.PRODUCT_VERSION,
        guide = slow.guide, title = slow.title, step = slow.idx, stepId = slow.stepId, questId = slow.questId, action = slow.action,
        text = SR.Clean and SR.Clean(slow.text, SR.MAX_TEXT) or slow.text,
        note = ("took %s, usual %s"):format(Clock(slow.seconds), Clock(slow.usual)),
    }
    local list = SR.List()
    list[#list + 1] = entry
    while #list > (SR.MAX or 200) do table.remove(list, 1) end
    slow.reported = true
    return entry
end

Engine:RegisterSetting({
    key = "slowSteps", section = "other", default = false,
    label = "Notice slow steps",
    tooltip = "When a step takes four times as long as your usual step (and at least five minutes), says so once and offers to save it with your step reports. Time away doesn't count.",
})

Engine:RegisterSlash("slow", function(rest)
    local word = (rest or ""):lower():match("^%s*(%S*)")
    if word == "report" then
        local e, why = SL:Report()
        if e then Say(L["slow step saved with your step reports. /ag report show copies them for us."])
        elseif why == "done" then Say(L["that slow step is already saved."])
        else Say(L["no slow steps noted yet."]) end
        return
    end
    local list = SL:List()
    if #list == 0 then return Say(L["no slow steps noted yet."]) end
    Say(L["steps that took much longer than your usual, newest first:"])
    for i, s in ipairs(list) do
        AetherGuide.Out(("  %d. %s - %s (%s)"):format(i, tostring(s.text or "?"), Clock(s.seconds), (L["usual %s"]):format(Clock(s.usual))))
    end
end, L["steps that took much longer than usual; report saves the newest for us"])

-- Step history (StepHistory.lua, loaded before this file) adds each finished step.
do
    local SH = Engine.StepHistory
    if SH and SH.Add then
        local add = SH.Add
        function SH:Add(cur, now)
            local entry = add(self, cur, now)
            local ok, err = pcall(SL.Check, SL, entry, self:List())
            if not ok then Engine:ReportError("slow steps", err) end
            return entry
        end
    end
end
