-- AetherGuide/ArrowHints.lua
-- More from the arrow window (4.5), each its own setting:
--   * Two-step lookahead: a small faint arrow on the ring's edge points to
--     where you go after this step, so you can plan the way.
--   * Floor hints on the arrow: inside buildings and caves the arrow can't
--     show up or down, so a word above it does ("1 floor up", "Go inside"),
--     from the floors learned by Floors.lua.
--   * Danger tint: the arrow turns red while an elite or a much higher level
--     enemy is near the step (Danger.lua reads them from nameplates), or the
--     route warns about the step and you're close.
--   * Time instead of yards: "~40 s" at the speed you move, mount and swim
--     speed included (the game's own speeds, read live).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local AH = {}
Engine.ArrowHints = AH

AH.RIM = 41            -- pixels from the ring's middle to the small arrow
AH.SAME_SPOT = 25      -- yards: the next step is where this one is, nothing to show
AH.RUN_SPEED = 7       -- yards a second on foot, when the game won't say
AH.DANGER_RGB = { 1.0, 0.35, 0.28 }

Engine:RegisterSetting({
    key = "arrowLookahead", section = "map", default = false,
    label = "Show the step after on the arrow",
    tooltip = "A small faint arrow on the ring's edge points to where you go after this step.",
    onChange = function() AH:Update(true) end,
})
Engine:RegisterSetting({
    key = "arrowFloors", section = "map", default = true,
    label = "Floor hints on the arrow",
    tooltip = "In buildings and caves, a word above the arrow says if the step is upstairs, downstairs, inside or outside. Learned when you finish steps on floors.",
    onChange = function() AH:Update(true) end,
})
Engine:RegisterSetting({
    key = "arrowDanger", section = "map", default = true,
    label = "Red arrow near danger",
    tooltip = "The arrow turns red while an elite or a much higher level enemy is near the step, or the route warns about it. Needs enemy nameplates on.",
    onChange = function() AH:Update(true) end,
})
Engine:RegisterSetting({
    key = "arrowTime", section = "map", default = false,
    label = "Time instead of yards on the arrow",
    tooltip = "Under the arrow, how long the way takes at the speed you move (mounted, on foot or swimming) instead of the distance.",
})

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------
-- Where on the rim a heading sits: x, y from the ring's middle. Angle as the
-- arrow's rotation (0 straight ahead, turning left as it grows).
function AH.RimOffset(angle, r)
    r = r or AH.RIM
    return -math.sin(angle) * r, math.cos(angle) * r
end

-- "~40 s" or "~3 min" for seconds. Pure.
function AH.FormatSeconds(s)
    s = tonumber(s)
    if not s or s < 0 then return nil end
    if s < 57.5 then return (L["~%d s"]):format(math.max(5, math.floor(s / 5 + 0.5) * 5)) end
    return (L["~%d min"]):format(math.max(1, math.floor(s / 60 + 0.5)))
end

-- The short word for a floor hint (kind and count from Floors.Where). Pure.
function AH.FloorWord(kind, n)
    if kind == "up" then return (n or 1) == 1 and L["1 floor up"] or (L["%d floors up"]):format(n) end
    if kind == "down" then return (n or 1) == 1 and L["1 floor down"] or (L["%d floors down"]):format(n) end
    if kind == "inside" then return L["Go inside"] end
    if kind == "outside" then return L["Go outside"] end
    return nil
end

---------------------------------------------------------------------------
-- Time instead of yards (UI.lua asks for the text ten times a second)
---------------------------------------------------------------------------
-- Yards a second you'd cover now: the speed you move at, or standing still,
-- the speed you'd run, ride or swim at. Mounted speed is the game's own.
function AH:Speed()
    if not GetUnitSpeed then return self.RUN_SPEED end
    local cur, run, _, swim = GetUnitSpeed("player")
    cur, run, swim = Plain(cur), Plain(run), Plain(swim)
    if type(cur) == "number" and cur > 0 then return cur end
    local swimming = IsSwimming and AetherGuide.Plain(IsSwimming())
    if swimming and type(swim) == "number" and swim > 0 then return swim end
    if type(run) == "number" and run > 0 then return run end
    return self.RUN_SPEED
end

function AH:TimeText(yards)
    if Engine:GetSetting("arrowTime") ~= true or not yards then return nil end
    local speed = self:Speed()
    if not speed or speed <= 0 then return nil end
    return AH.FormatSeconds(yards / speed)
end

---------------------------------------------------------------------------
-- The step after this one
---------------------------------------------------------------------------
-- Kept while the guide, the step and the route (Engine.routeRevision: skips,
-- route choices, filters, the guide list) stay the same.
local afterCache = { guide = nil, idx = nil, step = nil, rev = nil }
function AH:NextStep()
    local step, idx, guide = Engine:GetActiveStep()
    if not (step and idx and guide) then return nil end
    local rev = Engine.routeRevision or 0
    if afterCache.guide ~= guide or afterCache.idx ~= idx or afterCache.rev ~= rev then
        afterCache.guide, afterCache.idx, afterCache.step, afterCache.rev = guide, idx, nil, rev
        local list = Engine.GetUpcomingSteps and Engine:GetUpcomingSteps(guide, idx + 1, 1) or {}
        afterCache.step = list[1] and guide.steps[list[1]] or nil
    end
    return afterCache.step, step
end

-- The heading to the step after this one, or nil (none, same spot, another
-- continent).
function AH:LookaheadAngle()
    local after, cur = self:NextStep()
    if not after then return nil end
    local aCont, ax, ay = Engine:GetStepWorldPos(after)
    if not ax then return nil end
    local cCont, cx, cy = Engine:GetStepWorldPos(cur)
    if cx and cCont == aCont and math.sqrt((ax - cx) ^ 2 + (ay - cy) ^ 2) <= self.SAME_SPOT then return nil end
    local pCont, px, py = Engine:GetPlayerWorldPos()
    if not px or pCont ~= aCont then return nil end
    local facing = Plain(GetPlayerFacing and GetPlayerFacing()) or 0
    return math.atan2(ay - py, ax - px) - facing
end

---------------------------------------------------------------------------
-- Danger and floors
---------------------------------------------------------------------------
function AH:InDanger()
    if Engine:GetSetting("arrowDanger") == false then return false end
    local D = Engine.Danger
    if not D then return false end
    if D.threats and #D.threats > 0 then return true end
    local step = Engine:GetActiveStep()
    return (Engine.GetStepWarning and Engine:GetStepWarning(step) ~= nil and D:NearStep(step)) and true or false
end

function AH:FloorText()
    if Engine:GetSetting("arrowFloors") == false or Engine:GetSetting("floorHints") == false then return nil end
    local FL = Engine.Floors
    local step = Engine:GetActiveStep()
    local word = FL and FL.StepWhere and AH.FloorWord(FL:StepWhere(step))
    if word then return word end
    -- Nothing learned for this spot yet (5.0 #47): a step whose note says it's
    -- in a cave, a mine or a building still says "Go inside" when you're near
    -- and outdoors.
    if AH.NoteSaysInside(step) and IsIndoors and not AetherGuide.Plain(IsIndoors()) then
        local d = Engine.GetDistanceToStep and Engine:GetDistanceToStep(step)
        if d and d < AH.INSIDE_NEAR then return L["Go inside"] end
    end
    return nil
end

-- The line above the arrow: the floor hint, with "Danger" in front while
-- the arrow is tinted (5.0 #109: the tint alone is lost on red-green colour
-- blindness). marks: words beside colours is on. Pure.
function AH.TopLine(floorWord, danger, marks)
    if danger and marks then
        local Access = Engine.Access
        if Access and Access.WithMark then return Access.WithMark(floorWord or "", "danger", true) end
        return floorWord and (L["Danger"] .. ": " .. floorWord) or L["Danger"]
    end
    return floorWord
end

AH.INSIDE_NEAR = 150     -- yards
-- Pure: does the step's note put it indoors?
function AH.NoteSaysInside(step)
    local n = type(step) == "table" and type(step.note) == "string" and step.note:lower() or ""
    if n == "" or n:find("outside", 1, true) then return false end
    return (n:find("inside", 1, true) or n:find(" cave", 1, true) or n:find(" mine", 1, true)
        or n:find("in the barrow", 1, true) or n:find("upstairs", 1, true) or n:find("downstairs", 1, true)) and true or false
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local ahead, floorText
local function Ensure()
    if ahead then return true end
    local AW = Engine.ArrowWindow
    if not (AW and AW.frame and AW.ring) then return false end
    ahead = AW.frame:CreateTexture(nil, "OVERLAY")
    ahead:SetSize(14, 14)
    ahead:SetTexture(Engine.Icons.Path("arrow"))
    Engine:Tint(ahead, "SetVertexColor", "mutedText", 0.55)
    ahead:Hide()
    floorText = AW.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    floorText:SetPoint("BOTTOM", AW.ring, "TOP", 0, 2)
    floorText:Hide()
    AH.ahead, AH.floorText = ahead, floorText
    return true
end

local function ArrowColor(danger)
    local AW = Engine.ArrowWindow
    if not (AW and AW.arrow) then return end
    if danger then
        local c = AH.DANGER_RGB
        AW.arrow:SetVertexColor(c[1], c[2], c[3], 1)
    elseif Engine.Access and Engine.Access.HighContrast and Engine.Access:HighContrast() then
        local c = Engine.Palette.contrast.arrow
        AW.arrow:SetVertexColor(c[1], c[2], c[3], c[4])
    else
        Engine:Tint(AW.arrow, "SetVertexColor", "navigation", 1.0)
    end
end

AH.ArrowColor, AH.Ensure = ArrowColor, Ensure
AH.danger = false
local slow = 0
-- force: a setting changed, so look at everything now.
function AH:Update(force)
    if not Ensure() then return end
    -- The small arrow, every time (it turns as you do).
    local angle = Engine:GetSetting("arrowLookahead") == true and self:LookaheadAngle() or nil
    if angle then
        local x, y = AH.RimOffset(angle)
        ahead:ClearAllPoints()
        ahead:SetPoint("CENTER", Engine.ArrowWindow.ring, "CENTER", x, y)
        ahead:SetRotation(angle)
        ahead:Show()
    else
        ahead:Hide()
    end
    -- 9.0 (9140): the sound when you turn to face the step (Accessibility.lua).
    local Acc = Engine.Access
    if Acc and Acc.NavSoundTick then Acc:NavSoundTick() end
    -- Danger and floors change slowly: about every half second.
    slow = slow + 1
    if not force and slow < 3 then return end
    slow = 0
    -- A warning preview (Accessibility.lua, 9269) holds the line for a moment.
    if self.previewUntil and (GetTime and GetTime() or 0) < self.previewUntil then return end
    self.previewUntil = nil
    local danger = self:InDanger()
    if danger ~= self.danger or force then
        self.danger = danger
        ArrowColor(danger)
    end
    local Access = Engine.Access
    local word = AH.TopLine(self:FloorText(), danger, Access and Access.Marks and Access:Marks())
    local cue = Access and Access.NavCueNow and Access:NavCueNow()
    if cue then word = word and (word .. "\n" .. cue) or cue end
    if word then floorText:SetText(word); floorText:Show() else floorText:Hide() end
end

Engine:RegisterNavigationTask("arrowHints", 0.2, function()
    local AW = Engine.ArrowWindow
    return AW and AW.frame and AW.frame:IsVisible()
end, function() AH:Update() end)
Engine:RegisterCallback("STEP_CHANGED", function() AH:Update(true) end)
