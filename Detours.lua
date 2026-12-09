-- AetherGuide/Detours.lua
-- Crowded-zone detours (roadmap #165): when the place you're questing in is
-- too busy, offers somewhere else to go for a while.
--
-- Busy is read from the game while you play: other players' nameplates near
-- you, and how many of the monsters around are already tagged by someone
-- else, over the last few minutes. (Player nameplates show only when they're
-- turned on in the game's options; tagged monsters count either way.) On a
-- step that sends you to kill or collect, a line says the area looks busy.
--
-- /ag detour lists the other ways to go:
--   * a later stretch of your route in another zone you're already level
--     for: /ag detour go jumps there, /ag detour back returns you;
--   * another path through these levels, when the route offers one;
--   * a grinding spot in another zone (from GrindSpots.lua).
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local D = {}
Engine.Detours = D

D.WINDOW = 180        -- seconds of looking around that count
D.PLAYERS = 6         -- other players seen in that time = busy
D.TAP_SHARE = 0.5     -- or this share of monsters already tagged by others
D.MIN_MOBS = 8        -- out of at least this many monster sightings
D.SCAN = 5            -- seconds between looks
D.LOOK_AHEAD = 300    -- steps searched for another zone

Engine:RegisterSetting({
    key = "crowdDetours", section = "quests", default = true,
    label = "Busy area detours",
    tooltip = "When lots of other players are questing where you are, says so and offers somewhere quieter. /ag detour lists the choices.",
})

---------------------------------------------------------------------------
-- How busy (pure, tested)
---------------------------------------------------------------------------
-- seen = { [guid] = lastSeen }, mobs = { { t, tapped }, ... }
function D.Busy(seen, mobs, now)
    local players, sightings, tapped = 0, 0, 0
    for _, t in pairs(seen) do if now - t <= D.WINDOW then players = players + 1 end end
    for _, m in ipairs(mobs) do
        if now - m.t <= D.WINDOW then
            sightings = sightings + 1
            if m.tapped then tapped = tapped + 1 end
        end
    end
    local share = sightings >= D.MIN_MOBS and tapped / sightings or 0
    return players >= D.PLAYERS or share >= D.TAP_SHARE, players, share
end

-- Other places to go: a later stretch of the route in another zone that you
-- are level for. Returns { idx, mapId } or nil.
function D.LaterStretch(guide, list, curMap, level)
    for n, i in ipairs(list) do
        local s = guide.steps[i]
        local m = tonumber(s.zoneMapId)
        if m and m ~= curMap and s.action ~= "TRAVEL" and s.action ~= "FLY" and s.action ~= "HEARTH" then
            -- The stretch: this step and the ones after it in the same zone.
            local ok = true
            for k = n, math.min(#list, n + 15) do
                local t = guide.steps[list[k]]
                if tonumber(t.zoneMapId) ~= m then break end
                if (tonumber(t.minLevel) or 0) > level or t.action == "GRIND" then ok = false; break end
            end
            if ok then return { idx = i, mapId = m } end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Watching nameplates
---------------------------------------------------------------------------
local P = function(v) return Engine.Plain and Engine.Plain(v) or v end
local seen, mobs = {}, {}
D.seen, D.mobs = seen, mobs
local function Now() return (GetTime and GetTime()) or os.clock() end

function D:Scan(now)
    now = now or Now()
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if unit then
            if P(UnitIsPlayer and UnitIsPlayer(unit)) then
                local guid = P(UnitGUID and UnitGUID(unit))
                local mine = P(UnitIsUnit and UnitIsUnit(unit, "player")) or P(UnitInParty and UnitInParty(unit))
                if guid and not mine then seen[guid] = now end
            elseif P(UnitCanAttack and UnitCanAttack("player", unit)) and not P(UnitIsDead and UnitIsDead(unit)) then
                mobs[#mobs + 1] = { t = now, tapped = P(UnitIsTapDenied and UnitIsTapDenied(unit)) and true or false }
            end
        end
    end
    -- Keep only the window.
    for g, t in pairs(seen) do if now - t > D.WINDOW then seen[g] = nil end end
    local keep = {}
    for _, m in ipairs(mobs) do if now - m.t <= D.WINDOW then keep[#keep + 1] = m end end
    for i = 1, #mobs do mobs[i] = keep[i] end
end

function D:IsBusy(now) return D.Busy(seen, mobs, now or Now()) end

local KILLING = { COMPLETE = true, KILL = true, COLLECT = true }
function D:Line(step)
    if not Engine:GetSetting("crowdDetours") or not step or not KILLING[step.action] or step.dungeon then return nil end
    local busy, players = self:IsBusy()
    if not busy then return nil end
    local why = players >= D.PLAYERS and (L["%d other players nearby"]):format(players) or L["most monsters here are already tagged"]
    return AetherGuide:ThemeText("|cffffd966") .. (L["This area looks busy (%s). /ag detour for somewhere quieter."]):format(why) .. "|r"
end
Engine:RegisterNoteLine("crowdDetours", function(step) return D:Line(step) end, 48)

local ticker = CreateFrame("Frame")
local acc = 0
ticker:SetScript("OnUpdate", Engine:Guard("detours", function(_, e)
    acc = acc + (e or 0)
    if acc < D.SCAN then return end
    acc = 0
    if Engine:GetSetting("crowdDetours") then D:Scan() end
end))

---------------------------------------------------------------------------
-- /ag detour
---------------------------------------------------------------------------
local function Say(text) print(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end
local function ZoneName(m)
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return info and info.name or ("map " .. tostring(m))
end

-- Everything /ag detour offers: { stretch, choices = { {group, option} }, grind }.
function D:Options()
    local step, idx, guide = Engine:GetActiveStep()
    local out = { choices = {} }
    if not (guide and idx) then return out end
    local level = UnitLevel and UnitLevel("player") or 1
    local curMap = tonumber(step and step.zoneMapId) or (C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
    out.stretch = D.LaterStretch(guide, Engine:GetUpcomingSteps(guide, idx, self.LOOK_AHEAD, self.LOOK_AHEAD * 2), curMap, level)
    local B = Engine.Branches
    if B and step and step.choice and type(guide.choices) == "table" then
        for _, group in ipairs(guide.choices) do
            local mine = false
            for _, o in ipairs(group.options or {}) do if o.id == step.choice then mine = true end end
            if mine then
                for _, o in ipairs(group.options) do
                    if o.id ~= step.choice then out.choices[#out.choices + 1] = { group = group, option = o } end
                end
            end
        end
    end
    if Engine.GrindSpots then
        for _, r in ipairs(Engine.GrindSpots:Best(10, level)) do
            if r.spot.m ~= curMap then out.grind = r; break end
        end
    end
    return out
end

Engine:RegisterSlash("detour", function(rest)
    rest = (rest or ""):lower()
    local db = AetherGuideCharDB or {}
    if rest == "back" then
        local back = db.detourReturn
        local guide = Engine:GetActiveGuide()
        if not (back and guide and back.guideId == guide.id) then return Say(L["no detour to come back from."]) end
        db.detourReturn = nil
        Engine:JumpToStep(back.idx)
        return Say((L["back to step %d."]):format(back.idx))
    end
    local o = D:Options()
    if rest == "go" then
        if not o.stretch then return Say(L["no later part of your route in another zone you're level for."]) end
        local _, idx, guide = Engine:GetActiveStep()
        db.detourReturn = { guideId = guide.id, idx = idx }
        Engine:JumpToStep(o.stretch.idx)
        return Say((L["jumped to step %d in %s. /ag detour back returns you to step %d."]):format(o.stretch.idx, ZoneName(o.stretch.mapId), idx))
    end
    local busy, players, share = D:IsBusy()
    Say(busy and (L["this area looks busy: %d other players, %d%% of monsters tagged by others."]):format(players, math.floor(share * 100))
        or L["somewhere else to go for a while:"])
    local any = false
    if o.stretch then
        any = true
        print("  " .. (L["Do the %s part of your route now (step %d): /ag detour go, then /ag detour back."]):format(ZoneName(o.stretch.mapId), o.stretch.idx))
    end
    for _, c in ipairs(o.choices) do
        any = true
        print("  " .. (L["Take the other path: %s (change it in the path picker)."]):format(c.option.text or c.option.id))
    end
    if o.grind then
        any = true
        print("  " .. L["Grind somewhere else: "] .. Engine.GrindSpots.Describe(o.grind))
    end
    if not any then print("  " .. L["Nothing else fits your level right now. Try again in a few minutes, or group up with others here."]) end
end, L["Somewhere quieter to quest when the area you're in is busy (go, back)."])
