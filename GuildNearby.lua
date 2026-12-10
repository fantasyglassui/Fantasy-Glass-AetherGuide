-- AetherGuide/GuildNearby.lua
-- Who's nearby on the route (4.5): a line under the step counts the
-- guildmates online right now who follow the same guide as you, and names
-- the ones in your zone, so you can team up. It reads what the guild board
-- already shares (each guildmate's guide, sent when they log in or level up)
-- and the guild roster (who's online, and where); nothing new is sent.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Social, Board = Engine.Social, Engine.GuildBoard
if not (Social and Board) then return end

local GN = {}
Engine.GuildNearby = GN

GN.MAX_AGE = 2 * 86400 -- board cards older than this don't count
GN.NAMES = 3           -- names shown at most

Engine:RegisterSetting({
    key = "guildNearby", section = "party",
    label = "Guildmates on your route",
    tooltip = "Under the step, count the guildmates online who follow the same guide as you, and name the ones in your zone. Uses what the guild board already shares.",
    default = true,
})

-- Pure: who's online on the same guide, and who of them is in our zone.
-- roster = { [name] = { online, zone } }, cards = { [name] = { guide, at } }.
function GN.Count(roster, cards, guideTitle, zone, me, now, maxAge)
    local on, here = {}, {}
    if not guideTitle or guideTitle == "" then return on, here end
    for name, c in pairs(cards) do
        local m = roster[name]
        if name ~= me and m and m.online and c.guide == guideTitle and (not now or not c.at or now - c.at <= (maxAge or GN.MAX_AGE)) then
            on[#on + 1] = name
            if zone and m.zone == zone then here[#here + 1] = name end
        end
    end
    table.sort(on)
    table.sort(here)
    return on, here
end

-- Pure: the note line, or nil.
function GN.Line(on, here)
    if #on == 0 then return nil end
    local text
    if #on == 1 then text = L["1 guildmate online on this route"]
    else text = (L["%d guildmates online on this route"]):format(#on) end
    if #here > 0 then
        local names = {}
        for i = 1, math.min(#here, GN.NAMES) do names[i] = here[i] end
        local list = table.concat(names, ", ")
        if #here > GN.NAMES then list = list .. ", ..." end
        text = text .. ", " .. (L["in your zone: %s"]):format(list)
    end
    if text:sub(-3) ~= "..." then text = text .. "." end
    return AetherGuide:ThemeText("|cff8899aa") .. text .. "|r"
end

local function Cards()
    local out = {}
    for name, entry in pairs(Social:Store("board")) do
        if type(entry) == "table" then
            local c = Board.Decode(entry.text or "")
            if c then out[name] = { guide = c.guide, at = entry.at } end
        end
    end
    return out
end

local cache, cacheAt, cacheKey = nil, -100, nil
function GN:Forget() cache = nil end
function GN:Current()
    if Engine:GetSetting("guildNearby") == false or Engine:GetSetting("guildBoard") == false then return nil end
    if not Social:InGuild() then return nil end
    local guide = Engine:GetActiveGuide()
    if not guide then return nil end
    local title = Social.Clean(guide.title, 60)
    local zone = GetRealZoneText and Engine.Plain(GetRealZoneText()) or nil
    local clock = (GetTime and GetTime()) or 0
    local key = tostring(title) .. "|" .. tostring(zone)
    if cache and cacheKey == key and clock - cacheAt < 10 then return cache.line end
    local on, here = GN.Count(Social:Roster(), Cards(), title, zone, Social:Me(), (time and time()) or os.time())
    cache, cacheAt, cacheKey = { line = GN.Line(on, here) }, clock, key
    return cache.line
end

Engine:RegisterNoteLine("guildNearby", function() return GN:Current() end, 82)
