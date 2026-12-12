-- A small stand-in AetherGuide for the offline reliability tools: loads
-- GuideReliability.lua (9.0 work order 13) with nothing of the game around
-- it, so its pure parts (export parsing, triage, replay) run anywhere.
--   local GR = dofile("tools/reliability_stub.lua")(here)
return function(here)
    local function none() end
    local E = { L = setmetatable({}, { __index = function(_, k) return k end }) }
    E.RegisterSetting, E.RegisterNoteLine, E.RegisterCallback, E.GetSetting = none, none, none, none
    E.Plain = function(v) return v end
    AetherGuide = E
    local chunk, err = loadfile((here or ".") .. "/GuideReliability.lua")
    if not chunk then io.stderr:write("can't load GuideReliability.lua: " .. tostring(err) .. "\n"); os.exit(2) end
    chunk("AetherGuide", {})
    return E.GuideReliability
end
