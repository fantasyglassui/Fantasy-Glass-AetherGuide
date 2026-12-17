-- AetherGuide/ArrowRing.lua
-- Two touches on the arrow window (4.5):
--   * Step progress ring: small marks around the arrow's ring light up, going
--     round clockwise, as you finish the quest objectives of a "do the
--     quest" step. Read from your quest log, so it moves as the counts do.
--   * Arrival pulse: when you reach the step (the ring turns green), a soft
--     green ring swells out once, so you notice even without looking.
-- Both are settings; the ring only shows on steps with objectives to count.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end

local AR = {}
Engine.ArrowRing = AR

AR.MARKS = 36        -- marks round the ring
AR.RADIUS = 33       -- from the ring's middle: on the gold band
AR.PULSE_SECONDS = 0.7

local CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"

Engine:RegisterSetting({
    key = "arrowProgressRing", section = "map", default = true,
    label = "Progress ring on the arrow",
    tooltip = "Marks around the arrow fill up as you finish the step's quest objectives.",
    onChange = function() AR:Refresh() end,
})
Engine:RegisterSetting({
    key = "arrowPulse", section = "map", default = true,
    label = "Pulse when you arrive",
    tooltip = "The arrow gives one soft green pulse when you reach the step.",
})

-- How far through its objectives a quest is, 0 to 1, or nil when there's
-- nothing to count. Each objective counts the same. Pure.
function AR.Fraction(objectives)
    if type(objectives) ~= "table" or #objectives == 0 then return nil end
    local sum = 0
    for _, obj in ipairs(objectives) do
        local need = tonumber(obj.numRequired) or 0
        local have = tonumber(obj.numFulfilled) or 0
        if obj.finished then sum = sum + 1
        elseif need > 0 then sum = sum + math.max(0, math.min(1, have / need)) end
    end
    return sum / #objectives
end

-- The active step's fraction, or nil when the ring shouldn't show.
function AR:StepFraction(step)
    if type(step) ~= "table" or step.action ~= "COMPLETE" or not step.questId then return nil end
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
    if C_QuestLog.IsOnQuest and not C_QuestLog.IsOnQuest(step.questId) then return nil end
    local ok, list = pcall(C_QuestLog.GetQuestObjectives, step.questId)
    local f = ok and AR.Fraction(list) or nil
    if f and C_QuestLog.IsComplete and C_QuestLog.IsComplete(step.questId) then f = 1 end
    return f
end

-- How many marks to light for a fraction. Pure.
function AR.Lit(fraction, marks)
    marks = marks or AR.MARKS
    if not fraction then return 0 end
    return math.max(0, math.min(marks, math.floor(fraction * marks + 0.5)))
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local marks, pulse, pulser

local function Ensure()
    if marks then return marks end
    local AW = Engine.ArrowWindow
    if not (AW and AW.frame and AW.ring) then return nil end
    marks = {}
    for i = 1, AR.MARKS do
        local t = AW.frame:CreateTexture(nil, "ARTWORK")
        t:SetSize(3, 3)
        local a = (i - 0.5) / AR.MARKS * 2 * math.pi -- clockwise from the top
        t:SetPoint("CENTER", AW.ring, "CENTER", math.sin(a) * AR.RADIUS, math.cos(a) * AR.RADIUS)
        t:SetColorTexture(1, 1, 1, 1)
        t:Hide()
        marks[i] = t
    end
    return marks
end

