-- The offline preview of the Modern Glass pages (tools/ui_preview): the
-- harness loads the add-on, opens Today, Guides, Tools, a page inside the
-- window and the tracker with the real Elwynn starter guide, and writes
-- every visible region. This checks it runs and that what it wrote is the
-- design's: the words in their places, nothing cut, one blue action.
-- Run from the repo root: lua5.1 tests/ui_preview_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: UI preview harness")

local dir = os.tmpname()
os.remove(dir)
local pipe = io.popen("lua5.1 tools/ui_preview/preview.lua '" .. dir .. "' 1280x720 2>&1")
local out = pipe:read("*a")
pipe:close()
local function Read(name)
    local f = io.open(dir .. "/" .. name .. ".json", "r")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return text
end
-- v11 reads the player's own quest log before it shows a route
-- (CampaignIntelligence.lua): the default scene has nothing in the log, so
-- its arrow reads "Route blocked". A second run holds the step's quest,
-- ready to hand in (tests/fixtures/ui_preview_turnin_ready.lua).
local held = os.tmpname()
os.remove(held)
pipe = io.popen("AG_PREVIEW_SETUP=tests/fixtures/ui_preview_turnin_ready.lua lua5.1 tools/ui_preview/preview.lua '" .. held .. "' 1280x720 2>&1")
local heldOut = pipe:read("*a")
pipe:close()
local function ReadHeld(name)
    local f = io.open(held .. "/" .. name .. ".json", "r")
    if not f then return nil end
    local text = f:read("*a")
    f:close()
    return text
end
local function Has(doc, words) return doc:find('"' .. words:gsub("%p", "%%%0") .. '"') ~= nil end

