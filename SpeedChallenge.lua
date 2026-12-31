-- AetherGuide/SpeedChallenge.lua
-- (roadmap, 4.0) Dungeon speed challenges: target clear times and medals for
-- each dungeon, your best full clears, and your guild's.
--   * A full clear (every boss on the walkthrough's roster down, see
--     RunHistory.lua) earns gold, silver or bronze against the pack's target
--     times. A new best is shared with guild members who use AetherGuide.
--   * The speed timer (setting, off by default) shows the run's time and the
--     next medal's target while you're in a dungeon.
--   /ag medals               your best clear and medal in each dungeon
--   /ag medals <dungeon>     targets, your best and your guild's, fastest first
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = Engine.DungeonData
if not DD then return end

local SC = {}
Engine.SpeedChallenge = SC

SC.MEDALS = { "gold", "silver", "bronze" }
SC.NAMES = { gold = L["gold"], silver = L["silver"], bronze = L["bronze"] }
SC.COLORS = { gold = "ffd700", silver = "c0c0c0", bronze = "cd7f32" }
SC.KEEP_GUILD = 20   -- guild times kept per dungeon

Engine:RegisterSetting({
    key = "speedTimer", section = "party", default = false,
    label = "Dungeon speed timer",
    tooltip = "In a dungeon, show how long the run has taken and the time to beat for the next medal (/ag medals).",
    onChange = function() if SC.Refresh then SC:Refresh() end end,
})

local function Format(s) return Engine.Pace and Engine.Pace.FormatTime(s) or tostring(math.floor((s or 0) / 60)) .. "m" end

-- The medal for a time against targets { gold, silver, bronze } (seconds), or nil. Pure.
function SC.Medal(seconds, par)
    if type(seconds) ~= "number" or type(par) ~= "table" then return nil end
    for _, m in ipairs(SC.MEDALS) do
        if par[m] and seconds <= par[m] then return m end
    end
    return nil
end

-- The next medal still in reach at this time, and its target. Pure.
function SC.NextTarget(seconds, par)
    for _, m in ipairs(SC.MEDALS) do
        if par and par[m] and seconds <= par[m] then return m, par[m] end
    end
    return nil
end

function SC:Par(iid)
    local x = DD:Extras()
    return x and x.par and x.par[tonumber(iid)]
end

local function MedalText(m)
    if not m then return L["no medal"] end
    return ("|cff%s%s|r"):format(SC.COLORS[m], SC.NAMES[m])
end
SC.MedalText = MedalText

local function Runs() return DD.CharStore("dungeonRuns") end

local function GuildTimes()
    if not AetherGuideDB then return {} end
    AetherGuideDB.guildDungeonTimes = AetherGuideDB.guildDungeonTimes or {}
    return AetherGuideDB.guildDungeonTimes
end
SC.GuildTimes = GuildTimes