AR.lit = 0
function AR:Refresh()
    local step = Engine:GetActiveStep()
    local AW = Engine.ArrowWindow
    local f = Engine:GetSetting("arrowProgressRing") ~= false and self:StepFraction(step) or nil
    -- The marks are made the first time any would show (9.0 memory): never
    -- under the Modern Glass arrow, which hides them.
    local list = marks or ((f and AW and not AW.conceptSkin) and Ensure()) or nil
    self.fraction = f
    self.lit = AR.Lit(f)
    if not list then return end
    for i, t in ipairs(list) do
        t:ClearAllPoints()
        if AW.conceptSkin then
            t:SetSize(1, 2)
            t:SetPoint("CENTER", AW.ring, "CENTER", (i - (AR.MARKS + 1) / 2) * 1.4, -18)
        else
            local angle = (i - .5) / AR.MARKS * 2 * math.pi
            t:SetSize(3, 3)
            t:SetPoint("CENTER", AW.ring, "CENTER", math.sin(angle) * AR.RADIUS, math.cos(angle) * AR.RADIUS)
        end
        if f and not AW.conceptSkin then
            -- The colour follows the colour-blind palettes (Palettes.lua).
            if i <= self.lit then Engine:Tint(t, "SetColorTexture", "progressLit", 1)
            else t:SetColorTexture(0, 0, 0, 0.55) end
            t:Show()
        else
            t:Hide()
        end
    end
end

-- The pulse: a green disc behind the ring that swells and fades.
local function EnsurePulse()
    if pulse then return pulse end
    local AW = Engine.ArrowWindow
    if not (AW and AW.frame and AW.ring) then return nil end
    pulse = AW.frame:CreateTexture(nil, "BACKGROUND", nil, -1)
    pulse:SetTexture(CIRCLE)
    Engine:Tint(pulse, "SetVertexColor", "arrived", 1)
    pulse:SetPoint("CENTER", AW.ring, "CENTER", 0, 0)
    pulse:SetSize(70, 70)
    pulse:Hide()
    pulser = AetherGuide:EventFrame("ArrowRing")
    return pulse
end

-- Size and alpha of the pulse t seconds in. Pure.
function AR.PulseAt(t)
    local p = math.max(0, math.min(1, (t or 0) / AR.PULSE_SECONDS))
    return 70 + 40 * p, 0.6 * (1 - p)
end

function AR:Pulse()
    if Engine:GetSetting("arrowPulse") == false then return false end
    -- Reduced motion (Motion.lua): no pulse.
    if Engine.Motion and Engine.Motion:Reduced() then return false end
    local AW = Engine.ArrowWindow
    if not (AW and AW.frame and AW.frame:IsShown()) then return false end
    local tex = EnsurePulse()
    if not tex then return false end
    local t = 0
    local concept = AW.conceptSkin
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", AW.ring, "CENTER", 0, concept and -20 or 0)
    if concept then
        tex:SetColorTexture(1, 1, 1, 1)
        Engine:Tint(tex, "SetVertexColor", "arrived", 1)
    else
        tex:SetTexture(CIRCLE)
    end
    tex:SetSize(concept and 32 or 70, concept and 2 or 70)
    tex:SetAlpha(0.6)
    tex:Show()
    pulser:SetScript("OnUpdate", function(self, dt)
        t = t + (dt or 0)
        local size, alpha = AR.PulseAt(t)
        tex:SetSize(size, size)
        tex:SetAlpha(alpha)
        if t >= AR.PULSE_SECONDS then tex:Hide(); self:SetScript("OnUpdate", nil) end
    end)
    self.pulses = (self.pulses or 0) + 1
    return true
end

-- Pulse when the arrow window says you've arrived (UI.lua calls SetArrived
-- ten times a second; only the change to "arrived" counts).
do
    local AW = Engine.ArrowWindow
    if AW and AW.SetArrived then
        local setArrived = AW.SetArrived
        function AW:SetArrived(on)
            local was = self.arrived
            setArrived(self, on)
            if on and not was then pcall(AR.Pulse, AR) end
        end
    end
end

if CreateFrame then
    local ev = AetherGuide:EventFrame("ArrowRing")
    AetherGuide.SafeRegister(ev, "QUEST_LOG_UPDATE")
    ev:SetScript("OnEvent", Engine:Guard("arrowRing", function() AR:Refresh() end))
end
Engine:RegisterCallback("ENGINE_READY", function() AR:Refresh() end)
Engine:RegisterCallback("STEP_CHANGED", function() AR:Refresh() end)
