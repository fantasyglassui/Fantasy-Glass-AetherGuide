-- A buyer's AetherGuide_Content folder (built by the campaign repo's
-- tools/build_content.py, stitched by the download service) loaded next to
-- the engine: its modules register, the campaign catalog loads on demand and
-- its route families load when a guide is needed.
-- Run from the repo root: CONTENT_DIR=/path/to/AetherGuide_Content lua5.1 tests/content_folder_test.lua
-- Without CONTENT_DIR it skips (the content lives in the private campaign repo).
local dir = os.getenv("CONTENT_DIR")
if not dir or dir == "" then print("content folder test: skipped (set CONTENT_DIR)"); return end

dofile("tests/harness.lua")
local UI = dofile("tests/uistub.lua")
UI.installFull()
local Engine = UI.loadAddon(UI.tocFiles())

local files = {}
for line in io.lines(dir .. "/AetherGuide_Content.toc") do
    line = line:gsub("\r", "")
    if line ~= "" and not line:find("^#") then files[#files + 1] = dir .. "/" .. line end
end
for _, f in ipairs(files) do
    local chunk = assert(loadfile(f))
    local ok, err = pcall(chunk, "AetherGuide_Content", {})
    if not ok then UI.errors[#UI.errors + 1] = f .. ": " .. tostring(err) end
end
UI.login()

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide_Content: one folder of modules")

local A = Engine.AddOns
test("loads and logs in without an error", function()
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)
test("the campaign is a module, and so is each owned pack", function()
    assert(Engine:GetModule("AetherGuide_Campaign"), "campaign module")
    local _, title = A.GetAddOnInfo("AetherGuide_Campaign")
    assert(title and title ~= "", "title")
    assert(A.IsAddOnLoadOnDemand("AetherGuide_Campaign_Speed"), "families load on demand")
end)
test("loading the campaign registers its catalog and guides", function()
    local ok = A.LoadAddOn("AetherGuide_Campaign")
    assert(ok, "LoadAddOn")
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(Engine.CampaignCatalog, "catalog")
    local id = Engine.CampaignCatalog.families.speed[1]
    assert(A.LoadAddOn("AetherGuide_Campaign_Speed"), "speed family")
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
    assert(Engine:GetGuide(id), "speed guide " .. tostring(id))
end)
test("an owned pack loads and registers", function()
    for _, name in ipairs(Engine.moduleOrder) do
        local m = Engine.modules[name]
        if not name:find("^AetherGuide_Campaign") and m.chunks then
            assert(A.LoadAddOn(name), name)
        end
    end
    assert(#UI.errors == 0, table.concat(UI.errors, "\n"))
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
