-- AetherGuide/GuildRace.lua
-- Guild race board (roadmap #239): /ag grace shows guildmates' race times
-- in game: their level, the time AetherGuide has counted on that character
-- and their splits (time to level 10, 20, 30...), next to yours. Times come
-- from each player's split timer (Splits.lua), so they only count time
-- played with AetherGuide on; a "*" marks a character whose count started
-- part-way. Each AetherGuide sends its times to the guild on level up and
-- when someone opens the board; nothing leaves the game.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Social = Engine.Social
if not Social then return end

local Race = {}
Engine.GuildRace = Race

Race.MARKS = { 10, 20, 30, 40, 50, 60 }
Race.SEND_GAP, Race.ASK_GAP = 60, 30

Engine:RegisterSetting({
    key = "guildRace", section = "party",
    label = "Guild race board",
    tooltip = "Share your level and split times with guildmates who use AetherGuide, and compare with theirs in /ag grace. Stays inside the game.",
    default = true,
})

local function On() return Engine:GetSetting("guildRace") and true or false end
local function Now() return (time and time()) or os.time() end
local function Clock() return (GetTime and GetTime()) or os.time() end
local D = Social.Duration

---------------------------------------------------------------------------
-- Pure parts (tested)
---------------------------------------------------------------------------
-- Seconds per level -> { total, marks = { [10] = seconds to reach 10, ... } }.
function Race.Times(levels, level)
    local total, marks, run = 0, {}, 0
    for lv = 1, 60 do
        run = run + (tonumber(levels and levels[lv]) or 0)
        for _, m in ipairs(Race.MARKS) do if lv + 1 == m and level >= m then marks[m] = run end end
    end
    for _, s in pairs(levels or {}) do total = total + (tonumber(s) or 0) end
    return { total = total, marks = marks }
end

function Race.Encode(r)
    local parts = {}
    for _, m in ipairs(Race.MARKS) do if r.marks[m] then parts[#parts + 1] = ("%d:%d"):format(m, math.floor(r.marks[m])) end end
    return Social.Join({ "1", r.level or 0, math.floor(r.total or 0), r.partial and 1 or 0, table.concat(parts, ";") })
end

function Race.Decode(text)
    local f = Social.Split(text)
    if f[1] ~= "1" then return nil end
    local r = { level = tonumber(f[2]) or 0, total = tonumber(f[3]) or 0, partial = f[4] == "1", marks = {} }
    for m, s in (f[5] or ""):gmatch("(%d+):(%d+)") do r.marks[tonumber(m)] = tonumber(s) end
    return r
end

-- Highest level first; at the same level, the least time first.
function Race.Sort(list)
    table.sort(list, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        if a.total ~= b.total then return a.total < b.total end
        return a.name < b.name
    end)
    return list
end

function Race.Line(r, mine)
    local marks = {}
    for _, m in ipairs(Race.MARKS) do
        local s = r.marks[m]
        if s then
            local text = ("%d %s"):format(m, D(s))
            if mine and mine ~= r and mine.marks[m] then
                local diff = s - mine.marks[m]
                text = text .. (diff >= 0 and (" (+%s)"):format(D(diff)) or (" (-%s)"):format(D(-diff)))
            end
            marks[#marks + 1] = text
        end
    end
    local head = (L["%s, level %d, %s counted%s"]):format(r.name, r.level, D(r.total), r.partial and "*" or "")
    if #marks == 0 then return head end
    return head .. "  |  " .. table.concat(marks, ", ")
end

---------------------------------------------------------------------------
-- In the game
---------------------------------------------------------------------------
function Race:Mine()
    local S = Engine.Splits
    if S and S.Tick then pcall(S.Tick, S) end
    local d = S and S.Data and S.Data()
    local level = (UnitLevel and UnitLevel("player")) or 1
    local r = Race.Times(d and d.levels or {}, level)
    r.level, r.name = level, Social:Me() or "?"
    r.partial = d and d.partial and next(d.partial) ~= nil or false
    return r
end

local lastSent, lastAsked = -1000, -1000
function Race:Send(force)
    if not On() or not Social:InGuild() then return false end
    if not force and Clock() - lastSent < self.SEND_GAP then return false end
    lastSent = Clock()
    return Social:Send("GT", Social.Split(Race.Encode(self:Mine())), "GUILD", "guildRace")
end

function Race:Ask()
    if not On() or not Social:InGuild() or Clock() - lastAsked < self.ASK_GAP then return false end
    lastAsked = Clock()
    Social:Send("GTQ", { "1" })
    self:Send()
    return true
end

function Race:Items()
    local mine = self:Mine()
    local list = { mine }
    for name, e in pairs(Social:Store("race")) do
        local r = type(e) == "table" and Race.Decode(e.text or "")
        if r and name ~= mine.name and (e.at or 0) > Now() - 60 * 86400 then r.name = name; list[#list + 1] = r end
    end
    local items = {}
    for i, r in ipairs(Race.Sort(list)) do
        local text = ("%d. %s"):format(i, Race.Line(r, mine))
        if r == mine then text = AetherGuide:ThemeText("|cffffd966") .. text .. "|r" end
        items[#items + 1] = { text = text }
    end
    if #list == 1 then items[#items + 1] = { text = L["No guildmates' times yet. They show up as they answer."] } end
    return items
end

Social:Register("GT", function(f, sender)
    if not On() then return end
    local text = Social.Join(f)
    if not Race.Decode(text) then return end
    Social:Store("race")[sender] = { text = text, at = Now() }
    Social:Refresh("GuildRace", Race:Items())
end)
Social:Register("GTQ", function()
    if On() then Social.After(1 + (math.random and math.random() * 8 or 0), function() Race:Send() end) end
end)

local events = AetherGuide:EventFrame("GuildRace")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
events:SetScript("OnEvent", Engine:Guard("guildRace", function()
    Social.After(3, function() Race:Send(true) end)
end))

Engine:RegisterSlash("grace", function()
    if not Social:InGuild() then return Social.Say(L["You're not in a guild."]) end
    if not On() then return Social.Say(L["the guild race board is off. Turn on \"Guild race board\" in the settings."]) end
    Race:Ask()
    Social:ShowList("GuildRace", L["Guild race: times and splits (+ behind you, - ahead of you)"], Race:Items())
end, "your guildmates' race times and splits next to yours")