-- Note a guild member's time; keeps their best. Pure on the table.
function SC.NoteTime(store, iid, who, seconds, at)
    if type(iid) ~= "number" or type(who) ~= "string" or type(seconds) ~= "number" or seconds <= 0 then return false end
    store[iid] = store[iid] or {}
    local cur = store[iid][who]
    if cur and cur.seconds <= seconds then return false end
    store[iid][who] = { seconds = math.floor(seconds), at = at or 0 }
    -- keep the fastest few
    local names = {}
    for n in pairs(store[iid]) do names[#names + 1] = n end
    if #names > SC.KEEP_GUILD then
        table.sort(names, function(a, b) return store[iid][a].seconds < store[iid][b].seconds end)
        for i = SC.KEEP_GUILD + 1, #names do store[iid][names[i]] = nil end
    end
    return true
end

-- Ranking for a dungeon: yours and the guild's, fastest first. Pure.
function SC.Ranking(guild, myName, myBest)
    local list = {}
    for who, e in pairs(guild or {}) do
        if who ~= myName then list[#list + 1] = { who = who, seconds = e.seconds } end
    end
    if myBest then list[#list + 1] = { who = myName or "you", seconds = myBest, me = true } end
    table.sort(list, function(a, b) return a.seconds < b.seconds end)
    return list
end

---------------------------------------------------------------------------
-- Finishing a run
---------------------------------------------------------------------------
local function MyName() return UnitName and UnitName("player") or "you" end

local function Share(iid, seconds)
    local C = Engine.Comms
    if not (C and C:Available() and IsInGuild and IsInGuild()) then return end
    C:Send("DT", ("%d:%d"):format(iid, seconds), "GUILD")
end

function SC:Finished(entry)
    if type(entry) ~= "table" or not entry.full or not entry.instanceId then return end
    local par = self:Par(entry.instanceId)
    if not par then return end
    local medal = SC.Medal(entry.seconds, par)
    local previous
    for i, e in ipairs(Runs()) do
        if i > 1 and e.instanceId == entry.instanceId and e.full and (not previous or e.seconds < previous) then previous = e.seconds end
    end
    entry.medal = medal
    local best = not previous or entry.seconds < previous
    DD.Say((L["%s cleared in %s: %s."]):format(entry.name, Format(entry.seconds), MedalText(medal))
        .. (best and (" " .. L["Your best!"]) or ""))
    if best then Share(entry.instanceId, entry.seconds) end
end

if Engine.RegisterCallback then
    Engine:RegisterCallback("DUNGEON_RUN_FINISHED", function(entry) SC:Finished(entry) end)
end

if Engine.Comms then
    -- DT:<instance>:<seconds>  a guild member's new best
    Engine.Comms:Register("DT", function(payload, sender, channel)
        if channel ~= "GUILD" then return end
        local iid, secs = tostring(payload or ""):match("^(%d+):(%d+)$")
        if iid then SC.NoteTime(GuildTimes(), tonumber(iid), sender, tonumber(secs), time and time() or 0) end
    end)
    -- DQ:<instance>  someone asks for best times there
    Engine.Comms:Register("DQ", function(payload, sender, channel)
        if channel ~= "GUILD" then return end
        local iid = tonumber(payload)
        local RH = Engine.RunHistory
        local best = iid and RH and RH.BestFor(Runs(), iid, true)
        if best then Engine.Comms:Send("DT", ("%d:%d"):format(iid, best.seconds), "GUILD", nil, "DT" .. iid) end
    end)
end

---------------------------------------------------------------------------
-- /ag medals
---------------------------------------------------------------------------
local function FindDungeon(want)
    want = want:lower():gsub("^the ", "")
    for iid, g in pairs(DD:Walkthroughs()) do
        local n = (g.dungeon or g.title or ""):lower():gsub("^the ", "")
        if n:find(want, 1, true) then return iid, g end
    end
end

Engine:RegisterSlash("medals", function(rest)
    local x = DD:Need()
    if not x then return end
    local want = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local RH = Engine.RunHistory
    if want == "" then
        DD.Say(L["your best full clears (targets: /ag medals <dungeon>):"])
        local any = false
        local order = {}
        for iid in pairs(x.par or {}) do order[#order + 1] = iid end
        table.sort(order, function(a, b) return DD:DungeonName(a) < DD:DungeonName(b) end)
        for _, iid in ipairs(order) do
            local best = RH and RH.BestFor(Runs(), iid, true)
            if best then
                any = true
                AetherGuide.Out(("  %s: %s, %s"):format(DD:DungeonName(iid), Format(best.seconds), MedalText(SC.Medal(best.seconds, x.par[iid]))))
            end
        end
        if not any then AetherGuide.Out("  " .. L["No full clears yet. Kill every boss in a dungeon to set a time."]) end
        return
    end
    local iid, g = FindDungeon(want)
    local par = iid and x.par and x.par[iid]
    if not par then return DD.Say((L["no targets for %s."]):format(want)) end
    DD.Say((L["%s targets: gold %s, silver %s, bronze %s."]):format(g.dungeon or g.title, Format(par.gold), Format(par.silver), Format(par.bronze)))
    local best = RH and RH.BestFor(Runs(), iid, true)
    local list = SC.Ranking(GuildTimes()[iid], MyName(), best and best.seconds)
    for i, e in ipairs(list) do
        AetherGuide.Out(("  %d. %s%s: %s, %s"):format(i, e.who, e.me and " *" or "", Format(e.seconds), MedalText(SC.Medal(e.seconds, par))))
    end
    if #list == 0 then AetherGuide.Out("  " .. L["No full clears yet. Kill every boss in a dungeon to set a time."]) end
    if Engine.Comms and Engine.Comms:Available() and IsInGuild and IsInGuild() then
        -- 11.0: you asked (SharingConsent.lua); your own times go out only with the speed timer on.
        if Engine.SharingConsent then Engine.SharingConsent:Act({ "DQ" }, "GUILD") end
        Engine.Comms:Send("DQ", tostring(iid), "GUILD", nil, "DQ" .. iid)
        AetherGuide.Out("  " .. L["Asked your guild for their times; ask again in a moment to see them."])
    end
end, L["target clear times and medals for each dungeon, with your guild's best (/ag medals <dungeon>)"])

---------------------------------------------------------------------------
-- The speed timer
---------------------------------------------------------------------------
local pill, ticker

local function Text()
    local RH = Engine.RunHistory
    local r = RH and RH.run
    if not r then return nil end
    local secs = ((GetTime and GetTime()) or 0) - (r.started or 0)
    local par = SC:Par(r.instanceId)
    if not par then return nil end
    local m, target = SC.NextTarget(secs, par)
    local goal = m and (L["%s by %s"]):format(MedalText(m), Format(target)) or L["no medal"]
    return ("%s  %s  |  %s"):format(r.name or "", Format(secs), goal)
end
SC.Text = Text

function SC:Refresh()
    local on = Engine:GetSetting("speedTimer") == true
    local text = on and Text()
    if not text then
        if pill then pill:Hide() end
        if ticker then ticker:Cancel(); ticker = nil end
        return
    end
    if not pill then
        pill = CreateFrame("Frame", "AetherGuideSpeedTimer", UIParent)
        pill:SetSize(280, 24)
        pill:SetPoint("TOP", UIParent, "TOP", 0, -80)
        pill:SetMovable(true); pill:EnableMouse(true); pill:RegisterForDrag("LeftButton")
        pill:SetScript("OnDragStart", pill.StartMoving)
        pill:SetScript("OnDragStop", pill.StopMovingOrSizing)
        if Engine.RoundGlass then Engine.RoundGlass(pill, "pill") end
        pill.text = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        pill.text:SetPoint("CENTER")
    end
    pill.text:SetText(text)
    pill:Show()
    if not ticker and C_Timer and C_Timer.NewTicker then
        ticker = C_Timer.NewTicker(1, Engine:Guard("speedTimer", function() SC:Refresh() end))
    end
end

local events = AetherGuide:EventFrame("SpeedChallenge")
AetherGuide.SafeRegister(events, "PLAYER_ENTERING_WORLD")
events:SetScript("OnEvent", Engine:Guard("speedTimer", function()
    if C_Timer and C_Timer.After then
        C_Timer.After(1, Engine:Guard("speedTimer", function() DD:Extras(Engine:GetSetting("speedTimer") == true and Engine.RunHistory and Engine.RunHistory.run ~= nil); SC:Refresh() end))
    end
end))
