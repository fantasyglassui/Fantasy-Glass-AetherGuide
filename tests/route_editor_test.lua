-- Make your own routes (RouteEditor.lua): editing, saving as AG1 text the
-- importer reads, and sharing with the group or guild (with consent).
-- Run from the repo root: lua5.1 tests/route_editor_test.lua
local now = 5000
function GetTime() return now end
function IsInGroup(cat) return cat ~= 2 end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
local inGuild = false
function IsInGuild() return inGuild end
function UnitName(unit) return unit == "player" and "Me" or nil end
local sent = {}
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return true end,
    SendAddonMessage = function(prefix, text, channel) sent[#sent + 1] = { text = text, channel = channel } end,
}

local H = dofile("tests/harness.lua")({ "Importer.lua", "RouteCodec.lua", "Comms.lua", "RouteEditor.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local E, Comms = Engine.RouteEditor, Engine.Comms
print("AetherGuide route editor tests")

local function stepsOf(text)
    local g = assert(Engine:ParseGuideString(text))
    return g.steps, g
end

test("a new route: add steps where you stand", function()
    local work = E:Begin(nil)
    eq(#work.steps, 0, "empty")
    eq(work.title, "My route", "title")
    H.player.x, H.player.y = 0.421, 0.655
    eq(E:Add(), 1, "first step")
    local s = E:Step(1)
    eq(s.action, "TRAVEL", "travel by default")
    eq(s.zoneMapId, 1429, "map")
    eq(s.x, 42.1, "x")
    eq(s.y, 65.5, "y")
    assert(E.dirty, "not saved yet")
end)

test("edit type, quest, note; cycle types; bad values refused", function()
    E:Begin(nil)
    E:Add()
    assert(E:Set(1, "action", "ACCEPT"))
    assert(E:Set(1, "questId", "33"))
    assert(E:Set(1, "note", "Talk to\nthe guard"))
    local s = E:Step(1)
    eq(s.action, "ACCEPT", "action")
    eq(s.questId, 33, "quest")
    eq(s.note, "Talk to the guard", "note on one line")
    eq(select(1, E:Set(1, "action", "GRIND")), false, "GRIND needs a level AG1 can't carry")
    eq(select(1, E:Set(1, "questId", "1.5")), false, "whole numbers")
    eq(select(1, E:Set(1, "x", "140")), false, "0-100")
    eq(E:CycleAction(1), "COMPLETE", "next type")
    for _ = 1, #E.ACTIONS - 1 do E:CycleAction(1) end
    eq(E:Step(1).action, "ACCEPT", "wraps around")
    assert(E:Set(1, "note", ""))
    eq(E:Step(1).note, nil, "empty note cleared")
end)

test("add after, move, delete keep the selection sensible", function()
    E:Begin(nil)
    E:Add(); E:Set(1, "note", "one")
    E:Add(); E:Set(2, "note", "two")
    E:Add(); E:Set(3, "note", "three")
    E.sel = 1
    eq(E:Add(), 2, "added after the selected step")
    E:Set(2, "note", "one and a half")
    assert(E:Move(2, 1), "down")
    eq(E.sel, 3, "selection follows")
    eq(E:Step(3).note, "one and a half", "moved")
    eq(E:Move(1, -1), false, "can't move the first up")
    assert(E:Delete(3))
    eq(#E.work.steps, 3, "deleted")
    eq(E:Step(1).note .. "," .. E:Step(2).note .. "," .. E:Step(3).note, "one,two,three", "order")
end)

test("a new step after a quest step keeps its quest", function()
    E:Begin(nil)
    E:Add(); E:Set(1, "action", "ACCEPT"); E:Set(1, "questId", 40)
    E:Add()
    eq(E:Step(2).questId, 40, "same quest")
end)

test("use my position moves a step", function()
    E:Begin(nil)
    E:Add()
    H.player.map, H.player.x, H.player.y = 1437, 0.1, 0.2
    assert(E:UsePosition(1))
    eq(E:Step(1).zoneMapId, 1437, "map")
    eq(E:Step(1).x, 10, "x")
    H.player.map = 1429
end)

test("save writes text the importer reads (AG2, or AG1), and loads it", function()
    E:Begin(nil)
    E:SetTitle("Goldshire loop")
    E:Add(); E:Set(1, "action", "ACCEPT"); E:Set(1, "questId", 60); E:Set(1, "note", "Kobold Candles, from Remy")
    E:Add(); E:Set(2, "action", "TURNIN"); E:Set(2, "note", "Hand it in")
    local ok, guide = E:Save()
    assert(ok, tostring(guide))
    assert(not E.dirty, "saved")
    local text = AetherGuideDB.importedGuides[guide.id]
    assert(text and text:match("^AG[12]:"), "stored as AG1 or AG2")
    local steps, g = stepsOf(text)
    eq(g.title, "Goldshire loop", "title")
    eq(#steps, 2, "steps")
    eq(steps[1].note, "Kobold Candles, from Remy", "note with a comma survives")
    eq(steps[2].questId, 60, "quest carried")
    eq(Engine:GetGuide(guide.id).title, "Goldshire loop", "loaded")
    -- Save again after an edit: replaces, no duplicate.
    E:Set(2, "note", "Turn in to Remy")
    assert(E:Save())
    eq(stepsOf(AetherGuideDB.importedGuides[guide.id])[2].note, "Turn in to Remy", "updated")
    eq(Engine:GetGuide(guide.id).steps[2].note, "Turn in to Remy", "reloaded")
    -- What the import window does at login works on it.
    Engine:UnregisterGuide(guide.id)
    assert(Engine:ImportGuideString(AetherGuideDB.importedGuides[guide.id], false), "imports")
end)

test("an empty route can't be saved", function()
    E:Begin(nil)
    eq(select(1, E:Save()), false, "refused")
end)

test("a pack's route is copied; a protected route can't be edited", function()
    local pack = H.newGuide({ H.at("ACCEPT", { questId = 1, note = "a", class = "WARRIOR" }) })
    local work = E:Begin(pack.id)
    assert(work.id ~= pack.id, "new id")
    assert(work.title:find("(my copy)", 1, true), "copy title")
    eq(work.category, "My Routes", "category")
    E:Set(1, "note", "changed")
    eq(pack.steps[1].note, "a", "original untouched")
    local locked = H.newGuide({ H.at("ACCEPT", { questId = 1 }) })
    locked.protected = true
    local none, err = E:Begin(locked.id)
    eq(none, nil, "refused")
    assert(err, "says why")
    eq(select(1, E:ShareText(locked)), nil, "can't share it either")
end)

test("editing a recording moves it to the saved routes", function()
    AetherGuideDB.recordedGuides.rec_1 = { id = "rec_1", title = "Rec", steps = { { action = "ACCEPT", questId = 5, zoneMapId = 1429, x = 1, y = 2 } } }
    Engine:RegisterGuide(AetherGuideDB.recordedGuides.rec_1)
    local work = E:Begin("rec_1")
    eq(work.id, "rec_1", "own route keeps its id")
    E:Add()
    assert(E:Save())
    eq(AetherGuideDB.recordedGuides.rec_1, nil, "no longer a recording")
    eq(#stepsOf(AetherGuideDB.importedGuides.rec_1), 2, "saved with the new step")
end)

test("share text is the export text", function()
    E:Begin(nil)
    E:Add(); E:Set(1, "note", "x")
    eq(E:ShareText(), Engine:ExportGuideToString(E.work), "same text")
end)

-- Sending: capture what goes out, then play it into the other side as Anna.
-- The send queue goes out in bursts, so keep pumping until it's empty.
local function deliver(from, channel)
    for _ = 1, 50 do
        now = now + 600
        Comms:Pump()
        if #sent == 0 then break end
        local batch = sent
        sent = {}
        for _, m in ipairs(batch) do
            Comms:Receive("AetherGuide", m.text, channel or m.channel, from)
        end
    end
end

test("send to the group; they're asked before it's added", function()
    sent = {}
    E:Begin(nil)
    E:SetTitle("Shared route")
    for i = 1, 12 do E:Add(); E:Set(i, "note", ("Step number %d with a fairly long note to fill space"):format(i)) end
    local ok, pieces = E:Send(E.work, "group")
    assert(ok, tostring(pieces))
    assert(pieces > 1, "several pieces")
    eq(sent[1] and sent[1].channel, "PARTY", "to the party")
    deliver("Anna")
    assert(E.offer, "an offer is waiting")
    eq(E.offer.sender, "Anna", "from Anna")
    eq(E:OfferText(E.offer), 'Anna wants to share the route "Shared route" (12 steps) with you. Add it?', "question")
    eq(Engine:GetGuide(E.offer.guide.id), nil, "nothing added yet")
    local added, g = E:AcceptOffer()
    assert(added, tostring(g))
    eq(#Engine:GetGuide(g.id).steps, 12, "added after yes")
    assert(AetherGuideDB.importedGuides[g.id], "kept")
end)

test("an offer for a route we already have gets a new id", function()
    sent = {}
    local g0 = Engine:ParseGuideString(E:ShareText())
    assert(Engine:GetGuide(g0.id), "already added by the last test")
    assert(E:Send(E.work, "group"))
    deliver("Anna")
    local ok, g = E:AcceptOffer()
    assert(ok, tostring(g))
    assert(g.id ~= g0.id, "renamed")
end)

test("declining, offers turned off, whispers and guild consent", function()
    sent = {}
    assert(E:Send(E.work, "group"))
    deliver("Anna")
    assert(E.offer, "offered")
    E:DeclineOffer()
    eq(E.offer, nil, "declined")

    Engine:SetSetting("routeOffers", false)
    assert(E:Send(E.work, "group"))
    deliver("Anna")
    eq(E.offer, nil, "offers off")
    Engine:SetSetting("routeOffers", true)

    assert(E:Send(E.work, "group"))
    deliver("Stranger", "WHISPER")
    eq(E.offer, nil, "whispers ignored")

    eq(select(1, E:Send(E.work, "guild")), false, "not in a guild")
    inGuild = true
    assert(E:Send(E.work, "guild"))
    eq(sent[1].channel, "GUILD", "to the guild")
    sent = {}
end)

H.done()
