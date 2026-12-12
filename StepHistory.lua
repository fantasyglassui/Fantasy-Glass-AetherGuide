-- AetherGuide/StepHistory.lua
-- Step history (4.5): the last 20 steps you finished on this character, with
-- how long each took, newest first. /ag steps lists them. A step counts as
-- finished when the route moves on past it (on its own or with Next); going
-- back or jumping around doesn't count. A step that was current for more
-- than 15 minutes is marked as time away rather than given a time.
-- (/ag history is the other list: steps the route passed on its own, and why.)
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local SH = {}
Engine.StepHistory = SH

SH.SIZE = 20
SH.AWAY = 15 * 60
SH.clock = function() return GetTime and GetTime() or os.clock() end

local function Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

function SH:List()
    if not AetherGuideCharDB then return {} end
    if type(AetherGuideCharDB.stepHistory) ~= "table" then AetherGuideCharDB.stepHistory = {} end
    return AetherGuideCharDB.stepHistory
end

local function Text(step)
    local text = (Engine.DescribeStep and Engine:DescribeStep(step)) or step.note or L["Step"]
    return Engine.PlainText and Engine.PlainText(text) or text
end

-- Add a finished step to the front of the list.
function SH:Add(cur, now)
    if not cur then return nil end
    local list = self:List()
    local seconds = math.max(0, (now or self.clock()) - cur.started)
    local entry = { guide = cur.guide, title = cur.title, idx = cur.idx, text = cur.text }
    if seconds > self.AWAY then entry.away = true else entry.seconds = math.floor(seconds + 0.5) end
    table.insert(list, 1, entry)
    while #list > self.SIZE do table.remove(list) end
    return entry
end

-- A step became current: the one before it is finished if the route moved on.
function SH:OnStep(guide, step, idx)
    local now = self.clock()
    local cur = self.current
    if cur and guide and cur.guide == guide.id and idx and idx > cur.idx then self:Add(cur, now) end
    if cur and guide and cur.guide == guide.id and cur.idx == idx then return end
    self.current = (guide and step and idx) and {
        guide = guide.id, title = guide.title, idx = idx, text = Text(step), started = now } or nil
end

function SH:OnGuideDone()
    if self.current then self:Add(self.current) end
    self.current = nil
end

-- "2m10s", "45s" for seconds. Pure.
function SH.Clock(s)
    s = math.floor((tonumber(s) or 0) + 0.5)
    local h, m, sec = math.floor(s / 3600), math.floor(s / 60) % 60, s % 60
    if h > 0 then return ("%dh%02dm"):format(h, m) end
    if m > 0 then return ("%dm%02ds"):format(m, sec) end
    return ("%ds"):format(sec)
end

-- The lines /ag steps prints.
function SH:Lines()
    local out = {}
    for i, e in ipairs(self:List()) do
        local took = e.away and L["time away"] or SH.Clock(e.seconds)
        out[#out + 1] = ("%d. %s - %s"):format(i, tostring(e.text or "?"), took)
    end
    return out
end

Engine:RegisterSlash("steps", function()
    local lines = SH:Lines()
    if #lines == 0 then return Say(L["no finished steps yet on this character."]) end
    Say(L["the last steps you finished, newest first, and how long each took:"])
    for _, line in ipairs(lines) do AetherGuide.Out("  " .. line) end
end, L["the last 20 steps you finished and how long each took"])

Engine:RegisterCallback("STEP_CHANGED", function(guide, step, idx) SH:OnStep(guide, step, idx) end)
Engine:RegisterCallback("GUIDE_COMPLETED", function() SH:OnGuideDone() end)
