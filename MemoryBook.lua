-- AetherGuide/MemoryBook.lua
-- 7.0 Aether Living World: adventure memory book (7073). The places,
-- encounters and moments you want to keep, each with your own words.
-- Nothing is added unless you add it:
--   /ag memories                     your memories, newest first
--   /ag memories add <text>          this spot, with your words
--   /ag memories encounter [text]    who you're fighting or targeting (or the
--                                    close call you just had, or the newest
--                                    rare in your discovery journal), here
--   /ag memories shot [n] [text]     keep screenshot journal entry n (newest: 1)
--   /ag memories note <n>            keep notebook note n (/ag notebook)
--   /ag memories journal [n]         keep discovery journal entry n (newest: 1)
--   /ag memories text <n> <text>     write (or change) your words on memory n
--   /ag memories search <words>      memories with those words
--   /ag memories go <n>              point the arrow at memory n
--   /ag memories del <n> / clear
-- A memory is a copy, so it stays when the journal it came from drops old
-- entries. Walking past a memory's spot reminds you once a session, and a
-- step near one shows it under the step. Kept per character in
-- AetherGuideCharDB.memoryBook, newest MB.KEEP.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local MB = {}
E.MemoryBook = MB

MB.KEEP = 100
MB.TEXT = 160
MB.PAGE = 10
MB.NEAR = 50     -- yards: a memory this close to you or the step counts
MB.CHIPS = 6
MB.ICON = "Interface\\Icons\\INV_Misc_Book_09"

local function Now() return (time and time()) or os.time() end
local function P(v) return E.Plain(v) end

MB.KIND_NAMES = { place = L["Place"], encounter = L["Encounter"], shot = L["Screenshot"], note = L["Note"], find = L["Find"] }

function MB.List()
    if type(AetherGuideCharDB) ~= "table" then return {} end
    if type(AetherGuideCharDB.memoryBook) ~= "table" then AetherGuideCharDB.memoryBook = {} end
    return AetherGuideCharDB.memoryBook
end
local function Peek() return type(AetherGuideCharDB) == "table" and type(AetherGuideCharDB.memoryBook) == "table" and AetherGuideCharDB.memoryBook or {} end

function MB.Clean(text)
    if text == nil then return nil end
    text = tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "/"):gsub("[%c]", " ")
    text = text:match("^%s*(.-)%s*$")
    if text == "" then return nil end
    return text:sub(1, MB.TEXT)
end

