-- AetherGuide/TrackerCards.lua
-- Two short cards by the tracker (4.5), each its own setting:
--   * What's next after a turn-in: when you hand in a quest and the route
--     moves on, a card shows the next step and where it is for two seconds.
--   * Zone intro: when you enter a zone the route has steps in, a card shows
--     the zone's level range, how many quests the route does there and, once
--     you've played that part of the route before, about how long it takes
--     (from your own times, PaceLog.lua; never a made-up number).
-- Click a card to close it. Nothing shows in combat.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Plain = Engine.Plain

local TC = {}
Engine.TrackerCards = TC

TC.NEXT_SECONDS = 2
TC.ZONE_SECONDS = 6
TC.FADE = 0.5
TC.LOOK_AHEAD = 400      -- steps scanned for a zone's part of the route
TC.LEFT_ZONE = 15        -- this many steps elsewhere in a row: the route has left
TC.STARTS_WITHIN = 5     -- the zone's part must start within this many steps
TC.PACE_MIN_STEPS = 8    -- steps timed before a time is worth showing

Engine:RegisterSetting({
    key = "nextStepCard", section = "display", default = true,
    label = "Show what's next after a turn-in",
    tooltip = "When you hand in a quest, a small card shows the next step and where it is for two seconds.",
})
Engine:RegisterSetting({
    key = "zoneIntroCard", section = "display", default = true,
    label = "Zone intro card",
    tooltip = "Entering a zone on your route shows its level range, how many quests the route does there and, once you've played it before, about how long it takes.",
})

---------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------
local card
local function Tracker() return _G and _G.AetherGuideTrackerFrame end

local function Ensure()
    if card then return card end
    if not CreateFrame or not UIParent then return nil end
    card = CreateFrame("Button", "AetherGuideTrackerCard", UIParent, "BackdropTemplate")
    card:SetSize(260, 46)
    card:SetFrameStrata("MEDIUM")
    if Engine.ApplyGlassStyle then Engine.ApplyGlassStyle(card, 0.9) end
    if Engine.RoundGlass then Engine.RoundGlass(card, 10) end
    card.head = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    card.head:SetPoint("TOPLEFT", 10, -7)
    card.head:SetPoint("TOPRIGHT", -10, -7)
    card.head:SetJustifyH("LEFT")
    card.body = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.body:SetPoint("TOPLEFT", card.head, "BOTTOMLEFT", 0, -3)
    card.body:SetPoint("TOPRIGHT", card.head, "BOTTOMRIGHT", 0, -3)
    card.body:SetJustifyH("LEFT")
    card.body:SetWordWrap(true)
    card:SetScript("OnClick", function(self) self:Hide() end)
    card:Hide()
    return card
end

-- Above the tracker, or under the arrow when the tracker is hidden.
local function Place(c)
    c:ClearAllPoints()
    local tracker = Tracker()
    local AW = Engine.ArrowWindow
    if tracker and tracker:IsShown() then
        c:SetPoint("BOTTOMLEFT", tracker, "TOPLEFT", 0, 6)
        c:SetWidth(math.max(220, math.min(360, (tracker:GetWidth() or 260))))
    elseif AW and AW.frame and AW.frame:IsShown() then
        c:SetPoint("TOP", AW.frame, "BOTTOM", 0, -6)
    else
        c:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
end

-- Show a card: head (gold), body, for `seconds`. Returns true when shown.
function TC:Show(kind, head, body, seconds)
    if InCombatLockdown and InCombatLockdown() then return false end
    if Engine.InCutscene and Engine:InCutscene() then return false end
    local c = Ensure()
    if not c then return false end
    Place(c)
    c.kind = kind
    c.head:SetText(AetherGuide:ThemeText("|cffffd966") .. tostring(head or "") .. "|r")
    c.body:SetText(body or "")
    local lines = 1 + math.ceil(((c.body.GetStringWidth and c.body:GetStringWidth() or 0) + 1) / math.max(1, (c:GetWidth() or 260) - 20))
    c:SetHeight(18 + 13 * math.max(1, math.min(4, lines)))
    c:SetAlpha(1)
    c:Show()
    local t = 0
    c:SetScript("OnUpdate", function(self, dt)
        t = t + (dt or 0)
        -- Reduced motion (Motion.lua): the card goes without fading.
        local fade = (Engine.Motion and Engine.Motion:Reduced()) and 0 or TC.FADE
        if t >= seconds + fade then
            self:Hide(); self:SetScript("OnUpdate", nil)
        elseif t > seconds then
            self:SetAlpha(1 - (t - seconds) / fade)
        end
    end)
    self.shown = { kind = kind, head = head, body = body }
    return true
end

local function TrackerOn()
    if AetherGuideDB and AetherGuideDB.hidden then return false end
    local tracker = Tracker()
    local AW = Engine.ArrowWindow
    return (tracker and tracker:IsShown()) or (AW and AW.frame and AW.frame:IsShown()) or false
end

---------------------------------------------------------------------------
-- What's next after a turn-in
---------------------------------------------------------------------------
TC.TURNIN = { TURNIN = true, HANDIN = true }

-- Where a step is, in a few words: "120 yards away" or "in Westfall".
function TC.WhereText(step)
    if not step then return nil end
    local where = Engine.GetStepWhere and Engine:GetStepWhere(step)
    if where and not where.sameZone and where.zone then return (L["in %s"]):format(where.zone) end
    local yards = Engine.GetDistanceToStep and Engine:GetDistanceToStep(step)
    if yards then
        if Engine.TrackerOptions and Engine:GetSetting("useMeters") then
            return (L["%s away"]):format(Engine.TrackerOptions.FormatDistance(yards, true))
        end
        return (L["%d yards away"]):format(math.floor(yards + 0.5))
    end
    return nil
