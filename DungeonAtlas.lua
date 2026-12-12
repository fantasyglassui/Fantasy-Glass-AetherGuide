-- AetherGuide/DungeonAtlas.lua
-- 6.0 dungeon companion: the atlas and the boss cards.
--   * Dungeon atlas (6049): every dungeon with floor maps, floor by floor:
--     its bosses (down this run, or with a drop on your wishlist), rares and
--     side stops, the quest spots the walkthrough places on that floor, and
--     which floor you're on. A floor opens in the floor map (DungeonFloorView),
--     which now colours the stops, marks the quest spots and you, and turns
--     to the floor you walk onto.
--       /ag dungeonatlas [dungeon]
--   * Encounter cards (6053): a card per boss: where it is and on which
--     floor, what each role does (yours first), the walkthrough's tips about
--     it, the quests that need it, what it drops (wishlist drops marked) and
--     your own record against it from your saved runs.
--       /ag encounter [boss]
-- Floors and stops come from the Dungeons and classes pack (DungeonFloors);
-- nothing is placed that the data doesn't place.
local ADDON_NAME, NS = ...

local E = AetherGuide
if not E then return end
local L = E.L or setmetatable({}, { __index = function(_, k) return k end })
local DD = E.DungeonData
if not DD then return end

local DA = {}
E.DungeonAtlas = DA
E.ActivityPages = E.ActivityPages or {}

DA.LOOT_SHOWN = 8