-- Add a memory, dropping the oldest past MB.KEEP. Pure on the list.
function MB.Add(list, m)
    if type(m) ~= "table" or not m.text then return nil end
    list[#list + 1] = m
    while #list > MB.KEEP do table.remove(list, 1) end
    return m
end

-- Memory n (1 = newest) and its place in the list. Pure.
function MB.At(list, n)
    n = tonumber(n)
    if not n or n < 1 or n > #list then return nil end
    return list[#list - n + 1], #list - n + 1
end

-- Where, as one line. Pure.
function MB.Where(m)
    local place = m.zone or "?"
    if m.x and m.y then place = ("%s (%.1f, %.1f)"):format(place, m.x * 100, m.y * 100) end
    return place
end

function MB.Line(n, m)
    local text = ("[%s] %s - %s"):format(MB.KIND_NAMES[m.kind] or tostring(m.kind), tostring(m.text), MB.Where(m))
    if m.words then text = text .. ": \"" .. m.words .. "\"" end
    if m.at and E.Dates then text = text .. " (" .. E.Dates:Date(m.at, true) .. ")" end
    return n and (("%d. "):format(n) .. text) or text
end

-- Memories with every word. Pure: { { n, m } }.
function MB.Find(list, query)
    local words = {}
    for w in tostring(query or ""):lower():gmatch("%S+") do words[#words + 1] = w end
    local out = {}
    for n = 1, #list do
        local m = list[#list - n + 1]
        local hay = (tostring(m.text) .. " " .. tostring(m.words or "") .. " " .. tostring(m.zone or "")):lower()
        local ok = true
        for _, w in ipairs(words) do if not hay:find(w, 1, true) then ok = false; break end end
        if ok then out[#out + 1] = { n = n, m = m } end
    end
    return out
end

local function ZoneName(map)
    local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    local n = type(info) == "table" and P(info.name) or nil
    return type(n) == "string" and n ~= "" and n or nil
end

-- Where you stand now: map, x, y (0-1), zone name, level.
function MB.Here()
    local MP = E.MyPins
    local map, x, y
    if MP and MP.Here then map, x, y = MP:Here() end
    local zone = ZoneName(map) or (GetRealZoneText and P(GetRealZoneText())) or nil
    local sub = GetSubZoneText and P(GetSubZoneText())
    if type(sub) == "string" and sub ~= "" and sub ~= zone then zone = zone and (sub .. ", " .. zone) or sub end
    return { map = map, x = x, y = y, zone = zone, lvl = tonumber(P(UnitLevel and UnitLevel("player"))), at = Now() }
end

local function Keep(kind, text, fields, words)
    local m = { kind = kind, text = MB.Clean(text), words = MB.Clean(words) }
    if not m.text then return nil end
    for k, v in pairs(fields or {}) do if m[k] == nil then m[k] = v end end
    m.at = m.at or Now()
    return MB.Add(MB.List(), m)
end
MB.Keep = Keep

-- Who: your target, or the close call you just had, or the newest rare.
function MB:Encounter()
    if UnitExists and P(UnitExists("target")) and not P(UnitIsPlayer and UnitIsPlayer("target")) then
        local name = P(UnitName("target"))
        local level = tonumber(P(UnitLevel and UnitLevel("target")))
        local class = UnitClassification and P(UnitClassification("target"))
        if type(name) == "string" and name ~= "" then
            local bits = {}
            if level and level > 0 then bits[#bits + 1] = (L["level %d"]):format(level) end
            if class == "elite" or class == "rareelite" or class == "worldboss" then bits[#bits + 1] = L["elite"] end
            if class == "rare" or class == "rareelite" then bits[#bits + 1] = L["rare"] end
            return #bits > 0 and ("%s (%s)"):format(name, table.concat(bits, ", ")) or name, MB.Here()
        end
    end
    local SH = E.SurvivalHistory
    local last = SH and SH.last
    if type(last) == "table" and Now() - (last.at or 0) < 1800 then
        return SH.Text(last), { map = last.map, x = last.x and last.x / 100, y = last.y and last.y / 100, zone = last.zone, lvl = last.lvl, at = last.at }
    end
    local log = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.discoveryLog
    if type(log) == "table" then
        for i = #log, 1, -1 do
            local d = log[i]
            if d.kind == "rare" then
                return d.name, { map = d.map, x = d.x and d.x / 100, y = d.y and d.y / 100,
                    zone = E.Discovery and E.Discovery.ZoneName(d.map), lvl = d.level, at = d.killedAt or d.at }
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Near a memory
---------------------------------------------------------------------------
local worlds = setmetatable({}, { __mode = "k" })
function MB:Near(cont, wx, wy)
    local out = {}
    if not (cont and wx and wy) then return out end
    local T = E.Travel
    for _, m in ipairs(Peek()) do
        if m.map and m.x and m.y then
            if worlds[m] == nil then worlds[m] = (T and T.ToWorld and T.ToWorld(m.map, m.x, m.y)) or false end
            local w = worlds[m]
            if w and w.cont == cont and math.sqrt((w.x - wx) ^ 2 + (w.y - wy) ^ 2) <= MB.NEAR then out[#out + 1] = m end
        end
    end
    return out
end

E:RegisterNoteLine("memoryBook", function(step)
    if type(step) ~= "table" or #Peek() == 0 then return nil end
    local near = MB:Near(E:GetStepWorldPos(step))
    if #near == 0 then return nil end
    local m = near[#near]
    return E:ThemeText("|cffd9b3ff") .. L["A memory here:"] .. "|r " .. tostring(m.words or m.text)
end, 4)

MB.said = {}
E:RegisterNavigationTask("memoryBook", 5, function() return #Peek() > 0 end, function()
    local c, x, y = E:GetPlayerWorldPos()
    for _, m in ipairs(MB:Near(c, x, y)) do
        if not MB.said[m] then
            MB.said[m] = true
            E:Print((L["You remember this place: %s"]):format(tostring(m.words or m.text)))
        end
    end
end)

---------------------------------------------------------------------------
-- /ag memories
---------------------------------------------------------------------------
local function Redraw()
    local step, idx, guide = E:GetActiveStep()
    if guide then E:FireEvent("STEP_CHANGED", guide, step, idx) end
end

local function Saved(m)
    if not m then E:Print(L["Nothing to keep."]); return end
    E:Print((L["Kept in your memory book: %s"]):format(MB.Line(nil, m)))
    Redraw()
end

function MB.Command(rest)
    rest = tostring(rest or "")
    local word, arg = rest:match("^%s*(%S*)%s*(.-)%s*$")
    word = (word or ""):lower()
    local list = MB.List()
    if word == "add" then
        if not MB.Clean(arg) then E:Print(L["Try: /ag memories add the view from the top of the falls."]); return end
        local here = MB.Here()
        return Saved(Keep("place", arg, here))
    elseif word == "encounter" then
        local who, where = MB:Encounter()
        if not who then E:Print(L["Target someone first, or keep it right after a close call."]); return end
        return Saved(Keep("encounter", who, where, arg))
    elseif word == "shot" then
        local SJ = E.ScreenshotJournal
        local n, words = arg:match("^(%d+)%s*(.-)$")
        if not n then n, words = 1, arg end
        local e = SJ and SJ.At(SJ.List(), n)
        if not e then E:Print(L["No screenshot journal entry with that number (/ag screenshots)."]); return end
        local what = e.caption or ((L["Screenshot in %s"]):format(tostring(e.sub or e.zone or "?")))
        return Saved(Keep("shot", what, { map = e.map, x = e.x, y = e.y, zone = e.sub or e.zone, lvl = e.level, at = e.t,
            file = SJ.FileTime and SJ.FileTime(e.t) or nil }, words))
    elseif word == "note" then
        local NB = E.Notebook
        local r = NB and NB:All()[tonumber(arg) or 0]
        if not r then E:Print(L["No notebook note with that number (/ag notebook)."]); return end
        local p = r.place or {}
        return Saved(Keep("note", r.text, { map = p.map, x = p.x, y = p.y, zone = p.zone or r.where, at = r.t ~= 0 and r.t or nil }))
    elseif word == "journal" then
        local log = type(AetherGuideCharDB) == "table" and AetherGuideCharDB.discoveryLog or {}
        local n = tonumber(arg:match("^(%d+)")) or 1
        local d = log[#log - n + 1]
        if not d then E:Print(L["No discovery journal entry with that number (/ag journal)."]); return end
        return Saved(Keep("find", d.name, { map = d.map, x = d.x and d.x / 100, y = d.y and d.y / 100,
            zone = E.Discovery and E.Discovery.ZoneName(d.map), lvl = d.level, at = d.at }, arg:match("^%d+%s+(.+)$")))
    elseif word == "text" then
        local n, words = arg:match("^(%d+)%s*(.-)$")
        local m = n and MB.At(list, n)
        if not m then E:Print(L["Which memory? /ag memories lists them with their numbers."]); return end
        m.words = MB.Clean(words)
        E:Print(m.words and (L["Your words saved: %s"]):format(m.words) or L["Your words removed."])
        return
    elseif word == "search" or word == "find" then
        local hits = MB.Find(list, arg)
        if #hits == 0 then E:Print(L["No memory has those words."]); return end
        for i = 1, math.min(#hits, MB.PAGE) do AetherGuide.Out("  " .. MB.Line(hits[i].n, hits[i].m)) end
        return
    elseif word == "go" or word == "del" then
        local m, i = MB.At(list, arg)
        if not m then E:Print(L["Which memory? /ag memories lists them with their numbers."]); return end
        if word == "del" then
            table.remove(list, i)
            E:Print((L["Memory removed: %s"]):format(m.text))
            Redraw()
            return
        end
        local MP = E.MyPins
        if m.map and m.x and MP and MP:PointAt(m.map, m.x, m.y, m.text) then
            E:Print((L["The arrow points at: %s."]):format(MB.Where(m)))
        else
            E:Print(L["That memory has no spot."])
        end
        return
    elseif word == "clear" then
        if type(AetherGuideCharDB) == "table" then AetherGuideCharDB.memoryBook = nil end
        E:Print(L["Your memory book is empty now."])
        Redraw()
        return
    elseif word ~= "" and not tonumber(word) then
        E:Print(L["Try: /ag memories add, encounter, shot, note, journal, text, search, go, del or clear."])
        return
    end
    if #list == 0 then
        E:Print(L["Your memory book is empty. /ag memories add <your words> keeps the spot you stand on."])
        return
    end
    local pages = math.ceil(#list / MB.PAGE)
    local page = math.max(1, math.min(pages, tonumber(word) or 1))
    E:Print((L["Your memory book, page %d of %d (newest first):"]):format(page, pages))
    for n = (page - 1) * MB.PAGE + 1, math.min(#list, page * MB.PAGE) do AetherGuide.Out("  " .. MB.Line(n, (MB.At(list, n)))) end
    AetherGuide.Out("  " .. L["/ag memories go <n> points the arrow there; /ag chronicle shows them with the rest of your journey."])
end

E:RegisterSlash("memories", MB.Command, L["your memory book: favorite places, encounters, screenshots and notes, in your words"])

E:RegisterSettingAction({ id = "memoryBookClear", section = "other", label = L["Clear the memory book"],
    tooltip = L["Removes every memory this character kept with /ag memories."],
    button = L["Clear"],
    shown = function() return #Peek() > 0 end,
    run = function() MB.Command("clear") end })

---------------------------------------------------------------------------
-- The dashboard's home and search
---------------------------------------------------------------------------
function MB.Items()
    local list = Peek()
    local out = {}
    for n = 1, math.min(MB.CHIPS, #list) do
        local m = MB.At(list, n)
        local short = E.DashboardText and E.DashboardText.Short and E.DashboardText.Short(m.words or m.text, 28) or (m.words or m.text)
        out[#out + 1] = { text = short, icon = MB.ICON,
            tip = function() return tostring(m.text), { MB.Line(nil, m), L["Click: point the arrow here."] } end,
            click = function() MB.Command("go " .. n) end }
    end
    return out
end

local D = E.Dashboard
if D and D.AddHomeSection then
    D:AddHomeSection({ id = "memories", order = 80, head = L["Your memory book"], items = MB.Items })
end

if E.RegisterKnowledgeProvider then
    E:RegisterKnowledgeProvider("memory", {
        search = function(query, limit)
            local out = {}
            for _, h in ipairs(MB.Find(Peek(), query)) do
                if #out >= (limit or 10) then break end
                out[#out + 1] = { id = h.n, title = tostring(h.m.text), detail = MB.Where(h.m), command = "/ag memories go " .. h.n, score = 0.5 }
            end
            return out
        end,
        inspect = function(n) local m = MB.At(Peek(), n); return m and { MB.Line(n, m) } or nil end,
    })
end
