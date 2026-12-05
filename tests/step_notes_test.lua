-- Your own step notes and bookmarks.
-- Run from the repo root: lua5.1 tests/step_notes_test.lua
local H = dofile("tests/harness.lua")({ "Locales.lua", "Locales/enUS.lua", "StepNotes.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local SN = Engine.StepNotes
print("AetherGuide step notes")

local g = H.newGuide({ H.at("ACCEPT", { questId = 300 }), H.at("TRAVEL", {}), H.at("TURNIN", { questId = 300 }) })
Engine:SelectGuide(g.id, 1)

test("keys follow the quest, not the position", function()
    eq(SN.Key(g.steps[1], 1), "ACCEPT:300", "quest step")
    eq(SN.Key(g.steps[2], 2), "#2", "no quest: by position")
end)

test("/ag note saves, shows and clears", function()
    Engine.slashCommands.note.fn("bring a friend")
    eq(SN:GetNote(g, g.steps[1], 1), "bring a friend", "saved")
    local lines = Engine:GetNoteLines(g.steps[1], g, 1)
    local found = false
    for _, l in ipairs(lines) do if l:find("bring a friend", 1, true) then found = true end end
    assert(found, "shown under the step")
    Engine.slashCommands.note.fn("")
    eq(SN:GetNote(g, g.steps[1], 1), nil, "cleared")
end)

test("a note stays on its step when the route moves it", function()
    SN:SetNote(g, g.steps[1], 1, "here")
    table.insert(g.steps, 1, H.at("TRAVEL", {}))
    eq(SN:GetNote(g, g.steps[2], 2), "here", "moved with the quest")
    table.remove(g.steps, 1)
end)

test("bookmarks toggle, list in order and jump", function()
    Engine:SelectGuide(g.id, 3)
    Engine.slashCommands.mark.fn("")
    Engine:SelectGuide(g.id, 1)
    Engine.slashCommands.mark.fn("")
    local marks = SN:Marks(g)
    eq(#marks, 2, "two"); eq(marks[1].idx, 1, "route order"); eq(marks[2].idx, 3, "second")
    Engine.slashCommands.marks.fn("2")
    eq(H.activeIdx(), 3, "jumped to the second")
    Engine:SelectGuide(g.id, 1)
    Engine.slashCommands.mark.fn("")
    eq(#SN:Marks(g), 1, "removed one")
end)

H.done()
