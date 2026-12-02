-- The route notice bar and the path picker, against a stand-in UI that
-- accepts any frame call (so missing or misspelled calls on our side show up
-- as Lua errors here). Run from the repo root: lua5.1 tests/route_ui_test.lua
local H = dofile("tests/harness.lua")({ "RouteNotice.lua", "Branches.lua", "SkipChain.lua", "PerCharacter.lua", "StartAnywhere.lua", "LevelCheck.lua" })
local test, eq, Engine, at = H.test, H.eq, H.Engine, H.at
print("AetherGuide route UI tests")

-- A stand-in widget: known calls do what they say, anything else is a no-op.
local created = {}
local function Widget(name)
    local w = { name = name, scripts = {}, shown = true, text = nil }
    local known = {
        SetScript = function(self, k, fn) self.scripts[k] = fn end,
        HookScript = function(self, k, fn) self.scripts[k] = fn end,
        Show = function(self) self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end,
        Hide = function(self) self.shown = false end,
        SetShown = function(self, v) self.shown = v and true or false end,
        IsShown = function(self) return self.shown end,
        SetText = function(self, t) self.text = t end,
        GetText = function(self) return self.text end,
        CreateFontString = function() return Widget("fontstring") end,
        CreateTexture = function() return Widget("texture") end,
    }
    return setmetatable(w, { __index = function(_, k) return known[k] or function() end end })
end
CreateFrame = function(_, name)
    local w = Widget(name)
    created[#created + 1] = w
    if name then _G[name] = w end
    return w
end
UIParent = Widget("UIParent")
UISpecialFrames = {}
_G.AetherGuideTrackerFrame = Widget("AetherGuideTrackerFrame")
Engine.ApplyGlassStyle = function() end
Engine.CreateGlassButton = function(parent, w, h, text)
    local b = CreateFrame("Button")
    b.text = text
    return b
end

test("notice bar: text, buttons, click runs and closes", function()
    local clicked = false
    Engine:ShowRouteNotice({ id = "t", text = "Hello", buttons = { { text = "Go", fn = function() clicked = true end } } })
    local bar = _G.AetherGuideRouteNotice
    assert(bar and bar.shown, "bar shown")
    local go
    for _, w in ipairs(created) do if rawget(w, "text") == "Go" and w.shown then go = w end end
    assert(go, "button")
    go.scripts.OnClick()
    eq(clicked, true, "ran")
    eq(bar.shown, false, "closed")
    eq(Engine:GetRouteNotice(), nil, "cleared")
end)

test("path picker: lists options and picking one saves it", function()
    local g = { id = "ui_choice", title = "Choice", faction = "Both",
        choices = { { group = "g1", text = "First", options = { { id = "a", text = "A" }, { id = "b", text = "B" } } },
                    { group = "g2", text = "Second", options = { { id = "c", text = "C" }, { id = "d", text = "D" }, { id = "e", text = "E" } } } },
        steps = { at("ACCEPT", { questId = 1 }), at("ACCEPT", { questId = 2, choice = "b" }) } }
    Engine:RegisterGuide(g)
    Engine.Branches:OpenPicker(g)
    local picker = _G.AetherGuideRouteChoices
    assert(picker and picker.shown, "picker shown")
    local btnB
    for _, w in ipairs(created) do if rawget(w, "text") == "B" then btnB = w end end
    assert(btnB, "option B button")
    btnB.scripts.OnClick()
    eq(Engine.Branches:GetChoice(g, "g1"), "b", "picked")
    local shownB = false
    for _, w in ipairs(created) do local t = rawget(w, "text"); if type(t) == "string" and t:find("B|r", 1, true) then shownB = true end end
    eq(shownB, true, "picked option highlighted")
end)

H.done()