end

-- The card's text for the step after a turn-in: head, body.
function TC.NextText(step)
    local what = (Engine.DescribeStep and Engine:DescribeStep(step)) or step.note or L["Step"]
    local where = TC.WhereText(step)
    return L["Next"], where and (what .. " (" .. where .. ")") or what
end

local last -- { guide, idx, action }
function TC:OnStep(guide, step, idx)
    local prev = last
    last = guide and idx and { guide = guide.id, idx = idx, action = step and step.action } or nil
    if not (prev and guide and step and idx) then return false end
    if prev.guide ~= guide.id or idx <= prev.idx or not TC.TURNIN[prev.action or ""] then return false end
    if Engine:GetSetting("nextStepCard") == false or not TrackerOn() then return false end
    -- A zone intro just showed for this step: let it stay.
    if card and card:IsShown() and card.kind == "zone" then return false end
    local head, body = TC.NextText(step)
    return self:Show("next", head, body, TC.NEXT_SECONDS)
end

---------------------------------------------------------------------------
-- Zone intro
---------------------------------------------------------------------------
-- The zone-level map you're in (walks up from a cave or building map).
function TC.ZoneMap(map)
    local guard = 0
    while map and C_Map and C_Map.GetMapInfo and guard < 8 do
        guard = guard + 1
        local info = C_Map.GetMapInfo(map)
        if not info then return map end
        if (info.mapType or 3) <= 3 then return info.mapType == 3 and map or nil end
        map = info.parentMapID
    end
    return map
end

-- The route's part in `zone` from step fromIdx on: { steps, quests, first }
-- or nil when the route isn't about to be there. Pure given the guide.
function TC.ZonePlan(guide, fromIdx, zone)
    if not (guide and guide.steps and fromIdx and zone) then return nil end
    local list = Engine:GetUpcomingSteps(guide, fromIdx, TC.LOOK_AHEAD, TC.LOOK_AHEAD)
    local steps, quests, seen, first, away = 0, 0, {}, nil, 0
    for n, idx in ipairs(list) do
        local s = guide.steps[idx]
        if tonumber(s.zoneMapId) == zone then
            if not first then
                if n > TC.STARTS_WITHIN then return nil end
                first = idx
            end
            steps, away = steps + 1, 0
            if s.questId and not seen[s.questId] then seen[s.questId] = true; quests = quests + 1 end
        elseif first then
            away = away + 1
            if away >= TC.LEFT_ZONE then break end
        end
    end
    if not first then return nil end
    return { steps = steps, quests = quests, first = first }
end

-- Seconds a step took in this guide and zone on your past runs, or nil.
function TC.PacePerStep(guideId, zone)
    local log = AetherGuideDB and AetherGuideDB.paceLog
    local e = type(log) == "table" and type(log[guideId]) == "table" and log[guideId][tostring(zone)]
    if type(e) ~= "table" or (tonumber(e.steps) or 0) < TC.PACE_MIN_STEPS then return nil end
    return (tonumber(e.seconds) or 0) / e.steps
end

-- The card's text: head, body. Pure given the plan and the zone's data.
function TC.ZoneText(name, plan, low, high, perStep)
    local parts = {}
    if low and high then
        parts[#parts + 1] = low == high and (L["level %d"]):format(low) or (L["levels %d-%d"]):format(low, high)
    end
    if plan.quests > 0 then
        parts[#parts + 1] = plan.quests == 1 and L["1 quest on your route"] or (L["%d quests on your route"]):format(plan.quests)
    else
        parts[#parts + 1] = (L["%d steps on your route"]):format(plan.steps)
    end
    if perStep then
        local mins = math.max(1, math.floor(perStep * plan.steps / 60 + 0.5))
        parts[#parts + 1] = mins >= 90 and (L["about %.1f h at your pace"]):format(mins / 60)
            or (L["about %d min at your pace"]):format(mins)
    end
    return name, table.concat(parts, ", ") .. "."
end

TC.seenZones = {} -- guide|zone -> true, once a session
function TC:OnZone()
    if Engine:GetSetting("zoneIntroCard") == false or not TrackerOn() then return false end
    local step, idx, guide = Engine:GetActiveStep()
    if not (step and guide) then return false end
    local map = C_Map and C_Map.GetBestMapForUnit and Plain(C_Map.GetBestMapForUnit("player"))
    local zone = TC.ZoneMap(map)
    if not zone then return false end
    local key = tostring(guide.id) .. "|" .. zone
    if self.seenZones[key] then return false end
    local plan = TC.ZonePlan(guide, idx, zone)
    if not plan then return false end
    self.seenZones[key] = true
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(zone)
    local name = info and Plain(info.name) or L["New zone"]
    local low, high
    if Engine.ZoneLevels and Engine.ZoneLevels.Range then
        local ok, a, b = pcall(Engine.ZoneLevels.Range, Engine.ZoneLevels, zone)
        if ok then low, high = a, b end
    end
    local head, body = TC.ZoneText(name, plan, low, high, TC.PacePerStep(guide.id, zone))
    return self:Show("zone", head, body, TC.ZONE_SECONDS)
end

Engine:RegisterCallback("STEP_CHANGED", function(guide, step, idx) TC:OnStep(guide, step, idx) end)
if CreateFrame then
    local ev = AetherGuide:EventFrame("TrackerCards")
    AetherGuide.SafeRegister(ev, "ZONE_CHANGED_NEW_AREA")
    ev:SetScript("OnEvent", Engine:Guard("zoneIntro", function() TC:OnZone() end))
end
