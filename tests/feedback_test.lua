-- Feedback button (Feedback.lua). Run from the repo root: lua5.1 tests/feedback_test.lua
local H = dofile("tests/harness.lua")({ "Icons.lua", "Dates.lua", "BugButton.lua", "Feedback.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local FB = Engine.Feedback
print("Feedback tests")

test("no step: nothing saved, says why", function()
    AetherGuideCharDB.activeGuideId = nil
    local e, why = FB:Rate("great", "x")
    eq(e, nil, "nothing"); eq(why, "nostep", "why")
end)

test("a note is saved for the step in focus and shows in the bug report", function()
    local g = H.newGuide({ H.at("TRAVEL", { note = "Go to the hut", x = 10, y = 10 }), H.at("TRAVEL", { x = 90, y = 90 }) })
    Engine:SelectGuide(g.id)
    local e = FB:Rate("bad", "  arrow points\ninto a wall |cffff0000 ")
    eq(e.kind, "bad", "kind"); eq(e.guide, g.id, "guide"); eq(e.step, 1, "step")
    eq(e.note, "arrow points into a wall  cffff0000", "one line, no codes")
    local report = Engine:BuildBugReport()
    eq(report:find("Your step notes", 1, true) ~= nil, true, "in the report")
    eq(report:find("[bad] " .. g.id .. " step 1", 1, true) ~= nil, true, "the note:\n" .. report)
end)

test("only great or bad", function()
    eq(FB:Rate("meh"), nil, "rejected")
end)

test("keeps the newest few", function()
    for i = 1, FB.KEEP + 5 do FB:Rate("great", "n" .. i) end
    local list = FB.List()
    eq(#list, FB.KEEP, "capped"); eq(list[#list].note, "n" .. (FB.KEEP + 5), "newest last")
end)

test("/ag rate saves, and nothing is sent anywhere", function()
    FB:Clear()
    local sent = 0
    C_ChatInfo = { SendAddonMessage = function() sent = sent + 1 end }
    SendChatMessage = function() sent = sent + 1 end
    Engine.slashCommands.rate.fn("good lovely")
    eq(#FB.List(), 1, "saved"); eq(FB.List()[1].kind, "great", "good means great")
    eq(sent, 0, "never sent")
    local src = assert(io.open("Feedback.lua")):read("*a")
    eq(src:find("SendAddonMessage", 1, true) or src:find("SendChatMessage", 1, true), nil, "no sending code")
end)

test("right-click on the ! button opens the window, left-click still opens the report", function()
    local btn = { scripts = {} }
    function btn:SetScript(n, f) self.scripts[n] = f end
    btn.scripts.OnClick = function() btn.reported = true end
    Engine.BugButton.button = btn
    local opened = 0
    FB.Open = function() opened = opened + 1 end
    FB:HookBugButton()
    btn.scripts.OnClick(btn, "RightButton")
    eq(opened, 1, "window"); eq(btn.reported, nil, "no report")
    btn.scripts.OnClick(btn, "LeftButton")
    eq(btn.reported, true, "report")
end)

H.done()
