-- AetherGuide/GuideSummary.lua
-- 5.0 phase 4: what a guide asks of you before you start (#38), and what it
-- gave you when it's done (#39).
--
-- Before you start: when you begin a guide from its first steps, one short
-- card in chat says what to bring and what you haven't got yet: its level,
-- quests to have done first (GuideEngine's Requirements) and supplies
-- (GuideEngine's Difficulty).
--
-- Guide summary: from the first step to the end, the guide's run is counted
-- per character: quests handed in, experience, levels, money and time. When
-- the guide ends (Engine:FinishGuide, on to the next guide or finished) the
-- summary goes to chat and is kept; /ag summary shows the last one again.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local GS = {}
E.GuideSummary = GS

GS.Now = function() return (time and time()) or os.time() end
GS.FRESH = 3          -- started within the first steps: show Before you start

E:RegisterSetting({ key = "beforeYouStart", section = "quests", default = true,
    label = L["Before you start"],
    tooltip = L["When you start a guide, say in chat what to bring and what you need first."] })
E:RegisterSetting({ key = "guideSummary", section = "quests", default = true,
    label = L["Guide summaries"],
    tooltip = L["When you finish a guide, say in chat what you got from it: quests, experience, levels, money and time."] })

local function Char()
    local c = AetherGuideCharDB
    if type(c) ~= "table" then return nil end
    return c
end

local function Level() return (UnitLevel and UnitLevel("player")) or 1 end
local function XP() return (UnitXP and AetherGuide.Plain(UnitXP("player"))) or 0 end
local function Money() return (GetMoney and GetMoney()) or 0 end
local function XPMax() return (UnitXPMax and AetherGuide.Plain(UnitXPMax("player"))) or 0 end

---------------------------------------------------------------------------
-- Before you start (38)
---------------------------------------------------------------------------

-- The card's lines for a guide: what you need first, then what to bring.
-- Nothing to say (no requirements, an easy guide that only needs the usual
-- food and drink): no lines, so no card.
function GS:BeforeLines(g)
    local GE = E.GuideEngine
    local out = {}
    if type(g) ~= "table" or not GE then return out end
    for _, r in ipairs(GE:Requirements(g)) do out[#out + 1] = r.text end
    local d = GE:Difficulty(g)
    if #out == 0 and d.rating == "easy" then return out end
    for _, p in ipairs(d.prep or {}) do out[#out + 1] = (L["Bring: %s"]):format(p) end
    return out
end

function GS:ShowBefore(g)
    if E:GetSetting("beforeYouStart") == false then return end
    local lines = self:BeforeLines(g)
    if #lines == 0 then return end
    E:Print((L["Before you start %s:"]):format(tostring(g.title or g.id)))
    for _, line in ipairs(lines) do E:Print("  " .. line) end
end

---------------------------------------------------------------------------
-- The run (39)
---------------------------------------------------------------------------

-- The guide being counted, started fresh (or nil).
function GS:Run()
    local c = Char()
    return c and type(c.guideRun) == "table" and c.guideRun or nil
end

function GS:Start(g, idx)
    local c = Char()
    if not c or type(g) ~= "table" then return end
    c.guideRun = { id = g.id, title = tostring(g.title or g.id), at = self.Now(), level = Level(),
        money = Money(), quests = 0, gained = 0, lx = XP(), ll = Level(), lmax = XPMax(),
        fresh = (tonumber(idx) or 1) <= self.FRESH }
end

-- Experience as it comes (kills, quests, exploring): a level-up counts the
-- rest of the old level plus what's into the new one.
function GS:NoteXP()
    local r = self:Run()
    if not r then return end
    local l, x = Level(), XP()
    if l == r.ll then
        if x > r.lx then r.gained = r.gained + (x - r.lx) end
    elseif l > r.ll then
        r.gained = r.gained + math.max(0, (r.lmax or 0) - r.lx) + x
    end
    r.ll, r.lx, r.lmax = l, x, XPMax()
end

-- The summary of the run so far: { title, quests, xp, levels, money, minutes, next }.
function GS:Summary(g)
    local r = self:Run()
    if not r then return nil end
    self:NoteXP()
    local s = { id = r.id, title = r.title, quests = r.quests or 0, xp = r.gained or 0,
        levels = Level() - (r.level or Level()), money = Money() - (r.money or Money()),
        minutes = math.floor((self.Now() - (r.at or self.Now())) / 60 + 0.5), from = r.level, to = Level(),
        fresh = r.fresh }
    if type(g) == "table" and g.nextGuideId then
        local n = E:GetGuide(g.nextGuideId)
        s.next = n and tostring(n.title or n.id) or nil
    end
    return s
end

local function Coins(c)
    c = math.abs(math.floor(c or 0))
    local gold, silver = math.floor(c / 10000), math.floor((c % 10000) / 100)
    if gold > 0 then return (L["%dg %ds"]):format(gold, silver) end
    return (L["%ds %dc"]):format(silver, c % 100)
end
GS.Coins = Coins

function GS:Lines(s)
    local out = {}
    if not s then return out end
    out[#out + 1] = (L["%d quests handed in, %d experience."]):format(s.quests, s.xp)
    if s.levels > 0 then out[#out + 1] = (L["Level %d to %d."]):format(s.from, s.to) end
    if s.money ~= 0 then
        out[#out + 1] = (s.money > 0 and L["Money: +%s."] or L["Money: -%s."]):format(Coins(s.money))
    end
    if s.minutes > 0 then
        out[#out + 1] = (L["Time: %dh %02dm."]):format(math.floor(s.minutes / 60), s.minutes % 60)
    end
    if s.next then out[#out + 1] = (L["Next: %s."]):format(s.next) end
    return out
end

function GS:Show(s)
    if not s then return end
    E:Print((L["%s done."]):format(s.title))
    for _, line in ipairs(self:Lines(s)) do E:Print("  " .. line) end
end

-- The guide ends: keep the summary and show it (only for a run from the start,
-- so picking a guide up halfway doesn't claim the whole guide).
function GS:Finish(g)
    local r = self:Run()
    if not r or type(g) ~= "table" or r.id ~= g.id then return end
    local s = self:Summary(g)
    local c = Char()
    c.guideRun = nil
    if not s.fresh then return end
    c.lastGuideSummary = s
    if E:GetSetting("guideSummary") ~= false then self:Show(s) end
end

local finish = E.FinishGuide
if type(finish) == "function" then
    function E:FinishGuide(g, ...)
        local ok, err = pcall(GS.Finish, GS, g)
        if not ok and self.ReportError then self:ReportError("guide summary", err) end
        return finish(self, g, ...)
    end
end

-- A step of a guide other than the one counted starts a new run.
E:RegisterCallback("STEP_CHANGED", function(g, _, idx)
    if type(g) ~= "table" then return end
    local r = GS:Run()
    if r and r.id == g.id then return end
    GS:Start(g, idx)
    if (tonumber(idx) or 1) <= GS.FRESH then E:AfterLoginQuiet(function() GS:ShowBefore(g) end) end
end)

E:OnGameEvent("QUEST_TURNED_IN", "GuideSummary", function()
    local r = GS:Run()
    if r then r.quests = (r.quests or 0) + 1 end
end)
E:OnGameEvent("PLAYER_XP_UPDATE", "GuideSummary", function() GS:NoteXP() end)

E:RegisterSlash("summary", function()
    local c = Char()
    local s = c and c.lastGuideSummary
    if type(s) ~= "table" then
        local now = GS:Summary(E.GetActiveGuide and E:GetActiveGuide())
        if not now then E:Print(L["No guide finished yet: the summary shows when you finish one."]); return end
        E:Print(L["This guide so far:"])
        for _, line in ipairs(GS:Lines(now)) do E:Print("  " .. line) end
        return
    end
    GS:Show(s)
end, L["what your last finished guide gave you"])