test("the harness runs without an error and writes each page", function()
    assert(out:find("\nok\n", 1, true) or out:match("ok%s*$"), out)
    assert(not out:find("errors while drawing", 1, true), out)
    for _, page in ipairs({ "today", "guides", "tools", "travel", "tracker" }) do
        local doc = Read(page .. "-1280x720")
        assert(doc and #doc > 1000, page .. " written")
        assert(doc:find('"rect":%['), page .. " has rects")
    end
end)

test("Today: the header, the banner, sections, the objective, the route, up next", function()
    local doc = Read("today-1280x720")
    -- v11's header: Journey, Guides, Atlas, Tools, the search box, Appearance
    assert(not Has(doc, "Today"), "Journey replaced Today in the header")
    for _, words in ipairs({ "AetherGuide", "Journey", "Guides", "Atlas", "Tools", "Appearance", "Search guides, zones, or quests", "Elwynn Forest (1-12)",
        "Guide sections", "CURRENT OBJECTIVE", "Turn in Goldtooth", "Auntie Bernice Stonefield", "Continue guide",
        "Route preview", "Travel itinerary", "Up next" }) do
        assert(doc:find(words, 1, true), "today: " .. words)
    end
    assert(Has(doc, "Elwynn Forest • 34.5, 84.2"), "zone and coordinates")
end)

test("Guides and Tools: the banners, the tabs, the groups", function()
    local doc = Read("guides-1280x720")
    for _, words in ipairs({ "Guide library", "Leveling", "In progress", "Favorites", "All guides", "Other routes", "Main leveling campaign" }) do
        assert(doc:find(words, 1, true), "guides: " .. words)
    end
    doc = Read("tools-1280x720")
    for _, words in ipairs({ "Pinned", "Play", "Plan", "Review", "Routes", "Professions", "Guide Studio" }) do
        assert(doc:find(words, 1, true), "tools: " .. words)
    end
end)

test("tracker: zone, Settings, the objective, one danger box, up next, the four buttons", function()
    local doc = Read("tracker-1280x720")
    for _, words in ipairs({ "Elwynn Forest", "Settings", "Turn in Goldtooth", "High danger • 5 deaths in 5 tries", "UP NEXT",
        "Back", "Skip", "Undo Skip", "Next" }) do
        assert(doc:find(words, 1, true), "tracker: " .. words)
    end
    local _, boxes = doc:gsub("High danger", "")
    assert(boxes == 1, "the risk once, not " .. boxes)
end)

test("the pages fit the window: Today, Guides and Tools without scrolling", function()
    for _, page in ipairs({ "today", "guides", "tools" }) do
        local doc = Read(page .. "-1280x720")
        local content = tonumber(doc:match('"content":([%d%.]+)'))
        local view = tonumber(doc:match('"view":([%d%.]+)'))
        assert(content and view and content <= view + 0.5, ("%s: %s of %s"):format(page, tostring(content), tostring(view)))
    end
end)

-- The texts drawn on a page: { text, rect } for each line of each text.
local function Texts(doc)
    local out = {}
    for item in doc:gmatch('{"alpha"[^{}]-"kind":"FontString".-}') do
        local lines = item:match('"lines":%[(.-)%]')
        local x, y, w, h = item:match('"rect":%[([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)%]')
        for line in (lines or ""):gmatch('"(.-)"') do out[#out + 1] = { text = line, x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) } end
    end
    return out
end

test("the owner's list: words, capitals, nothing cut, quotes off", function()
    local today = Read("today-1280x720")
    assert(not today:find("Turn in: ", 1, true) and not today:find("Accept: ", 1, true), "Glass wording on Today")
    assert(not today:find('\\"Auntie\\"', 1, true), "no quotes in the NPC's name")
    for _, place in ipairs({ "Goldshire", "The Stonefield Farm" }) do assert(Has(today, place), "section: " .. place) end
    local guides = Read("guides-1280x720")
    assert(#Texts(guides) >= 15, "the page's texts read")
    for _, t in ipairs(Texts(guides)) do assert(not t.text:find("...", 1, true), "cut: " .. t.text) end
    assert(Has(guides, "Elwynn Forest") and not Has(guides, "Elwynn Forest (1-12)  ·  1-12"), "the whole name, no range suffix")
    assert(not Has(guides, "Add to favorites"), "the star instead of words")
    assert(guides:find("GlassIcons", 1, true), "the glyphs drawn")
    -- v11: Filters is a word in the library's toolbar, on the row of the views
    local row = {}
    for _, t in ipairs(Texts(guides)) do
        if t.text == "All guides" or t.text == "In progress" or t.text == "Favorites" or t.text == "Filters" then row[t.text] = t end
    end
    assert(row.Filters and row["All guides"] and row["In progress"] and row.Favorites, "the toolbar: the views and Filters")
    for _, label in ipairs({ "In progress", "Favorites", "Filters" }) do
        assert(math.abs(row[label].y - row["All guides"].y) < 1, label .. " on the toolbar's row")
    end
    assert(row["All guides"].x < row["In progress"].x and row["In progress"].x < row.Favorites.x and row.Favorites.x < row.Filters.x,
        "All guides, In progress, Favorites, Filters")
    -- and the categories below it, every one whole
    for _, label in ipairs({ "Leveling", "Other routes", "Class", "Dungeons", "Professions", "Endgame", "Exploring", "Gold",
        "Mounts and pets", "Battlegrounds", "World events" }) do
        assert(Has(guides, label), "category: " .. label)
    end
    assert(guides:find("GlassMaskRound", 1, true), "rounded corners on the pictures")
    local tools = Read("tools-1280x720")
    assert(Has(tools, "More") and not Has(tools, "More tools") and not Has(tools, "Pinned commands"), "Tools: the columns, More for the rest")
end)

test("the tracker: nothing in the quest log, the route held: Route blocked above it, and why", function()
    local doc = Read("tracker-1280x720")
    local fx, fy, fw = doc:match('"focus":%[([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)')
    fx, fy, fw = tonumber(fx), tonumber(fy), tonumber(fw)
    local readout, yds
    for _, t in ipairs(Texts(doc)) do
        if t.text == "Route blocked" then readout = t end
        if t.text:find("yds", 1, true) then yds = t end
    end
    assert(readout, "Route blocked")
    assert(yds == nil, "no distance while the route is held")
    assert(readout.y + readout.h <= fy + 1 and readout.y + readout.h >= fy - 60, "just above the tracker: " .. readout.y .. " vs " .. fy)
    assert(math.abs((readout.x + readout.w / 2) - (fx + fw / 2)) < 20, "over its middle")
    assert(Has(doc, "Pick up #85 before continuing."), "the tracker says why (the pickup before Goldtooth)")
end)

test("the tracker: the arrow and the distance just above it, the footer's widths", function()
    assert(heldOut:find("\nok\n", 1, true) or heldOut:match("ok%s*$"), heldOut)
    assert(not heldOut:find("errors while drawing", 1, true), heldOut)
    local doc = ReadHeld("tracker-1280x720")
    assert(doc and #doc > 1000, "tracker written")
    assert(not Has(doc, "Route blocked") and not doc:find("before continuing", 1, true), "the quest in the log: the route is open")
    local fx, fy, fw = doc:match('"focus":%[([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)')
    fx, fy, fw = tonumber(fx), tonumber(fy), tonumber(fw)
    local yds
    for _, t in ipairs(Texts(doc)) do if t.text:find("yds", 1, true) then yds = t end end
    assert(yds, "the distance")
    assert(yds.y + yds.h <= fy + 1 and yds.y + yds.h >= fy - 60, "just above the tracker: " .. yds.y .. " vs " .. fy)
    assert(math.abs((yds.x + yds.w / 2) - (fx + fw / 2)) < 20, "over its middle")
    local w = {}
    for _, label in ipairs({ "Back", "Skip", "Undo Skip", "Next" }) do
        for _, t in ipairs(Texts(doc)) do if t.text == label then w[#w + 1] = t.w end end
    end
    assert(#w == 4 and w[1] == w[2] and w[2] < w[3] and w[3] < w[4], "Back = Skip < Undo Skip < Next: " .. table.concat(w, ", "))
end)

os.execute("rm -rf '" .. dir .. "' '" .. held .. "'")
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
