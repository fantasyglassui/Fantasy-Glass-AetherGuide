-- 10.0 (10-705): German and Russian text, often a third longer than
-- English, fits every Modern Glass page at 1280x720: the offline preview
-- (tools/ui_preview, AG_LOCALE) draws Today, Guides, Tools, the tracker and
-- its Settings menu in each language, and no text may be cut ("...") or run
-- past the height it has.
-- Run from the repo root: lua5.1 tests/locale_fit_test.lua
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: German and Russian text fits the Glass pages (10-705)")

local PAGES = { "today", "guides", "tools", "tracker", "menu" }
-- A word each language's file has for the tracker's buttons, so the page is in it.
local WORDS = { deDE = "Zurück", ruRU = "Назад" }

for _, code in ipairs({ "deDE", "ruRU" }) do
    local dir = os.tmpname()
    os.remove(dir)
    local p = io.popen("AG_LOCALE=" .. code .. " lua5.1 tools/ui_preview/preview.lua '" .. dir .. "' 1280x720 2>&1")
    local out = p:read("*a")
    p:close()
    local function Read(name)
        local f = io.open(dir .. "/" .. name .. "-1280x720.json", "r")
        if not f then return nil end
        local text = f:read("*a")
        f:close()
        return text
    end
    test(code .. ": the preview draws every page without an error", function()
        assert(not out:find("errors while drawing", 1, true), out)
        for _, page in ipairs(PAGES) do assert(Read(page), page .. " written\n" .. out) end
        assert(Read("tracker"):find(WORDS[code], 1, true), "the tracker is in " .. code)
    end)
    for _, page in ipairs(PAGES) do
        test(code .. ": " .. page .. " has no cut or overflowing text", function()
            local doc = Read(page) or ""
            local bad = {}
            for item in doc:gmatch('{"alpha"[^{}]-"kind":"FontString".-}') do
                if item:find('"cut":true', 1, true) or item:find('"overflow":true', 1, true) then
                    bad[#bad + 1] = (item:match('"lines":%[(.-)%]') or "?") .. " " .. (item:match('"rect":(%b[])') or "")
                end
            end
            assert(#bad == 0, #bad .. " cut:\n" .. table.concat(bad, "\n"))
        end)
    end
    os.execute("rm -rf '" .. dir .. "'")
end

print(("%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
