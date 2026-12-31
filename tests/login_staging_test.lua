-- 6.0 final #28: logging in does less in the first frame. The terrain route
-- hint and the extra note lines wait a moment and come in one piece a frame;
-- a guide's step identities are worked out once; the step fingerprint is the
-- same as ever. Run from the repo root: lua5.1 tests/login_staging_test.lua
local H = dofile("tests/harness.lua")({ "RouteCodec.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
print("AetherGuide login staging")

test("the step fingerprint is unchanged by the faster hash", function()
    local golden = {
        [1] = { { action = "ACCEPT", questId = 1, zoneMapId = 1429, x = 50, y = 50 }, "data:72:2cba47be:4dfb27c7" },
        [2] = { { action = "TURNIN", questId = 176, note = "Hand it in: 100% done, 'ok'" }, "data:87:3819b1a7:6e9ffd2b" },
        [3] = { { action = "GRIND", level = 10, zoneMapId = 1429, x = 12.5, y = 87.25, note = ("long note "):rep(30) }, "data:507:4e48136d:283f1a86" },
        [4] = { { action = "TRAVEL", note = "a" }, "data:32:19e001ec:6bdb05e6" },
        [5] = { { action = "BUY", itemId = 159, count = 5, note = "\195\169\1\2 mixed" }, "data:72:22fc426f:192c7e69" },
    }
    for i, g in ipairs(golden) do eq(Engine:StepContentFingerprint(g[1]), g[2], "case " .. i) end
end)

test("a guide's step identities are worked out once while the guide is as it was", function()
    local g = H.newGuide({ H.at("ACCEPT", { questId = 1 }), H.at("COMPLETE", { questId = 1 }), H.at("TURNIN", { questId = 1 }) })
    local calls = 0
    local real = Engine.StableStepIdentity
    Engine.StableStepIdentity = function(...) calls = calls + 1; return real(...) end
    local a = Engine:RouteLayoutOf(g)
    eq(calls, 3, "first time: one per step")
    local b = Engine:RouteLayoutOf(g)
    eq(calls, 3, "second time: none")
    eq(#b, 3, "all there"); assert(a ~= b, "a copy each time"); eq(a[2], b[2], "same identity")
    g.steps[2].note = "changed"                     -- a field added in place
    Engine:RouteLayoutOf(g)
    eq(calls, 6, "a changed step is worked out again")
    local moved = g.steps[1]; g.steps[1] = g.steps[3]; g.steps[3] = moved
    Engine:RouteLayoutOf(g)
    eq(calls, 9, "steps moved around: again")
    Engine.registryRevision = Engine.registryRevision + 1
    Engine:RouteLayoutOf(g)
    eq(calls, 12, "guides changed: again")
    Engine.StableStepIdentity = real
end)

-- The whole add-on, the way the game loads it.
local UI = dofile("tests/uistub.lua")
test("the first frame keeps back the terrain hint and the note lines, then they come a frame at a time", function()
    UI.installFull()
    UI.loadAddon(UI.tocFiles())
    local E = AetherGuide
    local decodes, loads = 0, {}
    local realDecode = E.ReferenceWorld.DecodeTerrain
    E.ReferenceWorld.DecodeTerrain = function(...) decodes = decodes + 1; return realDecode(...) end
    local realLoad = E.LoadModule
    E.LoadModule = function(self, name, ...) loads[#loads + 1] = name; return realLoad(self, name, ...) end
    -- 11.0 (Core.lua ENGINE_READY): a new character gets the journey preview
    -- and no guide is picked for it, so log in as a character that saved its
    -- place in the starter guide last time: the tracker must have that step
    -- in the login frame.
    AetherGuideDB, AetherGuideCharDB = nil, { activeGuideId = "starter_alliance_elwynn_1_12", stepIndex = 1 }
    UI.fire("ADDON_LOADED", "AetherGuide")
    UI.fire("PLAYER_LOGIN")
    eq(E.loginQuiet, true, "note lines held back")
    eq(E.loginQuietHint, true, "route hint held back")
    eq(decodes, 0, "no terrain decoded in the login frame")
    local data = 0
    for _, n in ipairs(loads) do if n:find("Terrain") or n == "AetherGuide_Risk" or n == "AetherGuide_Guidance" or n == "AetherGuide_Rewards" or n == "AetherGuide_Transport" then data = data + 1 end end
    eq(data, 0, "no reference data compiled in the login frame (loaded: " .. table.concat(loads, ",") .. ")")
    local step = E:GetActiveStep()
    assert(step, "the tracker has its step"); eq(E:GetTravelHint(step), nil, "no route hint yet")
    eq(AetherGuideCharDB.activeGuideId, "starter_alliance_elwynn_1_12", "on the saved guide")
    UI.runTimers(1)                                   -- the 0.3 s wait
    eq(E.loginQuiet, true, "still filling in")
    local frames = 0
    while (E.loginQuiet or E.loginQuietHint) and frames < 200 do frames = frames + 1; E:RunJobsOnce(0.016) end
    -- 9.0 (9042): the packs are compiled a chunk a step; without a game clock
    -- that's one step a frame (the game fits several steps in a frame's budget).
    assert(frames <= 80, "done in a few dozen frames: " .. frames)
    eq(E.loginQuiet, false, "note lines back"); eq(E.loginQuietHint, false, "route hint back")
    -- 10.1.2: the map is unpacked in the background once the hint is asked for.
    for _ = 1, 200 do if decodes >= 1 and #E:JobsPending() == 0 then break end; E:RunJobsOnce(0.016) end
    assert(decodes >= 1, "the terrain is decoded once the hint comes")
    for _, e in ipairs(UI.errors) do error("error while loading: " .. e) end
end)

test("the staged login work is not held back without game timers", function()
    local E = AetherGuide
    E.loginQuiet, E.loginQuietHint = false, false
    local step = E:GetActiveStep()
    assert(step, "a step")
    eq(E.loginQuietHint, false, "hint not held back when the flag is off")
end)

H.done()
