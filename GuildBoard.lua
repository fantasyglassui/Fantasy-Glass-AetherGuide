-- AetherGuide/GuildBoard.lua
-- Guild progress board (roadmap #197): /ag gboard shows the whole guild in
-- one window: level and class from the guild roster for everyone, and for
-- guildmates who use AetherGuide also their guide and how far along it they
-- are, their professions and their raid attunements (with the Endgame pack).
-- Each AetherGuide sends its own short card to the guild when you log in,
-- level up or someone opens the board; nothing leaves the game.
local ADDON_NAME, NS = ...

local Engine = AetherGuide
if not Engine then return end
local L = Engine.L or setmetatable({}, { __index = function(_, k) return k end })
local Social = Engine.Social
if not Social then return end

local Board = {}
Engine.GuildBoard = Board

Board.SEND_GAP = 60     -- seconds between our own cards
Board.ASK_GAP = 30      -- seconds between asking the guild
Board.KEEP_DAYS = 30    -- cards older than this are dropped

Engine:RegisterSetting({
    key = "guildBoard", section = "party",
    label = "Guild progress board",
    tooltip = "Share your level, guide, professions and attunements with guildmates who use AetherGuide, and see theirs with /ag gboard. Stays inside the game.",
    default = true,
})

local function On() return Engine:GetSetting("guildBoard") and true or false end
local function Now() return (time and time()) or os.time() end
local function Clock() return (GetTime and GetTime()) or os.time() end

---------------------------------------------------------------------------
-- Cards (pure, tested)
---------------------------------------------------------------------------
local function Part(s) return Social.Clean(s, 40):gsub("[;:]", " ") end

Board.MAX = 240 -- one add-on message

-- c = { level, class, guide, pct, professions = { {name, rank} }, attunements = { [title] = bool } }
-- Only finished attunements are sent. Anything that doesn't fit in one
-- message is left off, attunements first.
function Board.Encode(c)
    local profs, att = {}, {}
    for _, p in ipairs(c.professions or {}) do profs[#profs + 1] = Part(p.name) .. ":" .. (tonumber(p.rank) or 0) end
    for t, done in pairs(c.attunements or {}) do if done then att[#att + 1] = Part((tostring(t):gsub(" attunement$", ""))) .. ":1" end end
    table.sort(att)
    local guide = Social.Clean(c.guide, 60)
    local function build()
        return Social.Join({ "1", tonumber(c.level) or 0, Social.Clean(c.class, 12), guide,
            tonumber(c.pct) or "", table.concat(profs, ";"), table.concat(att, ";") })
    end
    local text = build()
    while #text > Board.MAX and #att > 0 do table.remove(att); text = build() end
    while #text > Board.MAX and #profs > 0 do table.remove(profs); text = build() end
    if #text > Board.MAX then guide = ""; text = build() end
    return text
end

function Board.Decode(text)
    local f = Social.Split(text)
    if f[1] ~= "1" then return nil end
    local c = { level = tonumber(f[2]) or 0, class = f[3] ~= "" and f[3] or nil, guide = f[4] ~= "" and f[4] or nil,
        pct = tonumber(f[5]), professions = {}, attunements = {} }
    for name, rank in (f[6] or ""):gmatch("([^;:]+):(%d+)") do c.professions[#c.professions + 1] = { name = name, rank = tonumber(rank) } end
    for title, done in (f[7] or ""):gmatch("([^;:]+):([01])") do c.attunements[title] = done == "1" end
    return c
end

-- The board's rows: roster members, with AetherGuide cards where we have
-- them. Highest level first, online before offline. Pure on its inputs.
function Board.Rows(roster, cards)
    local rows = {}
    for name, m in pairs(roster) do
        rows[#rows + 1] = { name = name, level = m.level or 0, class = m.class, online = m.online, card = cards[name] }
    end
    for name, c in pairs(cards) do
        if not roster[name] and next(roster) == nil then
            rows[#rows + 1] = { name = name, level = c.level or 0, class = c.class, card = c }
        end
    end
    table.sort(rows, function(a, b)
        if a.level ~= b.level then return a.level > b.level end
        if (a.online and 1 or 0) ~= (b.online and 1 or 0) then return a.online and true or false end
        return a.name < b.name
    end)
    return rows
end

function Board.Line(row)
    local c = row.card
    local level = (c and c.level and c.level > (row.level or 0)) and c.level or row.level
    local head = ("%s  %d %s"):format(row.name, level or 0, row.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[row.class] or row.class) or "")
    if not row.online and row.online ~= nil then head = AetherGuide:ThemeText("|cff99aabb") .. head .. "|r" end
    if not c then return head .. AetherGuide:ThemeText("  |cff667788") .. L["(no AetherGuide)"] .. "|r" end
    local parts = { head }
    if c.guide then parts[#parts + 1] = c.pct and ("%s %d%%"):format(c.guide, c.pct) or c.guide end
    local profs = {}
    for _, p in ipairs(c.professions or {}) do profs[#profs + 1] = ("%s %d"):format(L[p.name] or p.name, p.rank or 0) end
    if #profs > 0 then parts[#parts + 1] = table.concat(profs, ", ") end
    local done = {}
    for title, ok in pairs(c.attunements or {}) do if ok then done[#done + 1] = (tostring(title):gsub(" attunement$", "")) end end
    table.sort(done)
    if #done > 0 then parts[#parts + 1] = AetherGuide:ThemeText("|cff66ff99") .. table.concat(done, ", ") .. "|r" end
    return table.concat(parts, "  |  ")
end

---------------------------------------------------------------------------
-- Our card, sending and hearing
---------------------------------------------------------------------------
function Board:MyCard()
    local Pk = Engine.Packs
    local c = Pk and Pk.SaveCharacter and select(2, pcall(Pk.SaveCharacter, Pk)) or nil
    if type(c) ~= "table" then c = {} end
    local _, class = UnitClass and UnitClass("player")
    local pct
    if c.steps and c.steps > 0 and c.step then pct = math.floor((c.done and c.steps or (c.step - 1)) * 100 / c.steps) end
    return { level = c.level or (UnitLevel and UnitLevel("player")) or 0, class = c.class or class, guide = c.guideTitle,
        pct = pct, professions = c.professions, attunements = c.attunements }
end

local lastSent, lastAsked = -1000, -1000
function Board:SendCard(force)
    if not On() or not Social:InGuild() or not Engine.Comms then return false end
    if not force and Clock() - lastSent < self.SEND_GAP then return false end
    lastSent = Clock()
    return Engine.Comms:Send("GB", Board.Encode(self:MyCard()), "GUILD", nil, "guildBoard")
end

function Board:Ask()
    if not On() or not Social:InGuild() then return false end
    if Clock() - lastAsked < self.ASK_GAP then return false end
    lastAsked = Clock()
    Social:Send("GBQ", { "1" })
    self:SendCard()
    return true
end

function Board:Cards()
    local store = Social:Store("board")
    local out, cutoff = {}, Now() - self.KEEP_DAYS * 86400
    for name, entry in pairs(store) do
        if type(entry) == "table" and (entry.at or 0) >= cutoff then
            local c = Board.Decode(entry.text or "")
            if c then out[name] = c end
        else
            store[name] = nil
        end
    end
    local me = Social:Me()
    if me then out[me] = self:MyCard() end
    return out
end

function Board:Items()
    local items = {}
    for _, row in ipairs(Board.Rows(Social:Roster(), self:Cards())) do items[#items + 1] = { text = Board.Line(row) } end
    if #items == 0 then items[1] = { text = L["Nobody here yet. Guildmates with AetherGuide show up as they answer."] } end
    return items
end

if Engine.Comms then
    Engine.Comms:Register("GB", function(text, sender, channel)
        if channel ~= "GUILD" or not On() or not Board.Decode(text) then return end
        Social:Store("board")[sender] = { text = text, at = Now() }
        Social:Refresh("GuildBoard", Board:Items())
    end)
end
Social:Register("GBQ", function()
    if not On() then return end
    -- Answer after a moment, so a whole guild doesn't answer at once.
    Social.After(1 + (math.random and math.random() * 8 or 0), function() Board:SendCard() end)
end)

Engine:RegisterCallback("ENGINE_READY", function()
    Social.After(20, function() Board:SendCard() end)
end)

local events = AetherGuide:EventFrame("GuildBoard")
AetherGuide.SafeRegister(events, "PLAYER_LEVEL_UP")
AetherGuide.SafeRegister(events, "GUILD_ROSTER_UPDATE")
events:SetScript("OnEvent", Engine:Guard("guildBoard", function(_, event)
    if event == "PLAYER_LEVEL_UP" then
        Social.After(2, function() Board:SendCard(true) end)
    else
        Social:ForgetRoster()
        Social:Refresh("GuildBoard", Board:Items())
    end
end))

Engine:RegisterSlash("gboard", function(rest)
    local n = (rest or ""):match("^%s*ranks%s+(%d+)")
    if n then
        AetherGuideDB.guildOfficerRanks = math.max(1, math.min(10, tonumber(n)))
        return Social.Say((L["guild officers are now the top %d ranks. Everyone in the guild should use the same number."]):format(AetherGuideDB.guildOfficerRanks))
    end
    if not Social:InGuild() then return Social.Say(L["You're not in a guild."]) end
    if not On() then return Social.Say(L["the guild board is off. Turn on \"Guild progress board\" in the settings."]) end
    Social:RequestRoster()
    Board:Ask()
    Social:ShowList("GuildBoard", L["Guild progress"], Board:Items())
end, "your guild's levels, guides, professions and attunements (/ag gboard ranks <n>: how many top ranks are officers)")
