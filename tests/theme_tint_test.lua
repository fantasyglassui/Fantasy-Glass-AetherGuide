-- Engine:Tint takes every palette role, text roles included. Run from the repo root: lua5.1 tests/theme_tint_test.lua
local H = dofile("tests/harness.lua")({ "Accessibility.lua", "Palettes.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("Theme tint tests")

local function Obj() return { SetTextColor = function(self, r, g, b, a) self.c = { r, g, b, a } end } end
local function Hex(c) return ("%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)) end

test("text roles tint (the arrow's blocked state uses warning)", function()
    for _, role in ipairs({ "warning", "accent", "success", "danger", "muted", "training" }) do
        local o = Obj(); Engine:Tint(o, "SetTextColor", role, 1)
        eq(Hex(o.c), Engine.Palette[role], role); eq(o.c[4], 1, role .. " alpha")
    end
end)

test("text roles follow the colour-blind palette", function()
    Engine:SetSetting("accessPalette", "redgreen")
    local o = Obj(); Engine:Tint(o, "SetTextColor", "danger")
    eq(Hex(o.c), Engine.Palette.danger, "danger follows"); eq(Engine.Palette.danger, "e69f00", "orange")
    Engine:SetSetting("accessPalette", "")
end)

test("rgb and action roles still work, unknown roles still fail", function()
    local o = Obj(); Engine:Tint(o, "SetTextColor", "navigation"); eq(o.c[1], Engine.Palette.rgb.navigation[1], "navigation")
    Engine:Tint(o, "SetTextColor", "ACCEPT"); eq(Hex(o.c), Engine.Palette.actions.ACCEPT, "action")
    assert(not pcall(Engine.Tint, Engine, o, "SetTextColor", "nope"), "unknown role errors")
end)

H.done()
