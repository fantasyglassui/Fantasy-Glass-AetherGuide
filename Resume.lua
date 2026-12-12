-- AetherGuide/Resume.lua
-- Interruption recovery (6.0 #6077): after a disconnect or a long break,
-- pick up exactly where you were. With the setting on, AetherGuide keeps one
-- small note of the moment, per character: your guide and step, where you
-- stood, whether you were in a dungeon, on a flight or dead, and where your
-- own arrow pointed. It's brought up to date as you play and when you log
-- out; a log out, quit or reload you asked for marks it as a clean stop.
-- At your next login, if the game stopped without you asking (a disconnect
-- or crash) or you were away two hours or more, a short card says where you
-- were and how far the quest on your step has got. A break of a week or more
-- gets the Back from a break card instead (BackFromBreak.lua).
--   /ag resume          go back: the guide and step, and the arrow
--   /ag resume show     the card again
--   /ag resume clear    forget the note
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local RS = {}
E.Resume = RS

RS.LONG = 2 * 3600   -- seconds away that count as a long break
RS.TICK = 15         -- seconds between updates while you play
RS.FAR = 200         -- yards from where you were before the arrow is offered

E:RegisterSetting({
    key = "interruptionRecovery", section = "other", default = false,
    label = L["Pick up where you were"],
    tooltip = L["Keeps one note of where you are as you play (guide, step, spot, arrow). After a disconnect or a break of two hours or more, a short card at login says where you were; /ag resume takes you back. /ag resume clear forgets it."],
})

local function On() return E:GetSetting("interruptionRecovery") == true end
local function Now() return (time and time()) or os.time() end
local function P(v) return E.Plain(v) end

---------------------------------------------------------------------------
-- Pure helpers
---------------------------------------------------------------------------
-- "3 h 20 min", "2 days", "5 min". Pure.
function RS.Ago(seconds)
    seconds = math.max(0, tonumber(seconds) or 0)
    if seconds >= 2 * 86400 then return (L["%d days"]):format(math.floor(seconds / 86400)) end
    if seconds >= 3600 then
        local h, m = math.floor(seconds / 3600), math.floor(seconds % 3600 / 60)
        return m > 0 and (L["%d h %d min"]):format(h, m) or (L["%d h"]):format(h)
    end
    return (L["%d min"]):format(math.max(1, math.floor(seconds / 60)))
end

-- Should the card show? old = the saved note, now = time. Returns
-- "cut" (stopped without asking), "long" (a long break) or nil. Pure.
function RS.Why(old, now, breakDays)
    if type(old) ~= "table" or not tonumber(old.t) then return nil end
    local away = (tonumber(now) or 0) - old.t
    if away < 0 then return nil end
    if breakDays and away >= breakDays * 86400 then return nil end -- Back from a break has it
    if old.clean == false then return "cut" end
    if away >= RS.LONG then return "long" end
    return nil
end

-- The card's lines. old = the note; cur = { guide, idx, map, dist (yards
-- from the old spot, or nil when on another map), inside, objectives = {
-- text }, townStops, focus }. Pure.
function RS.Lines(old, why, now, cur)
    cur = cur or {}
    local lines = {}
    local away = RS.Ago((tonumber(now) or 0) - (tonumber(old.t) or 0))
    if why == "cut" then
        lines[#lines + 1] = (L["The game stopped %s ago without a log out. Here's where you were:"]):format(away)
    elseif why == "show" then
        lines[#lines + 1] = (L["Where you were %s ago:"]):format(away)
    else
        lines[#lines + 1] = (L["Welcome back after %s. Here's where you were:"]):format(away)
    end
    if old.guide and old.idx then
        local text = (L["%s, step %d: %s."]):format(tostring(old.title or old.guide), old.idx, tostring(old.what or ""))
        if cur.guide ~= old.guide or cur.idx ~= old.idx then
            text = text .. " " .. L["The guide has moved since: /ag resume takes you back."]
        end
        lines[#lines + 1] = text
    end
    for _, o in ipairs(cur.objectives or {}) do lines[#lines + 1] = (L["So far: %s"]):format(o) end
    if old.instance and not cur.inside then
        lines[#lines + 1] = (L["You were inside %s."]):format(old.instance)
    end
    if old.taxi then lines[#lines + 1] = L["You were on a flight."] end
    if old.dead then lines[#lines + 1] = L["You were dead: your body is where you died."] end
    if old.map and old.x then
        local text = (L["You were in %s (%.0f, %.0f)."]):format(tostring(old.zone or "?"), old.x * 100, old.y * 100)
        if cur.dist == nil or cur.dist > RS.FAR then text = text .. " " .. L["/ag resume points the arrow back there."] end
        lines[#lines + 1] = text
    end
    if type(old.arrow) == "table" and old.arrow.label then
        lines[#lines + 1] = (L["Your arrow pointed at %s: /ag resume points it there again."]):format(tostring(old.arrow.label))
    end
    if tonumber(cur.townStops) and cur.townStops > 0 then
        lines[#lines + 1] = cur.townStops == 1 and L["Town visit: 1 stop left (/ag town)."]
            or (L["Town visit: %d stops left (/ag town)."]):format(cur.townStops)
    end
    if cur.focus then lines[#lines + 1] = L["Focus mode is still on (/ag focus off)."] end
    return lines
end

---------------------------------------------------------------------------
-- Keeping the note
---------------------------------------------------------------------------
RS.last = nil      -- the note as it was when you logged in
RS.started = false

local function Store()
    if type(AetherGuideCharDB) ~= "table" then return nil end
    if type(AetherGuideCharDB.resumePoint) ~= "table" then AetherGuideCharDB.resumePoint = {} end
    return AetherGuideCharDB.resumePoint
end

local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = Copy(v) end
    return out
end

-- Keep the note as it was at login, once, before it's brought up to date.
function RS:Capture()
    if self.started or type(AetherGuideCharDB) ~= "table" then return end
    self.started = true
    local rp = AetherGuideCharDB.resumePoint
    self.last = type(rp) == "table" and rp.t and Copy(rp) or nil
end

local function ZoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return type(info) == "table" and P(info.name) or nil
end

function RS:Update()
    self:Capture()
    if not On() then return end
    local rp = Store()
    if not rp then return end
    rp.t = Now()
    rp.clean = false -- until a log out you asked for says otherwise
    local step, idx, guide = E:GetActiveStep()
    if guide then
        rp.guide, rp.idx, rp.title = guide.id, idx, guide.title
        local ok, what = pcall(function() return step and E.DescribeStep and E:DescribeStep(step) end)
        rp.what = ok and type(what) == "string" and what:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):sub(1, 120) or nil
    end
    local MP = E.MyPins
    local map, x, y
    if MP and MP.Here then map, x, y = MP:Here() end
    if map then rp.map, rp.x, rp.y, rp.zone = map, x, y, ZoneName(map) end
    local inside, kind = false, nil
    if IsInInstance then inside, kind = IsInInstance() end
    inside, kind = P(inside), P(kind)
    rp.instance = nil
    if inside and (kind == "party" or kind == "raid") and GetInstanceInfo then
        local name = P((GetInstanceInfo()))
        rp.instance = type(name) == "string" and name ~= "" and name or nil
    end
    rp.taxi = UnitOnTaxi and P(UnitOnTaxi("player")) and true or nil
    rp.dead = UnitIsDeadOrGhost and P(UnitIsDeadOrGhost("player")) and true or nil
    local target = MP and MP.target
    if type(target) == "table" and type(target.world) == "table" then
        rp.arrow = { cont = target.world.cont, x = target.world.x, y = target.world.y, label = target.label }
    else
        rp.arrow = nil
    end
end

-- A log out, quit or reload you asked for.
RS.intent = nil
local function Intent(what) return function() RS.intent = what end end
local function NoIntent() RS.intent = nil end
E:OnGameEvent("PLAYER_CAMPING", "Resume", Intent("logout"))
E:OnGameEvent("PLAYER_QUITING", "Resume", Intent("quit"))
E:OnGameEvent("LOGOUT_CANCEL", "Resume", NoIntent)
E:OnGameEvent("QUIT_CANCEL", "Resume", NoIntent)
if hooksecurefunc then
    for name, what in pairs({ ReloadUI = "reload", Logout = "logout", Quit = "quit" }) do
        if type(_G[name]) == "function" then pcall(hooksecurefunc, name, Intent(what)) end
    end
end

E:OnGameEvent("PLAYER_LOGOUT", "Resume", function()
    if not On() then return end
    RS:Update()
    local rp = Store()
    if rp then rp.clean = RS.intent ~= nil end
end)

E:RegisterCallback("STEP_CHANGED", function() if RS.started and On() then RS:Update() end end)
if E.RegisterNavigationTask then
    E:RegisterNavigationTask("resume", RS.TICK, function() return RS.started and On() end, function() RS:Update() end)
end

---------------------------------------------------------------------------
-- At login
---------------------------------------------------------------------------
function RS:Current(old)
    local cur = {}
    local step, idx, guide = E:GetActiveStep()
    cur.guide, cur.idx = guide and guide.id, idx
    if IsInInstance then cur.inside = P((IsInInstance())) and true or false end
    if old and old.map and old.x then
        local T = E.Travel
        local was = T and T.ToWorld and T.ToWorld(old.map, old.x, old.y)
        local c, x, y = E:GetPlayerWorldPos()
        if was and c and was.cont == c then cur.dist = math.sqrt((was.x - x) ^ 2 + (was.y - y) ^ 2) end
    end
    local q = step and tonumber(step.questId)
    if q and C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) and C_QuestLog.GetQuestObjectives then
        cur.objectives = {}
        for _, o in ipairs(C_QuestLog.GetQuestObjectives(q) or {}) do
            local text = P(o.text)
            if type(text) == "string" and text ~= "" then cur.objectives[#cur.objectives + 1] = text end
        end
    end
    local TV = E.TownVisit
    if TV and TV.wasInTown then
        local ok, plan = pcall(TV.Current, TV)
        cur.townStops = ok and plan and #plan.stops or nil
    end
    cur.focus = E:GetSetting("focusMode") == true
    return cur
end

-- The card's lines for this login, or nil.
function RS:LoginLines(now)
    self:Capture()
    if not On() then return nil end
    local old = self.last
    local BB = E.BackFromBreak
    local days = BB and E:GetSetting("backFromBreak") and BB.BREAK_DAYS or nil
    local why = RS.Why(old, now or Now(), days)
    if not why then return nil end
    local lines = RS.Lines(old, why, now or Now(), self:Current(old))
    -- 9.0 (9157): after a long break, the campaign briefing too.
    local CC = E.CampaignContinuity
    if why == "long" and lines and CC and CC.BriefNow then
        local ok, b = pcall(CC.BriefNow, CC)
        for _, l in ipairs(ok and b and b.lines or {}) do lines[#lines + 1] = l end
    end
    return lines
end

function RS:Show(lines)
    if not lines or #lines == 0 then return false end
    E:Print(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
    return true
end

-- Go back: the guide and step, and the arrow.
function RS:Go()
    local old = self.last or (type(AetherGuideCharDB) == "table" and AetherGuideCharDB.resumePoint)
    if type(old) ~= "table" or not old.t then E:Print(L["Nothing to go back to yet."]); return false end
    local _, idx, guide = E:GetActiveStep()
    local said = false
    if old.guide and old.idx and (not guide or guide.id ~= old.guide or idx ~= old.idx) then
        if E:SelectGuide(old.guide, old.idx) then
            E:Print((L["Back on %s, step %d."]):format(tostring(old.title or old.guide), old.idx))
            said = true
        end
    end
    local MP = E.MyPins
    if MP and type(old.arrow) == "table" and old.arrow.x then
        MP.target = { world = { cont = old.arrow.cont, x = old.arrow.x, y = old.arrow.y }, label = old.arrow.label }
        E:Print((L["The arrow points at: %s."]):format(tostring(old.arrow.label or "?")))
        said = true
    elseif MP and old.map and old.x then
        local cur = self:Current(old)
        if cur.dist == nil or cur.dist > RS.FAR then
            if MP:PointAt(old.map, old.x, old.y, L["Where you were"]) then
                E:Print(L["The arrow points at where you were."])
                said = true
            end
        end
    end
    if not said then E:Print(L["You're already where you were."]) end
    return true
end

local shown = false
E:OnGameEvent("PLAYER_ENTERING_WORLD", "Resume", function(_, isLogin, isReload)
    RS:Capture()
    if shown then return end
    shown = true
    if isReload == true or isLogin == false then return end
    -- The login briefing (LoginBriefing.lua) puts these lines in its own card.
    if E:GetSetting("loginBriefing") == true then return end
    local function Go() RS:Show(RS:LoginLines()) end
    if C_Timer and C_Timer.After then C_Timer.After(7, E:Guard("resume", Go)) else Go() end
end)

E:RegisterSlash("resume", function(rest)
    local word = tostring(rest or ""):lower():match("^%s*(%S*)")
    -- 9.0 (9157): what's unfinished and the nearest step to carry on at.
    local CC = E.CampaignContinuity
    if word == "brief" and CC then return CC:SayBrief() end
    if word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.resumePoint = nil end
        RS.last = nil
        E:Print(L["The note of where you were is forgotten."])
        return
    end
    if not On() then
        E:Print(L["Pick up where you were is off. Turn it on in the settings, under Other."])
        return
    end
    if word == "show" then
        local old = RS.last or Store()
        if type(old) ~= "table" or not old.t then E:Print(L["Nothing to go back to yet."]); return end
        RS:Show(RS.Lines(old, "show", Now(), RS:Current(old)))
        return
    end
    RS:Go()
end, L["after a disconnect or a break, go back to the step and spot you were at"])
