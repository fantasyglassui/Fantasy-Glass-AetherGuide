-- AetherGuide/Storybook.lua
-- 8.3 Aether Lore and Storytelling: personal adventure storybook (8210), on
-- the chronicle (Chronicle.lua). Where the biography (/ag chronicle bio)
-- has a chapter for each ten levels, the storybook follows you from place to
-- place: a chapter each time your adventure moves to another zone, opening
-- with when and at what level you arrived, then what happened there (levels,
-- stories finished, dungeons, close calls, finds, your own words), and a
-- line on how it ends so far. Short stops of one moment join the chapter
-- before them. It only tells what you already chose to keep.
--   /ag chronicle book [page]    a few chapters at a time, oldest first
--   /ag chronicle book copy      the whole book as text to keep
-- Nothing is saved here.
local ADDON_NAME, NS = ...
local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local CR = E.Chronicle
if not CR then return end

local SB = {}
E.Storybook = SB

SB.PAGE = 4          -- chapters a page
SB.MIN = 2           -- moments a chapter needs to stand alone

local function P(v) return E.Plain(v) end
local function DateOf(t) return E.Dates and E.Dates:Date(t, true) or tostring(t) end
local function ZoneOf(map)
    local DJ = E.Discovery
    local z = DJ and DJ.ZoneOf and DJ.ZoneOf(map) or map
    return DJ and DJ.ZoneName(z) or nil
end

-- The place of each entry: its own map's zone, or for a "first time in"
-- entry the zone it names. Pure but for zoneOf.
local function PlaceOf(e, zoneOf)
    local name = e.map and zoneOf(e.map) or nil
    if not name and e.k == "zone" then name = e.text:match("^.- in (.+)$") end
    return name
end

-- Chapters: { { place, list, back, also = { places } } } in the order you
-- lived them. Pure but for zoneOf.
function SB.Chapters(entries, zoneOf)
    local chapters, cur = {}, nil
    for _, e in ipairs(entries) do
        local place = PlaceOf(e, zoneOf)
        if place and (not cur or cur.place ~= place) then
            cur = { place = place, list = {}, also = {} }
            chapters[#chapters + 1] = cur
        elseif not cur then
            cur = { place = nil, list = {}, also = {} }
            chapters[#chapters + 1] = cur
        end
        cur.list[#cur.list + 1] = e
    end
    -- A stop of one moment joins the chapter before it.
    local out = {}
    for _, c in ipairs(chapters) do
        local prev = out[#out]
        if prev and #c.list < SB.MIN then
            for _, e in ipairs(c.list) do prev.list[#prev.list + 1] = e end
            if c.place and c.place ~= prev.place then
                local seen = false
                for _, a in ipairs(prev.also) do if a == c.place then seen = true end end
                if not seen then prev.also[#prev.also + 1] = c.place end
            end
        elseif prev and prev.place == c.place then
            for _, e in ipairs(c.list) do prev.list[#prev.list + 1] = e end
        else
            out[#out + 1] = c
        end
    end
    local been = {}
    for _, c in ipairs(out) do
        if c.place then
            c.back = been[c.place] == true
            been[c.place] = true
        end
    end
    return out
end

-- The book's lines: a title, then for each chapter a heading, how it opens
-- and what happened. facts = { name, level, race, class }. Pure but for
-- zoneOf and dates.
function SB.Book(entries, facts, zoneOf)
    facts = facts or {}
    local out = {}
    if #entries == 0 then return out, {} end
    CR.WithLevels(entries, facts.startLevel)
    local who = facts.name or (L["a %s %s"]):format(tostring(facts.race or ""), tostring(facts.class or ""))
    out[#out + 1] = { head = true, text = (L["The adventures of %s"]):format(who) }
    local chapters = SB.Chapters(entries, zoneOf)
    for n, c in ipairs(chapters) do
        local first = c.list[1]
        local lvl
        for _, e in ipairs(c.list) do if tonumber(e.lvl) then lvl = e.lvl; break end end
        local title
        if c.place then
            title = c.back and (L["Chapter %d: back in %s"]):format(n, c.place) or (L["Chapter %d: %s"]):format(n, c.place)
        else
            title = (L["Chapter %d: the road"]):format(n)
        end
        out[#out + 1] = { head = true, chapter = n, text = title }
        local opening
        if c.place and lvl then
            opening = (c.back and L["You came back on %s, at level %d."] or L["You arrived on %s, at level %d."]):format(DateOf(first.at), lvl)
        else
            opening = (L["It begins on %s."]):format(DateOf(first.at))
        end
        if #c.also > 0 then opening = opening .. " " .. (L["On the way: %s."]):format(table.concat(c.also, ", ")) end
        out[#out + 1] = { chapter = n, text = opening }
        for _, l in ipairs(CR.ChapterLines(c.list)) do out[#out + 1] = { chapter = n, text = l } end
    end
    out[#out + 1] = { text = (L["To be continued, at level %d."]):format(facts.level or 1) }
    return out, chapters
end

function SB:Lines()
    local entries = CR:Gather()
    return SB.Book(entries, CR:Facts(), ZoneOf)
end

-- One page of chapters (the title on every page). Pure.
function SB.Page(lines, page, size)
    size = size or SB.PAGE
    local last = 0
    for _, l in ipairs(lines) do if l.chapter and l.chapter > last then last = l.chapter end end
    local pages = math.max(1, math.ceil(last / size))
    page = math.max(1, math.min(pages, tonumber(page) or 1))
    local lo, hi = (page - 1) * size + 1, page * size
    local out = { lines[1] }
    for i = 2, #lines do
        local l = lines[i]
        if (l.chapter and l.chapter >= lo and l.chapter <= hi) or (not l.chapter and page == pages) then out[#out + 1] = l end
    end
    return out, page, pages
end

function SB:Show(arg)
    local word = tostring(arg or ""):lower():match("^%s*(%S*)")
    local lines = self:Lines()
    if #lines == 0 then
        E:Print(L["Your storybook is empty so far. /ag chronicle on keeps the big moments; your other journals add theirs."])
        return
    end
    if word == "copy" and E.OpenCopyText then
        local text = {}
        for _, l in ipairs(lines) do text[#text + 1] = l.head and ("" .. l.text) or ("  " .. l.text) end
        E.OpenCopyText(L["Your storybook"], CR.PlainText(text))
        return
    end
    local rows, page, pages = SB.Page(lines, tonumber(word))
    E:Print((L["%s (page %d of %d):"]):format(rows[1].text, page, pages))
    for i = 2, #rows do
        local l = rows[i]
        AetherGuide.Out((l.head and "  " or "    ") .. (l.head and E:ThemeText("|cffffd966") .. l.text .. "|r" or l.text))
    end
    if page < pages then AetherGuide.Out("  " .. (L["/ag chronicle book %d for the next chapters; book copy for all of it."]):format(page + 1)) end
end

-- /ag chronicle book (Chronicle.lua owns the word).
local function Wrap(prev)
    return function(rest)
        local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
        word = (word or ""):lower()
        if word == "book" or word == "storybook" then return SB:Show(arg) end
        return prev(rest)
    end
end
CR.Command = Wrap(CR.Command)
local cmd = E.slashCommands and E.slashCommands.chronicle
if cmd and cmd.fn then cmd.fn = Wrap(cmd.fn) end
