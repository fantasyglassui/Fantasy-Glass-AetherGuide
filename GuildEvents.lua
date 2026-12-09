-- AetherGuide/GuildEvents.lua
-- Guild leveling events (roadmap #150): rules, checkpoints and a scoreboard
-- for guild leveling nights and races, inside the game.
--   Officers:  /ag gevent start <level> <hours> <name>   e.g. start 20 3 Friday dash
--              /ag gevent rules <text>     /ag gevent checkpoints 10,15,20
--              /ag gevent stop
--   Everyone:  /ag gevent         the event, its rules and the scoreboard
--              /ag gevent join    take part; each checkpoint level you reach
--                                 is sent to the guild with the time
--                                 (only levels gained after you join count)
-- Events are only taken from officers (Social.lua). Times use the realm's
-- clock, so everyone's are the same. Nothing leaves the game.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Social = Engine.Social
if not Social then return end

local Ev = {}
Engine.GuildEvents = Ev

Ev.MAX_HOURS = 72

Engine:RegisterSetting({
    key = "guildEvents", section = "party",
    label = "Guild leveling events",
    tooltip = "Take part in leveling events your guild's officers start: rules, checkpoints and a scoreboard in /ag gevent. Stays inside the game.",
    default = true,
})

local function On() return Engine:GetSetting("guildEvents") and true or false end
local function ServerNow() return (GetServerTime and GetServerTime()) or (time and time()) or os.time() end
local Say = Social.Say

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------
-- "10, 15,20" -> { 10, 15, 20 } (sorted, 2-60, no repeats), all below or at target.
function Ev.ParseCheckpoints(text, target)
    local seen, out = {}, {}
    for n in tostring(text or ""):gmatch("%d+") do
        n = tonumber(n)
        if n >= 2 and n <= 60 and (not target or n <= target) and not seen[n] then seen[n] = true; out[#out + 1] = n end
    end
    table.sort(out)
    return out
end

-- Every 5 levels up to the target, and the target itself.
function Ev.DefaultCheckpoints(target)
    local out = {}
    for n = 5, target - 1, 5 do out[#out + 1] = n end
    out[#out + 1] = target
    return out
end

function Ev.Encode(e)
    return Social.Join({ "1", e.id, Social.Clean(e.name, 30), e.from, e.to, e.target, table.concat(e.checkpoints, ","),
        Social.Clean(e.rules, 100), Social.Clean(e.by, 24) })
end

function Ev.Decode(f)
    if f[1] ~= "1" then return nil end
    local e = { id = f[2], name = f[3], from = tonumber(f[4]), to = tonumber(f[5]), target = tonumber(f[6]),
        rules = f[8] ~= "" and f[8] or nil, by = f[9] }
    if not (e.id and e.id:match("^%w+$") and e.from and e.to and e.target and e.to > e.from) then return nil end
    e.checkpoints = Ev.ParseCheckpoints(f[7], e.target)
    return e
end

-- Scoreboard order: furthest checkpoint first, then whoever got there first.
-- players = { [name] = { level, at = { [checkpoint] = time } } }
function Ev.Score(e, players)
    local rows = {}
    for name, p in pairs(players or {}) do
        local best, when = 0, nil
        for _, c in ipairs(e.checkpoints) do
            if p.at and p.at[c] then best, when = c, p.at[c] end
        end
        rows[#rows + 1] = { name = name, best = best, when = when, level = p.level or 0, done = best >= e.target }
    end
    table.sort(rows, function(a, b)
        if a.best ~= b.best then return a.best > b.best end
        if (a.when or math.huge) ~= (b.when or math.huge) then return (a.when or math.huge) < (b.when or math.huge) end
        if a.level ~= b.level then return a.level > b.level end
        return a.name < b.name
    end)
    return rows
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function Ev:Data() return Social:Store("event") end
function Ev:Current()
    local d = self:Data()
    return d.event, d
end
function Ev:Live(e)
    e = e or self:Current()
    local now = ServerNow()
    return e ~= nil and now >= e.from and now < e.to
end

-- An event arrived (or we started one).
function Ev:Take(e)
    local d = self:Data()
    if d.event and d.event.id ~= e.id then d.players, d.joined = {}, nil end
    d.event = e
    d.players = d.players or {}
    Social:Refresh("GuildEvent", self:Items())
end

function Ev:SendEvent()
    local e = self:Current()
    if e then Social:Send("GE", Social.Split(Ev.Encode(e)), "GUILD", "guildEvent") end
end

-- Our checkpoints so far, sent to the guild.
function Ev:SendProgress()
    local e, d = self:Current()
    if not (e and d.joined == e.id) then return end
    local me = d.players[Social:Me() or "?"] or {}
    local parts = {}
    for _, c in ipairs(e.checkpoints) do if me.at and me.at[c] then parts[#parts + 1] = c .. ":" .. me.at[c] end end
    Social:Send("GEC", { "1", e.id, me.level or 0, table.concat(parts, ";") }, "GUILD", "guildEventProgress")
end

function Ev:Record(name, level, at)
    local e, d = self:Current()
    if not e then return end
    local p = d.players[name] or { at = {} }
    d.players[name] = p
    p.level = math.max(p.level or 0, level or 0)
    for c, t in pairs(at or {}) do
        if not p.at[c] or t < p.at[c] then p.at[c] = t end
    end
    Social:Refresh("GuildEvent", self:Items())
end

function Ev:OnLevel(level)
    local e, d = self:Current()
    if not (e and d.joined == e.id and self:Live(e)) then return end
    local at = {}
    -- Only levels gained during the event count.
    for _, c in ipairs(e.checkpoints) do if level >= c and c > (d.startLevel or 0) then at[c] = ServerNow() end end
    local me = Social:Me() or "?"
    local had = d.players[me] and d.players[me].at or {}
    local new
    for c in pairs(at) do if not had[c] then new = c end end
    self:Record(me, level, at)
    self:SendProgress()
    if new then
        Say(new >= e.target and (L["%s: you reached the finish, level %d!"]):format(e.name, e.target)
            or (L["%s: checkpoint, level %d."]):format(e.name, new))
    end
end

function Ev:Items()
    local e, d = self:Current()
    if not e then return { { text = L["No guild event yet. Officers start one with /ag gevent start <level> <hours> <name>."] } } end
    local now = ServerNow()
    local state
    if now < e.from then state = L["not started"]
    elseif now >= e.to then state = L["finished"]
    else state = (L["%s left"]):format(Social.Duration(e.to - now)) end
    local items = {
        { text = AetherGuide:ThemeText("|cffffd966") .. (L["%s: race to level %d (%s), started by %s"]):format(e.name, e.target, state, e.by or "?") .. "|r" },
        { text = (L["Checkpoints: %s"]):format(table.concat(e.checkpoints, ", ")) },
    }
    if e.rules then items[#items + 1] = { text = (L["Rules: %s"]):format(e.rules) } end
    if d.joined ~= e.id then items[#items + 1] = { text = L["You haven't joined. Type /ag gevent join."] } end
    for i, r in ipairs(Ev.Score(e, d.players)) do
        local text = (L["%d. %s, level %d"]):format(i, r.name, r.level)
        if r.best > 0 then
            text = text .. "  |  " .. (L["checkpoint %d after %s"]):format(r.best, Social.Duration((r.when or e.from) - e.from))
        end
        if r.done then text = AetherGuide:ThemeText("|cff66ff99") .. text .. "|r" end
        items[#items + 1] = { text = text }
    end
    return items
end

Social:Register("GE", function(f, sender)
    if not On() or not Social:IsOfficer(sender) then return end
    local e = Ev.Decode(f)
    if not e then return end
    local cur = Ev:Current()
    if cur and cur.id == e.id and cur.to == e.to and cur.rules == e.rules and #cur.checkpoints == #e.checkpoints then return end
    local fresh = not cur or cur.id ~= e.id
    Ev:Take(e)
    if fresh and Ev:Live(e) then
        Say((L["%s started a guild event: %s, race to level %d. /ag gevent join to take part."]):format(sender, e.name, e.target))
    end
end)
Social:Register("GEC", function(f, sender)
    local e = Ev:Current()
    if not (On() and e and f[1] == "1" and f[2] == e.id) then return end
    local at = {}
    for c, t in (f[4] or ""):gmatch("(%d+):(%d+)") do
        c, t = tonumber(c), tonumber(t)
        if t >= e.from and t <= e.to + 60 then at[c] = t end
    end
    Ev:Record(sender, tonumber(f[3]) or 0, at)
end)
Social:Register("GEQ", function()
    if not On() then return end
    Social.After(1 + (math.random and math.random() * 6 or 0), function()
        if Social:IsOfficer() then Ev:SendEvent() end
        Ev:SendProgress()
    end)
end)

local events = CreateFrame("Frame")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
events:SetScript("OnEvent", Engine:Guard("guildEvents", function(_, _, level)
    if On() then Ev:OnLevel(tonumber(level) or (UnitLevel and UnitLevel("player")) or 0) end
end))
Engine:RegisterCallback("ENGINE_READY", function()
    Social.After(25, function() if On() and Social:InGuild() then Social:Send("GEQ", { "1" }) end end)
end)

local function Officer()
    if Social:IsOfficer() then return true end
    Say(L["only guild officers can do that."])
    return false
end

Engine:RegisterSlash("gevent", function(rest)
    rest = rest or ""
    local cmd, args = rest:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if not Social:InGuild() then return Say(L["You're not in a guild."]) end
    if not On() then return Say(L["guild events are off. Turn on \"Guild leveling events\" in the settings."]) end
    local e, d = Ev:Current()
    if cmd == "start" then
        if not Officer() then return end
        local target, hours, name = args:match("^(%d+)%s+(%d+%.?%d*)%s*(.*)$")
        target, hours = tonumber(target), tonumber(hours)
        if not target or target < 2 or target > 60 or not hours or hours <= 0 or hours > Ev.MAX_HOURS then
            return Say(L["type /ag gevent start <level 2-60> <hours> <name>, e.g. /ag gevent start 20 3 Friday dash"])
        end
        local now = ServerNow()
        local ev = { id = ("%x"):format(now), name = Social.Clean(name ~= "" and name or L["Guild race"], 30), from = now,
            to = now + math.floor(hours * 3600), target = target, checkpoints = Ev.DefaultCheckpoints(target), by = Social:Me() }
        Ev:Take(ev)
        Ev:SendEvent()
        return Say((L["guild event started: %s. Guildmates with AetherGuide are asked to join."]):format(ev.name))
    elseif cmd == "rules" or cmd == "checkpoints" or cmd == "stop" then
        if not e then return Say(L["there's no guild event."]) end
        if not Officer() then return end
        if cmd == "rules" then e.rules = Social.Clean(args, 100) ~= "" and Social.Clean(args, 100) or nil
        elseif cmd == "checkpoints" then
            local list = Ev.ParseCheckpoints(args, e.target)
            if #list == 0 then return Say(L["type the checkpoint levels, e.g. /ag gevent checkpoints 10,15,20"]) end
            if list[#list] ~= e.target then list[#list + 1] = e.target end
            e.checkpoints = list
        else e.to = ServerNow(); if e.to <= e.from then e.from = e.to - 1 end end
        Ev:SendEvent()
        Social:Refresh("GuildEvent", Ev:Items())
        return Say(L["guild event updated."])
    elseif cmd == "join" then
        if not e or not Ev:Live(e) then return Say(L["there's no guild event running."]) end
        local level = (UnitLevel and UnitLevel("player")) or 1
        if d.joined ~= e.id then d.joined, d.startLevel = e.id, level end
        Ev:Record(Social:Me() or "?", level, {})
        Ev:SendProgress()
        return Say((L["you joined %s. Good luck!"]):format(e.name))
    end
    Social:Send("GEQ", { "1" })
    Social:ShowList("GuildEvent", L["Guild leveling event"], Ev:Items())
end, "guild leveling events: rules, checkpoints and a scoreboard (/ag gevent join to take part)")
