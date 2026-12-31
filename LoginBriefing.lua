-- AetherGuide/LoginBriefing.lua
-- Two short briefings in chat, both off until you turn them on:
--   * Login briefing (6.0 #6073): when you log in, what changed since you
--     last played and the one thing to do first. When you log out, one small
--     note of your character is kept to compare with (level, rested XP,
--     guide and step, AetherGuide's version). The changes: rested XP built up,
--     your guide or step moved, AetherGuide updated, your guide rebuilt,
--     profession cooldowns ready (BackFromBreak.lua's checks), mail waiting.
--     With Pick up where you were on (Resume.lua) its lines join the card.
--     After a week or more away the Back from a break card says it instead.
--   * Daily briefing (6.0 #6079): on your first login each day, a short
--     plan for today: your route, your top goal and your own step (Goals.lua),
--     rested XP, cooldowns ready, world events on now or starting today
--     (EventCountdown.lua), your town errands and the day's tip (it replaces
--     the separate daily tip). The dashboard's home has a Today panel with
--     the same, one chip each.
--   /ag brief          the login briefing now
--   /ag brief clear    forget the note kept at log out
--   /ag today          the daily briefing now
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local LB = {}
E.LoginBriefing = LB

LB.DELAY = 8        -- seconds after logging in
LB.REPAIR = 25      -- under this % durability, repairing comes first
LB.HANDINS = 3      -- this many finished quests waiting: hand them in first

E:RegisterSetting({
    key = "loginBriefing", section = "other", default = false,
    label = L["Login briefing"],
    tooltip = L["When you log in, what changed since you last played and what to do first. Keeps one small note of your character when you log out to compare with. /ag brief shows it any time; /ag brief clear forgets the note."],
})
E:RegisterSetting({
    key = "dailyBriefing", section = "other", default = false,
    label = L["Daily briefing"],
    tooltip = L["On your first login each day, a short plan for today: your route and goals, rested XP, cooldowns, events and errands. It takes the place of the daily tip. /ag today shows it any time."],
})

local function Now() return (time and time()) or os.time() end
local function P(v) return E.Plain(v) end
local function Today() local d = date or (os and os.date); return d and d("%Y-%m-%d") or nil end

---------------------------------------------------------------------------
-- The note at log out
---------------------------------------------------------------------------
function LB.Snapshot()
    local s = { t = Now(), version = E.PRODUCT_VERSION }
    if E.FileCheck and E.FileCheck.BundleIssue and #E.FileCheck.bundled>0 then
        s.engineBuild=E.FileCheck.build
        s.contentBuild=E.contentBuild
        s.pairReady=E.FileCheck:BundleIssue()==nil
    end
    s.level = UnitLevel and P(UnitLevel("player")) or nil
    s.rested = tonumber(P(GetXPExhaustion and GetXPExhaustion())) or 0
    s.maxXP = tonumber(P(UnitXPMax and UnitXPMax("player"))) or 0
    local _, idx, guide = E:GetActiveStep()
    if guide then s.guide, s.idx, s.title = guide.id, idx, guide.title end
    return s
end

E:OnGameEvent("PLAYER_LOGOUT", "LoginBriefing", function()
    if E:GetSetting("loginBriefing") ~= true or type(AetherGuideCharDB) ~= "table" then return end
    AetherGuideCharDB.lastSession = LB.Snapshot()
end)

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------
local function Ago(seconds)
    local RS = E.Resume
    if RS and RS.Ago then return RS.Ago(seconds) end
    return (L["%d min"]):format(math.floor((tonumber(seconds) or 0) / 60))
end

-- What changed between the note (old) and now (cur, the same shape).
-- extra = { changed = { lines from BackFromBreak }, mail = bool }. Pure.
function LB.Changes(old, cur, extra)
    extra = extra or {}
    local out = {}
    if (tonumber(cur.maxXP) or 0) > 0 and (tonumber(cur.level) or 60) < 60
        and (tonumber(cur.rested) or 0) > (tonumber(old.rested) or 0) then
        out[#out + 1] = (L["Rested XP built up while you were away: now %d%% of a level."]):format(
            math.min(150, math.floor(cur.rested * 100 / cur.maxXP + 0.5)))
    end
    if old.guide and cur.guide and old.guide ~= cur.guide then
        out[#out + 1] = (L["Your guide changed from %s to %s."]):format(tostring(old.title or old.guide), tostring(cur.title or cur.guide))
    elseif old.guide and cur.guide and tonumber(old.idx) and tonumber(cur.idx) and old.idx ~= cur.idx then
        out[#out + 1] = (L["Your step moved from %d to %d (/ag why says why)."]):format(old.idx, cur.idx)
    end
    for _, l in ipairs(extra.changed or {}) do out[#out + 1] = l end
    if extra.mail then out[#out + 1] = L["You have mail waiting."] end
    return out
end

-- The one thing to do first. f = { dead, durability, free, banked,
-- townStops, step }. Pure.
function LB.First(f)
    f = f or {}
    if f.dead then return L["First: get back to your body."] end
    if tonumber(f.durability) and f.durability < LB.REPAIR then
        return (L["First: repair, your gear is at %d%%."]):format(f.durability)
    end
    if tonumber(f.free) and f.free == 0 then return L["First: make room in your bags (/ag trash sells the grey items)."] end
    if (tonumber(f.banked) or 0) >= LB.HANDINS then
        return (L["First: hand in your %d finished quests (/ag bank)."]):format(f.banked)
    end
    if (tonumber(f.townStops) or 0) > 0 then
        return L["First: your errands in town (/ag town)."]
    end
    if f.step and f.step ~= "" then return (L["First: %s"]):format(f.step) end
    return L["First: pick a guide (/ag dashboard)."]
end

---------------------------------------------------------------------------
-- From the game
---------------------------------------------------------------------------
local function StepText()
    local step = E:GetActiveStep()
    if not (step and E.DescribeStep) then return nil end
    local ok, text = pcall(E.DescribeStep, E, step)
    return ok and type(text) == "string" and text or nil
end

local function TownStops()
    local TV = E.TownVisit
    if not (TV and TV.Current) then return nil end
    local ok, plan = pcall(TV.Current, TV)
    return ok and plan and #plan.stops or nil
end

function LB:FirstFacts()
    local f = { step = StepText(), townStops = TownStops() }
    f.dead = UnitIsDeadOrGhost and P(UnitIsDeadOrGhost("player")) and true or false
    local D = E.Dashboard
    local ok, v = pcall(function() return D and D.ReadRightNow and D.ReadRightNow() end)
    if ok and type(v) == "table" then f.durability, f.free = v.durability, v.free end
    local QB = E.QuestBank
    if QB and QB.Banked then
        local okB, list = pcall(QB.Banked, QB)
        f.banked = okB and type(list) == "table" and #list or 0
    end
    return f
end

-- The login card's lines, or nil without a note to compare with.
function LB:LoginLines(old)
    old = old or (type(AetherGuideCharDB) == "table" and AetherGuideCharDB.lastSession)
    if type(old) ~= "table" or not old.t then return nil end
    local extra = {}
    local BB = E.BackFromBreak
    if BB and BB.Changed then
        local ok, lines = pcall(BB.Changed, BB, old.t, old.version)
        extra.changed = ok and lines or nil
    end
    extra.mail = HasNewMail and P(HasNewMail()) and true or false
    local lines = { (L["Since you last played (%s ago):"]):format(Ago(Now() - old.t)) }
    local changes = LB.Changes(old, LB.Snapshot(), extra)
    for _, l in ipairs(changes) do lines[#lines + 1] = l end
    local RS = E.Resume
    if RS and RS.LoginLines then
        local ok, more = pcall(RS.LoginLines, RS)
        if ok and type(more) == "table" then
            for i = 2, #more do lines[#lines + 1] = more[i] end
            if #more > 0 then changes[#changes + 1] = true end
        end
    end
    if #changes == 0 then lines[#lines + 1] = L["Nothing changed while you were away."] end
    lines[#lines + 1] = LB.First(self:FirstFacts())
    return lines
end

---------------------------------------------------------------------------
-- The daily briefing
---------------------------------------------------------------------------
-- Today's items: { { id, label (short, for a chip), text, word (an /ag
-- command), icon } }.
function LB:TodayItems()
    local out = {}
    local function Add(id, label, text, word, icon) out[#out + 1] = { id = id, label = label, text = text, word = word, icon = icon } end
    local step, idx, guide = E:GetActiveStep()
    if guide and idx then
        Add("route", (L["Step %d of %d"]):format(idx, #(guide.steps or {})),
            (L["Route: %s, step %d of %d: %s"]):format(tostring(guide.title or guide.id), idx, #(guide.steps or {}), StepText() or ""),
            "now", "Interface\\Icons\\INV_Misc_Map_01")
    end
    local G = E.Goals
    if G and G.Plan then
        local ok, plan = pcall(G.Plan, G)
        local top = ok and type(plan) == "table" and plan[1]
        if top and top.next then
            local pct = math.floor((top.share or 0) * 100)
            Add("goal", (L["Goal %d%%"]):format(pct),
                (L["Goal: %s, %d%%. %s"]):format(tostring(G.Name(top.goal)), pct, top.next), "goals", "Interface\\Icons\\INV_Misc_Note_02")
        end
        if G.DueStep and G.Steps then
            local s = G.DueStep(G.Steps(), guide and guide.id, idx)
            if s then Add("mystep", L["Your step"], (L["Your step: %s"]):format(s.text), "mystep", "Interface\\Icons\\INV_Misc_Note_01") end
        end
    end
    local level = UnitLevel and P(UnitLevel("player")) or 60
    local pool, maxXP = tonumber(P(GetXPExhaustion and GetXPExhaustion())) or 0, tonumber(P(UnitXPMax and UnitXPMax("player"))) or 0
    if (tonumber(level) or 60) < 60 and pool > 0 and maxXP > 0 then
        local pct = math.min(150, math.floor(pool * 100 / maxXP + 0.5))
        Add("rested", (L["Rested %d%%"]):format(pct),
            (L["Rested XP: %d%% of a level, so monsters give double XP for a while."]):format(pct), "rested", "Interface\\Icons\\Spell_Nature_Sleep")
    end
    local CD = E.ProfCooldowns
    if CD and CD.Rows and type(AetherGuideDB) == "table" and type(AetherGuideDB.profCooldowns) == "table" then
        local ready = {}
        local ok, rows = pcall(CD.Rows, AetherGuideDB.profCooldowns)
        for _, r in ipairs(ok and rows or {}) do if (tonumber(r.readyAt) or math.huge) <= Now() then ready[#ready + 1] = r.what end end
        if #ready > 0 then
            Add("cooldowns", (L["%d cooldowns ready"]):format(#ready), (L["Ready: %s."]):format(table.concat(ready, ", ")),
                "cooldowns", "Interface\\Icons\\Trade_Alchemy")
        end
    end
    local EC = E.EventCountdown
    if EC and EC.Read and EC.Upcoming then
        local ok, list = pcall(function() return EC.Upcoming(EC.Read(), Now()) end)
        local n = 0
        for _, e in ipairs(ok and type(list) == "table" and list or {}) do
            if n >= 2 then break end
            if e.on or (tonumber(e.secs) or math.huge) < 86400 then
                n = n + 1
                local text = e.on and (L["%s: on now, %s left"]):format(e.title, EC.Duration(e.secs))
                    or (L["%s: starts in %s"]):format(e.title, EC.Duration(e.secs))
                Add("event" .. n, tostring(e.title), text, "events", "Interface\\Icons\\INV_Misc_Ticket_Tarot_Madness")
            end
        end
    end
    local stops = TownStops()
    if stops and stops > 0 then
        Add("town", L["Town errands"], stops == 1 and L["Errands in town: 1 stop (/ag town)."]
            or (L["Errands in town: %d stops (/ag town)."]):format(stops), "town",
            "Interface\\Icons\\INV_Misc_Bag_10")
    end
    local S = E.Session
    if S and S.TipFor and S.TIPS then
        local tip = S.TipFor(math.floor(Now() / 86400))
        Add("tip", L["Tip"], (L["Tip: %s"]):format(L[tip]), nil, "Interface\\Icons\\INV_Misc_Book_09")
    end
    return out
end

function LB:ShowToday()
    local items = self:TodayItems()
    E:Print((L["Today, %s:"]):format(Today() or ""))
    for _, it in ipairs(items) do AetherGuide.Out("  " .. it.text) end
    if #items == 0 then AetherGuide.Out("  " .. L["Nothing planned. Pick a guide on the dashboard."]) end
    return items
end

function LB:ShowLogin(lines)
    if not lines then return false end
    E:Print(lines[1])
    for i = 2, #lines do AetherGuide.Out("  " .. lines[i]) end
    return true
end

-- The daily briefing takes the place of the separate daily tip.
local S = E.Session
if S and type(S.MaybeTip) == "function" then
    local tip0 = S.MaybeTip
    function S:MaybeTip(...)
        if E:GetSetting("dailyBriefing") == true then return end
        return tip0(self, ...)
    end
end

---------------------------------------------------------------------------
-- At login
---------------------------------------------------------------------------
function LB:OnLogin()
    local cdb = AetherGuideCharDB
    if type(cdb) ~= "table" then return end
    if E:GetSetting("loginBriefing") == true then
        local old = cdb.lastSession
        local BB = E.BackFromBreak
        local away = type(old) == "table" and tonumber(old.t) and (Now() - old.t) or 0
        local bbCovers = BB and E:GetSetting("backFromBreak") and away >= (BB.BREAK_DAYS or 7) * 86400
        if not bbCovers then self:ShowLogin(self:LoginLines(old)) end
    end
    if E:GetSetting("dailyBriefing") == true then
        local today = Today()
        if today and cdb.briefDay ~= today then
            cdb.briefDay = today
            self:ShowToday()
        end
    end
end

local seen = false
E:OnGameEvent("PLAYER_ENTERING_WORLD", "LoginBriefing", function(_, isLogin, isReload)
    if seen then return end
    seen = true
    if isReload == true or isLogin == false then return end
    local function Go() LB:OnLogin() end
    if C_Timer and C_Timer.After then C_Timer.After(LB.DELAY, E:Guard("login briefing", Go)) else Go() end
end)

E:RegisterSlash("brief", function(rest)
    if tostring(rest or ""):lower():match("^%s*clear") then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.lastSession = nil end
        E:Print(L["The note kept at log out is forgotten."])
        return
    end
    local lines = LB:LoginLines()
    if not lines then
        E:Print(E:GetSetting("loginBriefing") == true and L["Nothing to compare with yet: the briefing compares with your last log out."]
            or L["The login briefing is off. Turn it on in the settings, under Other."])
        local f = LB.First(LB:FirstFacts())
        AetherGuide.Out("  " .. f)
        return
    end
    LB:ShowLogin(lines)
end, L["what changed since you last played and what to do first"])

E:RegisterSlash("today", function() LB:ShowToday() end, L["a short plan for today: route, goals, rested XP, cooldowns and events"])

---------------------------------------------------------------------------
-- The dashboard's Today panel
---------------------------------------------------------------------------
function LB.Items()
    local out = {}
    for _, it in ipairs(LB:TodayItems()) do
        out[#out + 1] = {
            text = it.label, icon = it.icon,
            tip = function() return it.label, { it.text, it.word and ("/ag " .. it.word) or nil } end,
            click = function()
                local c = it.word and E.slashCommands and E.slashCommands[it.word]
                if c and c.fn then c.fn("") else E:Print(it.text) end
            end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "today", order = 50, head = L["Today"], items = LB.Items })
end
