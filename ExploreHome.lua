-- AetherGuide/ExploreHome.lua
-- 6.0 exploration and discovery in the dashboard and the side panel.
--  * Dashboard: an "Exploring" row on the home (a panel you can hide or move
--    under Dashboard panels): your zone's mastery, the trip you're on or a
--    treasure expedition, the atlas, the rares here, your journal, the zone's
--    story and a running adventure challenge. Each chip's tip says more; a
--    click runs its /ag command.
--  * Side panel: an "Exploring" set when you're on a trip, or on an
--    exploration, treasure or story guide; the traveling set gets a Scenic
--    way button.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })

local XH = {}
E.ExploreHome = XH

local function Run(word, rest)
    local c = E.slashCommands and E.slashCommands[word]
    if not c then return end
    local ok, err = pcall(c.fn, rest or "", word)
    if not ok then E:ReportError("/ag " .. word, err) end
end

local function DJ() return E.Discovery end
local function ZoneName(map) return (DJ() and DJ().ZoneName(map)) or "" end
local function NpcDataIn() return E.ReferenceWorld and E.ReferenceWorld.npcs ~= nil end

---------------------------------------------------------------------------
-- The dashboard row
---------------------------------------------------------------------------
-- The chips: { text, tip = function() return title, lines end, click }.
function XH.Items()
    local out = {}
    local D = DJ()
    if not D then return out end
    local map = D:CurrentZone()
    local zone = map and ZoneName(map)
    local function Chip(text, word, rest, title, lines)
        out[#out + 1] = { text = text, click = function() Run(word, rest) end,
            tip = function()
                local l = {}
                for _, t in ipairs(lines or {}) do l[#l + 1] = { text = t } end
                l[#l + 1] = { text = "/ag " .. word .. (rest and rest ~= "" and (" " .. rest) or ""), color = "muted" }
                return title, l
            end }
    end

    -- Zone mastery (only with the rare data in: never loads it by itself).
    local MA = E.Mastery
    if MA and map and NpcDataIn() then
        local ok, m = pcall(MA.Zone, MA, map)
        if ok and m then
            local lines = {}
            for _, key in ipairs({ "quests", "explore", "rares" }) do
                local p = m.parts[key]
                if p then lines[#lines + 1] = ("%s: %d/%d"):format(MA.PART_LABEL[key], p.done, p.total) end
            end
            Chip((L["%s %d%%"]):format(zone, math.floor(m.share * 100 + 0.5)), "mastery", nil,
                (L["Zone mastery: %s"]):format(m.rank), lines)
        end
    end

    -- The trip you're on, or a treasure expedition.
    local Trip = E.Trip
    local stop, i, n, t = Trip and Trip:Current()
    if stop then
        Chip((L["Trip: stop %d of %d"]):format(i, n), "trip", nil, t.title or L["Trip"],
            { stop.label or "", L["/ag trip next skips a stop, /ag trip stop ends it."] })
    elseif E.Expeditions then
        Chip(L["Treasure trip"], "expedition", nil, L["Treasure expeditions"],
            { L["The zones worth a trip for chests, rares and secrets near your level."] })
    end

    -- The atlas (the last one asked; asking again is cheap but not free).
    local AT = E.Atlas
    if AT then
        local ok, rows = pcall(AT.Zones, AT)
        local s = ok and type(rows) == "table" and #rows > 0 and AT.Summary(rows) or nil
        if s and s.reported > 0 then
            local lines = { (L["%d of %d areas, %d zones done."]):format(s.explored, s.reported, s.done) }
            local here = map and AT:Zone(map)
            if here then lines[#lines + 1] = (L["Here: %s."]):format(AT.ZoneLine(here)) end
            Chip((L["Explored %d%%"]):format(AT.Pct(s.explored, s.reported)), "atlas", nil, L["Exploration atlas"], lines)
        end
    end

    -- The rares of your zone.
    local R = E.Rares
    if R and R.InZone and map and NpcDataIn() then
        local list = R:InZone(map)
        if #list > 0 then
            local killed = 0
            for _, id in ipairs(list) do if R:Killed(id) then killed = killed + 1 end end
            Chip((L["%d rares here"]):format(#list), "rares", "zone", L["Rare encounters"],
                { (L["%d of %d killed in %s."]):format(killed, #list, zone or "") })
        end
    end

    -- Your discovery journal.
    local counts, total = DJ().Counts(D:Log())
    if D.On() or total > 0 then
        Chip((L["Journal: %d"]):format(total), "journal", nil, L["Discovery journal"],
            { (L["%d areas, %d rares, %d chests, %d secrets."]):format(counts.area, counts.rare, counts.treasure, counts.secret),
              D.On() and L["New finds are written down as you play."] or L["Off: /ag journal on starts it again."] })
    end

    -- The zone's story.
    local P = E.Places
    if E.Lore and map and P and P.notes[map] then
        Chip(L["Story here"], "lore", nil, (L["The story of %s"]):format(zone or ""), { P.notes[map] })
    end

    -- A running adventure challenge.
    local Ch = E.Challenges
    local active = Ch and Ch.Active and Ch:Active() or {}
    if #active > 0 then
        local a = active[1].a
        Chip(L["Challenge"], "challenges", nil, L["Adventure challenges"], { Ch.AdventureText(a, ZoneName(a.map)) })
    end
    return out
end

local Dash = E.Dashboard
if Dash and Dash.AddHomeSection then
    Dash:AddHomeSection({ id = "explore", order = 56, head = L["Exploring"], items = XH.Items })
end

---------------------------------------------------------------------------
-- The side panel
---------------------------------------------------------------------------
XH.PACKS = { explorer = true, treasure = true }

local SP = E.SidePanel
if SP and SP.Context and SP.Rows and SP.Facts then
    SP.TITLES.exploring = L["Exploring"]

    local baseFacts = SP.Facts
    function SP:Facts()
        local facts, step = baseFacts(self)
        facts.onTrip = E.Trip and E.Trip:Current() ~= nil or false
        local _, _, guide = E:GetActiveStep()
        facts.guidePack = guide and guide.pack or nil
        return facts, step
    end

    -- On a trip, or on an exploration or treasure guide: exploring (a
    -- dungeon, the profession window and a flight still come first).
    local baseContext = SP.Context
    function SP.Context(facts)
        local c = baseContext(facts)
        facts = facts or {}
        if (c == "questing" or c == "traveling") and not facts.onTaxi
            and (facts.onTrip or XH.PACKS[facts.guidePack or ""]) then
            return "exploring"
        end
        return c
    end

    local baseRows = SP.Rows
    function SP.Rows(context, info)
        if context ~= "exploring" then
            local rows = baseRows(context, info)
            if context == "traveling" and E.slashCommands and E.slashCommands.scenic then
                rows[#rows + 1] = { word = "scenic", label = L["Scenic way"] }
            end
            return rows
        end
        info = info or {}
        local rows = {}
        local function Line(text) if text and text ~= "" then rows[#rows + 1] = { text = text } end end
        Line(info.tripLine)
        Line(info.zoneLine)
        if info.tripLine then rows[#rows + 1] = { word = "trip", label = L["Trip stops"] } end
        rows[#rows + 1] = { word = "unexplored", label = L["Unexplored here"] }
        rows[#rows + 1] = { word = "rares", rest = "zone", label = L["Rares here"] }
        rows[#rows + 1] = { word = "expedition", label = L["Treasure trip"] }
        rows[#rows + 1] = { word = "lore", label = L["Story here"] }
        return rows
    end

    local baseInfo = SP.Info
    function SP:Info(context, step)
        if context ~= "exploring" then return baseInfo(self, context, step) end
        local info = {}
        local stop, i, n, t = E.Trip:Current()
        if stop then info.tripLine = (L["%s: stop %d of %d"]):format(t.title or L["Trip"], i, n) end
        local map = DJ() and DJ():CurrentZone()
        local AT = E.Atlas
        local z = AT and map and AT:Zone(map)
        if z then info.zoneLine = AT.ZoneLine(z) end
        return info
    end

    E:RegisterCallback("TRIP_CHANGED", function() SP:Refresh() end)
end
