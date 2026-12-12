-- AetherGuide/ScreenshotJournal.lua
-- Screenshot journal (6.0 #6078): a journal of your screenshots, tied to
-- where and when you took them. With the setting on, each screenshot you
-- take (your Print Screen key, or the level-up screenshots from
-- Reminders.lua) adds an entry: the date and time, the zone and spot, your
-- guide and step, and your level. The game can't show pictures here, so
-- each entry gives the time in the form the screenshot's file name uses
-- (month, day, year, then hours, minutes, seconds) to find it in the game's
-- Screenshots folder.
--   /ag screenshots [page]            the entries, newest first
--   /ag screenshots note [n] <text>   a caption for entry n (or the newest)
--   /ag screenshots find <words>      entries with those words
--   /ag screenshots go <n>            point the arrow at where entry n was taken
--   /ag screenshots del <n>           remove entry n
--   /ag screenshots clear             remove every entry
-- The dashboard's home has a Screenshot journal panel with the latest.
-- Kept per character, up to 300 entries (the oldest goes first).
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local SJ = {}
E.ScreenshotJournal = SJ

SJ.MAX = 300
SJ.PAGE = 10
SJ.CHIPS = 6
SJ.LEVEL_GAP = 5   -- seconds: a screenshot this soon after a level up is that level's
SJ.ICON = "Interface\\Icons\\INV_Misc_Spyglass_02"

E:RegisterSetting({
    key = "screenshotJournal", section = "other", default = false,
    label = L["Screenshot journal"],
    tooltip = L["Each screenshot you take adds a journal entry: when, where, your step and your level, and the time its file is named by. /ag screenshots lists them; /ag screenshots clear removes them all."],
})

local function Now() return (time and time()) or os.time() end
local function P(v) return E.Plain(v) end
local function Date(fmt, t)
    local d = date or (os and os.date)
    return d and d(fmt, t) or ""
end

---------------------------------------------------------------------------
-- Storage
---------------------------------------------------------------------------
function SJ.List()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.screenshotLog) ~= "table" then AetherGuideCharDB.screenshotLog = {} end
    return AetherGuideCharDB.screenshotLog
end

