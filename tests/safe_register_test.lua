-- Forever's client lacks some classic events; registering one is an error.
-- AetherGuide.SafeRegister skips them. Run: lua5.1 tests/safe_register_test.lua
local H = dofile("tests/harness.lua")({ "SpellRanks.lua" })
local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then passed = passed + 1; print("  ok   " .. name)
    else failed = failed + 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
print("AetherGuide: safe event registration")

local function strictFrame()
    local f = { events = {} }
    function f:RegisterEvent(e)
        if e == "LEARNED_SPELL_IN_TAB" then error('Frame:RegisterEvent(): Attempt to register unknown event "' .. e .. '"') end
        self.events[e] = true
    end
    return f
end

test("an event the client doesn't have is skipped, not an error", function()
    local f = strictFrame()
    assert(AetherGuide.SafeRegister(f, "LEARNED_SPELL_IN_TAB") == false)
    assert(AetherGuide.SafeRegister(f, "SPELLS_CHANGED") == true)
    assert(f.events.SPELLS_CHANGED and not f.events.LEARNED_SPELL_IN_TAB)
end)

test("C_EventUtils.IsEventValid is asked first when the client has it", function()
    local was = C_EventUtils
    C_EventUtils = { IsEventValid = function(e) return e ~= "GONE_EVENT" end }
    local f = strictFrame()
    assert(AetherGuide.SafeRegister(f, "GONE_EVENT") == false)
    assert(not f.events.GONE_EVENT)
    assert(AetherGuide.SafeRegister(f, "PLAYER_LEVEL_UP") == true)
    C_EventUtils = was
end)

test("SafeRegisterUnit: unit events for the given units, skipped when unknown or unsupported", function()
    local f = { events = {} }
    function f:RegisterUnitEvent(e, u)
        if e == "UNIT_GONE" then error("unknown event") end
        self.events[e] = u
    end
    assert(AetherGuide.SafeRegisterUnit(f, "UNIT_SPELLCAST_SUCCEEDED", "player") == true)
    assert(f.events.UNIT_SPELLCAST_SUCCEEDED == "player")
    assert(AetherGuide.SafeRegisterUnit(f, "UNIT_GONE", "player") == false)
    assert(AetherGuide.SafeRegisterUnit({ RegisterEvent = function() error("must not fall back") end }, "UNIT_HEALTH", "player") == false)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then os.exit(1) end