local function Name(g) return g and (g.dungeon or g.title) or "?" end
local function Lower(s) return type(s) == "string" and s:lower() or "" end
local function Row(rows, text, fn, tip) rows[#rows + 1] = { text = text, onClick = fn, tooltip = tip } end

function DA.Floors(iid)
    local all = E.DungeonFloors
    return type(all) == "table" and all[tonumber(iid)] or nil
end

-- A boss's index in the walkthrough by name. Pure.
function DA.BossIndex(guide, name)
    name = Lower(name)
    if name == "" then return nil end
    for i, b in ipairs(type(guide) == "table" and guide.bosses or {}) do
        if Lower(b.name) == name or Lower(b.encounterName) == name then return i end
    end
end

-- The route and floor whose stops name this boss. Pure on the floors.
function DA.FloorOf(floors, name)
    name = Lower(name)
    for _, route in ipairs(floors or {}) do
        for _, floor in ipairs(route.floors or {}) do
            for _, stop in ipairs(floor.stops or {}) do
                if Lower(stop[1]) == name then return route, floor end
            end
        end
    end
end

-- The marks on a floor: its stops, then the walkthrough's quest spots with a
-- place on that floor's map. Pure on its input: killed(i), wished(npc) -> n,
-- applies(step), title(step) -> text.
-- { { kind = "boss"|"rare"|"optional"|"quest", label, name, x, y, down, wish, boss } }
function DA.Marks(guide, floor, killed, wished, applies, title)
    local out = {}
    for i, stop in ipairs(type(floor) == "table" and floor.stops or {}) do
        local m = { kind = stop[2] or "boss", label = tostring(i), name = stop[1], x = tonumber(stop[3]), y = tonumber(stop[4]) }
        local idx = DA.BossIndex(guide, stop[1])
        if idx then
            m.boss = idx
            m.down = killed and killed(idx) or false
            local b = guide.bosses[idx]
            m.wish = wished and b and wished(b.npcId) or 0
        end
        if m.x and m.y then out[#out + 1] = m end
    end
    local fid = type(floor) == "table" and tonumber(floor.id)
    for _, s in ipairs(type(guide) == "table" and guide.steps or {}) do
        if type(s) == "table" and s.questId and tonumber(s.zoneMapId) == fid and tonumber(s.x) and tonumber(s.y)
            and (s.coordUnit or "percent") == "percent" and (not applies or applies(s)) then
            out[#out + 1] = { kind = "quest", label = "Q", name = title and title(s) or s.note or "?",
                x = tonumber(s.x) * 10, y = tonumber(s.y) * 10 }
        end
    end
    return out
end

local function Killed(guide)
    local WT = E.Walkthrough
    return function(i) return WT and WT:IsKilled(guide, i) or false end
end

local function Wished(guide)
    local DG = E.DungeonGear
    local iid = tonumber(guide.instanceId)
    return function(npc)
        if not DG or E:GetSetting("lootWishlist") == false then return 0 end
        return #DG:ForBoss(iid, npc)
    end
end

local function StepTitle(s)
    local t = s.questId and E:QuestTitle(s.questId)
    return t or s.note or "?"
end

-- The marks for a floor of a route the floor map shows.
function DA:MarksFor(route, floor)
    local g
    for iid, routes in pairs(E.DungeonFloors or {}) do
        for _, r in ipairs(routes) do if r == route then g = DD:Walkthroughs()[iid] end end
    end
    if not g then g = { bosses = {}, steps = {} } end
    return DA.Marks(g, floor, Killed(g), g.instanceId and Wished(g) or nil,
        function(s) return E:IsStepApplicable(s) end, StepTitle)
end

-- The floor you're on: route, floor (or nil).
function DA:CurrentFloor(iid)
    local map = C_Map and C_Map.GetBestMapForUnit and tonumber(E.Plain(C_Map.GetBestMapForUnit("player")))
    if not map then return nil end
    for _, route in ipairs(DA.Floors(iid) or {}) do
        for _, floor in ipairs(route.floors or {}) do
            if tonumber(floor.id) == map then return route, floor end
        end
    end
end

---------------------------------------------------------------------------
-- Checking the floor data (6.0 final #21)
---------------------------------------------------------------------------
-- Checks the floor routes (E.DungeonFloors) against the walkthroughs
-- ({ [iid] = guide }, with mapIds: the dungeon's maps from QuestieDB).
-- Pure. Returns { summary, routes, floors, paths, points, stops,
-- problems = { text }, missing = { text } }. A problem is data that's wrong:
-- a path or stop off its floor (0-1000 across and down), a broken path, a
-- floor that isn't a known map of its dungeon, a walkthrough step placed on
-- a map that isn't one of its floors. Missing is what the data doesn't have
-- yet: dungeons with no floor routes, bosses with no spot, floors with no
-- drawn path, stand-in floors (no real map ID) and approximate routes.
DA.STANDIN = 1000000   -- floor IDs from here up are stand-ins, not game maps

-- 9.0 (9046): which of a walkthrough's floors have a drawn path, and how sure
-- it is: { { map, name, state = "checked" | "approximate" | "unknown" } },
-- one per map of the dungeon (guide.mapIds) and per drawn floor. A floor with
-- no route stays "unknown": nothing is drawn or guessed for it. Pure.
function DA.FloorCoverage(guide, routes)
    local out, at = {}, {}
    local function Put(map, name, state)
        local e = at[map]
        if not e then e = { map = map, name = name, state = state }; at[map] = e; out[#out + 1] = e; return end
        if state == "checked" or (state == "approximate" and e.state == "unknown") then e.state = state end
        e.name = e.name or name
    end
    for _, route in ipairs(type(routes) == "table" and routes or {}) do
        for _, floor in ipairs(type(route.floors) == "table" and route.floors or {}) do
            local fid = tonumber(floor.id)
            local drawn = type(floor.paths) == "table" and #floor.paths > 0
            if fid then
                Put(fid, floor.name, not drawn and "unknown"
                    or ((route.approximate or fid >= DA.STANDIN) and "approximate" or "checked"))
            end
        end
    end
    for _, m in ipairs(type(guide) == "table" and type(guide.mapIds) == "table" and guide.mapIds or {}) do
        m = tonumber(m)
        if m then Put(m, nil, "unknown") end
    end
    return out
end
DA.SPAN = 1000         -- floor coordinates: 0-1000 across and down

local PATH_KINDS = { main = true, side = true }
local STOP_KINDS = { boss = true, rare = true, optional = true }

local function Push(t, fmt, ...) t[#t + 1] = fmt:format(...) end
local function OnFloor(v) return type(v) == "number" and v == v and v >= 0 and v <= DA.SPAN end

function DA.CheckFloors(all, guides)
    all, guides = type(all) == "table" and all or {}, guides or {}
    local out = { routes = 0, floors = 0, paths = 0, points = 0, stops = 0, problems = {}, missing = {} }
    local iids = {}
    for iid in pairs(all) do iids[#iids + 1] = iid end
    for iid in pairs(guides) do if not all[iid] then iids[#iids + 1] = iid end end
    table.sort(iids)
    for _, iid in ipairs(iids) do
        local g, routes = guides[iid], all[iid]
        local dname = g and (g.dungeon or g.title) or ("#" .. tostring(iid))
        local maps, floorIds = {}, {}
        for _, m in ipairs(g and g.mapIds or {}) do maps[tonumber(m)] = true end
        if not routes then
            Push(out.missing, "%s (%s): no floor routes", dname, tostring(iid))
        elseif type(routes) ~= "table" or #routes == 0 then
            Push(out.problems, "%s (%s): floor routes aren't a list", dname, tostring(iid))
        else
            local named = {}
            for _, route in ipairs(routes) do
                out.routes = out.routes + 1
                local rname = tostring(route.name or "?")
                if type(route.name) ~= "string" then Push(out.problems, "%s: a route has no name", dname) end
                if route.approximate then Push(out.missing, "%s: approximate route, not checked in the game", rname) end
                if type(route.floors) ~= "table" or #route.floors == 0 then
                    Push(out.problems, "%s: no floors", rname)
                end
                for _, floor in ipairs(type(route.floors) == "table" and route.floors or {}) do
                    out.floors = out.floors + 1
                    local fid = tonumber(floor.id)
                    local fname = ("%s / %s"):format(rname, tostring(floor.name or fid))
                    if not fid then
                        Push(out.problems, "%s: the floor has no map ID", fname)
                    else
                        floorIds[fid] = true
                        if fid >= DA.STANDIN then
                            if not route.approximate then
                                Push(out.missing, "%s: stand-in floor %d, the game's map ID isn't known", fname, fid)
                            end
                        elseif g and not maps[fid] then
                            Push(out.missing, "%s: map %d isn't among the dungeon's maps in QuestieDB, so it can't be checked", fname, fid)
                        end
                    end
                    local paths = floor.paths
                    if type(paths) ~= "table" or #paths == 0 then
                        Push(out.missing, "%s: no drawn path", fname)
                    end
                    for k, path in ipairs(type(paths) == "table" and paths or {}) do
                        out.paths = out.paths + 1
                        if not PATH_KINDS[path[1]] then Push(out.problems, "%s: path %d is %s, not main or side", fname, k, tostring(path[1])) end
                        local n = #path - 1
                        if n < 4 or n % 2 ~= 0 then
                            Push(out.problems, "%s: path %d has %d numbers, not pairs of at least two points", fname, k, n)
                        end
                        local bad = 0
                        for i = 2, #path do
                            if not OnFloor(path[i]) then bad = bad + 1 end
                        end
                        out.points = out.points + math.floor(n / 2)
                        if bad > 0 then Push(out.problems, "%s: path %d has %d points off the floor", fname, k, bad) end
                    end
                    for k, stop in ipairs(type(floor.stops) == "table" and floor.stops or {}) do
                        out.stops = out.stops + 1
                        if type(stop[1]) ~= "string" then Push(out.problems, "%s: stop %d has no name", fname, k) end
                        if not STOP_KINDS[stop[2]] then Push(out.problems, "%s: stop %d (%s) is %s", fname, k, tostring(stop[1]), tostring(stop[2])) end
                        if not (OnFloor(stop[3]) and OnFloor(stop[4])) then
                            Push(out.problems, "%s: stop %d (%s) is off the floor", fname, k, tostring(stop[1]))
                        end
                        if type(stop[1]) == "string" then named[stop[1]:lower()] = true end
                    end
                end
            end
            for _, b in ipairs(g and g.bosses or {}) do
                local n1, n2 = tostring(b.name or ""):lower(), tostring(b.encounterName or ""):lower()
                if not (named[n1] or named[n2]) then Push(out.missing, "%s: %s has no spot on any floor", dname, tostring(b.name)) end
            end
        end
        -- The walkthrough's own steps placed inside: on one of its floors or maps.
        if g then
            local entrance = g.entrance and tonumber(g.entrance.zoneMapId)
            for i, st in ipairs(type(g.steps) == "table" and g.steps or {}) do
                local m = tonumber(st.zoneMapId)
                if m and (st.action == "TRAVEL" or st.action == "BOSS") and st.dungeon and m ~= entrance
                    and not (maps[m] or floorIds[m]) then
                    Push(out.problems, "%s step %d: %s is placed on map %d, not one of the dungeon's floors", dname, i, st.action, m)
                end
                if m and (maps[m] or floorIds[m]) and st.x ~= nil and not (OnFloor((tonumber(st.x) or -1) * 10) and OnFloor((tonumber(st.y) or -1) * 10)) then
                    Push(out.problems, "%s step %d: its spot is off the floor", dname, i)
                end
            end
        end
    end
    out.summary = ("%d routes, %d floors, %d paths (%d points), %d stops"):format(out.routes, out.floors, out.paths, out.points, out.stops)
    return out
end

---------------------------------------------------------------------------
-- Atlas pages
---------------------------------------------------------------------------
local KIND_TEXT = { boss = L["Boss"], rare = L["Rare"], optional = L["Side stop"], quest = L["Quest"] }

-- The dungeons that have floor maps: { { iid, name, guide } }, by level.
function DA:Dungeons()
    local out = {}
    local byId = DD:Walkthroughs()
    for iid in pairs(E.DungeonFloors or {}) do
        local g = byId[iid]
        out[#out + 1] = { iid = iid, name = g and Name(g) or DD:DungeonName(iid), guide = g, level = g and tonumber(g.minLevel) or 99 }
    end
    table.sort(out, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.name < b.name end)
    return out
end

function DA:AtlasRows(iid, rows, open)
    local floors = DA.Floors(iid)
    local g = DD:Walkthroughs()[iid]
    if not floors then Row(rows, L["No floor maps for this dungeon yet."]) return end
    Row(rows, (L["Atlas: %s"]):format(g and Name(g) or DD:DungeonName(iid)))
    local _, here = self:CurrentFloor(iid)
    local placed = {}
    for _, route in ipairs(floors) do
        if #floors > 1 then Row(rows, route.name .. (route.approximate and (" " .. L["(approximate)"]) or "")) end
        for _, floor in ipairs(route.floors or {}) do
            local r, f = route, floor
            local head = (L["Floor: %s (open its map)"]):format(floor.name or "?")
            if floor == here then head = head .. " " .. L["- you're here"] end
            Row(rows, head, function() if E.OpenDungeonFloor then E:OpenDungeonFloor(r, f) end end)
            for _, m in ipairs(self:MarksFor(route, floor)) do
                local text = ("    %s: %s"):format(KIND_TEXT[m.kind] or m.kind, m.name or "?")
                if m.down then text = text .. " " .. L["(down)"] end
                if (m.wish or 0) > 0 then text = text .. " " .. (L["(%d on your wishlist)"]):format(m.wish) end
                if m.kind == "quest" then placed[m.name] = true end
                local bossIdx = m.boss
                Row(rows, text, (bossIdx and g) and function() open("card:" .. iid .. ":" .. bossIdx) end or nil)
            end
        end
    end
    -- The walkthrough's quests with no place on a floor map.
    if g then
        local other = {}
        for _, s in ipairs(g.steps or {}) do
            if type(s) == "table" and s.questId and s.action ~= "ACCEPT" and E:IsStepApplicable(s) then
                local t = StepTitle(s)
                if not placed[t] then placed[t] = true; other[#other + 1] = s.note or t end
            end
        end
        if #other > 0 then
            Row(rows, L["Quests in this dungeon (no spot on the map)"])
            for _, text in ipairs(other) do Row(rows, "    " .. text) end
        end
        Row(rows, (L["Boss cards for %s"]):format(Name(g)), function() open("cards:" .. iid) end)
    end
end

E.ActivityPages.atlas = function(page, rows, open)
    local iid = tonumber(tostring(page):match("^atlas:(%d+)$"))
    if iid then return DA:AtlasRows(iid, rows, open) end
    local list = DA:Dungeons()
    if #list == 0 then Row(rows, L["The dungeon floor maps come with the Dungeons and classes pack."]) return end
    Row(rows, L["Dungeon atlas: pick a dungeon"])
    local cur = DD:Current()
    for _, d in ipairs(list) do
        local id = d.iid
        local text = d.name
        if d.guide and d.guide.minLevel and d.guide.maxLevel then text = ("%s (%d-%d)"):format(text, d.guide.minLevel, d.guide.maxLevel) end
        if cur and tonumber(cur.instanceId) == id then text = text .. " " .. L["- your dungeon now"] end
        Row(rows, text, function() open("atlas:" .. id) end)
    end
end

E:RegisterSlash("dungeonatlas", function(rest)
    rest = tostring(rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    DD:Extras(true)
    local g = rest ~= "" and DD:GuideFor(rest) or DD:Current()
    if rest ~= "" and not g then return DD.Say((L["no dungeon called %s."]):format(rest)) end
    local iid = g and tonumber(g.instanceId)
    if E.Adaptive and E.Adaptive.Open then E.Adaptive:Open((iid and DA.Floors(iid)) and ("atlas:" .. iid) or "atlas") end
end, L["dungeon maps floor by floor, with bosses, quest spots and where you are (/ag dungeonatlas [dungeon])"])

---------------------------------------------------------------------------
-- Encounter cards (6053)
---------------------------------------------------------------------------
-- The walkthrough's tips about a boss: those naming it (or a long word of its name). Pure.
function DA.TipsFor(tips, name)
    local out = {}
    local words = {}
    for w in Lower(name):gmatch("[%a']+") do if #w >= 5 then words[#words + 1] = w end end
    for _, t in ipairs(tips or {}) do
        local text = type(t) == "table" and t.text or t
        if type(text) == "string" then
            local lt = text:lower()
            local hit = lt:find(Lower(name), 1, true) ~= nil
            for _, w in ipairs(words) do if lt:find(w, 1, true) then hit = true end end
            if hit then out[#out + 1] = text end
        end
    end
    return out
end

-- Your record against a boss in saved runs: kills, average time into the run. Pure on the list.
function DA.Record(list, iid, name)
    local kills, total, timed = 0, 0, 0
    for _, e in ipairs(list or {}) do
        if type(e) == "table" and (not iid or e.instanceId == iid) then
            for i, b in ipairs(e.bosses or {}) do
                if b == name then
                    kills = kills + 1
                    local t = type(e.times) == "table" and tonumber(e.times[i])
                    if t then total, timed = total + t, timed + 1 end
                end
            end
        end
    end
    return kills, timed > 0 and total / timed or nil
end

local ROLE_ORDER = { "tank", "healer", "damage" }

-- A boss's card as lines.
function DA:Card(guide, i)
    local b = guide.bosses and guide.bosses[i]
    if not b then return nil end
    local iid = tonumber(guide.instanceId)
    local lines = {}
    local function add(t) if t and t ~= "" then lines[#lines + 1] = t end end
    local WT = E.Walkthrough
    local head = ("%d. %s"):format(i, b.name or "?")
    if WT and WT:IsKilled(guide, i) then head = head .. " " .. L["(down)"] end
    add(head)
    if b.where then add((L["Where: %s"]):format(L[b.where])) end
    local _, floor = DA.FloorOf(DA.Floors(iid), b.name)
    if floor then add((L["Floor: %s"]):format(floor.name or "?")) end
    local RC = E.RoleCards
    local card = RC and RC:Card(guide, b.npcId)
    if card then
        local mine = DD:Role()
        if card[mine] then add((L["You (%s): %s"]):format(DD.ROLE_NAMES[mine], card[mine])) end
        for _, r in ipairs(ROLE_ORDER) do
            if r ~= mine and card[r] then add(("%s: %s"):format(DD.ROLE_NAMES[r], card[r])) end
        end
    else
        add(L["No role card for this boss yet."])
    end
    for _, t in ipairs(DA.TipsFor(guide.tips, b.name)) do add((L["Tip: %s"]):format(t)) end
    -- Quests that need it: the walkthrough's quest steps naming it.
    local bname = Lower(b.name)
    for _, s in ipairs(guide.steps or {}) do
        if type(s) == "table" and s.questId and s.action == "COMPLETE" and bname ~= "" and Lower(s.note):find(bname, 1, true)
            and E:IsStepApplicable(s) then
            local have = C_QuestLog and C_QuestLog.IsOnQuest and E.Plain(C_QuestLog.IsOnQuest(s.questId)) == true
            local done = E.IsQuestDone and E:IsQuestDone(s.questId)
            local state = done and L["done"] or have and L["in your log"] or L["not taken yet"]
            add((L["Quest: %s (%s)"]):format(StepTitle(s), state))
        end
    end
    local items = DD:BossItems(iid, b.npcId)
    if #items > 0 then
        local DG = E.DungeonGear
        local names = {}
        for k = 1, math.min(DA.LOOT_SHOWN, #items) do
            local n = E:ItemName(items[k])
            if DG and DG:IsWished(items[k]) then n = n .. " " .. L["(wishlist)"] end
            names[#names + 1] = n
        end
        local more = #items > DA.LOOT_SHOWN and (L[" (+%d more)"]):format(#items - DA.LOOT_SHOWN) or ""
        add((L["Drops: %s%s"]):format(table.concat(names, ", "), more))
    end
    local kills, avg = DA.Record(AetherGuideCharDB and AetherGuideCharDB.dungeonRuns, iid, b.name)
    if kills > 0 then
        local Format = E.Pace and E.Pace.FormatTime
        add(avg and Format and (L["You've killed it %d times, about %s into the run."]):format(kills, Format(avg))
            or (L["You've killed it %d times."]):format(kills))
    end
    return lines, floor
end

local function GuideFor(iid) return DD:Walkthroughs()[tonumber(iid)] end

E.ActivityPages.cards = function(page, rows, open)
    local g = GuideFor(tostring(page):match("^cards:(%d+)$")) or DD:Current()
    if not g then Row(rows, L["Pick a dungeon walkthrough first."]) return end
    DD:Extras(true)
    Row(rows, (L["Boss cards for %s (your role: %s)"]):format(Name(g), DD.ROLE_NAMES[DD:Role()]))
    local RC, role = E.RoleCards, DD:Role()
    local WT = E.Walkthrough
    for i, b in ipairs(g.bosses or {}) do
        local card = RC and RC:Card(g, b.npcId)
        local text = ("%d. %s"):format(i, b.name or "?")
        if WT and WT:IsKilled(g, i) then text = text .. " " .. L["(down)"] end
        if card and card[role] then text = text .. ": " .. card[role] end
        local idx = i
        Row(rows, text, function() open("card:" .. g.instanceId .. ":" .. idx) end)
    end
end

E.ActivityPages.card = function(page, rows, open)
    local iid, i = tostring(page):match("^card:(%d+):(%d+)$")
    local g = GuideFor(iid)
    i = tonumber(i)
    if not g or not i then Row(rows, L["Pick a dungeon walkthrough first."]) return end
    DD:Extras(true)
    Row(rows, (L["‹ Boss cards for %s"]):format(Name(g)), function() open("cards:" .. g.instanceId) end)
    local lines, floor = DA:Card(g, i)
    for _, line in ipairs(lines or {}) do Row(rows, line) end
    if floor then
        local route = DA.FloorOf(DA.Floors(g.instanceId), g.bosses[i].name)
        Row(rows, L["Open its floor map"], function() if E.OpenDungeonFloor then E:OpenDungeonFloor(route, floor) end end)
    end
    if E.ActivityPages.prep then
        Row(rows, L["Get ready for it: preparation preview"], function() open("prep:" .. g.instanceId .. ":" .. i) end)
    end
    if g.bosses[i + 1] then Row(rows, L["Next boss"], function() open("card:" .. g.instanceId .. ":" .. (i + 1)) end) end
end

E:RegisterSlash("encounter", function(rest)
    DD:Extras(true)
    -- 7.0: /ag encounter prep [boss], the preparation preview (DungeonPrep.lua).
    local word, arg = tostring(rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if word and word:lower() == "prep" and E.DungeonPrep then return E.DungeonPrep:ShowPreview(arg) end
    local g = DD:Current()
    if not g then return DD.Say(L["you're not on a dungeon walkthrough. Enter a dungeon that has one, or pick one from the guide list."]) end
    local want = Lower(rest):gsub("^%s+", ""):gsub("%s+$", "")
    local idx
    if want ~= "" then
        for i, b in ipairs(g.bosses or {}) do if Lower(b.name):find(want, 1, true) then idx = i; break end end
        if not idx then return DD.Say((L["no boss called %s in %s."]):format(want, Name(g))) end
    else
        local WT = E.Walkthrough
        for i = 1, #(g.bosses or {}) do if not (WT and WT:IsKilled(g, i)) then idx = i; break end end
        idx = idx or 1
    end
    if E.Adaptive and E.Adaptive.Open then E.Adaptive:Open("card:" .. g.instanceId .. ":" .. idx) end
end, L["a card for a boss: where, tactics for your role, quests, drops and your record (/ag encounter [boss]; /ag encounter prep [boss] to get ready for it)"])
