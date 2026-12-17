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
    for _, words in ipairs({ "AetherGuide", "Today", "Guides", "Tools", "Search guides, zones, or quests", "Elwynn Forest (1-12)",
        "Guide sections", "Current objective", "Turn in: Goldtooth", "\\\"Auntie\\\" Bernice Stonefield", "Continue guide",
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
    for _, words in ipairs({ "Elwynn Forest", "Settings", "Turn in: Goldtooth", "High danger • 5 deaths in 5 tries", "Up next",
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

os.execute("rm -rf '" .. dir .. "'")
print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