-- Add an entry, dropping the oldest past SJ.MAX. Pure on the list.
function SJ.Add(list, entry)
    list[#list + 1] = entry
    while #list > SJ.MAX do table.remove(list, 1) end
    return entry
end

-- The entry numbered n (1 = newest) and its place in the list. Pure.
function SJ.At(list, n)
    n = tonumber(n)
    if not n or n < 1 or n > #list then return nil end
    local i = #list - n + 1
    return list[i], i
end

-- The file time ("121026_143012"): what the screenshot's file name has. Pure.
function SJ.FileTime(t) return Date("%m%d%y_%H%M%S", t) end

-- Where, as one line. Pure.
function SJ.Where(e)
    local place = e.sub and e.zone and e.sub ~= e.zone and (e.sub .. ", " .. e.zone) or e.zone or e.sub or "?"
    if e.x and e.y then place = ("%s (%.1f, %.1f)"):format(place, e.x * 100, e.y * 100) end
    return place
end

-- The entry's lines, for chat and the tooltip. Pure.
function SJ.Lines(e)
    local lines = {}
    lines[#lines + 1] = (L["Taken %s (file time %s)."]):format(Date("%Y-%m-%d %H:%M:%S", e.t), SJ.FileTime(e.t))
    lines[#lines + 1] = (L["Where: %s"]):format(SJ.Where(e))
    if e.title and e.idx then
        lines[#lines + 1] = (L["Step: %s, step %d: %s"]):format(e.title, e.idx, tostring(e.what or ""))
    end
    if e.level then
        lines[#lines + 1] = e.levelUp and (L["Level %d (you had just reached it)"]):format(e.level) or (L["Level %d"]):format(e.level)
    end
    if e.caption then lines[#lines + 1] = (L["Caption: %s"]):format(e.caption) end
    return lines
end

-- One short line: "12-10 14:30 Goldshire: caption". Pure.
function SJ.Short(e)
    local text = ("%s %s"):format(Date("%m-%d %H:%M", e.t), tostring(e.sub or e.zone or "?"))
    if e.caption then text = text .. ": " .. e.caption end
    return text
end

-- Entries with every word, newest first: { { n, entry } }. Pure.
function SJ.Find(list, query)
    local words = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    local out = {}
    for n = 1, #list do
        local e = list[#list - n + 1]
        local hay = table.concat(SJ.Lines(e), " "):lower()
        local all = true
        for _, w in ipairs(words) do if not hay:find(w, 1, true) then all = false; break end end
        if all then out[#out + 1] = { n = n, entry = e } end
    end
    return out
end

---------------------------------------------------------------------------
-- Taking a screenshot
---------------------------------------------------------------------------
SJ.levelAt = nil

function SJ:Record(now)
    now = now or Now()
    local e = { t = now }
    local MP = E.MyPins
    local map, x, y
    if MP and MP.Here then map, x, y = MP:Here() end
    if map then
        e.map, e.x, e.y = map, x, y
        local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
        e.zone = type(info) == "table" and P(info.name) or nil
    end
    local zone = GetRealZoneText and P(GetRealZoneText())
    if not e.zone and type(zone) == "string" and zone ~= "" then e.zone = zone end
    local sub = GetSubZoneText and P(GetSubZoneText())
    if type(sub) == "string" and sub ~= "" then e.sub = sub end
    local step, idx, guide = E:GetActiveStep()
    if guide and idx then
        e.guide, e.idx, e.title = guide.id, idx, guide.title or guide.id
        local ok, what = pcall(function() return step and E.DescribeStep and E:DescribeStep(step) end)
        if ok and type(what) == "string" then e.what = what:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):sub(1, 100) end
    end
    e.level = UnitLevel and P(UnitLevel("player")) or nil
    if SJ.levelAt and now - SJ.levelAt <= SJ.LEVEL_GAP then e.levelUp = true end
    return SJ.Add(SJ.List(), e)
end

E:OnGameEvent("SCREENSHOT_SUCCEEDED", "ScreenshotJournal", function()
    if E:GetSetting("screenshotJournal") ~= true then return end
    SJ:Record()
end)
E:OnGameEvent("PLAYER_LEVEL_UP", "ScreenshotJournal", function() SJ.levelAt = Now() end)

---------------------------------------------------------------------------
-- /ag screenshots
---------------------------------------------------------------------------
local function Show(n, e)
    E:Print(("%d. %s"):format(n, SJ.Short(e)))
    for _, l in ipairs(SJ.Lines(e)) do AetherGuide.Out("    " .. l) end
end

local function PointAt(e)
    local MP = E.MyPins
    if e.map and e.x and MP and MP:PointAt(e.map, e.x, e.y, SJ.Short(e)) then
        E:Print((L["The arrow points at where you took it: %s."]):format(SJ.Where(e)))
        return true
    end
    E:Print(L["That entry has no spot."])
    return false
end

E:RegisterSlash("screenshots", function(rest)
    rest = tostring(rest or "")
    local word, more = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local list = SJ.List()
    if word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.screenshotLog = nil end
        E:Print(L["Your screenshot journal is empty now."])
        return
    end
    if word == "note" then
        local n, text = more:match("^(%d+)%s+(.+)$")
        if not n then n, text = 1, more end
        local e = SJ.At(list, n)
        if not e then E:Print(L["Which entry? /ag screenshots lists them with their numbers."]); return end
        text = tostring(text or ""):gsub("|", "/"):match("^%s*(.-)%s*$")
        e.caption = text ~= "" and text:sub(1, 120) or nil
        E:Print(e.caption and (L["Caption saved: %s"]):format(e.caption) or L["Caption removed."])
        return
    end
    if word == "go" or word == "del" then
        local e, i = SJ.At(list, more)
        if not e then E:Print(L["Which entry? /ag screenshots lists them with their numbers."]); return end
        if word == "go" then PointAt(e); return end
        table.remove(list, i)
        E:Print((L["Entry removed: %s"]):format(SJ.Short(e)))
        return
    end
    if word == "find" then
        local hits = SJ.Find(list, more)
        if #hits == 0 then E:Print(L["No entry has those words."]); return end
        for i = 1, math.min(#hits, SJ.PAGE) do Show(hits[i].n, hits[i].entry) end
        return
    end
    if #list == 0 then
        E:Print(E:GetSetting("screenshotJournal") == true and L["No screenshots yet. Take one with your screenshot key (Print Screen)."]
            or L["The screenshot journal is off. Turn it on in the settings, under Other."])
        return
    end
    local page = math.max(1, tonumber(word) or 1)
    local pages = math.ceil(#list / SJ.PAGE)
    page = math.min(page, pages)
    E:Print((L["Your screenshot journal, page %d of %d (newest first):"]):format(page, pages))
    for n = (page - 1) * SJ.PAGE + 1, math.min(#list, page * SJ.PAGE) do
        local e = SJ.At(list, n)
        AetherGuide.Out(("  %d. %s"):format(n, SJ.Short(e)))
    end
    AetherGuide.Out("  " .. L["Screenshots are in the game's Screenshots folder; the file time is in each entry (/ag screenshots find <words>, go <n>, note <n> <text>)."])
end, L["your screenshots: when and where you took them, and the time their file is named by"])

---------------------------------------------------------------------------
-- The dashboard's panel
---------------------------------------------------------------------------
function SJ.Items()
    local list = SJ.List()
    local out = {}
    for n = 1, math.min(SJ.CHIPS, #list) do
        local e = SJ.At(list, n)
        out[#out + 1] = {
            text = Date("%m-%d %H:%M", e.t) .. " " .. tostring(e.sub or e.zone or ""), icon = SJ.ICON,
            tip = function()
                local lines = SJ.Lines(e)
                lines[#lines + 1] = L["Click: show it in chat. Right-click: point the arrow there."]
                return e.caption or SJ.Where(e), lines
            end,
            click = function() Show(n, e) end,
            rightClick = function() PointAt(e) end,
        }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "screenshots", order = 64, head = L["Screenshot journal"], items = SJ.Items })
end
