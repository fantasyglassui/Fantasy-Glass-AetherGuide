-- AetherGuide/Social.lua
-- Shared parts for the guild features (4.0): the guild board, leveling
-- events, raid sign-ups, shared routes, the race board and step tips.
--   * Messages go through Comms (the add-on message channel, inside the game
--     only). Each feature registers its own message kinds; fields are joined
--     with "^", and text players type is cleaned before it's sent or shown.
--   * Officers: the guild master and the rank under them (rank 0 and 1 in
--     the guild roster). /ag gboard ranks <n> lets a guild count more ranks;
--     everyone in the guild should use the same number.
--   * What we hear is kept per guild in AetherGuideDB.guildData.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })

local Social = {}
Engine.Social = Social

Social.OFFICER_RANKS = 2

local function P(v) return AetherGuide.Plain(v) end
function Social.Say(text) AetherGuide.Out(AetherGuide:ThemeText("|cff66d9ffAetherGuide:|r ") .. text) end

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------
-- Text a player typed, safe to send and show: no escape codes, no field
-- separators, no line breaks, trimmed and cut to max characters.
function Social.Clean(text, max)
    text = tostring(text or "")
    text = text:gsub("[%c|%^]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    if max and #text > max then text = text:sub(1, max) end
    return text
end

function Social.Join(fields)
    local out = {}
    for i = 1, #fields do
        local v = fields[i]
        if v == nil then v = "" end
        out[i] = tostring(v):gsub("%^", " ")
    end
    return table.concat(out, "^")
end

function Social.Split(payload)
    local out = {}
    for field in (tostring(payload or "") .. "^"):gmatch("([^%^]*)%^") do out[#out + 1] = field end
    return out
end

-- Seconds as "1h 05m" or "12m".
function Social.Duration(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local h, m = math.floor(seconds / 3600), math.floor(seconds / 60) % 60
    if h > 0 then return ("%dh %02dm"):format(h, m) end
    return ("%dm"):format(m)
end

---------------------------------------------------------------------------
-- The guild
---------------------------------------------------------------------------
function Social:InGuild() return IsInGuild and P(IsInGuild()) and true or false end

function Social:GuildName()
    if not self:InGuild() or not GetGuildInfo then return nil end
    local name = P(GetGuildInfo("player"))
    return type(name) == "string" and name ~= "" and name or nil
end

-- Saved data for this guild: Social:Store("board") -> table.
function Social:Store(name)
    if not AetherGuideDB then return {} end
    local guild = self:GuildName()
    if not guild then return {} end
    local realm = GetRealmName and P(GetRealmName()) or "?"
    AetherGuideDB.guildData = AetherGuideDB.guildData or {}
    local key = tostring(realm) .. ":" .. guild
    AetherGuideDB.guildData[key] = AetherGuideDB.guildData[key] or {}
    local g = AetherGuideDB.guildData[key]
    g[name] = g[name] or {}
    return g[name]
end

function Social:Me() return UnitName and P(UnitName("player")) or nil end

-- The roster: { [name] = { rank, level, class, online, zone } }, read from the
-- game (kept for a few seconds: big guilds have long rosters).
local rosterCache, rosterAt = nil, -100
function Social:ForgetRoster() rosterCache = nil end
function Social:Roster()
    local now = GetTime and GetTime() or 0
    if rosterCache and now - rosterAt < 5 then return rosterCache end
    local out = {}
    rosterCache, rosterAt = out, now
    if not (GetNumGuildMembers and GetGuildRosterInfo) then return out end
    local n = P(GetNumGuildMembers()) or 0
    local short = Engine.Comms and Engine.Comms.ShortName or function(s) return s end
    for i = 1, n do
        local name, _, rankIndex, level, _, zone, _, _, online, _, class = GetGuildRosterInfo(i)
        name = P(name)
        if type(name) == "string" then
            out[short(name)] = { rank = P(rankIndex), level = P(level), class = P(class), online = P(online) and true or false, zone = P(zone) }
        end
    end
    return out
end

function Social:OfficerRanks()
    local n = AetherGuideDB and tonumber(AetherGuideDB.guildOfficerRanks)
    return n and math.max(1, math.min(10, math.floor(n))) or self.OFFICER_RANKS
end

-- Is this guild member (or you, with no name) an officer?
function Social:IsOfficer(name)
    if not self:InGuild() then return false end
    name = name or self:Me()
    if name == self:Me() and IsGuildLeader and P(IsGuildLeader()) then return true end
    local m = self:Roster()[name]
    return m ~= nil and type(m.rank) == "number" and m.rank < self:OfficerRanks()
end

function Social:InMyGuild(name) return self:Roster()[name] ~= nil end

-- Ask the game for a fresh roster (it answers with GUILD_ROSTER_UPDATE).
function Social:RequestRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then pcall(GuildRoster) end
end

---------------------------------------------------------------------------
-- Messages
---------------------------------------------------------------------------
function Social:Send(kind, fields, channel, replaceKey)
    local C = Engine.Comms
    if not C then return false end
    channel = channel or "GUILD"
    if channel == "GUILD" and not self:InGuild() then return false end
    return C:Send(kind, Social.Join(fields), channel, nil, replaceKey)
end

-- fn(fields, sender, channel). channels: which channels to listen on
-- (default the guild only).
function Social:Register(kind, fn, channels)
    local C = Engine.Comms
    if not C then return end
    channels = channels or { GUILD = true }
    C:Register(kind, function(payload, sender, channel)
        if not channels[channel] then return end
        fn(Social.Split(payload), sender, channel)
    end)
end

function Social.After(seconds, fn)
    if C_Timer and C_Timer.After then C_Timer.After(seconds, Engine:Guard("social", fn)) else fn() end
end

-- Answer a request from the guild (or group) at most once per `gap` seconds
-- for each key, after a short random wait, however many ask: everyone who
-- hears a request answers it, so one answer has to cover them all.
-- Returns true when an answer was scheduled.
Social.ANSWER_GAP = 60
local answerPending, answerAt = {}, {}
function Social.Answer(key, fn, gap, now)
    key = tostring(key)
    now = now or (GetTime and GetTime()) or os.time()
    if answerPending[key] then return false end
    if answerAt[key] and now - answerAt[key] < (gap or Social.ANSWER_GAP) then return false end
    answerPending[key], answerAt[key] = true, now
    Social.After(1 + (math.random and math.random() * 6 or 0), function()
        answerPending[key] = nil
        fn()
    end)
    return true
end

---------------------------------------------------------------------------
-- A list window for the boards (Panels.lua), or chat when there's none.
---------------------------------------------------------------------------
local windows = {}
function Social:ShowList(key, title, items)
    local Pn = Engine.Panels
    if not (Pn and Engine.ApplyGlassStyle and UIParent) then
        Social.Say(title)
        for _, item in ipairs(items) do AetherGuide.Out("  " .. (item.text or "")) end
        return nil
    end
    local w = windows[key]
    if not w then
        w = Pn:Create({ name = "AetherGuide" .. key .. "Panel", key = key, title = title, width = 560, height = 340 })
        w.list = Pn:List(w, 16, 18)
        w.list:SetPoint("TOPLEFT", 6, -30)
        w.list:SetPoint("RIGHT", -6, 0)
        w.list:SetHeight(16 * 18)
        windows[key] = w
    end
    if w.title then w.title:SetText(Engine:ColorText("accent", title)) end
    w.list:SetItems(items)
    w:Show()
    return w
end

function Social:Refresh(key, items)
    local w = windows[key]
    if w and w:IsShown() then w.list:SetItems(items) end
end
