-- Offline client shapes (9.0, 9128). A shape is what /ag features api copies
-- in the game (Resilience.lua's CompatText): which interface tables and
-- functions the client has and which events add-ons may use, as kinds only.
--
--   local Compat = dofile("tests/compat_fixture.lua")
--   Compat.install(dofile("tests/fixtures/<shape>.lua"))   -- before the harness loads
--
-- install() puts a stand-in for each table and function the shape has into
-- the globals (each function returns nothing) and removes the ones it
-- hasn't, so a test runs the add-on against that client's interface.
local Compat = {}

function Compat.install(shape, env)
    env = env or _G
    for name, fns in pairs(shape.tables or {}) do
        if fns then
            local t = {}
            for fn in pairs(fns) do t[fn] = function() end end
            env[name] = t
        else
            env[name] = nil
        end
    end
    for name, has in pairs(shape.functions or {}) do
        env[name] = has and function() end or nil
    end
    if shape.events and env.C_EventUtils then
        env.C_EventUtils.IsEventValid = function(ev)
            local state = shape.events[ev]
            if state == nil then return true end
            return state ~= "missing"
        end
    end
    return env
end

return Compat
