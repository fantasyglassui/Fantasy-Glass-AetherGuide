-- AetherGuide/Rest.lua
-- When you stop playing (roadmap #39 and #40).
--
-- Where to log out: when you start to log out (/camp, or the menu) somewhere
-- you aren't resting, say where the nearest inn is, so you come back rested:
-- an inn your route sets your Hearthstone at if one is close, otherwise the
-- nearest innkeeper in the reference data. /ag inn asks any time and points
-- the arrow there.
--
-- Your session in a line: at the same moment, one line about this session
-- (time played, levels gained, quests handed in, experience), and the last
-- session's line once when you log back in.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Rest = {}
Engine.Rest = Rest

-- An inn on the route counts when it's this close (yards); otherwise the
-- nearest innkeeper from the reference data, if it's on this map.
Rest.ROUTE_INN_RANGE = 900

Engine:RegisterSetting({
    key = "logoutInn", section = "travel",
    label = "Where to log out",
    tooltip = "When you log out somewhere you aren't resting, say where the nearest inn is, so you come back rested.",
    default = true,
})
Engine:RegisterSetting({
    key = "sessionLine", section = "display",
    label = "Your session in a line",
    tooltip = "When you log out, one line about the session: time played, levels gained, quests handed in. The last one shows again when you log back in.",
    default = true,
})

local function Say(msg)
    AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. msg)
end

local function Resting()
    return IsResting and AetherGuide.Plain(IsResting()) and true or false
end

local function PlayerMap()
    if C_Map and C_Map.GetBestMapForUnit then return C_Map.GetBestMapForUnit("player") end
end

local function MapName(mid)
    local info = mid and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mid)
    return info and info.name or nil
end

-- Steps of the guide you're on where the route sets your Hearthstone: those
-- are at an innkeeper.
local function RouteInns(guide)
    local out = {}
    for i, s in ipairs(guide and guide.steps or {}) do
        if s.action == "HEARTH" and s.hearth == "SET" and s.zoneMapId and s.x and s.y then
            out[#out + 1] = { index = i, step = s }
        end
    end
    return out
end

-- The nearest inn: { name, mapId, x, y (0-100), yards, fromRoute }, or nil.
function Rest:NearestInn()
    local best
    local guide = Engine:GetActiveGuide()
    for _, inn in ipairs(RouteInns(guide)) do
        local d = Engine:GetDistanceToStep(inn.step)
        if d and d <= self.ROUTE_INN_RANGE and (not best or d < best.yards) then
            best = { name = inn.step.npcName or inn.step.note, mapId = inn.step.zoneMapId, x = inn.step.x, y = inn.step.y,
                yards = d, fromRoute = true }
        end
    end
    if best then return best end
    local R = Engine.ReferenceWorld
    if not (R and R.PlayerPoint and R.Nearest) then return nil end
    local mid, px, py = R:PlayerPoint()
    if not mid then return nil end
    local side = UnitFactionGroup and UnitFactionGroup("player") or nil
    local s = R:Nearest(mid, px, py, "inn", side)
    if not s then return nil end
    local spot = { zoneMapId = mid, x = s[5], y = s[6] }
    return { name = s[2], mapId = mid, x = s[5], y = s[6], yards = Engine:GetDistanceToStep(spot), fromRoute = false }
end

function Rest:InnLine(inn)
    if not inn then return nil end
    local where = MapName(inn.mapId)
    local place = ("%s%s (%.1f, %.1f)"):format(inn.name and (inn.name .. ", ") or "", where or "", inn.x, inn.y)
    if inn.yards then
        return (L["Nearest inn: %s, about %d yards away. Log out there to come back rested."]):format(place, math.floor(inn.yards / 10 + 0.5) * 10)
    end
    return (L["Nearest inn: %s. Log out there to come back rested."]):format(place)
end

-- Point the arrow and map pin at the inn.
function Rest:PointTo(inn)
    if not inn then return end
    Engine:SetWaypoint({ action = "TRAVEL", zoneMapId = inn.mapId, x = inn.x, y = inn.y, note = inn.name or L["Inn"] }, true)
end

---------------------------------------------------------------------------
-- The session line
---------------------------------------------------------------------------
-- "1h 20m played, level 14 to 17, 12 quests, 45.2k XP"
function Rest:SessionLine(seconds, fromLevel, toLevel, quests, xp)
    local P = Engine.Pace
    local parts = { (L["%s played"]):format(P and P.FormatTime(seconds) or tostring(seconds)) }
    if fromLevel and toLevel and toLevel > fromLevel then
        parts[#parts + 1] = (L["level %d to %d"]):format(fromLevel, toLevel)
    end
    if quests and quests > 0 then
        parts[#parts + 1] = quests == 1 and L["1 quest"] or (L["%d quests"]):format(quests)
    end
    if xp and xp > 0 then
        parts[#parts + 1] = (L["%s XP"]):format(P and P.FormatXP(xp) or tostring(xp))
    end
    return table.concat(parts, ", ")
end

function Rest:ThisSession()
    local P = Engine.Pace
    local s = P and P:Session()
    if not s then return nil end
    local line = self:SessionLine(P:SessionSeconds(), s.fromLevel, s.level, s.quests or 0, s.xp)
    -- Travel summary (TravelSummary.lua, 4.5): travelling against questing.
    local travel = Engine.TravelSummary and Engine.TravelSummary:Line()
    if travel then line = line .. "; " .. travel end
    return line
end

---------------------------------------------------------------------------
-- When you log out, and when you're back
---------------------------------------------------------------------------
function Rest:OnCamping()
    if Engine:GetSetting("sessionLine") then
        local line = self:ThisSession()
        if line then Say((L["this session: %s."]):format(line)) end
    end
    if Engine:GetSetting("logoutInn") and not Resting() then
        local line = self:InnLine(self:NearestInn())
        if line then Say(line) end
    end
end

function Rest:OnLogin()
    if not Engine:GetSetting("sessionLine") then return end
    local P = Engine.Pace
    local last = P and P.Log and P.Log()[1]
    if not last then return end
    Say((L["last time: %s."]):format(self:SessionLine(last.seconds, last.fromLevel, last.toLevel, last.quests, last.xp)))
end

local events = AetherGuide:EventFrame("Rest")
AetherGuide.SafeRegister(events, "PLAYER_CAMPING")
AetherGuide.SafeRegister(events, "QUEST_TURNED_IN")
events:SetScript("OnEvent", Engine:Guard("rest", function(_, event)
    if event == "PLAYER_CAMPING" then
        Rest:OnCamping()
    elseif event == "QUEST_TURNED_IN" then
        local s = Engine.Pace and Engine.Pace:Session()
        if s then s.quests = (s.quests or 0) + 1 end
    end
end))

Engine:RegisterCallback("ENGINE_READY", function()
    -- Shown after the other login messages.
    if C_Timer and C_Timer.After then C_Timer.After(8, function() Rest:OnLogin() end) else Rest:OnLogin() end
end)

Engine:RegisterSlash("inn", function()
    if Resting() then Say(L["you're resting already: log out here and you'll come back rested."]) end
    local inn = Rest:NearestInn()
    if not inn then
        Say(L["no inn found near here. Hearthstone home, or log out in a city."])
        return
    end
    Say(Rest:InnLine(inn))
    Rest:PointTo(inn)
end, "the nearest inn, so you come back rested (points the arrow there)")

Engine:RegisterSlash("session", function()
    local line = Rest:ThisSession()
    Say(line and (L["this session: %s."]):format(line) or L["no session yet."])
end, "this session in a line: time, levels, quests, experience")
