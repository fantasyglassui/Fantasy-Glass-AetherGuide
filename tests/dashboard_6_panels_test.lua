-- Every 6.0 dashboard panel (6.0 final #32): builds with no data, with
-- typical data and with lots of data; refreshes; hides and comes back; its
-- tips and clicks run without errors, with the stand-in game API.
-- Run from the repo root: lua5.1 tests/dashboard_6_panels_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
local function eq(a, b, what) if a ~= b then error(("%s: expected %s, got %s"):format(what or "", tostring(b), tostring(a)), 2) end end
print("AetherGuide: the 6.0 dashboard panels")

function UnitLevel() return 22 end
function UnitClass() return "Hunter", "HUNTER" end
function UnitFactionGroup() return "Alliance" end
function UnitName(u) if u == "player" then return "Thalwyn" end end
AetherGuideDB = nil
UI.login()
UI.classicLook() -- the classic dashboard and tracker, still a choice
local D, DP = Engine.Dashboard, Engine.DashboardPanels

-- The panels 6.0 added to the home, with a way to fill each one.
local NOW = os.time()
local function Fill(n) -- n = 0 none, 1 typical, 40 lots
    local DBc, CDB = AetherGuideDB, AetherGuideCharDB
    -- Notebook
    DBc.notebook = { guides = {}, zones = {}, places = {} }
    for i = 1, n do
        DBc.notebook.places[i] = { text = "Spot note " .. i .. " with a fairly long text that goes on and on and on", map = 1436, x = 0.4, y = 0.5, zone = "Westfall", t = NOW - i }
        DBc.notebook.zones[1000 + i] = { text = "Zone note " .. i, zone = "Zone " .. i, t = NOW - i }
    end
    -- Screenshot journal
    CDB.screenshotLog = {}
    for i = 1, n do CDB.screenshotLog[i] = { t = NOW - i * 60, zone = "Westfall", sub = "Sentinel Hill", map = 1436, x = 0.5, y = 0.5 } end
    -- Where you've been
    CDB.travelLog = { zones = {}, routes = {} }
    for i = 1, n do CDB.travelLog.zones["z" .. i] = { name = "Zone " .. i, secs = 600 * i, yards = 1000 * i, visits = i, last = NOW - i } end
    -- Your places (pins)
    DBc.myPins = {}
    for i = 1, n do DBc.myPins[i] = { mapId = 1436, x = 0.3 + i / 1000, y = 0.4, note = "Pin " .. i, zone = "Westfall" } end
    -- Your trip
    CDB.trip = { stops = {} }
    for i = 1, math.min(n, 12) do CDB.trip.stops[i] = { name = "Stop " .. i, map = 1436, x = 0.3, y = 0.4 + i / 1000, zone = "Westfall" } end
    -- Crafting projects
    CDB.craftProjects = { list = {} }
    for i = 1, math.min(n, Engine.CraftProjects.MAX) do CDB.craftProjects.list[i] = { name = "Project " .. i, items = { { id = 4306, count = 20, best = 0 } }, created = NOW } end
    -- Adventure log: on, with days
    AetherGuideDB.adventureLogging = n > 0
    CDB.adventureLog = nil
    if n > 0 then
        local days = {}
        for i = 0, n - 1 do days[tonumber(os.date("%Y%m%d", NOW - i * 86400))] = { play = 3600 + i, xp = 5000, quests = 12, gold = 100 } end
        CDB.adventureLog = { days = days, v = 1 }
    end
    -- Dungeon follow-up
    CDB.dungeonAfter = n > 0 and { name = "The Deadmines", at = NOW } or nil
    -- Quests near you: the radar's own data needs the quest giver tables, so stand in for its rows.
    Engine.QuestIntel.Nearby = function()
        local rows = {}
        for i = 1, n do rows[i] = { quest = 100 + i, npc = 500 + i, map = 1436, x = 40, y = 50, yards = 20 * i, level = 10 + i % 5 } end
        return rows
    end
    Engine:SetSetting("questRadar", true)
    -- Routes in the making: a recording in progress, and an unsaved route in the editor.
    local R = Engine.Recorder
    R.IsRecording = function() return n > 3 end
    R.Count = function() return n * 12 end
end

local SIX = { "today", "journey", "questRadar", "hardcore", "dungeon", "adventure", "explore", "places", "projects",
    "wealth", "trip", "travels", "studio", "notebook", "screenshots" }
local function Section(id)
    for _, s in ipairs(D.homeSections) do if s.id == id then return s end end
end

test("all fifteen 6.0 panels are registered and known to the panel settings", function()
    for _, id in ipairs(SIX) do
        assert(Section(id), id .. " isn't a home section")
        local known = false
        for _, k in ipairs(DP.Known()) do if k.id == id then known = true end end
        assert(known, id .. " can't be hidden or moved in Dashboard panels")
        assert((Section(id).head or "") ~= "", id .. " has no heading")
    end
    local orders = {}
    for _, s in ipairs(D.homeSections) do
        assert(not orders[s.order], s.id .. " shares its place on the home with " .. tostring(orders[s.order]))
        orders[s.order] = s.id
    end
end)

local function CheckItems(id, items, label)
    assert(type(items) == "table", id .. " " .. label .. ": no table")
    for i, it in ipairs(items) do
        assert(type(it.text) == "string" and it.text ~= "", ("%s %s item %d has no text"):format(id, label, i))
        -- Every chip has a tooltip with a title (the same on every panel).
        assert(type(it.tip) == "function", ("%s %s item %d has no tooltip"):format(id, label, i))
        local title, lines = it.tip()
        assert(type(title) == "string" and title ~= "", ("%s %s item %d: tip has no title"):format(id, label, i))
        assert(type(lines) == "table", ("%s %s item %d: tip lines"):format(id, label, i))
        assert(type(it.click) == "function", ("%s %s item %d has no click"):format(id, label, i))
    end
end

for _, scenario in ipairs({ { "no data", 0 }, { "typical data", 3 }, { "lots of data", 40 } }) do
    local label, n = scenario[1], scenario[2]
    test("every panel builds with " .. label, function()
        AetherGuideDB, AetherGuideCharDB = AetherGuideDB or {}, AetherGuideCharDB or {}
        Fill(n)
        Engine.SafeWay = Engine.SafeWay or {}
        local real = Engine.SafeWay.IsHardcore
        Engine.SafeWay.IsHardcore = function() return n > 0 end -- the Hardcore panel shows for Hardcore characters
        for _, id in ipairs(SIX) do
            local ok, items = pcall(Section(id).items, D:Entries())
            assert(ok, id .. " errors with " .. label .. ": " .. tostring(items))
            CheckItems(id, items, label)
            -- chips are cut to what fits on a row, never an unbounded list
            assert(#items <= 12, id .. " returns " .. #items .. " chips")
            for _, it in ipairs(items) do assert(#it.text <= 80, id .. " chip text is " .. #it.text .. " long") end
        end
        Engine.SafeWay.IsHardcore = real
        assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    end)

    test("each panel shows on the home, refreshes and hides, with " .. label, function()
        Fill(n)
        Engine.SafeWay.IsHardcore = function() return n > 0 end
        local ids = {}
        for _, k in ipairs(DP.Known()) do ids[#ids + 1] = k.id end
        for _, id in ipairs(SIX) do
            -- Show only this one so there's room for it.
            for _, other in ipairs(ids) do DP:SetShown(other, other == id) end
            D:Show()
            D:Refresh()
            D:Refresh()
            local items = Section(id).items(D:Entries())
            local placed, row = false, nil
            for _, p in ipairs(D.homePanels) do if p == id then placed = true end end
            for _, r in ipairs(D.homeRows) do if r.id == id then row = r end end
            if #items > 0 then
                assert(placed and row, id .. " has items but isn't on the home with " .. label)
                assert(#row.chips >= 1 and #row.chips <= #items, id .. " chips")
                for _, chip in ipairs(row.chips) do
                    eq(chip:IsShown(), true, id .. " chip shown")
                    if chip.scripts.OnEnter then chip.scripts.OnEnter(chip) end
                    if chip.scripts.OnLeave then chip.scripts.OnLeave(chip) end
                end
            else
                assert(not placed and not row, id .. " shows an empty row with " .. label)
            end
            -- Hide it: gone from the home and nothing else comes in its place.
            DP:SetShown(id, false)
            D:Refresh()
            for _, r in ipairs(D.homeRows) do assert(r.id ~= id, id .. " still on the home after hiding it") end
            for _, p in ipairs(D.homePanels) do assert(p ~= id, id .. " still placed after hiding it") end
            DP:SetShown(id, true)
            D:Hide()
        end
        for _, other in ipairs(ids) do DP:SetShown(other, true) end
        assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    end)
end

test("a click on the first chip of every panel runs without an error", function()
    Fill(3)
    Engine.SafeWay.IsHardcore = function() return true end
    for _, id in ipairs(SIX) do
        local items = Section(id).items(D:Entries())
        if items[1] then
            local old = print
            print = function() end
            local ok, err = pcall(items[1].click)
            local ok2, err2 = true, nil
            if items[1].rightClick then ok2, err2 = pcall(items[1].rightClick) end
            print = old
            assert(ok, id .. " click: " .. tostring(err))
            assert(ok2, id .. " right click: " .. tostring(err2))
        end
    end
    D:Hide()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

test("a panel whose data function fails is left out, not the whole home", function()
    D:AddHomeSection({ id = "t_broken", order = 99, head = "Broken", items = function() error("boom") end })
    D:Show()
    D:Refresh()
    for _, r in ipairs(D.homeRows) do assert(r.id ~= "t_broken", "broken row") end
    for i, s in ipairs(D.homeSections) do if s.id == "t_broken" then table.remove(D.homeSections, i); break end end
    D:Hide()
end)

if os.getenv("AG_DEBUG") then for _, id in ipairs(SIX) do for _, n in ipairs({0,3,40}) do Fill(n); Engine.SafeWay.IsHardcore = function() return n > 0 end; print(id, n, #Section(id).items(D:Entries())) end end end
print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
