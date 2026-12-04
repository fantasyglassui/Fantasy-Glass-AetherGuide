-- Glass themes (GlassThemes.lua).
-- Run from the repo root: lua5.1 tests/glass_themes_test.lua
local H = dofile("tests/harness.lua")({ "GlassThemes.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local T = Engine.GlassThemes
print("Glass theme tests")

local synced
Engine.SyncExternalGlassTheme = function(_, opts) synced = opts end

test("there are plenty of themes, each complete and with a unique key", function()
    eq(#T.list >= 12, true, "at least 12")
    local seen = {}
    for _, t in ipairs(T.list) do
        eq(seen[t.key], nil, "unique " .. t.key); seen[t.key] = true
        eq(#t.bg, 3, t.key .. " bg"); eq(#t.edge, 4, t.key .. " edge")
        eq(t.alpha > 0.2 and t.alpha < 0.95, true, t.key .. " alpha")
    end
end)

test("names are found by key, full name or the start of a name", function()
    eq(T:Find("bloodmoon").key, "bloodmoon", "key")
    eq(T:Find("Blood Moon").key, "bloodmoon", "name")
    eq(T:Find("frost").key, "frostfall", "start")
    eq(T:Find("nope"), nil, "unknown")
end)

test("applying a theme tints the glass and repaints", function()
    AetherGuideDB.glass = { scale = 1.1 }
    eq(T:Apply(T:Find("ember")), true, "applied")
    eq(AetherGuideDB.glass.bgColor[1], 0.11, "tint")
    eq(AetherGuideDB.glass.themeKey, "ember", "remembered")
    eq(AetherGuideDB.glass.scale, 1.1, "scale untouched")
    eq(synced.bgAlpha, 0.70, "opacity sent")
    eq(synced.borderColor[1], 1.00, "edge sent")
end)

test("next steps through and wraps", function()
    eq(T:Next().key, T.list[6].key, "after ember")
    T:Apply(T.list[#T.list])
    eq(T:Next().key, T.list[1].key, "wraps")
end)

test("reset goes back to the default look, Gold trim", function()
    T:Reset()
    eq(AetherGuideDB.glass.themeKey, "goldtrim", "Gold trim")
    eq(AetherGuideDB.glass.bgColor[1], 0.04, "its tint")
end)

test("/ag theme picks by name", function()
    Engine.slashCommands.theme.fn("moonwell")
    eq(AetherGuideDB.glass.themeKey, "moonwell", "picked")
end)

H.done()
