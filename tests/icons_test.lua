-- One icon set with a plain word for each (Icons.lua).
-- Run from the repo root: lua5.1 tests/icons_test.lua
local H = dofile("tests/harness.lua")({ "Speech.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Icons = Engine.Icons
print("Icon set tests")

test("every icon has a game texture path and a word", function()
    for name, i in pairs(Icons.SET) do
        eq(type(i.path), "string", name .. " path")
        eq(i.path:find("^Interface\\") ~= nil, true, name .. " is a game texture")
        eq(type(i.word) == "string" and i.word ~= "", true, name .. " word")
    end
end)

test("files use the set instead of their own paths", function()
    for _, file in ipairs({ "UIWidgets.lua", "UI.lua", "ArrowWindow.lua", "MinimapArrow.lua", "Accessibility.lua" }) do
        local src = assert(io.open(file)):read("*a")
        for name, i in pairs(Icons.SET) do
            if name ~= "settings" then -- the tracker's gear button is left as it is
                local lit = '"' .. i.path:gsub("\\", "\\\\") .. '"'
                eq(src:find(lit, 1, true), nil, file .. " still names " .. name .. "'s texture")
            end
        end
    end
end)

test("markup is the icon, or its word with words instead of icons", function()
    eq(Icons:Markup("accept"), "|TInterface\\GossipFrame\\AvailableQuestIcon:15:15:0:-1|t ", "icon")
    Engine:SetSetting("iconWords", true)
    eq(Icons:Markup("accept"), "[Quest to accept] ", "word")
    Engine:SetSetting("iconWords", false)
    eq(Icons:Markup("nope"), "", "unknown")
end)

test("plain text names our icons and drops everything else", function()
    local t = "|cffffd966Hi|r |TInterface\\GossipFrame\\ActiveQuestIcon:15:15:0:-1|t Turn in: |TInterface\\Icons\\x:0|t |Hitem:1|h[Linen]|h"
    eq(Engine.PlainText(t), "Hi [Quest to turn in] Turn in: [Linen]", "plain")
    eq(Engine.PlainText(nil), "", "nil")
end)

test("read-aloud text says our icons as words", function()
    eq(Engine.Speech.Plain("|TInterface\\GossipFrame\\AvailableQuestIcon:15|t Accept"), "[Quest to accept] Accept", "spoken")
end)

H.done()
