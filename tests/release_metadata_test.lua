-- Release metadata and documentation (6.0 final #05): the version is the
-- same everywhere it's written, and the 6.0 plan names a real command for
-- each feature.
-- Run from the repo root: lua5.1 tests/release_metadata_test.lua
dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())
UI.login()

local passed, failed = 0, 0
local realPrint = print
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; realPrint("  ok   " .. name)
    else failed = failed + 1; realPrint("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
realPrint("AetherGuide release metadata")

local function Read(path)
    local fh = assert(io.open(path, "r"), path)
    local s = fh:read("*a")
    fh:close()
    return s
end

local version = Engine.PRODUCT_VERSION
-- A command a player can type: one a feature registered, or one the tracker
-- handles itself (/ag rec, /ag skip...).
local function Exists(word) return Engine.slashCommands[word] ~= nil or Engine.SlashHelp.BUILTIN[word] ~= nil end
local short = version:match("^(%d+%.%d+)")

test("the version is 11.0.0, and the engine number agrees", function()
    assert(version == "11.0.0", version)
    assert(Engine.ENGINE_VERSION == 110000, "ENGINE_VERSION " .. tostring(Engine.ENGINE_VERSION))
    local a, b, c = version:match("^(%d+)%.(%d+)%.(%d+)$")
    assert(Engine.ENGINE_VERSION == a * 10000 + b * 100 + c, "ENGINE_VERSION")
end)

-- The release notes and the in-game notes ship inside the v11 package.
test("the release notes, in-game notes and what's new are for this version", function()
    local notes = Read("RELEASE_NOTES.md"):match("^#%s+AetherGuide%s+(%d+%.%d+%.%d+)")
    assert(notes == version, "RELEASE_NOTES.md is for " .. tostring(notes))
    assert(Engine.Changes.VERSIONS[1][1] == short, "/ag changes starts with " .. Engine.Changes.VERSIONS[1][1])
    assert(Engine.Welcome.NEWS_VERSION == short, "What's new is for " .. Engine.Welcome.NEWS_VERSION)
    assert(#Engine.Welcome.NEWS == #Engine.Changes.VERSIONS[1][2], "What's new says what /ag changes says")
end)

-- The changelog and the README live in the repo (the package carries neither).
test("the changelog and the README are for this version", function()
    local top = Read("CHANGELOG.md"):match("\n##%s+v?(%d+%.%d+%.%d+)")
    assert(top == version, "CHANGELOG.md starts with " .. tostring(top))
    assert(Read("README.md"):find("New in " .. short, 1, true), "the README's New in")
end)

test("every TOC agrees on the game version and leaves its version to the packager", function()
    local seen
    local p = io.popen("git ls-files '*.toc'")
    for toc in p:lines() do
        local text = Read(toc)
        local iface = text:match("## Interface:%s*(%S+)")
        if iface then
            seen = seen or iface
            assert(iface == seen, toc .. " Interface " .. iface .. ", others " .. seen)
        end
        local v = text:match("## Version:%s*(%S+)")
        assert(v == nil or v == "@project-version@", toc .. " Version " .. tostring(v))
    end
    p:close()
    assert(seen == "16001", "Interface " .. tostring(seen))
end)

test("the 6.0 plan: 80 features built, each with a command that exists and is in /ag help", function()
    local plan = Read("docs/6.0-PLAN.md")
    local n, missing = 0, {}
    local inTopic = {}
    for _, t in ipairs(Engine.SlashHelp.TOPICS) do for _, w in ipairs(t.words) do inTopic[w] = true end end
    for id, rest in plan:gmatch("\n%- %[x%] (60%d%d) ([^\n]*)") do
        n = n + 1
        for word in rest:gmatch("`/ag (%a+)") do
            if not (Exists(word) and inTopic[word]) then missing[#missing + 1] = id .. " /ag " .. word end
        end
    end
    assert(n == 80, n .. " features ticked")
    assert(not plan:find("\n%- %[ %]"), "a feature isn't built")
    assert(#missing == 0, "commands the plan names that don't exist or aren't in /ag help: " .. table.concat(missing, ", "))
end)

test("the changelog's commands exist", function()
    local block = Read("CHANGELOG.md"):match("\n## v" .. version:gsub("%.", "%%.") .. "\n(.-)\n## ")
    assert(block, "this version's block")
    local missing = {}
    for word in block:gmatch("`/ag (%a+)") do
        if not Exists(word) then missing[#missing + 1] = word end
    end
    assert(#missing == 0, "no such command: " .. table.concat(missing, ", "))
end)

-- v11's release notes name the commands a player is told to type.
test("the release notes' commands exist", function()
    local missing, n = {}, 0
    for word in Read("RELEASE_NOTES.md"):gmatch("`/ag (%a+)") do
        n = n + 1
        if not Exists(word) then missing[#missing + 1] = word end
    end
    assert(n > 0, "the release notes name no command")
    assert(#missing == 0, "no such command: " .. table.concat(missing, ", "))
end)

test("no Lua errors", function() assert(#UI.errors == 0, table.concat(UI.errors, "\n")) end)

realPrint(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
