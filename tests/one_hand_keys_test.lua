-- One-hand key presets (Keybinds.lua). Run from the repo root: lua5.1 tests/one_hand_keys_test.lua
local H = dofile("tests/harness.lua")({ "Keybinds.lua" })
local test, eq, Engine = H.test, H.eq, H.Engine
local Keys = Engine.Keys
print("One-hand key tests")

local binds, saved = {}, 0
SetBinding = function(key, command) binds[key] = command end
GetBindingAction = function(key) return binds[key] or "" end
GetBindingKey = function(command) for k, c in pairs(binds) do if c == command then return k end end end
SaveBindings = function() saved = saved + 1 end
GetCurrentBindingSet = function() return 1 end
BINDING_NAME_TOGGLEAUTORUN = "Toggle autorun"
local said = {}
local oldPrint = print
local function Quiet(fn) said = {}; print = function(s) said[#said + 1] = tostring(s) end; local ok, err = pcall(fn); print = oldPrint; assert(ok, err) end

local function Side(key) return key:match("^ALT%-(.)$") end
local LEFT, RIGHT = "QWERTASDFGZXCVB", "YUIOPHJKLNM"

test("each preset keeps every key on its side, and covers every action", function()
    for name, side in pairs({ left = LEFT, right = RIGHT }) do
        local commands = {}
        for _, p in ipairs(Keys.PRESETS[name]) do
            assert(side:find(Side(p[2]), 1, true), name .. ": " .. p[2])
            commands[p[1]] = true
        end
        for _, a in ipairs({ "NEXT", "PREV", "SKIP", "TOGGLE", "FIND", "PACE", "MENU" }) do
            assert(commands["AETHERGUIDE_" .. a], name .. " has " .. a)
        end
    end
end)

test("left preset: free keys set, a used key left alone and named", function()
    binds["ALT-C"] = "TOGGLEAUTORUN"
    Quiet(function() Engine.slashCommands.keys.fn("left") end)
    eq(binds["ALT-E"], "AETHERGUIDE_NEXT", "next")
    eq(binds["ALT-C"], "TOGGLEAUTORUN", "player's own key kept")
    eq(saved, 1, "saved")
    assert(said[1]:find("8 keys", 1, true), said[1])
    assert(said[2]:find("Toggle autorun", 1, true), said[2])
end)

test("clear takes off only the preset's keys still on AetherGuide", function()
    binds["ALT-Q"] = "SOMETHING_ELSE" -- changed by the player since
    Quiet(function() Engine.slashCommands.keys.fn("clear") end)
    eq(binds["ALT-E"], nil, "preset key gone")
    eq(binds["ALT-Q"], "SOMETHING_ELSE", "player's change kept")
    eq(binds["ALT-C"], "TOGGLEAUTORUN", "untouched")
end)

test("not in combat", function()
    InCombatLockdown = function() return true end
    Quiet(function() Engine.slashCommands.keys.fn("right") end)
    eq(binds["ALT-O"], nil, "nothing set")
    InCombatLockdown = nil
end)

test("switching from left to right takes the left keys off", function()
    Quiet(function() Engine.slashCommands.keys.fn("left") end)
    eq(binds["ALT-E"], "AETHERGUIDE_NEXT", "left set")
    Quiet(function() Engine.slashCommands.keys.fn("right") end)
    eq(binds["ALT-O"], "AETHERGUIDE_NEXT", "right set")
    eq(binds["ALT-E"], nil, "left key taken off")
    Quiet(function() Engine.slashCommands.keys.fn("clear") end)
    eq(binds["ALT-O"], nil, "clear takes the right ones off")
end)

H.done()
